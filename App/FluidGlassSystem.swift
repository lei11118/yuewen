import SwiftUI
import UIKit

#if targetEnvironment(simulator)
private let rainBackdropFrameInterval: TimeInterval = 1.0 / 6.0
private let dropletActiveFrameInterval: TimeInterval = 1.0 / 12.0
#else
private let rainBackdropFrameInterval: TimeInterval = 1.0 / 30.0
private let dropletActiveFrameInterval: TimeInterval = 1.0 / 60.0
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

                // 窗外远景天际深度渐变层（无离屏模糊开销，为雨滴折射提供真实轮廓深度）
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    LinearGradient(
                        colors: [
                            Color.clear,
                            horizonTint.opacity(0.45),
                            horizonTint
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: h * 0.36)
                }

                // 多景深漫射散景光斑（雨夜灯火 / 晨雾微光 / 咖啡馆暖灯）
                ForEach(bokehOrbs.indices, id: \.self) { idx in
                    let orb = bokehOrbs[idx]
                    let driftX = sin(time * orb.speed + Double(idx) * 1.4) * 16.0
                    let driftY = cos(time * orb.speed * 0.78 + Double(idx) * 2.1) * 12.0
                    let pulse = 0.88 + 0.12 * sin(time * 0.85 + Double(idx) * 1.9)
                    let softRadius = orb.radius * 1.15
                    Circle()
                        .fill(
                            RadialGradient(
                                stops: [
                                    .init(color: orb.color.opacity(orb.opacity * pulse), location: 0.0),
                                    .init(color: orb.color.opacity(orb.opacity * 0.62 * pulse), location: 0.36),
                                    .init(color: orb.color.opacity(orb.opacity * 0.20 * pulse), location: 0.70),
                                    .init(color: Color.clear, location: 1.0)
                                ],
                                center: .center,
                                startRadius: 2,
                                endRadius: softRadius
                            )
                        )
                        .frame(width: softRadius * 2, height: softRadius * 2)
                        .position(
                            x: orb.normalizedPos.x * w + driftX,
                            y: orb.normalizedPos.y * h + driftY
                        )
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

    private var bokehOrbs: [(normalizedPos: CGPoint, radius: CGFloat, color: Color, opacity: Double, speed: Double)] {
        switch preset {
        case .pureFrostedWhite:
            return [
                (CGPoint(x: 0.18, y: 0.20), 210, .white, 0.75, 0.18),
                (CGPoint(x: 0.76, y: 0.32), 160, Color(red: 0.72, green: 0.88, blue: 1.0), 0.45, 0.14),
                (CGPoint(x: 0.42, y: 0.78), 190, Color(red: 0.85, green: 0.93, blue: 1.0), 0.50, 0.12),
                (CGPoint(x: 0.86, y: 0.80), 130, Color(red: 0.98, green: 0.95, blue: 0.88), 0.40, 0.20)
            ]
        case .rainMistSlate:
            return [
                (CGPoint(x: 0.22, y: 0.26), 170, Color(red: 0.88, green: 0.95, blue: 1.0), 0.55, 0.16),
                (CGPoint(x: 0.74, y: 0.54), 140, Color(red: 0.98, green: 0.88, blue: 0.72), 0.32, 0.12),
                (CGPoint(x: 0.56, y: 0.18), 200, .white, 0.48, 0.10),
                (CGPoint(x: 0.28, y: 0.76), 115, Color(red: 0.58, green: 0.82, blue: 0.98), 0.36, 0.18)
            ]
        case .warmParchmentFrost:
            return [
                (CGPoint(x: 0.20, y: 0.24), 190, Color(red: 1.0, green: 0.94, blue: 0.82), 0.68, 0.15),
                (CGPoint(x: 0.78, y: 0.42), 145, Color(red: 1.0, green: 0.78, blue: 0.46), 0.42, 0.19),
                (CGPoint(x: 0.46, y: 0.72), 170, Color(red: 0.98, green: 0.88, blue: 0.74), 0.50, 0.12)
            ]
        case .deepNordicGlass:
            return [
                (CGPoint(x: 0.18, y: 0.28), 110, Color(red: 1.0, green: 0.74, blue: 0.38), 0.58, 0.22),
                (CGPoint(x: 0.34, y: 0.68), 85, Color(red: 0.98, green: 0.64, blue: 0.32), 0.48, 0.16),
                (CGPoint(x: 0.74, y: 0.24), 150, Color(red: 0.36, green: 0.72, blue: 1.0), 0.52, 0.14),
                (CGPoint(x: 0.82, y: 0.72), 125, Color(red: 0.48, green: 0.85, blue: 0.95), 0.44, 0.20),
                (CGPoint(x: 0.54, y: 0.50), 95, Color(red: 1.0, green: 0.85, blue: 0.58), 0.35, 0.13)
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

/// 连续圆矩形轮廓（保持既有参数签名兼容，统一输出连续曲率 `RoundedRectangle`）。
public struct LiquidPuddleShape: InsettableShape {
    public var morphProgress: CGFloat
    public var cornerRadius: CGFloat
    public var shear: CGSize
    public var seed: Double
    public var phase: Double
    private var insetAmount: CGFloat = 0

    public init(
        morphProgress: CGFloat = 1.0,
        cornerRadius: CGFloat = 14,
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
        return RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).path(in: rect)
    }
}

/// 苹果 iOS 26 液态玻璃与物理水滴透光度层级。
public enum GlassClarity: Sendable {
    /// 自适应可读液态玻璃（适合大卡片、系统面板与浮动大窗）
    case adaptive
    /// 高通透清澈水滴液态玻璃（最大程度透出背后实景折射与色散，适合胶囊、工具瓣、浮条）
    case clearWater
}

/// 真实物理即时演算圆矩形液态水滴玻璃：
/// - 底层采用苹果 iOS 26 原生 `.glassEffect(_:in:)`（由系统合成器实时折射窗口背后的真实文字、PDF 与窗外光影）；
/// - 叠加层采用自研 Metal `waterDropOpticsOverlayShader` 实时演算连续圆矩形 3D 弯液面法线、Schlick Fresnel 掠射反光、Cauchy 色散虹边、下缘聚焦焦散弧与交互阻尼毛细涟漪。
public struct RigidToLiquidMorphSurface: View {
    public let morphProgress: CGFloat
    public let cornerRadius: CGFloat
    public let shear: CGSize
    public let accentTint: Color
    public let rainSeed: UInt64
    public let rippleDate: Date?
    public let rippleOrigin: CGPoint
    public let rainIntensity: Double
    public let clarity: GlassClarity
    public let isInteractive: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var animationEpoch = Date()

    public init(
        morphProgress: CGFloat,
        cornerRadius: CGFloat = 14,
        shear: CGSize = .zero,
        accentTint: Color = YuewenTheme.Colors.swissCobalt,
        rainSeed: UInt64 = 0x517C_C1B7_2722_0A95,
        rippleDate: Date? = nil,
        rippleOrigin: CGPoint = CGPoint(x: 0.5, y: 0.5),
        rainIntensity: Double = 0.78,
        clarity: GlassClarity = .adaptive,
        isInteractive: Bool = true
    ) {
        self.morphProgress = morphProgress
        self.cornerRadius = cornerRadius
        self.shear = shear
        self.accentTint = accentTint
        self.rainSeed = rainSeed
        self.rippleDate = rippleDate
        self.rippleOrigin = rippleOrigin
        self.rainIntensity = rainIntensity
        self.clarity = clarity
        self.isInteractive = isInteractive
    }

    private var resolvedGlass: Glass {
        let base: Glass = switch clarity {
        case .adaptive:
            .regular.tint(accentTint.opacity(0.04))
        case .clearWater:
            .clear.tint(Color.white.opacity(0.06))
        }
        return isInteractive ? base.interactive() : base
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
        let rectShape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        Color.clear
            .glassEffect(resolvedGlass, in: rectShape)
            .overlay {
                GeometryReader { geo in
                    let w = Float(max(2.0, geo.size.width))
                    let h = Float(max(2.0, geo.size.height))

                    Rectangle()
                        .fill(Color.white.opacity(0.001))
                        .colorEffect(
                            ShaderLibrary.waterDropOpticsOverlayShader(
                                .float2(w, h),
                                .float(Float(cornerRadius)),
                                .float(Float(elapsed)),
                                .float(Float(clamped)),
                                .float2(Float(shear.width), Float(shear.height)),
                                .float(Float(rippleAge)),
                                .float2(Float(rippleOrigin.x), Float(rippleOrigin.y)),
                                .float(Float(rainIntensity)),
                                .float(seedFloat)
                            )
                        )
                        .clipShape(rectShape)
                        .allowsHitTesting(false)
                }
            }
            .shadow(
                color: Color.black.opacity(0.10),
                radius: 10 + 6 * clamped,
                x: 0,
                y: 4 + 2 * clamped
            )
    }
}

/// 不可移动 UI 组件专用的硬质雨水淋溅液态玻璃（`morphProgress == 0.0`）。
public struct HardRainGlassSurface: View {
    public let cornerRadius: CGFloat
    public let accentTint: Color
    public let rainSeed: UInt64
    public let rainIntensity: Double

    public init(
        cornerRadius: CGFloat = 12,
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
            rainIntensity: rainIntensity,
            clarity: .adaptive,
            isInteractive: true
        )
    }
}

/// 可随意移动 UI 组件专用的圆矩形高透水滴液态玻璃（`morphProgress == 1.0`）。
public struct LiquidPuddleSurface: View {
    public let cornerRadius: CGFloat
    public let shear: CGSize
    public let accentTint: Color
    public let seed: UInt64
    public let rippleDate: Date?
    public let rippleOrigin: CGPoint
    public let clarity: GlassClarity

    public init(
        cornerRadius: CGFloat = 16,
        shear: CGSize = .zero,
        accentTint: Color = YuewenTheme.Colors.swissCobalt,
        seed: UInt64 = 0x243F_6A88_85A3_08D3,
        rippleDate: Date? = nil,
        rippleOrigin: CGPoint = CGPoint(x: 0.5, y: 0.5),
        clarity: GlassClarity = .clearWater
    ) {
        self.cornerRadius = cornerRadius
        self.shear = shear
        self.accentTint = accentTint
        self.seed = seed
        self.rippleDate = rippleDate
        self.rippleOrigin = rippleOrigin
        self.clarity = clarity
    }

    public var body: some View {
        RigidToLiquidMorphSurface(
            morphProgress: 1.0,
            cornerRadius: cornerRadius,
            shear: shear,
            accentTint: accentTint,
            rainSeed: seed,
            rippleDate: rippleDate,
            rippleOrigin: rippleOrigin,
            clarity: clarity,
            isInteractive: true
        )
    }
}
