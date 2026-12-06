import SwiftUI
import UIKit

@MainActor
@Observable
public final class ArcPaletteController {
    public var machine = ArcPaletteStateMachine()
    public var selectedSlot: ArcPaletteSlotKind = .neutralPen
    public var currentInkHex: String = "#1E293B"
    public var canUndo: Bool = false
    public var canRedo: Bool = false
    public var squeezeBeganTimestamp: TimeInterval?

    @ObservationIgnored
    public var containerBounds: CGRect = CGRect(x: 0, y: 0, width: 1024, height: 768)

    private let selectionHaptic = UISelectionFeedbackGenerator()
    private let impactHaptic = UIImpactFeedbackGenerator(style: .light)

    public init() {}

    public func toggle(at point: CGPoint, within bounds: CGRect) {
        if machine.isPresented {
            machine.close()
        } else {
            open(at: point, within: bounds)
        }
    }

    public func open(at point: CGPoint, within bounds: CGRect) {
        selectionHaptic.prepare()
        impactHaptic.prepare()
        machine.open(at: point, within: bounds)
        impactHaptic.impactOccurred(intensity: 0.7)
    }

    public func close() {
        machine.close()
        squeezeBeganTimestamp = nil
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
    }

    public func triggerSelectionFeedback() {
        impactHaptic.impactOccurred(intensity: 0.75)
    }
}

/// 可延展圆环形状：初始为 180° 圆润新月环，随 `startDegrees` / `endDegrees` 伸长并在 360° 时闭合为完美圆盘。
private struct ExpandingArcRingShape: Shape {
    var startDegrees: CGFloat
    var endDegrees: CGFloat
    var midRadius: CGFloat
    var thickness: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(startDegrees, endDegrees) }
        set {
            startDegrees = newValue.first
            endDegrees = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let span = min(360.0, abs(endDegrees - startDegrees))
        var arcCenterLine = Path()
        if span >= 358.5 {
            arcCenterLine.addEllipse(
                in: CGRect(
                    x: center.x - midRadius,
                    y: center.y - midRadius,
                    width: midRadius * 2,
                    height: midRadius * 2
                )
            )
            return arcCenterLine.strokedPath(StrokeStyle(lineWidth: thickness, lineCap: .butt))
        } else {
            arcCenterLine.addArc(
                center: center,
                radius: midRadius,
                startAngle: .degrees(Double(startDegrees)),
                endAngle: .degrees(Double(endDegrees)),
                clockwise: false
            )
            return arcCenterLine.strokedPath(StrokeStyle(lineWidth: thickness, lineCap: .round))
        }
    }
}

/// 扇形裁剪遮罩：确保剩余隐藏工具随着弧盘伸长渐进显现，未到达前严格隐藏。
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
        let span = min(360.0, abs(endDegrees - startDegrees))
        if span >= 358.5 {
            return Path(rect)
        }
        let maxR = max(rect.width, rect.height)
        // 为圆润端帽留出约 14° 圆弧边距，使工具出现节奏与玻璃边缘平滑对齐
        let padDeg: CGFloat = 14.0
        var path = Path()
        path.move(to: center)
        path.addArc(
            center: center,
            radius: maxR,
            startAngle: .degrees(Double(startDegrees - padDeg)),
            endAngle: .degrees(Double(endDegrees + padDeg)),
            clockwise: false
        )
        path.closeSubpath()
        return path
    }
}

/// 苹果原版比例的可伸长弧形工具盘（初始 180° 显示 4 个核心工具，边缘悬浮伸长至 360° 完美圆盘）。
public struct ArcToolPaletteOverlayView: View {
    @Bindable var controller: ArcPaletteController
    let onSelectSlot: @MainActor (ArcPaletteSlotKind) -> Void
    let onDismiss: @MainActor () -> Void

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
            let sideSize = (ArcPaletteStateMachine.outerRadius + 28) * 2
            let center = controller.machine.anchorCenter
            let startDeg = controller.machine.currentStartDegrees
            let endDeg = controller.machine.currentEndDegrees
            let isFull = controller.machine.isFullCircleCompleted

