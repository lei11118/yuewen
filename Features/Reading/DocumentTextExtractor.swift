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
        if totalCharacters < 20 && hasRasterContentHint {
            return true
        }
        if corruptedRatio > 0.05 {
            return true
        }
        if degenerateBoundsRatio > 0.25 {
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

    private static func isSuspiciousScalar(_ scalar: UnicodeScalar) -> Bool {
        let v = scalar.value
        if v == 0xFFFD { return true } // Replacement character
        if (0xE000...0xF8FF).contains(v) { return true } // BMP Private Use Area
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
        diagnostics: DiagnosticsTracker? = nil
    ) async -> PageTextLayer? {
        let cacheKey = "\(documentFingerprint)#\(pageIndex)"
        if let cached = cache[cacheKey] {
            diagnostics?.recordExtraction(source: cached.sourceKind, didInvokeOCR: false)
            return cached
        }

        guard let page = document.page(at: pageIndex) else {
            return nil
        }

        let pageBounds = page.bounds(for: .mediaBox)
        let rawString = page.string ?? ""
        let charCount = page.numberOfCharacters
        var charBounds: [CGRect] = []
        charBounds.reserveCapacity(charCount)

        for i in 0..<charCount {
            charBounds.append(page.characterBounds(at: i))
        }

        let hasRasterHint = rawString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let report = PageTextReliabilityEvaluator.evaluate(
            text: rawString,
            characterBounds: charBounds,
            hasRasterContentHint: hasRasterHint
        )

        if !report.shouldFallbackToOCR {
            let nativeFragments = extractWordFragmentsFromNativePage(page: page, pageIndex: pageIndex)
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

        // 回退 Vision OCR：在 @MainActor 先栅格化为 Sendable 的 CGImage，再跨隔离域执行识别
        let ocrFragments: [RawTextFragment]
        if let cgImage = Self.renderPageImage(page: page, pageBounds: pageBounds) {
            ocrFragments = (try? await ocrService.recognizeImage(
                cgImage,
                pageBounds: pageBounds,
                pageIndex: pageIndex,
                languages: ["en-US", "zh-Hans"]
            )) ?? []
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
        let maxDimension: CGFloat = 2200.0
        let baseScale: CGFloat = 2.5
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

    public static func fingerprint(for url: URL) -> String {
        if let data = try? Data(contentsOf: url, options: .mappedIfSafe) {
            let digest = SHA256.hash(data: data)
            return digest.map { String(format: "%02x", $0) }.joined()
        }
        return url.lastPathComponent
    }

    private func extractWordFragmentsFromNativePage(page: PDFPage, pageIndex: Int) -> [RawTextFragment] {
        guard let rawText = page.string, !rawText.isEmpty else { return [] }
        let nsText = rawText as NSString
        let total = min(nsText.length, page.numberOfCharacters)
        var fragments: [RawTextFragment] = []

        var tokenStart: Int?
        var tokenRect: CGRect = .null

        func flushToken(endIndex: Int, followedBySpace: Bool) {
            guard let start = tokenStart, endIndex > start else {
                tokenStart = nil
                tokenRect = .null
                return
            }
            let substr = nsText.substring(with: NSRange(location: start, length: endIndex - start))
            if !tokenRect.isNull && !tokenRect.isEmpty {
                fragments.append(
                    RawTextFragment(
                        pageIndex: pageIndex,
                        text: substr,
                        bounds: PDFPageRect(tokenRect),
                        followedByWhitespaceInSource: followedBySpace
                    )
                )
            }
            tokenStart = nil
            tokenRect = .null
        }

        for idx in 0..<total {
            let code = nsText.character(at: idx)
            let scalar = UnicodeScalar(code)
            let isNewline = scalar.map { CharacterSet.newlines.contains($0) } ?? false
            let isWhitespace = scalar.map { CharacterSet.whitespacesAndNewlines.contains($0) } ?? false
            let bounds = page.characterBounds(at: idx)

            if isWhitespace {
                flushToken(endIndex: idx, followedBySpace: !isNewline)
                continue
            }

            if let _ = tokenStart {
                if bounds.isNull || bounds.isEmpty {
                    // 某些特殊标点或不可见字形可能返回空框，继续归并到当前词而不误截断丢字
                    continue
                }
                if tokenRect.isNull || tokenRect.isEmpty {
                    tokenRect = bounds
                    continue
                }
                let sameLine = abs(bounds.midY - tokenRect.midY) <= max(5.0, tokenRect.height * 0.75)
                let reasonableHorizStep = (bounds.minX - tokenRect.maxX) <= max(8.0, bounds.width * 1.8)
                if !sameLine || !reasonableHorizStep {
                    flushToken(endIndex: idx, followedBySpace: false)
                    tokenStart = idx
                    tokenRect = bounds
                } else {
                    tokenRect = tokenRect.union(bounds)
                }
            } else {
                tokenStart = idx
                tokenRect = (bounds.isNull || bounds.isEmpty) ? .null : bounds
            }
        }
        flushToken(endIndex: total, followedBySpace: false)
        return fragments
    }
}
