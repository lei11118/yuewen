import MetalKit
import UIKit
import UIKit.UIGestureRecognizerSubclass

public enum TouchInputPolicy: String, CaseIterable, Identifiable, Sendable {
    case pencilOnly = "pencilOnly"
    case pencilOrFinger = "pencilOrFinger"
    case passThroughToReader = "passThroughToReader"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .pencilOnly: return "Pencil 书写 / 手指翻页选词"
        case .pencilOrFinger: return "允许单指书写 (双指翻页)"
        case .passThroughToReader: return "仅阅读选词"
        }
    }
}

/// 利用 UIGestureRecognizer.allowedTouchTypes 在 UIKit 手势分发阶段稳定分离 Apple Pencil 与手指触控，
/// 彻底规避 hitTest(_:with:) 中 event?.allTouches 为 nil 导致无法书写的问题。
private final class StrokeCaptureGestureRecognizer: UIGestureRecognizer {
    weak var canvas: PencilCanvasView?
    private var trackedTouch: UITouch?

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        cancelsTouchesInView = true
        delaysTouchesBegan = false
        delaysTouchesEnded = false
        requiresExclusiveTouchType = false
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if trackedTouch != nil {
            for t in touches where t !== trackedTouch {
                ignore(t, for: event)
            }
            return
        }
        guard let candidate = canvas?.pickPreferredTouch(from: touches) else {
            state = .failed
            return
        }
        for t in touches where t !== candidate {
            ignore(t, for: event)
        }
        trackedTouch = candidate
        state = .began
        canvas?.handleGestureBegan(touch: candidate, event: event)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let trackedTouch, touches.contains(trackedTouch) else { return }
        state = .changed
        canvas?.handleGestureMoved(touch: trackedTouch, event: event)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let trackedTouch, touches.contains(trackedTouch) else { return }
        canvas?.handleGestureEnded(touch: trackedTouch, event: event)
        self.trackedTouch = nil
        state = .ended
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let trackedTouch, touches.contains(trackedTouch) else { return }
        canvas?.handleGestureCancelled()
        self.trackedTouch = nil
        state = .cancelled
    }

    override func touchesEstimatedPropertiesUpdated(_ touches: Set<UITouch>) {
        canvas?.handleEstimatedPropertiesUpdated(touches)
    }

    override func reset() {
        trackedTouch = nil
        super.reset()
    }

    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool {
        if let tap = preventedGestureRecognizer as? UITapGestureRecognizer,
           tap.numberOfTouchesRequired >= 2 {
            return false
        }
        if let pan = preventedGestureRecognizer as? UIPanGestureRecognizer,
           pan.minimumNumberOfTouches >= 2 {
            return false
        }
        return !(preventedGestureRecognizer is UIPinchGestureRecognizer)
    }

    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool {
        if let pan = preventingGestureRecognizer as? UIPanGestureRecognizer,
           pan.minimumNumberOfTouches >= 2 {
            return true
        }
        if preventingGestureRecognizer is UIPinchGestureRecognizer {
            return true
        }
        return false
    }
}

/// 非 Metal 环境下的轻量级保底绘制层（仅在设备不支持 Metal 时激活）。
private final class FallbackStrokeLayerView: UIView {
    var strokes: [StrokeRecord] = [] { didSet { setNeedsDisplay() } }
    var activeStroke: StrokeRecord? { didSet { setNeedsDisplay() } }
    var pageMediaBounds: CGRect = CGRect(x: 0, y: 0, width: 612, height: 792) { didSet { setNeedsDisplay() } }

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
        guard let ctx = UIGraphicsGetCurrentContext(), bounds.width > 1, bounds.height > 1 else { return }
        let transform = PageCoordinateTransform(pageMediaBounds: pageMediaBounds, overlayBounds: bounds)
        let all = strokes + (activeStroke.map { [$0] } ?? [])
        StrokeCoreGraphicsRenderer.draw(
            strokes: all,
            in: ctx,
            pointConverter: { transform.toOverlayPoint($0).cgPoint }
        )
    }
}

/// UIKit 原始 Pencil 输入采集视图：使用专用手势识别器采集 coalesced / predicted 触点并驱动 120Hz Metal 双层渲染。
public final class PencilCanvasView: UIView {
    public let editor: StrokeEditor
    public let pageIndex: Int
    public var pageMediaBounds: CGRect {
        didSet {
            guard oldValue != pageMediaBounds else { return }
            renderer.pageMediaBounds = pageMediaBounds
            fallbackView?.pageMediaBounds = pageMediaBounds
            scheduleRender()
        }
    }

