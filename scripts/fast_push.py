#!/usr/bin/env python3
"""High-speed concurrent incremental GitHub pusher (no git-remote-https required).

Solves the 46s+ slow sequential `gh api` subprocess push bottleneck:
1. Fetches GitHub token once via `gh auth token` (or GH_TOKEN env).
2. Fetches remote HEAD recursive tree once and compares local Git Blob SHA-1 hashes.
3. Skips unchanged files (0 bytes uploaded) and blocks accidental >45MB binaries.
4. Uploads only changed blobs concurrently over keep-alive HTTPS connections (8 workers).
5. Supports explicit `--files`, `--all-changed` (from `git status`), and `--dry-run`.
"""

from __future__ import annotations

import argparse
import base64
from concurrent.futures import ThreadPoolExecutor, as_completed
import hashlib
import http.client
import json
import os
import pathlib
import ssl
import subprocess
import sys
import threading
import time
import urllib.parse

DEFAULT_REPO = "lei11118/yuewen"
DEFAULT_BRANCH = "main"
MAX_FILE_BYTES = 45 * 1024 * 1024  # Guard against GitHub API HTTP 422 on huge binaries

BLOCKED_EXACT_PATHS = {
    "Fixtures/yuewen_dicts_v2.sqlite",
}


class GitHubFastClient:
    """Thread-safe keep-alive HTTPS client for GitHub REST API (stdlib only)."""

    def __init__(self, token: str, host: str = "api.github.com", timeout: float = 45.0):
        self._token = token
        self._host = host
        self._timeout = timeout
        self._local = threading.local()
        self._ssl_ctx = ssl.create_default_context()
        self._proxy = self._detect_https_proxy()

    @staticmethod
    def _detect_https_proxy() -> tuple[str, int] | None:
        raw = (
            os.environ.get("HTTPS_PROXY")
            or os.environ.get("https_proxy")
            or os.environ.get("ALL_PROXY")
            or os.environ.get("all_proxy")
        )
        if not raw:
            return None
        parsed = urllib.parse.urlparse(raw if "://" in raw else f"http://{raw}")
        if parsed.scheme in ("http", "https") and parsed.hostname and parsed.port:
            return (parsed.hostname, parsed.port)
        return None

    def _get_conn(self) -> http.client.HTTPSConnection:
        conn: http.client.HTTPSConnection | None = getattr(self._local, "conn", None)
        if conn is None:
            if self._proxy:
                conn = http.client.HTTPSConnection(
                    self._proxy[0], self._proxy[1], timeout=self._timeout, context=self._ssl_ctx
                )
                conn.set_tunnel(self._host, 443)
            else:
                conn = http.client.HTTPSConnection(
                    self._host, 443, timeout=self._timeout, context=self._ssl_ctx
                )
            self._local.conn = conn
        return conn

    def _reset_conn(self) -> None:
        conn: http.client.HTTPSConnection | None = getattr(self._local, "conn", None)
        if conn is not None:
            try:
                conn.close()
            except Exception:
                pass
            self._local.conn = None

    def request(self, method: str, path: str, payload: dict | None = None, retries: int = 3) -> dict:
        body = json.dumps(payload, separators=(",", ":")).encode("utf-8") if payload is not None else None
        headers = {
            "Authorization": f"Bearer {self._token}",
            "Accept": "application/vnd.github+json",
            "X-GitHub-Api-Version": "2022-11-28",
            "User-Agent": "yuewen-fast-push/1.0",
            "Connection": "keep-alive",
        }
        if body is not None:
            headers["Content-Type"] = "application/json"
            headers["Content-Length"] = str(len(body))

        last_err: Exception | None = None
        for attempt in range(retries):
            try:
                conn = self._get_conn()
                conn.request(method, path, body=body, headers=headers)
                resp = conn.getresponse()
                raw = resp.read()
                if 200 <= resp.status < 300:
                    return json.loads(raw.decode("utf-8")) if raw else {}
                snippet = raw[:400].decode("utf-8", errors="replace")
                if resp.status >= 500 or resp.status == 429:
                    raise RuntimeError(f"HTTP {resp.status} {method} {path}: {snippet}")
                raise RuntimeError(f"HTTP {resp.status} {method} {path}: {snippet}")
            except Exception as exc:
                last_err = exc
                self._reset_conn()
                if attempt + 1 < retries:
                    time.sleep(0.4 * (attempt + 1))
        assert last_err is not None
        raise last_err


