import CoreGraphics
import Foundation
import NaturalLanguage

/// 按需选区与上下文边界计算引擎（不建立永久全书 Token 库，支持单词/短语/句子/段落/任意范围）。
@MainActor
public final class RangeSelectionEngine {
    private var revisionCounter: Int = 0

    public init() {}

    public func select(
        at pagePoint: PDFPagePoint,
        granularity: SelectionGranularity = .word,
        in layer: PageTextLayer,
        documentFingerprint: String
    ) -> PrototypeTextSelection? {
        guard let hitRun = nearestRun(to: pagePoint, in: layer.originalRuns) else {
            return nil
        }
        guard let normRange = layer.normalizedRange(forReadingRange: hitRun.readingRange) else {
            return nil
        }

        let targetNormRange: UTF16Range
        switch granularity {
        case .character, .customRange:
            targetNormRange = normRange
        case .word:
            targetNormRange = expandedRange(for: normRange, unit: .word, in: layer.normalizedText)
        case .phrase:
            targetNormRange = expandedPhraseRange(around: normRange, in: layer.normalizedText)
        case .sentence:
            targetNormRange = expandedRange(for: normRange, unit: .sentence, in: layer.normalizedText)
        case .paragraph:
            targetNormRange = expandedRange(for: normRange, unit: .paragraph, in: layer.normalizedText)
        }

        return buildSelection(
            normalizedRange: targetNormRange,
            granularity: granularity,
            in: layer,
            documentFingerprint: documentFingerprint
        )
    }

    public func selectRange(
        from startPoint: PDFPagePoint,
        to endPoint: PDFPagePoint,
        granularity: SelectionGranularity = .customRange,
        in layer: PageTextLayer,
        documentFingerprint: String
    ) -> PrototypeTextSelection? {
        guard let startRun = nearestRun(to: startPoint, in: layer.originalRuns),
              let endRun = nearestRun(to: endPoint, in: layer.originalRuns),
              let startNorm = layer.normalizedRange(forReadingRange: startRun.readingRange),
              let endNorm = layer.normalizedRange(forReadingRange: endRun.readingRange) else {
            return nil
        }

        let low = min(startNorm.location, endNorm.location)
        let high = max(startNorm.upperBound, endNorm.upperBound)
        let rawSpan = UTF16Range(location: low, length: max(0, high - low))

        let finalNorm: UTF16Range
        switch granularity {
        case .word:
            finalNorm = expandedRange(for: rawSpan, unit: .word, in: layer.normalizedText)
        case .sentence:
            finalNorm = expandedRange(for: rawSpan, unit: .sentence, in: layer.normalizedText)
        case .paragraph:
            finalNorm = expandedRange(for: rawSpan, unit: .paragraph, in: layer.normalizedText)
        default:
            finalNorm = rawSpan
        }

        return buildSelection(
            normalizedRange: finalNorm,
            granularity: granularity,
            in: layer,
            documentFingerprint: documentFingerprint
        )
    }

    public func selectNormalizedRange(
        _ normalizedRange: UTF16Range,
        granularity: SelectionGranularity,
        in layer: PageTextLayer,
        documentFingerprint: String
    ) -> PrototypeTextSelection? {
        let targetNorm: UTF16Range
        switch granularity {
        case .character, .customRange:
            targetNorm = normalizedRange
        case .word:
            targetNorm = expandedRange(for: normalizedRange, unit: .word, in: layer.normalizedText)
        case .phrase:
            targetNorm = expandedPhraseRange(around: normalizedRange, in: layer.normalizedText)
        case .sentence:
            targetNorm = expandedRange(for: normalizedRange, unit: .sentence, in: layer.normalizedText)
        case .paragraph:
            targetNorm = expandedRange(for: normalizedRange, unit: .paragraph, in: layer.normalizedText)
        }
        return buildSelection(
            normalizedRange: targetNorm,
            granularity: granularity,
            in: layer,
            documentFingerprint: documentFingerprint
        )
    }

    // MARK: - Helpers

