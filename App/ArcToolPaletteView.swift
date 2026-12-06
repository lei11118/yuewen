import SwiftUI
import UIKit

@MainActor
@Observable
public final class ArcPaletteController {
    public var machine = ArcPaletteStateMachine()
    public var selectedSlot: ArcPaletteSlotKind = .neutralPen
    public var currentInkHex: String = "#1D3557"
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

    public func handlePencilHover(at point: CGPoint, isPencilHover: Bool) {
        guard machine.isPresented else { return }
        let prevHovered = machine.hoveredSlotIndex
        let didRevealNewTool = machine.updatePencilHover(at: point, isPencilHover: isPencilHover)
        if didRevealNewTool {
            impactHaptic.impactOccurred(intensity: 0.85)
        } else if machine.hoveredSlotIndex != prevHovered, machine.hoveredSlotIndex != nil {
            selectionHaptic.selectionChanged()
        }

        // 当悬浮位于任何已显露工具或边缘激活区内时保持翼展；离开环带超过 0.55 秒像视频般柔和回缩至初始 4 工具弧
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

/// 轻薄透气的柔光轨道弧（类似视频中按钮背后的柔和半透明丝带，避免沉重灰色色块遮挡文本）。
private struct ExpandingArcTrackShape: Shape {
    var startDegrees: CGFloat
    var endDegrees: CGFloat
    var midRadius: CGFloat
    var trackWidth: CGFloat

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
        var path = Path()
        if span >= 358.5 {
            path.addEllipse(
                in: CGRect(
                    x: center.x - midRadius,
                    y: center.y - midRadius,
                    width: midRadius * 2,
                    height: midRadius * 2
                )
            )
            return path.strokedPath(StrokeStyle(lineWidth: trackWidth, lineCap: .butt))
        } else {
            path.addArc(
                center: center,
                radius: midRadius,
                startAngle: .degrees(Double(startDegrees)),
                endAngle: .degrees(Double(endDegrees)),
                clockwise: false
            )
            return path.strokedPath(StrokeStyle(lineWidth: trackWidth, lineCap: .round))
        }
    }
}

/// 扇形裁剪遮罩：确保隐藏工具紧随弧盘延展进度优雅浮现。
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
        let padDeg: CGFloat = 15.0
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

/// 跃文视频级悬浮圆盘：
/// - 初始 180°（面向右下持笔区开口）仅显示 4 个核心独立浮起圆钮；
/// - Apple Pencil 悬浮触及弧盘边缘并扫掠延展时，丝带轨道与隐藏圆钮渐进滑出直至合成 360° 完整圆盘；
/// - 悬浮指停自动弹出 2.0pt 深靛墨描边环与放大反馈，当前选中工具呈现实心深靛墨底白标；
/// - 中心留空，仅在悬浮或边缘触发时轻柔浮出简短标签提示。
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
            let sideSize = (ArcPaletteStateMachine.outerRadius + 46) * 2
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

