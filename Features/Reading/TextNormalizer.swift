import CoreGraphics
import Foundation

/// 原始几何片段输入（未做跨栏排序前）。
public struct RawTextFragment: Hashable, Sendable {
    public let pageIndex: Int
    public let text: String
    public let bounds: PDFPageRect
    public let followedByWhitespaceInSource: Bool
    public let style: TextFragmentStyleMetadata?

    public init(
        pageIndex: Int,
        text: String,
        bounds: PDFPageRect,
        followedByWhitespaceInSource: Bool = false,
        style: TextFragmentStyleMetadata? = nil
    ) {
        self.pageIndex = pageIndex
        self.text = text
        self.bounds = bounds
        self.followedByWhitespaceInSource = followedByWhitespaceInSource
        self.style = style
    }
}

/// 负责视觉行聚类、2D 版面树构建（Region -> Column -> Block -> Line -> Span/MathSpan）、
/// 阅读顺序恢复以及 Reading -> Normalized 双向偏移表构造。
public enum TextNormalizer {

    // MARK: - Public Entry Points

    /// 将同一页上无序、分栏或表格多列的原始片段恢复为符合阅读习惯的视觉行列表（支持通栏分隔带 + 图形隔断 + 多栏自动识别）。
    public static func restoreReadingLines(
        from fragments: [RawTextFragment],
        pageWidth: CGFloat,
        graphicBarriers: [LayoutGraphicBarrier] = []
    ) -> [[RawTextFragment]] {
        restoreReadingLinesWithColumnCount(from: fragments, pageWidth: pageWidth, graphicBarriers: graphicBarriers).lines
    }

    /// 恢复阅读行序并返回检测到的最大并发栏数（供 `PageExtractionMetadata.columnCount` 记录）。
    public static func restoreReadingLinesWithColumnCount(
        from fragments: [RawTextFragment],
        pageWidth: CGFloat,
        graphicBarriers: [LayoutGraphicBarrier] = []
    ) -> (lines: [[RawTextFragment]], columnCount: Int) {
        let plan = buildLayoutPlan(
            pageIndex: fragments.first?.pageIndex ?? 0,
            fragments: fragments,
            graphicBarriers: graphicBarriers,
            pageWidth: pageWidth,
            pageHeight: max(792.0, (fragments.map { $0.bounds.y + $0.bounds.height }.max() ?? 792.0))
        )
        let lines = plan.regions.flatMap { region in
            region.columns.flatMap { col in
                col.blocks.flatMap { block in
                    block.lines.map { $0.fragments.map(\.frag) }
                }
            }
        }
        return (lines, plan.maxBodyColumnCount)
    }

    /// 独立快速构建确定性 2D Layout Tree（含耗时统计，目标 `<= 8ms/页`）。
    public static func buildLayoutTree(
        pageIndex: Int,
        fragments: [RawTextFragment],
        graphicBarriers: [LayoutGraphicBarrier] = [],
        pageWidth: CGFloat,
        pageHeight: CGFloat = 792.0
    ) -> PageLayoutTree {
        let layer = buildPageTextLayer(
            pageIndex: pageIndex,
            sourceKind: .nativePDF,
            fragments: fragments,
            pageWidth: pageWidth,
            graphicBarriers: graphicBarriers,
            pageHeight: pageHeight
        )
        return layer.layoutTree ?? PageLayoutTree(
            pageIndex: pageIndex,
            pageWidth: pageWidth,
            pageHeight: pageHeight,
            regions: [],
            graphicBarriers: graphicBarriers,
            bodyFontSize: 11.0,
            regularLeading: 14.0,
            buildDurationMs: 0,
            runLocations: []
        )
    }

    /// 为纯手工构造、尚未携带 `layoutTree` 的 `PageTextLayer` 延迟重建轻量 2D Layout Tree（保证兼容既有测试）。
    public static func buildLayoutTree(
        from layer: PageTextLayer,
        pageWidth: CGFloat? = nil,
        pageHeight: CGFloat? = nil
    ) -> PageLayoutTree {
        if let existing = layer.layoutTree {
            return existing
        }
        let t0 = CFAbsoluteTimeGetCurrent()
        let maxRunX = layer.originalRuns.map { $0.bounds.x + $0.bounds.width }.max() ?? 612.0
        let maxRunY = layer.originalRuns.map { $0.bounds.y + $0.bounds.height }.max() ?? 792.0
        let resolvedW = max(pageWidth ?? 612.0, maxRunX + 24.0)
        let resolvedH = max(pageHeight ?? 792.0, maxRunY + 24.0)

        guard !layer.originalRuns.isEmpty else {
            return PageLayoutTree(
                pageIndex: layer.pageIndex,
                pageWidth: resolvedW,
                pageHeight: resolvedH,
                regions: [],
                graphicBarriers: [],
                bodyFontSize: 11.0,
                regularLeading: 14.0,
                buildDurationMs: (CFAbsoluteTimeGetCurrent() - t0) * 1000.0,
                runLocations: []
            )
        }

        // 保持 originalRuns 既定索引顺序，按几何行聚类 + 垂直间距分块，确保 runIndex 完全一一对应
        var linesOfIndices: [[Int]] = []
        var lineMidSums: [CGFloat] = []
        for idx in layer.originalRuns.indices {
            let run = layer.originalRuns[idx]
            let r = run.bounds.cgRect
            if let last = linesOfIndices.last, !last.isEmpty {
                let avgMidY = lineMidSums[linesOfIndices.count - 1] / CGFloat(last.count)
                let minH = min(layer.originalRuns[last[0]].bounds.height, r.height)
                let tol = max(5.0, min(14.0, minH * 0.65))
                let prevLastX = layer.originalRuns[last[last.count - 1]].bounds.x
                // 若 Y 落在同行容差内且保持从左向右行内阅读流，归入同一行
                if abs(r.midY - avgMidY) <= tol && r.minX >= prevLastX - minH {
                    linesOfIndices[linesOfIndices.count - 1].append(idx)
                    lineMidSums[linesOfIndices.count - 1] += r.midY
                    continue
                }
            }
            linesOfIndices.append([idx])
            lineMidSums.append(r.midY)
        }

        let heights = layer.originalRuns.map(\.bounds.height).filter { $0 > 1.0 }.sorted()
        let bodyFS = heights.isEmpty ? 11.0 : heights[heights.count / 2]
        let regLeading = bodyFS * 1.3

        var blockGroups: [[[Int]]] = []
        var curBlock: [[Int]] = []
        for lineIndices in linesOfIndices {
            if let prevLine = curBlock.last,
               let pFirst = prevLine.first,
               let cFirst = lineIndices.first {
                let pRect = layer.originalRuns[pFirst].bounds.cgRect
                let cRect = layer.originalRuns[cFirst].bounds.cgRect
                let dy = pRect.midY - cRect.midY
                let xJump = abs(cRect.minX - pRect.minX)
                if dy > regLeading * 1.55 || dy < -bodyFS || xJump > resolvedW * 0.32 {
                    blockGroups.append(curBlock)
                    curBlock = [lineIndices]
                    continue
                }
            }
            curBlock.append(lineIndices)
        }
        if !curBlock.isEmpty { blockGroups.append(curBlock) }

        var blocks: [LayoutBlock] = []
        var runLocations = [LayoutRunLocation](
            repeating: LayoutRunLocation(
                globalRunIndex: 0, regionIndex: 0, columnIndex: 0, blockIndexInColumn: 0,
                lineIndexInBlock: 0, runIndexInLine: 0, blockID: "",
                blockKind: .paragraph, regionKind: .body, isMathSpan: false
            ),
            count: layer.originalRuns.count
        )
        var pageLineCounter = 0

        for (bIdx, bLines) in blockGroups.enumerated() {
            let blockID = "p\(layer.pageIndex)_r0_c0_b\(bIdx)"
            var layoutLines: [LayoutLine] = []
            var blockBounds = CGRect.null
            var blockRunIndices: [Int] = []

            for (lIdx, runIdxList) in bLines.enumerated() {
                var lineBounds = CGRect.null
                var spans: [LayoutSpan] = []
                for (rPos, globalIdx) in runIdxList.enumerated() {
                    let run = layer.originalRuns[globalIdx]
                    let r = run.bounds.cgRect
                    lineBounds = lineBounds.isNull ? r : lineBounds.union(r)
                    let isMath = containsMathOperatorSymbol(run.text)
                    let mSpan: MathSpan? = isMath ? MathSpan(
                        id: "\(blockID)_l\(lIdx)_m\(rPos)",
                        text: run.text,
                        bounds: run.bounds,
                        readingRange: run.readingRange,
                        reasons: [.mathSymbol],
                        runIndices: [globalIdx]
                    ) : nil
                    spans.append(LayoutSpan(
                        id: "\(blockID)_l\(lIdx)_s\(rPos)",
                        text: run.text,
                        bounds: run.bounds,
                        readingRange: run.readingRange,
                        runIndices: [globalIdx],
                        fontSize: max(6.0, r.height),
                        isMath: isMath,
                        mathSpan: mSpan
                    ))
                    runLocations[globalIdx] = LayoutRunLocation(
                        globalRunIndex: globalIdx,
                        regionIndex: 0,
                        columnIndex: 0,
                        blockIndexInColumn: bIdx,
                        lineIndexInBlock: lIdx,
                        runIndexInLine: rPos,
                        blockID: blockID,
                        blockKind: .paragraph,
                        regionKind: .body,
                        isMathSpan: isMath
                    )
                }
                blockRunIndices.append(contentsOf: runIdxList)
                let firstRange = layer.originalRuns[runIdxList[0]].readingRange
                let lastRange = layer.originalRuns[runIdxList[runIdxList.count - 1]].readingRange
                let lineRange = UTF16Range(
                    location: firstRange.location,
                    length: max(0, lastRange.upperBound - firstRange.location)
                )
                if !lineBounds.isNull {
                    blockBounds = blockBounds.isNull ? lineBounds : blockBounds.union(lineBounds)
                }
                layoutLines.append(LayoutLine(
                    id: "\(blockID)_l\(lIdx)",
                    blockLineIndex: lIdx,
                    pageLineIndex: pageLineCounter,
                    bounds: PDFPageRect(lineBounds.isNull ? .zero : lineBounds),
                    readingRange: lineRange,
                    runIndices: runIdxList,
                    spans: spans,
                    dominantFontSize: bodyFS,
                    baselineY: lineBounds.isNull ? 0 : lineBounds.minY
                ))
                pageLineCounter += 1
            }

            let firstRun = layer.originalRuns[blockRunIndices[0]]
            let lastRun = layer.originalRuns[blockRunIndices[blockRunIndices.count - 1]]
            let blockRange = UTF16Range(
                location: firstRun.readingRange.location,
                length: max(0, lastRun.readingRange.upperBound - firstRun.readingRange.location)
            )
            blocks.append(LayoutBlock(
                id: blockID,
                kind: .paragraph,
                bounds: PDFPageRect(blockBounds.isNull ? .zero : blockBounds),
                lines: layoutLines,
                readingRange: blockRange,
                runIndices: blockRunIndices,
                dominantFontSize: bodyFS
            ))
        }

        let colBounds = blocks.map(\.bounds.cgRect).reduce(CGRect.null) { $0.isNull ? $1 : $0.union($1) }
        let col = LayoutColumn(
            id: "p\(layer.pageIndex)_r0_c0",
            columnIndex: 0,
            bounds: PDFPageRect(colBounds.isNull ? .zero : colBounds),
            blocks: blocks
        )
        let region = LayoutRegion(
            id: "p\(layer.pageIndex)_r0",
            kind: .body,
            bounds: col.bounds,
            columns: [col],
            graphicBarriers: []
        )
        let elapsedMs = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
        return PageLayoutTree(
            pageIndex: layer.pageIndex,
            pageWidth: resolvedW,
            pageHeight: resolvedH,
            regions: [region],
            graphicBarriers: [],
            bodyFontSize: bodyFS,
            regularLeading: regLeading,
            buildDurationMs: elapsedMs,
            runLocations: runLocations
        )
    }

