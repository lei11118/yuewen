import SwiftUI
import UIKit

@MainActor
@Observable
public final class ArcPaletteController {
    public var machine = ArcPaletteStateMachine()
    public var selectedSlot: ArcPaletteSlotKind = .neutralPen
    public var currentInkHex: String = "#1B232E"
    public var canUndo: Bool = false
    public var canRedo: Bool = false
    public var geometryAssistActive: Bool = false
    public var rulerActive: Bool = false
    public var occlusionCaptureActive: Bool = false
    public var squeezeBeganTimestamp: TimeInterval?

    @ObservationIgnored
    public var containerBounds: CGRect = CGRect(x: 0, y: 0, width: 1024, height: 768)

    @ObservationIgnored
    private var retractTask: Task<Void, Never>?

    private let selectionHaptic = UISelectionFeedbackGenerator()
    private let impactHaptic = UIImpactFeedbackGenerator(style: .light)

    public init() {}

    public func toggle(at point: CGPoint, within bounds: CGRect) {
        if machine.isPresented {
            close()
        } else {
            open(at: point, within: bounds)
        }
    }

    public func open(at point: CGPoint, within bounds: CGRect) {
        retractTask?.cancel()
        selectionHaptic.prepare()
        impactHaptic.prepare()
        machine.open(at: point, within: bounds)
        impactHaptic.impactOccurred(intensity: 0.72)
    }

    public func close() {
        retractTask?.cancel()
        machine.close()
        squeezeBeganTimestamp = nil
    }

    /// 边缘延展（向顺时针展开几何规整/精准对齐/橡皮，及向逆时针展开笔刷/墨玉钢笔；再触回缩至初始 4 槽）。
    public func toggleEdgeExpansion() {
        if machine.trailingExtensionDegrees >= ArcPaletteStateMachine.maxTrailingExtension - 4.0 {
            retractTask?.cancel()
            machine.retractTemporaryWings()
        } else {
            // 沿顺时针扫掠展开右侧 3 枚工具 [6, 7, 8]
            for step in stride(from: ArcPaletteStateMachine.initialEndDegrees, through: -14.0, by: 12.0) {
                let r = step * .pi / 180.0
                let pt = CGPoint(
                    x: machine.anchorCenter.x + cos(r) * ArcPaletteStateMachine.innerRadius,
                    y: machine.anchorCenter.y + sin(r) * ArcPaletteStateMachine.innerRadius
                )
                _ = machine.updatePencilHover(at: pt, isPencilHover: true)
            }
            impactHaptic.impactOccurred(intensity: 0.7)
        }
    }

    public func expandCounterClockwiseWing() {
        for step in stride(from: ArcPaletteStateMachine.initialStartDegrees, through: -248.0, by: -12.0) {
            let r = step * .pi / 180.0
            let pt = CGPoint(
                x: machine.anchorCenter.x + cos(r) * ArcPaletteStateMachine.innerRadius,
                y: machine.anchorCenter.y + sin(r) * ArcPaletteStateMachine.innerRadius
            )
            _ = machine.updatePencilHover(at: pt, isPencilHover: true)
        }
        impactHaptic.impactOccurred(intensity: 0.7)
    }

    public func handlePencilHover(at point: CGPoint, isPencilHover: Bool) {
        guard machine.isPresented else { return }
        let prevInner = machine.hoveredSlotIndex
        let prevOuter = machine.hoveredOuterSlotIndex
        let didRevealNewTool = machine.updatePencilHover(at: point, isPencilHover: isPencilHover)
        if didRevealNewTool {
            impactHaptic.impactOccurred(intensity: 0.85)
        } else if (machine.hoveredSlotIndex != prevInner || machine.hoveredOuterSlotIndex != prevOuter),
                  (machine.hoveredSlotIndex != nil || machine.hoveredOuterSlotIndex != nil) {
            selectionHaptic.selectionChanged()
        }

        if isPencilHover && (machine.isHoveringExtendedWing || machine.hoveredSlotIndex != nil || machine.hoveredOuterSlotIndex != nil) {
            if machine.hasExtendedWings && !machine.isHoveringExtendedWing {
                scheduleSoftRetractIfNeeded()
            } else {
                cancelRetractTask()
            }
        } else if !isPencilHover || machine.hasExtendedWings {
            scheduleSoftRetractIfNeeded()
        }
    }

    public func endPencilHover() {
        guard machine.isPresented else { return }
        scheduleSoftRetractIfNeeded(delayNanoseconds: 340_000_000)
    }

