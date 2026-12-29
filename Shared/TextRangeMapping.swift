import CoreGraphics
import Foundation

/// 明确使用 UTF-16 偏移量（兼容 PDFKit / NSString / Apple 系统 API），并提供到 Swift Character 组合字符边界的安全转换。
public struct UTF16Range: Hashable, Codable, Sendable {
    public var location: Int
    public var length: Int

    public init(location: Int, length: Int) {
        self.location = max(0, location)
        self.length = max(0, length)
    }

    public init(_ nsRange: NSRange) {
        if nsRange.location == NSNotFound {
            self.location = 0
            self.length = 0
        } else {
            self.location = max(0, nsRange.location)
            self.length = max(0, nsRange.length)
        }
    }

    public var nsRange: NSRange {
        NSRange(location: location, length: length)
    }

    public var upperBound: Int {
        location + length
    }

    public func intersects(_ other: UTF16Range) -> Bool {
        max(location, other.location) < min(upperBound, other.upperBound)
    }

    public func substring(in text: String) -> String {
        guard let swiftRange = toSwiftRange(in: text) else {
            return ""
        }
        return String(text[swiftRange])
    }

    /// 将 UTF-16 范围对齐并转换为合法的 Swift 组合字符边界范围（第 6.5 节）。
    public func toSwiftRange(in text: String) -> Range<String.Index>? {
        let nsRange = self.nsRange
        let totalUTF16 = text.utf16.count
        guard nsRange.location >= 0,
              nsRange.location <= totalUTF16,
              nsRange.location + nsRange.length <= totalUTF16 else {
            return nil
        }

        if nsRange.location == totalUTF16 {
            return text.endIndex..<text.endIndex
        }

        let utf16 = text.utf16
        var startUTF16 = utf16.index(utf16.startIndex, offsetBy: nsRange.location)
        while startUTF16 > utf16.startIndex && startUTF16.samePosition(in: text) == nil {
            startUTF16 = utf16.index(before: startUTF16)
        }
        let startScalar = startUTF16.samePosition(in: text) ?? text.startIndex
        let alignedStart = startScalar < text.endIndex
            ? text.rangeOfComposedCharacterSequence(at: startScalar).lowerBound
            : text.endIndex

        if nsRange.length == 0 {
            return alignedStart..<alignedStart
        }

        var endUTF16 = utf16.index(utf16.startIndex, offsetBy: nsRange.location + nsRange.length)
        while endUTF16 < utf16.endIndex && endUTF16.samePosition(in: text) == nil {
            endUTF16 = utf16.index(after: endUTF16)
        }
        let endScalar = endUTF16.samePosition(in: text) ?? text.endIndex
        return text.rangeOfComposedCharacterSequences(for: alignedStart..<max(alignedStart, endScalar))
    }

    public static func fromSwiftRange(_ range: Range<String.Index>, in text: String) -> UTF16Range {
        UTF16Range(NSRange(range, in: text))
    }
}

/// 从 PDF 内容流或 OCR 观测继承的字体、公式与版面元数据（纯值类型，严格 `Sendable`）。
public struct TextFragmentStyleMetadata: Hashable, Codable, Sendable {
    public let fontName: String
    public let fontSize: CGFloat
    public let textRise: CGFloat
    public let isType3Font: Bool
    public let isMathFont: Bool
    public let hasMissingCMap: Bool
    public let isBold: Bool
    public let isItalic: Bool
    public let ocrObservationBounds: PDFPageRect?

    public init(
        fontName: String = "",
        fontSize: CGFloat = 0,
        textRise: CGFloat = 0,
        isType3Font: Bool = false,
        isMathFont: Bool = false,
        hasMissingCMap: Bool = false,
        isBold: Bool = false,
        isItalic: Bool = false,
        ocrObservationBounds: PDFPageRect? = nil
    ) {
        self.fontName = fontName
        self.fontSize = fontSize
        self.textRise = textRise
        self.isType3Font = isType3Font
        self.isMathFont = isMathFont
        self.hasMissingCMap = hasMissingCMap
        self.isBold = isBold
        self.isItalic = isItalic
        self.ocrObservationBounds = ocrObservationBounds
    }
}

/// 从 PDF 矢量路径流或扫描页图像规则线提取的页面级图形隔断（用于精确分割多栏、脚注线、表框与侧边栏）。
public enum LayoutGraphicBarrierKind: String, Hashable, Codable, Sendable {
    case verticalDivider = "vertical_divider"
    case horizontalRule = "horizontal_rule"
    case tableBorder = "table_border"
    case boxBorder = "box_border"
}

