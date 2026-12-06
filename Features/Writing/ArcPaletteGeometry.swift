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
/// 面向持笔手势方向（右下方留白开口），初始 180° 弧弯包裹左上方至右上方（仅显露 4 个核心工具），
/// 剩余 4 个隐藏于右下半圆；仅当 Apple Pencil 悬浮触碰初始弧盘边缘并沿圆周延展扫掠时逐一显现。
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
        case .neutralPen: return "书写笔"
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
        case .eraser: return "eraser"
        case .lasso: return "lasso"
        case .readSelect: return "text.cursor"
        case .cycleInkColor: return "paintpalette"
        case .undo: return "arrow.uturn.backward"
        case .redo: return "arrow.uturn.forward"
        }
    }
}

public struct ArcPaletteSlotDescriptor: Identifiable, Hashable, Sendable {
    public let index: Int
    public let kind: ArcPaletteSlotKind
    /// 相对圆心正右方(0°)顺时针角度（范围覆盖 [-215°, +145°]，按 45°/槽 组成 360° 完整圆盘）。
    public let baseAngleDegrees: CGFloat

    public var id: String { kind.id }
}

/// 还原苹果原版 PencilKit 挤捏弧盘几何比例 + 视频级「悬浮独立圆盘、边缘悬浮渐进伸长、离场弹性回缩」状态机。
/// 所有角度以「正左下方 (-215° / 8点钟)」经「正上方 (-90° / 12点钟)」到「正右上方 (-35° / 2点钟)」为初始 180° 弧，
/// 将右下角 (2~8点钟之间) 天然留给右手持笔手腕，避免手掌和笔杆遮挡任何图标。
public struct ArcPaletteStateMachine: Hashable, Sendable {
    /// 苹果原版比例：内留白半径 70pt，外圈包络 128pt，环道中心半径 99pt，浮动圆形按键直径 42pt。
    public static let innerRadius: CGFloat = 70.0
    public static let outerRadius: CGFloat = 128.0
    public static var midRadius: CGFloat { (innerRadius + outerRadius) * 0.5 } // 99.0pt
    public static var ringThickness: CGFloat { outerRadius - innerRadius }    // 58.0pt
    public static let discDiameter: CGFloat = 42.0

    /// 8 等分完美圆盘（45°/槽）与初始 180°（前 4 槽可见）角度范围。
    public static let slotAngularStepDegrees: CGFloat = 45.0
    public static let initialVisibleCount: Int = 4
    public static let initialStartDegrees: CGFloat = -215.0 // 8 点钟方向（面向右下留白的左底缘）
    public static let initialEndDegrees: CGFloat = -35.0    // 2 点钟方向（面向右下留白的右上缘）

    /// 8 个工具槽位角度：
    /// - 初始可见 (前4槽): -192.5°, -147.5°, -102.5°, -57.5°（精准落于 [-215°, -35°] 内）
    /// - 初始隐藏 (后4槽): -12.5°, +32.5°, +77.5°, +122.5°（补齐 [-35°, +145°]，与 -192.5° 相差整 360°）
    public static let allSlots: [ArcPaletteSlotDescriptor] = ArcPaletteSlotKind.allCases.enumerated().map { idx, kind in
        ArcPaletteSlotDescriptor(
            index: idx,
            kind: kind,
            baseAngleDegrees: -192.5 + CGFloat(idx) * slotAngularStepDegrees
        )
    }

    public enum ExtensionSide: Sendable {
        case trailingClockwise
        case leadingCounterClockwise
    }

    public private(set) var isPresented: Bool = false
    public private(set) var anchorCenter: CGPoint = CGPoint(x: 512, y: 500)
    /// 顺时针越过 -35° 的延展角（0°...180°）
    public private(set) var trailingExtensionDegrees: CGFloat = 0
    /// 逆时针越过 -215° 的延展角（0°...180°）
    public private(set) var leadingExtensionDegrees: CGFloat = 0
    public private(set) var hoveredSlotIndex: Int?
    public private(set) var activeEdgeSide: ExtensionSide?
    public private(set) var isHoveringEdgeZone: Bool = false
    /// Pencil 相对圆心的实时指向角（用于在界面绘制类似视频的柔和笔影投射）
    public private(set) var pencilHoverVectorDegrees: CGFloat?

    public init() {}

    /// 当前弧盘起始角（向逆时针扩展时减小，最小可到 -395°）。
    public var currentStartDegrees: CGFloat {
        Self.initialStartDegrees - leadingExtensionDegrees
    }