    private func cancelRetractTask() {
        retractTask?.cancel()
        retractTask = nil
    }

    private func scheduleSoftRetractIfNeeded(delayNanoseconds: UInt64 = 420_000_000) {
        cancelRetractTask()
        retractTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: delayNanoseconds)
            guard let self, !Task.isCancelled else { return }
            self.retractTask = nil
            if self.machine.isPresented && !self.machine.isHoveringExtendedWing {
                withAnimation(.spring(response: 0.30, dampingFraction: 0.80)) {
                    self.machine.retractTemporaryWings()
                }
            }
        }
    }

    public func triggerSelectionFeedback() {
        impactHaptic.impactOccurred(intensity: 0.75)
    }
}

/// 弯月弧段切分扇环图形（精确构造内径、外径之间的连续弧形切片，契合笔迹手绘弧盘轮廓）
private struct CrescentSectorShape: InsettableShape {
    var innerRadius: CGFloat
    var outerRadius: CGFloat
    var startAngleDeg: Double
    var endAngleDeg: Double
    var insetAmount: CGFloat = 0

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(startAngleDeg, endAngleDeg) }
        set {
            startAngleDeg = newValue.first
            endAngleDeg = newValue.second
        }
    }

    func inset(by amount: CGFloat) -> CrescentSectorShape {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let rIn = max(4, innerRadius + insetAmount)
        let rOut = max(rIn + 4, outerRadius - insetAmount)
        let span = max(1.0, endAngleDeg - startAngleDeg)
        let dTheta = span <= 359.0 ? Double(insetAmount / max(1, (rIn + rOut) * 0.5)) * 180.0 / .pi : 0.0
        let a0 = Angle.degrees(startAngleDeg + dTheta)
        let a1 = Angle.degrees(endAngleDeg - dTheta)

        var p = Path()
        let startOut = CGPoint(
            x: center.x + CGFloat(cos(a0.radians)) * rOut,
            y: center.y + CGFloat(sin(a0.radians)) * rOut
        )
        p.move(to: startOut)
        p.addArc(center: center, radius: rOut, startAngle: a0, endAngle: a1, clockwise: false)
        let endIn = CGPoint(
            x: center.x + CGFloat(cos(a1.radians)) * rIn,
            y: center.y + CGFloat(sin(a1.radians)) * rIn
        )
        p.addLine(to: endIn)
        p.addArc(center: center, radius: rIn, startAngle: a1, endAngle: a0, clockwise: true)
        p.closeSubpath()
        return p
    }
}

/// 弯月流弧工具盘（严格对齐 Quadrant-II 同心极坐标状态机 `ArcPaletteStateMachine`）：
/// - 内圈连续弯月环带（`R = 70...112pt`，圆心距 `90pt`，位于笔尖左上方 `[-198°...-90°]`，完全避开右手掌压区）；
/// - 随笔尖触碰右/下弧尖滑 sweep 渐进展开至 `[-252°...-9°]` 全 9 槽；
/// - 外圈 5 枚辅助圆钮（`撤销 / 重做 / 直尺 / 选词 / 调参`）以 `R = 146pt` 沿 `-178°...-110°` 顺畅环绕，留足 16pt 径向呼吸间隙。
public struct ArcToolPaletteOverlayView: View {
    @Bindable var controller: ArcPaletteController
    let onSelectSlot: @MainActor (ArcPaletteSlotKind) -> Void
    let onSelectOuterSlot: @MainActor (ArcPaletteOuterSlotKind) -> Void
    let onDismiss: @MainActor () -> Void

    @State private var unfurlProgress: CGFloat = 0.0

    private static var discFill: Color { YuewenTheme.Colors.porcelainSurface }
    private static var discStroke: Color { YuewenTheme.Colors.strongBorder }
    private static var hoverFill: Color { YuewenTheme.Colors.botanicalVeil }
    private static var activeFill: Color { YuewenAtelierTokens.deepAtelierEmerald }
    private static var patinaCopper: Color { YuewenAtelierTokens.vermilionAmber }
    private static var warmApricotInk: Color { YuewenAtelierTokens.warmApricotPaper }

    private static let overlaySide: CGFloat = 368
    private static let crescentInnerR: CGFloat = ArcPaletteStateMachine.innerRadius - 20.0 // 70pt
    private static let crescentOuterR: CGFloat = ArcPaletteStateMachine.innerRadius + 22.0 // 112pt
    private static let auxOrbitR: CGFloat = ArcPaletteStateMachine.outerRadius             // 146pt