public struct LayoutGraphicBarrier: Hashable, Codable, Sendable {
    public let kind: LayoutGraphicBarrierKind
    public let bounds: PDFPageRect
    public let isStroked: Bool
    public let isFilled: Bool
    public let lineWidth: CGFloat

    public init(
        kind: LayoutGraphicBarrierKind,
        bounds: PDFPageRect,
        isStroked: Bool = true,
        isFilled: Bool = false,
        lineWidth: CGFloat = 1.0
    ) {
        self.kind = kind
        self.bounds = bounds
        self.isStroked = isStroked
        self.isFilled = isFilled
        self.lineWidth = max(0.25, lineWidth)
    }
}

// MARK: - 2D Layout Tree Contracts (LayoutRegion -> LayoutColumn -> LayoutBlock -> LayoutLine -> LayoutSpan / MathSpan)

public enum MathSpanReason: String, Hashable, Codable, Sendable {
    case mathFont = "math_font"
    case type3Font = "type3_font"
    case missingCMap = "missing_cmap"
    case superscript = "superscript"
    case subscriptOffset = "subscript"
    case mathSymbol = "math_symbol"
}

public struct MathSpan: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public let text: String
    public let bounds: PDFPageRect
    public let readingRange: UTF16Range
    public let reasons: [MathSpanReason]
    public let fontName: String?
    public let baselineOffset: CGFloat
    public let runIndices: [Int]

    public init(
        id: String,
        text: String,
        bounds: PDFPageRect,
        readingRange: UTF16Range,
        reasons: [MathSpanReason],
        fontName: String? = nil,
        baselineOffset: CGFloat = 0,
        runIndices: [Int] = []
    ) {
        self.id = id
        self.text = text
        self.bounds = bounds
        self.readingRange = readingRange
        self.reasons = reasons
        self.fontName = fontName
        self.baselineOffset = baselineOffset
        self.runIndices = runIndices
    }
}

public struct LayoutSpan: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public let text: String
    public let bounds: PDFPageRect
    public let readingRange: UTF16Range
    public let runIndices: [Int]
    public let fontName: String?
    public let fontSize: CGFloat
    public let isMath: Bool
    public let mathSpan: MathSpan?

    public init(
        id: String,
        text: String,
        bounds: PDFPageRect,
        readingRange: UTF16Range,
        runIndices: [Int],
        fontName: String? = nil,
        fontSize: CGFloat = 10.0,
        isMath: Bool = false,
        mathSpan: MathSpan? = nil
    ) {
        self.id = id
        self.text = text
        self.bounds = bounds
        self.readingRange = readingRange
        self.runIndices = runIndices
        self.fontName = fontName
        self.fontSize = fontSize
        self.isMath = isMath || (mathSpan != nil)
        self.mathSpan = mathSpan
    }
}

public struct LayoutLine: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public let blockLineIndex: Int
    public let pageLineIndex: Int
    public let bounds: PDFPageRect
    public let readingRange: UTF16Range
    public let runIndices: [Int]
    public let spans: [LayoutSpan]
    public let dominantFontSize: CGFloat
    public let baselineY: CGFloat

    public var mathSpans: [MathSpan] {
        spans.compactMap(\.mathSpan)
    }

    public init(
        id: String,
        blockLineIndex: Int,
        pageLineIndex: Int,
        bounds: PDFPageRect,
        readingRange: UTF16Range,
        runIndices: [Int],
        spans: [LayoutSpan],
        dominantFontSize: CGFloat,
        baselineY: CGFloat
    ) {
        self.id = id
        self.blockLineIndex = blockLineIndex
        self.pageLineIndex = pageLineIndex
        self.bounds = bounds
        self.readingRange = readingRange
        self.runIndices = runIndices
        self.spans = spans
        self.dominantFontSize = dominantFontSize
        self.baselineY = baselineY
    }
}

public enum LayoutBlockKind: String, Hashable, Codable, Sendable {
    case heading
    case paragraph
    case footnote
    case marginalia
    case header
    case footer
    case tableCell = "table_cell"
    case formula
    case caption
    case ocrBlock = "ocr_block"