    /// 当前弧盘结束角（向顺时针扩展时增大，最大可到 +145°）。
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
        pencilHoverVectorDegrees = nil
        isPresented = true
    }

    public mutating func close() {
        isPresented = false
        trailingExtensionDegrees = 0
        leadingExtensionDegrees = 0
        hoveredSlotIndex = nil
        activeEdgeSide = nil
        isHoveringEdgeZone = false
        pencilHoverVectorDegrees = nil
    }

    /// 像视频一样当 Pencil 悬浮离开外延区或离开弧盘时，轻柔回缩临时伸出的半圆翼回到初始 180°。
    public mutating func retractTemporaryWings() {
        trailingExtensionDegrees = 0
        leadingExtensionDegrees = 0
        hoveredSlotIndex = nil
        activeEdgeSide = nil
        isHoveringEdgeZone = false
        pencilHoverVectorDegrees = nil
    }

    /// 检查给定编号工具是否已被延展出的弧盘囊括可见。
    public func isSlotRevealed(_ index: Int) -> Bool {
        guard index >= 0 && index < Self.allSlots.count else { return false }
        if index < Self.initialVisibleCount {
            return true
        }
        let slotAngle = Self.allSlots[index].baseAngleDegrees // -12.5, +32.5, +77.5, +122.5
        // 顺时针越过 -35° 进入 (-35°, +145°]
        if slotAngle <= currentEndDegrees {
            return true
        }
        // 逆时针越过 -215° 进入 [-395°, -215°)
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
    /// - 初始态悬浮中间槽位（第 0~3 个按钮中部或圆心留白）绝不提前展开隐藏工具；
    /// - 当且仅当 Pencil 悬浮触碰左端 (-215°) 或右端 (-35°) 边缘激活区并向外扫掠时，弧盘渐进伸长并显现下一工具；
    /// - 一旦延展出新槽位且笔尖停留于已展出的槽位范围内，状态保持稳定方便用户点按选用。
    @discardableResult
    public mutating func updatePencilHover(at point: CGPoint, isPencilHover: Bool) -> Bool {
        guard isPresented else { return false }
        let beforeCount = revealedSlotIndices.count

        let dx = point.x - anchorCenter.x
        let dy = point.y - anchorCenter.y
        let distance = hypot(dx, dy)

        let rawAngle = atan2(dy, dx) * 180.0 / .pi // [-180, +180]
        pencilHoverVectorDegrees = isPencilHover ? rawAngle : nil

        let radialInBand = (distance >= Self.innerRadius - 22.0) && (distance <= Self.outerRadius + 34.0)
        guard radialInBand else {
            hoveredSlotIndex = nil
            isHoveringEdgeZone = false
            activeEdgeSide = nil
            return false
        }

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
        guard distance >= Self.innerRadius - 14.0 && distance <= Self.outerRadius + 18.0 else {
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
        let pad = outerRadius + 18.0
        let x = min(max(rawPoint.x, bounds.minX + pad), bounds.maxX - pad)
        let y = min(max(rawPoint.y, bounds.minY + pad), bounds.maxY - pad)
        return CGPoint(x: x, y: y)
    }

    private mutating func updateEdgeExtension(rawAngle: CGFloat) {
        // 严格限定在当前弧盘末端边缘区（±16°），保证悬浮第 0 个(-192.5°)或第 3 个(-57.5°)图标正中心（距离边缘 22.5°）时绝不误触发伸长
        let edgeActivationTolerance: CGFloat = 16.0
        let edgeLeadPreview: CGFloat = 14.0

        // 顺时针偏移：从初始上/右端 -35° 顺时针扫向 -35° + [0°..180°]
        let cwProgress = Self.positiveDelta(from: Self.initialEndDegrees, to: rawAngle)
        // 逆时针偏移：从初始下/左端 -215° (+145°) 逆时针扫向 +145° - [0°..180°]
        let ccwProgress = Self.positiveDelta(from: rawAngle, to: Self.initialStartDegrees)

        let cwEndEdgeAngle = normalizeSignedAngle(currentEndDegrees)
        let cwDeltaFromEnd = normalizeSignedAngle(rawAngle - cwEndEdgeAngle)

        let ccwStartEdgeAngle = normalizeSignedAngle(currentStartDegrees)
        let ccwDeltaFromStart = normalizeSignedAngle(ccwStartEdgeAngle - rawAngle)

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
            // 允许沿顺时针持续跟随 (+100° 前瞻窗口)，进入反向扇区之前保持激活
            let inTrailingFollowZone = abs(cwDeltaFromEnd) <= edgeActivationTolerance
                || (cwProgress > 0 && cwProgress <= min(maxTrailingAvailable + 24.0, trailingExtensionDegrees + 100.0))
            if inTrailingFollowZone {
                isHoveringEdgeZone = true
                let effectiveSweep = cwProgress <= maxTrailingAvailable + 24.0 ? cwProgress : 0.0
                let desired = min(maxTrailingAvailable, max(trailingExtensionDegrees, effectiveSweep + edgeLeadPreview))
                trailingExtensionDegrees = desired
            } else {
                isHoveringEdgeZone = false
                activeEdgeSide = nil
            }

        case .leadingCounterClockwise:
            let inLeadingFollowZone = abs(ccwDeltaFromStart) <= edgeActivationTolerance
                || (ccwProgress > 0 && ccwProgress <= min(maxLeadingAvailable + 24.0, leadingExtensionDegrees + 100.0))
            if inLeadingFollowZone {
                isHoveringEdgeZone = true
                let effectiveSweep = ccwProgress <= maxLeadingAvailable + 24.0 ? ccwProgress : 0.0
                let desired = min(maxLeadingAvailable, max(leadingExtensionDegrees, effectiveSweep + edgeLeadPreview))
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
        guard radialDistance >= Self.innerRadius - 14.0 && radialDistance <= Self.outerRadius + 18.0 else {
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

    /// 计算沿正顺时针方向从 `originDeg` 到 `targetDeg` 的非负角位移 `[0, 360)`。
    private static func positiveDelta(from originDeg: CGFloat, to targetDeg: CGFloat) -> CGFloat {
        var diff = (targetDeg - originDeg).truncatingRemainder(dividingBy: 360.0)
        if diff < 0 { diff += 360.0 }
        return diff
    }
}
