import CoreGraphics
import CryptoKit
import Foundation
import PDFKit

/// 评估原生 PDF 文字层可靠性（ADR-002），避免盲目提取乱码或重复识别干净文档。
public struct PageTextReliabilityReport: Hashable, Sendable {
    public let totalCharacters: Int
    public let corruptedOrControlCount: Int
    public let degenerateBoundsCount: Int
    public let hasRasterContentHint: Bool

    public var corruptedRatio: Double {
        guard totalCharacters > 0 else { return 0 }
        return Double(corruptedOrControlCount) / Double(totalCharacters)
    }

    public var degenerateBoundsRatio: Double {
        guard totalCharacters > 0 else { return 0 }
        return Double(degenerateBoundsCount) / Double(totalCharacters)
    }

    public var shouldFallbackToOCR: Bool {
        if totalCharacters == 0 {
            return true
        }
        // 只要 PDF 自带文字层存在 >= 20 个真实字符且绝大多数不是 0xFFFD/非法控制符，就严禁误触发 OCR
        if totalCharacters < 12 && hasRasterContentHint {
            return true
        }
        if corruptedRatio > 0.15 {
            return true
        }
        if degenerateBoundsRatio > 0.45 && totalCharacters < 60 {
            return true
        }
        return false
    }

    public init(
        totalCharacters: Int,
        corruptedOrControlCount: Int,
        degenerateBoundsCount: Int,
        hasRasterContentHint: Bool
    ) {
        self.totalCharacters = totalCharacters
        self.corruptedOrControlCount = corruptedOrControlCount
        self.degenerateBoundsCount = degenerateBoundsCount
        self.hasRasterContentHint = hasRasterContentHint
    }
}

public enum PageTextReliabilityEvaluator {
    public static func evaluate(text: String, characterBounds: [CGRect], hasRasterContentHint: Bool) -> PageTextReliabilityReport {
        let scalars = Array(text.unicodeScalars)
        var corruptedCount = 0
        var nonWhitespaceCount = 0
        var degenerateBoundsCount = 0

        for (index, scalar) in scalars.enumerated() {
            if CharacterSet.whitespacesAndNewlines.contains(scalar) {
                continue
            }
            nonWhitespaceCount += 1

            if isSuspiciousScalar(scalar) {
                corruptedCount += 1
            }

            if index < characterBounds.count {
                let rect = characterBounds[index]
                if rect.isNull || rect.isEmpty || rect.width <= 0.05 || rect.height <= 0.05 {
                    degenerateBoundsCount += 1
                }
            }
        }

        return PageTextReliabilityReport(
            totalCharacters: nonWhitespaceCount,
            corruptedOrControlCount: corruptedCount,
            degenerateBoundsCount: degenerateBoundsCount,
            hasRasterContentHint: hasRasterContentHint
        )
    }

    /// 常见 Word/InDesign/LaTeX Symbol 字体落在 BMP Private Use Area 的项目符号与装饰符（非乱码！）
    private static let benignPUABullets: Set<UInt32> = [
        0xF020, 0xF06C, 0xF06E, 0xF071, 0xF075, 0xF076, 0xF0A7, 0xF0A8,
        0xF0B7, 0xF0D8, 0xF0E0, 0xF0FC, 0xF072, 0xF02D, 0xF0B0
    ]

    private static func isSuspiciousScalar(_ scalar: UnicodeScalar) -> Bool {
        let v = scalar.value
        if v == 0xFFFD { return true } // Replacement character
        if (0xE000...0xF8FF).contains(v) {
            // 仅将非列表项目符号的未知 PUA 字符计入可疑乱码，杜绝把带圆点的目录/正文 PDF 误判为乱码
            return !benignPUABullets.contains(v)
        }
        if (0x0000...0x001F).contains(v) && v != 0x0009 && v != 0x000A && v != 0x000D { return true }
        if (0x007F...0x009F).contains(v) { return true }
        return false
    }
}

/// 混合文字提取服务：优先读取可靠原生 PDF 文字层，按需触发 Vision OCR 并做单文档会话缓存。
@MainActor
public final class DocumentTextExtractor {
    private let ocrService: any OCRRecognizing
    private var cache: [String: PageTextLayer] = [:]

    public init(ocrService: any OCRRecognizing = VisionOCRService()) {
        self.ocrService = ocrService
    }