    public var toolMode: WritingToolMode = .neutralPen
    public var eraserMode: EraserMode = .partial
    public var eraserScreenRadius: CGFloat = 18.0
    public var inputPolicy: TouchInputPolicy = .pencilOnly {
        didSet {
            guard oldValue != inputPolicy else { return }
            applyInputPolicyToGesture()
        }
    }
    public var brushHexColor: String = "#1D3557"
    public var baseStrokeWidth: CGFloat = 2.4
    public var geometryAssistEnabled: Bool = false
    public var onCanvasMutated: (() -> Void)?
    public var onImmediateCanvasRefresh: (() -> Void)?
    public var onEraserCursorChanged: ((CGPoint?, CGFloat) -> Void)?
    public var onInteractionBegan: (() -> Void)?
    public var onInteractionEnded: (() -> Void)?

    public static func resolvedStrokeHex(tool: WritingToolMode, brushHexColor: String) -> String {
        guard tool == .highlighter else { return brushHexColor }
        let clean = brushHexColor.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if clean == "#1B232E" || clean == "#181A1F" || clean == "#1D3557" {
            return "#FACC15"
        }
        return brushHexColor
    }

    public var isRenderingDelegatedToStage: Bool = false {
        didSet {
            guard oldValue != isRenderingDelegatedToStage else { return }
            scheduleRender()
        }
    }

    public func setExternalLiveStroke(_ stroke: StrokeRecord?, predictedTail: [TransientPredictedSample] = []) {
        renderer.activeStroke = stroke
        renderer.predictedTail = predictedTail
        fallbackView?.activeStroke = stroke
        scheduleRender()
    }

    public weak var diagnostics: DiagnosticsTracker? {
        didSet { renderer.diagnostics = diagnostics }
    }

    public var isMetalReady: Bool {
        renderer.isMetalAvailable
    }

    public var isMetalLayerHidden: Bool {
        mtkView.isHidden
    }

    public private(set) var syncInvocationCount: Int = 0
    public private(set) var renderScheduleCount: Int = 0

    public var activeAllowedTouchTypes: [NSNumber] {
        strokeGesture.allowedTouchTypes
    }

    public var isCaptureGestureEnabled: Bool {
        strokeGesture.isEnabled
    }

    private let mtkView: MTKView
    private let renderer: MetalStrokeRenderer
    private let fallbackView: FallbackStrokeLayerView?
    private let strokeGesture = StrokeCaptureGestureRecognizer()
    private var activeStroke: StrokeRecord?
    private var lassoDragLastPoint: PDFPagePoint?
    private var lassoDragTotalDelta: PDFPagePoint = PDFPagePoint(x: 0, y: 0)
    private var isDraggingSelectedStrokes = false
    private var didMutateInCurrentEraseSession = false
    private var recordedSamples: [RawTouchSample] = []
    private var lastLayoutSize: CGSize = .zero
    private var lastRequestedZoomScale: CGFloat = 1.0

