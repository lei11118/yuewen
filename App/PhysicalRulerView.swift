import Metal
import MetalKit
import SwiftUI
import UIKit

/// V5.0 自研无限长物理光学折射直尺覆盖层：
/// - Metal `rulerRefractionFragmentShader` 对底图文档执行真实 Snell 斜边棱镜折射与 RGB 微色散；
/// - 1 指拖拽平移动作可随时调整直尺位置；2 指旋转同时以两指真实中点显示动态角度水滴徽章（带 45° 磁吸手感）；
/// - 尺身之外触控 100% 穿透给下层阅读翻页与 Pencil 书写，Pencil 靠近尺边自动磁吸成直线。
public struct PhysicalRulerOverlay: View {
    @Binding public var rulerState: PhysicalRulerState
    public let snapshotSourceViewProvider: () -> UIView?
    public let refreshToken: Int
    @Binding public var isSpotlightEnabled: Bool
    @Binding public var spotlightVerticalRatio: CGFloat
    public let showsSpotlightToggle: Bool

    public init(
        rulerState: Binding<PhysicalRulerState>,
        snapshotSourceViewProvider: @escaping () -> UIView?,
        refreshToken: Int,
        isSpotlightEnabled: Binding<Bool> = .constant(false),
        spotlightVerticalRatio: Binding<CGFloat> = .constant(0.48),
        showsSpotlightToggle: Bool = false
    ) {
        self._rulerState = rulerState
        self.snapshotSourceViewProvider = snapshotSourceViewProvider
        self.refreshToken = refreshToken
        self._isSpotlightEnabled = isSpotlightEnabled
        self._spotlightVerticalRatio = spotlightVerticalRatio
        self.showsSpotlightToggle = showsSpotlightToggle
    }

    public var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                // 0. 阅读专注聚光带（启用时柔暗压暗上下 12% 区域聚焦当前阅读行，100% 透传触控）
                if isSpotlightEnabled {
                    spotlightDimOverlay(in: geo.size)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }

