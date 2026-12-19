import PDFKit
import SwiftUI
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
            // 书写笔刷由舞台级跨页协调器接管（支持跨越页缝连续一笔画）；橡皮与套索沿用单页精细交互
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
private final class StageCrossPageStrokeGesture: UIGestureRecognizer {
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

/// PDF 阅读与跨页无压缩手写协调桥。
public struct IntegratedPDFWorkspaceView: UIViewRepresentable {
    public let documentURL: URL?
    public let documentFingerprint: String
    public let editor: StrokeEditor
    public let diagnostics: DiagnosticsTracker
    public let toolMode: WritingToolMode
    public let eraserMode: EraserMode
    public let eraserScreenRadius: CGFloat
    public let inputPolicy: TouchInputPolicy
    public let brushHexColor: String
    public let baseWidth: CGFloat
    public let geometryAssistEnabled: Bool
    public let granularity: SelectionGranularity
    public let activeSelection: PrototypeTextSelection?
    public let savedHighlights: [TextHighlightAnnotation]
    public let hoverLookup: HoverLookupResult?
    public let rulerState: PhysicalRulerState
    public let revisionToken: Int
    public let restorePageIndex: Int?
    public let restoreZoomScale: Double?
    public let jumpToPageToken: Int
    public let requestedPageIndex: Int
    public let zoomRequestToken: Int
    public let requestedZoomScale: CGFloat?
    public let onSelectTextAtPoint: @MainActor (Int, PDFPagePoint) -> Void
    public let onSelectTextRange: @MainActor (Int, PDFPagePoint, PDFPagePoint) -> Void
    public let onSelectTextRangeLive: @MainActor (Int, PDFPagePoint, PDFPagePoint, Bool) -> Void
    public let onAdjustSelectionEdge: @MainActor (Int, Bool, PDFPagePoint, Bool) -> Void
    public let onCanvasMutated: @MainActor () -> Void
    public let onCommitCrossPageStrokes: @MainActor ([StrokeRecord]) -> Void
    public let onReadingStateChanged: @MainActor (Int, CGFloat) -> Void
    public let onHoverPagePoint: @MainActor (Int, PDFPagePoint) -> Void
    public let onHoverCleared: @MainActor () -> Void
    public let onScreenGeometryChanged: @MainActor (StageScreenGeometrySnapshot) -> Void
    public let onVisibleViewportChanged: @MainActor ([Int: PDFPageRect]) -> Void

