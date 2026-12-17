import SwiftUI
import UIKit

// MARK: - 极简平面 1/4 金葵花（移动触发实时光变色效）

/// 首页右下角 1/4 极简平面金葵花：
/// - 采用边界分明的平面植物几何线描与叠色花瓣，彻底摒弃厚重糊边；
/// - 轻扫、拖移或页面交互/开书退场移动时，沿花盘扫掠实时「光变色」色带（深林翠 → 清润青瓷 → 晨曦琥珀金），灵动生辉；
/// - 纯原生矢量 `Canvas` 绘制，零后台空转与着色器编译停顿。
public struct GoldenSunflower3DView: View {
    public let isDarkTheme: Bool
    public let interactionPulse: Int
    public let isGlidingAway: Bool
    public var onTapFlower: (() -> Void)? = nil

    @State private var lightPhase: Double = 0.18
    @State private var tiltOffset: CGSize = .zero
    @State private var extraRotationDeg: Double = 0.0

    public init(
        isDarkTheme: Bool,
        interactionPulse: Int,
        isGlidingAway: Bool,
        onTapFlower: (() -> Void)? = nil
    ) {
        self.isDarkTheme = isDarkTheme
        self.interactionPulse = interactionPulse
        self.isGlidingAway = isGlidingAway
        self.onTapFlower = onTapFlower
    }