    private func buildSelection(
        normalizedRange: UTF16Range,
        granularity: SelectionGranularity,
        in layer: PageTextLayer,
        documentFingerprint: String
    ) -> PrototypeTextSelection? {
        let selectedNorm = normalizedRange.substring(in: layer.normalizedText).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !selectedNorm.isEmpty else { return nil }

        let (readingRanges, pageBounds) = layer.resolveSource(forNormalizedRange: normalizedRange)
        var selectedReading = ""
        for (idx, r) in readingRanges.enumerated() {
            let piece = r.substring(in: layer.readingText)
            if idx > 0 {
                let prev = readingRanges[idx - 1]
                if r.location > prev.upperBound && !selectedReading.hasSuffix(" ") && !piece.hasPrefix(" ") {
                    selectedReading.append(" ")
                }
            }
            selectedReading.append(piece)
        }

        let rawSentenceRange = expandedRange(for: normalizedRange, unit: .sentence, in: layer.normalizedText)
        let rawSentenceText = rawSentenceRange.substring(in: layer.normalizedText).trimmingCharacters(in: .whitespacesAndNewlines)
        let sentenceText: String
        if rawSentenceText.count > 240, let swiftTarget = normalizedRange.toSwiftRange(in: layer.normalizedText) {
            // 针对无句号的密集目录/表格页，截取选中词所在最近子句（±95 字符，并按词边界对齐），避免把整页糊进「原文上下文」且不截断首尾单词
            let text = layer.normalizedText
            var startIdx = text.index(swiftTarget.lowerBound, offsetBy: -95, limitedBy: text.startIndex) ?? text.startIndex
            var endIdx = text.index(swiftTarget.upperBound, offsetBy: 95, limitedBy: text.endIndex) ?? text.endIndex
            if startIdx > text.startIndex, let nextSpace = text[startIdx..<swiftTarget.lowerBound].firstIndex(where: { $0.isWhitespace }) {
                startIdx = text.index(after: nextSpace)
            }
            if endIdx < text.endIndex, let prevSpace = text[swiftTarget.upperBound..<endIdx].lastIndex(where: { $0.isWhitespace }) {
                endIdx = prevSpace
            }
            let clipped = String(text[startIdx..<endIdx]).trimmingCharacters(in: .whitespacesAndNewlines)
            sentenceText = clipped.isEmpty ? rawSentenceText : clipped
        } else {
            sentenceText = rawSentenceText
        }

        let paragraphRange = expandedWindow(around: rawSentenceRange, maxChars: 600, in: layer.normalizedText)
        let paragraphText = paragraphRange.substring(in: layer.normalizedText).trimmingCharacters(in: .whitespacesAndNewlines)

        revisionCounter += 1
        return PrototypeTextSelection(
            selectionRevision: revisionCounter,
            documentFingerprint: documentFingerprint,
            pageIndex: layer.pageIndex,
            granularity: granularity,
            selectedNormalizedText: selectedNorm,
            selectedReadingText: selectedReading.isEmpty ? selectedNorm : selectedReading,
            normalizedRange: normalizedRange,
            readingRanges: readingRanges,
            pageBounds: pageBounds,
            contextSentence: sentenceText.isEmpty ? selectedNorm : sentenceText,
            surroundingParagraph: paragraphText.isEmpty ? sentenceText : paragraphText,
            sourceKind: layer.sourceKind
        )
    }

