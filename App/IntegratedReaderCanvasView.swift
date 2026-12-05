import PDFKit
import SwiftUI
import UIKit

/// 绘制 Reading 层的文本选区与内容锚点高亮（与 Writing 自由手写笔迹严格隔离）。
final class TextHighlightLayerView: UIView {
    var pageMediaBounds: CGRect = .zero {
        didSet {
            if oldValue != pageMediaBounds { setNeedsDisplay() }
        }
    }
    var activeSelectionBounds: [PDFPageRect] = [] {
        didSet {
            if oldValue != activeSelectionBounds { setNeedsDisplay() }
        }
    }
    var savedHighlightBounds: [PDFPageRect] = [] {
        didSet {
            if oldValue != savedHighlightBounds { setNeedsDisplay() }
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        isUserInteractionEnabled = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext(),
              pageMediaBounds.width > 0,
              pageMediaBounds.height > 0 else {
            return
        }

        let transform = PageCoordinateTransform(pageMediaBounds: pageMediaBounds, overlayBounds: bounds)

        ctx.setFillColor(UIColor.systemYellow.withAlphaComponent(0.32).cgColor)
        for box in savedHighlightBounds {
            let viewRect = transform.toOverlayRect(box)
            let path = UIBezierPath(roundedRect: viewRect, cornerRadius: 2)
            ctx.addPath(path.cgPath)
            ctx.fillPath()
        }

        ctx.setFillColor(UIColor.systemBlue.withAlphaComponent(0.24).cgColor)
        ctx.setStrokeColor(UIColor.systemBlue.withAlphaComponent(0.85).cgColor)
        ctx.setLineWidth(1.0)
        for box in activeSelectionBounds {
            let viewRect = transform.toOverlayRect(box)
            let path = UIBezierPath(roundedRect: viewRect, cornerRadius: 2)
            ctx.addPath(path.cgPath)
            ctx.drawPath(using: .fillStroke)
        }
    }
}

/// 每页协同容器：底部绘制文本锚点高亮，上方挂载 Metal PencilCanvasView。
final class PageCompositeOverlayView: UIView {
    let highlightView: TextHighlightLayerView
    let pencilCanvasView: PencilCanvasView