                ZStack {
                    // 1. 柔和笔影投射（匹配视频中 Pencil 靠近弧盘边缘时的空间笔影质感）
                    if let hoverAngle = controller.machine.pencilHoverVectorDegrees {
                        pencilShadowRay(angleDegrees: hoverAngle)
                    }

                    // 2. 轻量丝带托轨（半透明素纸玻璃晕圈）
                    let trackShape = ExpandingArcTrackShape(
                        startDegrees: startDeg,
                        endDegrees: endDeg,
                        midRadius: ArcPaletteStateMachine.midRadius,
                        trackWidth: ArcPaletteStateMachine.discDiameter + 12
                    )
                    trackShape
                        .fill(YuewenTheme.Colors.paperSurface.opacity(0.55))
                        .background(trackShape.fill(.ultraThinMaterial))
                        .overlay {
                            trackShape.stroke(YuewenTheme.Colors.hairlineBorder.opacity(0.75), lineWidth: 0.7)
                        }
                        .shadow(color: Color.black.opacity(0.06), radius: 14, x: 0, y: 5)

                    // 3. 未满圆时的两端渐进提示微珠
                    if !isFull {
                        edgeHandleCue(atDegrees: endDeg)
                        edgeHandleCue(atDegrees: startDeg)
                    }

                    // 4. 8 个独立悬浮圆形按钮围绕完整 360° 圆心排布，未展开槽位严格裁切隐藏
                    ZStack {
                        ForEach(ArcPaletteStateMachine.allSlots) { slot in
                            let revealed = controller.machine.isSlotRevealed(slot.index)
                            let isHovered = controller.machine.hoveredSlotIndex == slot.index
                            let isSelected = controller.selectedSlot == slot.kind
                            let rad = slot.baseAngleDegrees * .pi / 180.0
                            let xOffset = cos(rad) * ArcPaletteStateMachine.midRadius
                            let yOffset = sin(rad) * ArcPaletteStateMachine.midRadius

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

                    // 5. 圆心提示徽标（仅悬浮/延展时在空白圆心轻柔提示当前功能，保持圆钮极致清爽）
                    if let hoveredIdx = controller.machine.hoveredSlotIndex,
                       ArcPaletteStateMachine.allSlots.indices.contains(hoveredIdx) {
                        let hoveredSlot = ArcPaletteStateMachine.allSlots[hoveredIdx]
                        Text(hoveredSlot.kind.title)
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundStyle(YuewenTheme.Colors.sumiInk)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(YuewenTheme.Colors.elevatedCard.opacity(0.92), in: Capsule())
                            .overlay(Capsule().strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.7))
                            .shadow(color: Color.black.opacity(0.06), radius: 6, y: 2)
                            .allowsHitTesting(false)
                            .transition(.opacity.combined(with: .scale(scale: 0.9)))
                    }
                }
                .frame(width: sideSize, height: sideSize)
                .position(center)
                .animation(.spring(response: 0.22, dampingFraction: 0.78), value: startDeg)
                .animation(.spring(response: 0.22, dampingFraction: 0.78), value: endDeg)
                .transition(.scale(scale: 0.85).combined(with: .opacity))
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
        let d = ArcPaletteStateMachine.discDiameter

        Button {
            guard revealed, !disabledAction else { return }
            controller.triggerSelectionFeedback()
            onSelectSlot(slot.kind)
        } label: {
            ZStack {
                Circle()
                    .fill(
                        isSelected
                            ? YuewenTheme.Colors.sumiInk
                            : YuewenTheme.Colors.elevatedCard
                    )
                    .frame(width: d, height: d)
                    .overlay(
                        Circle().strokeBorder(
                            isHovered
                                ? YuewenTheme.Colors.sumiInk
                                : (isSelected ? YuewenTheme.Colors.sumiInk : YuewenTheme.Colors.hairlineBorder),
                            lineWidth: isHovered ? 2.0 : 0.8
                        )
                    )
                    .shadow(
                        color: isSelected
                            ? YuewenTheme.Colors.sumiInk.opacity(0.26)
                            : Color.black.opacity(isHovered ? 0.14 : 0.08),
                        radius: isHovered ? 9 : 6,
                        x: 0,
                        y: isHovered ? 4 : 2
                    )

                if slot.kind == .cycleInkColor {
                    Circle()
                        .fill(inkUIColor(hex: controller.currentInkHex))
                        .frame(width: 19, height: 19)
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.9), lineWidth: 1.6))
                } else {
                    Image(systemName: slot.kind.iconName)
                        .font(.system(size: 16, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? Color.white : YuewenTheme.Colors.primaryText)
                }
            }
            .frame(width: d + 8, height: d + 8)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!revealed || disabledAction)
        .scaleEffect(revealed ? (isHovered ? 1.15 : (isSelected ? 1.07 : 1.0)) : 0.35)
        .opacity(revealed ? (disabledAction ? 0.36 : 1.0) : 0.0)
        .animation(.spring(response: 0.21, dampingFraction: 0.72), value: revealed)
        .animation(.easeOut(duration: 0.11), value: isHovered)
        .animation(.easeOut(duration: 0.14), value: isSelected)
    }

    @ViewBuilder
    private func edgeHandleCue(atDegrees angleDeg: CGFloat) -> some View {
        let rad = angleDeg * .pi / 180.0
        let xOffset = cos(rad) * ArcPaletteStateMachine.midRadius
        let yOffset = sin(rad) * ArcPaletteStateMachine.midRadius
        Circle()
            .fill(
                controller.machine.isHoveringEdgeZone
                    ? YuewenTheme.Colors.sumiInk.opacity(0.85)
                    : YuewenTheme.Colors.secondaryText.opacity(0.35)
            )
            .frame(
                width: controller.machine.isHoveringEdgeZone ? 8 : 5,
                height: controller.machine.isHoveringEdgeZone ? 8 : 5
            )
            .offset(x: xOffset, y: yOffset)
            .allowsHitTesting(false)
    }

    @ViewBuilder
    private func pencilShadowRay(angleDegrees: CGFloat) -> some View {
        let rad = angleDegrees * .pi / 180.0
        let tipR = ArcPaletteStateMachine.midRadius + 4.0
        let tipX = cos(rad) * tipR
        let tipY = sin(rad) * tipR
        Capsule()
            .fill(
                LinearGradient(
                    colors: [
                        Color.black.opacity(0.08),
                        Color.black.opacity(0.02),
                        Color.clear
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
            .frame(width: 96, height: 14)
            .rotationEffect(.degrees(Double(angleDegrees)))
            .offset(
                x: tipX + cos(rad) * 48.0,
                y: tipY + sin(rad) * 48.0
            )
            .blur(radius: 3)
            .allowsHitTesting(false)
    }

    private func inkUIColor(hex: String) -> Color {
        let c = StrokeGeometryBuilder.simdColor(hex: hex, alpha: 1.0)
        return Color(red: Double(c.x), green: Double(c.y), blue: Double(c.z))
    }
}
