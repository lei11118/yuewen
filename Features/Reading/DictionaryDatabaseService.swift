import Compression
import Foundation
import NaturalLanguage
import os
import SQLite3

private let dictSqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

// MARK: - DictionaryPackKind M2 Domain Extensions

public extension DictionaryPackKind {
    /// M2 去词典化单字领域微标（仅用于词卡与领域权重匹配，`.general` 返回 `nil`）。
    var singleCharDomainTag: String? {
        switch self {
        case .general: return nil
        case .academic: return "学"
        case .stem: return "数"
        case .computerScience: return "计"
        case .finance: return "金"
        case .medical: return "医"
        case .law: return "法"
        }
    }

    /// 对应 `yuewen_dicts_v2.sqlite` 的 `domain_mask` 位掩码。
    var v2DomainMask: UInt16 {
        switch self {
        case .general: return 0
        case .academic: return (1 << 0) | (1 << 12)
        case .stem: return (1 << 1) | (1 << 2) | (1 << 3) | (1 << 4) | (1 << 5)
        case .computerScience: return (1 << 6)
        case .finance: return (1 << 7)
        case .medical: return (1 << 8)
        case .law: return (1 << 9)
        }
    }

    /// 去词典化领域偏好标签（避免在 UI 呈现「多词典/品牌」概念）。
    var unifiedDomainWeightLabel: String {
        switch self {
        case .general: return "全领域"
        case .academic: return "学术"
        case .stem: return "数理"
        case .computerScience: return "计算"
        case .finance: return "金融"
        case .medical: return "医学"
        case .law: return "法学"
        }
    }
}

// MARK: - TranslationSanitizer

/// 译文纯净度过滤器：严禁任何词典品牌名（牛津/柯林斯/朗文等）、非翻译语法说明、词性标签（n./v./名词/介词）、提示语或残缺括号混入展示层。
public enum TranslationSanitizer {
    private static let posRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: "(?:(?<=^)|(?<=[\\s；;，,]))(?:n\\./v\\.|vt\\./vi\\.|vi\\./vt\\.|prop\\.n\\.|vbl\\.(?:[a-z]+(?=[\\s\\p{Han}]))?|pl(?=\\s)|(?:noun|verb|adj|adv|prep|conj|pron|art|num|interj|int|aux|modal|abbr|prop|phr|vbl|vt|vi|pl|n|v|a)\\s*\\.|&(?=\\s|[a-z]{1,4}\\.))\\s*",
        options: [.caseInsensitive]
    )
    private static let brandLabelRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: "(?:【\\s*(?:牛津|柯林斯|朗文|韦氏|剑桥|有道|金山|新牛津|牛津高阶|柯林斯高阶)[^】]{0,24}】|\\[\\s*(?:牛津|柯林斯|朗文|韦氏|剑桥|Oxford|Collins|Longman|Webster|CEDICT|ECDICT|Wiktionary)[^\\]]{0,32}\\]|(?:^|(?<=[\\s；;，,]))(?:新?牛津(?:高阶|英汉|双解|词典)|柯林斯(?:高阶|双解|词典)?|朗文(?:当代|词典)?|韦氏(?:词典)?|剑桥(?:高阶|词典)?|有道词典|金山词霸|通用词库|学术词库|词典索引|Oxford(?:\\s+Dictionary)?|Collins(?:\\s+COBUILD)?|Longman|Merriam-Webster|CEDICT|ECDICT|Wiktionary)\\s*[·:：\\-—|｜]?\\s*)",
        options: [.caseInsensitive]
    )
    private static let bracketRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: "\\[[^\\[\\]]{0,48}\\]|<[^<>]{0,64}>|【[^【】]{0,48}】|〔[^〔〕]{0,48}〕"
    )
    private static let grammarParensRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: "[（(][^()（）]{0,64}(?:此处指|文中指|语境指|复数|单数|过去式|过去分词|现在分词|第三人称|词形|非正式|简称|缩写|俗|旧|古|方|喻|常配|后接|需结合|可点|支持点按|查询|例句|常见于|名词|动词|形容词|副词|介词|连词|冠词|代词|固定搭配|牛津|柯林斯|朗文|韦氏)[()（）]*"
    )
    private static let leadingLabelRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: "^(?:(?:固定搭配|高频搭配|学术/数学|学术搭配|微积分核心|微积分法则|数学术语|物理科学|物理术语|金融术语|金融短语|学习科学|神经科学|认知心理学|工程力学|学术阅读|记忆科学|目的搭配|举例搭配|并列搭配|转折搭配|介词搭配|因果搭配|教育学术|高频学术|常见表达|常用搭配|已收藏词典释义|语境释义|全大写专名/简称|专有名词|机构或地理专名|抽象概念名词|性质修饰形容词|方式或程度副词|词项|复合表达|英文词汇|不定冠词|定冠词|介词|系动词|助动词|情态动词|否定词|权威学术出版体系)\\s*[·:：\\-—]?\\s*)+"
    )
    private static let grammarNoteSegmentRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: "(?:的(?:名词)?复数(?:形式|形)?$|的过去式(?:或过去分词)?(?:形式)?$|的过去分词(?:形式)?$|的现在分词(?:及动名词|形式)?$|的动名词(?:形式)?$|的比较级(?:形式)?$|的最高级(?:形式)?$|第[123一二三、]+人称.*(?:单数|复数|现在式|现在时|直说法)|的单数第[123一二三]人称|的变形$|的变体$|^[A-Za-z0-9'\\-.\\s]+的(?:缩略|缩写)(?:词)?$)"
    )
    private static let leadingLowerHeadwordPrefixRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: "^[a-z]{2,24}(?=[\\p{Han}])"
    )
    private static let trailingAbbrSuffixRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: "\\s*的(?:缩略|缩写)(?:词)?$"
    )

    private static let grammarWords: Set<String> = [
        "名词", "动词", "及物动词", "不及物动词", "形容词", "副词", "介词", "连词", "冠词",
        "不定冠词", "定冠词", "系动词", "否定词", "代词", "数词", "感叹词", "助动词", "情态动词", "专有名词",
        "缩略语", "缩写", "短语", "固定搭配", "过去式", "过去分词", "现在分词", "动名词", "复数",
        "复数形式", "比较级形式", "最高级形式", "第三人称单数", "抽象名词", "性质形容词", "方式副词",
        "saved", "word", "prop.", "vbl."
    ]

    private static let noiseSubstrings: [String] = [
        "语义指向", "可点", "支持点按", "点击卡片", "获取更详尽", "接入系统翻译",
        "在当前句", "需结合邻近名词", "中文词条", "英文基础词汇", "后缀构词",
        "基础直译模式未注入上下文", "配置兼容 API 可开启语境消歧",
        "牛津词典", "柯林斯", "朗文词典", "韦氏词典", "通用词库", "学术词库", "词典索引"
    ]

    public static let allowedDomainTags: Set<String> = [
        "医", "法", "数", "金", "俚", "口", "计", "工", "物", "化", "生", "教", "学", "自"
    ]

    private static let bannedBrandLeakFragments: [String] = [
        "牛津词典", "牛津高阶", "牛津英汉", "牛津双解", "新牛津",
        "柯林斯", "朗文", "韦氏", "剑桥词典", "有道词典", "金山词霸",
        "通用词库", "学术词库", "词典索引",
        "collins", "longman", "merriam-webster", "cedict", "ecdict", "wiktionary"
    ]

    /// 净化成纯翻译结果，绝不输出任何词典品牌、非翻译说明文字、词性标识或引导废话。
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
            text = replacingMatches(brandLabelRegex, in: text, with: "")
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
            var working = item
            if !working.contains("["), let closeIdx = working.firstIndex(of: "]") {
                let after = String(working[working.index(after: closeIdx)...])
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                working = after.isEmpty ? working.replacingOccurrences(of: "]", with: "") : after
            }
            if !working.contains("]"), let openIdx = working.firstIndex(of: "[") {
                let before = String(working[..<openIdx])
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !before.isEmpty {
                    working = before
                }
            }
            var clean = replacingMatches(brandLabelRegex, in: working, with: "")
            clean = replacingMatches(posRegex, in: clean, with: "")
            clean = replacingMatches(leadingLabelRegex, in: clean, with: "")
            clean = clean
                .replacingOccurrences(of: "(", with: "")
                .replacingOccurrences(of: ")", with: "")
                .replacingOccurrences(of: "（", with: "")
                .replacingOccurrences(of: "）", with: "")
                .replacingOccurrences(of: "[", with: "")
                .replacingOccurrences(of: "]", with: "")
                .replacingOccurrences(of: "<", with: "")
                .replacingOccurrences(of: ">", with: "")
                .replacingOccurrences(of: "【", with: "")
                .replacingOccurrences(of: "】", with: "")
                .replacingOccurrences(of: "〔", with: "")
                .replacingOccurrences(of: "〕", with: "")
                .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ":：.、·•—-=")))
            if clean.isEmpty || grammarWords.contains(clean.lowercased()) {
                continue
            }
            if isPureGrammarNoteSegment(clean) {
                continue
            }
            clean = replacingMatches(trailingAbbrSuffixRegex, in: clean, with: "")
            clean = replacingMatches(leadingLowerHeadwordPrefixRegex, in: clean, with: "")
                .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ":：.、·•—-=")))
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

    /// 规范化领域微标：严格收敛为单字领域标签（`医`/`法`/`数`/`金`/`俚`/`口`/`计`/`工`/`物`/`化`/`生`/`教`/`学`），杜绝词典品牌或冗长标签。
    public static func sanitizeSingleDomainTag(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if allowedDomainTags.contains(trimmed) {
            return trimmed
        }
        switch trimmed {
        case "通用词库", "全领域":
            return nil
        case "学术词库", "学术":
            return "学"
        case "数理工程", "数理", "数学":
            return "数"
        case "计算机", "计算":
            return "计"
        case "金融经管", "金融":
            return "金"
        case "医学生物", "医学":
            return "医"
        case "法学词汇", "法学":
            return "法"
        case "自定义词表", "个人收藏":
            return "自"
        default:
            if let first = trimmed.first, allowedDomainTags.contains(String(first)) {
                return String(first)
            }
            return nil
        }
    }

    /// 检测展示文本中是否意外泄漏任何词典品牌或标签噪音（供运行时审计与单测断言）。
    public static func containsBannedDictionaryBrand(_ text: String) -> Bool {
        let lower = text.lowercased()
        if bannedBrandLeakFragments.contains(where: { lower.contains($0) }) {
            return true
        }
        return false
    }

    /// 彻底禁用机械字母拼读假音译：未命中词库与词干还原的英文词安全保留原词，绝不编造伪汉字音译。
    public static func transliterateEnglishToken(_ token: String) -> String {
        token.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func isPureGrammarNoteSegment(_ segment: String) -> Bool {
        guard let regex = grammarNoteSegmentRegex else { return false }
        let range = NSRange(location: 0, length: (segment as NSString).length)
        return regex.firstMatch(in: segment, range: range) != nil
    }

    private static func replacingMatches(_ regex: NSRegularExpression?, in text: String, with replacement: String) -> String {
        guard let regex else { return text }
        let range = NSRange(location: 0, length: (text as NSString).length)
        return regex.stringByReplacingMatches(in: text, range: range, withTemplate: replacement)
    }
}

// MARK: - DictionaryEntryMatch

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

// MARK: - Compact Phrase & Discontinuous Template Automaton (<12MB RAM, <1ms probe)

public struct PhraseProbeMatch: Equatable, Sendable {
    public let phraseID: UInt32
    public let isBuiltin: Bool
    public let kind: UInt8
    public let domainMask: UInt16
    public let startTokenIndex: Int
    public let endTokenIndex: Int
    public let anchorTokenIndices: [Int]
    public let wildcardSkipCount: Int

    public var isDiscontinuous: Bool {
        kind == 1 || wildcardSkipCount > 0
    }
}

public struct PhraseBuiltinRecord: Equatable, Sendable {
    public let pattern: String
    public let gloss: String
    public let domainMask: UInt16
    public let kind: UInt8
}

/// 紧凑扁平词级前缀/通配符模板自动机：
/// - 16 字节定长节点 + 连续 UTF-8 词表竞技场 + 开放寻址首词哈希表；
/// - 150,000+ 短语与非连续短语动词模板（如 `take * into account`）常驻内存严格 `< 12 MB`，单次探测 `< 1 ms`。
public struct PhraseTemplateAutomaton: Sendable {
    private struct PackedNode: Sendable {
        var wordID: UInt32             // 0 = 通配符 '*', >=1 = 词表 tokenID
        var firstChild: UInt32         // packedNodes 连续子节点起始索引
        var phraseID: UInt32           // 0 = 非终结符; bit 31 = 内置兜底标志; 低 31 位 = SQLite phrases.id 或内置表下标+1
        var childCountAndFlags: UInt32 // bits 0..15: childCount; bit 16: hasWildcard; bits 17..18: kind; bits 19..31: domainMask
    }

    private static let notFoundTokenID: UInt32 = UInt32.max
    private static let wildcardTokenID: UInt32 = 0
    private static let builtinFlagBit: UInt32 = 0x8000_0000

    private let nodes: ContiguousArray<PackedNode>
    private let tokenBytes: ContiguousArray<UInt8>
    private let tokenOffsets: ContiguousArray<UInt32>
    private let tokenHashSlots: ContiguousArray<UInt32>
    private let rootHashSlots: ContiguousArray<UInt32>
    private let builtinRecords: [PhraseBuiltinRecord]
    public let phraseCount: Int

    public init() {
        self.nodes = [PackedNode(wordID: 0, firstChild: 0, phraseID: 0, childCountAndFlags: 0)]
        self.tokenBytes = []
        self.tokenOffsets = [0]
        self.tokenHashSlots = []
        self.rootHashSlots = []
        self.builtinRecords = []
        self.phraseCount = 0
    }

    private init(
        nodes: ContiguousArray<PackedNode>,
        tokenBytes: ContiguousArray<UInt8>,
        tokenOffsets: ContiguousArray<UInt32>,
        tokenHashSlots: ContiguousArray<UInt32>,
        rootHashSlots: ContiguousArray<UInt32>,
        builtinRecords: [PhraseBuiltinRecord],
        phraseCount: Int
    ) {
        self.nodes = nodes
        self.tokenBytes = tokenBytes
        self.tokenOffsets = tokenOffsets
        self.tokenHashSlots = tokenHashSlots
        self.rootHashSlots = rootHashSlots
        self.builtinRecords = builtinRecords
        self.phraseCount = phraseCount
    }

    public var isEmpty: Bool { phraseCount == 0 }

    /// 精确计算自动机常驻内存字节数（节点数组 + 词表字节缓冲 + 哈希槽位），用于内存预算守卫与性能基准测试。
    public var estimatedMemoryBytes: Int {
        let nodeBytes = nodes.count * MemoryLayout<PackedNode>.stride
        let vocabBytes = tokenBytes.count + tokenOffsets.count * MemoryLayout<UInt32>.stride
        let hashBytes = (tokenHashSlots.count + rootHashSlots.count) * MemoryLayout<UInt32>.stride
        return nodeBytes + vocabBytes + hashBytes
    }

    public func builtinRecord(for phraseID: UInt32) -> PhraseBuiltinRecord? {
        guard (phraseID & Self.builtinFlagBit) != 0 else { return nil }
        let idx = Int(phraseID & ~Self.builtinFlagBit)
        guard idx >= 0 && idx < builtinRecords.count else { return nil }
        return builtinRecords[idx]
    }