    private func nearestRun(to point: PDFPagePoint, in runs: [OriginalTextRun]) -> OriginalTextRun? {
        // 1. 优先严格包含命中的词框（避免紧邻切词框在 +/-4pt 扩张后抢占邻近词点选）
        let strictHits = runs.filter { $0.bounds.cgRect.contains(point.cgPoint) }
        if !strictHits.isEmpty {
            return strictHits.min { a, b in
                let da = hypot(a.bounds.cgRect.midX - point.x, a.bounds.cgRect.midY - point.y)
                let db = hypot(b.bounds.cgRect.midX - point.x, b.bounds.cgRect.midY - point.y)
                return da < db
            }
        }

        // 2. 次选轻微容差命中（4 pt），并按距点击点距离最近择优
        let softHits = runs.filter { $0.bounds.cgRect.insetBy(dx: -4, dy: -4).contains(point.cgPoint) }
        if !softHits.isEmpty {
            return softHits.min { a, b in
                let ra = a.bounds.cgRect
                let rb = b.bounds.cgRect
                let dxa = max(0, max(ra.minX - point.x, point.x - ra.maxX))
                let dya = max(0, max(ra.minY - point.y, point.y - ra.maxY))
                let dxb = max(0, max(rb.minX - point.x, point.x - rb.maxX))
                let dyb = max(0, max(rb.minY - point.y, point.y - rb.maxY))
                let distA = hypot(dxa, dya)
                let distB = hypot(dxb, dyb)
                if abs(distA - distB) > 0.25 {
                    return distA < distB
                }
                return hypot(ra.midX - point.x, ra.midY - point.y) < hypot(rb.midX - point.x, rb.midY - point.y)
            }
        }

        // 3. 兜底同行最近词（仅当垂直距离 <= 18 pt 且水平距离 <= 32 pt 时吸附，避免跨大空白误选）
        var bestRun: OriginalTextRun?
        var bestDist: CGFloat = .greatestFiniteMagnitude
        for run in runs {
            let rect = run.bounds.cgRect
            let dx = max(0, max(rect.minX - point.x, point.x - rect.maxX))
            let dy = max(0, max(rect.minY - point.y, point.y - rect.maxY))
            if dy <= 18.0 && dx <= 32.0 {
                let d = hypot(dx, dy * 2.0)
                if d < bestDist {
                    bestDist = d
                    bestRun = run
                }
            }
        }
        return bestRun
    }

    private func expandedRange(for baseRange: UTF16Range, unit: NLTokenUnit, in text: String) -> UTF16Range {
        guard let swiftRange = baseRange.toSwiftRange(in: text) else {
            return baseRange
        }
        let tokenizer = NLTokenizer(unit: unit)
        tokenizer.string = text

        var combinedLower = swiftRange.lowerBound
        var combinedUpper = swiftRange.upperBound

        tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { tokenRange, _ in
            if tokenRange.overlaps(swiftRange) {
                if tokenRange.lowerBound < combinedLower { combinedLower = tokenRange.lowerBound }
                if tokenRange.upperBound > combinedUpper { combinedUpper = tokenRange.upperBound }
            }
            return tokenRange.lowerBound < swiftRange.upperBound
        }

        return UTF16Range.fromSwiftRange(combinedLower..<combinedUpper, in: text)
    }

    private func expandedPhraseRange(around baseRange: UTF16Range, in text: String) -> UTF16Range {
        let sentenceRange = expandedRange(for: baseRange, unit: .sentence, in: text)
        let wordRange = expandedRange(for: baseRange, unit: .word, in: text)
        guard let sentSwift = sentenceRange.toSwiftRange(in: text),
              let wordSwift = wordRange.toSwiftRange(in: text) else {
            return wordRange
        }
        let tokenizer = NLTokenizer(unit: .word)
        tokenizer.string = text
        var tokens: [Range<String.Index>] = []
        tokenizer.enumerateTokens(in: sentSwift) { range, _ in
            tokens.append(range)
            return true
        }
        guard let centerIdx = tokens.firstIndex(where: { $0.overlaps(wordSwift) }) else {
            return wordRange
        }
        let lowIdx = max(0, centerIdx - 1)
        let highIdx = min(tokens.count - 1, centerIdx + 1)
        return UTF16Range.fromSwiftRange(tokens[lowIdx].lowerBound..<tokens[highIdx].upperBound, in: text)
    }

    private func expandedWindow(around sentenceRange: UTF16Range, maxChars: Int, in text: String) -> UTF16Range {
        let total = text.utf16.count
        guard total > 0 else { return sentenceRange }
        let extra = max(0, (maxChars - sentenceRange.length) / 2)
        let rawStart = max(0, sentenceRange.location - extra)
        let rawEnd = min(total, sentenceRange.upperBound + extra)
        let candidate = UTF16Range(location: rawStart, length: max(0, rawEnd - rawStart))
        if let aligned = candidate.toSwiftRange(in: text) {
            return UTF16Range.fromSwiftRange(aligned, in: text)
        }
        return sentenceRange
    }
}
