import Foundation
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
        "在当前句", "需结合邻近名词", "中文词条", "英文基础词汇", "后缀构词"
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

        // 若含残缺括弧则平滑去掉空括弧及多余符号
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

    /// 极少数生僻专名/造词离线音译保底（绝不输出说明句）。
    public static func transliterateEnglishToken(_ token: String) -> String {
        let lower = token.lowercased().trimmingCharacters(in: .punctuationCharacters)
        guard !lower.isEmpty else { return token }
        if lower.allSatisfy({ $0.isNumber || $0 == "." || $0 == "," || $0 == "-" }) {
            return lower
        }
        let chunks: [(prefix: String, zh: String)] = [
            ("tion", "申"), ("sion", "森"), ("ment", "门特"), ("ness", "尼斯"), ("less", "莱斯"),
            ("ph", "夫"), ("ch", "奇"), ("sh", "什"), ("th", "斯"), ("qu", "夸"),
            ("wh", "怀"), ("kn", "尼"), ("wr", "瑞"), ("ck", "克"), ("ng", "恩"),
            ("oo", "乌"), ("ee", "伊"), ("ea", "伊"), ("ai", "艾"), ("au", "奥"),
            ("ou", "奥"), ("ow", "奥"), ("ar", "阿尔"), ("er", "尔"), ("or", "奥尔"),
            ("a", "阿"), ("b", "布"), ("c", "克"), ("d", "德"), ("e", "埃"),
            ("f", "弗"), ("g", "格"), ("h", "赫"), ("i", "伊"), ("j", "杰"),
            ("k", "克"), ("l", "尔"), ("m", "姆"), ("n", "恩"), ("o", "奥"),
            ("p", "普"), ("q", "库"), ("r", "尔"), ("s", "斯"), ("t", "特"),
            ("u", "尤"), ("v", "维"), ("w", "瓦"), ("x", "克斯"), ("y", "伊"), ("z", "兹")
        ]
        var idx = lower.startIndex
        var out = ""
        while idx < lower.endIndex {
            let slice = lower[idx...]
            if let hit = chunks.first(where: { slice.hasPrefix($0.prefix) }) {
                out += hit.zh
                idx = lower.index(idx, offsetBy: hit.prefix.count)
            } else {
                idx = lower.index(after: idx)
            }
            if out.count >= 6 { break }
        }
        return out.isEmpty ? token : out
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

    public init(
        word: String,
        resolvedLemma: String?,
        packPrimaryMeaning: String,
        generalMeaning: String,
        candidateSenses: [String],
        fromCustomPack: Bool = false
    ) {
        self.word = word
        self.resolvedLemma = resolvedLemma
        self.packPrimaryMeaning = packPrimaryMeaning
        self.generalMeaning = generalMeaning
        self.candidateSenses = candidateSenses
        self.fromCustomPack = fromCustomPack
    }
}

/// 多领域 29.8 万+ 词条离线词典引擎：
/// - 首次访问将包内 raw-deflate 压缩词库 `yuewen_dicts_v1.sqlite.zlib` 解压至应用支持目录，以只读 B-Tree 毫秒查询（低内存占用）；
/// - 支持 7 大通用/专业词库实时切换与用户自定义 CSV/JSON 词表导入；
/// - 内置 6.1 万+ 词形还原表（`lemmas`）+ 规则词干剥离，确保全词域覆盖。
public final class DictionaryDatabaseService: @unchecked Sendable {
    public static let shared = DictionaryDatabaseService()

    private let lock = NSLock()
    private var mainDB: OpaquePointer?
    private var customDB: OpaquePointer?
    private let workingDirectory: URL
    private let customSQLiteURL: URL
    private var isInitialized = false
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

    private let bundleRef: Bundle

    deinit {
        lock.lock()
        if let db = mainDB { sqlite3_close(db) }
        if let cdb = customDB { sqlite3_close(cdb) }
        lock.unlock()
    }

    public var totalEntryCount: Int {
        lock.lock()
        ensureOpenLocked()
        let count = cachedEntryCount
        lock.unlock()
        return count
    }

    public var totalLemmaCount: Int {
        lock.lock()
        ensureOpenLocked()
        let count = cachedLemmaCount
        lock.unlock()
        return count
    }

    public var customEntryCount: Int {
        lock.lock()
        ensureOpenLocked()
        let count = cachedCustomEntryCount
        lock.unlock()
        return count
    }