    public var body: some View {
        let shiftPhase = isGlidingAway ? lightPhase + 0.65 : lightPhase
        let tiltAngle = Double(tiltOffset.width - tiltOffset.height) * 0.055 + extraRotationDeg

        MinimalistSunflowerVectorCanvas(
            isDarkTheme: isDarkTheme,
            lightPhase: shiftPhase,
            petalRotationDegrees: tiltAngle + (isGlidingAway ? 18.0 : 0.0)
        )
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { val in
                    // 手指或 Pencil 滑移时触发实时位置与色彩光线流转偏移
                    let dx = max(-70, min(70, val.translation.width))
                    let dy = max(-70, min(70, val.translation.height))
                    tiltOffset = CGSize(width: dx, height: dy)
                    let normShift = Double(val.location.x + val.location.y) * 0.0022
                    lightPhase = normShift
                }
                .onEnded { val in
                    let isTap = hypot(val.translation.width, val.translation.height) < 8
                    withAnimation(YuewenMotion.sunflowerGlide) {
                        tiltOffset = .zero
                        if isTap {
                            extraRotationDeg += 14.0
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
                extraRotationDeg += (newVal % 2 == 0) ? 10.0 : -7.0
                lightPhase += 0.32
            }
        }
        .offset(
            x: isGlidingAway ? 220 : tiltOffset.width * 0.14,
            y: isGlidingAway ? 160 : tiltOffset.height * 0.14
        )
        .rotationEffect(.degrees(isGlidingAway ? 16 : 0), anchor: .bottomTrailing)
        .scaleEffect(isGlidingAway ? 0.88 : 1.0, anchor: .bottomTrailing)
        .opacity(isGlidingAway ? 0.0 : 1.0)
        .animation(YuewenMotion.sunflowerGlide, value: isGlidingAway)
        .accessibilityLabel("金葵花极简植物插画")
        .accessibilityIdentifier("home.sunflower3D")
    }
}

private struct MinimalistSunflowerVectorCanvas: View, @MainActor Animatable {
    let isDarkTheme: Bool
    var lightPhase: Double
    var petalRotationDegrees: Double

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(lightPhase, petalRotationDegrees) }
        set {
            lightPhase = newValue.first
            petalRotationDegrees = newValue.second
        }
    }

    var body: some View {
        Canvas { ctx, size in
            // 花心基准点锚定画布右下角点，向外展开标准的 1/4 象限植物图形
            let center = CGPoint(x: size.width - 10, y: size.height - 10)
            let maxRadius = min(size.width, size.height) * 0.90
            let rotRad = petalRotationDegrees * .pi / 180.0

            // 1. 极简建筑感同心标尺弧线（境界分明，配合植物比例美学）
            let ringRadii: [CGFloat] = [maxRadius * 0.42, maxRadius * 0.62, maxRadius * 0.82, maxRadius * 0.98]
            for (idx, r) in ringRadii.enumerated() {
                var arc = Path()
                arc.addArc(center: center, radius: r, startAngle: .degrees(178), endAngle: .degrees(272), clockwise: false)
                let color = iridescentColor(at: Double(idx) * 0.25 + lightPhase, isDark: isDarkTheme)
                    .opacity(idx == 2 ? 0.34 : 0.18)
                let style = (idx == 1)
                    ? StrokeStyle(lineWidth: 1.0, dash: [5, 7])
                    : StrokeStyle(lineWidth: 0.9)
                ctx.stroke(arc, with: .color(color), style: style)
            }

            // 2. 外层护瓣（边界清晰、淡青瓷纯色填涂 + 随光线变色轮廓线）
            let outerCount = 20
            for i in 0..<outerCount {
                let theta = Double(i) * (2.0 * .pi / Double(outerCount)) + rotRad * 0.65
                let cosT = cos(theta)
                let sinT = sin(theta)
                // 仅绘制落入左上 1/4 象限及其边缘的花瓣，节省计算且干净
                guard cosT < 0.28 && sinT < 0.28 else { continue }

                let pPath = minimalistPetalPath(
                    center: center,
                    angleRad: theta,
                    innerR: maxRadius * 0.25,
                    length: maxRadius * 0.72,
                    halfWidth: maxRadius * 0.088
                )

                let bandT = lightResponse(angleRad: theta, phase: lightPhase)
                let strokeTone = iridescentColor(at: bandT, isDark: isDarkTheme)
                let outerFill = isDarkTheme
                    ? interpolateColor(
                        from: (0.098, 0.200, 0.145),
                        to: (0.145, 0.295, 0.205),
                        t: bandT
                    )
                    : interpolateColor(
                        from: (0.910, 0.945, 0.918),
                        to: (0.968, 0.948, 0.875),
                        t: bandT * 0.65
                    )

                ctx.fill(pPath, with: .color(outerFill))
                ctx.stroke(pPath, with: .color(strokeTone.opacity(0.82)), lineWidth: 1.35)
            }

            // 3. 内层主葵瓣（纯白/夜青叠色块 + 清晰轮廓描边 + 居中单细脉）
            let innerCount = 26
            for i in 0..<innerCount {
                let theta = Double(i) * (2.0 * .pi / Double(innerCount)) + 0.12 + rotRad
                let cosT = cos(theta)
                let sinT = sin(theta)
                guard cosT < 0.28 && sinT < 0.28 else { continue }

                let lenScale = 1.0 + sin(Double(i) * 1.618) * 0.05
                let petalLen = maxRadius * 0.56 * lenScale
                let innerR = maxRadius * 0.24
                let pPath = minimalistPetalPath(
                    center: center,
                    angleRad: theta,
                    innerR: innerR,
                    length: petalLen,
                    halfWidth: maxRadius * 0.072
                )

                let bandT = lightResponse(angleRad: theta, phase: lightPhase)
                let strokeColor = iridescentColor(at: bandT, isDark: isDarkTheme)
                let petalFill = isDarkTheme
                    ? interpolateColor(
                        from: (0.122, 0.255, 0.188),
                        to: (0.195, 0.340, 0.240),
                        t: bandT * 0.8
                    )
                    : interpolateColor(
                        from: (1.000, 1.000, 0.996),
                        to: (0.995, 0.976, 0.915),
                        t: bandT * 0.72
                    )

                ctx.fill(pPath, with: .color(petalFill))
                ctx.stroke(pPath, with: .color(strokeColor), lineWidth: 1.5)

                // 极简中肋线（单笔收锋）
                var midrib = Path()
                let mStart = CGPoint(x: center.x + cosT * (innerR + 6), y: center.y + sinT * (innerR + 6))
                let mEnd = CGPoint(x: center.x + cosT * (innerR + petalLen * 0.68), y: center.y + sinT * (innerR + petalLen * 0.68))
                midrib.move(to: mStart)
                midrib.addLine(to: mEnd)
                ctx.stroke(midrib, with: .color(strokeColor.opacity(0.42)), lineWidth: 0.9)
            }

            // 4. 花心盘面：扁平清晰圆盘 + 双层几何边圈 + 斐波那契点阵
            let coreRadius = maxRadius * 0.25
            let coreRect = CGRect(
                x: center.x - coreRadius,
                y: center.y - coreRadius,
                width: coreRadius * 2,
                height: coreRadius * 2
            )
            let coreFill = isDarkTheme
                ? Color(red: 0.090, green: 0.190, blue: 0.140)
                : Color(red: 0.898, green: 0.937, blue: 0.906)
            let coreRimColor = iridescentColor(at: lightPhase, isDark: isDarkTheme)

            let coreCircle = Path(ellipseIn: coreRect)
            ctx.fill(coreCircle, with: .color(coreFill))
            ctx.stroke(coreCircle, with: .color(coreRimColor), lineWidth: 1.8)

            let innerRingRect = coreRect.insetBy(dx: 10, dy: 10)
            ctx.stroke(
                Path(ellipseIn: innerRingRect),
                with: .color(YuewenTheme.Colors.sunflowerGold.opacity(0.75)),
                lineWidth: 1.1
            )

            // 黄金角排布点阵籽粒
            let goldenAngle = 2.39996323
            for idx in 1...68 {
                let normR = sqrt(Double(idx) / 68.0)
                let r = normR * Double(coreRadius - 16)
                let a = Double(idx) * goldenAngle + rotRad * 0.4
                let x = center.x + CGFloat(cos(a) * r)
                let y = center.y + CGFloat(sin(a) * r)
                guard x <= size.width + 6 && y <= size.height + 6 else { continue }

                let dotSize: CGFloat = 2.4 + CGFloat(normR) * 1.8
                let dotRect = CGRect(x: x - dotSize * 0.5, y: y - dotSize * 0.5, width: dotSize, height: dotSize)
                let seedT = lightResponse(angleRad: a, phase: lightPhase + normR * 0.4)
                let seedColor = iridescentColor(at: seedT, isDark: isDarkTheme)
                ctx.fill(Path(roundedRect: dotRect, cornerRadius: dotSize * 0.32), with: .color(seedColor.opacity(0.88)))
            }
        }
    }

    private func minimalistPetalPath(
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
        let tip = CGPoint(x: center.x + cosT * (innerR + length), y: center.y + sinT * (innerR + length))

        let midDist = innerR + length * 0.46
        let ctrlMidLeft = CGPoint(x: center.x + cosT * midDist + perpX * halfWidth * 1.35, y: center.y + sinT * midDist + perpY * halfWidth * 1.35)
        let ctrlMidRight = CGPoint(x: center.x + cosT * midDist - perpX * halfWidth * 1.35, y: center.y + sinT * midDist - perpY * halfWidth * 1.35)

        var path = Path()
        path.move(to: base)
        path.addQuadCurve(to: tip, control: ctrlMidLeft)
        path.addQuadCurve(to: base, control: ctrlMidRight)
        path.closeSubpath()
        return path
    }

    /// 计算每片花瓣随光线移动方向产生的平滑周期光波响应（0...1）
    private func lightResponse(angleRad: Double, phase: Double) -> Double {
        let beamAngle = phase * 2.0 * .pi
        let wave = 0.5 + 0.5 * sin(angleRad - beamAngle)
        return wave
    }

    /// 植物光变色谱：深林翠 ↔ 鲜明苔翠 ↔ 阳光青金 ↔ 温润琥珀金
    private func iridescentColor(at t: Double, isDark: Bool) -> Color {
        let norm = max(0.0, min(1.0, 0.5 + 0.5 * sin(t * .pi)))
        if isDark {
            if norm < 0.5 {
                let k = norm * 2.0
                return interpolateColor(from: (0.28, 0.68, 0.49), to: (0.48, 0.85, 0.60), t: k)
            } else {
                let k = (norm - 0.5) * 2.0
                return interpolateColor(from: (0.48, 0.85, 0.60), to: (0.91, 0.72, 0.34), t: k)
            }
        } else {
            if norm < 0.5 {
                let k = norm * 2.0
                return interpolateColor(from: (0.098, 0.329, 0.231), to: (0.196, 0.545, 0.388), t: k)
            } else {
                let k = (norm - 0.5) * 2.0
                return interpolateColor(from: (0.196, 0.545, 0.388), to: (0.784, 0.494, 0.165), t: k)
            }
        }
    }

    private func interpolateColor(
        from a: (Double, Double, Double),
        to b: (Double, Double, Double),
        t: Double
    ) -> Color {
        let c = max(0.0, min(1.0, t))
        return Color(
            red: a.0 + (b.0 - a.0) * c,
            green: a.1 + (b.1 - a.1) * c,
            blue: a.2 + (b.2 - a.2) * c
        )
    }
}

