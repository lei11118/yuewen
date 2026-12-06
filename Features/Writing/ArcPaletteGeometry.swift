import CoreGraphics
import Foundation
import UIKit

/// 用户可配的 Apple Pencil 交互动作偏好（遵循总计划第 17.3 节：支持常用手势配置）。
public enum PencilShortcutAction: String, CaseIterable, Codable, Identifiable, Sendable {
    case followSystem = "followSystem"
    case toggleArcPalette = "toggleArcPalette"
    case switchPrevious = "switchPrevious"
    case switchEraser = "switchEraser"
    case undo = "undo"
    case ignore = "ignore"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .followSystem: return "跟随 iPadOS 系统设置"
        case .toggleArcPalette: return "唤起/收起弧形工具盘"
        case .switchPrevious: return "在当前笔刷与上一次工具间切换"
        case .switchEraser: return "在当前工具与橡皮擦间切换"
        case .undo: return "撤销上一笔"
        case .ignore: return "不响应"
        }
    }
}

public struct PencilGesturePreferences: Codable, Hashable, Sendable {
    public var doubleTapAction: PencilShortcutAction
    public var squeezeAction: PencilShortcutAction
    public var enableHoverNibPreview: Bool
    public var enableTwoFingerUndoThreeFingerRedo: Bool

    public init(
        doubleTapAction: PencilShortcutAction = .followSystem,
        squeezeAction: PencilShortcutAction = .toggleArcPalette,
        enableHoverNibPreview: Bool = true,
        enableTwoFingerUndoThreeFingerRedo: Bool = true
    ) {
        self.doubleTapAction = doubleTapAction
        self.squeezeAction = squeezeAction
        self.enableHoverNibPreview = enableHoverNibPreview
        self.enableTwoFingerUndoThreeFingerRedo = enableTwoFingerUndoThreeFingerRedo
    }
}

/// 弧形工具盘圆盘上的 8 个功能槽位（每槽 45°，8 槽组成完美 360° 圆盘）。
/// 初始张角 180° 仅显露前 4 个核心书写工具；剩余 4 个隐藏于未展开半圆，
/// 仅当 Apple Pencil 悬浮触及当前弧盘边缘并沿圆周滑延时逐步显露。
public enum ArcPaletteSlotKind: String, CaseIterable, Identifiable, Sendable {
    case neutralPen = "neutralPen"
    case highlighter = "highlighter"
    case eraser = "eraser"
    case lasso = "lasso"
    case readSelect = "readSelect"
    case cycleInkColor = "cycleInkColor"
    case undo = "undo"
    case redo = "redo"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .neutralPen: return "中性笔"
        case .highlighter: return "荧光笔"
        case .eraser: return "橡皮"
        case .lasso: return "套索"
        case .readSelect: return "选词"
        case .cycleInkColor: return "换色"
        case .undo: return "撤销"
        case .redo: return "重做"
        }
    }

    public var iconName: String {
        switch self {
        case .neutralPen: return "pencil.tip"
        case .highlighter: return "highlighter"
        case .eraser: return "eraser.fill"
        case .lasso: return "lasso"
        case .readSelect: return "text.cursor"
        case .cycleInkColor: return "paintpalette.fill"
        case .undo: return "arrow.uturn.backward"
        case .redo: return "arrow.uturn.forward"
        }
    }
}

public struct ArcPaletteSlotDescriptor: Identifiable, Hashable, Sendable {
    public let index: Int
    public let kind: ArcPaletteSlotKind
    /// 相对圆心正右方(0°)顺时针角度（iPadOS 屏幕坐标系：-90° 为正上方）。
    public let baseAngleDegrees: CGFloat

    public var id: String { kind.id }
}

