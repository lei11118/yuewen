import PDFKit
import UIKit

/// 文本选区在舞台视图坐标系下的实时投影快照（驱动悬停双窗、词组多窗与选词编辑栏精确定位）。
public struct StageScreenGeometrySnapshot: Equatable, Sendable {
    public var selectionScreenRect: CGRect
    public var hoverPrimaryScreenRect: CGRect
    public var hoverWordScreenRects: [String: CGRect]

    public init(
        selectionScreenRect: CGRect = .zero,
        hoverPrimaryScreenRect: CGRect = .zero,
        hoverWordScreenRects: [String: CGRect] = [:]
    ) {
        self.selectionScreenRect = selectionScreenRect
        self.hoverPrimaryScreenRect = hoverPrimaryScreenRect
        self.hoverWordScreenRects = hoverWordScreenRects
    }
}

/// 绘制 Reading 层的文本选区（含可拖拽首尾水滴手柄）、持久高亮注释（与 Writing 自由手写笔迹严格隔离）。
@MainActor
final class TextHighlightLayerView: UIView {
    var pageIndex: Int = 0
    var pageMediaBounds: CGRect = .zero {
        didSet {
            if oldValue != pageMediaBounds { setNeedsDisplay() }
        }
    }
    var activeSelectionBounds: [PDFPageRect] = [] {
        didSet {
            if oldValue != activeSelectionBounds {
                isUserInteractionEnabled = showsSelectionHandles && !activeSelectionBounds.isEmpty
                setNeedsDisplay()
            }
        }
    }
    var savedHighlightBounds: [PDFPageRect] = [] {
        didSet {
            if oldValue != savedHighlightBounds { setNeedsDisplay() }
        }
    }
    var hoverFrameBounds: [PDFPageRect] = [] {
        didSet {
            if oldValue != hoverFrameBounds { setNeedsDisplay() }
        }
    }
    var isHoverPhrase: Bool = false {
        didSet {
            if oldValue != isHoverPhrase { setNeedsDisplay() }
        }
    }
    var showsSelectionHandles: Bool = true {
        didSet {
            isUserInteractionEnabled = showsSelectionHandles && !activeSelectionBounds.isEmpty
            setNeedsDisplay()
        }
    }
    var onAdjustSelectionEdge: ((Int, Bool, PDFPagePoint, Bool) -> Void)?

    private var startHandlePoint: CGPoint?
    private var endHandlePoint: CGPoint?
    private var draggingIsStartEdge: Bool?

