import SwiftUI
import UIKit

// MARK: - 锚点坐标追踪系统（区分不同按钮起源动效）

public struct YuewenAnchorRectsKey: PreferenceKey {
    public static let defaultValue: [String: CGRect] = [:]
    public static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

public extension View {
    func trackYuewenAnchor(_ id: String, in coordinateSpace: CoordinateSpace = .global) -> some View {
        background(
            GeometryReader { geo in
                Color.clear.preference(key: YuewenAnchorRectsKey.self, value: [id: geo.frame(in: coordinateSpace)])
            }
        )
    }
}

// MARK: - 极简深色镂空雕版植物 & 数理意象（在深色板上扣出透光剪影 · 移步换光变色）

/// 首页右侧硬壳精装封面上的数理构图与对数黄金螺线（φ = 1.618 · √2）刻线背景：
/// 跨越整个右封板绘制，永不被局部画框裁断；点击或滑动花盘时触发金色高光沿螺线流动。
public struct FolioMathematicalBlueprintCanvas: View, @MainActor Animatable {
    public let palettePreset: YuewenPalettePreset
    public let flowerSide: CGFloat
    public var lightPhase: Double
    public var spiralTraceProgress: CGFloat

    public init(
        palettePreset: YuewenPalettePreset,
        flowerSide: CGFloat,
        lightPhase: Double,
        spiralTraceProgress: CGFloat
    ) {
        self.palettePreset = palettePreset
        self.flowerSide = flowerSide
        self.lightPhase = lightPhase
        self.spiralTraceProgress = spiralTraceProgress
    }

    public var animatableData: AnimatablePair<Double, CGFloat> {
        get { AnimatablePair(lightPhase, spiralTraceProgress) }
        set {
            lightPhase = newValue.first
            spiralTraceProgress = newValue.second
        }
    }