    /// 构造完整的三层文本映射快照（Original / Reading / Normalized）与 2D 排版树。
    public static func buildPageTextLayer(
        pageIndex: Int,
        sourceKind: TextExtractionSource,
        fragments: [RawTextFragment],
        pageWidth: CGFloat,
        extractionMetadata: PageExtractionMetadata? = nil,
        graphicBarriers: [LayoutGraphicBarrier] = [],
        pageHeight: CGFloat = 792.0
    ) -> PageTextLayer {
        let tStart = CFAbsoluteTimeGetCurrent()
        let resolvedPageH = max(pageHeight, (fragments.map { $0.bounds.y + $0.bounds.height }.max() ?? 792.0))
        let plan = buildLayoutPlan(
            pageIndex: pageIndex,
            fragments: fragments,
            graphicBarriers: graphicBarriers,
            pageWidth: pageWidth,
            pageHeight: resolvedPageH
        )

        var readingText = ""
        var originalRuns: [OriginalTextRun] = []
        originalRuns.reserveCapacity(fragments.count)

        struct EmittedLineRecord {
            let text: String
            let readingRange: UTF16Range
            let blockID: String
        }
        var lineRecords: [EmittedLineRecord] = []
        var runLocations: [LayoutRunLocation] = []
        runLocations.reserveCapacity(fragments.count)

        var builtRegions: [LayoutRegion] = []
        builtRegions.reserveCapacity(plan.regions.count)
        var pageLineIndexCounter = 0

        for (rIdx, rPlan) in plan.regions.enumerated() {
            var builtColumns: [LayoutColumn] = []
            builtColumns.reserveCapacity(rPlan.columns.count)
            var regionBounds = CGRect.null

            for (cIdx, cPlan) in rPlan.columns.enumerated() {
                var builtBlocks: [LayoutBlock] = []
                builtBlocks.reserveCapacity(cPlan.blocks.count)
                var colBounds = CGRect.null

                for (bIdx, bPlan) in cPlan.blocks.enumerated() {
                    let blockID = "p\(pageIndex)_r\(rIdx)_c\(cIdx)_b\(bIdx)"
                    var builtLines: [LayoutLine] = []
                    builtLines.reserveCapacity(bPlan.lines.count)
                    var blockBounds = CGRect.null
                    var blockRunIndices: [Int] = []

                    for (lIdx, lPlan) in bPlan.lines.enumerated() {
                        if !readingText.isEmpty {
                            readingText.append("\n")
                        }
                        let lineStartUTF16 = readingText.utf16.count
                        var previousFrag: RawTextFragment?
                        var lineBounds = CGRect.null
                        var lineRunIndices: [Int] = []
                        var lineSpans: [LayoutSpan] = []

                        struct EmittedFragInfo {
                            let fragInfo: FragInfo
                            let globalRunIdx: Int
                            let readingRange: UTF16Range
                            let mathReasons: [MathSpanReason]
                        }
                        var emittedLineFrags: [EmittedFragInfo] = []
                        emittedLineFrags.reserveCapacity(lPlan.fragments.count)

                        let mainFS = lPlan.mainFontSize
                        let mainMidY = lPlan.mainMidY

                        for fInfo in lPlan.fragments {
                            let frag = fInfo.frag
                            let cleanedFrag = frag.text.trimmingCharacters(in: .newlines)
                            guard !cleanedFrag.isEmpty else { continue }

                            if let prev = previousFrag {
                                let previousEndX = prev.bounds.x + prev.bounds.width
                                let gap = frag.bounds.x - previousEndX
                                let avgCharW = max(2.0, frag.bounds.width / CGFloat(max(1, cleanedFrag.count)))
                                let refH = max(6.0, min(prev.bounds.height, frag.bounds.height))
                                let isTightPunct = isGluedPunctuationPair(prev: prev.text, next: cleanedFrag)
                                let spaceThreshold = isTightPunct
                                    ? max(1.8, refH * 0.28)
                                    : max(0.85, min(avgCharW * 0.22, refH * 0.145))
                                let needsSpace = prev.followedByWhitespaceInSource || (gap > spaceThreshold)
                                if needsSpace && !readingText.hasSuffix(" ") && !cleanedFrag.hasPrefix(" ") {
                                    readingText.append(" ")
                                }
                            }

                            let runStartUTF16 = readingText.utf16.count
                            readingText.append(cleanedFrag)
                            let runLenUTF16 = readingText.utf16.count - runStartUTF16
                            let runReadingRange = UTF16Range(location: runStartUTF16, length: runLenUTF16)

                            let globalRunIdx = originalRuns.count
                            originalRuns.append(
                                OriginalTextRun(
                                    pageIndex: pageIndex,
                                    text: cleanedFrag,
                                    bounds: frag.bounds,
                                    readingRange: runReadingRange
                                )
                            )

                            let mathReasons = evaluateMathReasons(
                                for: fInfo,
                                cleanedText: cleanedFrag,
                                lineMainFontSize: mainFS,
                                lineMainMidY: mainMidY
                            )
                            let isMath = !mathReasons.isEmpty
                            let runIndexInLine = lineRunIndices.count
                            lineRunIndices.append(globalRunIdx)
                            blockRunIndices.append(globalRunIdx)

                            runLocations.append(
                                LayoutRunLocation(
                                    globalRunIndex: globalRunIdx,
                                    regionIndex: rIdx,
                                    columnIndex: cIdx,
                                    blockIndexInColumn: bIdx,
                                    lineIndexInBlock: lIdx,
                                    runIndexInLine: runIndexInLine,
                                    blockID: blockID,
                                    blockKind: bPlan.kind,
                                    regionKind: rPlan.kind,
                                    isMathSpan: isMath
                                )
                            )

                            emittedLineFrags.append(
                                EmittedFragInfo(
                                    fragInfo: fInfo,
                                    globalRunIdx: globalRunIdx,
                                    readingRange: runReadingRange,
                                    mathReasons: mathReasons
                                )
                            )

                            let rRect = frag.bounds.cgRect
                            lineBounds = lineBounds.isNull ? rRect : lineBounds.union(rRect)
                            previousFrag = frag
                        }

                        guard !lineRunIndices.isEmpty else { continue }

                        // 构建行内 LayoutSpan / MathSpan（数学/Type3/缺CMap/上下标按符号或独立片段标记，常规文本按样式合并）
                        var spanIdx = 0
                        var eIdx = 0
                        while eIdx < emittedLineFrags.count {
                            let item = emittedLineFrags[eIdx]
                            if !item.mathReasons.isEmpty {
                                let spanID = "\(blockID)_l\(lIdx)_s\(spanIdx)"
                                let mathID = "\(blockID)_l\(lIdx)_m\(spanIdx)"
                                let mSpan = MathSpan(
                                    id: mathID,
                                    text: item.fragInfo.frag.text,
                                    bounds: item.fragInfo.frag.bounds,
                                    readingRange: item.readingRange,
                                    reasons: item.mathReasons,
                                    fontName: item.fragInfo.frag.style?.fontName,
                                    baselineOffset: item.fragInfo.frag.style?.textRise ?? (item.fragInfo.midY - mainMidY),
                                    runIndices: [item.globalRunIdx]
                                )
                                lineSpans.append(LayoutSpan(
                                    id: spanID,
                                    text: item.fragInfo.frag.text,
                                    bounds: item.fragInfo.frag.bounds,
                                    readingRange: item.readingRange,
                                    runIndices: [item.globalRunIdx],
                                    fontName: item.fragInfo.frag.style?.fontName,
                                    fontSize: item.fragInfo.fontSize,
                                    isMath: true,
                                    mathSpan: mSpan
                                ))
                                spanIdx += 1
                                eIdx += 1
                            } else {
                                // 合并连续常规非数学文本片段为同一 LayoutSpan
                                let startItem = item
                                var mergedText = item.fragInfo.frag.text
                                var mergedRect = item.fragInfo.frag.bounds.cgRect
                                var mergedRunIndices = [item.globalRunIdx]
                                let startLoc = item.readingRange.location
                                var endLoc = item.readingRange.upperBound
                                let fontName = item.fragInfo.frag.style?.fontName
                                let fontSize = item.fragInfo.fontSize

                                var j = eIdx + 1
                                while j < emittedLineFrags.count {
                                    let nextItem = emittedLineFrags[j]
                                    guard nextItem.mathReasons.isEmpty else { break }
                                    let sameStyle = (nextItem.fragInfo.frag.style?.fontName == fontName)
                                        && abs(nextItem.fragInfo.fontSize - fontSize) <= 0.8
                                    guard sameStyle else { break }
                                    if nextItem.readingRange.location > endLoc {
                                        mergedText.append(" ")
                                    }
                                    mergedText.append(nextItem.fragInfo.frag.text)
                                    mergedRect = mergedRect.union(nextItem.fragInfo.frag.bounds.cgRect)
                                    mergedRunIndices.append(nextItem.globalRunIdx)
                                    endLoc = nextItem.readingRange.upperBound
                                    j += 1
                                }

                                _ = startItem
                                lineSpans.append(LayoutSpan(
                                    id: "\(blockID)_l\(lIdx)_s\(spanIdx)",
                                    text: mergedText,
                                    bounds: PDFPageRect(mergedRect),
                                    readingRange: UTF16Range(location: startLoc, length: max(0, endLoc - startLoc)),
                                    runIndices: mergedRunIndices,
                                    fontName: fontName,
                                    fontSize: fontSize,
                                    isMath: false,
                                    mathSpan: nil
                                ))
                                spanIdx += 1
                                eIdx = j
                            }
                        }

                        let lineEndUTF16 = readingText.utf16.count
                        let lineSlice = UTF16Range(location: lineStartUTF16, length: max(0, lineEndUTF16 - lineStartUTF16))
                        lineRecords.append(EmittedLineRecord(
                            text: lineSlice.substring(in: readingText),
                            readingRange: lineSlice,
                            blockID: blockID
                        ))

                        let finalLineRect = lineBounds.isNull ? .zero : lineBounds
                        if !finalLineRect.isEmpty {
                            blockBounds = blockBounds.isNull ? finalLineRect : blockBounds.union(finalLineRect)
                        }

                        builtLines.append(LayoutLine(
                            id: "\(blockID)_l\(lIdx)",
                            blockLineIndex: lIdx,
                            pageLineIndex: pageLineIndexCounter,
                            bounds: PDFPageRect(finalLineRect),
                            readingRange: lineSlice,
                            runIndices: lineRunIndices,
                            spans: lineSpans,
                            dominantFontSize: lPlan.dominantFontSize,
                            baselineY: finalLineRect.minY
                        ))
                        pageLineIndexCounter += 1
                    }

                    guard !builtLines.isEmpty, let firstRunIdx = blockRunIndices.first, let lastRunIdx = blockRunIndices.last else {
                        continue
                    }
                    let firstRange = originalRuns[firstRunIdx].readingRange
                    let lastRange = originalRuns[lastRunIdx].readingRange
                    let blockRange = UTF16Range(
                        location: firstRange.location,
                        length: max(0, lastRange.upperBound - firstRange.location)
                    )
                    let finalBlockRect = blockBounds.isNull ? .zero : blockBounds
                    if !finalBlockRect.isEmpty {
                        colBounds = colBounds.isNull ? finalBlockRect : colBounds.union(finalBlockRect)
                    }
                    builtBlocks.append(LayoutBlock(
                        id: blockID,
                        kind: bPlan.kind,
                        bounds: PDFPageRect(finalBlockRect),
                        lines: builtLines,
                        readingRange: blockRange,
                        runIndices: blockRunIndices,
                        dominantFontSize: bPlan.dominantFontSize,
                        dominantFontName: bPlan.dominantFontName
                    ))
                }

                guard !builtBlocks.isEmpty else { continue }
                let finalColRect = colBounds.isNull ? .zero : colBounds
                if !finalColRect.isEmpty {
                    regionBounds = regionBounds.isNull ? finalColRect : regionBounds.union(finalColRect)
                }
                builtColumns.append(LayoutColumn(
                    id: "p\(pageIndex)_r\(rIdx)_c\(cIdx)",
                    columnIndex: cIdx,
                    bounds: PDFPageRect(finalColRect),
                    blocks: builtBlocks
                ))
            }

            guard !builtColumns.isEmpty else { continue }
            let finalRegionRect = regionBounds.isNull ? .zero : regionBounds
            builtRegions.append(LayoutRegion(
                id: "p\(pageIndex)_r\(rIdx)",
                kind: rPlan.kind,
                bounds: PDFPageRect(finalRegionRect),
                columns: builtColumns,
                graphicBarriers: rPlan.graphicBarriers
            ))
        }

        // 从 ReadingText 生成 NormalizedText，并保留严格区间映射（禁止跨 Block 误合并连字符）
        var normalizedText = ""
        var mappingEntries: [NormalizedMappingEntry] = []

        var i = 0
        while i < lineRecords.count {
            let current = lineRecords[i]

            let isHyphenBreak: Bool = {
                guard i + 1 < lineRecords.count else { return false }
                guard current.blockID == lineRecords[i + 1].blockID else { return false }
                return shouldJoinHyphenated(currentLine: current.text, nextLine: lineRecords[i + 1].text)
            }()

            if isHyphenBreak {
                let next = lineRecords[i + 1]
                let currentText = current.text
                let trimmedEndLen = trimmedTrailingWhitespaceUTF16Length(in: currentText)
                let lastWordStartOffset = lastTokenStartUTF16Offset(in: currentText, endOffset: trimmedEndLen)
                let prefixText = UTF16Range(location: 0, length: lastWordStartOffset).substring(in: currentText)

                if !prefixText.isEmpty {
                    appendCollapsed(
                        rawText: prefixText,
                        readingStart: current.readingRange.location,
                        normalizedText: &normalizedText,
                        mappingEntries: &mappingEntries
                    )
                }

                let currentTailLen = trimmedEndLen - lastWordStartOffset
                let currentTailWithoutHyphen = UTF16Range(
                    location: lastWordStartOffset,
                    length: max(0, currentTailLen - 1)
                ).substring(in: currentText)

                let nextLeadOffset = leadingWhitespaceUTF16Offset(in: next.text)
                let nextFirstWordEndOffset = firstTokenEndUTF16Offset(in: next.text, startOffset: nextLeadOffset)
                let nextHead = UTF16Range(
                    location: nextLeadOffset,
                    length: max(0, nextFirstWordEndOffset - nextLeadOffset)
                ).substring(in: next.text)
                let joinedWord = currentTailWithoutHyphen + nextHead

                let normStart = normalizedText.utf16.count
                normalizedText.append(joinedWord)
                let normLen = normalizedText.utf16.count - normStart

                let readingJoinStart = current.readingRange.location + lastWordStartOffset
                let readingJoinEnd = next.readingRange.location + nextFirstWordEndOffset
                mappingEntries.append(
                    NormalizedMappingEntry(
                        normalizedRange: UTF16Range(location: normStart, length: normLen),
                        readingRange: UTF16Range(location: readingJoinStart, length: max(0, readingJoinEnd - readingJoinStart)),
                        isHyphenJoin: true
                    )
                )

                let nextRemainder = UTF16Range(
                    location: nextFirstWordEndOffset,
                    length: max(0, next.text.utf16.count - nextFirstWordEndOffset)
                ).substring(in: next.text)

                if !nextRemainder.isEmpty {
                    appendCollapsed(
                        rawText: nextRemainder,
                        readingStart: next.readingRange.location + nextFirstWordEndOffset,
                        normalizedText: &normalizedText,
                        mappingEntries: &mappingEntries
                    )
                }

                if i + 2 < lineRecords.count {
                    let spaceStart = normalizedText.utf16.count
                    normalizedText.append(" ")
                    mappingEntries.append(
                        NormalizedMappingEntry(
                            normalizedRange: UTF16Range(location: spaceStart, length: 1),
                            readingRange: UTF16Range(location: next.readingRange.upperBound, length: 1),
                            isHyphenJoin: true
                        )
                    )
                }
                i += 2
                continue
            }

            appendCollapsed(
                rawText: current.text,
                readingStart: current.readingRange.location,
                normalizedText: &normalizedText,
                mappingEntries: &mappingEntries
            )

            if i + 1 < lineRecords.count {
                let spaceStart = normalizedText.utf16.count
                normalizedText.append(" ")
                mappingEntries.append(
                    NormalizedMappingEntry(
                        normalizedRange: UTF16Range(location: spaceStart, length: 1),
                        readingRange: UTF16Range(location: current.readingRange.upperBound, length: 1),
                        isHyphenJoin: true
                    )
                )
            }
            i += 1
        }

        let buildMs = (CFAbsoluteTimeGetCurrent() - tStart) * 1000.0
        let layoutTree = PageLayoutTree(
            pageIndex: pageIndex,
            pageWidth: pageWidth,
            pageHeight: resolvedPageH,
            regions: builtRegions,
            graphicBarriers: graphicBarriers,
            bodyFontSize: plan.bodyFontSize,
            regularLeading: plan.regularLeading,
            buildDurationMs: buildMs,
            runLocations: runLocations
        )

        let resolvedMetadata: PageExtractionMetadata
        if let meta = extractionMetadata {
            resolvedMetadata = PageExtractionMetadata(
                engineUsed: meta.engineUsed,
                columnCount: max(meta.columnCount, plan.maxBodyColumnCount),
                usedSecondaryFallback: meta.usedSecondaryFallback,
                visualGapSplitCount: meta.visualGapSplitCount,
                graphicBarrierCount: max(meta.graphicBarrierCount, graphicBarriers.count),
                layoutBuildMs: buildMs
            )
        } else {
            resolvedMetadata = PageExtractionMetadata(
                engineUsed: sourceKind == .visionOCR ? "vision_ocr" : "content_stream",
                columnCount: plan.maxBodyColumnCount,
                usedSecondaryFallback: false,
                visualGapSplitCount: 0,
                graphicBarrierCount: graphicBarriers.count,
                layoutBuildMs: buildMs
            )
        }

        return PageTextLayer(
            pageIndex: pageIndex,
            sourceKind: sourceKind,
            originalRuns: originalRuns,
            readingText: readingText,
            normalizedText: normalizedText,
            mappingEntries: mappingEntries,
            extractionMetadata: resolvedMetadata,
            layoutTree: layoutTree
        )
    }

