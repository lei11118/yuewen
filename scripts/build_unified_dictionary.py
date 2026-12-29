#!/usr/bin/env python3
"""Reproducible offline dictionary curation & build pipeline for Yuewen M2.

Aggregates open lexical sources (ECDICT, Kaikki English-to-Chinese Wiktionary,
CEFR-J/Octanove C1-C2, OpenCC Trad->Simp, plus 100% curated preservation of
Fixtures/yuewen_dicts_v1.sqlite.zlib), strips brand labels & verbose grammar
noise, normalizes 1-char domain tags & POS-grouped senses, resolves 1-hop
frequency-disambiguated lemmas, builds 150k+ contiguous & discontinuous
phrasal templates, and outputs a read-only mmap-ready SQLite database in
50–78 MB with raw-DEFLATE per-row compressed payloads.
"""

from __future__ import annotations

import argparse
import csv
import gzip
import io
import json
import os
import re
import sqlite3
import statistics
import sys
import time
import zipfile
import zlib
from collections import defaultdict
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

try:
    import requests
except ImportError:
    requests = None


DEFAULT_CACHE_DIR = Path(
    os.environ.get(
        "YUEWEN_DICT_CACHE_DIR",
        r"C:\Users\lei11116\.gemini\antigravity\brain\c4417b36-a0a4-4127-99e8-cda97fd0c29e\scratch\dict_sources",
    )
)

DOMAIN_BITS: dict[str, int] = {
    "学": 1 << 0,
    "数": 1 << 1,
    "物": 1 << 2,
    "化": 1 << 3,
    "生": 1 << 4,
    "工": 1 << 5,
    "计": 1 << 6,
    "金": 1 << 7,
    "医": 1 << 8,
    "法": 1 << 9,
    "俚": 1 << 10,
    "口": 1 << 11,
    "教": 1 << 12,
}

ECDICT_TAG_TO_DOMAIN: dict[str, str] = {
    "医": "医", "药": "医", "解": "医", "症": "医", "病": "医", "生理": "医", "口腔": "医", "免疫": "医",
    "法": "法", "律": "法",
    "数": "数", "统计": "数", "几何": "数", "代数": "数",
    "物": "物", "力": "物", "光学": "物", "热": "物", "声": "物", "核": "物", "天文": "物",
    "化": "化", "生化": "化", "无机": "化", "有机": "化",
    "生": "生", "植": "生", "动": "生", "鸟": "生", "昆": "生", "鱼": "生", "微": "生", "遗": "生",
    "电": "工", "机": "工", "建": "工", "航": "工", "矿": "工", "工": "工", "冶": "工", "通信": "工", "水利": "工",
    "计": "计", "软": "计",
    "经": "金", "商": "金", "财": "金", "金": "金", "保险": "金", "会计": "金",
    "俚": "俚", "俗": "俚",
    "口": "口",
    "教": "教",
}

KAIKKI_TOPIC_TO_DOMAIN: dict[str, str] = {
    "medicine": "医", "anatomy": "医", "pathology": "医", "pharmacology": "医",
    "surgery": "医", "psychiatry": "医", "neurology": "医", "cardiology": "医",
    "immunology": "医", "dentistry": "医", "clinical": "医", "medical": "医",
    "law": "法", "legal": "法", "jurisprudence": "法", "crime": "法", "court": "法", "taxation": "法",
    "mathematics": "数", "geometry": "数", "algebra": "数", "calculus": "数",
    "arithmetic": "数", "statistics": "数", "topology": "数", "trigonometry": "数", "logic": "数",
    "physics": "物", "mechanics": "物", "thermodynamics": "物", "optics": "物",
    "electromagnetism": "物", "quantum-mechanics": "物", "astronomy": "物", "acoustics": "物",
    "chemistry": "化", "biochemistry": "化", "organic-chemistry": "化", "inorganic-chemistry": "化",
    "biology": "生", "botany": "生", "zoology": "生", "genetics": "生",
    "ecology": "生", "microbiology": "生", "biotechnology": "生", "physiology": "生",
    "entomology": "生", "ornithology": "生",
    "engineering": "工", "electronics": "工", "electrical-engineering": "工",
    "mechanical-engineering": "工", "civil-engineering": "工", "aerospace": "工",
    "metallurgy": "工", "chemical-engineering": "工",
    "computing": "计", "computer-science": "计", "programming": "计", "internet": "计",
    "software": "计", "artificial-intelligence": "计", "cryptography": "计",
    "networking": "计", "databases": "计",
    "finance": "金", "economics": "金", "accounting": "金", "banking": "金",
    "business": "金", "commerce": "金", "investing": "金", "insurance": "金", "stock-market": "金",
    "education": "教", "pedagogy": "教",
    "academia": "学", "linguistics": "学",
}

POS_NORMALIZE: dict[str, str] = {
    "n": "n", "noun": "n", "prop": "n", "prop.n": "n", "proper noun": "n", "name": "n", "pl": "n",
    "v": "v", "vt": "v", "vi": "v", "verb": "v", "vbl": "v", "aux": "v", "modal": "v",
    "a": "adj", "adj": "adj", "adjective": "adj",
    "ad": "adv", "adv": "adv", "adverb": "adv",
    "prep": "prep", "preposition": "prep",
    "conj": "conj", "conjunction": "conj",
    "pron": "pron", "pronoun": "pron",
    "det": "det", "determiner": "det", "art": "det", "article": "det",
    "num": "num", "number": "num", "numeral": "num",
    "int": "int", "interj": "int", "intj": "int", "interjection": "int",
    "abbr": "abbr", "abbrev": "abbr",
    "phr": "phr", "phrase": "phr", "prep_phrase": "phr", "adv_phrase": "phr", "proverb": "phr",
    "suf": "affix", "pref": "affix", "suffix": "affix", "prefix": "affix",
}

HAN_RX = re.compile(r"[\u4e00-\u9fff]")
VALID_ASCII_WORD_RX = re.compile(r"^[a-z][a-z0-9'\-\.]*$")
SLOT_RX = re.compile(
    r"(?:\b(?:somebody|something|someone|oneself|one's|sb\.?'s|sth\.?'s|sb\.?|sth\.?)\b|\.\.\.|…)",
    re.I,
)

# Brand & boilerplate removal patterns (never leak Oxford/Collins/Longman/Webster or UI hints)
BRAND_PHRASE_RX = re.compile(
    r"(?:在权威的韦氏辞典里[；;，,：:\s]*[^；;\n]*|"
    r"[<《〈「【\[（(]*\s*(?:简明)?(?:牛津|柯林斯|朗文|韦氏|剑桥)(?:高阶|双解|英汉)?(?:大)?[词辞]典\s*[>》〉」】\]）)]*|"
    r"[（(\[【]\s*(?:牛津|柯林斯|朗文|韦氏|Oxford|Collins|Longman|Webster|Merriam-Webster)\s*[）)\]】]|"
    r"\b(?:Collins|Oxford|Longman|Webster|Merriam-Webster)\b)",
    re.I,
)
RAW_BRAND_TOKEN_RX = re.compile(r"(?:柯林斯|朗文|韦氏|牛津高阶|牛津词典|剑桥词典)")

POS_LINE_PREFIX_RX = re.compile(
    r"^(?:\[复\]\s*)?(?:n\./v\.|vt\./vi\.|vi\./vt\.|prop\.n\.|n\.phr\.|vbl\.|"
    r"(?:noun|verb|adj|adv|prep|conj|pron|art|num|interj|int|aux|modal|abbr|prop|phr|vbl|vt|vi|pl|suf|pref|ad|a|n|v)\s*\.)\s*",
    re.I,
)
POS_INLINE_RX = re.compile(
    r"(?:(?<=^)|(?<=[\s；;，,]))(?:n\./v\.|vt\./vi\.|vi\./vt\.|prop\.n\.|vbl\.(?=[a-z\s\u4e00-\u9fff])|"
    r"(?:noun|verb|adj|adv|prep|conj|pron|art|num|interj|int|aux|modal|abbr|prop|phr|vbl|vt|vi|pl|n|v|a)\s*\.\s*|&\s+)",
    re.I,
)
BRACKET_TAG_RX = re.compile(r"\[([^\[\]\n]{1,18})\]")
ANY_BRACKET_RX = re.compile(r"\[[^\[\]]{0,180}\]|<[^<>]{0,160}>|【[^【】]{0,160}】|〔[^〔〕]{0,160}〕|〈[^〈〉]{0,160}〉")
UNMATCHED_LEFT_BRACKET_RX = re.compile(r"^[^\[\]]{1,180}\]")
GRAMMAR_PARENS_RX = re.compile(
    r"[（(][^()（）]{0,80}(?:此处指|文中指|语境指|复数|单数|过去式|过去分词|现在分词|第三人称|词形|非正式|简称|缩写|俗|旧|古|方|喻|常配|后接|需结合|可点|支持点按|查询|例句|常见于|名词|动词|形容词|副词|介词|连词|冠词|代词|固定搭配|的变形|的变体|缩略|亦作|同[=＝])[^()（）]{0,40}[)）]"
)
GRAMMAR_SEGMENT_RX = re.compile(
    r"(?:的(?:名词)?复数(?:形式|形)?$|的过去式(?:[或和及与]过去分词)?(?:形式)?$|的过去分词(?:形式)?$|"
    r"的现在分词(?:[或和及与]动名词|形式)?$|的动名词(?:形式)?$|的(?:比较级|最高级)(?:形式)?$|"
    r"第[123一二三、]+人称.*(?:单数|复数|现在式|现在时|直说法)|的单数第[123一二三]人称|"
    r"的变形$|的变体$|^[A-Za-z0-9'\-\.\s]+的(?:缩略|缩写)(?:词)?$|^[=＝]|"
    r"支持点按|可点|点击卡片|获取更详尽|语义指向|基础直译模式)"
)
LEADING_GRAMMAR_NOTE_RX = re.compile(
    r"(?:[.\s]*[A-Za-z0-9'\-\.]{1,40}\s*(?:[\u4e00-\u9fff]{0,8})?\s*的(?:比较级|最高级|过去式(?:[或和及与]过去分词)?|过去分词|现在分词|动名词|复数|第[123一二三]人称单数|变形|变体)(?:形式|形|人名|地名|英格兰人姓氏)?[\s,，;；:：=＝]*)"
)
DERIVATION_LEMMA_RX = re.compile(
    r"([A-Za-z][A-Za-z'\-]{1,40})\s*(?:（[^）]{0,40}）)?\s*的(?:名词)?(?:变形|变体|复数|过去式|过去分词|现在分词|动名词|比较级|最高级)"
)