    public init(
        documentURL: URL?,
        documentFingerprint: String,
        editor: StrokeEditor,
        diagnostics: DiagnosticsTracker,
        toolMode: WritingToolMode,
        eraserMode: EraserMode = .partial,
        eraserScreenRadius: CGFloat = 18.0,
        inputPolicy: TouchInputPolicy,
        brushHexColor: String,
        baseWidth: CGFloat,
        geometryAssistEnabled: Bool = false,
        granularity: SelectionGranularity,
        activeSelection: PrototypeTextSelection?,
        savedHighlights: [TextHighlightAnnotation],
        hoverLookup: HoverLookupResult? = nil,
        rulerState: PhysicalRulerState = PhysicalRulerState(),
        revisionToken: Int,
        restorePageIndex: Int? = nil,
        restoreZoomScale: Double? = nil,
        jumpToPageToken: Int = 0,
        requestedPageIndex: Int = 0,
        zoomRequestToken: Int = 0,
        requestedZoomScale: CGFloat? = nil,
        onSelectTextAtPoint: @escaping @MainActor (Int, PDFPagePoint) -> Void,
        onSelectTextRange: @escaping @MainActor (Int, PDFPagePoint, PDFPagePoint) -> Void,
        onSelectTextRangeLive: (@MainActor (Int, PDFPagePoint, PDFPagePoint, Bool) -> Void)? = nil,
        onAdjustSelectionEdge: @escaping @MainActor (Int, Bool, PDFPagePoint, Bool) -> Void = { _, _, _, _ in },
        onCanvasMutated: @escaping @MainActor () -> Void,
        onCommitCrossPageStrokes: (@MainActor ([StrokeRecord]) -> Void)? = nil,
        onReadingStateChanged: @escaping @MainActor (Int, CGFloat) -> Void = { _, _ in },
        onHoverPagePoint: @escaping @MainActor (Int, PDFPagePoint) -> Void = { _, _ in },
        onHoverCleared: @escaping @MainActor () -> Void = {},
        onScreenGeometryChanged: @escaping @MainActor (StageScreenGeometrySnapshot) -> Void = { _ in },
        onVisibleViewportChanged: @escaping @MainActor ([Int: PDFPageRect]) -> Void = { _ in }
    ) {
        self.documentURL = documentURL
        self.documentFingerprint = documentFingerprint
        self.editor = editor
        self.diagnostics = diagnostics
        self.toolMode = toolMode
        self.eraserMode = eraserMode
        self.eraserScreenRadius = eraserScreenRadius
        self.inputPolicy = inputPolicy
        self.brushHexColor = brushHexColor
        self.baseWidth = baseWidth
        self.geometryAssistEnabled = geometryAssistEnabled
        self.granularity = granularity
        self.activeSelection = activeSelection
        self.savedHighlights = savedHighlights
        self.hoverLookup = hoverLookup
        self.rulerState = rulerState
        self.revisionToken = revisionToken
        self.restorePageIndex = restorePageIndex
        self.restoreZoomScale = restoreZoomScale
        self.jumpToPageToken = jumpToPageToken
        self.requestedPageIndex = requestedPageIndex
        self.zoomRequestToken = zoomRequestToken
        self.requestedZoomScale = requestedZoomScale
        self.onSelectTextAtPoint = onSelectTextAtPoint
        self.onSelectTextRange = onSelectTextRange
        self.onSelectTextRangeLive = onSelectTextRangeLive ?? { pageIdx, from, to, isFinal in
            if isFinal { onSelectTextRange(pageIdx, from, to) }
        }
        self.onAdjustSelectionEdge = onAdjustSelectionEdge
        self.onCanvasMutated = onCanvasMutated
        self.onCommitCrossPageStrokes = onCommitCrossPageStrokes ?? { slices in
            editor.addStrokeGroup(slices)
            onCanvasMutated()
        }
        self.onReadingStateChanged = onReadingStateChanged
        self.onHoverPagePoint = onHoverPagePoint
        self.onHoverCleared = onHoverCleared
        self.onScreenGeometryChanged = onScreenGeometryChanged
        self.onVisibleViewportChanged = onVisibleViewportChanged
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
        weak var doubleTapRecognizer: UITapGestureRecognizer?
        weak var longPressRecognizer: UILongPressGestureRecognizer?
        let overlayProvider: CompositeOverlayProvider
        public private(set) var updateInvocationCount: Int = 0

        private var loadedURL: URL?
        private var dragStart: (pageIndex: Int, point: PDFPagePoint)?
        private var lastInputPolicy: TouchInputPolicy?
        private var lastToolMode: WritingToolMode?
        private var lastEraserMode: EraserMode?
        private var lastEraserScreenRadius: CGFloat?
        private var lastBrushHexColor: String?
        private var lastBaseWidth: CGFloat?
        private var lastGeometryAssist: Bool?
        private var lastActiveSelection: PrototypeTextSelection?
        private var lastHoverLookup: HoverLookupResult?
        private var lastSavedHighlights: [TextHighlightAnnotation] = []
        private var lastRevisionToken: Int = -1
        private var lastJumpToken: Int = -1
        private var lastZoomToken: Int = -1
        private var hasAppliedScrollRoutingOnce = false
        private var scaleDebounceTask: Task<Void, Never>?
        private var isProgrammaticNavigation = false
        private var pendingInitialFit = false
        private var pendingRestoreZoom: Double?
        private var pendingRestorePage: Int?
        private var lastFreePanInsetSize: CGSize = .zero
        private var lastEmittedGeometry = StageScreenGeometrySnapshot()
        private var lastViewportSignature: String = ""

        // 跨页即时墨迹追踪状态（不落盘直到落笔结束切成每页无损切片）
        fileprivate weak var liveStrokeOverlayLayer: CAShapeLayer?
        fileprivate weak var stageHostView: UIView?
        fileprivate weak var stageVectorInkView: ViewportVectorInkView?
        private var scrollOffsetObservation: NSKeyValueObservation?
        private var activeLiveStageSlices: [StrokeRecord] = []
        private struct StageSample {
            let stagePoint: CGPoint
            let timestamp: TimeInterval
            let force: CGFloat
            let altitude: CGFloat
            let azimuth: CGFloat
            let roll: CGFloat
        }
        private var liveSamples: [StageSample] = []
        private var lockedRulerEdge: RulerRailEdge?
        private var activeExternalLivePageIndices: Set<Int> = []

        init(parent: IntegratedPDFWorkspaceView) {
            self.parent = parent
            self.overlayProvider = CompositeOverlayProvider(editor: parent.editor, diagnostics: parent.diagnostics)
            self.overlayProvider.onCanvasMutated = parent.onCanvasMutated
        }

        static func buildConfiguredPDFView(coordinator: Coordinator) -> PDFView {
            let pdfView = PDFView()
            // 严禁开启 autoScales 自动居中/缩放重算，页面位置与缩放完全交由用户自由掌控
            pdfView.autoScales = false
            pdfView.minScaleFactor = 0.25
            pdfView.maxScaleFactor = 8.0
            pdfView.displayMode = .singlePageContinuous
            pdfView.displayDirection = .vertical
            pdfView.displaysPageBreaks = true
            pdfView.pageShadowsEnabled = true
            pdfView.pageBreakMargins = UIEdgeInsets(top: 18, left: 22, bottom: 26, right: 22)
            pdfView.backgroundColor = .clear
            pdfView.isInMarkupMode = true
            pdfView.pageOverlayViewProvider = coordinator.overlayProvider
            if let scrollView = pdfView.subviews.compactMap({ $0 as? UIScrollView }).first {
                scrollView.contentInsetAdjustmentBehavior = .never
            }

            // 双指不冲突的手指双击选词
            let doubleTap = UITapGestureRecognizer(target: coordinator, action: #selector(Coordinator.handleDoubleTap(_:)))
            doubleTap.numberOfTapsRequired = 2
            doubleTap.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
            doubleTap.cancelsTouchesInView = false
            doubleTap.delegate = coordinator
            pdfView.addGestureRecognizer(doubleTap)

            // 单指轻量点按：仅在明确选词模式时选词，或点空白处优雅取消当前浮窗
            let tap = UITapGestureRecognizer(target: coordinator, action: #selector(Coordinator.handleTap(_:)))
            tap.require(toFail: doubleTap)
            tap.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
            tap.cancelsTouchesInView = false
            tap.delegate = coordinator
            pdfView.addGestureRecognizer(tap)

            // 手指长按直接拖拽选词（按住 0.24s 后顺滑拖动划词）
            let longPressDrag = UILongPressGestureRecognizer(target: coordinator, action: #selector(Coordinator.handleLongPressDrag(_:)))
            longPressDrag.minimumPressDuration = 0.24
            longPressDrag.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
            longPressDrag.cancelsTouchesInView = false
            longPressDrag.delegate = coordinator
            pdfView.addGestureRecognizer(longPressDrag)

            coordinator.pdfView = pdfView
            coordinator.tapRecognizer = tap
            coordinator.doubleTapRecognizer = doubleTap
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
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(handleScrollViewDidScroll(_:)),
                name: .PDFViewVisiblePagesChanged,
                object: pdfView
            )
            if let scrollView = pdfView.subviews.compactMap({ $0 as? UIScrollView }).first {
                scrollOffsetObservation = scrollView.observe(\.contentOffset, options: [.new]) { [weak self] _, _ in
                    Task { @MainActor [weak self] in
                        self?.emitScreenGeometrySnapshot()
                        self?.refreshStageVectorInk()
                    }
                }
            }
        }

        @objc private func handlePDFPageChanged(_ notification: Notification) {
            emitScreenGeometrySnapshot()
            refreshStageVectorInk()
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
            emitScreenGeometrySnapshot()
            if let pdfView {
                overlayProvider.applyZoomScale(pdfView.scaleFactor)
            }
            refreshStageVectorInk()
            guard !isProgrammaticNavigation, let pdfView else { return }
            let scale = pdfView.scaleFactor
            let idx = pdfView.currentPage.flatMap { pdfView.document?.index(for: $0) } ?? 0
            scaleDebounceTask?.cancel()
            scaleDebounceTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 140_000_000)
                guard !Task.isCancelled, let self else { return }
                self.overlayProvider.applyZoomScale(scale)
                self.parent.onReadingStateChanged(idx, scale)
                self.emitScreenGeometrySnapshot()
                self.refreshStageVectorInk()
            }
        }

        @objc private func handleScrollViewDidScroll(_ notification: Notification) {
            emitScreenGeometrySnapshot()
            refreshStageVectorInk()
        }

        func applyUpdate(_ newParent: IntegratedPDFWorkspaceView, pdfView: PDFView, isInitialSetup: Bool) {
            let urlChanged = (loadedURL != newParent.documentURL)
            let jumpChanged = (newParent.jumpToPageToken != lastJumpToken)
            let zoomChanged = (newParent.zoomRequestToken != lastZoomToken)
            let settingsChanged = isInitialSetup
                || (lastInputPolicy != newParent.inputPolicy)
                || (lastToolMode != newParent.toolMode)
                || (lastEraserMode != newParent.eraserMode)
                || (lastEraserScreenRadius != newParent.eraserScreenRadius)
                || (lastBrushHexColor != newParent.brushHexColor)
                || (lastBaseWidth != newParent.baseWidth)
                || (lastGeometryAssist != newParent.geometryAssistEnabled)
            let highlightsChanged = isInitialSetup
                || (lastActiveSelection != newParent.activeSelection)
                || (lastSavedHighlights != newParent.savedHighlights)
            let hoverChanged = isInitialSetup || (lastHoverLookup != newParent.hoverLookup)
            let revisionChanged = isInitialSetup || urlChanged || (lastRevisionToken != newParent.revisionToken)

            guard isInitialSetup || urlChanged || jumpChanged || zoomChanged || settingsChanged || highlightsChanged || hoverChanged || revisionChanged else {
                return
            }

            updateInvocationCount += 1
            self.parent = newParent

            if isInitialSetup || urlChanged {
                loadedURL = newParent.documentURL
                if urlChanged {
                    overlayProvider.resetForNewDocument()
                    lastViewportSignature = ""
                    lastEmittedGeometry = StageScreenGeometrySnapshot()
                }
                if let url = newParent.documentURL {
                    pdfView.document = PDFDocument(url: url)
                    applyInitialRestoreState(newParent, to: pdfView)
                } else {
                    pdfView.document = nil
                }
            }

            if jumpChanged {
                lastJumpToken = newParent.jumpToPageToken
                if let doc = pdfView.document, let page = doc.page(at: newParent.requestedPageIndex) {
                    isProgrammaticNavigation = true
                    pdfView.go(to: page)
                    Task { @MainActor [weak self] in
                        try? await Task.sleep(nanoseconds: 160_000_000)
                        self?.isProgrammaticNavigation = false
                        self?.emitScreenGeometrySnapshot()
                    }
                }
            }

            if zoomChanged {
                lastZoomToken = newParent.zoomRequestToken
                pdfView.autoScales = false
                if let requestedZoom = newParent.requestedZoomScale {
                    isProgrammaticNavigation = true
                    pdfView.scaleFactor = max(pdfView.minScaleFactor, min(pdfView.maxScaleFactor, requestedZoom))
                    overlayProvider.applyZoomScale(pdfView.scaleFactor)
                    Task { @MainActor [weak self] in
                        try? await Task.sleep(nanoseconds: 160_000_000)
                        self?.isProgrammaticNavigation = false
                        self?.emitScreenGeometrySnapshot()
                    }
                } else {
                    isProgrammaticNavigation = true
                    let oneShotFit = max(pdfView.minScaleFactor, min(pdfView.maxScaleFactor, pdfView.scaleFactorForSizeToFit))
                    pdfView.scaleFactor = oneShotFit
                    overlayProvider.applyZoomScale(pdfView.scaleFactor)
                    Task { @MainActor [weak self] in
                        try? await Task.sleep(nanoseconds: 160_000_000)
                        self?.isProgrammaticNavigation = false
                        self?.emitScreenGeometrySnapshot()
                    }
                }
            }

            if settingsChanged {
                overlayProvider.toolMode = newParent.toolMode
                overlayProvider.eraserMode = newParent.eraserMode
                overlayProvider.eraserScreenRadius = newParent.eraserScreenRadius
                overlayProvider.inputPolicy = newParent.inputPolicy
                overlayProvider.brushHexColor = newParent.brushHexColor
                overlayProvider.baseWidth = newParent.baseWidth
                overlayProvider.geometryAssistEnabled = newParent.geometryAssistEnabled
                overlayProvider.onCanvasMutated = newParent.onCanvasMutated
                overlayProvider.onImmediateCanvasRefresh = { [weak self] in
                    self?.refreshStageVectorInk()
                }
                overlayProvider.onAdjustSelectionEdge = newParent.onAdjustSelectionEdge
                overlayProvider.applyInteractionSettings()

                if !hasAppliedScrollRoutingOnce || lastInputPolicy != newParent.inputPolicy {
                    configureScrollRouting(pdfView: pdfView, inputPolicy: newParent.inputPolicy)
                    hasAppliedScrollRoutingOnce = true
                }

                lastInputPolicy = newParent.inputPolicy
                lastToolMode = newParent.toolMode
                lastEraserMode = newParent.eraserMode
                lastEraserScreenRadius = newParent.eraserScreenRadius
                lastBrushHexColor = newParent.brushHexColor
                lastBaseWidth = newParent.baseWidth
                lastGeometryAssist = newParent.geometryAssistEnabled
            }

            if highlightsChanged {
                overlayProvider.activeSelection = newParent.activeSelection
                overlayProvider.savedHighlights = newParent.savedHighlights
                overlayProvider.applyHighlights()
                lastActiveSelection = newParent.activeSelection
                lastSavedHighlights = newParent.savedHighlights
            }

            if hoverChanged {
                overlayProvider.hoverLookup = newParent.hoverLookup
                overlayProvider.applyHighlights()
                lastHoverLookup = newParent.hoverLookup
            }

            if isInitialSetup || urlChanged || lastRevisionToken != newParent.revisionToken {
                lastRevisionToken = newParent.revisionToken
                overlayProvider.syncAllVisibleCanvases(forceInvalidate: urlChanged || isInitialSetup || newParent.revisionToken > 0)
            }
            if isInitialSetup || urlChanged || settingsChanged || jumpChanged || zoomChanged || revisionChanged {
                refreshStageVectorInk()
            }

            if highlightsChanged || hoverChanged || isInitialSetup || urlChanged {
                Task { @MainActor [weak self] in
                    self?.emitScreenGeometrySnapshot()
                }
            }
        }

        /// 将 PDFPage 坐标下的当前选区矩形 & 悬停词/词组矩形精准映射至舞台视图屏幕坐标。
        public func emitScreenGeometrySnapshot() {
            guard let pdfView,
                  let doc = pdfView.document,
                  let stageView = stageHostView ?? pdfView.superview else {
                return
            }

            var selRect = CGRect.zero
            if let sel = parent.activeSelection,
               let page = doc.page(at: sel.pageIndex),
               !sel.pageBounds.isEmpty {
                let pageUnion = sel.pageBounds.reduce(CGRect.null) { $0.union($1.cgRect) }
                if !pageUnion.isNull {
                    let rInPDF = pdfView.convert(pageUnion, from: page)
                    selRect = pdfView.convert(rInPDF, to: stageView)
                }
            }

            var hoverPrimary = CGRect.zero
            var hoverWords: [String: CGRect] = [:]
            if let hover = parent.hoverLookup,
               let page = doc.page(at: hover.pageIndex) {
                let pInPDF = pdfView.convert(hover.primaryPageRect, from: page)
                hoverPrimary = pdfView.convert(pInPDF, to: stageView)
                for item in hover.wordItems {
                    let wInPDF = pdfView.convert(item.pageRect, from: page)
                    hoverWords[item.id] = pdfView.convert(wInPDF, to: stageView)
                }
            }

            let next = StageScreenGeometrySnapshot(
                selectionScreenRect: selRect,
                hoverPrimaryScreenRect: hoverPrimary,
                hoverWordScreenRects: hoverWords
            )
            if abs(next.selectionScreenRect.minX - lastEmittedGeometry.selectionScreenRect.minX) > 0.5
                || abs(next.selectionScreenRect.minY - lastEmittedGeometry.selectionScreenRect.minY) > 0.5
                || abs(next.hoverPrimaryScreenRect.minX - lastEmittedGeometry.hoverPrimaryScreenRect.minX) > 0.5
                || abs(next.hoverPrimaryScreenRect.minY - lastEmittedGeometry.hoverPrimaryScreenRect.minY) > 0.5
                || next.hoverWordScreenRects.count != lastEmittedGeometry.hoverWordScreenRects.count
                || next.selectionScreenRect.isEmpty != lastEmittedGeometry.selectionScreenRect.isEmpty
                || next.hoverPrimaryScreenRect.isEmpty != lastEmittedGeometry.hoverPrimaryScreenRect.isEmpty {
                lastEmittedGeometry = next
                let emit = parent.onScreenGeometryChanged
                Task { @MainActor in
                    emit(next)
                }
            }

            // 采集屏幕当前可见页面与裁切视口矩形，驱动“仅屏幕内可见句”预译与内存回收
            var visibleClips: [Int: PDFPageRect] = [:]
            var sigParts: [String] = [loadedURL?.lastPathComponent ?? ""]
            for page in pdfView.visiblePages {
                let idx = doc.index(for: page)
                let pageFrame = pdfView.convert(page.bounds(for: .mediaBox), from: page)
                let visibleInPDF = pageFrame.intersection(pdfView.bounds)
                guard !visibleInPDF.isNull && !visibleInPDF.isEmpty else { continue }
                let pageClip = pdfView.convert(visibleInPDF, to: page)
                visibleClips[idx] = PDFPageRect(pageClip)
                sigParts.append("\(idx):\(Int(pageClip.minY / 24)):\(Int(pageClip.maxY / 24))")
            }
            let viewportSig = sigParts.joined(separator: "|")
            if viewportSig != lastViewportSignature && !visibleClips.isEmpty {
                lastViewportSignature = viewportSig
                let emitViewport = parent.onVisibleViewportChanged
                let snapshot = visibleClips
                Task { @MainActor in
                    emitViewport(snapshot)
                }
            }
        }

        private func applyInitialRestoreState(_ parent: IntegratedPDFWorkspaceView, to pdfView: PDFView) {
            pdfView.autoScales = false
            pendingInitialFit = true
            pendingRestoreZoom = parent.restoreZoomScale
            pendingRestorePage = parent.restorePageIndex
            lastFreePanInsetSize = .zero
            isProgrammaticNavigation = true
            if pdfView.bounds.width > 20 && pdfView.bounds.height > 20 {
                performPendingInitialFitIfReady(on: pdfView)
            }
            Task { @MainActor [weak self, weak pdfView] in
                try? await Task.sleep(nanoseconds: 45_000_000)
                guard let self, let pdfView else { return }
                self.performPendingInitialFitIfReady(on: pdfView)
                try? await Task.sleep(nanoseconds: 140_000_000)
                self.isProgrammaticNavigation = false
                self.overlayProvider.applyZoomScale(pdfView.scaleFactor)
                self.emitScreenGeometrySnapshot()
                self.refreshStageVectorInk()
            }
        }

        func performPendingInitialFitIfReady(on pdfView: PDFView) {
            guard let doc = pdfView.document,
                  pdfView.bounds.width > 20,
                  pdfView.bounds.height > 20 else {
                return
            }
            pdfView.autoScales = false
            if pendingInitialFit {
                pendingInitialFit = false
                let targetScale: CGFloat
                if let savedZoom = pendingRestoreZoom, savedZoom > 0.15 {
                    targetScale = max(pdfView.minScaleFactor, min(pdfView.maxScaleFactor, savedZoom))
                } else {
                    targetScale = max(0.35, min(3.5, pdfView.scaleFactorForSizeToFit))
                }
                pdfView.scaleFactor = targetScale
                pdfView.layoutDocumentView()
                // 首次打开显式定位到目标页（默认第 1 页）顶部，避免 scaleFactor 放大时围绕双页中缝跳到第 2 页
                let targetIdx = max(0, min(doc.pageCount - 1, pendingRestorePage ?? 0))
                if let page = doc.page(at: targetIdx) {
                    let media = page.bounds(for: .mediaBox)
                    pdfView.go(to: PDFDestination(page: page, at: CGPoint(x: media.minX, y: media.maxY)))
                }
                pendingRestoreZoom = nil
                pendingRestorePage = nil
                applyFreePanContentInset(to: pdfView, preservingOffset: true)
                overlayProvider.applyZoomScale(pdfView.scaleFactor)
            } else {
                // 旋转或弹出面板导致的布局变更：严禁重设缩放或跳回居中，仅更新自由拖曳边距并保留当前 contentOffset
                applyFreePanContentInset(to: pdfView, preservingOffset: true)
            }
        }

        private func applyFreePanContentInset(to pdfView: PDFView, preservingOffset: Bool) {
            guard let scrollView = pdfView.subviews.compactMap({ $0 as? UIScrollView }).first else { return }
            let size = pdfView.bounds.size
            guard size.width > 20, size.height > 20 else { return }
            if abs(size.width - lastFreePanInsetSize.width) < 1 && abs(size.height - lastFreePanInsetSize.height) < 1 {
                return
            }
            lastFreePanInsetSize = size
            let savedOffset = scrollView.contentOffset
            let padX = max(220, size.width * 0.65)
            let padY = max(200, size.height * 0.45)
            scrollView.contentInsetAdjustmentBehavior = .never
            scrollView.contentInset = UIEdgeInsets(top: padY, left: padX, bottom: padY, right: padX)
            if preservingOffset {
                scrollView.setContentOffset(savedOffset, animated: false)
            }
        }

        private func configureScrollRouting(pdfView: PDFView, inputPolicy: TouchInputPolicy) {
            guard let scrollView = pdfView.subviews.compactMap({ $0 as? UIScrollView }).first else { return }
            scrollView.panGestureRecognizer.minimumNumberOfTouches = (inputPolicy == .pencilOrFinger) ? 2 : 1
            scrollView.isScrollEnabled = true
            // 仅允许手指滑动滚屏；Apple Pencil 永不误触发滚屏
            scrollView.panGestureRecognizer.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
            if let pinch = scrollView.pinchGestureRecognizer {
                pinch.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
            }
        }

        // MARK: - 跨页直尺贴边 & 无压缩切片处理

        fileprivate func handleCrossPageBegan(touch: UITouch, event: UIEvent) {
            guard let stage = stageHostView ?? pdfView?.superview else { return }
            liveSamples.removeAll()
            lockedRulerEdge = nil
            appendCoalescedStageSamples(from: touch, event: event, in: stage)
            redrawLiveStrokePath()
        }

        fileprivate func handleCrossPageMoved(touch: UITouch, event: UIEvent) {
            guard let stage = stageHostView ?? pdfView?.superview else { return }
            appendCoalescedStageSamples(from: touch, event: event, in: stage)
            redrawLiveStrokePath()
        }

        fileprivate func handleCrossPageEnded(touch: UITouch, event: UIEvent) {
            guard let stage = stageHostView ?? pdfView?.superview else {
                cancelCrossPageStroke()
                return
            }
            appendCoalescedStageSamples(from: touch, event: event, in: stage)
            liveStrokeOverlayLayer?.path = nil
            liveStrokeOverlayLayer?.isHidden = true
            clearExternalLiveStrokes()

            defer {
                liveSamples.removeAll()
                lockedRulerEdge = nil
            }
            guard !liveSamples.isEmpty else { return }

            var builtSlices = buildPageStrokeSlices(from: liveSamples)
            if builtSlices.isEmpty { return }

            if parent.geometryAssistEnabled && builtSlices.count == 1 && builtSlices[0].samples.count >= 2 && !parent.rulerState.isVisible {
                if let snapped = StrokeGeometrySnapper.snapIfRecognizable(samples: builtSlices[0].samples) {
                    builtSlices[0].samples = snapped.samples
                }
            }

            parent.onCommitCrossPageStrokes(builtSlices)
            overlayProvider.syncAllVisibleCanvases(forceInvalidate: true)
            refreshStageVectorInk()
        }

        fileprivate func cancelCrossPageStroke() {
            liveSamples.removeAll()
            lockedRulerEdge = nil
            activeLiveStageSlices.removeAll()
            liveStrokeOverlayLayer?.path = nil
            liveStrokeOverlayLayer?.isHidden = true
            clearExternalLiveStrokes()
            refreshStageVectorInk()
        }

        private func clearExternalLiveStrokes() {
            activeLiveStageSlices.removeAll()
            for idx in activeExternalLivePageIndices {
                overlayProvider.overlayViewIfCreated(forPageIndex: idx)?.pencilCanvasView.setExternalLiveStroke(nil)
            }
            activeExternalLivePageIndices.removeAll()
        }

        public func refreshStageVectorInk() {
            guard let stageInk = stageVectorInkView else { return }
            let useStage = stageInk.isMetalReady && (parent.toolMode != .lasso)
            overlayProvider.delegateRenderingToStage = useStage
            guard useStage else {
                stageInk.requestFrame(hasContent: false)
                return
            }
            guard let pdfView, let doc = pdfView.document else {
                stageInk.requestFrame(hasContent: false)
                return
            }
            let visibleIndices = Set(pdfView.visiblePages.map { doc.index(for: $0) })
            let hasVisibleCommitted = parent.editor.strokes.contains { visibleIndices.contains($0.pageIndex) }
            let hasLive = !activeLiveStageSlices.isEmpty
            stageInk.requestFrame(hasContent: hasVisibleCommitted || hasLive)
        }

        fileprivate func buildViewportRenderEntries() -> [ViewportVectorInkView.RenderStrokeEntry] {
            guard let stage = stageHostView ?? pdfView?.superview,
                  let pdfView,
                  let doc = pdfView.document,
                  parent.toolMode != .lasso else {
                return []
            }
            var pageTransforms: [Int: (scale: CGFloat, converter: (PDFPagePoint) -> CGPoint)] = [:]
            func transform(for pageIndex: Int) -> (scale: CGFloat, converter: (PDFPagePoint) -> CGPoint)? {
                if let cached = pageTransforms[pageIndex] { return cached }
                guard let page = doc.page(at: pageIndex) else { return nil }
                let origin = stage.convert(pdfView.convert(CGPoint.zero, from: page), from: pdfView)
                let ux = stage.convert(pdfView.convert(CGPoint(x: 1, y: 0), from: page), from: pdfView)
                let uy = stage.convert(pdfView.convert(CGPoint(x: 0, y: 1), from: page), from: pdfView)
                let ax = ux.x - origin.x
                let ay = ux.y - origin.y
                let bx = uy.x - origin.x
                let by = uy.y - origin.y
                let scale = max(0.1, hypot(ax, ay))
                let converter: (PDFPagePoint) -> CGPoint = { pt in
                    CGPoint(x: origin.x + ax * pt.x + bx * pt.y, y: origin.y + ay * pt.x + by * pt.y)
                }
                let item = (scale: scale, converter: converter)
                pageTransforms[pageIndex] = item
                return item
            }

            let visibleIndices = Set(pdfView.visiblePages.map { doc.index(for: $0) })
            var out: [ViewportVectorInkView.RenderStrokeEntry] = []
            for stroke in parent.editor.strokes where visibleIndices.contains(stroke.pageIndex) {
                guard let tf = transform(for: stroke.pageIndex) else { continue }
                out.append(
                    ViewportVectorInkView.RenderStrokeEntry(
                        stroke: stroke,
                        isSelected: parent.editor.selectedStrokeIDs.contains(stroke.id),
                        widthScale: tf.scale,
                        pageToView: tf.converter
                    )
                )
            }
            for live in activeLiveStageSlices {
                guard let tf = transform(for: live.pageIndex) else { continue }
                out.append(
                    ViewportVectorInkView.RenderStrokeEntry(
                        stroke: live,
                        isSelected: false,
                        widthScale: tf.scale,
                        pageToView: tf.converter
                    )
                )
            }
            return out
        }

        private func buildPageStrokeSlices(from samples: [StageSample]) -> [StrokeRecord] {
            guard let stage = stageHostView ?? pdfView?.superview,
                  let pdfView,
                  let doc = pdfView.document,
                  !samples.isEmpty else {
                return []
            }

            let brush = parent.toolMode.brushKind ?? .neutralPen
            let hex = PencilCanvasView.resolvedStrokeHex(tool: parent.toolMode, brushHexColor: parent.brushHexColor)
            let alpha: CGFloat = {
                switch parent.toolMode {
                case .highlighter: return 0.34
                case .graphitePencil: return 0.84
                default: return 1.0
                }
            }()

            var pageBuckets: [(pageIndex: Int, samples: [RawTouchSample])] = []

            for sample in samples {
                let ptInPDF = stage.convert(sample.stagePoint, to: pdfView)
                guard let page = pdfView.page(for: ptInPDF, nearest: true) else { continue }
                let pageIndex = doc.index(for: page)
                let pagePt = pdfView.convert(ptInPDF, to: page)
                let raw = RawTouchSample(
                    point: PDFPagePoint(pagePt),
                    timestamp: sample.timestamp,
                    force: sample.force,
                    altitudeAngle: sample.altitude,
                    azimuthAngle: sample.azimuth,
                    rollAngle: sample.roll
                )

                if let lastIdx = pageBuckets.last?.pageIndex, lastIdx == pageIndex {
                    pageBuckets[pageBuckets.count - 1].samples.append(raw)
                } else {
                    if let prevBucket = pageBuckets.last,
                       let prevSample = prevBucket.samples.last,
                       let prevPage = doc.page(at: prevBucket.pageIndex) {
                        let seamOnPrev = pdfView.convert(ptInPDF, to: prevPage)
                        pageBuckets[pageBuckets.count - 1].samples.append(
                            RawTouchSample(
                                point: PDFPagePoint(seamOnPrev),
                                timestamp: sample.timestamp,
                                force: sample.force,
                                altitudeAngle: sample.altitude,
                                azimuthAngle: sample.azimuth,
                                rollAngle: sample.roll
                            )
                        )
                        let prevInPDF = pdfView.convert(prevSample.pagePoint.cgPoint, from: prevPage)
                        let seamOnCur = pdfView.convert(prevInPDF, to: page)
                        pageBuckets.append((
                            pageIndex: pageIndex,
                            samples: [
                                RawTouchSample(
                                    point: PDFPagePoint(seamOnCur),
                                    timestamp: prevSample.timestamp,
                                    force: prevSample.force,
                                    altitudeAngle: prevSample.altitudeAngle,
                                    azimuthAngle: prevSample.azimuthAngle,
                                    rollAngle: prevSample.rollAngle
                                ),
                                raw
                            ]
                        ))
                    } else {
                        pageBuckets.append((pageIndex: pageIndex, samples: [raw]))
                    }
                }
            }

            let groupID = UUID()
            return pageBuckets.map { bucket in
                StrokeRecord(
                    pageIndex: bucket.pageIndex,
                    brush: brush,
                    baseWidth: parent.baseWidth,
                    hexColor: hex,
                    alpha: alpha,
                    samples: bucket.samples,
                    groupID: pageBuckets.count > 1 ? groupID : nil
                )
            }
        }

        private func appendCoalescedStageSamples(from touch: UITouch, event: UIEvent, in view: UIView) {
            let coalesced = event.coalescedTouches(for: touch) ?? [touch]
            for t in coalesced {
                var stagePt = t.preciseLocation(in: view)
                if parent.rulerState.isVisible,
                   let snap = parent.rulerState.snapPencilPoint(stagePt, lockedEdge: lockedRulerEdge) {
                    lockedRulerEdge = snap.railEdge
                    stagePt = snap.snappedPoint
                }
                let normalizedForce: CGFloat = t.maximumPossibleForce > 0
                    ? max(0.05, min(1.0, t.force / t.maximumPossibleForce))
                    : 0.5
                liveSamples.append(StageSample(
                    stagePoint: stagePt,
                    timestamp: t.timestamp,
                    force: normalizedForce,
                    altitude: t.altitudeAngle,
                    azimuth: t.azimuthAngle(in: view),
                    roll: t.rollAngle
                ))
            }
        }

        private func redrawLiveStrokePath() {
            let slices = buildPageStrokeSlices(from: liveSamples)
            if let stageInk = stageVectorInkView, stageInk.isMetalReady, parent.toolMode != .lasso {
                activeLiveStageSlices = slices
                liveStrokeOverlayLayer?.path = nil
                liveStrokeOverlayLayer?.isHidden = true
                stageInk.requestFrame(hasContent: !slices.isEmpty || !parent.editor.strokes.isEmpty)
                return
            }

            var updatedPages = Set<Int>()
            var allRoutedThroughMetal = !slices.isEmpty

            for slice in slices {
                if let overlay = overlayProvider.overlayViewIfCreated(forPageIndex: slice.pageIndex),
                   overlay.pencilCanvasView.isMetalReady {
                    overlay.pencilCanvasView.setExternalLiveStroke(slice, predictedTail: [])
                    updatedPages.insert(slice.pageIndex)
                } else {
                    allRoutedThroughMetal = false
                }
            }

            for oldIdx in activeExternalLivePageIndices where !updatedPages.contains(oldIdx) {
                overlayProvider.overlayViewIfCreated(forPageIndex: oldIdx)?.pencilCanvasView.setExternalLiveStroke(nil)
            }
            activeExternalLivePageIndices = updatedPages

            if allRoutedThroughMetal {
                liveStrokeOverlayLayer?.path = nil
                liveStrokeOverlayLayer?.isHidden = true
                return
            }

            guard let layer = liveStrokeOverlayLayer, liveSamples.count >= 1 else { return }
            let path = UIBezierPath()
            path.move(to: liveSamples[0].stagePoint)
            if liveSamples.count == 2 {
                path.addLine(to: liveSamples[1].stagePoint)
            } else if liveSamples.count > 2 {
                for i in 1..<(liveSamples.count - 1) {
                    let mid = CGPoint(
                        x: (liveSamples[i].stagePoint.x + liveSamples[i + 1].stagePoint.x) * 0.5,
                        y: (liveSamples[i].stagePoint.y + liveSamples[i + 1].stagePoint.y) * 0.5
                    )
                    path.addQuadCurve(to: mid, controlPoint: liveSamples[i].stagePoint)
                }
                path.addLine(to: liveSamples[liveSamples.count - 1].stagePoint)
            }

            let hex = PencilCanvasView.resolvedStrokeHex(tool: parent.toolMode, brushHexColor: parent.brushHexColor)
            let simd = StrokeGeometryBuilder.simdColor(hex: hex, alpha: parent.toolMode == .highlighter ? 0.34 : 0.96)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.isHidden = false
            layer.strokeColor = UIColor(red: CGFloat(simd.x), green: CGFloat(simd.y), blue: CGFloat(simd.z), alpha: CGFloat(simd.w)).cgColor
            layer.lineWidth = parent.toolMode == .highlighter
                ? max(12.0, parent.baseWidth * 4.5)
                : max(1.6, parent.baseWidth * (pdfView?.scaleFactor ?? 1.0))
            layer.lineCap = .round
            layer.lineJoin = .round
            layer.path = path.cgPath
            CATransaction.commit()
        }

        // MARK: - 手指选词（双击 & 长按拖动）

        public func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            if gestureRecognizer === tapRecognizer || gestureRecognizer === doubleTapRecognizer {
                return true
            }
            if gestureRecognizer === longPressRecognizer {
                let viewName = String(describing: type(of: otherGestureRecognizer))
                if viewName.contains("ScrollView") {
                    return false
                }
            }
            return false
        }

