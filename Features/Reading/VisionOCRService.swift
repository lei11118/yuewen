import CoreGraphics
import CoreImage
import Foundation
import Vision

public protocol OCRRecognizing: Sendable {
    func recognizeImage(
        _ cgImage: CGImage,
        pageBounds: CGRect,
        pageIndex: Int,
        languages: [String]
    ) async throws -> [RawTextFragment]
}

/// 扩展 OCR 识别结果：除词片外，同时携带扫描页检测到的表格框、横线与竖栏图形隔断。
public struct OCRRecognitionResult: Sendable {
    public let fragments: [RawTextFragment]
    public let graphicBarriers: [LayoutGraphicBarrier]

    public init(fragments: [RawTextFragment], graphicBarriers: [LayoutGraphicBarrier] = []) {
        self.fragments = fragments
        self.graphicBarriers = graphicBarriers
    }
}

public protocol OCRLayoutRecognizing: OCRRecognizing {
    func recognizeLayout(
        _ cgImage: CGImage,
        pageBounds: CGRect,
        pageIndex: Int,
        languages: [String]
    ) async throws -> OCRRecognitionResult
}

/// 高精度本地 OCR 识别引擎（自适应白隙保护预处理 + `VNRecognizedText.boundingBox(for:)` 精确词框 + 扫描版面表格/规则线检测）：
/// - 预处理：先采样评估图像亮度均值、标准差与动态范围；清晰扫描件直接跳过会制造白晕/吃掉细白隙的 `CIUnsharpMask` 与过度对比度拉升；仅对低对比/暗底扫描件施加温和亮度与对比度平衡；
/// - 识别参数：全程优先 `.accurate` 神经网络模型、`minimumTextHeight = 0.003`、`usesLanguageCorrection = true`、`automaticallyDetectsLanguage = true`；
/// - 精确词框：对切分出的子词及长粘连 ASCII token 的 DP 子词均调用 `candidate.boundingBox(for:)` 获取字符级精确框（仅返回 `nil` 时回退等比估算）；
/// - 版面隔断：从位图自动提取水平分隔线、竖栏线与表格框，使扫描页无缝接入统一 2D Layout Tree。
public actor VisionOCRService: OCRLayoutRecognizing {
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    public init() {}

    public func recognizeImage(
        _ cgImage: CGImage,
        pageBounds: CGRect,
        pageIndex: Int,
        languages: [String] = ["en-US", "zh-Hans"]
    ) async throws -> [RawTextFragment] {
        try await recognizeLayout(
            cgImage,
            pageBounds: pageBounds,
            pageIndex: pageIndex,
            languages: languages
        ).fragments
    }

    public func recognizeLayout(
        _ cgImage: CGImage,
        pageBounds: CGRect,
        pageIndex: Int,
        languages: [String] = ["en-US", "zh-Hans"]
    ) async throws -> OCRRecognitionResult {
        let preparedImage = adaptiveEnhanceForOCR(cgImage) ?? cgImage
        let pixelBarriers = Self.detectGraphicBarriersInImage(cgImage, pageBounds: pageBounds)
        let rectBarriers = Self.detectRectangleBarriers(on: preparedImage, pageBounds: pageBounds)

        let fragments: [RawTextFragment]
        do {
            fragments = try await Self.runRecognition(
                on: preparedImage,
                pageBounds: pageBounds,
                pageIndex: pageIndex,
                languages: languages,
                level: .accurate
            )
        } catch {
            // 若极少数受限环境不支持 .accurate，安全回退 .fast
            fragments = try await Self.runRecognition(
                on: preparedImage,
                pageBounds: pageBounds,
                pageIndex: pageIndex,
                languages: languages,
                level: .fast
            )
        }

        let mergedBarriers = Self.mergeGraphicBarriers(pixelBarriers + rectBarriers)
        return OCRRecognitionResult(fragments: fragments, graphicBarriers: mergedBarriers)
    }

    nonisolated private static func detectRectangleBarriers(
        on cgImage: CGImage,
        pageBounds: CGRect
    ) -> [LayoutGraphicBarrier] {
        let rectRequest = VNDetectRectanglesRequest()
        rectRequest.minimumConfidence = 0.65
        rectRequest.minimumAspectRatio = 0.06
        rectRequest.maximumObservations = 16
        rectRequest.minimumSize = 0.05
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        guard (try? handler.perform([rectRequest])) != nil,
              let rects = rectRequest.results else {
            return []
        }
        var out: [LayoutGraphicBarrier] = []
        for obs in rects where obs.confidence >= 0.65 {
            let pageRect = PageCoordinateTransform.fromVisionNormalizedBox(obs.boundingBox, in: pageBounds).cgRect
            let w = pageRect.width
            let h = pageRect.height
            guard w >= 24.0, h >= 18.0 else { continue }
            if w >= pageBounds.width * 0.88 && h >= pageBounds.height * 0.88 { continue }
            let kind: LayoutGraphicBarrierKind = (w < pageBounds.width * 0.42 && h >= 64.0) ? .boxBorder : .tableBorder
            out.append(LayoutGraphicBarrier(
                kind: kind,
                bounds: PDFPageRect(pageRect),
                isStroked: true,
                isFilled: false,
                lineWidth: 1.0
            ))
        }
        return out
    }

    nonisolated private static func runRecognition(
        on cgImage: CGImage,
        pageBounds: CGRect,
        pageIndex: Int,
        languages: [String],
        level: VNRequestTextRecognitionLevel
    ) async throws -> [RawTextFragment] {
        try await withCheckedThrowingContinuation { continuation in
            let textRequest = VNRecognizeTextRequest { request, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                guard let observations = request.results as? [VNRecognizedTextObservation] else {
                    continuation.resume(returning: [])
                    return
                }

                var fragments: [RawTextFragment] = []
                fragments.reserveCapacity(observations.count * 4)

                for observation in observations {
                    guard let candidate = observation.topCandidates(1).first else { continue }
                    let lineText = candidate.string
                    guard !lineText.isEmpty else { continue }

                    let lineRect = PageCoordinateTransform.fromVisionNormalizedBox(observation.boundingBox, in: pageBounds).cgRect
                    let linePDFRect = PDFPageRect(lineRect)
                    let estFontSize = max(6.0, min(48.0, lineRect.height * 0.78))
                    let baseStyle = TextFragmentStyleMetadata(
                        fontName: "VisionOCR",
                        fontSize: estFontSize,
                        textRise: 0,
                        isType3Font: false,
                        isMathFont: false,
                        hasMissingCMap: false,
                        isBold: false,
                        isItalic: false,
                        ocrObservationBounds: linePDFRect
                    )

                    let totalLineChars = max(1, lineText.count)
                    let words = splitLineIntoWordRanges(lineText)

                    if words.isEmpty {
                        fragments.append(RawTextFragment(
                            pageIndex: pageIndex,
                            text: lineText,
                            bounds: linePDFRect,
                            followedByWhitespaceInSource: false,
                            style: baseStyle
                        ))
                        continue
                    }

                    for (wIdx, wordRange) in words.enumerated() {
                        let wordStr = String(lineText[wordRange])
                        let followedBySpace = (wIdx < words.count - 1)

                        let wordRect: CGRect = {
                            if let exactBox = try? candidate.boundingBox(for: wordRange)?.boundingBox {
                                return PageCoordinateTransform.fromVisionNormalizedBox(exactBox, in: pageBounds).cgRect
                            }
                            return proportionalSubRect(in: lineRect, for: wordRange, inside: lineText, totalCount: totalLineChars)
                        }()

                        // 若单个 observation 内含长粘连纯 ASCII 字母串，尝试词典 DP 拆词并逐词调用 `boundingBox(for:)` 精确定位
                        if let dpRanges = DocumentTextExtractor.splitGluedASCIIWordRanges(wordStr), dpRanges.count >= 2 {
                            let wordCount = max(1, wordStr.count)
                            for (rIdx, charRange) in dpRanges.enumerated() {
                                let subStart = lineText.index(wordRange.lowerBound, offsetBy: charRange.lowerBound, limitedBy: wordRange.upperBound) ?? wordRange.lowerBound
                                let subEnd = lineText.index(wordRange.lowerBound, offsetBy: charRange.upperBound, limitedBy: wordRange.upperBound) ?? wordRange.upperBound
                                guard subStart < subEnd else { continue }
                                let subRange = subStart..<subEnd
                                let subWord = String(lineText[subRange])
                                let isLastSub = (rIdx == dpRanges.count - 1)

                                let subRect: CGRect
                                if let exactSubBox = try? candidate.boundingBox(for: subRange)?.boundingBox {
                                    subRect = PageCoordinateTransform.fromVisionNormalizedBox(exactSubBox, in: pageBounds).cgRect
                                } else {
                                    let fStart = CGFloat(charRange.lowerBound) / CGFloat(wordCount)
                                    let fEnd = CGFloat(charRange.upperBound) / CGFloat(wordCount)
                                    subRect = CGRect(
                                        x: wordRect.minX + wordRect.width * fStart,
                                        y: wordRect.minY,
                                        width: max(1.0, wordRect.width * (fEnd - fStart)),
                                        height: wordRect.height
                                    )
                                }

                                fragments.append(RawTextFragment(
                                    pageIndex: pageIndex,
                                    text: subWord,
                                    bounds: PDFPageRect(subRect),
                                    followedByWhitespaceInSource: isLastSub ? followedBySpace : true,
                                    style: baseStyle
                                ))
                            }
                        } else {
                            fragments.append(RawTextFragment(
                                pageIndex: pageIndex,
                                text: wordStr,
                                bounds: PDFPageRect(wordRect),
                                followedByWhitespaceInSource: followedBySpace,
                                style: baseStyle
                            ))
                        }
                    }
                }
                continuation.resume(returning: fragments)
            }

            textRequest.recognitionLevel = level
            textRequest.usesLanguageCorrection = true
            textRequest.recognitionLanguages = languages
            textRequest.minimumTextHeight = 0.003
            if #available(iOS 16.0, *) {
                textRequest.automaticallyDetectsLanguage = true
            }

            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            do {
                try handler.perform([textRequest])
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }

    // MARK: - Fast Bitmap Rule & Table Grid Scanner

    nonisolated private static func detectGraphicBarriersInImage(
        _ cgImage: CGImage,
        pageBounds: CGRect
    ) -> [LayoutGraphicBarrier] {
        guard pageBounds.width > 20, pageBounds.height > 20 else { return [] }
        let maxDim: CGFloat = 480.0
        let scale = min(1.0, maxDim / max(pageBounds.width, pageBounds.height))
        let w = max(32, Int((pageBounds.width * scale).rounded()))
        let h = max(32, Int((pageBounds.height * scale).rounded()))

        var pixels = [UInt8](repeating: 255, count: w * h)
        let colorSpace = CGColorSpaceCreateDeviceGray()
        guard let ctx = CGContext(
            data: &pixels,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else {
            return []
        }
        ctx.interpolationQuality = .low
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))

        // 计算背景纸张亮度中位数（采样步长 4 提速）
        var hist = [Int](repeating: 0, count: 256)
        var sampleCount = 0
        for idx in stride(from: 0, to: pixels.count, by: 4) {
            hist[Int(pixels[idx])] += 1
            sampleCount += 1
        }
        var cum = 0
        var bgMedian = 245
        let halfSamples = sampleCount / 2
        for level in 0..<256 {
            cum += hist[level]
            if cum >= halfSamples {
                bgMedian = level
                break
            }
        }
        guard bgMedian >= 110 else { return [] }

        let darkThresh = UInt8(max(30, bgMedian - 55))
        let lightThresh = UInt8(max(60, bgMedian - 32))
        let ptPerPxX = pageBounds.width / CGFloat(w)
        let ptPerPxY = pageBounds.height / CGFloat(h)
        let minHorizPx = max(24, Int((42.0 / ptPerPxX).rounded()))
        let minVertPx = max(20, Int((36.0 / ptPerPxY).rounded()))

        var horizRuns: [(row: Int, c0: Int, c1: Int)] = []
        for r in 2..<(h - 2) {
            let rowBase = r * w
            var c = 0
            while c < w {
                if pixels[rowBase + c] <= darkThresh {
                    let start = c
                    var gap = 0
                    while c < w {
                        if pixels[rowBase + c] <= darkThresh {
                            gap = 0
                            c += 1
                        } else if gap == 0 && c + 1 < w && pixels[rowBase + c + 1] <= darkThresh {
                            gap = 1
                            c += 1
                        } else {
                            break
                        }
                    }
                    let end = c - 1
                    let len = end - start + 1
                    if len >= minHorizPx && len < Int(Double(w) * 0.96) {
                        // 必须上下留白（避免将实心黑色标题条或文字行误认为细分隔线）
                        let rUp = max(0, r - 3)
                        let rDn = min(h - 1, r + 3)
                        var lightChecks = 0
                        var lightTotal = 0
                        for sampleC in stride(from: start, through: end, by: max(1, len / 12)) {
                            lightTotal += 2
                            if pixels[rUp * w + sampleC] >= lightThresh { lightChecks += 1 }
                            if pixels[rDn * w + sampleC] >= lightThresh { lightChecks += 1 }
                        }
                        if lightTotal > 0 && Double(lightChecks) / Double(lightTotal) >= 0.72 {
                            horizRuns.append((r, start, end))
                        }
                    }
                } else {
                    c += 1
                }
            }
        }

        var vertRuns: [(col: Int, r0: Int, r1: Int)] = []
        for c in 2..<(w - 2) {
            var r = 0
            while r < h {
                if pixels[r * w + c] <= darkThresh {
                    let start = r
                    var gap = 0
                    while r < h {
                        if pixels[r * w + c] <= darkThresh {
                            gap = 0
                            r += 1
                        } else if gap == 0 && r + 1 < h && pixels[(r + 1) * w + c] <= darkThresh {
                            gap = 1
                            r += 1
                        } else {
                            break
                        }
                    }
                    let end = r - 1
                    let len = end - start + 1
                    if len >= minVertPx && len < Int(Double(h) * 0.95) {
                        let cLeft = max(0, c - 3)
                        let cRight = min(w - 1, c + 3)
                        var lightChecks = 0
                        var lightTotal = 0
                        for sampleR in stride(from: start, through: end, by: max(1, len / 12)) {
                            lightTotal += 2
                            if pixels[sampleR * w + cLeft] >= lightThresh { lightChecks += 1 }
                            if pixels[sampleR * w + cRight] >= lightThresh { lightChecks += 1 }
                        }
                        if lightTotal > 0 && Double(lightChecks) / Double(lightTotal) >= 0.72 {
                            vertRuns.append((c, start, end))
                        }
                    }
                } else {
                    r += 1
                }
            }
        }

        var barriers: [LayoutGraphicBarrier] = []
        // 聚类连续相邻行形成水平线
        var mergedHoriz: [(rMin: Int, rMax: Int, c0: Int, c1: Int)] = []
        for run in horizRuns {
            if let lastIdx = mergedHoriz.indices.last {
                let prev = mergedHoriz[lastIdx]
                if run.row - prev.rMax <= 2 && abs(run.c0 - prev.c0) <= 4 && abs(run.c1 - prev.c1) <= 4 {
                    mergedHoriz[lastIdx] = (prev.rMin, run.row, min(prev.c0, run.c0), max(prev.c1, run.c1))
                    continue
                }
            }
            mergedHoriz.append((run.row, run.row, run.c0, run.c1))
        }
        for hr in mergedHoriz {
            let thicknessPt = CGFloat(hr.rMax - hr.rMin + 1) * ptPerPxY
            guard thicknessPt <= 6.0 else { continue }
            let x0 = pageBounds.minX + CGFloat(hr.c0) * ptPerPxX
            let x1 = pageBounds.minX + CGFloat(hr.c1 + 1) * ptPerPxX
            let yTop = pageBounds.maxY - CGFloat(hr.rMin) * ptPerPxY
            let yBot = pageBounds.maxY - CGFloat(hr.rMax + 1) * ptPerPxY
            barriers.append(LayoutGraphicBarrier(
                kind: .horizontalRule,
                bounds: PDFPageRect(x: x0, y: yBot, width: max(1.0, x1 - x0), height: max(1.0, yTop - yBot)),
                isStroked: true,
                isFilled: false,
                lineWidth: max(1.0, thicknessPt)
            ))
        }

        // 聚类连续相邻列形成竖栏分割线
        var mergedVert: [(cMin: Int, cMax: Int, r0: Int, r1: Int)] = []
        for run in vertRuns {
            if let lastIdx = mergedVert.indices.last {
                let prev = mergedVert[lastIdx]
                if run.col - prev.cMax <= 2 && abs(run.r0 - prev.r0) <= 4 && abs(run.r1 - prev.r1) <= 4 {
                    mergedVert[lastIdx] = (prev.cMin, run.col, min(prev.r0, run.r0), max(prev.r1, run.r1))
                    continue
                }
            }
            mergedVert.append((run.col, run.col, run.r0, run.r1))
        }
        for vr in mergedVert {
            let thicknessPt = CGFloat(vr.cMax - vr.cMin + 1) * ptPerPxX
            guard thicknessPt <= 6.0 else { continue }
            let x0 = pageBounds.minX + CGFloat(vr.cMin) * ptPerPxX
            let x1 = pageBounds.minX + CGFloat(vr.cMax + 1) * ptPerPxX
            let yTop = pageBounds.maxY - CGFloat(vr.r0) * ptPerPxY
            let yBot = pageBounds.maxY - CGFloat(vr.r1 + 1) * ptPerPxY
            barriers.append(LayoutGraphicBarrier(
                kind: .verticalDivider,
                bounds: PDFPageRect(x: x0, y: yBot, width: max(1.0, x1 - x0), height: max(1.0, yTop - yBot)),
                isStroked: true,
                isFilled: false,
                lineWidth: max(1.0, thicknessPt)
            ))
        }

        return barriers
    }

    nonisolated private static func mergeGraphicBarriers(_ raw: [LayoutGraphicBarrier]) -> [LayoutGraphicBarrier] {
        guard raw.count > 1 else { return raw }
        var out: [LayoutGraphicBarrier] = []
        out.reserveCapacity(raw.count)
        for item in raw {
            let r = item.bounds
            let dup = out.contains { prev in
                guard prev.kind == item.kind else { return false }
                let pr = prev.bounds
                return abs(pr.x - r.x) <= 3.0
                    && abs(pr.y - r.y) <= 3.0
                    && abs(pr.width - r.width) <= 5.0
                    && abs(pr.height - r.height) <= 5.0
            }
            if !dup {
                out.append(item)
            }
        }
        return out
    }

    nonisolated private static func proportionalSubRect(
        in container: CGRect,
        for range: Range<String.Index>,
        inside text: String,
        totalCount: Int
    ) -> CGRect {
        let startOffset = text.distance(from: text.startIndex, to: range.lowerBound)
        let len = text.distance(from: range.lowerBound, to: range.upperBound)
        let fStart = CGFloat(startOffset) / CGFloat(max(1, totalCount))
        let fEnd = CGFloat(startOffset + len) / CGFloat(max(1, totalCount))
        return CGRect(
            x: container.minX + container.width * fStart,
            y: container.minY,
            width: max(1.0, container.width * (fEnd - fStart)),
            height: container.height
        )
    }

    // MARK: - Adaptive Whitespace-Preserving Preprocessing

    private struct LuminanceStats {
        let mean: Double
        let stdDev: Double
        let dynamicRange: Double
        let p10: Double
    }

    private func adaptiveEnhanceForOCR(_ image: CGImage) -> CGImage? {
        guard let stats = Self.sampleLuminanceStats(image) else {
            return image
        }

        // 白底清晰扫描书页（大面积白纸致标准差偏小但黑字边界锐利）及常规均衡扫描件均直接跳过对比拉伸，100% 保护词间细白隙
        let isWhitePaperCleanScan = stats.mean >= 0.85
            && stats.p10 <= 0.72
            && stats.dynamicRange >= 0.12
            && stats.stdDev >= 0.045
        let isClassicBalancedScan = stats.dynamicRange >= 0.35
            && stats.stdDev >= 0.14
            && stats.mean >= 0.45
        if isWhitePaperCleanScan || isClassicBalancedScan {
            return image
        }

        // 仅对真正灰暗/低对比扫描页（p10 > 0.72 或 mean < 0.85 && dynRange < 0.35）施加强度温和的局部色调平衡（绝不用 CIUnsharpMask）
        let needsContrastEnhance = stats.p10 > 0.72 || (stats.mean < 0.85 && stats.dynamicRange < 0.35)
        guard needsContrastEnhance else {
            return image
        }
        let input = CIImage(cgImage: image)
        guard let colorCtrl = CIFilter(name: "CIColorControls") else { return image }
        colorCtrl.setValue(input, forKey: kCIInputImageKey)
        colorCtrl.setValue(0.0, forKey: kCIInputSaturationKey)

        let contrastBoost: Double = stats.dynamicRange < 0.25 ? 1.14 : 1.08
        let brightnessBoost: Double = stats.mean < 0.38 ? 0.08 : (stats.mean < 0.45 ? 0.04 : 0.01)
        colorCtrl.setValue(contrastBoost, forKey: kCIInputContrastKey)
        colorCtrl.setValue(brightnessBoost, forKey: kCIInputBrightnessKey)

        guard let output = colorCtrl.outputImage else { return image }
        return ciContext.createCGImage(output, from: output.extent) ?? image
    }

    nonisolated private static func sampleLuminanceStats(_ image: CGImage) -> LuminanceStats? {
        let sampleSize = 64
        let count = sampleSize * sampleSize
        var pixels = [UInt8](repeating: 0, count: count)
        let colorSpace = CGColorSpaceCreateDeviceGray()
        guard let ctx = CGContext(
            data: &pixels,
            width: sampleSize,
            height: sampleSize,
            bitsPerComponent: 8,
            bytesPerRow: sampleSize,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else {
            return nil
        }

        ctx.interpolationQuality = .low
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: sampleSize, height: sampleSize))

        var sum = 0.0
        var sumSq = 0.0
        var histogram = [Int](repeating: 0, count: 256)
        for p in pixels {
            let v = Double(p) / 255.0
            sum += v
            sumSq += v * v
            histogram[Int(p)] += 1
        }
        let mean = sum / Double(count)
        let variance = max(0.0, (sumSq / Double(count)) - (mean * mean))
        let stdDev = sqrt(variance)

        let p05Target = Int(Double(count) * 0.05)
        let p10Target = Int(Double(count) * 0.10)
        let p95Target = Int(Double(count) * 0.95)
        var cumulative = 0
        var p05 = 0
        var p10 = 0
        var p95 = 255
        var foundP05 = false
        var foundP10 = false
        for level in 0..<256 {
            cumulative += histogram[level]
            if !foundP05 && cumulative >= p05Target {
                p05 = level
                foundP05 = true
            }
            if !foundP10 && cumulative >= p10Target {
                p10 = level
                foundP10 = true
            }
            if cumulative >= p95Target {
                p95 = level
                break
            }
        }
        let dynamicRange = Double(max(0, p95 - p05)) / 255.0
        let p10Normalized = Double(p10) / 255.0
        return LuminanceStats(mean: mean, stdDev: stdDev, dynamicRange: dynamicRange, p10: p10Normalized)
    }

    nonisolated private static func splitLineIntoWordRanges(_ text: String) -> [Range<String.Index>] {
        var ranges: [Range<String.Index>] = []
        var tokenStart: String.Index?
        for idx in text.indices {
            if text[idx].isWhitespace {
                if let start = tokenStart {
                    ranges.append(start..<idx)
                    tokenStart = nil
                }
            } else if tokenStart == nil {
                tokenStart = idx
            }
        }
        if let start = tokenStart {
            ranges.append(start..<text.endIndex)
        }
        return ranges
    }
}
