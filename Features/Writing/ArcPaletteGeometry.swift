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

/// 内圈 9 槽主力书写与批注工具（按视频几何测量 `R_inner = 90pt`，每槽精准步进 `27°`）：
/// - 初始居中显露 `[2, 3, 4, 5]`（中性笔、荧光笔、墨迹调色、套索，覆盖 `[-198°, -90°]`）；
/// - 笔尖顺时针沿上沿 `-90°` 扫掠，渐次展开 `[6, 7, 8]`（几何规整、石墨铅笔、橡皮）；
/// - 笔尖逆时针沿下沿 `-198°` 扫掠，渐次展开 `[1, 0]`（书法毛笔、墨玉钢笔）。
public enum ArcPaletteSlotKind: String, CaseIterable, Identifiable, Sendable {
    case fountainPen = "fountainPen"
    case brushPen = "brushPen"
    case neutralPen = "neutralPen"
    case highlighter = "highlighter"
    case inkColor = "inkColor"
    case lasso = "lasso"
    case geometryAssist = "geometryAssist"
    case precisionTarget = "precisionTarget"
    case eraser = "eraser"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .fountainPen: return "钢笔"
        case .brushPen: return "毛笔"
        case .neutralPen: return "中性笔"
        case .highlighter: return "荧光笔"
        case .inkColor: return "换色"
        case .lasso: return "套索"
        case .geometryAssist: return "规整"
        case .precisionTarget: return "铅笔"
        case .eraser: return "橡皮"
        }
    }
}

/// 外圈左上方 6 枚固定通用功能翼（与内圈共圆心 `R_outer = 146pt`，每槽精准步进 `16°`）：
/// 撤销 `↺`、重做 `↻`、物理光学直尺 `📏`、阅读选词 `字|I`、截屏遮盖制卡 `⛶`、笔迹调参 `☰`。
public enum ArcPaletteOuterSlotKind: String, CaseIterable, Identifiable, Sendable {
    case undo = "undo"
    case redo = "redo"
    case rulerToggle = "rulerToggle"
    case readSelect = "readSelect"
    case occlusionCapture = "occlusionCapture"
    case paletteTune = "paletteTune"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .undo: return "撤销"
        case .redo: return "重做"
        case .rulerToggle: return "物理直尺"
        case .readSelect: return "选词阅读"
        case .occlusionCapture: return "遮盖制卡"
        case .paletteTune: return "墨色线宽"
        }
    }
}

public struct ArcPaletteSlotDescriptor: Identifiable, Hashable, Sendable {
    public let index: Int
    public let kind: ArcPaletteSlotKind
    /// 相对圆心正右方 (0°) 顺时针角度：范围 `-238.5° ... -22.5°`（等距 `27°` 步进）。
    public let baseAngleDegrees: CGFloat

    public var id: String { kind.id }
}

public struct ArcPaletteOuterSlotDescriptor: Identifiable, Hashable, Sendable {
    public let index: Int
    public let kind: ArcPaletteOuterSlotKind
    /// 外圈左上方固定角度：`-178°, -161°, -144°, -127°, -110°`（等距 `17°` 步进）。
    public let baseAngleDegrees: CGFloat

    public var id: String { kind.id }
}

/// 同心双弧工具盘状态机（精准对齐视频双环几何与双端悬浮伸展动效，零阴影渲染）。
public struct ArcPaletteStateMachine: Hashable, Sendable {
    /// 按视频 1040×720 实测像素同心双环比例：
    /// - 内圈圆心半径 `90pt`，槽间距 `27°`（弦长 `42.0pt`，38pt 圆片留白 `4.0pt`）
    /// - 外圈圆心半径 `146pt`，槽间距 `17°`（弦长 `43.1pt`，与内圈保持 `18pt` 清晰径向呼吸距）
    public static let innerRadius: CGFloat = 90.0
    public static let outerRadius: CGFloat = 146.0
    public static var midRadius: CGFloat { innerRadius }
    public static let discDiameter: CGFloat = 38.0

