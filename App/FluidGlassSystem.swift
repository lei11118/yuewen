import SwiftUI
import UIKit

/// 植物宣纸微观纤维底纹生成器（预乘 Alpha 严格对齐，深浅底布均无噪点）。
public enum FrostedGrainTextureProvider {
    public static let tileImage: UIImage = {
        let size = 96
        let bytesPerRow = size * 4
        var pixels = [UInt8](repeating: 0, count: size * bytesPerRow)
        var state: UInt64 = 0x5945_5745_4E37
        for i in 0..<(size * size) {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            let hi = Int((state >> 48) & 0xFF)
            let isBrightFiber = hi > 168
            let alpha: UInt8 = UInt8(((state >> 24) & 0x07) + 2) // 2...9 细腻微纤维
            let rVal: UInt8 = isBrightFiber ? alpha : 0
            let gVal: UInt8 = isBrightFiber ? UInt8((Int(alpha) * 240) / 255) : UInt8(Int(alpha) / 2)
            let bVal: UInt8 = isBrightFiber ? UInt8((Int(alpha) * 215) / 255) : UInt8(Int(alpha) / 3)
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
            return "素白纸感"
        case .rainMistSlate:
            return "竹雾石青"
        case .warmParchmentFrost:
            return "杏宣日光"
        case .deepNordicGlass:
            return "深林松墨"
        case .customPhoto:
            return "自选映衬"
        }
    }

    var botanicalSubtitle: String {
        switch self {
        case .pureFrostedWhite:
            return "清晰锐利 · 日间明纸衬底"
        case .rainMistSlate:
            return "雾色石青 · 柔和护目衬底"
        case .warmParchmentFrost:
            return "微橙暖杏 · 日光阅读宣纸"
        case .deepNordicGlass:
            return "暗调墨绿 · 深色典藏主桌板"
        case .customPhoto:
            return "自选画作 · 锐边暗格衬底"
        }
    }
}

/// 跃文 V8.0 · 严选双色建筑板岩/宣纸底布画布
public struct FrostedBackdropCanvas: View {
    public let preset: BackdropPreset
    public let palettePreset: YuewenPalettePreset
    public let customImageURL: URL?
    public let customImageToken: Int
    public let frostDensity: Double
    public let rainIntensity: Double
    public let isPaused: Bool
    public let diagnostics: DiagnosticsTracker?

    @State private var cachedCustomImage: UIImage?
    @Environment(\.colorScheme) private var colorScheme

    public init(
        preset: BackdropPreset,
        palettePreset: YuewenPalettePreset = .emeraldApricot,
        customImageURL: URL? = nil,
        customImageToken: Int = 0,
        frostDensity: Double = 0.72,
        rainIntensity: Double = 0.78,
        isPaused: Bool = false,
        diagnostics: DiagnosticsTracker? = nil
    ) {
        self.preset = preset
        self.palettePreset = palettePreset
        self.customImageURL = customImageURL
        self.customImageToken = customImageToken
        self.frostDensity = frostDensity
        self.rainIntensity = rainIntensity
        self.isPaused = isPaused
        self.diagnostics = diagnostics
    }

    private var customBackdropCacheKey: String {
        guard preset == .customPhoto, let customImageURL else { return "none" }
        return "\(customImageURL.path)#\(customImageToken)"
    }

