import CoreGraphics
import Foundation
import NaturalLanguage
import os

/// 悬停识别到的词语类型：单个词 vs 多词短语搭配。
public enum HoverLookupKind: String, Equatable, Sendable {
    case singleWord
    case phrase
}

/// 词组悬停时，每个组成词上方独立弹出的轻量词义锚点数据。
public struct HoverWordGlossItem: Identifiable, Equatable, Sendable {
    public let id: String
    public let word: String
    public let pageRect: CGRect
    public let shortGloss: String
    public let phonetic: String?
    public let partOfSpeech: String?

    public init(
        id: String,
        word: String,
        pageRect: CGRect,
        shortGloss: String,
        phonetic: String? = nil,
        partOfSpeech: String? = nil
    ) {
        self.id = id
        self.word = word
        self.pageRect = pageRect
        self.shortGloss = shortGloss
        self.phonetic = phonetic
        self.partOfSpeech = partOfSpeech
    }
}

/// Pencil 悬停识别结果（完整描述去词典化统一词卡或词组逐词小窗 + 统领大窗所需全部数据）。
public struct HoverLookupResult: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let kind: HoverLookupKind
    public let pageIndex: Int
    public let spokenText: String
    public let sourceLanguage: String
    public let primaryPageRect: CGRect
    public let contextSentence: String
    public let contextualTranslation: String
    public let dictionaryTranslation: String
    public let phonetic: String?
    public let partOfSpeech: String?
    public let dictionaryPackBadge: String?
    public let wordItems: [HoverWordGlossItem]
    public let structuredDetails: StructuredDictionaryDetails?

    public init(
        id: UUID = UUID(),
        kind: HoverLookupKind,
        pageIndex: Int,
        spokenText: String,
        sourceLanguage: String,
        primaryPageRect: CGRect,
        contextSentence: String,
        contextualTranslation: String,
        dictionaryTranslation: String,
        phonetic: String? = nil,
        partOfSpeech: String? = nil,
        dictionaryPackBadge: String? = nil,
        wordItems: [HoverWordGlossItem] = [],
        structuredDetails: StructuredDictionaryDetails? = nil
    ) {
        self.id = id
        self.kind = kind
        self.pageIndex = pageIndex
        self.spokenText = spokenText
        self.sourceLanguage = sourceLanguage
        self.primaryPageRect = primaryPageRect
        self.contextSentence = contextSentence
        self.contextualTranslation = contextualTranslation
        self.dictionaryTranslation = dictionaryTranslation
        self.phonetic = phonetic
        self.partOfSpeech = partOfSpeech
        self.dictionaryPackBadge = dictionaryPackBadge
        self.wordItems = wordItems
        self.structuredDetails = structuredDetails
    }
}

// MARK: - L1 Synchronous Context Analyzers (NLTagger POS/Lemma + Topic Domain Profiler)

/// L1 同步句法词性（POS）与词形缓存分析器：整句单次轻量 `NLTagger` 解析 + 确定性英语句法线索并缓存，悬停 `< 0.5ms`。
public enum SentenceMorphAnalyzer {
    public struct AnalyzedToken: Sendable {
        public let range: NSRange
        public let lowerWord: String
        public let posTag: NLTag?
        public let lemma: String?
    }

    private struct CacheBox: Sendable {
        var order: [String] = []
        var entries: [String: [AnalyzedToken]] = [:]
    }

    private final class TaggerBox: @unchecked Sendable {
        let tagger = NLTagger(tagSchemes: [.lexicalClass])
        var isPrewarmed = false
    }

    private static let cacheLock = OSAllocatedUnfairLock<CacheBox>(initialState: CacheBox())
    private static let taggerLock = OSAllocatedUnfairLock<TaggerBox>(initialState: TaggerBox())
    private static let maxCachedSentences = 48

    private static let infinitivePreceders: Set<String> = [
        "need", "needs", "needed", "want", "wants", "wanted", "try", "tries", "tried",
        "decide", "decides", "decided", "expect", "expects", "expected", "plan", "plans", "planned",
        "hope", "hopes", "hoped", "help", "helps", "helped", "like", "love", "hate",
        "start", "starts", "started", "begin", "begins", "began", "continue", "attempt", "fail",
        "manage", "learn", "remember", "forget", "used", "able", "ready", "going",
        "have", "has", "had", "ought", "prefer", "wish", "agree", "refuse", "promise",
        "offer", "prepare", "order", "ask", "tell", "allow", "get", "seem", "appear", "tend"
    ]

    private static let modalAuxiliaries: Set<String> = [
        "can", "could", "will", "would", "shall", "should", "may", "might", "must",
        "do", "does", "did", "cannot", "can't", "won't", "wouldn't", "shouldn't",
        "don't", "doesn't", "didn't", "let", "please"
    ]

    private static let objectDeterminersOrPronouns: Set<String> = [
        "a", "an", "the", "my", "your", "his", "her", "their", "our", "its",
        "this", "that", "these", "those", "some", "any", "me", "him", "us", "them", "it",
        "more", "two", "several", "many"
    ]

    private static let nounDeterminers: Set<String> = [
        "a", "an", "the", "this", "that", "these", "those", "my", "your", "his",
        "her", "their", "our", "its", "some", "any", "no", "every", "each", "another"
    ]

    private static let subjectPronouns: Set<String> = [
        "i", "you", "we", "they", "he", "she"
    ]

    private static let nounFollowingPrepositionsOrAux: Set<String> = [
        "of", "about", "on", "in", "for", "with", "from", "to", "by", "at",
        "is", "was", "are", "were", "has", "have", "can", "will", "would", "and", "or", "that", "which"
    ]

    /// 异步预热轻量 `NLTagger(.lexicalClass)`，彻底避免首次悬停触发苹果 NLP 词法模型冷加载延迟。
    public static func prewarmIfNeeded() {
        taggerLock.withLock { box in
            guard !box.isPrewarmed else { return }
            let sample = "We need to book a flight ticket before Friday."
            box.tagger.string = sample
            box.tagger.setLanguage(.english, range: sample.startIndex..<sample.endIndex)
            box.tagger.enumerateTags(
                in: sample.startIndex..<sample.endIndex,
                unit: .word,
                scheme: .lexicalClass,
                options: [.omitWhitespace, .omitPunctuation, .omitOther]
            ) { _, _ in true }
            box.isPrewarmed = true
        }
    }

    public static func analyzeSentence(_ rawSentence: String) -> [AnalyzedToken] {
        let trimmed = rawSentence.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let capped = trimmed.count > 360 ? String(trimmed.prefix(360)) : trimmed

        if let hit = cacheLock.withLock({ $0.entries[capped] }) {
            return hit
        }

        let isEnglish = (ContextTranslationEngine.detectLanguageCode(for: capped) == "en")
        let fullRange = capped.startIndex..<capped.endIndex

        let rawTagged: [(range: NSRange, lowerWord: String, posTag: NLTag?)] = taggerLock.withLock { box in
            box.tagger.string = capped
            if isEnglish {
                box.tagger.setLanguage(.english, range: fullRange)
            }
            box.isPrewarmed = true
            var collected: [(NSRange, String, NLTag?)] = []
            collected.reserveCapacity(24)
            box.tagger.enumerateTags(
                in: fullRange,
                unit: .word,
                scheme: .lexicalClass,
                options: [.omitWhitespace, .omitPunctuation, .omitOther]
            ) { posTag, tokenRange in
                let nsRange = NSRange(tokenRange, in: capped)
                let rawToken = String(capped[tokenRange])
                collected.append((nsRange, rawToken.lowercased(), posTag))
                return true
            }
            return collected
        }

        let tokens: [AnalyzedToken] = rawTagged.enumerated().map { idx, item in
            let heuristic = inferDeterministicPOS(in: rawTagged, index: idx, sentence: capped)
            return AnalyzedToken(
                range: item.range,
                lowerWord: item.lowerWord,
                posTag: heuristic ?? item.posTag,
                lemma: nil
            )
        }

        let analyzedTokens = tokens
        cacheLock.withLock { box in
            if box.entries[capped] == nil {
                if box.order.count >= maxCachedSentences {
                    let evicted = box.order.removeFirst()
                    box.entries.removeValue(forKey: evicted)
                }
                box.order.append(capped)
            }
            box.entries[capped] = analyzedTokens
        }
        return analyzedTokens
    }

