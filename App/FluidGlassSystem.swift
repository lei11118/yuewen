import SwiftUI
import UIKit

#if targetEnvironment(simulator)
private let rainBackdropFrameInterval: TimeInterval = 1.0 / 6.0
private let dropletActiveFrameInterval: TimeInterval = 1.0 / 12.0
#else
private let rainBackdropFrameInterval: TimeInterval = 1.0 / 30.0
private let dropletActiveFrameInterval: TimeInterval = 1.0 / 30.0
#endif

/// 白色磨砂微纹理生成器（启动期生成一次并缓存为可平铺 128×128 Mineral Frosted Texture，零实时能耗）。
public enum FrostedGrainTextureProvider {
    public static let tileImage: UIImage = {
        let size = 128
        let bytesPerPixel = 4
        var pixels = [UInt8](repeating: 0, count: size * size * bytesPerPixel)
        var state: UInt64 = 0x9E37_79B9_7F4A_7C15
        for y in 0..<size {
            for x in 0..<size {
                state = state &* 6364136223846793005 &+ 1442695040888963407
                let fine = Int((state >> 48) & 0xFF)
                state = state &* 6364136223846793005 &+ 1442695040888963407
                let cross = Int((state >> 40) & 0xFF)
                let mineral = UInt8(min(255, max(196, 224 + ((fine - cross) / 10))))
                let alpha = UInt8(min(72, 16 + (fine % 44)))
                let idx = (y * size + x) * bytesPerPixel
                pixels[idx] = mineral
                pixels[idx + 1] = mineral
                pixels[idx + 2] = UInt8(min(255, Int(mineral) + 4))
                pixels[idx + 3] = alpha
            }
        }
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
              let cg = CGImage(
                width: size,
                height: size,
                bitsPerComponent: 8,
                bitsPerPixel: 32,
                bytesPerRow: size * bytesPerPixel,
                space: colorSpace,
                bitmapInfo: CGBitmapInfo(rawValue: bitmapInfo),
                provider: provider,
                decode: nil,
                shouldInterpolate: false,
                intent: .defaultIntent
              ) else {
            return UIImage()
        }
        return UIImage(cgImage: cg, scale: 2.0, orientation: .up)
    }()
}

/// 真实世界透窗光影与虚化散景画布（供雨淋窗玻璃实时折射与消雾还原真实世界）。
private struct AtmosphericWorldBackdrop: View {
    let preset: BackdropPreset
    let customImageURL: URL?
    let customImageToken: Int
    let time: Double

    var body: some View {
        ZStack {
            if preset == .customPhoto,
               let customImageURL,
               let uiImage = UIImage(contentsOfFile: customImageURL.path) {
                GeometryReader { geo in
                    Image(uiImage: uiImage)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                        .blur(radius: 3.5)
                        .id("\(customImageURL.lastPathComponent)_\(customImageToken)")
                }
            } else {
                vistaLayer
            }
        }
    }