    public static let slotAngularStepDegrees: CGFloat = 27.0
    public static let initialVisibleIndices: [Int] = [2, 3, 4, 5]
    public static let initialStartDegrees: CGFloat = -198.0
    public static let initialEndDegrees: CGFloat = -90.0
    public static let maxTrailingExtension: CGFloat = 81.0 // -90° -> -9°（展开索引 6, 7, 8）
    public static let maxLeadingExtension: CGFloat = 54.0  // -198° -> -252°（展开索引 1, 0）

    /// 内圈 9 个有序工具槽（逆时针底端 `+121.5°/-238.5°` 至顺时针右端 `-22.5°`）
    public static let allSlots: [ArcPaletteSlotDescriptor] = ArcPaletteSlotKind.allCases.enumerated().map { idx, kind in
        ArcPaletteSlotDescriptor(
            index: idx,
            kind: kind,
            baseAngleDegrees: -238.5 + CGFloat(idx) * slotAngularStepDegrees
        )
    }

    /// 外圈左上 6 个常驻辅助功能键（步进 16°，覆盖 -184° ... -104°，弦距 40.7pt 清晰不重叠）
    public static let outerSlots: [ArcPaletteOuterSlotDescriptor] = ArcPaletteOuterSlotKind.allCases.enumerated().map { idx, kind in
        ArcPaletteOuterSlotDescriptor(
            index: idx,
            kind: kind,
            baseAngleDegrees: -184.0 + CGFloat(idx) * 16.0
        )
    }

    public enum ExtensionSide: Sendable {
        case trailingClockwise
        case leadingCounterClockwise
    }

    public private(set) var isPresented: Bool = false
    public private(set) var anchorCenter: CGPoint = CGPoint(x: 512, y: 500)
    /// 顺时针越过 -90° 的延展角 (`0...81°`)
    public private(set) var trailingExtensionDegrees: CGFloat = 0
    /// 逆时针越过 -198° 的延展角 (`0...54°`)
    public private(set) var leadingExtensionDegrees: CGFloat = 0
    public private(set) var hoveredSlotIndex: Int?
    public private(set) var hoveredOuterSlotIndex: Int?
    public private(set) var activeEdgeSide: ExtensionSide?
    public private(set) var isHoveringEdgeZone: Bool = false

    public init() {}

    public var currentStartDegrees: CGFloat {
        Self.initialStartDegrees - leadingExtensionDegrees
    }

    public var currentEndDegrees: CGFloat {
        Self.initialEndDegrees + trailingExtensionDegrees
    }

    public var totalSpanDegrees: CGFloat {
        currentEndDegrees - currentStartDegrees
    }

    public var isFullCircleCompleted: Bool {
        trailingExtensionDegrees >= Self.maxTrailingExtension - 2.0
            && leadingExtensionDegrees >= Self.maxLeadingExtension - 2.0
    }

    public var hasExtendedWings: Bool {
        trailingExtensionDegrees > 1.0 || leadingExtensionDegrees > 1.0
    }

    public var isHoveringExtendedWing: Bool {
        if isHoveringEdgeZone { return true }
        guard let hoveredSlotIndex else { return false }
        return !Self.initialVisibleIndices.contains(hoveredSlotIndex)
    }

    public mutating func open(at rawPoint: CGPoint, within containerBounds: CGRect) {
        anchorCenter = Self.clampedAnchorCenter(for: rawPoint, within: containerBounds)
        trailingExtensionDegrees = 0
        leadingExtensionDegrees = 0
        hoveredSlotIndex = nil
        hoveredOuterSlotIndex = nil
        activeEdgeSide = nil
        isHoveringEdgeZone = false
        isPresented = true
    }

    public mutating func close() {
        isPresented = false
        trailingExtensionDegrees = 0
        leadingExtensionDegrees = 0
        hoveredSlotIndex = nil
        hoveredOuterSlotIndex = nil
        activeEdgeSide = nil
        isHoveringEdgeZone = false
    }

    public mutating func retractTemporaryWings() {
        trailingExtensionDegrees = 0
        leadingExtensionDegrees = 0
        hoveredSlotIndex = nil
        hoveredOuterSlotIndex = nil
        activeEdgeSide = nil
        isHoveringEdgeZone = false
    }