    public static func preferredPOS(for rawWord: String, inSentence sentence: String) -> NLTag? {
        let lower = rawWord.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lower.isEmpty else { return nil }
        // 快速确定性规则短路：目标词在句中位置明确时无需触及或等待通用分析
        if let fastPOS = fastDeterministicPOS(forLowerWord: lower, inSentence: sentence) {
            return fastPOS
        }
        let analyzed = analyzeSentence(sentence)
        return analyzed.first(where: { $0.lowerWord == lower })?.posTag
    }

    private static func hasClauseBoundary(in nsSentence: NSString, between left: NSRange, and right: NSRange) -> Bool {
        let gapLoc = NSMaxRange(left)
        let gapLen = right.location - gapLoc
        guard gapLen > 0, gapLoc >= 0, gapLoc + gapLen <= nsSentence.length else { return false }
        let gap = nsSentence.substring(with: NSRange(location: gapLoc, length: gapLen))
        return gap.contains(".") || gap.contains(",") || gap.contains(";")
            || gap.contains(":") || gap.contains("?") || gap.contains("!")
    }

    private static func inferDeterministicPOS(
        in items: [(range: NSRange, lowerWord: String, posTag: NLTag?)],
        index: Int,
        sentence: String
    ) -> NLTag? {
        let nsSentence = sentence as NSString
        let cur = items[index].lowerWord
        guard cur.count >= 2,
              !nounDeterminers.contains(cur),
              !modalAuxiliaries.contains(cur),
              !subjectPronouns.contains(cur),
              cur != "to" else {
            return nil
        }

        let prev: String? = (index >= 1 && !hasClauseBoundary(in: nsSentence, between: items[index - 1].range, and: items[index].range))
            ? items[index - 1].lowerWord : nil
        let prev2: String? = (prev != nil && index >= 2 && !hasClauseBoundary(in: nsSentence, between: items[index - 2].range, and: items[index - 1].range))
            ? items[index - 2].lowerWord : nil
        let next: String? = (index + 1 < items.count && !hasClauseBoundary(in: nsSentence, between: items[index].range, and: items[index + 1].range))
            ? items[index + 1].lowerWord : nil

        if prev == "to" {
            if let prev2, infinitivePreceders.contains(prev2) {
                return .verb
            }
            if let next, objectDeterminersOrPronouns.contains(next) {
                return .verb
            }
        }
        if let prev, modalAuxiliaries.contains(prev) {
            return .verb
        }
        if let prev, subjectPronouns.contains(prev), let next, objectDeterminersOrPronouns.contains(next) {
            return .verb
        }
        if let prev, nounDeterminers.contains(prev) {
            return .noun
        }
        if let prev2, nounDeterminers.contains(prev2), prev != nil {
            if next == nil || nounFollowingPrepositionsOrAux.contains(next ?? "") {
                return .noun
            }
        }
        return nil
    }

    private static func fastDeterministicPOS(forLowerWord lowerTarget: String, inSentence sentence: String) -> NLTag? {
        let trimmed = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !nounDeterminers.contains(lowerTarget),
              !modalAuxiliaries.contains(lowerTarget),
              !subjectPronouns.contains(lowerTarget),
              lowerTarget != "to" else {
            return nil
        }
        if let cached = cacheLock.withLock({ $0.entries[trimmed] }),
           let found = cached.first(where: { $0.lowerWord == lowerTarget })?.posTag {
            return found
        }
        let words = extractLowerWordsWithBoundary(from: trimmed)
        for idx in 0..<words.count where words[idx].word == lowerTarget {
            let prev = (!words[idx].hasLeftBoundary && idx >= 1) ? words[idx - 1].word : nil
            let prev2 = (prev != nil && !words[idx - 1].hasLeftBoundary && idx >= 2) ? words[idx - 2].word : nil
            let next = (idx + 1 < words.count && !words[idx + 1].hasLeftBoundary) ? words[idx + 1].word : nil

            if prev == "to" {
                if let prev2, infinitivePreceders.contains(prev2) { return .verb }
                if let next, objectDeterminersOrPronouns.contains(next) { return .verb }
            }
            if let prev, modalAuxiliaries.contains(prev) { return .verb }
            if let prev, subjectPronouns.contains(prev), let next, objectDeterminersOrPronouns.contains(next) {
                return .verb
            }
            if let prev, nounDeterminers.contains(prev) { return .noun }
            if let prev2, nounDeterminers.contains(prev2), prev != nil,
               next == nil || nounFollowingPrepositionsOrAux.contains(next ?? "") {
                return .noun
            }
        }
        return nil
    }

    private static func extractLowerWordsWithBoundary(from text: String) -> [(word: String, hasLeftBoundary: Bool)] {
        var out: [(String, Bool)] = []
        out.reserveCapacity(24)
        var current = ""
        var sawBoundary = false
        for scalar in text.unicodeScalars {
            let v = scalar.value
            if (0x41...0x5A).contains(v) || (0x61...0x7A).contains(v) || v == 0x27 || v == 0x2019 {
                let lowerV = (0x41...0x5A).contains(v) ? (v | 0x20) : v
                current.append(Character(UnicodeScalar(lowerV)!))
            } else {
                if !current.isEmpty {
                    out.append((current, sawBoundary))
                    current.removeAll(keepingCapacity: true)
                    sawBoundary = false
                }
                if v == 0x2E || v == 0x2C || v == 0x3B || v == 0x3A || v == 0x3F || v == 0x21 {
                    sawBoundary = true
                }
            }
        }
        if !current.isEmpty {
            out.append((current, sawBoundary))
        }
        return out
    }
}

/// 文档页面主题与句内领域实时加权器（纯离线零网络 `< 0.5ms`，整页向量缓存）。
public enum DocumentTopicProfiler {
    private struct PageCacheBox: Sendable {
        var order: [String] = []
        var vectors: [String: [String: Double]] = [:]
    }

    private static let pageCacheLock = OSAllocatedUnfairLock<PageCacheBox>(initialState: PageCacheBox())
    private static let maxCachedPages = 24

    private static let domainKeywords: [(tag: String, keywords: Set<String>)] = [
        ("数", ["calculus", "derivative", "integral", "integration", "theorem", "lemma", "corollary", "equation", "inequality", "matrix", "matrices", "vector", "slope", "polynomial", "limit", "limits", "function", "functions", "tangent", "secant", "graph", "triangle", "interval", "sequence", "series", "probability", "variance", "proof", "axiom", "quadratic", "continuous", "exponent", "logarithm", "algebra", "geometry"]),
        ("物", ["physics", "velocity", "acceleration", "energy", "force", "mass", "electrical", "charge", "circuit", "voltage", "current", "magnetic", "quantum", "momentum", "photon", "wave", "thermodynamics", "entropy", "coil", "spring", "optics", "refraction", "displacement"]),
        ("化", ["molecule", "molecular", "chemical", "chemistry", "reaction", "acid", "oxidation", "catalyst", "covalent", "solvent", "molar", "polymer", "ion", "isotope", "equilibrium", "reagent"]),
        ("生", ["cell", "cells", "protein", "gene", "genes", "dna", "rna", "enzyme", "synaptic", "neuron", "organism", "metabolism", "membrane", "evolution", "chromosome", "mitosis", "biology", "species"]),
        ("医", ["patient", "patients", "clinical", "clinic", "diagnose", "diagnosed", "diagnosis", "diagnostic", "symptom", "kidney", "gallbladder", "blood", "therapy", "surgery", "pathology", "tumor", "syndrome", "dosage", "prescription", "anatomy", "artery", "medical"]),
        ("法", ["court", "plaintiff", "defendant", "statute", "contract", "liability", "liable", "jurisdiction", "constitutional", "tort", "indictment", "verdict", "arbitration", "litigation", "clause", "lawsuit", "judicial", "equity"]),
        ("金", ["bank", "banking", "monetary", "reserve", "reserves", "credit", "equity", "stock", "stocks", "bond", "bonds", "interest", "inflation", "dividend", "portfolio", "asset", "assets", "hedge", "liquidity", "fiscal", "capital", "finance", "financial", "currency", "market", "markets"]),
        ("计", ["algorithm", "algorithms", "memory", "database", "compiler", "software", "buffer", "cache", "thread", "neural", "network", "protocol", "routing", "server", "sql", "binary", "recursion", "kernel", "storage", "stored", "ram", "byte", "code", "chart", "spreadsheet"]),
        ("工", ["engineering", "calibration", "torque", "hydraulic", "turbine", "beam", "alloy", "tolerance", "structural", "mechanical", "tensile", "compression"]),
        ("学", ["university", "research", "study", "hypothesis", "methodology", "empirical", "literature", "findings", "journal", "abstract", "citation", "thesis", "academic", "curriculum", "retrieval"])
    ]

