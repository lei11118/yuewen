import SwiftUI
import UIKit

/// 瑞士国际风格可自由拖动、自由缩放尺寸的浮窗容器（全站统一底座）：
/// - 0pt 锐利直角 + 1.5pt 纯黑建筑级外框 + 反白高对比纯黑顶部拖拽控制条 + 瑞士红标识方块；
/// - 顶栏全区可自由移动，右下角折角标尺手柄可无级缩放；
/// - `allowsBackgroundInteraction = true` 时不阻断底层阅读滚屏与文本拖选。
public struct FloatingResizableWindow<Content: View>: View {
    public let windowID: String
    public let title: String
    public let subtitle: String?
    public let minSize: CGSize
    public let defaultSize: CGSize
    public let initialNormalizedOrigin: CGPoint?
    public let allowsBackgroundInteraction: Bool
    public let closeIdentifier: String?
    public let onClose: () -> Void
    @ViewBuilder public let content: () -> Content

    @State private var currentSize: CGSize
    @State private var currentOffset: CGSize?
    @GestureState private var liveDragDelta: CGSize = .zero
    @GestureState private var liveResizeDelta: CGSize = .zero

    public init(
        windowID: String,
        title: String,
        subtitle: String? = nil,
        minSize: CGSize = CGSize(width: 300, height: 220),
        defaultSize: CGSize = CGSize(width: 440, height: 420),
        initialNormalizedOrigin: CGPoint? = nil,
        allowsBackgroundInteraction: Bool = false,
        closeIdentifier: String? = nil,
        onClose: @escaping () -> Void,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.windowID = windowID
        self.title = title
        self.subtitle = subtitle
        self.minSize = minSize
        self.defaultSize = defaultSize
        self.initialNormalizedOrigin = initialNormalizedOrigin
        self.allowsBackgroundInteraction = allowsBackgroundInteraction
        self.closeIdentifier = closeIdentifier
        self.onClose = onClose
        self.content = content
        self._currentSize = State(initialValue: defaultSize)
    }