    public init(
        pageIndex: Int = 0,
        pageMediaBounds: CGRect = CGRect(x: 0, y: 0, width: 612, height: 792),
        editor: StrokeEditor = StrokeEditor()
    ) {
        self.pageIndex = pageIndex
        self.pageMediaBounds = pageMediaBounds
        self.editor = editor

        let device = MTLCreateSystemDefaultDevice()
        let mtk = MTKView(frame: .zero, device: device)
        mtk.isOpaque = false
        mtk.backgroundColor = .clear
        mtk.clearColor = MTLClearColorMake(0, 0, 0, 0)
        mtk.colorPixelFormat = .bgra8Unorm
        mtk.preferredFramesPerSecond = 120
        // 事件驱动异步刷新：绝不在 layoutSubviews/updateUIView 内同步调用 mtkView.draw()，防止 CAMetalLayer.nextDrawable 阻塞主线程
        mtk.isPaused = true
        mtk.enableSetNeedsDisplay = true
        mtk.isHidden = true
        mtk.isUserInteractionEnabled = false
        if let metalLayer = mtk.layer as? CAMetalLayer {
            metalLayer.isOpaque = false
            metalLayer.presentsWithTransaction = false
        }

        self.mtkView = mtk
        let strokeRenderer = MetalStrokeRenderer(mtkView: mtk)
        strokeRenderer.pageIndex = pageIndex
        strokeRenderer.pageMediaBounds = pageMediaBounds
        self.renderer = strokeRenderer
        let fb = strokeRenderer.isMetalAvailable ? nil : FallbackStrokeLayerView(frame: .zero)
        fb?.isHidden = true
        self.fallbackView = fb

        super.init(frame: .zero)

        isOpaque = false
        backgroundColor = .clear
        isMultipleTouchEnabled = true

        mtk.delegate = renderer
        mtk.translatesAutoresizingMaskIntoConstraints = false
        addSubview(mtk)
        NSLayoutConstraint.activate([
            mtk.leadingAnchor.constraint(equalTo: leadingAnchor),
            mtk.trailingAnchor.constraint(equalTo: trailingAnchor),
            mtk.topAnchor.constraint(equalTo: topAnchor),
            mtk.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])

        if let fallbackView {
            fallbackView.pageMediaBounds = pageMediaBounds
            fallbackView.translatesAutoresizingMaskIntoConstraints = false
            addSubview(fallbackView)
            NSLayoutConstraint.activate([
                fallbackView.leadingAnchor.constraint(equalTo: leadingAnchor),
                fallbackView.trailingAnchor.constraint(equalTo: trailingAnchor),
                fallbackView.topAnchor.constraint(equalTo: topAnchor),
                fallbackView.bottomAnchor.constraint(equalTo: bottomAnchor)
            ])
        }

        strokeGesture.canvas = self
        addGestureRecognizer(strokeGesture)
        applyInputPolicyToGesture()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else { return }
        updateRenderZoomScale(lastRequestedZoomScale)
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size.width > 1, bounds.size.height > 1 else { return }
        if bounds.size != lastLayoutSize {
            lastLayoutSize = bounds.size
            renderer.invalidateCommittedCache()
            scheduleRender()
        }
    }