    public var body: some View {
        let tokens = YuewenPaletteTokens.resolve(palettePreset)
        let goldLine = tokens.sparkColor
        let hairlineGold = tokens.secondaryColor

        Canvas { ctx, size in
            guard size.width > 120, size.height > 120 else { return }
            let center = CGPoint(x: size.width - 14, y: size.height - 14)
            let maxR = flowerSide * 0.92
            let brassAlpha = palettePreset.isDarkFirst ? 0.34 : 0.30

            // 1) 同心数理分规弧线（扩展至整个精装封面）
            let arcRadii: [(CGFloat, Double, [CGFloat]?)] = [
                (maxR * 0.56, 0.24, nil),
                (maxR * YuewenMath.invPhi * 1.18, 0.32, [4, 6]),
                (maxR * 0.96, 0.26, nil),
                (maxR * 1.24, 0.20, [3, 7]),
                (maxR * YuewenMath.paperRatio * 1.02, 0.16, nil)
            ]
            for (r, alphaWeight, dash) in arcRadii {
                var p = Path()
                p.addArc(center: center, radius: r, startAngle: .degrees(168), endAngle: .degrees(274), clockwise: false)
                let style = dash.map { StrokeStyle(lineWidth: 0.75, dash: $0) } ?? StrokeStyle(lineWidth: 0.75)
                ctx.stroke(p, with: .color(hairlineGold.opacity(brassAlpha * alphaWeight * 2.5)), style: style)
            }

            // 2) √2 与 φ 切线射线（精密工程刻线感）
            let tangentAnglesDeg: [Double] = [196, 217.5, 236, 255]
            for (idx, deg) in tangentAnglesDeg.enumerated() {
                let rad = deg * .pi / 180.0
                let len = maxR * (idx == 2 ? 1.48 : 1.28)
                var ray = Path()
                ray.move(to: CGPoint(x: center.x + CGFloat(cos(rad)) * maxR * 0.22, y: center.y + CGFloat(sin(rad)) * maxR * 0.22))
                ray.addLine(to: CGPoint(x: center.x + CGFloat(cos(rad)) * len, y: center.y + CGFloat(sin(rad)) * len))
                ctx.stroke(ray, with: .color(goldLine.opacity(idx == 1 ? brassAlpha * 0.85 : brassAlpha * 0.55)), lineWidth: 0.75)
            }

            // 3) 真实对数黄金螺线 r(θ) = a * φ^(2θ/π)，从花心向外优雅旋展
            var spiral = Path()
            let spiralTurns = 2.65 * Double.pi
            let baseA = Double(maxR * 0.082)
            let bCoef = log(Double(YuewenMath.phi)) / (.pi * 0.5)
            let steps = 96
            for i in 0...steps {
                let frac = Double(i) / Double(steps)
                let theta = frac * spiralTurns
                let r = baseA * exp(bCoef * theta)
                let worldAngle = .pi * 0.92 + theta * 0.72 + lightPhase * 0.06
                let pt = CGPoint(
                    x: center.x + CGFloat(cos(worldAngle) * r),
                    y: center.y + CGFloat(sin(worldAngle) * r)
                )
                if i == 0 {
                    spiral.move(to: pt)
                } else {
                    spiral.addLine(to: pt)
                }
            }
            ctx.stroke(spiral, with: .color(goldLine.opacity(brassAlpha * 0.92)), style: StrokeStyle(lineWidth: 0.85, lineCap: .round))

            if spiralTraceProgress > 0.02 {
                let head = min(1.0, spiralTraceProgress)
                let tail = max(0.0, head - 0.34)
                let glowSeg = spiral.trimmedPath(from: tail, to: head)
                ctx.stroke(
                    glowSeg,
                    with: .color(tokens.primaryColor.opacity(0.68 * Double(sin(Double(head) * .pi)))),
                    style: StrokeStyle(lineWidth: 1.8, lineCap: .round)
                )
            }

            // 4) 精密排版数理刻标：φ = 1.618 与 √2
            let phiPt = CGPoint(
                x: max(54, center.x - maxR * 0.84),
                y: max(46, center.y - maxR * 0.74)
            )
            let phiLabel = Text("φ = 1.618")
                .font(.system(size: 11, weight: .medium, design: .serif))
                .foregroundColor(hairlineGold.opacity(0.68))
            ctx.draw(phiLabel, at: phiPt, anchor: .center)

            let sqrt2Pt = CGPoint(
                x: min(size.width - 24, center.x - maxR * 0.14),
                y: max(42, center.y - maxR * 1.12)
            )
            if sqrt2Pt.y > 110 {
                let sqrt2Label = Text("√2")
                    .font(.system(size: 11, weight: .semibold, design: .serif))
                    .foregroundColor(hairlineGold.opacity(0.66))
                ctx.draw(sqrt2Label, at: sqrt2Pt, anchor: .center)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// 首页右下角大比例折棱黄铜阴刻雕版：
/// - 每片花瓣均拆分为「向阳折面 + 背阴紫铜折面 + 锐利中心叶脉棱脊」，无需泥泞光晕即可呈现强立体雕琢质感；
/// - 统一视觉语言支持 6 种意象：`金葵` / `山百合` / `疏寒梅` / `折山茶` / `岁寒松` / `黄道仪`；
/// - 支持拖拽、Pencil 连续悬停微光扫掠、机械快门转场以及点击触发黄金螺线光迹。
public struct GoldenSunflower3DView: View {
    public let motif: CarvedMotifKind
    public let palettePreset: YuewenPalettePreset
    public let isDarkTheme: Bool
    public let plateSurfaceColor: Color?
    public let interactionPulse: Int
    public let isGlidingAway: Bool
    public var onTapFlower: (() -> Void)? = nil

    @State private var lightPhase: Double = 0.22
    @State private var tiltOffset: CGSize = .zero
    @State private var extraRotationDeg: Double = 0.0
    @State private var shutterProgress: CGFloat = 0.0
    @State private var displayedMotif: CarvedMotifKind

    public init(
        motif: CarvedMotifKind = .sunflower,
        palettePreset: YuewenPalettePreset = .emeraldApricot,
        isDarkTheme: Bool = true,
        plateSurfaceColor: Color? = nil,
        interactionPulse: Int,
        isGlidingAway: Bool,
        onTapFlower: (() -> Void)? = nil
    ) {
        self.motif = motif
        self.palettePreset = palettePreset
        self.isDarkTheme = isDarkTheme
        self.plateSurfaceColor = plateSurfaceColor
        self.interactionPulse = interactionPulse
        self.isGlidingAway = isGlidingAway
        self.onTapFlower = onTapFlower
        self._displayedMotif = State(initialValue: motif)
    }

    public var body: some View {
        let shiftPhase = isGlidingAway ? lightPhase + 0.72 : lightPhase
        let tiltAngle = Double(tiltOffset.width - tiltOffset.height) * 0.038 + extraRotationDeg

        ZStack {
            CarvedPlateMotifCanvas(
                motif: displayedMotif,
                palettePreset: palettePreset,
                isDarkTheme: isDarkTheme,
                plateSurfaceColor: plateSurfaceColor,
                lightPhase: shiftPhase,
                rotationDegrees: tiltAngle + (isGlidingAway ? 12.0 : 0.0),
                shutterProgress: shutterProgress
            )
            .accessibilityHidden(true)
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { val in
                    let dx = max(-70, min(70, val.translation.width))
                    let dy = max(-70, min(70, val.translation.height))
                    tiltOffset = CGSize(width: dx, height: dy)
                    lightPhase = Double(val.location.x + val.location.y) * 0.0024
                }
                .onEnded { val in
                    let isTap = hypot(val.translation.width, val.translation.height) < 8
                    withAnimation(YuewenMotion.sunflowerGlide) {
                        tiltOffset = .zero
                        if isTap {
                            extraRotationDeg += 9.0
                            lightPhase += 0.38
                        } else {
                            lightPhase += 0.22
                        }
                    }
                    if isTap {
                        onTapFlower?()
                    }
                }
        )
        .onChange(of: interactionPulse) { _, newVal in
            withAnimation(YuewenMotion.sunflowerGlide) {
                extraRotationDeg += (newVal % 2 == 0) ? 7.0 : -5.0
                lightPhase += 0.30
            }
        }
        .onChange(of: motif) { _, newMotif in
            guard newMotif != displayedMotif else { return }
            withAnimation(YuewenMotion.shutterIris) {
                shutterProgress = 1.0
                lightPhase += 0.28
            }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 140_000_000)
                displayedMotif = newMotif
                withAnimation(YuewenMotion.shutterIris) {
                    shutterProgress = 0.0
                    lightPhase += 0.24
                }
            }
        }
        .offset(
            x: isGlidingAway ? 220 : tiltOffset.width * 0.10,
            y: isGlidingAway ? 160 : tiltOffset.height * 0.10
        )
        .rotationEffect(.degrees(isGlidingAway ? 14 : 0), anchor: .bottomTrailing)
        .scaleEffect(isGlidingAway ? 0.88 : 1.0, anchor: .bottomTrailing)
        .opacity(isGlidingAway ? 0.0 : 1.0)
        .animation(YuewenMotion.sunflowerGlide, value: isGlidingAway)
        .accessibilityLabel("深色镂空雕版：\(displayedMotif.title)")
        .accessibilityIdentifier("home.sunflower3D")
    }
}

private struct CarvedPlateMotifCanvas: View, @MainActor Animatable {
    let motif: CarvedMotifKind
    let palettePreset: YuewenPalettePreset
    let isDarkTheme: Bool
    let plateSurfaceColor: Color?
    var lightPhase: Double
    var rotationDegrees: Double
    var shutterProgress: CGFloat

    var animatableData: AnimatablePair<Double, AnimatablePair<Double, CGFloat>> {
        get { AnimatablePair(lightPhase, AnimatablePair(rotationDegrees, shutterProgress)) }
        set {
            lightPhase = newValue.first
            rotationDegrees = newValue.second.first
            shutterProgress = newValue.second.second
        }
    }

    private struct FacetedElement {
        let leftFacet: Path
        let rightFacet: Path
        let outerPath: Path
        let ribPath: Path
        let axisAngle: Double
        let tierDepth: CGFloat
    }

    private struct StrokeFilament {
        let path: Path
        let width: CGFloat
        let brightness: CGFloat
    }

    private struct MotifReliefGeometry {
        let facets: [FacetedElement]
        let filaments: [StrokeFilament]
        let coreRadius: CGFloat?
        let seedDiamonds: [Path]
    }

    var body: some View {
        let tokens = YuewenPaletteTokens.resolve(palettePreset)
        let effectiveDark = isDarkTheme && palettePreset.isDarkFirst

        Canvas { ctx, size in
            guard size.width > 20, size.height > 20 else { return }
            let center = CGPoint(x: size.width - 14, y: size.height - 14)
            let maxRadius = min(size.width, size.height) * 0.96
            let rotRad = rotationDegrees * .pi / 180.0
            let plateColor = plateSurfaceColor ?? tokens.surfaceColor

            let relief = buildMotifRelief(
                motif: motif,
                center: center,
                maxRadius: maxRadius,
                rotRad: rotRad
            )

            // 1) 主光向锚定左上上方（~210° 黄金受光角），保证静止时前景花瓣向阳面呈亮香槟杏金、背光面呈沉稳古铜
            let sunAngle = 3.65 + (lightPhase - 0.22) * .pi * 2.0
            let brightRGB: (Double, Double, Double) = effectiveDark
                ? (
                    min(1.0, tokens.primary.0 * 0.88 + tokens.spark.0 * 0.12),
                    min(1.0, tokens.primary.1 * 0.84 + tokens.spark.1 * 0.16),
                    min(1.0, tokens.primary.2 * 0.78 + tokens.spark.2 * 0.22)
                )
                : (
                    min(1.0, tokens.spark.0 * 0.84 + 0.16),
                    min(1.0, tokens.spark.1 * 0.76 + 0.14),
                    min(1.0, tokens.spark.2 * 0.65 + 0.10)
                )
            let midBronzeRGB: (Double, Double, Double) = effectiveDark
                ? (
                    tokens.spark.0 * 0.86,
                    tokens.spark.1 * 0.78,
                    tokens.spark.2 * 0.68
                )
                : (
                    tokens.accent.0 * 0.85,
                    tokens.accent.1 * 0.82,
                    tokens.accent.2 * 0.78
                )
            let shadowCopperRGB: (Double, Double, Double) = effectiveDark
                ? (
                    tokens.spark.0 * 0.44 + tokens.surface.0 * 0.56,
                    tokens.spark.1 * 0.38 + tokens.surface.1 * 0.62,
                    tokens.spark.2 * 0.30 + tokens.surface.2 * 0.68
                )
                : (
                    tokens.primary.0 * 0.82 + tokens.surface.0 * 0.18,
                    tokens.primary.1 * 0.82 + tokens.surface.1 * 0.18,
                    tokens.primary.2 * 0.82 + tokens.surface.2 * 0.18
                )

            // 2) 绘制细线茎脉、天文星轨及花蕊环框
            for filament in relief.filaments {
                let grooveColor = Color.black.opacity(effectiveDark ? 0.50 : 0.16)
                ctx.stroke(
                    filament.path,
                    with: .color(grooveColor),
                    style: StrokeStyle(lineWidth: filament.width + 1.6, lineCap: .square, lineJoin: .miter)
                )
                let col = lerpRGB(midBronzeRGB, brightRGB, t: filament.brightness)
                ctx.stroke(
                    filament.path,
                    with: .color(col.opacity(effectiveDark ? 0.82 : 0.78)),
                    style: StrokeStyle(lineWidth: filament.width, lineCap: .square, lineJoin: .miter)
                )
            }

            // 3) 逐层渲染折棱多面片花瓣（每瓣均含阴刻凹槽阴影 + 左向右背两面金属渐层 + 锐利中心脊线）
            for facet in relief.facets {
                // 背层阴刻投影沟壑，衬出封面浮雕厚度
                ctx.stroke(
                    facet.outerPath,
                    with: .color(Color.black.opacity(effectiveDark ? 0.58 : 0.18)),
                    lineWidth: 2.0
                )

                let dir = cos(facet.axisAngle - sunAngle)
                let leftT = max(0.08, min(1.0, Double(facet.tierDepth) * (0.64 + 0.34 * dir)))
                let rightT = max(0.04, min(0.88, Double(facet.tierDepth) * (0.34 - 0.20 * dir)))

                let leftFill = lerpRGB(shadowCopperRGB, brightRGB, t: CGFloat(leftT))
                let rightFill = lerpRGB(shadowCopperRGB, midBronzeRGB, t: CGFloat(rightT + 0.18))

                ctx.fill(facet.leftFacet, with: .color(leftFill))
                ctx.fill(facet.rightFacet, with: .color(rightFill))

                // 中轴折棱高光线 + 轮廓精錾微边
                let ribAlpha = 0.22 + 0.38 * Double(facet.tierDepth)
                ctx.stroke(
                    facet.ribPath,
                    with: .color((effectiveDark ? Color(red: 1.0, green: 0.94, blue: 0.82) : tokens.surfaceColor).opacity(ribAlpha)),
                    style: StrokeStyle(lineWidth: 0.75, lineCap: .butt)
                )
                ctx.stroke(
                    facet.outerPath,
                    with: .color(lerpRGB(midBronzeRGB, brightRGB, t: facet.tierDepth).opacity(0.42)),
                    lineWidth: 0.65
                )
            }

            // 4) 深邃丝绒中心花盘与斐波那契 137.5° 金籽点阵
            if let coreR = relief.coreRadius {
                let coreRect = CGRect(x: center.x - coreR, y: center.y - coreR, width: coreR * 2, height: coreR * 2)
                let coreFill = effectiveDark
                    ? lerpRGB((0.02, 0.06, 0.045), tokens.surface, t: 0.65)
                    : lerpRGB(tokens.surface, tokens.elevated, t: 0.6)
                ctx.fill(Path(ellipseIn: coreRect), with: .color(coreFill))

                for ringFrac in [CGFloat(0.96), CGFloat(1.04)] {
                    var halo = Path()
                    halo.addArc(center: center, radius: coreR * ringFrac, startAngle: .degrees(174), endAngle: .degrees(276), clockwise: false)
                    ctx.stroke(
                        halo,
                        with: .color(lerpRGB(midBronzeRGB, brightRGB, t: 0.85).opacity(0.75)),
                        lineWidth: ringFrac < 1 ? 1.4 : 0.75
                    )
                }

                let seedCol = lerpRGB(midBronzeRGB, brightRGB, t: 0.92)
                for diamond in relief.seedDiamonds {
                    ctx.fill(diamond, with: .color(seedCol.opacity(0.88)))
                }
            }

            // 5) 机械虹膜快门转场遮罩（切花型时平顺合拢再揭开）
            if shutterProgress > 0.01 {
                let coverMask = CGRect(
                    x: center.x - maxRadius * 1.15 * shutterProgress,
                    y: center.y - maxRadius * 1.15 * shutterProgress,
                    width: maxRadius * 1.25 * shutterProgress,
                    height: maxRadius * 1.25 * shutterProgress
                )
                ctx.fill(Path(coverMask), with: .color(plateColor.opacity(Double(shutterProgress) * 0.92)))
            }
        }
    }

    private func lerpRGB(
        _ a: (Double, Double, Double),
        _ b: (Double, Double, Double),
        t: CGFloat
    ) -> Color {
        let clamped = max(0, min(1, Double(t)))
        return Color(
            red: a.0 + (b.0 - a.0) * clamped,
            green: a.1 + (b.1 - a.1) * clamped,
            blue: a.2 + (b.2 - a.2) * clamped
        )
    }

    // MARK: - 六款统一折棱黄铜阴刻几何生成器

    private func buildMotifRelief(
        motif: CarvedMotifKind,
        center: CGPoint,
        maxRadius: CGFloat,
        rotRad: Double
    ) -> MotifReliefGeometry {
        var facets: [FacetedElement] = []
        var filaments: [StrokeFilament] = []
        var coreR: CGFloat? = nil
        var seeds: [Path] = []

        switch motif {
        case .sunflower:
            // 三重折棱金葵：1) 远景铜晖长剑背瓣 2) 中层折面主花冠 3) 前景亮金内层剑瓣 + 斐波那契 137.5° 金籽圆盘
            let backCount = 16
            for i in 0..<backCount {
                let theta = Double(i) * (2.0 * .pi / Double(backCount)) + 0.19 + rotRad * 0.45
                guard cos(theta) < 0.28 && sin(theta) < 0.28 else { continue }
                facets.append(makeSplitDiamondPetal(
                    center: center,
                    angleRad: theta,
                    innerR: maxRadius * 0.24,
                    length: maxRadius * 0.69,
                    halfWidth: maxRadius * 0.058,
                    shoulderFrac: 0.34,
                    tierDepth: 0.36
                ))
            }

            let midCount = 18
            for i in 0..<midCount {
                let theta = Double(i) * (2.0 * .pi / Double(midCount)) + rotRad * 0.65
                guard cos(theta) < 0.28 && sin(theta) < 0.28 else { continue }
                let lengthPulse = 1.0 + 0.05 * sin(Double(i) * YuewenMath.phi)
                facets.append(makeSplitDiamondPetal(
                    center: center,
                    angleRad: theta,
                    innerR: maxRadius * 0.22,
                    length: maxRadius * 0.56 * lengthPulse,
                    halfWidth: maxRadius * 0.064,
                    shoulderFrac: 0.38,
                    tierDepth: 0.72
                ))
            }

            let crownCount = 14
            for i in 0..<crownCount {
                let theta = Double(i) * (2.0 * .pi / Double(crownCount)) + 0.12 + rotRad * 0.85
                guard cos(theta) < 0.28 && sin(theta) < 0.28 else { continue }
                facets.append(makeSplitDiamondPetal(
                    center: center,
                    angleRad: theta,
                    innerR: maxRadius * 0.20,
                    length: maxRadius * 0.41,
                    halfWidth: maxRadius * 0.046,
                    shoulderFrac: 0.42,
                    tierDepth: 1.0
                ))
            }

            let diskRadius = maxRadius * 0.215
            coreR = diskRadius
            for idx in 1...89 {
                let norm = sqrt(Double(idx) / 89.0)
                let r = norm * Double(diskRadius * 0.88)
                let a = Double(idx) * YuewenMath.goldenAngleRad + rotRad * 0.4
                let x = center.x + CGFloat(cos(a) * r)
                let y = center.y + CGFloat(sin(a) * r)
                guard cos(a) < 0.34 && sin(a) < 0.34 else { continue }
                let d = CGFloat(2.4 + norm * 2.8)
                seeds.append(diamondPath(in: CGRect(x: x - d * 0.5, y: y - d * 0.5, width: d, height: d)))
            }

        case .lily:
            // 幽谷山百合：三片大幅剑叶（深绿/铜金背棱）+ 主花 6 瓣折棱星冠 + 副苞 5 瓣 + 细直花茎
            let primaryOrigin = CGPoint(x: center.x - maxRadius * 0.43, y: center.y - maxRadius * 0.37)
            let secondaryOrigin = CGPoint(x: center.x - maxRadius * 0.17, y: center.y - maxRadius * 0.62)

            let leafSpecs: [(Double, CGFloat, CGFloat)] = [
                (3.40, maxRadius * 0.92, maxRadius * 0.056),
                (3.78, maxRadius * 0.85, maxRadius * 0.048),
                (4.42, maxRadius * 0.78, maxRadius * 0.052)
            ]
            for (ang, len, hw) in leafSpecs {
                facets.append(makeSplitDiamondPetal(
                    center: CGPoint(x: center.x - 6, y: center.y - 6),
                    angleRad: ang + rotRad * 0.25,
                    innerR: maxRadius * 0.06,
                    length: len,
                    halfWidth: hw,
                    shoulderFrac: 0.42,
                    tierDepth: 0.45
                ))
            }

            var stem1 = Path()
            stem1.move(to: center)
            stem1.addLine(to: primaryOrigin)
            filaments.append(StrokeFilament(path: stem1, width: 3.0, brightness: 0.65))

            var stem2 = Path()
            stem2.move(to: center)
            stem2.addLine(to: secondaryOrigin)
            filaments.append(StrokeFilament(path: stem2, width: 2.2, brightness: 0.55))

            for k in 0..<6 {
                let a = Double(k) * (.pi / 3.0) + 0.35 + rotRad * 0.6
                let isOuter = k % 2 == 0
                facets.append(makeSplitDiamondPetal(
                    center: primaryOrigin,
                    angleRad: a,
                    innerR: maxRadius * 0.035,
                    length: maxRadius * (isOuter ? 0.33 : 0.27),
                    halfWidth: maxRadius * (isOuter ? 0.068 : 0.054),
                    shoulderFrac: 0.36,
                    tierDepth: isOuter ? 0.72 : 1.0
                ))
            }
            seeds.append(diamondPath(in: CGRect(x: primaryOrigin.x - 7, y: primaryOrigin.y - 7, width: 14, height: 14)))

            for k in 0..<5 {
                let a = Double(k) * (2.0 * .pi / 5.0) - 0.5 + rotRad * 0.4
                facets.append(makeSplitDiamondPetal(
                    center: secondaryOrigin,
                    angleRad: a,
                    innerR: maxRadius * 0.025,
                    length: maxRadius * 0.19,
                    halfWidth: maxRadius * 0.045,
                    shoulderFrac: 0.38,
                    tierDepth: 0.85
                ))
            }

        case .plumBlossom:
            // 疏枝寒梅：折角刚劲主枝 + 三朵宋漆折面五瓣梅 + 金蕊
            let branchPts: [[CGPoint]] = [
                [
                    CGPoint(x: center.x - 4, y: center.y - 4),
                    CGPoint(x: center.x - maxRadius * 0.28, y: center.y - maxRadius * 0.22),
                    CGPoint(x: center.x - maxRadius * 0.48, y: center.y - maxRadius * 0.50),
                    CGPoint(x: center.x - maxRadius * 0.82, y: center.y - maxRadius * 0.68)
                ],
                [
                    CGPoint(x: center.x - maxRadius * 0.28, y: center.y - maxRadius * 0.22),
                    CGPoint(x: center.x - maxRadius * 0.74, y: center.y - maxRadius * 0.18),
                    CGPoint(x: center.x - maxRadius * 0.90, y: center.y - maxRadius * 0.30)
                ],
                [
                    CGPoint(x: center.x - maxRadius * 0.48, y: center.y - maxRadius * 0.50),
                    CGPoint(x: center.x - maxRadius * 0.26, y: center.y - maxRadius * 0.84)
                ]
            ]
            for (idx, poly) in branchPts.enumerated() {
                var bp = Path()
                bp.move(to: poly[0])
                for pt in poly.dropFirst() { bp.addLine(to: pt) }
                filaments.append(StrokeFilament(path: bp, width: idx == 0 ? 4.4 : 2.8, brightness: 0.45))
            }

            let blossoms: [(CGPoint, CGFloat, Double, CGFloat)] = [
                (CGPoint(x: center.x - maxRadius * 0.52, y: center.y - maxRadius * 0.54), maxRadius * 0.19, 0.22, 1.0),
                (CGPoint(x: center.x - maxRadius * 0.76, y: center.y - maxRadius * 0.26), maxRadius * 0.145, 0.85, 0.78),
                (CGPoint(x: center.x - maxRadius * 0.28, y: center.y - maxRadius * 0.78), maxRadius * 0.13, -0.3, 0.68)
            ]
            for (bCenter, bRadius, bPhase, tier) in blossoms {
                for p in 0..<5 {
                    let a = Double(p) * (2.0 * .pi / 5.0) + bPhase + rotRad * 0.5
                    facets.append(makeSplitNotchedPetal(
                        center: bCenter,
                        angleRad: a,
                        innerR: bRadius * 0.18,
                        length: bRadius * 0.88,
                        halfWidth: bRadius * 0.44,
                        tierDepth: tier
                    ))
                }
                seeds.append(diamondPath(in: CGRect(x: bCenter.x - 4.5, y: bCenter.y - 4.5, width: 9, height: 9)))
            }

        case .camellia:
            // 重瓣折山茶：三阶黄金错位建筑多边形折棱莲座
            let tiers: [(count: Int, rIn: CGFloat, len: CGFloat, hw: CGFloat, shift: Double, depth: CGFloat)] = [
                (10, maxRadius * 0.44, maxRadius * 0.40, maxRadius * 0.15, 0.0, 0.42),
                (12, maxRadius * 0.24, maxRadius * 0.34, maxRadius * 0.115, 0.28, 0.74),
                (12, maxRadius * 0.10, maxRadius * 0.23, maxRadius * 0.074, 0.14, 1.0)
            ]
            for tier in tiers {
                for i in 0..<tier.count {
                    let theta = Double(i) * (2.0 * .pi / Double(tier.count)) + tier.shift + rotRad * 0.65
                    guard cos(theta) < 0.28 && sin(theta) < 0.28 else { continue }
                    facets.append(makeSplitCamelliaPetal(
                        center: center,
                        angleRad: theta,
                        innerR: tier.rIn,
                        length: tier.len,
                        halfWidth: tier.hw,
                        tierDepth: tier.depth
                    ))
                }
            }
            coreR = maxRadius * 0.11
            seeds.append(diamondPath(in: CGRect(x: center.x - 9, y: center.y - 9, width: 18, height: 18)))

        case .pineNeedles:
            // 岁寒松针：放射松针细束 + 折面棱格松球麟甲
            let tufts: [(CGPoint, Double, CGFloat, Int, CGFloat)] = [
                (CGPoint(x: center.x - maxRadius * 0.18, y: center.y - maxRadius * 0.18), 3.75, maxRadius * 0.74, 13, 0.88),
                (CGPoint(x: center.x - maxRadius * 0.32, y: center.y - maxRadius * 0.50), 4.08, maxRadius * 0.58, 11, 0.68),
                (CGPoint(x: center.x - maxRadius * 0.54, y: center.y - maxRadius * 0.22), 3.38, maxRadius * 0.56, 11, 0.58)
            ]
            for (origin, midAngle, len, count, bright) in tufts {
                var stem = Path()
                stem.move(to: center)
                stem.addLine(to: origin)
                filaments.append(StrokeFilament(path: stem, width: 2.8, brightness: 0.45))

                for i in 0..<count {
                    let frac = Double(i) / Double(max(1, count - 1)) - 0.5
                    let ang = midAngle + frac * 0.92 + rotRad * 0.3
                    facets.append(makeSplitDiamondPetal(
                        center: origin,
                        angleRad: ang,
                        innerR: 0,
                        length: len,
                        halfWidth: 4.5,
                        shoulderFrac: 0.22,
                        tierDepth: bright
                    ))
                }
            }

            coreR = maxRadius * 0.20
            for idx in 1...34 {
                let norm = sqrt(Double(idx) / 34.0)
                let r = norm * Double(maxRadius * 0.18)
                let a = Double(idx) * YuewenMath.goldenAngleRad + rotRad * 0.35
                guard cos(a) < 0.32 && sin(a) < 0.32 else { continue }
                let pt = CGPoint(x: center.x + CGFloat(cos(a) * r), y: center.y + CGFloat(sin(a) * r))
                let s: CGFloat = 5.5
                seeds.append(diamondPath(in: CGRect(x: pt.x - s * 0.5, y: pt.y - s * 0.5, width: s, height: s)))
            }

        case .astrolabe:
            // 黄道浑仪：黄金比同心分度金属环 + 24 度游标刻度 + 折面天体指针
            let ringFracs: [(CGFloat, CGFloat, CGFloat)] = [
                (0.24, 4.2, 0.85),
                (YuewenMath.invPhi2, 3.2, 0.65),
                (YuewenMath.invPhi, 5.4, 0.95),
                (0.84, 3.2, 0.55)
            ]
            for (frac, w, bright) in ringFracs {
                var ring = Path()
                ring.addArc(center: center, radius: maxRadius * frac, startAngle: .degrees(174), endAngle: .degrees(276), clockwise: false)
                filaments.append(StrokeFilament(path: ring, width: w, brightness: bright))
            }

            for tickIdx in 0..<24 {
                let theta = Double(tickIdx) * (.pi * 0.5 / 24.0) + .pi + rotRad * 0.45
                let isMajor = (tickIdx % 3 == 0)
                let r0 = maxRadius * (isMajor ? 0.52 : 0.72)
                let r1 = maxRadius * 0.90
                var ray = Path()
                ray.move(to: CGPoint(x: center.x + CGFloat(cos(theta)) * r0, y: center.y + CGFloat(sin(theta)) * r0))
                ray.addLine(to: CGPoint(x: center.x + CGFloat(cos(theta)) * r1, y: center.y + CGFloat(sin(theta)) * r1))
                filaments.append(StrokeFilament(path: ray, width: isMajor ? 2.4 : 1.2, brightness: isMajor ? 0.88 : 0.42))
            }

            let needleAngle = .pi + YuewenMath.goldenAngleRad * 0.52 + rotRad
            facets.append(makeSplitDiamondPetal(
                center: center,
                angleRad: needleAngle,
                innerR: maxRadius * 0.14,
                length: maxRadius * 0.78,
                halfWidth: maxRadius * 0.042,
                shoulderFrac: 0.30,
                tierDepth: 1.0
            ))
            coreR = maxRadius * 0.14
            seeds.append(diamondPath(in: CGRect(x: center.x - 14, y: center.y - 14, width: 28, height: 28)))
        }

        return MotifReliefGeometry(facets: facets, filaments: filaments, coreRadius: coreR, seedDiamonds: seeds)
    }

    private func makeSplitDiamondPetal(
        center: CGPoint,
        angleRad: Double,
        innerR: CGFloat,
        length: CGFloat,
        halfWidth: CGFloat,
        shoulderFrac: CGFloat,
        tierDepth: CGFloat
    ) -> FacetedElement {
        let cosT = CGFloat(cos(angleRad))
        let sinT = CGFloat(sin(angleRad))
        let perpX = -sinT
        let perpY = cosT

        let base = CGPoint(x: center.x + cosT * innerR, y: center.y + sinT * innerR)
        let shoulderDist = innerR + length * shoulderFrac
        let shoulderL = CGPoint(x: center.x + cosT * shoulderDist + perpX * halfWidth, y: center.y + sinT * shoulderDist + perpY * halfWidth)
        let shoulderR = CGPoint(x: center.x + cosT * shoulderDist - perpX * halfWidth, y: center.y + sinT * shoulderDist - perpY * halfWidth)
        let tip = CGPoint(x: center.x + cosT * (innerR + length), y: center.y + sinT * (innerR + length))

        var left = Path()
        left.move(to: base); left.addLine(to: shoulderL); left.addLine(to: tip); left.closeSubpath()

        var right = Path()
        right.move(to: base); right.addLine(to: tip); right.addLine(to: shoulderR); right.closeSubpath()

        var outer = Path()
        outer.move(to: base); outer.addLine(to: shoulderL); outer.addLine(to: tip); outer.addLine(to: shoulderR); outer.closeSubpath()

        var rib = Path()
        rib.move(to: base); rib.addLine(to: tip)

        return FacetedElement(leftFacet: left, rightFacet: right, outerPath: outer, ribPath: rib, axisAngle: angleRad, tierDepth: tierDepth)
    }

    private func makeSplitNotchedPetal(
        center: CGPoint,
        angleRad: Double,
        innerR: CGFloat,
        length: CGFloat,
        halfWidth: CGFloat,
        tierDepth: CGFloat
    ) -> FacetedElement {
        let cosT = CGFloat(cos(angleRad))
        let sinT = CGFloat(sin(angleRad))
        let perpX = -sinT
        let perpY = cosT

        let base = CGPoint(x: center.x + cosT * innerR, y: center.y + sinT * innerR)
        let leftPt = CGPoint(x: center.x + cosT * (innerR + length * 0.62) + perpX * halfWidth, y: center.y + sinT * (innerR + length * 0.62) + perpY * halfWidth)
        let topLeft = CGPoint(x: center.x + cosT * (innerR + length) + perpX * halfWidth * 0.45, y: center.y + sinT * (innerR + length) + perpY * halfWidth * 0.45)
        let notch = CGPoint(x: center.x + cosT * (innerR + length * 0.84), y: center.y + sinT * (innerR + length * 0.84))
        let topRight = CGPoint(x: center.x + cosT * (innerR + length) - perpX * halfWidth * 0.45, y: center.y + sinT * (innerR + length) - perpY * halfWidth * 0.45)
        let rightPt = CGPoint(x: center.x + cosT * (innerR + length * 0.62) - perpX * halfWidth, y: center.y + sinT * (innerR + length * 0.62) - perpY * halfWidth)

        var left = Path()
        left.move(to: base); left.addLine(to: leftPt); left.addLine(to: topLeft); left.addLine(to: notch); left.closeSubpath()

        var right = Path()
        right.move(to: base); right.addLine(to: notch); right.addLine(to: topRight); right.addLine(to: rightPt); right.closeSubpath()

        var outer = Path()
        outer.move(to: base); outer.addLine(to: leftPt); outer.addLine(to: topLeft); outer.addLine(to: notch); outer.addLine(to: topRight); outer.addLine(to: rightPt); outer.closeSubpath()

        var rib = Path()
        rib.move(to: base); rib.addLine(to: notch)

        return FacetedElement(leftFacet: left, rightFacet: right, outerPath: outer, ribPath: rib, axisAngle: angleRad, tierDepth: tierDepth)
    }

    private func makeSplitCamelliaPetal(
        center: CGPoint,
        angleRad: Double,
        innerR: CGFloat,
        length: CGFloat,
        halfWidth: CGFloat,
        tierDepth: CGFloat
    ) -> FacetedElement {
        let cosT = CGFloat(cos(angleRad))
        let sinT = CGFloat(sin(angleRad))
        let perpX = -sinT
        let perpY = cosT

        let base = CGPoint(x: center.x + cosT * innerR, y: center.y + sinT * innerR)
        let w1 = innerR + length * 0.50
        let w2 = innerR + length * 0.88
        let pL1 = CGPoint(x: center.x + cosT * w1 + perpX * halfWidth, y: center.y + sinT * w1 + perpY * halfWidth)
        let pL2 = CGPoint(x: center.x + cosT * w2 + perpX * halfWidth * 0.58, y: center.y + sinT * w2 + perpY * halfWidth * 0.58)
        let tip = CGPoint(x: center.x + cosT * (innerR + length), y: center.y + sinT * (innerR + length))
        let pR2 = CGPoint(x: center.x + cosT * w2 - perpX * halfWidth * 0.58, y: center.y + sinT * w2 - perpY * halfWidth * 0.58)
        let pR1 = CGPoint(x: center.x + cosT * w1 - perpX * halfWidth, y: center.y + sinT * w1 - perpY * halfWidth)

        var left = Path()
        left.move(to: base); left.addLine(to: pL1); left.addLine(to: pL2); left.addLine(to: tip); left.closeSubpath()

        var right = Path()
        right.move(to: base); right.addLine(to: tip); right.addLine(to: pR2); right.addLine(to: pR1); right.closeSubpath()

        var outer = Path()
        outer.move(to: base); outer.addLine(to: pL1); outer.addLine(to: pL2); outer.addLine(to: tip); outer.addLine(to: pR2); outer.addLine(to: pR1); outer.closeSubpath()

        var rib = Path()
        rib.move(to: base); rib.addLine(to: tip)

        return FacetedElement(leftFacet: left, rightFacet: right, outerPath: outer, ribPath: rib, axisAngle: angleRad, tierDepth: tierDepth)
    }

    private func diamondPath(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.midX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.midY))
        p.closeSubpath()
        return p
    }
}

// MARK: - 拟物图形化书籍形态（一沓手稿册子 = PDF / 棱角布面精装书卷 = EPUB）

public enum BookVisualKind: Equatable, Sendable {
    case sheafOfPages
    case boundVolume
}

public struct BookCover3DPreview: View {
    public let title: String
    public let kind: BookVisualKind
    public let accent: Color
    public let coverImage: UIImage?
    public let width: CGFloat
    public let height: CGFloat
    public var interactiveTilt: Bool = false
    public var request: BookCoverRequest? = nil
    public var onTapOpen: (() -> Void)? = nil
    public var onPreviewPageChanged: ((_ previewPageOneBased: Int, _ totalCount: Int) -> Void)? = nil

