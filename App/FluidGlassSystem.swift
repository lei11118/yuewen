import SwiftUI
import UIKit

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

/// 白色磨砂纹理 + 用户可自定义底图合成背景层。
public struct FrostedBackdropCanvas: View {
    public let preset: BackdropPreset
    public let customImageURL: URL?
    public let customImageToken: Int
    public let frostDensity: Double

    public init(
        preset: BackdropPreset,
        customImageURL: URL? = nil,
        customImageToken: Int = 0,
        frostDensity: Double = 0.72
    ) {
        self.preset = preset
        self.customImageURL = customImageURL
        self.customImageToken = customImageToken
        self.frostDensity = frostDensity
    }

    public var body: some View {
        ZStack {
            baseLayer

            // 白色磨砂漫射柔光层（可由用户调节浓度，保证任何照片底图之上文字与玻璃边缘清晰高级）
            Rectangle()
                .fill(.ultraThinMaterial)
                .opacity(0.45 + frostDensity * 0.45)

            Color.white
                .opacity(preset == .deepNordicGlass ? (0.08 + frostDensity * 0.14) : (0.18 + frostDensity * 0.22))

            // 白色矿物微磨砂纹理平铺
            Image(uiImage: FrostedGrainTextureProvider.tileImage)
                .resizable(resizingMode: .tile)
                .opacity(0.65 + frostDensity * 0.35)
                .allowsHitTesting(false)
        }
        .ignoresSafeArea()
    }

    @ViewBuilder
    private var baseLayer: some View {
        if preset == .customPhoto,
           let customImageURL,
           let uiImage = UIImage(contentsOfFile: customImageURL.path) {
            GeometryReader { geo in
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()
                    .id("\(customImageURL.lastPathComponent)_\(customImageToken)")
            }
        } else {
            presetGradient
        }
    }

    private var presetGradient: some View {
        let colors: [Color] = switch preset {
        case .pureFrostedWhite:
            [
                Color(red: 0.945, green: 0.962, blue: 0.985),
                Color(red: 0.905, green: 0.934, blue: 0.968),
                Color(red: 0.972, green: 0.978, blue: 0.992)
            ]
        case .rainMistSlate:
            [
                Color(red: 0.635, green: 0.735, blue: 0.830),
                Color(red: 0.755, green: 0.828, blue: 0.890),
                Color(red: 0.875, green: 0.912, blue: 0.948)
            ]
        case .warmParchmentFrost:
            [
                Color(red: 0.965, green: 0.942, blue: 0.904),
                Color(red: 0.915, green: 0.888, blue: 0.842),
                Color(red: 0.968, green: 0.958, blue: 0.938)
            ]
        case .deepNordicGlass:
            [
                Color(red: 0.145, green: 0.215, blue: 0.290),
                Color(red: 0.215, green: 0.305, blue: 0.398),
                Color(red: 0.285, green: 0.382, blue: 0.475)
            ]
        case .customPhoto:
            [
                Color(red: 0.915, green: 0.942, blue: 0.972),
                Color(red: 0.865, green: 0.904, blue: 0.948)
            ]
        }

        return ZStack {
            LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
            RadialGradient(
                colors: [Color.white.opacity(0.65), Color.clear],
                center: .topLeading,
                startRadius: 20,
                endRadius: 720
            )
            RadialGradient(
                colors: [Color(red: 0.48, green: 0.70, blue: 0.88).opacity(preset == .pureFrostedWhite ? 0.12 : 0.22), Color.clear],
                center: .bottomTrailing,
                startRadius: 30,
                endRadius: 680
            )
        }
    }
}

/// 液态摊平水滴轮廓（非圆形水球！按有机弯液面与张力波瓣摊平在玻璃平面上，拖拽可产生物理剪切形变，随 `morphProgress` 0→1 与硬质直角玻璃真实连续形变）。
public struct LiquidPuddleShape: InsettableShape {
    public var morphProgress: CGFloat
    public var cornerRadius: CGFloat
    public var shear: CGSize
    public var seed: Double
    private var insetAmount: CGFloat = 0