    private lazy var handlePanRecognizer: UIPanGestureRecognizer = {
        let p = UIPanGestureRecognizer(target: self, action: #selector(handleEdgeDrag(_:)))
        p.maximumNumberOfTouches = 1
        return p
    }()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        isUserInteractionEnabled = false
        addGestureRecognizer(handlePanRecognizer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard showsSelectionHandles, !activeSelectionBounds.isEmpty else { return nil }
        let hitRadius: CGFloat = 26.0
        if let s = startHandlePoint, hypot(point.x - s.x, point.y - s.y) <= hitRadius {
            draggingIsStartEdge = true
            return self
        }
        if let e = endHandlePoint, hypot(point.x - e.x, point.y - e.y) <= hitRadius {
            draggingIsStartEdge = false
            return self
        }
        return nil
    }

    @objc private func handleEdgeDrag(_ recognizer: UIPanGestureRecognizer) {
        guard let isStart = draggingIsStartEdge,
              pageMediaBounds.width > 0,
              pageMediaBounds.height > 0 else { return }
        let pt = recognizer.location(in: self)
        let transform = PageCoordinateTransform(pageMediaBounds: pageMediaBounds, overlayBounds: bounds)
        let pagePt = transform.toPagePoint(OverlayViewPoint(pt))
        switch recognizer.state {
        case .began, .changed:
            onAdjustSelectionEdge?(pageIndex, isStart, pagePt, false)
        case .ended:
            onAdjustSelectionEdge?(pageIndex, isStart, pagePt, true)
            draggingIsStartEdge = nil
        case .cancelled, .failed:
            draggingIsStartEdge = nil
        default:
            break
        }
    }

    override func draw(_ rect: CGRect) {
        startHandlePoint = nil
        endHandlePoint = nil
        guard let ctx = UIGraphicsGetCurrentContext(),
              pageMediaBounds.width > 0,
              pageMediaBounds.height > 0 else {
            return
        }

        let transform = PageCoordinateTransform(pageMediaBounds: pageMediaBounds, overlayBounds: bounds)

        ctx.setFillColor(UIColor.systemYellow.withAlphaComponent(0.32).cgColor)
        for box in savedHighlightBounds {
            let viewRect = transform.toOverlayRect(box)
            let path = UIBezierPath(roundedRect: viewRect, cornerRadius: 2.5)
            ctx.addPath(path.cgPath)
            ctx.fillPath()
        }

        if !hoverFrameBounds.isEmpty {
            let frameColor = isHoverPhrase
                ? UIColor(red: 0.788, green: 0.561, blue: 0.243, alpha: 0.94)
                : UIColor(red: 0.110, green: 0.365, blue: 0.600, alpha: 0.92)
            ctx.setFillColor(frameColor.withAlphaComponent(0.11).cgColor)
            ctx.setStrokeColor(frameColor.cgColor)
            ctx.setLineWidth(1.55)
            for box in hoverFrameBounds {
                let viewRect = transform.toOverlayRect(box).insetBy(dx: -2.5, dy: -1.5)
                let framePath = UIBezierPath(roundedRect: viewRect, cornerRadius: 3.0)
                ctx.addPath(framePath.cgPath)
                ctx.drawPath(using: .fillStroke)
            }
        }

        let selectionColor = UIColor(red: 0.898, green: 0.494, blue: 0.216, alpha: 1.0)
        ctx.setFillColor(selectionColor.withAlphaComponent(0.20).cgColor)
        var firstRect: CGRect?
        var lastRect: CGRect?
        for box in activeSelectionBounds {
            let viewRect = transform.toOverlayRect(box)
            if firstRect == nil { firstRect = viewRect }
            lastRect = viewRect
            let path = UIBezierPath(rect: viewRect)
            ctx.addPath(path.cgPath)
            ctx.fillPath()
        }

        if showsSelectionHandles, let firstRect, let lastRect {
            let handleRadius: CGFloat = 5.5
            ctx.setStrokeColor(selectionColor.cgColor)
            ctx.setFillColor(selectionColor.cgColor)
            ctx.setLineWidth(1.9)

            let startPoleTop = CGPoint(x: firstRect.minX, y: firstRect.minY)
            let startPoleBot = CGPoint(x: firstRect.minX, y: firstRect.maxY)
            ctx.beginPath()
            ctx.move(to: startPoleTop)
            ctx.addLine(to: startPoleBot)
            ctx.strokePath()
            let startKnobCenter = CGPoint(x: firstRect.minX, y: firstRect.minY - handleRadius)
            let startKnobPath = UIBezierPath(
                rect: CGRect(x: startKnobCenter.x - handleRadius, y: startKnobCenter.y - handleRadius, width: handleRadius * 2, height: handleRadius * 2)
            )
            ctx.addPath(startKnobPath.cgPath)
            ctx.fillPath()
            startHandlePoint = startKnobCenter

            let endPoleTop = CGPoint(x: lastRect.maxX, y: lastRect.minY)
            let endPoleBot = CGPoint(x: lastRect.maxX, y: lastRect.maxY)
            ctx.beginPath()
            ctx.move(to: endPoleTop)
            ctx.addLine(to: endPoleBot)
            ctx.strokePath()
            let endKnobCenter = CGPoint(x: lastRect.maxX, y: lastRect.maxY + handleRadius)
            let endKnobPath = UIBezierPath(
                rect: CGRect(x: endKnobCenter.x - handleRadius, y: endKnobCenter.y - handleRadius, width: handleRadius * 2, height: handleRadius * 2)
            )
            ctx.addPath(endKnobPath.cgPath)
            ctx.fillPath()
            endHandlePoint = endKnobCenter
        }
    }
}

/// 组合页面 Overlay 容器：高光选区底层 + 无压缩矢量手写图层（支持缩放矢量重绘，清晰无锯齿）。
@MainActor
final class PageCompositeOverlayView: UIView {
    let pageIndex: Int
    let highlightView: TextHighlightLayerView
    let pencilCanvasView: PencilCanvasView