    @State private var dragTiltDeg: Double = 0
    @State private var dragTranslation: CGFloat = 0
    @State private var activePreviewPageIndex: Int = 0
    @State private var totalPages: Int = 1
    @State private var pagedImages: [Int: UIImage] = [:]
    @State private var isHingedOpen: Bool = false
    @State private var leafFlipPhase: CGFloat = 0

    public init(
        title: String,
        kind: BookVisualKind,
        accent: Color = YuewenTheme.Colors.botanicalEmerald,
        coverImage: UIImage?,
        width: CGFloat = 104,
        height: CGFloat = 147,
        interactiveTilt: Bool = false,
        request: BookCoverRequest? = nil,
        onTapOpen: (() -> Void)? = nil,
        onPreviewPageChanged: ((_ previewPageOneBased: Int, _ totalCount: Int) -> Void)? = nil
    ) {
        self.title = title
        self.kind = kind
        self.accent = accent
        self.coverImage = coverImage
        self.width = width
        self.height = height
        self.interactiveTilt = interactiveTilt
        self.request = request
        self.onTapOpen = onTapOpen
        self.onPreviewPageChanged = onPreviewPageChanged
    }

    private var displayedTopImage: UIImage? {
        if kind == .sheafOfPages {
            return pagedImages[activePreviewPageIndex] ?? coverImage
        }
        return coverImage
    }

