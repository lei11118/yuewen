import CoreGraphics
import Foundation
import NaturalLanguage

/// 按需选区与 2D 块级作用域边界计算引擎（消除跨栏/跨脚注/跨侧边栏误选，并支持 `MathSpan` 符号级选区）。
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
        guard !layer.originalRuns.isEmpty else { return nil }
        let tree = layer.layoutTree ?? TextNormalizer.buildLayoutTree(from: layer)

        guard let hitRunIdx = nearestRunIndex(to: pagePoint, in: layer.originalRuns, tree: tree) else {
            return nil
        }
        let hitRun = layer.originalRuns[hitRunIdx]
        let loc = tree.location(forRunIndex: hitRunIdx)
        guard let normRange = layer.normalizedRange(forReadingRange: hitRun.readingRange) else {
            return nil
        }

        let scopeBoundsRange = columnNormalizedBounds(for: loc, tree: tree, in: layer)

        let targetNormRange: UTF16Range
        switch granularity {
        case .character:
            targetNormRange = characterSubRange(in: hitRun, at: pagePoint, layer: layer) ?? normRange
        case .customRange:
            targetNormRange = normRange
        case .word:
            if loc?.isMathSpan == true, let mathNorm = symbolSelectionRangeIfMathSpan(
                hitRunIndex: hitRunIdx,
                hitRun: hitRun,
                at: pagePoint,
                location: loc,
                tree: tree,
                layer: layer
            ) {
                targetNormRange = mathNorm
            } else {
                targetNormRange = expandedRange(for: normRange, unit: .word, in: layer.normalizedText, clampingTo: scopeBoundsRange)
            }
        case .phrase:
            targetNormRange = expandedPhraseRange(around: normRange, in: layer.normalizedText, clampingTo: scopeBoundsRange)
        case .sentence:
            targetNormRange = expandedRange(for: normRange, unit: .sentence, in: layer.normalizedText, clampingTo: scopeBoundsRange)
        case .paragraph:
            if let loc, let block = tree.block(at: loc),
               let blockNorm = layer.normalizedRange(forReadingRange: block.readingRange),
               blockNorm.length > 0 {
                targetNormRange = blockNorm
            } else {
                targetNormRange = expandedRange(for: normRange, unit: .paragraph, in: layer.normalizedText, clampingTo: scopeBoundsRange)
            }
        }

        return buildSelection(
            normalizedRange: targetNormRange,
            granularity: granularity,
            anchorLocation: loc,
            tree: tree,
            in: layer,
            documentFingerprint: documentFingerprint
        )
    }

    public func selectRange(
        from startPoint: PDFPagePoint,
        to endPoint: PDFPagePoint,
        granularity: SelectionGranularity = .customRange,
        in layer: PageTextLayer,
        documentFingerprint: String,
        crossBlockUnlocked: Bool = false
    ) -> PrototypeTextSelection? {
        guard !layer.originalRuns.isEmpty else { return nil }
        let tree = layer.layoutTree ?? TextNormalizer.buildLayoutTree(from: layer)

        guard let startRunIdx = nearestRunIndex(to: startPoint, in: layer.originalRuns, tree: tree),
              let startLoc = tree.location(forRunIndex: startRunIdx),
              let anchorBlock = tree.block(at: startLoc) else {
            return nil
        }

        let endRunIdx: Int
        let effectiveLocForScope: LayoutRunLocation = startLoc

        if crossBlockUnlocked {
            endRunIdx = nearestCrossBlockRunIndex(to: endPoint, fallbackRunIdx: startRunIdx, in: layer.originalRuns, tree: tree)
        } else {
            let anchorRect = anchorBlock.bounds.cgRect
            let verticalTolerance = max(4.0, anchorBlock.dominantFontSize * 0.45)
            let isWithinAnchorVerticalBand = endPoint.y >= (anchorRect.minY - verticalTolerance)
                && endPoint.y <= (anchorRect.maxY + verticalTolerance)

            if isWithinAnchorVerticalBand {
                // 同高度水平拖拽（包括滑入邻栏、同 Y 侧边栏、同 Y 脚注、同 Y 表格列）：严格锁死在 anchorBlock 当前行尾/行首
                endRunIdx = clampedRunIndex(in: anchorBlock, toward: endPoint, originalRuns: layer.originalRuns) ?? startRunIdx
            } else if let col = tree.column(at: startLoc),
                      let continuationIdx = resolveSameColumnVerticalFlowRunIndex(
                        in: col,
                        anchorBlock: anchorBlock,
                        anchorBlockIndex: startLoc.blockIndexInColumn,
                        endPoint: endPoint,
                        lineTolerance: verticalTolerance,
                        originalRuns: layer.originalRuns
                      ) {
                // 垂直拖出当前块底边/顶边且在同栏兼容阅读流块内延续
                endRunIdx = continuationIdx
            } else {
                // 超出块垂直边界但下方/上方无兼容同栏流（如面对脚注横线、表框或孤立块）：锁紧至 anchorBlock 首/末行端
                endRunIdx = clampedRunIndex(in: anchorBlock, toward: endPoint, originalRuns: layer.originalRuns) ?? startRunIdx
            }
        }

        let lowRunIdx = min(startRunIdx, endRunIdx)
        let highRunIdx = max(startRunIdx, endRunIdx)
        let isForward = (startRunIdx <= endRunIdx)
        let firstRun = layer.originalRuns[lowRunIdx]
        let lastRun = layer.originalRuns[highRunIdx]
        let firstPoint = isForward ? startPoint : endPoint
        let lastPoint = isForward ? endPoint : startPoint

        // 当 granularity == .character 时严格截断到单字符；
        // 当 granularity == .customRange 时：多词长 run 按词边界截断、连续中日韩 run 按字符截断、
        // 单个西文词 run 保持整词完整（避免触点落在单词中部时把 "Left" 截断成 "ft"）。
        let startNorm: UTF16Range
        let endNorm: UTF16Range
        if granularity == .customRange || granularity == .character {
            guard let sNorm = boundarySubRange(in: firstRun, at: firstPoint, granularity: granularity, layer: layer)
                    ?? layer.normalizedRange(forReadingRange: firstRun.readingRange),
                  let eNorm = boundarySubRange(in: lastRun, at: lastPoint, granularity: granularity, layer: layer)
                    ?? layer.normalizedRange(forReadingRange: lastRun.readingRange) else {
                return nil
            }
            startNorm = sNorm
            endNorm = eNorm
        } else {
            guard let sNorm = layer.normalizedRange(forReadingRange: firstRun.readingRange),
                  let eNorm = layer.normalizedRange(forReadingRange: lastRun.readingRange) else {
                return nil
            }
            startNorm = sNorm
            endNorm = eNorm
        }

        let low = min(startNorm.location, endNorm.location)
        let high = max(startNorm.upperBound, endNorm.upperBound)
        let rawSpan = UTF16Range(location: low, length: max(0, high - low))
        let scopeBounds = crossBlockUnlocked ? nil : columnNormalizedBounds(for: effectiveLocForScope, tree: tree, in: layer)

        let finalNorm: UTF16Range
        switch granularity {
        case .word:
            finalNorm = expandedRange(for: rawSpan, unit: .word, in: layer.normalizedText, clampingTo: scopeBounds)
        case .sentence:
            finalNorm = expandedRange(for: rawSpan, unit: .sentence, in: layer.normalizedText, clampingTo: scopeBounds)
        case .paragraph:
            if let bNorm = layer.normalizedRange(forReadingRange: anchorBlock.readingRange), !crossBlockUnlocked {
                finalNorm = bNorm
            } else {
                finalNorm = expandedRange(for: rawSpan, unit: .paragraph, in: layer.normalizedText, clampingTo: scopeBounds)
            }
        default:
            finalNorm = rawSpan
        }

        return buildSelection(
            normalizedRange: finalNorm,
            granularity: granularity,
            anchorLocation: startLoc,
            tree: tree,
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
        let tree = layer.layoutTree ?? TextNormalizer.buildLayoutTree(from: layer)
        let (readingRanges, _) = layer.resolveSource(forNormalizedRange: normalizedRange)
        let anchorLoc: LayoutRunLocation? = readingRanges.first.flatMap { firstR in
            layer.originalRuns.firstIndex(where: { $0.readingRange.intersects(firstR) })
        }.flatMap { tree.location(forRunIndex: $0) }
        let scopeBounds = columnNormalizedBounds(for: anchorLoc, tree: tree, in: layer)

        let targetNorm: UTF16Range
        switch granularity {
        case .character, .customRange:
            targetNorm = normalizedRange
        case .word:
            targetNorm = expandedRange(for: normalizedRange, unit: .word, in: layer.normalizedText, clampingTo: scopeBounds)
        case .phrase:
            targetNorm = expandedPhraseRange(around: normalizedRange, in: layer.normalizedText, clampingTo: scopeBounds)
        case .sentence:
            targetNorm = expandedRange(for: normalizedRange, unit: .sentence, in: layer.normalizedText, clampingTo: scopeBounds)
        case .paragraph:
            if let anchorLoc, let block = tree.block(at: anchorLoc),
               let blockNorm = layer.normalizedRange(forReadingRange: block.readingRange),
               blockNorm.length > 0 {
                targetNorm = blockNorm
            } else {
                targetNorm = expandedRange(for: normalizedRange, unit: .paragraph, in: layer.normalizedText, clampingTo: scopeBounds)
            }
        }
        return buildSelection(
            normalizedRange: targetNorm,
            granularity: granularity,
            anchorLocation: anchorLoc,
            tree: tree,
            in: layer,
            documentFingerprint: documentFingerprint
        )
    }

    /// 供 UI 与单测查询某页面坐标命中的块 ID 锚点。
    public func anchorBlockID(at pagePoint: PDFPagePoint, in layer: PageTextLayer) -> String? {
        let tree = layer.layoutTree ?? TextNormalizer.buildLayoutTree(from: layer)
        guard let idx = nearestRunIndex(to: pagePoint, in: layer.originalRuns, tree: tree) else {
            return nil
        }
        return tree.location(forRunIndex: idx)?.blockID
    }

    // MARK: - Block-Scoped Drag Helpers

    private func clampedRunIndex(
        in block: LayoutBlock,
        toward point: PDFPagePoint,
        originalRuns: [OriginalTextRun]
    ) -> Int? {
        guard !block.lines.isEmpty else { return block.runIndices.first }

        // 1. 先按垂直位置选定当前块内最贴近的行（严格钳制于 block 首行..末行之间）
        let topLine = block.lines[0]
        let botLine = block.lines[block.lines.count - 1]
        let targetLine: LayoutLine
        if point.y > topLine.bounds.cgRect.maxY {
            targetLine = topLine
        } else if point.y < botLine.bounds.cgRect.minY {
            targetLine = botLine
        } else if let containing = block.lines.first(where: {
            let r = $0.bounds.cgRect
            return point.y >= r.minY - 2.0 && point.y <= r.maxY + 2.0
        }) {
            targetLine = containing
        } else {
            targetLine = block.lines.min {
                abs($0.bounds.cgRect.midY - point.y) < abs($1.bounds.cgRect.midY - point.y)
            } ?? topLine
        }

        guard let firstIdx = targetLine.runIndices.first,
              let lastIdx = targetLine.runIndices.last else {
            return block.runIndices.last
        }

        // 2. 在该行内线性按 runIndex 进度计算并钳制到行首 / 行尾（绝对不越过块水平边界）
        let firstRect = originalRuns[firstIdx].bounds.cgRect
        let lastRect = originalRuns[lastIdx].bounds.cgRect
        if point.x <= firstRect.minX {
            return firstIdx
        }
        if point.x >= lastRect.maxX {
            return lastIdx
        }

        var bestIdx = firstIdx
        var bestDist = CGFloat.greatestFiniteMagnitude
        for rIdx in targetLine.runIndices {
            let rect = originalRuns[rIdx].bounds.cgRect
            if point.x >= rect.minX && point.x <= rect.maxX {
                return rIdx
            }
            let dx = max(0, max(rect.minX - point.x, point.x - rect.maxX))
            if dx < bestDist {
                bestDist = dx
                bestIdx = rIdx
            }
        }
        return bestIdx
    }

    private func resolveSameColumnVerticalFlowRunIndex(
        in column: LayoutColumn,
        anchorBlock: LayoutBlock,
        anchorBlockIndex: Int,
        endPoint: PDFPagePoint,
        lineTolerance: CGFloat,
        originalRuns: [OriginalTextRun]
    ) -> Int? {
        // 表格单元格与页眉页脚严格闭环于单块内，不自动跨块
        guard anchorBlock.kind != .tableCell,
              anchorBlock.kind != .header,
              anchorBlock.kind != .footer else {
            return nil
        }

        let anchorRect = anchorBlock.bounds.cgRect
        let draggingDown = endPoint.y < (anchorRect.minY - lineTolerance)
        let draggingUp = endPoint.y > (anchorRect.maxY + lineTolerance)
        guard draggingDown || draggingUp else { return nil }

        func isCompatible(_ candidate: LayoutBlock) -> Bool {
            if anchorBlock.kind.isBodyProseCompatible {
                return candidate.kind.isBodyProseCompatible
            }
            return candidate.kind == anchorBlock.kind
        }

        if draggingDown {
            // 在同栏 anchorBlock 下方查找连续兼容块，遇到非兼容块（如脚注/表格）立即停止延伸
            var deepestCompatible: LayoutBlock = anchorBlock
            for bIdx in (anchorBlockIndex + 1)..<column.blocks.count {
                let candidate = column.blocks[bIdx]
                guard isCompatible(candidate) else { break }
                let cRect = candidate.bounds.cgRect
                if endPoint.y <= cRect.maxY + lineTolerance {
                    deepestCompatible = candidate
                    if endPoint.y >= cRect.minY - lineTolerance {
                        return clampedRunIndex(in: candidate, toward: endPoint, originalRuns: originalRuns)
                    }
                } else {
                    break
                }
            }
            guard deepestCompatible.id != anchorBlock.id else { return nil }
            return deepestCompatible.runIndices.last
        } else {
            var highestCompatible: LayoutBlock = anchorBlock
            for bIdx in stride(from: anchorBlockIndex - 1, through: 0, by: -1) {
                let candidate = column.blocks[bIdx]
                guard isCompatible(candidate) else { break }
                let cRect = candidate.bounds.cgRect
                if endPoint.y >= cRect.minY - lineTolerance {
                    highestCompatible = candidate
                    if endPoint.y <= cRect.maxY + lineTolerance {
                        return clampedRunIndex(in: candidate, toward: endPoint, originalRuns: originalRuns)
                    }
                } else {
                    break
                }
            }
            guard highestCompatible.id != anchorBlock.id else { return nil }
            return highestCompatible.runIndices.first
        }
    }

    private func nearestCrossBlockRunIndex(
        to point: PDFPagePoint,
        fallbackRunIdx: Int,
        in runs: [OriginalTextRun],
        tree: PageLayoutTree
    ) -> Int {
        if let direct = nearestRunIndex(to: point, in: runs, tree: tree) {
            return direct
        }
        // 若拖到跨栏空白处，按距点击点最近的块内位置就近吸附
        var bestBlock: LayoutBlock?
        var bestDist = CGFloat.greatestFiniteMagnitude
        for block in tree.allBlocks {
            let r = block.bounds.cgRect
            let dx = max(0, max(r.minX - point.x, point.x - r.maxX))
            let dy = max(0, max(r.minY - point.y, point.y - r.maxY))
            let d = hypot(dx, dy)
            if d < bestDist {
                bestDist = d
                bestBlock = block
            }
        }
        if let bestBlock, let clamped = clampedRunIndex(in: bestBlock, toward: point, originalRuns: runs) {
            return clamped
        }
        return fallbackRunIdx
    }

    // MARK: - MathSpan & Character Granularity Helpers

    private func boundarySubRange(
        in run: OriginalTextRun,
        at point: PDFPagePoint,
        granularity: SelectionGranularity,
        layer: PageTextLayer
    ) -> UTF16Range? {
        if granularity == .character {
            return characterSubRange(in: run, at: point, layer: layer)
        }
        let text = run.text
        guard text.count > 1 else {
            return layer.normalizedRange(forReadingRange: run.readingRange)
        }
        let hasInternalWhitespace = text.contains(where: { $0.isWhitespace })
        if hasInternalWhitespace {
            let rect = run.bounds.cgRect
            guard rect.width > 0.5 else {
                return layer.normalizedRange(forReadingRange: run.readingRange)
            }
            let frac = max(0.0, min(0.9999, (point.x - rect.minX) / rect.width))
            let charIdx = min(text.count - 1, max(0, Int(frac * CGFloat(text.count))))
            var strIdx = text.index(text.startIndex, offsetBy: charIdx)
            if text[strIdx].isWhitespace {
                // 若恰好落在词间空格，向就近非空字符靠拢
                if let rightNonWS = text[strIdx...].firstIndex(where: { !$0.isWhitespace }) {
                    strIdx = rightNonWS
                } else if let leftNonWS = text[..<strIdx].lastIndex(where: { !$0.isWhitespace }) {
                    strIdx = leftNonWS
                } else {
                    return characterSubRange(in: run, at: point, layer: layer)
                }
            }
            var tokenStart = strIdx
            while tokenStart > text.startIndex {
                let prev = text.index(before: tokenStart)
                if text[prev].isWhitespace { break }
                tokenStart = prev
            }
            var tokenEnd = text.index(after: strIdx)
            while tokenEnd < text.endIndex && !text[tokenEnd].isWhitespace {
                tokenEnd = text.index(after: tokenEnd)
            }
            let utf16Offset = text.utf16.distance(from: text.startIndex, to: tokenStart)
            let utf16Len = text.utf16.distance(from: tokenStart, to: tokenEnd)
            let subReading = UTF16Range(location: run.readingRange.location + utf16Offset, length: max(1, utf16Len))
            return layer.normalizedRange(forReadingRange: subReading)
                ?? layer.normalizedRange(forReadingRange: run.readingRange)
        }
        // 无空格的连续 CJK 文本串按单字精确切分；单个西文词/数字 run 保持完整不拦腰截断
        let containsCJK = text.unicodeScalars.contains { s in
            let v = s.value
            return (0x3040...0x30FF).contains(v)
                || (0x3400...0x4DBF).contains(v)
                || (0x4E00...0x9FFF).contains(v)
                || (0xAC00...0xD7AF).contains(v)
                || (0xF900...0xFAFF).contains(v)
        }
        if containsCJK {
            return characterSubRange(in: run, at: point, layer: layer)
        }
        return layer.normalizedRange(forReadingRange: run.readingRange)
    }

    private func characterSubRange(
        in run: OriginalTextRun,
        at point: PDFPagePoint,
        layer: PageTextLayer
    ) -> UTF16Range? {
        guard let normRange = layer.normalizedRange(forReadingRange: run.readingRange) else {
            return nil
        }
        let text = run.text
        guard text.count > 1 else { return normRange }
        let rect = run.bounds.cgRect
        guard rect.width > 0.5 else { return normRange }
        let frac = max(0.0, min(0.9999, (point.x - rect.minX) / rect.width))
        let charIdx = Int(frac * CGFloat(text.count))
        let strIdx = text.index(text.startIndex, offsetBy: min(text.count - 1, max(0, charIdx)))
        let clusterRange = text.rangeOfComposedCharacterSequence(at: strIdx)
        let utf16Offset = text.utf16.distance(from: text.startIndex, to: clusterRange.lowerBound)
        let utf16Len = text.utf16.distance(from: clusterRange.lowerBound, to: clusterRange.upperBound)
        let subReading = UTF16Range(location: run.readingRange.location + utf16Offset, length: max(1, utf16Len))
        return layer.normalizedRange(forReadingRange: subReading) ?? normRange
    }

    private func symbolSelectionRangeIfMathSpan(
        hitRunIndex: Int,
        hitRun: OriginalTextRun,
        at point: PDFPagePoint,
        location: LayoutRunLocation?,
        tree: PageLayoutTree,
        layer: PageTextLayer
    ) -> UTF16Range? {
        guard let location,
              let block = tree.block(at: location),
              location.lineIndexInBlock < block.lines.count else {
            return nil
        }
        let line = block.lines[location.lineIndexInBlock]
        guard let mSpan = line.mathSpans.first(where: { $0.runIndices.contains(hitRunIndex) }) else {
            return nil
        }
        // 对于上下标、Type3、缺 CMap、数学符号或短数学符号串，启用符号级精确选取而非吞并相邻基准字母
        let isSymbolLevel = mSpan.reasons.contains(.superscript)
            || mSpan.reasons.contains(.subscriptOffset)
            || mSpan.reasons.contains(.type3Font)
            || mSpan.reasons.contains(.missingCMap)
            || mSpan.reasons.contains(.mathSymbol)
            || mSpan.reasons.contains(.mathFont)
        guard isSymbolLevel else { return nil }

        if hitRun.text.count > 1 {
            // 若单个 run 内粘连了多个数学符号（如 "α+β"），按点击 X 切出命中的单个数学符号
            let containsNonAlphaOrMath = hitRun.text.unicodeScalars.contains { !CharacterSet.letters.contains($0) }
            if containsNonAlphaOrMath || mSpan.reasons.contains(.mathFont) || mSpan.reasons.contains(.type3Font) {
                return characterSubRange(in: hitRun, at: point, layer: layer)
            }
        }
        return layer.normalizedRange(forReadingRange: hitRun.readingRange)
    }

    // MARK: - Selection Construction & Context Scoping

    private func buildSelection(
        normalizedRange: UTF16Range,
        granularity: SelectionGranularity,
        anchorLocation: LayoutRunLocation?,
        tree: PageLayoutTree,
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

        let colScope = columnNormalizedBounds(for: anchorLocation, tree: tree, in: layer)
        let rawSentenceRange = expandedRange(for: normalizedRange, unit: .sentence, in: layer.normalizedText, clampingTo: colScope)
        let rawSentenceText = rawSentenceRange.substring(in: layer.normalizedText).trimmingCharacters(in: .whitespacesAndNewlines)
        let sentenceText: String
        if rawSentenceText.count > 240, let swiftTarget = normalizedRange.toSwiftRange(in: layer.normalizedText) {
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

        let blockScope: UTF16Range? = {
            guard let anchorLocation,
                  let block = tree.block(at: anchorLocation),
                  let bNorm = layer.normalizedRange(forReadingRange: block.readingRange),
                  bNorm.length > 0 else {
                return colScope
            }
            return bNorm
        }()
        let paragraphRange = expandedWindow(around: rawSentenceRange, maxChars: 600, in: layer.normalizedText, clampingTo: blockScope)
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

    private func columnNormalizedBounds(
        for location: LayoutRunLocation?,
        tree: PageLayoutTree,
        in layer: PageTextLayer
    ) -> UTF16Range? {
        guard let location,
              let col = tree.column(at: location),
              let firstBlock = col.blocks.first,
              let lastBlock = col.blocks.last else {
            return nil
        }
        // 对于表格单元格 / 侧边栏 / 脚注，直接将上下文严格限制在所在 Block 内
        if location.blockKind == .tableCell || location.blockKind == .marginalia || location.blockKind == .footnote,
           let b = tree.block(at: location) {
            return layer.normalizedRange(forReadingRange: b.readingRange)
        }
        let combinedReading = UTF16Range(
            location: firstBlock.readingRange.location,
            length: max(0, lastBlock.readingRange.upperBound - firstBlock.readingRange.location)
        )
        return layer.normalizedRange(forReadingRange: combinedReading)
    }

    private func nearestRunIndex(
        to point: PDFPagePoint,
        in runs: [OriginalTextRun],
        tree: PageLayoutTree
    ) -> Int? {
        // 1. 优先严格包含命中的词框
        var strictBestIdx: Int?
        var strictBestDist = CGFloat.greatestFiniteMagnitude
        for (idx, run) in runs.enumerated() {
            let r = run.bounds.cgRect
            if r.contains(point.cgPoint) {
                let d = hypot(r.midX - point.x, r.midY - point.y)
                if d < strictBestDist {
                    strictBestDist = d
                    strictBestIdx = idx
                }
            }
        }
        if let strictBestIdx { return strictBestIdx }

        // 2. 次选轻微容差命中（4 pt）
        var softBestIdx: Int?
        var softBestDist = CGFloat.greatestFiniteMagnitude
        var softCenterDist = CGFloat.greatestFiniteMagnitude
        for (idx, run) in runs.enumerated() {
            let r = run.bounds.cgRect
            if r.insetBy(dx: -4, dy: -4).contains(point.cgPoint) {
                let dx = max(0, max(r.minX - point.x, point.x - r.maxX))
                let dy = max(0, max(r.minY - point.y, point.y - r.maxY))
                let dist = hypot(dx, dy)
                let centerDist = hypot(r.midX - point.x, r.midY - point.y)
                if dist + 0.25 < softBestDist || (abs(dist - softBestDist) <= 0.25 && centerDist < softCenterDist) {
                    softBestDist = dist
                    softCenterDist = centerDist
                    softBestIdx = idx
                }
            }
        }
        if let softBestIdx { return softBestIdx }

        // 3. 若点击点落在某个 LayoutBlock 包围盒内部空白处（例如行尾），优先在所属块内近邻吸附
        if let containingBlock = tree.allBlocks.first(where: { $0.bounds.cgRect.insetBy(dx: -8, dy: -6).contains(point.cgPoint) }) {
            var blockBestIdx: Int?
            var blockBestDist = CGFloat.greatestFiniteMagnitude
            for idx in containingBlock.runIndices where idx < runs.count {
                let rect = runs[idx].bounds.cgRect
                let dx = max(0, max(rect.minX - point.x, point.x - rect.maxX))
                let dy = max(0, max(rect.minY - point.y, point.y - rect.maxY))
                if dy <= 18.0 && dx <= 48.0 {
                    let d = hypot(dx, dy * 2.0)
                    if d < blockBestDist {
                        blockBestDist = d
                        blockBestIdx = idx
                    }
                }
            }
            if let blockBestIdx { return blockBestIdx }
        }

        // 4. 兜底同行最近词（仅当垂直距离 <= 18 pt 且水平距离 <= 32 pt 时吸附，避免跨大空白误选）
        var bestIdx: Int?
        var bestDist = CGFloat.greatestFiniteMagnitude
        for (idx, run) in runs.enumerated() {
            let rect = run.bounds.cgRect
            let dx = max(0, max(rect.minX - point.x, point.x - rect.maxX))
            let dy = max(0, max(rect.minY - point.y, point.y - rect.maxY))
            if dy <= 18.0 && dx <= 32.0 {
                let d = hypot(dx, dy * 2.0)
                if d < bestDist {
                    bestDist = d
                    bestIdx = idx
                }
            }
        }
        return bestIdx
    }

    private func expandedRange(
        for baseRange: UTF16Range,
        unit: NLTokenUnit,
        in text: String,
        clampingTo scopeRange: UTF16Range? = nil
    ) -> UTF16Range {
        guard let swiftRange = baseRange.toSwiftRange(in: text) else {
            return baseRange
        }
        let searchRange: Range<String.Index>
        if let scopeRange,
           scopeRange.length > 0,
           let scopeSwift = scopeRange.toSwiftRange(in: text),
           scopeSwift.lowerBound <= swiftRange.lowerBound,
           scopeSwift.upperBound >= swiftRange.upperBound {
            searchRange = scopeSwift
        } else {
            searchRange = text.startIndex..<text.endIndex
        }

        let tokenizer = NLTokenizer(unit: unit)
        tokenizer.string = text

        var combinedLower = swiftRange.lowerBound
        var combinedUpper = swiftRange.upperBound

        tokenizer.enumerateTokens(in: searchRange) { tokenRange, _ in
            if tokenRange.overlaps(swiftRange) {
                if tokenRange.lowerBound < combinedLower { combinedLower = tokenRange.lowerBound }
                if tokenRange.upperBound > combinedUpper { combinedUpper = tokenRange.upperBound }
            }
            return tokenRange.lowerBound < swiftRange.upperBound
        }

        if combinedLower < searchRange.lowerBound { combinedLower = searchRange.lowerBound }
        if combinedUpper > searchRange.upperBound { combinedUpper = searchRange.upperBound }
        return UTF16Range.fromSwiftRange(combinedLower..<combinedUpper, in: text)
    }

    private func expandedPhraseRange(
        around baseRange: UTF16Range,
        in text: String,
        clampingTo scopeRange: UTF16Range? = nil
    ) -> UTF16Range {
        let sentenceRange = expandedRange(for: baseRange, unit: .sentence, in: text, clampingTo: scopeRange)
        let wordRange = expandedRange(for: baseRange, unit: .word, in: text, clampingTo: scopeRange)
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

    private func expandedWindow(
        around sentenceRange: UTF16Range,
        maxChars: Int,
        in text: String,
        clampingTo scopeRange: UTF16Range? = nil
    ) -> UTF16Range {
        let total = text.utf16.count
        guard total > 0 else { return sentenceRange }
        let extra = max(0, (maxChars - sentenceRange.length) / 2)
        let minBound = scopeRange?.location ?? 0
        let maxBound = min(total, scopeRange?.upperBound ?? total)
        let rawStart = max(minBound, sentenceRange.location - extra)
        let rawEnd = min(maxBound, max(rawStart, sentenceRange.upperBound + extra))
        let candidate = UTF16Range(location: rawStart, length: max(0, rawEnd - rawStart))
        if let aligned = candidate.toSwiftRange(in: text) {
            return UTF16Range.fromSwiftRange(aligned, in: text)
        }
        return sentenceRange
    }
}