        @objc func handleDoubleTap(_ recognizer: UITapGestureRecognizer) {
            selectWordAtGestureLocation(recognizer)
        }

        @objc func handleTap(_ recognizer: UITapGestureRecognizer) {
            parent.onHoverCleared()
            if parent.inputPolicy == .passThroughToReader {
                selectWordAtGestureLocation(recognizer)
                return
            }
            // 在默认书写状态下：单指点按空白处收起当前悬浮译窗/选中操作条
            if parent.activeSelection != nil {
                guard let pdfView else { return }
                let viewPoint = recognizer.location(in: pdfView)
                if let page = pdfView.page(for: viewPoint, nearest: false),
                   let doc = pdfView.document {
                    let pageIdx = doc.index(for: page)
                    let pagePt = PDFPagePoint(pdfView.convert(viewPoint, to: page))
                    parent.onSelectTextAtPoint(pageIdx, pagePt)
                } else {
                    parent.onSelectTextAtPoint(0, PDFPagePoint(x: -9999, y: -9999))
                }
            }
        }

        private func selectWordAtGestureLocation(_ recognizer: UIGestureRecognizer) {
            guard let pdfView, let doc = pdfView.document else { return }
            let viewPoint = recognizer.location(in: pdfView)
            guard let page = pdfView.page(for: viewPoint, nearest: false) else { return }
            let pageIndex = doc.index(for: page)
            let pagePt = pdfView.convert(viewPoint, to: page)
            parent.onSelectTextAtPoint(pageIndex, PDFPagePoint(pagePt))
        }