    public var body: some View {
        GeometryReader { geo in
            let safeW = max(minSize.width, geo.size.width - 28)
            let safeH = max(minSize.height, geo.size.height - 28)
            let clampedWidth = min(safeW, max(minSize.width, currentSize.width + liveResizeDelta.width))
            let clampedHeight = min(safeH, max(minSize.height, currentSize.height + liveResizeDelta.height))

            let defaultX = initialNormalizedOrigin.map {
                max(14, min(geo.size.width - clampedWidth - 14, geo.size.width * $0.x - clampedWidth * 0.5))
            } ?? max(14, (geo.size.width - clampedWidth) * 0.5)

            let defaultY = initialNormalizedOrigin.map {
                max(14, min(geo.size.height - clampedHeight - 14, geo.size.height * $0.y - clampedHeight * 0.5))
            } ?? max(14, (geo.size.height - clampedHeight) * 0.5)

            let baseOffset = currentOffset ?? CGSize(width: defaultX, height: defaultY)
            let effectiveX = max(12, min(geo.size.width - clampedWidth - 12, baseOffset.width + liveDragDelta.width))
            let effectiveY = max(12, min(geo.size.height - clampedHeight - 12, baseOffset.height + liveDragDelta.height))

            ZStack(alignment: .topLeading) {
                if !allowsBackgroundInteraction {
                    Color.black.opacity(0.24)
                        .ignoresSafeArea()
                        .contentShape(Rectangle())
                        .onTapGesture {
                            onClose()
                        }
                        .accessibilityIdentifier("window.\(windowID).backdrop")
                }

                VStack(spacing: 0) {
                    // 纯黑高反差瑞士风格拖拽顶栏
                    HStack(spacing: 10) {
                        Rectangle()
                            .fill(YuewenTheme.Colors.swissRed)
                            .frame(width: 8, height: 8)

                        Text(title)
                            .font(.system(size: 12.5, weight: .bold))
                            .tracking(0.6)
                            .foregroundStyle(YuewenTheme.Colors.paperSurface)
                            .lineLimit(1)

                        if let subtitle, !subtitle.isEmpty {
                            Text("/ \(subtitle)")
                                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(YuewenTheme.Colors.paperSurface.opacity(0.70))
                                .lineLimit(1)
                        }

                        Spacer(minLength: 8)

                        Text("\(Int(clampedWidth))×\(Int(clampedHeight))")
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(YuewenTheme.Colors.paperSurface.opacity(0.65))

                        Button(action: onClose) {
                            Image(systemName: "xmark")
                                .font(.system(size: 10.5, weight: .bold))
                                .foregroundStyle(YuewenTheme.Colors.primaryText)
                                .frame(width: 24, height: 24)
                                .background(YuewenTheme.Colors.paperSurface)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("关闭")
                        .accessibilityIdentifier(closeIdentifier ?? "window.\(windowID).close")
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(YuewenTheme.Colors.primaryText)
                    .contentShape(Rectangle())
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("window.\(windowID).dragBar")
                    .gesture(
                        DragGesture(minimumDistance: 3, coordinateSpace: .named("FloatingBounds_\(windowID)"))
                            .updating($liveDragDelta) { value, state, _ in
                                state = value.translation
                            }
                            .onEnded { value in
                                let originNow = currentOffset ?? CGSize(width: defaultX, height: defaultY)
                                currentOffset = CGSize(
                                    width: max(12, min(geo.size.width - clampedWidth - 12, originNow.width + value.translation.width)),
                                    height: max(12, min(geo.size.height - clampedHeight - 12, originNow.height + value.translation.height))
                                )
                            }
                    )

                    content()
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
                .frame(width: clampedWidth, height: clampedHeight)
                .background(YuewenTheme.Colors.elevatedCard)
                .overlay(
                    Rectangle()
                        .strokeBorder(YuewenTheme.Colors.primaryText, lineWidth: 1.5)
                )
                .overlay(alignment: .bottomTrailing) {
                    ResizeCornerGrip()
                        .frame(width: 30, height: 30)
                        .contentShape(Rectangle())
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("调整\(title)大小")
                        .accessibilityIdentifier("window.\(windowID).resizeHandle")
                        .gesture(
                            DragGesture(minimumDistance: 2, coordinateSpace: .named("FloatingBounds_\(windowID)"))
                                .updating($liveResizeDelta) { value, state, _ in
                                    state = value.translation
                                }
                                .onEnded { value in
                                    let nextW = min(safeW, max(minSize.width, currentSize.width + value.translation.width))
                                    let nextH = min(safeH, max(minSize.height, currentSize.height + value.translation.height))
                                    currentSize = CGSize(width: nextW, height: nextH)
                                }
                        )
                }
                .offset(x: effectiveX, y: effectiveY)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("window.\(windowID)")
            }
            .coordinateSpace(name: "FloatingBounds_\(windowID)")
        }
    }
}

private struct ResizeCornerGrip: View {
    var body: some View {
        Canvas { ctx, size in
            var p1 = Path()
            p1.move(to: CGPoint(x: size.width - 14, y: size.height - 4))
            p1.addLine(to: CGPoint(x: size.width - 4, y: size.height - 14))
            var p2 = Path()
            p2.move(to: CGPoint(x: size.width - 9, y: size.height - 4))
            p2.addLine(to: CGPoint(x: size.width - 4, y: size.height - 9))
            ctx.stroke(p1, with: .color(YuewenTheme.Colors.primaryText), style: StrokeStyle(lineWidth: 1.5, lineCap: .square))
            ctx.stroke(p2, with: .color(YuewenTheme.Colors.swissRed), style: StrokeStyle(lineWidth: 1.5, lineCap: .square))
        }
    }
}

/// 原生可读自由选字编辑器包装（允许单字/任意跨句拖拽选择并调起「跃文翻译 / 朗读 / 加入智库 / 制卡 / 复制」系统菜单）。
public struct SelectableEditorialTextView: UIViewRepresentable {
    public let text: String
    public let font: UIFont
    public let textColor: UIColor
    public let lineSpacing: CGFloat
    public let onTranslateSelection: @MainActor (String, String) -> Void
    public let onSpeakSelection: (@MainActor (String) -> Void)?
    public let onSaveToKnowledge: (@MainActor (String, String) -> Void)?
    public let onSaveToMemory: (@MainActor (String, String) -> Void)?
    public let onSelectionChanged: (@MainActor (String, String) -> Void)?

    public init(
        text: String,
        font: UIFont,
        textColor: UIColor = UIColor.label,
        lineSpacing: CGFloat = 6.0,
        onTranslateSelection: @escaping @MainActor (String, String) -> Void,
        onSpeakSelection: (@MainActor (String) -> Void)? = nil,
        onSaveToKnowledge: (@MainActor (String, String) -> Void)? = nil,
        onSaveToMemory: (@MainActor (String, String) -> Void)? = nil,
        onSelectionChanged: (@MainActor (String, String) -> Void)? = nil
    ) {
        self.text = text
        self.font = font
        self.textColor = textColor
        self.lineSpacing = lineSpacing
        self.onTranslateSelection = onTranslateSelection
        self.onSpeakSelection = onSpeakSelection
        self.onSaveToKnowledge = onSaveToKnowledge
        self.onSaveToMemory = onSaveToMemory
        self.onSelectionChanged = onSelectionChanged
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    public func makeUIView(context: Context) -> EditorialTextView {
        let tv = EditorialTextView()
        tv.isEditable = false
        tv.isSelectable = true
        tv.isScrollEnabled = false
        tv.backgroundColor = .clear
        tv.tintColor = UIColor(red: 0.882, green: 0.024, blue: 0.000, alpha: 1.0)
        tv.textContainerInset = UIEdgeInsets(top: 2, left: 0, bottom: 2, right: 0)
        tv.textContainer.lineFragmentPadding = 0
        tv.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        tv.delegate = context.coordinator
        applyAttributedText(to: tv)
        return tv
    }

    public func updateUIView(_ uiView: EditorialTextView, context: Context) {
        context.coordinator.parent = self
        if uiView.renderedKey != "\(text.hashValue)_\(font.pointSize)_\(font.familyName)_\(lineSpacing)" {
            applyAttributedText(to: uiView)
        }
    }

    public func sizeThatFits(_ proposal: ProposedViewSize, uiView: EditorialTextView, context: Context) -> CGSize? {
        let targetW = max(120, proposal.width ?? 640)
        let fit = uiView.sizeThatFits(CGSize(width: targetW, height: .greatestFiniteMagnitude))
        return CGSize(width: targetW, height: ceil(fit.height))
    }

    private func applyAttributedText(to tv: EditorialTextView) {
        let paraStyle = NSMutableParagraphStyle()
        paraStyle.lineSpacing = lineSpacing
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: textColor,
            .paragraphStyle: paraStyle
        ]
        tv.attributedText = NSAttributedString(string: text, attributes: attrs)
        tv.renderedKey = "\(text.hashValue)_\(font.pointSize)_\(font.familyName)_\(lineSpacing)"
        tv.invalidateIntrinsicContentSize()
    }

    public final class EditorialTextView: UITextView {
        var renderedKey: String = ""
    }

    @MainActor
    public final class Coordinator: NSObject, @MainActor UITextViewDelegate {
        var parent: SelectableEditorialTextView

        init(parent: SelectableEditorialTextView) {
            self.parent = parent
        }

        public func textViewDidChangeSelection(_ textView: UITextView) {
            guard let onSelectionChanged = parent.onSelectionChanged else { return }
            let range = textView.selectedRange
            guard range.length > 0,
                  let ns = textView.text as NSString?,
                  range.location + range.length <= ns.length else {
                onSelectionChanged("", parent.text)
                return
            }
            let snippet = ns.substring(with: range).trimmingCharacters(in: .whitespacesAndNewlines)
            onSelectionChanged(snippet, parent.text)
        }

        public func textView(
            _ textView: UITextView,
            editMenuForTextIn range: NSRange,
            suggestedActions: [UIMenuElement]
        ) -> UIMenu? {
            guard range.length > 0,
                  let ns = textView.text as NSString?,
                  range.location + range.length <= ns.length else {
                return UIMenu(children: suggestedActions)
            }
            let snippet = ns.substring(with: range).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !snippet.isEmpty else {
                return UIMenu(children: suggestedActions)
            }
            let contextParagraph = parent.text
            var customActions: [UIAction] = []

            customActions.append(UIAction(
                title: "跃文翻译",
                image: UIImage(systemName: "character.bubble")
            ) { [weak self] _ in
                guard let self else { return }
                self.parent.onTranslateSelection(snippet, contextParagraph)
            })

            if let onSpeak = parent.onSpeakSelection {
                customActions.append(UIAction(
                    title: "朗读",
                    image: UIImage(systemName: "speaker.wave.2")
                ) { _ in
                    onSpeak(snippet)
                })
            }

            if let onKnow = parent.onSaveToKnowledge {
                customActions.append(UIAction(
                    title: "入智库",
                    image: UIImage(systemName: "point.3.connected.trianglepath.dotted")
                ) { _ in
                    onKnow(snippet, contextParagraph)
                })
            }

            if let onMem = parent.onSaveToMemory {
                customActions.append(UIAction(
                    title: "制记忆卡",
                    image: UIImage(systemName: "brain.head.profile")
                ) { _ in
                    onMem(snippet, contextParagraph)
                })
            }

            return UIMenu(children: customActions + suggestedActions)
        }
    }
}