    public var isBodyProseCompatible: Bool {
        switch self {
        case .heading, .paragraph, .formula, .caption, .ocrBlock:
            return true
        case .footnote, .marginalia, .header, .footer, .tableCell:
            return false
        }
    }
}

public struct LayoutBlock: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public let kind: LayoutBlockKind
    public let bounds: PDFPageRect
    public let lines: [LayoutLine]
    public let readingRange: UTF16Range
    public let runIndices: [Int]
    public let dominantFontSize: CGFloat
    public let dominantFontName: String?

    public init(
        id: String,
        kind: LayoutBlockKind,
        bounds: PDFPageRect,
        lines: [LayoutLine],
        readingRange: UTF16Range,
        runIndices: [Int],
        dominantFontSize: CGFloat,
        dominantFontName: String? = nil
    ) {
        self.id = id
        self.kind = kind
        self.bounds = bounds
        self.lines = lines
        self.readingRange = readingRange
        self.runIndices = runIndices
        self.dominantFontSize = dominantFontSize
        self.dominantFontName = dominantFontName
    }
}

public struct LayoutColumn: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public let columnIndex: Int
    public let bounds: PDFPageRect
    public let blocks: [LayoutBlock]

    public init(
        id: String,
        columnIndex: Int,
        bounds: PDFPageRect,
        blocks: [LayoutBlock]
    ) {
        self.id = id
        self.columnIndex = columnIndex
        self.bounds = bounds
        self.blocks = blocks
    }
}

public enum LayoutRegionKind: String, Hashable, Codable, Sendable {
    case header
    case banner
    case body
    case table
    case marginalia
    case footnote
    case footer
}

public struct LayoutRegion: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public let kind: LayoutRegionKind
    public let bounds: PDFPageRect
    public let columns: [LayoutColumn]
    public let graphicBarriers: [LayoutGraphicBarrier]

    public init(
        id: String,
        kind: LayoutRegionKind,
        bounds: PDFPageRect,
        columns: [LayoutColumn],
        graphicBarriers: [LayoutGraphicBarrier] = []
    ) {
        self.id = id
        self.kind = kind
        self.bounds = bounds
        self.columns = columns
        self.graphicBarriers = graphicBarriers
    }
}

/// 每个 `OriginalTextRun` 在 2D Layout Tree 中的 O(1) 反向坐标索引，用于 120Hz 块内拖拽选区零遍历定位。
public struct LayoutRunLocation: Hashable, Codable, Sendable {
    public let globalRunIndex: Int
    public let regionIndex: Int
    public let columnIndex: Int
    public let blockIndexInColumn: Int
    public let lineIndexInBlock: Int
    public let runIndexInLine: Int
    public let blockID: String
    public let blockKind: LayoutBlockKind
    public let regionKind: LayoutRegionKind
    public let isMathSpan: Bool

    public init(
        globalRunIndex: Int,
        regionIndex: Int,
        columnIndex: Int,
        blockIndexInColumn: Int,
        lineIndexInBlock: Int,
        runIndexInLine: Int,
        blockID: String,
        blockKind: LayoutBlockKind,
        regionKind: LayoutRegionKind,
        isMathSpan: Bool
    ) {
        self.globalRunIndex = globalRunIndex
        self.regionIndex = regionIndex
        self.columnIndex = columnIndex
        self.blockIndexInColumn = blockIndexInColumn
        self.lineIndexInBlock = lineIndexInBlock
        self.runIndexInLine = runIndexInLine
        self.blockID = blockID
        self.blockKind = blockKind
        self.regionKind = regionKind
        self.isMathSpan = isMathSpan
    }
}

public struct PageLayoutTree: Hashable, Codable, Sendable {
    public let pageIndex: Int
    public let pageWidth: CGFloat
    public let pageHeight: CGFloat
    public let regions: [LayoutRegion]
    public let graphicBarriers: [LayoutGraphicBarrier]
    public let bodyFontSize: CGFloat
    public let regularLeading: CGFloat
    public let buildDurationMs: Double
    public let runLocations: [LayoutRunLocation]

    private let blockPathByID: [String: BlockPath]

    private struct BlockPath: Hashable, Codable, Sendable {
        let regionIndex: Int
        let columnIndex: Int
        let blockIndex: Int
    }

