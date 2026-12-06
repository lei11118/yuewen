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

    /// 非 Pencil 触控环境下，允许通过边缘轻触主动延展整圈（或回缩至初始 4 槽）。
    public func toggleEdgeExpansion() {
        if machine.isFullCircleCompleted {
            retractTask?.cancel()
            machine.retractTemporaryWings()
        } else {
            let rad = (ArcPaletteStateMachine.initialEndDegrees + 2.0) * .pi / 180.0
            let edgePt = CGPoint(
                x: machine.anchorCenter.x + cos(rad) * ArcPaletteStateMachine.midRadius,
                y: machine.anchorCenter.y + sin(rad) * ArcPaletteStateMachine.midRadius
            )
            // 触发从边沿滑过整圈，顺滑延展出全部 8 槽
            for step in stride(from: ArcPaletteStateMachine.initialEndDegrees + 2.0, through: 130.0, by: 42.0) {
                let r = step * .pi / 180.0
                let pt = CGPoint(
                    x: machine.anchorCenter.x + cos(r) * ArcPaletteStateMachine.midRadius,
                    y: machine.anchorCenter.y + sin(r) * ArcPaletteStateMachine.midRadius
                )
                _ = machine.updatePencilHover(at: pt, isPencilHover: true)
            }
            _ = edgePt
            impactHaptic.impactOccurred(intensity: 0.7)
        }
    }

    public func handlePencilHover(at point: CGPoint, isPencilHover: Bool) {
        guard machine.isPresented else { return }
        let prevHovered = machine.hoveredSlotIndex
        let didRevealNewTool = machine.updatePencilHover(at: point, isPencilHover: isPencilHover)
        if didRevealNewTool {
            impactHaptic.impactOccurred(intensity: 0.85)
        } else if machine.hoveredSlotIndex != prevHovered, machine.hoveredSlotIndex != nil {
            selectionHaptic.selectionChanged()
        }

        if isPencilHover && (machine.hoveredSlotIndex != nil || machine.isHoveringEdgeZone) {
            retractTask?.cancel()
        } else if isPencilHover && (machine.trailingExtensionDegrees > 0 || machine.leadingExtensionDegrees > 0) {
            scheduleSoftRetractIfNeeded()
        } else if !isPencilHover {
            scheduleSoftRetractIfNeeded()
        }
    }

    private func scheduleSoftRetractIfNeeded() {
        guard retractTask == nil else { return }
        retractTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 550_000_000)
            guard let self, !Task.isCancelled else { return }
            self.retractTask = nil
            if self.machine.isPresented && !self.machine.isHoveringEdgeZone && self.machine.hoveredSlotIndex == nil {
                self.machine.retractTemporaryWings()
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
        let clampedSpan = endDegrees - startDegrees
        if clampedSpan >= 358.0 {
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

private struct AmbientArcMistShape: Shape {
    var startDegrees: CGFloat
    var endDegrees: CGFloat
    var radius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(startDegrees, endDegrees) }
        set {
            startDegrees = newValue.first
            endDegrees = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        var path = Path()
        if endDegrees - startDegrees >= 358.0 {
            path.addEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
        } else {
            path.addArc(
                center: center,
                radius: radius,
                startAngle: .degrees(Double(startDegrees)),
                endAngle: .degrees(Double(endDegrees)),
                clockwise: false
            )
        }
        return path
    }
}

/// 轻盈悬浮弧形工具盘（无厚重胶囊外框，独立象牙白微圆片 + 黛绿激活环 + 边缘动态伸展）。
public struct ArcToolPaletteOverlayView: View {
    @Bindable var controller: ArcPaletteController
    let onSelectSlot: @MainActor (ArcPaletteSlotKind) -> Void
    let onDismiss: @MainActor () -> Void

    private static let visualArcRadius: CGFloat = 82.0
    private static let visualDiscSize: CGFloat = 38.0

    public init(
        controller: ArcPaletteController,
        onSelectSlot: @escaping @MainActor (ArcPaletteSlotKind) -> Void,
        onDismiss: @escaping @MainActor () -> Void
    ) {
        self.controller = controller
        self.onSelectSlot = onSelectSlot
        self.onDismiss = onDismiss
    }

    public var body: some View {
        if controller.machine.isPresented {
            let sideSize = (ArcPaletteStateMachine.outerRadius + 44) * 2
            let center = controller.machine.anchorCenter
            let startDeg = controller.machine.currentStartDegrees
            let endDeg = controller.machine.currentEndDegrees
            let isFull = controller.machine.isFullCircleCompleted

            ZStack {
                Color.black.opacity(0.001)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture {
                        onDismiss()
                    }
                    .accessibilityElement()
                    .accessibilityAddTraits(.isButton)
                    .accessibilityLabel("收起弧盘")
                    .accessibilityIdentifier("arc.backdropDismiss")

                ZStack {
                    if let hoverAngle = controller.machine.pencilHoverVectorDegrees {
                        pencilShadowRay(angleDegrees: hoverAngle)
                    }

                    // 极淡暖光晕衬底，勾勒月牙弧势却无任何笨重管道边框
                    AmbientArcMistShape(
                        startDegrees: startDeg + 8,
                        endDegrees: endDeg - 8,
                        radius: Self.visualArcRadius
                    )
                    .stroke(
                        YuewenTheme.Colors.paperSurface.opacity(0.52),
                        style: StrokeStyle(lineWidth: Self.visualDiscSize + 10, lineCap: .round)
                    )
                    .blur(radius: 10)
                    .allowsHitTesting(false)

                    // 独立悬浮工具微圆片（初始仅前 4 个显现，悬停沿弧尾滑行时按序渐次伸出第 5~8 个）
                    ZStack {
                        ForEach(ArcPaletteStateMachine.allSlots) { slot in
                            let revealed = controller.machine.isSlotRevealed(slot.index)
                            let isHovered = controller.machine.hoveredSlotIndex == slot.index
                            let isSelected = controller.selectedSlot == slot.kind
                            let rad = slot.baseAngleDegrees * .pi / 180.0
                            let xOffset = cos(rad) * Self.visualArcRadius
                            let yOffset = sin(rad) * Self.visualArcRadius

                            slotDiscButton(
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

                    // 非悬浮场景的边缘轻延展小花瓣（仅在未满圈时提供无障碍/触控伸展入口，外观极度克制）
                    if !isFull {
                        edgeExpandPetal(atDegrees: endDeg + 6)
                    }

                    if let hoveredIdx = controller.machine.hoveredSlotIndex,
                       ArcPaletteStateMachine.allSlots.indices.contains(hoveredIdx) {
                        let hoveredSlot = ArcPaletteStateMachine.allSlots[hoveredIdx]
                        Text(hoveredSlot.kind.title)
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundStyle(YuewenTheme.Colors.inkJade)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(YuewenTheme.Colors.paperSurface.opacity(0.96), in: Capsule())
                            .overlay(Capsule().strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.7))
                            .shadow(color: Color.black.opacity(0.06), radius: 5, y: 2)
                            .allowsHitTesting(false)
                            .transition(.opacity.combined(with: .scale(scale: 0.9)))
                    }
                }
                .frame(width: sideSize, height: sideSize)
                .position(center)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("arc.overlay")
                .animation(.spring(response: 0.22, dampingFraction: 0.78), value: startDeg)
                .animation(.spring(response: 0.22, dampingFraction: 0.78), value: endDeg)
                .transition(.scale(scale: 0.88).combined(with: .opacity))
            }
        }
    }

    @ViewBuilder
    private func slotDiscButton(
        slot: ArcPaletteSlotDescriptor,
        revealed: Bool,
        isHovered: Bool,
        isSelected: Bool
    ) -> some View {
        let disabledAction = (slot.kind == .undo && !controller.canUndo) || (slot.kind == .redo && !controller.canRedo)
        let d = Self.visualDiscSize

        Button {
            guard revealed, !disabledAction else { return }
            controller.triggerSelectionFeedback()
            onSelectSlot(slot.kind)
        } label: {
            ZStack {
                Circle()
                    .fill(
                        isSelected
                            ? YuewenTheme.Colors.inkJade
                            : YuewenTheme.Colors.paperSurface
                    )
                    .frame(width: d, height: d)
                    .overlay(
                        Circle().strokeBorder(
                            isHovered
                                ? YuewenTheme.Colors.inkJade
                                : (isSelected ? YuewenTheme.Colors.inkJade : YuewenTheme.Colors.hairlineBorder),
                            lineWidth: isHovered ? 2.0 : 0.75
                        )
                    )
                    .shadow(
                        color: isSelected
                            ? YuewenTheme.Colors.inkJade.opacity(0.24)
                            : Color.black.opacity(isHovered ? 0.14 : 0.08),
                        radius: isHovered ? 8 : 5,
                        x: 0,
                        y: isHovered ? 3 : 2
                    )

                if slot.kind == .cycleInkColor {
                    Circle()
                        .fill(inkUIColor(hex: controller.currentInkHex))
                        .frame(width: 17, height: 17)
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.92), lineWidth: 1.5))
                } else {
                    Image(systemName: slot.kind.iconName)
                        .font(.system(size: 15, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? Color.white : YuewenTheme.Colors.primaryText)
                }
            }
            .frame(width: d + 8, height: d + 8)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(slot.kind.title)
        .accessibilityIdentifier("arc.slot.\(slot.kind.rawValue)")
        .disabled(!revealed || disabledAction)
        .scaleEffect(revealed ? (isHovered ? 1.15 : (isSelected ? 1.07 : 1.0)) : 0.35)
        .opacity(revealed ? (disabledAction ? 0.34 : 1.0) : 0.0)
        .animation(.spring(response: 0.21, dampingFraction: 0.72), value: revealed)
        .animation(.easeOut(duration: 0.11), value: isHovered)
        .animation(.easeOut(duration: 0.14), value: isSelected)
    }

    @ViewBuilder
    private func edgeExpandPetal(atDegrees angleDeg: CGFloat) -> some View {
        let rad = angleDeg * .pi / 180.0
        let xOffset = cos(rad) * Self.visualArcRadius
        let yOffset = sin(rad) * Self.visualArcRadius
        Button {
            controller.toggleEdgeExpansion()
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(
                    controller.machine.isHoveringEdgeZone
                        ? YuewenTheme.Colors.inkJade
                        : YuewenTheme.Colors.secondaryText
                )
                .frame(width: 24, height: 24)
                .background(YuewenTheme.Colors.paperSurface.opacity(0.92), in: Circle())
                .overlay(Circle().strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.7))
                .shadow(color: Color.black.opacity(0.06), radius: 4, y: 1)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("展开更多工具")
        .accessibilityIdentifier("arc.expandEdge")
        .offset(x: xOffset, y: yOffset)
    }

    @ViewBuilder
    private func pencilShadowRay(angleDegrees: CGFloat) -> some View {
        let rad = angleDegrees * .pi / 180.0
        let tipR = Self.visualArcRadius + 4.0
        let tipX = cos(rad) * tipR
        let tipY = sin(rad) * tipR
        Capsule()
            .fill(
                LinearGradient(
                    colors: [
                        Color.black.opacity(0.07),
                        Color.black.opacity(0.015),
                        Color.clear
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
            .frame(width: 84, height: 12)
            .rotationEffect(.degrees(Double(angleDegrees)))
            .offset(
                x: tipX + cos(rad) * 42.0,
                y: tipY + sin(rad) * 42.0
            )
            .blur(radius: 3)
            .allowsHitTesting(false)
    }

    private func inkUIColor(hex: String) -> Color {
        let c = StrokeGeometryBuilder.simdColor(hex: hex, alpha: 1.0)
        return Color(red: Double(c.x), green: Double(c.y), blue: Double(c.z))
    }
}