    /// 单次加锁返回内置词条、词形还原表与自定义词表统计（避免 SwiftUI 视图反复触发 SQLite 全表计数）。
    public func statsSnapshot() -> (entries: Int, lemmas: Int, custom: Int) {
        lock.lock()
        ensureOpenLocked()
        let snapshot = (cachedEntryCount, cachedLemmaCount, cachedCustomEntryCount)
        lock.unlock()
        return snapshot
    }

    /// 严格按当前选定词典分库优先查词；若分库未收录特定释义则回落通用综合大词典与词形还原。
    public func lookup(wordOrPhrase raw: String, pack: DictionaryPackKind = .general) -> DictionaryEntryMatch? {
        let key = normalizeKey(raw)
        guard !key.isEmpty else { return nil }

        let cacheKey = "\(pack.rawValue)|\(key)"
        lock.lock()
        ensureOpenLocked()
        if let hit = hotLookupCache[cacheKey] {
            lock.unlock()
            return hit
        }

        let match = performLookupLocked(key: key, pack: pack)
        if let match {
            if hotLookupCache.count >= maxHotCacheCount {
                hotLookupCache.removeAll(keepingCapacity: true)
            }
            hotLookupCache[cacheKey] = match
        }
        lock.unlock()
        return match
    }

    public func containsMultiWordPhrase(_ phrase: String) -> Bool {
        let key = normalizeKey(phrase)
        guard key.contains(" ") else { return false }
        lock.lock()
        ensureOpenLocked()
        let hitCustom = queryCustomSingleLocked(key: key) != nil
        let hitMain = hitCustom || queryEntryRowLocked(key: key) != nil
        lock.unlock()
        return hitMain
    }

    /// 精确词表/词形命中检测（不启用启发式去后缀 `ruleStems`，专用于粘连分词 DP 防止如 `placest` 误判为 `place`）。
    public func containsExactWordOrLemma(_ raw: String) -> Bool {
        exactWordSegmentationMeta(raw).exists
    }

    /// 精确词表/词形词频特征（无缓存污染、无启发式词干猜测），专供粘连文本 DP 分词权衡高频学术词与生僻缩写。
    public func exactWordSegmentationMeta(_ raw: String) -> (exists: Bool, hasAcademic: Bool, domainCount: Int, glossLength: Int) {
        let key = normalizeKey(raw)
        guard !key.isEmpty else { return (false, false, 0, 0) }
        lock.lock()
        ensureOpenLocked()
        if queryCustomSingleLocked(key: key) != nil {
            lock.unlock()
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
            let glossLen = row.g.count
            lock.unlock()
            return (true, hasAcademic, domains, glossLen)
        }
        if queryLemmaLocked(form: key) != nil {
            lock.unlock()
            return (true, true, 1, 8)
        }
        lock.unlock()
        return (false, false, 0, 0)
    }

