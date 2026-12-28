import Darwin
import Foundation
import Observation

/// 采样当前进程真实物理驻留内存（Darwin `task_vm_info.phys_footprint`，与 iOS Jetsam / Xcode Memory Gauge 一致）。
public enum MemoryFootprintSampler {
    public static func currentPhysFootprintMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size
        )
        let kerr = withUnsafeMutablePointer(to: &info) { ptr -> kern_return_t in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), intPtr, &count)
            }
        }
        guard kerr == KERN_SUCCESS else { return 0.0 }
        return Double(info.phys_footprint) / (1024.0 * 1024.0)
    }
}

/// 双态生命周期与非阅读态资源归零探针：
/// 用于实测切换进入 `ArchivalReaderView` 后，非阅读态视图 (`SanctuaryShellView` / `Botanical3DViews` / `FrostedBackdropCanvas`)
/// 与装饰 `TimelineView` 是否已从视图树彻底销毁。
public struct LifecycleIsolationSnapshot: Equatable, Sendable {
    public let liveSanctuaryShellCount: Int
    public let liveBotanicalPlateCount: Int
    public let liveBackdropCanvasCount: Int
    public let liveArchivalReaderCount: Int
    public let activeTimelineViewCount: Int
    public let residentMemoryMB: Double
    public let lastPurgedNonReadingCacheAt: Date?

    public init(
        liveSanctuaryShellCount: Int,
        liveBotanicalPlateCount: Int,
        liveBackdropCanvasCount: Int,
        liveArchivalReaderCount: Int,
        activeTimelineViewCount: Int,
        residentMemoryMB: Double,
        lastPurgedNonReadingCacheAt: Date?
    ) {
        self.liveSanctuaryShellCount = liveSanctuaryShellCount
        self.liveBotanicalPlateCount = liveBotanicalPlateCount
        self.liveBackdropCanvasCount = liveBackdropCanvasCount
        self.liveArchivalReaderCount = liveArchivalReaderCount
        self.activeTimelineViewCount = activeTimelineViewCount
        self.residentMemoryMB = residentMemoryMB
        self.lastPurgedNonReadingCacheAt = lastPurgedNonReadingCacheAt
    }

    public var isReaderStrictlyIsolated: Bool {
        liveArchivalReaderCount > 0
            && liveSanctuaryShellCount == 0
            && liveBotanicalPlateCount == 0
            && liveBackdropCanvasCount == 0
            && activeTimelineViewCount == 0
    }
}

/// 轻量级原型诊断遥测，用于第 24.2 节真机帧时间、缓存耗时、OCR 次数及 M1 双态隔离与内存快照实测。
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

    // M1 双态硬隔离活跃实例计数
    public private(set) var liveSanctuaryShellCount: Int = 0
    public private(set) var liveBotanicalPlateCount: Int = 0
    public private(set) var liveBackdropCanvasCount: Int = 0
    public private(set) var liveArchivalReaderCount: Int = 0
    public private(set) var activeTimelineViewCount: Int = 0
    public private(set) var lastPurgedNonReadingCacheAt: Date?

    private let maxSamples = 240

    public init() {}

    public func registerSanctuaryShellMount(_ delta: Int) {
        liveSanctuaryShellCount = max(0, liveSanctuaryShellCount + delta)
    }

    public func registerBotanicalPlateMount(_ delta: Int) {
        liveBotanicalPlateCount = max(0, liveBotanicalPlateCount + delta)
    }

    public func registerBackdropCanvasMount(_ delta: Int) {
        liveBackdropCanvasCount = max(0, liveBackdropCanvasCount + delta)
    }

    public func registerArchivalReaderMount(_ delta: Int) {
        liveArchivalReaderCount = max(0, liveArchivalReaderCount + delta)
    }

    public func registerTimelineViewMount(_ delta: Int) {
        activeTimelineViewCount = max(0, activeTimelineViewCount + delta)
    }

    public func markNonReadingCachesPurged(at timestamp: Date = Date()) {
        lastPurgedNonReadingCacheAt = timestamp
    }

    public func captureIsolationSnapshot() -> LifecycleIsolationSnapshot {
        LifecycleIsolationSnapshot(
            liveSanctuaryShellCount: liveSanctuaryShellCount,
            liveBotanicalPlateCount: liveBotanicalPlateCount,
            liveBackdropCanvasCount: liveBackdropCanvasCount,
            liveArchivalReaderCount: liveArchivalReaderCount,
            activeTimelineViewCount: activeTimelineViewCount,
            residentMemoryMB: MemoryFootprintSampler.currentPhysFootprintMB(),
            lastPurgedNonReadingCacheAt: lastPurgedNonReadingCacheAt
        )
    }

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