def resolve_token() -> str:
    env_token = os.environ.get("GH_TOKEN") or os.environ.get("GITHUB_TOKEN")
    if env_token and env_token.strip():
        return env_token.strip()
    proc = subprocess.run(["gh", "auth", "token"], capture_output=True, text=True)
    if proc.returncode == 0 and proc.stdout.strip():
        return proc.stdout.strip()
    raise RuntimeError("Unable to obtain GitHub token from GH_TOKEN or `gh auth token`.")


def git_blob_sha1(raw: bytes) -> str:
    h = hashlib.sha1()
    h.update(f"blob {len(raw)}\0".encode("ascii"))
    h.update(raw)
    return h.hexdigest()


def collect_git_status_files(repo_root: pathlib.Path) -> tuple[list[str], list[str]]:
    """Returns (present_paths, deleted_paths) from `git status --porcelain`."""
    proc = subprocess.run(
        ["git", "-C", str(repo_root), "status", "--porcelain", "-uall"],
        capture_output=True,
        text=True,
        check=True,
    )
    present: list[str] = []
    deleted: list[str] = []
    for line in proc.stdout.splitlines():
        if len(line) < 4:
            continue
        code = line[:2]
        path_part = line[3:].strip().strip('"')
        if " -> " in path_part:
            path_part = path_part.split(" -> ", 1)[1].strip().strip('"')
        rel = path_part.replace("\\", "/")
        if rel in BLOCKED_EXACT_PATHS:
            continue
        if "D" in code:
            deleted.append(rel)
        else:
            full = repo_root / rel
            if full.is_file():
                present.append(rel)
    return sorted(set(present)), sorted(set(deleted))