    private var vistaLayer: some View {
        GeometryReader { geo in
            let w = max(1, geo.size.width)
            let h = max(1, geo.size.height)
            ZStack {
                LinearGradient(colors: skyColors, startPoint: .topLeading, endPoint: .bottomTrailing)

                // 窗外远景建筑/山岚微弱剪影层，提供被雨滴折射时的真实轮廓深度
                Canvas { ctx, size in
                    let horizonY = size.height * 0.68
                    var skyline = Path()
                    skyline.move(to: CGPoint(x: 0, y: size.height))
                    skyline.addLine(to: CGPoint(x: 0, y: horizonY))
                    let steps = 10
                    for i in 0...steps {
                        let t = Double(i) / Double(steps)
                        let px = t * size.width
                        let undulation = sin(t * 7.2 + 0.8) * 26.0 + cos(t * 13.5) * 14.0
                        skyline.addLine(to: CGPoint(x: px, y: horizonY + undulation))
                    }
                    skyline.addLine(to: CGPoint(x: size.width, y: size.height))
                    skyline.closeSubpath()
                    ctx.fill(skyline, with: .color(horizonTint))
                }
                .blur(radius: 26)

                // 多景深漫射散景光斑（雨夜灯火 / 晨雾微光 / 咖啡馆暖灯）
                ForEach(bokehOrbs.indices, id: \.self) { idx in
                    let orb = bokehOrbs[idx]
                    let driftX = sin(time * orb.speed + Double(idx) * 1.4) * 16.0
                    let driftY = cos(time * orb.speed * 0.78 + Double(idx) * 2.1) * 12.0
                    let pulse = 0.88 + 0.12 * sin(time * 0.85 + Double(idx) * 1.9)
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [
                                    orb.color.opacity(orb.opacity * pulse),
                                    orb.color.opacity(orb.opacity * 0.35 * pulse),
                                    Color.clear
                                ],
                                center: .center,
                                startRadius: 4,
                                endRadius: orb.radius
                            )
                        )
                        .frame(width: orb.radius * 2, height: orb.radius * 2)
                        .position(
                            x: orb.normalizedPos.x * w + driftX,
                            y: orb.normalizedPos.y * h + driftY
                        )
                        .blur(radius: orb.blur)
                }

                // 窗棂上方斜射而下的自然漫反射光束
                LinearGradient(
                    colors: [
                        shaftColor.opacity(0.28),
                        shaftColor.opacity(0.06),
                        Color.clear
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
        }
    }

    private var skyColors: [Color] {
        switch preset {
        case .pureFrostedWhite:
            return [
                Color(red: 0.930, green: 0.955, blue: 0.985),
                Color(red: 0.855, green: 0.905, blue: 0.955),
                Color(red: 0.945, green: 0.962, blue: 0.985)
            ]
        case .rainMistSlate:
            return [
                Color(red: 0.440, green: 0.560, blue: 0.675),
                Color(red: 0.595, green: 0.695, blue: 0.785),
                Color(red: 0.765, green: 0.830, blue: 0.892)
            ]
        case .warmParchmentFrost:
            return [
                Color(red: 0.910, green: 0.862, blue: 0.790),
                Color(red: 0.840, green: 0.785, blue: 0.708),
                Color(red: 0.940, green: 0.915, blue: 0.870)
            ]
        case .deepNordicGlass:
            return [
                Color(red: 0.085, green: 0.135, blue: 0.195),
                Color(red: 0.135, green: 0.215, blue: 0.305),
                Color(red: 0.195, green: 0.295, blue: 0.395)
            ]
        case .customPhoto:
            return [
                Color(red: 0.890, green: 0.925, blue: 0.965),
                Color(red: 0.820, green: 0.875, blue: 0.935)
            ]
        }
    }

    private var horizonTint: Color {
        switch preset {
        case .pureFrostedWhite:
            return Color(red: 0.62, green: 0.72, blue: 0.83).opacity(0.24)
        case .rainMistSlate:
            return Color(red: 0.26, green: 0.37, blue: 0.48).opacity(0.32)
        case .warmParchmentFrost:
            return Color(red: 0.58, green: 0.48, blue: 0.36).opacity(0.24)
        case .deepNordicGlass:
            return Color(red: 0.04, green: 0.07, blue: 0.11).opacity(0.55)
        case .customPhoto:
            return Color.clear
        }
    }

    private var shaftColor: Color {
        switch preset {
        case .warmParchmentFrost:
            return Color(red: 1.0, green: 0.93, blue: 0.82)
        case .deepNordicGlass:
            return Color(red: 0.52, green: 0.75, blue: 0.96)
        default:
            return Color.white
        }
    }

    private var bokehOrbs: [(normalizedPos: CGPoint, radius: CGFloat, blur: CGFloat, color: Color, opacity: Double, speed: Double)] {
        switch preset {
        case .pureFrostedWhite:
            return [
                (CGPoint(x: 0.18, y: 0.20), 210, 28, .white, 0.75, 0.18),
                (CGPoint(x: 0.76, y: 0.32), 160, 22, Color(red: 0.72, green: 0.88, blue: 1.0), 0.45, 0.14),
                (CGPoint(x: 0.42, y: 0.78), 190, 26, Color(red: 0.85, green: 0.93, blue: 1.0), 0.50, 0.12),
                (CGPoint(x: 0.86, y: 0.80), 130, 18, Color(red: 0.98, green: 0.95, blue: 0.88), 0.40, 0.20)
            ]
        case .rainMistSlate:
            return [
                (CGPoint(x: 0.22, y: 0.26), 170, 20, Color(red: 0.88, green: 0.95, blue: 1.0), 0.55, 0.16),
                (CGPoint(x: 0.74, y: 0.54), 140, 16, Color(red: 0.98, green: 0.88, blue: 0.72), 0.32, 0.12),
                (CGPoint(x: 0.56, y: 0.18), 200, 26, .white, 0.48, 0.10),
                (CGPoint(x: 0.28, y: 0.76), 115, 14, Color(red: 0.58, green: 0.82, blue: 0.98), 0.36, 0.18)
            ]
        case .warmParchmentFrost:
            return [
                (CGPoint(x: 0.20, y: 0.24), 190, 24, Color(red: 1.0, green: 0.94, blue: 0.82), 0.68, 0.15),
                (CGPoint(x: 0.78, y: 0.42), 145, 18, Color(red: 1.0, green: 0.78, blue: 0.46), 0.42, 0.19),
                (CGPoint(x: 0.46, y: 0.72), 170, 22, Color(red: 0.98, green: 0.88, blue: 0.74), 0.50, 0.12)
            ]
        case .deepNordicGlass:
            return [
                (CGPoint(x: 0.18, y: 0.28), 110, 12, Color(red: 1.0, green: 0.74, blue: 0.38), 0.58, 0.22),
                (CGPoint(x: 0.34, y: 0.68), 85, 10, Color(red: 0.98, green: 0.64, blue: 0.32), 0.48, 0.16),
                (CGPoint(x: 0.74, y: 0.24), 150, 18, Color(red: 0.36, green: 0.72, blue: 1.0), 0.52, 0.14),
                (CGPoint(x: 0.82, y: 0.72), 125, 14, Color(red: 0.48, green: 0.85, blue: 0.95), 0.44, 0.20),
                (CGPoint(x: 0.54, y: 0.50), 95, 12, Color(red: 1.0, green: 0.85, blue: 0.58), 0.35, 0.13)
            ]
        case .customPhoto:
            return []
        }
    }
}

/// 真实雨淋窗玻璃与可自定义底图合成背景层（GPU Metal 实时雨水滑落、湿痕清雾与凸透镜折射光影）。
public struct FrostedBackdropCanvas: View {
    public let preset: BackdropPreset
    public let customImageURL: URL?
    public let customImageToken: Int
    public let frostDensity: Double
    public let rainIntensity: Double
    public let isPaused: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var animationEpoch = Date()