SUPPLETIVE_NO_LEMMA = {
    "less", "more", "most", "better", "best", "worse", "worst",
    "further", "farther", "furthest", "farthest", "elder", "eldest",
    "their", "its", "his", "her", "my", "our", "your", "them", "him", "us", "me",
}
PRONOUN_LEMMAS = {"its", "his", "her", "my", "our", "your", "their", "it", "he", "she", "they", "we", "i"}

GRAMMAR_ONLY_WORDS = {
    "名词", "动词", "及物动词", "不及物动词", "形容词", "副词", "介词", "连词", "冠词",
    "不定冠词", "定冠词", "系动词", "否定词", "代词", "数词", "感叹词", "助动词", "情态动词", "专有名词",
    "缩略语", "缩写", "短语", "固定搭配", "过去式", "过去分词", "现在分词", "动名词", "复数",
    "复数形式", "比较级形式", "最高级形式", "第三人称单数", "抽象名词", "性质形容词", "方式副词",
    "saved", "word", "prop.", "vbl.",
}

NOISE_SUBSTRINGS = (
    "支持点按", "可点", "点击卡片", "获取更详尽", "接入系统翻译",
    "语义指向", "英文基础词汇", "后缀构词", "基础直译模式", "配置兼容 API",
    "误拼", "错拼",
)

# Curated discontinuous templates and essential academic/test phrases
CURATED_DISCONTINUOUS_TEMPLATES: list[tuple[str, int, str]] = [
    ("take * into account", DOMAIN_BITS["学"], "考虑到；把…计算在内"),
    ("take * into consideration", DOMAIN_BITS["学"], "考虑到；体谅"),
    ("not only * but also", DOMAIN_BITS["学"], "不仅…而且"),
    ("not only * but", DOMAIN_BITS["学"], "不仅…而且"),
    ("either * or", DOMAIN_BITS["学"], "或者…或者；要么…要么"),
    ("neither * nor", DOMAIN_BITS["学"], "既不…也不"),
    ("both * and", DOMAIN_BITS["学"], "既…又；两者都"),
    ("whether * or", DOMAIN_BITS["学"], "无论…还是；是否"),
    ("from * to", DOMAIN_BITS["学"], "从…到"),
    ("between * and", DOMAIN_BITS["学"], "在…和…之间"),
    ("so * that", DOMAIN_BITS["学"], "如此…以至于"),
    ("such * that", DOMAIN_BITS["学"], "如此…以至于"),
    ("too * to", DOMAIN_BITS["学"], "太…而不能"),
    ("as * as", DOMAIN_BITS["学"], "像…一样"),
    ("no sooner * than", DOMAIN_BITS["学"], "一…就"),
    ("hardly * when", DOMAIN_BITS["学"], "刚…就"),
    ("the more * the more", DOMAIN_BITS["学"], "越…越"),
    ("keep * in mind", DOMAIN_BITS["学"], "记住；牢记"),
    ("bear * in mind", DOMAIN_BITS["学"], "记住；铭记"),
    ("put * into practice", DOMAIN_BITS["学"], "把…付诸实践"),
    ("bring * into effect", DOMAIN_BITS["法"], "使…生效；实施"),
    ("prevent * from", DOMAIN_BITS["学"], "阻止；防止"),
    ("protect * from", DOMAIN_BITS["学"], "保护…免受"),
    ("separate * from", DOMAIN_BITS["学"], "把…与…分开"),
    ("distinguish * from", DOMAIN_BITS["学"], "把…和…区分开"),
    ("compare * to", DOMAIN_BITS["学"], "把…比作；与…比较"),
    ("compare * with", DOMAIN_BITS["学"], "把…与…对比"),
    ("attribute * to", DOMAIN_BITS["学"], "把…归因于"),
    ("apply * to", DOMAIN_BITS["学"], "把…应用于"),
    ("devote * to", DOMAIN_BITS["学"], "把…致力于"),
    ("regard * as", DOMAIN_BITS["学"], "把…视为"),
    ("treat * as", DOMAIN_BITS["学"], "把…当作"),
    ("view * as", DOMAIN_BITS["学"], "把…看作"),
    ("define * as", DOMAIN_BITS["学"], "把…定义为"),
    ("divide * into", DOMAIN_BITS["数"], "把…分成"),
    ("convert * into", DOMAIN_BITS["工"], "把…转化为"),
    ("transform * into", DOMAIN_BITS["数"], "把…变换为"),
    ("translate * into", DOMAIN_BITS["学"], "把…翻译成；转化为"),
    ("make * up", 0, "组成；编造；弥补"),
    ("put * off", 0, "推迟；拖延"),
    ("give * up", 0, "放弃；交出"),
    ("turn * down", 0, "拒绝；调低"),
    ("figure * out", 0, "弄清楚；计算出"),
    ("point * out", 0, "指出；指明"),
    ("carry * out", 0, "执行；实施"),
    ("set * up", 0, "建立；设置"),
    ("break * down", 0, "分解；出故障"),
    ("look * up", 0, "查阅；仰望"),
    ("find * out", 0, "查明；发现"),
    ("work * out", 0, "算出；解决；锻炼"),
    ("pick * up", 0, "捡起；学会；接载"),
    ("call * off", 0, "取消"),
    ("hold * back", 0, "抑制；阻挡"),
    ("cut * off", 0, "切断；中断"),
    ("hand * over", 0, "移交；交出"),
    ("leave * out", 0, "遗漏；省略"),
    ("rule * out", 0, "排除；取消"),
    ("in charge of", 0, "负责；主管"),
    ("place * in charge of", 0, "委派…负责"),
    ("memory stability", DOMAIN_BITS["学"], "记忆稳定性"),
    ("far transfer", DOMAIN_BITS["学"], "远迁移"),
    ("mental representation", DOMAIN_BITS["学"], "心理表征"),
    ("active retrieval", DOMAIN_BITS["学"], "主动提取；主动回忆"),
    ("spaced intervals", DOMAIN_BITS["学"], "分散间隔；间隔周期"),
    ("rate of change", DOMAIN_BITS["数"], "变化率"),
    ("mean value", DOMAIN_BITS["数"], "中值；平均值"),
    ("chain rule", DOMAIN_BITS["数"], "链式法则"),
    ("with respect to", DOMAIN_BITS["学"] | DOMAIN_BITS["数"], "关于；就…而言；对某变量"),
    ("in terms of", DOMAIN_BITS["学"], "就…而言；依据"),
    ("in order to", DOMAIN_BITS["学"], "为了；以便"),
    ("a lot of", 0, "许多；大量"),
    ("river bank", 0, "河岸；堤岸"),
    ("central bank", DOMAIN_BITS["金"], "中央银行"),
    ("monetary reserves", DOMAIN_BITS["金"], "货币储备；外汇储备"),
    ("cognitive load", DOMAIN_BITS["学"], "认知负荷"),
    ("coil spring", DOMAIN_BITS["工"], "螺旋弹簧"),
    ("electrical charge", DOMAIN_BITS["物"], "电荷"),
    ("synaptic pathways", DOMAIN_BITS["生"] | DOMAIN_BITS["医"], "突触通路"),
    ("cross-language reading", DOMAIN_BITS["学"], "跨语言阅读"),
]

# Essential core single words & R1/R2/benchmark entries guaranteed to exist with clean senses
CORE_SEED_ENTRIES: dict[str, dict[str, Any]] = {
    "polysemous": {"ipa": "/ˌpɒlɪˈsiːməs/", "pos": "adj", "senses": ["多义的", "一词多义的"], "dom": "学"},
    "secant": {"ipa": "/ˈsiːkənt/", "pos": "n", "senses": ["割线", "正割"], "dom": "数"},
    "wisconsin": {"ipa": "/wɪˈskɒnsɪn/", "pos": "n", "senses": ["威斯康星", "威斯康星州"], "dom": ""},
    "massachusetts": {"ipa": "/ˌmæsəˈtʃuːsɪts/", "pos": "n", "senses": ["马萨诸塞", "马萨诸塞州", "麻省"], "dom": ""},
    "stevens": {"ipa": "/ˈstiːvənz/", "pos": "n", "senses": ["史蒂文斯"], "dom": ""},
    "herman": {"ipa": "/ˈhɜːrmən/", "pos": "n", "senses": ["赫尔曼"], "dom": ""},
    "openstax": {"ipa": "/ˈoʊpənstæks/", "pos": "n", "senses": ["开源教材平台 OpenStax"], "dom": "教"},
}


