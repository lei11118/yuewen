import PDFKit
import SwiftUI
import UIKit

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
/// - 承接 `UIPencilInteraction`（轻捏时若悬停单词则优先自动朗读；否则唤起/控制双层弧形工具盘）；
/// - 承接 Zero-UI 右侧边缘内滑呼出控制抽屉及落笔自动收敛。
@MainActor
public final class WorkspaceStageViewController: UIViewController, UIPencilInteractionDelegate, UIScribbleInteractionDelegate, UIGestureRecognizerDelegate {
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
    var onRightEdgeSwipeReveal: @MainActor () -> Void
    var onWritingStrokeBegan: @MainActor () -> Void

    private let passthroughContainer = ArcPalettePassthroughView()
    private let stageVectorInkView = ViewportVectorInkView()
    private var arcHostingController: UIHostingController<ArcToolPaletteOverlayView>?
    private let hoverNibLayer = CAShapeLayer()
    private let liveStrokeLayer = CAShapeLayer()
    private var lastHoverPoint: CGPoint?
    private var openedArcOnCurrentSqueeze = false
    private var isPencilTouchActive = false
    private weak var rightEdgePanRecognizer: UIScreenEdgePanGestureRecognizer?
    private weak var rightBezelFallbackPanRecognizer: UIPanGestureRecognizer?

    init(
        initialRepresentable: IntegratedPDFWorkspaceView,
        arcController: ArcPaletteController,
        onSelectArcSlot: @escaping @MainActor (ArcPaletteSlotKind) -> Void,
        onSelectOuterArcSlot: @escaping @MainActor (ArcPaletteOuterSlotKind) -> Void = { _ in },
        onExecutePencilShortcut: @escaping @MainActor (PencilShortcutAction, CGPoint?, CGRect) -> Void,
        onTwoFingerUndo: @escaping @MainActor () -> Void,
        onThreeFingerRedo: @escaping @MainActor () -> Void,
        onRightEdgeSwipeReveal: @escaping @MainActor () -> Void = {},
        onWritingStrokeBegan: @escaping @MainActor () -> Void = {}
    ) {
        self.pdfCoordinator = IntegratedPDFWorkspaceView.Coordinator(parent: initialRepresentable)
        self.pdfView = IntegratedPDFWorkspaceView.Coordinator.buildConfiguredPDFView(coordinator: self.pdfCoordinator)
        self.arcController = arcController
        self.onSelectArcSlot = onSelectArcSlot
        self.onSelectOuterArcSlot = onSelectOuterArcSlot
        self.onExecutePencilShortcut = onExecutePencilShortcut
        self.onTwoFingerUndo = onTwoFingerUndo
        self.onThreeFingerRedo = onThreeFingerRedo
        self.onRightEdgeSwipeReveal = onRightEdgeSwipeReveal
        self.onWritingStrokeBegan = onWritingStrokeBegan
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
        stageVectorInkView.pageSnapshotsProvider = { [weak pdfCoordinator] in
            pdfCoordinator?.buildViewportPageSnapshots() ?? []
        }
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

    public override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        stageVectorInkView.requestFrame(hasContent: false)
        stageVectorInkView.releaseDrawables()
    }

    private func setupInteractionsAndGestures() {
        let pencilInteraction = UIPencilInteraction()
        pencilInteraction.delegate = self
        view.addInteraction(pencilInteraction)

        let scribble = UIScribbleInteraction(delegate: self)
        view.addInteraction(scribble)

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
            self.onWritingStrokeBegan()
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
            self.onWritingStrokeBegan()
        }
        pdfCoordinator.overlayProvider.onPencilInteractionEnded = { [weak self] in
            self?.isPencilTouchActive = false
        }
        view.addGestureRecognizer(stageStroke)