            ZStack {
                // 环外透明轻点收起背景
                Color.black.opacity(0.001)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture {
                        onDismiss()
                    }

                ZStack {
                    let ringShape = ExpandingArcRingShape(
                        startDegrees: startDeg,
                        endDegrees: endDeg,
                        midRadius: ArcPaletteStateMachine.midRadius,
                        thickness: ArcPaletteStateMachine.ringThickness
                    )

                    // 1. 苹果原生感半透明毛玻璃环带 + 细高光描边
                    ringShape
                        .fill(.ultraThinMaterial)
                        .overlay {
                            ringShape.stroke(
                                LinearGradient(
                                    colors: [
                                        Color.white.opacity(0.55),
                                        Color.white.opacity(0.16)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 1.0
                            )
                        }
                        .shadow(color: Color.black.opacity(0.18), radius: 18, x: 0, y: 8)

                    // 2. 边缘悬浮延展微光提示点（圆盘未闭合前轻柔提示两端可随 Pencil 悬浮滑延）
                    if !isFull {
                        edgeHandleCue(atDegrees: endDeg)
                        edgeHandleCue(atDegrees: startDeg)
                    }

                    // 3. 8 个工具槽位围绕完美圆心等角排布，并严格裁剪在当前已展开弧段内
                    ZStack {
                        ForEach(ArcPaletteStateMachine.allSlots) { slot in
                            let revealed = controller.machine.isSlotRevealed(slot.index)
                            let isHovered = controller.machine.hoveredSlotIndex == slot.index
                            let isSelected = controller.selectedSlot == slot.kind
                            let rad = slot.baseAngleDegrees * .pi / 180.0
                            let xOffset = cos(rad) * ArcPaletteStateMachine.midRadius
                            let yOffset = sin(rad) * ArcPaletteStateMachine.midRadius

                            slotButton(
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
                }
                .frame(width: sideSize, height: sideSize)
                .position(center)
                .animation(.spring(response: 0.24, dampingFraction: 0.82), value: startDeg)
                .animation(.spring(response: 0.24, dampingFraction: 0.82), value: endDeg)
                .transition(.scale(scale: 0.86).combined(with: .opacity))
            }
        }
    }

    @ViewBuilder
    private func slotButton(
        slot: ArcPaletteSlotDescriptor,
        revealed: Bool,
        isHovered: Bool,
        isSelected: Bool
    ) -> some View {
        let disabledAction = (slot.kind == .undo && !controller.canUndo) || (slot.kind == .redo && !controller.canRedo)

        Button {
            guard revealed, !disabledAction else { return }
            controller.triggerSelectionFeedback()
            onSelectSlot(slot.kind)
        } label: {
            VStack(spacing: 2) {
                ZStack {
                    if isSelected {
                        Circle()
                            .fill(Color.accentColor.opacity(0.20))
                            .frame(width: 34, height: 34)
                    } else if isHovered {
                        Circle()
                            .fill(Color.primary.opacity(0.08))
                            .frame(width: 34, height: 34)
                    }

                    if slot.kind == .cycleInkColor {
                        Circle()
                            .fill(inkUIColor(hex: controller.currentInkHex))
                            .frame(width: 18, height: 18)
                            .overlay(Circle().strokeBorder(Color.white.opacity(0.85), lineWidth: 1.5))
                    } else {
                        Image(systemName: slot.kind.iconName)
                            .font(.system(size: 17, weight: isSelected ? .semibold : .regular))
                            .foregroundStyle(isSelected ? Color.accentColor : Color.primary)
                    }
                }
                Text(slot.kind.title)
                    .font(.system(size: 9.5, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
            }
            .frame(width: 48, height: 48)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!revealed || disabledAction)
        .scaleEffect(revealed ? (isHovered ? 1.15 : (isSelected ? 1.06 : 1.0)) : 0.45)
        .opacity(revealed ? (disabledAction ? 0.35 : 1.0) : 0.0)
        .animation(.spring(response: 0.22, dampingFraction: 0.78), value: revealed)
        .animation(.easeOut(duration: 0.12), value: isHovered)
    }

    @ViewBuilder
    private func edgeHandleCue(atDegrees angleDeg: CGFloat) -> some View {
        let rad = angleDeg * .pi / 180.0
        let xOffset = cos(rad) * ArcPaletteStateMachine.midRadius
        let yOffset = sin(rad) * ArcPaletteStateMachine.midRadius
        Circle()
            .fill(controller.machine.isHoveringEdgeZone ? Color.accentColor.opacity(0.85) : Color.secondary.opacity(0.42))
            .frame(width: controller.machine.isHoveringEdgeZone ? 9 : 6, height: controller.machine.isHoveringEdgeZone ? 9 : 6)
            .offset(x: xOffset, y: yOffset)
            .allowsHitTesting(false)
    }

    private func inkUIColor(hex: String) -> Color {
        let c = StrokeGeometryBuilder.simdColor(hex: hex, alpha: 1.0)
        return Color(red: Double(c.x), green: Double(c.y), blue: Double(c.z))
    }
}