    public init(
        preset: BackdropPreset,
        customImageURL: URL? = nil,
        customImageToken: Int = 0,
        frostDensity: Double = 0.72,
        rainIntensity: Double = 0.78,
        isPaused: Bool = false
    ) {
        self.preset = preset
        self.customImageURL = customImageURL
        self.customImageToken = customImageToken
        self.frostDensity = frostDensity
        self.rainIntensity = rainIntensity
        self.isPaused = isPaused
    }

    private var moodKind: Float {
        switch preset {
        case .pureFrostedWhite: return 0.0
        case .rainMistSlate: return 1.0
        case .warmParchmentFrost: return 2.0
        case .deepNordicGlass: return 3.0
        case .customPhoto: return 4.0
        }
    }

    public var body: some View {
        TimelineView(.animation(minimumInterval: rainBackdropFrameInterval, paused: reduceMotion || isPaused)) { timeline in
            let elapsed = max(0.0, timeline.date.timeIntervalSince(animationEpoch))
            GeometryReader { geo in
                ZStack {
                    AtmosphericWorldBackdrop(
                        preset: preset,
                        customImageURL: customImageURL,
                        customImageToken: customImageToken,
                        time: elapsed
                    )

                    // 轻微白色矿物磨砂微粒层（高光穿透后更显玻璃真实质感）
                    Image(uiImage: FrostedGrainTextureProvider.tileImage)
                        .resizable(resizingMode: .tile)
                        .opacity(0.28 + frostDensity * 0.34)
                        .allowsHitTesting(false)
                }
                .layerEffect(
                    ShaderLibrary.rainWindowBackdropShader(
                        .float2(Float(max(1.0, geo.size.width)), Float(max(1.0, geo.size.height))),
                        .float(Float(elapsed)),
                        .float(Float(frostDensity)),
                        .float(Float(rainIntensity)),
                        .float(moodKind)
                    ),
                    maxSampleOffset: CGSize(width: 28, height: 28)
                )
            }
        }
        .ignoresSafeArea()
    }
}

/// 液态摊平水滴轮廓（按有机弯液面与张力波瓣摊平在玻璃平面上，拖拽产生物理剪切形变，随 `morphProgress` 0→1 与硬质玻璃连续形变）。
public struct LiquidPuddleShape: InsettableShape {
    public var morphProgress: CGFloat
    public var cornerRadius: CGFloat
    public var shear: CGSize
    public var seed: Double
    public var phase: Double
    private var insetAmount: CGFloat = 0

