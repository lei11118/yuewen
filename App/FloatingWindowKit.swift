import SwiftUI
import UIKit

public enum WindowEntranceStyle: Sendable {
    case scaleFromAnchor
    case bookUnfold
    case reticleZoom
}

/// V8.0 黄金比例尖角可移动/可缩放浮窗容器：
/// - 严格使用非对称斐波那契斜切棱角（`ArchitecturalChamferShape`）与 1pt 双层结构边线；
/// - 支持从被点击按钮锚点坐标处差异化飞入展开（翻开展开 / 准星缩放 / 锚点弹入）。
public struct ResizableFloatingWindow<Content: View>: View {
    public let windowID: String
    public let title: String
    public let subtitle: String?
    public let minSize: CGSize
    public let defaultSize: CGSize
    public let initialNormalizedOrigin: CGPoint?
    public let spawnAnchorRect: CGRect?
    public let entranceStyle: WindowEntranceStyle
    public let allowsBackgroundInteraction: Bool
    public let closeIdentifier: String?
    public let onClose: () -> Void
    @ViewBuilder public let content: () -> Content

    @State private var currentOffset: CGSize?
    @State private var currentSize: CGSize
    @GestureState private var liveDragDelta: CGSize = .zero
    @GestureState private var liveResizeDelta: CGSize = .zero
    @State private var morphProgress: CGFloat = 1.0
    @State private var hasAppeared: Bool = false
    @State private var rippleDate: Date?
    @State private var rippleOrigin: CGPoint = CGPoint(x: 0.5, y: 0.5)
    @State private var smoothedShear: CGSize = .zero