                if rulerState.isVisible {
                    // 1. 无限光学折射玻璃尺本体（含 Metal 折射器、铜蚀刻刻度线、1 指拖 + 2 指旋转交互）
                    PhysicalRulerHostRepresentable(
                        rulerState: $rulerState,
                        snapshotSourceViewProvider: snapshotSourceViewProvider,
                        refreshToken: refreshToken
                    )
                    .allowsHitTesting(true)

                    // 2. 两指实时中点液态角度水滴窗 + 专注行聚光带开关
                    let badgeCenter = rulerState.twoFingerMidpoint
                        ?? CGPoint(
                            x: rulerState.center.x - rulerState.normalVector.x * (rulerState.rulerThickness * 0.5 + 32),
                            y: rulerState.center.y - rulerState.normalVector.y * (rulerState.rulerThickness * 0.5 + 32)
                        )
                    let clampedBadgePos = CGPoint(
                        x: max(96, min(geo.size.width - 96, badgeCenter.x)),
                        y: max(46, min(geo.size.height - 46, badgeCenter.y))
                    )

                    HStack(spacing: 6) {
                        HStack(spacing: 6) {
                            Image(systemName: "angle")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                            Text(rulerState.formattedAngleText)
                                .font(.system(size: 13.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(YuewenTheme.Colors.primaryText)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            LiquidPuddleSurface(
                                cornerRadius: YuewenMath.fib8,
                                accentTint: YuewenAtelierTokens.vermilionAmber,
                                seed: 0x5255_4C45_5201
                            )
                        )
                        .allowsHitTesting(false)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("直尺角度 \(rulerState.formattedAngleText)")
                        .accessibilityIdentifier("ruler.angleBadge")

                        if showsSpotlightToggle && !rulerState.isInteractingTwoFingers {
                            let chipShape = ArchitecturalChamferShape(topLeading: 1, topTrailing: YuewenMath.fib8, bottomTrailing: 1, bottomLeading: YuewenMath.fib5)
                            Button {
                                withAnimation(YuewenMotion.snappyTap) {
                                    isSpotlightEnabled.toggle()
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: isSpotlightEnabled ? "light.beacon.max.fill" : "light.beacon.max")
                                        .font(.system(size: 10.5, weight: .semibold))
                                    Text("聚光")
                                        .font(YuewenFonts.humanistUI(size: 11, weight: .bold))
                                }
                                .foregroundStyle(isSpotlightEnabled ? YuewenAtelierTokens.warmApricotPaper : YuewenTheme.Colors.primaryText)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(
                                    chipShape
                                        .fill(isSpotlightEnabled ? YuewenAtelierTokens.deepAtelierEmerald : YuewenTheme.Colors.porcelainSurface.opacity(0.94))
                                        .overlay(
                                            chipShape.strokeBorder(
                                                isSpotlightEnabled ? YuewenAtelierTokens.vermilionAmber : YuewenTheme.Colors.strongBorder,
                                                lineWidth: 1.0
                                            )
                                        )
                                )
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(isSpotlightEnabled ? "关闭专注行聚光带" : "开启专注行聚光带")
                            .accessibilityIdentifier("ruler.spotlightToggle")
                        }
                    }
                    .transition(.asymmetric(
                        insertion: .offset(x: 68, y: -24).combined(with: .opacity),
                        removal: .opacity
                    ))
                    .position(clampedBadgePos)
                }
            }
            .transition(.asymmetric(
                insertion: .offset(x: 96, y: -32).combined(with: .opacity),
                removal: .opacity
            ))
            .onAppear {
                if rulerState.center == CGPoint(x: 520, y: 420) || !CGRect(origin: .zero, size: geo.size).contains(rulerState.center) {
                    rulerState.center = CGPoint(x: geo.size.width * 0.5, y: geo.size.height * 0.52)
                }
            }
            .onChange(of: rulerState.center) { _, nextCenter in
                if geo.size.height > 20 {
                    spotlightVerticalRatio = max(0.15, min(0.85, nextCenter.y / geo.size.height))
                }
            }
        }
        .allowsHitTesting(rulerState.isVisible)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reader.physicalRuler")
    }

    @ViewBuilder
    private func spotlightDimOverlay(in size: CGSize) -> some View {
        Canvas { ctx, canvasSize in
            let bounds = CGRect(origin: .zero, size: canvasSize)
            var maskPath = Path()
            maskPath.addRect(bounds)

            if rulerState.isVisible {
                let topRail = rulerState.infiniteRailEndpoints(inside: bounds, edge: .top)
                let bottomRail = rulerState.infiniteRailEndpoints(inside: bounds, edge: .bottom)
                maskPath.move(to: topRail.start)
                maskPath.addLine(to: topRail.end)
                maskPath.addLine(to: bottomRail.end)
                maskPath.addLine(to: bottomRail.start)
                maskPath.closeSubpath()

                ctx.fill(maskPath, with: .color(Color.black.opacity(0.12)), style: FillStyle(eoFill: true))

                var copperGuide = Path()
                copperGuide.move(to: topRail.start)
                copperGuide.addLine(to: topRail.end)
                copperGuide.move(to: bottomRail.start)
                copperGuide.addLine(to: bottomRail.end)
                ctx.stroke(copperGuide, with: .color(YuewenAtelierTokens.vermilionAmber.opacity(0.38)), lineWidth: 0.9)
            } else {
                let bandHalfH: CGFloat = 28.0
                let centerY = max(bandHalfH + 16, min(canvasSize.height - bandHalfH - 16, canvasSize.height * spotlightVerticalRatio))
                let bandRect = CGRect(x: 0, y: centerY - bandHalfH, width: canvasSize.width, height: bandHalfH * 2)
                maskPath.addRect(bandRect)

                ctx.fill(maskPath, with: .color(Color.black.opacity(0.12)), style: FillStyle(eoFill: true))

                var copperRails = Path()
                copperRails.move(to: CGPoint(x: 0, y: bandRect.minY))
                copperRails.addLine(to: CGPoint(x: canvasSize.width, y: bandRect.minY))
                copperRails.move(to: CGPoint(x: 0, y: bandRect.maxY))
                copperRails.addLine(to: CGPoint(x: canvasSize.width, y: bandRect.maxY))
                ctx.stroke(copperRails, with: .color(YuewenAtelierTokens.vermilionAmber.opacity(0.42)), lineWidth: 0.85)
            }
        }
    }
}

