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

/// 高精度本地 OCR 识别引擎（强化彩底表格、小字斜体与多栏排版）：
/// - 预处理：CoreImage 去彩底转高对比度灰度并轻度反锐化增强，显著提升浅色底纹/表格框内文字对比度；
/// - 识别参数：全程优先 `.accurate` 神经网络模型、`minimumTextHeight = 0.003`、`usesLanguageCorrection = true`、`automaticallyDetectsLanguage = true`；
/// - 坐标与分词：按词元范围提取真实 boundingBox，并回送统一的连字/粘连/边界后处理管道。
public actor VisionOCRService: OCRRecognizing {
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    public init() {}

    public func recognizeImage(
        _ cgImage: CGImage,
        pageBounds: CGRect,
        pageIndex: Int,
        languages: [String] = ["en-US", "zh-Hans"]
    ) async throws -> [RawTextFragment] {
        let preparedImage = enhanceForOCR(cgImage) ?? cgImage
        do {
            return try await runRecognition(
                on: preparedImage,
                pageBounds: pageBounds,
                pageIndex: pageIndex,
                languages: languages,
                level: .accurate
            )
        } catch {
            // 若极少数受限环境不支持 .accurate，安全回退 .fast
            return try await runRecognition(
                on: preparedImage,
                pageBounds: pageBounds,
                pageIndex: pageIndex,
                languages: languages,
                level: .fast
            )
        }
    }

    private func runRecognition(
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
                for observation in observations {
                    guard let candidate = observation.topCandidates(1).first else { continue }
                    let lineText = candidate.string
                    guard !lineText.isEmpty else { continue }

                    let words = VisionOCRService.splitLineIntoWordRanges(lineText)
                    if words.isEmpty {
                        let rect = PageCoordinateTransform.fromVisionNormalizedBox(observation.boundingBox, in: pageBounds)
                        fragments.append(RawTextFragment(pageIndex: pageIndex, text: lineText, bounds: rect))
                        continue
                    }

                    for (wIdx, wordRange) in words.enumerated() {
                        let wordStr = String(lineText[wordRange])
                        let followedBySpace = (wIdx < words.count - 1)
                        if let wordBox = try? candidate.boundingBox(for: wordRange)?.boundingBox {
                            let rect = PageCoordinateTransform.fromVisionNormalizedBox(wordBox, in: pageBounds)
                            fragments.append(RawTextFragment(
                                pageIndex: pageIndex,
                                text: wordStr,
                                bounds: rect,
                                followedByWhitespaceInSource: followedBySpace
                            ))
                        } else {
                            let rect = PageCoordinateTransform.fromVisionNormalizedBox(observation.boundingBox, in: pageBounds)
                            fragments.append(RawTextFragment(
                                pageIndex: pageIndex,
                                text: wordStr,
                                bounds: rect,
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

    private func enhanceForOCR(_ image: CGImage) -> CGImage? {
        let input = CIImage(cgImage: image)
        guard let colorCtrl = CIFilter(name: "CIColorControls") else { return nil }
        colorCtrl.setValue(input, forKey: kCIInputImageKey)
        colorCtrl.setValue(0.0, forKey: kCIInputSaturationKey)   // 去彩底色干扰（如粉/绿表格背景）
        colorCtrl.setValue(1.22, forKey: kCIInputContrastKey)    // 拉开文字与淡灰底对比
        colorCtrl.setValue(0.02, forKey: kCIInputBrightnessKey)
        guard let contrastOut = colorCtrl.outputImage else { return nil }

        let finalImage: CIImage
        if let sharp = CIFilter(name: "CIUnsharpMask") {
            sharp.setValue(contrastOut, forKey: kCIInputImageKey)
            sharp.setValue(1.2, forKey: kCIInputRadiusKey)
            sharp.setValue(0.65, forKey: kCIInputIntensityKey)
            finalImage = sharp.outputImage ?? contrastOut
        } else {
            finalImage = contrastOut
        }
        return ciContext.createCGImage(finalImage, from: finalImage.extent)
    }

    private static func splitLineIntoWordRanges(_ text: String) -> [Range<String.Index>] {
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