    public func isSlotRevealed(_ index: Int) -> Bool {
        guard Self.allSlots.indices.contains(index) else { return false }
        if Self.initialVisibleIndices.contains(index) {
            return true
        }
        let angle = Self.allSlots[index].baseAngleDegrees // [-238.5 ... -22.5]
        return angle >= currentStartDegrees && angle <= currentEndDegrees
    }

    public var revealedSlotIndices: [Int] {
        Self.allSlots.indices.filter { isSlotRevealed($0) }
    }

    /// 触控/悬浮更新：
    /// - 在外圈径向带 `[outerRadius - 22, outerRadius + 24]` 内高亮外圈辅助按钮；
    /// - 在内圈径向带 `[innerRadius - 22, innerRadius + 24]` 内：未触碰边缘时仅高亮已显露图标；
    /// - 当且仅当 Apple Pencil 触碰 `-90°` 右缘或 `-198°` 下缘并向外沿圆周扫掠时，渐次延展显露对应侧翼工具。
    @discardableResult
    public mutating func updatePencilHover(at point: CGPoint, isPencilHover: Bool) -> Bool {
        guard isPresented else { return false }
        let beforeCount = revealedSlotIndices.count

        let dx = point.x - anchorCenter.x
        let dy = point.y - anchorCenter.y
        let distance = hypot(dx, dy)
        let rawAngle = atan2(dy, dx) * 180.0 / .pi

        let inOuterBand = distance >= Self.outerRadius - 22.0 && distance <= Self.outerRadius + 24.0
        let inInnerBand = distance >= Self.innerRadius - 22.0 && distance <= Self.innerRadius + 24.0

        if inOuterBand {
            hoveredOuterSlotIndex = outerSlotIndex(atPolarAngle: rawAngle, radialDistance: distance)
            hoveredSlotIndex = nil
            isHoveringEdgeZone = false
            activeEdgeSide = nil
            return false
        }

        hoveredOuterSlotIndex = nil
        guard inInnerBand else {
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

    public func hitTestRevealedSlot(at point: CGPoint) -> ArcPaletteSlotDescriptor? {
        guard isPresented else { return nil }
        let dx = point.x - anchorCenter.x
        let dy = point.y - anchorCenter.y
        let distance = hypot(dx, dy)
        let rawAngle = atan2(dy, dx) * 180.0 / .pi
        guard let idx = slotIndex(atPolarAngle: rawAngle, radialDistance: distance) else { return nil }
        return Self.allSlots[idx]
    }

    public func hitTestOuterSlot(at point: CGPoint) -> ArcPaletteOuterSlotDescriptor? {
        guard isPresented else { return nil }
        let dx = point.x - anchorCenter.x
        let dy = point.y - anchorCenter.y
        let distance = hypot(dx, dy)
        let rawAngle = atan2(dy, dx) * 180.0 / .pi
        guard let idx = outerSlotIndex(atPolarAngle: rawAngle, radialDistance: distance) else { return nil }
        return Self.outerSlots[idx]
    }

    public static func clampedAnchorCenter(for rawPoint: CGPoint, within bounds: CGRect) -> CGPoint {
        guard bounds.width > outerRadius * 2 + 40, bounds.height > outerRadius * 2 + 40 else {
            return CGPoint(x: bounds.midX, y: bounds.midY)
        }
        let pad = outerRadius + 28.0
        let x = min(max(rawPoint.x, bounds.minX + pad), bounds.maxX - pad)
        let y = min(max(rawPoint.y, bounds.minY + pad), bounds.maxY - pad)
        return CGPoint(x: x, y: y)
    }

    private mutating func updateEdgeExtension(rawAngle: CGFloat) {
        let edgeTolerance: CGFloat = 14.0
        let edgeLeadPreview: CGFloat = 8.0

        let cwEnd = normalizeSignedAngle(currentEndDegrees)
        let ccwStart = normalizeSignedAngle(currentStartDegrees)

        let cwProgress = Self.positiveDelta(from: Self.initialEndDegrees, to: rawAngle)
        let ccwProgress = Self.positiveDelta(from: rawAngle, to: Self.initialStartDegrees)

        let cwDeltaFromEnd = normalizeSignedAngle(rawAngle - cwEnd)
        let ccwDeltaFromStart = normalizeSignedAngle(ccwStart - rawAngle)

        if activeEdgeSide == nil {
            if abs(cwDeltaFromEnd) <= edgeTolerance && trailingExtensionDegrees < Self.maxTrailingExtension {
                activeEdgeSide = .trailingClockwise
            } else if abs(ccwDeltaFromStart) <= edgeTolerance && leadingExtensionDegrees < Self.maxLeadingExtension {
                activeEdgeSide = .leadingCounterClockwise
            }
        }

        switch activeEdgeSide {
        case .trailingClockwise:
            let inZone = abs(cwDeltaFromEnd) <= edgeTolerance
                || (cwProgress > 0 && cwProgress <= min(Self.maxTrailingExtension + 18.0, trailingExtensionDegrees + 60.0))
            if inZone {
                isHoveringEdgeZone = true
                let effective = cwProgress <= Self.maxTrailingExtension + 18.0 ? cwProgress : 0.0
                trailingExtensionDegrees = min(Self.maxTrailingExtension, max(trailingExtensionDegrees, effective + edgeLeadPreview))
                return
            } else {
                isHoveringEdgeZone = false
                activeEdgeSide = nil
            }

        case .leadingCounterClockwise:
            let inZone = abs(ccwDeltaFromStart) <= edgeTolerance
                || (ccwProgress > 0 && ccwProgress <= min(Self.maxLeadingExtension + 18.0, leadingExtensionDegrees + 60.0))
            if inZone {
                isHoveringEdgeZone = true
                let effective = ccwProgress <= Self.maxLeadingExtension + 18.0 ? ccwProgress : 0.0
                leadingExtensionDegrees = min(Self.maxLeadingExtension, max(leadingExtensionDegrees, effective + edgeLeadPreview))
                return
            } else {
                isHoveringEdgeZone = false
                activeEdgeSide = nil
            }

        case nil:
            isHoveringEdgeZone = false
        }

        // 若刚滑离另一侧边缘，即时重判当前是否进入相反侧边缘触发区
        if activeEdgeSide == nil {
            if abs(cwDeltaFromEnd) <= edgeTolerance && trailingExtensionDegrees < Self.maxTrailingExtension {
                activeEdgeSide = .trailingClockwise
                isHoveringEdgeZone = true
                trailingExtensionDegrees = min(Self.maxTrailingExtension, max(trailingExtensionDegrees, edgeLeadPreview))
            } else if abs(ccwDeltaFromStart) <= edgeTolerance && leadingExtensionDegrees < Self.maxLeadingExtension {
                activeEdgeSide = .leadingCounterClockwise
                isHoveringEdgeZone = true
                leadingExtensionDegrees = min(Self.maxLeadingExtension, max(leadingExtensionDegrees, edgeLeadPreview))
            }
        }
    }

    private func slotIndex(atPolarAngle rawAngle: CGFloat, radialDistance: CGFloat) -> Int? {
        guard radialDistance >= Self.innerRadius - 20.0 && radialDistance <= Self.innerRadius + 22.0 else {
            return nil
        }
        var bestIdx: Int?
        var bestDelta: CGFloat = 15.0
        for idx in revealedSlotIndices {
            let delta = abs(normalizeSignedAngle(rawAngle - Self.allSlots[idx].baseAngleDegrees))
            if delta < bestDelta {
                bestDelta = delta
                bestIdx = idx
            }
        }
        return bestIdx
    }

    private func outerSlotIndex(atPolarAngle rawAngle: CGFloat, radialDistance: CGFloat) -> Int? {
        guard radialDistance >= Self.outerRadius - 22.0 && radialDistance <= Self.outerRadius + 24.0 else {
            return nil
        }
        var bestIdx: Int?
        var bestDelta: CGFloat = 10.0
        for slot in Self.outerSlots {
            let delta = abs(normalizeSignedAngle(rawAngle - slot.baseAngleDegrees))
            if delta < bestDelta {
                bestDelta = delta
                bestIdx = slot.index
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

    private static func positiveDelta(from originDeg: CGFloat, to targetDeg: CGFloat) -> CGFloat {
        var diff = (targetDeg - originDeg).truncatingRemainder(dividingBy: 360.0)
        if diff < 0 { diff += 360.0 }
        return diff
    }
}