    public init(
        morphProgress: CGFloat = 1.0,
        cornerRadius: CGFloat = 10,
        shear: CGSize = .zero,
        seed: Double = 1.7
    ) {
        self.morphProgress = morphProgress
        self.cornerRadius = cornerRadius
        self.shear = shear
        self.seed = seed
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
        let clampedShearX = Double(max(-16, min(16, shear.width * 0.14))) * Double(m)
        let clampedShearY = Double(max(-16, min(16, shear.height * 0.14))) * Double(m)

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

            // 有机摊平表面张力波瓣（保证边界绝无高频锯齿）
            let lobe = sin(theta * 3.0 + seed) * 0.55
                + cos(theta * 2.0 - seed * 0.6) * 0.30
                + sin(theta * 5.0 + seed * 1.3) * 0.15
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

        // Catmull-Rom 转闭合三次贝塞尔曲线，呈现光滑连续液体张力边界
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
/// - `morphProgress == 0.0`：不可移动组件专用的**硬质钢化玻璃 + 雨水淋溅**（微斜雨丝与分散静态溅落水珠，棱角利落倒角）。
/// - `morphProgress == 1.0`：可自由移动组件专用的**摊平液态水滴**（表面张力波瓣弯液面、聚集边缘高光、高透折光内缘）。
/// - `0.0 -> 1.0` 之间展示真实的形态融合动画：边角软化、散落雨滴随表面张力向边缘汇聚成统一液态弯液面。
public struct RigidToLiquidMorphSurface: View {
    public let morphProgress: CGFloat
    public let cornerRadius: CGFloat
    public let shear: CGSize
    public let accentTint: Color
    public let rainSeed: UInt64

    public init(
        morphProgress: CGFloat,
        cornerRadius: CGFloat = 10,
        shear: CGSize = .zero,
        accentTint: Color = YuewenTheme.Colors.swissCobalt,
        rainSeed: UInt64 = 0x517C_C1B7_2722_0A95
    ) {
        self.morphProgress = morphProgress
        self.cornerRadius = cornerRadius
        self.shear = shear
        self.accentTint = accentTint
        self.rainSeed = rainSeed
    }

    public var body: some View {
        let clamped = max(0.0, min(1.0, morphProgress))
        let puddleShape = LiquidPuddleShape(
            morphProgress: clamped,
            cornerRadius: cornerRadius,
            shear: shear,
            seed: Double(rainSeed % 997) * 0.017
        )

        ZStack {
            // 1. 光学磨砂底层与液态折光透底
            puddleShape
                .fill(.regularMaterial)
                .overlay(
                    puddleShape.fill(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.68 - 0.14 * clamped),
                                Color(red: 0.92, green: 0.96, blue: 1.0).opacity(0.46 + 0.12 * clamped),
                                accentTint.opacity(0.03 + 0.06 * clamped)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                )

            // 2. 硬质玻璃雨水淋溅层（随 morphProgress -> 1.0 向边缘聚集融化）
            if clamped < 0.96 {
                RainSplashGlassCanvas(morphProgress: clamped, seed: rainSeed)
                    .clipShape(puddleShape)
                    .allowsHitTesting(false)
            }

            // 3. 边缘倒角高光 / 液态张力弯液面反射（Meniscus Specular Rim）
            puddleShape
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.95),
                            Color(red: 0.72, green: 0.86, blue: 0.98).opacity(0.55 + 0.25 * clamped),
                            Color(red: 0.10, green: 0.18, blue: 0.28).opacity(0.16 - 0.06 * clamped)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.0 + 0.65 * clamped
                )

            // 4. 液态内部次级焦散高光（液体摊平在玻璃上的润湿折射感）
            if clamped > 0.25 {
                puddleShape
                    .strokeBorder(Color.white.opacity(0.48 * clamped), lineWidth: 2.2)
                    .blur(radius: 1.4)
                    .padding(1.5)
                    .mask(
                        LinearGradient(
                            colors: [Color.white, Color.clear, Color.white.opacity(0.35)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .allowsHitTesting(false)
            }
        }
        .shadow(
            color: Color(red: 0.08, green: 0.14, blue: 0.22).opacity(0.08 + 0.06 * clamped),
            radius: 6 + 8 * clamped,
            x: 0,
            y: 3 + 3 * clamped
        )
    }
}

/// 不可移动 UI 组件专用的硬质雨水淋溅玻璃（`morphProgress == 0.0`）。
public struct HardRainGlassSurface: View {
    public let cornerRadius: CGFloat
    public let accentTint: Color
    public let rainSeed: UInt64

    public init(
        cornerRadius: CGFloat = 8,
        accentTint: Color = YuewenTheme.Colors.swissCobalt,
        rainSeed: UInt64 = 0x517C_C1B7_2722_0A95
    ) {
        self.cornerRadius = cornerRadius
        self.accentTint = accentTint
        self.rainSeed = rainSeed
    }

    public var body: some View {
        RigidToLiquidMorphSurface(
            morphProgress: 0.0,
            cornerRadius: cornerRadius,
            shear: .zero,
            accentTint: accentTint,
            rainSeed: rainSeed
        )
    }
}

/// 可随意移动 UI 组件专用的摊平液态水滴玻璃（`morphProgress == 1.0`）。
public struct LiquidPuddleSurface: View {
    public let shear: CGSize
    public let accentTint: Color
    public let seed: UInt64

    public init(
        shear: CGSize = .zero,
        accentTint: Color = YuewenTheme.Colors.swissCobalt,
        seed: UInt64 = 0x243F_6A88_85A3_08D3
    ) {
        self.shear = shear
        self.accentTint = accentTint
        self.seed = seed
    }

    public var body: some View {
        RigidToLiquidMorphSurface(
            morphProgress: 1.0,
            cornerRadius: 18,
            shear: shear,
            accentTint: accentTint,
            rainSeed: seed
        )
    }
}

/// 确定性绘制硬质玻璃上的雨水微斜痕与静态溅落小水珠，当形变发生时粒子向边界弯液面汇集。
private struct RainSplashGlassCanvas: View {
    let morphProgress: CGFloat
    let seed: UInt64

    var body: some View {
        Canvas { ctx, size in
            guard size.width > 16, size.height > 16 else { return }
            let visibility = max(0.0, 1.0 - Double(morphProgress) * 1.1)
            guard visibility > 0.02 else { return }

            var state = seed == 0 ? 0x1234_5678_9ABC_DEF0 : seed
            func nextUnit() -> Double {
                state = state &* 6364136223846793005 &+ 1442695040888963407
                return Double((state >> 16) & 0xFFFF) / 65535.0
            }

            // A. 斜向微细雨丝痕（偏边缘布局，绝不干扰正文对比度）
            let streakCount = min(14, max(5, Int(size.width / 55)))
            for _ in 0..<streakCount {
                let u = nextUnit()
                let v = nextUnit()
                let len = 10.0 + nextUnit() * 18.0
                let edgePush = Double(morphProgress) * 26.0
                let sx = u * size.width + (u > 0.5 ? edgePush : -edgePush)
                let sy = v * size.height * (nextUnit() > 0.45 ? 0.22 : 0.95)
                var p = Path()
                p.move(to: CGPoint(x: sx, y: sy))
                p.addLine(to: CGPoint(x: sx - len * 0.24, y: sy + len))
                ctx.stroke(
                    p,
                    with: .linearGradient(
                        Gradient(colors: [
                            Color.white.opacity(0.75 * visibility),
                            Color(red: 0.46, green: 0.62, blue: 0.78).opacity(0.32 * visibility)
                        ]),
                        startPoint: CGPoint(x: sx, y: sy),
                        endPoint: CGPoint(x: sx - len * 0.24, y: sy + len)
                    ),
                    style: StrokeStyle(lineWidth: 1.05, lineCap: .round)
                )
            }

            // B. 玻璃表面溅落小水滴（高光上弦 + 冷调焦散下缘，亮底上仍具清晰玻璃立体感）
            let dropCount = min(20, max(7, Int((size.width + size.height) / 52)))
            for idx in 0..<dropCount {
                let u = nextUnit()
                let v = nextUnit()
                let r = (2.4 + nextUnit() * 4.2) * (1.0 - 0.35 * Double(morphProgress))
                let perimeterBiasX = idx % 2 == 0 ? (u < 0.5 ? u * 0.36 : 1.0 - (1.0 - u) * 0.36) : u
                let perimeterBiasY = idx % 2 == 1 ? (v < 0.5 ? v * 0.40 : 1.0 - (1.0 - v) * 0.40) : v
                let cx = perimeterBiasX * size.width
                let cy = perimeterBiasY * size.height
                let stretch = 1.0 + Double(morphProgress) * 0.85

                let ellipseRect = CGRect(x: cx - r, y: cy - r * stretch * 0.88, width: r * 2.0, height: r * 2.0 * stretch * 0.88)
                let dropPath = Path(ellipseIn: ellipseRect)

                ctx.fill(dropPath, with: .color(Color(red: 0.76, green: 0.88, blue: 0.98).opacity(0.34 * visibility)))
                ctx.stroke(
                    dropPath,
                    with: .linearGradient(
                        Gradient(colors: [
                            Color.white.opacity(0.95 * visibility),
                            Color(red: 0.28, green: 0.44, blue: 0.60).opacity(0.42 * visibility)
                        ]),
                        startPoint: CGPoint(x: ellipseRect.minX, y: ellipseRect.minY),
                        endPoint: CGPoint(x: ellipseRect.maxX, y: ellipseRect.maxY)
                    ),
                    lineWidth: 0.9
                )

                let spec = CGRect(x: cx - r * 0.45, y: cy - r * 0.52, width: r * 0.48, height: r * 0.40)
                ctx.fill(Path(ellipseIn: spec), with: .color(Color.white.opacity(0.95 * visibility)))
            }
        }
    }
}
