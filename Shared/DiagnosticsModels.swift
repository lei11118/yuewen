import Foundation
import Observation

/// 轻量级原型诊断遥测，用于第 24.2 节真机帧时间、缓存耗时与 OCR 次数实测。
@MainActor
@Observable
public final class DiagnosticsTracker {
    public private(set) var recentFrameTimesMs: [Double] = []
    public private(set) var recentCacheReadsMs: [Double] = []
    public private(set) var recentTranslationLatenciesMs: [Double] = []
    public private(set) var lastExtractionSource: String = "-"
    public private(set) var ocrInvocationCount: Int = 0
    public private(set) var committedStrokeCount: Int = 0
    public private(set) var committedSampleCount: Int = 0

    private let maxSamples = 240

    public init() {}

    public func recordFrameTimeMs(_ ms: Double) {
        append(ms, into: &recentFrameTimesMs)
    }

    public func recordFrameTimeBatch(_ values: [Double]) {
        guard !values.isEmpty else { return }
        for v in values {
            recentFrameTimesMs.append(v)
        }
        if recentFrameTimesMs.count > maxSamples {
            recentFrameTimesMs.removeFirst(recentFrameTimesMs.count - maxSamples)
        }
    }

    public func recordCacheReadMs(_ ms: Double) {
        append(ms, into: &recentCacheReadsMs)
    }

    public func recordTranslationLatencyMs(_ ms: Double) {
        append(ms, into: &recentTranslationLatenciesMs)
    }

    public func recordExtraction(source: TextExtractionSource, didInvokeOCR: Bool) {
        if lastExtractionSource != source.rawValue {
            lastExtractionSource = source.rawValue
        }
        if didInvokeOCR {
            ocrInvocationCount += 1
        }
    }

    public func updateStrokeStats(strokes: Int, samples: Int) {
        if committedStrokeCount != strokes {
            committedStrokeCount = strokes
        }
        if committedSampleCount != samples {
            committedSampleCount = samples
        }
    }

    public var frameTimeP95Ms: Double {
        percentile(recentFrameTimesMs, p: 0.95)
    }

    public var cacheReadP95Ms: Double {
        percentile(recentCacheReadsMs, p: 0.95)
    }

    public var translationP95Ms: Double {
        percentile(recentTranslationLatenciesMs, p: 0.95)
    }

    private func append(_ value: Double, into buffer: inout [Double]) {
        buffer.append(value)
        if buffer.count > maxSamples {
            buffer.removeFirst(buffer.count - maxSamples)
        }
    }

    private func percentile(_ values: [Double], p: Double) -> Double {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        let idx = min(sorted.count - 1, Int(Double(sorted.count - 1) * p))
        return sorted[idx]
    }
}
