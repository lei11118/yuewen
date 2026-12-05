import CoreGraphics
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

/// 负责在原生文字不可靠时对页面/区域图像执行 Vision OCR，并恢复页面坐标（ADR-002）。
public actor VisionOCRService: OCRRecognizing {
    public init() {}

    public func recognizeImage(
        _ cgImage: CGImage,
        pageBounds: CGRect,
        pageIndex: Int,
        languages: [String] = ["en-US", "zh-Hans"]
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

                    // 按词元分割获取可获得的最细粒度真实 OCR 包围盒（绝不虚构逐字符坐标）
                    let words = VisionOCRService.splitLineIntoWordRanges(lineText)
                    if words.isEmpty {
                        let rect = PageCoordinateTransform.fromVisionNormalizedBox(observation.boundingBox, in: pageBounds)
                        fragments.append(RawTextFragment(pageIndex: pageIndex, text: lineText, bounds: rect))
                        continue
                    }

                    for wordRange in words {
                        let wordStr = String(lineText[wordRange])
                        if let wordBox = try? candidate.boundingBox(for: wordRange)?.boundingBox {
                            let rect = PageCoordinateTransform.fromVisionNormalizedBox(wordBox, in: pageBounds)
                            fragments.append(RawTextFragment(pageIndex: pageIndex, text: wordStr, bounds: rect))
                        } else {
                            let rect = PageCoordinateTransform.fromVisionNormalizedBox(observation.boundingBox, in: pageBounds)
                            fragments.append(RawTextFragment(pageIndex: pageIndex, text: wordStr, bounds: rect))
                        }
                    }
                }
                continuation.resume(returning: fragments)
            }

            #if targetEnvironment(simulator)
            request.recognitionLevel = .fast
            #else
            request.recognitionLevel = .accurate
            #endif
            request.usesLanguageCorrection = true
            request.recognitionLanguages = languages

            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            do {
                try handler.perform([request])
            } catch {
                continuation.resume(throwing: error)
            }
        }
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