    init(pageIndex: Int, pageMediaBounds: CGRect, editor: StrokeEditor, diagnostics: DiagnosticsTracker) {
        self.pageIndex = pageIndex
        self.highlightView = TextHighlightLayerView(frame: .zero)
        self.highlightView.pageIndex = pageIndex
        self.highlightView.pageMediaBounds = pageMediaBounds

        self.pencilCanvasView = PencilCanvasView(
            pageIndex: pageIndex,
            pageMediaBounds: pageMediaBounds,
            editor: editor
        )
        self.pencilCanvasView.diagnostics = diagnostics
        super.init(frame: .zero)

        isOpaque = false
        backgroundColor = .clear
        highlightView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        pencilCanvasView.autoresizingMask = [.flexibleWidth, .flexibleHeight]

        addSubview(highlightView)
        addSubview(pencilCanvasView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if let edgeHit = highlightView.hitTest(convert(point, to: highlightView), with: event) {
            return edgeHit
        }
        return pencilCanvasView.hitTest(convert(point, to: pencilCanvasView), with: event)
    }
}

/// PDFKit 页面 Overlay 生命周期管理器：同步矢量缩放精度与批注层状态。
@MainActor
public final class CompositeOverlayProvider: NSObject, @MainActor PDFPageOverlayViewProvider {
    private let editor: StrokeEditor
    private let diagnostics: DiagnosticsTracker
    private var pageViews: [Int: PageCompositeOverlayView] = [:]
    private(set) var visiblePageIndices: Set<Int> = []

    var toolMode: WritingToolMode = .neutralPen
    var eraserMode: EraserMode = .partial
    var eraserScreenRadius: CGFloat = 18.0
    var inputPolicy: TouchInputPolicy = .pencilOnly
    var brushHexColor: String = "#1B232E"
    var baseWidth: CGFloat = 2.4
    var geometryAssistEnabled: Bool = false
    var activeSelection: PrototypeTextSelection?
    var hoverLookup: HoverLookupResult?
    var savedHighlights: [TextHighlightAnnotation] = []
    var currentRenderZoomScale: CGFloat = 1.0
    var delegateRenderingToStage: Bool = false {
        didSet {
            guard oldValue != delegateRenderingToStage else { return }
            applyInteractionSettings()
        }
    }
    var onCanvasMutated: (() -> Void)?
    var onImmediateCanvasRefresh: (() -> Void)?
    var onEraserCursorChanged: ((CGPoint?, CGFloat) -> Void)?
    var onAdjustSelectionEdge: ((Int, Bool, PDFPagePoint, Bool) -> Void)?
    var onPencilInteractionBegan: (() -> Void)?
    var onPencilInteractionEnded: (() -> Void)?

    init(editor: StrokeEditor, diagnostics: DiagnosticsTracker) {
        self.editor = editor
        self.diagnostics = diagnostics
    }

    public func pdfView(_ view: PDFView, overlayViewFor page: PDFPage) -> UIView? {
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
        overlay.pencilCanvasView.updateRenderZoomScale(currentRenderZoomScale)
        overlay.pencilCanvasView.syncFromEditor(forceInvalidate: false)
        return overlay
    }

