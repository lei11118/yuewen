import SwiftUI
import UIKit

/// 植物宣纸微观纤维底纹生成器（预乘 Alpha 严格对齐，深浅绿调底布均无灰白噪点）。
public enum FrostedGrainTextureProvider {
    public static let tileImage: UIImage = {
        let size = 96
        let bytesPerRow = size * 4
        var pixels = [UInt8](repeating: 0, count: size * bytesPerRow)
        var state: UInt64 = 0x5945_5745_4E37
        for i in 0..<(size * size) {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            let hi = Int((state >> 48) & 0xFF)
            let isBrightFiber = hi > 165
            let alpha: UInt8 = UInt8(((state >> 24) & 0x09) + 3) // 3...12 柔和透明度
            // 浅绿灰纤维预乘色值：严格满足 RGB <= A
            let rVal: UInt8 = isBrightFiber ? alpha : 0
            let gVal: UInt8 = isBrightFiber ? alpha : UInt8(Int(alpha) / 2)
            let bVal: UInt8 = isBrightFiber ? UInt8((Int(alpha) * 235) / 255) : UInt8(Int(alpha) / 3)
            let off = i * 4
            pixels[off + 0] = rVal
            pixels[off + 1] = gVal
            pixels[off + 2] = bVal
            pixels[off + 3] = alpha
        }
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
              let cg = CGImage(
                width: size,
                height: size,
                bitsPerComponent: 8,
                bitsPerPixel: 32,
                bytesPerRow: bytesPerRow,
                space: colorSpace,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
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

public extension BackdropPreset {
    /// 与预设氛围严格联动的系统明暗色彩倾向，避免浅字配浅底或深字配深底。
    var preferredColorScheme: ColorScheme {
        switch self {
        case .deepNordicGlass:
            return .dark
        case .pureFrostedWhite, .rainMistSlate, .warmParchmentFrost, .customPhoto:
            return .light
        }
    }

    var botanicalTitle: String {
        switch self {
        case .pureFrostedWhite:
            return "素瓷晨露"
        case .rainMistSlate:
            return "烟雨竹雾"
        case .warmParchmentFrost:
            return "宣纸日光"
        case .deepNordicGlass:
            return "松烟夜读"
        case .customPhoto:
            return "自选映衬"
        }
    }

    var botanicalSubtitle: String {
        switch self {
        case .pureFrostedWhite:
            return "白瓷清透 · 浅翠边缘微晕"
        case .rainMistSlate:
            return "雾色青竹 · 护眼柔和绿韵"
        case .warmParchmentFrost:
            return "温润米白 · 日光植物宣纸"
        case .deepNordicGlass:
            return "深林松烟 · 暗夜翡翠护目"
        case .customPhoto:
            return "自选画作 · 柔化玻璃衬底"
        }
    }
}

/// 跃文 · 植物白绿静谧光影衬底（支持异步解码自选底图、零闲置重绘耗能）。
public struct FrostedBackdropCanvas: View {
    public let preset: BackdropPreset
    public let customImageURL: URL?
    public let customImageToken: Int
    public let frostDensity: Double
    public let rainIntensity: Double
    public let isPaused: Bool

    @State private var cachedCustomImage: UIImage?
    @Environment(\.colorScheme) private var colorScheme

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

    private var customBackdropCacheKey: String {
        guard preset == .customPhoto, let customImageURL else { return "none" }
        return "\(customImageURL.path)#\(customImageToken)"
    }

    public var body: some View {
        ZStack {
            ambientBaseGradient

            if preset == .customPhoto, let uiImage = cachedCustomImage {
                GeometryReader { proxy in
                    Image(uiImage: uiImage)
                        .resizable()
                        .scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped()
                        .blur(radius: CGFloat(max(8.0, frostDensity * 34.0)))
                        .overlay(
                            Color(red: 0.96, green: 0.99, blue: 0.96)
                                .opacity(min(0.84, 0.36 + frostDensity * 0.44))
                        )
                }
                .transition(.opacity)
            }

            // 极轻微纸张纤维感，不与文字和 3D 植物花瓣抢视觉焦点
            Image(uiImage: FrostedGrainTextureProvider.tileImage)
                .resizable(resizingMode: .tile)
                .opacity(colorScheme == .dark ? 0.10 : 0.22)
                .allowsHitTesting(false)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .task(id: customBackdropCacheKey) {
            guard preset == .customPhoto, let url = customImageURL else {
                cachedCustomImage = nil
                return
            }
            let decoded = await Task.detached(priority: .utility) { () -> UIImage? in
                guard let data = try? Data(contentsOf: url) else { return nil }
                return UIImage(data: data)
            }.value
            if !Task.isCancelled {
                withAnimation(YuewenMotion.gentleSettle) {
                    cachedCustomImage = decoded
                }
            }
        }
    }

    @ViewBuilder
    private var ambientBaseGradient: some View {
        switch preset {
        case .pureFrostedWhite:
            ZStack {
                LinearGradient(
                    colors: [
                        Color(red: 0.984, green: 0.994, blue: 0.984),
                        Color(red: 0.949, green: 0.976, blue: 0.955),
                        Color(red: 0.973, green: 0.988, blue: 0.974)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                RadialGradient(
                    colors: [
                        Color(red: 0.855, green: 0.937, blue: 0.882).opacity(0.42),
                        Color.clear
                    ],
                    center: .bottomTrailing,
                    startRadius: 40,
                    endRadius: 640
                )
                RadialGradient(
                    colors: [
                        Color.white.opacity(0.75),
                        Color.clear
                    ],
                    center: .topLeading,
                    startRadius: 20,
                    endRadius: 520
                )
            }

        case .rainMistSlate:
            ZStack {
                LinearGradient(
                    colors: [
                        Color(red: 0.914, green: 0.953, blue: 0.925),
                        Color(red: 0.855, green: 0.918, blue: 0.875),
                        Color(red: 0.941, green: 0.969, blue: 0.945)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                RadialGradient(
                    colors: [
                        Color(red: 0.24, green: 0.56, blue: 0.40).opacity(0.14),
                        Color.clear
                    ],
                    center: .bottomTrailing,
                    startRadius: 50,
                    endRadius: 580
                )
            }

        case .warmParchmentFrost:
            ZStack {
                LinearGradient(
                    colors: [
                        Color(red: 0.976, green: 0.976, blue: 0.941),
                        Color(red: 0.937, green: 0.957, blue: 0.910),
                        Color(red: 0.969, green: 0.973, blue: 0.933)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                RadialGradient(
                    colors: [
                        Color(red: 0.82, green: 0.72, blue: 0.42).opacity(0.12),
                        Color.clear
                    ],
                    center: .bottomTrailing,
                    startRadius: 30,
                    endRadius: 540
                )
            }

        case .deepNordicGlass:
            ZStack {
                LinearGradient(
                    colors: [
                        Color(red: 0.039, green: 0.094, blue: 0.067),
                        Color(red: 0.059, green: 0.145, blue: 0.102),
                        Color(red: 0.031, green: 0.078, blue: 0.055)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                RadialGradient(
                    colors: [
                        Color(red: 0.18, green: 0.48, blue: 0.34).opacity(0.24),
                        Color.clear
                    ],
                    center: .bottomTrailing,
                    startRadius: 40,
                    endRadius: 620
                )
            }

        case .customPhoto:
            LinearGradient(
                colors: [
                    Color(red: 0.969, green: 0.984, blue: 0.969),
                    Color(red: 0.922, green: 0.957, blue: 0.933)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }
}

/// 连续平滑圆矩形轮廓（严格遵循“所有 UI 采用圆矩形”准则，兼容形变剪裁接口）。
public struct LiquidPuddleShape: InsettableShape {
    public var morphProgress: CGFloat
    public var cornerRadius: CGFloat
    public var shear: CGSize
    public var seed: Double
    public var phase: Double
    public var insetAmount: CGFloat = 0

    public init(
        morphProgress: CGFloat = 1.0,
        cornerRadius: CGFloat = 16,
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

    public func path(in rect: CGRect) -> Path {
        let insetRect = rect.insetBy(dx: insetAmount, dy: insetAmount)
        guard insetRect.width > 1, insetRect.height > 1 else { return Path() }
        let clampedR = min(min(insetRect.width, insetRect.height) * 0.48, max(6, cornerRadius))
        return RoundedRectangle(cornerRadius: clampedR, style: .continuous).path(in: insetRect)
    }
}

/// 液态玻璃通透度语义层：默认采用高可读 `.adaptive`，避免正文上方的浮层透出乱字花屏。
public enum GlassClarity: Sendable {
    case adaptive
    case clearWater
}

/// 跃文 V7.0 · 植物翡翠素瓷与原生 iOS 26 Liquid Glass 无缝渐变表面：
/// - 消除了旧版 `< 0.05` 条件分支硬切造成的开窗首帧跳闪；
/// - 统一圆矩形几何 + 精细植物翡翠高光描边，可交互态启用原生 `.glassEffect`。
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

    @Environment(\.colorScheme) private var colorScheme

    public init(
        morphProgress: CGFloat,
        cornerRadius: CGFloat = 16,
        shear: CGSize = .zero,
        accentTint: Color = YuewenTheme.Colors.botanicalEmerald,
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

    public var body: some View {
        let m = max(0, min(1, morphProgress))
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let isDark = (colorScheme == .dark)

        let baseGlassTint: Color = switch clarity {
        case .adaptive:
            isDark
                ? Color(red: 0.075, green: 0.165, blue: 0.120).opacity(0.68)
                : Color(red: 0.985, green: 0.996, blue: 0.985).opacity(0.64)
        case .clearWater:
            accentTint.opacity(isDark ? 0.18 : 0.08)
        }

        let staticBaseOpacity = max(0.28, 1.0 - m * 0.72)
        let glassOverlayOpacity = min(1.0, 0.35 + m * 0.65)

        let basePorcelain = shape
            .fill(YuewenTheme.Colors.paperSurface)
            .overlay(
                shape.strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(isDark ? 0.22 : 0.85),
                            accentTint.opacity(isDark ? 0.34 : 0.22)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.95
                )
            )

        ZStack {
            basePorcelain
                .opacity(staticBaseOpacity)

            Group {
                switch clarity {
                case .adaptive:
                    if isInteractive {
                        Color.clear
                            .glassEffect(.regular.tint(baseGlassTint).interactive(), in: shape)
                    } else {
                        Color.clear
                            .glassEffect(.regular.tint(baseGlassTint), in: shape)
                    }
                case .clearWater:
                    if isInteractive {
                        Color.clear
                            .glassEffect(.clear.tint(baseGlassTint).interactive(), in: shape)
                    } else {
                        Color.clear
                            .glassEffect(.clear.tint(baseGlassTint), in: shape)
                    }
                }
            }
            .overlay(
                shape.strokeBorder(
                    accentTint.opacity(isDark ? 0.32 : 0.16),
                    lineWidth: 0.8
                )
            )
            .opacity(glassOverlayOpacity)
        }
    }
}

/// 静态素瓷清玻璃容器（首页卡片、分类栏、设置段选、提示徽标统一载体）。
public struct HardRainGlassSurface: View {
    public let cornerRadius: CGFloat
    public let accentTint: Color
    public let rainSeed: UInt64
    public let rainIntensity: Double

    @Environment(\.colorScheme) private var colorScheme

    public init(
        cornerRadius: CGFloat = 14,
        accentTint: Color = YuewenTheme.Colors.botanicalEmerald,
        rainSeed: UInt64 = 0x517C_C1B7_2722_0A95,
        rainIntensity: Double = 0.78
    ) {
        self.cornerRadius = cornerRadius
        self.accentTint = accentTint
        self.rainSeed = rainSeed
        self.rainIntensity = rainIntensity
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let isDark = (colorScheme == .dark)

        shape
            .fill(
                LinearGradient(
                    colors: isDark
                        ? [
                            Color(red: 0.082, green: 0.176, blue: 0.129).opacity(0.92),
                            Color(red: 0.059, green: 0.137, blue: 0.098).opacity(0.88)
                        ]
                        : [
                            Color.white.opacity(0.92),
                            Color(red: 0.945, green: 0.976, blue: 0.953).opacity(0.88)
                        ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .overlay(
                shape
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(isDark ? 0.20 : 0.95),
                                accentTint.opacity(isDark ? 0.36 : 0.20),
                                YuewenTheme.Colors.sunflowerGold.opacity(isDark ? 0.22 : 0.12)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1.0
                    )
            )
            .shadow(
                color: accentTint.opacity(isDark ? 0.18 : 0.07),
                radius: 14,
                x: 0,
                y: 6
            )
    }
}

/// 液态玻璃浮层（胶囊、词义弹窗、划词工具条统一使用高可读 `.adaptive` 原生圆矩形玻璃）。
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
        accentTint: Color = YuewenTheme.Colors.botanicalEmerald,
        seed: UInt64 = 0x243F_6A88_85A3_08D3,
        rippleDate: Date? = nil,
        rippleOrigin: CGPoint = CGPoint(x: 0.5, y: 0.5),
        clarity: GlassClarity = .adaptive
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
            morphProgress: 0.95,
            cornerRadius: cornerRadius,
            shear: shear,
            accentTint: accentTint,
            rainSeed: seed,
            rippleDate: rippleDate,
            rippleOrigin: rippleOrigin,
            rainIntensity: 0.72,
            clarity: clarity,
            isInteractive: true
        )
    }
}