    // MARK: - 2D Layout Planning Engine

    private struct FragInfo {
        let frag: RawTextFragment
        let minX: CGFloat
        let maxX: CGFloat
        let minY: CGFloat
        let maxY: CGFloat
        let midX: CGFloat
        let midY: CGFloat
        let width: CGFloat
        let height: CGFloat
        let fontSize: CGFloat
        let charCount: Int
        let isBold: Bool
        let isMathOrSpecial: Bool
    }

    private struct CohesiveSpan {
        let minX: CGFloat
        let maxX: CGFloat
    }

    private struct PhysicalLine {
        let fragments: [FragInfo]
        let minX: CGFloat
        let maxX: CGFloat
        let minY: CGFloat
        let maxY: CGFloat
        let midY: CGFloat
        let dominantFontSize: CGFloat
        let mainFontSize: CGFloat
        let mainMidY: CGFloat
        let dominantFontName: String?
        let isWholeLineBold: Bool
        let charCount: Int
        var spans: [CohesiveSpan] = []
    }

    private struct BlockPlan {
        let kind: LayoutBlockKind
        let lines: [PhysicalLine]
        let dominantFontSize: CGFloat
        let dominantFontName: String?
    }

    private struct ColumnPlan {
        let blocks: [BlockPlan]
        let minX: CGFloat
        let maxX: CGFloat
        let minY: CGFloat
        let maxY: CGFloat
    }

    private struct RegionPlan {
        let kind: LayoutRegionKind
        let columns: [ColumnPlan]
        let graphicBarriers: [LayoutGraphicBarrier]
    }

    private struct LayoutPlan {
        let regions: [RegionPlan]
        let bodyFontSize: CGFloat
        let regularLeading: CGFloat
        let maxBodyColumnCount: Int
    }