    public init(
        pageIndex: Int,
        pageWidth: CGFloat,
        pageHeight: CGFloat,
        regions: [LayoutRegion],
        graphicBarriers: [LayoutGraphicBarrier],
        bodyFontSize: CGFloat,
        regularLeading: CGFloat,
        buildDurationMs: Double,
        runLocations: [LayoutRunLocation]
    ) {
        self.pageIndex = pageIndex
        self.pageWidth = pageWidth
        self.pageHeight = pageHeight
        self.regions = regions
        self.graphicBarriers = graphicBarriers
        self.bodyFontSize = bodyFontSize
        self.regularLeading = regularLeading
        self.buildDurationMs = buildDurationMs
        self.runLocations = runLocations

        var map: [String: BlockPath] = [:]
        for (rIdx, region) in regions.enumerated() {
            for (cIdx, column) in region.columns.enumerated() {
                for (bIdx, block) in column.blocks.enumerated() {
                    map[block.id] = BlockPath(regionIndex: rIdx, columnIndex: cIdx, blockIndex: bIdx)
                }
            }
        }
        self.blockPathByID = map
    }

    public var allBlocks: [LayoutBlock] {
        regions.flatMap { $0.columns.flatMap(\.blocks) }
    }

    public var allMathSpans: [MathSpan] {
        regions.flatMap { region in
            region.columns.flatMap { col in
                col.blocks.flatMap { block in
                    block.lines.flatMap(\.mathSpans)
                }
            }
        }
    }

    public func location(forRunIndex index: Int) -> LayoutRunLocation? {
        guard index >= 0, index < runLocations.count else { return nil }
        return runLocations[index]
    }

    public func block(withID id: String) -> LayoutBlock? {
        guard let path = blockPathByID[id],
              path.regionIndex < regions.count,
              path.columnIndex < regions[path.regionIndex].columns.count,
              path.blockIndex < regions[path.regionIndex].columns[path.columnIndex].blocks.count else {
            return nil
        }
        return regions[path.regionIndex].columns[path.columnIndex].blocks[path.blockIndex]
    }

    public func block(at location: LayoutRunLocation) -> LayoutBlock? {
        guard location.regionIndex < regions.count,
              location.columnIndex < regions[location.regionIndex].columns.count,
              location.blockIndexInColumn < regions[location.regionIndex].columns[location.columnIndex].blocks.count else {
            return nil
        }
        return regions[location.regionIndex].columns[location.columnIndex].blocks[location.blockIndexInColumn]
    }

    public func column(at location: LayoutRunLocation) -> LayoutColumn? {
        guard location.regionIndex < regions.count,
              location.columnIndex < regions[location.regionIndex].columns.count else {
            return nil
        }
        return regions[location.regionIndex].columns[location.columnIndex]
    }
}

/// 原始文本单元（例如 PDF 字形/词元片段或 OCR 行内的片段）。
public struct OriginalTextRun: Hashable, Codable, Sendable {
    public let pageIndex: Int
    public let text: String
    public let bounds: PDFPageRect
    public let readingRange: UTF16Range

    public init(pageIndex: Int, text: String, bounds: PDFPageRect, readingRange: UTF16Range) {
        self.pageIndex = pageIndex
        self.text = text
        self.bounds = bounds
        self.readingRange = readingRange
    }
}

/// 规范化文本与阅读文本之间的片段映射项，保证多行连字符合并后仍能回映到精确页面矩形。
public struct NormalizedMappingEntry: Hashable, Codable, Sendable {
    public let normalizedRange: UTF16Range
    public let readingRange: UTF16Range
    public let isHyphenJoin: Bool

    public init(normalizedRange: UTF16Range, readingRange: UTF16Range, isHyphenJoin: Bool = false) {
        self.normalizedRange = normalizedRange
        self.readingRange = readingRange
        self.isHyphenJoin = isHyphenJoin
    }
}

/// 单页三层文本快照（第 8.3 节：Original / Reading / Normalized）与双向范围映射及 2D 排版树。
public struct PageTextLayer: Sendable {
    public let pageIndex: Int
    public let sourceKind: TextExtractionSource
    public let originalRuns: [OriginalTextRun]
    public let readingText: String
    public let normalizedText: String
    public let mappingEntries: [NormalizedMappingEntry]
    public let extractionMetadata: PageExtractionMetadata?
    public let layoutTree: PageLayoutTree?