    public var body: some View {
        let tokens = YuewenPaletteTokens.resolve(palettePreset)
        ZStack {
            ambientBaseGradient(tokens: tokens)

            if preset == .customPhoto, let uiImage = cachedCustomImage {
                GeometryReader { proxy in
                    Image(uiImage: uiImage)
                        .resizable()
                        .scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped()
                        .blur(radius: CGFloat(max(8.0, frostDensity * 30.0)))
                        .overlay(
                            tokens.groundColor.opacity(min(0.86, 0.36 + frostDensity * 0.44))
                        )
                }
                .transition(.opacity)
            }

            Image(uiImage: FrostedGrainTextureProvider.tileImage)
                .resizable(resizingMode: .tile)
                .opacity(colorScheme == .dark ? 0.14 : 0.24)
                .allowsHitTesting(false)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .onAppear {
            diagnostics?.registerBackdropCanvasMount(1)
        }
        .onDisappear {
            diagnostics?.registerBackdropCanvasMount(-1)
            cachedCustomImage = nil
        }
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
    private func ambientBaseGradient(tokens: YuewenPaletteTokens) -> some View {
        switch preset {
        case .deepNordicGlass:
            LinearGradient(
                colors: [
                    tokens.groundColor,
                    tokens.surfaceColor.opacity(0.65),
                    tokens.groundColor
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .rainMistSlate:
            LinearGradient(
                colors: [
                    Color(red: 0.902, green: 0.933, blue: 0.910),
                    Color(red: 0.859, green: 0.906, blue: 0.875)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .warmParchmentFrost:
            Color(red: 0.973, green: 0.937, blue: 0.882)
        case .pureFrostedWhite, .customPhoto:
            Color(red: 0.969, green: 0.953, blue: 0.914)
        }
    }
}

/// 棱角建筑形变轮廓（以精准斜切与非对称黄金比替代软胶囊）
public struct LiquidPuddleShape: InsettableShape {
    public var morphProgress: CGFloat
    public var cornerRadius: CGFloat
    public var shear: CGSize
    public var seed: Double
    public var phase: Double
    public var insetAmount: CGFloat = 0

    public init(
        morphProgress: CGFloat = 1.0,
        cornerRadius: CGFloat = YuewenMath.fib8,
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
        let chamfer = max(YuewenMath.fib3, min(YuewenMath.fib13, cornerRadius * 0.65))
        return ArchitecturalChamferShape(
            topLeading: 1,
            topTrailing: chamfer,
            bottomTrailing: 1,
            bottomLeading: max(2, chamfer * YuewenMath.invPhi)
        )
        .inset(by: insetAmount)
        .path(in: rect)
    }
}

public enum GlassClarity: Sendable {
    case adaptive
    case clearWater
}

/// 跃文 V8.0 · 锋锐建筑棱角磨砂浮层（1pt 锐利边界 + 内嵌双色微线 + 零糊感）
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
        cornerRadius: CGFloat = YuewenMath.fib13,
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
        let bevel = max(YuewenMath.fib5, min(YuewenMath.fib13, cornerRadius * 0.72))
        let shape = ArchitecturalChamferShape(
            topLeading: 1.5,
            topTrailing: bevel,
            bottomTrailing: 1.5,
            bottomLeading: max(YuewenMath.fib3, (bevel * YuewenMath.invPhi).rounded())
        )
        let isDark = (colorScheme == .dark)
        let surfaceFillOpacity: Double = switch clarity {
        case .adaptive:
            isDark ? (0.97 - Double(m) * 0.02) : (0.97 - Double(m) * 0.02)
        case .clearWater:
            isDark ? 0.78 : 0.80
        }

        shape
            .fill(.regularMaterial)
            .overlay(
                shape.fill(YuewenTheme.Colors.porcelainSurface.opacity(surfaceFillOpacity))
            )
            .overlay(
                shape.strokeBorder(
                    isDark ? YuewenTheme.Colors.strongBorder : YuewenTheme.Colors.strongBorder.opacity(0.65),
                    lineWidth: 1.05
                )
            )
            .overlay(
                shape.inset(by: 2.5).strokeBorder(
                    accentTint.opacity(isDark ? 0.24 : 0.14),
                    lineWidth: 0.6
                )
            )
            .shadow(
                color: Color.black.opacity(isDark ? 0.34 : 0.10),
                radius: 2.5,
                x: 1.5,
                y: 2.0
            )
    }
}

/// 静态结构化锐角卡片容器（1pt 硬朗分界线 + 双色阶叠底）
public struct HardRainGlassSurface: View {
    public let cornerRadius: CGFloat
    public let accentTint: Color
    public let rainSeed: UInt64
    public let rainIntensity: Double

    @Environment(\.colorScheme) private var colorScheme

    public init(
        cornerRadius: CGFloat = YuewenMath.fib8,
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
        let bevel = max(YuewenMath.fib5, min(YuewenMath.fib13, cornerRadius))
        let shape = ArchitecturalChamferShape(
            topLeading: 1,
            topTrailing: bevel,
            bottomTrailing: 1,
            bottomLeading: max(YuewenMath.fib3, (bevel * YuewenMath.invPhi).rounded())
        )
        let isDark = (colorScheme == .dark)

        shape
            .fill(YuewenTheme.Colors.porcelainSurface)
            .overlay(
                shape.strokeBorder(
                    isDark ? YuewenTheme.Colors.strongBorder : YuewenTheme.Colors.hairlineBorder,
                    lineWidth: 1.0
                )
            )
            .shadow(
                color: Color.black.opacity(isDark ? 0.24 : 0.05),
                radius: 1.5,
                x: 1.0,
                y: 1.5
            )
    }
}

/// 浮动弹窗专用锐角容器
public struct LiquidPuddleSurface: View {
    public let cornerRadius: CGFloat
    public let shear: CGSize
    public let accentTint: Color
    public let seed: UInt64
    public let rippleDate: Date?
    public let rippleOrigin: CGPoint
    public let clarity: GlassClarity

    public init(
        cornerRadius: CGFloat = YuewenMath.fib8,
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
            morphProgress: 0.96,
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