    private static func buildLayoutPlan(
        pageIndex: Int,
        fragments: [RawTextFragment],
        graphicBarriers: [LayoutGraphicBarrier],
        pageWidth: CGFloat,
        pageHeight: CGFloat
    ) -> LayoutPlan {
        _ = pageIndex
        var allInfos: [FragInfo] = []
        allInfos.reserveCapacity(fragments.count)
        for frag in fragments {
            if frag.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { continue }
            let r = frag.bounds.cgRect
            let fs = (frag.style?.fontSize ?? 0) > 0.5 ? frag.style!.fontSize : max(5.0, min(42.0, r.height))
            let isSpecial = (frag.style?.isMathFont ?? false)
                || (frag.style?.isType3Font ?? false)
                || (frag.style?.hasMissingCMap ?? false)
                || abs(frag.style?.textRise ?? 0) > 0.5
                || containsMathOperatorSymbol(frag.text)
            allInfos.append(FragInfo(
                frag: frag,
                minX: r.minX,
                maxX: r.maxX,
                minY: r.minY,
                maxY: r.maxY,
                midX: r.midX,
                midY: r.midY,
                width: r.width,
                height: r.height,
                fontSize: fs,
                charCount: frag.text.count,
                isBold: frag.style?.isBold ?? false,
                isMathOrSpecial: isSpecial
            ))
        }

        guard !allInfos.isEmpty else {
            return LayoutPlan(regions: [], bodyFontSize: 11.0, regularLeading: 14.0, maxBodyColumnCount: 1)
        }

        // 1. 分离极窄竖向旋转边距标签，防止破坏主版心 X 投影
        var verticalMarginLabels: [FragInfo] = []
        var mainInfos: [FragInfo] = []
        mainInfos.reserveCapacity(allInfos.count)
        for info in allInfos {
            let isVertLabel = info.height > max(26.0, info.width * 2.5)
                && (info.midX < pageWidth * 0.08 || info.midX > pageWidth * 0.92)
            if isVertLabel {
                verticalMarginLabels.append(info)
            } else {
                mainInfos.append(info)
            }
        }
        guard !mainInfos.isEmpty else {
            let vertLines = clusterPhysicalLines(verticalMarginLabels, verticalBarriers: [], wordSpanGapThreshold: 12.0)
            let b = BlockPlan(kind: .marginalia, lines: vertLines, dominantFontSize: 10.0, dominantFontName: nil)
            let c = ColumnPlan(blocks: [b], minX: 0, maxX: pageWidth, minY: 0, maxY: pageHeight)
            return LayoutPlan(
                regions: [RegionPlan(kind: .marginalia, columns: [c], graphicBarriers: [])],
                bodyFontSize: 10.0,
                regularLeading: 13.0,
                maxBodyColumnCount: 1
            )
        }

        // 2. 计算整页主字体字号 (bodyFontSize)
        let bodyFontSize = computeDominantBodyFontSize(mainInfos)

        // 3. 整理图形隔断（抽离垂直线、水平线、框/表边界）
        let verticalBarriers = graphicBarriers.filter { $0.kind == .verticalDivider }
        let horizontalBarriers = graphicBarriers.filter { $0.kind == .horizontalRule }
        let boxOrTableBarriers = graphicBarriers.filter { $0.kind == .tableBorder || $0.kind == .boxBorder }

        // 合并垂直屏障：竖线 + 表框/侧边栏左右边（供 span 切分阻止跨线误合）
        var allVerticalCheckEdges = verticalBarriers
        for b in boxOrTableBarriers {
            let r = b.bounds.cgRect
            allVerticalCheckEdges.append(LayoutGraphicBarrier(
                kind: .verticalDivider,
                bounds: PDFPageRect(x: r.minX, y: r.minY, width: 1.0, height: r.height)
            ))
            allVerticalCheckEdges.append(LayoutGraphicBarrier(
                kind: .verticalDivider,
                bounds: PDFPageRect(x: r.maxX, y: r.minY, width: 1.0, height: r.height)
            ))
        }

        // 4. 物理视觉行聚类（含垂直分式堆叠保护 + 上下标并入同行）
        let rawLines = clusterPhysicalLines(mainInfos, verticalBarriers: allVerticalCheckEdges, wordSpanGapThreshold: max(9.5, bodyFontSize * 1.15))

        // 计算同页正常词距与自适应 span 合并阈值
        var intraWordGaps: [CGFloat] = []
        for line in rawLines where line.fragments.count >= 2 {
            for idx in 1..<line.fragments.count {
                let prev = line.fragments[idx - 1]
                let curr = line.fragments[idx]
                let gap = curr.minX - prev.maxX
                if gap > 0.5 && gap <= max(8.5, bodyFontSize * 0.85) {
                    if !crossesVerticalBarrier(minX: prev.maxX, maxX: curr.minX, y: line.midY, barriers: allVerticalCheckEdges) {
                        intraWordGaps.append(gap)
                    }
                }
            }
        }
        let wordSpanGapThreshold: CGFloat = {
            if !intraWordGaps.isEmpty {
                let sortedGaps = intraWordGaps.sorted()
                let p75 = sortedGaps[min(sortedGaps.count - 1, (sortedGaps.count * 3) / 4)]
                let adaptive = max(p75 * 2.05, bodyFontSize * 0.98)
                return max(9.0, min(max(11.5, bodyFontSize * 1.35), adaptive))
            }
            return max(9.5, min(13.5, bodyFontSize * 1.15))
        }()

        let physicalLines = rawLines.map { line -> PhysicalLine in
            var copy = line
            copy.spans = mergeCohesiveSpans(in: line.fragments, maxWordGap: wordSpanGapThreshold, verticalBarriers: allVerticalCheckEdges, y: line.midY)
            return copy
        }

        // 5. 计算常规行距 regularLeading
        let regularLeading = computeRegularLeading(physicalLines, bodyFontSize: bodyFontSize)

        let contentMinX = mainInfos.map(\.minX).min() ?? 0
        let contentMaxX = mainInfos.map(\.maxX).max() ?? pageWidth
        let contentWidth = max(1.0, contentMaxX - contentMinX)
        let contentMinY = mainInfos.map(\.minY).min() ?? 0
        let contentMaxY = mainInfos.map(\.maxY).max() ?? pageHeight
        let contentHeight = max(1.0, contentMaxY - contentMinY)

        // 6. 探测全局强垂直槽道（由图形竖线 + 跨 >=3 行多栏投影共同确定，用来精准判别通栏横幅与跨栏页眉）
        let multiSpanLines = physicalLines.filter { $0.spans.count >= 2 }
        let globalSplits = detectColumnSplits(
            in: multiSpanLines.isEmpty ? physicalLines : multiSpanLines,
            minX: contentMinX,
            maxX: contentMaxX,
            bodyFontSize: bodyFontSize,
            pageWidth: pageWidth,
            verticalBarriers: verticalBarriers,
            boxBarriers: boxOrTableBarriers,
            wordSpanGapThreshold: wordSpanGapThreshold,
            allowShortTwoRowBand: false
        )

        // 7. 标记通栏横幅行（大通栏文本、跨全局槽道的标题行、顶部/底部双端页眉页脚）
        var lineIsBanner = [Bool](repeating: false, count: physicalLines.count)
        for (idx, line) in physicalLines.enumerated() {
            let spans = line.spans
            guard !spans.isEmpty else { continue }
            let maxSpanW = spans.map { $0.maxX - $0.minX }.max() ?? 0
            if spans.count == 1 && maxSpanW > contentWidth * 0.70 {
                lineIsBanner[idx] = true
                continue
            }

            if !globalSplits.isEmpty {
                let crossesGlobal = spans.contains { sp in
                    globalSplits.contains { sx in sp.minX < sx - 6.0 && sp.maxX > sx + 6.0 }
                }
                if crossesGlobal {
                    let wStart = max(0, idx - 4)
                    let wEnd = min(physicalLines.count - 1, idx + 4)
                    let neighborHasCols = (wStart...wEnd).contains { nIdx in
                        guard nIdx != idx else { return false }
                        let nSpans = physicalLines[nIdx].spans
                        guard nSpans.count >= 2 else { return false }
                        return !nSpans.contains { ns in
                            globalSplits.contains { sx in ns.minX < sx - 6.0 && ns.maxX > sx + 6.0 }
                        }
                    }
                    if neighborHasCols {
                        lineIsBanner[idx] = true
                        continue
                    }
                }
            }

            if let firstSpan = spans.first, let lastSpan = spans.last, spans.count >= 2 {
                let lineSpanW = lastSpan.maxX - firstSpan.minX
                let isTopEdge = line.midY >= contentMaxY - contentHeight * 0.10
                    || (idx == 0 && line.midY >= contentMaxY - contentHeight * 0.14)
                let isBottomEdge = line.midY <= contentMinY + contentHeight * 0.10
                    || (idx == physicalLines.count - 1 && line.midY <= contentMinY + contentHeight * 0.14)
                let spansBothSides = lineSpanW > contentWidth * 0.65
                    && firstSpan.minX <= contentMinX + contentWidth * 0.20
                    && lastSpan.maxX >= contentMaxX - contentWidth * 0.20
                if (isTopEdge || isBottomEdge) && spansBothSides {
                    let neighbors: [Int] = isTopEdge
                        ? (idx + 1 < physicalLines.count ? [idx + 1] : [])
                        : (idx - 1 >= 0 ? [idx - 1] : [])
                    let matchesNeighbors = neighbors.contains { nIdx in
                        spansMatchColumnStructure(spans, physicalLines[nIdx].spans, contentWidth: contentWidth)
                    }
                    if !matchesNeighbors {
                        lineIsBanner[idx] = true
                        continue
                    }
                }
            }
        }

        // 8. 识别跨越主版心的宽水平图形规则线及通栏表格上下边界（内部表格横线不拆散表格；单栏局部横线留作栏内切分）
        var wideHorizontalCutYs: [CGFloat] = []
        for rule in horizontalBarriers {
            let rr = rule.bounds.cgRect
            let insideTableBox = boxOrTableBarriers.contains { tb in
                guard tb.kind == .tableBorder else { return false }
                let tr = tb.bounds.cgRect
                return rr.midY > tr.minY + 2.0 && rr.midY < tr.maxY - 2.0
                    && rr.minX >= tr.minX - 4.0 && rr.maxX <= tr.maxX + 4.0
            }
            if insideTableBox { continue }

            let isWide = rr.width >= contentWidth * 0.55
            let spansAcrossGlobalSplits = globalSplits.contains { sx in rr.minX < sx - 8 && rr.maxX > sx + 8 }
            let noNeighborColumnCrosses = !physicalLines.contains { line in
                line.midY > rr.minY - 2 && line.midY < rr.maxY + 2 && line.spans.contains { sp in
                    sp.maxX < rr.minX - 6 || sp.minX > rr.maxX + 6
                }
            }
            if isWide || spansAcrossGlobalSplits || (rr.width >= contentWidth * 0.35 && noNeighborColumnCrosses) {
                wideHorizontalCutYs.append(rr.midY)
            }
        }
        for tb in boxOrTableBarriers where tb.kind == .tableBorder {
            let tr = tb.bounds.cgRect
            guard tr.width >= contentWidth * 0.55, tr.height >= 20.0 else { continue }
            let textOutsideCrossesTableY = physicalLines.contains { line in
                line.midY > tr.minY + 2.0 && line.midY < tr.maxY - 2.0 && line.spans.contains { sp in
                    sp.maxX < tr.minX - 6 || sp.minX > tr.maxX + 6
                }
            }
            if !textOutsideCrossesTableY {
                wideHorizontalCutYs.append(tr.maxY)
                wideHorizontalCutYs.append(tr.minY)
            }
        }
        wideHorizontalCutYs.sort(by: >)

        // 按通栏横幅与宽水平图形规则线切分为互不干扰的水平带
        enum HorizontalSegment {
            case banner(PhysicalLine)
            case band([PhysicalLine])
        }
        var segments: [HorizontalSegment] = []
        var curBand: [PhysicalLine] = []
        var prevMidY: CGFloat? = nil

        for (idx, line) in physicalLines.enumerated() {
            let crossedWideRule: Bool = {
                guard let py = prevMidY else { return false }
                return wideHorizontalCutYs.contains { cutY in
                    py >= cutY - 1.0 && line.midY <= cutY + 1.0 && (py - line.midY) >= 4.0
                }
            }()
            if lineIsBanner[idx] {
                if !curBand.isEmpty {
                    segments.append(.band(curBand))
                    curBand.removeAll(keepingCapacity: true)
                }
                segments.append(.banner(line))
            } else {
                if crossedWideRule && !curBand.isEmpty {
                    segments.append(.band(curBand))
                    curBand.removeAll(keepingCapacity: true)
                }
                curBand.append(line)
            }
            prevMidY = line.midY
        }
        if !curBand.isEmpty {
            segments.append(.band(curBand))
        }

        // 9. 为每个水平带分栏、分离侧边栏（Marginalia）与表格区，并在栏内按 Leading / Indent / Font / Rule 切分 Block
        var regions: [RegionPlan] = []
        var marginaliaColumns: [ColumnPlan] = []
        var maxBodyColumnCount = 1

        for seg in segments {
            switch seg {
            case .banner(let bannerLine):
                let isInTopHeaderBand = bannerLine.midY >= pageHeight * 0.91
                    || (bannerLine.midY >= pageHeight * 0.85 && wideHorizontalCutYs.contains { $0 >= pageHeight * 0.88 && bannerLine.midY > $0 })
                let isTop = isInTopHeaderBand && bannerLine.dominantFontSize <= bodyFontSize * 1.15
                let isBot = bannerLine.midY <= pageHeight * 0.12 && bannerLine.dominantFontSize <= bodyFontSize * 1.05
                let rKind: LayoutRegionKind = isTop ? .header : (isBot ? .footer : .banner)
                let bKind: LayoutBlockKind = isTop ? .header : (isBot ? .footer : (bannerLine.dominantFontSize >= bodyFontSize * 1.15 ? .heading : .paragraph))
                let block = BlockPlan(
                    kind: bKind,
                    lines: [bannerLine],
                    dominantFontSize: bannerLine.dominantFontSize,
                    dominantFontName: bannerLine.dominantFontName
                )
                let col = ColumnPlan(blocks: [block], minX: bannerLine.minX, maxX: bannerLine.maxX, minY: bannerLine.minY, maxY: bannerLine.maxY)
                regions.append(RegionPlan(kind: rKind, columns: [col], graphicBarriers: []))

            case .band(let bandLines):
                guard !bandLines.isEmpty else { continue }
                let bandMinX = bandLines.map(\.minX).min() ?? contentMinX
                let bandMaxX = bandLines.map(\.maxX).max() ?? contentMaxX
                let bandMinY = bandLines.map(\.minY).min() ?? contentMinY
                let bandMaxY = bandLines.map(\.maxY).max() ?? contentMaxY

                let bandSplits = detectColumnSplits(
                    in: bandLines,
                    minX: bandMinX,
                    maxX: bandMaxX,
                    bodyFontSize: bodyFontSize,
                    pageWidth: pageWidth,
                    verticalBarriers: verticalBarriers,
                    boxBarriers: boxOrTableBarriers,
                    horizontalRules: horizontalBarriers.filter {
                        let r = $0.bounds.cgRect
                        return r.maxY >= bandMinY - max(24.0, regularLeading * 1.6) && r.minY <= bandMaxY + max(24.0, regularLeading * 1.6)
                    },
                    knownGlobalSplits: globalSplits,
                    wordSpanGapThreshold: wordSpanGapThreshold,
                    allowShortTwoRowBand: true
                )

                var bandBuckets: [[FragInfo]]
                if !bandSplits.isEmpty {
                    bandBuckets = Array(repeating: [FragInfo](), count: bandSplits.count + 1)
                    for line in bandLines {
                        for f in line.fragments {
                            var cIdx = bandSplits.count
                            for (i, sx) in bandSplits.enumerated() where f.midX < sx {
                                cIdx = i
                                break
                            }
                            bandBuckets[cIdx].append(f)
                        }
                    }
                    bandBuckets = bandBuckets.filter { !$0.isEmpty }
                } else {
                    bandBuckets = [bandLines.flatMap(\.fragments)]
                }

                // 检查单栏/多栏内部是否属于通栏表格区或页脚注释区
                var bodyCols: [ColumnPlan] = []
                var footnoteCols: [ColumnPlan] = []
                var bandGraphicBarriers: [LayoutGraphicBarrier] = []
                for gb in graphicBarriers {
                    let r = gb.bounds.cgRect
                    if r.maxY >= bandMinY - 4 && r.minY <= bandMaxY + 4 {
                        bandGraphicBarriers.append(gb)
                    }
                }

                let maxBucketSpanW = bandBuckets.map { b -> CGFloat in
                    let x0 = b.map(\.minX).min() ?? 0
                    let x1 = b.map(\.maxX).max() ?? 0
                    return x1 - x0
                }.max() ?? contentWidth

                for bucket in bandBuckets {
                    let bMinX = bucket.map(\.minX).min() ?? 0
                    let bMaxX = bucket.map(\.maxX).max() ?? 0
                    let bMinY = bucket.map(\.minY).min() ?? 0
                    let bMaxY = bucket.map(\.maxY).max() ?? 0
                    let bWidth = bMaxX - bMinX

                    let colLines = clusterPhysicalLines(bucket, verticalBarriers: allVerticalCheckEdges, wordSpanGapThreshold: wordSpanGapThreshold).map { line -> PhysicalLine in
                        var copy = line
                        copy.spans = mergeCohesiveSpans(in: line.fragments, maxWordGap: wordSpanGapThreshold, verticalBarriers: allVerticalCheckEdges, y: line.midY)
                        return copy
                    }

                    // 判断此栏是否属于侧边栏 Marginalia（被 boxBorder 包围或外侧极窄注释栏，且非均等三栏表）
                    let enclosedInBox = boxOrTableBarriers.contains { b in
                        guard b.kind == .boxBorder || (b.kind == .tableBorder && bWidth < pageWidth * 0.30) else { return false }
                        let br = b.bounds.cgRect
                        let xOverlap = min(br.maxX, bMaxX) - max(br.minX, bMinX)
                        let yOverlap = min(br.maxY, bMaxY) - max(br.minY, bMinY)
                        return xOverlap > bWidth * 0.65 && yOverlap > (bMaxY - bMinY) * 0.55
                            && bWidth < maxBucketSpanW * 0.65
                            && (bMinX > contentMinX + contentWidth * 0.62 || bMaxX < contentMinX + contentWidth * 0.35)
                    }
                    let isOuterNarrowMarginalia: Bool = {
                        guard bandBuckets.count >= 2 else { return false }
                        if enclosedInBox { return true }
                        let hasLocalFootnoteRuleAbove = bMaxY < pageHeight * 0.45 && horizontalBarriers.contains { hr in
                            let r = hr.bounds.cgRect
                            return r.maxX >= bMinX - 8 && r.minX <= bMaxX + 8
                                && r.midY >= bMaxY - 2 && r.midY <= bMaxY + max(24.0, regularLeading * 1.6)
                        }
                        if hasLocalFootnoteRuleAbove { return false }
                        let isAtEdge = (bMinX > contentMinX + contentWidth * 0.68 || bMaxX < contentMinX + contentWidth * 0.32)
                        let narrowRelative = bWidth < maxBucketSpanW * 0.48 && bWidth < pageWidth * 0.24
                        let colFS = colLines.map(\.dominantFontSize).sorted()[colLines.count / 2]
                        let smallerFont = colFS <= bodyFontSize * 0.94
                        return isAtEdge && narrowRelative && (smallerFont || colLines.count >= 3)
                    }()

                    if isOuterNarrowMarginalia {
                        let mBlocks = splitBlocksInColumn(
                            lines: colLines,
                            bodyFontSize: bodyFontSize,
                            regularLeading: regularLeading,
                            pageHeight: pageHeight,
                            horizontalRules: horizontalBarriers.filter {
                                let r = $0.bounds.cgRect
                                return r.maxX >= bMinX - 8 && r.minX <= bMaxX + 8
                            },
                            tableAndBoxBarriers: boxOrTableBarriers.filter {
                                let r = $0.bounds.cgRect
                                return r.maxX >= bMinX - 8 && r.minX <= bMaxX + 8
                            },
                            verticalBarriers: allVerticalCheckEdges,
                            forceKind: .marginalia
                        )
                        marginaliaColumns.append(ColumnPlan(blocks: mBlocks, minX: bMinX, maxX: bMaxX, minY: bMinY, maxY: bMaxY))
                        continue
                    }

                    // 正常栏（内部可能包含嵌入表格、栏内脚注横线与多段落）
                    let horizYPad = max(24.0, regularLeading * 1.6)
                    let localHoriz = horizontalBarriers.filter {
                        let r = $0.bounds.cgRect
                        return r.maxX >= bMinX - 8 && r.minX <= bMaxX + 8 && r.maxY >= bMinY - horizYPad && r.minY <= bMaxY + horizYPad
                    }
                    let localBoxes = boxOrTableBarriers.filter {
                        let r = $0.bounds.cgRect
                        return r.maxX >= bMinX - 8 && r.minX <= bMaxX + 8 && r.maxY >= bMinY - horizYPad && r.minY <= bMaxY + horizYPad
                    }

                    let colBlocks = splitBlocksInColumn(
                        lines: colLines,
                        bodyFontSize: bodyFontSize,
                        regularLeading: regularLeading,
                        pageHeight: pageHeight,
                        horizontalRules: localHoriz,
                        tableAndBoxBarriers: localBoxes,
                        verticalBarriers: allVerticalCheckEdges,
                        forceKind: nil
                    )

                    // 若整栏全部块均为脚注，拆到独立 footnote 集合；否则留在 bodyCols
                    let allFootnote = !colBlocks.isEmpty && colBlocks.allSatisfy { $0.kind == .footnote }
                    if allFootnote {
                        footnoteCols.append(ColumnPlan(blocks: colBlocks, minX: bMinX, maxX: bMaxX, minY: bMinY, maxY: bMaxY))
                    } else {
                        bodyCols.append(ColumnPlan(blocks: colBlocks, minX: bMinX, maxX: bMaxX, minY: bMinY, maxY: bMaxY))
                    }
                }

                if !bodyCols.isEmpty {
                    maxBodyColumnCount = max(maxBodyColumnCount, bodyCols.count)
                    // 检查整块带是否主要为表格（由图形表框/横线+多列构成）
                    let allTableCells = bodyCols.allSatisfy { col in
                        !col.blocks.isEmpty && col.blocks.allSatisfy { $0.kind == .tableCell }
                    }
                    let allFooter = bodyCols.allSatisfy { col in
                        !col.blocks.isEmpty && col.blocks.allSatisfy { $0.kind == .footer }
                    }
                    let allHeader = bodyCols.allSatisfy { col in
                        !col.blocks.isEmpty && col.blocks.allSatisfy { $0.kind == .header }
                    }
                    let regKind: LayoutRegionKind = allTableCells ? .table : (allFooter ? .footer : (allHeader ? .header : .body))
                    regions.append(RegionPlan(kind: regKind, columns: bodyCols, graphicBarriers: bandGraphicBarriers))
                }
                if !footnoteCols.isEmpty {
                    regions.append(RegionPlan(kind: .footnote, columns: footnoteCols, graphicBarriers: []))
                }
            }
        }

        if !marginaliaColumns.isEmpty {
            regions.append(RegionPlan(kind: .marginalia, columns: marginaliaColumns, graphicBarriers: []))
        }

        if !verticalMarginLabels.isEmpty {
            let vLines = clusterPhysicalLines(verticalMarginLabels, verticalBarriers: [], wordSpanGapThreshold: 12.0)
            let vBlock = BlockPlan(kind: .marginalia, lines: vLines, dominantFontSize: bodyFontSize, dominantFontName: nil)
            let vCol = ColumnPlan(
                blocks: [vBlock],
                minX: verticalMarginLabels.map(\.minX).min() ?? 0,
                maxX: verticalMarginLabels.map(\.maxX).max() ?? 0,
                minY: verticalMarginLabels.map(\.minY).min() ?? 0,
                maxY: verticalMarginLabels.map(\.maxY).max() ?? 0
            )
            regions.append(RegionPlan(kind: .marginalia, columns: [vCol], graphicBarriers: []))
        }

        return LayoutPlan(
            regions: regions,
            bodyFontSize: bodyFontSize,
            regularLeading: regularLeading,
            maxBodyColumnCount: max(1, maxBodyColumnCount)
        )
    }