    public init(
        morphProgress: CGFloat = 1.0,
        cornerRadius: CGFloat = 10,
        shear: CGSize = .zero,
        seed: Double = 1.7,
        phase: Double = 0.0
    ) {
        self.morphProgress = morphProgress
        self.cornerRadius = cornerRadius
        self.shear = shear
        self.seed = seed
        self.phase = phase
    }

    public func inset(by amount: CGFloat) -> LiquidPuddleShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    public var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(morphProgress, AnimatablePair(shear.width, shear.height)) }
        set {
            morphProgress = newValue.first
            shear = CGSize(width: newValue.second.first, height: newValue.second.second)
        }
    }

    public func path(in rawRect: CGRect) -> Path {
        let rect = rawRect.insetBy(dx: insetAmount, dy: insetAmount)
        let m = max(0.0, min(1.0, morphProgress))
        if m <= 0.02 {
            return RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).path(in: rect)
        }

        let w = max(12.0, rect.width)
        let h = max(12.0, rect.height)
        let cx = rect.midX
        let cy = rect.midY
        let halfW = w * 0.5
        let halfH = h * 0.5

        // 细长胶囊保持液滴流线弯液面 (exp -> 3.4)，矩形大卡平滑圆融但四角不内陷裁切文字 (exp -> 6.4)
        let isElongatedPill = (w / h) >= 3.1
        let exponent = isElongatedPill ? (10.0 - 6.6 * Double(m)) : (10.0 - 3.6 * Double(m))
        let wobbleAmplitude = min(isElongatedPill ? 4.8 : 4.2, min(w, h) * (isElongatedPill ? 0.048 : 0.036)) * Double(m)
        let clampedShearX = Double(max(-18, min(18, shear.width * 0.14))) * Double(m)
        let clampedShearY = Double(max(-18, min(18, shear.height * 0.14))) * Double(m)

        let segments = 48
        var points: [CGPoint] = []
        points.reserveCapacity(segments)

        for i in 0..<segments {
            let theta = (Double(i) / Double(segments)) * .pi * 2.0
            let cosT = cos(theta)
            let sinT = sin(theta)

            // 超椭圆基础方向半径，贴合胶囊/浮窗任意宽高比，不坍缩为正圆
            let ax = max(0.0001, abs(cosT))
            let ay = max(0.0001, abs(sinT))
            let denom = pow(pow(ax, exponent) + pow(ay, exponent), 1.0 / exponent)
            let baseX = (cosT / denom) * Double(halfW)
            let baseY = (sinT / denom) * Double(halfH)

            // 有机摊平表面张力波瓣 + 柔和呼吸相位
            let lobe = sin(theta * 3.0 + seed + phase * 0.9) * 0.55
                + cos(theta * 2.0 - seed * 0.6 - phase * 0.7) * 0.30
                + sin(theta * 5.0 + seed * 1.3 + phase * 1.2) * 0.15
            let normalLen = max(1.0, hypot(baseX / Double(halfW), baseY / Double(halfH)))
            let nx = (baseX / Double(halfW)) / normalLen
            let ny = (baseY / Double(halfH)) / normalLen

            // 惯性尾迹拉伸：朝移动反方向微拉长弯液面
            let flowBiasX = clampedShearX * (cosT < 0 ? 1.0 : 0.35)
            let flowBiasY = clampedShearY * (sinT < 0 ? 1.0 : 0.35)

            let px = Double(cx) + baseX + nx * wobbleAmplitude * lobe - flowBiasX
            let py = Double(cy) + baseY + ny * wobbleAmplitude * lobe - flowBiasY
            points.append(CGPoint(x: px, y: py))
        }

        var path = Path()
        let count = points.count
        guard count >= 4 else { return path }
        path.move(to: points[0])
        for i in 0..<count {
            let p0 = points[(i - 1 + count) % count]
            let p1 = points[i]
            let p2 = points[(i + 1) % count]
            let p3 = points[(i + 2) % count]

            let cp1 = CGPoint(
                x: p1.x + (p2.x - p0.x) / 6.0,
                y: p1.y + (p2.y - p0.y) / 6.0
            )
            let cp2 = CGPoint(
                x: p2.x - (p3.x - p1.x) / 6.0,
                y: p2.y - (p3.y - p1.y) / 6.0
            )
            path.addCurve(to: p2, control1: cp1, control2: cp2)
        }
        path.closeSubpath()
        return path
    }
}