private struct RulerShaderUniforms {
    var viewportSize: SIMD2<Float>
    var rulerCenter: SIMD2<Float>
    var rulerTangent: SIMD2<Float>
    var rulerNormal: SIMD2<Float>
    var rulerHalfThickness: Float
    var hasBackdropTexture: Float
    var pad0: Float = 0
    var pad1: Float = 0
}

fileprivate struct PhysicalRulerHostRepresentable: UIViewRepresentable {
    @Binding var rulerState: PhysicalRulerState
    let snapshotSourceViewProvider: () -> UIView?
    let refreshToken: Int

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> RulerInteractiveContainerView {
        let view = RulerInteractiveContainerView()
        context.coordinator.containerView = view
        view.coordinator = context.coordinator
        view.configureGestures()
        view.applyRulerState(rulerState)
        context.coordinator.refreshBackdropIfNeeded(force: true)
        return view
    }

    func updateUIView(_ uiView: RulerInteractiveContainerView, context: Context) {
        context.coordinator.parent = self
        uiView.applyRulerState(rulerState)
        if context.coordinator.lastRefreshToken != refreshToken {
            context.coordinator.lastRefreshToken = refreshToken
            context.coordinator.refreshBackdropIfNeeded(force: true)
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: PhysicalRulerHostRepresentable
        weak var containerView: RulerInteractiveContainerView?
        var lastRefreshToken: Int = -1
        private var startCenter: CGPoint = .zero
        private var startAngle: CGFloat = 0
        private var activeRotationsCount = 0

        init(parent: PhysicalRulerHostRepresentable) {
            self.parent = parent
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            true
        }

        @objc func handleSinglePan(_ pan: UIPanGestureRecognizer) {
            guard let view = containerView else { return }
            switch pan.state {
            case .began:
                startCenter = parent.rulerState.center
                refreshBackdropIfNeeded(force: false)
            case .changed:
                let tr = pan.translation(in: view)
                var next = parent.rulerState
                let clampedX = max(24, min(view.bounds.width - 24, startCenter.x + tr.x))
                let clampedY = max(24, min(view.bounds.height - 24, startCenter.y + tr.y))
                next.center = CGPoint(x: clampedX, y: clampedY)
                if pan.numberOfTouches >= 2 {
                    let p0 = pan.location(ofTouch: 0, in: view)
                    let p1 = pan.location(ofTouch: 1, in: view)
                    next.twoFingerMidpoint = CGPoint(x: (p0.x + p1.x) * 0.5, y: (p0.y + p1.y) * 0.5)
                    next.isInteractingTwoFingers = true
                }
                parent.rulerState = next
                view.applyRulerState(next)
                refreshBackdropIfNeeded(force: false)
            case .ended, .cancelled:
                if activeRotationsCount == 0 {
                    var next = parent.rulerState
                    next.isInteractingTwoFingers = false
                    next.twoFingerMidpoint = nil
                    parent.rulerState = next
                    view.applyRulerState(next)
                }
                refreshBackdropIfNeeded(force: true)
            default:
                break
            }
        }

        @objc func handleTwoFingerRotation(_ rot: UIRotationGestureRecognizer) {
            guard let view = containerView else { return }
            switch rot.state {
            case .began:
                activeRotationsCount += 1
                startAngle = parent.rulerState.angleRadians
                var next = parent.rulerState
                next.isInteractingTwoFingers = true
                if rot.numberOfTouches >= 2 {
                    let p0 = rot.location(ofTouch: 0, in: view)
                    let p1 = rot.location(ofTouch: 1, in: view)
                    next.twoFingerMidpoint = CGPoint(x: (p0.x + p1.x) * 0.5, y: (p0.y + p1.y) * 0.5)
                }
                parent.rulerState = next
                view.applyRulerState(next)
            case .changed:
                var next = parent.rulerState
                next.angleRadians = PhysicalRulerState.snappedAngleWithDetent(startAngle + rot.rotation)
                next.isInteractingTwoFingers = true
                if rot.numberOfTouches >= 2 {
                    let p0 = rot.location(ofTouch: 0, in: view)
                    let p1 = rot.location(ofTouch: 1, in: view)
                    next.twoFingerMidpoint = CGPoint(x: (p0.x + p1.x) * 0.5, y: (p0.y + p1.y) * 0.5)
                } else {
                    next.twoFingerMidpoint = rot.location(in: view)
                }
                parent.rulerState = next
                view.applyRulerState(next)
                refreshBackdropIfNeeded(force: false)
            case .ended, .cancelled:
                activeRotationsCount = max(0, activeRotationsCount - 1)
                var next = parent.rulerState
                next.isInteractingTwoFingers = false
                next.twoFingerMidpoint = nil
                parent.rulerState = next
                view.applyRulerState(next)
                refreshBackdropIfNeeded(force: true)
            default:
                break
            }
        }

        func refreshBackdropIfNeeded(force: Bool) {
            guard let view = containerView,
                  let sourceView = parent.snapshotSourceViewProvider() else {
                return
            }
            view.scheduleBackdropCapture(from: sourceView, force: force)
        }
    }
}

/// 直尺宿主视图：仅直尺本体接收手指拖拽/旋转，Pencil 与尺外触摸 100% 透传到底层阅读/书写层。
final class RulerInteractiveContainerView: UIView {
    fileprivate weak var coordinator: PhysicalRulerHostRepresentable.Coordinator?
    private var rulerState = PhysicalRulerState()

    private let metalView: MTKView
    private var metalDevice: MTLDevice?
    private var commandQueue: MTLCommandQueue?
    private var pipelineState: MTLRenderPipelineState?
    private var backdropTexture: MTLTexture?
    private let ticksLayer = RulerEtchedTicksView()
    private var lastCaptureTimestamp: TimeInterval = 0
    private var lastLayoutSize: CGSize = .zero

    override init(frame: CGRect) {
        let device = MTLCreateSystemDefaultDevice()
        self.metalDevice = device
        self.metalView = MTKView(frame: .zero, device: device)
        super.init(frame: frame)

        isOpaque = false
        backgroundColor = .clear
        isMultipleTouchEnabled = true

        setupMetal()

        metalView.isOpaque = false
        metalView.backgroundColor = .clear
        metalView.clearColor = MTLClearColorMake(0, 0, 0, 0)
        metalView.isPaused = true
        metalView.enableSetNeedsDisplay = true
        metalView.isUserInteractionEnabled = false
        metalView.delegate = self
        if let cam = metalView.layer as? CAMetalLayer {
            cam.isOpaque = false
            cam.presentsWithTransaction = false
        }

        metalView.translatesAutoresizingMaskIntoConstraints = false
        ticksLayer.translatesAutoresizingMaskIntoConstraints = false
        ticksLayer.isUserInteractionEnabled = false

        addSubview(metalView)
        addSubview(ticksLayer)
        NSLayoutConstraint.activate([
            metalView.leadingAnchor.constraint(equalTo: leadingAnchor),
            metalView.trailingAnchor.constraint(equalTo: trailingAnchor),
            metalView.topAnchor.constraint(equalTo: topAnchor),
            metalView.bottomAnchor.constraint(equalTo: bottomAnchor),
            ticksLayer.leadingAnchor.constraint(equalTo: leadingAnchor),
            ticksLayer.trailingAnchor.constraint(equalTo: trailingAnchor),
            ticksLayer.topAnchor.constraint(equalTo: topAnchor),
            ticksLayer.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configureGestures() {
        let pan = UIPanGestureRecognizer(target: coordinator, action: #selector(PhysicalRulerHostRepresentable.Coordinator.handleSinglePan(_:)))
        pan.minimumNumberOfTouches = 1
        pan.maximumNumberOfTouches = 2
        pan.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        pan.delegate = coordinator

        let rotate = UIRotationGestureRecognizer(target: coordinator, action: #selector(PhysicalRulerHostRepresentable.Coordinator.handleTwoFingerRotation(_:)))
        rotate.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        rotate.delegate = coordinator

        addGestureRecognizer(pan)
        addGestureRecognizer(rotate)
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard rulerState.isVisible else { return nil }
        // Apple Pencil（indirect / pencil）绝对不拦截，直接穿透以保证随时贴边画线
        if let touches = event?.allTouches, touches.contains(where: { $0.type == .pencil }) {
            return nil
        }
        // 保留右侧 24pt 边缘控制呼出带给 ArchivalReaderView，防止横置无限直尺吞掉右缘内滑手势
        if point.x >= bounds.width - 24 {
            return nil
        }
        // 双指及以上操作时，即使某根手指稍在尺体边缘也接管旋转
        if let touches = event?.allTouches, touches.count >= 2 {
            let anyNear = touches.contains { touch in
                rulerState.hitTestRulerBody(at: touch.location(in: self), padding: 110)
            }
            return anyNear ? self : nil
        }
        return rulerState.hitTestRulerBody(at: point, padding: 16) ? self : nil
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if bounds.size != lastLayoutSize {
            lastLayoutSize = bounds.size
            metalView.setNeedsDisplay()
            ticksLayer.setNeedsDisplay()
            coordinator?.refreshBackdropIfNeeded(force: true)
        }
    }

    func applyRulerState(_ state: PhysicalRulerState) {
        guard state != rulerState else { return }
        rulerState = state
        ticksLayer.rulerState = state
        ticksLayer.setNeedsDisplay()
        metalView.setNeedsDisplay()
    }

    func scheduleBackdropCapture(from sourceView: UIView, force: Bool) {
        let now = CACurrentMediaTime()
        let throttle = force ? 0.05 : 0.16
        guard now - lastCaptureTimestamp >= throttle,
              let metalDevice,
              bounds.width > 16,
              bounds.height > 16,
              sourceView.bounds.width > 16,
              sourceView.bounds.height > 16 else {
            return
        }
        lastCaptureTimestamp = now

        // 以 0.35x 降采样快速采集 PDF 底图供 Snell 光学折射采样（高速无卡顿）
        let format = UIGraphicsImageRendererFormat()
        format.scale = 0.35
        format.opaque = true
        let renderSize = bounds.size
        let renderer = UIGraphicsImageRenderer(size: renderSize, format: format)
        let snapshot = renderer.image { ctx in
            UIColor(red: 0.96, green: 0.99, blue: 0.97, alpha: 1.0).setFill()
            ctx.fill(CGRect(origin: .zero, size: renderSize))
            let sourceRect = convert(bounds, to: sourceView)
            ctx.cgContext.translateBy(x: -sourceRect.origin.x, y: -sourceRect.origin.y)
            sourceView.layer.render(in: ctx.cgContext)
        }
        guard let cgImage = snapshot.cgImage else { return }

        let loader = MTKTextureLoader(device: metalDevice)
        if let tex = try? loader.newTexture(cgImage: cgImage, options: [MTKTextureLoader.Option.SRGB: false]) {
            self.backdropTexture = tex
            self.metalView.setNeedsDisplay()
        }
    }

    private func setupMetal() {
        guard let device = metalDevice,
              let queue = device.makeCommandQueue(),
              let library = device.makeDefaultLibrary(),
              let vert = library.makeFunction(name: "blitQuadVertexShader"),
              let frag = library.makeFunction(name: "rulerRefractionFragmentShader") else {
            return
        }
        self.commandQueue = queue
        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = vert
        desc.fragmentFunction = frag
        desc.colorAttachments[0].pixelFormat = .bgra8Unorm
        desc.colorAttachments[0].isBlendingEnabled = true
        desc.colorAttachments[0].rgbBlendOperation = .add
        desc.colorAttachments[0].alphaBlendOperation = .add
        desc.colorAttachments[0].sourceRGBBlendFactor = .one
        desc.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
        desc.colorAttachments[0].sourceAlphaBlendFactor = .one
        desc.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha
        self.pipelineState = try? device.makeRenderPipelineState(descriptor: desc)
    }
}

extension RulerInteractiveContainerView: MTKViewDelegate {
    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        guard rulerState.isVisible,
              let commandQueue,
              let pipelineState,
              let pass = view.currentRenderPassDescriptor,
              let drawable = view.currentDrawable,
              let cmdBuf = commandQueue.makeCommandBuffer(),
              let encoder = cmdBuf.makeRenderCommandEncoder(descriptor: pass) else {
            return
        }

        let t = rulerState.tangentVector
        let n = rulerState.normalVector
        var uniforms = RulerShaderUniforms(
            viewportSize: SIMD2(Float(max(1, bounds.width)), Float(max(1, bounds.height))),
            rulerCenter: SIMD2(Float(rulerState.center.x), Float(rulerState.center.y)),
            rulerTangent: SIMD2(Float(t.x), Float(t.y)),
            rulerNormal: SIMD2(Float(n.x), Float(n.y)),
            rulerHalfThickness: Float(rulerState.rulerThickness * 0.5),
            hasBackdropTexture: backdropTexture != nil ? 1.0 : 0.0
        )

        encoder.setRenderPipelineState(pipelineState)
        if let backdropTexture {
            encoder.setFragmentTexture(backdropTexture, index: 0)
        }
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<RulerShaderUniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6)
        encoder.endEncoding()
        cmdBuf.present(drawable)
        cmdBuf.commit()
    }
}

/// 精密透明直尺物理刻线与准星视图（紧贴双无限边界，零阴影、无限长度感）。
private final class RulerEtchedTicksView: UIView {
    var rulerState = PhysicalRulerState()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ rect: CGRect) {
        guard rulerState.isVisible, let ctx = UIGraphicsGetCurrentContext() else { return }

        let topRail = rulerState.infiniteRailEndpoints(inside: rect, edge: .top)
        let bottomRail = rulerState.infiniteRailEndpoints(inside: rect, edge: .bottom)

        ctx.saveGState()

        // 当 Metal 不可用时的纯 CoreGraphics 半透玻璃带安全衬底
        if MTLCreateSystemDefaultDevice() == nil {
            let glassPath = CGMutablePath()
            glassPath.move(to: topRail.start)
            glassPath.addLine(to: topRail.end)
            glassPath.addLine(to: bottomRail.end)
            glassPath.addLine(to: bottomRail.start)
            glassPath.closeSubpath()
            ctx.addPath(glassPath)
            ctx.setFillColor(UIColor(red: 0.90, green: 0.97, blue: 0.93, alpha: 0.56).cgColor)
            ctx.fillPath()
        }

        // 双棱镜高亮边线（深林翠骨线 + 铜蚀刻内嵌细线）
        ctx.setLineWidth(1.35)
        ctx.setStrokeColor(UIColor(red: 0.086, green: 0.294, blue: 0.208, alpha: 0.68).cgColor)
        ctx.beginPath()
        ctx.move(to: topRail.start)
        ctx.addLine(to: topRail.end)
        ctx.move(to: bottomRail.start)
        ctx.addLine(to: bottomRail.end)
        ctx.strokePath()

        let t = rulerState.tangentVector
        let n = rulerState.normalVector
        let halfSpan = hypot(rect.width, rect.height) * 1.4 + 280
        let insetHalfH = max(4.0, rulerState.rulerThickness * 0.5 - 3.0)
        ctx.setLineWidth(0.75)
        ctx.setStrokeColor(UIColor(red: 0.851, green: 0.486, blue: 0.220, alpha: 0.52).cgColor)
        ctx.beginPath()
        ctx.move(to: CGPoint(x: rulerState.center.x - t.x * halfSpan - n.x * insetHalfH, y: rulerState.center.y - t.y * halfSpan - n.y * insetHalfH))
        ctx.addLine(to: CGPoint(x: rulerState.center.x + t.x * halfSpan - n.x * insetHalfH, y: rulerState.center.y + t.y * halfSpan - n.y * insetHalfH))
        ctx.move(to: CGPoint(x: rulerState.center.x - t.x * halfSpan + n.x * insetHalfH, y: rulerState.center.y - t.y * halfSpan + n.y * insetHalfH))
        ctx.addLine(to: CGPoint(x: rulerState.center.x + t.x * halfSpan + n.x * insetHalfH, y: rulerState.center.y + t.y * halfSpan + n.y * insetHalfH))
        ctx.strokePath()

        // 中轴铜蚀刻虚线准星
        ctx.setLineWidth(0.75)
        ctx.setLineDash(phase: 0, lengths: [6, 5])
        ctx.setStrokeColor(UIColor(red: 0.780, green: 0.443, blue: 0.200, alpha: 0.34).cgColor)
        ctx.beginPath()
        ctx.move(to: CGPoint(x: rulerState.center.x - t.x * halfSpan, y: rulerState.center.y - t.y * halfSpan))
        ctx.addLine(to: CGPoint(x: rulerState.center.x + t.x * halfSpan, y: rulerState.center.y + t.y * halfSpan))
        ctx.strokePath()

        // 无限铜蚀刻刻度线（沿整段无限长度每 10pt 细刻、50pt 铜刻主标）
        ctx.setLineDash(phase: 0, lengths: [])
        let halfH = rulerState.rulerThickness * 0.5
        let stepCount = Int(halfSpan / 10.0)
        for step in (-stepCount)...stepCount {
            let offsetAlong = CGFloat(step) * 10.0
            let isMajor = (step % 5 == 0)
            let isHalf = (step % 5 == 2 || step % 5 == -3)
            let tickLen: CGFloat = isMajor ? 14.5 : (isHalf ? 9.5 : 6.5)
            let lineW: CGFloat = isMajor ? 1.15 : 0.7

            if isMajor {
                ctx.setStrokeColor(UIColor(red: 0.812, green: 0.443, blue: 0.192, alpha: 0.68).cgColor)
            } else {
                ctx.setStrokeColor(UIColor(red: 0.075, green: 0.235, blue: 0.165, alpha: isHalf ? 0.38 : 0.26).cgColor)
            }
            ctx.setLineWidth(lineW)

            let edgeTop = CGPoint(
                x: rulerState.center.x + t.x * offsetAlong - n.x * halfH,
                y: rulerState.center.y + t.y * offsetAlong - n.y * halfH
            )
            let tickTopEnd = CGPoint(x: edgeTop.x + n.x * tickLen, y: edgeTop.y + n.y * tickLen)
            ctx.beginPath()
            ctx.move(to: edgeTop)
            ctx.addLine(to: tickTopEnd)

            let edgeBot = CGPoint(
                x: rulerState.center.x + t.x * offsetAlong + n.x * halfH,
                y: rulerState.center.y + t.y * offsetAlong + n.y * halfH
            )
            let tickBotEnd = CGPoint(x: edgeBot.x - n.x * tickLen, y: edgeBot.y - n.y * tickLen)
            ctx.move(to: edgeBot)
            ctx.addLine(to: tickBotEnd)
            ctx.strokePath()
        }

        ctx.restoreGState()
    }
}
