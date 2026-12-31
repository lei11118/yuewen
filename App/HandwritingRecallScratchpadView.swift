import SwiftUI
import UIKit

/// M4 内置手写主动提取默写/绘图回忆板：
/// - 直接复用现有 `PencilCanvasView` + Metal 物理手写层（支持 Apple Pencil 与手指双输入）；
/// - 一旦用户落笔默写或推导公式，自动回调 `hasHandwrittenAttempt = true`，与 ARTS 二键及 FSRS-6 手写主动提取编码加成联动；
/// - 卡片切换时随 `resetToken` 自动清空纸面，保持极简书页美学。
public struct HandwritingRecallScratchpadView: View {
    @Binding public var hasHandwrittenAttempt: Bool
    public let resetToken: UUID
    public let height: CGFloat
    /// 首次落笔瞬间触发（供复习界面立即冻结纯检索秒表 `retrievalStopwatch`，防止手写运动耗时污染 ARTS 与疲劳基线）。
    public let onFirstStrokeBegan: (() -> Void)?

    @State private var editor = StrokeEditor()
    @State private var strokeCount: Int = 0
    @State private var clearRevision: Int = 0
    @State private var didNotifyFirstStroke: Bool = false

    public init(
        hasHandwrittenAttempt: Binding<Bool>,
        resetToken: UUID,
        height: CGFloat = 156,
        onFirstStrokeBegan: (() -> Void)? = nil
    ) {
        self._hasHandwrittenAttempt = hasHandwrittenAttempt
        self.resetToken = resetToken
        self.height = height
        self.onFirstStrokeBegan = onFirstStrokeBegan
    }

    public var body: some View {
        let padShape = ArchitecturalChamferShape(topLeading: 2, topTrailing: 8, bottomTrailing: 2, bottomLeading: 6)

        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Label("手写默写 / 推导回忆板", systemImage: "pencil.and.outline")
                    .font(YuewenFonts.humanistUI(size: 11.5, weight: .bold))
                    .foregroundStyle(YuewenTheme.Colors.primaryText)

                if hasHandwrittenAttempt {
                    Text("已主动手写编码 +")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(YuewenTheme.Colors.botanicalEmerald)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            Capsule()
                                .fill(YuewenTheme.Colors.botanicalEmerald.opacity(0.14))
                        )
                }

                Spacer()

                if strokeCount > 0 {
                    Button {
                        editor.undo()
                        syncStrokeState()
                    } label: {
                        Image(systemName: "arrow.uturn.backward")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                            .frame(width: 28, height: 24)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("memory.scratchpad.undoBtn")

                    Button {
                        editor.clearAll()
                        clearRevision &+= 1
                        syncStrokeState()
                    } label: {
                        Text("清空")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("memory.scratchpad.clearBtn")
                }
            }

            ZStack {
                // 极简纸面格线衬底
                padShape
                    .fill(YuewenAtelierTokens.warmApricotPaper.opacity(0.92))
                    .overlay(
                        VStack(spacing: 0) {
                            Spacer()
                            Rectangle().fill(YuewenTheme.Colors.hairlineBorder.opacity(0.45)).frame(height: 0.6)
                            Spacer()
                            Rectangle().fill(YuewenTheme.Colors.hairlineBorder.opacity(0.45)).frame(height: 0.6)
                            Spacer()
                        }
                        .padding(.horizontal, 12)
                    )
                    .overlay(
                        padShape.strokeBorder(
                            hasHandwrittenAttempt
                                ? YuewenTheme.Colors.botanicalEmerald.opacity(0.65)
                                : YuewenTheme.Colors.hairlineBorder,
                            lineWidth: 1.0
                        )
                    )

                if strokeCount == 0 {
                    Text("用 Apple Pencil 或手指在此默写拼写、公式或草图")
                        .font(YuewenFonts.poeticItalic(size: 12))
                        .foregroundStyle(YuewenTheme.Colors.secondaryText.opacity(0.7))
                        .allowsHitTesting(false)
                }

                MetalScratchpadRepresentable(
                    editor: editor,
                    revision: clearRevision,
                    onFirstInteractionBegan: {
                        if !didNotifyFirstStroke {
                            didNotifyFirstStroke = true
                            onFirstStrokeBegan?()
                        }
                    },
                    onMutated: {
                        syncStrokeState()
                    }
                )
                .clipShape(padShape)
            }
            .frame(height: height)
        }
        .onChange(of: resetToken) { _, _ in
            editor.clearAll()
            clearRevision &+= 1
            didNotifyFirstStroke = false
            syncStrokeState()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("memory.scratchpad")
    }

    private func syncStrokeState() {
        strokeCount = editor.strokes.count
        hasHandwrittenAttempt = strokeCount > 0
        if strokeCount > 0 && !didNotifyFirstStroke {
            didNotifyFirstStroke = true
            onFirstStrokeBegan?()
        }
    }
}

private struct MetalScratchpadRepresentable: UIViewRepresentable {
    let editor: StrokeEditor
    let revision: Int
    let onFirstInteractionBegan: @MainActor () -> Void
    let onMutated: @MainActor () -> Void

    func makeUIView(context: Context) -> PencilCanvasView {
        let canvas = PencilCanvasView(
            pageIndex: 0,
            pageMediaBounds: CGRect(x: 0, y: 0, width: 420, height: 180),
            editor: editor
        )
        canvas.toolMode = .fountainPen
        canvas.inputPolicy = .pencilOrFinger
        canvas.brushHexColor = "#1B232E"
        canvas.baseStrokeWidth = 2.2
        canvas.onInteractionBegan = onFirstInteractionBegan
        canvas.onCanvasMutated = onMutated
        return canvas
    }

    func updateUIView(_ uiView: PencilCanvasView, context: Context) {
        _ = revision
        uiView.onInteractionBegan = onFirstInteractionBegan
        uiView.onCanvasMutated = onMutated
        uiView.syncFromEditor(forceInvalidate: false)
    }
}
