import Observation
import QuartzCore
import SwiftUI
import UIKit

/// 知识星云脉冲波纹与解锁涟漪特效数据（由世界坐标驱动，跟随镜头缩放平移）。
public struct StarCloudRippleEffect: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let worldCenter: CGPoint
    public let colorHex: String
    public let createdAt: TimeInterval
    public let isUnlockBurst: Bool

    public init(
        id: UUID = UUID(),
        worldCenter: CGPoint,
        colorHex: String,
        createdAt: TimeInterval,
        isUnlockBurst: Bool = false
    ) {
        self.id = id
        self.worldCenter = worldCenter
        self.colorHex = colorHex
        self.createdAt = createdAt
        self.isUnlockBurst = isUnlockBurst
    }
}

/// 一重突破（学阶跃迁）：沿先修航道射向新阶层的能量引导弧线。
public struct StarCloudConduitArcEffect: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let fromWorld: CGPoint
    public let toWorld: CGPoint
    public let colorHex: String
    public let createdAt: TimeInterval
    public let duration: TimeInterval

    public init(
        id: UUID = UUID(),
        fromWorld: CGPoint,
        toWorld: CGPoint,
        colorHex: String,
        createdAt: TimeInterval,
        duration: TimeInterval = 1.45
    ) {
        self.id = id
        self.fromWorld = fromWorld
        self.toWorld = toWorld
        self.colorHex = colorHex
        self.createdAt = createdAt
        self.duration = duration
    }
}

/// 二重突破（学科奇点）：双层反旋同心星盘环锁定，并向所有直接下游节点发出共鸣涟漪。
public struct StarCloudAstrolabeEffect: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let worldCenter: CGPoint
    public let downstreamWorldPoints: [CGPoint]
    public let colorHex: String
    public let createdAt: TimeInterval
    public let duration: TimeInterval

    public init(
        id: UUID = UUID(),
        worldCenter: CGPoint,
        downstreamWorldPoints: [CGPoint],
        colorHex: String,
        createdAt: TimeInterval,
        duration: TimeInterval = 2.0
    ) {
        self.id = id
        self.worldCenter = worldCenter
        self.downstreamWorldPoints = downstreamWorldPoints
        self.colorHex = colorHex
        self.createdAt = createdAt
        self.duration = duration
    }
}

/// 三重突破（研究方向登顶）：沿方向星链以 80ms 节拍顺序点亮至外沿顶点，并射出峰顶信标光锥。
public struct StarCloudDominoChainEffect: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let orderedWorldPoints: [CGPoint]
    public let cloudCenter: CGPoint
    public let beaconAngleRadians: Double
    public let outerHorizonRadius: CGFloat
    public let colorHex: String
    public let createdAt: TimeInterval
    public let stepDelay: TimeInterval

    public var totalDuration: TimeInterval {
        TimeInterval(max(1, orderedWorldPoints.count)) * stepDelay + 1.4
    }

    public init(
        id: UUID = UUID(),
        orderedWorldPoints: [CGPoint],
        cloudCenter: CGPoint,
        beaconAngleRadians: Double,
        outerHorizonRadius: CGFloat,
        colorHex: String,
        createdAt: TimeInterval,
        stepDelay: TimeInterval = 0.08
    ) {
        self.id = id
        self.orderedWorldPoints = orderedWorldPoints
        self.cloudCenter = cloudCenter
        self.beaconAngleRadians = beaconAngleRadians
        self.outerHorizonRadius = outerHorizonRadius
        self.colorHex = colorHex
        self.createdAt = createdAt
        self.stepDelay = stepDelay
    }
}

/// 四重巅峰突破（已修毕人类可授之学）：九大旋臂由内而外协同脉动 + 360° 黄金边界圆环合拢。
public struct StarCloudGrandAtlasPulseEffect: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let cloudCenter: CGPoint
    public let sectorAngles: [Double]
    public let outerHorizonRadius: CGFloat
    public let createdAt: TimeInterval
    public let duration: TimeInterval

    public init(
        id: UUID = UUID(),
        cloudCenter: CGPoint,
        sectorAngles: [Double],
        outerHorizonRadius: CGFloat,
        createdAt: TimeInterval,
        duration: TimeInterval = 3.2
    ) {
        self.id = id
        self.cloudCenter = cloudCenter
        self.sectorAngles = sectorAngles
        self.outerHorizonRadius = outerHorizonRadius
        self.createdAt = createdAt
        self.duration = duration
    }
}

/// Apple Pencil 悬停或手指长按十字准星雷达探测到的星点/星域即时遥测预览。
public struct StarCloudHoverProbe: Equatable, Sendable {
    public let screenPoint: CGPoint
    public let node: TechTreeNode?
    public let satelliteUnit: TechTreeSatelliteUnitLayout?
    public let territory: TechTreeTerritoryContour?
    public let subfieldTitle: String
    public let status: TechTreeNodeStatus
    public let doneUnits: Int
    public let totalUnits: Int

