import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// V5.0 液态可移动/可缩放浮窗容器：
/// - 静止时呈现克制的半液化玻璃，拖拽移动或缩放时 `RigidToLiquidMorphSurface` 动画进入完整摊平液态水滴形变状态（带拖尾粘性剪切 `shear`）；
/// - 全局所有浮窗（翻译详情、自由编辑、全文检索、个人词典、设置与背景定制度）皆可自由拖动位置并从右下角调整尺寸。
public struct ResizableFloatingWindow<Content: View>: View {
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

    @State private var currentOffset: CGSize?
    @State private var currentSize: CGSize
    @GestureState private var liveDragDelta: CGSize = .zero
    @GestureState private var liveResizeDelta: CGSize = .zero
    @State private var morphProgress: CGFloat = 0.0

    public init(
        windowID: String,
        title: String,
        subtitle: String? = nil,
        minSize: CGSize = CGSize(width: 300, height: 220),
        defaultSize: CGSize = CGSize(width: 540, height: 420),
        initialNormalizedOrigin: CGPoint? = nil,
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
                    Color(red: 0.08, green: 0.14, blue: 0.22).opacity(0.16)
                        .ignoresSafeArea()
                        .contentShape(Rectangle())
                        .onTapGesture {
                            onClose()
                        }
                        .accessibilityIdentifier("window.\(windowID).backdrop")
                }

                VStack(spacing: 0) {
                    // 顶部液态抓握标题栏（拖曳即呈现液体流动伸展与张力高光）
                    HStack(spacing: 10) {
                        Capsule()
                            .fill(YuewenTheme.Colors.swissCobalt)
                            .frame(width: 24, height: 4)

                        Text(title)
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                            .lineLimit(1)

                        if let subtitle, !subtitle.isEmpty {
                            Text("· \(subtitle)")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                .lineLimit(1)
                        }

                        Spacer(minLength: 8)

                        Text("\(Int(clampedWidth))×\(Int(clampedHeight))")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(YuewenTheme.Colors.secondaryText.opacity(0.75))

                        Button(action: onClose) {
                            Image(systemName: "xmark")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(YuewenTheme.Colors.primaryText)
                                .frame(width: 26, height: 26)
                                .background(
                                    Circle()
                                        .fill(Color.white.opacity(0.65))
                                        .overlay(Circle().strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.8))
                                )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("关闭")
                        .accessibilityIdentifier(closeIdentifier ?? "window.\(windowID).close")
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Color.white.opacity(0.28))
                    .contentShape(Rectangle())
                    .accessibilityIdentifier("window.\(windowID).dragBar")
                    .gesture(
                        DragGesture(minimumDistance: 2, coordinateSpace: .named("FloatingBounds_\(windowID)"))
                            .updating($liveDragDelta) { value, state, _ in
                                state = value.translation
                            }
                            .onEnded { value in
                                let origin = currentOffset ?? CGSize(width: defaultX, height: defaultY)
                                let nextX = max(12, min(geo.size.width - clampedWidth - 12, origin.width + value.translation.width))
                                let nextY = max(12, min(geo.size.height - clampedHeight - 12, origin.height + value.translation.height))
                                currentOffset = CGSize(width: nextX, height: nextY)
                            }
                    )

                    SwissRule(weight: 0.8)

                    content()
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
                .frame(width: clampedWidth, height: clampedHeight)
                .background(
                    RigidToLiquidMorphSurface(
                        morphProgress: activeMorph,
                        cornerRadius: 14,
                        shear: liveDragDelta,
                        accentTint: YuewenTheme.Colors.swissCobalt,
                        rainSeed: UInt64(abs(windowID.hashValue))
                    )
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
            .onAppear {
                // 真实硬质到液态摊平水滴的开窗演变动画（0 -> 0.92）
                morphProgress = 0.0
                withAnimation(.spring(response: 0.56, dampingFraction: 0.74)) {
                    morphProgress = 0.92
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

/// 原生文档、备份包与安全作用域目录选择器。
public struct SystemDocumentPicker: UIViewControllerRepresentable {
    public enum Mode {
        case documentImport
        case folderAuthorization
        case backupArchiveImport
    }

    public let mode: Mode
    public let onPick: (URL) -> Void
    public let onCancel: () -> Void

    public init(mode: Mode, onPick: @escaping (URL) -> Void, onCancel: @escaping () -> Void) {
        self.mode = mode
        self.onPick = onPick
        self.onCancel = onCancel
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick, onCancel: onCancel)
    }

    public func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker: UIDocumentPickerViewController
        switch mode {
        case .documentImport:
            let types: [UTType] = [.pdf, .epub]
            picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
        case .folderAuthorization:
            picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder], asCopy: false)
        case .backupArchiveImport:
            picker = UIDocumentPickerViewController(forOpeningContentTypes: [.zip, .archive], asCopy: true)
        }
        picker.allowsMultipleSelection = false
        picker.delegate = context.coordinator
        return picker
    }

    public func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    public final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: (URL) -> Void
        let onCancel: () -> Void

        init(onPick: @escaping (URL) -> Void, onCancel: @escaping () -> Void) {
            self.onPick = onPick
            self.onCancel = onCancel
        }

        public func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            if let url = urls.first {
                onPick(url)
            } else {
                onCancel()
            }
        }

        public func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onCancel()
        }
    }
}

/// 系统原生共享面板（支持文本摘要、批注 PDF 及独立 JSON 文件分享）。
public struct ShareActivitySheet: UIViewControllerRepresentable {
    public let activityItems: [Any]

    public init(urls: [URL]) {
        self.activityItems = urls
    }

    public init(items: [Any]) {
        self.activityItems = items
    }

    public func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
    }

    public func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