// MARK: - 图形化书籍形态区分（一沓册子 = PDF / 精装书卷 = EPUB）

public enum BookVisualKind: Equatable, Sendable {
    /// 一沓册子（散页手稿、打印文献 PDF 的图形化表达）
    case sheafOfPages
    /// 一本书（精装装帧、有书脊厚度的图书 EPUB 图形化表达）
    case boundVolume
}

/// 用于左侧书籍列表与右侧精选预览区的 3D 实体立体书籍预览组件：
/// - 自动展示 `BookCoverService` 读取到的真实封面图片（PDF 首页 / EPUB 封面）；
/// - 彻底去掉枯燥格式标签文字，直接用「一沓微错叠的册子」与「带书脊厚度的装帧书」进行图形化区分，无多余模糊光边。
public struct BookCover3DPreview: View {
    public let title: String
    public let kind: BookVisualKind
    public let accent: Color
    public let coverImage: UIImage?
    public let width: CGFloat
    public let height: CGFloat
    public var interactiveTilt: Bool = false

    @State private var dragTiltDeg: Double = 0

    public init(
        title: String,
        kind: BookVisualKind,
        accent: Color = YuewenTheme.Colors.botanicalEmerald,
        coverImage: UIImage?,
        width: CGFloat = 110,
        height: CGFloat = 152,
        interactiveTilt: Bool = false
    ) {
        self.title = title
        self.kind = kind
        self.accent = accent
        self.coverImage = coverImage
        self.width = width
        self.height = height
        self.interactiveTilt = interactiveTilt
    }

