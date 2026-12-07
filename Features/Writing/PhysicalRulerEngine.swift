import CoreGraphics
import Foundation

/// 无限长物理直尺的上下贴边导轨枚举。
public enum RulerRailEdge: String, Equatable, Sendable {
    case top
    case bottom
}

/// Pencil 接近直尺边缘后的实时磁吸结果。
public struct RulerEdgeSnapResult: Equatable, Sendable {
    public let snappedPoint: CGPoint
    public let railEdge: RulerRailEdge
    public let perpendicularDistance: CGFloat

    public init(snappedPoint: CGPoint, railEdge: RulerRailEdge, perpendicularDistance: CGFloat) {
        self.snappedPoint = snappedPoint
        self.railEdge = railEdge
        self.perpendicularDistance = perpendicularDistance
    }
}

/// 自研物理光学折射直尺几何与交互状态（屏幕坐标系下的无限延展双导轨直尺）。
public struct PhysicalRulerState: Equatable, Sendable {
    public var isVisible: Bool
    public var center: CGPoint
    public var angleRadians: CGFloat
    public var rulerThickness: CGFloat
    public var snapDistance: CGFloat
    public var isInteractingTwoFingers: Bool
    public var twoFingerMidpoint: CGPoint?

    public init(
        isVisible: Bool = false,
        center: CGPoint = CGPoint(x: 520, y: 420),
        angleRadians: CGFloat = 0,
        rulerThickness: CGFloat = 78,
        snapDistance: CGFloat = 26,
        isInteractingTwoFingers: Bool = false,
        twoFingerMidpoint: CGPoint? = nil
    ) {
        self.isVisible = isVisible
        self.center = center
        self.angleRadians = angleRadians
        self.rulerThickness = rulerThickness
        self.snapDistance = snapDistance
        self.isInteractingTwoFingers = isInteractingTwoFingers
        self.twoFingerMidpoint = twoFingerMidpoint
    }

    /// 沿尺身延伸方向的单位向量。
    public var tangentVector: CGPoint {
        CGPoint(x: cos(angleRadians), y: sin(angleRadians))
    }

    /// 垂直尺身上下法向单位向量（UIKit Y 向下坐标系下，angle=0 时 top 为 -Y，bottom 为 +Y）。
    public var normalVector: CGPoint {
        CGPoint(x: -sin(angleRadians), y: cos(angleRadians))
    }

    /// 以直观角度文本展示（0°~180° / -180°~180° 规范化，含正负号或标准象限读数）。
    public var formattedAngleText: String {
        var deg = angleRadians * 180.0 / .pi
        deg = deg.truncatingRemainder(dividingBy: 360.0)
        if deg > 180.0 { deg -= 360.0 }
        if deg <= -180.0 { deg += 360.0 }
        let rounded = Int((deg * 10.0).rounded())
        if abs(rounded) <= 1 {
            return "0°"
        }
        if rounded % 10 == 0 {
            return "\(rounded / 10)°"
        }
        return String(format: "%.1f°", Double(rounded) / 10.0)
    }

    /// 旋转磁吸阻力：接近 45° 倍数角（0° / ±45° / ±90° / ±135° / 180°）时轻微回弹吸附。
    public static func snappedAngleWithDetent(
        _ rawRadians: CGFloat,
        detentStepDegrees: CGFloat = 45,
        thresholdDegrees: CGFloat = 2.6
    ) -> CGFloat {
        let deg = rawRadians * 180.0 / .pi
        let nearestMultiple = (deg / detentStepDegrees).rounded() * detentStepDegrees
        if abs(deg - nearestMultiple) <= thresholdDegrees {
            return nearestMultiple * .pi / 180.0
        }
        return rawRadians
    }

    /// 计算在给定可视区域下无限延伸尺身边沿的起止端点（远超对角线长度以保证“无限长”观感）。
    public func infiniteRailEndpoints(inside bounds: CGRect, edge: RulerRailEdge) -> (start: CGPoint, end: CGPoint) {
        let halfSpan = hypot(bounds.width, bounds.height) * 1.45 + 320
        let sign: CGFloat = edge == .top ? -1.0 : 1.0
        let offset = CGPoint(
            x: normalVector.x * (rulerThickness * 0.5) * sign,
            y: normalVector.y * (rulerThickness * 0.5) * sign
        )
        let railOrigin = CGPoint(x: center.x + offset.x, y: center.y + offset.y)
        let t = tangentVector
        return (
            start: CGPoint(x: railOrigin.x - t.x * halfSpan, y: railOrigin.y - t.y * halfSpan),
            end: CGPoint(x: railOrigin.x + t.x * halfSpan, y: railOrigin.y + t.y * halfSpan)
        )
    }

    /// 判定触摸点是否落在物理直尺本体范围内（用于区分直尺拖拽与底图翻页/书写）。
    public func hitTestRulerBody(at point: CGPoint, padding: CGFloat = 14) -> Bool {
        guard isVisible else { return false }
        let dx = point.x - center.x
        let dy = point.y - center.y
        let n = normalVector
        let signedNormalDist = dx * n.x + dy * n.y
        return abs(signedNormalDist) <= (rulerThickness * 0.5 + padding)
    }

    /// 对 Pencil 采样点执行贴边磁吸：靠近上沿或下沿 `snapDistance` 内即投影附着直尺边缘（留出 2pt 笔尖外沿间隙避免遮字）。
    public func snapPencilPoint(
        _ point: CGPoint,
        lockedEdge: RulerRailEdge? = nil,
        nibClearance: CGFloat = 2.0
    ) -> RulerEdgeSnapResult? {
        guard isVisible else { return nil }
        let dx = point.x - center.x
        let dy = point.y - center.y
        let t = tangentVector
        let n = normalVector

        let along = dx * t.x + dy * t.y
        let signedNormal = dx * n.x + dy * n.y

        let halfHeight = rulerThickness * 0.5
        let distToTop = abs(signedNormal - (-halfHeight))
        let distToBottom = abs(signedNormal - halfHeight)

        let chosenEdge: RulerRailEdge
        let dist: CGFloat
        if let lockedEdge {
            chosenEdge = lockedEdge
            dist = lockedEdge == .top ? distToTop : distToBottom
            guard dist <= snapDistance * 1.85 else { return nil }
        } else {
            if distToTop <= distToBottom {
                chosenEdge = .top
                dist = distToTop
            } else {
                chosenEdge = .bottom
                dist = distToBottom
            }
            guard dist <= snapDistance else { return nil }
        }

        let targetNormal: CGFloat = (chosenEdge == .top)
            ? (-halfHeight - nibClearance)
            : (halfHeight + nibClearance)
        let snapped = CGPoint(
            x: center.x + along * t.x + targetNormal * n.x,
            y: center.y + along * t.y + targetNormal * n.y
        )
        return RulerEdgeSnapResult(snappedPoint: snapped, railEdge: chosenEdge, perpendicularDistance: dist)
    }
}