    public func pageTextLayer(
        for document: PDFDocument,
        documentFingerprint: String,
        pageIndex: Int,
        recognitionLanguages: [String] = ["en-US", "zh-Hans"],
        forceOCR: Bool = false,
        diagnostics: DiagnosticsTracker? = nil
    ) async -> PageTextLayer? {
        let cacheKey = "\(documentFingerprint)#\(pageIndex)"
        if !forceOCR, let cached = cache[cacheKey] {
            diagnostics?.recordExtraction(source: cached.sourceKind, didInvokeOCR: false)
            return cached
        }

        guard let page = document.page(at: pageIndex) else {
            return nil
        }

        let pageBounds = page.bounds(for: .mediaBox)
        let rawString = page.string ?? ""
        let nativeFragments = forceOCR ? [] : extractWordFragmentsFromNativePage(page: page, pageIndex: pageIndex)

        let readableNativeCount = rawString.unicodeScalars.reduce(into: 0) { count, scalar in
            if CharacterSet.alphanumerics.contains(scalar) {
                count += 1
            }
        }
        let hasRasterHint = rawString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        // 正确对齐文本评估：若原生提取片段本身有文字，优先评估提取片段文本与包围盒；空时才用 rawString
        let evalText = nativeFragments.isEmpty ? rawString : nativeFragments.map(\.text).joined()
        let evalBounds: [CGRect] = nativeFragments.isEmpty
            ? []
            : nativeFragments.flatMap { frag in Array(repeating: frag.bounds.cgRect, count: max(1, frag.text.unicodeScalars.count)) }
        let report = PageTextReliabilityEvaluator.evaluate(
            text: evalText,
            characterBounds: evalBounds,
            hasRasterContentHint: hasRasterHint
        )

        // 核心原则：只要 PDF 自带可靠文字层（含足够可读字符且不是 CMap 乱码），直接使用原生文字层，绝不误走 OCR
        let hasTrustworthyNativeText = !forceOCR
            && !nativeFragments.isEmpty
            && readableNativeCount >= 12
            && !report.shouldFallbackToOCR
        if hasTrustworthyNativeText {
            let layer = TextNormalizer.buildPageTextLayer(
                pageIndex: pageIndex,
                sourceKind: .nativePDF,
                fragments: nativeFragments,
                pageWidth: pageBounds.width
            )
            cache[cacheKey] = layer
            diagnostics?.recordExtraction(source: .nativePDF, didInvokeOCR: false)
            return layer
        }

        // 回退 Vision OCR：高清 3600px 渲染 + 对比度去底锐化，并复用与原生层完全一致的连字展开/粘连分词后处理
        let ocrFragments: [RawTextFragment]
        if let cgImage = Self.renderPageImage(page: page, pageBounds: pageBounds) {
            let rawOCR = (try? await ocrService.recognizeImage(
                cgImage,
                pageBounds: pageBounds,
                pageIndex: pageIndex,
                languages: recognitionLanguages
            )) ?? []
            ocrFragments = Self.postProcessExtractedFragments(rawOCR)
        } else {
            ocrFragments = []
        }
        let layer = TextNormalizer.buildPageTextLayer(
            pageIndex: pageIndex,
            sourceKind: .visionOCR,
            fragments: ocrFragments,
            pageWidth: pageBounds.width
        )
        cache[cacheKey] = layer
        diagnostics?.recordExtraction(source: .visionOCR, didInvokeOCR: true)
        return layer
    }