    init(pageIndex: Int, pageMediaBounds: CGRect, editor: StrokeEditor, diagnostics: DiagnosticsTracker) {
        self.highlightView = TextHighlightLayerView(frame: .zero)
        self.highlightView.pageMediaBounds = pageMediaBounds

        self.pencilCanvasView = PencilCanvasView(pageIndex: pageIndex, pageMediaBounds: pageMediaBounds, editor: editor)
        self.pencilCanvasView.diagnostics = diagnostics

        super.init(frame: .zero)
        isOpaque = false
        backgroundColor = .clear

        highlightView.translatesAutoresizingMaskIntoConstraints = false
        pencilCanvasView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(highlightView)
        addSubview(pencilCanvasView)

        NSLayoutConstraint.activate([
            highlightView.leadingAnchor.constraint(equalTo: leadingAnchor),
            highlightView.trailingAnchor.constraint(equalTo: trailingAnchor),
            highlightView.topAnchor.constraint(equalTo: topAnchor),
            highlightView.bottomAnchor.constraint(equalTo: bottomAnchor),

            pencilCanvasView.leadingAnchor.constraint(equalTo: leadingAnchor),
            pencilCanvasView.trailingAnchor.constraint(equalTo: trailingAnchor),
            pencilCanvasView.topAnchor.constraint(equalTo: topAnchor),
            pencilCanvasView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard self.point(inside: point, with: event) else { return nil }
        return pencilCanvasView.hitTest(convert(point, to: pencilCanvasView), with: event)
    }
}

/// 利用 PDFKit 原生 PDFPageOverlayViewProvider 实现页面跟随滚动/缩放零视差叠加（ADR-004）。
/// 采用精细差量更新策略：切换工具/开关弹窗时不销毁也不全页重绘 Metal 图层。
@MainActor
final class CompositeOverlayProvider: NSObject, @MainActor PDFPageOverlayViewProvider {
    private var pageViews: [Int: PageCompositeOverlayView] = [:]
    private var visiblePageIndices: Set<Int> = []

    let editor: StrokeEditor
    let diagnostics: DiagnosticsTracker
    var toolMode: WritingToolMode = .neutralPen
    var inputPolicy: TouchInputPolicy = .pencilOnly
    var brushHexColor: String = "#1E293B"
    var baseWidth: CGFloat = 2.4
    var activeSelection: PrototypeTextSelection?
    var savedHighlights: [TextHighlightAnnotation] = []
    var onCanvasMutated: (() -> Void)?

    init(editor: StrokeEditor, diagnostics: DiagnosticsTracker) {
        self.editor = editor
        self.diagnostics = diagnostics
    }

    func pdfView(_ view: PDFView, overlayViewFor page: PDFPage) -> UIView? {
        guard let doc = view.document else { return nil }
        let pageIndex = doc.index(for: page)
        let pageBounds = page.bounds(for: .mediaBox)

        let overlay: PageCompositeOverlayView
        if let existing = pageViews[pageIndex] {
            overlay = existing
        } else {
            overlay = PageCompositeOverlayView(
                pageIndex: pageIndex,
                pageMediaBounds: pageBounds,
                editor: editor,
                diagnostics: diagnostics
            )
            pageViews[pageIndex] = overlay
        }

        configureStaticSettings(overlay: overlay, pageIndex: pageIndex, pageBounds: pageBounds)
        configureHighlights(overlay: overlay, pageIndex: pageIndex, pageBounds: pageBounds)
        overlay.pencilCanvasView.syncFromEditor(forceInvalidate: false)
        return overlay
    }

    func pdfView(_ pdfView: PDFView, willDisplayOverlayView overlayView: UIView, for page: PDFPage) {
        guard let overlay = overlayView as? PageCompositeOverlayView,
              let doc = pdfView.document else {
            return
        }
        let pageIndex = doc.index(for: page)
        visiblePageIndices.insert(pageIndex)
        let pageBounds = page.bounds(for: .mediaBox)
        configureStaticSettings(overlay: overlay, pageIndex: pageIndex, pageBounds: pageBounds)
        configureHighlights(overlay: overlay, pageIndex: pageIndex, pageBounds: pageBounds)
        overlay.pencilCanvasView.syncFromEditor(forceInvalidate: false)
    }

    func pdfView(_ pdfView: PDFView, willEndDisplayingOverlayView overlayView: UIView, for page: PDFPage) {
        guard let overlay = overlayView as? PageCompositeOverlayView,
              let doc = pdfView.document else {
            return
        }
        let pageIndex = doc.index(for: page)
        visiblePageIndices.remove(pageIndex)
        overlay.pencilCanvasView.releaseOffscreenCache()
    }

    func applyInteractionSettings() {
        for overlay in pageViews.values {
            overlay.pencilCanvasView.toolMode = toolMode
            overlay.pencilCanvasView.inputPolicy = inputPolicy
            overlay.pencilCanvasView.brushHexColor = brushHexColor
            overlay.pencilCanvasView.baseStrokeWidth = baseWidth
            overlay.pencilCanvasView.onCanvasMutated = onCanvasMutated
        }
    }

    func applyHighlights() {
        for (pageIndex, overlay) in pageViews {
            configureHighlights(overlay: overlay, pageIndex: pageIndex, pageBounds: overlay.highlightView.pageMediaBounds)
        }
    }

    func syncVisibleStrokes(forceInvalidate: Bool) {
        let targets: [Int] = visiblePageIndices.isEmpty ? Array(pageViews.keys) : Array(visiblePageIndices)
        for pageIndex in targets {
            pageViews[pageIndex]?.pencilCanvasView.syncFromEditor(forceInvalidate: forceInvalidate)
        }
    }

    func resetCache() {
        for overlay in pageViews.values {
            overlay.pencilCanvasView.releaseOffscreenCache()
        }
        pageViews.removeAll()
        visiblePageIndices.removeAll()
    }

    func cachedOverlayCount() -> Int {
        pageViews.count
    }

    func overlayViewIfCreated(forPageIndex pageIndex: Int) -> PageCompositeOverlayView? {
        pageViews[pageIndex]
    }

    private func configureStaticSettings(overlay: PageCompositeOverlayView, pageIndex: Int, pageBounds: CGRect) {
        overlay.highlightView.pageMediaBounds = pageBounds
        overlay.pencilCanvasView.pageMediaBounds = pageBounds
        overlay.pencilCanvasView.toolMode = toolMode
        overlay.pencilCanvasView.inputPolicy = inputPolicy
        overlay.pencilCanvasView.brushHexColor = brushHexColor
        overlay.pencilCanvasView.baseStrokeWidth = baseWidth
        overlay.pencilCanvasView.onCanvasMutated = onCanvasMutated
    }

    private func configureHighlights(overlay: PageCompositeOverlayView, pageIndex: Int, pageBounds: CGRect) {
        overlay.highlightView.pageMediaBounds = pageBounds
        overlay.highlightView.savedHighlightBounds = savedHighlights
            .filter { $0.pageIndex == pageIndex }
            .flatMap(\.pageBounds)

        if let sel = activeSelection, sel.pageIndex == pageIndex {
            overlay.highlightView.activeSelectionBounds = sel.pageBounds
        } else {
            overlay.highlightView.activeSelectionBounds = []
        }
    }
}

/// 统一承载 B1 (PDF/OCR 选词) + B2 (悬浮语境翻译) + B3 (Metal 自研书写) 的 iPad 阅读器视图。
public struct IntegratedPDFWorkspaceView: UIViewRepresentable {
    public let documentURL: URL?
    public let documentFingerprint: String
    public let editor: StrokeEditor
    public let diagnostics: DiagnosticsTracker
    public let toolMode: WritingToolMode
    public let inputPolicy: TouchInputPolicy
    public let brushHexColor: String
    public let baseWidth: CGFloat
    public let granularity: SelectionGranularity
    public let activeSelection: PrototypeTextSelection?
    public let savedHighlights: [TextHighlightAnnotation]
    public let revisionToken: Int
    public let onSelectTextAtPoint: @MainActor (Int, PDFPagePoint) -> Void
    public let onSelectTextRange: @MainActor (Int, PDFPagePoint, PDFPagePoint) -> Void
    public let onCanvasMutated: @MainActor () -> Void

    public init(
        documentURL: URL?,
        documentFingerprint: String,
        editor: StrokeEditor,
        diagnostics: DiagnosticsTracker,
        toolMode: WritingToolMode,
        inputPolicy: TouchInputPolicy,
        brushHexColor: String,
        baseWidth: CGFloat,
        granularity: SelectionGranularity,
        activeSelection: PrototypeTextSelection?,
        savedHighlights: [TextHighlightAnnotation],
        revisionToken: Int,
        onSelectTextAtPoint: @escaping @MainActor (Int, PDFPagePoint) -> Void,
        onSelectTextRange: @escaping @MainActor (Int, PDFPagePoint, PDFPagePoint) -> Void,
        onCanvasMutated: @escaping @MainActor () -> Void
    ) {
        self.documentURL = documentURL
        self.documentFingerprint = documentFingerprint
        self.editor = editor
        self.diagnostics = diagnostics
        self.toolMode = toolMode
        self.inputPolicy = inputPolicy
        self.brushHexColor = brushHexColor
        self.baseWidth = baseWidth
        self.granularity = granularity
        self.activeSelection = activeSelection
        self.savedHighlights = savedHighlights
        self.revisionToken = revisionToken
        self.onSelectTextAtPoint = onSelectTextAtPoint
        self.onSelectTextRange = onSelectTextRange
        self.onCanvasMutated = onCanvasMutated
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    public func makeUIView(context: Context) -> PDFView {
        let pdfView = PDFView()
        pdfView.autoScales = true
        pdfView.displayMode = .singlePageContinuous
        pdfView.displayDirection = .vertical
        pdfView.displaysPageBreaks = true
        pdfView.backgroundColor = .secondarySystemBackground
        // 恒定开启 isInMarkupMode + pageOverlayViewProvider，选词由 B1 自定义点按/长按手势驱动；
        // 避免在运行时来回翻转 isInMarkupMode 导致 PDFView 重建整页视图并卡死主线程。
        pdfView.isInMarkupMode = true
        pdfView.pageOverlayViewProvider = context.coordinator.overlayProvider

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        tap.cancelsTouchesInView = false
        tap.delegate = context.coordinator
        pdfView.addGestureRecognizer(tap)

        let longPressDrag = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleLongPressDrag(_:)))
        longPressDrag.minimumPressDuration = 0.32
        longPressDrag.cancelsTouchesInView = false
        longPressDrag.delegate = context.coordinator
        pdfView.addGestureRecognizer(longPressDrag)

        context.coordinator.pdfView = pdfView
        context.coordinator.tapRecognizer = tap
        context.coordinator.longPressRecognizer = longPressDrag
        context.coordinator.applyUpdate(self, pdfView: pdfView, isInitialSetup: true)
        return pdfView
    }

    public func updateUIView(_ uiView: PDFView, context: Context) {
        context.coordinator.applyUpdate(self, pdfView: uiView, isInitialSetup: false)
    }

    @MainActor
    public final class Coordinator: NSObject, @MainActor UIGestureRecognizerDelegate {
        var parent: IntegratedPDFWorkspaceView
        weak var pdfView: PDFView?
        weak var tapRecognizer: UITapGestureRecognizer?
        weak var longPressRecognizer: UILongPressGestureRecognizer?
        let overlayProvider: CompositeOverlayProvider
        public private(set) var updateInvocationCount: Int = 0

        private var loadedURL: URL?
        private var dragStart: (pageIndex: Int, point: PDFPagePoint)?
        private var lastInputPolicy: TouchInputPolicy?
        private var lastToolMode: WritingToolMode?
        private var lastBrushHexColor: String?
        private var lastBaseWidth: CGFloat?
        private var lastActiveSelection: PrototypeTextSelection?
        private var lastSavedHighlights: [TextHighlightAnnotation] = []
        private var lastRevisionToken: Int = -1
        private var hasAppliedScrollRoutingOnce = false

        init(parent: IntegratedPDFWorkspaceView) {
            self.parent = parent
            self.overlayProvider = CompositeOverlayProvider(editor: parent.editor, diagnostics: parent.diagnostics)
            self.overlayProvider.onCanvasMutated = parent.onCanvasMutated
        }

        func applyUpdate(_ newParent: IntegratedPDFWorkspaceView, pdfView: PDFView, isInitialSetup: Bool) {
            self.parent = newParent

            let urlChanged = isInitialSetup || (newParent.documentURL != loadedURL)
            if urlChanged {
                loadDocumentIfNeeded(url: newParent.documentURL, into: pdfView)
            }

            let policyChanged = isInitialSetup || (lastInputPolicy != newParent.inputPolicy)
            let toolChanged = isInitialSetup || (lastToolMode != newParent.toolMode)
            let brushChanged = isInitialSetup || (lastBrushHexColor != newParent.brushHexColor) || (lastBaseWidth != newParent.baseWidth)
            let highlightsChanged = isInitialSetup || (lastActiveSelection != newParent.activeSelection) || (lastSavedHighlights != newParent.savedHighlights)
            let revisionChanged = isInitialSetup || (lastRevisionToken != newParent.revisionToken)

            guard urlChanged || policyChanged || toolChanged || brushChanged || highlightsChanged || revisionChanged || !hasAppliedScrollRoutingOnce else {
                return
            }

            updateInvocationCount += 1

            overlayProvider.toolMode = newParent.toolMode
            overlayProvider.inputPolicy = newParent.inputPolicy
            overlayProvider.brushHexColor = newParent.brushHexColor
            overlayProvider.baseWidth = newParent.baseWidth
            overlayProvider.activeSelection = newParent.activeSelection
            overlayProvider.savedHighlights = newParent.savedHighlights
            overlayProvider.onCanvasMutated = newParent.onCanvasMutated

            if policyChanged || !hasAppliedScrollRoutingOnce {
                configureScrollRouting(for: newParent.inputPolicy, in: pdfView)
                lastInputPolicy = newParent.inputPolicy
            }

            if policyChanged || toolChanged || brushChanged {
                overlayProvider.applyInteractionSettings()
                lastToolMode = newParent.toolMode
                lastBrushHexColor = newParent.brushHexColor
                lastBaseWidth = newParent.baseWidth
            }

            if highlightsChanged {
                overlayProvider.applyHighlights()
                lastActiveSelection = newParent.activeSelection
                lastSavedHighlights = newParent.savedHighlights
            }

            if revisionChanged {
                overlayProvider.syncVisibleStrokes(forceInvalidate: !isInitialSetup)
                lastRevisionToken = newParent.revisionToken
            }
        }

        func loadDocumentIfNeeded(url: URL?, into pdfView: PDFView) {
            guard url != loadedURL || (url != nil && pdfView.document == nil) else { return }
            loadedURL = url
            overlayProvider.resetCache()
            if let url, let doc = PDFDocument(url: url) {
                pdfView.document = doc
            } else {
                pdfView.document = nil
            }
        }

        func configureScrollRouting(for policy: TouchInputPolicy, in pdfView: PDFView) {
            let directOnly = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
            let directAndPencil = [
                NSNumber(value: UITouch.TouchType.direct.rawValue),
                NSNumber(value: UITouch.TouchType.pencil.rawValue)
            ]

            let allowSelectionGestures = (policy != .pencilOrFinger)
            tapRecognizer?.isEnabled = allowSelectionGestures
            longPressRecognizer?.isEnabled = allowSelectionGestures
            tapRecognizer?.allowedTouchTypes = (policy == .passThroughToReader) ? directAndPencil : directOnly
            longPressRecognizer?.allowedTouchTypes = (policy == .passThroughToReader) ? directAndPencil : directOnly

            guard let scrollView = pdfView.subviews.compactMap({ $0 as? UIScrollView }).first else {
                hasAppliedScrollRoutingOnce = false
                return
            }
            hasAppliedScrollRoutingOnce = true

            let desiredMinTouches = (policy == .pencilOrFinger) ? 2 : 1
            let desiredAllowed = (policy == .passThroughToReader) ? directAndPencil : directOnly
            if scrollView.panGestureRecognizer.minimumNumberOfTouches != desiredMinTouches {
                scrollView.panGestureRecognizer.minimumNumberOfTouches = desiredMinTouches
            }
            if scrollView.panGestureRecognizer.allowedTouchTypes != desiredAllowed {
                scrollView.panGestureRecognizer.allowedTouchTypes = desiredAllowed
            }
        }

        public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            if gestureRecognizer === tapRecognizer || gestureRecognizer === longPressRecognizer {
                return parent.inputPolicy != .pencilOrFinger
            }
            return true
        }

        public func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            if gestureRecognizer === tapRecognizer, otherGestureRecognizer is UITapGestureRecognizer {
                return true
            }
            return false
        }

