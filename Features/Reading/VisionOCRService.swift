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

/// 高精度本地 OCR 识别引擎（自适应白隙保护预处理 + `VNRecognizedText.boundingBox(for:)` 精确词框）：
/// - 预处理：先采样评估图像亮度均值、标准差与动态范围；清晰扫描件直接跳过会制造白晕/吃掉细白隙的 `CIUnsharpMask` 与过度对比度拉升；仅对低对比/暗底扫描件施加温和亮度与对比度平衡；
/// - 识别参数：全程优先 `.accurate` 神经网络模型、`minimumTextHeight = 0.003`、`usesLanguageCorrection = true`、`automaticallyDetectsLanguage = true`；
/// - 精确词框：对切分出的子词及长粘连 ASCII token 的 DP 子词均调用 `candidate.boundingBox(for:)` 获取字符级精确框（仅返回 `nil` 时回退等比估算）。
public actor VisionOCRService: OCRRecognizing {
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    public init() {}

    public func recognizeImage(
        _ cgImage: CGImage,
        pageBounds: CGRect,
        pageIndex: Int,
        languages: [String] = ["en-US", "zh-Hans"]
    ) async throws -> [RawTextFragment] {
        let preparedImage = adaptiveEnhanceForOCR(cgImage) ?? cgImage
        do {
            return try await Self.runRecognition(
                on: preparedImage,
                pageBounds: pageBounds,
                pageIndex: pageIndex,
                languages: languages,
                level: .accurate
            )
        } catch {
            // 若极少数受限环境不支持 .accurate，安全回退 .fast
            return try await Self.runRecognition(
                on: preparedImage,
                pageBounds: pageBounds,
                pageIndex: pageIndex,
                languages: languages,
                level: .fast
            )
        }
    }

    nonisolated private static func runRecognition(
        on cgImage: CGImage,
        pageBounds: CGRect,
        pageIndex: Int,
        languages: [String],
        level: VNRequestTextRecognitionLevel
    ) async throws -> [RawTextFragment] {
        try await withCheckedThrowingContinuation { continuation in
            let request = VNRecognizeTextRequest { request, error in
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
                    let totalLineChars = max(1, lineText.count)
                    let words = splitLineIntoWordRanges(lineText)

                    if words.isEmpty {
                        fragments.append(RawTextFragment(pageIndex: pageIndex, text: lineText, bounds: PDFPageRect(lineRect)))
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
                                    followedByWhitespaceInSource: isLastSub ? followedBySpace : true
                                ))
                            }
                        } else {
                            fragments.append(RawTextFragment(
                                pageIndex: pageIndex,
                                text: wordStr,
                                bounds: PDFPageRect(wordRect),
                                followedByWhitespaceInSource: followedBySpace
                            ))
                        }
                    }
                }
                continuation.resume(returning: fragments)
            }

            request.recognitionLevel = level
            request.usesLanguageCorrection = true
            request.recognitionLanguages = languages
            request.minimumTextHeight = 0.003
            if #available(iOS 16.0, *) {
                request.automaticallyDetectsLanguage = true
            }

            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            do {
                try handler.perform([request])
            } catch {
                continuation.resume(throwing: error)
            }
        }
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
