import SwiftUI
import UIKit

/// 档案馆细腻纸张磨砂微纹理生成器（启动期生成一次并缓存为可平铺 128×128 Mineral Paper Texture，零实时能耗）。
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
                let r = UInt8((Int(mineral) * Int(alpha)) / 255)
                let g = r
                let b = UInt8((min(255, Int(mineral) + 4) * Int(alpha)) / 255)
                let idx = (y * size + x) * bytesPerPixel
                pixels[idx] = r
                pixels[idx + 1] = g
                pixels[idx + 2] = b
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

/// 澄净书斋背景画布（零耗能、零闪烁、适配全天候无眩光阅读与自定义照片柔光）：
/// - `pureFrostedWhite`: 素宣微光（Warm Archival Ivory `#F7F6F2` → `#EFECE5`）
/// - `rainMistSlate`: 青雾砚台（Nordic Slate `#E6ECF1` → `#D9E2EA`）
/// - `warmParchmentFrost`: 古籍羊皮（Warm Parchment `#F5EFE4` → `#EAE0CF`）
/// - `deepNordicGlass`: 墨夜静读（Midnight Ink `#10141A` → `#18202B`）
/// - `customPhoto`: 自定义摄影底图配以书斋柔光磨砂薄纱
public struct FrostedBackdropCanvas: View {
    public let preset: BackdropPreset
    public let customImageURL: URL?
    public let customImageToken: Int
    public let frostDensity: Double
    public let rainIntensity: Double
    public let isPaused: Bool

    @State private var cachedCustomImage: UIImage?
    @State private var cachedCustomKey: String = ""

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

    private var customImageLoadKey: String {
        guard preset == .customPhoto, let customImageURL else { return "" }
        return "\(customImageURL.path)#\(customImageToken)"
    }

    public var body: some View {
        ZStack {
            baseLayer

            // 书斋顶部侧窗自然漫射柔光层
            RadialGradient(
                colors: [
                    skylightColor.opacity(0.28 + 0.16 * rainIntensity),
                    skylightColor.opacity(0.06),
                    Color.clear
                ],
                center: .topLeading,
                startRadius: 20,
                endRadius: 960
            )
            .allowsHitTesting(false)

            // 右下角沉稳墨韵压暗，增强浮动液态玻璃与阅读纸张的景深层次
            RadialGradient(
                colors: [
                    depthShadowTint.opacity(0.14 + 0.08 * frostDensity),
                    Color.clear
                ],
                center: .bottomTrailing,
                startRadius: 40,
                endRadius: 880
            )
            .allowsHitTesting(false)

            // 细腻矿物纸纹颗粒（零实时能耗）
            Image(uiImage: FrostedGrainTextureProvider.tileImage)
                .resizable(resizingMode: .tile)
                .opacity(0.16 + frostDensity * 0.24)
                .allowsHitTesting(false)
        }
        .ignoresSafeArea()
        .task(id: customImageLoadKey) {
            let key = customImageLoadKey
            guard !key.isEmpty, let path = customImageURL?.path else {
                cachedCustomImage = nil
                cachedCustomKey = ""
                return
            }
            if cachedCustomKey == key, cachedCustomImage != nil { return }
            let loaded: UIImage? = await Task.detached(priority: .userInitiated) {
                UIImage(contentsOfFile: path)
            }.value
            guard !Task.isCancelled else { return }
            cachedCustomImage = loaded
            cachedCustomKey = key
        }
    }