        @objc func handleTap(_ recognizer: UITapGestureRecognizer) {
            guard parent.inputPolicy != .pencilOrFinger,
                  let pdfView,
                  let doc = pdfView.document else {
                return
            }
            let viewPoint = recognizer.location(in: pdfView)
            guard let page = pdfView.page(for: viewPoint, nearest: false) else { return }
            let pageIndex = doc.index(for: page)
            let pagePt = pdfView.convert(viewPoint, to: page)
            parent.onSelectTextAtPoint(pageIndex, PDFPagePoint(pagePt))
        }

        @objc func handleLongPressDrag(_ recognizer: UILongPressGestureRecognizer) {
            guard parent.inputPolicy != .pencilOrFinger,
                  let pdfView,
                  let doc = pdfView.document else {
                return
            }
            let viewPoint = recognizer.location(in: pdfView)
            guard let page = pdfView.page(for: viewPoint, nearest: false) else { return }
            let pageIndex = doc.index(for: page)
            let pagePt = PDFPagePoint(pdfView.convert(viewPoint, to: page))

            switch recognizer.state {
            case .began:
                dragStart = (pageIndex, pagePt)
            case .ended:
                if let start = dragStart, start.pageIndex == pageIndex {
                    parent.onSelectTextRange(pageIndex, start.point, pagePt)
                }
                dragStart = nil
            case .cancelled, .failed:
                dragStart = nil
            default:
                break
            }
        }
    }
}