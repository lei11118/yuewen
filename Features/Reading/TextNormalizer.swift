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

    /// 将同一页上无序或分栏的原始片段恢复为符合阅读习惯的视觉行列表。
    public static func restoreReadingLines(from fragments: [RawTextFragment], pageWidth: CGFloat) -> [[RawTextFragment]] {
        let nonEmpty = fragments.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard !nonEmpty.isEmpty else { return [] }

        // 先尝试检测是否存在双栏分界沟槽（例如学术论文双栏排版）。
        if let splitX = detectTwoColumnSplitX(fragments: nonEmpty, pageWidth: pageWidth) {
            let leftFragments = nonEmpty.filter { $0.bounds.cgRect.midX < splitX && $0.bounds.width < pageWidth * 0.65 }
            let rightFragments = nonEmpty.filter { $0.bounds.cgRect.midX >= splitX && $0.bounds.width < pageWidth * 0.65 }
            let fullWidthFragments = nonEmpty.filter { $0.bounds.width >= pageWidth * 0.65 }

            if leftFragments.count >= 2 && rightFragments.count >= 2 {
                let colTopY = max(
                    leftFragments.map(\.bounds.cgRect.maxY).max() ?? 0,
                    rightFragments.map(\.bounds.cgRect.maxY).max() ?? 0
                )
                let colBottomY = min(
                    leftFragments.map(\.bounds.cgRect.minY).min() ?? 0,
                    rightFragments.map(\.bounds.cgRect.minY).min() ?? 0
                )
                let topBanners = fullWidthFragments.filter { $0.bounds.cgRect.midY > colTopY }
                let bottomFooters = fullWidthFragments.filter { $0.bounds.cgRect.midY < colBottomY }

                return groupIntoLines(topBanners)
                    + groupIntoLines(leftFragments)
                    + groupIntoLines(rightFragments)
                    + groupIntoLines(bottomFooters)
            }
        }

        return groupIntoLines(nonEmpty)
    }

    /// 构造完整的三层文本映射快照（Original / Reading / Normalized）。
    public static func buildPageTextLayer(
        pageIndex: Int,
        sourceKind: TextExtractionSource,
        fragments: [RawTextFragment],
        pageWidth: CGFloat
    ) -> PageTextLayer {
        let orderedLines = restoreReadingLines(from: fragments, pageWidth: pageWidth)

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

        return PageTextLayer(
            pageIndex: pageIndex,
            sourceKind: sourceKind,
            originalRuns: originalRuns,
            readingText: readingText,
            normalizedText: normalizedText,
            mappingEntries: mappingEntries
        )
    }

    // MARK: - Private Helpers

    private static func detectTwoColumnSplitX(fragments: [RawTextFragment], pageWidth: CGFloat) -> CGFloat? {
        guard pageWidth > 100 else { return nil }
        let midLow = pageWidth * 0.38
        let midHigh = pageWidth * 0.62
        let bucketCount = 40
        let bucketWidth = pageWidth / CGFloat(bucketCount)
        var histogram = [Int](repeating: 0, count: bucketCount)

        for frag in fragments {
            // 忽略跨越页面大半宽度的通栏标题
            if frag.bounds.width >= pageWidth * 0.60 { continue }
            let startBucket = max(0, min(bucketCount - 1, Int(frag.bounds.x / bucketWidth)))
            let endBucket = max(0, min(bucketCount - 1, Int((frag.bounds.x + frag.bounds.width) / bucketWidth)))
            for b in startBucket...endBucket {
                histogram[b] += 1
            }
        }

        var bestStart: Int?
        var bestLen = 0
        var curStart: Int?
        for b in 0..<bucketCount {
            let centerX = (CGFloat(b) + 0.5) * bucketWidth
            let inMiddleBand = centerX >= midLow && centerX <= midHigh
            if histogram[b] == 0 && inMiddleBand {
                if curStart == nil { curStart = b }
            } else {
                if let start = curStart {
                    let len = b - start
                    if len > bestLen {
                        bestLen = len
                        bestStart = start
                    }
                    curStart = nil
                }
            }
        }
        if let start = curStart {
            let len = bucketCount - start
            if len > bestLen {
                bestLen = len
                bestStart = start
            }
        }

        guard let gutterStart = bestStart, CGFloat(bestLen) * bucketWidth >= 16.0 else {
            return nil
        }
        let splitX = (CGFloat(gutterStart) + CGFloat(bestLen) * 0.5) * bucketWidth

        // 严格校验：必须至少存在 2 个不同 Y 行同时包含分界线左侧与右侧片段，防止单栏短行被误判为双栏
        let rows = groupIntoLines(fragments)
        let parallelColumnRowCount = rows.filter { row in
            let hasLeft = row.contains { $0.bounds.cgRect.maxX <= splitX && $0.bounds.width < pageWidth * 0.60 }
            let hasRight = row.contains { $0.bounds.cgRect.minX >= splitX && $0.bounds.width < pageWidth * 0.60 }
            return hasLeft && hasRight
        }.count

        guard parallelColumnRowCount >= 2 else {
            return nil
        }
        return splitX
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
                    lastLine.append(frag)
                    lines[lines.count - 1] = lastLine
                    lineMidSums[lines.count - 1] += frag.bounds.cgRect.midY
                    continue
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
