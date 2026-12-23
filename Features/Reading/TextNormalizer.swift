import CoreGraphics
import Foundation

/// 原始几何片段输入（未做跨栏排序前）。
public struct RawTextFragment: Hashable, Sendable {
    public let pageIndex: Int
    public let text: String
    public let bounds: PDFPageRect
    public let followedByWhitespaceInSource: Bool

    public init(
        pageIndex: Int,
        text: String,
        bounds: PDFPageRect,
        followedByWhitespaceInSource: Bool = false
    ) {
        self.pageIndex = pageIndex
        self.text = text
        self.bounds = bounds
        self.followedByWhitespaceInSource = followedByWhitespaceInSource
    }
}

/// 负责视觉行聚类、双栏/多栏阅读顺序恢复、以及 Reading -> Normalized 双向偏移表构造。
public enum TextNormalizer {

    /// 将同一页上无序、分栏或表格多列的原始片段恢复为符合阅读习惯的视觉行列表（支持通栏分隔带 + 2/3/4 栏自动识别）。
    public static func restoreReadingLines(from fragments: [RawTextFragment], pageWidth: CGFloat) -> [[RawTextFragment]] {
        restoreReadingLinesWithColumnCount(from: fragments, pageWidth: pageWidth).lines
    }

    /// 恢复阅读行序并返回检测到的最大并发栏数（供 `PageExtractionMetadata.columnCount` 记录）。
    public static func restoreReadingLinesWithColumnCount(
        from fragments: [RawTextFragment],
        pageWidth: CGFloat
    ) -> (lines: [[RawTextFragment]], columnCount: Int) {
        let nonEmpty = fragments.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard !nonEmpty.isEmpty else { return ([], 1) }

        // 1. 分离极窄竖向旋转边距标签（如左侧竖排目录标题），防止破坏主版心 X 投影
        let verticalMarginLabels = nonEmpty.filter { frag in
            let r = frag.bounds.cgRect
            return r.height > max(26.0, r.width * 2.5)
                && (r.midX < pageWidth * 0.08 || r.midX > pageWidth * 0.92)
        }
        let mainFrags = nonEmpty.filter { frag in
            let r = frag.bounds.cgRect
            let isVertLabel = r.height > max(26.0, r.width * 2.5)
                && (r.midX < pageWidth * 0.08 || r.midX > pageWidth * 0.92)
            return !isVertLabel
        }
        guard !mainFrags.isEmpty else {
            return (groupIntoLines(nonEmpty), 1)
        }

        let contentMinX = mainFrags.map(\.bounds.x).min() ?? 0
        let contentMaxX = mainFrags.map { $0.bounds.x + $0.bounds.width }.max() ?? pageWidth
        let contentWidth = max(1.0, contentMaxX - contentMinX)

        let heights = mainFrags.map(\.bounds.height).filter { $0 > 1.0 }.sorted()
        let medianH = heights.isEmpty ? 11.0 : heights[heights.count / 2]
        let estimatedSpaceW = max(3.0, medianH * 0.28)

        // 2. 先聚类成物理视觉行
        let physicalLines = groupIntoLines(mainFrags)

        // 3. 结合同页正词距分布与字体高度自适应计算 span 合并阈值：
        //    使紧凑扫描表格中 12pt 级列间白隙稳定切分为独立 span，同时不误切普通词间微隙或齐行宽空格
        var intraWordGaps: [CGFloat] = []
        for line in physicalLines where line.count >= 2 {
            for idx in 1..<line.count {
                let prev = line[idx - 1]
                let curr = line[idx]
                let gap = curr.bounds.x - (prev.bounds.x + prev.bounds.width)
                if gap > 0.5 && gap <= max(8.5, medianH * 0.85) {
                    intraWordGaps.append(gap)
                }
            }
        }
        let wordSpanGapThreshold: CGFloat = {
            if !intraWordGaps.isEmpty {
                let sortedGaps = intraWordGaps.sorted()
                let p75 = sortedGaps[min(sortedGaps.count - 1, (sortedGaps.count * 3) / 4)]
                let adaptive = max(p75 * 2.05, medianH * 0.98)
                return max(9.0, min(max(11.5, medianH * 1.35), adaptive))
            } else {
                return max(9.5, min(13.5, medianH * 1.15))
            }
        }()

        // 4. 全局预探测强垂直槽道候选（仅用含 >= 2 独立块的多栏行投影，避免居中跨栏分隔条遮挡垂直槽道）
        let globalSplitCandidates = detectColumnSplitXs(
            in: mainFrags,
            physicalLines: physicalLines,
            minX: contentMinX,
            maxX: contentMaxX,
            estimatedSpaceWidth: estimatedSpaceW,
            pageWidth: pageWidth,
            maxWordGap: wordSpanGapThreshold,
            useMultiSpanProjectionOnly: true
        )

        // 5. Step A：检测宽幅通栏分隔带（单块 > 70% 版心、横跨强垂直槽道、或顶部/底部双端页眉页脚）
        let contentMinY = mainFrags.map(\.bounds.y).min() ?? 0
        let contentMaxY = mainFrags.map { $0.bounds.y + $0.bounds.height }.max() ?? 1
        let contentHeight = max(1.0, contentMaxY - contentMinY)
        var lineIsBanner = [Bool](repeating: false, count: physicalLines.count)

        for (lineIdx, line) in physicalLines.enumerated() {
            let spans = mergeCohesiveSpans(in: line, maxWordGap: wordSpanGapThreshold)
            guard !spans.isEmpty else { continue }

            // 5a. 若整行连成一个块且宽度超过版心 70%
            let maxSpanWidth = spans.map { $0.maxX - $0.minX }.max() ?? 0
            if spans.count == 1 && maxSpanWidth > contentWidth * 0.70 {
                lineIsBanner[lineIdx] = true
                continue
            }

            // 5b. 若行内存在横跨全局主栏沟槽的连续块（单块或页眉右侧长标题横跨多栏槽道），且邻近行呈分栏排列
            if !globalSplitCandidates.isEmpty {
                let crossesGlobalSplit = spans.contains { span in
                    globalSplitCandidates.contains { sx in
                        span.minX < sx - 6.0 && span.maxX > sx + 6.0
                    }
                }
                if crossesGlobalSplit {
                    let windowStart = max(0, lineIdx - 4)
                    let windowEnd = min(physicalLines.count - 1, lineIdx + 4)
                    let nearbyHasColumnarLines = (windowStart...windowEnd).contains { idx in
                        guard idx != lineIdx else { return false }
                        let neighborSpans = mergeCohesiveSpans(in: physicalLines[idx], maxWordGap: wordSpanGapThreshold)
                        guard neighborSpans.count >= 2 else { return false }
                        return !neighborSpans.contains { ns in
                            globalSplitCandidates.contains { sx in ns.minX < sx - 6.0 && ns.maxX > sx + 6.0 }
                        }
                    }
                    if nearbyHasColumnarLines {
                        lineIsBanner[lineIdx] = true
                        continue
                    }
                }
            }

            // 5c. 顶部/底部双端页眉页脚（如左侧页码 + 右侧章名）：位于页面边缘且左右分布在版心两侧，且不与相邻行构成对齐同宽窄栏
            if let firstSpan = spans.first, let lastSpan = spans.last, spans.count >= 2 {
                let lineMinX = firstSpan.minX
                let lineMaxX = lastSpan.maxX
                let lineSpanWidth = lineMaxX - lineMinX
                let lineMidY = line.map(\.bounds.cgRect.midY).reduce(0, +) / CGFloat(line.count)
                let isTopEdge = lineMidY >= contentMaxY - contentHeight * 0.10
                    || (lineIdx == 0 && lineMidY >= contentMaxY - contentHeight * 0.14)
                let isBottomEdge = lineMidY <= contentMinY + contentHeight * 0.10
                    || (lineIdx == physicalLines.count - 1 && lineMidY <= contentMinY + contentHeight * 0.14)
                let spansBothSides = lineSpanWidth > contentWidth * 0.65
                    && lineMinX <= contentMinX + contentWidth * 0.20
                    && lineMaxX >= contentMaxX - contentWidth * 0.20

                if (isTopEdge || isBottomEdge) && spansBothSides {
                    let neighborIndices: [Int] = {
                        if isTopEdge && lineIdx + 1 < physicalLines.count { return [lineIdx + 1] }
                        if isBottomEdge && lineIdx - 1 >= 0 { return [lineIdx - 1] }
                        return []
                    }()
                    let hasAlignedNeighborColumns = neighborIndices.contains { nIdx in
                        let nSpans = mergeCohesiveSpans(in: physicalLines[nIdx], maxWordGap: wordSpanGapThreshold)
                        return spansMatchColumnStructure(spans, nSpans, contentWidth: contentWidth)
                    }
                    if !hasAlignedNeighborColumns {
                        lineIsBanner[lineIdx] = true
                        continue
                    }
                }
            }
        }

        // 若所有行都呈单栏通栏（例如普通单栏书籍），直接返回物理行序
        let nonBannerLinesCount = lineIsBanner.filter { !$0 }.count
        if nonBannerLinesCount < 2 {
            var out = physicalLines
            if !verticalMarginLabels.isEmpty {
                out.append(contentsOf: groupIntoLines(verticalMarginLabels))
            }
            return (out, 1)
        }

        // 5. 按通栏分隔带切分为互不干扰的独立水平带，并在带内按列主序还原
        enum Segment {
            case banner([RawTextFragment])
            case band([[RawTextFragment]])
        }
        var segments: [Segment] = []
        var currentBand: [[RawTextFragment]] = []
        for (idx, line) in physicalLines.enumerated() {
            if lineIsBanner[idx] {
                if !currentBand.isEmpty {
                    segments.append(.band(currentBand))
                    currentBand.removeAll(keepingCapacity: true)
                }
                segments.append(.banner(line))
            } else {
                currentBand.append(line)
            }
        }
        if !currentBand.isEmpty {
            segments.append(.band(currentBand))
        }

        var orderedLines: [[RawTextFragment]] = []
        var maxDetectedColumns = 1

        for seg in segments {
            switch seg {
            case .banner(let bannerLine):
                orderedLines.append(bannerLine)
            case .band(let bandLines):
                guard bandLines.count >= 2 else {
                    orderedLines.append(contentsOf: bandLines)
                    continue
                }
                let bandFrags = bandLines.flatMap { $0 }
                let bandMinX = bandFrags.map(\.bounds.x).min() ?? contentMinX
                let bandMaxX = bandFrags.map { $0.bounds.x + $0.bounds.width }.max() ?? contentMaxX
                let splitXs = detectColumnSplitXs(
                    in: bandFrags,
                    physicalLines: bandLines,
                    minX: bandMinX,
                    maxX: bandMaxX,
                    estimatedSpaceWidth: estimatedSpaceW,
                    pageWidth: pageWidth,
                    maxWordGap: wordSpanGapThreshold,
                    useMultiSpanProjectionOnly: false
                )

                if !splitXs.isEmpty {
                    var buckets = Array(repeating: [RawTextFragment](), count: splitXs.count + 1)
                    for frag in bandFrags {
                        let mid = frag.bounds.cgRect.midX
                        var colIdx = splitXs.count
                        for (i, sx) in splitXs.enumerated() where mid < sx {
                            colIdx = i
                            break
                        }
                        buckets[colIdx].append(frag)
                    }
                    let populatedCols = buckets.filter { !$0.isEmpty }
                    if populatedCols.count >= 2 {
                        maxDetectedColumns = max(maxDetectedColumns, populatedCols.count)
                        for bucket in buckets where !bucket.isEmpty {
                            orderedLines.append(contentsOf: groupIntoLines(bucket))
                        }
                        continue
                    }
                }
                orderedLines.append(contentsOf: bandLines)
            }
        }

        if !verticalMarginLabels.isEmpty {
            orderedLines.append(contentsOf: groupIntoLines(verticalMarginLabels))
        }
        return (orderedLines, maxDetectedColumns)
    }