    // MARK: - Column Splitting (Graphic Barriers + Whitespace Rivers >= 1.6 * bodyFontSize across >= 3 consecutive lines)

    private static func detectColumnSplits(
        in lines: [PhysicalLine],
        minX: CGFloat,
        maxX: CGFloat,
        bodyFontSize: CGFloat,
        pageWidth: CGFloat,
        verticalBarriers: [LayoutGraphicBarrier],
        boxBarriers: [LayoutGraphicBarrier],
        horizontalRules: [LayoutGraphicBarrier] = [],
        knownGlobalSplits: [CGFloat] = [],
        wordSpanGapThreshold: CGFloat,
        allowShortTwoRowBand: Bool
    ) -> [CGFloat] {
        let spanWidth = max(1.0, maxX - minX)
        guard spanWidth > 100.0, lines.count >= 2 else { return [] }

        let minY = lines.map(\.minY).min() ?? 0
        let maxY = lines.map(\.maxY).max() ?? 0
        let bandHeight = max(1.0, maxY - minY)

        // A. 来自矢量图形垂直分隔线及侧边栏/表框垂直边界的强候分割点
        var graphicSplitXs: [CGFloat] = []
        for vb in verticalBarriers {
            let vr = vb.bounds.cgRect
            // 若该竖线严格嵌在局部窄表框（宽 < 75% 当前带宽）内部，留给栏内表格切分器处理，避免劈裂表上方正文
            let insideEmbeddedTable = boxBarriers.contains { tb in
                guard tb.kind == .tableBorder else { return false }
                let tr = tb.bounds.cgRect
                return tr.width < spanWidth * 0.75
                    && vr.midX > tr.minX + 2.0 && vr.midX < tr.maxX - 2.0
                    && vr.minY >= tr.minY - 4.0 && vr.maxY <= tr.maxY + 4.0
            }
            if insideEmbeddedTable { continue }
            let overlapH = min(vr.maxY, maxY) - max(vr.minY, minY)
            guard overlapH >= min(bandHeight * 0.35, 36.0) else { continue }
            let sx = vr.midX
            guard sx > minX + spanWidth * 0.08 && sx < maxX - spanWidth * 0.08 else { continue }
            if isVerifiedVerticalSplit(sx: sx, lines: lines, spanWidth: spanWidth, minClearRatio: 0.75, minParallelRows: 1) {
                graphicSplitXs.append(sx)
            }
        }
        for bb in boxBarriers {
            let br = bb.bounds.cgRect
            let overlapH = min(br.maxY, maxY) - max(br.minY, minY)
            guard overlapH >= min(bandHeight * 0.35, 36.0) else { continue }
            for edgeX in [br.minX, br.maxX] {
                guard edgeX > minX + spanWidth * 0.08 && edgeX < maxX - spanWidth * 0.08 else { continue }
                if isVerifiedVerticalSplit(sx: edgeX, lines: lines, spanWidth: spanWidth, minClearRatio: 0.72, minParallelRows: 1) {
                    graphicSplitXs.append(edgeX)
                }
            }
        }

        // B. 连续多行 Whitespace River 探测：
        //    标准规则：宽度 >= 1.6 * bodyFontSize 连续贯穿 >= 3 行（或在仅 2 行短带内允许宽河 >= 2.2 * bodyFontSize 贯穿全部 2 行）
        let minRiverWidth = max(1.6 * bodyFontSize, 9.0)
        var riverCandidates = detectWhitespaceRivers(
            in: lines,
            minX: minX,
            maxX: maxX,
            minRiverWidth: minRiverWidth,
            minConsecutiveLines: 3,
            spanWidth: spanWidth,
            horizontalRules: horizontalRules,
            knownGlobalSplits: knownGlobalSplits
        )

        if riverCandidates.isEmpty && allowShortTwoRowBand && lines.count == 2 {
            let wideMinRiver = max(2.2 * bodyFontSize, 14.0)
            riverCandidates = detectWhitespaceRivers(
                in: lines,
                minX: minX,
                maxX: maxX,
                minRiverWidth: wideMinRiver,
                minConsecutiveLines: 2,
                spanWidth: spanWidth
            )
        }

        // 合并图形垂直隔断与 Whitespace Rivers，去重距离过近（< 18pt）的候选分割点
        var combined: [CGFloat] = graphicSplitXs
        for rx in riverCandidates {
            if !combined.contains(where: { abs($0 - rx) < 16.0 }) {
                combined.append(rx)
            }
        }
        combined.sort()

        // 过滤右侧/左侧短公式号孤立列（如单栏公式右侧的 (1.4)/(1.5)/(1.6)，保留真实侧边栏文字）
        var verified = combined
        while let rightmost = verified.last,
              isEdgeMarginLabelColumn(
                  splitX: rightmost,
                  isRightSide: true,
                  lines: lines,
                  spanWidth: spanWidth,
                  pageWidth: pageWidth,
                  maxWordGap: wordSpanGapThreshold,
                  verticalBarriers: verticalBarriers
              ) {
            verified.removeLast()
        }
        while let leftmost = verified.first,
              isEdgeMarginLabelColumn(
                  splitX: leftmost,
                  isRightSide: false,
                  lines: lines,
                  spanWidth: spanWidth,
                  pageWidth: pageWidth,
                  maxWordGap: wordSpanGapThreshold,
                  verticalBarriers: verticalBarriers
              ) {
            verified.removeFirst()
        }

        return Array(verified.prefix(5))
    }

    /// 快速 O(L * S) 连续行白隙河道扫描：识别 `width >= minRiverWidth` 且连续跨越 `>= minConsecutiveLines` 行的纵向白隙走廊。
    private static func detectWhitespaceRivers(
        in lines: [PhysicalLine],
        minX: CGFloat,
        maxX: CGFloat,
        minRiverWidth: CGFloat,
        minConsecutiveLines: Int,
        spanWidth: CGFloat,
        horizontalRules: [LayoutGraphicBarrier] = [],
        knownGlobalSplits: [CGFloat] = []
    ) -> [CGFloat] {
        guard lines.count >= minConsecutiveLines else { return [] }

        struct ActiveRiver {
            var xStart: CGFloat
            var xEnd: CGFloat
            let startRow: Int
            var lastRow: Int
            var parallelRows: Int
        }

        var active: [ActiveRiver] = []
        var completed: [ActiveRiver] = []

        for (rowIdx, line) in lines.enumerated() {
            // 计算当前行在 [minX, maxX] 内的空白间隙区间（合并碎片避免单块遮挡误判，忽略单跨度占满 >52% 宽度的长句）
            var freeIntervals: [(CGFloat, CGFloat)] = []
            var cursor = minX
            for sp in line.spans {
                if (sp.maxX - sp.minX) >= spanWidth * 0.54 {
                    // 若整行某连续块占据超过一半版心，直接阻断该 X 范围的河道
                    if sp.minX > cursor + minRiverWidth * 0.5 {
                        freeIntervals.append((cursor, sp.minX))
                    }
                    cursor = max(cursor, sp.maxX)
                } else {
                    if sp.minX > cursor {
                        freeIntervals.append((cursor, sp.minX))
                    }
                    cursor = max(cursor, sp.maxX)
                }
            }
            if maxX > cursor {
                freeIntervals.append((cursor, maxX))
            }

            // 过滤掉太窄的空闲段及贴近版心最外侧（<8% 边界）的空白边距
            let innerMin = minX + spanWidth * 0.08
            let innerMax = maxX - spanWidth * 0.08
            let validFree = freeIntervals.filter { (a, b) in
                (b - a) >= minRiverWidth && ((a + b) * 0.5) > innerMin && ((a + b) * 0.5) < innerMax
            }

            var nextActive: [ActiveRiver] = []
            var matchedFreeIndices = Set<Int>()

            for river in active {
                var extended = false
                for (fIdx, free) in validFree.enumerated() {
                    let iStart = max(river.xStart, free.0)
                    let iEnd = min(river.xEnd, free.1)
                    if (iEnd - iStart) >= minRiverWidth {
                        let mid = (iStart + iEnd) * 0.5
                        let hasLeft = line.fragments.contains { $0.maxX <= mid + 2.0 && $0.width < spanWidth * 0.58 }
                        let hasRight = line.fragments.contains { $0.minX >= mid - 2.0 && $0.width < spanWidth * 0.58 }
                        let nextR = ActiveRiver(
                            xStart: iStart,
                            xEnd: iEnd,
                            startRow: river.startRow,
                            lastRow: rowIdx,
                            parallelRows: river.parallelRows + ((hasLeft && hasRight) ? 1 : 0)
                        )
                        nextActive.append(nextR)
                        matchedFreeIndices.insert(fIdx)
                        extended = true
                        break
                    }
                }
                if !extended {
                    completed.append(river)
                }
            }

            for (fIdx, free) in validFree.enumerated() where !matchedFreeIndices.contains(fIdx) {
                let mid = (free.0 + free.1) * 0.5
                let hasLeft = line.fragments.contains { $0.maxX <= mid + 2.0 && $0.width < spanWidth * 0.58 }
                let hasRight = line.fragments.contains { $0.minX >= mid - 2.0 && $0.width < spanWidth * 0.58 }
                nextActive.append(ActiveRiver(
                    xStart: free.0,
                    xEnd: free.1,
                    startRow: rowIdx,
                    lastRow: rowIdx,
                    parallelRows: (hasLeft && hasRight) ? 1 : 0
                ))
            }

            active = nextActive
        }
        completed.append(contentsOf: active)

        // 选取满足连续行跨度 >= minConsecutiveLines 且总体跨越率足够高的河道中线
        var result: [CGFloat] = []
        let totalRows = lines.count
        for r in completed {
            let runLen = r.lastRow - r.startRow + 1
            guard runLen >= minConsecutiveLines else { continue }
            let mid = (r.xStart + r.xEnd) * 0.5
            let matchesGlobalCorridor = knownGlobalSplits.contains { $0 >= r.xStart - 16.0 && $0 <= r.xEnd + 16.0 }
            let hasTerminatingSideRule = horizontalRules.contains { hr in
                let rr = hr.bounds.cgRect
                let terminatesLeft = rr.maxX <= r.xEnd + 4.0 && rr.minX < r.xStart - 8.0
                let terminatesRight = rr.minX >= r.xStart - 4.0 && rr.maxX > r.xEnd + 8.0
                return terminatesLeft || terminatesRight
            }
            let minReqParallel = (matchesGlobalCorridor || hasTerminatingSideRule) ? 1 : min(2, minConsecutiveLines)
            guard r.parallelRows >= minReqParallel else { continue }
            let clearRows = lines.filter { line in
                !line.fragments.contains { $0.minX < mid - 1.5 && $0.maxX > mid + 1.5 }
            }.count
            guard Double(clearRows) / Double(totalRows) >= 0.65 else { continue }
            if !result.contains(where: { abs($0 - mid) < 16.0 }) {
                result.append(mid)
            }
        }
        return result.sorted()
    }