    public func pdfView(_ pdfView: PDFView, willDisplayOverlayView overlayView: UIView, for page: PDFPage) {
        guard let overlay = overlayView as? PageCompositeOverlayView,
              let doc = pdfView.document else {
            return
        }
        let pageIndex = doc.index(for: page)
        visiblePageIndices.insert(pageIndex)
        let pageBounds = page.bounds(for: .mediaBox)
        configureStaticSettings(overlay: overlay, pageIndex: pageIndex, pageBounds: pageBounds)
        configureHighlights(overlay: overlay, pageIndex: pageIndex, pageBounds: pageBounds)
        overlay.pencilCanvasView.updateRenderZoomScale(currentRenderZoomScale)
        overlay.pencilCanvasView.syncFromEditor(forceInvalidate: false)
    }

    public func pdfView(_ pdfView: PDFView, willEndDisplayingOverlayView overlayView: UIView, for page: PDFPage) {
        guard let overlay = overlayView as? PageCompositeOverlayView,
              let doc = pdfView.document else {
            return
        }
        let pageIndex = doc.index(for: page)
        visiblePageIndices.remove(pageIndex)
        overlay.pencilCanvasView.releaseOffscreenCache()
    }

    func overlayViewIfCreated(forPageIndex pageIndex: Int) -> PageCompositeOverlayView? {
        pageViews[pageIndex]
    }

    func resetForNewDocument() {
        for overlay in pageViews.values {
            overlay.pencilCanvasView.releaseOffscreenCache()
        }
        pageViews.removeAll()
        visiblePageIndices.removeAll()
    }

    func applyInteractionSettings() {
        for overlay in pageViews.values {
            overlay.pencilCanvasView.toolMode = toolMode
            overlay.pencilCanvasView.eraserMode = eraserMode
            overlay.pencilCanvasView.eraserScreenRadius = eraserScreenRadius
            let usePerPageCapture = (toolMode == .eraser || toolMode == .lasso)
            overlay.pencilCanvasView.inputPolicy = usePerPageCapture ? inputPolicy : .passThroughToReader
            overlay.pencilCanvasView.isRenderingDelegatedToStage = delegateRenderingToStage && (toolMode != .lasso)
            overlay.pencilCanvasView.brushHexColor = brushHexColor
            overlay.pencilCanvasView.baseStrokeWidth = baseWidth
            overlay.pencilCanvasView.geometryAssistEnabled = geometryAssistEnabled
            overlay.pencilCanvasView.onCanvasMutated = onCanvasMutated
            overlay.pencilCanvasView.onImmediateCanvasRefresh = onImmediateCanvasRefresh
            overlay.pencilCanvasView.onEraserCursorChanged = onEraserCursorChanged
            overlay.pencilCanvasView.onInteractionBegan = onPencilInteractionBegan
            overlay.pencilCanvasView.onInteractionEnded = onPencilInteractionEnded
        }
    }

    func applyZoomScale(_ scale: CGFloat) {
        currentRenderZoomScale = scale
        for idx in visiblePageIndices {
            pageViews[idx]?.pencilCanvasView.updateRenderZoomScale(scale)
        }
    }

    func applyHighlights() {
        for (pageIndex, overlay) in pageViews {
            configureHighlights(overlay: overlay, pageIndex: pageIndex, pageBounds: overlay.highlightView.pageMediaBounds)
        }
    }

    func syncAllVisibleCanvases(forceInvalidate: Bool) {
        for idx in visiblePageIndices {
            pageViews[idx]?.pencilCanvasView.syncFromEditor(forceInvalidate: forceInvalidate)
        }
    }