    private struct CohesiveSpan {
        let minX: CGFloat
        let maxX: CGFloat
        let fragments: [RawTextFragment]
    }

    private static func mergeCohesiveSpans(in line: [RawTextFragment], maxWordGap: CGFloat) -> [CohesiveSpan] {
        guard let first = line.first else { return [] }
        var spans: [CohesiveSpan] = []
        var curFrags = [first]
        var curMinX = first.bounds.x
        var curMaxX = first.bounds.x + first.bounds.width

        for frag in line.dropFirst() {
            let fx = frag.bounds.x
            let fMax = fx + frag.bounds.width
            if fx - curMaxX <= maxWordGap {
                curFrags.append(frag)
                curMinX = min(curMinX, fx)
                curMaxX = max(curMaxX, fMax)
            } else {
                spans.append(CohesiveSpan(minX: curMinX, maxX: curMaxX, fragments: curFrags))
                curFrags = [frag]
                curMinX = fx
                curMaxX = fMax
            }
        }
        spans.append(CohesiveSpan(minX: curMinX, maxX: curMaxX, fragments: curFrags))
        return spans
    }

    private static func detectColumnSplitXs(
        in fragments: [RawTextFragment],
        physicalLines: [[RawTextFragment]],
        minX: CGFloat,
        maxX: CGFloat,
        estimatedSpaceWidth: CGFloat,
        pageWidth: CGFloat,
        maxWordGap: CGFloat,
        useMultiSpanProjectionOnly: Bool
    ) -> [CGFloat] {
        let spanWidth = max(1.0, maxX - minX)
        guard spanWidth > 120.0, physicalLines.count >= 2 else { return [] }

        let bucketCount = 240
        let bucketWidth = spanWidth / CGFloat(bucketCount)
        var histogram = [Int](repeating: 0, count: bucketCount)

        let evaluationLines: [[RawTextFragment]]
        if useMultiSpanProjectionOnly {
            let multiSpanLines = physicalLines.filter { mergeCohesiveSpans(in: $0, maxWordGap: maxWordGap).count >= 2 }
            guard multiSpanLines.count >= 2 else { return [] }
            for row in multiSpanLines {
                for span in mergeCohesiveSpans(in: row, maxWordGap: maxWordGap) {
                    if (span.maxX - span.minX) >= spanWidth * 0.52 { continue }
                    let startB = max(0, min(bucketCount - 1, Int((span.minX - minX) / bucketWidth)))
                    let endB = max(0, min(bucketCount - 1, Int((span.maxX - minX) / bucketWidth)))
                    for b in startB...endB {
                        histogram[b] += 1
                    }
                }
            }
            evaluationLines = multiSpanLines
        } else {
            for frag in fragments {
                if frag.bounds.width >= spanWidth * 0.52 { continue }
                let startB = max(0, min(bucketCount - 1, Int((frag.bounds.x - minX) / bucketWidth)))
                let endB = max(0, min(bucketCount - 1, Int((frag.bounds.x + frag.bounds.width - minX) / bucketWidth)))
                for b in startB...endB {
                    histogram[b] += 1
                }
            }
            evaluationLines = physicalLines
        }

        let minGapWidth = max(8.5, max(1.3 * estimatedSpaceWidth, min(pageWidth, spanWidth) * 0.012))
        var candidates: [CGFloat] = []
        var curStart: Int?
        for b in 0..<bucketCount {
            if histogram[b] == 0 {
                if curStart == nil { curStart = b }
            } else if let start = curStart {
                let x0 = minX + CGFloat(start) * bucketWidth
                let x1 = minX + CGFloat(b) * bucketWidth
                let mid = (x0 + x1) * 0.5
                if (x1 - x0) >= minGapWidth,
                   mid > minX + spanWidth * 0.10,
                   mid < maxX - spanWidth * 0.10 {
                    candidates.append(mid)
                }
                curStart = nil
            }
        }

        guard !candidates.isEmpty else { return [] }
        let totalRows = evaluationLines.count
        var verified = candidates.filter { sx in
            // 1. 贯穿率要求：该槽道必须贯穿带内 >= 65% 的文本行（即这些行不横跨 sx）
            let clearRows = evaluationLines.filter { row in
                !row.contains { frag in
                    frag.bounds.x < sx - 1.5 && (frag.bounds.x + frag.bounds.width) > sx + 1.5
                }
            }.count
            guard Double(clearRows) / Double(totalRows) >= 0.65 else { return false }

            // 2. 并列确认：至少 >= 2 行在槽道两侧同时存在内容，避免单栏左缩进误判
            let parallelRows = evaluationLines.filter { row in
                let hasLeft = row.contains { ($0.bounds.x + $0.bounds.width) <= sx + 2.0 && $0.bounds.width < spanWidth * 0.58 }
                let hasRight = row.contains { $0.bounds.x >= sx - 2.0 && $0.bounds.width < spanWidth * 0.58 }
                return hasLeft && hasRight
            }.count
            return parallelRows >= 2
        }

        // 3. 过滤右对齐公式号 / 左侧边注编号导致的伪分栏（例如单栏公式右侧的 (1.4)、(1.5)、[12]）
        while let rightmostSplit = verified.last,
              isEdgeMarginLabelColumn(
                  splitX: rightmostSplit,
                  isRightSide: true,
                  rows: evaluationLines,
                  spanWidth: spanWidth,
                  pageWidth: pageWidth,
                  maxWordGap: maxWordGap
              ) {
            verified.removeLast()
        }
        while let leftmostSplit = verified.first,
              isEdgeMarginLabelColumn(
                  splitX: leftmostSplit,
                  isRightSide: false,
                  rows: evaluationLines,
                  spanWidth: spanWidth,
                  pageWidth: pageWidth,
                  maxWordGap: maxWordGap
              ) {
            verified.removeFirst()
        }

        return Array(verified.prefix(4))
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
        rows: [[RawTextFragment]],
        spanWidth: CGFloat,
        pageWidth: CGFloat,
        maxWordGap: CGFloat
    ) -> Bool {
        var sideRows: [(side: [RawTextFragment], hasMain: Bool)] = []
        for row in rows {
            let side = row.filter { isRightSide ? ($0.bounds.cgRect.midX >= splitX) : ($0.bounds.cgRect.midX < splitX) }
            guard !side.isEmpty else { continue }
            let main = row.filter { isRightSide ? ($0.bounds.cgRect.midX < splitX) : ($0.bounds.cgRect.midX >= splitX) }
            sideRows.append((side.sorted { $0.bounds.x < $1.bounds.x }, !main.isEmpty))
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
            let minX = entry.side.map(\.bounds.x).min() ?? 0
            let maxX = entry.side.map { $0.bounds.x + $0.bounds.width }.max() ?? 0
            let rowWidth = max(0, maxX - minX)
            if rowWidth > refWidth * 0.18 {
                return false
            }
            totalSideWidth += rowWidth

            let spans = mergeCohesiveSpans(in: entry.side, maxWordGap: maxWordGap)
            guard spans.count == 1 else { return false }
            let compact = entry.side.map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }.joined()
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

    /// 构造完整的三层文本映射快照（Original / Reading / Normalized）。
    public static func buildPageTextLayer(
        pageIndex: Int,
        sourceKind: TextExtractionSource,
        fragments: [RawTextFragment],
        pageWidth: CGFloat,
        extractionMetadata: PageExtractionMetadata? = nil
    ) -> PageTextLayer {
        let (orderedLines, columnCount) = restoreReadingLinesWithColumnCount(from: fragments, pageWidth: pageWidth)

        var readingText = ""
        var originalRuns: [OriginalTextRun] = []
        var lineRecords: [(text: String, readingRange: UTF16Range)] = []

        for (lineIdx, lineFragments) in orderedLines.enumerated() {
            if lineIdx > 0 {
                readingText.append("\n")
            }
            let lineStartUTF16 = readingText.utf16.count
            var previousFrag: RawTextFragment?

            for (fragIdx, frag) in lineFragments.enumerated() {
                let cleanedFrag = frag.text.trimmingCharacters(in: .newlines)
                guard !cleanedFrag.isEmpty else { continue }

                if fragIdx > 0, let prev = previousFrag {
                    let previousEndX = prev.bounds.x + prev.bounds.width
                    let gap = frag.bounds.x - previousEndX
                    let avgCharW = max(2.0, frag.bounds.width / CGFloat(max(1, cleanedFrag.count)))
                    let refH = max(6.0, min(prev.bounds.height, frag.bounds.height))
                    let isTightPunct = isGluedPunctuationPair(prev: prev.text, next: cleanedFrag)
                    let spaceThreshold = isTightPunct ? max(1.8, refH * 0.28) : max(0.85, min(avgCharW * 0.22, refH * 0.145))
                    // 优先尊重原生空格标记；无标记时按字高与字宽双基准精确补空格（避免宽字母或紧凑公式漏空格）
                    let needsSpace = prev.followedByWhitespaceInSource || (gap > spaceThreshold)
                    if needsSpace && !readingText.hasSuffix(" ") && !cleanedFrag.hasPrefix(" ") {
                        readingText.append(" ")
                    }
                }

                let runStartUTF16 = readingText.utf16.count
                readingText.append(cleanedFrag)
                let runLengthUTF16 = readingText.utf16.count - runStartUTF16

                originalRuns.append(
                    OriginalTextRun(
                        pageIndex: pageIndex,
                        text: cleanedFrag,
                        bounds: frag.bounds,
                        readingRange: UTF16Range(location: runStartUTF16, length: runLengthUTF16)
                    )
                )
                previousFrag = frag
            }

            let lineEndUTF16 = readingText.utf16.count
            let lineSlice = UTF16Range(location: lineStartUTF16, length: max(0, lineEndUTF16 - lineStartUTF16))
            lineRecords.append((lineSlice.substring(in: readingText), lineSlice))
        }

        // 从 ReadingText 生成 NormalizedText，并保留严格区间映射
        var normalizedText = ""
        var mappingEntries: [NormalizedMappingEntry] = []

        var i = 0
        while i < lineRecords.count {
            let current = lineRecords[i]

            // 判断跨行连字符合并：当前行以 [A-Za-z]- 结尾，且下一行以小写字母开头
            let isHyphenBreak: Bool = {
                guard i + 1 < lineRecords.count else { return false }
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

                // 追加下一行剩余部分，或从下一行余下内容继续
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

                // 若后续还有行，插入换行等价空格（除非下一行自己也以连字符结尾；为简单稳妥起见先将 i+1 标记为已并入，且在 i+2 前插入空格）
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

        let resolvedMetadata = extractionMetadata ?? PageExtractionMetadata(
            engineUsed: sourceKind == .visionOCR ? "vision_ocr" : "content_stream",
            columnCount: columnCount,
            usedSecondaryFallback: false,
            visualGapSplitCount: 0
        )

        return PageTextLayer(
            pageIndex: pageIndex,
            sourceKind: sourceKind,
            originalRuns: originalRuns,
            readingText: readingText,
            normalizedText: normalizedText,
            mappingEntries: mappingEntries,
            extractionMetadata: resolvedMetadata
        )
    }

    // MARK: - Private Helpers

    private static func isGluedPunctuationPairInternal(_ prev: String, _ next: String) -> Bool {
        isGluedPunctuationPair(prev: prev, next: next)
    }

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

    private static func groupIntoLines(_ fragments: [RawTextFragment]) -> [[RawTextFragment]] {
        guard !fragments.isEmpty else { return [] }
        // PDF 页面坐标系 Y 向上增大，按 midY 降序聚类到视觉行后，每行内部严格按 X 升序排列
        let sortedByY = fragments.sorted { $0.bounds.cgRect.midY > $1.bounds.cgRect.midY }

        var lines: [[RawTextFragment]] = []
        var lineMidSums: [CGFloat] = []
        for frag in sortedByY {
            if var lastLine = lines.last, !lastLine.isEmpty {
                let avgMidY = lineMidSums[lines.count - 1] / CGFloat(lastLine.count)
                let minH = min(lastLine[0].bounds.height, frag.bounds.height)
                let tolerance = max(5.0, min(14.0, minH * 0.65))
                if abs(frag.bounds.cgRect.midY - avgMidY) <= tolerance {
                    // 垂直紧凑分式/上下堆叠保护：若两碎片横向存在实质重叠（非左右紧邻的上下标 x^2 / A_1）
                    // 且垂直重叠比 <= 0.30、中心 Y 差超过紧凑阈值，严禁强行合并为同一行
                    let fragRect = frag.bounds.cgRect
                    let hasStackedVerticalConflict = lastLine.contains { existing in
                        let existingRect = existing.bounds.cgRect
                        let pairMinH = min(existingRect.height, fragRect.height)
                        guard pairMinH <= 18.0 else { return false }
                        let pairMinW = min(existingRect.width, fragRect.width)
                        let hOverlap = max(0.0, min(existingRect.maxX, fragRect.maxX) - max(existingRect.minX, fragRect.minX))
                        guard pairMinW > 0, hOverlap > max(1.0, pairMinW * 0.30) else { return false }
                        let vOverlap = max(0.0, min(existingRect.maxY, fragRect.maxY) - max(existingRect.minY, fragRect.minY))
                        let vOverlapRatio = pairMinH > 0 ? (vOverlap / pairMinH) : 0.0
                        let midYDiff = abs(fragRect.midY - existingRect.midY)
                        return vOverlapRatio <= 0.30 && midYDiff > max(2.5, pairMinH * 0.42)
                    }
                    if !hasStackedVerticalConflict {
                        lastLine.append(frag)
                        lines[lines.count - 1] = lastLine
                        lineMidSums[lines.count - 1] += frag.bounds.cgRect.midY
                        continue
                    }
                }
            }
            lines.append([frag])
            lineMidSums.append(frag.bounds.cgRect.midY)
        }
        return lines.map { $0.sorted { $0.bounds.x < $1.bounds.x } }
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
