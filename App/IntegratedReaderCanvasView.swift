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
    var brushHexColor: String = "#1D3557"
    var baseWidth: CGFloat = 2.4
    var geometryAssistEnabled: Bool = false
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
            overlay.pencilCanvasView.geometryAssistEnabled = geometryAssistEnabled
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
        overlay.pencilCanvasView.geometryAssistEnabled = geometryAssistEnabled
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

/// 统一承载 B1 (PDF/OCR 选词) + B2 (悬浮语境翻译) + B3 (Metal 自研书写) 的底层核心组件（支持测试直连 Coordinator）。
public struct IntegratedPDFWorkspaceView: UIViewRepresentable {
    public let documentURL: URL?
    public let documentFingerprint: String
    public let editor: StrokeEditor
    public let diagnostics: DiagnosticsTracker
    public let toolMode: WritingToolMode
    public let inputPolicy: TouchInputPolicy
    public let brushHexColor: String
    public let baseWidth: CGFloat
    public let geometryAssistEnabled: Bool
    public let granularity: SelectionGranularity
    public let activeSelection: PrototypeTextSelection?
    public let savedHighlights: [TextHighlightAnnotation]
    public let revisionToken: Int
    public let restorePageIndex: Int?
    public let restoreZoomScale: Double?
    public let jumpToPageToken: Int
    public let requestedPageIndex: Int
    public let onSelectTextAtPoint: @MainActor (Int, PDFPagePoint) -> Void
    public let onSelectTextRange: @MainActor (Int, PDFPagePoint, PDFPagePoint) -> Void
    public let onCanvasMutated: @MainActor () -> Void
    public let onReadingStateChanged: @MainActor (Int, CGFloat) -> Void