    public init(
        controller: ArcPaletteController,
        onSelectSlot: @escaping @MainActor (ArcPaletteSlotKind) -> Void,
        onSelectOuterSlot: @escaping @MainActor (ArcPaletteOuterSlotKind) -> Void = { _ in },
        onDismiss: @escaping @MainActor () -> Void
    ) {
        self.controller = controller
        self.onSelectSlot = onSelectSlot
        self.onSelectOuterSlot = onSelectOuterSlot
        self.onDismiss = onDismiss
    }

    public var body: some View {
        if controller.machine.isPresented {
            let sideSize = Self.overlaySide
            let center = controller.machine.anchorCenter
            let revealedSlots = ArcPaletteStateMachine.allSlots.filter { controller.machine.isSlotRevealed($0.index) }
            let halfStep = Double(ArcPaletteStateMachine.slotAngularStepDegrees) * 0.5
            let crescentStart = Double(controller.machine.currentStartDegrees)
            let crescentEnd = Double(controller.machine.currentEndDegrees)
            let crescentScale = 0.84 + 0.16 * unfurlProgress
            let radialSpreadScale = 0.72 + 0.28 * unfurlProgress

            ZStack {
                Button(action: onDismiss) {
                    Color.black.opacity(0.001)
                        .ignoresSafeArea()
                }
                .buttonStyle(.plain)
                .accessibilityLabel("收起弧盘")
                .accessibilityIdentifier("arc.backdropDismiss")
                .zIndex(0)

                ZStack {
                    // 0. 中心笔尖极坐标铜绿金属锚点星标（视觉锚定无遮挡，不吞点击）
                    ZStack {
                        Circle()
                            .strokeBorder(Self.patinaCopper.opacity(0.42), style: StrokeStyle(lineWidth: 1.0, dash: [3, 3]))
                            .frame(width: 18, height: 18)
                        Circle()
                            .fill(Self.activeFill.opacity(0.85))
                            .frame(width: 5, height: 5)
                            .overlay(Circle().strokeBorder(Self.patinaCopper.opacity(0.75), lineWidth: 0.7))
                    }
                    .allowsHitTesting(false)
                    .opacity(Double(unfurlProgress))

                    // 1. 外圈左上方 5 枚辅助圆钮（R = 146pt，沿 [-178°, -161°, -144°, -127°, -110°] 精准对齐状态机）
                    ForEach(Array(ArcPaletteStateMachine.outerSlots.enumerated()), id: \.element.id) { idx, slot in
                        let isHovered = controller.machine.hoveredOuterSlotIndex == slot.index
                        let deg = Double(slot.baseAngleDegrees)
                        let rad = deg * .pi / 180.0
                        let animatedR = Self.auxOrbitR * radialSpreadScale
                        let xOffset = cos(rad) * animatedR
                        let yOffset = sin(rad) * animatedR

                        outerSlotButton(slot: slot, isHovered: isHovered)
                            .offset(x: xOffset, y: yOffset)
                            .scaleEffect(0.76 + 0.24 * unfurlProgress)
                            .opacity(Double(min(1.0, unfurlProgress * 1.15)))
                            .animation(
                                YuewenMotion.fluidMorph.delay(Double(idx) * 0.016),
                                value: unfurlProgress
                            )
                    }

                    // 2. 左上方连续弯月工具弧带底托（精装铜绿 × 暖杏金属雕刻质感，沿 currentStartDegrees ... currentEndDegrees 谐波伸展）
                    let outerCradle = CrescentSectorShape(
                        innerRadius: Self.crescentInnerR - 3,
                        outerRadius: Self.crescentOuterR + 3,
                        startAngleDeg: crescentStart - 2.2,
                        endAngleDeg: crescentEnd + 2.2
                    )
                    outerCradle
                        .fill(
                            RadialGradient(
                                colors: [
                                    Self.discFill.opacity(0.98),
                                    YuewenTheme.Colors.botanicalVeil.opacity(0.94)
                                ],
                                center: .center,
                                startRadius: Self.crescentInnerR - 4,
                                endRadius: Self.crescentOuterR + 6
                            )
                        )
                        .overlay(
                            outerCradle.strokeBorder(Self.discStroke, lineWidth: 1.2)
                        )
                        .overlay(
                            outerCradle.inset(by: 3.2).strokeBorder(Self.patinaCopper.opacity(0.38), lineWidth: 0.75)
                        )
                        .overlay(
                            engravedScaleTicks(startDeg: crescentStart, endDeg: crescentEnd)
                        )
                        .shadow(color: Color.black.opacity(0.24), radius: 4, x: 1, y: 2)
                        .scaleEffect(crescentScale)
                        .allowsHitTesting(false)

                    // 3. 弧带内逐一嵌合的弯月扇片工具槽（精确匹配 slot.baseAngleDegrees）
                    ForEach(Array(revealedSlots.enumerated()), id: \.element.id) { _, slot in
                        let midDeg = Double(slot.baseAngleDegrees)
                        let wedgeStart = midDeg - halfStep + 0.9
                        let wedgeEnd = midDeg + halfStep - 0.9
                        let midRad = midDeg * .pi / 180.0
                        let midR = (Self.crescentInnerR + Self.crescentOuterR) * 0.5

                        let isHovered = controller.machine.hoveredSlotIndex == slot.index
                        let isSelected = (controller.selectedSlot == slot.kind)
                            || (slot.kind == .geometryAssist && controller.geometryAssistActive)

                        crescentWedgeButton(
                            slot: slot,
                            startDeg: wedgeStart,
                            endDeg: wedgeEnd,
                            glyphOffset: CGSize(width: cos(midRad) * midR, height: sin(midRad) * midR),
                            isHovered: isHovered,
                            isSelected: isSelected
                        )
                        .scaleEffect(crescentScale)
                    }

                    // 4. 弯月顺/逆时针弧尖延展区（精确贴合 currentEndDegrees / currentStartDegrees 末端切向小翼标）
                    if controller.machine.currentEndDegrees < -18.0 {
                        let tipDeg = crescentEnd + 13.0
                        let tipRad = tipDeg * .pi / 180.0
                        let tipR = (Self.crescentInnerR + Self.crescentOuterR) * 0.5
                        Button {
                            controller.toggleEdgeExpansion()
                        } label: {
                            ZStack {
                                Color.black.opacity(0.001)
                                Capsule()
                                    .fill(YuewenTheme.Colors.sunflowerGold.opacity(0.65))
                                    .frame(width: 9, height: 2.4)
                                    .rotationEffect(.degrees(tipDeg + 90.0))
                            }
                            .frame(width: 36, height: 36)
                            .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("顺时针展开更多工具")
                        .accessibilityIdentifier("arc.expandEdge")
                        .offset(x: cos(tipRad) * tipR, y: sin(tipRad) * tipR)
                    }

                    if controller.machine.currentStartDegrees > -244.0 {
                        let topTipDeg = crescentStart - 13.0
                        let topTipRad = topTipDeg * .pi / 180.0
                        let topTipR = (Self.crescentInnerR + Self.crescentOuterR) * 0.5
                        Button {
                            controller.expandCounterClockwiseWing()
                        } label: {
                            ZStack {
                                Color.black.opacity(0.001)
                                Capsule()
                                    .fill(YuewenTheme.Colors.sunflowerGold.opacity(0.65))
                                    .frame(width: 9, height: 2.4)
                                    .rotationEffect(.degrees(topTipDeg + 90.0))
                            }
                            .frame(width: 36, height: 36)
                            .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("逆时针展开钢笔与画笔")
                        .accessibilityIdentifier("arc.expandEdgeCCW")
                        .offset(x: cos(topTipRad) * topTipR, y: sin(topTipRad) * topTipR)
                    }
                }
                .frame(width: sideSize, height: sideSize)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("arc.overlay")
                .position(center)
                .zIndex(1)
                .onAppear {
                    unfurlProgress = 0.0
                    withAnimation(YuewenMotion.fluidMorph) {
                        unfurlProgress = 1.0
                    }
                }
                .onDisappear {
                    unfurlProgress = 0.0
                }
                .animation(.spring(response: 0.26, dampingFraction: 0.80), value: revealedSlots.count)
                .transition(.scale(scale: 0.88).combined(with: .opacity))
            }
        }
    }

    @ViewBuilder
    private func crescentWedgeButton(
        slot: ArcPaletteSlotDescriptor,
        startDeg: Double,
        endDeg: Double,
        glyphOffset: CGSize,
        isHovered: Bool,
        isSelected: Bool
    ) -> some View {
        let wedge = CrescentSectorShape(
            innerRadius: Self.crescentInnerR,
            outerRadius: Self.crescentOuterR,
            startAngleDeg: startDeg,
            endAngleDeg: endDeg
        )

        Button {
            controller.triggerSelectionFeedback()
            onSelectSlot(slot.kind)
        } label: {
            ZStack {
                wedge
                    .fill(isSelected ? Self.activeFill : (isHovered ? Self.hoverFill : Color.clear))
                    .overlay(
                        wedge.strokeBorder(
                            isSelected || isHovered ? Self.patinaCopper : Self.discStroke.opacity(0.45),
                            lineWidth: isSelected || isHovered ? 1.5 : 0.75
                        )
                    )
                    .overlay(
                        Group {
                            if isSelected {
                                wedge.inset(by: 2.2).strokeBorder(Self.warmApricotInk.opacity(0.32), lineWidth: 0.6)
                            }
                        }
                    )

                innerGlyph(for: slot.kind, isSelected: isSelected)
                    .offset(glyphOffset)
            }
            .frame(width: Self.overlaySide, height: Self.overlaySide)
            .contentShape(wedge)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(slot.kind.title)
        .accessibilityIdentifier("arc.slot.\(slot.kind.rawValue)")
        .animation(.easeOut(duration: 0.12), value: isSelected)
    }

    @ViewBuilder
    private func outerSlotButton(
        slot: ArcPaletteOuterSlotDescriptor,
        isHovered: Bool
    ) -> some View {
        let d: CGFloat = 35
        let disabledAction = (slot.kind == .undo && !controller.canUndo) || (slot.kind == .redo && !controller.canRedo)
        let isOuterActive = (slot.kind == .rulerToggle && controller.rulerActive)
            || (slot.kind == .occlusionCapture && controller.occlusionCaptureActive)

        Button {
            guard !disabledAction else { return }
            controller.triggerSelectionFeedback()
            onSelectOuterSlot(slot.kind)
        } label: {
            ZStack {
                Circle()
                    .fill(
                        isOuterActive
                            ? Self.activeFill
                            : (isHovered && !disabledAction ? Self.hoverFill : Self.discFill)
                    )
                    .frame(width: d, height: d)
                    .overlay(
                        Circle().strokeBorder(
                            (isOuterActive || (isHovered && !disabledAction)) ? Self.patinaCopper : Self.discStroke,
                            lineWidth: (isHovered || isOuterActive) && !disabledAction ? 1.5 : 1.05
                        )
                    )
                    .overlay(
                        Circle()
                            .inset(by: 2.5)
                            .strokeBorder(
                                isOuterActive ? Self.warmApricotInk.opacity(0.35) : Self.patinaCopper.opacity(disabledAction ? 0.12 : 0.25),
                                lineWidth: 0.65
                            )
                    )
                    .shadow(color: Color.black.opacity(0.20), radius: 2.5, x: 0.5, y: 1.5)

                outerGlyph(for: slot.kind, disabled: disabledAction, active: isOuterActive)
            }
            .frame(width: 44, height: 44)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(slot.kind.title)
        .accessibilityIdentifier("arc.outer.\(slot.kind.rawValue)")
        .disabled(disabledAction)
        .scaleEffect(isHovered && !disabledAction ? 1.12 : 1.0)
        .animation(.easeOut(duration: 0.10), value: isHovered)
    }

    // MARK: - 1:1 对齐视频符号图标

    @ViewBuilder
    private func innerGlyph(for kind: ArcPaletteSlotKind, isSelected: Bool) -> some View {
        let inkColor = isSelected ? Self.warmApricotInk : YuewenTheme.Colors.primaryText
        switch kind {
        case .fountainPen:
            // 视频经典双叉钢笔尖 ∧
            FountainNibShape()
                .stroke(inkColor, style: StrokeStyle(lineWidth: 1.75, lineCap: .round, lineJoin: .round))
                .frame(width: 14, height: 15)
        case .brushPen:
            Image(systemName: "paintbrush.pointed")
                .font(.system(size: 14.5, weight: .medium))
                .foregroundStyle(inkColor)
        case .neutralPen:
            // 视频纤细斜杆针管笔 /
            Image(systemName: "pencil.line")
                .font(.system(size: 14.5, weight: .medium))
                .foregroundStyle(inkColor)
        case .highlighter:
            Image(systemName: "highlighter")
                .font(.system(size: 14.5, weight: .medium))
                .foregroundStyle(inkColor)
        case .inkColor:
            // 视频平滑波浪曲线 + 当前墨色细标
            ZStack(alignment: .bottomTrailing) {
                Image(systemName: "scribble.variable")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(inkColor)
                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                    .fill(inkUIColor(hex: controller.currentInkHex))
                    .frame(width: 7.5, height: 7.5)
                    .overlay(RoundedRectangle(cornerRadius: 2.5, style: .continuous).strokeBorder(Color.white, lineWidth: 1))
                    .offset(x: 2, y: 2)
            }
        case .lasso:
            Image(systemName: "lasso")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(inkColor)
        case .geometryAssist:
            // 视频圆叠方图形规整符号 ○□
            ZStack {
                Circle()
                    .stroke(inkColor, lineWidth: 1.4)
                    .frame(width: 9.5, height: 9.5)
                    .offset(x: -3, y: -2.5)
                Rectangle()
                    .fill(isSelected ? Self.activeFill : Self.discFill)
                    .frame(width: 10, height: 10)
                    .overlay(Rectangle().stroke(inkColor, lineWidth: 1.4))
                    .offset(x: 2.5, y: 2.5)
            }
            .frame(width: 17, height: 17)
        case .precisionTarget:
            Image(systemName: "pencil")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(inkColor)
        case .eraser:
            Image(systemName: "eraser")
                .font(.system(size: 14.5, weight: .medium))
                .foregroundStyle(inkColor)
        }
    }

    @ViewBuilder
    private func outerGlyph(for kind: ArcPaletteOuterSlotKind, disabled: Bool, active: Bool) -> some View {
        let fg = active ? Self.warmApricotInk : YuewenTheme.Colors.primaryText.opacity(disabled ? 0.28 : 0.92)
        switch kind {
        case .undo:
            Image(systemName: "arrow.uturn.backward")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(fg)
        case .redo:
            Image(systemName: "arrow.uturn.forward")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(fg)
        case .rulerToggle:
            Image(systemName: "ruler")
                .font(.system(size: 14.5, weight: .medium))
                .foregroundStyle(fg)
        case .readSelect:
            // 视频外环图标：字 + 文本工字光标 字I
            HStack(spacing: 1) {
                Text("字")
                    .font(.system(size: 11.5, weight: .semibold))
                Text("I")
                    .font(.system(size: 13, weight: .light, design: .serif))
            }
            .foregroundStyle(fg)
        case .occlusionCapture:
            Image(systemName: "viewfinder.rectangular")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(fg)
        case .paletteTune:
            Image(systemName: "slider.horizontal.3")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(fg)
        }
    }

    private func inkUIColor(hex: String) -> Color {
        let c = StrokeGeometryBuilder.simdColor(hex: hex, alpha: 1.0)
        return Color(red: Double(c.x), green: Double(c.y), blue: Double(c.z))
    }

    private func engravedScaleTicks(startDeg: Double, endDeg: Double) -> some View {
        Canvas { ctx, size in
            let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
            let rOuter = Self.crescentOuterR + 2.0
            let rInner = Self.crescentOuterR - 2.5
            var ticks = Path()
            let step = 4.5
            var deg = startDeg
            while deg <= endDeg {
                let rad = deg * .pi / 180.0
                ticks.move(to: CGPoint(x: center.x + CGFloat(cos(rad)) * rInner, y: center.y + CGFloat(sin(rad)) * rInner))
                ticks.addLine(to: CGPoint(x: center.x + CGFloat(cos(rad)) * rOuter, y: center.y + CGFloat(sin(rad)) * rOuter))
                deg += step
            }
            ctx.stroke(ticks, with: .color(Self.patinaCopper.opacity(0.32)), lineWidth: 0.7)
        }
        .allowsHitTesting(false)
    }
}

private struct FountainNibShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let topMid = CGPoint(x: rect.midX, y: rect.minY + 1)
        let leftBot = CGPoint(x: rect.minX + 2.5, y: rect.maxY - 1)
        let rightBot = CGPoint(x: rect.maxX - 2.5, y: rect.maxY - 1)
        let notchMid = CGPoint(x: rect.midX, y: rect.minY + rect.height * 0.48)
        p.move(to: leftBot)
        p.addLine(to: CGPoint(x: rect.minX + rect.width * 0.28, y: rect.minY + rect.height * 0.36))
        p.addLine(to: topMid)
        p.addLine(to: CGPoint(x: rect.maxX - rect.width * 0.28, y: rect.minY + rect.height * 0.36))
        p.addLine(to: rightBot)
        p.move(to: topMid)
        p.addLine(to: notchMid)
        return p
    }
}