/// 还原苹果原版 PencilKit 挤捏弧盘几何比例与边缘悬浮伸长物理状态机。
/// 所有尺寸、角度与悬浮触发边界均为确定性纯数值模型，供界面渲染与单元测试共用。
public struct ArcPaletteStateMachine: Hashable, Sendable {
    /// 还原苹果原版挤压弧盘环带半径：内径 76pt（中央留白不遮挡笔尖书写区）、外径 138pt（环厚 62pt）。
    public static let innerRadius: CGFloat = 76.0
    public static let outerRadius: CGFloat = 138.0
    public static var midRadius: CGFloat { (innerRadius + outerRadius) * 0.5 }
    public static var ringThickness: CGFloat { outerRadius - innerRadius }

    /// 8 等分完美圆盘（45°/槽）与初始 180°（前 4 槽可见）角度范围。
    public static let slotAngularStepDegrees: CGFloat = 45.0
    public static let initialVisibleCount: Int = 4
    public static let initialStartDegrees: CGFloat = -180.0
    public static let initialEndDegrees: CGFloat = 0.0

    public static let allSlots: [ArcPaletteSlotDescriptor] = ArcPaletteSlotKind.allCases.enumerated().map { idx, kind in
        ArcPaletteSlotDescriptor(
            index: idx,
            kind: kind,
            baseAngleDegrees: -157.5 + CGFloat(idx) * slotAngularStepDegrees
        )
    }

    public enum ExtensionSide: Sendable {
        case trailingClockwise
        case leadingCounterClockwise
    }

    public private(set) var isPresented: Bool = false
    public private(set) var anchorCenter: CGPoint = CGPoint(x: 512, y: 500)
    /// 顺时针越过 0° 的延展角（0°...180°）
    public private(set) var trailingExtensionDegrees: CGFloat = 0
    /// 逆时针越过 -180° 的延展角（0°...180°）
    public private(set) var leadingExtensionDegrees: CGFloat = 0
    public private(set) var hoveredSlotIndex: Int?
    public private(set) var activeEdgeSide: ExtensionSide?
    public private(set) var isHoveringEdgeZone: Bool = false

    public init() {}

    /// 当前弧盘起始角（向逆时针扩展时减小，最小可到 -360°）。
    public var currentStartDegrees: CGFloat {
        Self.initialStartDegrees - leadingExtensionDegrees
    }

    /// 当前弧盘结束角（向顺时针扩展时增大，最大可到 +180°）。
    public var currentEndDegrees: CGFloat {
        Self.initialEndDegrees + trailingExtensionDegrees
    }

    /// 当前可见总张角（180° -> 360°）。
    public var totalSpanDegrees: CGFloat {
        min(360.0, 180.0 + leadingExtensionDegrees + trailingExtensionDegrees)
    }

    public var isFullCircleCompleted: Bool {
        totalSpanDegrees >= 358.0
    }

    public mutating func open(at rawPoint: CGPoint, within containerBounds: CGRect) {
        anchorCenter = Self.clampedAnchorCenter(for: rawPoint, within: containerBounds)
        trailingExtensionDegrees = 0
        leadingExtensionDegrees = 0
        hoveredSlotIndex = nil
        activeEdgeSide = nil
        isHoveringEdgeZone = false
        isPresented = true
    }

    public mutating func close() {
        isPresented = false
        trailingExtensionDegrees = 0
        leadingExtensionDegrees = 0
        hoveredSlotIndex = nil
        activeEdgeSide = nil
        isHoveringEdgeZone = false
    }

    /// 检查给定编号工具是否已被延展出的弧盘囊括可见。
    public func isSlotRevealed(_ index: Int) -> Bool {
        guard index >= 0 && index < Self.allSlots.count else { return false }
        if index < Self.initialVisibleCount {
            return true
        }
        let slotAngle = Self.allSlots[index].baseAngleDegrees // +22.5, +67.5, +112.5, +157.5
        // 顺时针越过 0° 进入 [0, +180]
        if slotAngle <= currentEndDegrees {
            return true
        }
        // 逆时针越过 -180° 进入 [-360, -180]
        let ccwEquivalent = slotAngle - 360.0
        if ccwEquivalent >= currentStartDegrees {
            return true
        }
        return false
    }