    public init(
        screenPoint: CGPoint,
        node: TechTreeNode? = nil,
        satelliteUnit: TechTreeSatelliteUnitLayout? = nil,
        territory: TechTreeTerritoryContour? = nil,
        subfieldTitle: String = "",
        status: TechTreeNodeStatus = .locked,
        doneUnits: Int = 0,
        totalUnits: Int = 0
    ) {
        self.screenPoint = screenPoint
        self.node = node
        self.satelliteUnit = satelliteUnit
        self.territory = territory
        self.subfieldTitle = subfieldTitle
        self.status = status
        self.doneUnits = doneUnits
        self.totalUnits = totalUnits
    }
}

/// 120Hz 原生惯性物理与聚焦锚点星云相机：
/// - 捏合缩放围绕双指真实重心不动点锚定（告别居中漂移与回弹跳变）；
/// - 拖拽松手后通过 `CADisplayLink` 执行阻尼惯性滑行；
/// - 搜索、点击星点或切换维度时以临界阻尼弹簧丝滑飞跃对焦；
/// - 完全独立于外层 HUD 状态树，平移与缩放期间仅刷新叶子画布，确保 120fps 满帧。
@MainActor
@Observable
public final class StarCloudViewportCamera {
    public var zoomScale: CGFloat = 0.16
    public var panOffset: CGSize = .zero
    public var isInteracting: Bool = false
    public var ripples: [StarCloudRippleEffect] = []
    public var conduitArcs: [StarCloudConduitArcEffect] = []
    public var astrolabeLocks: [StarCloudAstrolabeEffect] = []
    public var dominoChains: [StarCloudDominoChainEffect] = []
    public var grandAtlasPulses: [StarCloudGrandAtlasPulseEffect] = []
    public var hoverProbe: StarCloudHoverProbe?

    /// 纯光学缩放语义层级：0=宏观学科单色星域 (<0.36), 1=中观研究分支与空洞边界 (0.36..<0.84), 2=微观专题星点 (>=0.84)
    public var opticalScaleStage: Int {
        if zoomScale < 0.36 { return 0 }
        if zoomScale < 0.84 { return 1 }
        return 2
    }

    public var hasActiveEffects: Bool {
        let now = CACurrentMediaTime()
        return ripples.contains { now - $0.createdAt <= 0.9 }
            || conduitArcs.contains { now - $0.createdAt <= $0.duration }
            || astrolabeLocks.contains { now - $0.createdAt <= $0.duration }
            || dominoChains.contains { now - $0.createdAt <= $0.totalDuration }
            || grandAtlasPulses.contains { now - $0.createdAt <= $0.duration }
    }

    public let minZoom: CGFloat = 0.08
    public let maxZoom: CGFloat = 3.20

    private var screenVelocity: CGPoint = .zero
    private var isDecelerating: Bool = false
    private var flyTargetZoom: CGFloat?
    private var flyTargetPan: CGSize?

    @ObservationIgnored private let linkSession = DisplayLinkSession()
    @ObservationIgnored private var lastTickTime: TimeInterval = 0
    @ObservationIgnored public var onCameraTransformChanged: (@MainActor () -> Void)?

    public init() {}

    public func stopPhysics() {
        isDecelerating = false
        flyTargetZoom = nil
        flyTargetPan = nil
        screenVelocity = .zero
        stopDisplayLinkIfIdle()
    }

    public func snapImmediate(worldPoint: CGPoint, zoom: CGFloat, viewportSize: CGSize) {
        stopPhysics()
        let clampedZ = clampZoom(zoom)
        zoomScale = clampedZ
        panOffset = CGSize(
            width: viewportSize.width * 0.5 - worldPoint.x * clampedZ,
            height: viewportSize.height * 0.5 - worldPoint.y * clampedZ
        )
        onCameraTransformChanged?()
    }

    public func fitSnapshot(_ snapshot: TechTreeLayoutSnapshot, viewportSize: CGSize) {
        let usableW = max(240, viewportSize.width - 72)
        let usableH = max(240, viewportSize.height - 120)
        let fitScale = min(usableW / max(1, snapshot.canvasSize.width), usableH / max(1, snapshot.canvasSize.height))
        let resolvedZoom = clampZoom(max(minZoom, min(0.55, fitScale)))
        let centerWorld = snapshot.cloudCenter ?? CGPoint(x: snapshot.canvasSize.width * 0.5, y: snapshot.canvasSize.height * 0.5)
        flyTo(worldPoint: centerWorld, targetZoom: resolvedZoom, viewportSize: viewportSize)
    }

    public func fitSnapshotImmediate(_ snapshot: TechTreeLayoutSnapshot, viewportSize: CGSize) {
        let usableW = max(240, viewportSize.width - 72)
        let usableH = max(240, viewportSize.height - 120)
        let fitScale = min(usableW / max(1, snapshot.canvasSize.width), usableH / max(1, snapshot.canvasSize.height))
        let resolvedZoom = clampZoom(max(minZoom, min(0.55, fitScale)))
        let centerWorld = snapshot.cloudCenter ?? CGPoint(x: snapshot.canvasSize.width * 0.5, y: snapshot.canvasSize.height * 0.5)
        snapImmediate(worldPoint: centerWorld, zoom: resolvedZoom, viewportSize: viewportSize)
    }

