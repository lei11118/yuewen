import MetalKit
import UIKit

public enum TouchInputPolicy: String, CaseIterable, Identifiable, Sendable {
    case pencilOnly = "pencilOnly"
    case pencilOrFinger = "pencilOrFinger"
    case passThroughToReader = "passThroughToReader"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .pencilOnly: return "笔写 / 手滑选词"
        case .pencilOrFinger: return "允许手指书写"
        case .passThroughToReader: return "仅阅读选词"
        }
    }
}

/// UIKit 原始 Pencil 输入采集视图：采集 coalesced / predicted 触点、处理估算属性更新，并驱动 Metal 双层绘制。
public final class PencilCanvasView: UIView {
    public let editor: StrokeEditor
    public let pageIndex: Int
    public var pageMediaBounds: CGRect {
        didSet {
            renderer.pageMediaBounds = pageMediaBounds
            requestRedraw()
        }
    }

    public var toolMode: WritingToolMode = .neutralPen
    public var inputPolicy: TouchInputPolicy = .pencilOnly
    public var brushHexColor: String = "#1E293B"
    public var baseStrokeWidth: CGFloat = 2.4
    public var onCanvasMutated: (() -> Void)?

    public weak var diagnostics: DiagnosticsTracker? {
        didSet { renderer.diagnostics = diagnostics }
    }

    private let mtkView: MTKView
    private let renderer: MetalStrokeRenderer
    private var activeStroke: StrokeRecord?
    private var activeTouch: UITouch?
    private var lassoDragLastPoint: PDFPagePoint?
    private var lassoDragTotalDelta: PDFPagePoint = PDFPagePoint(x: 0, y: 0)
    private var isDraggingSelectedStrokes = false
    private var recordedSamples: [RawTouchSample] = []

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
        mtk.isPaused = true
        mtk.enableSetNeedsDisplay = true
        mtk.isUserInteractionEnabled = false
        if let metalLayer = mtk.layer as? CAMetalLayer {
            metalLayer.isOpaque = false
            metalLayer.presentsWithTransaction = false
        }

        self.mtkView = mtk
        self.renderer = MetalStrokeRenderer(mtkView: mtk)
        self.renderer.pageMediaBounds = pageMediaBounds

        super.init(frame: .zero)

        isOpaque = false
        backgroundColor = .clear
        isMultipleTouchEnabled = false

        mtk.delegate = renderer
        mtk.translatesAutoresizingMaskIntoConstraints = false
        addSubview(mtk)
        NSLayoutConstraint.activate([
            mtk.leadingAnchor.constraint(equalTo: leadingAnchor),
            mtk.trailingAnchor.constraint(equalTo: trailingAnchor),
            mtk.topAnchor.constraint(equalTo: topAnchor),
            mtk.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        syncFromEditor(invalidateCache: true)
    }

    public override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard self.point(inside: point, with: event) else { return nil }
        switch inputPolicy {
        case .passThroughToReader:
            return nil
        case .pencilOrFinger:
            return self
        case .pencilOnly:
            if let touches = event?.allTouches, !touches.isEmpty {
                let hasPencil = touches.contains { $0.type == .pencil }
                return hasPencil ? self : nil
            }
            return nil
        }
    }

    public func syncFromEditor(invalidateCache: Bool = true) {
        renderer.committedStrokes = editor.strokes.filter { $0.pageIndex == pageIndex }
        renderer.selectedStrokeIDs = editor.selectedStrokeIDs
        if invalidateCache {
            renderer.invalidateCommittedCache()
        }
        diagnostics?.updateStrokeStats(strokes: editor.strokes.count, samples: editor.totalSampleCount)
        requestRedraw()
    }