        @objc func handleLongPressDrag(_ recognizer: UILongPressGestureRecognizer) {
            guard let pdfView, let doc = pdfView.document else { return }
            let viewPoint = recognizer.location(in: pdfView)
            let targetPage = pdfView.page(for: viewPoint, nearest: false)
                ?? dragStart.flatMap { doc.page(at: $0.pageIndex) }
            guard let page = targetPage else {
                if recognizer.state == .ended || recognizer.state == .cancelled || recognizer.state == .failed {
                    pdfView.subviews.compactMap({ $0 as? UIScrollView }).first?.isScrollEnabled = true
                    dragStart = nil
                }
                return
            }
            let pageIndex = doc.index(for: page)
            let pagePt = PDFPagePoint(pdfView.convert(viewPoint, to: page))

            switch recognizer.state {
            case .began:
                pdfView.subviews.compactMap({ $0 as? UIScrollView }).first?.isScrollEnabled = false
                dragStart = (pageIndex, pagePt)
                parent.onSelectTextRangeLive(pageIndex, pagePt, pagePt, false)
            case .changed:
                if let start = dragStart, start.pageIndex == pageIndex {
                    parent.onSelectTextRangeLive(pageIndex, start.point, pagePt, false)
                }
            case .ended:
                pdfView.subviews.compactMap({ $0 as? UIScrollView }).first?.isScrollEnabled = true
                if let start = dragStart, start.pageIndex == pageIndex {
                    parent.onSelectTextRangeLive(pageIndex, start.point, pagePt, true)
                }
                dragStart = nil
            case .cancelled, .failed:
                pdfView.subviews.compactMap({ $0 as? UIScrollView }).first?.isScrollEnabled = true
                dragStart = nil
            default:
                break
            }
        }
    }
}