    /// 丝滑光学飞跃聚焦到指定大学科或研究分支星域大陆（无模态隔离锁定）。
    public func flyToTerritory(_ territory: TechTreeTerritoryContour, viewportSize: CGSize) {
        let usableW = max(220, viewportSize.width * 0.72)
        let usableH = max(220, viewportSize.height * 0.72)
        let box = territory.boundingRect
        let rawScale = min(usableW / max(180, box.width * 1.18), usableH / max(180, box.height * 1.18))
        let targetZoom: CGFloat
        if territory.isMacroDiscipline {
            targetZoom = clampZoom(max(0.52, min(0.76, rawScale)))
        } else {
            targetZoom = clampZoom(max(1.06, min(1.58, rawScale)))
        }
        flyTo(worldPoint: territory.centroid, targetZoom: targetZoom, viewportSize: viewportSize)
    }

    public func applyFocalPinchStep(factor: CGFloat, focalScreenPoint: CGPoint) {
        stopPhysics()
        let oldZoom = max(0.001, zoomScale)
        let newZoom = clampZoom(oldZoom * factor)
        let actualRatio = newZoom / oldZoom
        let newPanX = focalScreenPoint.x - (focalScreenPoint.x - panOffset.width) * actualRatio
        let newPanY = focalScreenPoint.y - (focalScreenPoint.y - panOffset.height) * actualRatio
        zoomScale = newZoom
        panOffset = CGSize(width: newPanX, height: newPanY)
        onCameraTransformChanged?()
    }

    public func applyPanDelta(_ delta: CGSize) {
        stopPhysics()
        panOffset = CGSize(
            width: panOffset.width + delta.width,
            height: panOffset.height + delta.height
        )
        onCameraTransformChanged?()
    }

    public func finishPanWithInertia(screenVelocity velocity: CGPoint) {
        flyTargetZoom = nil
        flyTargetPan = nil
        let speed = hypot(velocity.x, velocity.y)
        if speed > 36 {
            screenVelocity = CGPoint(
                x: max(-4200, min(4200, velocity.x)),
                y: max(-4200, min(4200, velocity.y))
            )
            isDecelerating = true
            ensureDisplayLinkRunning()
        } else {
            screenVelocity = .zero
            isDecelerating = false
            stopDisplayLinkIfIdle()
        }
    }

    public func flyTo(worldPoint: CGPoint, targetZoom: CGFloat, viewportSize: CGSize) {
        isDecelerating = false
        screenVelocity = .zero
        let clampedZ = clampZoom(targetZoom)
        flyTargetZoom = clampedZ
        flyTargetPan = CGSize(
            width: viewportSize.width * 0.5 - worldPoint.x * clampedZ,
            height: viewportSize.height * 0.5 - worldPoint.y * clampedZ
        )
        ensureDisplayLinkRunning()
    }

    public func zoomAroundViewportCenter(factor: CGFloat, viewportSize: CGSize) {
        let centerScreen = CGPoint(x: viewportSize.width * 0.5, y: viewportSize.height * 0.5)
        let centerWorld = screenToWorld(centerScreen)
        flyTo(worldPoint: centerWorld, targetZoom: zoomScale * factor, viewportSize: viewportSize)
    }

    public func triggerRipple(at worldPoint: CGPoint, colorHex: String, isUnlockBurst: Bool = false) {
        let now = CACurrentMediaTime()
        ripples.removeAll { now - $0.createdAt > 0.95 }
        ripples.append(
            StarCloudRippleEffect(
                worldCenter: worldPoint,
                colorHex: colorHex,
                createdAt: now,
                isUnlockBurst: isUnlockBurst
            )
        )
    }

    public func triggerConduitArc(from: CGPoint, to: CGPoint, colorHex: String) {
        let now = CACurrentMediaTime()
        conduitArcs.removeAll { now - $0.createdAt > $0.duration }
        conduitArcs.append(
            StarCloudConduitArcEffect(
                fromWorld: from,
                toWorld: to,
                colorHex: colorHex,
                createdAt: now
            )
        )
    }

    public func triggerSingularityAstrolabe(at worldPoint: CGPoint, downstreamPoints: [CGPoint], colorHex: String) {
        let now = CACurrentMediaTime()
        astrolabeLocks.removeAll { now - $0.createdAt > $0.duration }
        astrolabeLocks.append(
            StarCloudAstrolabeEffect(
                worldCenter: worldPoint,
                downstreamWorldPoints: downstreamPoints,
                colorHex: colorHex,
                createdAt: now
            )
        )
    }

    public func triggerDirectionApexChain(
        orderedPoints: [CGPoint],
        cloudCenter: CGPoint,
        beaconAngleRadians: Double,
        outerHorizonRadius: CGFloat,
        colorHex: String
    ) {
        let now = CACurrentMediaTime()
        dominoChains.removeAll { now - $0.createdAt > $0.totalDuration }
        dominoChains.append(
            StarCloudDominoChainEffect(
                orderedWorldPoints: orderedPoints,
                cloudCenter: cloudCenter,
                beaconAngleRadians: beaconAngleRadians,
                outerHorizonRadius: outerHorizonRadius,
                colorHex: colorHex,
                createdAt: now
            )
        )
    }