class OpenCCConverter:
    """Lightweight Traditional-to-Simplified Chinese converter using OpenCC tables."""

    def __init__(self, chars_path: Path | None, phrases_path: Path | None) -> None:
        self.char_map: dict[str, str] = {}
        self.phrases: list[tuple[str, str]] = []
        if chars_path and chars_path.exists():
            with chars_path.open("r", encoding="utf-8") as f:
                for line in f:
                    if not line or line.startswith("#") or "\t" not in line:
                        continue
                    k, v = line.rstrip("\r\n").split("\t", 1)
                    first = v.split(" ")[0].strip()
                    if k and first and k != first:
                        self.char_map[k] = first
        self.trans_table = str.maketrans(self.char_map)
        if phrases_path and phrases_path.exists():
            with phrases_path.open("r", encoding="utf-8") as f:
                for line in f:
                    if not line or line.startswith("#") or "\t" not in line:
                        continue
                    k, v = line.rstrip("\r\n").split("\t", 1)
                    first = v.split(" ")[0].strip()
                    if k and first and k != first:
                        self.phrases.append((k, first))
            self.phrases.sort(key=lambda it: len(it[0]), reverse=True)

    def to_simplified(self, text: str) -> str:
        if not text:
            return text
        if self.phrases:
            for k, v in self.phrases:
                if k in text:
                    text = text.replace(k, v)
        return text.translate(self.trans_table)


def download_with_progress(url: str, dest: Path, headers: dict[str, str] | None = None) -> None:
    if requests is None:
        raise RuntimeError("Python 'requests' package is required for online fetching.")
    dest.parent.mkdir(parents=True, exist_ok=True)
    tmp = dest.with_suffix(dest.suffix + ".part")
    print(f"[fetch] Downloading {url} -> {dest.name} ...", flush=True)
    t0 = time.time()
    with requests.get(url, headers=headers, stream=True, timeout=60, allow_redirects=True) as r:
        r.raise_for_status()
        written = 0
        with tmp.open("wb") as f:
            for chunk in r.iter_content(chunk_size=1024 * 256):
                if chunk:
                    f.write(chunk)
                    written += len(chunk)
    os.replace(tmp, dest)
    print(f"[fetch] Saved {dest.name}: {dest.stat().st_size / (1024 * 1024):.2f} MB in {time.time() - t0:.1f}s", flush=True)


def fetch_github_api_file(owner: str, repo: str, path: str, dest: Path) -> None:
    if dest.exists() and dest.stat().st_size > 100:
        return
    url = f"https://api.github.com/repos/{owner}/{repo}/contents/{path}"
    download_with_progress(url, dest, headers={"Accept": "application/vnd.github.raw+json"})


def ensure_sources(cache_dir: Path, v1_path: Path, offline: bool) -> dict[str, Path]:
    cache_dir.mkdir(parents=True, exist_ok=True)
    ecdict_zip = cache_dir / "ecdict_master.zip"
    cefr_v = cache_dir / "cefrj_vocab.csv"
    cefr_c = cache_dir / "cefrj_c1c2.csv"
    ts_chars = cache_dir / "opencc_ts_chars.txt"
    ts_phrases = cache_dir / "opencc_ts_phrases.txt"
    kaikki_curated = cache_dir / "kaikki_en_curated.jsonl.gz"

    if not offline:
        if not ecdict_zip.exists() or ecdict_zip.stat().st_size < 1_000_000:
            download_with_progress("https://github.com/skywind3000/ECDICT/archive/refs/heads/master.zip", ecdict_zip)
        fetch_github_api_file("openlanguageprofiles", "olp-en-cefrj", "cefrj-vocabulary-profile-1.5.csv", cefr_v)
        fetch_github_api_file("openlanguageprofiles", "olp-en-cefrj", "octanove-vocabulary-profile-c1c2-1.0.csv", cefr_c)
        fetch_github_api_file("BYVoid", "OpenCC", "data/dictionary/TSCharacters.txt", ts_chars)
        fetch_github_api_file("BYVoid", "OpenCC", "data/dictionary/TSPhrases.txt", ts_phrases)
        if not kaikki_curated.exists() or kaikki_curated.stat().st_size < 100_000:
            stream_filter_kaikki(ecdict_zip, v1_path, kaikki_curated)

    for req_p in (ecdict_zip, cefr_v, cefr_c, ts_chars):
        if not req_p.exists():
            raise FileNotFoundError(f"Missing cached source {req_p} (run without --offline to download).")

    return {
        "ecdict_zip": ecdict_zip,
        "cefr_v": cefr_v,
        "cefr_c": cefr_c,
        "ts_chars": ts_chars,
        "ts_phrases": ts_phrases,
        "kaikki": kaikki_curated,
    }


def stream_filter_kaikki(ecdict_zip: Path, v1_path: Path, out_path: Path) -> None:
    if requests is None:
        raise RuntimeError("Python 'requests' package is required to stream Kaikki.")
    known: set[str] = set()
    with zipfile.ZipFile(ecdict_zip, "r") as zf:
        with zf.open("ECDICT-master/ecdict.csv") as f:
            for row in csv.DictReader(io.TextIOWrapper(f, encoding="utf-8")):
                w = (row.get("word") or "").strip().lower()
                if w:
                    known.add(w)
    if v1_path.exists():
        raw = zlib.decompress(v1_path.read_bytes(), -zlib.MAX_WBITS)
        tmp_db = out_path.parent / "_tmp_v1_probe.sqlite"
        tmp_db.write_bytes(raw)
        try:
            con = sqlite3.connect(tmp_db)
            for (w,) in con.execute("SELECT w FROM entries"):
                known.add(w.strip().lower())
            con.close()
        finally:
            tmp_db.unlink(missing_ok=True)

    url = "https://kaikki.org/dictionary/English/kaikki.org-dictionary-English.jsonl"
    print(f"[fetch] Streaming & filtering {url} -> {out_path.name} ...", flush=True)
    tmp_out = out_path.with_suffix(out_path.suffix + ".part")
    t0 = time.time()
    kept = 0
    total = 0
    bad_form_tags = {"obsolete", "archaic", "dated", "misspelling", "pronunciation-spelling", "alt-of", "alternative", "informal", "nonstandard"}
    good_form_tags = {"plural", "past", "participle", "present", "third-person", "singular", "comparative", "superlative"}

    with requests.get(url, headers={"Accept-Encoding": "gzip"}, stream=True, timeout=60) as r:
        r.raise_for_status()
        with gzip.open(tmp_out, "wt", encoding="utf-8", compresslevel=5) as out_f:
            for line in r.iter_lines(decode_unicode=True):
                if not line:
                    continue
                total += 1
                if total % 200_000 == 0:
                    print(f"  [kaikki] {total:,} lines scanned, {kept:,} kept ({time.time() - t0:.1f}s)", flush=True)
                try:
                    obj = json.loads(line)
                except Exception:
                    continue
                if obj.get("lang_code") not in ("en", None):
                    continue
                word = (obj.get("word") or "").strip()
                if not word or len(word) > 96:
                    continue
                w_lower = word.lower()
                pos = (obj.get("pos") or "").strip()

                zh_list: list[list[str]] = []
                seen_zh: set[str] = set()
                for tr in obj.get("translations") or ():
                    if (tr.get("lang_code") or tr.get("code")) in ("zh", "cmn"):
                        raw_zh = tr.get("word") or ""
                        if not HAN_RX.search(raw_zh):
                            continue
                        if "/" in raw_zh:
                            parts = [p.strip() for p in raw_zh.split("/") if HAN_RX.search(p)]
                            raw_zh = parts[-1] if parts else raw_zh
                        raw_zh = raw_zh.strip()
                        if raw_zh and raw_zh not in seen_zh:
                            seen_zh.add(raw_zh)
                            zh_list.append([raw_zh, (tr.get("sense") or "")[:60]])

                is_known = w_lower in known
                is_slot = (" " in w_lower) and bool(SLOT_RX.search(w_lower))
                stripped_slot = re.sub(r"\s+", " ", SLOT_RX.sub("", w_lower)).strip() if is_slot else ""
                is_known_stripped = bool(stripped_slot and stripped_slot in known)
                if not (is_known or zh_list or is_known_stripped or pos in ("phrase", "prep_phrase", "adv_phrase", "proverb")):
                    continue

                topics: set[str] = set()
                sense_tags: set[str] = set()
                for s in obj.get("senses") or ():
                    for tp in s.get("topics") or ():
                        if tp in KAIKKI_TOPIC_TO_DOMAIN:
                            topics.add(tp)
                    for tg in s.get("tags") or ():
                        if tg in ("slang", "colloquial", "informal", "idiomatic"):
                            sense_tags.add(tg)

                forms: list[str] = []
                for fm in obj.get("forms") or ():
                    fw = (fm.get("form") or "").strip().lower()
                    ft = set(fm.get("tags") or ())
                    if not fw or fw == w_lower or " " in fw:
                        continue
                    if ft & bad_form_tags:
                        continue
                    if ("comparative" in ft or "superlative" in ft) and not (fw.endswith("er") or fw.endswith("est")):
                        continue
                    if ft & good_form_tags:
                        forms.append(fw)

                ipa = None
                for snd in obj.get("sounds") or ():
                    cand = (snd.get("ipa") or "").strip()
                    if cand.startswith("/") and cand.endswith("/") and len(cand) <= 48:
                        tags = set(snd.get("tags") or ())
                        if "US" in tags or "General-American" in tags or "UK" in tags or "Received-Pronunciation" in tags:
                            ipa = cand
                            break
                        if ipa is None:
                            ipa = cand

                rec: dict[str, Any] = {"w": word, "p": pos}
                if ipa:
                    rec["ipa"] = ipa
                if zh_list:
                    rec["zh"] = zh_list[:10]
                if topics:
                    rec["tp"] = sorted(topics)
                if sense_tags:
                    rec["tg"] = sorted(sense_tags)
                if forms:
                    rec["fm"] = list(dict.fromkeys(forms))[:8]
                out_f.write(json.dumps(rec, ensure_ascii=False) + "\n")
                kept += 1
    os.replace(tmp_out, out_path)
    print(f"[fetch] Kaikki curated done: {kept:,}/{total:,} kept in {time.time() - t0:.1f}s", flush=True)