    private static func isVerifiedVerticalSplit(
        sx: CGFloat,
        lines: [PhysicalLine],
        spanWidth: CGFloat,
        minClearRatio: Double,
        minParallelRows: Int
    ) -> Bool {
        let total = lines.count
        guard total > 0 else { return false }
        var clear = 0
        var parallel = 0
        var hasLeftAny = false
        var hasRightAny = false
        for line in lines {
            let crosses = line.fragments.contains { $0.minX < sx - 1.5 && $0.maxX > sx + 1.5 }
            if !crosses { clear += 1 }
            let hasLeft = line.fragments.contains { $0.maxX <= sx + 2.0 && $0.width < spanWidth * 0.65 }
            let hasRight = line.fragments.contains { $0.minX >= sx - 2.0 && $0.width < spanWidth * 0.65 }
            if hasLeft { hasLeftAny = true }
            if hasRight { hasRightAny = true }
            if hasLeft && hasRight { parallel += 1 }
        }
        return Double(clear) / Double(total) >= minClearRatio && parallel >= minParallelRows && hasLeftAny && hasRightAny
    }

    // MARK: - Block Splitting Inside Each Column (Leading Jumps, First-Line Indents, Font/Size Jumps, Local Rules, Tables)

    private static func splitBlocksInColumn(
        lines: [PhysicalLine],
        bodyFontSize: CGFloat,
        regularLeading: CGFloat,
        pageHeight: CGFloat,
        horizontalRules: [LayoutGraphicBarrier],
        tableAndBoxBarriers: [LayoutGraphicBarrier],
        verticalBarriers: [LayoutGraphicBarrier],
        forceKind: LayoutBlockKind?
    ) -> [BlockPlan] {
        guard !lines.isEmpty else { return [] }

        // 先检查是否含嵌入表格区域（有 .tableBorder 或局部水平+垂直交叉表线）
        let tableBoxes = tableAndBoxBarriers.filter { $0.kind == .tableBorder }
        if forceKind == nil, !tableBoxes.isEmpty {
            let colMinY = lines.map(\.minY).min() ?? 0
            let colMaxY = lines.map(\.maxY).max() ?? 0
            // 若该栏内含显著表格（tableBorder 覆蓋了部分或全部行）
            let tableUnion = tableBoxes.map(\.bounds.cgRect).reduce(CGRect.null) { $0.isNull ? $1 : $0.union($1) }
            if !tableUnion.isNull && tableUnion.height >= 24.0 && tableUnion.maxY >= colMinY && tableUnion.minY <= colMaxY {
                let aboveLines = lines.filter { $0.midY > tableUnion.maxY + 2.0 }
                let insideLines = lines.filter { $0.midY <= tableUnion.maxY + 2.0 && $0.midY >= tableUnion.minY - 2.0 }
                let belowLines = lines.filter { $0.midY < tableUnion.minY - 2.0 }

                if !insideLines.isEmpty && (aboveLines.count + belowLines.count > 0 || tableBoxes.count >= 2 || hasInternalTableGrid(lines: insideLines, tableRect: tableUnion, verticalBarriers: verticalBarriers, bodyFontSize: bodyFontSize)) {
                    var combined: [BlockPlan] = []
                    if !aboveLines.isEmpty {
                        combined.append(contentsOf: splitProseAndFootnoteBlocks(
                            lines: aboveLines, bodyFontSize: bodyFontSize, regularLeading: regularLeading,
                            pageHeight: pageHeight, horizontalRules: horizontalRules, forceKind: nil
                        ))
                    }
                    combined.append(contentsOf: splitTableCellBlocks(
                        lines: insideLines, tableBoxes: tableBoxes, horizontalRules: horizontalRules,
                        verticalBarriers: verticalBarriers, bodyFontSize: bodyFontSize
                    ))
                    if !belowLines.isEmpty {
                        combined.append(contentsOf: splitProseAndFootnoteBlocks(
                            lines: belowLines, bodyFontSize: bodyFontSize, regularLeading: regularLeading,
                            pageHeight: pageHeight, horizontalRules: horizontalRules, forceKind: nil
                        ))
                    }
                    return combined
                }
            }
        }

        return splitProseAndFootnoteBlocks(
            lines: lines,
            bodyFontSize: bodyFontSize,
            regularLeading: regularLeading,
            pageHeight: pageHeight,
            horizontalRules: horizontalRules,
            forceKind: forceKind
        )
    }

    private static func hasInternalTableGrid(
        lines: [PhysicalLine],
        tableRect: CGRect,
        verticalBarriers: [LayoutGraphicBarrier],
        bodyFontSize: CGFloat
    ) -> Bool {
        let hasVertInside = verticalBarriers.contains { vb in
            let r = vb.bounds.cgRect
            return r.midX > tableRect.minX + 6 && r.midX < tableRect.maxX - 6
                && r.maxY >= tableRect.minY && r.minY <= tableRect.maxY
        }
        if hasVertInside { return true }
        let multiSpanRows = lines.filter { $0.spans.count >= 2 }.count
        return multiSpanRows >= 2 || !detectWhitespaceRivers(
            in: lines,
            minX: tableRect.minX,
            maxX: tableRect.maxX,
            minRiverWidth: max(1.1 * bodyFontSize, 8.0),
            minConsecutiveLines: min(2, lines.count),
            spanWidth: max(1.0, tableRect.width)
        ).isEmpty
    }

    private static func splitTableCellBlocks(
        lines: [PhysicalLine],
        tableBoxes: [LayoutGraphicBarrier],
        horizontalRules: [LayoutGraphicBarrier],
        verticalBarriers: [LayoutGraphicBarrier],
        bodyFontSize: CGFloat
    ) -> [BlockPlan] {
        guard !lines.isEmpty else { return [] }
        let tMinX = lines.map(\.minX).min() ?? 0
        let tMaxX = lines.map(\.maxX).max() ?? 0
        let tMinY = lines.map(\.minY).min() ?? 0
        let tMaxY = lines.map(\.maxY).max() ?? 0
        let tWidth = max(1.0, tMaxX - tMinX)

        // 收集表格垂直列分界（竖线、单元格竖边及表格列空白河道）
        var colSplits: [CGFloat] = []
        for vb in verticalBarriers {
            let r = vb.bounds.cgRect
            if r.midX > tMinX + 6 && r.midX < tMaxX - 6 && r.maxY >= tMinY - 4 && r.minY <= tMaxY + 4 {
                colSplits.append(r.midX)
            }
        }
        for tb in tableBoxes {
            let r = tb.bounds.cgRect
            for ex in [r.minX, r.maxX] where ex > tMinX + 6 && ex < tMaxX - 6 {
                colSplits.append(ex)
            }
        }
        let rivers = detectWhitespaceRivers(
            in: lines,
            minX: tMinX,
            maxX: tMaxX,
            minRiverWidth: max(1.1 * bodyFontSize, 7.5),
            minConsecutiveLines: min(2, lines.count),
            spanWidth: tWidth
        )
        for rx in rivers where !colSplits.contains(where: { abs($0 - rx) < 10.0 }) {
            colSplits.append(rx)
        }
        colSplits = deduplicateSortedCoords(colSplits, tolerance: 8.0)

        // 收集表格水平行分界（表框横边 + 表格内横线）
        var rowCutsY: [CGFloat] = []
        for hr in horizontalRules {
            let r = hr.bounds.cgRect
            if r.midY > tMinY + 2 && r.midY < tMaxY - 2 && r.maxX >= tMinX - 4 && r.minX <= tMaxX + 4 {
                rowCutsY.append(r.midY)
            }
        }
        for tb in tableBoxes {
            let r = tb.bounds.cgRect
            for ey in [r.minY, r.maxY] where ey > tMinY + 2 && ey < tMaxY - 2 {
                rowCutsY.append(ey)
            }
        }
        rowCutsY = deduplicateSortedCoords(rowCutsY, tolerance: 4.0).sorted(by: >)

        // 按 (列 -> 行组) 输出独立的 .tableCell Block，确保同一 Y 上不同表格列绝不互相误选
        var colBuckets = Array(repeating: [FragInfo](), count: colSplits.count + 1)
        for line in lines {
            for f in line.fragments {
                var cIdx = colSplits.count
                for (i, sx) in colSplits.enumerated() where f.midX < sx {
                    cIdx = i
                    break
                }
                colBuckets[cIdx].append(f)
            }
        }

        var cellBlocks: [BlockPlan] = []
        for bucket in colBuckets where !bucket.isEmpty {
            let cLines = clusterPhysicalLines(bucket, verticalBarriers: verticalBarriers, wordSpanGapThreshold: max(8.0, bodyFontSize))
            var curCellLines: [PhysicalLine] = []
            for (lIdx, line) in cLines.enumerated() {
                if lIdx > 0 {
                    let prev = cLines[lIdx - 1]
                    let crossedRule = rowCutsY.contains { ry in prev.midY >= ry - 1 && line.midY <= ry + 1 }
                    let bigRowGap = (prev.midY - line.midY) > bodyFontSize * 1.85
                    if crossedRule || bigRowGap {
                        if !curCellLines.isEmpty {
                            cellBlocks.append(BlockPlan(
                                kind: .tableCell,
                                lines: curCellLines,
                                dominantFontSize: curCellLines[0].dominantFontSize,
                                dominantFontName: curCellLines[0].dominantFontName
                            ))
                            curCellLines.removeAll(keepingCapacity: true)
                        }
                    }
                }
                curCellLines.append(line)
            }
            if !curCellLines.isEmpty {
                cellBlocks.append(BlockPlan(
                    kind: .tableCell,
                    lines: curCellLines,
                    dominantFontSize: curCellLines[0].dominantFontSize,
                    dominantFontName: curCellLines[0].dominantFontName
                ))
            }
        }
        return cellBlocks
    }

