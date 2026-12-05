import Foundation

public enum SelectionGranularity: String, Codable, CaseIterable, Sendable {
    case character
    case word
    case phrase
    case sentence
    case paragraph
    case customRange
}

/// 第一阶段最小选区与文本高亮锚点契约（不包含 V0.2 复杂知识/记忆字段）。
public struct PrototypeTextSelection: Hashable, Sendable {
    public let selectionRevision: Int
    public let documentFingerprint: String
    public let pageIndex: Int
    public let granularity: SelectionGranularity
    public let selectedNormalizedText: String
    public let selectedReadingText: String
    public let normalizedRange: UTF16Range
    public let readingRanges: [UTF16Range]
    public let pageBounds: [PDFPageRect]
    public let contextSentence: String
    public let surroundingParagraph: String
    public let sourceKind: TextExtractionSource

    public init(
        selectionRevision: Int,
        documentFingerprint: String,
        pageIndex: Int,
        granularity: SelectionGranularity,
        selectedNormalizedText: String,
        selectedReadingText: String,
        normalizedRange: UTF16Range,
        readingRanges: [UTF16Range],
        pageBounds: [PDFPageRect],
        contextSentence: String,
        surroundingParagraph: String,
        sourceKind: TextExtractionSource
    ) {
        self.selectionRevision = selectionRevision
        self.documentFingerprint = documentFingerprint
        self.pageIndex = pageIndex
        self.granularity = granularity
        self.selectedNormalizedText = selectedNormalizedText
        self.selectedReadingText = selectedReadingText
        self.normalizedRange = normalizedRange
        self.readingRanges = readingRanges
        self.pageBounds = pageBounds
        self.contextSentence = contextSentence
        self.surroundingParagraph = surroundingParagraph
        self.sourceKind = sourceKind
    }
}

/// 基于内容锚点的文本高亮记录（属 Reading/批注数据，区别于 Writing 自由荧光笔迹）。
public struct TextHighlightAnnotation: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    public let documentFingerprint: String
    public let pageIndex: Int
    public let normalizedRange: UTF16Range
    public let snapshotText: String
    public let pageBounds: [PDFPageRect]
    public let hexColor: String
    public let createdAt: Date

    public init(
        id: UUID = UUID(),
        documentFingerprint: String,
        pageIndex: Int,
        normalizedRange: UTF16Range,
        snapshotText: String,
        pageBounds: [PDFPageRect],
        hexColor: String = "#FDE047",
        createdAt: Date = Date()
    ) {
        self.id = id
        self.documentFingerprint = documentFingerprint
        self.pageIndex = pageIndex
        self.normalizedRange = normalizedRange
        self.snapshotText = snapshotText
        self.pageBounds = pageBounds
        self.hexColor = hexColor
        self.createdAt = createdAt
    }
}