    public init(
        windowID: String,
        title: String,
        subtitle: String? = nil,
        minSize: CGSize = CGSize(width: 300, height: 220),
        defaultSize: CGSize = CGSize(width: 560, height: 346),
        initialNormalizedOrigin: CGPoint? = nil,
        spawnAnchorRect: CGRect? = nil,
        entranceStyle: WindowEntranceStyle = .scaleFromAnchor,
        allowsBackgroundInteraction: Bool = true,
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
        self.spawnAnchorRect = spawnAnchorRect
        self.entranceStyle = entranceStyle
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
            let isActivelyMoving = (liveDragDelta != .zero) || (liveResizeDelta != .zero)
            let activeMorph = isActivelyMoving ? 1.0 : morphProgress

            ZStack(alignment: .topLeading) {
                if !allowsBackgroundInteraction {
                    Color(red: 0.035, green: 0.115, blue: 0.075).opacity(0.18)
                        .ignoresSafeArea()
                        .contentShape(Rectangle())
                        .onTapGesture {
                            onClose()
                        }
                        .accessibilityIdentifier("window.\(windowID).backdrop")
                }

                VStack(spacing: 0) {
                    // 顶部液态抓握标题栏（将拖拽热区与右侧关闭键严格拆分，防止遮挡/吞并关闭点击事件）
                    HStack(spacing: 8) {
                        HStack(spacing: 10) {
                            Rectangle()
                                .fill(YuewenTheme.Colors.sunflowerGold)
                                .frame(width: 18, height: 3)

                            Text(title)
                                .font(YuewenFonts.displaySerif(size: 14, bold: true))
                                .foregroundStyle(YuewenTheme.Colors.primaryText)
                                .lineLimit(1)

                            if let subtitle, !subtitle.isEmpty {
                                Text("· \(subtitle)")
                                    .font(YuewenFonts.humanistUI(size: 10.5, weight: .semibold))
                                    .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                    .lineLimit(1)
                            }

                            Spacer(minLength: 6)

                            if liveResizeDelta != .zero {
                                Text("\(Int(clampedWidth))×\(Int(clampedHeight))")
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(YuewenTheme.Colors.secondaryText.opacity(0.85))
                                    .transition(.opacity)
                            }
                        }
                        .contentShape(Rectangle())
                        .accessibilityIdentifier("window.\(windowID).dragBar")
                        .gesture(
                            DragGesture(minimumDistance: 2, coordinateSpace: .named("FloatingBounds_\(windowID)"))
                                .updating($liveDragDelta) { value, state, _ in
                                    state = value.translation
                                }
                                .onChanged { value in
                                    if smoothedShear == .zero {
                                        rippleOrigin = CGPoint(x: 0.5, y: 0.16)
                                        rippleDate = Date()
                                    }
                                    smoothedShear = value.translation
                                }
                                .onEnded { value in
                                    let origin = currentOffset ?? CGSize(width: defaultX, height: defaultY)
                                    let nextX = max(12, min(geo.size.width - clampedWidth - 12, origin.width + value.translation.width))
                                    let nextY = max(12, min(geo.size.height - clampedHeight - 12, origin.height + value.translation.height))
                                    currentOffset = CGSize(width: nextX, height: nextY)
                                    rippleOrigin = CGPoint(x: 0.5, y: 0.22)
                                    rippleDate = Date()
                                    withAnimation(YuewenMotion.gentleSettle) {
                                        smoothedShear = .zero
                                    }
                                }
                        )

                        Button(action: onClose) {
                            let closeShape = ArchitecturalChamferShape(topLeading: 0, topTrailing: YuewenMath.fib5, bottomTrailing: 0, bottomLeading: 3)
                            Image(systemName: "xmark")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(YuewenTheme.Colors.primaryText)
                                .frame(width: 28, height: 28)
                                .background(
                                    closeShape
                                        .fill(YuewenTheme.Colors.botanicalVeil.opacity(0.9))
                                        .overlay(
                                            closeShape
                                                .strokeBorder(YuewenTheme.Colors.strongBorder, lineWidth: 0.9)
                                        )
                                )
                                .frame(width: 40, height: 40)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("关闭")
                        .accessibilityIdentifier(closeIdentifier ?? "window.\(windowID).close")
                    }
                    .padding(.leading, 16)
                    .padding(.trailing, 8)
                    .padding(.vertical, 4)
                    .background(YuewenTheme.Colors.botanicalVeil.opacity(0.45))

                    SwissRule(weight: 0.8)

                    content()
                        .padding(.horizontal, 6)
                        .padding(.bottom, 10)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
                .frame(width: clampedWidth, height: clampedHeight)
                .background(
                    RigidToLiquidMorphSurface(
                        morphProgress: activeMorph,
                        cornerRadius: YuewenMath.fib13,
                        shear: isActivelyMoving ? liveDragDelta : smoothedShear,
                        accentTint: YuewenTheme.Colors.swissCobalt,
                        rainSeed: UInt64(abs(windowID.hashValue)),
                        rippleDate: rippleDate,
                        rippleOrigin: rippleOrigin,
                        clarity: .adaptive
                    )
                )
                .overlay(alignment: .bottomTrailing) {
                    ResizeCornerGrip()
                        .frame(width: 24, height: 24)
                        .padding(4)
                        .frame(width: 44, height: 44, alignment: .bottomTrailing)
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
                                    rippleOrigin = CGPoint(x: 0.88, y: 0.88)
                                    rippleDate = Date()
                                }
                        )
                }
                .scaleEffect(hasAppeared ? 1.0 : (entranceStyle == .reticleZoom ? 0.56 : 0.72))
                .rotation3DEffect(
                    .degrees(hasAppeared ? 0 : (entranceStyle == .bookUnfold ? -28 : 0)),
                    axis: (x: 0, y: 1, z: 0),
                    anchor: .leading,
                    perspective: 0.55
                )
                .opacity(hasAppeared ? 1.0 : 0.0)
                .offset(
                    x: hasAppeared
                        ? effectiveX
                        : (spawnAnchorRect.map { $0.midX - geo.frame(in: .global).minX - clampedWidth * 0.5 } ?? effectiveX),
                    y: hasAppeared
                        ? effectiveY
                        : (spawnAnchorRect.map { $0.midY - geo.frame(in: .global).minY - clampedHeight * 0.25 } ?? (effectiveY - 22))
                )
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("window.\(windowID)")
            }
            .coordinateSpace(name: "FloatingBounds_\(windowID)")
            .onAppear {
                morphProgress = 1.0
                rippleOrigin = CGPoint(x: 0.5, y: 0.5)
                rippleDate = Date()
                withAnimation(YuewenMotion.windowPresent) {
                    hasAppeared = true
                }
            }
        }
    }
}