    private static func splitProseAndFootnoteBlocks(
        lines: [PhysicalLine],
        bodyFontSize: CGFloat,
        regularLeading: CGFloat,
        pageHeight: CGFloat,
        horizontalRules: [LayoutGraphicBarrier],
        forceKind: LayoutBlockKind?
    ) -> [BlockPlan] {
        guard !lines.isEmpty else { return [] }

        // 计算栏内常规左边距 (20th percentile) 与右边距 (90th percentile)，用于高精度首行缩进与悬挂缩进判别
        let sortedMinX = lines.map(\.minX).sorted()
        let colLeftX = sortedMinX[min(sortedMinX.count - 1, max(0, sortedMinX.count / 5))]
        let sortedMaxX = lines.map(\.maxX).sorted()
        let colRightX = sortedMaxX[min(sortedMaxX.count - 1, (sortedMaxX.count * 9) / 10)]

        let indentThreshold = max(0.8 * bodyFontSize, 8.0)
        let leadingThreshold = 1.35 * max(regularLeading, bodyFontSize * 1.05)

        // 查找栏内脚注水平分割线（位于页面下半部分 [10%..45%] 高度，排除最底端页脚横线）
        let footnoteRuleY: CGFloat? = horizontalRules
            .map { $0.bounds.cgRect.midY }
            .filter { $0 > pageHeight * 0.10 && $0 < pageHeight * 0.45 }
            .max()

        var blocks: [BlockPlan] = []
        var curLines: [PhysicalLine] = []

        for idx in 0..<lines.count {
            let curr = lines[idx]
            if idx == 0 {
                curLines.append(curr)
                continue
            }

            let prev = lines[idx - 1]
            let dy = prev.midY - curr.midY

            // 1. 图形水平规则线切分（仅当水平规则线实际横向覆盖相邻行范围时切分）
            let spanMinX = min(prev.minX, curr.minX)
            let spanMaxX = max(prev.maxX, curr.maxX)
            let crossedGraphicRule = horizontalRules.contains { hr in
                let rr = hr.bounds.cgRect
                let ry = rr.midY
                let horizOverlaps = rr.maxX >= spanMinX - 6.0 && rr.minX <= spanMaxX + 6.0
                return horizOverlaps && prev.midY >= ry - 1.5 && curr.midY <= ry + 1.5 && dy >= 3.0
            }

            // 2. 行距跳跃切分 (> 1.35 * regularLeading)
            let isLeadingJump = dy > leadingThreshold

            // 3. 字体/字号/整行粗细跳变切分
            let sizeJump = abs(curr.dominantFontSize - prev.dominantFontSize) >= max(1.2, min(curr.dominantFontSize, prev.dominantFontSize) * 0.14)
            let boldHeadingJump = (prev.isWholeLineBold != curr.isWholeLineBold)
                && prev.charCount >= 2
                && curr.charCount >= 2
                && (prev.maxX - prev.minX < (colRightX - colLeftX) * 0.92 || curr.maxX - curr.minX < (colRightX - colLeftX) * 0.92)

            // 4. 首行缩进切分（兼容引用缩进块进出，排除参考文献悬挂缩进）
            let currIndent = curr.minX - colLeftX
            let prevIndent = prev.minX - colLeftX
            let isFirstLineIndent: Bool = {
                if currIndent >= indentThreshold && abs(curr.minX - prev.minX) >= max(0.6 * bodyFontSize, 6.0) {
                    // 若上一行顶满右边距且下一行继续保持同一缩进，属于悬挂缩进续行，不拆分
                    let prevReachedRight = (colRightX - prev.maxX) <= bodyFontSize * 1.5
                    let nextAlsoIndented: Bool = {
                        guard idx + 1 < lines.count else { return false }
                        return abs(lines[idx + 1].minX - curr.minX) <= 4.0 && prevIndent < indentThreshold * 0.5
                    }()
                    if prevReachedRight && nextAlsoIndented {
                        return false
                    }
                    return true
                }
                // 从整段缩进引用块退回常规左边距时，也拆分新段落
                if prevIndent >= indentThreshold && currIndent < indentThreshold * 0.4 {
                    if idx >= 2 && abs(lines[idx - 2].minX - prev.minX) <= 4.0 {
                        return true
                    }
                }
                return false
            }()

            if crossedGraphicRule || isLeadingJump || sizeJump || boldHeadingJump || isFirstLineIndent {
                blocks.append(makeClassifiedBlockPlan(
                    lines: curLines,
                    bodyFontSize: bodyFontSize,
                    pageHeight: pageHeight,
                    footnoteRuleY: footnoteRuleY,
                    forceKind: forceKind
                ))
                curLines = [curr]
            } else {
                curLines.append(curr)
            }
        }

        if !curLines.isEmpty {
            blocks.append(makeClassifiedBlockPlan(
                lines: curLines,
                bodyFontSize: bodyFontSize,
                pageHeight: pageHeight,
                footnoteRuleY: footnoteRuleY,
                forceKind: forceKind
            ))
        }
        return blocks
    }

    private static func makeClassifiedBlockPlan(
        lines: [PhysicalLine],
        bodyFontSize: CGFloat,
        pageHeight: CGFloat,
        footnoteRuleY: CGFloat?,
        forceKind: LayoutBlockKind?
    ) -> BlockPlan {
        let domFS = lines.map(\.dominantFontSize).sorted()[lines.count / 2]
        let domFont = lines.first?.dominantFontName
        if let forceKind {
            return BlockPlan(kind: forceKind, lines: lines, dominantFontSize: domFS, dominantFontName: domFont)
        }

        let maxY = lines.map(\.maxY).max() ?? 0
        let firstText = lines.first?.fragments.first?.frag.text ?? ""
        let startsWithFootnoteMarker = firstText.first.map { $0.isNumber || $0 == "*" || $0 == "†" || $0 == "[" } ?? false

        if maxY < pageHeight * 0.10 && lines.count == 1 && domFS <= bodyFontSize * 0.95 && !startsWithFootnoteMarker {
            return BlockPlan(kind: .footer, lines: lines, dominantFontSize: domFS, dominantFontName: domFont)
        }
        if let ruleY = footnoteRuleY, maxY <= ruleY + 2.0 {
            return BlockPlan(kind: .footnote, lines: lines, dominantFontSize: domFS, dominantFontName: domFont)
        }
        if maxY < pageHeight * 0.22 && domFS <= bodyFontSize * 0.88 && startsWithFootnoteMarker {
            return BlockPlan(kind: .footnote, lines: lines, dominantFontSize: domFS, dominantFontName: domFont)
        }
        if domFS >= bodyFontSize * 1.15 || (lines.count <= 2 && lines.allSatisfy(\.isWholeLineBold)) {
            return BlockPlan(kind: .heading, lines: lines, dominantFontSize: domFS, dominantFontName: domFont)
        }
        return BlockPlan(kind: .paragraph, lines: lines, dominantFontSize: domFS, dominantFontName: domFont)
    }

    // MARK: - Line Clustering, Math Evaluation & Helper Utilities

    private static func clusterPhysicalLines(
        _ fragments: [FragInfo],
        verticalBarriers: [LayoutGraphicBarrier],
        wordSpanGapThreshold: CGFloat
    ) -> [PhysicalLine] {
        guard !fragments.isEmpty else { return [] }
        let sortedByY = fragments.sorted { $0.midY > $1.midY }

        var rawLines: [[FragInfo]] = []
        var lineMidSums: [CGFloat] = []
        var lineMaxHeights: [CGFloat] = []

        for frag in sortedByY {
            if let lastIdx = rawLines.indices.last {
                let lastLine = rawLines[lastIdx]
                let avgMidY = lineMidSums[lastIdx] / CGFloat(lastLine.count)
                let maxLineH = lineMaxHeights[lastIdx]
                let minH = min(lastLine[0].height, frag.height)
                let isScriptSize = frag.fontSize <= maxLineH * 0.80 || abs(frag.frag.style?.textRise ?? 0) > 0.5
                let tolerance = isScriptSize
                    ? max(6.0, min(16.0, maxLineH * 0.65))
                    : max(5.0, min(14.0, minH * 0.65))

                if abs(frag.midY - avgMidY) <= tolerance {
                    let hasStackedVerticalConflict = lastLine.contains { existing in
                        let pairMinH = min(existing.height, frag.height)
                        guard pairMinH <= 18.0 else { return false }
                        let pairMinW = min(existing.width, frag.width)
                        let hOverlap = max(0.0, min(existing.maxX, frag.maxX) - max(existing.minX, frag.minX))
                        guard pairMinW > 0, hOverlap > max(1.0, pairMinW * 0.30) else { return false }
                        let vOverlap = max(0.0, min(existing.maxY, frag.maxY) - max(existing.minY, frag.minY))
                        let vOverlapRatio = pairMinH > 0 ? (vOverlap / pairMinH) : 0.0
                        let midYDiff = abs(frag.midY - existing.midY)
                        return vOverlapRatio <= 0.30 && midYDiff > max(2.5, pairMinH * 0.42)
                    }
                    if !hasStackedVerticalConflict {
                        rawLines[lastIdx].append(frag)
                        lineMidSums[lastIdx] += frag.midY
                        if frag.height > maxLineH { lineMaxHeights[lastIdx] = frag.height }
                        continue
                    }
                }
            }
            rawLines.append([frag])
            lineMidSums.append(frag.midY)
            lineMaxHeights.append(frag.height)
        }

        return rawLines.map { line in
            let sortedX = line.sorted { $0.minX < $1.minX }
            var minX = CGFloat.greatestFiniteMagnitude
            var maxX = -CGFloat.greatestFiniteMagnitude
            var minY = CGFloat.greatestFiniteMagnitude
            var maxY = -CGFloat.greatestFiniteMagnitude
            var totalChars = 0
            var boldChars = 0
            var midYSum: CGFloat = 0
            var maxFS: CGFloat = 0

            for f in sortedX {
                minX = min(minX, f.minX)
                maxX = max(maxX, f.maxX)
                minY = min(minY, f.minY)
                maxY = max(maxY, f.maxY)
                midYSum += f.midY
                totalChars += f.charCount
                if f.isBold { boldChars += f.charCount }
                if f.fontSize > maxFS && !f.isMathOrSpecial { maxFS = f.fontSize }
            }
            if maxFS <= 0 { maxFS = sortedX.map(\.fontSize).max() ?? 10.0 }

            // 计算主体字号与主体中线（忽略行内角标小字，确保 ^2 / _i 正确对比主体基准）
            var mainMidSum: CGFloat = 0
            var mainCount = 0
            var mainFSSum: CGFloat = 0
            var mainCharWeight = 0
            var fontWeightMap: [String: Int] = [:]

            for f in sortedX {
                let rise = abs(f.frag.style?.textRise ?? 0)
                if rise <= 0.5 && f.fontSize >= maxFS * 0.78 {
                    mainMidSum += f.midY * CGFloat(f.charCount)
                    mainFSSum += f.fontSize * CGFloat(f.charCount)
                    mainCharWeight += f.charCount
                    mainCount += 1
                }
                if let fn = f.frag.style?.fontName, !fn.isEmpty {
                    fontWeightMap[fn, default: 0] += f.charCount
                }
            }
            let mainMidY = mainCharWeight > 0 ? (mainMidSum / CGFloat(mainCharWeight)) : (midYSum / CGFloat(sortedX.count))
            let mainFS = mainCharWeight > 0 ? (mainFSSum / CGFloat(mainCharWeight)) : maxFS
            let domFontName = fontWeightMap.max(by: { $0.value < $1.value })?.key
            let isWholeBold = totalChars > 0 && Double(boldChars) / Double(totalChars) >= 0.85

            var pl = PhysicalLine(
                fragments: sortedX,
                minX: minX,
                maxX: maxX,
                minY: minY,
                maxY: maxY,
                midY: midYSum / CGFloat(sortedX.count),
                dominantFontSize: mainFS,
                mainFontSize: mainFS,
                mainMidY: mainMidY,
                dominantFontName: domFontName,
                isWholeLineBold: isWholeBold,
                charCount: totalChars
            )
            pl.spans = mergeCohesiveSpans(in: sortedX, maxWordGap: wordSpanGapThreshold, verticalBarriers: verticalBarriers, y: pl.midY)
            return pl
        }
    }

    private static func mergeCohesiveSpans(
        in line: [FragInfo],
        maxWordGap: CGFloat,
        verticalBarriers: [LayoutGraphicBarrier],
        y: CGFloat
    ) -> [CohesiveSpan] {
        guard let first = line.first else { return [] }
        var spans: [CohesiveSpan] = []
        var curMinX = first.minX
        var curMaxX = first.maxX

        for frag in line.dropFirst() {
            let fx = frag.minX
            let fMax = frag.maxX
            let gap = fx - curMaxX
            let hitsBarrier = gap > 0.5 && crossesVerticalBarrier(minX: curMaxX, maxX: fx, y: y, barriers: verticalBarriers)
            if gap <= maxWordGap && !hitsBarrier {
                curMinX = min(curMinX, fx)
                curMaxX = max(curMaxX, fMax)
            } else {
                spans.append(CohesiveSpan(minX: curMinX, maxX: curMaxX))
                curMinX = fx
                curMaxX = fMax
            }
        }
        spans.append(CohesiveSpan(minX: curMinX, maxX: curMaxX))
        return spans
    }

    private static func crossesVerticalBarrier(
        minX: CGFloat,
        maxX: CGFloat,
        y: CGFloat,
        barriers: [LayoutGraphicBarrier]
    ) -> Bool {
        for vb in barriers {
            let r = vb.bounds.cgRect
            if y >= r.minY - 3.0 && y <= r.maxY + 3.0 && r.midX >= minX - 1.0 && r.midX <= maxX + 1.0 {
                return true
            }
        }
        return false
    }

    private static func computeDominantBodyFontSize(_ infos: [FragInfo]) -> CGFloat {
        var bucketWeights: [Int: Int] = [:]
        for info in infos {
            let key = Int((info.fontSize * 2.0).rounded())
            bucketWeights[key, default: 0] += max(1, info.charCount)
        }
        if let best = bucketWeights.max(by: { a, b in
            if a.value != b.value { return a.value < b.value }
            return a.key < b.key
        }) {
            return max(6.0, min(36.0, CGFloat(best.key) * 0.5))
        }
        return 11.0
    }

    private static func computeRegularLeading(_ lines: [PhysicalLine], bodyFontSize: CGFloat) -> CGFloat {
        var bucketCounts: [Int: Int] = [:]
        var samples: [CGFloat] = []
        let minDy = max(6.0, bodyFontSize * 0.70)
        let maxDy = bodyFontSize * 2.50

        for i in 1..<lines.count {
            let prev = lines[i - 1]
            let curr = lines[i]
            let xOverlap = min(prev.maxX, curr.maxX) - max(prev.minX, curr.minX)
            guard xOverlap > 0 else { continue }
            guard abs(prev.dominantFontSize - curr.dominantFontSize) <= max(1.5, bodyFontSize * 0.16) else { continue }
            let dy = prev.midY - curr.midY
            if dy >= minDy && dy <= maxDy {
                samples.append(dy)
                let key = Int((dy * 2.0).rounded())
                bucketCounts[key, default: 0] += 1
            }
        }
        if let mode = bucketCounts.max(by: { a, b in
            if a.value != b.value { return a.value < b.value }
            return a.key > b.key // 平票时取较紧常规行距
        }), mode.value >= 2 {
            return CGFloat(mode.key) * 0.5
        }
        if !samples.isEmpty {
            let sorted = samples.sorted()
            return sorted[sorted.count / 3]
        }
        return bodyFontSize * 1.25
    }