    public func triggerGrandAtlasPulse(
        center: CGPoint,
        sectorAngles: [Double],
        outerHorizonRadius: CGFloat
    ) {
        let now = CACurrentMediaTime()
        grandAtlasPulses.removeAll { now - $0.createdAt > $0.duration }
        grandAtlasPulses.append(
            StarCloudGrandAtlasPulseEffect(
                cloudCenter: center,
                sectorAngles: sectorAngles,
                outerHorizonRadius: outerHorizonRadius,
                createdAt: now
            )
        )
    }

    public func worldToScreen(_ worldPoint: CGPoint) -> CGPoint {
        CGPoint(
            x: worldPoint.x * zoomScale + panOffset.width,
            y: worldPoint.y * zoomScale + panOffset.height
        )
    }

    public func screenToWorld(_ screenPoint: CGPoint) -> CGPoint {
        let z = max(0.001, zoomScale)
        return CGPoint(
            x: (screenPoint.x - panOffset.width) / z,
            y: (screenPoint.y - panOffset.height) / z
        )
    }

    public func visibleWorldRect(for viewportSize: CGSize, screenMargin: CGFloat = 140) -> CGRect {
        let topLeft = screenToWorld(CGPoint(x: -screenMargin, y: -screenMargin))
        let bottomRight = screenToWorld(CGPoint(x: viewportSize.width + screenMargin, y: viewportSize.height + screenMargin))
        return CGRect(
            x: min(topLeft.x, bottomRight.x),
            y: min(topLeft.y, bottomRight.y),
            width: abs(bottomRight.x - topLeft.x),
            height: abs(bottomRight.y - topLeft.y)
        )
    }

    private func clampZoom(_ z: CGFloat) -> CGFloat {
        min(maxZoom, max(minZoom, z))
    }

    private func ensureDisplayLinkRunning() {
        guard linkSession.link == nil else { return }
        let p = DisplayLinkProxy { [weak self] timestamp in
            self?.handleDisplayTick(timestamp)
        }
        linkSession.proxy = p
        let link = CADisplayLink(target: p, selector: #selector(DisplayLinkProxy.step(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        lastTickTime = CACurrentMediaTime()
        linkSession.link = link
    }

    private func stopDisplayLinkIfIdle() {
        guard !isDecelerating && flyTargetZoom == nil && flyTargetPan == nil else { return }
        linkSession.link?.invalidate()
        linkSession.link = nil
        linkSession.proxy = nil
    }

    private func handleDisplayTick(_ timestamp: TimeInterval) {
        let rawDt = lastTickTime > 0 ? (timestamp - lastTickTime) : (1.0 / 120.0)
        lastTickTime = timestamp
        let dt = CGFloat(min(1.0 / 24.0, max(1.0 / 240.0, rawDt)))
        var didUpdatePhysics = false

        if isDecelerating {
            didUpdatePhysics = true
            panOffset = CGSize(
                width: panOffset.width + screenVelocity.x * dt,
                height: panOffset.height + screenVelocity.y * dt
            )
            let decay = exp(-6.8 * dt)
            screenVelocity.x *= decay
            screenVelocity.y *= decay
            if hypot(screenVelocity.x, screenVelocity.y) < 12.0 {
                screenVelocity = .zero
                isDecelerating = false
            }
        }

        if let targetZ = flyTargetZoom, let targetP = flyTargetPan {
            didUpdatePhysics = true
            let alpha = 1.0 - exp(-12.0 * dt)
            let nextZ = zoomScale + (targetZ - zoomScale) * alpha
            let nextPanW = panOffset.width + (targetP.width - panOffset.width) * alpha
            let nextPanH = panOffset.height + (targetP.height - panOffset.height) * alpha

            if abs(targetZ - nextZ) < 0.0015
                && abs(targetP.width - nextPanW) < 0.6
                && abs(targetP.height - nextPanH) < 0.6 {
                zoomScale = targetZ
                panOffset = targetP
                flyTargetZoom = nil
                flyTargetPan = nil
            } else {
                zoomScale = nextZ
                panOffset = CGSize(width: nextPanW, height: nextPanH)
            }
        }

        if didUpdatePhysics {
            onCameraTransformChanged?()
        }
        stopDisplayLinkIfIdle()
    }

    private final class DisplayLinkSession: @unchecked Sendable {
        var link: CADisplayLink?
        var proxy: DisplayLinkProxy?

        deinit {
            link?.invalidate()
        }
    }

    private final class DisplayLinkProxy: NSObject, Sendable {
        let onTick: @MainActor @Sendable (TimeInterval) -> Void

        init(onTick: @escaping @MainActor @Sendable (TimeInterval) -> Void) {
            self.onTick = onTick
        }

        @objc func step(_ sender: CADisplayLink) {
            let tick = onTick
            let ts = sender.timestamp
            MainActor.assumeIsolated {
                tick(ts)
            }
        }
    }
}

/// UIKit 120Hz 原生多点触控与辅助节点宿主：
/// - 单指/双指拖拽平滑移动 + 撒手惯性；
/// - 双指捏合严格锚定指尖几何重心；
/// - 触控板双指滚动连续缩放、双击智能缩放、长按雷达巡星、Apple Pencil 悬停探测；
/// - 原生向 XCUITest 与 VoiceOver 暴露可见星点 `techtree.node.<id>` 按钮句柄。
public struct StarCloudGestureCanvasHost: UIViewRepresentable {
    public let camera: StarCloudViewportCamera
    public let snapshot: TechTreeLayoutSnapshot?
    public let nodesByID: [String: TechTreeNode]
    public let focusedNodeID: String?
    public let progress: TechTreeProgressState
    public let resolveStatus: (String) -> TechTreeNodeStatus
    public let onTapNode: (String) -> Void
    public let onTapTerritory: (TechTreeTerritoryContour) -> Void
    public let onTapSatelliteUnit: (TechTreeSatelliteUnitLayout) -> Void
    public let onTapEmpty: () -> Void