    public var body: some View {
        let isMini = width < 64
        let pageThickness: CGFloat = isMini ? 5 : 10
        let cornerR: CGFloat = isMini ? 4 : 8
        let baseAngle = isMini ? -8.0 : (-15.0 + dragTiltDeg)

        let objectBody: AnyView = switch kind {
        case .sheafOfPages:
            // PDF 图形化表达：一沓微错叠散页册子 + 顶部深翠装订角夹
            AnyView(
                ZStack(alignment: .topLeading) {
                    // 底层偏转散页 2
                    RoundedRectangle(cornerRadius: cornerR, style: .continuous)
                        .fill(YuewenTheme.Colors.botanicalVeil)
                        .overlay(
                            RoundedRectangle(cornerRadius: cornerR, style: .continuous)
                                .strokeBorder(YuewenTheme.Colors.strongBorder, lineWidth: 0.9)
                        )
                        .frame(width: width, height: height)
                        .rotationEffect(.degrees(isMini ? 4.5 : 3.8), anchor: .bottomLeading)
                        .offset(x: isMini ? 3.5 : 6.5, y: isMini ? 2.5 : 4.5)

                    // 中层偏转散页 1
                    RoundedRectangle(cornerRadius: cornerR, style: .continuous)
                        .fill(Color(red: 0.976, green: 0.988, blue: 0.976))
                        .overlay(
                            RoundedRectangle(cornerRadius: cornerR, style: .continuous)
                                .strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.9)
                        )
                        .frame(width: width, height: height)
                        .rotationEffect(.degrees(isMini ? -3.0 : -2.4), anchor: .bottomTrailing)
                        .offset(x: isMini ? 1.5 : 3.0, y: isMini ? 1.2 : 2.2)

                    // 顶层真实首页 + 左上角植物翠绿角扣书签
                    ZStack(alignment: .topLeading) {
                        coverPageContent(width: width, height: height, cornerR: cornerR, isMini: isMini)

                        // 左上金属翠绿装订夹（一眼识出这是一沓订在一起的资料册子）
                        RoundedRectangle(cornerRadius: isMini ? 2 : 3.5, style: .continuous)
                            .fill(accent)
                            .frame(width: isMini ? 10 : 18, height: isMini ? 4 : 7)
                            .overlay(
                                RoundedRectangle(cornerRadius: isMini ? 2 : 3.5, style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.65), lineWidth: 0.7)
                            )
                            .offset(x: isMini ? 5 : 10, y: isMini ? -1.5 : -2.5)
                    }
                    .rotation3DEffect(
                        .degrees(baseAngle * 0.65),
                        axis: (x: 0.05, y: 1, z: 0),
                        anchor: .center,
                        perspective: 0.55
                    )
                }
                .frame(width: width + pageThickness + 4, height: height + (isMini ? 4 : 7), alignment: .topLeading)
            )