def main() -> int:
    t0 = time.perf_counter()
    parser = argparse.ArgumentParser(description="Fast concurrent incremental GitHub pusher")
    parser.add_argument("--repo", default=DEFAULT_REPO)
    parser.add_argument("--branch", default=DEFAULT_BRANCH)
    parser.add_argument("--root", default=".")
    parser.add_argument("--message", "-m", required=True, help="Commit message")
    parser.add_argument("--files", nargs="*", default=None, help="Explicit relative file paths to push")
    parser.add_argument("--delete", nargs="*", default=[], help="Relative file paths to delete on remote")
    parser.add_argument("--all-changed", action="store_true", help="Auto-detect changed files from git status")
    parser.add_argument("--workers", type=int, default=8, help="Concurrent upload worker threads")
    parser.add_argument("--dry-run", action="store_true", help="Diff against remote without mutating GitHub")
    args = parser.parse_args()

    repo_root = pathlib.Path(args.root).resolve()
    target_files: list[str] = []
    delete_files: list[str] = [p.replace("\\", "/") for p in args.delete]

    if args.all_changed:
        present, deleted = collect_git_status_files(repo_root)
        target_files.extend(present)
        delete_files.extend(deleted)
    if args.files:
        target_files.extend(p.replace("\\", "/") for p in args.files)

    target_files = sorted(set(target_files))
    delete_files = sorted(set(delete_files) - set(target_files))

    if not target_files and not delete_files:
        print("No files specified. Use --files ... or --all-changed.")
        return 1

    for rel in target_files:
        if rel in BLOCKED_EXACT_PATHS:
            print(f"ERROR: blocked oversized fixture '{rel}' must not be uploaded directly.", file=sys.stderr)
            return 1
        full = repo_root / rel
        if not full.is_file():
            print(f"ERROR: file not found: {rel}", file=sys.stderr)
            return 1
        sz = full.stat().st_size
        if sz > MAX_FILE_BYTES:
            print(f"ERROR: file '{rel}' ({sz:,} bytes) exceeds 45 MB GitHub blob safety cap.", file=sys.stderr)
            return 1

    token = resolve_token()
    client = GitHubFastClient(token=token)

    ref = client.request("GET", f"/repos/{args.repo}/git/ref/heads/{args.branch}")
    parent_sha = ref["object"]["sha"]
    parent_commit = client.request("GET", f"/repos/{args.repo}/git/commits/{parent_sha}")
    base_tree_sha = parent_commit["tree"]["sha"]
    remote_tree = client.request("GET", f"/repos/{args.repo}/git/trees/{base_tree_sha}?recursive=1")
    remote_shas = {
        entry["path"]: entry["sha"]
        for entry in remote_tree.get("tree", [])
        if entry.get("type") == "blob"
    }

    to_upload: list[tuple[str, bytes, str]] = []
    skipped_unchanged: list[str] = []
    for rel in target_files:
        raw = (repo_root / rel).read_bytes()
        local_sha = git_blob_sha1(raw)
        if remote_shas.get(rel) == local_sha:
            skipped_unchanged.append(rel)
        else:
            mode = "100755" if rel.endswith(".sh") else "100644"
            to_upload.append((rel, raw, mode))

    valid_deletes = [rel for rel in delete_files if rel in remote_shas]

    print(
        f"Remote {args.repo}@{args.branch} head={parent_sha[:12]} | "
        f"upload={len(to_upload)} skip_unchanged={len(skipped_unchanged)} delete={len(valid_deletes)} "
        f"({time.perf_counter() - t0:.2f}s diff)"
    )
    for rel, raw, _ in to_upload:
        print(f"  + {rel} ({len(raw):,} bytes)")
    for rel in valid_deletes:
        print(f"  - {rel}")

    if not to_upload and not valid_deletes:
        print("Everything up-to-date with remote. Skipping empty commit.")
        return 0

    if args.dry_run:
        print(f"DRY-RUN finished in {time.perf_counter() - t0:.2f}s.")
        return 0

    tree_entries: list[dict] = []

    def upload_one(item: tuple[str, bytes, str]) -> dict:
        rel, raw, mode = item
        b64 = base64.b64encode(raw).decode("ascii")
        blob = client.request(
            "POST",
            f"/repos/{args.repo}/git/blobs",
            {"content": b64, "encoding": "base64"},
        )
        return {"path": rel, "mode": mode, "type": "blob", "sha": blob["sha"]}

    worker_count = max(1, min(args.workers, len(to_upload))) if to_upload else 1
    with ThreadPoolExecutor(max_workers=worker_count) as pool:
        futures = {pool.submit(upload_one, item): item[0] for item in to_upload}
        for fut in as_completed(futures):
            entry = fut.result()
            tree_entries.append(entry)
            print(f"  uploaded {entry['path']} -> {entry['sha'][:12]}")

    for rel in valid_deletes:
        tree_entries.append({"path": rel, "mode": "100644", "type": "blob", "sha": None})

    new_tree = client.request(
        "POST",
        f"/repos/{args.repo}/git/trees",
        {"base_tree": base_tree_sha, "tree": tree_entries},
    )
    new_commit = client.request(
        "POST",
        f"/repos/{args.repo}/git/commits",
        {
            "message": args.message,
            "tree": new_tree["sha"],
            "parents": [parent_sha],
        },
    )
    updated_ref = client.request(
        "PATCH",
        f"/repos/{args.repo}/git/refs/heads/{args.branch}",
        {"sha": new_commit["sha"], "force": False},
    )
    elapsed = time.perf_counter() - t0
    print(f"SUCCESS: pushed {new_commit['sha']} -> {updated_ref['ref']} in {elapsed:.2f}s")
    return 0


if __name__ == "__main__":
    sys.exit(main())