private struct ResizeCornerGrip: View {
    var body: some View {
        Canvas { ctx, size in
            var p1 = Path()
            p1.move(to: CGPoint(x: size.width - 14, y: size.height - 5))
            p1.addLine(to: CGPoint(x: size.width - 5, y: size.height - 14))
            var p2 = Path()
            p2.move(to: CGPoint(x: size.width - 9, y: size.height - 5))
            p2.addLine(to: CGPoint(x: size.width - 5, y: size.height - 9))
            ctx.stroke(p1, with: .color(YuewenTheme.Colors.primaryText.opacity(0.6)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
            ctx.stroke(p2, with: .color(YuewenTheme.Colors.swissCobalt), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
        }
    }
}

/// 原生可读自由选字视图（允许任意拖拽选区，右键/浮条触发「翻译 · 朗读 · 编辑 · 查询 · 共享 · 复制」）。
public struct SelectableEditorialTextView: UIViewRepresentable {
    public let text: String
    public let font: UIFont
    public let textColor: UIColor
    public let lineSpacing: CGFloat
    public let onTranslateSelection: @MainActor (String, String) -> Void
    public let onSpeakSelection: (@MainActor (String) -> Void)?
    public let onEditSelection: (@MainActor (String, String) -> Void)?
    public let onQuerySelection: (@MainActor (String) -> Void)?
    public let onSelectionChanged: (@MainActor (String, String) -> Void)?

    public init(
        text: String,
        font: UIFont,
        textColor: UIColor = UIColor.label,
        lineSpacing: CGFloat = 6.0,
        onTranslateSelection: @escaping @MainActor (String, String) -> Void,
        onSpeakSelection: (@MainActor (String) -> Void)? = nil,
        onEditSelection: (@MainActor (String, String) -> Void)? = nil,
        onQuerySelection: (@MainActor (String) -> Void)? = nil,
        onSelectionChanged: (@MainActor (String, String) -> Void)? = nil
    ) {
        self.text = text
        self.font = font
        self.textColor = textColor
        self.lineSpacing = lineSpacing
        self.onTranslateSelection = onTranslateSelection
        self.onSpeakSelection = onSpeakSelection
        self.onEditSelection = onEditSelection
        self.onQuerySelection = onQuerySelection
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
        tv.tintColor = UIColor(red: 0.098, green: 0.404, blue: 0.824, alpha: 1.0)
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
                self?.parent.onTranslateSelection(snippet, contextParagraph)
            })

            if let onSpeak = parent.onSpeakSelection {
                customActions.append(UIAction(
                    title: "朗读",
                    image: UIImage(systemName: "speaker.wave.2")
                ) { _ in
                    onSpeak(snippet)
                })
            }

            if let onEdit = parent.onEditSelection {
                customActions.append(UIAction(
                    title: "编辑注释",
                    image: UIImage(systemName: "square.and.pencil")
                ) { _ in
                    onEdit(snippet, contextParagraph)
                })
            }

            if let onQuery = parent.onQuerySelection {
                customActions.append(UIAction(
                    title: "查询",
                    image: UIImage(systemName: "magnifyingglass")
                ) { _ in
                    onQuery(snippet)
                })
            }

            return UIMenu(children: customActions + suggestedActions)
        }
    }
}

/// 空白空态面板：以清爽磨砂玻璃字阶展示当前模块无内容引导。
public struct YuewenEmptyState: View {
    public let icon: String
    public let title: String
    public let subtitle: String

    public init(icon: String, title: String, subtitle: String) {
        self.icon = icon
        self.title = title
        self.subtitle = subtitle
    }

    public var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(YuewenTheme.Colors.swissCobalt.opacity(0.75))
            Text(title)
                .font(.system(size: 14.5, weight: .bold))
                .foregroundStyle(YuewenTheme.Colors.primaryText)
            Text(subtitle)
                .font(.system(size: 12))
                .foregroundStyle(YuewenTheme.Colors.secondaryText)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
        }
        .padding(.vertical, 24)
    }
}