    @ViewBuilder
    private var baseLayer: some View {
        if preset == .customPhoto,
           let uiImage = cachedCustomImage {
            GeometryReader { geo in
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()
                    .overlay(
                        Rectangle()
                            .fill(.ultraThinMaterial)
                            .opacity(0.32 + frostDensity * 0.56)
                    )
                    .overlay(
                        Color.white.opacity(0.10 + frostDensity * 0.18)
                    )
                    .id(cachedCustomKey)
            }
        } else {
            LinearGradient(
                colors: studioColors,
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }

    private var studioColors: [Color] {
        switch preset {
        case .pureFrostedWhite:
            return [
                Color(red: 0.969, green: 0.965, blue: 0.949), // #F7F6F2 Archival Ivory
                Color(red: 0.953, green: 0.945, blue: 0.922),
                Color(red: 0.937, green: 0.925, blue: 0.898)  // #EFECE5
            ]
        case .rainMistSlate:
            return [
                Color(red: 0.902, green: 0.925, blue: 0.945), // #E6ECF1 Nordic Slate
                Color(red: 0.878, green: 0.906, blue: 0.933),
                Color(red: 0.851, green: 0.886, blue: 0.918)  // #D9E2EA
            ]
        case .warmParchmentFrost:
            return [
                Color(red: 0.961, green: 0.937, blue: 0.894), // #F5EFE4 Warm Parchment
                Color(red: 0.937, green: 0.906, blue: 0.851),
                Color(red: 0.918, green: 0.878, blue: 0.812)  // #EAE0CF
            ]
        case .deepNordicGlass:
            return [
                Color(red: 0.063, green: 0.078, blue: 0.102), // #10141A Midnight Ink
                Color(red: 0.078, green: 0.102, blue: 0.137),
                Color(red: 0.094, green: 0.125, blue: 0.169)  // #18202B
            ]
        case .customPhoto:
            return [
                Color(red: 0.961, green: 0.957, blue: 0.945),
                Color(red: 0.925, green: 0.922, blue: 0.906)
            ]
        }
    }

    private var skylightColor: Color {
        switch preset {
        case .deepNordicGlass:
            return Color(red: 0.34, green: 0.56, blue: 0.82)
        case .warmParchmentFrost:
            return Color(red: 1.00, green: 0.96, blue: 0.88)
        default:
            return Color.white
        }
    }

    private var depthShadowTint: Color {
        switch preset {
        case .deepNordicGlass:
            return Color.black
        case .warmParchmentFrost:
            return Color(red: 0.42, green: 0.34, blue: 0.24)
        default:
            return Color(red: 0.22, green: 0.30, blue: 0.40)
        }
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

/// 苹果 iOS 26 液态玻璃透光度层级。
public enum GlassClarity: Sendable {
    /// 自适应可读液态玻璃（适合大卡片、系统面板与浮动大窗）
    case adaptive
    /// 高通透清澈水滴液态玻璃（最大程度透出背后实景折射，适合胶囊、工具瓣、浮条）
    case clearWater
}

/// 触感书纸玻璃与原生 iOS 26 Liquid Glass 统一表面容器：
/// - `morphProgress < 0.05`：固定书库卡片与分段控件专用的**档案馆素纸玻璃**（`paperSurface` 微透柔光 + 0.6pt 顶光斜切线 + 柔和环境投影）；
/// - `morphProgress >= 0.05`：浮动交互控件专用的**纯正原生 iOS 26 Liquid Glass**（系统合成器实时折射背后正文与背景 + 极细顶部高光棱线）。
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

    private func resolvedGlass(clamped: CGFloat) -> Glass {
        let base: Glass = switch clarity {
        case .adaptive:
            if clamped < 0.5 {
                .regular.tint(YuewenTheme.Colors.paperSurface.opacity(max(0.03, 0.45 * (1.0 - Double(clamped) * 1.7))))
            } else {
                .regular.tint(accentTint.opacity(0.03))
            }
        case .clearWater:
            .clear.tint(Color.white.opacity(0.05))
        }
        return isInteractive ? base.interactive() : base
    }

    public var body: some View {
        let clamped = max(0.0, min(1.0, morphProgress))
        let rectShape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let topHighlightOpacity = 0.78 - (0.43 - 0.30 * rainIntensity) * Double(clamped)
        let midBorderColor = YuewenTheme.Colors.hairlineBorder.opacity(0.65 * (1.0 - Double(clamped)) + 0.16 * Double(clamped))

        Color.clear
            .glassEffect(resolvedGlass(clamped: clamped), in: rectShape)
            .overlay {
                rectShape
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(topHighlightOpacity),
                                midBorderColor,
                                Color.black.opacity(0.06)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.65
                    )
                    .allowsHitTesting(false)
            }
            .shadow(
                color: Color.black.opacity(0.05 + 0.04 * Double(clamped)),
                radius: 8 + 5 * clamped,
                x: 0,
                y: 3 + 2 * clamped
            )
    }
}

/// 不可移动 UI 组件专用的触感书纸玻璃（`morphProgress == 0.0`）。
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

/// 可随意移动 UI 组件专用的原生圆矩形 Liquid Glass（`morphProgress == 1.0`）。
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