    public func searchEntries(keyword rawQuery: String, pack: DictionaryPackKind = .general, limit: Int = 50) -> [(word: String, translation: String)] {
        let q = normalizeKey(rawQuery)
        guard !q.isEmpty else { return [] }
        let cappedLimit = max(1, min(200, limit))
        lock.lock()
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

        lock.unlock()
        return results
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

        lock.lock()
        ensureOpenLocked()
        guard let cdb = customDB else {
            lock.unlock()
            return 0
        }
        sqlite3_exec(cdb, "BEGIN IMMEDIATE TRANSACTION;", nil, nil, nil)
        let sql = "INSERT OR REPLACE INTO custom_entries (w, tr) VALUES (?, ?);"
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(cdb, sql, -1, &stmt, nil) == SQLITE_OK {
            for (w, tr) in pairs {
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
        lock.unlock()
        return pairs.count
    }

    public func clearCustomGlossary() {
        lock.lock()
        ensureOpenLocked()
        if let cdb = customDB {
            sqlite3_exec(cdb, "DELETE FROM custom_entries;", nil, nil, nil)
        }
        cachedCustomEntryCount = 0
        hotLookupCache.removeAll()
        lock.unlock()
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

        // 打开或初始化用户自定义扩展词库
        var cHandle: OpaquePointer?
        if sqlite3_open_v2(customSQLiteURL.path, &cHandle, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK {
            sqlite3_exec(cHandle, "CREATE TABLE IF NOT EXISTS custom_entries (w TEXT PRIMARY KEY NOT NULL, tr TEXT NOT NULL) WITHOUT ROWID;", nil, nil, nil)
            customDB = cHandle
            cachedCustomEntryCount = queryCountLocked(db: cHandle, sql: "SELECT COUNT(*) FROM custom_entries;")
        } else if let cHandle {
            sqlite3_close(cHandle)
        }

        // 解压并打开内置 29.8 万词多领域开源词典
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
            if sqlite3_open_v2(targetSQLite.path, &mHandle, SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK {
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
            let general = row?.g ?? customHit
            let senses = mergeCandidateSenses(primary: customHit, row: row)
            return DictionaryEntryMatch(
                word: key,
                resolvedLemma: nil,
                packPrimaryMeaning: customHit,
                generalMeaning: general,
                candidateSenses: senses,
                fromCustomPack: true
            )
        }

        if let direct = queryEntryRowLocked(key: key) {
            let chosen = selectMeaning(from: direct, pack: pack)
            let senses = mergeCandidateSenses(primary: chosen, row: direct)
            return DictionaryEntryMatch(
                word: direct.w,
                resolvedLemma: nil,
                packPrimaryMeaning: chosen,
                generalMeaning: TranslationSanitizer.pureTranslation(direct.g),
                candidateSenses: senses
            )
        }

        if let lemma = queryLemmaLocked(form: key) {
            if let lemmaRow = queryEntryRowLocked(key: lemma) {
                let chosen = selectMeaning(from: lemmaRow, pack: pack)
                let senses = mergeCandidateSenses(primary: chosen, row: lemmaRow)
                return DictionaryEntryMatch(
                    word: key,
                    resolvedLemma: lemma,
                    packPrimaryMeaning: chosen,
                    generalMeaning: TranslationSanitizer.pureTranslation(lemmaRow.g),
                    candidateSenses: senses
                )
            }
        }

        for candidateStem in ruleStems(for: key) {
            if let stemRow = queryEntryRowLocked(key: candidateStem) {
                let chosen = selectMeaning(from: stemRow, pack: pack)
                let senses = mergeCandidateSenses(primary: chosen, row: stemRow)
                return DictionaryEntryMatch(
                    word: key,
                    resolvedLemma: candidateStem,
                    packPrimaryMeaning: chosen,
                    generalMeaning: TranslationSanitizer.pureTranslation(stemRow.g),
                    candidateSenses: senses
                )
            }
        }

        return nil
    }

    private func selectMeaning(from row: RawDictRow, pack: DictionaryPackKind) -> String {
        let domainSpecific: String? = switch pack {
        case .general: nil
        case .academic: row.a
        case .stem: row.s
        case .computerScience: row.c
        case .finance: row.f
        case .medical: row.m
        case .law: row.l
        }
        if let domainSpecific {
            let cleanedDomain = TranslationSanitizer.pureTranslation(domainSpecific)
            if !cleanedDomain.isEmpty {
                return cleanedDomain
            }
        }
        return TranslationSanitizer.pureTranslation(row.g)
    }

    private func mergeCandidateSenses(primary: String, row: RawDictRow?) -> [String] {
        var combined: [String] = []
        var seen = Set<String>()
        let allStrings = [primary, row?.g, row?.a, row?.s, row?.c, row?.f, row?.m, row?.l].compactMap { $0 }
        for raw in allStrings {
            for sense in TranslationSanitizer.senseList(from: raw) {
                if seen.insert(sense).inserted {
                    combined.append(sense)
                }
            }
        }
        return combined
    }

    private func queryCustomSingleLocked(key: String) -> String? {
        guard let cdb = customDB else { return nil }
        let sql = "SELECT tr FROM custom_entries WHERE w = ? LIMIT 1;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(cdb, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, key, -1, dictSqliteTransient)
        guard sqlite3_step(stmt) == SQLITE_ROW, let ptr = sqlite3_column_text(stmt, 0) else { return nil }
        let clean = TranslationSanitizer.pureTranslation(String(cString: ptr))
        return clean.isEmpty ? nil : clean
    }

    private func queryEntryRowLocked(key: String) -> RawDictRow? {
        guard let db = mainDB else { return nil }
        let sql = "SELECT w, g, a, c, s, f, m, l FROM entries WHERE w = ? LIMIT 1;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, key, -1, dictSqliteTransient)
        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
        return readRawRowLocked(stmt: stmt)
    }

    private func queryLemmaLocked(form: String) -> String? {
        guard let db = mainDB else { return nil }
        let sql = "SELECT lemma FROM lemmas WHERE form = ? LIMIT 1;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(stmt) }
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