    public static func domainWeights(
        forSentence sentence: String,
        pageText: String? = nil,
        documentFingerprint: String = "",
        pageIndex: Int = 0,
        pack: DictionaryPackKind = .general
    ) -> [String: Double] {
        var weights: [String: Double] = [:]

        if let pageText, !pageText.isEmpty, !documentFingerprint.isEmpty {
            let pageKey = "\(documentFingerprint)|\(pageIndex)|\(pageText.count)"
            let pageVec: [String: Double] = {
                if let cached = pageCacheLock.withLock({ $0.vectors[pageKey] }) {
                    return cached
                }
                let computed = scoreKeywords(in: pageText)
                pageCacheLock.withLock { box in
                    if box.vectors[pageKey] == nil {
                        if box.order.count >= maxCachedPages {
                            let old = box.order.removeFirst()
                            box.vectors.removeValue(forKey: old)
                        }
                        box.order.append(pageKey)
                    }
                    box.vectors[pageKey] = computed
                }
                return computed
            }()
            for (tag, val) in pageVec {
                weights[tag, default: 0.0] += val * 0.65
            }
        }

        let sentenceVec = scoreKeywords(in: sentence)
        for (tag, val) in sentenceVec {
            weights[tag, default: 0.0] += val * 1.15
        }

        if pack != .general, let tag = pack.singleCharDomainTag {
            weights[tag, default: 0.0] += 1.8
        }
        return weights
    }

    private static func scoreKeywords(in text: String) -> [String: Double] {
        let lower = text.lowercased()
        let tokens = extractLowerWords(from: lower)
        guard !tokens.isEmpty else { return [:] }

        var rawCounts: [String: Int] = [:]
        for entry in domainKeywords {
            var hits = 0
            for tok in tokens where entry.keywords.contains(tok) {
                hits += 1
            }
            if hits > 0 {
                rawCounts[entry.tag] = hits
            }
        }
        guard !rawCounts.isEmpty else { return [:] }

        var result: [String: Double] = [:]
        for (tag, hits) in rawCounts {
            // 单次命中温和加权（0.45），多次专业词共现收敛至 1.0
            result[tag] = min(1.0, Double(hits) * 0.42)
        }
        return result
    }

    private static func extractLowerWords(from lower: String) -> [String] {
        var words: [String] = []
        words.reserveCapacity(32)
        var current = ""
        for scalar in lower.unicodeScalars {
            if (0x61...0x7A).contains(scalar.value) {
                current.append(Character(scalar))
            } else if !current.isEmpty {
                if current.count >= 2 { words.append(current) }
                current.removeAll(keepingCapacity: true)
            }
        }
        if current.count >= 2 { words.append(current) }
        return words
    }
}

// MARK: - HoverLookupEngine

/// Apple Pencil 悬停智能词/短语自动机探测与同步 L1 双轨释义引擎（`< 10ms` 零网络首帧出词）。
public enum HoverLookupEngine {
    public struct GlossProfile: Equatable, Sendable {
        public let contextMeaning: String
        public let dictionarySummary: String
        public let shortWordGloss: String
        public let pos: String
        public let phonetic: String

        public init(
            contextMeaning: String,
            dictionarySummary: String,
            shortWordGloss: String,
            pos: String,
            phonetic: String
        ) {
            self.contextMeaning = contextMeaning
            self.dictionarySummary = dictionarySummary
            self.shortWordGloss = shortWordGloss
            self.pos = pos
            self.phonetic = phonetic
        }
    }

    /// 常见学术/阅读固定搭配词组库（已去词典品牌与词性标签，作为离线冷启动兜底与搭配索引）。
    public static let knownCollocations: [String: GlossProfile] = [
        "river bank": GlossProfile(
            contextMeaning: "河岸，河堤",
            dictionarySummary: "河岸；堤岸",
            shortWordGloss: "河岸",
            pos: "",
            phonetic: ""
        ),
        "central bank": GlossProfile(
            contextMeaning: "中央银行",
            dictionarySummary: "中央银行；央行",
            shortWordGloss: "央行",
            pos: "",
            phonetic: ""
        ),
        "monetary reserves": GlossProfile(
            contextMeaning: "货币储备，外汇储备",
            dictionarySummary: "货币储备；外汇储备头寸",
            shortWordGloss: "货币储备",
            pos: "",
            phonetic: ""
        ),
        "cognitive load": GlossProfile(
            contextMeaning: "认知负荷",
            dictionarySummary: "认知负荷；信息加工负载",
            shortWordGloss: "认知负荷",
            pos: "",
            phonetic: ""
        ),
        "coil spring": GlossProfile(
            contextMeaning: "螺旋弹簧",
            dictionarySummary: "螺旋弹簧；盘簧",
            shortWordGloss: "螺旋弹簧",
            pos: "",
            phonetic: ""
        ),
        "electrical charge": GlossProfile(
            contextMeaning: "电荷",
            dictionarySummary: "电荷；带电量",
            shortWordGloss: "电荷",
            pos: "",
            phonetic: ""
        ),
        "active retrieval": GlossProfile(
            contextMeaning: "主动提取",
            dictionarySummary: "主动提取；检索练习",
            shortWordGloss: "主动提取",
            pos: "",
            phonetic: ""
        ),
        "synaptic pathways": GlossProfile(
            contextMeaning: "突触通路",
            dictionarySummary: "突触通路；神经传导路径",
            shortWordGloss: "突触通路",
            pos: "",
            phonetic: ""
        ),
        "cross-language reading": GlossProfile(
            contextMeaning: "跨语言深度阅读",
            dictionarySummary: "跨语言阅读；多语理解迁移",
            shortWordGloss: "跨语阅读",
            pos: "",
            phonetic: ""
        ),
        "spaced intervals": GlossProfile(
            contextMeaning: "间隔周期",
            dictionarySummary: "分散间隔；间隔重复周期",
            shortWordGloss: "分散间隔",
            pos: "",
            phonetic: ""
        ),
        "a lot of": GlossProfile(
            contextMeaning: "许多，大量",
            dictionarySummary: "许多；大量",
            shortWordGloss: "大量",
            pos: "",
            phonetic: ""
        ),
        "lots of": GlossProfile(
            contextMeaning: "大量，很多",
            dictionarySummary: "许多；大量",
            shortWordGloss: "大量",
            pos: "",
            phonetic: ""
        ),
        "in order to": GlossProfile(
            contextMeaning: "为了，以便",
            dictionarySummary: "为了；以便",
            shortWordGloss: "以便",
            pos: "",
            phonetic: ""
        ),
        "with respect to": GlossProfile(
            contextMeaning: "关于，就……而言；对某变量",
            dictionarySummary: "关于；就……而言；对某变量",
            shortWordGloss: "关于/对…",
            pos: "",
            phonetic: ""
        ),
        "in terms of": GlossProfile(
            contextMeaning: "就……而言，用……表达",
            dictionarySummary: "依据；按照；用……表示",
            shortWordGloss: "以…计",
            pos: "",
            phonetic: ""
        ),
        "rate of change": GlossProfile(
            contextMeaning: "变化率",
            dictionarySummary: "平均变化率；瞬时变化率",
            shortWordGloss: "变化率",
            pos: "",
            phonetic: ""
        ),
        "mean value": GlossProfile(
            contextMeaning: "中值，平均值",
            dictionarySummary: "平均值；中值",
            shortWordGloss: "中值",
            pos: "",
            phonetic: ""
        ),
        "chain rule": GlossProfile(
            contextMeaning: "链式法则",
            dictionarySummary: "复合函数求导链式法则",
            shortWordGloss: "链式法则",
            pos: "",
            phonetic: ""
        ),
        "such as": GlossProfile(
            contextMeaning: "例如，诸如",
            dictionarySummary: "例如；诸如",
            shortWordGloss: "例如",
            pos: "",
            phonetic: ""
        ),
        "as well as": GlossProfile(
            contextMeaning: "以及，不仅……而且",
            dictionarySummary: "以及；除……之外还有",
            shortWordGloss: "以及",
            pos: "",
            phonetic: ""
        ),
        "on the other hand": GlossProfile(
            contextMeaning: "另一方面",
            dictionarySummary: "另一方面；相反地",
            shortWordGloss: "另一方面",
            pos: "",
            phonetic: ""
        ),
        "according to": GlossProfile(
            contextMeaning: "根据，依据",
            dictionarySummary: "根据；按照；据……所说",
            shortWordGloss: "根据",
            pos: "",
            phonetic: ""
        ),
        "due to": GlossProfile(
            contextMeaning: "由于，归因于",
            dictionarySummary: "由于；因为；归功于",
            shortWordGloss: "由于",
            pos: "",
            phonetic: ""
        )
    ]