        case .boundVolume:
            // EPUB 图形化表达：立体精装图书（圆角硬壳书脊 + 清晰堆叠书口白纸厚度 + 真实封面）
            let spineW: CGFloat = isMini ? 6.5 : 13
            AnyView(
                ZStack(alignment: .leading) {
                    // 1. 封底厚硬板
                    RoundedRectangle(cornerRadius: cornerR, style: .continuous)
                        .fill(accent.opacity(0.32))
                        .overlay(
                            RoundedRectangle(cornerRadius: cornerR, style: .continuous)
                                .strokeBorder(YuewenTheme.Colors.strongBorder, lineWidth: 0.95)
                        )
                        .frame(width: width, height: height)
                        .offset(x: pageThickness, y: isMini ? 2.5 : 5.0)

                    // 2. 书口千页厚白纸块
                    RoundedRectangle(cornerRadius: cornerR, style: .continuous)
                        .fill(Color(red: 0.960, green: 0.972, blue: 0.962))
                        .overlay(
                            RoundedRectangle(cornerRadius: cornerR, style: .continuous)
                                .strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.95)
                        )
                        .frame(width: width, height: height - 2)
                        .offset(x: pageThickness * 0.55, y: isMini ? 1.2 : 2.5)

                    // 3. 前封面 + 左侧精装布面书脊 + 金色腰线
                    HStack(spacing: 0) {
                        ZStack {
                            accent
                            VStack {
                                Rectangle().fill(YuewenTheme.Colors.sunflowerGold.opacity(0.75)).frame(height: 1.5)
                                Spacer()
                                Rectangle().fill(YuewenTheme.Colors.sunflowerGold.opacity(0.75)).frame(height: 1.5)
                            }
                            .padding(.vertical, isMini ? 6 : 14)
                        }
                        .frame(width: spineW)
                        .overlay(
                            Rectangle().fill(Color.white.opacity(0.28)).frame(width: 1),
                            alignment: .trailing
                        )

                        coverPageContent(width: max(12, width - spineW), height: height, cornerR: 0, isMini: isMini)
                    }
                    .frame(width: width, height: height)
                    .clipShape(RoundedRectangle(cornerRadius: cornerR, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: cornerR, style: .continuous)
                            .strokeBorder(YuewenTheme.Colors.strongBorder, lineWidth: isMini ? 0.9 : 1.15)
                    )
                    .rotation3DEffect(
                        .degrees(baseAngle),
                        axis: (x: 0.04, y: 1, z: 0),
                        anchor: .leading,
                        perspective: 0.50
                    )
                }
                .frame(width: width + pageThickness + 4, height: height + (isMini ? 4 : 7), alignment: .topLeading)
            )
        }

        if interactiveTilt {
            objectBody
                .gesture(
                    DragGesture(minimumDistance: 2)
                        .onChanged { val in
                            dragTiltDeg = max(-22, min(18, Double(val.translation.width) * 0.25))
                        }
                        .onEnded { _ in
                            withAnimation(YuewenMotion.fluidMorph) {
                                dragTiltDeg = 0
                            }
                        }
                )
        } else {
            objectBody
        }
    }

    @ViewBuilder
    private func coverPageContent(width: CGFloat, height: CGFloat, cornerR: CGFloat, isMini: Bool) -> some View {
        let base = ZStack(alignment: .topLeading) {
            if let coverImage {
                Image(uiImage: coverImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: width, height: height)
                    .clipped()
            } else {
                Color(red: 0.980, green: 0.990, blue: 0.980)
                if !isMini {
                    Text(title)
                        .font(YuewenFonts.displaySerif(size: 12, bold: true))
                        .foregroundStyle(YuewenTheme.Colors.primaryText)
                        .lineLimit(3)
                        .padding(10)
                }
            }
        }
        .frame(width: width, height: height)

        if cornerR > 0 {
            base
                .clipShape(RoundedRectangle(cornerRadius: cornerR, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerR, style: .continuous)
                        .strokeBorder(YuewenTheme.Colors.strongBorder, lineWidth: isMini ? 0.85 : 1.05)
                )
        } else {
            base
        }
    }
}