    private var displayedInnerBookLeafImage: UIImage? {
        let leafIdx = max(1, activePreviewPageIndex == 0 ? 1 : activePreviewPageIndex)
        return pagedImages[leafIdx] ?? coverImage
    }

    public var body: some View {
        let isMini = width < 64
        let pageThickness: CGFloat = isMini ? 5 : 10
        let cornerChamfer: CGFloat = isMini ? 2 : 5
        let baseAngle = isMini ? -7.0 : (-14.0 + dragTiltDeg)

        if interactiveTilt {
            graphicObjectBody(isMini: isMini, pageThickness: pageThickness, cornerChamfer: cornerChamfer, baseAngle: baseAngle)
                .contentShape(Rectangle())
                .highPriorityGesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { val in
                            guard hypot(val.translation.width, val.translation.height) >= 4 else { return }
                            dragTranslation = val.translation.width
                            if kind == .sheafOfPages {
                                dragTiltDeg = max(-24, min(20, Double(val.translation.width) * 0.35))
                                leafFlipPhase = min(1.0, abs(val.translation.width) / 48.0)
                            } else {
                                // 精装书卷向右/左拨动封面：顺滑沿左侧书脊铰链掀开硬壳封盖露出版心内页
                                let openAmount = max(-68.0, min(8.0, Double(val.translation.width) * 0.95 - (isHingedOpen ? 56.0 : 0.0)))
                                dragTiltDeg = openAmount
                                if abs(val.translation.width) > 12, pagedImages[1] == nil {
                                    loadPreviewPage(index: 1)
                                }
                            }
                        }
                        .onEnded { val in
                            let dx = val.translation.width
                            let dy = val.translation.height
                            if hypot(dx, dy) < 8 {
                                dragTiltDeg = isHingedOpen ? -56.0 : 0.0
                                dragTranslation = 0
                                leafFlipPhase = 0
                                onTapOpen?()
                                return
                            }

                            let feedback = UISelectionFeedbackGenerator()
                            feedback.prepare()

                            if kind == .sheafOfPages {
                                if abs(dx) > 10 {
                                    let delta = dx < 0 ? 1 : -1
                                    let nextIdx = max(0, activePreviewPageIndex + delta)
                                    feedback.selectionChanged()
                                    withAnimation(YuewenMotion.fluidMorph) {
                                        activePreviewPageIndex = nextIdx
                                    }
                                    onPreviewPageChanged?(nextIdx + 1, max(1, totalPages))
                                    loadPreviewPage(index: nextIdx)
                                }
                                withAnimation(YuewenMotion.fluidMorph) {
                                    dragTiltDeg = 0
                                    dragTranslation = 0
                                    leafFlipPhase = 0
                                }
                            } else {
                                if abs(dx) > 12 {
                                    feedback.selectionChanged()
                                    if dx < -12 {
                                        if isHingedOpen {
                                            let nextCh = max(1, activePreviewPageIndex + 1)
                                            activePreviewPageIndex = nextCh
                                            loadPreviewPage(index: nextCh)
                                        } else {
                                            isHingedOpen = true
                                            activePreviewPageIndex = max(1, activePreviewPageIndex)
                                            loadPreviewPage(index: activePreviewPageIndex)
                                        }
                                        onPreviewPageChanged?(activePreviewPageIndex + 1, max(1, totalPages))
                                    } else {
                                        isHingedOpen = false
                                        onPreviewPageChanged?(1, max(1, totalPages))
                                    }
                                }
                                withAnimation(YuewenMotion.bookOpenCurve) {
                                    dragTiltDeg = isHingedOpen ? -56.0 : 0.0
                                    dragTranslation = 0
                                }
                            }
                        }
                )
                .task(id: request?.cacheKey ?? title) {
                    if let req = request {
                        if let cachedCount = BookCoverService.shared.cachedPageCount(for: req) {
                            totalPages = max(1, cachedCount)
                            onPreviewPageChanged?(activePreviewPageIndex + 1, totalPages)
                        }
                        if kind == .boundVolume {
                            let firstLeaf = await BookCoverService.shared.loadInteractivePage(for: req, pageIndex: 1)
                            totalPages = max(1, firstLeaf.totalCount)
                            pagedImages[1] = firstLeaf.image
                            onPreviewPageChanged?(activePreviewPageIndex + 1, totalPages)
                        }
                    }
                }
        } else {
            graphicObjectBody(isMini: isMini, pageThickness: pageThickness, cornerChamfer: cornerChamfer, baseAngle: baseAngle)
        }
    }

