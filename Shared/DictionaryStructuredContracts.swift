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

/// 词典结构化详情契约（供词卡与悬停弹窗克制呈现多维词汇信息）。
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
        examplePairs: [DictionaryExamplePair] = []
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
    }
}