    private func configureStaticSettings(overlay: PageCompositeOverlayView, pageIndex: Int, pageBounds: CGRect) {
        let canvas = overlay.pencilCanvasView
        canvas.pageMediaBounds = pageBounds
        canvas.toolMode = toolMode
        canvas.eraserMode = eraserMode
        canvas.eraserScreenRadius = eraserScreenRadius
        let usePerPageCapture = (toolMode == .eraser || toolMode == .lasso)
        canvas.inputPolicy = usePerPageCapture ? inputPolicy : .passThroughToReader
        canvas.isRenderingDelegatedToStage = delegateRenderingToStage && (toolMode != .lasso)
        canvas.brushHexColor = brushHexColor
        canvas.baseStrokeWidth = baseWidth
        canvas.geometryAssistEnabled = geometryAssistEnabled
        canvas.onCanvasMutated = onCanvasMutated
        canvas.onImmediateCanvasRefresh = onImmediateCanvasRefresh
        canvas.onEraserCursorChanged = onEraserCursorChanged
        canvas.onInteractionBegan = onPencilInteractionBegan
        canvas.onInteractionEnded = onPencilInteractionEnded
        overlay.highlightView.onAdjustSelectionEdge = onAdjustSelectionEdge
        _ = pageIndex
    }

    private func configureHighlights(overlay: PageCompositeOverlayView, pageIndex: Int, pageBounds: CGRect) {
        overlay.highlightView.pageMediaBounds = pageBounds
        overlay.highlightView.showsSelectionHandles = true
        if let sel = activeSelection, sel.pageIndex == pageIndex {
            overlay.highlightView.activeSelectionBounds = sel.pageBounds
        } else {
            overlay.highlightView.activeSelectionBounds = []
        }
        overlay.highlightView.savedHighlightBounds = savedHighlights
            .filter { $0.pageIndex == pageIndex }
            .flatMap { $0.pageBounds }
        if let hover = hoverLookup, hover.pageIndex == pageIndex {
            overlay.highlightView.isHoverPhrase = (hover.kind == .phrase)
            if hover.kind == .phrase, !hover.wordItems.isEmpty {
                overlay.highlightView.hoverFrameBounds = hover.wordItems.map { PDFPageRect($0.pageRect) }
            } else if !hover.primaryPageRect.isNull, !hover.primaryPageRect.isEmpty {
                overlay.highlightView.hoverFrameBounds = [PDFPageRect(hover.primaryPageRect)]
            } else {
                overlay.highlightView.hoverFrameBounds = []
            }
        } else {
            overlay.highlightView.hoverFrameBounds = []
            overlay.highlightView.isHoverPhrase = false
        }
    }
}

/// 跨页无缝矢量手写收集器（绑定于阅读舞台，支持跨页缝连续一笔画 + 物理直尺边缘磁吸 + 无损分片入栈）。
final class StageCrossPageStrokeGesture: UIGestureRecognizer {
    var isWritingActive: () -> Bool = { true }
    var allowDirectTouch: () -> Bool = { false }
    var onStrokeBegan: (UITouch, UIEvent) -> Void = { _, _ in }
    var onStrokeMoved: (UITouch, UIEvent) -> Void = { _, _ in }
    var onStrokeEnded: (UITouch, UIEvent) -> Void = { _, _ in }
    var onStrokeCancelled: () -> Void = {}

    private var trackedTouch: UITouch?

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
        requiresExclusiveTouchType = false
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard isWritingActive(), trackedTouch == nil else {
            state = .failed
            return
        }
        let pencilTouch = touches.first(where: { $0.type == .pencil })
        let directTouch = allowDirectTouch() ? touches.first(where: { $0.type == .direct }) : nil
        guard let candidate = pencilTouch ?? directTouch else {
            state = .failed
            return
        }
        trackedTouch = candidate
        state = .began
        onStrokeBegan(candidate, event)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let tracked = trackedTouch, touches.contains(tracked) else { return }
        state = .changed
        onStrokeMoved(tracked, event)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let tracked = trackedTouch, touches.contains(tracked) else { return }
        onStrokeEnded(tracked, event)
        trackedTouch = nil
        state = .ended
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let tracked = trackedTouch, touches.contains(tracked) else { return }
        onStrokeCancelled()
        trackedTouch = nil
        state = .cancelled
    }

    override func reset() {
        trackedTouch = nil
        super.reset()
    }
}
