import SwiftUI

public struct DiagnosticsOverlayView: View {
    public let diagnostics: DiagnosticsTracker

    public init(diagnostics: DiagnosticsTracker) {
        self.diagnostics = diagnostics
    }

    public var body: some View {
        HStack(spacing: 12) {
            metricPill(
                title: "帧时间 P95",
                value: String(format: "%.2f ms", diagnostics.frameTimeP95Ms),
                ok: diagnostics.frameTimeP95Ms <= 8.3 || diagnostics.frameTimeP95Ms == 0
            )
            metricPill(
                title: "缓存 P95",
                value: String(format: "%.2f ms", diagnostics.cacheReadP95Ms),
                ok: diagnostics.cacheReadP95Ms <= 20.0 || diagnostics.cacheReadP95Ms == 0
            )
            metricPill(
                title: "提取来源",
                value: diagnostics.lastExtractionSource,
                ok: true
            )
            metricPill(
                title: "OCR 触发",
                value: "\(diagnostics.ocrInvocationCount)",
                ok: true
            )
            metricPill(
                title: "笔迹/点",
                value: "\(diagnostics.committedStrokeCount)/\(diagnostics.committedSampleCount)",
                ok: true
            )
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(.secondary.opacity(0.25), lineWidth: 0.5))
    }

    private func metricPill(title: String, value: String, ok: Bool) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.caption.monospacedDigit().weight(.semibold))
                .foregroundStyle(ok ? Color.primary : Color.red)
        }
    }
}