    /// 按录制样本执行确定性回放，用于真机帧耗时基准与对比测试（第 11.12 节）。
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
        syncFromEditor(invalidateCache: true)
        onCanvasMutated?()
    }

    public func exportRecentRecordingSamples() -> [RawTouchSample] {
        recordedSamples
    }

    // MARK: - Touch Handling

    public override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = acceptedTouch(from: touches) else { return }
        activeTouch = touch
        let pagePoint = convertTouchToPagePoint(touch)

        switch toolMode {
        case .neutralPen, .highlighter:
            let brush: StrokeBrushKind = toolMode == .highlighter ? .highlighter : .neutralPen
            let colorHex = toolMode == .highlighter ? "#FACC15" : brushHexColor
            let alpha: CGFloat = toolMode == .highlighter ? 0.34 : 1.0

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
            requestRedraw()

        case .eraser:
            if editor.eraseStrokes(near: pagePoint, radius: 14.0) {
                syncFromEditor(invalidateCache: true)
                onCanvasMutated?()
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

    public override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = activeTouch, touches.contains(touch) else { return }
        let pagePoint = convertTouchToPagePoint(touch)

        switch toolMode {
        case .neutralPen, .highlighter:
            guard var stroke = activeStroke else { return }
            let newSamples = extractCoalescedSamples(touch: touch, event: event)
            stroke.samples.append(contentsOf: newSamples)
            recordedSamples.append(contentsOf: newSamples)
            activeStroke = stroke
            renderer.activeStroke = stroke
            renderer.predictedTail = extractPredictedSamples(touch: touch, event: event)
            requestRedraw()

        case .eraser:
            if editor.eraseStrokes(near: pagePoint, radius: 14.0) {
                syncFromEditor(invalidateCache: true)
                onCanvasMutated?()
            }

        case .lasso:
            if isDraggingSelectedStrokes, let last = lassoDragLastPoint {
                let delta = PDFPagePoint(x: pagePoint.x - last.x, y: pagePoint.y - last.y)
                lassoDragLastPoint = pagePoint
                lassoDragTotalDelta.x += delta.x
                lassoDragTotalDelta.y += delta.y
                editor.translateSelectedStrokes(by: delta, recordUndo: false)
                syncFromEditor(invalidateCache: true)
            } else {
                editor.appendLassoPoint(pagePoint)
                updateLassoOverlay()
            }
        }
    }

    public override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = activeTouch, touches.contains(touch) else { return }
        defer {
            activeTouch = nil
            renderer.predictedTail = []
            renderer.activeStroke = nil
            activeStroke = nil
        }

        switch toolMode {
        case .neutralPen, .highlighter:
            guard var stroke = activeStroke else { return }
            let finalSamples = extractCoalescedSamples(touch: touch, event: event)
            stroke.samples.append(contentsOf: finalSamples)
            recordedSamples.append(contentsOf: finalSamples)
            editor.addStroke(stroke)
            syncFromEditor(invalidateCache: true)
            onCanvasMutated?()

        case .eraser:
            break

        case .lasso:
            if isDraggingSelectedStrokes {
                editor.commitMoveUndo(totalDelta: lassoDragTotalDelta)
                isDraggingSelectedStrokes = false
                lassoDragLastPoint = nil
                onCanvasMutated?()
            } else {
                editor.finishLassoSelection()
                renderer.lassoOverlayPoints = []
                syncFromEditor(invalidateCache: true)
            }
        }
    }

    public override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        activeTouch = nil
        activeStroke = nil
        renderer.activeStroke = nil
        renderer.predictedTail = []
        renderer.lassoOverlayPoints = []
        isDraggingSelectedStrokes = false
        requestRedraw()
    }

    public override func touchesEstimatedPropertiesUpdated(_ touches: Set<UITouch>) {
        // 回填系统修正后的压力/倾角，提升线条粗细渐变真实度
        for touch in touches {
            guard let estIdx = touch.estimationUpdateIndex?.intValue else { continue }
            let updatedForce = normalizedForce(for: touch)
            if var active = activeStroke {
                for i in active.samples.indices where active.samples[i].estimationUpdateIndex == estIdx {
                    active.samples[i].force = updatedForce
                    active.samples[i].altitudeAngle = touch.altitudeAngle
                    active.samples[i].azimuthAngle = touch.azimuthAngle(in: self)
                }
                activeStroke = active
                renderer.activeStroke = active
            }
        }
        requestRedraw()
    }

    // MARK: - Helpers

    private func acceptedTouch(from touches: Set<UITouch>) -> UITouch? {
        switch inputPolicy {
        case .passThroughToReader:
            return nil
        case .pencilOnly:
            return touches.first { $0.type == .pencil }
        case .pencilOrFinger:
            return touches.first { $0.type == .pencil } ?? touches.first
        }
    }

    private func currentTransform() -> PageCoordinateTransform {
        PageCoordinateTransform(pageMediaBounds: pageMediaBounds, overlayBounds: bounds)
    }

    private func convertTouchToPagePoint(_ touch: UITouch) -> PDFPagePoint {
        let loc = touch.preciseLocation(in: self)
        return currentTransform().toPagePoint(OverlayViewPoint(loc))
    }

    private func extractCoalescedSamples(touch: UITouch, event: UIEvent?) -> [RawTouchSample] {
        let coalesced = event?.coalescedTouches(for: touch) ?? [touch]
        let transform = currentTransform()
        return coalesced.map { item in
            let loc = item.preciseLocation(in: self)
            let pagePt = transform.toPagePoint(OverlayViewPoint(loc))
            let roll: CGFloat
            if #available(iOS 17.5, *) {
                roll = item.rollAngle
            } else {
                roll = 0
            }
            return RawTouchSample(
                point: pagePt,
                timestamp: item.timestamp,
                force: normalizedForce(for: item),
                altitudeAngle: item.altitudeAngle,
                azimuthAngle: item.azimuthAngle(in: self),
                rollAngle: roll,
                estimationUpdateIndex: item.estimationUpdateIndex?.intValue
            )
        }
    }

    private func extractPredictedSamples(touch: UITouch, event: UIEvent?) -> [TransientPredictedSample] {
        guard let predicted = event?.predictedTouches(for: touch), !predicted.isEmpty else {
            return []
        }
        let transform = currentTransform()
        return predicted.map { item in
            let loc = item.preciseLocation(in: self)
            let pagePt = transform.toPagePoint(OverlayViewPoint(loc))
            return TransientPredictedSample(point: pagePt, force: normalizedForce(for: item))
        }
    }

    private func normalizedForce(for touch: UITouch) -> CGFloat {
        guard touch.maximumPossibleForce > 0 else { return 0.5 }
        return max(0.05, min(1.0, touch.force / touch.maximumPossibleForce))
    }

    private func updateLassoOverlay() {
        let transform = currentTransform()
        renderer.lassoOverlayPoints = editor.lassoPolygon.map { transform.toOverlayPoint($0).cgPoint }
        requestRedraw()
    }

    private func isPointInsideSelectedBounds(_ pagePoint: PDFPagePoint) -> Bool {
        editor.strokes.contains { stroke in
            editor.selectedStrokeIDs.contains(stroke.id) && stroke.boundingRect.cgRect.insetBy(dx: -16, dy: -16).contains(pagePoint.cgPoint)
        }
    }

    private func requestRedraw() {
        mtkView.setNeedsDisplay()
    }
}