    private func loadPreviewPage(index: Int) {
        guard let req = request else { return }
        Task { @MainActor in
            let res = await BookCoverService.shared.loadInteractivePage(for: req, pageIndex: index)
            totalPages = max(1, res.totalCount)
            let bounded = index % max(1, res.totalCount)
            pagedImages[bounded] = res.image
            if bounded != index {
                activePreviewPageIndex = bounded
            }
            onPreviewPageChanged?(bounded + 1, totalPages)
        }
    }

    @ViewBuilder
    private func graphicObjectBody(
        isMini: Bool,
        pageThickness: CGFloat,
        cornerChamfer: CGFloat,
        baseAngle: Double
    ) -> some View {
        switch kind {
        case .sheafOfPages:
            // PDF 拟物化形态：可左右滑动切页的一沓叠摞道林纸页 + 铜橙/墨绿铁丝书夹 + 翻页手写页码角标
            ZStack(alignment: .topLeading) {
                ArchitecturalChamferShape(topLeading: 0, topTrailing: cornerChamfer, bottomTrailing: 0, bottomLeading: 1)
                    .fill(YuewenTheme.PaperLedger.paperDeepEdge)
                    .overlay(
                        ArchitecturalChamferShape(topLeading: 0, topTrailing: cornerChamfer, bottomTrailing: 0, bottomLeading: 1)
                            .strokeBorder(YuewenTheme.PaperLedger.inkPrimary.opacity(0.65), lineWidth: 0.9)
                    )
                    .frame(width: width, height: height)
                    .rotationEffect(.degrees(isMini ? 3.8 : 3.2), anchor: .bottomLeading)
                    .offset(x: isMini ? 3.5 : 6.0, y: isMini ? 2.5 : 4.5)

                ArchitecturalChamferShape(topLeading: 0, topTrailing: cornerChamfer, bottomTrailing: 0, bottomLeading: 1)
                    .fill(YuewenTheme.PaperLedger.paperUnderSheet)
                    .overlay(
                        ArchitecturalChamferShape(topLeading: 0, topTrailing: cornerChamfer, bottomTrailing: 0, bottomLeading: 1)
                            .strokeBorder(YuewenTheme.PaperLedger.inkPrimary.opacity(0.55), lineWidth: 0.9)
                    )
                    .frame(width: width, height: height)
                    .rotationEffect(.degrees(isMini ? -2.6 : -2.0), anchor: .bottomTrailing)
                    .offset(x: isMini ? 1.4 : 2.8, y: isMini ? 1.0 : 2.0)

                ZStack(alignment: .topLeading) {
                    coverPageContent(image: displayedTopImage, width: width, height: height, chamfer: cornerChamfer, isMini: isMini)

                    // 金属折叠文件夹
                    HStack(spacing: 0) {
                        Rectangle()
                            .fill(YuewenTheme.PaperLedger.spineLeather)
                            .frame(width: isMini ? 10 : 18, height: isMini ? 4.5 : 8)
                        Rectangle()
                            .fill(YuewenTheme.PaperLedger.spineOrangeBand)
                            .frame(width: isMini ? 3 : 5, height: isMini ? 4.5 : 8)
                    }
                    .overlay(Rectangle().strokeBorder(YuewenTheme.PaperLedger.inkPrimary.opacity(0.75), lineWidth: 0.7))
                    .offset(x: isMini ? 5 : 10, y: isMini ? -2 : -3.5)

                    if interactiveTilt && activePreviewPageIndex > 0 {
                        Text("p.\(activePreviewPageIndex + 1)")
                            .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(YuewenTheme.PaperLedger.paperBase)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1.5)
                            .background(YuewenTheme.PaperLedger.marginOrangeRule)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                            .padding(3)
                    }
                }
                .offset(x: dragTranslation * 0.14)
                .rotation3DEffect(
                    .degrees(interactiveTilt ? (-4.0 + dragTiltDeg * 0.85) : baseAngle * 0.60),
                    axis: (x: 0.04, y: 1, z: 0),
                    anchor: .leading,
                    perspective: 0.50
                )
            }
            .frame(width: width + pageThickness + 4, height: height + (isMini ? 4 : 8), alignment: .topLeading)

        case .boundVolume:
            // EPUB 拟物化形态：锋利切角硬壳精装本（滑动时可真实掀开封面偷窥奶油扉页与章节内容，伴随书签丝带摆动）
            let spineW: CGFloat = isMini ? 7 : 13
            let volShape = ArchitecturalChamferShape(topLeading: 0, topTrailing: cornerChamfer, bottomTrailing: 0, bottomLeading: 1)
            let lidAngle = interactiveTilt ? (-5.0 + min(0, dragTiltDeg)) : baseAngle

            ZStack(alignment: .leading) {
                // 后封底硬壳板
                volShape
                    .fill(YuewenTheme.PaperLedger.spineLeather.opacity(0.90))
                    .overlay(volShape.strokeBorder(YuewenTheme.PaperLedger.inkPrimary.opacity(0.8), lineWidth: 0.9))
                    .frame(width: width, height: height)
                    .offset(x: pageThickness, y: isMini ? 2.5 : 4.5)

                // 厚切奶油内页（在掀开封面时直接显现真实章节扉页内容）
                ZStack(alignment: .bottomTrailing) {
                    coverPageContent(
                        image: isHingedOpen || dragTiltDeg < -12 ? displayedInnerBookLeafImage : nil,
                        width: max(12, width - 4),
                        height: height - 2,
                        chamfer: cornerChamfer,
                        isMini: isMini
                    )

                    if isHingedOpen {
                        Text("Ch.\(max(1, activePreviewPageIndex))")
                            .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(YuewenTheme.PaperLedger.paperBase)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1.5)
                            .background(YuewenTheme.PaperLedger.spineLeather)
                            .padding(3)
                    }
                }
                .background(YuewenTheme.PaperLedger.paperBase)
                .clipShape(volShape)
                .overlay(volShape.strokeBorder(YuewenTheme.PaperLedger.inkSecondary.opacity(0.65), lineWidth: 0.85))
                .offset(x: pageThickness * 0.45, y: isMini ? 1.2 : 2.2)

                // 精装书签名义丝带尾（随掀盖微微晃动）
                if interactiveTilt {
                    Rectangle()
                        .fill(YuewenTheme.PaperLedger.marginOrangeRule)
                        .frame(width: 4, height: isHingedOpen ? 10 : 7)
                        .offset(x: width * 0.46, y: height * 0.5 + 3)
                        .rotationEffect(.degrees(isHingedOpen ? -14 : 0))
                }

                // 精装前封面 + 左侧书脊（可沿书脊掀开偷窥内页！）
                HStack(spacing: 0) {
                    ZStack {
                        YuewenTheme.PaperLedger.spineLeather
                        VStack {
                            Rectangle().fill(YuewenTheme.PaperLedger.spineOrangeBand).frame(height: 1.8)
                            Spacer()
                            Rectangle().fill(YuewenTheme.PaperLedger.spineOrangeBand).frame(height: 1.8)
                        }
                        .padding(.vertical, isMini ? 5 : 13)
                    }
                    .frame(width: spineW)
                    .overlay(Rectangle().fill(YuewenTheme.PaperLedger.paperBase.opacity(0.35)).frame(width: 1), alignment: .trailing)

                    coverPageContent(image: coverImage, width: max(12, width - spineW), height: height, chamfer: 0, isMini: isMini)
                }
                .frame(width: width, height: height)
                .clipShape(volShape)
                .overlay(volShape.strokeBorder(YuewenTheme.PaperLedger.inkPrimary, lineWidth: isMini ? 0.95 : 1.15))
                .rotation3DEffect(
                    .degrees(lidAngle),
                    axis: (x: 0.04, y: 1, z: 0),
                    anchor: .leading,
                    perspective: 0.46
                )
            }
            .frame(width: width + pageThickness + 4, height: height + (isMini ? 4 : 8), alignment: .topLeading)
        }
    }

    @ViewBuilder
    private func coverPageContent(image: UIImage?, width: CGFloat, height: CGFloat, chamfer: CGFloat, isMini: Bool) -> some View {
        let content = ZStack(alignment: .topLeading) {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: width, height: height)
                    .clipped()
            } else {
                YuewenTheme.PaperLedger.paperBase
                if !isMini {
                    Text(title)
                        .font(YuewenFonts.displaySerif(size: 12, bold: true))
                        .foregroundStyle(YuewenTheme.PaperLedger.inkPrimary)
                        .lineLimit(3)
                        .padding(10)
                }
            }
        }
        .frame(width: width, height: height)

        if chamfer > 0 {
            let s = ArchitecturalChamferShape(topLeading: 0, topTrailing: chamfer, bottomTrailing: 0, bottomLeading: 1)
            content
                .clipShape(s)
                .overlay(s.strokeBorder(YuewenTheme.PaperLedger.inkPrimary.opacity(0.75), lineWidth: isMini ? 0.85 : 1.05))
        } else {
            content
        }
    }
}