// MARK: - 3D 真书展开转场动画系统（真实封面铰链掀开 + 无缝切入超净阅读）

public struct BookOpeningDescriptor: Equatable, Sendable {
    public let title: String
    public let category: String
    public let formatLabel: String
    public let coverImage: UIImage?

    public init(
        title: String,
        category: String,
        formatLabel: String,
        coverImage: UIImage? = nil
    ) {
        self.title = title
        self.category = category
        self.formatLabel = formatLabel
        self.coverImage = coverImage
    }
}

/// 精装真书 3D 开启转场覆盖层：
/// - 自动展示选定书籍的真实读取封面；
/// - 封面绕左侧书脊铰链平滑掀开 172°（过 90° 自动切换至素雅内封里页），配合两张扇形翻飞内页，无缝融入纯净白纸阅读舞台；
/// - 零软件金属着色器卡顿、无过度模糊光边，每一帧均保持清晰干练。
public struct BookOpeningTransitionOverlay: View {
    public let descriptor: BookOpeningDescriptor
    public let isDarkTheme: Bool
    public let phase: CGFloat

    public init(descriptor: BookOpeningDescriptor, isDarkTheme: Bool, phase: CGFloat) {
        self.descriptor = descriptor
        self.isDarkTheme = isDarkTheme
        self.phase = phase
    }