        let hover = UIHoverGestureRecognizer(target: self, action: #selector(handlePencilHover(_:)))
        hover.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.pencil.rawValue)]
        view.addGestureRecognizer(hover)

        let rightEdgePan = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(handleRightEdgePan(_:)))
        rightEdgePan.edges = .right
        rightEdgePan.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        rightEdgePan.delegate = self
        view.addGestureRecognizer(rightEdgePan)
        self.rightEdgePanRecognizer = rightEdgePan

        let rightBezelFallbackPan = UIPanGestureRecognizer(target: self, action: #selector(handleRightBezelFallbackPan(_:)))
        rightBezelFallbackPan.maximumNumberOfTouches = 1
        rightBezelFallbackPan.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        rightBezelFallbackPan.cancelsTouchesInView = false
        rightBezelFallbackPan.delegate = self
        view.addGestureRecognizer(rightBezelFallbackPan)
        self.rightBezelFallbackPanRecognizer = rightBezelFallbackPan

        for scrollView in pdfView.subviews.compactMap({ $0 as? UIScrollView }) {
            scrollView.panGestureRecognizer.require(toFail: rightEdgePan)
            scrollView.panGestureRecognizer.require(toFail: rightBezelFallbackPan)
        }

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

    @objc private func handleRightEdgePan(_ recognizer: UIScreenEdgePanGestureRecognizer) {
        if recognizer.state == .began || recognizer.state == .changed {
            let translation = recognizer.translation(in: view)
            if translation.x <= -14.0 {
                onRightEdgeSwipeReveal()
            }
        }
    }

    @objc private func handleRightBezelFallbackPan(_ recognizer: UIPanGestureRecognizer) {
        if recognizer.state == .began || recognizer.state == .changed {
            let translation = recognizer.translation(in: view)
            if translation.x <= -14.0, abs(translation.x) >= abs(translation.y) * 0.75 {
                onRightEdgeSwipeReveal()
            }
        }
    }

    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer === rightBezelFallbackPanRecognizer,
           let pan = gestureRecognizer as? UIPanGestureRecognizer {
            let loc = pan.location(in: view)
            let vel = pan.velocity(in: view)
            guard loc.x >= view.bounds.width - 26 else { return false }
            return vel.x < -15 && abs(vel.x) >= abs(vel.y) * 0.75
        }
        return true
    }

    public func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer === rightEdgePanRecognizer || gestureRecognizer === rightBezelFallbackPanRecognizer {
            return true
        }
        return false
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
                    rollAngle: recognizer.rollAngle,
                    azimuthAngle: recognizer.azimuthAngle(in: view),
                    altitudeAngle: recognizer.altitudeAngle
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

    /// Apple Pencil Pro 全维悬停笔锋预览（结合 `rollAngle` 扁刃旋转、`azimuthAngle` 方位、`altitudeAngle` 倾角与 `zOffset` 悬停高度）。
    private func updateHoverNibPreview(
        at point: CGPoint,
        zOffset: CGFloat,
        rollAngle: CGFloat,
        azimuthAngle: CGFloat,
        altitudeAngle: CGFloat
    ) {
        let baseR = max(3.5, activeBrushWidth * 1.55)
        let r = baseR + zOffset * 5.2
        let clampedAlt = max(0.22, min(.pi / 2.0, altitudeAngle))
        let tiltRatio = max(0.0, min(1.0, ((.pi / 2.0) - clampedAlt) / 1.25))
        let inkColorSIMD = StrokeGeometryBuilder.simdColor(hex: activeBrushHex, alpha: 0.78)
        let uiColor = UIColor(
            red: CGFloat(inkColorSIMD.x),
            green: CGFloat(inkColorSIMD.y),
            blue: CGFloat(inkColorSIMD.z),
            alpha: CGFloat(inkColorSIMD.w)
        )

        let boxHalf = max(r * 2.2, 16.0)
        let center = CGPoint(x: boxHalf, y: boxHalf)
        let path: UIBezierPath
        var fillCol = UIColor.clear.cgColor

        switch activeToolMode {
        case .fountainPen:
            // 扁头钢笔：椭圆/斜切扁刃随 rollAngle 实时旋转，中轴标记开缝方向
            let rx = max(5.5, r * 1.38)
            let ry = max(2.2, r * (0.42 + 0.16 * (1.0 - tiltRatio)))
            let nibAngle = (.pi / 4.0) + rollAngle + azimuthAngle * 0.18
            let local = UIBezierPath(ovalIn: CGRect(x: -rx, y: -ry, width: rx * 2, height: ry * 2))
            local.move(to: CGPoint(x: -rx * 0.72, y: 0))
            local.addLine(to: CGPoint(x: rx * 0.72, y: 0))
            let tf = CGAffineTransform(translationX: center.x, y: center.y).rotated(by: nibAngle)
            local.apply(tf)
            path = local
            fillCol = uiColor.withAlphaComponent(0.14).cgColor

        case .brushPen:
            // 软毫毛笔：水滴状笔锋沿 azimuthAngle 倒伏并随 altitudeAngle 展开
            let major = max(6.0, r * (1.25 + tiltRatio * 0.85))
            let minor = max(3.6, r * (0.95 + tiltRatio * 0.25))
            let orientation = azimuthAngle + rollAngle * 0.35
            let local = UIBezierPath()
            local.move(to: CGPoint(x: major, y: 0))
            local.addQuadCurve(to: CGPoint(x: -major * 0.65, y: 0), controlPoint: CGPoint(x: 0, y: -minor))
            local.addQuadCurve(to: CGPoint(x: major, y: 0), controlPoint: CGPoint(x: 0, y: minor))
            local.close()
            let tf = CGAffineTransform(translationX: center.x, y: center.y).rotated(by: orientation)
            local.apply(tf)
            path = local
            fillCol = uiColor.withAlphaComponent(0.16).cgColor

        case .graphitePencil:
            // 铅笔：低倾角呈现细长侧锋石墨排线椭圆
            let rx = max(4.2, r * (0.92 + tiltRatio * 1.35))
            let ry = max(2.8, r * (0.92 - tiltRatio * 0.22))
            let local = UIBezierPath(ovalIn: CGRect(x: -rx, y: -ry, width: rx * 2, height: ry * 2))
            let tf = CGAffineTransform(translationX: center.x, y: center.y).rotated(by: azimuthAngle)
            local.apply(tf)
            path = local
            fillCol = uiColor.withAlphaComponent(0.12).cgColor

        case .highlighter:
            // 荧光笔：斜角扁平宽刷头随 rollAngle 旋转
            let w = max(12.0, activeBrushWidth * 4.2)
            let h = max(4.5, w * 0.30)
            let local = UIBezierPath(roundedRect: CGRect(x: -w * 0.5, y: -h * 0.5, width: w, height: h), cornerRadius: 1.5)
            let tf = CGAffineTransform(translationX: center.x, y: center.y).rotated(by: (.pi / 6.0) + rollAngle)
            local.apply(tf)
            path = local
            fillCol = uiColor.withAlphaComponent(0.24).cgColor

        default:
            // 中性笔与其他工具：精准微圆 + 滚转刻度指针
            let local = UIBezierPath(ovalIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
            let tickStart = CGPoint(x: center.x + cos(rollAngle) * (r * 0.35), y: center.y + sin(rollAngle) * (r * 0.35))
            let tickEnd = CGPoint(x: center.x + cos(rollAngle) * r, y: center.y + sin(rollAngle) * r)
            local.move(to: tickStart)
            local.addLine(to: tickEnd)
            path = local
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        hoverNibLayer.isHidden = false
        hoverNibLayer.frame = CGRect(x: point.x - boxHalf, y: point.y - boxHalf, width: boxHalf * 2, height: boxHalf * 2)
        hoverNibLayer.path = path.cgPath
        hoverNibLayer.fillColor = fillCol
        hoverNibLayer.lineDashPattern = nil
        hoverNibLayer.lineWidth = activeToolMode == .graphitePencil ? 1.05 : 1.25
        hoverNibLayer.strokeColor = uiColor.cgColor
        hoverNibLayer.opacity = Float(max(0.25, 1.0 - zOffset * 0.58))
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

    // MARK: - UIPencilInteractionDelegate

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

/// 宿主界面直接使用的整合视图（PDF 阅读/跨页无损书写 + Pencil 手势与悬停查词 + 双层弧形工具盘 + 右侧边缘手势）。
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
    public let onRightEdgeSwipeReveal: @MainActor () -> Void
    public let onWritingStrokeBegan: @MainActor () -> Void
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
        onRightEdgeSwipeReveal: @escaping @MainActor () -> Void = {},
        onWritingStrokeBegan: @escaping @MainActor () -> Void = {},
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
        self.onRightEdgeSwipeReveal = onRightEdgeSwipeReveal
        self.onWritingStrokeBegan = onWritingStrokeBegan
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
            onThreeFingerRedo: onThreeFingerRedo,
            onRightEdgeSwipeReveal: onRightEdgeSwipeReveal,
            onWritingStrokeBegan: onWritingStrokeBegan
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
        uiViewController.onRightEdgeSwipeReveal = onRightEdgeSwipeReveal
        uiViewController.onWritingStrokeBegan = onWritingStrokeBegan
        uiViewController.pdfCoordinator.applyUpdate(pdfConfig, pdfView: uiViewController.pdfView, isInitialSetup: false)
    }
}