    private static func evaluateMathReasons(
        for info: FragInfo,
        cleanedText: String,
        lineMainFontSize: CGFloat,
        lineMainMidY: CGFloat
    ) -> [MathSpanReason] {
        var reasons: [MathSpanReason] = []
        if let style = info.frag.style {
            if style.isMathFont { reasons.append(.mathFont) }
            if style.isType3Font { reasons.append(.type3Font) }
            if style.hasMissingCMap { reasons.append(.missingCMap) }
            if style.textRise > 0.5 {
                reasons.append(.superscript)
            } else if style.textRise < -0.5 {
                reasons.append(.subscriptOffset)
            }
        }
        if !reasons.contains(.superscript) && !reasons.contains(.subscriptOffset) {
            if info.fontSize <= lineMainFontSize * 0.82 && lineMainFontSize > 4.0 {
                if info.midY > lineMainMidY + lineMainFontSize * 0.14 {
                    reasons.append(.superscript)
                } else if info.midY < lineMainMidY - lineMainFontSize * 0.14 {
                    reasons.append(.subscriptOffset)
                }
            }
        }
        if containsMathOperatorSymbol(cleanedText) {
            reasons.append(.mathSymbol)
        }
        return reasons
    }

    private static func containsMathOperatorSymbol(_ text: String) -> Bool {
        for scalar in text.unicodeScalars {
            let v = scalar.value
            if (0x2200...0x22FF).contains(v) // Mathematical Operators
                || (0x2190...0x21FF).contains(v) // Arrows
                || (0x27C0...0x27EF).contains(v) // Misc Math Symbols-A
                || (0x2980...0x29FF).contains(v) // Misc Math Symbols-B
                || (0x2A00...0x2AFF).contains(v) // Supplemental Math Operators
                || (0x0391...0x03C9).contains(v) // Greek Letters (α..ω, Α..Ω)
                || v == 0x00B1 || v == 0x00D7 || v == 0x00F7 // ± × ÷
                || v == 0x2032 || v == 0x2033 // ′ ″
            {
                return true
            }
        }
        return false
    }

    private static func deduplicateSortedCoords(_ values: [CGFloat], tolerance: CGFloat) -> [CGFloat] {
        guard !values.isEmpty else { return [] }
        let sorted = values.sorted()
        var out: [CGFloat] = [sorted[0]]
        for v in sorted.dropFirst() {
            if let last = out.last, abs(v - last) > tolerance {
                out.append(v)
            }
        }
        return out
    }

    private static func spansMatchColumnStructure(
        _ a: [CohesiveSpan],
        _ b: [CohesiveSpan],
        contentWidth: CGFloat
    ) -> Bool {
        guard a.count == b.count, !a.isEmpty else { return false }
        let edgeTol = max(22.0, contentWidth * 0.05)
        for (sa, sb) in zip(a, b) {
            let wa = sa.maxX - sa.minX
            let wb = sb.maxX - sb.minX
            let similarWidth = max(wa, wb) <= min(wa, wb) * 2.2 + 20.0
            let alignedEdge = abs(sa.minX - sb.minX) <= edgeTol || abs(sa.maxX - sb.maxX) <= edgeTol
            let overlap = max(0.0, min(sa.maxX, sb.maxX) - max(sa.minX, sb.minX))
            let hasOverlap = min(wa, wb) > 0 && overlap >= min(wa, wb) * 0.45
            if !similarWidth || (!alignedEdge && !hasOverlap) {
                return false
            }
        }
        return true
    }

    private static func isEdgeMarginLabelColumn(
        splitX: CGFloat,
        isRightSide: Bool,
        lines: [PhysicalLine],
        spanWidth: CGFloat,
        pageWidth: CGFloat,
        maxWordGap: CGFloat,
        verticalBarriers: [LayoutGraphicBarrier]
    ) -> Bool {
        var sideRows: [(side: [FragInfo], hasMain: Bool, midY: CGFloat)] = []
        for line in lines {
            let side = line.fragments.filter { isRightSide ? ($0.midX >= splitX) : ($0.midX < splitX) }
            guard !side.isEmpty else { continue }
            let main = line.fragments.filter { isRightSide ? ($0.midX < splitX) : ($0.midX >= splitX) }
            sideRows.append((side, !main.isEmpty, line.midY))
        }
        guard sideRows.count >= 2 else { return false }

        let alignedCount = sideRows.filter(\.hasMain).count
        guard alignedCount >= 2, Double(alignedCount) / Double(sideRows.count) >= 0.65 else {
            return false
        }

        let refWidth = max(spanWidth, pageWidth * 0.72)
        var totalSideWidth: CGFloat = 0
        var matchedCount = 0
        for entry in sideRows {
            let minX = entry.side.map(\.minX).min() ?? 0
            let maxX = entry.side.map(\.maxX).max() ?? 0
            let rowWidth = max(0, maxX - minX)
            if rowWidth > refWidth * 0.18 {
                return false
            }
            totalSideWidth += rowWidth

            let spans = mergeCohesiveSpans(in: entry.side, maxWordGap: maxWordGap, verticalBarriers: verticalBarriers, y: entry.midY)
            guard spans.count == 1 else { return false }
            let compact = entry.side.map { $0.frag.text.trimmingCharacters(in: .whitespacesAndNewlines) }.joined()
            guard compact.count <= 18 else { return false }
            if isShortMarginOrEquationLabel(compact) {
                matchedCount += 1
            }
        }

        let avgSideWidth = totalSideWidth / CGFloat(sideRows.count)
        guard avgSideWidth < refWidth * 0.12 else { return false }

        if sideRows.count <= 3 {
            return matchedCount == sideRows.count
        }
        return Double(matchedCount) / Double(sideRows.count) >= 0.85
    }

    private static func isShortMarginOrEquationLabel(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 16 else { return false }

        let pairs: [(Character, Character)] = [("(", ")"), ("[", "]"), ("{", "}"), ("（", "）"), ("【", "】")]
        for (openCh, closeCh) in pairs {
            if trimmed.first == openCh && trimmed.last == closeCh && trimmed.count >= 3 {
                let inner = String(trimmed.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
                guard !inner.isEmpty, inner.count <= 12 else { return false }
                let allowedInner = inner.unicodeScalars.allSatisfy { scalar in
                    let v = scalar.value
                    return (0x0030...0x0039).contains(v)
                        || (0x0041...0x005A).contains(v)
                        || (0x0061...0x007A).contains(v)
                        || v == 0x002E || v == 0x002D || v == 0x003A || v == 0x002C || v == 0x0020
                }
                guard allowedInner else { return false }
                if inner.contains(where: \.isNumber) {
                    return inner.filter(\.isLetter).count <= 3
                }
                return inner.count <= 3 && inner.allSatisfy(\.isLetter)
            }
        }

        guard trimmed.contains(where: \.isNumber), trimmed.count <= 10 else { return false }
        guard trimmed.filter(\.isLetter).count <= 2 else { return false }
        return trimmed.unicodeScalars.allSatisfy { scalar in
            let v = scalar.value
            return (0x0030...0x0039).contains(v)
                || (0x0041...0x005A).contains(v)
                || (0x0061...0x007A).contains(v)
                || v == 0x002E || v == 0x002D || v == 0x0029 || v == 0x005D
        }
    }

    // MARK: - String Normalization & Mapping Helpers

    /// 判定相邻字符是否属于天然紧贴的标点/撇号边界（避免给 `position.`、`(Figure 5.20).`、`we’re` 插入多余空格）。
    public static func isGluedPunctuationPair(prev: String, next: String) -> Bool {
        guard let lastCh = prev.last, let firstCh = next.first else { return false }
        let openingSet: Set<Character> = ["(", "[", "{", "“", "‘", "（", "【", "《", "—", "–"]
        let closingSet: Set<Character> = [".", ",", ";", ":", "!", "?", ")", "]", "}", "”", "’", "，", "。", "；", "：", "！", "？", "）", "】", "》"]
        let apostrophes: Set<Character> = ["'", "’"]
        if openingSet.contains(lastCh) || closingSet.contains(firstCh) {
            return true
        }
        if apostrophes.contains(lastCh) && firstCh.isLetter {
            return true
        }
        if lastCh == "-" && firstCh.isLetter && prev.count >= 2 {
            return true
        }
        if lastCh.isNumber && firstCh == "." || lastCh == "." && firstCh.isNumber {
            return true
        }
        return false
    }

    private static func isSpaceScalar(_ scalar: UnicodeScalar) -> Bool {
        if CharacterSet.whitespaces.contains(scalar) { return true }
        switch scalar.value {
        case 0x00A0, 0x1680, 0x2000...0x200B, 0x202F, 0x205F, 0x3000, 0xFEFF:
            return true
        default:
            return false
        }
    }

    private static func shouldJoinHyphenated(currentLine: String, nextLine: String) -> Bool {
        let trimmedCur = currentLine.trimmingCharacters(in: .whitespaces)
        let trimmedNext = nextLine.trimmingCharacters(in: .whitespaces)
        guard trimmedCur.count >= 2,
              let lastChar = trimmedCur.last,
              lastChar == "-" || lastChar == "\u{00AD}",
              let beforeHyphen = trimmedCur.dropLast().last,
              beforeHyphen.isLetter,
              let nextFirst = trimmedNext.first,
              nextFirst.isLetter && nextFirst.isLowercase else {
            return false
        }
        return true
    }

    private static func trimmedTrailingWhitespaceUTF16Length(in line: String) -> Int {
        let ns = line as NSString
        var idx = ns.length
        while idx > 0 {
            let scalarVal = ns.character(at: idx - 1)
            if let scalar = UnicodeScalar(scalarVal), CharacterSet.whitespaces.contains(scalar) {
                idx -= 1
            } else {
                break
            }
        }
        return idx
    }

    private static func leadingWhitespaceUTF16Offset(in line: String) -> Int {
        let ns = line as NSString
        var idx = 0
        while idx < ns.length {
            let scalarVal = ns.character(at: idx)
            if let scalar = UnicodeScalar(scalarVal), CharacterSet.whitespaces.contains(scalar) {
                idx += 1
            } else {
                break
            }
        }
        return idx
    }

    private static func lastTokenStartUTF16Offset(in line: String, endOffset: Int) -> Int {
        let ns = line as NSString
        var idx = min(endOffset, ns.length)
        while idx > 0 {
            let scalarVal = ns.character(at: idx - 1)
            if let scalar = UnicodeScalar(scalarVal), CharacterSet.whitespaces.contains(scalar) {
                break
            }
            idx -= 1
        }
        return idx
    }

    private static func firstTokenEndUTF16Offset(in line: String, startOffset: Int) -> Int {
        let ns = line as NSString
        var idx = max(0, startOffset)
        while idx < ns.length {
            let scalarVal = ns.character(at: idx)
            if let scalar = UnicodeScalar(scalarVal), CharacterSet.whitespaces.contains(scalar) {
                break
            }
            idx += 1
        }
        return idx
    }

    private static func collapseInternalSpaces(in line: String, baseReadingLocation: Int) -> [(String, UTF16Range)] {
        var result: [(String, UTF16Range)] = []
        let ns = line as NSString
        var i = 0
        while i < ns.length {
            let ch = ns.character(at: i)
            let isSpace = UnicodeScalar(ch).map(isSpaceScalar) ?? false
            let start = i
            if isSpace {
                while i < ns.length {
                    let c = ns.character(at: i)
                    let sp = UnicodeScalar(c).map(isSpaceScalar) ?? false
                    if !sp { break }
                    i += 1
                }
                result.append((" ", UTF16Range(location: baseReadingLocation + start, length: i - start)))
            } else {
                while i < ns.length {
                    let c = ns.character(at: i)
                    let sp = UnicodeScalar(c).map(isSpaceScalar) ?? false
                    if sp { break }
                    i += 1
                }
                let sub = ns.substring(with: NSRange(location: start, length: i - start))
                result.append((sub, UTF16Range(location: baseReadingLocation + start, length: i - start)))
            }
        }
        return result
    }

    private static func appendCollapsed(
        rawText: String,
        readingStart: Int,
        normalizedText: inout String,
        mappingEntries: inout [NormalizedMappingEntry]
    ) {
        let chunks = collapseInternalSpaces(in: rawText, baseReadingLocation: readingStart)
        for (chunkStr, readingRange) in chunks {
            let normStart = normalizedText.utf16.count
            normalizedText.append(chunkStr)
            let normLen = normalizedText.utf16.count - normStart
            let isCollapsed = normLen != readingRange.length
            mappingEntries.append(
                NormalizedMappingEntry(
                    normalizedRange: UTF16Range(location: normStart, length: normLen),
                    readingRange: readingRange,
                    isHyphenJoin: isCollapsed
                )
            )
        }
    }
}
