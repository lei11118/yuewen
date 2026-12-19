import Foundation
import os
import SQLite3

private let dictSqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

/// 译文纯净度过滤器：严禁任何非翻译的语法说明、词性标签（n./v./形容词/介词）、提示语或残缺括号混入展示层。
public enum TranslationSanitizer {
    private static let posRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: "(?:(?<=^)|(?<=[\\s；;，,]))(?:n\\./v\\.|vt\\./vi\\.|vi\\./vt\\.|prop\\.n\\.|(?:noun|verb|adj|adv|prep|conj|pron|art|num|interj|int|aux|modal|abbr|prop|phr|vt|vi|pl|n|v|a)\\.)\\s*",
        options: [.caseInsensitive]
    )
    private static let bracketRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: "\\[[^\\[\\]]{1,20}\\]|<[^<>]{1,20}>|【[^【】]{1,20}】|〔[^〔〕]{1,24}〕"
    )
    private static let grammarParensRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: "[（(][^()（）]{0,64}(?:此处指|文中指|语境指|复数|单数|过去式|过去分词|现在分词|第三人称|词形|非正式|简称|缩写|俗|旧|古|方|喻|常配|后接|需结合|可点|支持点按|查询|例句|常见于|名词|动词|形容词|副词|介词|连词|冠词|代词|固定搭配)[()（）]*"
    )
    private static let leadingLabelRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: "^(?:(?:固定搭配|高频搭配|学术/数学|学术搭配|微积分核心|微积分法则|数学术语|物理科学|物理术语|金融术语|教育学术|高频学术|常见表达|常用搭配|已收藏词典释义|语境释义|全大写专名/简称|专有名词|机构或地理专名|抽象概念名词|性质修饰形容词|方式或程度副词|词项|复合表达|英文词汇)\\s*[·:：\\-—]?\\s*)+"
    )

    private static let grammarWords: Set<String> = [
        "名词", "动词", "及物动词", "不及物动词", "形容词", "副词", "介词", "连词", "冠词",
        "不定冠词", "定冠词", "代词", "数词", "感叹词", "助动词", "情态动词", "专有名词",
        "缩略语", "缩写", "短语", "固定搭配", "过去式", "过去分词", "现在分词", "复数",
        "第三人称单数", "抽象名词", "性质形容词", "方式副词", "saved", "word", "prop."
    ]

    private static let noiseSubstrings: [String] = [
        "语义指向", "可点", "支持点按", "点击卡片", "获取更详尽", "接入系统翻译",
        "在当前句", "需结合邻近名词", "中文词条", "英文基础词汇", "后缀构词",
        "基础直译模式未注入上下文", "配置兼容 API 可开启语境消歧"
    ]

    /// 净化成纯翻译结果，绝不输出任何非翻译说明文字、词性标识或引导废话。
    public static func pureTranslation(_ raw: String, maxSegments: Int = 5) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return "" }

        for ns in noiseSubstrings where text.contains(ns) {
            if let r = text.range(of: "（"), text[r.lowerBound...].contains(ns) {
                text = String(text[..<r.lowerBound])
            } else if let r = text.range(of: "("), text[r.lowerBound...].contains(ns) {
                text = String(text[..<r.lowerBound])
            }
        }

        for _ in 0..<3 {
            text = replacingMatches(bracketRegex, in: text, with: "")
            text = replacingMatches(grammarParensRegex, in: text, with: "")
            text = replacingMatches(leadingLabelRegex, in: text, with: "")
            text = replacingMatches(posRegex, in: text, with: "")
            text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        text = text.replacingOccurrences(of: "│", with: "")
        let rawPieces = text.components(separatedBy: CharacterSet(charactersIn: ";；,，\n"))
        var result: [String] = []
        var seen = Set<String>()
        for item in rawPieces {
            let clean = replacingMatches(posRegex, in: item, with: "")
                .replacingOccurrences(of: "(", with: "")
                .replacingOccurrences(of: ")", with: "")
                .replacingOccurrences(of: "（", with: "")
                .replacingOccurrences(of: "）", with: "")
                .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ":：.、·•—-")))
            if clean.isEmpty || grammarWords.contains(clean.lowercased()) {
                continue
            }
            if noiseSubstrings.contains(where: { clean.contains($0) }) {
                continue
            }
            if !seen.contains(clean) {
                seen.insert(clean)
                result.append(clean)
                if result.count >= maxSegments { break }
            }
        }
        return result.joined(separator: "；")
    }

    public static func senseList(from raw: String) -> [String] {
        pureTranslation(raw, maxSegments: 8)
            .components(separatedBy: "；")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    public static func firstPrimarySense(from raw: String) -> String {
        senseList(from: raw).first ?? pureTranslation(raw, maxSegments: 1)
    }

    public static func isCleanNonEmptyTranslation(_ raw: String) -> Bool {
        let cleaned = pureTranslation(raw, maxSegments: 4)
        guard !cleaned.isEmpty else { return false }
        return !grammarWords.contains(cleaned.lowercased())
            && !noiseSubstrings.contains(where: { cleaned.contains($0) })
    }

    /// 彻底禁用机械字母拼读假音译：未命中词库与词干还原的英文词安全保留原词，绝不编造伪汉字音译。
    public static func transliterateEnglishToken(_ token: String) -> String {
        token.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func replacingMatches(_ regex: NSRegularExpression?, in text: String, with replacement: String) -> String {
        guard let regex else { return text }
        let range = NSRange(location: 0, length: (text as NSString).length)
        return regex.stringByReplacingMatches(in: text, range: range, withTemplate: replacement)
    }
}

public struct DictionaryEntryMatch: Equatable, Sendable {
    public let word: String
    public let resolvedLemma: String?
    public let packPrimaryMeaning: String
    public let generalMeaning: String
    public let candidateSenses: [String]
    public let fromCustomPack: Bool
    public let structuredDetails: StructuredDictionaryDetails?

    public init(
        word: String,
        resolvedLemma: String?,
        packPrimaryMeaning: String,
        generalMeaning: String,
        candidateSenses: [String],
        fromCustomPack: Bool = false,
        structuredDetails: StructuredDictionaryDetails? = nil
    ) {
        self.word = word
        self.resolvedLemma = resolvedLemma
        self.packPrimaryMeaning = packPrimaryMeaning
        self.generalMeaning = generalMeaning
        self.candidateSenses = candidateSenses
        self.fromCustomPack = fromCustomPack
        self.structuredDetails = structuredDetails
    }
}

/// 多领域 29.8 万+ 词条离线词典引擎：
/// - 完整保留全部现有公开同步 API 签名，内部升级 `OSAllocatedUnfairLock` + 只读 `SQLITE_OPEN_NOMUTEX` + 预编译 `sqlite3_stmt` 缓存；
/// - 新增 `prewarmAsync()` 后台低优先级安全解压预热；
/// - 修复屈折词形投毒（`direct` 与 `lemmas` 原形联合检索并按词频/学科优先级重排），并安全推导 `StructuredDictionaryDetails`。
public final class DictionaryDatabaseService: @unchecked Sendable {
    public static let shared = DictionaryDatabaseService()

    private let lock = OSAllocatedUnfairLock<Void>()
    private var mainDB: OpaquePointer?
    private var customDB: OpaquePointer?

    // 预编译 statement 复用缓存（deinit 时先于 sqlite3_close 全部 finalize）
    private var stmtCustomSingle: OpaquePointer?
    private var stmtEntryRow: OpaquePointer?
    private var stmtLemma: OpaquePointer?
    private var stmtCollocations: OpaquePointer?

    private let workingDirectory: URL
    private let customSQLiteURL: URL
    private let bundleRef: Bundle
    private var isInitialized = false
    private var prewarmTask: Task<Void, Never>?
    private var hotLookupCache: [String: DictionaryEntryMatch] = [:]
    private let maxHotCacheCount = 2048

    private var cachedEntryCount: Int = 0
    private var cachedLemmaCount: Int = 0
    private var cachedCustomEntryCount: Int = 0

    public init(workingDirectory: URL? = nil, bundle: Bundle = .main) {
        let dir = workingDirectory ?? (
            FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory())
        ).appendingPathComponent("YuewenDictionaries", isDirectory: true)
        self.workingDirectory = dir
        self.customSQLiteURL = dir.appendingPathComponent("yuewen_custom_dict.sqlite")
        self.bundleRef = bundle
    }

    deinit {
        if let stmt = stmtCustomSingle { sqlite3_finalize(stmt) }
        if let stmt = stmtEntryRow { sqlite3_finalize(stmt) }
        if let stmt = stmtLemma { sqlite3_finalize(stmt) }
        if let stmt = stmtCollocations { sqlite3_finalize(stmt) }
        if let db = mainDB { sqlite3_close(db) }
        if let cdb = customDB { sqlite3_close(cdb) }
    }

    /// 后台低优先级异步解压与预热 SQLite 词库（共享初始化栅栏，避免主线程首帧卡顿或重复解压）。
    public func prewarmAsync() async {
        let task: Task<Void, Never> = lock.withLock {
            if isInitialized {
                return Task {}
            }
            if let existing = prewarmTask {
                return existing
            }
            let created = Task.detached(priority: .utility) { [weak self] in
                guard let self else { return }
                self.lock.withLock {
                    self.ensureOpenLocked()
                }
            }
            prewarmTask = created
            return created
        }
        await task.value
    }

    public var totalEntryCount: Int {
        lock.withLock {
            ensureOpenLocked()
            return cachedEntryCount
        }
    }

    public var totalLemmaCount: Int {
        lock.withLock {
            ensureOpenLocked()
            return cachedLemmaCount
        }
    }

    public var customEntryCount: Int {
        lock.withLock {
            ensureOpenLocked()
            return cachedCustomEntryCount
        }
    }

    /// 单次加锁返回内置词条、词形还原表与自定义词表统计（避免 SwiftUI 视图反复触发 SQLite 全表计数）。
    public func statsSnapshot() -> (entries: Int, lemmas: Int, custom: Int) {
        lock.withLock {
            ensureOpenLocked()
            return (cachedEntryCount, cachedLemmaCount, cachedCustomEntryCount)
        }
    }

    /// 严格按当前选定词典分库优先查词；若分库未收录特定释义则回落通用综合大词典与词形还原联合消歧。
    public func lookup(wordOrPhrase raw: String, pack: DictionaryPackKind = .general) -> DictionaryEntryMatch? {
        let key = normalizeKey(raw)
        guard !key.isEmpty else { return nil }

        let cacheKey = "\(pack.rawValue)|\(key)"
        return lock.withLock {
            ensureOpenLocked()
            if let hit = hotLookupCache[cacheKey] {
                return hit
            }
            let match = performLookupLocked(key: key, pack: pack)
            if let match {
                if hotLookupCache.count >= maxHotCacheCount {
                    hotLookupCache.removeAll(keepingCapacity: true)
                }
                hotLookupCache[cacheKey] = match
            }
            return match
        }
    }

    public func containsMultiWordPhrase(_ phrase: String) -> Bool {
        let key = normalizeKey(phrase)
        guard key.contains(" ") else { return false }
        return lock.withLock {
            ensureOpenLocked()
            if queryCustomSingleLocked(key: key) != nil {
                return true
            }
            return queryEntryRowLocked(key: key) != nil
        }
    }

    /// 精确词表/词形命中检测（不启用启发式去后缀 `ruleStems`，专用于粘连分词 DP 防止如 `placest` 误判为 `place`）。
    public func containsExactWordOrLemma(_ raw: String) -> Bool {
        exactWordSegmentationMeta(raw).exists
    }

    /// 精确词表/词形词频特征（无缓存污染、无启发式词干猜测），专供粘连文本 DP 分词权衡高频学术词与生僻缩写。
    public func exactWordSegmentationMeta(_ raw: String) -> (exists: Bool, hasAcademic: Bool, domainCount: Int, glossLength: Int) {
        let key = normalizeKey(raw)
        guard !key.isEmpty else { return (false, false, 0, 0) }
        return lock.withLock {
            ensureOpenLocked()
            if queryCustomSingleLocked(key: key) != nil {
                return (true, true, 1, 16)
            }
            if let row = queryEntryRowLocked(key: key) {
                let hasAcademic = (row.a?.isEmpty == false)
                var domains = 0
                if row.a?.isEmpty == false { domains += 1 }
                if row.c?.isEmpty == false { domains += 1 }
                if row.s?.isEmpty == false { domains += 1 }
                if row.f?.isEmpty == false { domains += 1 }
                if row.m?.isEmpty == false { domains += 1 }
                if row.l?.isEmpty == false { domains += 1 }
                return (true, hasAcademic, domains, row.g.count)
            }
            if queryLemmaLocked(form: key) != nil {
                return (true, true, 1, 8)
            }
            return (false, false, 0, 0)
        }
    }

    public func searchEntries(keyword rawQuery: String, pack: DictionaryPackKind = .general, limit: Int = 50) -> [(word: String, translation: String)] {
        let q = normalizeKey(rawQuery)
        guard !q.isEmpty else { return [] }
        let cappedLimit = max(1, min(200, limit))
        return lock.withLock {
            ensureOpenLocked()
            var results: [(String, String)] = []
            var seen = Set<String>()

            if let cdb = customDB {
                let csql = "SELECT w, tr FROM custom_entries WHERE w LIKE ? OR tr LIKE ? LIMIT ?;"
                var stmt: OpaquePointer?
                if sqlite3_prepare_v2(cdb, csql, -1, &stmt, nil) == SQLITE_OK {
                    let prefixPattern = "\(q)%"
                    let containsPattern = "%\(q)%"
                    sqlite3_bind_text(stmt, 1, prefixPattern, -1, dictSqliteTransient)
                    sqlite3_bind_text(stmt, 2, containsPattern, -1, dictSqliteTransient)
                    sqlite3_bind_int(stmt, 3, Int32(cappedLimit))
                    while sqlite3_step(stmt) == SQLITE_ROW {
                        if let wPtr = sqlite3_column_text(stmt, 0), let tPtr = sqlite3_column_text(stmt, 1) {
                            let w = String(cString: wPtr)
                            let tr = TranslationSanitizer.pureTranslation(String(cString: tPtr))
                            if !tr.isEmpty, seen.insert(w).inserted {
                                results.append((w, tr))
                            }
                        }
                    }
                    sqlite3_finalize(stmt)
                }
            }

            if let db = mainDB, results.count < cappedLimit {
                let remain = cappedLimit - results.count
                let isASCII = q.unicodeScalars.allSatisfy { $0.isASCII }
                let sql = isASCII
                    ? "SELECT w, g, a, c, s, f, m, l FROM entries WHERE w >= ? AND w < ? LIMIT ?;"
                    : "SELECT w, g, a, c, s, f, m, l FROM entries WHERE g LIKE ? LIMIT ?;"
                var stmt: OpaquePointer?
                if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                    if isASCII {
                        let upper = q + "\u{FFFF}"
                        sqlite3_bind_text(stmt, 1, q, -1, dictSqliteTransient)
                        sqlite3_bind_text(stmt, 2, upper, -1, dictSqliteTransient)
                        sqlite3_bind_int(stmt, 3, Int32(remain))
                    } else {
                        let pat = "%\(q)%"
                        sqlite3_bind_text(stmt, 1, pat, -1, dictSqliteTransient)
                        sqlite3_bind_int(stmt, 2, Int32(remain))
                    }
                    while sqlite3_step(stmt) == SQLITE_ROW {
                        let row = readRawRowLocked(stmt: stmt)
                        if let row, seen.insert(row.w).inserted {
                            let chosen = selectMeaning(from: row, pack: pack)
                            if !chosen.isEmpty {
                                results.append((row.w, chosen))
                            }
                        }
                    }
                    sqlite3_finalize(stmt)
                }
            }

            return results
        }
    }

    /// 导入外部开源或用户自备词典文件（支持 JSON `{ "word": "中文" }` / `[{"word":..,"translation":..}]` 或 CSV/TSV）。
    @discardableResult
    public func importCustomGlossary(data: Data) throws -> Int {
        var pairs: [(String, String)] = []
        if let jsonObj = try? JSONSerialization.jsonObject(with: data) {
            if let dict = jsonObj as? [String: String] {
                for (k, v) in dict {
                    let w = normalizeKey(k)
                    let tr = TranslationSanitizer.pureTranslation(v)
                    if !w.isEmpty && !tr.isEmpty { pairs.append((w, tr)) }
                }
            } else if let arr = jsonObj as? [[String: Any]] {
                for item in arr {
                    let wRaw = (item["word"] as? String) ?? (item["en"] as? String) ?? (item["term"] as? String) ?? ""
                    let tRaw = (item["translation"] as? String) ?? (item["zh"] as? String) ?? (item["meaning"] as? String) ?? ""
                    let w = normalizeKey(wRaw)
                    let tr = TranslationSanitizer.pureTranslation(tRaw)
                    if !w.isEmpty && !tr.isEmpty { pairs.append((w, tr)) }
                }
            }
        }

        if pairs.isEmpty, let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .unicode) {
            for line in text.components(separatedBy: .newlines) {
                let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty, !trimmed.hasPrefix("#"), !trimmed.hasPrefix("word,") else { continue }
                let fields: [String]
                if trimmed.contains("\t") {
                    fields = trimmed.components(separatedBy: "\t")
                } else {
                    fields = parseCSVRow(trimmed)
                }
                guard fields.count >= 2 else { continue }
                let f0 = fields[0].trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
                let f1 = fields[1].trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
                let f0HasCJK = f0.unicodeScalars.contains { $0.value >= 0x4E00 && $0.value <= 0x9FFF }
                let (enRaw, zhRaw) = f0HasCJK ? (f1, f0) : (f0, f1)
                let w = normalizeKey(enRaw)
                let tr = TranslationSanitizer.pureTranslation(zhRaw)
                if !w.isEmpty && !tr.isEmpty {
                    pairs.append((w, tr))
                }
            }
        }

        guard !pairs.isEmpty else {
            throw NSError(domain: "DictionaryDatabaseService", code: 1, userInfo: [NSLocalizedDescriptionKey: "未识别到有效的英汉词条格式（支持 JSON 或 CSV/TSV）。"])
        }

        let finalPairs = pairs
        return lock.withLock {
            ensureOpenLocked()
            guard let cdb = customDB else {
                return 0
            }
            sqlite3_exec(cdb, "BEGIN IMMEDIATE TRANSACTION;", nil, nil, nil)
            let sql = "INSERT OR REPLACE INTO custom_entries (w, tr) VALUES (?, ?);"
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(cdb, sql, -1, &stmt, nil) == SQLITE_OK {
                for (w, tr) in finalPairs {
                    sqlite3_reset(stmt)
                    sqlite3_bind_text(stmt, 1, w, -1, dictSqliteTransient)
                    sqlite3_bind_text(stmt, 2, tr, -1, dictSqliteTransient)
                    sqlite3_step(stmt)
                }
                sqlite3_finalize(stmt)
            }
            sqlite3_exec(cdb, "COMMIT;", nil, nil, nil)
            cachedCustomEntryCount = queryCountLocked(db: cdb, sql: "SELECT COUNT(*) FROM custom_entries;")
            hotLookupCache.removeAll()
            return finalPairs.count
        }
    }

    public func clearCustomGlossary() {
        lock.withLock {
            ensureOpenLocked()
            if let cdb = customDB {
                sqlite3_exec(cdb, "DELETE FROM custom_entries;", nil, nil, nil)
            }
            cachedCustomEntryCount = 0
            hotLookupCache.removeAll()
        }
    }

    // MARK: - Private SQLite Operations

    private struct RawDictRow {
        let w: String
        let g: String
        let a: String?
        let c: String?
        let s: String?
        let f: String?
        let m: String?
        let l: String?
    }

    private func normalizeKey(_ raw: String) -> String {
        raw.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"'.,;:!?()[]{}“”‘’")))
            .lowercased()
    }

    private func ensureOpenLocked() {
        if isInitialized { return }
        isInitialized = true

        try? FileManager.default.createDirectory(at: workingDirectory, withIntermediateDirectories: true)

        var cHandle: OpaquePointer?
        if sqlite3_open_v2(customSQLiteURL.path, &cHandle, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK {
            sqlite3_exec(cHandle, "CREATE TABLE IF NOT EXISTS custom_entries (w TEXT PRIMARY KEY NOT NULL, tr TEXT NOT NULL) WITHOUT ROWID;", nil, nil, nil)
            customDB = cHandle
            cachedCustomEntryCount = queryCountLocked(db: cHandle, sql: "SELECT COUNT(*) FROM custom_entries;")
        } else if let cHandle {
            sqlite3_close(cHandle)
        }

        let targetSQLite = workingDirectory.appendingPathComponent("yuewen_dicts_v1.sqlite")
        let bundledURL = bundleRef.url(forResource: "yuewen_dicts_v1", withExtension: "sqlite.zlib", subdirectory: "Fixtures")
            ?? bundleRef.url(forResource: "yuewen_dicts_v1", withExtension: "sqlite.zlib")
            ?? Bundle(for: DictionaryDatabaseService.self).url(forResource: "yuewen_dicts_v1", withExtension: "sqlite.zlib", subdirectory: "Fixtures")
            ?? Bundle(for: DictionaryDatabaseService.self).url(forResource: "yuewen_dicts_v1", withExtension: "sqlite.zlib")

        if let bundledURL {
            let needsUnpack: Bool = {
                guard FileManager.default.fileExists(atPath: targetSQLite.path),
                      let attrs = try? FileManager.default.attributesOfItem(atPath: targetSQLite.path),
                      let size = attrs[.size] as? NSNumber else {
                    return true
                }
                return size.intValue < 1_000_000
            }()

            if needsUnpack, let compressedData = try? Data(contentsOf: bundledURL) {
                let compressed = compressedData as NSData
                if let plain = try? compressed.decompressed(using: .zlib) as Data {
                    let tempURL = workingDirectory.appendingPathComponent("yuewen_dicts_v1.tmp.sqlite")
                    try? FileManager.default.removeItem(at: tempURL)
                    if (try? plain.write(to: tempURL, options: .atomic)) != nil {
                        try? FileManager.default.removeItem(at: targetSQLite)
                        try? FileManager.default.moveItem(at: tempURL, to: targetSQLite)
                    }
                }
            }
        }

        if FileManager.default.fileExists(atPath: targetSQLite.path) {
            var mHandle: OpaquePointer?
            if sqlite3_open_v2(targetSQLite.path, &mHandle, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK {
                mainDB = mHandle
                cachedEntryCount = queryCountLocked(db: mHandle, sql: "SELECT COUNT(*) FROM entries;")
                cachedLemmaCount = queryCountLocked(db: mHandle, sql: "SELECT COUNT(*) FROM lemmas;")
            } else if let mHandle {
                sqlite3_close(mHandle)
            }
        }
    }

    private func performLookupLocked(key: String, pack: DictionaryPackKind) -> DictionaryEntryMatch? {
        if let customHit = queryCustomSingleLocked(key: key) {
            let row = queryEntryRowLocked(key: key)
            let general = TranslationSanitizer.pureTranslation(row?.g ?? customHit)
            let senses = mergeCandidateSenses(primary: customHit, row: row)
            let collocations = queryCollocationsLocked(bases: [key])
            let primarySense = TranslationSanitizer.firstPrimarySense(from: customHit)
            let secondary = senses.filter { $0 != primarySense }.prefix(5)
            let details = StructuredDictionaryDetails(
                headword: key,
                lemma: nil,
                inflectionRelation: nil,
                phonetic: nil,
                domainBadge: "自定义词表",
                frequencyOrLevel: row.map { deriveFrequencyOrLevel(row: $0) } ?? "个人收藏",
                primarySense: primarySense.isEmpty ? customHit : primarySense,
                secondarySenses: Array(secondary),
                collocations: collocations,
                examplePairs: []
            )
            return DictionaryEntryMatch(
                word: key,
                resolvedLemma: nil,
                packPrimaryMeaning: customHit,
                generalMeaning: general.isEmpty ? customHit : general,
                candidateSenses: senses,
                fromCustomPack: true,
                structuredDetails: details
            )
        }

        if let direct = queryEntryRowLocked(key: key) {
            let lemma = queryLemmaLocked(form: key)
            if let lemma, lemma != key, let lemmaRow = queryEntryRowLocked(key: lemma) {
                return buildFusedInflectionMatchLocked(
                    key: key,
                    direct: direct,
                    lemma: lemma,
                    lemmaRow: lemmaRow,
                    pack: pack
                )
            }

            let chosen = selectMeaning(from: direct, pack: pack)
            let senses = mergeCandidateSenses(primary: chosen, row: direct)
            let general = TranslationSanitizer.pureTranslation(direct.g)
            let collocations = queryCollocationsLocked(bases: [direct.w])
            let primarySense = TranslationSanitizer.firstPrimarySense(from: chosen)
            let secondary = Array(senses.filter { $0 != primarySense }.prefix(5))
            let details = StructuredDictionaryDetails(
                headword: direct.w,
                lemma: nil,
                inflectionRelation: nil,
                phonetic: nil,
                domainBadge: resolveDomainBadge(row: direct, pack: pack),
                frequencyOrLevel: deriveFrequencyOrLevel(row: direct),
                primarySense: primarySense.isEmpty ? chosen : primarySense,
                secondarySenses: secondary,
                collocations: collocations,
                examplePairs: []
            )
            return DictionaryEntryMatch(
                word: direct.w,
                resolvedLemma: nil,
                packPrimaryMeaning: chosen,
                generalMeaning: general,
                candidateSenses: senses,
                structuredDetails: details
            )
        }

        if let lemma = queryLemmaLocked(form: key),
           let lemmaRow = queryEntryRowLocked(key: lemma) {
            let chosen = selectMeaning(from: lemmaRow, pack: pack)
            let senses = mergeCandidateSenses(primary: chosen, row: lemmaRow)
            let general = TranslationSanitizer.pureTranslation(lemmaRow.g)
            let collocations = queryCollocationsLocked(bases: [key, lemma])
            let primarySense = TranslationSanitizer.firstPrimarySense(from: chosen)
            let secondary = Array(senses.filter { $0 != primarySense }.prefix(5))
            let details = StructuredDictionaryDetails(
                headword: key,
                lemma: lemma,
                inflectionRelation: describeInflectionRelation(form: key, lemma: lemma),
                phonetic: nil,
                domainBadge: resolveDomainBadge(row: lemmaRow, pack: pack),
                frequencyOrLevel: deriveFrequencyOrLevel(row: lemmaRow),
                primarySense: primarySense.isEmpty ? chosen : primarySense,
                secondarySenses: secondary,
                collocations: collocations,
                examplePairs: []
            )
            return DictionaryEntryMatch(
                word: key,
                resolvedLemma: lemma,
                packPrimaryMeaning: chosen,
                generalMeaning: general,
                candidateSenses: senses,
                structuredDetails: details
            )
        }

        for candidateStem in ruleStems(for: key) {
            if let stemRow = queryEntryRowLocked(key: candidateStem) {
                let chosen = selectMeaning(from: stemRow, pack: pack)
                let senses = mergeCandidateSenses(primary: chosen, row: stemRow)
                let general = TranslationSanitizer.pureTranslation(stemRow.g)
                let collocations = queryCollocationsLocked(bases: [key, candidateStem])
                let primarySense = TranslationSanitizer.firstPrimarySense(from: chosen)
                let secondary = Array(senses.filter { $0 != primarySense }.prefix(5))
                let details = StructuredDictionaryDetails(
                    headword: key,
                    lemma: candidateStem,
                    inflectionRelation: describeInflectionRelation(form: key, lemma: candidateStem),
                    phonetic: nil,
                    domainBadge: resolveDomainBadge(row: stemRow, pack: pack),
                    frequencyOrLevel: deriveFrequencyOrLevel(row: stemRow),
                    primarySense: primarySense.isEmpty ? chosen : primarySense,
                    secondarySenses: secondary,
                    collocations: collocations,
                    examplePairs: []
                )
                return DictionaryEntryMatch(
                    word: key,
                    resolvedLemma: candidateStem,
                    packPrimaryMeaning: chosen,
                    generalMeaning: general,
                    candidateSenses: senses,
                    structuredDetails: details
                )
            }
        }

        return nil
    }

    /// 修复屈折词形投毒：将 `direct` 与 `lemmaRow` 联合评估，避免偏门词形义项（如 `booking -> 预约演出合同`、`produces -> 过程管理`）覆盖常用核心义；
    /// 同时保护 `pack != .general` 下的精确专业命中（如 `.finance` 查 `reserves -> 准备金`）。
    private func buildFusedInflectionMatchLocked(
        key: String,
        direct: RawDictRow,
        lemma: String,
        lemmaRow: RawDictRow,
        pack: DictionaryPackKind
    ) -> DictionaryEntryMatch {
        let directDomain = domainColumnMeaning(from: direct, pack: pack)
        let lemmaDomain = domainColumnMeaning(from: lemmaRow, pack: pack)
        let directSenses = TranslationSanitizer.senseList(from: direct.g)
        let lemmaSenses = TranslationSanitizer.senseList(from: lemmaRow.g)
        let directDomains = specializedDomainCount(direct)
        let lemmaDomains = specializedDomainCount(lemmaRow)
        let directHasA = (direct.a?.isEmpty == false)
        let lemmaHasA = (lemmaRow.a?.isEmpty == false)

        let chosenMeaning: String
        let generalMeaning: String
        let orderedCandidates: [String]
        let effectiveRowForStats: RawDictRow
        let resolvedBadge: String?

        if pack != .general, let directDomain {
            // 保护精确专业命中：专业义项置顶，原形通用义附后
            chosenMeaning = directDomain
            generalMeaning = TranslationSanitizer.pureTranslation(
                (!directHasA && lemmaHasA) ? lemmaRow.g : direct.g
            )
            orderedCandidates = deduplicateSenses(
                TranslationSanitizer.senseList(from: directDomain)
                + directSenses
                + (lemmaDomain.map { TranslationSanitizer.senseList(from: $0) } ?? [])
                + lemmaSenses
                + allDomainSenses(direct)
                + allDomainSenses(lemmaRow)
            )
            effectiveRowForStats = direct
            resolvedBadge = pack.shortBadge
        } else if pack != .general, let lemmaDomain {
            // 当前词形缺失目标学科列，但原形存在该学科专有义
            chosenMeaning = lemmaDomain
            generalMeaning = TranslationSanitizer.pureTranslation(lemmaRow.g)
            orderedCandidates = deduplicateSenses(
                TranslationSanitizer.senseList(from: lemmaDomain)
                + lemmaSenses
                + directSenses
                + allDomainSenses(lemmaRow)
                + allDomainSenses(direct)
            )
            effectiveRowForStats = lemmaRow
            resolvedBadge = pack.shortBadge
        } else {
            // 通用或无目标专业列：检测当前屈折词形是否疑为冷门偏僻释义投毒
            let firstDirectLen = directSenses.first?.count ?? 0
            let directLooksPoisonedOrNarrow =
                (!directHasA && lemmaHasA && directSenses.count <= 2)
                || (directSenses.count == 1 && lemmaSenses.count >= 3 && (firstDirectLen >= 5 || lemmaDomains > directDomains))
                || (directSenses.count <= 2 && lemmaSenses.count >= 3 && directDomains <= 1 && lemmaDomains >= 3)

            if directLooksPoisonedOrNarrow {
                var primaryParts = Array(lemmaSenses.prefix(4))
                let isLongSingleOutlier = (directSenses.count == 1 && firstDirectLen >= 5)
                if !isLongSingleOutlier && (key.hasSuffix("ing") || key.hasSuffix("ed")) {
                    for s in directSenses.prefix(2) where !primaryParts.contains(s) {
                        primaryParts.append(s)
                    }
                }
                let primaryJoined = primaryParts.prefix(5).joined(separator: "；")
                chosenMeaning = primaryJoined.isEmpty ? TranslationSanitizer.pureTranslation(lemmaRow.g) : primaryJoined
                generalMeaning = TranslationSanitizer.pureTranslation(lemmaRow.g)
                orderedCandidates = deduplicateSenses(
                    primaryParts
                    + lemmaSenses
                    + directSenses
                    + allDomainSenses(lemmaRow)
                    + allDomainSenses(direct)
                )
                effectiveRowForStats = lemmaRow
                resolvedBadge = resolveDomainBadge(row: lemmaRow, pack: pack)
            } else {
                chosenMeaning = TranslationSanitizer.pureTranslation(direct.g)
                generalMeaning = chosenMeaning
                orderedCandidates = deduplicateSenses(
                    directSenses
                    + lemmaSenses
                    + allDomainSenses(direct)
                    + allDomainSenses(lemmaRow)
                )
                effectiveRowForStats = direct
                resolvedBadge = resolveDomainBadge(row: direct, pack: pack)
            }
        }

        let collocations = queryCollocationsLocked(bases: [lemma, direct.w])
        let primarySense = TranslationSanitizer.firstPrimarySense(from: chosenMeaning)
        let secondary = Array(orderedCandidates.filter { $0 != primarySense }.prefix(5))
        let details = StructuredDictionaryDetails(
            headword: direct.w,
            lemma: lemma,
            inflectionRelation: describeInflectionRelation(form: direct.w, lemma: lemma),
            phonetic: nil,
            domainBadge: resolvedBadge,
            frequencyOrLevel: deriveFrequencyOrLevel(row: effectiveRowForStats),
            primarySense: primarySense.isEmpty ? chosenMeaning : primarySense,
            secondarySenses: secondary,
            collocations: collocations,
            examplePairs: []
        )
        return DictionaryEntryMatch(
            word: direct.w,
            resolvedLemma: lemma,
            packPrimaryMeaning: chosenMeaning,
            generalMeaning: generalMeaning,
            candidateSenses: orderedCandidates,
            structuredDetails: details
        )
    }

    private func domainColumnMeaning(from row: RawDictRow, pack: DictionaryPackKind) -> String? {
        let raw: String? = switch pack {
        case .general: nil
        case .academic: row.a
        case .stem: row.s
        case .computerScience: row.c
        case .finance: row.f
        case .medical: row.m
        case .law: row.l
        }
        guard let raw else { return nil }
        let cleaned = TranslationSanitizer.pureTranslation(raw)
        return cleaned.isEmpty ? nil : cleaned
    }

    private func selectMeaning(from row: RawDictRow, pack: DictionaryPackKind) -> String {
        if let domain = domainColumnMeaning(from: row, pack: pack) {
            return domain
        }
        return TranslationSanitizer.pureTranslation(row.g)
    }

    private func allDomainSenses(_ row: RawDictRow) -> [String] {
        [row.a, row.s, row.c, row.f, row.m, row.l]
            .compactMap { $0 }
            .flatMap { TranslationSanitizer.senseList(from: $0) }
    }

    private func specializedDomainCount(_ row: RawDictRow) -> Int {
        var count = 0
        if row.c?.isEmpty == false { count += 1 }
        if row.s?.isEmpty == false { count += 1 }
        if row.f?.isEmpty == false { count += 1 }
        if row.m?.isEmpty == false { count += 1 }
        if row.l?.isEmpty == false { count += 1 }
        return count
    }

    private func resolveDomainBadge(row: RawDictRow, pack: DictionaryPackKind) -> String? {
        if pack != .general, domainColumnMeaning(from: row, pack: pack) != nil {
            return pack.shortBadge
        }
        var nonEmptyDomains: [String] = []
        if row.s?.isEmpty == false { nonEmptyDomains.append(DictionaryPackKind.stem.shortBadge) }
        if row.c?.isEmpty == false { nonEmptyDomains.append(DictionaryPackKind.computerScience.shortBadge) }
        if row.f?.isEmpty == false { nonEmptyDomains.append(DictionaryPackKind.finance.shortBadge) }
        if row.m?.isEmpty == false { nonEmptyDomains.append(DictionaryPackKind.medical.shortBadge) }
        if row.l?.isEmpty == false { nonEmptyDomains.append(DictionaryPackKind.law.shortBadge) }
        if nonEmptyDomains.count == 1 {
            return nonEmptyDomains[0]
        }
        if row.a?.isEmpty == false && nonEmptyDomains.isEmpty {
            return DictionaryPackKind.academic.shortBadge
        }
        return nil
    }

    private func deriveFrequencyOrLevel(row: RawDictRow) -> String {
        let hasA = (row.a?.isEmpty == false)
        let specialized = specializedDomainCount(row)
        if hasA && specialized >= 2 {
            return "核心高频"
        }
        if hasA && specialized >= 1 {
            return "学术常用"
        }
        if hasA {
            return "通用核心"
        }
        if specialized >= 1 {
            return "专业领域"
        }
        return "进阶词汇"
    }

    private func describeInflectionRelation(form: String, lemma: String) -> String {
        let f = form.lowercased()
        let l = lemma.lowercased()
        if f.hasSuffix("ing") {
            return "现在分词 / 动名词，原形 \(l)"
        }
        if f.hasSuffix("ed") || f.hasSuffix("ied") {
            return "过去式 / 分词，原形 \(l)"
        }
        if f.hasSuffix("s") || f.hasSuffix("es") || f.hasSuffix("ies") {
            return "复数 / 第三人称单数，原形 \(l)"
        }
        if f.hasSuffix("er") || f.hasSuffix("est") {
            return "比较级 / 最高级，原形 \(l)"
        }
        if f.hasSuffix("ly") {
            return "派生副词，原形 \(l)"
        }
        return "词形变体，原形 \(l)"
    }

    private func mergeCandidateSenses(primary: String, row: RawDictRow?) -> [String] {
        let allStrings = [primary, row?.g, row?.a, row?.s, row?.c, row?.f, row?.m, row?.l].compactMap { $0 }
        return deduplicateSenses(allStrings.flatMap { TranslationSanitizer.senseList(from: $0) })
    }

    private func deduplicateSenses(_ rawSenses: [String]) -> [String] {
        var combined: [String] = []
        var seen = Set<String>()
        for sense in rawSenses where !sense.isEmpty {
            if seen.insert(sense).inserted {
                combined.append(sense)
            }
        }
        return combined
    }

    /// 走 SQLite `entries` B-Tree 范围前缀检索（`WHERE w >= "\(base) " AND w < "\(base)!"`）提取最多 3 条真实搭配。
    private func queryCollocationsLocked(bases: [String]) -> [String] {
        guard let db = mainDB else { return [] }
        let sql = "SELECT w, g FROM entries WHERE w >= ? AND w < ? LIMIT 6;"
        guard let stmt = prepareOrReuseStmtLocked(cache: &stmtCollocations, db: db, sql: sql) else {
            return []
        }

        var results: [String] = []
        var seenPhrases = Set<String>()
        var seenBases = Set<String>()

        for rawBase in bases {
            let base = normalizeKey(rawBase)
            guard base.count >= 2,
                  !base.contains(" "),
                  base.unicodeScalars.allSatisfy({ $0.isASCII }),
                  seenBases.insert(base).inserted else {
                continue
            }
            let lowerBound = "\(base) "
            let upperBound = "\(base)!"
            sqlite3_reset(stmt)
            sqlite3_clear_bindings(stmt)
            sqlite3_bind_text(stmt, 1, lowerBound, -1, dictSqliteTransient)
            sqlite3_bind_text(stmt, 2, upperBound, -1, dictSqliteTransient)

            while sqlite3_step(stmt) == SQLITE_ROW {
                guard let wPtr = sqlite3_column_text(stmt, 0),
                      let gPtr = sqlite3_column_text(stmt, 1) else {
                    continue
                }
                let phrase = String(cString: wPtr)
                if phrase.contains("(") || phrase.contains(")") || phrase.contains("[") || phrase.contains("/") {
                    continue
                }
                let cleanGloss = TranslationSanitizer.firstPrimarySense(from: String(cString: gPtr))
                guard !cleanGloss.isEmpty else { continue }
                let lowerPhrase = phrase.lowercased()
                if seenPhrases.insert(lowerPhrase).inserted {
                    results.append("\(phrase) · \(cleanGloss)")
                    if results.count >= 3 {
                        sqlite3_reset(stmt)
                        return results
                    }
                }
            }
            sqlite3_reset(stmt)
        }
        return results
    }

    private func prepareOrReuseStmtLocked(
        cache: inout OpaquePointer?,
        db: OpaquePointer,
        sql: String
    ) -> OpaquePointer? {
        if let existing = cache {
            sqlite3_reset(existing)
            sqlite3_clear_bindings(existing)
            return existing
        }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            return nil
        }
        cache = stmt
        return stmt
    }

    private func queryCustomSingleLocked(key: String) -> String? {
        guard let cdb = customDB else { return nil }
        let sql = "SELECT tr FROM custom_entries WHERE w = ? LIMIT 1;"
        guard let stmt = prepareOrReuseStmtLocked(cache: &stmtCustomSingle, db: cdb, sql: sql) else {
            return nil
        }
        defer { sqlite3_reset(stmt) }
        sqlite3_bind_text(stmt, 1, key, -1, dictSqliteTransient)
        guard sqlite3_step(stmt) == SQLITE_ROW, let ptr = sqlite3_column_text(stmt, 0) else { return nil }
        let clean = TranslationSanitizer.pureTranslation(String(cString: ptr))
        return clean.isEmpty ? nil : clean
    }

    private func queryEntryRowLocked(key: String) -> RawDictRow? {
        guard let db = mainDB else { return nil }
        let sql = "SELECT w, g, a, c, s, f, m, l FROM entries WHERE w = ? LIMIT 1;"
        guard let stmt = prepareOrReuseStmtLocked(cache: &stmtEntryRow, db: db, sql: sql) else {
            return nil
        }
        defer { sqlite3_reset(stmt) }
        sqlite3_bind_text(stmt, 1, key, -1, dictSqliteTransient)
        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
        return readRawRowLocked(stmt: stmt)
    }

    private func queryLemmaLocked(form: String) -> String? {
        guard let db = mainDB else { return nil }
        let sql = "SELECT lemma FROM lemmas WHERE form = ? LIMIT 1;"
        guard let stmt = prepareOrReuseStmtLocked(cache: &stmtLemma, db: db, sql: sql) else {
            return nil
        }
        defer { sqlite3_reset(stmt) }
        sqlite3_bind_text(stmt, 1, form, -1, dictSqliteTransient)
        guard sqlite3_step(stmt) == SQLITE_ROW, let ptr = sqlite3_column_text(stmt, 0) else { return nil }
        return String(cString: ptr)
    }

    private func readRawRowLocked(stmt: OpaquePointer?) -> RawDictRow? {
        guard let stmt,
              let wPtr = sqlite3_column_text(stmt, 0),
              let gPtr = sqlite3_column_text(stmt, 1) else {
            return nil
        }
        func opt(_ idx: Int32) -> String? {
            guard let ptr = sqlite3_column_text(stmt, idx) else { return nil }
            let str = String(cString: ptr)
            return str.isEmpty ? nil : str
        }
        return RawDictRow(
            w: String(cString: wPtr),
            g: String(cString: gPtr),
            a: opt(2),
            c: opt(3),
            s: opt(4),
            f: opt(5),
            m: opt(6),
            l: opt(7)
        )
    }

    private func queryCountLocked(db: OpaquePointer?, sql: String) -> Int {
        guard let db else { return 0 }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return 0 }
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_ROW else { return 0 }
        return Int(sqlite3_column_int64(stmt, 0))
    }

    private func ruleStems(for word: String) -> [String] {
        var stems: [String] = []
        if word.hasSuffix("'s") || word.hasSuffix("’s") {
            stems.append(String(word.dropLast(2)))
        }
        if word.hasSuffix("ies"), word.count > 4 {
            stems.append(String(word.dropLast(3)) + "y")
        }
        if word.hasSuffix("ves"), word.count > 4 {
            stems.append(String(word.dropLast(3)) + "f")
            stems.append(String(word.dropLast(3)) + "fe")
        }
        if word.hasSuffix("es"), word.count > 3 {
            stems.append(String(word.dropLast(2)))
        }
        if word.hasSuffix("s"), !word.hasSuffix("ss"), word.count > 2 {
            stems.append(String(word.dropLast(1)))
        }
        if word.hasSuffix("ied"), word.count > 4 {
            stems.append(String(word.dropLast(3)) + "y")
        }
        if word.hasSuffix("ed"), word.count > 4 {
            let b2 = String(word.dropLast(2))
            stems.append(b2)
            stems.append(String(word.dropLast(1)))
            if b2.count >= 3, b2.last == b2.dropLast().last {
                stems.append(String(b2.dropLast()))
            }
        }
        if word.hasSuffix("ing"), word.count > 5 {
            let b3 = String(word.dropLast(3))
            stems.append(b3)
            stems.append(b3 + "e")
            if b3.count >= 3, b3.last == b3.dropLast().last {
                stems.append(String(b3.dropLast()))
            }
        }
        if word.hasSuffix("ily"), word.count > 5 {
            stems.append(String(word.dropLast(3)) + "y")
        }
        if word.hasSuffix("ly"), word.count > 4 {
            let b2 = String(word.dropLast(2))
            stems.append(b2)
            stems.append(b2 + "le")
        }
        if word.hasSuffix("er"), word.count > 4 {
            let b2 = String(word.dropLast(2))
            stems.append(b2)
            stems.append(b2 + "e")
        }
        if word.hasSuffix("est"), word.count > 5 {
            let b3 = String(word.dropLast(3))
            stems.append(b3)
            stems.append(b3 + "e")
        }
        return stems
    }

    private func parseCSVRow(_ line: String) -> [String] {
        var result: [String] = []
        var current = ""
        var inQuotes = false
        for ch in line {
            if ch == "\"" {
                inQuotes.toggle()
            } else if ch == "," && !inQuotes {
                result.append(current)
                current = ""
            } else {
                current.append(ch)
            }
        }
        result.append(current)
        return result
    }
}
