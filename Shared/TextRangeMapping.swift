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

/// 单页三层文本快照（第 8.3 节：Original / Reading / Normalized）与双向范围映射。
public struct PageTextLayer: Sendable {
    public let pageIndex: Int
    public let sourceKind: TextExtractionSource
    public let originalRuns: [OriginalTextRun]
    public let readingText: String
    public let normalizedText: String
    public let mappingEntries: [NormalizedMappingEntry]
    public let extractionMetadata: PageExtractionMetadata?

    public init(
        pageIndex: Int,
        sourceKind: TextExtractionSource,
        originalRuns: [OriginalTextRun],
        readingText: String,
        normalizedText: String,
        mappingEntries: [NormalizedMappingEntry],
        extractionMetadata: PageExtractionMetadata? = nil
    ) {
        self.pageIndex = pageIndex
        self.sourceKind = sourceKind
        self.originalRuns = originalRuns
        self.readingText = readingText
        self.normalizedText = normalizedText
        self.mappingEntries = mappingEntries
        self.extractionMetadata = extractionMetadata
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

    public init(
        engineUsed: String = "content_stream",
        columnCount: Int = 1,
        usedSecondaryFallback: Bool = false,
        visualGapSplitCount: Int = 0
    ) {
        self.engineUsed = engineUsed
        self.columnCount = max(1, columnCount)
        self.usedSecondaryFallback = usedSecondaryFallback
        self.visualGapSplitCount = max(0, visualGapSplitCount)
    }
}