    public init(
        camera: StarCloudViewportCamera,
        snapshot: TechTreeLayoutSnapshot?,
        nodesByID: [String: TechTreeNode],
        focusedNodeID: String?,
        progress: TechTreeProgressState,
        resolveStatus: @escaping (String) -> TechTreeNodeStatus,
        onTapNode: @escaping (String) -> Void,
        onTapTerritory: @escaping (TechTreeTerritoryContour) -> Void = { _ in },
        onTapSatelliteUnit: @escaping (TechTreeSatelliteUnitLayout) -> Void = { _ in },
        onTapEmpty: @escaping () -> Void
    ) {
        self.camera = camera
        self.snapshot = snapshot
        self.nodesByID = nodesByID
        self.focusedNodeID = focusedNodeID
        self.progress = progress
        self.resolveStatus = resolveStatus
        self.onTapNode = onTapNode
        self.onTapTerritory = onTapTerritory
        self.onTapSatelliteUnit = onTapSatelliteUnit
        self.onTapEmpty = onTapEmpty
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(host: self)
    }

    public func makeUIView(context: Context) -> StarCloudInteractiveUIView {
        let view = StarCloudInteractiveUIView()
        view.backgroundColor = .clear
        view.isMultipleTouchEnabled = true
        view.isAccessibilityElement = false
        view.shouldGroupAccessibilityChildren = false
        view.coordinator = context.coordinator
        context.coordinator.containerView = view

        let pinch = UIPinchGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePinch(_:)))
        pinch.cancelsTouchesInView = true
        pinch.delegate = context.coordinator

        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePan(_:)))
        pan.minimumNumberOfTouches = 1
        pan.maximumNumberOfTouches = 2
        pan.cancelsTouchesInView = true
        pan.delegate = context.coordinator

        let scrollZoom = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleScrollZoom(_:)))
        scrollZoom.allowedScrollTypesMask = [.continuous, .discrete]
        scrollZoom.delegate = context.coordinator
        context.coordinator.scrollZoomGesture = scrollZoom

        let doubleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        doubleTap.cancelsTouchesInView = true
        doubleTap.delegate = context.coordinator

        let singleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleSingleTap(_:)))
        singleTap.numberOfTapsRequired = 1
        singleTap.require(toFail: doubleTap)
        singleTap.delegate = context.coordinator
        context.coordinator.singleTapGesture = singleTap

        let longPress = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleLongPress(_:)))
        longPress.minimumPressDuration = 0.34
        longPress.allowableMovement = 18
        longPress.delegate = context.coordinator

        let hover = UIHoverGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleHover(_:)))

        view.addGestureRecognizer(pinch)
        view.addGestureRecognizer(pan)
        view.addGestureRecognizer(scrollZoom)
        view.addGestureRecognizer(doubleTap)
        view.addGestureRecognizer(singleTap)
        view.addGestureRecognizer(longPress)
        view.addGestureRecognizer(hover)

        let coord = context.coordinator
        camera.onCameraTransformChanged = { [weak view, weak coord] in
            guard let view, let coord else { return }
            coord.repositionNodeButtons(in: view)
        }
        coord.syncNodeButtonsIfNeeded(in: view)
        coord.repositionNodeButtons(in: view)
        return view
    }

    public func updateUIView(_ uiView: StarCloudInteractiveUIView, context: Context) {
        let coord = context.coordinator
        coord.host = self
        coord.containerView = uiView
        uiView.coordinator = coord
        camera.onCameraTransformChanged = { [weak uiView, weak coord] in
            guard let uiView, let coord else { return }
            coord.repositionNodeButtons(in: uiView)
        }
        coord.syncNodeButtonsIfNeeded(in: uiView)
        coord.repositionNodeButtons(in: uiView)
    }

    @MainActor
    public final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        public var host: StarCloudGestureCanvasHost
        public weak var scrollZoomGesture: UIPanGestureRecognizer?
        public weak var singleTapGesture: UITapGestureRecognizer?
        public weak var containerView: StarCloudInteractiveUIView?

        private var nodeButtonsByID: [String: StarCloudNodeButton] = [:]
        private var visibleButtonIDs = Set<String>()
        private var syncedLayoutToken: String = ""
        private var lastPanTranslation: CGPoint = .zero
        private var lastPinchScale: CGFloat = 1.0
        private var lastScrollY: CGFloat = 0.0

        init(host: StarCloudGestureCanvasHost) {
            self.host = host
        }

        public func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            let pinchOrPan = (gestureRecognizer is UIPinchGestureRecognizer && otherGestureRecognizer is UIPanGestureRecognizer)
                || (gestureRecognizer is UIPanGestureRecognizer && otherGestureRecognizer is UIPinchGestureRecognizer)
            return pinchOrPan && gestureRecognizer !== scrollZoomGesture && otherGestureRecognizer !== scrollZoomGesture
        }

        public func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            if gestureRecognizer === singleTapGesture && touch.view is StarCloudNodeButton {
                return false
            }
            return true
        }

        public func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive event: UIEvent) -> Bool {
            if gestureRecognizer === scrollZoomGesture {
                return event.type == .scroll
            }
            return true
        }

        @objc func handlePinch(_ gesture: UIPinchGestureRecognizer) {
            guard let view = gesture.view else { return }
            let focal = gesture.location(in: view)
            switch gesture.state {
            case .began:
                host.camera.isInteracting = true
                lastPinchScale = 1.0
            case .changed:
                let step = gesture.scale / max(0.001, lastPinchScale)
                lastPinchScale = gesture.scale
                host.camera.applyFocalPinchStep(factor: step, focalScreenPoint: focal)
            case .ended, .cancelled, .failed:
                host.camera.isInteracting = false
                lastPinchScale = 1.0
            default:
                break
            }
        }

        @objc func handlePan(_ gesture: UIPanGestureRecognizer) {
            guard let view = gesture.view else { return }
            switch gesture.state {
            case .began:
                host.camera.isInteracting = true
                host.camera.hoverProbe = nil
                lastPanTranslation = .zero
            case .changed:
                let current = gesture.translation(in: view)
                let delta = CGSize(
                    width: current.x - lastPanTranslation.x,
                    height: current.y - lastPanTranslation.y
                )
                lastPanTranslation = current
                host.camera.applyPanDelta(delta)
            case .ended:
                host.camera.isInteracting = false
                let vel = gesture.velocity(in: view)
                lastPanTranslation = .zero
                host.camera.finishPanWithInertia(screenVelocity: vel)
            case .cancelled, .failed:
                host.camera.isInteracting = false
                lastPanTranslation = .zero
            default:
                break
            }
        }

        @objc func handleScrollZoom(_ gesture: UIPanGestureRecognizer) {
            guard let view = gesture.view else { return }
            let focal = gesture.location(in: view)
            switch gesture.state {
            case .began:
                lastScrollY = 0
            case .changed:
                let t = gesture.translation(in: view)
                let dy = t.y - lastScrollY
                lastScrollY = t.y
                let factor = exp(dy * 0.0038)
                host.camera.applyFocalPinchStep(factor: factor, focalScreenPoint: focal)
            case .ended, .cancelled, .failed:
                lastScrollY = 0
            default:
                break
            }
        }

        @objc func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
            guard let view = gesture.view else { return }
            let pt = gesture.location(in: view)
            let viewport = view.bounds.size
            if let hitNode = hitTestNodeLayout(at: pt) {
                let targetZoom = max(1.42, min(2.2, host.camera.zoomScale * 1.9))
                host.camera.flyTo(worldPoint: hitNode.position, targetZoom: targetZoom, viewportSize: viewport)
                host.camera.triggerRipple(at: hitNode.position, colorHex: hitNode.domain.accentHex)
                host.onTapNode(hitNode.nodeID)
            } else if host.camera.zoomScale > 1.55, let snapshot = host.snapshot {
                host.camera.fitSnapshot(snapshot, viewportSize: viewport)
            } else {
                let world = host.camera.screenToWorld(pt)
                host.camera.flyTo(worldPoint: world, targetZoom: host.camera.zoomScale * 1.85, viewportSize: viewport)
            }
        }

        @objc func handleSingleTap(_ gesture: UITapGestureRecognizer) {
            guard gesture.state == .ended, let view = gesture.view else { return }
            let pt = gesture.location(in: view)
            host.camera.hoverProbe = nil

            // 1. 若位于宏观/早期中观缩放层，点选星域先光学飞入（除非精准命中某焦点星核）
            if host.camera.zoomScale < 0.36, let snapshot = host.snapshot {
                let worldPt = host.camera.screenToWorld(pt)
                if let territory = snapshot.territoryContaining(worldPoint: worldPt, at: host.camera.zoomScale) {
                    host.camera.triggerRipple(at: territory.centroid, colorHex: territory.accentHex)
                    let impact = UIImpactFeedbackGenerator(style: .light)
                    impact.impactOccurred()
                    host.onTapTerritory(territory)
                    return
                }
            }

            // 2. 命中统一教材专题节点
            if let hitNode = hitTestNodeLayout(at: pt) {
                host.camera.triggerRipple(at: hitNode.position, colorHex: hitNode.domain.accentHex)
                let impact = UIImpactFeedbackGenerator(style: .soft)
                impact.impactOccurred()
                host.onTapNode(hitNode.nodeID)
                return
            }

            // 3. 若命中分支岛屿边缘空白区且在中观层级，轻触温和拉近聚焦该研究分支
            if host.camera.zoomScale < 0.84, let snapshot = host.snapshot {
                let worldPt = host.camera.screenToWorld(pt)
                if let sfTerritory = snapshot.territoryContaining(worldPoint: worldPt, at: host.camera.zoomScale),
                   !sfTerritory.isMacroDiscipline {
                    host.camera.triggerRipple(at: sfTerritory.centroid, colorHex: sfTerritory.accentHex)
                    host.onTapTerritory(sfTerritory)
                    return
                }
            }

            host.onTapEmpty()
        }

        @objc func handleLongPress(_ gesture: UILongPressGestureRecognizer) {
            guard let view = gesture.view else { return }
            let pt = gesture.location(in: view)
            switch gesture.state {
            case .began, .changed:
                updateProbe(at: pt)
            case .ended, .cancelled, .failed:
                host.camera.hoverProbe = nil
            default:
                break
            }
        }

        @objc func handleHover(_ gesture: UIHoverGestureRecognizer) {
            guard let view = gesture.view else { return }
            let pt = gesture.location(in: view)
            switch gesture.state {
            case .began, .changed:
                updateProbe(at: pt)
            case .ended, .cancelled, .failed:
                host.camera.hoverProbe = nil
            default:
                break
            }
        }

        private func updateProbe(at screenPoint: CGPoint) {
            if let nl = hitTestNodeLayout(at: screenPoint), let node = host.nodesByID[nl.nodeID] {
                let counts = countsForNode(node)
                let sf = host.snapshot?.subfieldTerritory(for: node.subfieldID)
                host.camera.hoverProbe = StarCloudHoverProbe(
                    screenPoint: screenPoint,
                    node: node,
                    territory: sf,
                    subfieldTitle: sf?.title ?? node.researchDirection,
                    status: host.resolveStatus(node.id),
                    doneUnits: counts.done,
                    totalUnits: counts.total
                )
                return
            }
            if let snapshot = host.snapshot {
                let worldPt = host.camera.screenToWorld(screenPoint)
                if let territory = snapshot.territoryContaining(worldPoint: worldPt, at: host.camera.zoomScale) {
                    host.camera.hoverProbe = StarCloudHoverProbe(
                        screenPoint: screenPoint,
                        node: nil,
                        territory: territory,
                        subfieldTitle: territory.title
                    )
                    return
                }
            }
            host.camera.hoverProbe = nil
        }

        private func countsForNode(_ node: TechTreeNode) -> (done: Int, total: Int) {
            let units = node.resolvedKnowledgeUnits(includingCustom: host.progress.customUnitsByNode)
            if host.progress.masteredNodeIDs.contains(node.id) {
                return (units.count, units.count)
            }
            let valid = Set(units.map(\.id))
            let done = (host.progress.completedUnitIDsByNode[node.id] ?? []).intersection(valid).count
            return (done, units.count)
        }

        private func hitTestNodeLayout(at screenPoint: CGPoint) -> TechTreeNodeLayout? {
            guard let snapshot = host.snapshot else { return nil }
            let z = max(0.001, host.camera.zoomScale)
            let worldPt = host.camera.screenToWorld(screenPoint)
            let maxScreenHitRadius: CGFloat = (snapshot.direction == .concentricCloud) ? 26.0 : 90.0
            let maxWorldDist = maxScreenHitRadius / z
            let searchHalf = max(maxWorldDist + 36.0, 96.0)
            let queryRect = CGRect(
                x: worldPt.x - searchHalf,
                y: worldPt.y - searchHalf,
                width: searchHalf * 2.0,
                height: searchHalf * 2.0
            )
            let candidates = snapshot.visibleNodeIndices(in: queryRect)

            var best: TechTreeNodeLayout?
            var bestDist = CGFloat.greatestFiniteMagnitude

            for idx in candidates {
                let nl = snapshot.nodeLayouts[idx]
                if snapshot.direction == .concentricCloud {
                    let dist = hypot(nl.position.x - worldPt.x, nl.position.y - worldPt.y)
                    let baseR = (nl.size.width * 0.5 + 8.0)
                    let hitR = max(baseR, maxWorldDist)
                    if dist <= hitR && dist < bestDist {
                        bestDist = dist
                        best = nl
                    }
                } else {
                    let padded = nl.frame.insetBy(dx: -12, dy: -12)
                    if padded.contains(worldPt) {
                        let dist = hypot(nl.position.x - worldPt.x, nl.position.y - worldPt.y)
                        if dist < bestDist {
                            bestDist = dist
                            best = nl
                        }
                    }
                }
            }
            return best
        }

        @objc func handleNodeButtonTap(_ sender: StarCloudNodeButton) {
            host.camera.hoverProbe = nil
            host.camera.triggerRipple(at: sender.nodeWorldPosition, colorHex: sender.nodeDomainHex)
            let impact = UIImpactFeedbackGenerator(style: .soft)
            impact.impactOccurred()
            host.onTapNode(sender.nodeID)
        }

        func syncNodeButtonsIfNeeded(in view: StarCloudInteractiveUIView) {
            guard let snapshot = host.snapshot else { return }
            let panQX = Int(floor(host.camera.panOffset.width / 220.0))
            let panQY = Int(floor(host.camera.panOffset.height / 220.0))
            let token = "\(snapshot.graphID)#\(snapshot.revision)#\(snapshot.direction.rawValue)#\(snapshot.nodeLayouts.count)#\(Int(round(host.camera.zoomScale * 10)))#\(panQX),\(panQY)#\(host.focusedNodeID ?? "")"
            if token == syncedLayoutToken {
                return
            }
            syncedLayoutToken = token

            // 优化 UIKit 无障碍元素池上限（<=180 视图）：低缩放仅暴露各学科代表锚点与当前聚焦星点，高缩放暴露视口邻近节点
            var wantedIDs = Set<String>()
            if let focus = host.focusedNodeID {
                wantedIDs.insert(focus)
            }
            let zoom = host.camera.zoomScale
            if zoom < 0.42 && snapshot.direction == .concentricCloud {
                var coveredDomains = Set<TechTreeDomain>()
                for nl in snapshot.nodeLayouts {
                    if !coveredDomains.contains(nl.domain) {
                        coveredDomains.insert(nl.domain)
                        wantedIDs.insert(nl.nodeID)
                    }
                }
            } else {
                for (dom, _) in Dictionary(grouping: snapshot.nodeLayouts, by: \.domain) {
                    if let rep = snapshot.nodeLayouts.first(where: { $0.domain == dom }) {
                        wantedIDs.insert(rep.nodeID)
                    }
                }
            }

            let centerWorld = host.camera.screenToWorld(CGPoint(x: view.bounds.midX, y: view.bounds.midY))
            let visWorld = host.camera.visibleWorldRect(for: view.bounds.size, screenMargin: 60)
            let visIndices = snapshot.visibleNodeIndices(in: visWorld)
            let sortedNear = visIndices.sorted { a, b in
                let pa = snapshot.nodeLayouts[a].position
                let pb = snapshot.nodeLayouts[b].position
                return hypot(pa.x - centerWorld.x, pa.y - centerWorld.y) < hypot(pb.x - centerWorld.x, pb.y - centerWorld.y)
            }
            for idx in sortedNear.prefix(zoom >= 0.42 ? 160 : 32) {
                wantedIDs.insert(snapshot.nodeLayouts[idx].nodeID)
            }

            for (existingID, btn) in nodeButtonsByID where !wantedIDs.contains(existingID) {
                btn.removeFromSuperview()
                nodeButtonsByID.removeValue(forKey: existingID)
                visibleButtonIDs.remove(existingID)
            }

            for id in wantedIDs where nodeButtonsByID[id] == nil {
                guard let nl = snapshot.nodeLayoutByID[id] else { continue }
                let btn = StarCloudNodeButton(type: .custom)
                btn.nodeID = nl.nodeID
                btn.nodeWorldPosition = nl.position
                btn.nodeDomainHex = nl.domain.accentHex
                btn.backgroundColor = .clear
                btn.isExclusiveTouch = false
                btn.accessibilityIdentifier = "techtree.node.\(nl.nodeID)"
                btn.accessibilityLabel = host.nodesByID[nl.nodeID]?.title ?? nl.nodeID
                btn.accessibilityTraits = .button
                btn.addTarget(self, action: #selector(handleNodeButtonTap(_:)), for: .touchUpInside)
                view.addSubview(btn)
                nodeButtonsByID[nl.nodeID] = btn
            }
        }

        func repositionNodeButtons(in view: StarCloudInteractiveUIView) {
            syncNodeButtonsIfNeeded(in: view)
            guard let snapshot = host.snapshot else { return }
            let bounds = view.bounds
            guard bounds.width > 10, bounds.height > 10 else { return }
            let activeBounds = bounds.insetBy(dx: -24, dy: -24)
            let zoom = host.camera.zoomScale
            let isCloud = (snapshot.direction == .concentricCloud)

            var nextVisibleIDs = Set<String>()
            UIView.performWithoutAnimation {
                for (id, btn) in nodeButtonsByID {
                    guard let nl = snapshot.nodeLayoutByID[id] else {
                        btn.isHidden = true
                        continue
                    }
                    let sc = host.camera.worldToScreen(nl.position)
                    if activeBounds.contains(sc) {
                        nextVisibleIDs.insert(id)
                        let d: CGFloat = isCloud ? max(24.0, min(46.0, nl.size.width * zoom + 4.0)) : max(28.0, nl.size.width * zoom)
                        let h: CGFloat = isCloud ? d : max(28.0, nl.size.height * zoom)
                        if btn.isHidden { btn.isHidden = false }
                        let targetFrame = CGRect(x: sc.x - d * 0.5, y: sc.y - h * 0.5, width: d, height: h)
                        if abs(btn.frame.origin.x - targetFrame.origin.x) > 0.25
                            || abs(btn.frame.origin.y - targetFrame.origin.y) > 0.25
                            || abs(btn.frame.size.width - targetFrame.size.width) > 0.25 {
                            btn.frame = targetFrame
                        }
                    } else if !btn.isHidden {
                        btn.isHidden = true
                    }
                }
                visibleButtonIDs = nextVisibleIDs
            }
        }
    }
}

public final class StarCloudInteractiveUIView: UIView {
    public weak var coordinator: StarCloudGestureCanvasHost.Coordinator?

    public override func layoutSubviews() {
        super.layoutSubviews()
        coordinator?.repositionNodeButtons(in: self)
    }
}

public final class StarCloudNodeButton: UIButton {
    public var nodeID: String = ""
    public var nodeWorldPosition: CGPoint = .zero
    public var nodeDomainHex: String = "#3ECF8E"
}