// MARK: - 源坐标锚定 3D 开卷/弹册转场系统（PDF 按钮弹出册子 vs EPUB 掀开精装封面）

public struct BookOpeningDescriptor: Equatable, Sendable {
    public let title: String
    public let category: String
    public let formatLabel: String
    public let visualKind: BookVisualKind
    public let originFrame: CGRect?
    public let coverImage: UIImage?

    public init(
        title: String,
        category: String,
        formatLabel: String,
        visualKind: BookVisualKind = .boundVolume,
        originFrame: CGRect? = nil,
        coverImage: UIImage? = nil
    ) {
        self.title = title
        self.category = category
        self.formatLabel = formatLabel
        self.visualKind = visualKind
        self.originFrame = originFrame
        self.coverImage = coverImage
    }
}

/// 差异化物理转场覆层：
/// - PDF（`sheafOfPages`）：直接从被点击按钮所在的坐标框“拔出”一沓微旋散页，扇形平铺展开为 DIN 纸张进入纯净页；
/// - EPUB（`boundVolume`）：从被点击位置托起深墨绿布面精装书，绕左侧书脊铰链掀开硬壳前封露出书页并落位精装对页。
public struct BookOpeningTransitionOverlay: View {
    public let descriptor: BookOpeningDescriptor
    public let palettePreset: YuewenPalettePreset
    public let isDarkTheme: Bool
    public let phase: CGFloat