    public var revealedSlotIndices: [Int] {
        Self.allSlots.indices.filter { isSlotRevealed($0) }
    }

    /// 根据当前 Pencil 悬浮坐标更新高亮槽位及边缘伸长。
    /// 关键规则：只有当悬浮位置位于当前弧盘两端边缘检测区内并向外围滑延时，弧盘才逐步伸长并显现下一个工具；
    /// 悬浮在中心空白或初始 4 个工具中部时，不会提前展开隐藏工具。
    /// - Returns: 本次是否新解锁了一个之前隐藏的工具槽位（可用于触发触觉反馈）。
    @discardableResult
    public mutating func updatePencilHover(at point: CGPoint, isPencilHover: Bool) -> Bool {
        guard isPresented else { return false }
        let beforeCount = revealedSlotIndices.count

        let dx = point.x - anchorCenter.x
        let dy = point.y - anchorCenter.y
        let distance = hypot(dx, dy)

        // 离开面板安全半径（或中心空白区过远）时保留已伸出状态但取消高亮和边缘激活
        let radialInBand = (distance >= Self.innerRadius - 18.0) && (distance <= Self.outerRadius + 30.0)
        guard radialInBand else {
            hoveredSlotIndex = nil
            isHoveringEdgeZone = false
            activeEdgeSide = nil
            return false
        }

        let rawAngle = atan2(dy, dx) * 180.0 / .pi // [-180, +180]

        if isPencilHover && !isFullCircleCompleted {
            updateEdgeExtension(rawAngle: rawAngle)
        } else {
            isHoveringEdgeZone = false
            activeEdgeSide = nil
        }

        hoveredSlotIndex = slotIndex(atPolarAngle: rawAngle, radialDistance: distance)
        let afterCount = revealedSlotIndices.count
        return afterCount > beforeCount
    }

    /// 根据点击/落笔坐标命中已显露的工具槽位（隐藏槽位绝不可误触发）。
    public func hitTestRevealedSlot(at point: CGPoint) -> ArcPaletteSlotDescriptor? {
        guard isPresented else { return nil }
        let dx = point.x - anchorCenter.x
        let dy = point.y - anchorCenter.y
        let distance = hypot(dx, dy)
        guard distance >= Self.innerRadius - 12.0 && distance <= Self.outerRadius + 16.0 else {
            return nil
        }
        let rawAngle = atan2(dy, dx) * 180.0 / .pi
        guard let idx = slotIndex(atPolarAngle: rawAngle, radialDistance: distance) else {
            return nil
        }
        return Self.allSlots[idx]
    }

    /// 在容器范围外安全留白，保证 360° 完整圆盘展开后也不会裁切出屏幕边缘。
    public static func clampedAnchorCenter(for rawPoint: CGPoint, within bounds: CGRect) -> CGPoint {
        guard bounds.width > outerRadius * 2 + 24, bounds.height > outerRadius * 2 + 24 else {
            return CGPoint(x: bounds.midX, y: bounds.midY)
        }
        let pad = outerRadius + 16.0
        let x = min(max(rawPoint.x, bounds.minX + pad), bounds.maxX - pad)
        let y = min(max(rawPoint.y, bounds.minY + pad), bounds.maxY - pad)
        return CGPoint(x: x, y: y)
    }

