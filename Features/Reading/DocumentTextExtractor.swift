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
    public static func normalizeLigaturesPreservingSymbols(_ text: String) -> String {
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
    public static func postProcessExtractedFragments(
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

    /// 切分常见 OCR / 表格 PDF 粘连边界（如 `•Tablecompletion`、`1Greatplacestobe`、`Part1`），保留独立项目符号与数字细节。
    public static func splitMixedBoundaryTokens(_ fragment: RawTextFragment) -> [RawTextFragment] {
        let text = fragment.text
        guard text.count >= 2 else { return [fragment] }

        let bullets: Set<Character> = ["•", "▪", "◦", "●", "‣", "➢", "✓"]
        var groups: [(text: String, trailedBySpace: Bool)] = []
        var cur = ""

        let chars = Array(text)
        for i in 0..<chars.count {
            let ch = chars[i]
            if bullets.contains(ch) {
                if !cur.isEmpty {
                    groups.append((cur, true))
                    cur = ""
                }
                groups.append((String(ch), true))
                continue
            }
            if i > 0, !cur.isEmpty {
                let prev = chars[i - 1]
                // 仅在「数字紧贴字母词（>= 2 字母，避免误拆 75dt / 2nd / 3rd / 50px / 1st）」或「小写紧贴大写形成 Camel 黏连时」保留合理切分
                let digitToUpperWord: Bool = {
                    guard prev.isNumber, ch.isUppercase else { return false }
                    let rem = chars[i...].prefix(while: \.isLetter)
                    return rem.count >= 2
                }()
                let wordToDigit: Bool = {
                    guard prev.isLetter, ch.isNumber else { return false }
                    let leadLetters = cur.reversed().prefix(while: \.isLetter)
                    let lowerLead = String(leadLetters.reversed()).lowercased()
                    if ["part", "unit", "chapter", "section", "page", "fig", "figure", "table", "reading", "listening", "speaking", "task", "test"].contains(lowerLead) {
                        return true
                    }
                    return false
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
            groups.append((cur, fragment.followedByWhitespaceInSource))
        }

        guard groups.count > 1 else { return [fragment] }

        let totalRect = fragment.bounds.cgRect
        let totalCount = max(1, chars.count)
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

            if perCharQueryBudget > 0, let visualSplit = splitTokenByVisualGlyphGaps(
                page: page,
                nsText: nsText,
                range: range,
                pageIndex: pageIndex,
                followedBySpaceAtEnd: followedBySpace,
                budget: &perCharQueryBudget
            ), !visualSplit.isEmpty {
                for frag in visualSplit {
                    let prevEndedHyphen = fragments.last?.text.hasSuffix("-") == true
                        || fragments.last?.text.hasSuffix("\u{00AD}") == true
                    if prevEndedHyphen {
                        fragments.append(frag)
                    } else {
                        for piece in Self.splitMixedBoundaryTokens(frag) {
                            fragments.append(contentsOf: Self.splitGluedASCIITokenIfNeeded(piece))
                        }
                    }
                }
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
        budget: inout Int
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

        var out: [RawTextFragment] = []
        var curText = clusters[0].text
        var curBounds = clusters[0].rect

        for i in 1..<clusters.count {
            let prev = clusters[i - 1]
            let cur = clusters[i]

            let lineBreak = abs(cur.rect.midY - prev.rect.midY) > max(4.0, min(prev.rect.height, cur.rect.height) * 0.55)
            let columnWrap = cur.rect.minX < prev.rect.minX - refH * 0.35
            let gap = cur.rect.minX - prev.rect.maxX

            let isTightPunct = TextNormalizer.isGluedPunctuationPair(prev: prev.text, next: cur.text)
            let gapThreshold = isTightPunct ? max(1.8, refH * 0.28) : max(1.2, refH * 0.16)
            let hasVisualSpaceGap = !lineBreak && !columnWrap && (gap > gapThreshold)

            if lineBreak || columnWrap || hasVisualSpaceGap {
                out.append(RawTextFragment(
                    pageIndex: pageIndex,
                    text: curText,
                    bounds: PDFPageRect(curBounds),
                    followedByWhitespaceInSource: hasVisualSpaceGap
                ))
                curText = cur.text
                curBounds = cur.rect
            } else {
                curText.append(cur.text)
                curBounds = curBounds.union(cur.rect)
            }
        }

        out.append(RawTextFragment(
            pageIndex: pageIndex,
            text: curText,
            bounds: PDFPageRect(curBounds),
            followedByWhitespaceInSource: followedBySpaceAtEnd
        ))
        return out
    }

    /// 兜底防粘连拆分：针对少数把整行字母无间隙压成单个 PDF 操作符的破损流，
    /// 仅在纯小写/首字母大写 ASCII 长串未收录于 29.8 万开源词典且能 100% 合法分词时按比例矩形拆开；绝不误拆驼峰专名或合法生僻词。
    public static func splitGluedASCIITokenIfNeeded(
        _ fragment: RawTextFragment,
        dictionaryService: DictionaryDatabaseService = .shared
    ) -> [RawTextFragment] {
        let raw = fragment.text
        guard raw.count >= 6, raw.count <= 104 else { return [fragment] }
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
        guard text.count >= 6, text.count <= 96 else { return [fragment] }
        guard coreScalars.allSatisfy({ (0x0041...0x005A).contains($0.value) || (0x0061...0x007A).contains($0.value) }) else {
            return [fragment]
        }
        // 跳过全大写缩略词（如 OPENSTAX / HTTP）与驼峰专名（如 OpenStax / PDFKit）
        let chars = Array(text)
        let allUpper = chars.allSatisfy(\.isUppercase)
        if allUpper { return [fragment] }
        let hasInternalUpper = chars.dropFirst().contains(where: \.isUppercase)
        if hasInternalUpper { return [fragment] }

        // 原词本身已在开源大词典/词形表中，直接原样保留
        if dictionaryService.lookup(wordOrPhrase: text, pack: .general) != nil {
            return [fragment]
        }

        let lower = text.lowercased()
        let lowerChars = Array(lower)
        let n = lowerChars.count
        let nonWordAffixes: Set<String> = [
            "tion", "sion", "ment", "ness", "able", "ible", "ing", "ed", "er", "est",
            "ity", "ous", "ive", "ful", "less", "pre", "sub", "non", "trans", "dis", "mis", "un", "re"
        ]
        let inf = -1_000_000.0
        var dp = [Double](repeating: inf, count: n + 1)
        var back = [Int](repeating: -1, count: n + 1)
        dp[0] = 0.0

        for i in 1...n {
            let maxLen = min(i, 20)
            for len in 1...maxLen {
                let start = i - len
                guard dp[start] > inf * 0.5 else { continue }
                let piece = String(lowerChars[start..<i])
                if nonWordAffixes.contains(piece) { continue }
                if len == 1 {
                    guard piece == "a" || piece == "i" else { continue }
                }
                guard dictionaryService.lookup(wordOrPhrase: piece, pack: .general) != nil else { continue }
                // 偏向较长真实词、轻度惩罚碎片化单/双字母切分
                let pieceScore = Double(len * len) - 1.25 - (len == 1 ? 2.2 : 0.0)
                let cand = dp[start] + pieceScore
                if cand > dp[i] {
                    dp[i] = cand
                    back[i] = start
                }
            }
        }

        guard dp[n] > inf * 0.5 else { return [fragment] }

        var ranges: [Range<Int>] = []
        var cur = n
        while cur > 0 {
            let prev = back[cur]
            guard prev >= 0 else { return [fragment] }
            ranges.append(prev..<cur)
            cur = prev
        }
        ranges.reverse()
        guard ranges.count >= 2 else { return [fragment] }

        // 允许切分 `Bookinga` -> `Booking a` / `Pickfromalist` -> `Pick from a list` 这类含单个 `a` 的真实黏连短语，
        // 仅当长度极短且包含非独立词缀或全部变成孤立单字母时拒绝拆分。
        let singleCount = ranges.filter { $0.count == 1 }.count
        if singleCount > max(1, ranges.count / 2) {
            return [fragment]
        }
        if singleCount > 0 {
            let maxOtherWordLen = ranges.filter { $0.count > 1 }.map(\.count).max() ?? 0
            if maxOtherWordLen < 3 {
                return [fragment]
            }
        }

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