    public init(
        documentURL: URL?,
        documentFingerprint: String,
        editor: StrokeEditor,
        diagnostics: DiagnosticsTracker,
        toolMode: WritingToolMode,
        inputPolicy: TouchInputPolicy,
        brushHexColor: String,
        baseWidth: CGFloat,
        geometryAssistEnabled: Bool = false,
        granularity: SelectionGranularity,
        activeSelection: PrototypeTextSelection?,
        savedHighlights: [TextHighlightAnnotation],
        revisionToken: Int,
        restorePageIndex: Int? = nil,
        restoreZoomScale: Double? = nil,
        jumpToPageToken: Int = 0,
        requestedPageIndex: Int = 0,
        onSelectTextAtPoint: @escaping @MainActor (Int, PDFPagePoint) -> Void,
        onSelectTextRange: @escaping @MainActor (Int, PDFPagePoint, PDFPagePoint) -> Void,
        onCanvasMutated: @escaping @MainActor () -> Void,
        onReadingStateChanged: @escaping @MainActor (Int, CGFloat) -> Void = { _, _ in }
    ) {
        self.documentURL = documentURL
        self.documentFingerprint = documentFingerprint
        self.editor = editor
        self.diagnostics = diagnostics
        self.toolMode = toolMode
        self.inputPolicy = inputPolicy
        self.brushHexColor = brushHexColor
        self.baseWidth = baseWidth
        self.geometryAssistEnabled = geometryAssistEnabled
        self.granularity = granularity
        self.activeSelection = activeSelection
        self.savedHighlights = savedHighlights
        self.revisionToken = revisionToken
        self.restorePageIndex = restorePageIndex
        self.restoreZoomScale = restoreZoomScale
        self.jumpToPageToken = jumpToPageToken
        self.requestedPageIndex = requestedPageIndex
        self.onSelectTextAtPoint = onSelectTextAtPoint
        self.onSelectTextRange = onSelectTextRange
        self.onCanvasMutated = onCanvasMutated
        self.onReadingStateChanged = onReadingStateChanged
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    public func makeUIView(context: Context) -> PDFView {
        let pdfView = Coordinator.buildConfiguredPDFView(coordinator: context.coordinator)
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
        private var lastGeometryAssist: Bool?
        private var lastActiveSelection: PrototypeTextSelection?
        private var lastSavedHighlights: [TextHighlightAnnotation] = []
        private var lastRevisionToken: Int = -1
        private var lastJumpToken: Int = -1
        private var hasAppliedScrollRoutingOnce = false
        private var scaleDebounceTask: Task<Void, Never>?
        private var isProgrammaticNavigation = false

        init(parent: IntegratedPDFWorkspaceView) {
            self.parent = parent
            self.overlayProvider = CompositeOverlayProvider(editor: parent.editor, diagnostics: parent.diagnostics)
            self.overlayProvider.onCanvasMutated = parent.onCanvasMutated
        }

        static func buildConfiguredPDFView(coordinator: Coordinator) -> PDFView {
            let pdfView = PDFView()
            pdfView.autoScales = true
            pdfView.displayMode = .singlePageContinuous
            pdfView.displayDirection = .vertical
            pdfView.displaysPageBreaks = true
            pdfView.backgroundColor = UIColor { traits in
                traits.userInterfaceStyle == .dark
                    ? UIColor(red: 0.06, green: 0.07, blue: 0.08, alpha: 1.0)
                    : UIColor(red: 0.949, green: 0.937, blue: 0.914, alpha: 1.0)
            }
            // 恒定开启 isInMarkupMode + pageOverlayViewProvider，选词由 B1 自定义点按/长按手势驱动；
            // 避免运行时来回翻转 isInMarkupMode 触发整页视图重构。
            pdfView.isInMarkupMode = true
            pdfView.pageOverlayViewProvider = coordinator.overlayProvider

            let tap = UITapGestureRecognizer(target: coordinator, action: #selector(Coordinator.handleTap(_:)))
            tap.cancelsTouchesInView = false
            tap.delegate = coordinator
            pdfView.addGestureRecognizer(tap)

            let longPressDrag = UILongPressGestureRecognizer(target: coordinator, action: #selector(Coordinator.handleLongPressDrag(_:)))
            longPressDrag.minimumPressDuration = 0.32
            longPressDrag.cancelsTouchesInView = false
            longPressDrag.delegate = coordinator
            pdfView.addGestureRecognizer(longPressDrag)

            coordinator.pdfView = pdfView
            coordinator.tapRecognizer = tap
            coordinator.longPressRecognizer = longPressDrag
            coordinator.observePDFNotifications(for: pdfView)
            return pdfView
        }

        private func observePDFNotifications(for pdfView: PDFView) {
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(handlePDFPageChanged(_:)),
                name: .PDFViewPageChanged,
                object: pdfView
            )
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(handlePDFScaleChanged(_:)),
                name: .PDFViewScaleChanged,
                object: pdfView
            )
        }

        @objc private func handlePDFPageChanged(_ notification: Notification) {
            guard !isProgrammaticNavigation,
                  let pdfView,
                  let doc = pdfView.document,
                  let currentPage = pdfView.currentPage else {
                return
            }
            let idx = doc.index(for: currentPage)
            parent.onReadingStateChanged(idx, pdfView.scaleFactor)
        }

        @objc private func handlePDFScaleChanged(_ notification: Notification) {
            guard !isProgrammaticNavigation, let pdfView else { return }
            scaleDebounceTask?.cancel()
            scaleDebounceTask = Task { @MainActor [weak self, weak pdfView] in
                try? await Task.sleep(nanoseconds: 180_000_000)
                guard !Task.isCancelled, let self, let pdfView else { return }
                // 缩放稳定后按新分辨率重建可见矢量笔迹纹理，保证任意放大倍率边缘清晰
                self.overlayProvider.syncVisibleStrokes(forceInvalidate: true)
                if let doc = pdfView.document, let currentPage = pdfView.currentPage {
                    let idx = doc.index(for: currentPage)
                    self.parent.onReadingStateChanged(idx, pdfView.scaleFactor)
                }
            }
        }

        func applyUpdate(_ newParent: IntegratedPDFWorkspaceView, pdfView: PDFView, isInitialSetup: Bool) {
            self.parent = newParent

            let urlChanged = isInitialSetup || (newParent.documentURL != loadedURL)
            if urlChanged {
                loadDocumentIfNeeded(url: newParent.documentURL, into: pdfView, restorePage: newParent.restorePageIndex, restoreZoom: newParent.restoreZoomScale)
            }

            let jumpChanged = !urlChanged && (newParent.jumpToPageToken != lastJumpToken)
            if jumpChanged {
                lastJumpToken = newParent.jumpToPageToken
                jumpToPage(index: newParent.requestedPageIndex, in: pdfView)
            }

            let policyChanged = isInitialSetup || (lastInputPolicy != newParent.inputPolicy)
            let toolChanged = isInitialSetup || (lastToolMode != newParent.toolMode)
            let brushChanged = isInitialSetup
                || (lastBrushHexColor != newParent.brushHexColor)
                || (lastBaseWidth != newParent.baseWidth)
                || (lastGeometryAssist != newParent.geometryAssistEnabled)
            let highlightsChanged = isInitialSetup || (lastActiveSelection != newParent.activeSelection) || (lastSavedHighlights != newParent.savedHighlights)
            let revisionChanged = isInitialSetup || (lastRevisionToken != newParent.revisionToken)

            guard urlChanged || jumpChanged || policyChanged || toolChanged || brushChanged || highlightsChanged || revisionChanged || !hasAppliedScrollRoutingOnce else {
                return
            }

            updateInvocationCount += 1

            overlayProvider.toolMode = newParent.toolMode
            overlayProvider.inputPolicy = newParent.inputPolicy
            overlayProvider.brushHexColor = newParent.brushHexColor
            overlayProvider.baseWidth = newParent.baseWidth
            overlayProvider.geometryAssistEnabled = newParent.geometryAssistEnabled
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
                lastGeometryAssist = newParent.geometryAssistEnabled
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

            if isInitialSetup {
                lastJumpToken = newParent.jumpToPageToken
            }
        }

        func jumpToPage(index pageIndex: Int, in pdfView: PDFView) {
            guard let doc = pdfView.document,
                  pageIndex >= 0,
                  pageIndex < doc.pageCount,
                  let page = doc.page(at: pageIndex) else {
                return
            }
            isProgrammaticNavigation = true
            pdfView.go(to: page)
            let currentScale = pdfView.scaleFactor
            isProgrammaticNavigation = false
            Task { @MainActor [weak self] in
                self?.parent.onReadingStateChanged(pageIndex, currentScale)
            }
        }

        func loadDocumentIfNeeded(url: URL?, into pdfView: PDFView, restorePage: Int? = nil, restoreZoom: Double? = nil) {
            guard url != loadedURL || (url != nil && pdfView.document == nil) else { return }
            loadedURL = url
            overlayProvider.resetCache()
            if let url, let doc = PDFDocument(url: url) {
                isProgrammaticNavigation = true
                pdfView.document = doc
                if let restoreZoom, restoreZoom > 0.1 {
                    pdfView.autoScales = false
                    pdfView.scaleFactor = CGFloat(restoreZoom)
                } else {
                    pdfView.autoScales = true
                }
                if let restorePage, restorePage > 0, restorePage < doc.pageCount, let target = doc.page(at: restorePage) {
                    Task { @MainActor [weak self, weak pdfView] in
                        try? await Task.sleep(nanoseconds: 40_000_000)
                        pdfView?.go(to: target)
                        self?.isProgrammaticNavigation = false
                    }
                } else {
                    isProgrammaticNavigation = false
                }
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

/// 透传容器：弧形工具盘未打开时放行全部触控给 PDFView，不破坏底层的缩放与书写路由。
private final class ArcPalettePassthroughView: UIView {
    var shouldInterceptTouches: () -> Bool = { false }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard shouldInterceptTouches() else { return nil }
        return super.hitTest(point, with: event)
    }
}

/// 统一工作台舞台控制器：将 PDF 阅读书写视图与 Apple Pencil 弧形工具盘容纳于同一父视图中，
/// 统一承接 UIPencilInteraction（双击/Pro挤压）、UIHoverGestureRecognizer（悬停预览与弧盘边缘滑延）、
/// 双指撤销/三指重做及 UIScribbleInteraction，确保悬停穿过工具盘按钮时也绝不丢帧。
@MainActor
public final class WorkspaceStageViewController: UIViewController, UIPencilInteractionDelegate, UIScribbleInteractionDelegate {
    let pdfCoordinator: IntegratedPDFWorkspaceView.Coordinator
    public let pdfView: PDFView
    public let arcController: ArcPaletteController

    var gesturePreferences = PencilGesturePreferences()
    var activeBrushHex: String = "#1E293B"
    var activeBrushWidth: CGFloat = 2.4
    var activeInputPolicy: TouchInputPolicy = .pencilOnly

    var onSelectArcSlot: @MainActor (ArcPaletteSlotKind) -> Void
    var onExecutePencilShortcut: @MainActor (PencilShortcutAction, CGPoint?, CGRect) -> Void
    var onTwoFingerUndo: @MainActor () -> Void
    var onThreeFingerRedo: @MainActor () -> Void

    private let passthroughContainer = ArcPalettePassthroughView()
    private var arcHostingController: UIHostingController<ArcToolPaletteOverlayView>?
    private let hoverNibLayer = CAShapeLayer()
    private var lastHoverPoint: CGPoint?
    private var openedArcOnCurrentSqueeze = false

    init(
        initialRepresentable: IntegratedPDFWorkspaceView,
        arcController: ArcPaletteController,
        onSelectArcSlot: @escaping @MainActor (ArcPaletteSlotKind) -> Void,
        onExecutePencilShortcut: @escaping @MainActor (PencilShortcutAction, CGPoint?, CGRect) -> Void,
        onTwoFingerUndo: @escaping @MainActor () -> Void,
        onThreeFingerRedo: @escaping @MainActor () -> Void
    ) {
        self.pdfCoordinator = IntegratedPDFWorkspaceView.Coordinator(parent: initialRepresentable)
        self.pdfView = IntegratedPDFWorkspaceView.Coordinator.buildConfiguredPDFView(coordinator: self.pdfCoordinator)
        self.arcController = arcController
        self.onSelectArcSlot = onSelectArcSlot
        self.onExecutePencilShortcut = onExecutePencilShortcut
        self.onTwoFingerUndo = onTwoFingerUndo
        self.onThreeFingerRedo = onThreeFingerRedo
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear

        pdfView.frame = view.bounds
        pdfView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(pdfView)

        passthroughContainer.frame = view.bounds
        passthroughContainer.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        passthroughContainer.backgroundColor = .clear
        passthroughContainer.shouldInterceptTouches = { [weak arcController] in
            arcController?.machine.isPresented ?? false
        }
        view.addSubview(passthroughContainer)

        let overlayRoot = ArcToolPaletteOverlayView(
            controller: arcController,
            onSelectSlot: { [weak self] slot in
                self?.onSelectArcSlot(slot)
            },
            onDismiss: { [weak arcController] in
                arcController?.close()
            }
        )
        let hostVC = UIHostingController(rootView: overlayRoot)
        hostVC.view.backgroundColor = .clear
        hostVC.view.frame = passthroughContainer.bounds
        hostVC.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addChild(hostVC)
        passthroughContainer.addSubview(hostVC.view)
        hostVC.didMove(toParent: self)
        self.arcHostingController = hostVC

        // 轻量 CoreAnimation 笔尖悬停预览指示环（不引发 SwiftUI 刷新）
        hoverNibLayer.fillColor = UIColor.clear.cgColor
        hoverNibLayer.strokeColor = UIColor.label.withAlphaComponent(0.45).cgColor
        hoverNibLayer.lineWidth = 1.25
        hoverNibLayer.zPosition = 999
        hoverNibLayer.isHidden = true
        view.layer.addSublayer(hoverNibLayer)

        setupInteractionsAndGestures()
    }

    public override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        arcController.containerBounds = view.bounds
    }

    private func setupInteractionsAndGestures() {
        let pencilInteraction = UIPencilInteraction()
        pencilInteraction.delegate = self
        view.addInteraction(pencilInteraction)

        let scribble = UIScribbleInteraction(delegate: self)
        view.addInteraction(scribble)

        let hover = UIHoverGestureRecognizer(target: self, action: #selector(handlePencilHover(_:)))
        hover.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.pencil.rawValue)]
        view.addGestureRecognizer(hover)

        let twoFingerTap = UITapGestureRecognizer(target: self, action: #selector(handleTwoFingerTap))
        twoFingerTap.numberOfTouchesRequired = 2
        twoFingerTap.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        twoFingerTap.cancelsTouchesInView = false
        view.addGestureRecognizer(twoFingerTap)

        let threeFingerTap = UITapGestureRecognizer(target: self, action: #selector(handleThreeFingerTap))
        threeFingerTap.numberOfTouchesRequired = 3
        threeFingerTap.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        threeFingerTap.cancelsTouchesInView = false
        view.addGestureRecognizer(threeFingerTap)
    }

    @objc private func handleTwoFingerTap() {
        guard gesturePreferences.enableTwoFingerUndoThreeFingerRedo,
              !arcController.machine.isPresented else {
            return
        }
        onTwoFingerUndo()
    }

    @objc private func handleThreeFingerTap() {
        guard gesturePreferences.enableTwoFingerUndoThreeFingerRedo,
              !arcController.machine.isPresented else {
            return
        }
        onThreeFingerRedo()
    }

    @objc private func handlePencilHover(_ recognizer: UIHoverGestureRecognizer) {
        let pt = recognizer.location(in: view)
        switch recognizer.state {
        case .began, .changed:
            lastHoverPoint = pt
            if arcController.machine.isPresented {
                hoverNibLayer.isHidden = true
                arcController.handlePencilHover(at: pt, isPencilHover: true)
            } else if gesturePreferences.enableHoverNibPreview && activeInputPolicy != .passThroughToReader {
                updateHoverNibPreview(
                    at: pt,
                    zOffset: recognizer.zOffset,
                    rollAngle: recognizer.rollAngle
                )
            } else {
                hoverNibLayer.isHidden = true
            }
        case .ended, .cancelled:
            hoverNibLayer.isHidden = true
            if arcController.machine.isPresented {
                arcController.handlePencilHover(at: pt, isPencilHover: false)
            }
        default:
            break
        }
    }

    private func updateHoverNibPreview(at point: CGPoint, zOffset: CGFloat, rollAngle: CGFloat) {
        let baseR = max(3.5, activeBrushWidth * 1.6)
        let proximityScale = max(0.75, 1.35 - zOffset * 0.55)
        let r = baseR * proximityScale
        let inkColorSIMD = StrokeGeometryBuilder.simdColor(hex: activeBrushHex, alpha: 0.72)
        let uiColor = UIColor(
            red: CGFloat(inkColorSIMD.x),
            green: CGFloat(inkColorSIMD.y),
            blue: CGFloat(inkColorSIMD.z),
            alpha: CGFloat(inkColorSIMD.w)
        )

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        hoverNibLayer.isHidden = false
        hoverNibLayer.frame = CGRect(x: point.x - r, y: point.y - r, width: r * 2, height: r * 2)
        let path = UIBezierPath(ovalIn: CGRect(origin: .zero, size: CGSize(width: r * 2, height: r * 2)))
        // 用方向细刻度体现 Pencil Pro 笔杆旋转角 (rollAngle)
        let tickStart = CGPoint(x: r + cos(rollAngle) * (r * 0.35), y: r + sin(rollAngle) * (r * 0.35))
        let tickEnd = CGPoint(x: r + cos(rollAngle) * r, y: r + sin(rollAngle) * r)
        path.move(to: tickStart)
        path.addLine(to: tickEnd)
        hoverNibLayer.path = path.cgPath
        hoverNibLayer.strokeColor = uiColor.cgColor
        hoverNibLayer.opacity = Float(max(0.25, 1.0 - zOffset * 0.6))
        CATransaction.commit()
    }

    // MARK: - UIPencilInteractionDelegate (Double-Tap & Apple Pencil Pro Squeeze)

    public func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveTap tap: UIPencilInteraction.Tap) {
        let loc = tap.hoverPose?.location ?? lastHoverPoint ?? CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        lastHoverPoint = loc
        let resolved = resolveAction(userPref: gesturePreferences.doubleTapAction, systemPreferred: UIPencilInteraction.preferredTapAction)
        onExecutePencilShortcut(resolved, loc, view.bounds)
    }

    public func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveSqueeze squeeze: UIPencilInteraction.Squeeze) {
        let loc = squeeze.hoverPose?.location ?? lastHoverPoint ?? CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        lastHoverPoint = loc
        let resolved = resolveAction(userPref: gesturePreferences.squeezeAction, systemPreferred: UIPencilInteraction.preferredSqueezeAction)

        if resolved == .toggleArcPalette {
            switch squeeze.phase {
            case .began:
                arcController.squeezeBeganTimestamp = squeeze.timestamp
                if !arcController.machine.isPresented {
                    openedArcOnCurrentSqueeze = true
                    arcController.open(at: loc, within: view.bounds)
                } else {
                    openedArcOnCurrentSqueeze = false
                }
            case .changed:
                if arcController.machine.isPresented {
                    arcController.handlePencilHover(at: loc, isPencilHover: true)
                }
            case .ended:
                let holdDuration = squeeze.timestamp - (arcController.squeezeBeganTimestamp ?? squeeze.timestamp)
                arcController.squeezeBeganTimestamp = nil
                if arcController.machine.isPresented,
                   holdDuration > 0.34,
                   let idx = arcController.machine.hoveredSlotIndex,
                   arcController.machine.isSlotRevealed(idx) {
                    let chosen = ArcPaletteStateMachine.allSlots[idx].kind
                    arcController.triggerSelectionFeedback()
                    onSelectArcSlot(chosen)
                } else if !openedArcOnCurrentSqueeze && arcController.machine.isPresented {
                    arcController.close()
                }
                openedArcOnCurrentSqueeze = false
            case .cancelled:
                arcController.squeezeBeganTimestamp = nil
                openedArcOnCurrentSqueeze = false
            @unknown default:
                break
            }
        } else if squeeze.phase == .ended {
            onExecutePencilShortcut(resolved, loc, view.bounds)
        }
    }

    // MARK: - UIScribbleInteractionDelegate

    public nonisolated func scribbleInteraction(_ interaction: UIScribbleInteraction, shouldBeginAt location: CGPoint) -> Bool {
        false
    }

    private func resolveAction(
        userPref: PencilShortcutAction,
        systemPreferred: UIPencilPreferredAction
    ) -> PencilShortcutAction {
        guard userPref == .followSystem else { return userPref }
        switch systemPreferred {
        case .switchEraser: return .switchEraser
        case .switchPrevious: return .switchPrevious
        case .showContextualPalette, .showInkAttributes, .showColorPalette: return .toggleArcPalette
        case .ignore: return .ignore
        case .runSystemShortcut: return .toggleArcPalette
        @unknown default: return .toggleArcPalette
        }
    }
}

/// 宿主界面直接使用的整合视图（PDF 阅读/书写 + Apple Pencil 手势 + 弧形工具盘）。
public struct WorkspaceCanvasStageView: UIViewControllerRepresentable {
    public let pdfConfig: IntegratedPDFWorkspaceView
    public let arcController: ArcPaletteController
    public let gesturePreferences: PencilGesturePreferences
    public let onSelectArcSlot: @MainActor (ArcPaletteSlotKind) -> Void
    public let onExecutePencilShortcut: @MainActor (PencilShortcutAction, CGPoint?, CGRect) -> Void
    public let onTwoFingerUndo: @MainActor () -> Void
    public let onThreeFingerRedo: @MainActor () -> Void

    public init(
        pdfConfig: IntegratedPDFWorkspaceView,
        arcController: ArcPaletteController,
        gesturePreferences: PencilGesturePreferences,
        onSelectArcSlot: @escaping @MainActor (ArcPaletteSlotKind) -> Void,
        onExecutePencilShortcut: @escaping @MainActor (PencilShortcutAction, CGPoint?, CGRect) -> Void,
        onTwoFingerUndo: @escaping @MainActor () -> Void,
        onThreeFingerRedo: @escaping @MainActor () -> Void
    ) {
        self.pdfConfig = pdfConfig
        self.arcController = arcController
        self.gesturePreferences = gesturePreferences
        self.onSelectArcSlot = onSelectArcSlot
        self.onExecutePencilShortcut = onExecutePencilShortcut
        self.onTwoFingerUndo = onTwoFingerUndo
        self.onThreeFingerRedo = onThreeFingerRedo
    }

    public func makeUIViewController(context: Context) -> WorkspaceStageViewController {
        let vc = WorkspaceStageViewController(
            initialRepresentable: pdfConfig,
            arcController: arcController,
            onSelectArcSlot: onSelectArcSlot,
            onExecutePencilShortcut: onExecutePencilShortcut,
            onTwoFingerUndo: onTwoFingerUndo,
            onThreeFingerRedo: onThreeFingerRedo
        )
        vc.gesturePreferences = gesturePreferences
        vc.activeBrushHex = pdfConfig.brushHexColor
        vc.activeBrushWidth = pdfConfig.baseWidth
        vc.activeInputPolicy = pdfConfig.inputPolicy
        vc.pdfCoordinator.applyUpdate(pdfConfig, pdfView: vc.pdfView, isInitialSetup: true)
        return vc
    }

    public func updateUIViewController(_ uiViewController: WorkspaceStageViewController, context: Context) {
        uiViewController.gesturePreferences = gesturePreferences
        uiViewController.activeBrushHex = pdfConfig.brushHexColor
        uiViewController.activeBrushWidth = pdfConfig.baseWidth
        uiViewController.activeInputPolicy = pdfConfig.inputPolicy
        uiViewController.onSelectArcSlot = onSelectArcSlot
        uiViewController.onExecutePencilShortcut = onExecutePencilShortcut
        uiViewController.onTwoFingerUndo = onTwoFingerUndo
        uiViewController.onThreeFingerRedo = onThreeFingerRedo
        uiViewController.pdfCoordinator.applyUpdate(pdfConfig, pdfView: uiViewController.pdfView, isInitialSetup: false)
    }
}