/// 硬质玻璃 <-> 液态水滴连续形态与光学材质变换器：
/// - `morphProgress == 0.0`：不可移动组件专用的**硬质钢化玻璃 + 雨水淋溅**（Metal `hardRainGlassShader` 边缘微珠折射、45° 玻璃斜切高光、下缘焦散弧光）。
/// - `morphProgress == 1.0`：可自由移动组件专用的**小雨滴融合大水滴**（Metal `liquidDropletWindowShader` 弯液面折射、卫星微水珠表面张力汇合、交互涟漪、下缘聚集焦散光斑）。
public struct RigidToLiquidMorphSurface: View {
    public let morphProgress: CGFloat
    public let cornerRadius: CGFloat
    public let shear: CGSize
    public let accentTint: Color
    public let rainSeed: UInt64
    public let rippleDate: Date?
    public let rippleOrigin: CGPoint
    public let rainIntensity: Double

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var animationEpoch = Date()

    public init(
        morphProgress: CGFloat,
        cornerRadius: CGFloat = 10,
        shear: CGSize = .zero,
        accentTint: Color = YuewenTheme.Colors.swissCobalt,
        rainSeed: UInt64 = 0x517C_C1B7_2722_0A95,
        rippleDate: Date? = nil,
        rippleOrigin: CGPoint = CGPoint(x: 0.5, y: 0.5),
        rainIntensity: Double = 0.78
    ) {
        self.morphProgress = morphProgress
        self.cornerRadius = cornerRadius
        self.shear = shear
        self.accentTint = accentTint
        self.rainSeed = rainSeed
        self.rippleDate = rippleDate
        self.rippleOrigin = rippleOrigin
        self.rainIntensity = rainIntensity
    }

    public var body: some View {
        let clamped = max(0.0, min(1.0, morphProgress))
        let seedFloat = Float(rainSeed % 997) * 0.017

        if clamped < 0.05 {
            renderSurface(
                clamped: clamped,
                seedFloat: seedFloat,
                elapsed: Double(rainSeed % 97) * 0.37,
                rippleAge: -1.0
            )
        } else {
            let isRippling = rippleDate.map { Date().timeIntervalSince($0) < 1.95 } ?? false
            let isMorphing = clamped > 0.05 && clamped < 0.99 && abs(clamped - 0.92) > 0.01 && abs(clamped - 0.90) > 0.01
            let isDragging = shear != .zero
            let shouldTick = !reduceMotion && (isRippling || isMorphing || isDragging)

            TimelineView(.animation(minimumInterval: dropletActiveFrameInterval, paused: !shouldTick)) { timeline in
                let elapsed = reduceMotion ? 0.0 : max(0.0, timeline.date.timeIntervalSince(animationEpoch))
                let rippleAge: Double = {
                    guard !reduceMotion, let rippleDate else { return -1.0 }
                    let dt = timeline.date.timeIntervalSince(rippleDate)
                    return (dt >= 0.0 && dt <= 1.85) ? dt : -1.0
                }()
                renderSurface(
                    clamped: clamped,
                    seedFloat: seedFloat,
                    elapsed: elapsed,
                    rippleAge: rippleAge
                )
            }
        }
    }

