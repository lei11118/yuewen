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
            for step in stride(from: ArcPaletteStateMachine.initialEndDegrees + 4.0, through: -15.0, by: 22.0) {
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
        for step in stride(from: ArcPaletteStateMachine.initialStartDegrees - 4.0, through: -245.0, by: -20.0) {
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

private struct ArcWedgeClipShape: Shape {
    var startDegrees: CGFloat
    var endDegrees: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(startDegrees, endDegrees) }
        set {
            startDegrees = newValue.first
            endDegrees = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let r = max(rect.width, rect.height)
        var path = Path()
        if endDegrees - startDegrees >= 358.0 {
            path.addRect(rect.insetBy(dx: -80, dy: -80))
            return path
        }
        path.move(to: center)
        path.addArc(
            center: center,
            radius: r,
            startAngle: .degrees(Double(startDegrees)),
            endAngle: .degrees(Double(endDegrees)),
            clockwise: false
        )
        path.closeSubpath()
        return path
    }
}

/// 严格对齐视频的双同心弧形工具盘（零阴影版本）：
/// - 内圈 `R = 90pt`（27° 步进）：初始显现中间 4 枚工具，笔尖触碰上缘或下缘并沿圆周滑移时，依次平滑延展出全部 9 枚工具；
/// - 外圈 `R = 146pt`（17° 步进）：左上方 5 枚固定功能圆片（撤销 / 重做 / 遮挡框选 / 字I 选词翻译 / 调参）；
/// - 取消一切墨影/笔影/外模糊，仅保留干练纸面圆片与极细物理边线。
public struct ArcToolPaletteOverlayView: View {
    @Bindable var controller: ArcPaletteController
    let onSelectSlot: @MainActor (ArcPaletteSlotKind) -> Void
    let onSelectOuterSlot: @MainActor (ArcPaletteOuterSlotKind) -> Void
    let onDismiss: @MainActor () -> Void

    private static var discFill: Color { YuewenTheme.Colors.elevatedCard }
    private static var discStroke: Color { YuewenTheme.Colors.strongBorder }
    private static var hoverFill: Color { YuewenTheme.Colors.botanicalVeil }
    private static var activeFill: Color { Color(red: 0.067, green: 0.278, blue: 0.192) }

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
            let sideSize = (ArcPaletteStateMachine.outerRadius + 46) * 2
            let center = controller.machine.anchorCenter
            let startDeg = controller.machine.currentStartDegrees
            let endDeg = controller.machine.currentEndDegrees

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
                    // 外圈 5 枚常驻辅助键（撤销、重做、框选遮挡、字I 选词译注、调参）
                    ForEach(ArcPaletteStateMachine.outerSlots) { slot in
                        let isHovered = controller.machine.hoveredOuterSlotIndex == slot.index
                        let rad = slot.baseAngleDegrees * .pi / 180.0
                        let xOffset = cos(rad) * ArcPaletteStateMachine.outerRadius
                        let yOffset = sin(rad) * ArcPaletteStateMachine.outerRadius

                        outerSlotButton(slot: slot, isHovered: isHovered)
                            .offset(x: xOffset, y: yOffset)
                    }

                    // 内圈主力工具弧（初始 4 槽，双向边缘扫掠平滑伸展至 9 槽）
                    ZStack {
                        ForEach(ArcPaletteStateMachine.allSlots) { slot in
                            let revealed = controller.machine.isSlotRevealed(slot.index)
                            let isHovered = controller.machine.hoveredSlotIndex == slot.index
                            let isSelected = (controller.selectedSlot == slot.kind)
                                || (slot.kind == .geometryAssist && controller.geometryAssistActive)
                            let rad = slot.baseAngleDegrees * .pi / 180.0
                            let xOffset = cos(rad) * ArcPaletteStateMachine.innerRadius
                            let yOffset = sin(rad) * ArcPaletteStateMachine.innerRadius

                            innerSlotButton(
                                slot: slot,
                                revealed: revealed,
                                isHovered: isHovered,
                                isSelected: isSelected
                            )
                            .offset(x: xOffset, y: yOffset)
                        }
                    }
                    .frame(width: sideSize, height: sideSize)
                    .clipShape(ArcWedgeClipShape(startDegrees: startDeg, endDegrees: endDeg))

                    // 无可见外观的顺时针边缘延展探测热区（兼顾 Pencil 扫掠与无障碍点按扩展）
                    if endDeg < -18.0 {
                        let edgeRad = (endDeg + 12.0) * .pi / 180.0
                        Button {
                            controller.toggleEdgeExpansion()
                        } label: {
                            Color.black.opacity(0.001)
                                .frame(width: 36, height: 36)
                                .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("沿弧缘展开更多工具")
                        .accessibilityIdentifier("arc.expandEdge")
                        .offset(
                            x: cos(edgeRad) * ArcPaletteStateMachine.innerRadius,
                            y: sin(edgeRad) * ArcPaletteStateMachine.innerRadius
                        )
                    }

                    // 逆时针底缘隐形扩展热区（展露墨玉钢笔与笔刷）
                    if startDeg > -244.0 {
                        let ccwRad = (startDeg - 12.0) * .pi / 180.0
                        Button {
                            controller.expandCounterClockwiseWing()
                        } label: {
                            Color.black.opacity(0.001)
                                .frame(width: 36, height: 36)
                                .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("向下展开钢笔与画笔")
                        .accessibilityIdentifier("arc.expandEdgeCCW")
                        .offset(
                            x: cos(ccwRad) * ArcPaletteStateMachine.innerRadius,
                            y: sin(ccwRad) * ArcPaletteStateMachine.innerRadius
                        )
                    }
                }
                .frame(width: sideSize, height: sideSize)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("arc.overlay")
                .position(center)
                .zIndex(1)
                .animation(.spring(response: 0.22, dampingFraction: 0.80), value: startDeg)
                .animation(.spring(response: 0.22, dampingFraction: 0.80), value: endDeg)
                .transition(.scale(scale: 0.90).combined(with: .opacity))
            }
        }
    }

    @ViewBuilder
    private func innerSlotButton(
        slot: ArcPaletteSlotDescriptor,
        revealed: Bool,
        isHovered: Bool,
        isSelected: Bool
    ) -> some View {
        let d = ArcPaletteStateMachine.discDiameter
        let shape = ArchitecturalChamferShape(
            topLeading: 1,
            topTrailing: YuewenMath.fib8,
            bottomTrailing: 1,
            bottomLeading: YuewenMath.fib5
        )
        Button {
            guard revealed else { return }
            controller.triggerSelectionFeedback()
            onSelectSlot(slot.kind)
        } label: {
            ZStack {
                shape
                    .fill(isSelected ? Self.activeFill : (isHovered ? Self.hoverFill : Self.discFill))
                    .frame(width: d, height: d)
                    .overlay(
                        shape.strokeBorder(
                            isHovered || isSelected ? YuewenTheme.Colors.sunflowerGold : Self.discStroke,
                            lineWidth: isHovered || isSelected ? 1.5 : 1.0
                        )
                    )

                innerGlyph(for: slot.kind, isSelected: isSelected)
            }
            .frame(width: d + 4, height: d + 4)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(slot.kind.title)
        .accessibilityIdentifier("arc.slot.\(slot.kind.rawValue)")
        .disabled(!revealed)
        .scaleEffect(revealed ? (isHovered ? 1.12 : 1.0) : 0.35)
        .opacity(revealed ? 1.0 : 0.0)
        .animation(.spring(response: 0.20, dampingFraction: 0.74).delay(Double(slot.index) * 0.015), value: revealed)
        .animation(.easeOut(duration: 0.10), value: isHovered)
        .animation(.easeOut(duration: 0.12), value: isSelected)
    }

    @ViewBuilder
    private func outerSlotButton(
        slot: ArcPaletteOuterSlotDescriptor,
        isHovered: Bool
    ) -> some View {
        let d = ArcPaletteStateMachine.discDiameter
        let disabledAction = (slot.kind == .undo && !controller.canUndo) || (slot.kind == .redo && !controller.canRedo)
        let isOuterActive = (slot.kind == .rulerToggle && controller.rulerActive)
        let shape = ArchitecturalChamferShape(
            topLeading: 1,
            topTrailing: YuewenMath.fib8,
            bottomTrailing: 1,
            bottomLeading: YuewenMath.fib5
        )

        Button {
            guard !disabledAction else { return }
            controller.triggerSelectionFeedback()
            onSelectOuterSlot(slot.kind)
        } label: {
            ZStack {
                shape
                    .fill(
                        isOuterActive
                            ? Self.activeFill
                            : (isHovered && !disabledAction ? Self.hoverFill : Self.discFill)
                    )
                    .frame(width: d, height: d)
                    .overlay(
                        shape.strokeBorder(
                            (isOuterActive || (isHovered && !disabledAction)) ? YuewenTheme.Colors.sunflowerGold : Self.discStroke,
                            lineWidth: (isHovered || isOuterActive) && !disabledAction ? 1.5 : 1.0
                        )
                    )

                outerGlyph(for: slot.kind, disabled: disabledAction, active: isOuterActive)
            }
            .frame(width: d + 4, height: d + 4)
            .contentShape(shape)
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
        let inkColor = isSelected ? Color(red: 0.984, green: 0.941, blue: 0.882) : YuewenTheme.Colors.primaryText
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
        let fg = active ? Color(red: 0.984, green: 0.941, blue: 0.882) : YuewenTheme.Colors.primaryText.opacity(disabled ? 0.28 : 0.92)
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