    private mutating func updateEdgeExtension(rawAngle: CGFloat) {
        // 严格限定在当前弧盘末端帽区（±14°），保证悬浮第 1/4 个工具图标中心（±22.5°）时绝不误触发伸长
        let edgeActivationTolerance: CGFloat = 14.0
        let edgeLeadPreview: CGFloat = 12.0

        let endEdgeAngle = normalizeSignedAngle(currentEndDegrees)
        let cwDeltaFromEnd = normalizeSignedAngle(rawAngle - endEdgeAngle)
        let cwProgress = Self.normalizePositiveCW(rawAngle) // 0°...360° starting clockwise from 0°

        let startEdgeAngle = normalizeSignedAngle(currentStartDegrees)
        let ccwDeltaFromStart = normalizeSignedAngle(startEdgeAngle - rawAngle)
        let ccwProgress = (180.0 - rawAngle).truncatingRemainder(dividingBy: 360.0)
        let normalizedCCW = ccwProgress < 0 ? ccwProgress + 360.0 : ccwProgress

        let maxTrailingAvailable = 180.0 - leadingExtensionDegrees
        let maxLeadingAvailable = 180.0 - trailingExtensionDegrees

        if activeEdgeSide == nil {
            if abs(cwDeltaFromEnd) <= edgeActivationTolerance && maxTrailingAvailable > 1.0 {
                activeEdgeSide = .trailingClockwise
            } else if abs(ccwDeltaFromStart) <= edgeActivationTolerance && maxLeadingAvailable > 1.0 {
                activeEdgeSide = .leadingCounterClockwise
            }
        }

        switch activeEdgeSide {
        case .trailingClockwise:
            let inTrailingFollowZone = abs(cwDeltaFromEnd) <= edgeActivationTolerance
                || (cwProgress > 0 && cwProgress <= min(maxTrailingAvailable + 22.0, trailingExtensionDegrees + 95.0))
            if inTrailingFollowZone {
                isHoveringEdgeZone = true
                let desired: CGFloat
                if rawAngle >= -edgeActivationTolerance && rawAngle <= 180.0 {
                    let forwardAngle = max(0.0, rawAngle)
                    desired = min(maxTrailingAvailable, max(trailingExtensionDegrees, forwardAngle + edgeLeadPreview))
                } else {
                    desired = min(maxTrailingAvailable, max(trailingExtensionDegrees, edgeLeadPreview))
                }
                trailingExtensionDegrees = desired
            } else {
                isHoveringEdgeZone = false
                activeEdgeSide = nil
            }

        case .leadingCounterClockwise:
            let inLeadingFollowZone = abs(ccwDeltaFromStart) <= edgeActivationTolerance
                || (normalizedCCW > 0 && normalizedCCW <= min(maxLeadingAvailable + 22.0, leadingExtensionDegrees + 95.0) && rawAngle >= 0)
            if inLeadingFollowZone {
                isHoveringEdgeZone = true
                let forwardCCW = Self.ccwSweepPastLeftEdge(rawAngle: rawAngle, tolerance: edgeActivationTolerance)
                let desired = min(maxLeadingAvailable, max(leadingExtensionDegrees, forwardCCW + edgeLeadPreview))
                leadingExtensionDegrees = desired
            } else {
                isHoveringEdgeZone = false
                activeEdgeSide = nil
            }

        case nil:
            isHoveringEdgeZone = false
        }
    }

    private func slotIndex(atPolarAngle rawAngle: CGFloat, radialDistance: CGFloat) -> Int? {
        guard radialDistance >= Self.innerRadius - 12.0 && radialDistance <= Self.outerRadius + 16.0 else {
            return nil
        }
        var bestIdx: Int?
        var bestDelta: CGFloat = 24.0
        for idx in revealedSlotIndices {
            let slotAngle = Self.allSlots[idx].baseAngleDegrees
            let delta = abs(normalizeSignedAngle(rawAngle - slotAngle))
            if delta < bestDelta {
                bestDelta = delta
                bestIdx = idx
            }
        }
        return bestIdx
    }

    private func normalizeSignedAngle(_ angle: CGFloat) -> CGFloat {
        var a = angle.truncatingRemainder(dividingBy: 360.0)
        if a > 180.0 { a -= 360.0 }
        if a < -180.0 { a += 360.0 }
        return a
    }

    private static func normalizePositiveCW(_ rawAngle: CGFloat) -> CGFloat {
        rawAngle >= 0 ? rawAngle : (360.0 + rawAngle)
    }

    private static func ccwSweepPastLeftEdge(rawAngle: CGFloat, tolerance: CGFloat) -> CGFloat {
        _ = tolerance
        return rawAngle >= 0 ? (180.0 - rawAngle) : 0.0
    }
}