    @ViewBuilder
    private func renderSurface(
        clamped: CGFloat,
        seedFloat: Float,
        elapsed: Double,
        rippleAge: Double
    ) -> some View {
        let puddleShape = LiquidPuddleShape(
            morphProgress: clamped,
            cornerRadius: cornerRadius,
            shear: shear,
            seed: Double(seedFloat),
            phase: elapsed * 0.75
        )

        GeometryReader { geo in
            let w = Float(max(1.0, geo.size.width))
            let h = Float(max(1.0, geo.size.height))

            ZStack {
                // 1. 光学磨砂底层与液态折光透底
                glassBody(puddleShape: puddleShape, clamped: clamped)
                    .modifier(
                        GlassOpticalShaderModifier(
                            size: SIMD2<Float>(w, h),
                            elapsed: Float(elapsed),
                            morphProgress: Float(clamped),
                            shear: shear,
                            rippleAge: Float(rippleAge),
                            rippleOrigin: rippleOrigin,
                            seed: seedFloat,
                            rainIntensity: Float(rainIntensity)
                        )
                    )

                // 2. 边缘汇聚小雨滴微珠（显性呈现“小雨滴组合成大水滴”的表面张力融并氛围）
                if clamped > 0.08 {
                    CoalescingSatelliteDropsOverlay(
                        morphProgress: clamped,
                        shear: shear,
                        time: elapsed,
                        seed: rainSeed
                    )
                    .allowsHitTesting(false)
                }

                // 3. 边缘倒角高光 / 液态张力弯液面反射（Meniscus Specular Rim）
                puddleShape
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.96),
                                Color(red: 0.70, green: 0.87, blue: 1.0).opacity(0.58 + 0.24 * clamped),
                                Color(red: 0.12, green: 0.22, blue: 0.34).opacity(0.18 - 0.06 * clamped)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1.05 + 0.65 * clamped
                    )

                // 4. 液态内部次级焦散高光（液体摊平在玻璃上的润湿折射感）
                if clamped > 0.20 {
                    puddleShape
                        .strokeBorder(Color.white.opacity(0.52 * clamped), lineWidth: 2.2)
                        .blur(radius: 1.3)
                        .padding(1.5)
                        .mask(
                            LinearGradient(
                                colors: [Color.white, Color.clear, Color.white.opacity(0.42)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .allowsHitTesting(false)
                }
            }
        }
        .shadow(
            color: Color(red: 0.06, green: 0.12, blue: 0.20).opacity(0.11 + 0.06 * clamped),
            radius: 4 + 7 * clamped,
            x: 0,
            y: 2 + 3 * clamped
        )
        .shadow(
            color: Color(red: 0.04, green: 0.09, blue: 0.16).opacity(0.06),
            radius: 1.5,
            x: 0,
            y: 1
        )
    }

    @ViewBuilder
    private func glassBody(puddleShape: LiquidPuddleShape, clamped: CGFloat) -> some View {
        puddleShape
            .fill(.regularMaterial)
            .overlay(
                puddleShape.fill(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.64 - 0.14 * clamped),
                            Color(red: 0.90, green: 0.95, blue: 1.0).opacity(0.42 + 0.14 * clamped),
                            accentTint.opacity(0.03 + 0.06 * clamped)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            )
    }
}

private struct GlassOpticalShaderModifier: ViewModifier {
    let size: SIMD2<Float>
    let elapsed: Float
    let morphProgress: Float
    let shear: CGSize
    let rippleAge: Float
    let rippleOrigin: CGPoint
    let seed: Float
    let rainIntensity: Float

    func body(content: Content) -> some View {
        if morphProgress < 0.05 {
            content.layerEffect(
                ShaderLibrary.hardRainGlassShader(
                    .float2(size.x, size.y),
                    .float(elapsed),
                    .float(seed),
                    .float(rainIntensity)
                ),
                maxSampleOffset: CGSize(width: 14, height: 14)
            )
        } else {
            content.layerEffect(
                ShaderLibrary.liquidDropletWindowShader(
                    .float2(size.x, size.y),
                    .float(elapsed),
                    .float(morphProgress),
                    .float2(Float(shear.width), Float(shear.height)),
                    .float(rippleAge),
                    .float2(Float(rippleOrigin.x), Float(rippleOrigin.y)),
                    .float(seed)
                ),
                maxSampleOffset: CGSize(width: 22, height: 22)
            )
        }
    }
}

/// 围绕液态窗口边缘汇聚与尾随的微水珠层：带独立高光点、下缘焦散弧与接触阴影。
private struct CoalescingSatelliteDropsOverlay: View {
    let morphProgress: CGFloat
    let shear: CGSize
    let time: Double
    let seed: UInt64