    public init(
        descriptor: BookOpeningDescriptor,
        palettePreset: YuewenPalettePreset = .emeraldApricot,
        isDarkTheme: Bool = true,
        phase: CGFloat
    ) {
        self.descriptor = descriptor
        self.palettePreset = palettePreset
        self.isDarkTheme = isDarkTheme
        self.phase = phase
    }

    public var body: some View {
        let tokens = YuewenPaletteTokens.resolve(palettePreset)

        GeometryReader { geo in
            let stageRect = geo.frame(in: .global)
            let p = max(0.0, min(1.0, Double(phase)))
            let easeP = 1.0 - pow(1.0 - p, 2.6)

            let finalWidth = min(560.0, geo.size.width * 0.56)
            let finalHeight = min(geo.size.height * 0.80, finalWidth * YuewenMath.paperRatio)

            let startCenter: CGPoint = {
                if let origin = descriptor.originFrame, origin.width > 1 {
                    return CGPoint(
                        x: origin.midX - stageRect.minX,
                        y: origin.midY - stageRect.minY
                    )
                }
                return CGPoint(x: geo.size.width * 0.24, y: geo.size.height * 0.50)
            }()
            let endCenter = CGPoint(x: geo.size.width * 0.5, y: geo.size.height * 0.5)

            let curCenterX = startCenter.x + (endCenter.x - startCenter.x) * CGFloat(min(1.0, easeP * 1.18))
            let curCenterY = startCenter.y + (endCenter.y - startCenter.y) * CGFloat(min(1.0, easeP * 1.18))
            let scaleProgress = 0.26 + 0.74 * CGFloat(min(1.0, easeP * 1.05))
            let backdropAlpha = min(0.92, p * 1.35) * (p > 0.88 ? max(0.0, (1.0 - p) / 0.12) : 1.0)
            let objectAlpha = p > 0.88 ? max(0.0, (1.0 - p) / 0.12) : 1.0

            ZStack {
                tokens.groundColor
                    .opacity(backdropAlpha)
                    .ignoresSafeArea()

                Group {
                    if descriptor.visualKind == .sheafOfPages {
                        sheafPopOutView(width: finalWidth, height: finalHeight, phase: p, tokens: tokens)
                    } else {
                        hardcoverOpenView(width: finalWidth, height: finalHeight, phase: p, tokens: tokens)
                    }
                }
                .scaleEffect(scaleProgress)
                .position(x: curCenterX, y: curCenterY)
                .opacity(objectAlpha)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func sheafPopOutView(width: CGFloat, height: CGFloat, phase p: Double, tokens: YuewenPaletteTokens) -> some View {
        // 阶段一 (0...0.55)：散页一沓从按钮内飞出，呈现 ±7° 扇形散开再合拢
        let fanSpread = sin(min(1.0, p / 0.75) * .pi)
        let topLeafTurn = max(0.0, min(1.0, (p - 0.22) / 0.65)) * 162.0
        let pageShape = ArchitecturalChamferShape(topLeading: 1, topTrailing: YuewenMath.fib8, bottomTrailing: 1, bottomLeading: 2)

        ZStack(alignment: .leading) {
            // 底层 2 张错位散页（呈现「一沓册子」立体堆叠动感）
            pageShape
                .fill(YuewenTheme.PaperLedger.paperUnderSheet)
                .overlay(pageShape.strokeBorder(YuewenTheme.PaperLedger.inkPrimary.opacity(0.65), lineWidth: 1.1))
                .frame(width: width, height: height)
                .rotationEffect(.degrees(7.5 * fanSpread), anchor: .bottomLeading)
                .offset(x: CGFloat(14 * fanSpread), y: CGFloat(10 * fanSpread))

            pageShape
                .fill(YuewenTheme.PaperLedger.paperBase)
                .overlay(pageShape.strokeBorder(tokens.strongBorderColor, lineWidth: 1.2))
                .frame(width: width, height: height)
                .overlay(alignment: .topLeading) {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 8) {
                            Rectangle().fill(tokens.sparkColor).frame(width: 24, height: 3)
                            Text("MANUSCRIPT FOLIO")
                                .font(YuewenFonts.humanistUI(size: 10, weight: .bold))
                                .foregroundStyle(YuewenTheme.PaperLedger.inkSecondary)
                        }
                        Text(descriptor.title)
                            .font(YuewenFonts.displaySerif(size: 24, bold: true))
                            .foregroundStyle(YuewenTheme.PaperLedger.inkPrimary)
                        Rectangle().fill(YuewenTheme.PaperLedger.ruledInkLine).frame(height: 1)
                    }
                    .padding(32)
                }

            // 顶层真实首页随旋转掀开
            if topLeafTurn < 156 {
                coverBoard(width: width, height: height, spineTint: tokens.accentColor, tokens: tokens, isHardcover: false)
                    .rotation3DEffect(
                        .degrees(-topLeafTurn),
                        axis: (x: 0.04, y: 1, z: 0),
                        anchor: .leading,
                        perspective: 0.42
                    )
                    .opacity(topLeafTurn > 90 ? max(0, 1.0 - (topLeafTurn - 90) / 60.0) : 1.0)
            }
        }
    }

    @ViewBuilder
    private func hardcoverOpenView(width: CGFloat, height: CGFloat, phase p: Double, tokens: YuewenPaletteTokens) -> some View {
        let coverAngle = max(0.0, min(172.0, (p - 0.06) / 0.86 * 172.0))
        let midLeafAngle = max(0.0, min(158.0, (p - 0.22) / 0.72 * 158.0))
        let rim = ArchitecturalChamferShape(topLeading: 1, topTrailing: YuewenMath.fib8, bottomTrailing: 1, bottomLeading: 2)

        ZStack(alignment: .leading) {
            // 1. 深墨绿硬壳外封底托底边框（精装质感外沿）
            rim
                .fill(YuewenTheme.PaperLedger.spineLeather)
                .overlay(rim.strokeBorder(tokens.sparkColor.opacity(0.6), lineWidth: 1.5))
                .frame(width: width + 14, height: height + 14)
                .offset(x: -4, y: -2)

            // 2. 右侧精装净洁奶油内页
            rim
                .fill(Color(red: 0.988, green: 0.957, blue: 0.902))
                .overlay(rim.strokeBorder(YuewenTheme.PaperLedger.inkPrimary.opacity(0.45), lineWidth: 1.0))
                .frame(width: width, height: height)
                .overlay(alignment: .topLeading) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(descriptor.title)
                            .font(YuewenFonts.displaySerif(size: 24, bold: true))
                            .foregroundStyle(YuewenTheme.PaperLedger.inkPrimary)
                        Rectangle().fill(tokens.sparkColor).frame(width: 42, height: 2)
                    }
                    .padding(36)
                }

            // 3. 跟随掀起的薄奶油扉页
            if p > 0.14 && midLeafAngle < 145 {
                rim
                    .fill(YuewenTheme.PaperLedger.paperBase)
                    .overlay(rim.strokeBorder(YuewenTheme.PaperLedger.inkSecondary.opacity(0.35), lineWidth: 0.9))
                    .frame(width: width - 4, height: height - 4)
                    .rotation3DEffect(
                        .degrees(-midLeafAngle),
                        axis: (x: 0, y: 1, z: 0),
                        anchor: .leading,
                        perspective: 0.44
                    )
                    .opacity(midLeafAngle > 100 ? 0.0 : 0.94)
            }

            // 4. 真实硬壳封面绕书脊铰链掀开（过 90° 后切换内衬大理石纸面）
            ZStack {
                if coverAngle < 90.0 {
                    coverBoard(width: width, height: height, spineTint: YuewenTheme.PaperLedger.spineLeather, tokens: tokens, isHardcover: true)
                } else {
                    rim
                        .fill(YuewenTheme.PaperLedger.paperUnderSheet)
                        .overlay(rim.strokeBorder(tokens.strongBorderColor, lineWidth: 1.1))
                }
            }
            .frame(width: width, height: height)
            .rotation3DEffect(
                .degrees(-coverAngle),
                axis: (x: 0, y: 1, z: 0),
                anchor: .leading,
                perspective: 0.40
            )
        }
    }

    @ViewBuilder
    private func coverBoard(
        width: CGFloat,
        height: CGFloat,
        spineTint: Color,
        tokens: YuewenPaletteTokens,
        isHardcover: Bool
    ) -> some View {
        let shape = ArchitecturalChamferShape(topLeading: 0, topTrailing: YuewenMath.fib8, bottomTrailing: 0, bottomLeading: 2)
        HStack(spacing: 0) {
            if isHardcover {
                ZStack {
                    spineTint
                    VStack {
                        Rectangle().fill(tokens.sparkColor).frame(height: 2.5)
                        Spacer()
                        Rectangle().fill(tokens.sparkColor).frame(height: 2.5)
                    }
                    .padding(.vertical, 28)
                }
                .frame(width: 16)
            }

            if let img = descriptor.coverImage {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFill()
                    .frame(width: isHardcover ? width - 16 : width, height: height)
                    .clipped()
            } else {
                ZStack(alignment: .topLeading) {
                    YuewenTheme.PaperLedger.paperBase
                    VStack(alignment: .leading, spacing: 14) {
                        Rectangle().fill(tokens.sparkColor).frame(width: 34, height: 3)
                        Text(descriptor.title)
                            .font(YuewenFonts.displaySerif(size: 26, bold: true))
                            .foregroundStyle(YuewenTheme.PaperLedger.inkPrimary)
                        Spacer()
                        Text(descriptor.category)
                            .font(YuewenFonts.manuscriptHand(size: 13))
                            .foregroundStyle(YuewenTheme.PaperLedger.inkSecondary)
                    }
                    .padding(30)
                }
                .frame(width: isHardcover ? width - 16 : width, height: height)
            }
        }
        .frame(width: width, height: height)
        .clipShape(shape)
        .overlay(shape.strokeBorder(tokens.strongBorderColor, lineWidth: 1.5))
    }
}