private final class ArcPalettePassthroughView: UIView {
    var shouldInterceptTouches: () -> Bool = { false }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard shouldInterceptTouches() else { return nil }
        return super.hitTest(point, with: event)
    }
}

/// 统一工作台舞台控制器：
/// - 承接跨页 Pencil 无损矢量墨迹（含直尺磁吸）、双指滚动缩放；
/// - 承接 `UIHoverGestureRecognizer`（悬停单词/词组多窗释义 + 弧盘边缘伸展与离开自动缩回）；
/// - 承接 `UIPencilInteraction`（轻捏时若悬停单词则优先自动朗读；否则唤起/控制双层弧形工具盘）。
@MainActor
public final class WorkspaceStageViewController: UIViewController, UIPencilInteractionDelegate, UIScribbleInteractionDelegate {
    let pdfCoordinator: IntegratedPDFWorkspaceView.Coordinator
    public let pdfView: PDFView
    public let arcController: ArcPaletteController

    var gesturePreferences = PencilGesturePreferences()
    var activeBrushHex: String = "#1B232E"
    var activeBrushWidth: CGFloat = 2.4
    var activeEraserScreenRadius: CGFloat = 18.0
    var activeInputPolicy: TouchInputPolicy = .pencilOnly
    var activeToolMode: WritingToolMode = .neutralPen {
        didSet {
            if oldValue == .eraser && activeToolMode != .eraser {
                hoverNibLayer.isHidden = true
            }
            if activeToolMode == .eraser && oldValue != .eraser {
                pdfCoordinator.parent.onHoverCleared()
            }
        }
    }
    var hasActiveHoverLookup: () -> Bool = { false }