    /// 探测围绕 `hoverTokenIndex` 的最佳连续短语或非连续动词搭配模板（零堆分配探测路径，`< 1ms`）。
    public func matchBest(
        tokens: [String],
        lemmas: [String?] = [],
        canBridgeToNext: [Bool],
        hoverTokenIndex: Int,
        preferredDomainMask: UInt16 = 0,
        maxWildcardGap: Int = 5
    ) -> PhraseProbeMatch? {
        matchAll(
            tokens: tokens,
            lemmas: lemmas,
            canBridgeToNext: canBridgeToNext,
            hoverTokenIndex: hoverTokenIndex,
            preferredDomainMask: preferredDomainMask,
            maxWildcardGap: maxWildcardGap
        ).first
    }

    public func matchAll(
        tokens: [String],
        lemmas: [String?] = [],
        canBridgeToNext: [Bool],
        hoverTokenIndex: Int,
        preferredDomainMask: UInt16 = 0,
        maxWildcardGap: Int = 5
    ) -> [PhraseProbeMatch] {
        guard !isEmpty, hoverTokenIndex >= 0, hoverTokenIndex < tokens.count else { return [] }

        let winStart = max(0, hoverTokenIndex - 7)
        let winEnd = min(tokens.count, hoverTokenIndex + 8)
        let winLen = winEnd - winStart
        guard winLen >= 2, winLen <= 15 else { return [] }
        let hoverRel = hoverTokenIndex - winStart

        var rawIDs = [UInt32](repeating: Self.notFoundTokenID, count: winLen)
        var lemmaIDs = [UInt32](repeating: Self.notFoundTokenID, count: winLen)
        for rel in 0..<winLen {
            let absIdx = winStart + rel
            rawIDs[rel] = lookupTokenID(tokens[absIdx])
            if absIdx < lemmas.count, let lem = lemmas[absIdx], !lem.isEmpty {
                let lID = lookupTokenID(lem)
                if lID != rawIDs[rel] {
                    lemmaIDs[rel] = lID
                }
            }
        }

        struct Candidate {
            var phraseID: UInt32
            var kind: UInt8
            var domainMask: UInt16
            var anchorMask: UInt16
            var startRel: Int
            var endRel: Int
            var wildcardSkips: Int
            var score: Int
        }

        var candidates: [Candidate] = []
        candidates.reserveCapacity(4)

        func explore(
            nodeIdx: UInt32,
            pos: Int,
            startRel: Int,
            anchorMask: UInt16,
            wildcardSkips: Int,
            wildcardSlots: Int,
            lemmaPenalty: Int
        ) {
            let node = nodes[Int(nodeIdx)]
            if node.phraseID != 0 && (anchorMask & (UInt16(1) << hoverRel)) != 0 {
                let packedMeta = node.childCountAndFlags
                let kind = UInt8((packedMeta >> 17) & 0x3)
                let domainMask = UInt16((packedMeta >> 19) & 0x1FFF)
                let anchorCount = anchorMask.nonzeroBitCount
                if anchorCount >= 2 {
                    let exactBonus = (wildcardSkips == 0 && kind != 1) ? 120 : (wildcardSkips == 0 ? 90 : 50)
                    let domainBonus = (preferredDomainMask != 0 && (domainMask & preferredDomainMask) != 0) ? 15 : 0
                    let score = exactBonus + anchorCount * 35 - wildcardSkips * 3 - lemmaPenalty * 4 + domainBonus
                    candidates.append(Candidate(
                        phraseID: node.phraseID,
                        kind: kind,
                        domainMask: domainMask,
                        anchorMask: anchorMask,
                        startRel: startRel,
                        endRel: pos,
                        wildcardSkips: wildcardSkips,
                        score: score
                    ))
                }
            }

            let childCount = Int(node.childCountAndFlags & 0xFFFF)
            guard childCount > 0 else { return }
            let hasWildcard = (node.childCountAndFlags & (1 << 16)) != 0
            let firstChild = Int(node.firstChild)

            // 1. 连续字面词转移
            let nextPos = pos + 1
            if nextPos < winLen && canBridgeToNext[winStart + pos] {
                let literalStart = firstChild + (hasWildcard ? 1 : 0)
                let literalEnd = firstChild + childCount
                if literalStart < literalEnd {
                    let rID = rawIDs[nextPos]
                    if rID != Self.notFoundTokenID,
                       let childIdx = binarySearchChild(wordID: rID, from: literalStart, to: literalEnd) {
                        explore(
                            nodeIdx: childIdx,
                            pos: nextPos,
                            startRel: startRel,
                            anchorMask: anchorMask | (UInt16(1) << nextPos),
                            wildcardSkips: wildcardSkips,
                            wildcardSlots: wildcardSlots,
                            lemmaPenalty: lemmaPenalty
                        )
                    } else {
                        let lID = lemmaIDs[nextPos]
                        if lID != Self.notFoundTokenID,
                           let childIdx = binarySearchChild(wordID: lID, from: literalStart, to: literalEnd) {
                            explore(
                                nodeIdx: childIdx,
                                pos: nextPos,
                                startRel: startRel,
                                anchorMask: anchorMask | (UInt16(1) << nextPos),
                                wildcardSkips: wildcardSkips,
                                wildcardSlots: wildcardSlots,
                                lemmaPenalty: lemmaPenalty + 1
                            )
                        }
                    }
                }
            }

            // 2. 通配符 `*` 跳跃转移（支持 `take * into account` / `not only * but also` 等非连续短语）
            if hasWildcard && wildcardSlots < 2 {
                let wildIdx = firstChild
                let wildNode = nodes[wildIdx]
                let wChildCount = Int(wildNode.childCountAndFlags & 0xFFFF)
                if wChildCount > 0 {
                    let wHasWild = (wildNode.childCountAndFlags & (1 << 16)) != 0
                    let wLitStart = Int(wildNode.firstChild) + (wHasWild ? 1 : 0)
                    let wLitEnd = Int(wildNode.firstChild) + wChildCount
                    if wLitStart < wLitEnd {
                        let maxGap = min(maxWildcardGap, winLen - pos - 2)
                        if maxGap >= 0 {
                            for gap in 0...maxGap {
                                if gap > 0 && !canBridgeToNext[winStart + pos + gap - 1] {
                                    break
                                }
                                let litPos = pos + 1 + gap
                                guard litPos < winLen, canBridgeToNext[winStart + litPos - 1] else { break }

                                let rID = rawIDs[litPos]
                                if rID != Self.notFoundTokenID,
                                   let childIdx = binarySearchChild(wordID: rID, from: wLitStart, to: wLitEnd) {
                                    explore(
                                        nodeIdx: childIdx,
                                        pos: litPos,
                                        startRel: startRel,
                                        anchorMask: anchorMask | (UInt16(1) << litPos),
                                        wildcardSkips: wildcardSkips + gap,
                                        wildcardSlots: wildcardSlots + 1,
                                        lemmaPenalty: lemmaPenalty
                                    )
                                } else {
                                    let lID = lemmaIDs[litPos]
                                    if lID != Self.notFoundTokenID,
                                       let childIdx = binarySearchChild(wordID: lID, from: wLitStart, to: wLitEnd) {
                                        explore(
                                            nodeIdx: childIdx,
                                            pos: litPos,
                                            startRel: startRel,
                                            anchorMask: anchorMask | (UInt16(1) << litPos),
                                            wildcardSkips: wildcardSkips + gap,
                                            wildcardSlots: wildcardSlots + 1,
                                            lemmaPenalty: lemmaPenalty + 1
                                        )
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        for startRel in 0...hoverRel {
            let rID = rawIDs[startRel]
            if rID != Self.notFoundTokenID, let rootChild = lookupRootChild(wordID: rID) {
                explore(
                    nodeIdx: rootChild,
                    pos: startRel,
                    startRel: startRel,
                    anchorMask: UInt16(1) << startRel,
                    wildcardSkips: 0,
                    wildcardSlots: 0,
                    lemmaPenalty: 0
                )
            }
            let lID = lemmaIDs[startRel]
            if lID != Self.notFoundTokenID, let rootChild = lookupRootChild(wordID: lID) {
                explore(
                    nodeIdx: rootChild,
                    pos: startRel,
                    startRel: startRel,
                    anchorMask: UInt16(1) << startRel,
                    wildcardSkips: 0,
                    wildcardSlots: 0,
                    lemmaPenalty: 1
                )
            }
        }

        guard !candidates.isEmpty else { return [] }
        candidates.sort { a, b in
            if a.score != b.score { return a.score > b.score }
            return a.wildcardSkips < b.wildcardSkips
        }

        var seenPhraseIDs = Set<UInt32>()
        var results: [PhraseProbeMatch] = []
        results.reserveCapacity(candidates.count)
        for cand in candidates where seenPhraseIDs.insert(cand.phraseID).inserted {
            var anchors: [Int] = []
            for rel in cand.startRel...cand.endRel where (cand.anchorMask & (UInt16(1) << rel)) != 0 {
                anchors.append(winStart + rel)
            }
            let isBuiltin = (cand.phraseID & Self.builtinFlagBit) != 0
            results.append(PhraseProbeMatch(
                phraseID: cand.phraseID,
                isBuiltin: isBuiltin,
                kind: cand.kind,
                domainMask: cand.domainMask,
                startTokenIndex: winStart + cand.startRel,
                endTokenIndex: winStart + cand.endRel,
                anchorTokenIndices: anchors,
                wildcardSkipCount: cand.wildcardSkips
            ))
        }
        return results
    }

    private func binarySearchChild(wordID: UInt32, from loInit: Int, to hiExclusive: Int) -> UInt32? {
        var lo = loInit
        var hi = hiExclusive - 1
        if hi - lo <= 6 {
            for i in lo...hi {
                let w = nodes[i].wordID
                if w == wordID { return UInt32(i) }
                if w > wordID { return nil }
            }
            return nil
        }
        while lo <= hi {
            let mid = (lo + hi) >> 1
            let w = nodes[mid].wordID
            if w == wordID { return UInt32(mid) }
            if w < wordID {
                lo = mid + 1
            } else {
                hi = mid - 1
            }
        }
        return nil
    }

    private func lookupRootChild(wordID: UInt32) -> UInt32? {
        let cap = rootHashSlots.count
        guard cap > 0 else { return nil }
        let mask = cap - 1
        var slot = Int(Self.mixUInt32(wordID)) & mask
        while true {
            let nodeIdx = rootHashSlots[slot]
            if nodeIdx == 0 { return nil }
            if nodes[Int(nodeIdx)].wordID == wordID {
                return nodeIdx
            }
            slot = (slot + 1) & mask
        }
    }

    private func lookupTokenID(_ token: String) -> UInt32 {
        if token == "*" { return Self.wildcardTokenID }
        guard !tokenHashSlots.isEmpty else { return Self.notFoundTokenID }
        let utf8 = token.utf8
        guard !utf8.isEmpty else { return Self.notFoundTokenID }

        var hash: UInt64 = 14695981039346656037
        for b in utf8 {
            let low = (b >= 65 && b <= 90) ? (b | 0x20) : b
            hash ^= UInt64(low)
            hash &*= 1099511628211
        }

        let mask = tokenHashSlots.count - 1
        var slot = Int(truncatingIfNeeded: hash) & mask
        while true {
            let id = tokenHashSlots[slot]
            if id == 0 { return Self.notFoundTokenID }
            if tokenEquals(id: id, utf8: utf8) {
                return id
            }
            slot = (slot + 1) & mask
        }
    }

    private func tokenEquals(id: UInt32, utf8: String.UTF8View) -> Bool {
        let idx = Int(id - 1)
        let start = Int(tokenOffsets[idx])
        let end = Int(tokenOffsets[idx + 1])
        if end - start != utf8.count { return false }
        var p = start
        for b in utf8 {
            let low = (b >= 65 && b <= 90) ? (b | 0x20) : b
            if tokenBytes[p] != low { return false }
            p += 1
        }
        return true
    }

    private static func mixUInt32(_ x: UInt32) -> UInt32 {
        var h = x
        h ^= h >> 16
        h &*= 0x85EB_CA6B
        h ^= h >> 13
        h &*= 0xC2B2_AE35
        h ^= h >> 16
        return h
    }

    // MARK: - Automaton Builder

    private final class AutomatonBuilder {
        struct TempNode {
            var wordID: UInt32
            var phraseID: UInt32
            var meta: UInt16 // bits 0..1: kind, bits 2..14: domainMask
            var firstEdge: Int32
            var edgeCount: UInt16
        }

        struct TempEdge {
            var wordID: UInt32
            var childIdx: Int32
            var nextEdge: Int32
        }

        var tokenBytes = ContiguousArray<UInt8>()
        var tokenOffsets = ContiguousArray<UInt32>([0])
        var tokenHashSlots = ContiguousArray<UInt32>(repeating: 0, count: 65536)
        var tokenCount: Int = 0

        var tempNodes = ContiguousArray<TempNode>()
        var tempEdges = ContiguousArray<TempEdge>()
        var rootChildren: [UInt32: Int32] = [:]
        var insertedPhraseCount: Int = 0

        init(expectedPhraseCount: Int) {
            let cap = max(16384, min(650_000, expectedPhraseCount * 2))
            tempNodes.reserveCapacity(cap)
            tempEdges.reserveCapacity(cap)
            tokenBytes.reserveCapacity(262_144)
            tokenOffsets.reserveCapacity(32_768)
            rootChildren.reserveCapacity(24_576)
            tempNodes.append(TempNode(wordID: 0, phraseID: 0, meta: 0, firstEdge: -1, edgeCount: 0))
        }

        func insertPhrase(
            utf8Ptr: UnsafePointer<UInt8>,
            byteCount: Int,
            phraseID: UInt32,
            kind: UInt8,
            domainMask: UInt16
        ) {
            var curNodeIdx: Int32 = 0
            var tokenCountInPhrase = 0
            var i = 0

            while i < byteCount {
                while i < byteCount && (utf8Ptr[i] == 0x20 || utf8Ptr[i] == 0x09 || utf8Ptr[i] == 0x0A || utf8Ptr[i] == 0x0D) {
                    i += 1
                }
                if i >= byteCount { break }
                let tokStart = i
                while i < byteCount && utf8Ptr[i] != 0x20 && utf8Ptr[i] != 0x09 && utf8Ptr[i] != 0x0A && utf8Ptr[i] != 0x0D {
                    i += 1
                }
                let tokLen = i - tokStart
                if tokLen <= 0 { continue }
                let wordID = internToken(ptr: utf8Ptr.advanced(by: tokStart), len: tokLen)
                curNodeIdx = getOrCreateChild(parentIdx: curNodeIdx, wordID: wordID)
                tokenCountInPhrase += 1
            }

            guard tokenCountInPhrase >= 2, curNodeIdx > 0 else { return }
            let newMeta = UInt16(kind & 0x3) | ((domainMask & 0x1FFF) << 2)
            let existingID = tempNodes[Int(curNodeIdx)].phraseID
            if existingID == 0 {
                tempNodes[Int(curNodeIdx)].phraseID = phraseID
                tempNodes[Int(curNodeIdx)].meta = newMeta
                insertedPhraseCount += 1
            } else {
                let existingKind = UInt8(tempNodes[Int(curNodeIdx)].meta & 0x3)
                if existingKind == 1 && kind != 1 {
                    tempNodes[Int(curNodeIdx)].phraseID = phraseID
                    tempNodes[Int(curNodeIdx)].meta = newMeta
                }
            }
        }

        private func getOrCreateChild(parentIdx: Int32, wordID: UInt32) -> Int32 {
            if parentIdx == 0 {
                if let existing = rootChildren[wordID] {
                    return existing
                }
                let childIdx = Int32(tempNodes.count)
                tempNodes.append(TempNode(wordID: wordID, phraseID: 0, meta: 0, firstEdge: -1, edgeCount: 0))
                let edgeIdx = Int32(tempEdges.count)
                tempEdges.append(TempEdge(wordID: wordID, childIdx: childIdx, nextEdge: tempNodes[0].firstEdge))
                tempNodes[0].firstEdge = edgeIdx
                if tempNodes[0].edgeCount < UInt16.max {
                    tempNodes[0].edgeCount &+= 1
                }
                rootChildren[wordID] = childIdx
                return childIdx
            }

            var edgeIdx = tempNodes[Int(parentIdx)].firstEdge
            while edgeIdx >= 0 {
                let e = tempEdges[Int(edgeIdx)]
                if e.wordID == wordID {
                    return e.childIdx
                }
                edgeIdx = e.nextEdge
            }

            let childIdx = Int32(tempNodes.count)
            tempNodes.append(TempNode(wordID: wordID, phraseID: 0, meta: 0, firstEdge: -1, edgeCount: 0))
            let newEdgeIdx = Int32(tempEdges.count)
            tempEdges.append(TempEdge(wordID: wordID, childIdx: childIdx, nextEdge: tempNodes[Int(parentIdx)].firstEdge))
            tempNodes[Int(parentIdx)].firstEdge = newEdgeIdx
            if tempNodes[Int(parentIdx)].edgeCount < UInt16.max {
                tempNodes[Int(parentIdx)].edgeCount &+= 1
            }
            return childIdx
        }

        private func internToken(ptr: UnsafePointer<UInt8>, len: Int) -> UInt32 {
            if len == 1 && ptr[0] == 0x2A {
                return PhraseTemplateAutomaton.wildcardTokenID
            }

            var hash: UInt64 = 14695981039346656037
            for k in 0..<len {
                let b = ptr[k]
                let low = (b >= 65 && b <= 90) ? (b | 0x20) : b
                hash ^= UInt64(low)
                hash &*= 1099511628211
            }

            if (tokenCount + 1) * 10 >= tokenHashSlots.count * 6 {
                rehashTokens()
            }

            let mask = tokenHashSlots.count - 1
            var slot = Int(truncatingIfNeeded: hash) & mask
            while true {
                let existingID = tokenHashSlots[slot]
                if existingID == 0 {
                    let newID = UInt32(tokenCount + 1)
                    tokenCount += 1
                    for k in 0..<len {
                        let b = ptr[k]
                        let low = (b >= 65 && b <= 90) ? (b | 0x20) : b
                        tokenBytes.append(low)
                    }
                    tokenOffsets.append(UInt32(tokenBytes.count))
                    tokenHashSlots[slot] = newID
                    return newID
                }
                if tempTokenEquals(id: existingID, ptr: ptr, len: len) {
                    return existingID
                }
                slot = (slot + 1) & mask
            }
        }

        private func tempTokenEquals(id: UInt32, ptr: UnsafePointer<UInt8>, len: Int) -> Bool {
            let idx = Int(id - 1)
            let start = Int(tokenOffsets[idx])
            let end = Int(tokenOffsets[idx + 1])
            if end - start != len { return false }
            for k in 0..<len {
                let b = ptr[k]
                let low = (b >= 65 && b <= 90) ? (b | 0x20) : b
                if tokenBytes[start + k] != low { return false }
            }
            return true
        }

        private func rehashTokens() {
            let newCap = tokenHashSlots.count * 2
            var next = ContiguousArray<UInt32>(repeating: 0, count: newCap)
            let mask = newCap - 1
            for id in 1...tokenCount {
                let start = Int(tokenOffsets[id - 1])
                let end = Int(tokenOffsets[id])
                var hash: UInt64 = 14695981039346656037
                for p in start..<end {
                    hash ^= UInt64(tokenBytes[p])
                    hash &*= 1099511628211
                }
                var slot = Int(truncatingIfNeeded: hash) & mask
                while next[slot] != 0 {
                    slot = (slot + 1) & mask
                }
                next[slot] = UInt32(id)
            }
            tokenHashSlots = next
        }

        func pack(builtinRecords: [PhraseBuiltinRecord]) -> PhraseTemplateAutomaton {
            var packedNodes = ContiguousArray<PackedNode>()
            packedNodes.reserveCapacity(tempNodes.count)
            packedNodes.append(PackedNode(wordID: 0, firstChild: 0, phraseID: 0, childCountAndFlags: 0))

            var queueTemp = ContiguousArray<Int32>([0])
            var queuePacked = ContiguousArray<UInt32>([0])
            queueTemp.reserveCapacity(tempNodes.count)
            queuePacked.reserveCapacity(tempNodes.count)

            var scratchChildren: [(wordID: UInt32, tempIdx: Int32)] = []
            scratchChildren.reserveCapacity(64)

            var rootChildPackedIndices: [(wordID: UInt32, packedIdx: UInt32)] = []
            rootChildPackedIndices.reserveCapacity(rootChildren.count)

            var qHead = 0
            while qHead < queueTemp.count {
                let parentTempIdx = queueTemp[qHead]
                let parentPackedIdx = queuePacked[qHead]
                qHead += 1

                scratchChildren.removeAll(keepingCapacity: true)
                var eIdx = tempNodes[Int(parentTempIdx)].firstEdge
                while eIdx >= 0 {
                    let edge = tempEdges[Int(eIdx)]
                    scratchChildren.append((edge.wordID, edge.childIdx))
                    eIdx = edge.nextEdge
                }
                if scratchChildren.isEmpty { continue }

                scratchChildren.sort { $0.wordID < $1.wordID }
                let firstChildPacked = UInt32(packedNodes.count)
                let cappedCount = min(65535, scratchChildren.count)
                let hasWildcard = scratchChildren[0].wordID == PhraseTemplateAutomaton.wildcardTokenID

                for k in 0..<cappedCount {
                    let c = scratchChildren[k]
                    let tNode = tempNodes[Int(c.tempIdx)]
                    let metaShift = UInt32(tNode.meta) << 17
                    let childPackedIdx = UInt32(packedNodes.count)
                    packedNodes.append(PackedNode(
                        wordID: c.wordID,
                        firstChild: 0,
                        phraseID: tNode.phraseID,
                        childCountAndFlags: metaShift
                    ))
                    queueTemp.append(c.tempIdx)
                    queuePacked.append(childPackedIdx)
                    if parentPackedIdx == 0 {
                        rootChildPackedIndices.append((c.wordID, childPackedIdx))
                    }
                }

                packedNodes[Int(parentPackedIdx)].firstChild = firstChildPacked
                var parentFlags = packedNodes[Int(parentPackedIdx)].childCountAndFlags
                parentFlags |= UInt32(cappedCount & 0xFFFF)
                if hasWildcard {
                    parentFlags |= (1 << 16)
                }
                packedNodes[Int(parentPackedIdx)].childCountAndFlags = parentFlags
            }

            var rootHashCap = 1024
            while rootHashCap < max(1024, rootChildPackedIndices.count * 2) {
                rootHashCap <<= 1
            }
            var rootHashSlots = ContiguousArray<UInt32>(repeating: 0, count: rootHashCap)
            let rootMask = rootHashCap - 1
            for item in rootChildPackedIndices {
                var slot = Int(PhraseTemplateAutomaton.mixUInt32(item.wordID)) & rootMask
                while rootHashSlots[slot] != 0 {
                    slot = (slot + 1) & rootMask
                }
                rootHashSlots[slot] = item.packedIdx
            }

            return PhraseTemplateAutomaton(
                nodes: packedNodes,
                tokenBytes: tokenBytes,
                tokenOffsets: tokenOffsets,
                tokenHashSlots: tokenHashSlots,
                rootHashSlots: rootHashSlots,
                builtinRecords: builtinRecords,
                phraseCount: insertedPhraseCount
            )
        }
    }

    public static func build(
        fromV2SQLite db: OpaquePointer?,
        expectedCount: Int,
        builtinRecords: [PhraseBuiltinRecord]
    ) -> PhraseTemplateAutomaton {
        let builder = AutomatonBuilder(expectedPhraseCount: max(expectedCount, builtinRecords.count))

        if let db {
            let sql = "SELECT id, pattern, kind, domain_mask FROM phrases;"
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt {
                while sqlite3_step(stmt) == SQLITE_ROW {
                    let rowID = sqlite3_column_int64(stmt, 0)
                    guard rowID > 0, rowID <= Int64(UInt32.max & ~builtinFlagBit),
                          let ptr = sqlite3_column_text(stmt, 1) else { continue }
                    let byteLen = Int(sqlite3_column_bytes(stmt, 1))
                    let kind = UInt8(max(0, min(3, sqlite3_column_int(stmt, 2))))
                    let dMask = UInt16(max(0, min(0x1FFF, sqlite3_column_int(stmt, 3))))
                    builder.insertPhrase(
                        utf8Ptr: ptr,
                        byteCount: byteLen,
                        phraseID: UInt32(rowID),
                        kind: kind,
                        domainMask: dMask
                    )
                }
                sqlite3_finalize(stmt)
            }
        }

        for (idx, rec) in builtinRecords.enumerated() {
            let synID = builtinFlagBit | UInt32(idx)
            let utf8Bytes = Array(rec.pattern.utf8)
            utf8Bytes.withUnsafeBufferPointer { buf in
                guard let ptr = buf.baseAddress else { return }
                builder.insertPhrase(
                    utf8Ptr: ptr,
                    byteCount: buf.count,
                    phraseID: synID,
                    kind: rec.kind,
                    domainMask: rec.domainMask
                )
            }
        }

        return builder.pack(builtinRecords: builtinRecords)
    }
}

// MARK: - DictionaryDatabaseService

/// 跃文 M2 统一离线词典引擎（50 万+ 词条 + 15 万+ 连续与非连续短语自动机）：
/// - 优先直连 `Fixtures/yuewen_dicts_v2.sqlite`（只读 `mmap_size=256MB` 零启动拷贝 + 逐行 raw DEFLATE 解压），并平滑回落 `v1`；
/// - 保留全部既有公开同步/异步 API 与 `R2` 屈折词形消歧护栏，同时支持 `NLTagger` 词性（POS）与文档主题领域权重实时重排。
public final class DictionaryDatabaseService: @unchecked Sendable {
    public static let shared = DictionaryDatabaseService()

    private let lock = OSAllocatedUnfairLock<Void>()
    private var mainDB: OpaquePointer?
    private var customDB: OpaquePointer?
    private var isV2Schema = false

    // 预编译 statement 复用缓存（deinit 时先于 sqlite3_close 全部 finalize）
    private var stmtCustomSingle: OpaquePointer?
    private var stmtEntryByWord: OpaquePointer?
    private var stmtEntryByID: OpaquePointer?
    private var stmtEntryMetaByWord: OpaquePointer?
    private var stmtLemma: OpaquePointer?
    private var stmtLemmaMeta: OpaquePointer?
    private var stmtPhraseByID: OpaquePointer?
    private var stmtCollocations: OpaquePointer?

    // 复用 raw DEFLATE 解压缓冲区（仅在 lock 内使用，零频繁分配）
    private let decompressScratchCapacity = 65_536
    private let decompressScratch: UnsafeMutablePointer<UInt8>

    private let workingDirectory: URL
    private let customSQLiteURL: URL
    private let bundleRef: Bundle
    private var isInitialized = false
    private var prewarmTask: Task<Void, Never>?

    private var hotLookupCache: [String: DictionaryEntryMatch] = [:]
    private var hotDecodedRowCache: [String: UnifiedDictRow] = [:]
    private var hotLemmaHeadwordCache: [String: String] = [:]
    private let maxHotCacheCount = 2048

    private var phraseAutomaton = PhraseTemplateAutomaton()
    private var cachedEntryCount: Int = 0
    private var cachedLemmaCount: Int = 0
    private var cachedPhraseCount: Int = 0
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
        self.decompressScratch = UnsafeMutablePointer<UInt8>.allocate(capacity: decompressScratchCapacity)
    }

    deinit {
        if let stmt = stmtCustomSingle { sqlite3_finalize(stmt) }
        if let stmt = stmtEntryByWord { sqlite3_finalize(stmt) }
        if let stmt = stmtEntryByID { sqlite3_finalize(stmt) }
        if let stmt = stmtEntryMetaByWord { sqlite3_finalize(stmt) }
        if let stmt = stmtLemma { sqlite3_finalize(stmt) }
        if let stmt = stmtLemmaMeta { sqlite3_finalize(stmt) }
        if let stmt = stmtPhraseByID { sqlite3_finalize(stmt) }
        if let stmt = stmtCollocations { sqlite3_finalize(stmt) }
        if let db = mainDB { sqlite3_close(db) }
        if let cdb = customDB { sqlite3_close(cdb) }
        decompressScratch.deallocate()
    }

    /// 后台低优先级异步预热 SQLite 词库与 `< 12MB` 短语/模板自动机（幂等栅栏，避免主线程首帧卡顿）。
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
                SentenceMorphAnalyzer.prewarmIfNeeded()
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

    public var totalPhraseCount: Int {
        lock.withLock {
            ensureOpenLocked()
            return max(cachedPhraseCount, phraseAutomaton.phraseCount)
        }
    }

    public var customEntryCount: Int {
        lock.withLock {
            ensureOpenLocked()
            return cachedCustomEntryCount
        }
    }

    public var automatonMemoryBytes: Int {
        lock.withLock {
            ensureOpenLocked()
            return phraseAutomaton.estimatedMemoryBytes
        }
    }

    public var isUsingUnifiedV2Database: Bool {
        lock.withLock {
            ensureOpenLocked()
            return isV2Schema
        }
    }

    /// 单次加锁返回内置词条、词形还原表、短语与自定义词表统计。
    public func statsSnapshot() -> (entries: Int, lemmas: Int, custom: Int) {
        lock.withLock {
            ensureOpenLocked()
            return (cachedEntryCount, cachedLemmaCount, cachedCustomEntryCount)
        }
    }

    public func extendedStatsSnapshot() -> (entries: Int, lemmas: Int, phrases: Int, custom: Int, automatonBytes: Int) {
        lock.withLock {
            ensureOpenLocked()
            return (
                cachedEntryCount,
                cachedLemmaCount,
                max(cachedPhraseCount, phraseAutomaton.phraseCount),
                cachedCustomEntryCount,
                phraseAutomaton.estimatedMemoryBytes
            )
        }
    }

    // MARK: - Lookup APIs

    /// 既有公开同步 API：按所选词典领域偏好查词，兼容全部 M1/R2 调用方。
    public func lookup(wordOrPhrase raw: String, pack: DictionaryPackKind = .general) -> DictionaryEntryMatch? {
        lookup(
            wordOrPhrase: raw,
            pack: pack,
            preferredPOS: nil,
            topicDomainWeights: [:],
            matchedPhrase: nil
        )
    }

    /// M2 上下文加权查词：结合 `NLTagger` 词性（`preferredPOS`）与文档主题领域权重（`topicDomainWeights`）将最贴合语境的义项推至首位。
    public func lookup(
        wordOrPhrase raw: String,
        pack: DictionaryPackKind = .general,
        preferredPOS: NLTag? = nil,
        topicDomainWeights: [String: Double] = [:],
        matchedPhrase: MatchedPhraseSummary? = nil
    ) -> DictionaryEntryMatch? {
        let key = normalizeKey(raw)
        guard !key.isEmpty else { return nil }

        let hasContextBias = (preferredPOS != nil) || !topicDomainWeights.isEmpty || (matchedPhrase != nil)
        let cacheKey = "\(pack.rawValue)|\(key)"

        return lock.withLock {
            ensureOpenLocked()
            if !hasContextBias, let hit = hotLookupCache[cacheKey] {
                return hit
            }
            let match = performLookupLocked(
                key: key,
                pack: pack,
                preferredPOS: preferredPOS,
                topicDomainWeights: topicDomainWeights,
                matchedPhrase: matchedPhrase
            )
            if !hasContextBias, let match {
                if hotLookupCache.count >= maxHotCacheCount {
                    hotLookupCache.removeAll(keepingCapacity: true)
                }
                hotLookupCache[cacheKey] = match
            }
            return match
        }
    }

    /// 利用内存 `< 12MB` 短语/模板自动机探测句中连续搭配与非连续短语动词（如 `take * into account`），`< 1ms` 返回完整释义。
    public func probePhrase(
        in tokens: [String],
        lemmas: [String?] = [],
        canBridgeToNext: [Bool],
        hoverTokenIndex: Int,
        pack: DictionaryPackKind = .general,
        topicDomainWeights: [String: Double] = [:]
    ) -> (probe: PhraseProbeMatch, summary: MatchedPhraseSummary)? {
        guard hoverTokenIndex >= 0, hoverTokenIndex < tokens.count else { return nil }
        var domainMask = pack.v2DomainMask
        for (tag, weight) in topicDomainWeights where weight >= 0.45 {
            domainMask |= domainBitMask(forTag: tag)
        }
        let resolvedDomainMask = domainMask

        return lock.withLock {
            ensureOpenLocked()
            var resolvedLemmas: [String?] = []
            resolvedLemmas.reserveCapacity(tokens.count)
            for idx in 0..<tokens.count {
                let rawLower = tokens[idx].lowercased()
                if idx < lemmas.count,
                   let provided = lemmas[idx]?.lowercased(),
                   !provided.isEmpty,
                   provided != rawLower {
                    resolvedLemmas.append(provided)
                } else {
                    resolvedLemmas.append(resolveAutomatonLemmaLocked(lowerToken: rawLower))
                }
            }
            guard let best = phraseAutomaton.matchBest(
                tokens: tokens,
                lemmas: resolvedLemmas,
                canBridgeToNext: canBridgeToNext,
                hoverTokenIndex: hoverTokenIndex,
                preferredDomainMask: resolvedDomainMask
            ) else {
                return nil
            }
            guard let record = resolvePhraseRecordLocked(probe: best) else {
                return nil
            }
            let surface = best.anchorTokenIndices
                .map { tokens[$0] }
                .joined(separator: " ")
            let spanSurface: String = {
                if best.isDiscontinuous && best.endTokenIndex >= best.startTokenIndex {
                    return tokens[best.startTokenIndex...best.endTokenIndex].joined(separator: " ")
                }
                return surface
            }()
            let summary = MatchedPhraseSummary(
                pattern: record.pattern,
                surfaceText: spanSurface,
                meaning: record.gloss,
                domainTag: firstDomainTag(fromMask: record.domainMask, preferredPack: pack),
                isDiscontinuous: best.isDiscontinuous
            )
            return (best, summary)
        }
    }

    /// 便捷整句短语模板探测（按空格与词边界切分后直接命中自动机），用于单测与句子级短语查词。
    public func probePhrase(
        inSentence sentence: String,
        targetTokenIndex: Int? = nil,
        pack: DictionaryPackKind = .general
    ) -> MatchedPhraseSummary? {
        let pieces = Self.tokenizeSentenceForAutomaton(sentence)
        guard pieces.tokens.count >= 2 else { return nil }
        let indicesToProbe: [Int] = if let targetTokenIndex {
            [targetTokenIndex]
        } else {
            Array(0..<pieces.tokens.count)
        }
        var bestMatch: (probe: PhraseProbeMatch, summary: MatchedPhraseSummary)?
        for idx in indicesToProbe {
            if let hit = probePhrase(
                in: pieces.tokens,
                lemmas: [],
                canBridgeToNext: pieces.canBridgeToNext,
                hoverTokenIndex: idx,
                pack: pack
            ) {
                if bestMatch == nil || hit.probe.anchorTokenIndices.count > (bestMatch?.probe.anchorTokenIndices.count ?? 0) {
                    bestMatch = hit
                }
            }
        }
        return bestMatch?.summary
    }

    public func containsMultiWordPhrase(_ phrase: String) -> Bool {
        let key = normalizeKey(phrase)
        guard key.contains(" ") else { return false }
        return lock.withLock {
            ensureOpenLocked()
            if queryCustomSingleLocked(key: key) != nil {
                return true
            }
            if isV2Schema {
                let pieces = Self.tokenizeSentenceForAutomaton(key)
                if pieces.tokens.count >= 2,
                   let hit = phraseAutomaton.matchBest(
                    tokens: pieces.tokens,
                    canBridgeToNext: pieces.canBridgeToNext,
                    hoverTokenIndex: 0
                   ),
                   !hit.isDiscontinuous,
                   hit.startTokenIndex == 0,
                   hit.endTokenIndex == pieces.tokens.count - 1 {
                    return true
                }
                return queryEntryRowLocked(key: key) != nil
            }
            return queryEntryRowLocked(key: key) != nil
        }
    }

    /// 精确词表/词形命中检测（不启用启发式去后缀 `ruleStems`，专用于粘连分词 DP 防止如 `placest` 误判为 `place`）。
    public func containsExactWordOrLemma(_ raw: String) -> Bool {
        exactWordSegmentationMeta(raw).exists
    }

    /// 精确词表/词形词频特征（无缓存污染、无 `zlib` 解压开销、无启发式猜测），专供粘连文本 DP 分词。
    public func exactWordSegmentationMeta(_ raw: String) -> (exists: Bool, hasAcademic: Bool, domainCount: Int, glossLength: Int) {
        let key = normalizeKey(raw)
        guard !key.isEmpty else { return (false, false, 0, 0) }
        return lock.withLock {
            ensureOpenLocked()
            if queryCustomSingleLocked(key: key) != nil {
                return (true, true, 1, 16)
            }
            if isV2Schema {
                if let meta = queryV2EntryMetaLocked(key: key) {
                    return meta
                }
                if let lemmaMeta = queryV2LemmaMetaLocked(form: key) {
                    let hasAcad = ((lemmaMeta.mask & 1) != 0) || (lemmaMeta.rank > 0 && lemmaMeta.rank <= 18_000)
                    let domainCount = hasAcad ? Int(lemmaMeta.mask.nonzeroBitCount) : min(1, Int(lemmaMeta.mask.nonzeroBitCount))
                    return (true, hasAcad, domainCount, lemmaMeta.glossLen)
                }
                return (false, false, 0, 0)
            }
            if let row = queryV1EntryRowLocked(key: key) {
                let hasAcademic = ((row.domainMask & 1) != 0)
                return (true, hasAcademic, Int(row.domainMask.nonzeroBitCount), row.glossPreview.count)
            }
            if queryV1LemmaLocked(form: key) != nil {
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

                if isV2Schema {
                    let sql = isASCII
                        ? "SELECT id, headword, domain_mask, freq_rank, gloss_preview, payload FROM entries WHERE headword >= ? AND headword < ? LIMIT ?;"
                        : "SELECT id, headword, domain_mask, freq_rank, gloss_preview, payload FROM entries WHERE gloss_preview LIKE ? LIMIT ?;"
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
                            if let row = readV2RowLocked(stmt: stmt), seen.insert(row.headword).inserted {
                                let chosen = selectMeaning(from: row, pack: pack)
                                if !chosen.isEmpty {
                                    results.append((row.headword, chosen))
                                }
                            }
                        }
                        sqlite3_finalize(stmt)
                    }

                    // 补充检索短语/非连续短语动词表
                    if results.count < cappedLimit {
                        let pRemain = cappedLimit - results.count
                        let pSql = isASCII
                            ? "SELECT pattern, gloss FROM phrases WHERE pattern >= ? AND pattern < ? LIMIT ?;"
                            : "SELECT pattern, gloss FROM phrases WHERE gloss LIKE ? LIMIT ?;"
                        var pStmt: OpaquePointer?
                        if sqlite3_prepare_v2(db, pSql, -1, &pStmt, nil) == SQLITE_OK {
                            if isASCII {
                                let upper = q + "\u{FFFF}"
                                sqlite3_bind_text(pStmt, 1, q, -1, dictSqliteTransient)
                                sqlite3_bind_text(pStmt, 2, upper, -1, dictSqliteTransient)
                                sqlite3_bind_int(pStmt, 3, Int32(pRemain))
                            } else {
                                let pat = "%\(q)%"
                                sqlite3_bind_text(pStmt, 1, pat, -1, dictSqliteTransient)
                                sqlite3_bind_int(pStmt, 2, Int32(pRemain))
                            }
                            while sqlite3_step(pStmt) == SQLITE_ROW {
                                guard let pPtr = sqlite3_column_text(pStmt, 0),
                                      let gPtr = sqlite3_column_text(pStmt, 1) else { continue }
                                let pat = String(cString: pPtr)
                                let gloss = TranslationSanitizer.pureTranslation(String(cString: gPtr))
                                if !gloss.isEmpty && seen.insert(pat).inserted {
                                    results.append((pat, gloss))
                                }
                            }
                            sqlite3_finalize(pStmt)
                        }
                    }
                } else {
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
                            if let row = readV1RowLocked(stmt: stmt), seen.insert(row.headword).inserted {
                                let chosen = selectMeaning(from: row, pack: pack)
                                if !chosen.isEmpty {
                                    results.append((row.headword, chosen))
                                }
                            }
                        }
                        sqlite3_finalize(stmt)
                    }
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
                let fields: [String] = trimmed.contains("\t")
                    ? trimmed.components(separatedBy: "\t")
                    : parseCSVRow(trimmed)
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
            guard let cdb = customDB else { return 0 }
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

    // MARK: - Private Data Models & Payload Decoding

    private struct UnifiedDictRow {
        let id: Int64
        let headword: String
        let domainMask: UInt16
        let freqRank: Int
        let glossPreview: String
        let ipa: String?
        let level: String?
        let senses: [UnifiedSenseItem]
        let collocations: [String]
        let examplePairs: [DictionaryExamplePair]

        var hasAcademicCore: Bool {
            ((domainMask & 1) != 0) || (freqRank > 0 && freqRank <= 18_000)
        }

        var specializedDomainCount: Int {
            // bits 1..12: 数 物 化 生 工 计 金 医 法 俚 口 教（不含 bit 0 通用学）
            Int((domainMask & 0x1FFE).nonzeroBitCount)
        }

        var totalDomainCount: Int {
            Int((domainMask & 0x1FFF).nonzeroBitCount)
        }
    }

    private struct V2SenseDTO: Decodable {
        let p: String?
        let t: [String]
        let d: String?
    }

    private struct V2PayloadDTO: Decodable {
        let p: String?
        let l: String?
        let s: [V2SenseDTO]?
        let c: [String]?
        let x: [[String]]?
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

        // 1. 优先直接只读 mmap 挂载 Fixtures/yuewen_dicts_v2.sqlite（零启动拷贝）
        let v2LocalOverride = workingDirectory.appendingPathComponent("yuewen_dicts_v2.sqlite")
        let v2BundledURL: URL? = {
            if FileManager.default.fileExists(atPath: v2LocalOverride.path) {
                return v2LocalOverride
            }
            return bundleRef.url(forResource: "yuewen_dicts_v2", withExtension: "sqlite", subdirectory: "Fixtures")
                ?? bundleRef.url(forResource: "yuewen_dicts_v2", withExtension: "sqlite")
                ?? Bundle(for: DictionaryDatabaseService.self).url(forResource: "yuewen_dicts_v2", withExtension: "sqlite", subdirectory: "Fixtures")
                ?? Bundle(for: DictionaryDatabaseService.self).url(forResource: "yuewen_dicts_v2", withExtension: "sqlite")
        }()

        if let v2URL = v2BundledURL, openReadOnlySQLiteLocked(at: v2URL, isImmutableBundle: v2URL != v2LocalOverride) {
            configureV2HandleLocked()
            return
        }

        // 2. 平滑回落至 v1 压缩词典
        let targetV1SQLite = workingDirectory.appendingPathComponent("yuewen_dicts_v1.sqlite")
        let v1BundledURL = bundleRef.url(forResource: "yuewen_dicts_v1", withExtension: "sqlite.zlib", subdirectory: "Fixtures")
            ?? bundleRef.url(forResource: "yuewen_dicts_v1", withExtension: "sqlite.zlib")
            ?? Bundle(for: DictionaryDatabaseService.self).url(forResource: "yuewen_dicts_v1", withExtension: "sqlite.zlib", subdirectory: "Fixtures")
            ?? Bundle(for: DictionaryDatabaseService.self).url(forResource: "yuewen_dicts_v1", withExtension: "sqlite.zlib")

        if let v1BundledURL {
            let needsUnpack: Bool = {
                guard FileManager.default.fileExists(atPath: targetV1SQLite.path),
                      let attrs = try? FileManager.default.attributesOfItem(atPath: targetV1SQLite.path),
                      let size = attrs[.size] as? NSNumber else {
                    return true
                }
                return size.intValue < 1_000_000
            }()

            if needsUnpack, let compressedData = try? Data(contentsOf: v1BundledURL) {
                if let plain = decompressRawOrZlib(compressedData) {
                    let tempURL = workingDirectory.appendingPathComponent("yuewen_dicts_v1.tmp.sqlite")
                    try? FileManager.default.removeItem(at: tempURL)
                    if (try? plain.write(to: tempURL, options: .atomic)) != nil {
                        try? FileManager.default.removeItem(at: targetV1SQLite)
                        try? FileManager.default.moveItem(at: tempURL, to: targetV1SQLite)
                    }
                }
            }
        }

        if FileManager.default.fileExists(atPath: targetV1SQLite.path),
           openReadOnlySQLiteLocked(at: targetV1SQLite, isImmutableBundle: false) {
            isV2Schema = false
            cachedEntryCount = queryCountLocked(db: mainDB, sql: "SELECT COUNT(*) FROM entries;")
            cachedLemmaCount = queryCountLocked(db: mainDB, sql: "SELECT COUNT(*) FROM lemmas;")
            phraseAutomaton = PhraseTemplateAutomaton.build(
                fromV2SQLite: nil,
                expectedCount: 64,
                builtinRecords: Self.builtinPhraseSeedRecords()
            )
            cachedPhraseCount = phraseAutomaton.phraseCount
        }
    }

    private func openReadOnlySQLiteLocked(at url: URL, isImmutableBundle: Bool) -> Bool {
        var mHandle: OpaquePointer?
        if isImmutableBundle {
            let escaped = url.path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? url.path
            let uri = "file://\(escaped)?immutable=1"
            if sqlite3_open_v2(uri, &mHandle, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX | SQLITE_OPEN_URI, nil) == SQLITE_OK,
               let mHandle {
                sqlite3_exec(mHandle, "PRAGMA mmap_size = 268435456; PRAGMA cache_size = -16384; PRAGMA temp_store = MEMORY;", nil, nil, nil)
                mainDB = mHandle
                return true
            }
            if let mHandle { sqlite3_close(mHandle) }
            mHandle = nil
        }
        if sqlite3_open_v2(url.path, &mHandle, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK,
           let mHandle {
            sqlite3_exec(mHandle, "PRAGMA mmap_size = 268435456; PRAGMA cache_size = -16384; PRAGMA temp_store = MEMORY;", nil, nil, nil)
            mainDB = mHandle
            return true
        }
        if let mHandle { sqlite3_close(mHandle) }
        return false
    }

    private func configureV2HandleLocked() {
        guard let db = mainDB else { return }
        let hasLemmaMap = queryCountLocked(db: db, sql: "SELECT COUNT(*) FROM sqlite_master WHERE type='table' AND name='lemma_map';") > 0
        isV2Schema = hasLemmaMap
        if hasLemmaMap {
            let metaEntries = queryMetaIntLocked(db: db, key: "entry_count")
            let metaLemmas = queryMetaIntLocked(db: db, key: "lemma_count")
            let metaPhrases = queryMetaIntLocked(db: db, key: "phrase_count")
            cachedEntryCount = metaEntries ?? queryCountLocked(db: db, sql: "SELECT COUNT(*) FROM entries;")
            cachedLemmaCount = metaLemmas ?? queryCountLocked(db: db, sql: "SELECT COUNT(*) FROM lemma_map;")
            cachedPhraseCount = metaPhrases ?? queryCountLocked(db: db, sql: "SELECT COUNT(*) FROM phrases;")

            phraseAutomaton = PhraseTemplateAutomaton.build(
                fromV2SQLite: db,
                expectedCount: max(16_000, cachedPhraseCount),
                builtinRecords: Self.builtinPhraseSeedRecords()
            )
            if cachedPhraseCount == 0 {
                cachedPhraseCount = phraseAutomaton.phraseCount
            }

            // 温和预触达 mmap B-tree 索引页与核心高频数据页（零缓存污染，保障冷查 P95 <= 5ms）
            _ = queryCountLocked(db: db, sql: "SELECT COUNT(*) FROM entries WHERE headword != '';")
            _ = queryCountLocked(db: db, sql: "SELECT COUNT(*) FROM lemma_map WHERE form != '';")
            _ = queryCountLocked(db: db, sql: "SELECT SUM(LENGTH(payload)) FROM entries WHERE freq_rank BETWEEN 1 AND 30000;")
        } else {
            cachedEntryCount = queryCountLocked(db: db, sql: "SELECT COUNT(*) FROM entries;")
            cachedLemmaCount = queryCountLocked(db: db, sql: "SELECT COUNT(*) FROM lemmas;")
            phraseAutomaton = PhraseTemplateAutomaton.build(
                fromV2SQLite: nil,
                expectedCount: 64,
                builtinRecords: Self.builtinPhraseSeedRecords()
            )
            cachedPhraseCount = phraseAutomaton.phraseCount
        }
    }

    // MARK: - Core Lookup & Ranking

    private func performLookupLocked(
        key: String,
        pack: DictionaryPackKind,
        preferredPOS: NLTag?,
        topicDomainWeights: [String: Double],
        matchedPhrase: MatchedPhraseSummary?
    ) -> DictionaryEntryMatch? {
        if let customHit = queryCustomSingleLocked(key: key) {
            let row = queryEntryRowLocked(key: key)
            let general = row.map { selectMeaning(from: $0, pack: .general) } ?? customHit
            let ranked = row.map { rankSenses(from: $0, pack: pack, preferredPOS: preferredPOS, topicDomainWeights: topicDomainWeights) } ?? []
            let primarySense = TranslationSanitizer.firstPrimarySense(from: customHit)
            let effectivePrimary = primarySense.isEmpty ? customHit : primarySense
            var integrated: [UnifiedSenseItem] = [UnifiedSenseItem(text: effectivePrimary, domainTag: "自")]
            var seen = Set<String>([effectivePrimary])
            for item in ranked where seen.insert(item.text).inserted {
                integrated.append(item)
            }
            let secondary = Array(integrated.dropFirst().map(\.text).prefix(5))
            let collocations = resolveCollocationsLocked(row: row, bases: [key])
            let details = StructuredDictionaryDetails(
                headword: key,
                lemma: nil,
                inflectionRelation: nil,
                phonetic: nil,
                domainBadge: "自",
                frequencyOrLevel: row?.level,
                primarySense: effectivePrimary,
                secondarySenses: secondary,
                collocations: collocations,
                examplePairs: row?.examplePairs ?? [],
                ipa: row?.ipa,
                integratedSenses: Array(integrated.prefix(8)),
                matchedPhrase: matchedPhrase
            )
            return DictionaryEntryMatch(
                word: key,
                resolvedLemma: nil,
                packPrimaryMeaning: customHit,
                generalMeaning: general.isEmpty ? customHit : general,
                candidateSenses: integrated.map(\.text),
                fromCustomPack: true,
                structuredDetails: details
            )
        }

        if let direct = queryEntryRowLocked(key: key) {
            if let (rawLemma, rawLemmaRow) = resolveValidatedLemmaLocked(for: key, direct: direct) {
                let resolvedPair = resolveNonEmptyMeaningPairLocked(
                    startingWord: rawLemma,
                    startingRow: rawLemmaRow,
                    pack: pack
                )
                if let (lemma, lemmaRow) = resolvedPair, lemma != key {
                    return buildFusedInflectionMatchLocked(
                        key: key,
                        direct: direct,
                        lemma: lemma,
                        lemmaRow: lemmaRow,
                        pack: pack,
                        preferredPOS: preferredPOS,
                        topicDomainWeights: topicDomainWeights,
                        matchedPhrase: matchedPhrase
                    )
                }
            }

            if let match = buildSingleRowMatchLocked(
                displayHeadword: direct.headword,
                resolvedLemma: nil,
                row: direct,
                collocationBases: [direct.headword],
                pack: pack,
                preferredPOS: preferredPOS,
                topicDomainWeights: topicDomainWeights,
                matchedPhrase: matchedPhrase
            ) {
                return match
            }
        }

        if let (rawLemma, rawLemmaRow) = resolveValidatedLemmaLocked(for: key, direct: nil),
           let (lemma, lemmaRow) = resolveNonEmptyMeaningPairLocked(
            startingWord: rawLemma,
            startingRow: rawLemmaRow,
            pack: pack
           ),
           let match = buildSingleRowMatchLocked(
            displayHeadword: key,
            resolvedLemma: lemma,
            row: lemmaRow,
            collocationBases: [key, lemma],
            pack: pack,
            preferredPOS: preferredPOS,
            topicDomainWeights: topicDomainWeights,
            matchedPhrase: matchedPhrase
           ) {
            return match
        }

        for candidateStem in ruleStems(for: key) {
            if let stemRow = queryEntryRowLocked(key: candidateStem),
               let (resolvedStem, finalRow) = resolveNonEmptyMeaningPairLocked(
                startingWord: candidateStem,
                startingRow: stemRow,
                pack: pack
               ),
               let match = buildSingleRowMatchLocked(
                displayHeadword: key,
                resolvedLemma: resolvedStem,
                row: finalRow,
                collocationBases: [key, resolvedStem],
                pack: pack,
                preferredPOS: preferredPOS,
                topicDomainWeights: topicDomainWeights,
                matchedPhrase: matchedPhrase
               ) {
                return match
            }
        }

        return nil
    }

    private func buildSingleRowMatchLocked(
        displayHeadword: String,
        resolvedLemma: String?,
        row: UnifiedDictRow,
        collocationBases: [String],
        pack: DictionaryPackKind,
        preferredPOS: NLTag?,
        topicDomainWeights: [String: Double],
        matchedPhrase: MatchedPhraseSummary?
    ) -> DictionaryEntryMatch? {
        let rankedSenses = rankSenses(
            from: row,
            pack: pack,
            preferredPOS: preferredPOS,
            topicDomainWeights: topicDomainWeights
        )
        let chosen = selectMeaningString(from: rankedSenses, fallbackRow: row, pack: pack)
        let candidates = rankedSenses.map(\.text)
        guard !chosen.isEmpty || !candidates.isEmpty else { return nil }

        let general = selectMeaning(from: row, pack: .general)
        let collocations = resolveCollocationsLocked(row: row, bases: collocationBases)
        let primarySense = TranslationSanitizer.firstPrimarySense(from: chosen)
        let secondary = Array(candidates.filter { $0 != primarySense }.prefix(5))
        let badge = resolveDomainBadge(topSense: rankedSenses.first, row: row, pack: pack)
        let details = StructuredDictionaryDetails(
            headword: displayHeadword,
            lemma: resolvedLemma,
            inflectionRelation: nil,
            phonetic: nil,
            domainBadge: badge,
            frequencyOrLevel: deriveFrequencyOrLevel(row: row),
            primarySense: primarySense.isEmpty ? chosen : primarySense,
            secondarySenses: secondary,
            collocations: collocations,
            examplePairs: row.examplePairs,
            ipa: row.ipa,
            integratedSenses: Array(rankedSenses.prefix(8)),
            matchedPhrase: matchedPhrase
        )
        return DictionaryEntryMatch(
            word: displayHeadword,
            resolvedLemma: resolvedLemma,
            packPrimaryMeaning: chosen,
            generalMeaning: general.isEmpty ? chosen : general,
            candidateSenses: candidates,
            structuredDetails: details
        )
    }

    // MARK: - POS & Topic Domain Sense Ranking

    private func rankSenses(
        from row: UnifiedDictRow,
        pack: DictionaryPackKind,
        preferredPOS: NLTag?,
        topicDomainWeights: [String: Double]
    ) -> [UnifiedSenseItem] {
        guard !row.senses.isEmpty else { return [] }
        let packTag = pack.singleCharDomainTag
        let stemAllowed: Set<String> = ["数", "物", "化", "生", "工"]
        let academicAllowed: Set<String> = ["学", "教"]

        struct ScoredSense {
            let item: UnifiedSenseItem
            let score: Double
            let originalIndex: Int
        }

        var dedupedByText: [String: ScoredSense] = [:]
        var orderList: [String] = []

        for (idx, sense) in row.senses.enumerated() {
            var score = max(0.0, 2.5 - Double(idx) * 0.18)

            // 1. 显式学科权重
            if pack != .general, let tag = sense.domainTag {
                if tag == packTag
                    || (pack == .stem && stemAllowed.contains(tag))
                    || (pack == .academic && academicAllowed.contains(tag)) {
                    score += 50.0
                }
            }

            // 2. 文档主题与当前句领域权重
            if let tag = sense.domainTag, let w = topicDomainWeights[tag], w > 0 {
                score += w * 26.0
            }

            // 3. NLTagger 句法词性（POS）权重
            if let preferredPOS {
                let posScore = posMatchScore(sensePOS: sense.posCode, senseText: sense.text, tag: preferredPOS)
                score += posScore
            }

            if let existing = dedupedByText[sense.text] {
                if score > existing.score {
                    dedupedByText[sense.text] = ScoredSense(
                        item: UnifiedSenseItem(
                            text: sense.text,
                            domainTag: sense.domainTag ?? existing.item.domainTag,
                            posCode: sense.posCode ?? existing.item.posCode
                        ),
                        score: score,
                        originalIndex: existing.originalIndex
                    )
                }
            } else {
                dedupedByText[sense.text] = ScoredSense(item: sense, score: score, originalIndex: idx)
                orderList.append(sense.text)
            }
        }

        let sorted = orderList.compactMap { dedupedByText[$0] }.sorted { a, b in
            if abs(a.score - b.score) > 0.001 {
                return a.score > b.score
            }
            return a.originalIndex < b.originalIndex
        }
        return sorted.map(\.item)
    }

    private func posMatchScore(sensePOS: String?, senseText: String, tag: NLTag) -> Double {
        if let code = sensePOS?.lowercased(), !code.isEmpty {
            switch tag {
            case .noun:
                if code == "n" || code == "prop" { return 18.0 }
                if code == "v" || code == "vt" || code == "vi" { return -3.0 }
            case .verb:
                if code == "v" || code == "vt" || code == "vi" || code == "aux" || code == "vbl" { return 18.0 }
                if code == "n" { return -3.0 }
            case .adjective:
                if code == "adj" || code == "a" { return 18.0 }
            case .adverb:
                if code == "adv" { return 18.0 }
            case .preposition:
                if code == "prep" { return 18.0 }
            case .conjunction:
                if code == "conj" { return 18.0 }
            case .pronoun:
                if code == "pron" { return 18.0 }
            case .determiner:
                if code == "det" || code == "art" { return 18.0 }
            case .number:
                if code == "num" { return 18.0 }
            case .interjection:
                if code == "int" || code == "interj" { return 18.0 }
            default:
                break
            }
            return 0.0
        }

        // 无显式词性字段（如 v1 兼容路径）时，借助汉语译文形态做轻度消歧
        switch tag {
        case .adjective:
            return senseText.hasSuffix("的") ? 8.0 : 0.0
        case .adverb:
            return senseText.hasSuffix("地") ? 8.0 : 0.0
        case .noun:
            return senseText.hasSuffix("的") ? -2.0 : 1.0
        default:
            return 0.0
        }
    }

    private func selectMeaningString(from ranked: [UnifiedSenseItem], fallbackRow: UnifiedDictRow, pack: DictionaryPackKind) -> String {
        let joined = ranked.prefix(5).map(\.text).joined(separator: "；")
        if !joined.isEmpty { return joined }
        return selectMeaning(from: fallbackRow, pack: pack)
    }

    private func selectMeaning(from row: UnifiedDictRow, pack: DictionaryPackKind) -> String {
        let ranked = rankSenses(from: row, pack: pack, preferredPOS: nil, topicDomainWeights: [:])
        let joined = ranked.prefix(5).map(\.text).joined(separator: "；")
        if !joined.isEmpty { return joined }
        return TranslationSanitizer.pureTranslation(row.glossPreview)
    }

    // MARK: - Inflection Fusion & Lemma Validation (Preserving R2 Guards)

    private func buildFusedInflectionMatchLocked(
        key: String,
        direct: UnifiedDictRow,
        lemma: String,
        lemmaRow: UnifiedDictRow,
        pack: DictionaryPackKind,
        preferredPOS: NLTag?,
        topicDomainWeights: [String: Double],
        matchedPhrase: MatchedPhraseSummary?
    ) -> DictionaryEntryMatch {
        let directPackSenses = rankSenses(from: direct, pack: pack, preferredPOS: preferredPOS, topicDomainWeights: topicDomainWeights)
        let lemmaPackSenses = rankSenses(from: lemmaRow, pack: pack, preferredPOS: preferredPOS, topicDomainWeights: topicDomainWeights)

        let directDomainExplicit = explicitDomainItems(from: direct, pack: pack)
        let lemmaDomainExplicit = explicitDomainItems(from: lemmaRow, pack: pack)

        let directGeneralSenses = direct.senses.filter { $0.domainTag == nil || $0.domainTag == "学" }.map(\.text)
        let directSensesText = directGeneralSenses.isEmpty ? direct.senses.map(\.text) : directGeneralSenses
        let lemmaGeneralSenses = lemmaRow.senses.filter { $0.domainTag == nil || $0.domainTag == "学" }.map(\.text)
        let lemmaSensesText = lemmaGeneralSenses.isEmpty ? lemmaRow.senses.map(\.text) : lemmaGeneralSenses

        let directDomains = direct.specializedDomainCount
        let lemmaDomains = lemmaRow.specializedDomainCount
        let directHasA = direct.hasAcademicCore
        let lemmaHasA = lemmaRow.hasAcademicCore

        let chosenMeaning: String
        let generalMeaning: String
        let integratedSenses: [UnifiedSenseItem]
        let effectiveRowForStats: UnifiedDictRow
        let resolvedBadge: String?

        if pack != .general, !directDomainExplicit.isEmpty {
            chosenMeaning = directDomainExplicit.prefix(5).map(\.text).joined(separator: "；")
            let generalSource = (!directHasA && lemmaHasA) ? lemmaRow : direct
            generalMeaning = selectMeaning(from: generalSource, pack: .general)
            integratedSenses = deduplicateUnifiedSenses(
                directDomainExplicit + directPackSenses + lemmaDomainExplicit + lemmaPackSenses
            )
            effectiveRowForStats = direct
            resolvedBadge = pack.singleCharDomainTag
        } else if pack != .general, !lemmaDomainExplicit.isEmpty {
            chosenMeaning = lemmaDomainExplicit.prefix(5).map(\.text).joined(separator: "；")
            generalMeaning = selectMeaning(from: lemmaRow, pack: .general)
            integratedSenses = deduplicateUnifiedSenses(
                lemmaDomainExplicit + lemmaPackSenses + directPackSenses
            )
            effectiveRowForStats = lemmaRow
            resolvedBadge = pack.singleCharDomainTag
        } else {
            let firstDirectLen = directSensesText.first?.count ?? 0
            let trustedClean = isTrustedCleanCore(directSenses: directSensesText, lemmaSenses: lemmaSensesText)
            let directLooksPoisonedOrNarrow: Bool = {
                if trustedClean { return false }
                if directSensesText.isEmpty && !lemmaSensesText.isEmpty { return true }
                guard let firstDirect = directSensesText.first, !lemmaSensesText.isEmpty else { return false }

                let lemmaChars = Set(lemmaSensesText.flatMap { meaningfulCJKChars($0) })
                let firstOverlap = meaningfulCJKChars(firstDirect).intersection(lemmaChars).count
                let laterOverlap = directSensesText.dropFirst().contains {
                    !meaningfulCJKChars($0).intersection(lemmaChars).isEmpty
                }
                let laterExact = directSensesText.dropFirst().contains { lemmaSensesText.contains($0) }

                if !directHasA && lemmaHasA {
                    if directDomains >= 1
                        && firstDirect.count <= 5
                        && directSensesText.allSatisfy({ $0.count <= 5 && !isAbbreviationOrJargonGloss($0) }) {
                        let directDomainMatchesFirst = hasDomainOverlap(firstDirect, in: direct)
                        let lemmaDomainMatchesFirst = hasDomainOverlap(firstDirect, in: lemmaRow)
                        if (directDomainMatchesFirst && (directDomains > lemmaDomains || ((direct.domainMask & (1 << 6)) != 0)))
                            || (directDomains > lemmaDomains && (!directSensesText.isEmpty && firstOverlap > 0)) {
                            return false
                        }
                        if firstOverlap == 0 && lemmaDomainMatchesFirst && directSensesText.count == 1 {
                            return false
                        }
                    }

                    let hasLongOrAbbr = directSensesText.contains {
                        $0.count >= 5 || isAbbreviationOrJargonGloss($0)
                    }
                    return directSensesText.count <= 2
                        || firstOverlap == 0
                        || hasLongOrAbbr
                        || lemmaDomains > directDomains
                }

                if directHasA && lemmaHasA {
                    let isComparativeOrSuperlative = key.hasSuffix("er") || key.hasSuffix("est")
                    let lemmaMuchMoreFrequent = lemmaRow.freqRank > 0 && (direct.freqRank == 0 || direct.freqRank > lemmaRow.freqRank * 4)
                    if isComparativeOrSuperlative
                        && directSensesText.count <= 2
                        && directDomains < 4
                        && !firstDirect.hasSuffix("的")
                        && firstOverlap == 0
                        && lemmaSensesText.count >= 3
                        && (lemmaDomains >= directDomains || directSensesText.count == 1 || lemmaMuchMoreFrequent) {
                        return true
                    }

                    guard lemmaDomains >= directDomains || lemmaMuchMoreFrequent else { return false }
                    let isRegularSuffix = key.hasSuffix("s") || key.hasSuffix("ing") || key.hasSuffix("ed") || isComparativeOrSuperlative
                    guard isRegularSuffix || (directSensesText.count == 1 && firstDirectLen >= 5) else {
                        return false
                    }
                    let lemmaFirstLen = lemmaSensesText.first?.count ?? 99
                    if firstDirectLen >= 5
                        && (!firstDirect.hasSuffix("的") || (directSensesText.count >= 2 && directSensesText[1].count <= 4 && firstOverlap == 0))
                        && (firstOverlap == 0
                            || lemmaDomains > directDomains
                            || isAbbreviationOrJargonGloss(firstDirect)
                            || (directSensesText.count >= 2 && directSensesText[1].count <= 4 && laterOverlap)) {
                        return true
                    }
                    if firstDirectLen >= 4
                        && !firstDirect.hasSuffix("的")
                        && firstOverlap == 0
                        && lemmaFirstLen <= 2
                        && (directSensesText.count >= 2 || lemmaDomains > directDomains || lemmaMuchMoreFrequent) {
                        return true
                    }
                    if !lemmaSensesText.contains(firstDirect)
                        && !firstDirect.hasSuffix("的")
                        && laterExact
                        && lemmaDomains > directDomains
                        && lemmaFirstLen < firstDirectLen {
                        return true
                    }
                    return false
                }

                return (directSensesText.count == 1 && !lemmaSensesText.isEmpty && (firstDirectLen >= 5 || lemmaDomains > directDomains || (direct.freqRank == 0 && lemmaRow.freqRank > 0)))
                    || (directSensesText.count <= 2 && lemmaSensesText.count >= 3 && directDomains <= 1 && lemmaDomains >= 3)
            }()

            if directLooksPoisonedOrNarrow {
                let hasCleanIngEdModifierFirst: Bool = {
                    guard key.hasSuffix("ing") || key.hasSuffix("ed"),
                          directSensesText.count <= 2,
                          let first = directSensesText.first else {
                        return false
                    }
                    return first.count >= 2
                        && first.count <= 4
                        && first.hasSuffix("的")
                        && !isAbbreviationOrJargonGloss(first)
                        && !first.contains("、")
                        && !first.contains("/")
                        && !first.contains(" ")
                }()

                var primaryItems: [UnifiedSenseItem] = []
                var seenTexts = Set<String>()
                if hasCleanIngEdModifierFirst, let firstDirect = directPackSenses.first {
                    primaryItems.append(firstDirect)
                    seenTexts.insert(firstDirect.text)
                }
                for item in lemmaPackSenses.prefix(5) where seenTexts.insert(item.text).inserted {
                    primaryItems.append(item)
                }
                let lemmaChars = Set(lemmaSensesText.flatMap { meaningfulCJKChars($0) })
                let isLongSingleOutlier = (directSensesText.count == 1 && firstDirectLen >= 5)
                if !isLongSingleOutlier && (key.hasSuffix("ing") || key.hasSuffix("ed") || directHasA) {
                    for (idx, item) in directPackSenses.prefix(3).enumerated() where !seenTexts.contains(item.text) {
                        let cleanShort = item.text.count <= 4 && !isAbbreviationOrJargonGloss(item.text)
                        let related = !meaningfulCJKChars(item.text).intersection(lemmaChars).isEmpty
                        if cleanShort && (related || (directHasA && idx > 0)) {
                            primaryItems.append(item)
                            seenTexts.insert(item.text)
                        }
                    }
                }
                let primaryJoined = primaryItems.prefix(5).map(\.text).joined(separator: "；")
                chosenMeaning = primaryJoined.isEmpty ? selectMeaning(from: lemmaRow, pack: pack) : primaryJoined
                generalMeaning = selectMeaning(from: lemmaRow, pack: .general)
                integratedSenses = deduplicateUnifiedSenses(primaryItems + lemmaPackSenses + directPackSenses)
                effectiveRowForStats = lemmaRow
                resolvedBadge = resolveDomainBadge(topSense: integratedSenses.first, row: lemmaRow, pack: pack)
            } else {
                let reordered = deduplicateUnifiedSenses(directPackSenses + lemmaPackSenses)
                let chosen = reordered.prefix(5).map(\.text).joined(separator: "；")
                chosenMeaning = chosen.isEmpty ? selectMeaning(from: direct, pack: pack) : chosen
                generalMeaning = selectMeaning(from: direct, pack: .general)
                integratedSenses = reordered
                effectiveRowForStats = direct
                resolvedBadge = resolveDomainBadge(topSense: integratedSenses.first, row: direct, pack: pack)
            }
        }

        let orderedCandidates = integratedSenses.map(\.text)
        let collocations = resolveCollocationsLocked(row: lemmaRow, extraRow: direct, bases: [lemma, direct.headword])
        let primarySense = TranslationSanitizer.firstPrimarySense(from: chosenMeaning)
        let secondary = Array(orderedCandidates.filter { $0 != primarySense }.prefix(5))
        let details = StructuredDictionaryDetails(
            headword: direct.headword,
            lemma: lemma,
            inflectionRelation: nil,
            phonetic: nil,
            domainBadge: resolvedBadge,
            frequencyOrLevel: deriveFrequencyOrLevel(row: effectiveRowForStats),
            primarySense: primarySense.isEmpty ? chosenMeaning : primarySense,
            secondarySenses: secondary,
            collocations: collocations,
            examplePairs: !direct.examplePairs.isEmpty ? direct.examplePairs : lemmaRow.examplePairs,
            ipa: direct.ipa ?? lemmaRow.ipa,
            integratedSenses: Array(integratedSenses.prefix(8)),
            matchedPhrase: matchedPhrase
        )
        return DictionaryEntryMatch(
            word: direct.headword,
            resolvedLemma: lemma,
            packPrimaryMeaning: chosenMeaning,
            generalMeaning: generalMeaning.isEmpty ? chosenMeaning : generalMeaning,
            candidateSenses: orderedCandidates,
            structuredDetails: details
        )
    }

    private func explicitDomainItems(from row: UnifiedDictRow, pack: DictionaryPackKind) -> [UnifiedSenseItem] {
        guard pack != .general else { return [] }
        let targetTag = pack.singleCharDomainTag
        let stemAllowed: Set<String> = ["数", "物", "化", "生", "工"]
        let academicAllowed: Set<String> = ["学", "教"]
        return row.senses.filter { item in
            guard let tag = item.domainTag else { return false }
            if tag == targetTag { return true }
            if pack == .stem && stemAllowed.contains(tag) { return true }
            if pack == .academic && academicAllowed.contains(tag) { return true }
            return false
        }
    }

    private func resolveValidatedLemmaLocked(for key: String, direct: UnifiedDictRow?) -> (lemma: String, row: UnifiedDictRow)? {
        let rawLemma: String? = isV2Schema
            ? queryV2LemmaMetaLocked(form: key)?.headword
            : queryLemmaHeadwordLocked(form: key)
        var candidateLemma = (rawLemma != key) ? rawLemma : nil
        var candidateRow = candidateLemma.flatMap { queryEntryRowLocked(key: $0) }

        if (candidateRow == nil || candidateRow?.hasAcademicCore != true),
           !(direct?.hasAcademicCore == true && (direct?.freqRank ?? 0) > 0) {
            var altCandidates: [String] = []
            if key.hasSuffix("ing"), key.count > 5 {
                let base = String(key.dropLast(3))
                if base.count >= 3, let last = base.last, last == base.dropLast().last, isASCIIConsonant(last),
                   candidateLemma == nil || candidateLemma == base {
                    altCandidates.append(String(base.dropLast()))
                }
            }
            if key.hasSuffix("ed"), key.count > 4 {
                let base = String(key.dropLast(2))
                if base.count >= 3, let last = base.last, last == base.dropLast().last, isASCIIConsonant(last),
                   candidateLemma == nil || candidateLemma == base {
                    altCandidates.append(String(base.dropLast()))
                }
            }
            if key.hasSuffix("ies"), key.count >= 4 {
                altCandidates.append(String(key.dropLast(3)) + "ie")
                altCandidates.append(String(key.dropLast(3)) + "y")
            }
            if (key.hasSuffix("sses") || key.hasSuffix("xes") || key.hasSuffix("zes") || key.hasSuffix("ches") || key.hasSuffix("shes")),
               key.count > 4,
               candidateLemma == nil || candidateLemma == String(key.dropLast(1)) {
                altCandidates.append(String(key.dropLast(2)))
            }
            if (key.hasSuffix("cking") || key.hasSuffix("cked")), key.count > 5,
               let cur = candidateLemma, cur.hasSuffix("ck") {
                altCandidates.append(String(cur.dropLast(1)))
            }

            for alt in altCandidates where alt != key {
                if let altRow = queryEntryRowLocked(key: alt), altRow.hasAcademicCore {
                    candidateLemma = alt
                    candidateRow = altRow
                    break
                }
            }
        }

        guard var lemma = candidateLemma, var lemmaRow = candidateRow else {
            return nil
        }

        if let direct,
           (key.hasSuffix("ing") && key.count > 5) || (key.hasSuffix("ed") && key.count > 4) {
            let base = key.hasSuffix("ing") ? String(key.dropLast(3)) : String(key.dropLast(2))
            if lemma == base {
                let altE = base + "e"
                if let altRow = queryEntryRowLocked(key: altE), altRow.hasAcademicCore {
                    let directChars = allMeaningfulCJKChars(direct)
                    let lemmaChars = allMeaningfulCJKChars(lemmaRow)
                    let altChars = allMeaningfulCJKChars(altRow)
                    if !directChars.isEmpty
                        && directChars.intersection(lemmaChars).isEmpty
                        && !directChars.intersection(altChars).isEmpty {
                        lemma = altE
                        lemmaRow = altRow
                    }
                }
            }
        }

        if key.hasSuffix("ss") && lemma == String(key.dropLast(1)) {
            return nil
        }

        if let direct {
            let hasInflectionSuffix = key.hasSuffix("s") || key.hasSuffix("ed") || key.hasSuffix("ing")
                || key.hasSuffix("er") || key.hasSuffix("est") || key.hasSuffix("ly")
            if direct.freqRank > 0, direct.freqRank <= 1500,
               (!hasInflectionSuffix || (lemmaRow.freqRank > 0 && direct.freqRank < lemmaRow.freqRank)) {
                return nil
            }
            let directHasA = direct.hasAcademicCore
            let lemmaHasA = lemmaRow.hasAcademicCore
            let directDomains = direct.totalDomainCount
            let lemmaDomains = lemmaRow.totalDomainCount
            if directHasA && !lemmaHasA && lemmaDomains < directDomains {
                return nil
            }
            if directHasA && !lemmaHasA && directDomains >= 2 && lemmaDomains <= directDomains {
                return nil
            }
        }

        return (lemma, lemmaRow)
    }

    private func resolveNonEmptyMeaningPairLocked(
        startingWord: String,
        startingRow: UnifiedDictRow,
        pack: DictionaryPackKind
    ) -> (lemma: String, row: UnifiedDictRow)? {
        var currentWord = startingWord
        var currentRow = startingRow
        var visited = Set<String>([currentWord])

        for _ in 0..<3 {
            let chosen = selectMeaning(from: currentRow, pack: pack)
            if !chosen.isEmpty || !currentRow.senses.isEmpty {
                return (currentWord, currentRow)
            }

            if let (nextLemma, nextRow) = resolveValidatedLemmaLocked(for: currentWord, direct: currentRow),
               visited.insert(nextLemma).inserted {
                currentWord = nextLemma
                currentRow = nextRow
                continue
            }

            var stepped = false
            for stem in ruleStems(for: currentWord) where visited.insert(stem).inserted {
                if let stemRow = queryEntryRowLocked(key: stem) {
                    currentWord = stem
                    currentRow = stemRow
                    stepped = true
                    break
                }
                if let (stemLemma, stemLemmaRow) = resolveValidatedLemmaLocked(for: stem, direct: nil),
                   visited.insert(stemLemma).inserted {
                    currentWord = stemLemma
                    currentRow = stemLemmaRow
                    stepped = true
                    break
                }
            }
            if !stepped { break }
        }

        let finalChosen = selectMeaning(from: currentRow, pack: pack)
        return (!finalChosen.isEmpty || !currentRow.senses.isEmpty) ? (currentWord, currentRow) : nil
    }

    // MARK: - Sense Helpers

    private static let inflectionStopCJK: Set<Character> = [
        "的", "了", "是", "在", "和", "与", "地", "得", "着", "被", "把", "将", "向", "对", "于", "从", "为", "之", "而", "一", "个", "这", "那", "使", "让", "令", "人"
    ]

    private func meaningfulCJKChars(_ text: String) -> Set<Character> {
        Set(text.unicodeScalars.compactMap { scalar in
            guard (0x4E00...0x9FFF).contains(scalar.value) else { return nil }
            let ch = Character(scalar)
            return Self.inflectionStopCJK.contains(ch) ? nil : ch
        })
    }

    private func allMeaningfulCJKChars(_ row: UnifiedDictRow) -> Set<Character> {
        var result = Set<Character>()
        for sense in row.senses {
            result.formUnion(meaningfulCJKChars(sense.text))
        }
        return result
    }

    private func isAbbreviationOrJargonGloss(_ sense: String) -> Bool {
        if sense.count >= 6 {
            let jargonSuffixes = ["系统", "装置", "协会", "学会", "中心", "机构", "综合征", "协议", "委员会", "公司", "学院", "大学", "医院", "研究所", "组织", "部队"]
            if jargonSuffixes.contains(where: { sense.hasSuffix($0) }) {
                return true
            }
        }
        let noiseTags = ["人名", "地名", "号元素", "诺谟图", "综合征"]
        if noiseTags.contains(where: { sense.contains($0) }) {
            return true
        }
        if sense.unicodeScalars.allSatisfy({ $0.isASCII }) {
            return true
        }
        return false
    }

    private func isTrustedCleanCore(directSenses: [String], lemmaSenses: [String]) -> Bool {
        guard !directSenses.isEmpty, !lemmaSenses.isEmpty else { return false }
        let allShortClean = directSenses.allSatisfy {
            $0.count <= 4 && !isAbbreviationOrJargonGloss($0) && !$0.contains("、") && !$0.contains("/") && !$0.contains(" ")
        }
        guard allShortClean else { return false }
        return directSenses.allSatisfy { lemmaSenses.contains($0) }
    }

    private func hasDomainOverlap(_ sense: String, in row: UnifiedDictRow) -> Bool {
        let senseChars = meaningfulCJKChars(sense)
        guard !senseChars.isEmpty else { return false }
        return row.senses.contains { item in
            guard let tag = item.domainTag, tag != "学" else { return false }
            return !senseChars.intersection(meaningfulCJKChars(item.text)).isEmpty
        }
    }

    private func isASCIIConsonant(_ ch: Character) -> Bool {
        guard let scalar = ch.unicodeScalars.first, ch.unicodeScalars.count == 1 else { return false }
        guard (0x0061...0x007A).contains(scalar.value) else { return false }
        return !"aeiou".contains(ch)
    }

    private func resolveDomainBadge(topSense: UnifiedSenseItem?, row: UnifiedDictRow, pack: DictionaryPackKind) -> String? {
        if let tag = TranslationSanitizer.sanitizeSingleDomainTag(topSense?.domainTag) {
            return tag
        }
        if pack != .general {
            return pack.singleCharDomainTag
        }
        return firstDomainTag(fromMask: row.domainMask, preferredPack: pack)
    }

    private func firstDomainTag(fromMask mask: UInt16, preferredPack: DictionaryPackKind) -> String? {
        if preferredPack != .general && (mask & preferredPack.v2DomainMask) != 0 {
            return preferredPack.singleCharDomainTag
        }
        let orderedBits: [(UInt16, String)] = [
            (1 << 8, "医"), (1 << 9, "法"), (1 << 1, "数"), (1 << 7, "金"),
            (1 << 6, "计"), (1 << 2, "物"), (1 << 3, "化"), (1 << 4, "生"),
            (1 << 5, "工"), (1 << 10, "俚"), (1 << 11, "口"), (1 << 12, "教"),
            (1 << 0, "学")
        ]
        var specialized: [String] = []
        for (bit, tag) in orderedBits where (mask & bit) != 0 {
            if tag != "学" { specialized.append(tag) }
        }
        if specialized.count == 1 {
            return specialized[0]
        }
        if specialized.isEmpty && (mask & (1 << 0)) != 0 {
            return "学"
        }
        return nil
    }

    private func domainBitMask(forTag tag: String) -> UInt16 {
        switch tag {
        case "学": return 1 << 0
        case "数": return 1 << 1
        case "物": return 1 << 2
        case "化": return 1 << 3
        case "生": return 1 << 4
        case "工": return 1 << 5
        case "计": return 1 << 6
        case "金": return 1 << 7
        case "医": return 1 << 8
        case "法": return 1 << 9
        case "俚": return 1 << 10
        case "口": return 1 << 11
        case "教": return 1 << 12
        default: return 0
        }
    }

    private func deriveFrequencyOrLevel(row: UnifiedDictRow) -> String? {
        if let lvl = row.level?.trimmingCharacters(in: .whitespacesAndNewlines), !lvl.isEmpty {
            return lvl
        }
        if row.freqRank > 0 && row.freqRank <= 3000 {
            return "核心"
        }
        return nil
    }

    private func deduplicateUnifiedSenses(_ items: [UnifiedSenseItem]) -> [UnifiedSenseItem] {
        var result: [UnifiedSenseItem] = []
        var seen = Set<String>()
        for item in items where !item.text.isEmpty {
            if seen.insert(item.text).inserted {
                result.append(item)
            }
        }
        return result
    }

    // MARK: - SQLite Queries & Payload Decode

    private func queryEntryRowLocked(key: String) -> UnifiedDictRow? {
        if let cached = hotDecodedRowCache[key] {
            return cached
        }
        let row: UnifiedDictRow? = isV2Schema
            ? queryV2EntryByWordLocked(key: key)
            : queryV1EntryRowLocked(key: key)
        if let row {
            if hotDecodedRowCache.count >= maxHotCacheCount {
                hotDecodedRowCache.removeAll(keepingCapacity: true)
            }
            hotDecodedRowCache[key] = row
        }
        return row
    }

    private func queryV2EntryByWordLocked(key: String) -> UnifiedDictRow? {
        guard let db = mainDB else { return nil }
        let sql = "SELECT id, headword, domain_mask, freq_rank, gloss_preview, payload FROM entries WHERE headword = ? LIMIT 1;"
        guard let stmt = prepareOrReuseStmtLocked(cache: &stmtEntryByWord, db: db, sql: sql) else {
            return nil
        }
        defer { sqlite3_reset(stmt) }
        sqlite3_bind_text(stmt, 1, key, -1, dictSqliteTransient)
        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
        return readV2RowLocked(stmt: stmt)
    }

    private func queryV2EntryByIDLocked(id: Int64) -> UnifiedDictRow? {
        guard let db = mainDB else { return nil }
        let sql = "SELECT id, headword, domain_mask, freq_rank, gloss_preview, payload FROM entries WHERE id = ? LIMIT 1;"
        guard let stmt = prepareOrReuseStmtLocked(cache: &stmtEntryByID, db: db, sql: sql) else {
            return nil
        }
        defer { sqlite3_reset(stmt) }
        sqlite3_bind_int64(stmt, 1, id)
        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
        return readV2RowLocked(stmt: stmt)
    }

    private func queryV2EntryMetaLocked(key: String) -> (exists: Bool, hasAcademic: Bool, domainCount: Int, glossLength: Int)? {
        guard let db = mainDB else { return nil }
        let sql = "SELECT domain_mask, freq_rank, LENGTH(gloss_preview) FROM entries WHERE headword = ? LIMIT 1;"
        guard let stmt = prepareOrReuseStmtLocked(cache: &stmtEntryMetaByWord, db: db, sql: sql) else {
            return nil
        }
        guard let baseRow: (mask: UInt16, rank: Int, glossLen: Int) = {
            defer { sqlite3_reset(stmt) }
            sqlite3_bind_text(stmt, 1, key, -1, dictSqliteTransient)
            guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
            let m = UInt16(max(0, min(0x1FFF, sqlite3_column_int(stmt, 0))))
            let r = Int(sqlite3_column_int(stmt, 1))
            let g = Int(sqlite3_column_int(stmt, 2))
            return (m, r, g)
        }() else {
            return nil
        }
        var mask = baseRow.mask
        var rank = baseRow.rank
        var glossLen = baseRow.glossLen
        var hasAcad = ((mask & 1) != 0) || (rank > 0 && rank <= 18_000)
        // 对于自身无高频/学术标志的屈折 entry（如 `produces`），聚合关联原型（`produce`）的频次与领域信息
        if !hasAcad, let lemmaMeta = queryV2LemmaMetaLocked(form: key) {
            mask |= lemmaMeta.mask
            if lemmaMeta.rank > 0 {
                rank = (rank == 0) ? lemmaMeta.rank : min(rank, lemmaMeta.rank)
            }
            glossLen = max(glossLen, lemmaMeta.glossLen)
            hasAcad = ((mask & 1) != 0) || (rank > 0 && rank <= 18_000)
        }
        return (true, hasAcad, Int(mask.nonzeroBitCount), glossLen)
    }

    private func queryV2LemmaMetaLocked(form: String) -> (headword: String, mask: UInt16, rank: Int, glossLen: Int)? {
        guard let db = mainDB else { return nil }
        let sql = "SELECT e.headword, e.domain_mask, e.freq_rank, LENGTH(e.gloss_preview) FROM lemma_map l JOIN entries e ON e.id = l.entry_id WHERE l.form = ? LIMIT 1;"
        guard let stmt = prepareOrReuseStmtLocked(cache: &stmtLemmaMeta, db: db, sql: sql) else {
            return nil
        }
        defer { sqlite3_reset(stmt) }
        sqlite3_bind_text(stmt, 1, form, -1, dictSqliteTransient)
        guard sqlite3_step(stmt) == SQLITE_ROW,
              let hwPtr = sqlite3_column_text(stmt, 0) else {
            if hotLemmaHeadwordCache.count >= maxHotCacheCount {
                hotLemmaHeadwordCache.removeAll(keepingCapacity: true)
            }
            hotLemmaHeadwordCache[form] = ""
            return nil
        }
        let hw = String(cString: hwPtr)
        let mask = UInt16(max(0, min(0x1FFF, sqlite3_column_int(stmt, 1))))
        let rank = Int(sqlite3_column_int(stmt, 2))
        let glossLen = Int(sqlite3_column_int(stmt, 3))
        if hotLemmaHeadwordCache.count >= maxHotCacheCount {
            hotLemmaHeadwordCache.removeAll(keepingCapacity: true)
        }
        hotLemmaHeadwordCache[form] = hw
        return (hw, mask, rank, glossLen)
    }

    private func resolveAutomatonLemmaLocked(lowerToken: String) -> String? {
        guard lowerToken.count >= 2, lowerToken.unicodeScalars.allSatisfy({ $0.value >= 0x61 && $0.value <= 0x7A }) else {
            return nil
        }
        if let cached = hotLemmaHeadwordCache[lowerToken] {
            return (cached.isEmpty || cached == lowerToken) ? nil : cached
        }
        let found: String?
        if isV2Schema {
            found = queryV2LemmaMetaLocked(form: lowerToken)?.headword
        } else {
            found = queryV1LemmaLocked(form: lowerToken)
            if hotLemmaHeadwordCache.count >= maxHotCacheCount {
                hotLemmaHeadwordCache.removeAll(keepingCapacity: true)
            }
            hotLemmaHeadwordCache[lowerToken] = found ?? ""
        }
        guard let found, !found.isEmpty, found != lowerToken else { return nil }
        return found
    }

    private func queryLemmaHeadwordLocked(form: String) -> String? {
        guard let db = mainDB else { return nil }
        if !isV2Schema {
            return queryV1LemmaLocked(form: form)
        }
        let sql = "SELECT entry_id FROM lemma_map WHERE form = ? LIMIT 1;"
        guard let stmt = prepareOrReuseStmtLocked(cache: &stmtLemma, db: db, sql: sql) else {
            return nil
        }
        sqlite3_bind_text(stmt, 1, form, -1, dictSqliteTransient)
        let hasRow = (sqlite3_step(stmt) == SQLITE_ROW)
        let entryID = hasRow ? sqlite3_column_int64(stmt, 0) : 0
        sqlite3_reset(stmt)
        guard hasRow, entryID > 0, let row = queryV2EntryByIDLocked(id: entryID) else {
            return nil
        }
        if hotDecodedRowCache.count >= maxHotCacheCount {
            hotDecodedRowCache.removeAll(keepingCapacity: true)
        }
        hotDecodedRowCache[row.headword] = row
        return row.headword
    }

    private func readV2RowLocked(stmt: OpaquePointer?) -> UnifiedDictRow? {
        guard let stmt,
              let hwPtr = sqlite3_column_text(stmt, 1) else {
            return nil
        }
        let id = sqlite3_column_int64(stmt, 0)
        let headword = String(cString: hwPtr)
        let domainMask = UInt16(max(0, min(0x1FFF, sqlite3_column_int(stmt, 2))))
        let freqRank = Int(sqlite3_column_int(stmt, 3))
        let preview = sqlite3_column_text(stmt, 4).map { String(cString: $0) } ?? ""

        let blobBytes = Int(sqlite3_column_bytes(stmt, 5))
        var dto: V2PayloadDTO?
        if blobBytes > 0, let blobPtr = sqlite3_column_blob(stmt, 5) {
            let compressed = Data(bytes: blobPtr, count: blobBytes)
            if let jsonData = decompressRawOrZlib(compressed) {
                dto = try? JSONDecoder().decode(V2PayloadDTO.self, from: jsonData)
            }
        }

        var senses: [UnifiedSenseItem] = []
        if let rawSenses = dto?.s {
            for s in rawSenses {
                let dTag = TranslationSanitizer.sanitizeSingleDomainTag(s.d)
                let pos = s.p?.trimmingCharacters(in: .whitespacesAndNewlines)
                for rawText in s.t {
                    for part in TranslationSanitizer.senseList(from: rawText) where !part.isEmpty {
                        senses.append(UnifiedSenseItem(text: part, domainTag: dTag, posCode: pos))
                    }
                }
            }
        }
        if senses.isEmpty, !preview.isEmpty {
            for part in TranslationSanitizer.senseList(from: preview) {
                senses.append(UnifiedSenseItem(text: part, domainTag: firstDomainTag(fromMask: domainMask, preferredPack: .general)))
            }
        }

        let cleanCollocations: [String] = (dto?.c ?? []).compactMap { rawCol in
            let parts = rawCol.components(separatedBy: "·")
            if parts.count >= 2 {
                let lhs = parts[0].trimmingCharacters(in: .whitespacesAndNewlines)
                let rhs = TranslationSanitizer.firstPrimarySense(from: parts.dropFirst().joined(separator: "·"))
                guard !lhs.isEmpty && !rhs.isEmpty else { return nil }
                return "\(lhs) · \(rhs)"
            }
            let cleaned = TranslationSanitizer.pureTranslation(rawCol, maxSegments: 2)
            return cleaned.isEmpty ? nil : cleaned
        }

        let examples: [DictionaryExamplePair] = (dto?.x ?? []).prefix(2).compactMap { pair in
            guard pair.count >= 2 else { return nil }
            let src = pair[0].trimmingCharacters(in: .whitespacesAndNewlines)
            let zh = pair[1].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !src.isEmpty && !zh.isEmpty else { return nil }
            return DictionaryExamplePair(source: src, translation: zh)
        }

        let ipaClean: String? = dto?.p?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        let levelClean: String? = dto?.l?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty

        return UnifiedDictRow(
            id: id,
            headword: headword,
            domainMask: domainMask,
            freqRank: freqRank,
            glossPreview: preview,
            ipa: ipaClean,
            level: levelClean,
            senses: senses,
            collocations: Array(cleanCollocations.prefix(3)),
            examplePairs: examples
        )
    }

    private func resolvePhraseRecordLocked(probe: PhraseProbeMatch) -> PhraseBuiltinRecord? {
        if probe.isBuiltin, let rec = phraseAutomaton.builtinRecord(for: probe.phraseID) {
            return rec
        }
        guard let db = mainDB else { return nil }
        let sql = "SELECT pattern, kind, domain_mask, gloss FROM phrases WHERE id = ? LIMIT 1;"
        guard let stmt = prepareOrReuseStmtLocked(cache: &stmtPhraseByID, db: db, sql: sql) else {
            return nil
        }
        defer { sqlite3_reset(stmt) }
        sqlite3_bind_int64(stmt, 1, Int64(probe.phraseID))
        guard sqlite3_step(stmt) == SQLITE_ROW,
              let pPtr = sqlite3_column_text(stmt, 0),
              let gPtr = sqlite3_column_text(stmt, 3) else {
            return nil
        }
        let pattern = String(cString: pPtr)
        let kind = UInt8(max(0, min(3, sqlite3_column_int(stmt, 1))))
        let dMask = UInt16(max(0, min(0x1FFF, sqlite3_column_int(stmt, 2))))
        let cleanGloss = TranslationSanitizer.pureTranslation(String(cString: gPtr), maxSegments: 3)
        guard !cleanGloss.isEmpty else { return nil }
        return PhraseBuiltinRecord(pattern: pattern, gloss: cleanGloss, domainMask: dMask, kind: kind)
    }

    private func resolveCollocationsLocked(row: UnifiedDictRow?, extraRow: UnifiedDictRow? = nil, bases: [String]) -> [String] {
        var results: [String] = []
        var seen = Set<String>()
        for col in (row?.collocations ?? []) + (extraRow?.collocations ?? []) {
            if seen.insert(col.lowercased()).inserted {
                results.append(col)
                if results.count >= 3 { return results }
            }
        }
        if isV2Schema && !results.isEmpty {
            return results
        }
        for col in queryCollocationsLocked(bases: bases) {
            if seen.insert(col.lowercased()).inserted {
                results.append(col)
                if results.count >= 3 { break }
            }
        }
        return results
    }

    private func queryCollocationsLocked(bases: [String]) -> [String] {
        guard let db = mainDB else { return [] }
        let sql = isV2Schema
            ? "SELECT pattern, gloss FROM phrases WHERE pattern >= ? AND pattern < ? LIMIT 6;"
            : "SELECT w, g FROM entries WHERE w >= ? AND w < ? LIMIT 6;"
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
                if phrase.contains("(") || phrase.contains(")") || phrase.contains("[") || phrase.contains("/") || phrase.contains("*") {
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

    // MARK: - V1 Legacy Fallback Helpers

    private func queryV1EntryRowLocked(key: String) -> UnifiedDictRow? {
        guard let db = mainDB else { return nil }
        let sql = "SELECT w, g, a, c, s, f, m, l FROM entries WHERE w = ? LIMIT 1;"
        guard let stmt = prepareOrReuseStmtLocked(cache: &stmtEntryByWord, db: db, sql: sql) else {
            return nil
        }
        defer { sqlite3_reset(stmt) }
        sqlite3_bind_text(stmt, 1, key, -1, dictSqliteTransient)
        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
        return readV1RowLocked(stmt: stmt)
    }

    private func queryV1LemmaLocked(form: String) -> String? {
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

    private func readV1RowLocked(stmt: OpaquePointer?) -> UnifiedDictRow? {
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
        let w = String(cString: wPtr)
        let g = String(cString: gPtr)
        let a = opt(2)
        let c = opt(3)
        let s = opt(4)
        let f = opt(5)
        let m = opt(6)
        let l = opt(7)

        var mask: UInt16 = 0
        if a != nil { mask |= (1 << 0) }
        if s != nil { mask |= (1 << 1) }
        if c != nil { mask |= (1 << 6) }
        if f != nil { mask |= (1 << 7) }
        if m != nil { mask |= (1 << 8) }
        if l != nil { mask |= (1 << 9) }

        var senses: [UnifiedSenseItem] = []
        let taggedColumns: [(String?, String?)] = [
            (g, nil), (a, "学"), (s, "数"), (c, "计"), (f, "金"), (m, "医"), (l, "法")
        ]
        for (rawCol, dTag) in taggedColumns {
            guard let rawCol else { continue }
            for part in TranslationSanitizer.senseList(from: rawCol) {
                senses.append(UnifiedSenseItem(text: part, domainTag: dTag))
            }
        }
        return UnifiedDictRow(
            id: 0,
            headword: w,
            domainMask: mask,
            freqRank: a != nil ? 5000 : 0,
            glossPreview: TranslationSanitizer.pureTranslation(g, maxSegments: 2),
            ipa: nil,
            level: nil,
            senses: senses,
            collocations: [],
            examplePairs: []
        )
    }

    // MARK: - Low-level SQLite & Decompression Utilities

    private func decompressRawOrZlib(_ data: Data) -> Data? {
        guard !data.isEmpty else { return nil }

        let decoded: Data? = data.withUnsafeBytes { rawBuf -> Data? in
            guard let basePtr = rawBuf.bindMemory(to: UInt8.self).baseAddress else { return nil }
            let count = rawBuf.count

            // 1. 直接按 raw DEFLATE (wbits = -15) 解压至预分配 64KB 缓冲区
            let outLen = compression_decode_buffer(
                decompressScratch,
                decompressScratchCapacity,
                basePtr,
                count,
                nil,
                COMPRESSION_ZLIB
            )
            if outLen > 0 && outLen < decompressScratchCapacity {
                return Data(bytes: decompressScratch, count: outLen)
            }

            // 2. 若源数据包含 2 字节 RFC-1950 zlib 头 + 4 字节 Adler32 尾，剥离后二次解压
            if count >= 6,
               (basePtr[0] & 0x0F) == 0x08,
               (((Int(basePtr[0]) << 8) | Int(basePtr[1])) % 31) == 0 {
                let headerSize = (basePtr[1] & 0x20) != 0 ? 6 : 2
                let payloadLen = count - headerSize - 4
                if payloadLen > 0 {
                    let strippedLen = compression_decode_buffer(
                        decompressScratch,
                        decompressScratchCapacity,
                        basePtr.advanced(by: headerSize),
                        payloadLen,
                        nil,
                        COMPRESSION_ZLIB
                    )
                    if strippedLen > 0 && strippedLen < decompressScratchCapacity {
                        return Data(bytes: decompressScratch, count: strippedLen)
                    }
                }
            }
            return nil
        }

        if let decoded {
            return decoded
        }
        return try? (data as NSData).decompressed(using: .zlib) as Data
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

    private func queryMetaIntLocked(db: OpaquePointer?, key: String) -> Int? {
        guard let db else { return nil }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT v FROM meta WHERE k = ? LIMIT 1;", -1, &stmt, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, key, -1, dictSqliteTransient)
        guard sqlite3_step(stmt) == SQLITE_ROW, let ptr = sqlite3_column_text(stmt, 0) else { return nil }
        return Int(String(cString: ptr))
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
        if word.hasSuffix("cking"), word.count > 6 {
            stems.append(String(word.dropLast(4)))
        }
        if word.hasSuffix("cked"), word.count > 5 {
            stems.append(String(word.dropLast(3)))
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
        if word.hasSuffix("ier"), word.count > 5 {
            let b3 = String(word.dropLast(3))
            stems.append(b3 + "y")
            stems.append(b3 + "ie")
        }
        if word.hasSuffix("iest"), word.count > 6 {
            let b4 = String(word.dropLast(4))
            stems.append(b4 + "y")
            stems.append(b4 + "ie")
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

    // MARK: - Sentence Tokenization & Seed Phrases

    public static func tokenizeSentenceForAutomaton(_ sentence: String) -> (tokens: [String], canBridgeToNext: [Bool]) {
        let scalars = Array(sentence.unicodeScalars)
        let n = scalars.count
        var tokens: [String] = []
        var spans: [(start: Int, end: Int)] = []
        var i = 0
        while i < n {
            let s = scalars[i]
            let isWordChar = (s.value >= 0x41 && s.value <= 0x5A)
                || (s.value >= 0x61 && s.value <= 0x7A)
                || (s.value >= 0x30 && s.value <= 0x39)
                || s.value == 0x27 || s.value == 0x2019 || s.value == 0x2D
            if isWordChar {
                let start = i
                i += 1
                while i < n {
                    let c = scalars[i]
                    let ok = (c.value >= 0x41 && c.value <= 0x5A)
                        || (c.value >= 0x61 && c.value <= 0x7A)
                        || (c.value >= 0x30 && c.value <= 0x39)
                        || c.value == 0x27 || c.value == 0x2019 || c.value == 0x2D
                    if !ok { break }
                    i += 1
                }
                let word = String(String.UnicodeScalarView(scalars[start..<i]))
                    .trimmingCharacters(in: CharacterSet(charactersIn: "-'’"))
                    .lowercased()
                if !word.isEmpty {
                    tokens.append(word)
                    spans.append((start, i))
                }
            } else {
                i += 1
            }
        }

        var canBridge = [Bool](repeating: false, count: tokens.count)
        let hardDelims: Set<UInt32> = [0x2E, 0x3B, 0x3A, 0x3F, 0x21, 0x2022, 0x7C, 0x25AA] // . ; : ? ! • | ▪
        for k in 0..<max(0, tokens.count - 1) {
            let gapStart = spans[k].end
            let gapEnd = spans[k + 1].start
            var ok = true
            var newlineRun = 0
            for p in gapStart..<gapEnd {
                let v = scalars[p].value
                if hardDelims.contains(v) {
                    ok = false
                    break
                }
                if v == 0x0A {
                    newlineRun += 1
                    if newlineRun >= 2 {
                        ok = false
                        break
                    }
                } else if v != 0x0D && v != 0x20 {
                    newlineRun = 0
                }
            }
            canBridge[k] = ok
        }
        return (tokens, canBridge)
    }

    private static func builtinPhraseSeedRecords() -> [PhraseBuiltinRecord] {
        [
            PhraseBuiltinRecord(pattern: "river bank", gloss: "河岸；河堤", domainMask: 0, kind: 0),
            PhraseBuiltinRecord(pattern: "central bank", gloss: "中央银行", domainMask: 1 << 7, kind: 0),
            PhraseBuiltinRecord(pattern: "monetary reserves", gloss: "货币储备；外汇储备", domainMask: 1 << 7, kind: 0),
            PhraseBuiltinRecord(pattern: "cognitive load", gloss: "认知负荷", domainMask: 1 << 0, kind: 0),
            PhraseBuiltinRecord(pattern: "coil spring", gloss: "螺旋弹簧；盘簧", domainMask: 1 << 5, kind: 0),
            PhraseBuiltinRecord(pattern: "electrical charge", gloss: "电荷；带电量", domainMask: 1 << 2, kind: 0),
            PhraseBuiltinRecord(pattern: "active retrieval", gloss: "主动提取；检索练习", domainMask: 1 << 12, kind: 0),
            PhraseBuiltinRecord(pattern: "synaptic pathways", gloss: "突触通路", domainMask: 1 << 4, kind: 0),
            PhraseBuiltinRecord(pattern: "cross-language reading", gloss: "跨语言阅读", domainMask: 1 << 0, kind: 0),
            PhraseBuiltinRecord(pattern: "spaced intervals", gloss: "分散间隔；间隔重复周期", domainMask: 1 << 12, kind: 0),
            PhraseBuiltinRecord(pattern: "a lot of", gloss: "许多；大量", domainMask: 0, kind: 0),
            PhraseBuiltinRecord(pattern: "lots of", gloss: "大量；很多", domainMask: 0, kind: 0),
            PhraseBuiltinRecord(pattern: "in order to", gloss: "为了；以便", domainMask: 0, kind: 0),
            PhraseBuiltinRecord(pattern: "with respect to", gloss: "关于；就……而言；对某变量", domainMask: 1 << 1, kind: 0),
            PhraseBuiltinRecord(pattern: "in terms of", gloss: "就……而言；用……表示", domainMask: 1 << 0, kind: 0),
            PhraseBuiltinRecord(pattern: "rate of change", gloss: "变化率；瞬时变化率", domainMask: 1 << 1, kind: 0),
            PhraseBuiltinRecord(pattern: "mean value", gloss: "中值；平均值", domainMask: 1 << 1, kind: 0),
            PhraseBuiltinRecord(pattern: "chain rule", gloss: "链式法则", domainMask: 1 << 1, kind: 0),
            PhraseBuiltinRecord(pattern: "such as", gloss: "例如；诸如", domainMask: 0, kind: 0),
            PhraseBuiltinRecord(pattern: "as well as", gloss: "以及；不仅……而且", domainMask: 0, kind: 0),
            PhraseBuiltinRecord(pattern: "on the other hand", gloss: "另一方面；相反地", domainMask: 0, kind: 0),
            PhraseBuiltinRecord(pattern: "according to", gloss: "根据；按照", domainMask: 0, kind: 0),
            PhraseBuiltinRecord(pattern: "due to", gloss: "由于；归因于", domainMask: 0, kind: 0),
            PhraseBuiltinRecord(pattern: "take * into account", gloss: "把……考虑在内；顾及", domainMask: 0, kind: 1),
            PhraseBuiltinRecord(pattern: "take * into consideration", gloss: "把……纳入考量；体谅", domainMask: 0, kind: 1),
            PhraseBuiltinRecord(pattern: "not only * but also", gloss: "不仅……而且", domainMask: 0, kind: 1),
            PhraseBuiltinRecord(pattern: "keep * in mind", gloss: "牢记；把……记在心里", domainMask: 0, kind: 1),
            PhraseBuiltinRecord(pattern: "put * off", gloss: "推迟；使反感", domainMask: 0, kind: 1),
            PhraseBuiltinRecord(pattern: "look * up", gloss: "查阅；向上看", domainMask: 0, kind: 1),
            PhraseBuiltinRecord(pattern: "bring * up", gloss: "提出；抚养；呕吐", domainMask: 0, kind: 1),
            PhraseBuiltinRecord(pattern: "turn * down", gloss: "拒绝；调低", domainMask: 0, kind: 1),
            PhraseBuiltinRecord(pattern: "make * up", gloss: "编造；组成；弥补", domainMask: 0, kind: 1)
        ]
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
