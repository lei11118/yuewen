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

/// 首页右下角 1/4 深色雕版镂空透光画板：
/// - 在深色矿石底板上以真正阴刻掏空（`destinationOut`）切削出锐利植物与数理几何镂空，底部衬以流转变化的光带箔层；
/// - 统一视觉语言支持 6 种意象：`金葵` / `山百合` / `疏寒梅` / `折山茶` / `岁寒松` / `黄道仪`；
/// - 切换意象触发机械快门光闸转场（`shutterIris`），拖拽、悬停、换签或开书退场实时触发光带色相漂移。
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
        let tiltAngle = Double(tiltOffset.width - tiltOffset.height) * 0.045 + extraRotationDeg

        ZStack {
            CarvedPlateMotifCanvas(
                motif: displayedMotif,
                palettePreset: palettePreset,
                isDarkTheme: isDarkTheme,
                plateSurfaceColor: plateSurfaceColor,
                lightPhase: shiftPhase,
                rotationDegrees: tiltAngle + (isGlidingAway ? 14.0 : 0.0),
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
                            extraRotationDeg += 11.0
                            lightPhase += 0.42
                        } else {
                            lightPhase += 0.25
                        }
                    }
                    if isTap {
                        onTapFlower?()
                    }
                }
        )
        .onChange(of: interactionPulse) { _, newVal in
            withAnimation(YuewenMotion.sunflowerGlide) {
                extraRotationDeg += (newVal % 2 == 0) ? 9.0 : -6.0
                lightPhase += 0.34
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
            x: isGlidingAway ? 220 : tiltOffset.width * 0.12,
            y: isGlidingAway ? 160 : tiltOffset.height * 0.12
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

    var body: some View {
        let tokens = YuewenPaletteTokens.resolve(palettePreset)
        let effectiveDark = isDarkTheme && palettePreset.isDarkFirst

        Canvas { ctx, size in
            guard size.width > 20, size.height > 20 else { return }
            let center = CGPoint(x: size.width - 8, y: size.height - 8)
            let maxRadius = min(size.width, size.height) * 0.94
            let rotRad = rotationDegrees * .pi / 180.0

            // Step 1: 底层流转箔光板（内缩藏于底板下方，严格避免任何亚像素方框边缝）
            let beamOffsetX = CGFloat(sin(lightPhase * .pi * 2.0)) * size.width * 0.28
            let beamOffsetY = CGFloat(cos(lightPhase * .pi * 1.4)) * size.height * 0.24
            let warmApricotGlow = effectiveDark
                ? Color(red: 0.988, green: 0.875, blue: 0.722)
                : tokens.accentColor
            let amberSparkGlow = tokens.sparkColor
            let deepEmeraldGlow = effectiveDark
                ? Color(red: 0.259, green: 0.808, blue: 0.569)
                : tokens.primaryColor

            let foilRect = CGRect(origin: .zero, size: size)
            let insetFoilRect = CGRect(x: 6, y: 6, width: max(1, size.width - 6), height: max(1, size.height - 6))
            ctx.fill(
                Path(insetFoilRect),
                with: .linearGradient(
                    Gradient(stops: [
                        .init(color: deepEmeraldGlow, location: 0.0),
                        .init(color: warmApricotGlow, location: 0.52),
                        .init(color: amberSparkGlow, location: 1.0)
                    ]),
                    startPoint: CGPoint(x: beamOffsetX, y: size.height * 0.2 + beamOffsetY),
                    endPoint: CGPoint(x: size.width - beamOffsetX * 0.6, y: size.height)
                )
            )

            // 箔光层上的精细斜向波纹高光
            let sheenCenter = CGPoint(
                x: size.width * (0.58 + 0.22 * sin(lightPhase * .pi * 2.0)),
                y: size.height * (0.62 + 0.18 * cos(lightPhase * .pi * 2.0))
            )
            ctx.fill(
                Path(ellipseIn: CGRect(x: sheenCenter.x - maxRadius * 0.6, y: sheenCenter.y - maxRadius * 0.6, width: maxRadius * 1.2, height: maxRadius * 1.2)),
                with: .radialGradient(
                    Gradient(colors: [
                        (effectiveDark ? Color.white : amberSparkGlow).opacity(0.65),
                        amberSparkGlow.opacity(0.32),
                        Color.clear
                    ]),
                    center: sheenCenter,
                    startRadius: 4,
                    endRadius: maxRadius * 0.75
                )
            )

            // Step 2: 同色无接缝硬壳盖板 + 阴刻掏空孔道 (.destinationOut)
            let carvePaths = buildMotifPaths(
                motif: motif,
                center: center,
                maxRadius: maxRadius,
                rotRad: rotRad
            )

            let plateColor = plateSurfaceColor ?? tokens.surfaceColor
            ctx.drawLayer { layer in
                layer.fill(Path(foilRect), with: .color(plateColor))

                // 使用 destinationOut 从笔记本封面上物理“刻穿”镂空轮廓，透出下方流光箔层
                layer.blendMode = .destinationOut
                for item in carvePaths.cutouts {
                    if let width = item.strokeWidth {
                        layer.stroke(
                            item.path,
                            with: .color(.white),
                            style: StrokeStyle(lineWidth: width, lineCap: .square, lineJoin: .miter)
                        )
                    } else {
                        layer.fill(item.path, with: .color(.white))
                    }
                }

                // 快门切换光闸闭合遮罩
                if shutterProgress > 0.01 {
                    let shutterBand = CGRect(
                        x: center.x - maxRadius * 1.15 * shutterProgress,
                        y: center.y - maxRadius * 1.15 * shutterProgress,
                        width: maxRadius * 1.25 * shutterProgress,
                        height: maxRadius * 1.25 * shutterProgress
                    )
                    layer.blendMode = .normal
                    layer.fill(Path(shutterBand), with: .color(plateColor.opacity(Double(shutterProgress))))
                }
            }

            // Step 3: 阴刻孔缘斜切錾刻高光
            let chiselRimColor = effectiveDark
                ? tokens.primaryColor.opacity(0.36)
                : tokens.sparkColor.opacity(0.45)
            let shadowRimColor = Color.black.opacity(effectiveDark ? 0.52 : 0.22)

            for (idx, item) in carvePaths.cutouts.enumerated() where item.drawBevel {
                if let w = item.strokeWidth {
                    ctx.stroke(
                        item.path,
                        with: .color(chiselRimColor),
                        style: StrokeStyle(lineWidth: max(0.8, w * 0.18), lineCap: .square, lineJoin: .miter)
                    )
                } else {
                    ctx.stroke(
                        item.path,
                        with: .color(idx % 2 == 0 ? chiselRimColor : shadowRimColor),
                        lineWidth: 0.9
                    )
                }
            }

            // Step 4: 数理比例精密刻度角线（所有 6 款意象统一保留建筑制图定位标线）
            let gridRadii: [CGFloat] = [
                maxRadius * YuewenMath.invPhi2,
                maxRadius * YuewenMath.invPhi,
                maxRadius * 0.94
            ]
            for (rIdx, r) in gridRadii.enumerated() {
                var guide = Path()
                guide.addArc(center: center, radius: r, startAngle: .degrees(178), endAngle: .degrees(272), clockwise: false)
                let tickColor = tokens.strongBorderColor.opacity(rIdx == 1 ? 0.48 : 0.26)
                let style = rIdx == 0
                    ? StrokeStyle(lineWidth: 0.85, dash: [YuewenMath.fib5, YuewenMath.fib8])
                    : StrokeStyle(lineWidth: 0.75)
                ctx.stroke(guide, with: .color(tickColor), style: style)
            }
        }
    }

    // MARK: - 六款统一阴刻雕版几何生成器

    private struct CarveElement {
        let path: Path
        let strokeWidth: CGFloat?
        let drawBevel: Bool

        init(fill path: Path, bevel: Bool = true) {
            self.path = path
            self.strokeWidth = nil
            self.drawBevel = bevel
        }

        init(stroke path: Path, width: CGFloat, bevel: Bool = true) {
            self.path = path
            self.strokeWidth = width
            self.drawBevel = bevel
        }
    }

    private struct MotifCarveSet {
        let cutouts: [CarveElement]
    }

    private func buildMotifPaths(
        motif: CarvedMotifKind,
        center: CGPoint,
        maxRadius: CGFloat,
        rotRad: Double
    ) -> MotifCarveSet {
        var elements: [CarveElement] = []

        switch motif {
        case .sunflower:
            // 重塑棱角金葵：1) 外环剑棱护瓣 2) 内环黄金角尖锐花瓣 3) 镂空环盘与斐波那契 137.5° 籽粒孔阵
            let outerCount = 18
            for i in 0..<outerCount {
                let theta = Double(i) * (2.0 * .pi / Double(outerCount)) + rotRad * 0.55
                guard cos(theta) < 0.26 && sin(theta) < 0.26 else { continue }
                let petal = angularDiamondPetal(
                    center: center,
                    angleRad: theta,
                    innerR: maxRadius * 0.30,
                    length: maxRadius * 0.64,
                    halfWidth: maxRadius * 0.068
                )
                elements.append(.init(fill: petal))
            }

            let innerCount = 24
            for i in 0..<innerCount {
                let theta = Double(i) * (2.0 * .pi / Double(innerCount)) + 0.13 + rotRad
                guard cos(theta) < 0.26 && sin(theta) < 0.26 else { continue }
                let scale = 1.0 + 0.06 * sin(Double(i) * YuewenMath.phi)
                let petal = angularDiamondPetal(
                    center: center,
                    angleRad: theta,
                    innerR: maxRadius * 0.25,
                    length: maxRadius * 0.44 * scale,
                    halfWidth: maxRadius * 0.044
                )
                elements.append(.init(fill: petal))
            }

            // 花盘分界镂空细环
            var halo = Path()
            let haloR = maxRadius * 0.23
            halo.addArc(center: center, radius: haloR, startAngle: .degrees(175), endAngle: .degrees(275), clockwise: false)
            elements.append(.init(stroke: halo, width: 2.2))

            // 黄金角籽粒镂空钻孔
            for idx in 1...76 {
                let norm = sqrt(Double(idx) / 76.0)
                let r = norm * Double(maxRadius * 0.20)
                let a = Double(idx) * YuewenMath.goldenAngleRad + rotRad * 0.4
                let x = center.x + CGFloat(cos(a) * r)
                let y = center.y + CGFloat(sin(a) * r)
                guard cos(a) < 0.32 && sin(a) < 0.32 else { continue }
                let d = CGFloat(2.6 + norm * 3.0)
                let seedRect = CGRect(x: x - d * 0.5, y: y - d * 0.5, width: d, height: d)
                let diamond = diamondPath(in: seedRect)
                elements.append(.init(fill: diamond, bevel: false))
            }

        case .lily:
            // 幽谷山百合：三片大幅舒展剑叶 + 两朵错落建筑折棱六瓣百合镂空 + 细长花丝柱头
            let primaryOrigin = CGPoint(x: center.x - maxRadius * 0.42, y: center.y - maxRadius * 0.36)
            let secondaryOrigin = CGPoint(x: center.x - maxRadius * 0.16, y: center.y - maxRadius * 0.60)

            // 剑叶群（从角落扇形扫出）
            let leafAngles: [(Double, CGFloat, CGFloat)] = [
                (3.42, maxRadius * 0.90, maxRadius * 0.056),
                (3.78, maxRadius * 0.84, maxRadius * 0.048),
                (4.42, maxRadius * 0.78, maxRadius * 0.052)
            ]
            for (ang, len, hw) in leafAngles {
                elements.append(.init(fill: angularDiamondPetal(
                    center: CGPoint(x: center.x - 8, y: center.y - 8),
                    angleRad: ang + rotRad * 0.25,
                    innerR: maxRadius * 0.08,
                    length: len,
                    halfWidth: hw
                )))
            }

            // 茎脉通道
            var stem1 = Path()
            stem1.move(to: CGPoint(x: center.x - 6, y: center.y - 6))
            stem1.addLine(to: primaryOrigin)
            elements.append(.init(stroke: stem1, width: 3.4))

            var stem2 = Path()
            stem2.move(to: CGPoint(x: center.x - 6, y: center.y - 6))
            stem2.addLine(to: secondaryOrigin)
            elements.append(.init(stroke: stem2, width: 2.6))

            // 主百合 6 枚折棱星瓣
            for k in 0..<6 {
                let a = Double(k) * (.pi / 3.0) + 0.35 + rotRad * 0.6
                let isOuter = k % 2 == 0
                elements.append(.init(fill: angularDiamondPetal(
                    center: primaryOrigin,
                    angleRad: a,
                    innerR: maxRadius * 0.04,
                    length: maxRadius * (isOuter ? 0.32 : 0.27),
                    halfWidth: maxRadius * (isOuter ? 0.068 : 0.055)
                )))
            }
            elements.append(.init(fill: diamondPath(in: CGRect(x: primaryOrigin.x - 7, y: primaryOrigin.y - 7, width: 14, height: 14))))

            // 副苞花 5 瓣
            for k in 0..<5 {
                let a = Double(k) * (2.0 * .pi / 5.0) - 0.5 + rotRad * 0.4
                elements.append(.init(fill: angularDiamondPetal(
                    center: secondaryOrigin,
                    angleRad: a,
                    innerR: maxRadius * 0.025,
                    length: maxRadius * 0.19,
                    halfWidth: maxRadius * 0.045
                )))
            }

        case .plumBlossom:
            // 疏枝寒梅：折角刚劲主枝干 + 错落三朵宋漆阴刻五瓣梅花 + 星芒花蕊
            let branchPts: [[CGPoint]] = [
                [
                    CGPoint(x: center.x - 4, y: center.y - 4),
                    CGPoint(x: center.x - maxRadius * 0.28, y: center.y - maxRadius * 0.22),
                    CGPoint(x: center.x - maxRadius * 0.48, y: center.y - maxRadius * 0.50),
                    CGPoint(x: center.x - maxRadius * 0.80, y: center.y - maxRadius * 0.68)
                ],
                [
                    CGPoint(x: center.x - maxRadius * 0.28, y: center.y - maxRadius * 0.22),
                    CGPoint(x: center.x - maxRadius * 0.72, y: center.y - maxRadius * 0.18),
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
                elements.append(.init(stroke: bp, width: idx == 0 ? 5.2 : 3.2))
            }

            let blossoms: [(CGPoint, CGFloat, Double)] = [
                (CGPoint(x: center.x - maxRadius * 0.52, y: center.y - maxRadius * 0.54), maxRadius * 0.18, 0.22),
                (CGPoint(x: center.x - maxRadius * 0.76, y: center.y - maxRadius * 0.26), maxRadius * 0.14, 0.85),
                (CGPoint(x: center.x - maxRadius * 0.28, y: center.y - maxRadius * 0.78), maxRadius * 0.125, -0.3)
            ]
            for (bCenter, bRadius, bPhase) in blossoms {
                for p in 0..<5 {
                    let a = Double(p) * (2.0 * .pi / 5.0) + bPhase + rotRad * 0.5
                    let petal = notchedPlumPetal(
                        center: bCenter,
                        angleRad: a,
                        innerR: bRadius * 0.22,
                        length: bRadius * 0.88,
                        halfWidth: bRadius * 0.42
                    )
                    elements.append(.init(fill: petal))
                }
                elements.append(.init(fill: diamondPath(in: CGRect(x: bCenter.x - 5, y: bCenter.y - 5, width: 10, height: 10))))
            }

        case .camellia:
            // 重瓣山茶：三阶黄金错位建筑多边形层叠莲座镂空
            let tiers: [(count: Int, rIn: CGFloat, len: CGFloat, hw: CGFloat, shift: Double)] = [
                (8, maxRadius * 0.46, maxRadius * 0.36, maxRadius * 0.16, 0.0),
                (10, maxRadius * 0.26, maxRadius * 0.32, maxRadius * 0.12, 0.31),
                (12, maxRadius * 0.11, maxRadius * 0.22, maxRadius * 0.075, 0.17)
            ]
            for tier in tiers {
                for i in 0..<tier.count {
                    let theta = Double(i) * (2.0 * .pi / Double(tier.count)) + tier.shift + rotRad * 0.65
                    guard cos(theta) < 0.28 && sin(theta) < 0.28 else { continue }
                    let p = chamferedCamelliaPetal(
                        center: center,
                        angleRad: theta,
                        innerR: tier.rIn,
                        length: tier.len,
                        halfWidth: tier.hw
                    )
                    elements.append(.init(fill: p))
                }
            }
            elements.append(.init(fill: Path(ellipseIn: CGRect(x: center.x - maxRadius * 0.08, y: center.y - maxRadius * 0.08, width: maxRadius * 0.16, height: maxRadius * 0.16))))

        case .pineNeedles:
            // 岁寒松针簇：三组扇形激光般细锐松针射线 + 角落斐波那契松果棱格
            let tufts: [(CGPoint, Double, CGFloat, Int)] = [
                (CGPoint(x: center.x - maxRadius * 0.18, y: center.y - maxRadius * 0.18), 3.75, maxRadius * 0.72, 13),
                (CGPoint(x: center.x - maxRadius * 0.30, y: center.y - maxRadius * 0.48), 4.08, maxRadius * 0.56, 11),
                (CGPoint(x: center.x - maxRadius * 0.54, y: center.y - maxRadius * 0.22), 3.38, maxRadius * 0.54, 11)
            ]
            for (origin, midAngle, len, count) in tufts {
                var stem = Path()
                stem.move(to: center)
                stem.addLine(to: origin)
                elements.append(.init(stroke: stem, width: 3.0))

                for i in 0..<count {
                    let frac = Double(i) / Double(max(1, count - 1)) - 0.5
                    let ang = midAngle + frac * 0.92 + rotRad * 0.3
                    var needle = Path()
                    let p0 = origin
                    let p1 = CGPoint(
                        x: origin.x + CGFloat(cos(ang)) * len,
                        y: origin.y + CGFloat(sin(ang)) * len
                    )
                    needle.move(to: p0)
                    needle.addLine(to: p1)
                    elements.append(.init(stroke: needle, width: 2.2))
                }
            }

            // 角落松鳞几何阵列
            for idx in 1...28 {
                let norm = sqrt(Double(idx) / 28.0)
                let r = norm * Double(maxRadius * 0.22)
                let a = Double(idx) * YuewenMath.goldenAngleRad + rotRad * 0.35
                guard cos(a) < 0.30 && sin(a) < 0.30 else { continue }
                let pt = CGPoint(x: center.x + CGFloat(cos(a) * r), y: center.y + CGFloat(sin(a) * r))
                let s: CGFloat = 6.5
                elements.append(.init(fill: diamondPath(in: CGRect(x: pt.x - s * 0.5, y: pt.y - s * 0.5, width: s, height: s))))
            }

        case .astrolabe:
            // 黄道浑仪（天文星盘阴刻）：黄金比同心刻环 + 分度镂空长槽 + 倾斜黄道轨道环 + 星针指针
            let ringFracs: [(CGFloat, CGFloat)] = [
                (0.24, 5.0),
                (YuewenMath.invPhi2, 4.0),
                (YuewenMath.invPhi, 6.5),
                (0.84, 3.8)
            ]
            for (frac, w) in ringFracs {
                var ring = Path()
                ring.addArc(center: center, radius: maxRadius * frac, startAngle: .degrees(176), endAngle: .degrees(274), clockwise: false)
                elements.append(.init(stroke: ring, width: w))
            }

            // 径向分度刻度槽
            for tickIdx in 0..<24 {
                let theta = Double(tickIdx) * (.pi * 0.5 / 24.0) + .pi + rotRad * 0.45
                let isMajor = (tickIdx % 3 == 0)
                let r0 = maxRadius * (isMajor ? 0.52 : 0.72)
                let r1 = maxRadius * 0.90
                var ray = Path()
                ray.move(to: CGPoint(x: center.x + CGFloat(cos(theta)) * r0, y: center.y + CGFloat(sin(theta)) * r0))
                ray.addLine(to: CGPoint(x: center.x + CGFloat(cos(theta)) * r1, y: center.y + CGFloat(sin(theta)) * r1))
                elements.append(.init(stroke: ray, width: isMajor ? 2.8 : 1.4))
            }

            // 星针指针（沿 137.5° 黄金角）
            let needleAngle = .pi + YuewenMath.goldenAngleRad * 0.52 + rotRad
            elements.append(.init(fill: angularDiamondPetal(
                center: center,
                angleRad: needleAngle,
                innerR: maxRadius * 0.14,
                length: maxRadius * 0.76,
                halfWidth: maxRadius * 0.036
            )))
            elements.append(.init(fill: diamondPath(in: CGRect(x: center.x - 16, y: center.y - 16, width: 32, height: 32))))
        }

        return MotifCarveSet(cutouts: elements)
    }

    private func angularDiamondPetal(
        center: CGPoint,
        angleRad: Double,
        innerR: CGFloat,
        length: CGFloat,
        halfWidth: CGFloat
    ) -> Path {
        let cosT = CGFloat(cos(angleRad))
        let sinT = CGFloat(sin(angleRad))
        let perpX = -sinT
        let perpY = cosT

        let base = CGPoint(x: center.x + cosT * innerR, y: center.y + sinT * innerR)
        let shoulderDist = innerR + length * 0.36
        let shoulderL = CGPoint(x: center.x + cosT * shoulderDist + perpX * halfWidth, y: center.y + sinT * shoulderDist + perpY * halfWidth)
        let shoulderR = CGPoint(x: center.x + cosT * shoulderDist - perpX * halfWidth, y: center.y + sinT * shoulderDist - perpY * halfWidth)
        let tip = CGPoint(x: center.x + cosT * (innerR + length), y: center.y + sinT * (innerR + length))

        var p = Path()
        p.move(to: base)
        p.addLine(to: shoulderL)
        p.addLine(to: tip)
        p.addLine(to: shoulderR)
        p.closeSubpath()
        return p
    }

    private func notchedPlumPetal(
        center: CGPoint,
        angleRad: Double,
        innerR: CGFloat,
        length: CGFloat,
        halfWidth: CGFloat
    ) -> Path {
        let cosT = CGFloat(cos(angleRad))
        let sinT = CGFloat(sin(angleRad))
        let perpX = -sinT
        let perpY = cosT

        let base = CGPoint(x: center.x + cosT * innerR, y: center.y + sinT * innerR)
        let left = CGPoint(x: center.x + cosT * (innerR + length * 0.62) + perpX * halfWidth, y: center.y + sinT * (innerR + length * 0.62) + perpY * halfWidth)
        let topLeft = CGPoint(x: center.x + cosT * (innerR + length) + perpX * halfWidth * 0.45, y: center.y + sinT * (innerR + length) + perpY * halfWidth * 0.45)
        let notch = CGPoint(x: center.x + cosT * (innerR + length * 0.84), y: center.y + sinT * (innerR + length * 0.84))
        let topRight = CGPoint(x: center.x + cosT * (innerR + length) - perpX * halfWidth * 0.45, y: center.y + sinT * (innerR + length) - perpY * halfWidth * 0.45)
        let right = CGPoint(x: center.x + cosT * (innerR + length * 0.62) - perpX * halfWidth, y: center.y + sinT * (innerR + length * 0.62) - perpY * halfWidth)

        var p = Path()
        p.move(to: base)
        p.addLine(to: left)
        p.addLine(to: topLeft)
        p.addLine(to: notch)
        p.addLine(to: topRight)
        p.addLine(to: right)
        p.closeSubpath()
        return p
    }

    private func chamferedCamelliaPetal(
        center: CGPoint,
        angleRad: Double,
        innerR: CGFloat,
        length: CGFloat,
        halfWidth: CGFloat
    ) -> Path {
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

        var p = Path()
        p.move(to: base)
        p.addLine(to: pL1)
        p.addLine(to: pL2)
        p.addLine(to: tip)
        p.addLine(to: pR2)
        p.addLine(to: pR1)
        p.closeSubpath()
        return p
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
        onTapOpen: (() -> Void)? = nil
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
                .onTapGesture {
                    onTapOpen?()
                }
                .gesture(
                    DragGesture(minimumDistance: 6)
                        .onChanged { val in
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
                            let feedback = UISelectionFeedbackGenerator()
                            feedback.prepare()

                            if kind == .sheafOfPages {
                                if abs(dx) > 16 {
                                    let delta = dx < 0 ? 1 : -1
                                    let nextIdx = max(0, activePreviewPageIndex + delta)
                                    feedback.selectionChanged()
                                    withAnimation(YuewenMotion.fluidMorph) {
                                        activePreviewPageIndex = nextIdx
                                    }
                                    loadPreviewPage(index: nextIdx)
                                }
                                withAnimation(YuewenMotion.fluidMorph) {
                                    dragTiltDeg = 0
                                    dragTranslation = 0
                                    leafFlipPhase = 0
                                }
                            } else {
                                if abs(dx) > 18 {
                                    feedback.selectionChanged()
                                    if dx < -18 {
                                        if isHingedOpen {
                                            let nextCh = max(1, activePreviewPageIndex + 1)
                                            activePreviewPageIndex = nextCh
                                            loadPreviewPage(index: nextCh)
                                        } else {
                                            isHingedOpen = true
                                            activePreviewPageIndex = max(1, activePreviewPageIndex)
                                            loadPreviewPage(index: activePreviewPageIndex)
                                        }
                                    } else {
                                        isHingedOpen = false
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
                    if kind == .boundVolume, let req = request {
                        let firstLeaf = await BookCoverService.shared.loadInteractivePage(for: req, pageIndex: 1)
                        totalPages = firstLeaf.totalCount
                        pagedImages[1] = firstLeaf.image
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
            totalPages = res.totalCount
            let bounded = index % max(1, res.totalCount)
            pagedImages[bounded] = res.image
            if bounded != index {
                activePreviewPageIndex = bounded
            }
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
