import CryptoKit
import Foundation
import SQLite3

private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

public struct TranslationCacheKeyInput: Hashable, Sendable {
    public let selectedText: String
    public let contextText: String
    public let sourceLanguage: String
    public let targetLanguage: String
    public let engineID: String
    public let modelID: String
    public let translationType: String
    public let glossarySignature: String

    public init(
        selectedText: String,
        contextText: String,
        sourceLanguage: String,
        targetLanguage: String,
        engineID: String,
        modelID: String,
        translationType: String,
        glossarySignature: String
    ) {
        self.selectedText = selectedText
        self.contextText = contextText
        self.sourceLanguage = sourceLanguage
        self.targetLanguage = targetLanguage
        self.engineID = engineID
        self.modelID = modelID
        self.translationType = translationType
        self.glossarySignature = glossarySignature
    }

    public func cacheKeyHash() -> String {
        let payload = [
            selectedText,
            contextText,
            sourceLanguage,
            targetLanguage,
            engineID,
            modelID,
            translationType,
            glossarySignature
        ].joined(separator: "\u{001F}")
        let digest = SHA256.hash(data: Data(payload.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}

public struct CachedTranslationRecord: Codable, Hashable, Sendable {
    public let primaryTranslation: String
    public let partOfSpeech: String?
    public let phonetic: String?
    public let senseNote: String?
    public let otherMeanings: [String]
    public let relatedPhrases: [String]
    public let modeRaw: String
    public let engineDisplayName: String
    public let cachedAt: Date

    public init(
        primaryTranslation: String,
        partOfSpeech: String? = nil,
        phonetic: String? = nil,
        senseNote: String? = nil,
        otherMeanings: [String] = [],
        relatedPhrases: [String] = [],
        modeRaw: String,
        engineDisplayName: String,
        cachedAt: Date = Date()
    ) {
        self.primaryTranslation = primaryTranslation
        self.partOfSpeech = partOfSpeech
        self.phonetic = phonetic
        self.senseNote = senseNote
        self.otherMeanings = otherMeanings
        self.relatedPhrases = relatedPhrases
        self.modeRaw = modeRaw
        self.engineDisplayName = engineDisplayName
        self.cachedAt = cachedAt
    }
}

/// L2 深度语境联合消歧缓存键输入（规范化后取 SHA-256，命中 `< 5ms`）。
public struct JointDisambiguationCacheKeyInput: Hashable, Sendable {
    public let targetWord: String
    public let candidatePhrase: String
    public let contextSentence: String
    public let sourceLanguage: String
    public let targetLanguage: String
    public let domainHint: String

    public init(
        targetWord: String,
        candidatePhrase: String? = nil,
        contextSentence: String,
        sourceLanguage: String,
        targetLanguage: String,
        domainHint: String? = nil
    ) {
        self.targetWord = targetWord.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        self.candidatePhrase = (candidatePhrase ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        self.contextSentence = contextSentence
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        self.sourceLanguage = sourceLanguage.lowercased()
        self.targetLanguage = targetLanguage.lowercased()
        self.domainHint = (domainHint ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    public func cacheKeyHash() -> String {
        let payload = [
            "l2_joint_v1",
            targetWord,
            candidatePhrase,
            contextSentence,
            sourceLanguage,
            targetLanguage,
            domainHint
        ].joined(separator: "\u{001F}")
        let digest = SHA256.hash(data: Data(payload.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}

private final class SQLiteHandleBox: @unchecked Sendable {
    var pointer: OpaquePointer?

    init(_ pointer: OpaquePointer?) {
        self.pointer = pointer
    }

    deinit {
        if let pointer {
            sqlite3_close(pointer)
        }
    }
}

/// 持久化 SQLite 翻译缓存（独立于用户保存的个人词典资产，清理缓存绝不删除用户主动保存译文）。
public actor TranslationCacheStore {
    private let handleBox: SQLiteHandleBox
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()
    private var hotMemoryCache: [String: CachedTranslationRecord] = [:]
    private var hotJointCache: [String: JointContextualDisambiguation] = [:]
    private let maxHotCacheCount = 512

    public init(databasePath: String? = nil) {
        let path: String
        if let databasePath {
            path = databasePath
        } else {
            let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory())
            path = dir.appendingPathComponent("yuewen_translation_cache.sqlite").path
        }
        var handle: OpaquePointer?
        if sqlite3_open_v2(path, &handle, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK {
            let createSQL = """
            PRAGMA journal_mode=WAL;
            PRAGMA synchronous=NORMAL;
            PRAGMA temp_store=MEMORY;
            CREATE TABLE IF NOT EXISTS translation_cache (
                cache_key TEXT PRIMARY KEY NOT NULL,
                payload_json BLOB NOT NULL,
                updated_at REAL NOT NULL
            );
            CREATE INDEX IF NOT EXISTS idx_translation_cache_updated ON translation_cache(updated_at);
            CREATE TABLE IF NOT EXISTS joint_disambiguation_cache (
                cache_key TEXT PRIMARY KEY NOT NULL,
                payload_json BLOB NOT NULL,
                updated_at REAL NOT NULL
            );
            CREATE INDEX IF NOT EXISTS idx_joint_disambiguation_updated ON joint_disambiguation_cache(updated_at);
            """
            sqlite3_exec(handle, createSQL, nil, nil, nil)
            self.handleBox = SQLiteHandleBox(handle)
        } else {
            if let handle {
                sqlite3_close(handle)
            }
            self.handleBox = SQLiteHandleBox(nil)
        }
    }

    public func read(keyInput: TranslationCacheKeyInput) -> CachedTranslationRecord? {
        let key = keyInput.cacheKeyHash()
        if let cached = hotMemoryCache[key] {
            return cached
        }
        guard let db = handleBox.pointer else { return nil }
        let sql = "SELECT payload_json FROM translation_cache WHERE cache_key = ? LIMIT 1;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(stmt) }

        sqlite3_bind_text(stmt, 1, key, -1, sqliteTransient)
        guard sqlite3_step(stmt) == SQLITE_ROW,
              let bytes = sqlite3_column_blob(stmt, 0) else {
            return nil
        }
        let count = Int(sqlite3_column_bytes(stmt, 0))
        let data = Data(bytes: bytes, count: count)
        guard let decoded = try? decoder.decode(CachedTranslationRecord.self, from: data) else {
            return nil
        }
        if hotMemoryCache.count >= maxHotCacheCount {
            hotMemoryCache.removeAll(keepingCapacity: true)
        }
        hotMemoryCache[key] = decoded
        return decoded
    }

    public func write(_ record: CachedTranslationRecord, for keyInput: TranslationCacheKeyInput) {
        let key = keyInput.cacheKeyHash()
        if hotMemoryCache.count >= maxHotCacheCount {
            hotMemoryCache.removeAll(keepingCapacity: true)
        }
        hotMemoryCache[key] = record
        guard let db = handleBox.pointer, let data = try? encoder.encode(record) else { return }
        let sql = """
        INSERT INTO translation_cache (cache_key, payload_json, updated_at)
        VALUES (?, ?, ?)
        ON CONFLICT(cache_key) DO UPDATE SET
            payload_json = excluded.payload_json,
            updated_at = excluded.updated_at;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }

        sqlite3_bind_text(stmt, 1, key, -1, sqliteTransient)
        _ = data.withUnsafeBytes { rawBuffer in
            sqlite3_bind_blob(stmt, 2, rawBuffer.baseAddress, Int32(data.count), sqliteTransient)
        }
        sqlite3_bind_double(stmt, 3, Date().timeIntervalSince1970)
        sqlite3_step(stmt)
    }

    public func readJointDisambiguation(keyInput: JointDisambiguationCacheKeyInput) -> JointContextualDisambiguation? {
        let key = keyInput.cacheKeyHash()
        if let cached = hotJointCache[key] {
            return cached.markedAsCached()
        }
        guard let db = handleBox.pointer else { return nil }
        let sql = "SELECT payload_json FROM joint_disambiguation_cache WHERE cache_key = ? LIMIT 1;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(stmt) }

        sqlite3_bind_text(stmt, 1, key, -1, sqliteTransient)
        guard sqlite3_step(stmt) == SQLITE_ROW,
              let bytes = sqlite3_column_blob(stmt, 0) else {
            return nil
        }
        let count = Int(sqlite3_column_bytes(stmt, 0))
        let data = Data(bytes: bytes, count: count)
        guard let decoded = try? decoder.decode(JointContextualDisambiguation.self, from: data) else {
            return nil
        }
        let marked = decoded.markedAsCached()
        if hotJointCache.count >= maxHotCacheCount {
            hotJointCache.removeAll(keepingCapacity: true)
        }
        hotJointCache[key] = marked
        return marked
    }

    public func writeJointDisambiguation(
        _ record: JointContextualDisambiguation,
        for keyInput: JointDisambiguationCacheKeyInput
    ) {
        let key = keyInput.cacheKeyHash()
        if hotJointCache.count >= maxHotCacheCount {
            hotJointCache.removeAll(keepingCapacity: true)
        }
        hotJointCache[key] = record
        guard let db = handleBox.pointer, let data = try? encoder.encode(record) else { return }
        let sql = """
        INSERT INTO joint_disambiguation_cache (cache_key, payload_json, updated_at)
        VALUES (?, ?, ?)
        ON CONFLICT(cache_key) DO UPDATE SET
            payload_json = excluded.payload_json,
            updated_at = excluded.updated_at;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }

        sqlite3_bind_text(stmt, 1, key, -1, sqliteTransient)
        _ = data.withUnsafeBytes { rawBuffer in
            sqlite3_bind_blob(stmt, 2, rawBuffer.baseAddress, Int32(data.count), sqliteTransient)
        }
        sqlite3_bind_double(stmt, 3, Date().timeIntervalSince1970)
        sqlite3_step(stmt)
    }

    public func purgeAllCache() {
        hotMemoryCache.removeAll(keepingCapacity: false)
        hotJointCache.removeAll(keepingCapacity: false)
        guard let db = handleBox.pointer else { return }
        sqlite3_exec(db, "DELETE FROM translation_cache; DELETE FROM joint_disambiguation_cache;", nil, nil, nil)
    }
}