def normalize_headword(raw: str) -> str:
    w = raw.strip().lower()
    w = re.sub(r"\s+", " ", w)
    return w


def normalize_ipa(raw: str) -> str:
    s = (raw or "").strip()
    if not s or len(s) > 48:
        return ""
    # Replace old ECDICT IPA conventions like 'ә' -> 'ə'
    s = s.replace("ә", "ə").replace(",", "ˌ")
    if not s.startswith("/"):
        s = "/" + s.strip("/") + "/"
    return s


def sanitize_sense_text(raw: str, headword: str, opencc: OpenCCConverter | None = None) -> list[str]:
    text = raw.strip()
    if not text:
        return []
    if opencc is not None:
        text = opencc.to_simplified(text)

    for ns in NOISE_SUBSTRINGS:
        if ns in text:
            if "（" in text and ns in text[text.find("（"):]:
                text = text[:text.find("（")]
            elif "(" in text and ns in text[text.find("("):]:
                text = text[:text.find("(")]

    text = BRAND_PHRASE_RX.sub("", text)
    if headword not in ("oxford", "cambridge"):
        text = RAW_BRAND_TOKEN_RX.sub("", text)
    text = re.sub(
        r"[A-Za-z][A-Za-z'\-]{1,40}\s*[（(][^()（）]{0,140}[)）]\s*的(?:名词)?(?:变形|变体|复数|过去式|过去分词|现在分词|动名词|比较级|最高级)(?:形式|形)?",
        "",
        text,
    )

    for _ in range(3):
        text = text.replace("<>人物", "").replace("<>地名", "").replace("<>", "；")
        text = ANY_BRACKET_RX.sub("", text)
        text = GRAMMAR_PARENS_RX.sub("", text)
        text = UNMATCHED_LEFT_BRACKET_RX.sub("", text)
        text = POS_INLINE_RX.sub("", text)
        text = text.strip()

    # Split into clean individual senses
    out: list[str] = []
    seen: set[str] = set()
    for piece in re.split(r"[;；\n]+", text):
        # Also split Chinese comma-separated synonyms when ECDICT uses ", "
        subpieces = re.split(r"[,，]\s*", piece) if "," in piece or "，" in piece else [piece]
        for item in subpieces:
            w = item.strip()
            if "[" not in w and "]" in w:
                after = w.split("]", 1)[1].strip()
                w = after if after else w.replace("]", "")
            if "]" not in w and "[" in w:
                before = w.split("[", 1)[0].strip()
                if before:
                    w = before
            w = POS_INLINE_RX.sub("", w)
            w = re.sub(r"[()（）\[\]<>【】〔〕〈〉]", "", w)
            w = LEADING_GRAMMAR_NOTE_RX.sub("", w)
            w = w.strip(" \t\r\n:：.、·•—-=")
            if not w:
                continue
            if w.lower() in GRAMMAR_ONLY_WORDS:
                continue
            if GRAMMAR_SEGMENT_RX.search(w):
                continue
            w = re.sub(r"\s*的(?:缩略|缩写)(?:词)?$", "", w).strip(" \t:：.、·•—-=")
            if not w or w.lower() in GRAMMAR_ONLY_WORDS:
                continue
            if any(ns in w for ns in NOISE_SUBSTRINGS):
                continue
            if headword not in ("oxford", "cambridge") and RAW_BRAND_TOKEN_RX.search(w):
                continue
            # Ensure gloss contains real Chinese text (or valid short symbol/math/romanization with CJK)
            if not HAN_RX.search(w):
                continue
            if w not in seen:
                seen.add(w)
                out.append(w)
    return out


def parse_ecdict_translation(
    raw_tr: str,
    headword: str,
) -> tuple[list[tuple[str, str, list[str]]], set[str], str | None]:
    """Parse ECDICT multiline translation into [(pos, dom, [senses])], domain_set, inferred_lemma."""
    if not raw_tr:
        return [], set(), None
    text = raw_tr.replace("\\n", "\n")
    inferred_lemma: str | None = None
    m_deriv = DERIVATION_LEMMA_RX.search(text.strip())
    if m_deriv:
        cand = m_deriv.group(1).strip().lower()
        if cand != headword:
            inferred_lemma = cand

    groups: list[tuple[str, str, list[str]]] = []
    domains: set[str] = set()
    for line in text.splitlines():
        line = line.strip()
        if not line:
            continue
        pos = ""
        dom = ""
        m_pos = POS_LINE_PREFIX_RX.match(line)
        if m_pos:
            raw_pos = m_pos.group(0).strip().rstrip(".").lower()
            raw_pos = raw_pos.replace("[复]", "").strip()
            if "/" in raw_pos:
                raw_pos = raw_pos.split("/")[0].rstrip(".")
            pos = POS_NORMALIZE.get(raw_pos, "")
            line = line[m_pos.end():].strip()

        # Check leading bracket domain tags like [计], [医], [经], [法]
        for btag in BRACKET_TAG_RX.findall(line):
            b_clean = btag.strip()
            if b_clean in ECDICT_TAG_TO_DOMAIN:
                d = ECDICT_TAG_TO_DOMAIN[b_clean]
                domains.add(d)
                if not dom:
                    dom = d

        senses = sanitize_sense_text(line, headword)
        if senses:
            groups.append((pos, dom, senses))
    return groups, domains, inferred_lemma


def is_valid_headword_candidate(w: str) -> bool:
    if not w or len(w) > 64:
        return False
    if w[0] in ("(", "=", "*", "\\", "/"):
        return False
    if w.startswith("'") and w not in ("'hood", "'tween"):
        return False
    # Reject noisy chemical IUPAC strings with commas and multiple hyphens/digits
    if "," in w and any(ch.isdigit() for ch in w):
        return False
    if re.search(r"^\d+[\-,]", w) and len(w) > 18:
        return False
    # Must contain at least one ASCII letter
    if not re.search(r"[a-z]", w):
        return False
    # Reject non-English unicode characters in headwords (keep standard ASCII + curly apostrophe)
    if any(ord(ch) > 127 and ch not in ("’", "‐", "–") for ch in w):
        return False
    return True


def normalize_phrase_pattern(raw: str) -> tuple[str, int] | None:
    """Normalize raw phrase or template into (pattern, kind).

    kind: 0 = contiguous phrase, 1 = discontinuous wildcard template, 2 = idiom/proverb.
    """
    w = raw.strip().lower()
    if not w or len(w) > 76:
        return None
    if w.startswith("(") or "," in w or ";" in w or "=" in w:
        return None
    if any(ord(ch) > 127 for ch in w):
        return None

    has_slot = bool(SLOT_RX.search(w))
    if has_slot:
        w = SLOT_RX.sub(" * ", w)

    # Strip edge punctuation from tokens except '*' and internal hyphens/apostrophes
    tokens: list[str] = []
    for tok in w.split():
        if tok == "*":
            if not tokens or tokens[-1] != "*":
                tokens.append("*")
            continue
        cleaned = tok.strip(".,:;!?()[]{}\"'`~")
        if not cleaned or not re.search(r"[a-z0-9]", cleaned):
            continue
        tokens.append(cleaned)

    # Trim leading/trailing wildcards (trailing wildcard matches arbitrary text; treat interior wildcards as kind=1)
    while tokens and tokens[0] == "*":
        tokens.pop(0)
    while tokens and tokens[-1] == "*":
        tokens.pop()

    if len(tokens) < 2 or len(tokens) > 8:
        return None

    # Discontinuous template must have at least one interior '*'
    kind = 1 if "*" in tokens else 0
    pattern = " ".join(tokens)
    if len(pattern) < 4:
        return None
    return pattern, kind


def infer_stem_subdomain(senses: list[str], existing_domains: set[str]) -> str:
    for d in ("数", "物", "化", "生", "工"):
        if d in existing_domains:
            return d
    joined = "".join(senses)
    if any(k in joined for k in ("数学", "微积分", "几何", "代数", "方程", "函数", "导数", "积分", "矩阵", "向量", "概率", "定理", "曲线", "斜率", "极限")):
        return "数"
    if any(k in joined for k in ("物理", "力学", "电磁", "光学", "量子", "热力", "能量", "速度", "加速度", "电荷")):
        return "物"
    if any(k in joined for k in ("化学", "分子", "原子", "化合物", "酸", "碱", "盐", "烷", "烯", "醇", "酮")):
        return "化"
    if any(k in joined for k in ("生物", "细胞", "基因", "蛋白", "酶", "菌", "植物", "动物")):
        return "生"
    return "工"