    var onSelectArcSlot: @MainActor (ArcPaletteSlotKind) -> Void
    var onSelectOuterArcSlot: @MainActor (ArcPaletteOuterSlotKind) -> Void
    var onExecutePencilShortcut: @MainActor (PencilShortcutAction, CGPoint?, CGRect) -> Void
    var onTwoFingerUndo: @MainActor () -> Void
    var onThreeFingerRedo: @MainActor () -> Void

    private let passthroughContainer = ArcPalettePassthroughView()
    private let stageVectorInkView = ViewportVectorInkView()
    private var arcHostingController: UIHostingController<ArcToolPaletteOverlayView>?
    private let hoverNibLayer = CAShapeLayer()
    private let liveStrokeLayer = CAShapeLayer()
    private var lastHoverPoint: CGPoint?
    private var openedArcOnCurrentSqueeze = false
    private var isPencilTouchActive = false

    init(
        initialRepresentable: IntegratedPDFWorkspaceView,
        arcController: ArcPaletteController,
        onSelectArcSlot: @escaping @MainActor (ArcPaletteSlotKind) -> Void,
        onSelectOuterArcSlot: @escaping @MainActor (ArcPaletteOuterSlotKind) -> Void = { _ in },
        onExecutePencilShortcut: @escaping @MainActor (PencilShortcutAction, CGPoint?, CGRect) -> Void,
        onTwoFingerUndo: @escaping @MainActor () -> Void,
        onThreeFingerRedo: @escaping @MainActor () -> Void
    ) {
        self.pdfCoordinator = IntegratedPDFWorkspaceView.Coordinator(parent: initialRepresentable)
        self.pdfView = IntegratedPDFWorkspaceView.Coordinator.buildConfiguredPDFView(coordinator: self.pdfCoordinator)
        self.arcController = arcController
        self.onSelectArcSlot = onSelectArcSlot
        self.onSelectOuterArcSlot = onSelectOuterArcSlot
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

        stageVectorInkView.frame = view.bounds
        stageVectorInkView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        stageVectorInkView.frameEntriesProvider = { [weak pdfCoordinator] in
            pdfCoordinator?.buildViewportRenderEntries() ?? []
        }
        view.addSubview(stageVectorInkView)
        pdfCoordinator.stageVectorInkView = stageVectorInkView
        pdfCoordinator.overlayProvider.delegateRenderingToStage = stageVectorInkView.isMetalReady

        liveStrokeLayer.fillColor = UIColor.clear.cgColor
        liveStrokeLayer.strokeColor = UIColor.label.cgColor
        liveStrokeLayer.zPosition = 900
        liveStrokeLayer.isHidden = true
        view.layer.addSublayer(liveStrokeLayer)
        pdfCoordinator.liveStrokeOverlayLayer = liveStrokeLayer
        pdfCoordinator.stageHostView = view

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
            onSelectOuterSlot: { [weak self] outer in
                self?.onSelectOuterArcSlot(outer)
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
        pdfCoordinator.performPendingInitialFitIfReady(on: pdfView)
        pdfCoordinator.emitScreenGeometrySnapshot()
        pdfCoordinator.refreshStageVectorInk()
    }

    private func setupInteractionsAndGestures() {
        let pencilInteraction = UIPencilInteraction()
        pencilInteraction.delegate = self
        view.addInteraction(pencilInteraction)

        let scribble = UIScribbleInteraction(delegate: self)
        view.addInteraction(scribble)

        // 舞台级跨页矢量手写识别器
        let stageStroke = StageCrossPageStrokeGesture()
        stageStroke.isWritingActive = { [weak self] in
            guard let self else { return false }
            if self.arcController.machine.isPresented { return false }
            return self.activeToolMode != .eraser && self.activeToolMode != .lasso && self.activeInputPolicy != .passThroughToReader
        }
        stageStroke.allowDirectTouch = { [weak self] in
            self?.activeInputPolicy == .pencilOrFinger
        }
        stageStroke.onStrokeBegan = { [weak self] touch, event in
            guard let self else { return }
            self.isPencilTouchActive = true
            self.hoverNibLayer.isHidden = true
            self.pdfCoordinator.parent.onHoverCleared()
            self.pdfCoordinator.handleCrossPageBegan(touch: touch, event: event)
        }
        stageStroke.onStrokeMoved = { [weak self] touch, event in
            self?.pdfCoordinator.handleCrossPageMoved(touch: touch, event: event)
        }
        stageStroke.onStrokeEnded = { [weak self] touch, event in
            guard let self else { return }
            self.pdfCoordinator.handleCrossPageEnded(touch: touch, event: event)
            self.isPencilTouchActive = false
        }
        stageStroke.onStrokeCancelled = { [weak self] in
            guard let self else { return }
            self.pdfCoordinator.cancelCrossPageStroke()
            self.isPencilTouchActive = false
        }
        pdfCoordinator.overlayProvider.onEraserCursorChanged = { [weak self] pointInWindow, radius in
            guard let self else { return }
            guard let pointInWindow else {
                self.hoverNibLayer.isHidden = true
                return
            }
            let localPt = self.view.window != nil ? self.view.convert(pointInWindow, from: self.view.window) : pointInWindow
            self.updateEraserRingPreview(at: localPt, radius: radius, isDragging: true)
        }
        pdfCoordinator.overlayProvider.onPencilInteractionBegan = { [weak self] in
            guard let self else { return }
            self.isPencilTouchActive = true
            if self.activeToolMode != .eraser {
                self.hoverNibLayer.isHidden = true
            }
            self.pdfCoordinator.parent.onHoverCleared()
        }
        pdfCoordinator.overlayProvider.onPencilInteractionEnded = { [weak self] in
            self?.isPencilTouchActive = false
        }
        view.addGestureRecognizer(stageStroke)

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
        guard gesturePreferences.enableTwoFingerUndoThreeFingerRedo else { return }
        onTwoFingerUndo()
    }

    @objc private func handleThreeFingerTap() {
        guard gesturePreferences.enableTwoFingerUndoThreeFingerRedo else { return }
        onThreeFingerRedo()
    }

    @objc private func handlePencilHover(_ recognizer: UIHoverGestureRecognizer) {
        let loc = recognizer.location(in: view)
        lastHoverPoint = loc

        switch recognizer.state {
        case .began, .changed:
            if isPencilTouchActive || recognizer.zOffset > 0.62 {
                hoverNibLayer.isHidden = true
                if arcController.machine.isPresented && recognizer.zOffset > 0.62 {
                    arcController.endPencilHover()
                }
                pdfCoordinator.parent.onHoverCleared()
                return
            }
            if arcController.machine.isPresented {
                let locInPalette = view.convert(loc, to: passthroughContainer)
                arcController.handlePencilHover(at: locInPalette, isPencilHover: true)
            } else if activeToolMode != .eraser {
                // 弧盘关闭且非橡皮擦模式时，识别笔尖悬停词汇与搭配，弹出单字双窗或词组多窗
                let ptInPDF = view.convert(loc, to: pdfView)
                if let page = pdfView.page(for: ptInPDF, nearest: false),
                   let doc = pdfView.document {
                    let pageIdx = doc.index(for: page)
                    let pagePt = PDFPagePoint(pdfView.convert(ptInPDF, to: page))
                    pdfCoordinator.parent.onHoverPagePoint(pageIdx, pagePt)
                } else {
                    pdfCoordinator.parent.onHoverCleared()
                }
            } else {
                pdfCoordinator.parent.onHoverCleared()
            }
            if activeToolMode == .eraser {
                updateEraserRingPreview(at: loc, radius: activeEraserScreenRadius, isDragging: false)
            } else if gesturePreferences.enableHoverNibPreview {
                updateHoverNibPreview(
                    at: loc,
                    zOffset: recognizer.zOffset,
                    rollAngle: recognizer.rollAngle
                )
            } else {
                hoverNibLayer.isHidden = true
            }
        case .ended, .cancelled:
            hoverNibLayer.isHidden = true
            if arcController.machine.isPresented {
                arcController.endPencilHover()
            }
            pdfCoordinator.parent.onHoverCleared()
        default:
            break
        }
    }

    private func updateHoverNibPreview(at point: CGPoint, zOffset: CGFloat, rollAngle: CGFloat) {
        let baseR = max(3.5, activeBrushWidth * 1.45)
        let r = baseR + zOffset * 6.0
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
        let tickStart = CGPoint(x: r + cos(rollAngle) * (r * 0.35), y: r + sin(rollAngle) * (r * 0.35))
        let tickEnd = CGPoint(x: r + cos(rollAngle) * r, y: r + sin(rollAngle) * r)
        path.move(to: tickStart)
        path.addLine(to: tickEnd)
        hoverNibLayer.path = path.cgPath
        hoverNibLayer.fillColor = UIColor.clear.cgColor
        hoverNibLayer.lineDashPattern = nil
        hoverNibLayer.lineWidth = 1.25
        hoverNibLayer.strokeColor = uiColor.cgColor
        hoverNibLayer.opacity = Float(max(0.25, 1.0 - zOffset * 0.6))
        CATransaction.commit()
    }

    private func updateEraserRingPreview(at point: CGPoint, radius: CGFloat, isDragging: Bool) {
        let r = max(8.0, radius)
        let accent = UIColor(red: 0.788, green: 0.561, blue: 0.243, alpha: 1.0)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        hoverNibLayer.isHidden = false
        hoverNibLayer.frame = CGRect(x: point.x - r, y: point.y - r, width: r * 2, height: r * 2)
        let path = UIBezierPath(ovalIn: CGRect(origin: .zero, size: CGSize(width: r * 2, height: r * 2)))
        hoverNibLayer.path = path.cgPath
        hoverNibLayer.fillColor = (isDragging ? accent.withAlphaComponent(0.18) : UIColor.white.withAlphaComponent(0.16)).cgColor
        hoverNibLayer.strokeColor = accent.withAlphaComponent(isDragging ? 0.95 : 0.78).cgColor
        hoverNibLayer.lineWidth = isDragging ? 1.8 : 1.35
        hoverNibLayer.lineDashPattern = isDragging ? nil : [4, 3]
        hoverNibLayer.opacity = 1.0
        CATransaction.commit()
    }

    // MARK: - UIPencilInteractionDelegate (轻捏悬停朗读优先 / 弧形工具盘)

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

        // 核心规则：当 Pencil 正在悬停某个识别出的词/词组上方时，按捏优先朗读该词/词组，绝不误开工具盘
        if hasActiveHoverLookup(), resolved == .toggleArcPalette {
            if squeeze.phase == .ended {
                onExecutePencilShortcut(resolved, loc, view.bounds)
            }
            return
        }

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
                } else if arcController.machine.isPresented,
                          holdDuration > 0.34,
                          let outerIdx = arcController.machine.hoveredOuterSlotIndex,
                          ArcPaletteStateMachine.outerSlots.indices.contains(outerIdx) {
                    let chosenOuter = ArcPaletteStateMachine.outerSlots[outerIdx].kind
                    arcController.triggerSelectionFeedback()
                    onSelectOuterArcSlot(chosenOuter)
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

/// 宿主界面直接使用的整合视图（PDF 阅读/跨页无损书写 + Pencil 手势与悬停查词 + 双层弧形工具盘）。
public struct WorkspaceCanvasStageView: UIViewControllerRepresentable {
    public let pdfConfig: IntegratedPDFWorkspaceView
    public let arcController: ArcPaletteController
    public let gesturePreferences: PencilGesturePreferences
    public let hasActiveHoverLookup: @MainActor () -> Bool
    public let onSelectArcSlot: @MainActor (ArcPaletteSlotKind) -> Void
    public let onSelectOuterArcSlot: @MainActor (ArcPaletteOuterSlotKind) -> Void
    public let onExecutePencilShortcut: @MainActor (PencilShortcutAction, CGPoint?, CGRect) -> Void
    public let onTwoFingerUndo: @MainActor () -> Void
    public let onThreeFingerRedo: @MainActor () -> Void
    public let onAttachPDFView: (@MainActor (PDFView) -> Void)?

    public init(
        pdfConfig: IntegratedPDFWorkspaceView,
        arcController: ArcPaletteController,
        gesturePreferences: PencilGesturePreferences,
        hasActiveHoverLookup: @escaping @MainActor () -> Bool = { false },
        onSelectArcSlot: @escaping @MainActor (ArcPaletteSlotKind) -> Void,
        onSelectOuterArcSlot: @escaping @MainActor (ArcPaletteOuterSlotKind) -> Void = { _ in },
        onExecutePencilShortcut: @escaping @MainActor (PencilShortcutAction, CGPoint?, CGRect) -> Void,
        onTwoFingerUndo: @escaping @MainActor () -> Void,
        onThreeFingerRedo: @escaping @MainActor () -> Void,
        onAttachPDFView: (@MainActor (PDFView) -> Void)? = nil
    ) {
        self.pdfConfig = pdfConfig
        self.arcController = arcController
        self.gesturePreferences = gesturePreferences
        self.hasActiveHoverLookup = hasActiveHoverLookup
        self.onSelectArcSlot = onSelectArcSlot
        self.onSelectOuterArcSlot = onSelectOuterArcSlot
        self.onExecutePencilShortcut = onExecutePencilShortcut
        self.onTwoFingerUndo = onTwoFingerUndo
        self.onThreeFingerRedo = onThreeFingerRedo
        self.onAttachPDFView = onAttachPDFView
    }

    public func makeUIViewController(context: Context) -> WorkspaceStageViewController {
        let vc = WorkspaceStageViewController(
            initialRepresentable: pdfConfig,
            arcController: arcController,
            onSelectArcSlot: onSelectArcSlot,
            onSelectOuterArcSlot: onSelectOuterArcSlot,
            onExecutePencilShortcut: onExecutePencilShortcut,
            onTwoFingerUndo: onTwoFingerUndo,
            onThreeFingerRedo: onThreeFingerRedo
        )
        vc.gesturePreferences = gesturePreferences
        vc.activeBrushHex = pdfConfig.brushHexColor
        vc.activeBrushWidth = pdfConfig.baseWidth
        vc.activeEraserScreenRadius = pdfConfig.eraserScreenRadius
        vc.activeInputPolicy = pdfConfig.inputPolicy
        vc.activeToolMode = pdfConfig.toolMode
        vc.hasActiveHoverLookup = hasActiveHoverLookup
        vc.pdfCoordinator.applyUpdate(pdfConfig, pdfView: vc.pdfView, isInitialSetup: true)
        onAttachPDFView?(vc.pdfView)
        return vc
    }

    public func updateUIViewController(_ uiViewController: WorkspaceStageViewController, context: Context) {
        uiViewController.gesturePreferences = gesturePreferences
        uiViewController.activeBrushHex = pdfConfig.brushHexColor
        uiViewController.activeBrushWidth = pdfConfig.baseWidth
        uiViewController.activeEraserScreenRadius = pdfConfig.eraserScreenRadius
        uiViewController.activeInputPolicy = pdfConfig.inputPolicy
        uiViewController.activeToolMode = pdfConfig.toolMode
        uiViewController.hasActiveHoverLookup = hasActiveHoverLookup
        uiViewController.onSelectArcSlot = onSelectArcSlot
        uiViewController.onSelectOuterArcSlot = onSelectOuterArcSlot
        uiViewController.onExecutePencilShortcut = onExecutePencilShortcut
        uiViewController.onTwoFingerUndo = onTwoFingerUndo
        uiViewController.onThreeFingerRedo = onThreeFingerRedo
        uiViewController.pdfCoordinator.applyUpdate(pdfConfig, pdfView: uiViewController.pdfView, isInitialSetup: false)
    }
}