    var body: some View {
        Canvas { ctx, size in
            guard size.width > 24, size.height > 24 else { return }
            let m = Double(max(0.0, min(1.0, morphProgress)))
            let cx = size.width * 0.5
            let cy = size.height * 0.5
            let rx = size.width * 0.5
            let ry = size.height * 0.5
            let dragLagX = max(-18.0, min(18.0, Double(shear.width) * 0.24))
            let dragLagY = max(-18.0, min(18.0, Double(shear.height) * 0.24))

            var state = seed == 0 ? 0x243F_6A88_85A3_08D3 : seed
            func nextUnit() -> Double {
                state = state &* 6364136223846793005 &+ 1442695040888963407
                return Double((state >> 16) & 0xFFFF) / 65535.0
            }

            let count = 7
            for idx in 0..<count {
                let u = nextUnit()
                let v = nextUnit()
                let baseAngle = (Double(idx) / Double(count)) * .pi * 2.0 + u * 0.55
                let osc = sin(time * 0.9 + Double(idx) * 1.3) * 0.04
                let angle = baseAngle + osc

                // 随 morphProgress 0->1 从外围流向大水滴弯液面边缘并融合
                let radialFactor = (1.10 - 0.14 * m) + v * 0.06
                let px = cx + cos(angle) * rx * radialFactor - dragLagX * (0.45 + 0.55 * v)
                let py = cy + sin(angle) * ry * radialFactor - dragLagY * (0.45 + 0.55 * v)
                let radius = (2.2 + 2.6 * v) * min(1.0, m * 1.25)

                let dropRect = CGRect(x: px - radius, y: py - radius * 0.92, width: radius * 2.0, height: radius * 1.84)
                let dropPath = Path(ellipseIn: dropRect)

                // 接触暗影
                let shadowRect = dropRect.offsetBy(dx: 0.4, dy: 1.0)
                ctx.fill(Path(ellipseIn: shadowRect), with: .color(Color(red: 0.08, green: 0.16, blue: 0.26).opacity(0.18 * m)))

                // 晶莹微水珠体与焦散边框
                ctx.fill(dropPath, with: .color(Color(red: 0.84, green: 0.93, blue: 1.0).opacity(0.44 * m)))
                ctx.stroke(
                    dropPath,
                    with: .linearGradient(
                        Gradient(colors: [
                            Color.white.opacity(0.95 * m),
                            Color(red: 0.65, green: 0.86, blue: 1.0).opacity(0.68 * m)
                        ]),
                        startPoint: CGPoint(x: dropRect.minX, y: dropRect.minY),
                        endPoint: CGPoint(x: dropRect.maxX, y: dropRect.maxY)
                    ),
                    lineWidth: 0.85
                )

                // 上左高光点
                let spec = CGRect(x: px - radius * 0.46, y: py - radius * 0.48, width: radius * 0.48, height: radius * 0.40)
                ctx.fill(Path(ellipseIn: spec), with: .color(Color.white.opacity(0.96 * m)))
            }
        }
    }
}

/// 不可移动 UI 组件专用的硬质雨水淋溅玻璃（`morphProgress == 0.0`）。
public struct HardRainGlassSurface: View {
    public let cornerRadius: CGFloat
    public let accentTint: Color
    public let rainSeed: UInt64
    public let rainIntensity: Double

    public init(
        cornerRadius: CGFloat = 8,
        accentTint: Color = YuewenTheme.Colors.swissCobalt,
        rainSeed: UInt64 = 0x517C_C1B7_2722_0A95,
        rainIntensity: Double = 0.78
    ) {
        self.cornerRadius = cornerRadius
        self.accentTint = accentTint
        self.rainSeed = rainSeed
        self.rainIntensity = rainIntensity
    }

    public var body: some View {
        RigidToLiquidMorphSurface(
            morphProgress: 0.0,
            cornerRadius: cornerRadius,
            shear: .zero,
            accentTint: accentTint,
            rainSeed: rainSeed,
            rainIntensity: rainIntensity
        )
    }
}

/// 可随意移动 UI 组件专用的摊平液态水滴玻璃（`morphProgress == 1.0`）。
public struct LiquidPuddleSurface: View {
    public let shear: CGSize
    public let accentTint: Color
    public let seed: UInt64
    public let rippleDate: Date?
    public let rippleOrigin: CGPoint

    public init(
        shear: CGSize = .zero,
        accentTint: Color = YuewenTheme.Colors.swissCobalt,
        seed: UInt64 = 0x243F_6A88_85A3_08D3,
        rippleDate: Date? = nil,
        rippleOrigin: CGPoint = CGPoint(x: 0.5, y: 0.5)
    ) {
        self.shear = shear
        self.accentTint = accentTint
        self.seed = seed
        self.rippleDate = rippleDate
        self.rippleOrigin = rippleOrigin
    }

    public var body: some View {
        RigidToLiquidMorphSurface(
            morphProgress: 1.0,
            cornerRadius: 18,
            shear: shear,
            accentTint: accentTint,
            rainSeed: seed,
            rippleDate: rippleDate,
            rippleOrigin: rippleOrigin
        )
    }
}