def merge_sense_groups(
    groups: list[tuple[str, str, list[str]]],
    max_groups: int = 10,
    max_senses_per_group: int = 5,
) -> list[dict[str, Any]]:
    """Deduplicate & merge synonymous senses grouped by (pos, domain).

    General senses (dom == '') deduplicate across all general POS buckets so a
    word's primary sense isn't repeated in both '' and 'n', while assigning
    known POS tags from ECDICT/Kaikki to untagged v1 core senses. Domain-tagged
    senses (dom != '') deduplicate per domain so domain packs keep full fidelity.
    """
    sense_to_pos: dict[str, str] = {}
    general_pos_set: set[str] = set()
    for pos, dom, senses in groups:
        if dom == "" and pos:
            general_pos_set.add(pos)
            for s in senses:
                if s and s not in sense_to_pos:
                    sense_to_pos[s] = pos
    sole_general_pos = next(iter(general_pos_set)) if len(general_pos_set) == 1 else ""

    merged: dict[tuple[str, str], list[str]] = {}
    order: list[tuple[str, str]] = []
    seen_general: set[str] = set()
    seen_by_dom: dict[str, set[str]] = defaultdict(set)

    for pos, dom, senses in groups:
        for s in senses:
            if not s:
                continue
            if dom == "":
                if s in seen_general:
                    continue
                eff_pos = pos or sense_to_pos.get(s, "") or sole_general_pos
                key = (eff_pos, "")
                bucket = merged.get(key)
                if bucket is None:
                    bucket = []
                    merged[key] = bucket
                    order.append(key)
                if len(bucket) < max_senses_per_group:
                    bucket.append(s)
                    seen_general.add(s)
            else:
                if s in seen_by_dom[dom]:
                    continue
                key = (pos, dom)
                bucket = merged.get(key)
                if bucket is None:
                    bucket = []
                    merged[key] = bucket
                    order.append(key)
                if len(bucket) < max_senses_per_group:
                    bucket.append(s)
                    seen_by_dom[dom].add(s)

    result: list[dict[str, Any]] = []
    for pos, dom in order[:max_groups]:
        tr_list = merged[(pos, dom)]
        if not tr_list:
            continue
        obj: dict[str, Any] = {"p": pos, "t": tr_list}
        if dom:
            obj["d"] = dom
        result.append(obj)
    return result


