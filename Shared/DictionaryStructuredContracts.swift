import Foundation

/// 双语对照例句对（纯值类型，严禁编造无来源例句）。
public struct DictionaryExamplePair: Codable, Equatable, Hashable, Sendable {
    public let source: String
    public let translation: String

    public init(source: String, translation: String) {
        self.source = source
        self.translation = translation
    }
}

/// 去词典化统一词卡中的单个规范化义项（仅保留极简单字领域微标，严禁词典品牌或冗余词性标签）。
public struct UnifiedSenseItem: Codable, Equatable, Hashable, Sendable {
    public let text: String
    public let domainTag: String?
    public let posCode: String?

    public init(text: String, domainTag: String? = nil, posCode: String? = nil) {
        self.text = text
        self.domainTag = domainTag
        self.posCode = posCode
    }
}

/// 命中短语或非连续动词搭配模板（如 `take * into account`）的伴随释义摘要，供统一词卡同步呈现。
public struct MatchedPhraseSummary: Codable, Equatable, Hashable, Sendable {
    public let pattern: String
    public let surfaceText: String
    public let meaning: String
    public let domainTag: String?
    public let isDiscontinuous: Bool

    public init(
        pattern: String,
        surfaceText: String,
        meaning: String,
        domainTag: String? = nil,
        isDiscontinuous: Bool = false
    ) {
        self.pattern = pattern
        self.surfaceText = surfaceText
        self.meaning = meaning
        self.domainTag = domainTag
        self.isDiscontinuous = isDiscontinuous
    }
}

/// L2 深度语境层联合消歧提供方标识。
public enum L2DisambiguationProviderKind: String, Codable, Hashable, Sendable {
    case cache = "cache"
    case appleFoundationModels = "appleFoundationModels"
    case openAICompatible = "openAICompatible"
    case offlineFallback = "offlineFallback"
}

/// L2 深度语境层单次结构化联合输出（「是否为有效词组 + 词组当前语境义 + 目标词独立语境义」）。
public struct JointContextualDisambiguation: Codable, Equatable, Hashable, Sendable {
    public let isValidPhrase: Bool
    public let phraseText: String?
    public let phraseContextualMeaning: String?
    public let wordContextualMeaning: String
    public let recommendedSenseTag: String?
    public let confidence: Double
    public let provider: L2DisambiguationProviderKind
    public let fromCache: Bool

    public init(
        isValidPhrase: Bool,
        phraseText: String? = nil,
        phraseContextualMeaning: String? = nil,
        wordContextualMeaning: String,
        recommendedSenseTag: String? = nil,
        confidence: Double = 0.85,
        provider: L2DisambiguationProviderKind,
        fromCache: Bool = false
    ) {
        self.isValidPhrase = isValidPhrase
        self.phraseText = phraseText
        self.phraseContextualMeaning = phraseContextualMeaning
        self.wordContextualMeaning = wordContextualMeaning
        self.recommendedSenseTag = recommendedSenseTag
        self.confidence = confidence
        self.provider = provider
        self.fromCache = fromCache
    }

    public func markedAsCached() -> JointContextualDisambiguation {
        JointContextualDisambiguation(
            isValidPhrase: isValidPhrase,
            phraseText: phraseText,
            phraseContextualMeaning: phraseContextualMeaning,
            wordContextualMeaning: wordContextualMeaning,
            recommendedSenseTag: recommendedSenseTag,
            confidence: confidence,
            provider: provider,
            fromCache: true
        )
    }
}

/// 词典结构化详情契约（供去词典化统一词卡与悬停弹窗克制呈现多维词汇信息）。
public struct StructuredDictionaryDetails: Codable, Equatable, Hashable, Sendable {
    public let headword: String
    public let lemma: String?
    public let inflectionRelation: String?
    public let phonetic: String?
    public let domainBadge: String?
    public let frequencyOrLevel: String?
    public let primarySense: String
    public let secondarySenses: [String]
    public let collocations: [String]
    public let examplePairs: [DictionaryExamplePair]
    public let ipa: String?
    public let integratedSenses: [UnifiedSenseItem]
    public let matchedPhrase: MatchedPhraseSummary?
    public let l2Disambiguation: JointContextualDisambiguation?

    public init(
        headword: String,
        lemma: String? = nil,
        inflectionRelation: String? = nil,
        phonetic: String? = nil,
        domainBadge: String? = nil,
        frequencyOrLevel: String? = nil,
        primarySense: String,
        secondarySenses: [String] = [],
        collocations: [String] = [],
        examplePairs: [DictionaryExamplePair] = [],
        ipa: String? = nil,
        integratedSenses: [UnifiedSenseItem] = [],
        matchedPhrase: MatchedPhraseSummary? = nil,
        l2Disambiguation: JointContextualDisambiguation? = nil
    ) {
        self.headword = headword
        self.lemma = lemma
        self.inflectionRelation = inflectionRelation
        self.phonetic = phonetic
        self.domainBadge = domainBadge
        self.frequencyOrLevel = frequencyOrLevel
        self.primarySense = primarySense
        self.secondarySenses = secondarySenses
        self.collocations = collocations
        self.examplePairs = examplePairs
        self.ipa = ipa
        self.integratedSenses = integratedSenses
        self.matchedPhrase = matchedPhrase
        self.l2Disambiguation = l2Disambiguation
    }

    /// 返回统一融合义项列表（优先使用显式 `integratedSenses`，缺失时自动从主/次义项去重补齐）。
    public var effectiveIntegratedSenses: [UnifiedSenseItem] {
        if !integratedSenses.isEmpty {
            return integratedSenses
        }
        var result: [UnifiedSenseItem] = []
        var seen = Set<String>()
        if !primarySense.isEmpty, seen.insert(primarySense).inserted {
            result.append(UnifiedSenseItem(text: primarySense, domainTag: domainBadge))
        }
        for sense in secondarySenses where !sense.isEmpty && seen.insert(sense).inserted {
            result.append(UnifiedSenseItem(text: sense))
        }
        return result
    }
}