    public override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard inputPolicy != .passThroughToReader else { return nil }
        return super.hitTest(point, with: event)
    }

    public func updateRenderZoomScale(_ zoomScale: CGFloat) {
        lastRequestedZoomScale = max(1.0, zoomScale)
        let baseScale = window?.windowScene?.screen.scale ?? traitCollection.displayScale
        let resolvedBase = max(1.0, baseScale)
        let maxDim: CGFloat = 6144
        let pageMaxEdge = max(1.0, max(pageMediaBounds.width, pageMediaBounds.height))
        let safeScaleCap = max(resolvedBase, maxDim / pageMaxEdge)
        let targetScale = min(safeScaleCap, max(resolvedBase, resolvedBase * lastRequestedZoomScale))
        if abs(mtkView.contentScaleFactor - targetScale) > 0.1 {
            mtkView.contentScaleFactor = targetScale
            if let metalLayer = mtkView.layer as? CAMetalLayer {
                metalLayer.contentsScale = targetScale
            }
            renderer.invalidateCommittedCache()
            scheduleRender()
        }
    }

    public func syncFromEditor(forceInvalidate: Bool = false) {
        let pageStrokes = editor.strokes.filter { $0.pageIndex == pageIndex }
        let selectedIDs = editor.selectedStrokeIDs
        let contentChanged = (renderer.committedStrokes != pageStrokes) || (renderer.selectedStrokeIDs != selectedIDs)
        guard contentChanged || forceInvalidate else { return }

        syncInvocationCount += 1
        if contentChanged {
            renderer.committedStrokes = pageStrokes
            renderer.selectedStrokeIDs = selectedIDs
            fallbackView?.strokes = pageStrokes
        }
        renderer.invalidateCommittedCache()
        scheduleRender()
    }

    public func releaseOffscreenCache() {
        renderer.releaseOffscreenResources()
        if renderer.committedStrokes.isEmpty && activeStroke == nil && renderer.lassoOverlayPoints.isEmpty {
            mtkView.isHidden = true
        }
    }

    public func replayFixture(_ fixture: StrokeRecordingFixture) {
        let confirmed = fixture.toConfirmedSamples()
        let stroke = StrokeRecord(
            pageIndex: pageIndex,
            brush: fixture.brush,
            baseWidth: fixture.baseWidth,
            hexColor: fixture.hexColor,
            alpha: fixture.brush == .highlighter ? 0.34 : 1.0,
            samples: confirmed
        )
        editor.addStroke(stroke)
        syncFromEditor(forceInvalidate: true)
        onCanvasMutated?()
    }

    public func exportRecentRecordingSamples() -> [RawTouchSample] {
        recordedSamples
    }

    // MARK: - Gesture Callbacks

    fileprivate func pickPreferredTouch(from touches: Set<UITouch>) -> UITouch? {
        switch inputPolicy {
        case .passThroughToReader:
            return nil
        case .pencilOnly:
            return touches.first { $0.type == .pencil }
        case .pencilOrFinger:
            return touches.first { $0.type == .pencil } ?? touches.first
        }
    }

    fileprivate func handleGestureBegan(touch: UITouch, event: UIEvent) {
        onInteractionBegan?()
        let pagePoint = convertTouchToPagePoint(touch)

        switch toolMode {
        case .neutralPen, .fountainPen, .brushPen, .graphitePencil, .highlighter:
            let brush = toolMode.brushKind ?? .neutralPen
            let colorHex = Self.resolvedStrokeHex(tool: toolMode, brushHexColor: brushHexColor)
            let alpha: CGFloat
            switch toolMode {
            case .highlighter: alpha = 0.34
            case .graphitePencil: alpha = 0.84
            default: alpha = 1.0
            }

            let initialSamples = extractCoalescedSamples(touch: touch, event: event)
            recordedSamples = initialSamples

            activeStroke = StrokeRecord(
                pageIndex: pageIndex,
                brush: brush,
                baseWidth: baseStrokeWidth,
                hexColor: colorHex,
                alpha: alpha,
                samples: initialSamples
            )
            renderer.activeStroke = activeStroke
            renderer.predictedTail = extractPredictedSamples(touch: touch, event: event)
            fallbackView?.activeStroke = activeStroke
            scheduleRender()

        case .eraser:
            editor.beginEraseSession()
            let rPage = currentEraserPageRadius()
            didMutateInCurrentEraseSession = false
            emitEraserCursor(for: touch)
            if performErase(at: pagePoint, radius: rPage) {
                didMutateInCurrentEraseSession = true
                syncFromEditor(forceInvalidate: true)
                onImmediateCanvasRefresh?()
            }

        case .lasso:
            if !editor.selectedStrokeIDs.isEmpty && isPointInsideSelectedBounds(pagePoint) {
                isDraggingSelectedStrokes = true
                lassoDragLastPoint = pagePoint
                lassoDragTotalDelta = PDFPagePoint(x: 0, y: 0)
            } else {
                isDraggingSelectedStrokes = false
                editor.beginLasso(at: pagePoint)
                updateLassoOverlay()
            }
        }
    }

    fileprivate func handleGestureMoved(touch: UITouch, event: UIEvent) {
        let pagePoint = convertTouchToPagePoint(touch)

        switch toolMode {
        case .neutralPen, .fountainPen, .brushPen, .graphitePencil, .highlighter:
            guard var stroke = activeStroke else { return }
            let newSamples = extractCoalescedSamples(touch: touch, event: event)
            stroke.samples.append(contentsOf: newSamples)
            recordedSamples.append(contentsOf: newSamples)
            activeStroke = stroke
            renderer.activeStroke = stroke
            renderer.predictedTail = extractPredictedSamples(touch: touch, event: event)
            fallbackView?.activeStroke = stroke
            scheduleRender()

        case .eraser:
            let rPage = currentEraserPageRadius()
            emitEraserCursor(for: touch)
            let coalesced = event.coalescedTouches(for: touch) ?? [touch]
            var erasedAny = false
            for sampleTouch in coalesced {
                let pt = convertTouchToPagePoint(sampleTouch)
                if performErase(at: pt, radius: rPage) {
                    erasedAny = true
                }
            }
            if erasedAny {
                didMutateInCurrentEraseSession = true
                syncFromEditor(forceInvalidate: true)
                onImmediateCanvasRefresh?()
            }

        case .lasso:
            if isDraggingSelectedStrokes, let last = lassoDragLastPoint {
                let delta = PDFPagePoint(x: pagePoint.x - last.x, y: pagePoint.y - last.y)
                lassoDragLastPoint = pagePoint
                lassoDragTotalDelta.x += delta.x
                lassoDragTotalDelta.y += delta.y
                editor.translateSelectedStrokes(by: delta, recordUndo: false)
                syncFromEditor(forceInvalidate: true)
            } else {
                editor.appendLassoPoint(pagePoint)
                updateLassoOverlay()
            }
        }
    }

    fileprivate func handleGestureEnded(touch: UITouch, event: UIEvent) {
        defer {
            renderer.predictedTail = []
            renderer.activeStroke = nil
            fallbackView?.activeStroke = nil
            activeStroke = nil
            scheduleRender()
            renderer.flushDiagnostics()
            onInteractionEnded?()
        }

        switch toolMode {
        case .neutralPen, .fountainPen, .brushPen, .graphitePencil, .highlighter:
            guard var stroke = activeStroke else { return }
            let finalSamples = extractCoalescedSamples(touch: touch, event: event)
            stroke.samples.append(contentsOf: finalSamples)
            recordedSamples.append(contentsOf: finalSamples)
            if geometryAssistEnabled, let snapped = StrokeGeometrySnapper.snapIfRecognizable(samples: stroke.samples, requireEndHold: true) {
                stroke.samples = snapped.samples
            }
            editor.addStroke(stroke)
            syncFromEditor(forceInvalidate: true)
            onCanvasMutated?()

        case .eraser:
            onEraserCursorChanged?(nil, eraserScreenRadius)
            editor.commitEraseSession()
            if didMutateInCurrentEraseSession {
                didMutateInCurrentEraseSession = false
                syncFromEditor(forceInvalidate: true)
                onImmediateCanvasRefresh?()
                onCanvasMutated?()
            }

        case .lasso:
            if isDraggingSelectedStrokes {
                editor.commitMoveUndo(totalDelta: lassoDragTotalDelta)
                isDraggingSelectedStrokes = false
                lassoDragLastPoint = nil
                onCanvasMutated?()
            } else {
                editor.finishLassoSelection(pageIndex: pageIndex)
                renderer.lassoOverlayPoints = []
                syncFromEditor(forceInvalidate: true)
            }
        }
    }

    fileprivate func handleGestureCancelled() {
        activeStroke = nil
        renderer.activeStroke = nil
        renderer.predictedTail = []
        renderer.lassoOverlayPoints = []
        fallbackView?.activeStroke = nil
        isDraggingSelectedStrokes = false
        if toolMode == .eraser {
            onEraserCursorChanged?(nil, eraserScreenRadius)
            editor.commitEraseSession()
            if didMutateInCurrentEraseSession {
                didMutateInCurrentEraseSession = false
                syncFromEditor(forceInvalidate: true)
                onImmediateCanvasRefresh?()
                onCanvasMutated?()
            }
        }
        scheduleRender()
        renderer.flushDiagnostics()
        onInteractionEnded?()
    }

    fileprivate func handleEstimatedPropertiesUpdated(_ touches: Set<UITouch>) {
        for touch in touches {
            guard let estIdx = touch.estimationUpdateIndex?.intValue else { continue }
            let updatedForce = normalizedForce(for: touch)
            if var active = activeStroke {
                for i in active.samples.indices where active.samples[i].estimationUpdateIndex == estIdx {
                    active.samples[i].force = updatedForce
                    active.samples[i].altitudeAngle = touch.altitudeAngle
                    active.samples[i].azimuthAngle = touch.azimuthAngle(in: self)
                    active.samples[i].rollAngle = touch.rollAngle
                }
                activeStroke = active
                renderer.activeStroke = active
            }
        }
    }

    // MARK: - Private Helpers

    private func applyInputPolicyToGesture() {
        switch inputPolicy {
        case .passThroughToReader:
            strokeGesture.isEnabled = false
            strokeGesture.allowedTouchTypes = []
        case .pencilOnly:
            strokeGesture.isEnabled = true
            strokeGesture.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.pencil.rawValue)]
        case .pencilOrFinger:
            strokeGesture.isEnabled = true
            strokeGesture.allowedTouchTypes = [
                NSNumber(value: UITouch.TouchType.pencil.rawValue),
                NSNumber(value: UITouch.TouchType.direct.rawValue)
            ]
        }
    }

    private func currentTransform() -> PageCoordinateTransform {
        PageCoordinateTransform(pageMediaBounds: pageMediaBounds, overlayBounds: bounds)
    }

    private func currentEraserPageRadius() -> CGFloat {
        let viewToPageScale = pageMediaBounds.width / max(1.0, bounds.width)
        return max(3.0, eraserScreenRadius * viewToPageScale)
    }

    private func performErase(at pagePoint: PDFPagePoint, radius: CGFloat) -> Bool {
        switch eraserMode {
        case .partial:
            return editor.erasePartialStrokes(near: pagePoint, pageIndex: pageIndex, radius: radius)
        case .wholeStroke:
            return editor.eraseStrokes(near: pagePoint, pageIndex: pageIndex, radius: radius)
        }
    }

    private func emitEraserCursor(for touch: UITouch) {
        let locInSelf = touch.preciseLocation(in: self)
        let locInWindow = convert(locInSelf, to: window)
        let targetPt = window != nil ? locInWindow : locInSelf
        onEraserCursorChanged?(targetPt, eraserScreenRadius)
    }

    private func convertTouchToPagePoint(_ touch: UITouch) -> PDFPagePoint {
        let loc = touch.preciseLocation(in: self)
        return currentTransform().toPagePoint(OverlayViewPoint(loc))
    }

    private func extractCoalescedSamples(touch: UITouch, event: UIEvent) -> [RawTouchSample] {
        let coalesced = event.coalescedTouches(for: touch) ?? [touch]
        let transform = currentTransform()
        return coalesced.map { item in
            let loc = item.preciseLocation(in: self)
            let pagePt = transform.toPagePoint(OverlayViewPoint(loc))
            return RawTouchSample(
                point: pagePt,
                timestamp: item.timestamp,
                force: normalizedForce(for: item),
                altitudeAngle: item.altitudeAngle,
                azimuthAngle: item.azimuthAngle(in: self),
                rollAngle: item.rollAngle,
                estimationUpdateIndex: item.estimationUpdateIndex?.intValue
            )
        }
    }

    private func extractPredictedSamples(touch: UITouch, event: UIEvent) -> [TransientPredictedSample] {
        guard let predicted = event.predictedTouches(for: touch), !predicted.isEmpty else {
            return []
        }
        let transform = currentTransform()
        return predicted.map { item in
            let loc = item.preciseLocation(in: self)
            let pagePt = transform.toPagePoint(OverlayViewPoint(loc))
            return TransientPredictedSample(
                point: pagePt,
                force: normalizedForce(for: item),
                altitudeAngle: item.altitudeAngle,
                azimuthAngle: item.azimuthAngle(in: self),
                rollAngle: item.rollAngle
            )
        }
    }

    private func normalizedForce(for touch: UITouch) -> CGFloat {
        guard touch.maximumPossibleForce > 0 else { return 0.5 }
        return max(0.05, min(1.0, touch.force / touch.maximumPossibleForce))
    }

    private func updateLassoOverlay() {
        let transform = currentTransform()
        renderer.lassoOverlayPoints = editor.lassoPolygon.map { transform.toOverlayPoint($0).cgPoint }
        scheduleRender()
    }

    private func isPointInsideSelectedBounds(_ pagePoint: PDFPagePoint) -> Bool {
        editor.strokes.contains { stroke in
            editor.selectedStrokeIDs.contains(stroke.id) && stroke.boundingRect.cgRect.insetBy(dx: -16, dy: -16).contains(pagePoint.cgPoint)
        }
    }

    private func scheduleRender() {
        if isRenderingDelegatedToStage {
            mtkView.isHidden = true
            renderer.releaseOffscreenResources()
            fallbackView?.isHidden = true
            return
        }

        let hasContent = !renderer.committedStrokes.isEmpty
            || activeStroke != nil
            || !renderer.predictedTail.isEmpty
            || !renderer.lassoOverlayPoints.isEmpty

        if !hasContent {
            mtkView.isHidden = true
            renderer.releaseOffscreenResources()
            fallbackView?.isHidden = true
            return
        }

        if renderer.isMetalAvailable {
            mtkView.isHidden = false
            fallbackView?.isHidden = true
            guard bounds.width > 1, bounds.height > 1 else { return }
            renderScheduleCount += 1
            mtkView.setNeedsDisplay()
        } else {
            mtkView.isHidden = true
            fallbackView?.isHidden = false
            renderScheduleCount += 1
            fallbackView?.setNeedsDisplay()
        }
    }
}