    /// 基于页坐标与 L1 内存短语自动机 + `NLTagger` 词性/领域加权同步解析 Pencil 悬停结果。
    @MainActor
    public static func resolveHover(
        at pagePoint: PDFPagePoint,
        in layer: PageTextLayer,
        documentFingerprint: String,
        savedEntries: [SavedDictionaryEntry] = [],
        selectionEngine: RangeSelectionEngine = RangeSelectionEngine(),
        dictionaryPack: DictionaryPackKind = .general,
        sentenceTranslation: String? = nil,
        directWordTranslation: String? = nil,
        dictionaryService: DictionaryDatabaseService = .shared
    ) -> HoverLookupResult? {
        guard let wordSel = selectionEngine.select(
            at: pagePoint,
            granularity: .word,
            in: layer,
            documentFingerprint: documentFingerprint
        ) else {
            return nil
        }

        // 严格边界校验：只有笔尖真正落在词盒附近（±4.5pt 水平 / ±5.0pt 垂直）才弹出；移出词面至空白处立即返回 nil。
        let strictHitRects = wordSel.pageBounds.map(\.cgRect)
        guard strictHitRects.contains(where: { $0.insetBy(dx: -4.5, dy: -5.0).contains(pagePoint.cgPoint) }) else {
            return nil
        }

        let hoveredToken = wordSel.selectedNormalizedText.trimmingCharacters(in: .whitespacesAndNewlines)
        let lowerSingle = hoveredToken.lowercased()
        guard hoveredToken.count >= 2 || lowerSingle == "a" || lowerSingle == "i" else { return nil }

        let contextSentence = wordSel.contextSentence
        let topicWeights = DocumentTopicProfiler.domainWeights(
            forSentence: contextSentence,
            pageText: layer.normalizedText,
            documentFingerprint: documentFingerprint,
            pageIndex: layer.pageIndex,
            pack: dictionaryPack
        )

        let phraseMatch = detectPhraseAtWordSelection(
            wordSel,
            in: layer,
            savedEntries: savedEntries,
            selectionEngine: selectionEngine,
            documentFingerprint: documentFingerprint,
            dictionaryPack: dictionaryPack,
            topicDomainWeights: topicWeights,
            dictionaryService: dictionaryService
        )

        // 连续固定搭配（如 river bank / a lot of）：保留逐词锚点小窗 + 统领融合词卡
        if let phrase = phraseMatch, !phrase.summary.isDiscontinuous, let phraseSel = phrase.selection {
            let wordItems = buildWordItems(
                for: phraseSel,
                in: layer,
                savedEntries: savedEntries,
                dictionaryPack: dictionaryPack,
                sentenceTranslation: sentenceTranslation,
                topicDomainWeights: topicWeights,
                dictionaryService: dictionaryService
            )
            let dual = dualMeanings(
                for: phraseSel.selectedNormalizedText,
                contextSentence: phraseSel.contextSentence,
                savedEntries: savedEntries,
                dictionaryPack: dictionaryPack,
                sentenceTranslation: sentenceTranslation,
                directWordTranslation: directWordTranslation,
                topicDomainWeights: topicWeights,
                matchedPhrase: phrase.summary,
                dictionaryService: dictionaryService
            )
            let unionRect = wordItems.map(\.pageRect).reduce(CGRect.null) { $0.union($1) }
            let fallbackRect = phraseSel.pageBounds.first?.cgRect ?? .zero
            let primaryRect = unionRect.isNull ? fallbackRect : unionRect
            let details = buildStructuredDetails(
                headword: phraseSel.selectedNormalizedText,
                dual: dual,
                contextSentence: phraseSel.contextSentence,
                sentenceTranslation: sentenceTranslation,
                dictionaryPack: dictionaryPack,
                dictionaryService: dictionaryService,
                topicDomainWeights: topicWeights,
                matchedPhrase: phrase.summary
            )
            return HoverLookupResult(
                kind: .phrase,
                pageIndex: layer.pageIndex,
                spokenText: phraseSel.selectedNormalizedText,
                sourceLanguage: ContextTranslationEngine.detectLanguageCode(for: phraseSel.selectedNormalizedText),
                primaryPageRect: primaryRect,
                contextSentence: phraseSel.contextSentence,
                contextualTranslation: dual.contextMeaning,
                dictionaryTranslation: dual.dictionarySummary,
                phonetic: nil,
                partOfSpeech: nil,
                dictionaryPackBadge: details.domainBadge,
                wordItems: wordItems,
                structuredDetails: details
            )
        }

        // 单词或非连续搭配（如 take * into account）：单张极简建筑风词卡同步呈现搭配释义 + 全部融合义项
        let rect = wordSel.pageBounds.map(\.cgRect).reduce(CGRect.null) { $0.union($1) }
        guard !rect.isNull else { return nil }
        let preferredPOS = SentenceMorphAnalyzer.preferredPOS(for: hoveredToken, inSentence: contextSentence)
        let discontinuousSummary = phraseMatch?.summary
        let preloadedMatch = dictionaryService.lookup(
            wordOrPhrase: hoveredToken,
            pack: dictionaryPack,
            preferredPOS: preferredPOS,
            topicDomainWeights: topicWeights,
            matchedPhrase: discontinuousSummary
        )
        let dual = dualMeanings(
            for: hoveredToken,
            contextSentence: contextSentence,
            savedEntries: savedEntries,
            dictionaryPack: dictionaryPack,
            sentenceTranslation: sentenceTranslation,
            directWordTranslation: directWordTranslation,
            preferredPOS: preferredPOS,
            topicDomainWeights: topicWeights,
            matchedPhrase: discontinuousSummary,
            preloadedMatch: preloadedMatch,
            dictionaryService: dictionaryService
        )
        let details = buildStructuredDetails(
            headword: hoveredToken,
            dual: dual,
            contextSentence: contextSentence,
            sentenceTranslation: sentenceTranslation,
            dictionaryPack: dictionaryPack,
            dictionaryService: dictionaryService,
            preferredPOS: preferredPOS,
            topicDomainWeights: topicWeights,
            matchedPhrase: discontinuousSummary,
            preloadedMatch: preloadedMatch
        )
        return HoverLookupResult(
            kind: .singleWord,
            pageIndex: layer.pageIndex,
            spokenText: hoveredToken,
            sourceLanguage: ContextTranslationEngine.detectLanguageCode(for: hoveredToken),
            primaryPageRect: rect,
            contextSentence: contextSentence,
            contextualTranslation: dual.contextMeaning,
            dictionaryTranslation: dual.dictionarySummary,
            phonetic: nil,
            partOfSpeech: nil,
            dictionaryPackBadge: details.domainBadge,
            wordItems: [
                HoverWordGlossItem(
                    id: "\(wordSel.normalizedRange.location)_\(hoveredToken)",
                    word: hoveredToken,
                    pageRect: rect,
                    shortGloss: dual.shortWordGloss,
                    phonetic: nil,
                    partOfSpeech: nil
                )
            ],
            structuredDetails: details
        )
    }