    public var body: some View {
        GeometryReader { geo in
            let p = max(0, min(1, phase))
            let bookW = min(460, geo.size.width * 0.50)
            let bookH = min(640, bookW * 1.36)
            let coverAngle = Double(p) * 170.0
            let leaf1Phase = max(0.0, min(1.0, (Double(p) - 0.12) / 0.82))
            let leaf2Phase = max(0.0, min(1.0, (Double(p) - 0.24) / 0.74))
            let bgColor = isDarkTheme
                ? Color(red: 0.043, green: 0.090, blue: 0.067)
                : Color(red: 0.965, green: 0.969, blue: 0.949)

            ZStack {
                bgColor
                    .opacity(Double(min(0.97, p * 1.25)))
                    .ignoresSafeArea()

                ZStack(alignment: .leading) {
                    // 1. 右侧展开底页（纯净阅读白纸雏形）
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(isDarkTheme ? Color(red: 0.098, green: 0.184, blue: 0.137) : Color.white)
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(YuewenTheme.Colors.strongBorder, lineWidth: 1.2)
                        )
                        .frame(width: bookW, height: bookH)
                        .overlay(alignment: .topLeading) {
                            VStack(alignment: .leading, spacing: 10) {
                                Text(descriptor.formatLabel)
                                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                                    .foregroundStyle(YuewenTheme.Colors.botanicalEmerald)
                                Text(descriptor.title)
                                    .font(.system(size: 20, weight: .bold, design: .serif))
                                    .foregroundStyle(YuewenTheme.Colors.primaryText)
                                    .lineLimit(2)
                                Rectangle()
                                    .fill(YuewenTheme.Colors.hairlineBorder)
                                    .frame(height: 1)
                            }
                            .padding(28)
                            .opacity(Double(min(1, p * 1.8)))
                        }

                    // 2. 第一层跟随翻动的宣纸内页
                    if p > 0.06 && p < 0.94 {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color(red: 0.985, green: 0.992, blue: 0.984))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.9)
                            )
                            .frame(width: bookW - 4, height: bookH - 8)
                            .rotation3DEffect(
                                .degrees(-leaf2Phase * 150.0),
                                axis: (x: 0, y: 1, z: 0),
                                anchor: .leading,
                                perspective: 0.44
                            )
                            .opacity(leaf2Phase > 0.68 ? 0.0 : 0.92)

                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color(red: 0.992, green: 0.996, blue: 0.990))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.9)
                            )
                            .frame(width: bookW - 2, height: bookH - 4)
                            .rotation3DEffect(
                                .degrees(-leaf1Phase * 160.0),
                                axis: (x: 0, y: 1, z: 0),
                                anchor: .leading,
                                perspective: 0.44
                            )
                            .opacity(leaf1Phase > 0.72 ? 0.0 : 0.95)
                    }

                    // 3. 绕左侧书脊铰链掀开的真实书籍封面（过 90 度后切换显示内衬白纸面）
                    ZStack {
                        if coverAngle < 90.0 {
                            frontCoverArtwork(width: bookW, height: bookH)
                        } else {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Color(red: 0.955, green: 0.972, blue: 0.958))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .strokeBorder(YuewenTheme.Colors.strongBorder, lineWidth: 1.0)
                                )
                        }
                    }
                    .frame(width: bookW, height: bookH)
                    .rotation3DEffect(
                        .degrees(-coverAngle),
                        axis: (x: 0, y: 1, z: 0),
                        anchor: .leading,
                        perspective: 0.40
                    )
                }
                .scaleEffect(0.76 + 0.34 * p)
                .offset(x: p * (bookW * 0.14))
                .opacity(p > 0.84 ? Double(max(0, (1.0 - p) / 0.16)) : 1.0)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func frontCoverArtwork(width: CGFloat, height: CGFloat) -> some View {
        HStack(spacing: 0) {
            Rectangle()
                .fill(YuewenTheme.Colors.botanicalEmerald)
                .frame(width: 14)

            if let img = descriptor.coverImage {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFill()
                    .frame(width: width - 14, height: height)
                    .clipped()
            } else {
                ZStack(alignment: .topLeading) {
                    Color(red: 0.97, green: 0.985, blue: 0.97)
                    VStack(alignment: .leading, spacing: 14) {
                        YuewenBadge(descriptor.formatLabel, tint: YuewenTheme.Colors.botanicalEmerald, filled: true)
                        Text(descriptor.title)
                            .font(.system(size: 26, weight: .bold, design: .serif))
                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                        Spacer()
                        Text(descriptor.category)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                    }
                    .padding(28)
                }
                .frame(width: width - 14, height: height)
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(YuewenTheme.Colors.botanicalEmerald.opacity(0.65), lineWidth: 1.4)
        )
    }
}