    public init(
        pageIndex: Int,
        sourceKind: TextExtractionSource,
        originalRuns: [OriginalTextRun],
        readingText: String,
        normalizedText: String,
        mappingEntries: [NormalizedMappingEntry],
        extractionMetadata: PageExtractionMetadata? = nil,
        layoutTree: PageLayoutTree? = nil
    ) {
        self.pageIndex = pageIndex
        self.sourceKind = sourceKind
        self.originalRuns = originalRuns
        self.readingText = readingText
        self.normalizedText = normalizedText
        self.mappingEntries = mappingEntries
        self.extractionMetadata = extractionMetadata
        self.layoutTree = layoutTree
    }

    /// 从 NormalizedText 的 UTF-16 范围反向查找 ReadingText 范围集合及页面高亮框。
    public func resolveSource(forNormalizedRange targetRange: UTF16Range) -> (readingRanges: [UTF16Range], pageBounds: [PDFPageRect]) {
        guard targetRange.length > 0 else {
            return ([], [])
        }

        var readingRanges: [UTF16Range] = []
        for entry in mappingEntries where entry.normalizedRange.intersects(targetRange) {
            if entry.isHyphenJoin {
                readingRanges.append(entry.readingRange)
                continue
            }
            let overlapStart = max(targetRange.location, entry.normalizedRange.location)
            let overlapEnd = min(targetRange.upperBound, entry.normalizedRange.upperBound)
            guard overlapEnd > overlapStart else { continue }

            let offsetInEntry = overlapStart - entry.normalizedRange.location
            let length = overlapEnd - overlapStart
            let readingStart = min(entry.readingRange.upperBound, entry.readingRange.location + offsetInEntry)
            let readingLength = min(length, max(0, entry.readingRange.upperBound - readingStart))
            if readingLength > 0 {
                readingRanges.append(UTF16Range(location: readingStart, length: readingLength))
            }
        }

        var bounds: [PDFPageRect] = []
        for run in originalRuns {
            let overlaps = readingRanges.contains { $0.intersects(run.readingRange) }
            if overlaps {
                bounds.append(run.bounds)
            }
        }
        return (readingRanges, bounds)
    }

    /// 从 ReadingText 的 UTF-16 范围正向映射至 NormalizedText 范围（合并后的连续区间）。
    public func normalizedRange(forReadingRange readingRange: UTF16Range) -> UTF16Range? {
        let matched = mappingEntries.filter { $0.readingRange.intersects(readingRange) }
        guard let first = matched.first, let last = matched.last else {
            return nil
        }

        let start: Int
        if first.isHyphenJoin {
            start = first.normalizedRange.location
        } else {
            let offset = max(0, readingRange.location - first.readingRange.location)
            start = min(first.normalizedRange.upperBound, first.normalizedRange.location + offset)
        }

        let end: Int
        if last.isHyphenJoin {
            end = last.normalizedRange.upperBound
        } else {
            let delta = max(0, last.readingRange.upperBound - readingRange.upperBound)
            end = max(start, last.normalizedRange.upperBound - delta)
        }

        return UTF16Range(location: start, length: max(0, end - start))
    }
}

public enum TextExtractionSource: String, Codable, Sendable {
    case nativePDF = "native_pdf"
    case visionOCR = "vision_ocr"
    case hybrid = "hybrid"
}

/// 跨 actor / 后台隔离域传递的纯 `Sendable` PDF 文档源标识符。
public enum PDFExtractionSource: Hashable, Codable, Sendable {
    case url(URL)
    case data(Data)
}

/// 单页提取过程的轻量诊断元数据（纯值类型，严格 `Sendable`）。
public struct PageExtractionMetadata: Hashable, Codable, Sendable {
    public let engineUsed: String
    public let columnCount: Int
    public let usedSecondaryFallback: Bool
    public let visualGapSplitCount: Int
    public let graphicBarrierCount: Int
    public let layoutBuildMs: Double

    public init(
        engineUsed: String = "content_stream",
        columnCount: Int = 1,
        usedSecondaryFallback: Bool = false,
        visualGapSplitCount: Int = 0,
        graphicBarrierCount: Int = 0,
        layoutBuildMs: Double = 0
    ) {
        self.engineUsed = engineUsed
        self.columnCount = max(1, columnCount)
        self.usedSecondaryFallback = usedSecondaryFallback
        self.visualGapSplitCount = max(0, visualGapSplitCount)
        self.graphicBarrierCount = max(0, graphicBarrierCount)
        self.layoutBuildMs = max(0, layoutBuildMs)
    }
}