    // MARK: - Windowed Phrase & Discontinuous Template Detection

    private struct DetectedPhraseHit {
        let summary: MatchedPhraseSummary
        let selection: PrototypeTextSelection?
    }

    private struct TokenRange {
        let token: String
        let nsRange: NSRange
    }

    private static let wordTokenRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: "[A-Za-z][A-Za-z\\-']*|[\\p{Han}]+"
    )

    private static func tokenizeWordRanges(in text: String, within subRange: NSRange? = nil) -> [TokenRange] {
        guard let regex = wordTokenRegex else { return [] }
        let nsText = text as NSString
        let targetRange = subRange ?? NSRange(location: 0, length: nsText.length)
        var result: [TokenRange] = []
        let matches = regex.matches(in: text, range: targetRange)
        result.reserveCapacity(matches.count)
        for match in matches {
            let word = nsText.substring(with: match.range)
            result.append(TokenRange(token: word, nsRange: match.range))
        }
        return result
    }

    @MainActor
    private static func detectPhraseAtWordSelection(
        _ wordSelection: PrototypeTextSelection,
        in layer: PageTextLayer,
        savedEntries: [SavedDictionaryEntry],
        selectionEngine: RangeSelectionEngine,
        documentFingerprint: String,
        dictionaryPack: DictionaryPackKind,
        topicDomainWeights: [String: Double],
        dictionaryService: DictionaryDatabaseService
    ) -> DetectedPhraseHit? {
        let nsText = layer.normalizedText as NSString
        let totalLen = nsText.length
        let winLoc = max(0, wordSelection.normalizedRange.location - 220)
        let winEnd = min(totalLen, wordSelection.normalizedRange.upperBound + 220)
        let sliceRange = NSRange(location: winLoc, length: max(0, winEnd - winLoc))

        let wordRanges = tokenizeWordRanges(in: layer.normalizedText, within: sliceRange)
        let targetNS = NSRange(location: wordSelection.normalizedRange.location, length: wordSelection.normalizedRange.length)
        guard let idx = wordRanges.firstIndex(where: { NSIntersectionRange($0.nsRange, targetNS).length > 0 }) else {
            return nil
        }

        // 1. 优先命中内存 < 12MB 前缀/通配符自动机（同时支持连续搭配与 `take * into account`；词形还原直接由 `probePhrase` 内部高速 `lemma_map` 补全，零 NLTagger 开销）
        let lowerTokens = wordRanges.map { $0.token.lowercased() }
        let lemmas: [String?] = []

        var canBridgeToNext = [Bool](repeating: false, count: wordRanges.count)
        for k in 0..<max(0, wordRanges.count - 1) {
            let gapStart = NSMaxRange(wordRanges[k].nsRange)
            let gapEnd = wordRanges[k + 1].nsRange.location
            guard gapEnd >= gapStart else { continue }
            let rawGap = nsText.substring(with: NSRange(location: gapStart, length: gapEnd - gapStart))
            canBridgeToNext[k] = !rawGap.contains("\n\n")
                && !rawGap.contains(".")
                && !rawGap.contains(";")
                && !rawGap.contains(":")
                && !rawGap.contains("?")
                && !rawGap.contains("!")
                && !rawGap.contains("•")
                && !rawGap.contains("|")
                && !rawGap.contains("▪")
        }

        // 2. 先校验个人词典与内置精选短语（连续 4..2 词窗口）
        var customPhraseSet = Set<String>()
        for entry in savedEntries {
            let lower = entry.wordOrPhrase.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if lower.contains(" ") { customPhraseSet.insert(lower) }
        }
        if !customPhraseSet.isEmpty {
            for windowLen in stride(from: 4, through: 2, by: -1) {
                let minStart = max(0, idx - windowLen + 1)
                let maxStart = min(wordRanges.count - windowLen, idx)
                guard minStart <= maxStart else { continue }
                for startIdx in minStart...maxStart {
                    let endIdx = startIdx + windowLen - 1
                    guard (startIdx..<endIdx).allSatisfy({ canBridgeToNext[$0] }) else { continue }
                    let candidate = lowerTokens[startIdx...endIdx].joined(separator: " ")
                    if customPhraseSet.contains(candidate),
                       let combinedSel = selectionForTokenSpan(
                        start: wordRanges[startIdx],
                        end: wordRanges[endIdx],
                        in: layer,
                        selectionEngine: selectionEngine,
                        documentFingerprint: documentFingerprint
                       ) {
                        let savedMean = savedEntries.first(where: {
                            $0.wordOrPhrase.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == candidate
                        })?.translation ?? candidate
                        let summary = MatchedPhraseSummary(
                            pattern: candidate,
                            surfaceText: combinedSel.selectedNormalizedText,
                            meaning: TranslationSanitizer.pureTranslation(savedMean, maxSegments: 2),
                            domainTag: "自",
                            isDiscontinuous: false
                        )
                        return DetectedPhraseHit(summary: summary, selection: combinedSel)
                    }
                }
            }
        }

        if let automatonHit = dictionaryService.probePhrase(
            in: lowerTokens,
            lemmas: lemmas,
            canBridgeToNext: canBridgeToNext,
            hoverTokenIndex: idx,
            pack: dictionaryPack,
            topicDomainWeights: topicDomainWeights
        ) {
            let startTok = wordRanges[automatonHit.probe.startTokenIndex]
            let endTok = wordRanges[automatonHit.probe.endTokenIndex]
            if automatonHit.summary.isDiscontinuous {
                let spanLoc = startTok.nsRange.location
                let spanLen = NSMaxRange(endTok.nsRange) - spanLoc
                let surface = spanLen > 0 ? nsText.substring(with: NSRange(location: spanLoc, length: spanLen)) : automatonHit.summary.surfaceText
                let refinedSummary = MatchedPhraseSummary(
                    pattern: automatonHit.summary.pattern,
                    surfaceText: surface,
                    meaning: automatonHit.summary.meaning,
                    domainTag: automatonHit.summary.domainTag,
                    isDiscontinuous: true
                )
                return DetectedPhraseHit(summary: refinedSummary, selection: nil)
            } else if let combinedSel = selectionForTokenSpan(
                start: startTok,
                end: endTok,
                in: layer,
                selectionEngine: selectionEngine,
                documentFingerprint: documentFingerprint
            ) {
                let refinedSummary = MatchedPhraseSummary(
                    pattern: automatonHit.summary.pattern,
                    surfaceText: combinedSel.selectedNormalizedText,
                    meaning: automatonHit.summary.meaning,
                    domainTag: automatonHit.summary.domainTag,
                    isDiscontinuous: false
                )
                return DetectedPhraseHit(summary: refinedSummary, selection: combinedSel)
            }
        }

        // 3. 兜底已知固定搭配（确保即使无 DB 环境亦稳定命中）
        for windowLen in stride(from: 4, through: 2, by: -1) {
            let minStart = max(0, idx - windowLen + 1)
            let maxStart = min(wordRanges.count - windowLen, idx)
            guard minStart <= maxStart else { continue }
            for startIdx in minStart...maxStart {
                let endIdx = startIdx + windowLen - 1
                guard (startIdx..<endIdx).allSatisfy({ canBridgeToNext[$0] }) else { continue }
                let candidate = lowerTokens[startIdx...endIdx].joined(separator: " ")
                if let profile = knownCollocations[candidate],
                   let combinedSel = selectionForTokenSpan(
                    start: wordRanges[startIdx],
                    end: wordRanges[endIdx],
                    in: layer,
                    selectionEngine: selectionEngine,
                    documentFingerprint: documentFingerprint
                   ) {
                    let summary = MatchedPhraseSummary(
                        pattern: candidate,
                        surfaceText: combinedSel.selectedNormalizedText,
                        meaning: TranslationSanitizer.pureTranslation(profile.contextMeaning, maxSegments: 2),
                        domainTag: nil,
                        isDiscontinuous: false
                    )
                    return DetectedPhraseHit(summary: summary, selection: combinedSel)
                }
            }
        }

        return nil
    }

    @MainActor
    private static func selectionForTokenSpan(
        start: TokenRange,
        end: TokenRange,
        in layer: PageTextLayer,
        selectionEngine: RangeSelectionEngine,
        documentFingerprint: String
    ) -> PrototypeTextSelection? {
        let gapLocation = start.nsRange.location
        let fullLen = NSMaxRange(end.nsRange) - gapLocation
        guard fullLen > 0 else { return nil }
        return selectionEngine.selectNormalizedRange(
            UTF16Range(location: gapLocation, length: fullLen),
            granularity: .customRange,
            in: layer,
            documentFingerprint: documentFingerprint
        )
    }

    private static func buildWordItems(
        for selection: PrototypeTextSelection,
        in layer: PageTextLayer,
        savedEntries: [SavedDictionaryEntry],
        dictionaryPack: DictionaryPackKind,
        sentenceTranslation: String?,
        topicDomainWeights: [String: Double],
        dictionaryService: DictionaryDatabaseService
    ) -> [HoverWordGlossItem] {
        let targetRange = NSRange(location: selection.normalizedRange.location, length: selection.normalizedRange.length)
        let tokens = tokenizeWordRanges(in: layer.normalizedText, within: targetRange).filter {
            NSIntersectionRange($0.nsRange, targetRange).length > 0
        }
        return tokens.compactMap { tok in
            let utf16 = UTF16Range(location: tok.nsRange.location, length: tok.nsRange.length)
            let rects = rectsForNormalizedRange(utf16, in: layer)
            let union = rects.reduce(CGRect.null) { $0.union($1) }
            guard !union.isNull else { return nil }
            let pos = SentenceMorphAnalyzer.preferredPOS(for: tok.token, inSentence: selection.contextSentence)
            let gloss = dualMeanings(
                for: tok.token,
                contextSentence: selection.contextSentence,
                savedEntries: savedEntries,
                dictionaryPack: dictionaryPack,
                sentenceTranslation: sentenceTranslation,
                preferredPOS: pos,
                topicDomainWeights: topicDomainWeights,
                dictionaryService: dictionaryService
            )
            return HoverWordGlossItem(
                id: "\(tok.nsRange.location)_\(tok.token)",
                word: tok.token,
                pageRect: union,
                shortGloss: gloss.shortWordGloss,
                phonetic: nil,
                partOfSpeech: nil
            )
        }
    }

    private static func rectsForNormalizedRange(_ range: UTF16Range, in layer: PageTextLayer) -> [CGRect] {
        let (readingRanges, _) = layer.resolveSource(forNormalizedRange: range)
        var rects: [CGRect] = []
        for run in layer.originalRuns {
            for rRange in readingRanges where rRange.intersects(run.readingRange) {
                let overlapStart = max(rRange.location, run.readingRange.location)
                let overlapEnd = min(rRange.upperBound, run.readingRange.upperBound)
                let totalLen = max(1, run.readingRange.length)
                let startRatio = CGFloat(overlapStart - run.readingRange.location) / CGFloat(totalLen)
                let endRatio = CGFloat(overlapEnd - run.readingRange.location) / CGFloat(totalLen)
                let box = run.bounds.cgRect
                let subRect = CGRect(
                    x: box.minX + box.width * startRatio,
                    y: box.minY,
                    width: max(4.0, box.width * (endRatio - startRatio)),
                    height: box.height
                )
                rects.append(subRect)
            }
        }
        return rects
    }

    // MARK: - Dual Meanings & Structured Details

    /// 严格区分语境首义与统一融合词典义项，注入 `NLTagger` 词性（POS）与文档主题权重，杜绝任何品牌名与语法废话。
    public static func dualMeanings(
        for rawWordOrPhrase: String,
        contextSentence: String,
        savedEntries: [SavedDictionaryEntry] = [],
        dictionaryPack: DictionaryPackKind = .general,
        sentenceTranslation: String? = nil,
        directWordTranslation: String? = nil,
        preferredPOS: NLTag? = nil,
        topicDomainWeights: [String: Double]? = nil,
        matchedPhrase: MatchedPhraseSummary? = nil,
        preloadedMatch: DictionaryEntryMatch? = nil,
        dictionaryService: DictionaryDatabaseService = .shared
    ) -> GlossProfile {
        let clean = rawWordOrPhrase.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = clean.lowercased()

        // 1. 用户主动收藏或手动订正的个人词典最高优先级
        if let saved = savedEntries.first(where: { $0.wordOrPhrase.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == key }) {
            let pureSaved = TranslationSanitizer.pureTranslation(saved.translation, maxSegments: 3)
            let noteClean = saved.note.map { TranslationSanitizer.pureTranslation($0, maxSegments: 2) } ?? ""
            let dict = noteClean.isEmpty ? pureSaved : "\(pureSaved)；\(noteClean)"
            return GlossProfile(
                contextMeaning: pureSaved.isEmpty ? clean : pureSaved,
                dictionarySummary: dict.isEmpty ? clean : dict,
                shortWordGloss: TranslationSanitizer.firstPrimarySense(from: pureSaved),
                pos: "",
                phonetic: ""
            )
        }

        let resolvedPOS = preferredPOS ?? SentenceMorphAnalyzer.preferredPOS(for: clean, inSentence: contextSentence)
        let resolvedWeights = topicDomainWeights ?? DocumentTopicProfiler.domainWeights(
            forSentence: contextSentence,
            pack: dictionaryPack
        )

        // 2. 离线 50 万+ 统一词库检索（支持 POS + 主题权重重排）
        if let dbMatch = preloadedMatch ?? dictionaryService.lookup(
            wordOrPhrase: clean,
            pack: dictionaryPack,
            preferredPOS: resolvedPOS,
            topicDomainWeights: resolvedWeights,
            matchedPhrase: matchedPhrase
        ) {
            let cleanDict = TranslationSanitizer.pureTranslation(dbMatch.packPrimaryMeaning, maxSegments: 5)
            let ctxAligned = ContextualWordAligner.alignWord(
                rawWord: clean,
                inSentence: contextSentence,
                sentenceTranslation: sentenceTranslation,
                dictionaryMatch: dbMatch,
                pack: dictionaryPack
            )
            let finalCtx = !ctxAligned.isEmpty ? ctxAligned : TranslationSanitizer.firstPrimarySense(from: cleanDict)
            return GlossProfile(
                contextMeaning: finalCtx,
                dictionarySummary: cleanDict.isEmpty ? finalCtx : cleanDict,
                shortWordGloss: TranslationSanitizer.firstPrimarySense(from: finalCtx),
                pos: "",
                phonetic: ""
            )
        }

        // 3. 高频固定搭配短语表 / 自动机命中
        if let matchedPhrase, !matchedPhrase.meaning.isEmpty {
            let cleanM = TranslationSanitizer.pureTranslation(matchedPhrase.meaning, maxSegments: 3)
            if !cleanM.isEmpty {
                return GlossProfile(
                    contextMeaning: cleanM,
                    dictionarySummary: cleanM,
                    shortWordGloss: TranslationSanitizer.firstPrimarySense(from: cleanM),
                    pos: "",
                    phonetic: ""
                )
            }
        }
        if let collocation = knownCollocations[key] {
            let ctxClean = TranslationSanitizer.pureTranslation(collocation.contextMeaning, maxSegments: 2)
            let dictClean = TranslationSanitizer.pureTranslation(collocation.dictionarySummary, maxSegments: 4)
            return GlossProfile(
                contextMeaning: ctxClean,
                dictionarySummary: dictClean,
                shortWordGloss: TranslationSanitizer.pureTranslation(collocation.shortWordGloss, maxSegments: 1),
                pos: "",
                phonetic: ""
            )
        }

        // 4. 静态高教/理工精选词库补全 + 整句上下文对齐
        if let catalogHit = BuiltInDictionaryCatalog.lookup(word: key, contextSentence: contextSentence) {
            let ctxClean = TranslationSanitizer.pureTranslation(catalogHit.contextMeaning, maxSegments: 2)
            let dictClean = TranslationSanitizer.pureTranslation(catalogHit.dictionarySummary, maxSegments: 4)
            return GlossProfile(
                contextMeaning: ctxClean,
                dictionarySummary: dictClean,
                shortWordGloss: TranslationSanitizer.firstPrimarySense(from: ctxClean),
                pos: "",
                phonetic: ""
            )
        }

        // 5. 若系统本地神经翻译给出了直译，直接采纳纯译文
        if let direct = directWordTranslation.map({ TranslationSanitizer.pureTranslation($0, maxSegments: 3) }),
           !direct.isEmpty {
            return GlossProfile(
                contextMeaning: direct,
                dictionarySummary: direct,
                shortWordGloss: TranslationSanitizer.firstPrimarySense(from: direct),
                pos: "",
                phonetic: ""
            )
        }

        // 6. 连字符复合词自动拆分组合译文
        if key.contains("-") {
            let parts = key.split(separator: "-").map(String.init)
            let translatedParts = parts.compactMap { part -> String? in
                guard let hit = dictionaryService.lookup(wordOrPhrase: part, pack: dictionaryPack) else {
                    return nil
                }
                return TranslationSanitizer.firstPrimarySense(from: hit.packPrimaryMeaning)
            }
            if !translatedParts.isEmpty {
                let joined = translatedParts.joined()
                return GlossProfile(
                    contextMeaning: joined,
                    dictionarySummary: translatedParts.joined(separator: "；"),
                    shortWordGloss: String(joined.prefix(6)),
                    pos: "",
                    phonetic: ""
                )
            }
        }

        // 7. 若意外遇到未拆开的粘连英文串，尝试二次 DP 拆分并汇总真实词义
        let dummyFrag = RawTextFragment(pageIndex: 0, text: clean, bounds: PDFPageRect(x: 0, y: 0, width: 100, height: 12))
        let resplit = DocumentTextExtractor.postProcessExtractedFragments([dummyFrag], dictionaryService: dictionaryService)
        if resplit.count >= 2 {
            let glosses = resplit.compactMap { part -> String? in
                let w = part.text.trimmingCharacters(in: .punctuationCharacters)
                guard !w.isEmpty else { return nil }
                guard let hit = dictionaryService.lookup(wordOrPhrase: w, pack: dictionaryPack)
                    ?? dictionaryService.lookup(wordOrPhrase: w, pack: .general) else {
                    return nil
                }
                let g = TranslationSanitizer.firstPrimarySense(from: hit.packPrimaryMeaning)
                return g.isEmpty ? nil : g
            }
            if !glosses.isEmpty {
                let joined = glosses.prefix(8).joined(separator: " ")
                let summary = glosses.prefix(8).joined(separator: "；")
                return GlossProfile(
                    contextMeaning: joined,
                    dictionarySummary: summary,
                    shortWordGloss: glosses.first ?? clean,
                    pos: "",
                    phonetic: ""
                )
            }
        }

        // 8. 未知词安全保留原词，禁止假音译
        return GlossProfile(
            contextMeaning: clean,
            dictionarySummary: clean,
            shortWordGloss: String(clean.prefix(12)),
            pos: "",
            phonetic: ""
        )
    }

    public static func buildStructuredDetails(
        headword: String,
        dual: GlossProfile,
        contextSentence: String,
        sentenceTranslation: String?,
        dictionaryPack: DictionaryPackKind,
        dictionaryService: DictionaryDatabaseService,
        preferredPOS: NLTag? = nil,
        topicDomainWeights: [String: Double]? = nil,
        matchedPhrase: MatchedPhraseSummary? = nil,
        preloadedMatch: DictionaryEntryMatch? = nil
    ) -> StructuredDictionaryDetails {
        let cleanHead = headword.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedPOS = preferredPOS ?? SentenceMorphAnalyzer.preferredPOS(for: cleanHead, inSentence: contextSentence)
        let resolvedWeights = topicDomainWeights ?? DocumentTopicProfiler.domainWeights(
            forSentence: contextSentence,
            pack: dictionaryPack
        )

        let dbMatch = preloadedMatch ?? dictionaryService.lookup(
            wordOrPhrase: cleanHead,
            pack: dictionaryPack,
            preferredPOS: resolvedPOS,
            topicDomainWeights: resolvedWeights,
            matchedPhrase: matchedPhrase
        ) ?? dictionaryService.lookup(
            wordOrPhrase: cleanHead,
            pack: .general,
            preferredPOS: resolvedPOS,
            topicDomainWeights: resolvedWeights,
            matchedPhrase: matchedPhrase
        )
        let dbDetails = dbMatch?.structuredDetails

        let primary = dual.contextMeaning.isEmpty
            ? (dbDetails?.primarySense ?? cleanHead)
            : dual.contextMeaning

        var integrated: [UnifiedSenseItem] = []
        var seenSenses = Set<String>()

        func appendSense(_ text: String, domainTag: String?, posCode: String? = nil) {
            let clean = TranslationSanitizer.pureTranslation(text, maxSegments: 1)
            guard !clean.isEmpty, seenSenses.insert(clean).inserted else { return }
            integrated.append(UnifiedSenseItem(
                text: clean,
                domainTag: TranslationSanitizer.sanitizeSingleDomainTag(domainTag),
                posCode: posCode
            ))
        }

        let matchedPrimaryDomain = dbDetails?.integratedSenses.first(where: { $0.text == primary })?.domainTag
        let topDomain = matchedPrimaryDomain ?? dbDetails?.domainBadge ?? dictionaryPack.singleCharDomainTag
        appendSense(primary, domainTag: topDomain)

        for item in dbDetails?.integratedSenses ?? [] {
            appendSense(item.text, domainTag: item.domainTag, posCode: item.posCode)
        }
        for s in TranslationSanitizer.senseList(from: dual.dictionarySummary) {
            appendSense(s, domainTag: nil)
        }
        for s in dbMatch?.candidateSenses ?? [] {
            appendSense(s, domainTag: nil)
        }

        // 若当前为连续短语且匹配到了成分锚点词，确保同时聚合其融合义项
        let secondary = Array(integrated.dropFirst().map(\.text).prefix(5))

        var collocations: [String] = []
        var seenCol = Set<String>()
        for item in dbDetails?.collocations ?? [] {
            let low = item.lowercased()
            if seenCol.insert(low).inserted {
                collocations.append(item)
            }
        }
        let lowerHead = cleanHead.lowercased()
        let lemmaLower = dbMatch?.resolvedLemma?.lowercased()
        if collocations.count < 3 {
            for (phrase, profile) in knownCollocations where phrase != lowerHead {
                let words = phrase.split(separator: " ").map(String.init)
                if words.contains(lowerHead) || (lemmaLower.map { words.contains($0) } ?? false) {
                    let gloss = TranslationSanitizer.firstPrimarySense(from: profile.contextMeaning)
                    let formatted = gloss.isEmpty ? phrase : "\(phrase) · \(gloss)"
                    if seenCol.insert(formatted.lowercased()).inserted {
                        collocations.append(formatted)
                        if collocations.count >= 3 { break }
                    }
                }
            }
        }

        var examplePairs: [DictionaryExamplePair] = []
        let cleanContext = contextSentence.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanContext.isEmpty && cleanContext.caseInsensitiveCompare(cleanHead) != .orderedSame {
            if let st = sentenceTranslation?.trimmingCharacters(in: .whitespacesAndNewlines), !st.isEmpty {
                examplePairs.append(DictionaryExamplePair(source: cleanContext, translation: st))
            }
        }
        if examplePairs.count < 2, let dbExamples = dbDetails?.examplePairs {
            for pair in dbExamples where !TranslationSanitizer.containsBannedDictionaryBrand(pair.translation) {
                if !examplePairs.contains(where: { $0.source == pair.source }) {
                    examplePairs.append(pair)
                    if examplePairs.count >= 2 { break }
                }
            }
        }

        let resolvedBadge = TranslationSanitizer.sanitizeSingleDomainTag(
            dbDetails?.domainBadge ?? dictionaryPack.singleCharDomainTag
        )

        return StructuredDictionaryDetails(
            headword: cleanHead,
            lemma: dbDetails?.lemma ?? dbMatch?.resolvedLemma,
            inflectionRelation: nil,
            phonetic: nil,
            domainBadge: resolvedBadge,
            frequencyOrLevel: dbDetails?.frequencyOrLevel,
            primarySense: primary,
            secondarySenses: secondary,
            collocations: Array(collocations.prefix(3)),
            examplePairs: examplePairs,
            ipa: dbDetails?.ipa,
            integratedSenses: Array(integrated.prefix(8)),
            matchedPhrase: matchedPhrase ?? dbDetails?.matchedPhrase
        )
    }

    /// 将 L2 深度语境层单次联合输出（「是否有效词组 + 词组当前语境义 + 目标词独立语境义」）无感融合进当前词卡。
    public static func applyingL2Disambiguation(
        _ disambiguation: JointContextualDisambiguation,
        to baseline: HoverLookupResult
    ) -> HoverLookupResult {
        let baseDetails = baseline.structuredDetails
        let cleanWordMeaning = TranslationSanitizer.pureTranslation(disambiguation.wordContextualMeaning, maxSegments: 2)
        let cleanPhraseMeaning = disambiguation.phraseContextualMeaning.map {
            TranslationSanitizer.pureTranslation($0, maxSegments: 2)
        }
        let hasPhraseMeaning = disambiguation.isValidPhrase && (cleanPhraseMeaning?.isEmpty == false)

        // 更新短语横幅：L2 确认有效词组则精修/补全；高置信度否认则剔除 L1 伪匹配横幅
        let updatedMatchedPhrase: MatchedPhraseSummary?
        if hasPhraseMeaning, let phraseMeaning = cleanPhraseMeaning {
            let existing = baseDetails?.matchedPhrase
            let resolvedText = disambiguation.phraseText?.trimmingCharacters(in: .whitespacesAndNewlines)
            let surface = (resolvedText?.isEmpty == false)
                ? (resolvedText ?? baseline.spokenText)
                : (existing?.surfaceText ?? baseline.spokenText)
            let pattern = existing?.pattern ?? surface
            updatedMatchedPhrase = MatchedPhraseSummary(
                pattern: pattern,
                surfaceText: surface,
                meaning: phraseMeaning,
                domainTag: disambiguation.recommendedSenseTag ?? existing?.domainTag,
                isDiscontinuous: existing?.isDiscontinuous ?? pattern.contains("*")
            )
        } else if !disambiguation.isValidPhrase && disambiguation.confidence >= 0.78 {
            updatedMatchedPhrase = nil
        } else {
            updatedMatchedPhrase = baseDetails?.matchedPhrase
        }

        // 顶行核心语境义：连续词组大窗优先展示词组语境义；单词/非连续搭配卡展示目标词独立语境义（词组义同步展示于上方横幅）
        let topContextual: String
        if baseline.kind == .phrase, hasPhraseMeaning, let pm = cleanPhraseMeaning {
            topContextual = pm
        } else if !cleanWordMeaning.isEmpty {
            topContextual = cleanWordMeaning
        } else if let pm = cleanPhraseMeaning, !pm.isEmpty {
            topContextual = pm
        } else {
            topContextual = baseline.contextualTranslation
        }

        // 连续词组模式下，如果逐词小窗包含被精准消歧的目标词，同步更新其小窗释义
        let updatedWordItems: [HoverWordGlossItem]
        if baseline.kind == .phrase, !cleanWordMeaning.isEmpty, !baseline.wordItems.isEmpty {
            let baseLower = (baseDetails?.headword ?? baseline.spokenText).lowercased()
            updatedWordItems = baseline.wordItems.map { item in
                if item.word.lowercased() == baseLower {
                    return HoverWordGlossItem(
                        id: item.id,
                        word: item.word,
                        pageRect: item.pageRect,
                        shortGloss: TranslationSanitizer.pureTranslation(cleanWordMeaning, maxSegments: 1),
                        phonetic: nil,
                        partOfSpeech: nil
                    )
                }
                return item
            }
        } else {
            updatedWordItems = baseline.wordItems
        }

        // 将 L2 精准语境义置顶至融合义项并自动去重，同时保留全部 L1 融合义项
        var mergedSenses: [UnifiedSenseItem] = []
        var seen = Set<String>()
        let topDomain = disambiguation.recommendedSenseTag ?? baseDetails?.domainBadge ?? baseline.dictionaryPackBadge
        if !topContextual.isEmpty, seen.insert(topContextual).inserted {
            mergedSenses.append(UnifiedSenseItem(
                text: topContextual,
                domainTag: TranslationSanitizer.sanitizeSingleDomainTag(topDomain)
            ))
        }
        for sense in baseDetails?.effectiveIntegratedSenses ?? [] {
            if !sense.text.isEmpty, seen.insert(sense.text).inserted {
                mergedSenses.append(sense)
            }
        }

        let updatedDetails = StructuredDictionaryDetails(
            headword: baseDetails?.headword ?? baseline.spokenText,
            lemma: baseDetails?.lemma,
            inflectionRelation: nil,
            phonetic: nil,
            domainBadge: TranslationSanitizer.sanitizeSingleDomainTag(topDomain),
            frequencyOrLevel: baseDetails?.frequencyOrLevel,
            primarySense: topContextual,
            secondarySenses: Array(mergedSenses.dropFirst().map(\.text).prefix(5)),
            collocations: baseDetails?.collocations ?? [],
            examplePairs: baseDetails?.examplePairs ?? [],
            ipa: baseDetails?.ipa,
            integratedSenses: Array(mergedSenses.prefix(8)),
            matchedPhrase: updatedMatchedPhrase,
            l2Disambiguation: disambiguation
        )

        return HoverLookupResult(
            id: baseline.id,
            kind: baseline.kind,
            pageIndex: baseline.pageIndex,
            spokenText: baseline.spokenText,
            sourceLanguage: baseline.sourceLanguage,
            primaryPageRect: baseline.primaryPageRect,
            contextSentence: baseline.contextSentence,
            contextualTranslation: topContextual,
            dictionaryTranslation: baseline.dictionaryTranslation,
            phonetic: nil,
            partOfSpeech: nil,
            dictionaryPackBadge: updatedDetails.domainBadge,
            wordItems: updatedWordItems,
            structuredDetails: updatedDetails
        )
    }
}