    public static func renderPageImage(page: PDFPage, pageBounds: CGRect) -> CGImage? {
        guard pageBounds.width > 1, pageBounds.height > 1 else { return nil }
        // 高分辨率渲染（最高 3600px / 3.5×）显著提升多栏表格与小号斜体字的 OCR 识别与分词精度
        let maxDimension: CGFloat = 3600.0
        let baseScale: CGFloat = 3.5
        let scale = min(baseScale, maxDimension / max(pageBounds.width, pageBounds.height))
        let pixelWidth = max(1, Int(pageBounds.width * scale))
        let pixelHeight = max(1, Int(pageBounds.height * scale))

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: pixelWidth,
            height: pixelHeight,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight))
        ctx.scaleBy(x: scale, y: scale)
        ctx.translateBy(x: -pageBounds.minX, y: -pageBounds.minY)
        page.draw(with: .mediaBox, to: ctx)
        return ctx.makeImage()
    }

    public func clearCache() {
        cache.removeAll()
    }

    public func invalidateCache(documentFingerprint: String, pageIndex: Int) {
        cache.removeValue(forKey: "\(documentFingerprint)#\(pageIndex)")
    }

    public static func fingerprint(for url: URL) -> String {
        if let data = try? Data(contentsOf: url, options: .mappedIfSafe) {
            let digest = SHA256.hash(data: data)
            return digest.map { String(format: "%02x", $0) }.joined()
        }
        return url.lastPathComponent
    }

    public static func isExtendedWhitespace(_ scalar: UnicodeScalar) -> Bool {
        if CharacterSet.whitespacesAndNewlines.contains(scalar) {
            return true
        }
        switch scalar.value {
        case 0x00A0, 0x1680, 0x2000...0x200B, 0x202F, 0x205F, 0x3000, 0xFEFF:
            return true
        default:
            return false
        }
    }

    /// 仅展开常见印刷连字（ﬁ/ﬂ/ﬀ/ﬃ/ﬄ 等），把 PUA 项目符号标准化为 `•`，并完整保留全部数学符号、引号、括号、标点与数字细节。
    nonisolated public static func normalizeLigaturesPreservingSymbols(_ text: String) -> String {
        text
            .replacingOccurrences(of: "\u{FB00}", with: "ff")
            .replacingOccurrences(of: "\u{FB01}", with: "fi")
            .replacingOccurrences(of: "\u{FB02}", with: "fl")
            .replacingOccurrences(of: "\u{FB03}", with: "ffi")
            .replacingOccurrences(of: "\u{FB04}", with: "ffl")
            .replacingOccurrences(of: "\u{FB05}", with: "st")
            .replacingOccurrences(of: "\u{FB06}", with: "st")
            .replacingOccurrences(of: "\u{F0B7}", with: "•")
            .replacingOccurrences(of: "\u{F0A7}", with: "▪")
            .replacingOccurrences(of: "\u{F0A8}", with: "◦")
            .replacingOccurrences(of: "\u{F020}", with: " ")
            .replacingOccurrences(of: "\u{F0D8}", with: "➢")
            .replacingOccurrences(of: "\u{F0FC}", with: "✓")
            .replacingOccurrences(of: "\u{200B}", with: "")
            .replacingOccurrences(of: "\u{FEFF}", with: "")
    }

    /// 统一后处理管道（原生文字层与 OCR 共用）：展开连字、切分项目符号与数字粘连、并按词典 DP 拆分破损无空格长串。
    nonisolated public static func postProcessExtractedFragments(
        _ fragments: [RawTextFragment],
        dictionaryService: DictionaryDatabaseService = .shared
    ) -> [RawTextFragment] {
        var out: [RawTextFragment] = []
        out.reserveCapacity(fragments.count)
        for frag in fragments {
            let normalized = normalizeLigaturesPreservingSymbols(frag.text).trimmingCharacters(in: .newlines)
            guard !normalized.isEmpty else { continue }
            let base = RawTextFragment(
                pageIndex: frag.pageIndex,
                text: normalized,
                bounds: frag.bounds,
                followedByWhitespaceInSource: frag.followedByWhitespaceInSource
            )
            let prevEndedHyphen = out.last?.text.hasSuffix("-") == true
                || out.last?.text.hasSuffix("\u{00AD}") == true
            if prevEndedHyphen {
                out.append(base)
            } else {
                for piece in splitMixedBoundaryTokens(base) {
                    out.append(contentsOf: splitGluedASCIITokenIfNeeded(piece, dictionaryService: dictionaryService))
                }
            }
        }
        return out
    }

    /// 切分常见 OCR / 表格 PDF / TeX 无空格文字层粘连边界（如 `•Tablecompletion`、`1Greatplacestobe`、`Part1`、`triangles:onefrom`、`line.Using`），
    /// 保留独立项目符号、小数点 `5.19`、缩写 `e.g.`、撇号缩写 `we're`、连字符复合词 `x-axis` 与数字细节。
    nonisolated public static func splitMixedBoundaryTokens(_ fragment: RawTextFragment) -> [RawTextFragment] {
        let text = fragment.text
        let groups = splitBoundaryGroups(in: text, trailingSpaceAtEnd: fragment.followedByWhitespaceInSource)
        guard groups.count > 1 else { return [fragment] }

        let totalRect = fragment.bounds.cgRect
        let totalCount = max(1, text.count)
        var consumed = 0
        var out: [RawTextFragment] = []
        out.reserveCapacity(groups.count)
        for (idx, g) in groups.enumerated() {
            let len = g.text.count
            let fStart = CGFloat(consumed) / CGFloat(totalCount)
            let fEnd = CGFloat(consumed + len) / CGFloat(totalCount)
            consumed += len
            let subRect = CGRect(
                x: totalRect.minX + totalRect.width * fStart,
                y: totalRect.minY,
                width: max(1.0, totalRect.width * (fEnd - fStart)),
                height: totalRect.height
            )
            let isLast = (idx == groups.count - 1)
            out.append(RawTextFragment(
                pageIndex: fragment.pageIndex,
                text: g.text,
                bounds: PDFPageRect(subRect),
                followedByWhitespaceInSource: isLast ? fragment.followedByWhitespaceInSource : g.trailedBySpace
            ))
        }
        return out
    }

    nonisolated private static let boundaryBullets: Set<Character> = ["•", "▪", "◦", "●", "‣", "➢", "✓"]
    nonisolated private static let boundarySplitPunct: Set<Character> = [":", ";", ",", "!", "?", "(", ")", "[", "]", "{", "}", "|", "/", "=", "+", "—", "–", "“", "”", "‘", "\"", "<", ">"]
    nonisolated private static let boundaryClosingTrailSpacePunct: Set<Character> = [":", ";", ",", "!", "?", ")", "]", "}"]
    nonisolated private static let boundaryKeywordsBeforeDigit: Set<String> = [
        "part", "unit", "chapter", "section", "page", "fig", "figure",
        "table", "reading", "listening", "speaking", "task", "test"
    ]

    nonisolated private static func splitBoundaryGroups(in text: String, trailingSpaceAtEnd: Bool) -> [(text: String, trailedBySpace: Bool)] {
        guard text.count >= 2 else { return [(text, trailingSpaceAtEnd)] }
        let chars = Array(text)
        let n = chars.count
        var groups: [(text: String, trailedBySpace: Bool)] = []
        var cur = ""

        for i in 0..<n {
            let ch = chars[i]
            let prev: Character? = i > 0 ? chars[i - 1] : nil
            let next: Character? = (i + 1 < n) ? chars[i + 1] : nil

            if boundaryBullets.contains(ch) {
                if !cur.isEmpty {
                    groups.append((cur, true))
                    cur = ""
                }
                groups.append((String(ch), true))
                continue
            }

            if boundarySplitPunct.contains(ch) {
                if !cur.isEmpty {
                    groups.append((cur, false))
                    cur = ""
                }
                let trail = boundaryClosingTrailSpacePunct.contains(ch)
                    && (next.map { !boundarySplitPunct.contains($0) && $0 != "." } ?? false)
                groups.append((String(ch), trail))
                continue
            }

            if ch == "." {
                // 保留小数（5.19）、千分位等数字间小数点
                if prev?.isNumber == true && next?.isNumber == true {
                    cur.append(ch)
                    continue
                }
                // 保留单字母缩写（e.g. / U.S.）
                if cur.count == 1, cur.first?.isLetter == true, next?.isLetter == true, i + 2 < n, chars[i + 2] == "." {
                    cur.append(ch)
                    continue
                }
                if !cur.isEmpty {
                    groups.append((cur, false))
                    cur = ""
                }
                let trail = (next.map { $0.isLetter || $0.isNumber } ?? false)
                groups.append((".", trail))
                continue
            }

            if let prev, !cur.isEmpty {
                let digitToUpperWord: Bool = {
                    guard prev.isNumber, ch.isUppercase else { return false }
                    let rem = chars[i...].prefix(while: \.isLetter)
                    return rem.count >= 2
                }()
                let wordToDigit: Bool = {
                    guard prev.isLetter, ch.isNumber else { return false }
                    let leadLetters = cur.reversed().prefix(while: \.isLetter)
                    let lowerLead = String(leadLetters.reversed()).lowercased()
                    return boundaryKeywordsBeforeDigit.contains(lowerLead)
                }()
                if digitToUpperWord || wordToDigit {
                    groups.append((cur, true))
                    cur = String(ch)
                    continue
                }
            }
            cur.append(ch)
        }
        if !cur.isEmpty {
            groups.append((cur, trailingSpaceAtEnd))
        }
        return groups
    }

    private func extractWordFragmentsFromNativePage(page: PDFPage, pageIndex: Int) -> [RawTextFragment] {
        guard let rawText = page.string, !rawText.isEmpty else { return [] }
        let nsText = rawText as NSString
        let total = nsText.length
        var fragments: [RawTextFragment] = []
        var perCharQueryBudget = 12000

        var tokenStart: Int?

        func flushToken(endIndex: Int, followedBySpace: Bool) {
            guard let start = tokenStart, endIndex > start else {
                tokenStart = nil
                return
            }
            tokenStart = nil

            let range = NSRange(location: start, length: endIndex - start)
            let tokenText = nsText.substring(with: range)
            // 使用 PDFPage.selection(for:) 规避 Apple Silicon 上 characterBounds(at:) 的跨行偏移问题
            guard let selection = page.selection(for: range) else { return }
            let lineSelections = selection.selectionsByLine()

            let prevEndedHyphen = fragments.last?.text.hasSuffix("-") == true
                || fragments.last?.text.hasSuffix("\u{00AD}") == true
            if perCharQueryBudget > 0, let visualSplit = splitTokenByVisualGlyphGaps(
                page: page,
                nsText: nsText,
                range: range,
                pageIndex: pageIndex,
                followedBySpaceAtEnd: followedBySpace,
                budget: &perCharQueryBudget,
                allowDPWordSplitOnFirstSegment: !prevEndedHyphen
            ), !visualSplit.isEmpty {
                fragments.append(contentsOf: visualSplit)
                return
            }

            let effectiveSelections = lineSelections.isEmpty ? [selection] : lineSelections
            for (idx, lineSel) in effectiveSelections.enumerated() {
                let rect = lineSel.bounds(for: page)
                let rawPiece = (lineSel.string ?? tokenText).trimmingCharacters(in: .newlines)
                let piece = Self.normalizeLigaturesPreservingSymbols(rawPiece)
                guard !piece.isEmpty, !rect.isNull, !rect.isEmpty else { continue }
                let trailingSpace = (idx == effectiveSelections.count - 1) ? followedBySpace : false
                let baseFrag = RawTextFragment(
                    pageIndex: pageIndex,
                    text: piece,
                    bounds: PDFPageRect(rect),
                    followedByWhitespaceInSource: trailingSpace
                )
                let prevEndedHyphen = fragments.last?.text.hasSuffix("-") == true
                    || fragments.last?.text.hasSuffix("\u{00AD}") == true
                if prevEndedHyphen {
                    fragments.append(baseFrag)
                } else {
                    for sub in Self.splitMixedBoundaryTokens(baseFrag) {
                        fragments.append(contentsOf: Self.splitGluedASCIITokenIfNeeded(sub))
                    }
                }
            }
        }

        var idx = 0
        while idx < total {
            let clusterRange = nsText.rangeOfComposedCharacterSequence(at: idx)
            let clusterStr = nsText.substring(with: clusterRange)
            let allSpace = !clusterStr.unicodeScalars.isEmpty && clusterStr.unicodeScalars.allSatisfy(Self.isExtendedWhitespace)
            let hasNewline = clusterStr.unicodeScalars.contains { CharacterSet.newlines.contains($0) }

            if allSpace {
                flushToken(endIndex: idx, followedBySpace: !hasNewline)
            } else if tokenStart == nil {
                tokenStart = idx
            }
            idx = max(idx + 1, clusterRange.location + clusterRange.length)
        }
        flushToken(endIndex: total, followedBySpace: false)
        return fragments
    }

    /// 逐字簇检测真实 PDF 渲染水平间隙（即使 OpenStax/LaTeX PDF 省去 ASCII 0x20 空格字符，也能精准还原单词空格与符号边界）。
    private func splitTokenByVisualGlyphGaps(
        page: PDFPage,
        nsText: NSString,
        range: NSRange,
        pageIndex: Int,
        followedBySpaceAtEnd: Bool,
        budget: inout Int,
        allowDPWordSplitOnFirstSegment: Bool = true
    ) -> [RawTextFragment]? {
        var clusters: [(text: String, rect: CGRect)] = []
        var cursor = range.location
        let upper = range.location + range.length
        let startBudget = budget
        while cursor < upper {
            let cr = nsText.rangeOfComposedCharacterSequence(at: cursor)
            let clippedLen = min(cr.length, upper - cr.location)
            guard clippedLen > 0 else { break }
            let subRange = NSRange(location: cr.location, length: clippedLen)
            let str = Self.normalizeLigaturesPreservingSymbols(nsText.substring(with: subRange))
            if !str.isEmpty {
                // 若逐字查询预算耗尽，立即回退整词/整行提取，绝不在词元中途截断丢字！
                guard budget > 0 else {
                    budget = 0
                    return nil
                }
                if let sel = page.selection(for: subRange) {
                    budget -= 1
                    let rect = sel.bounds(for: page)
                    if !rect.isNull && !rect.isEmpty && rect.height > 0.2 {
                        clusters.append((str, rect))
                    }
                }
            }
            cursor = max(cursor + 1, cr.location + clippedLen)
        }
        _ = startBudget

        // 单字簇无需再拆
        guard clusters.count >= 2 else { return nil }

        let sortedHeights = clusters.map(\.rect.height).sorted()
        let p85Index = min(sortedHeights.count - 1, Int(Double(sortedHeights.count - 1) * 0.85))
        let refH = max(8.0, sortedHeights[p85Index])

        // 自适应双峰字距检测：针对 OpenStax/LaTeX/STIX 等衬线体 PDF，词内字距接近 0pt，词间空格可能仅 0.8~1.9pt
        var smallGaps: [CGFloat] = []
        smallGaps.reserveCapacity(clusters.count)
        for i in 1..<clusters.count {
            let prev = clusters[i - 1]
            let cur = clusters[i]
            let lineBreak = abs(cur.rect.midY - prev.rect.midY) > max(4.0, min(prev.rect.height, cur.rect.height) * 0.55)
            let columnWrap = cur.rect.minX < prev.rect.minX - refH * 0.35
            if !lineBreak && !columnWrap {
                let g = cur.rect.minX - prev.rect.maxX
                if g > -refH * 0.2 && g < refH * 0.45 {
                    smallGaps.append(g)
                }
            }
        }
        let baseGap: CGFloat = {
            guard smallGaps.count >= 6 else { return 0.0 }
            let sorted = smallGaps.sorted()
            return sorted[min(sorted.count - 1, Int(Double(sorted.count - 1) * 0.35))]
        }()

        var visualSegments: [(clusters: [(text: String, rect: CGRect)], followedBySpace: Bool)] = []
        var curSeg: [(text: String, rect: CGRect)] = [clusters[0]]

        for i in 1..<clusters.count {
            let prev = clusters[i - 1]
            let cur = clusters[i]

            let lineBreak = abs(cur.rect.midY - prev.rect.midY) > max(4.0, min(prev.rect.height, cur.rect.height) * 0.55)
            let columnWrap = cur.rect.minX < prev.rect.minX - refH * 0.35
            let gap = cur.rect.minX - prev.rect.maxX

            let isTightPunct = TextNormalizer.isGluedPunctuationPair(prev: prev.text, next: cur.text)
            let adaptiveThresh = max(0.70, min(refH * 0.145, baseGap + refH * 0.085))
            let gapThreshold = isTightPunct ? max(1.4, refH * 0.24) : adaptiveThresh
            let hasVisualSpaceGap = !lineBreak && !columnWrap && (gap > gapThreshold)

            if lineBreak || columnWrap || hasVisualSpaceGap {
                visualSegments.append((curSeg, hasVisualSpaceGap))
                curSeg = [cur]
            } else {
                curSeg.append(cur)
            }
        }
        visualSegments.append((curSeg, followedBySpaceAtEnd))

        // 对每一个视觉分段再用精确字簇包围盒做标点/CamelCase/词典频次 DP 拆词（即使 PDFKit 把整句合并为 0pt 间距也能像素级对齐每个词框！）
        var out: [RawTextFragment] = []
        out.reserveCapacity(visualSegments.count)
        for (segIdx, seg) in visualSegments.enumerated() {
            out.append(contentsOf: Self.splitClusterSegmentWithExactBounds(
                seg.clusters,
                pageIndex: pageIndex,
                followedBySpaceAtEnd: seg.followedBySpace,
                allowDPWordSplit: segIdx == 0 ? allowDPWordSplitOnFirstSegment : true
            ))
        }
        return out
    }

    /// 用逐字簇真实 `CGRect` 切分无空格粘连段，确保 `OpenStax` 等比例字体上每个词的高亮框与悬停框都严丝合缝。
    private static func splitClusterSegmentWithExactBounds(
        _ segClusters: [(text: String, rect: CGRect)],
        pageIndex: Int,
        followedBySpaceAtEnd: Bool,
        allowDPWordSplit: Bool = true,
        dictionaryService: DictionaryDatabaseService = .shared
    ) -> [RawTextFragment] {
        guard !segClusters.isEmpty else { return [] }
        let fullText = segClusters.map(\.text).joined()
        var charToCluster: [Int] = []
        charToCluster.reserveCapacity(fullText.count)
        for (cIdx, item) in segClusters.enumerated() {
            for _ in 0..<item.text.count {
                charToCluster.append(cIdx)
            }
        }

        func unionRect(charStart: Int, charEnd: Int) -> CGRect {
            let safeStart = max(0, min(charToCluster.count - 1, charStart))
            let safeEnd = max(safeStart + 1, min(charToCluster.count, charEnd))
            var r = CGRect.null
            for ci in safeStart..<safeEnd {
                let clusterRect = segClusters[charToCluster[ci]].rect
                r = r.isNull ? clusterRect : r.union(clusterRect)
            }
            return r.isNull ? segClusters[0].rect : r
        }

        let groups = splitBoundaryGroups(in: fullText, trailingSpaceAtEnd: followedBySpaceAtEnd)
        var out: [RawTextFragment] = []
        var cursor = 0
        for (gIdx, g) in groups.enumerated() {
            let gLen = g.text.count
            let isLastGroup = (gIdx == groups.count - 1)
            let gTrail = isLastGroup ? followedBySpaceAtEnd : g.trailedBySpace

            let shouldRunDP = allowDPWordSplit || gIdx > 0
            if shouldRunDP, let dpRanges = splitASCIIWordRangesIfGlued(g.text, dictionaryService: dictionaryService) {
                for (rIdx, r) in dpRanges.enumerated() {
                    let word = String(Array(g.text)[r])
                    let rect = unionRect(charStart: cursor + r.lowerBound, charEnd: cursor + r.upperBound)
                    let isLastWord = (rIdx == dpRanges.count - 1)
                    out.append(RawTextFragment(
                        pageIndex: pageIndex,
                        text: word,
                        bounds: PDFPageRect(rect),
                        followedByWhitespaceInSource: isLastWord ? gTrail : true
                    ))
                }
            } else {
                let rect = unionRect(charStart: cursor, charEnd: cursor + gLen)
                out.append(RawTextFragment(
                    pageIndex: pageIndex,
                    text: g.text,
                    bounds: PDFPageRect(rect),
                    followedByWhitespaceInSource: gTrail
                ))
            }
            cursor += gLen
        }
        return out
    }

    nonisolated private static let nonWordAffixes: Set<String> = [
        "tion", "sion", "ment", "ness", "able", "ible", "ing", "ed", "er", "est",
        "ity", "ous", "ive", "ful", "less", "pre", "sub", "non", "trans", "dis", "mis", "un", "re"
    ]

    nonisolated private static let validTwoLetterEnglishWords: Set<String> = [
        "am", "an", "as", "at", "be", "by", "do", "go", "he", "hi", "if", "in", "is", "it",
        "me", "my", "no", "of", "on", "or", "ox", "pi", "so", "to", "up", "us", "we", "vs", "id"
    ]

    nonisolated private static let coreHighFrequencyWords: Set<String> = [
        "the", "and", "for", "that", "this", "with", "you", "not", "are", "from", "have", "one",
        "all", "were", "when", "can", "there", "use", "using", "your", "how", "said", "each",
        "she", "which", "their", "time", "will", "way", "about", "many", "then", "them", "write",
        "would", "like", "these", "her", "long", "make", "thing", "see", "him", "two", "has",
        "look", "more", "day", "could", "come", "did", "number", "most", "people", "over", "know",
        "water", "than", "call", "first", "who", "may", "down", "side", "been", "now", "find",
        "any", "new", "work", "part", "take", "get", "place", "places", "made", "live", "where",
        "after", "back", "little", "only", "round", "man", "year", "came", "show", "every", "good",
        "give", "our", "under", "name", "very", "through", "just", "form", "forms", "great",
        "think", "say", "help", "low", "line", "much", "mean", "before", "move", "right", "old",
        "too", "same", "tell", "does", "set", "three", "want", "air", "well", "also", "play",
        "small", "end", "put", "home", "read", "hand", "large", "add", "even", "land", "here",
        "must", "big", "high", "such", "follow", "act", "why", "ask", "change", "light", "kind",
        "off", "need", "house", "try", "again", "point", "world", "near", "build", "self", "into",
        "between", "above", "below", "area", "net", "axis", "list", "pick", "book", "booking",
        "table", "city", "straight", "function", "produces", "triangle", "triangles", "geometric",
        "formula", "interval", "signed", "vector", "integral", "value", "values", "limit", "limits",
        "rate", "graph", "slope", "curve", "base", "height", "thus", "equal", "sum", "both", "let",
        "since", "given", "found", "shown", "total", "real", "left", "next", "last", "page", "unit",
        "note", "notes", "task", "test", "step", "data", "case", "type", "true", "false", "open",
        "free", "less", "still", "while", "during", "until", "without", "within", "across", "along",
        "around", "against", "toward", "towards", "among", "upon", "per", "via", "onto", "because",
        "although", "though"
    ]

    nonisolated private static let camelBoundaryRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: "[A-Z]+(?=[A-Z][a-z]|$)|[A-Z]?[a-z]+"
    )

    /// 对纯 ASCII 字母串做词典学术频次加权 DP 拆分（或超长驼峰标题切分），返回各词在 `text` 内的字符索引区间。
    nonisolated private static func splitASCIIWordRangesIfGlued(
        _ text: String,
        dictionaryService: DictionaryDatabaseService
    ) -> [Range<Int>]? {
        guard text.count >= 6, text.count <= 400 else { return nil }
        let scalars = Array(text.unicodeScalars)
        guard scalars.allSatisfy({ (0x0041...0x005A).contains($0.value) || (0x0061...0x007A).contains($0.value) }) else {
            return nil
        }
        let chars = Array(text)
        if chars.allSatisfy(\.isUppercase) { return nil }
        let hasInternalUpper = chars.dropFirst().contains(where: \.isUppercase)
        if hasInternalUpper {
            // 短驼峰品牌/专名（如 OpenStax / PDFKit / YouTube / GitHub）保持原样；超长粘连标题按驼峰拆词
            guard text.count > 16, let regex = camelBoundaryRegex else { return nil }
            let ns = text as NSString
            let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
            guard matches.count >= 2 else { return nil }
            var totalLen = 0
            var expanded: [Range<Int>] = []
            for m in matches {
                totalLen += m.range.length
                let chunkStart = m.range.location
                let chunk = ns.substring(with: m.range)
                if let subRanges = splitLowerOrTitleCaseASCII(chunk, dictionaryService: dictionaryService) {
                    for sr in subRanges {
                        expanded.append((chunkStart + sr.lowerBound)..<(chunkStart + sr.upperBound))
                    }
                } else {
                    expanded.append(chunkStart..<(chunkStart + m.range.length))
                }
            }
            return totalLen == text.count && expanded.count >= 2 ? expanded : nil
        }
        return splitLowerOrTitleCaseASCII(text, dictionaryService: dictionaryService)
    }

    nonisolated private static func splitLowerOrTitleCaseASCII(
        _ text: String,
        dictionaryService: DictionaryDatabaseService
    ) -> [Range<Int>]? {
        guard text.count >= 6, text.count <= 400 else { return nil }
        if dictionaryService.exactWordSegmentationMeta(text).exists {
            return nil
        }
        let lowerChars = Array(text.lowercased())
        let n = lowerChars.count
        let inf = -1_000_000_000.0
        var dp = [Double](repeating: inf, count: n + 1)
        var back = [Int](repeating: -1, count: n + 1)
        dp[0] = 0.0

        for i in 1...n {
            let maxLen = min(i, 22)
            for len in 1...maxLen {
                let start = i - len
                guard dp[start] > inf * 0.5 else { continue }
                let piece = String(lowerChars[start..<i])
                if nonWordAffixes.contains(piece) { continue }

                let score: Double
                if len == 1 {
                    guard piece == "a" || piece == "i" else { continue }
                    score = 2.0
                } else if len == 2 {
                    guard validTwoLetterEnglishWords.contains(piece) else { continue }
                    guard dictionaryService.exactWordSegmentationMeta(piece).exists else { continue }
                    score = 12.0
                } else {
                    let meta = dictionaryService.exactWordSegmentationMeta(piece)
                    guard meta.exists else { continue }
                    let acadBonus = meta.hasAcademic ? 18.0 : -6.0
                    if coreHighFrequencyWords.contains(piece) {
                        score = Double(len * len) + 14.0 + acadBonus
                    } else {
                        var s = Double(len * len) - 2.0 + acadBonus + Double(meta.domainCount) * 3.0
                        if len == 3 && !meta.hasAcademic && meta.glossLength < 12 {
                            s -= 8.0
                        }
                        score = s
                    }
                }

                let cand = dp[start] + score
                if cand > dp[i] {
                    dp[i] = cand
                    back[i] = start
                }
            }
        }

        guard dp[n] > inf * 0.5 else { return nil }
        var ranges: [Range<Int>] = []
        var cur = n
        while cur > 0 {
            let prev = back[cur]
            guard prev >= 0 else { return nil }
            ranges.append(prev..<cur)
            cur = prev
        }
        ranges.reverse()
        guard ranges.count >= 2 else { return nil }

        let singleCount = ranges.filter { $0.count == 1 }.count
        if singleCount > max(1, ranges.count / 2) { return nil }
        if singleCount > 0 {
            let maxOtherWordLen = ranges.filter { $0.count > 1 }.map(\.count).max() ?? 0
            if maxOtherWordLen < 3 { return nil }
        }
        return ranges
    }

    /// 兜底防粘连拆分：针对少数把整行字母无间隙压成单个 PDF/OCR 操作符的破损流，
    /// 结合词典学术频次加权 DP 拆分并保留首尾标点细节；保护短驼峰专名（OpenStax / PDFKit）与合法生僻词。
    nonisolated public static func splitGluedASCIITokenIfNeeded(
        _ fragment: RawTextFragment,
        dictionaryService: DictionaryDatabaseService = .shared
    ) -> [RawTextFragment] {
        let raw = fragment.text
        guard raw.count >= 6, raw.count <= 420 else { return [fragment] }
        let punctSet = CharacterSet(charactersIn: "()[]{},.;:!?'\"“”‘’")
        let scalars = Array(raw.unicodeScalars)
        var leadCount = 0
        while leadCount < scalars.count && punctSet.contains(scalars[leadCount]) { leadCount += 1 }
        var trailCount = 0
        while trailCount < (scalars.count - leadCount) && punctSet.contains(scalars[scalars.count - 1 - trailCount]) { trailCount += 1 }
        let coreScalars = Array(scalars[leadCount..<(scalars.count - trailCount)])
        let leadText = String(String.UnicodeScalarView(scalars[0..<leadCount]))
        let trailText = String(String.UnicodeScalarView(scalars[(scalars.count - trailCount)..<scalars.count]))
        let text = String(String.UnicodeScalarView(coreScalars))
        guard let ranges = splitASCIIWordRangesIfGlued(text, dictionaryService: dictionaryService) else {
            return [fragment]
        }

        let chars = Array(text)
        let totalRect = fragment.bounds.cgRect
        let totalLen = max(1, scalars.count)
        var result: [RawTextFragment] = []
        result.reserveCapacity(ranges.count + 2)
        if !leadText.isEmpty {
            let w = totalRect.width * (CGFloat(leadCount) / CGFloat(totalLen))
            result.append(RawTextFragment(
                pageIndex: fragment.pageIndex,
                text: leadText,
                bounds: PDFPageRect(x: totalRect.minX, y: totalRect.minY, width: max(1.0, w), height: totalRect.height),
                followedByWhitespaceInSource: false
            ))
        }
        for (idx, r) in ranges.enumerated() {
            let word = String(chars[r])
            let fStart = CGFloat(leadCount + r.lowerBound) / CGFloat(totalLen)
            let fEnd = CGFloat(leadCount + r.upperBound) / CGFloat(totalLen)
            let subRect = CGRect(
                x: totalRect.minX + totalRect.width * fStart,
                y: totalRect.minY,
                width: max(1.0, totalRect.width * (fEnd - fStart)),
                height: totalRect.height
            )
            let isLast = (idx == ranges.count - 1)
            result.append(RawTextFragment(
                pageIndex: fragment.pageIndex,
                text: word,
                bounds: PDFPageRect(subRect),
                followedByWhitespaceInSource: isLast ? (trailText.isEmpty ? fragment.followedByWhitespaceInSource : false) : true
            ))
        }
        if !trailText.isEmpty {
            let fStart = CGFloat(scalars.count - trailCount) / CGFloat(totalLen)
            let subRect = CGRect(
                x: totalRect.minX + totalRect.width * fStart,
                y: totalRect.minY,
                width: max(1.0, totalRect.width * (1.0 - fStart)),
                height: totalRect.height
            )
            result.append(RawTextFragment(
                pageIndex: fragment.pageIndex,
                text: trailText,
                bounds: PDFPageRect(subRect),
                followedByWhitespaceInSource: fragment.followedByWhitespaceInSource
            ))
        }
        return result
    }
}