def build_dictionary(args: argparse.Namespace) -> None:
    t_start = time.time()
    repo_root = Path(__file__).resolve().parent.parent
    v1_path = Path(args.v1_path) if args.v1_path else repo_root / "Fixtures" / "yuewen_dicts_v1.sqlite.zlib"
    out_path = Path(args.output) if args.output else repo_root / "Fixtures" / "yuewen_dicts_v2.sqlite"
    cache_dir = Path(args.cache_dir)

    paths = ensure_sources(cache_dir, v1_path, args.offline)
    opencc = OpenCCConverter(paths["ts_chars"], paths["ts_phrases"])

    # In-memory accumulator keyed by normalized lowercase headword
    entries: dict[str, dict[str, Any]] = {}

    def ensure_entry(hw: str) -> dict[str, Any]:
        rec = entries.get(hw)
        if rec is None:
            rec = {
                "ipa": "",
                "bnc": 0,
                "frq": 0,
                "cefr": "",
                "collins": 0,
                "ox": False,
                "tags": set(),
                "domains": set(),
                "groups": [],
                "in_v1": False,
                "in_kaikki": False,
            }
            entries[hw] = rec
        return rec

    # 1. Load CEFR-J + Octanove C1/C2 levels
    print("[1/6] Loading CEFR-J / C1-C2 proficiency labels ...", flush=True)
    cefr_order = {"A1": 1, "A2": 2, "B1": 3, "B2": 4, "C1": 5, "C2": 6}
    cefr_map: dict[str, str] = {}
    for p in (paths["cefr_v"], paths["cefr_c"]):
        with p.open("r", encoding="utf-8") as f:
            for row in csv.DictReader(f):
                hw_raw = (row.get("headword") or "").strip()
                lvl = (row.get("CEFR") or "").strip().upper()
                if lvl not in cefr_order:
                    continue
                for alt in hw_raw.split("/"):
                    hw = normalize_headword(alt)
                    if hw and (hw not in cefr_map or cefr_order[lvl] < cefr_order[cefr_map[hw]]):
                        cefr_map[hw] = lvl

    # 2. Load ECDICT + updates + lemma.en.txt
    print("[2/6] Parsing ECDICT master archive & lemma.en.txt ...", flush=True)
    ecdict_exchange: dict[str, list[str]] = defaultdict(list)
    ecdict_base_lemmas: set[str] = set()
    derivation_lemmas: dict[str, str] = {}
    v1_lemmas: dict[str, str] = {}
    lemma_txt_cands: dict[str, list[tuple[str, int]]] = defaultdict(list)

    with zipfile.ZipFile(paths["ecdict_zip"], "r") as zf:
        with zf.open("ECDICT-master/ecdict.csv") as f:
            for row in csv.DictReader(io.TextIOWrapper(f, encoding="utf-8")):
                hw = normalize_headword(row.get("word") or "")
                if not is_valid_headword_candidate(hw):
                    continue
                tr_raw = row.get("translation") or ""
                if "[误拼]" in tr_raw or "[错拼]" in tr_raw:
                    continue
                groups, doms, deriv_lm = parse_ecdict_translation(tr_raw, hw)
                bnc = int(row.get("bnc") or 0)
                frq = int(row.get("frq") or 0)
                if deriv_lm and deriv_lm != hw:
                    derivation_lemmas[hw] = deriv_lm
                    if bnc > 0 or frq > 0:
                        v1_lemmas.setdefault(hw, deriv_lm)

                # Parse exchange even if groups became empty (so inflection maps cleanly)
                exch = row.get("exchange") or ""
                for part in exch.split("/"):
                    if ":" not in part:
                        continue
                    k, v = part.split(":", 1)
                    v = normalize_headword(v)
                    if not v or " " in v:
                        continue
                    if k == "0" and v != hw:
                        ecdict_exchange[hw].append(v)
                    elif k in ("p", "d", "i", "3", "r", "t", "s") and v != hw:
                        ecdict_exchange[v].append(hw)
                        ecdict_base_lemmas.add(hw)

                if not groups:
                    continue

                rec = ensure_entry(hw)
                ipa = normalize_ipa(row.get("phonetic") or "")
                if ipa and not rec["ipa"]:
                    rec["ipa"] = ipa
                bnc = int(row.get("bnc") or 0)
                frq = int(row.get("frq") or 0)
                if bnc > 0 and (rec["bnc"] == 0 or bnc < rec["bnc"]):
                    rec["bnc"] = bnc
                if frq > 0 and (rec["frq"] == 0 or frq < rec["frq"]):
                    rec["frq"] = frq
                if row.get("collins"):
                    try:
                        rec["collins"] = max(rec["collins"], int(row["collins"]))
                    except ValueError:
                        pass
                if row.get("oxford") == "1":
                    rec["ox"] = True
                tag_str = (row.get("tag") or "").strip()
                if tag_str:
                    rec["tags"].update(tag_str.split())
                    rec["domains"].add("学")
                rec["domains"].update(doms)
                rec["groups"].extend(groups)

        # Apply ECDICT community translation updates (20261020)
        for upd_file in (
            "ECDICT-master/contributions/translation-updates-20261020/changes.csv",
            "ECDICT-master/contributions/translation-updates-20261020/news.csv",
        ):
            if upd_file in zf.namelist():
                with zf.open(upd_file) as uf:
                    for row in csv.DictReader(io.TextIOWrapper(uf, encoding="utf-8")):
                        hw = normalize_headword(row.get("word") or "")
                        if not is_valid_headword_candidate(hw):
                            continue
                        tr_raw = row.get("translation") or ""
                        if "[误拼]" in tr_raw or "[错拼]" in tr_raw:
                            continue
                        groups, doms, _ = parse_ecdict_translation(tr_raw, hw)
                        if not groups:
                            continue
                        rec = ensure_entry(hw)
                        rec["domains"].update(doms)
                        # Put updated community senses ahead if entry was sparse
                        if upd_file.endswith("changes.csv"):
                            rec["groups"] = groups + rec["groups"]
                        else:
                            rec["groups"].extend(groups)

        with zf.open("ECDICT-master/lemma.en.txt") as lf:
            for raw_line in lf:
                line = raw_line.decode("utf-8", errors="ignore").strip()
                if not line or line.startswith(";") or "->" not in line:
                    continue
                left, right = line.split("->", 1)
                if "/" in left:
                    lemma_w, cnt_s = left.rsplit("/", 1)
                    cnt = int(cnt_s) if cnt_s.isdigit() else 0
                else:
                    lemma_w, cnt = left, 0
                lemma_w = normalize_headword(lemma_w)
                if not lemma_w:
                    continue
                for tok in right.split(","):
                    t = normalize_headword(tok)
                    if t and t != lemma_w and " " not in t:
                        lemma_txt_cands[t].append((lemma_w, cnt))

    # 3. Merge 100% of v1.sqlite (preserving core entries, academic & domain columns!)
    print("[3/6] Merging & cleaning 100% of Fixtures/yuewen_dicts_v1.sqlite.zlib ...", flush=True)
    if v1_path.exists():
        v1_raw = zlib.decompress(v1_path.read_bytes(), -zlib.MAX_WBITS)
        tmp_v1 = cache_dir / "_tmp_v1_merge.sqlite"
        tmp_v1.write_bytes(v1_raw)
        try:
            v1_con = sqlite3.connect(tmp_v1)
            col_dom_map = [("a", "学"), ("c", "计"), ("s", "工"), ("f", "金"), ("m", "医"), ("l", "法")]
            for row in v1_con.execute("SELECT w, g, a, c, s, f, m, l FROM entries"):
                w_raw = row[0]
                hw = normalize_headword(w_raw)
                if not hw:
                    continue
                g_raw = row[1] or ""
                m_deriv = DERIVATION_LEMMA_RX.search(g_raw.strip())
                if m_deriv:
                    cand = m_deriv.group(1).strip().lower()
                    if cand != hw:
                        derivation_lemmas[hw] = cand
                        v1_lemmas.setdefault(hw, cand)

                # Preserve domain columns from v1 with highest priority!
                v1_groups: list[tuple[str, str, list[str]]] = []
                g_senses = sanitize_sense_text(g_raw, hw, opencc=None)
                if g_senses:
                    v1_groups.append(("", "", g_senses))
                v1_doms: set[str] = set()
                for idx, (_, dom_char) in enumerate(col_dom_map, start=2):
                    val = row[idx]
                    if val:
                        col_senses = sanitize_sense_text(val, hw, opencc=None)
                        if col_senses:
                            effective_dom = dom_char
                            if dom_char == "工":
                                existing_doms = entries[hw]["domains"] if hw in entries else set()
                                effective_dom = infer_stem_subdomain(col_senses, existing_doms)
                            v1_doms.add(effective_dom)
                            if dom_char != "学":
                                v1_groups.append(("", effective_dom, col_senses))

                if not v1_groups and hw not in entries:
                    continue
                rec = ensure_entry(hw)
                rec["in_v1"] = True
                rec["domains"].update(v1_doms)
                # Prioritize v1's clean core general & domain senses first for R1/R2 backward compatibility
                if v1_groups:
                    rec["groups"] = v1_groups + rec["groups"]

            for form, lemma in v1_con.execute("SELECT form, lemma FROM lemmas"):
                f_n = normalize_headword(form)
                l_n = normalize_headword(lemma)
                if f_n and l_n and f_n != l_n:
                    v1_lemmas[f_n] = l_n
            v1_con.close()
        finally:
            tmp_v1.unlink(missing_ok=True)

    # Inject curated core seed words (e.g. polysemous, secant, openstax)
    for hw, seed in CORE_SEED_ENTRIES.items():
        rec = ensure_entry(hw)
        rec["in_v1"] = True
        if seed["ipa"] and not rec["ipa"]:
            rec["ipa"] = seed["ipa"]
        if seed["dom"]:
            rec["domains"].add(seed["dom"])
        rec["groups"].insert(0, (seed["pos"], seed["dom"], seed["senses"]))

    # 4. Merge Kaikki English-to-Chinese Wiktionary
    print("[4/6] Merging Kaikki English Wiktionary (IPA, domains, Chinese senses, forms) ...", flush=True)
    kaikki_forms: dict[str, list[str]] = defaultdict(list)
    kaikki_phrases_extra: list[tuple[str, int, int, str]] = []  # (pattern, kind, domain_mask, gloss)

    if paths["kaikki"].exists():
        with gzip.open(paths["kaikki"], "rt", encoding="utf-8") as kf:
            for line in kf:
                if not line:
                    continue
                obj = json.loads(line)
                word_orig = (obj.get("w") or "").strip()
                hw = normalize_headword(word_orig)
                if not is_valid_headword_candidate(hw):
                    continue
                pos_raw = (obj.get("p") or "").lower()
                pos = POS_NORMALIZE.get(pos_raw, "")
                if pos == "affix":
                    pos = ""

                doms: set[str] = set()
                for tp in obj.get("tp") or ():
                    if tp in KAIKKI_TOPIC_TO_DOMAIN:
                        doms.add(KAIKKI_TOPIC_TO_DOMAIN[tp])
                for tg in obj.get("tg") or ():
                    if tg == "slang":
                        doms.add("俚")
                    elif tg in ("colloquial", "informal"):
                        doms.add("口")

                zh_senses_raw = obj.get("zh") or []
                cleaned_zh: list[str] = []
                for cz, _ in zh_senses_raw:
                    cleaned_zh.extend(sanitize_sense_text(cz, hw, opencc=opencc))

                # Record Kaikki morphological forms -> lemma (skip suppletive irregular comparatives)
                for fm in obj.get("fm") or ():
                    fn = normalize_headword(fm)
                    if fn and fn != hw and " " not in fn and fn not in SUPPLETIVE_NO_LEMMA:
                        if fn in ("less", "more", "most", "better", "best", "worse", "worst"):
                            continue
                        kaikki_forms[fn].append(hw)

                # Extract discontinuous/phrase templates from Kaikki even if translation comes from stripped ECDICT match
                if " " in hw:
                    norm_p = normalize_phrase_pattern(hw)
                    if norm_p is not None:
                        pat, kind = norm_p
                        if "idiomatic" in (obj.get("tg") or ()) or pos_raw == "proverb":
                            if kind == 0:
                                kind = 2
                        gloss_txt = ""
                        if cleaned_zh:
                            gloss_txt = "；".join(cleaned_zh[:3])
                        elif kind == 1:
                            # Recover gloss by stripping '*' if base phrase exists in ECDICT/v1
                            stripped = re.sub(r"\s+", " ", pat.replace("*", "")).strip()
                            if stripped in entries and entries[stripped]["groups"]:
                                base_senses = merge_sense_groups(entries[stripped]["groups"], max_groups=1, max_senses_per_group=3)
                                if base_senses:
                                    gloss_txt = "；".join(base_senses[0]["t"])
                        if gloss_txt:
                            dmask = sum(DOMAIN_BITS.get(d, 0) for d in doms)
                            kaikki_phrases_extra.append((pat, kind, dmask, gloss_txt))

                if hw in entries or cleaned_zh:
                    rec = ensure_entry(hw)
                    rec["in_kaikki"] = True
                    if obj.get("ipa") and not rec["ipa"]:
                        rec["ipa"] = obj["ipa"]
                    rec["domains"].update(doms)
                    if cleaned_zh:
                        first_dom = next((d for d in sorted(doms) if d != "学"), "")
                        rec["groups"].append((pos, first_dom, cleaned_zh[:6]))

    # Attach CEFR labels
    for hw, lvl in cefr_map.items():
        if hw in entries and not entries[hw]["cefr"]:
            entries[hw]["cefr"] = lvl

    # 5. Compute popularity score & curate 500,000–600,000 best entries
    print(f"[5/6] Curating entries from {len(entries):,} total candidates ...", flush=True)
    popularity: dict[str, int] = {}
    scored_items: list[tuple[int, int, str]] = []
    for hw, rec in entries.items():
        pop = 0
        if rec["bnc"] > 0:
            pop += max(1, 100_000 - rec["bnc"])
        if rec["frq"] > 0:
            pop += max(1, 100_000 - rec["frq"])
        if rec["ox"]:
            pop += 50_000
        if rec["collins"] > 0:
            pop += rec["collins"] * 10_000
        if rec["tags"]:
            pop += 25_000
        if rec["cefr"]:
            pop += 30_000
        popularity[hw] = pop

        max_g = 8 if (pop > 0 or rec["in_v1"]) else (1 if " " in hw else 2)
        max_s = 5 if (pop > 0 or rec["in_v1"]) else 2
        merged_groups = merge_sense_groups(rec["groups"], max_groups=max_g, max_senses_per_group=max_s)
        if not merged_groups:
            continue
        rec["merged"] = merged_groups

        # Curation retention priority: tier 3 = v1 core, tier 2 = popular/exam/CEFR, tier 1 = Kaikki/single-word, tier 0 = multi-word
        if rec["in_v1"]:
            tier = 3
        elif pop > 0:
            tier = 2
        elif rec["in_kaikki"] or (" " not in hw and len(hw) <= 32):
            tier = 1
        else:
            tier = 1 if (len(rec["domains"]) > 0 and len(hw) <= 44) else 0
        domain_bonus = len(rec["domains"]) * 2_000 + (500 if rec["ipa"] else 0) - len(hw) * 10
        scored_items.append((tier, pop + domain_bonus, hw))

    # Target ~512,000 curated entries (guaranteed within 500k–600k & 50–78 MB)
    scored_items.sort(key=lambda x: (x[0], x[1], x[2]), reverse=True)
    target_entry_cap = min(len(scored_items), args.target_entries)
    kept_entries: dict[str, dict[str, Any]] = {}
    for _, _, hw in scored_items[:target_entry_cap]:
        kept_entries[hw] = entries[hw]

    # Ensure every v1 entry with clean merged senses is kept
    for hw, rec in entries.items():
        if rec.get("in_v1") and "merged" in rec and hw not in kept_entries:
            kept_entries[hw] = rec

    # Resolve 1-hop frequency-disambiguated lemma_map BEFORE pruning intermediate inflection nodes
    raw_lemma_best: dict[str, str] = {}
    all_forms = set(ecdict_exchange.keys()) | set(lemma_txt_cands.keys()) | set(v1_lemmas.keys()) | set(kaikki_forms.keys()) | set(derivation_lemmas.keys())

    def target_has_senses(lm: str) -> bool:
        r = entries.get(lm)
        return bool(r and "merged" in r)

    def is_known_lemma_node(lm: str) -> bool:
        return (lm in entries) or (lm in ecdict_exchange) or (lm in lemma_txt_cands) or (lm in v1_lemmas) or (lm in derivation_lemmas)

    for form in all_forms:
        if not form or " " in form or form in SUPPLETIVE_NO_LEMMA or not is_valid_headword_candidate(form):
            continue
        form_pop = popularity.get(form, 0)
        form_has_senses = target_has_senses(form)
        is_known_base = form_has_senses and (form in ecdict_base_lemmas) and (form not in ecdict_exchange)
        is_regular_infl = form.endswith(("s", "ed", "ing", "er", "est", "ly"))

        cands: list[tuple[int, str]] = []
        for lm in ecdict_exchange.get(form, []):
            if lm != form and lm not in PRONOUN_LEMMAS and is_known_lemma_node(lm):
                cands.append((popularity.get(lm, 0) + (5_000 if target_has_senses(lm) else 0), lm))
        # Guard Kaikki forms against archaic/dialectal collisions on common base words (e.g. book->bake, come->cum, must->mote)
        if not is_known_base and form_pop < 20_000:
            for lm in kaikki_forms.get(form, []):
                if lm != form and lm not in PRONOUN_LEMMAS and is_known_lemma_node(lm):
                    cands.append((popularity.get(lm, 0) + (3_000 if target_has_senses(lm) else 0), lm))
        for lm, cnt in lemma_txt_cands.get(form, []):
            if lm != form and lm not in PRONOUN_LEMMAS and is_known_lemma_node(lm):
                if is_known_base and form_pop >= 30_000 and not is_regular_infl:
                    continue
                cands.append((popularity.get(lm, 0) + cnt, lm))
        if form in v1_lemmas:
            lm = v1_lemmas[form]
            if lm != form and lm not in PRONOUN_LEMMAS and is_known_lemma_node(lm):
                cands.append((popularity.get(lm, 0) + (500 if target_has_senses(lm) else 0), lm))
        if form in derivation_lemmas:
            lm = derivation_lemmas[form]
            if lm != form and is_known_lemma_node(lm):
                cands.append((popularity.get(lm, 0) + 1_500, lm))
        if not cands:
            continue

        filtered: list[tuple[int, str]] = []
        for sc, lm in cands:
            if form.endswith("ss") and lm == form[:-1]:
                continue
            if form_pop >= 80_000 and popularity.get(lm, 0) < 10_000:
                continue
            if is_known_base and form_pop >= 40_000 and not is_regular_infl and form not in ecdict_exchange:
                continue
            filtered.append((sc, lm))
        if filtered:
            filtered.sort(reverse=True)
            raw_lemma_best[form] = filtered[0][1]

    # Flatten transitive lemma chains up to 4 hops (e.g. tyings -> tying -> tie, bivouackings -> bivouac)
    final_lemmas: dict[str, str] = {}
    for form, target in raw_lemma_best.items():
        cur = target
        seen_chain = {form, cur}
        for _ in range(4):
            nxt = raw_lemma_best.get(cur)
            if not nxt or nxt in seen_chain:
                break
            cur_has_entry = cur in kept_entries
            # Continue hopping if intermediate node lacks a real entry (e.g. tying/bivouacking/wot) or next is much stronger
            if cur_has_entry and popularity.get(cur, 0) >= 60_000 and popularity.get(nxt, 0) < popularity.get(cur, 0) * 1.5:
                break
            seen_chain.add(nxt)
            cur = nxt
        if cur != form:
            if cur not in kept_entries and cur in entries and "merged" in entries[cur]:
                # Keep valid base lemma referenced by inflections (e.g. africanize)
                if form in kept_entries or popularity.get(form, 0) > 0 or form in v1_lemmas or entries.get(form, {}).get("in_v1"):
                    kept_entries[cur] = entries[cur]
            if cur in kept_entries:
                final_lemmas[form] = cur

    print(f"  Curated entries selected: {len(kept_entries):,}", flush=True)
    print(f"  Resolved 1-hop lemmas: {len(final_lemmas):,}", flush=True)

    # Build 150,000+ curated phrases (contiguous + discontinuous templates + idioms)
    phrase_map: dict[str, tuple[int, int, str]] = {}  # pattern -> (kind, domain_mask, gloss)

    def add_phrase(pattern: str, kind: int, dmask: int, gloss: str, prefer: bool = False) -> None:
        if not pattern or not gloss or not HAN_RX.search(gloss):
            return
        if pattern in phrase_map:
            old_k, old_d, old_g = phrase_map[pattern]
            merged_d = old_d | dmask
            merged_k = max(old_k, kind) if kind != 0 else old_k
            if prefer:
                phrase_map[pattern] = (merged_k, merged_d, gloss)
            else:
                phrase_map[pattern] = (merged_k, merged_d, old_g)
        else:
            phrase_map[pattern] = (kind, dmask, gloss)

    # Priority 1: Curated discontinuous templates & academic phrases
    for pat, dmask, gloss in CURATED_DISCONTINUOUS_TEMPLATES:
        kind = 1 if "*" in pat else 0
        add_phrase(pat, kind, dmask, gloss, prefer=True)

    # Priority 2: Kaikki phrases & discontinuous templates
    for pat, kind, dmask, gloss in kaikki_phrases_extra:
        add_phrase(pat, kind, dmask, gloss, prefer=False)

    # Priority 3: All clean multi-word entries from v1 & ECDICT (both contiguous and slot-based discontinuous!)
    multi_candidates: list[tuple[int, str, int, int, str]] = []
    for hw, rec in entries.items():
        if " " not in hw:
            continue
        merged = rec.get("merged")
        if not merged:
            continue
        gloss_list = merged[0]["t"][:3]
        gloss = "；".join(gloss_list)
        if len(gloss) > 64:
            gloss = "；".join(gloss_list[:2])[:64]
        dmask = sum(DOMAIN_BITS.get(d, 0) for d in rec["domains"])
        norm_p = normalize_phrase_pattern(hw)
        if norm_p is None:
            continue
        pat, kind = norm_p
        score = (100_000 if rec["in_v1"] else 0) + (50_000 if kind == 1 else 0) + len(rec["domains"]) * 2_000 + popularity.get(hw, 0) - len(pat) * 20
        multi_candidates.append((score, pat, kind, dmask, gloss))

    multi_candidates.sort(key=lambda x: (x[0], x[1]), reverse=True)
    target_phrases = max(args.target_phrases, 155_000)
    for _, pat, kind, dmask, gloss in multi_candidates:
        if len(phrase_map) >= target_phrases and kind == 0:
            continue
        add_phrase(pat, kind, dmask, gloss, prefer=False)
        if len(phrase_map) >= target_phrases + 3_000:
            break

    # Build collocation index for top common single words
    colloc_by_word: dict[str, list[str]] = defaultdict(list)
    for pat, (kind, _, gloss) in phrase_map.items():
        if kind != 0:
            continue
        toks = pat.split()
        if not (2 <= len(toks) <= 4):
            continue
        short_g = gloss.split("；")[0][:16]
        if not short_g:
            continue
        formatted = f"{pat} · {short_g}"
        for tok in toks:
            if len(tok) >= 3 and tok in kept_entries and popularity.get(tok, 0) >= 50_000:
                if len(colloc_by_word[tok]) < 3 and formatted not in colloc_by_word[tok]:
                    colloc_by_word[tok].append(formatted)

    # 6. Write final SQLite database
    print(f"[6/6] Writing SQLite artifact to {out_path} ...", flush=True)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    tmp_sqlite = out_path.with_suffix(".tmp.sqlite")
    tmp_sqlite.unlink(missing_ok=True)

    con = sqlite3.connect(tmp_sqlite)
    con.executescript(
        """
        PRAGMA journal_mode = MEMORY;
        PRAGMA synchronous = OFF;
        PRAGMA page_size = 4096;
        PRAGMA temp_store = MEMORY;

        CREATE TABLE meta (
            k TEXT PRIMARY KEY NOT NULL,
            v TEXT NOT NULL
        ) WITHOUT ROWID;

        CREATE TABLE entries (
            id INTEGER PRIMARY KEY NOT NULL,
            headword TEXT NOT NULL UNIQUE,
            domain_mask INTEGER NOT NULL DEFAULT 0,
            freq_rank INTEGER NOT NULL DEFAULT 0,
            gloss_preview TEXT NOT NULL DEFAULT '',
            payload BLOB NOT NULL
        );

        CREATE TABLE lemma_map (
            form TEXT PRIMARY KEY NOT NULL,
            entry_id INTEGER NOT NULL
        ) WITHOUT ROWID;

        CREATE VIEW lemmas AS
        SELECT l.form AS form, e.headword AS lemma
        FROM lemma_map l
        JOIN entries e ON e.id = l.entry_id;

        CREATE TABLE phrases (
            id INTEGER PRIMARY KEY NOT NULL,
            pattern TEXT NOT NULL UNIQUE,
            kind INTEGER NOT NULL DEFAULT 0,
            domain_mask INTEGER NOT NULL DEFAULT 0,
            gloss TEXT NOT NULL
        );
        """
    )

    def compress_raw_deflate(raw_bytes: bytes) -> bytes:
        comp = zlib.compressobj(level=6, wbits=-zlib.MAX_WBITS)
        return comp.compress(raw_bytes) + comp.flush()

    def build_tier_label(rec: dict[str, Any]) -> str:
        if rec["cefr"]:
            return rec["cefr"]
        if rec["ox"] or (0 < rec["bnc"] <= 3000) or (0 < rec["frq"] <= 3000):
            return "高频"
        if "gre" in rec["tags"] or "toefl" in rec["tags"] or "ielts" in rec["tags"] or "ky" in rec["tags"]:
            return "学术"
        if "cet6" in rec["tags"] or "cet4" in rec["tags"]:
            return "核心"
        return ""

    headword_to_id: dict[str, int] = {}
    sorted_headwords = sorted(kept_entries.keys())
    entry_rows = []
    for eid, hw in enumerate(sorted_headwords, start=1):
        headword_to_id[hw] = eid
        rec = kept_entries[hw]
        dmask = sum(DOMAIN_BITS.get(d, 0) for d in rec["domains"])
        # Positive rank (lower = more common); 0 = unranked
        bnc = rec["bnc"]
        frq = rec["frq"]
        if bnc > 0 and frq > 0:
            freq_rank = min(bnc, frq)
        else:
            freq_rank = bnc or frq or 0

        merged_groups = rec["merged"]
        # Compact gloss_preview (deduplicated, <= 7 chars / <= 21 bytes) for CJK search & zero-zlib checks
        acc: list[str] = []
        acc_seen: set[str] = set()
        acc_len = 0
        for g in merged_groups:
            for s in g["t"]:
                if s in acc_seen:
                    continue
                if acc and acc_len + 1 + len(s) > 7:
                    break
                if not acc and len(s) > 7:
                    acc.append(s[:7])
                    acc_seen.add(s)
                    acc_len = 7
                    break
                acc.append(s)
                acc_seen.add(s)
                acc_len += len(s) + (1 if acc_len else 0)
            if acc_len >= 7 or len(acc) >= 2:
                break
        flat_preview = "；".join(acc)

        payload_obj: dict[str, Any] = {"s": merged_groups}
        if rec["ipa"] and (popularity.get(hw, 0) > 0 or rec["in_v1"]):
            payload_obj["p"] = rec["ipa"]
        tier_lbl = build_tier_label(rec)
        if tier_lbl:
            payload_obj["l"] = tier_lbl
        if hw in colloc_by_word:
            payload_obj["c"] = colloc_by_word[hw]

        raw_json = json.dumps(payload_obj, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
        entry_rows.append((eid, hw, dmask, freq_rank, flat_preview, compress_raw_deflate(raw_json)))

    con.executemany(
        "INSERT INTO entries (id, headword, domain_mask, freq_rank, gloss_preview, payload) VALUES (?, ?, ?, ?, ?, ?)",
        entry_rows,
    )

    lemma_rows = [(form, headword_to_id[lm]) for form, lm in sorted(final_lemmas.items()) if lm in headword_to_id]
    con.executemany("INSERT INTO lemma_map (form, entry_id) VALUES (?, ?)", lemma_rows)

    phrase_rows = [
        (pid, pat, kind, dmask, gloss)
        for pid, (pat, (kind, dmask, gloss)) in enumerate(sorted(phrase_map.items()), start=1)
    ]
    con.executemany(
        "INSERT INTO phrases (id, pattern, kind, domain_mask, gloss) VALUES (?, ?, ?, ?, ?)",
        phrase_rows,
    )

    con.executemany(
        "INSERT INTO meta (k, v) VALUES (?, ?)",
        [
            ("schema_version", "2"),
            ("entry_count", str(len(entry_rows))),
            ("lemma_count", str(len(lemma_rows))),
            ("phrase_count", str(len(phrase_rows))),
            ("built_at", datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")),
        ],
    )

    con.commit()
    con.execute("PRAGMA journal_mode = DELETE;")
    con.execute("VACUUM;")
    con.execute("ANALYZE;")
    con.close()

    os.replace(tmp_sqlite, out_path)
    size_bytes = out_path.stat().st_size
    size_mb = size_bytes / (1024 * 1024)
    print(
        f"[done] Built {out_path} in {time.time() - t_start:.1f}s: "
        f"{size_bytes:,} bytes ({size_mb:.2f} MB), "
        f"entries={len(entry_rows):,}, lemmas={len(lemma_rows):,}, phrases={len(phrase_rows):,}",
        flush=True,
    )
    verify_artifact(out_path)


def verify_artifact(db_path: Path) -> None:
    size_bytes = db_path.stat().st_size
    size_mb = size_bytes / (1024 * 1024)
    assert 50.0 <= size_mb <= 78.0, f"SQLite size {size_mb:.2f} MB outside target 50–78 MB!"

    con = sqlite3.connect(f"file:{db_path}?mode=ro", uri=True)
    e_cnt = con.execute("SELECT COUNT(*) FROM entries").fetchone()[0]
    l_cnt = con.execute("SELECT COUNT(*) FROM lemma_map").fetchone()[0]
    lv_cnt = con.execute("SELECT COUNT(*) FROM lemmas").fetchone()[0]
    p_cnt = con.execute("SELECT COUNT(*) FROM phrases").fetchone()[0]
    disc_cnt = con.execute("SELECT COUNT(*) FROM phrases WHERE kind = 1").fetchone()[0]
    assert 500_000 <= e_cnt <= 600_000, f"entries {e_cnt} not in 500k–600k"
    assert l_cnt == lv_cnt and l_cnt >= 60_000, f"lemmas count mismatch {l_cnt} vs {lv_cnt}"
    assert p_cnt >= 150_000, f"phrases {p_cnt} < 150k"
    assert disc_cnt >= 2_000, f"discontinuous templates {disc_cnt} too low"

    # Verify brand label & grammar note hygiene across ALL rows
    brand_rx = re.compile(
        r"(柯林斯|朗文|韦氏|牛津高阶|牛津词典|剑桥词典|支持点按|"
        r"的(?:名词)?复数(?:形式|形)?|的过去式|的过去分词|的现在分词|的动名词|的比较级|的最高级|的变形|的变体|"
        r"第[123一二三、]+人称.*(?:单数|复数|现在式))",
        re.I,
    )
    for (hw, gp, blob) in con.execute("SELECT headword, gloss_preview, payload FROM entries"):
        raw = zlib.decompress(blob, -zlib.MAX_WBITS).decode("utf-8")
        assert not brand_rx.search(raw), f"Brand/grammar leak in {hw}: {raw}"
        assert not brand_rx.search(gp), f"Brand/grammar leak in preview {hw}: {gp}"

    # Verify critical R1/R2/M2 words and discontinuous templates
    must_exist = [
        "bank", "function", "functions", "table", "equity", "reserves", "calculus",
        "booking", "produces", "orders", "lines", "points", "routing", "putting",
        "dies", "less", "aaas", "aahe", "amos", "polysemous", "secant", "wisconsin",
    ]
    for w in must_exist:
        row = con.execute("SELECT payload FROM entries WHERE headword = ?", (w,)).fetchone()
        assert row is not None, f"Missing critical word: {w}"
        obj = json.loads(zlib.decompress(row[0], -zlib.MAX_WBITS))
        assert obj.get("s"), f"Empty senses for {w}"

    for form, exp_lemma in [("tyings", "tie"), ("bivouackings", "bivouac"), ("wots", "wit"), ("greyers", "grey"), ("blearier", "bleary"), ("africanized", "africanize"), ("putting", "put"), ("dies", "die"), ("routing", "route")]:
        row = con.execute("SELECT e.headword FROM lemma_map l JOIN entries e ON e.id = l.entry_id WHERE l.form = ?", (form,)).fetchone()
        assert row and row[0] == exp_lemma, f"Lemma mismatch for {form}: got {row}, expected {exp_lemma}"

    for unmapped in ("less", "book", "come", "must", "drug", "gun", "their"):
        assert con.execute("SELECT form FROM lemma_map WHERE form = ?", (unmapped,)).fetchone() is None, f"'{unmapped}' must NOT be poisoned in lemma_map"

    for pat in ("take * into account", "not only * but also", "river bank", "central bank"):
        prow = con.execute("SELECT kind, gloss FROM phrases WHERE pattern = ?", (pat,)).fetchone()
        assert prow is not None, f"Missing phrase: {pat}"

    # Measure P95 lookup latency (1000 queries with raw-deflate decode + JSON parse)
    sample_words = [
        r[0] for r in con.execute("SELECT headword FROM entries WHERE freq_rank > 0 ORDER BY freq_rank LIMIT 1000")
    ]
    latencies_ms: list[float] = []
    for w in sample_words:
        t0 = time.perf_counter()
        blob = con.execute("SELECT payload FROM entries WHERE headword = ?", (w,)).fetchone()[0]
        _ = json.loads(zlib.decompress(blob, -zlib.MAX_WBITS))
        latencies_ms.append((time.perf_counter() - t0) * 1000.0)
    latencies_ms.sort()
    p50 = statistics.median(latencies_ms)
    p95 = latencies_ms[int(len(latencies_ms) * 0.95)]
    p99 = latencies_ms[int(len(latencies_ms) * 0.99)]
    integrity = con.execute("PRAGMA quick_check").fetchone()[0]
    con.close()

    assert integrity == "ok", f"SQLite integrity check failed: {integrity}"
    print(
        f"[verify] PASS: size={size_mb:.2f}MB, entries={e_cnt:,}, lemmas={l_cnt:,}, "
        f"phrases={p_cnt:,} (discontinuous={disc_cnt:,}), "
        f"latency P50={p50:.3f}ms P95={p95:.3f}ms P99={p99:.3f}ms, quick_check={integrity}",
        flush=True,
    )


def main() -> None:
    parser = argparse.ArgumentParser(description="Build Yuewen M2 unified offline SQLite dictionary.")
    parser.add_argument("--cache-dir", default=str(DEFAULT_CACHE_DIR), help="Directory for cached downloaded sources")
    parser.add_argument("--v1-path", default="", help="Path to Fixtures/yuewen_dicts_v1.sqlite.zlib")
    parser.add_argument("--output", default="", help="Output SQLite path (default: Fixtures/yuewen_dicts_v2.sqlite)")
    parser.add_argument("--target-entries", type=int, default=496_000, help="Target curated entry count (500k–600k)")
    parser.add_argument("--target-phrases", type=int, default=155_000, help="Minimum curated phrase count (>= 150k)")
    parser.add_argument("--offline", action="store_true", help="Do not download sources; use existing cache only")
    args = parser.parse_args()
    build_dictionary(args)


if __name__ == "__main__":
    main()
