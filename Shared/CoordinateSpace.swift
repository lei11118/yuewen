import CoreGraphics
import Foundation

/// 显式区分 PDF 原生页面坐标（72 DPI，原点在左下角）与 UIKit 视图坐标（原点在左上角），
/// 防止混用 CGPoint 导致缩放、滚动或旋转后的笔迹与高亮偏移。
public struct PDFPagePoint: Hashable, Codable, Sendable {
    public var x: CGFloat
    public var y: CGFloat

    public init(x: CGFloat, y: CGFloat) {
        self.x = x
        self.y = y
    }

    public init(_ cgPoint: CGPoint) {
        self.x = cgPoint.x
        self.y = cgPoint.y
    }

    public var cgPoint: CGPoint {
        CGPoint(x: x, y: y)
    }

    public func distance(to other: PDFPagePoint) -> CGFloat {
        hypot(x - other.x, y - other.y)
    }
}

public struct PDFPageRect: Hashable, Codable, Sendable {
    public var x: CGFloat
    public var y: CGFloat
    public var width: CGFloat
    public var height: CGFloat

    public init(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public init(_ cgRect: CGRect) {
        let standardized = cgRect.standardized
        self.x = standardized.origin.x
        self.y = standardized.origin.y
        self.width = standardized.size.width
        self.height = standardized.size.height
    }

    public var cgRect: CGRect {
        CGRect(x: x, y: y, width: width, height: height)
    }

    public var area: CGFloat {
        max(0, width) * max(0, height)
    }
}

/// 视图局部坐标（原点在左上角，单位为 UIKit Point）。
public struct OverlayViewPoint: Hashable, Sendable {
    public var x: CGFloat
    public var y: CGFloat

    public init(x: CGFloat, y: CGFloat) {
        self.x = x
        self.y = y
    }

    public init(_ cgPoint: CGPoint) {
        self.x = cgPoint.x
        self.y = cgPoint.y
    }

    public var cgPoint: CGPoint {
        CGPoint(x: x, y: y)
    }
}

/// 在单页 PDF 页面坐标与页面 Overlay UIView 局部坐标之间进行无歧义转换。
public struct PageCoordinateTransform: Sendable {
    public let pageMediaBounds: CGRect
    public let overlayBounds: CGRect

    public init(pageMediaBounds: CGRect, overlayBounds: CGRect) {
        self.pageMediaBounds = pageMediaBounds
        self.overlayBounds = overlayBounds
    }

    public func toPagePoint(_ viewPoint: OverlayViewPoint) -> PDFPagePoint {
        guard overlayBounds.width > 0, overlayBounds.height > 0 else {
            return PDFPagePoint(x: viewPoint.x, y: viewPoint.y)
        }
        let nx = (viewPoint.x - overlayBounds.minX) / overlayBounds.width
        let nyFromTop = (viewPoint.y - overlayBounds.minY) / overlayBounds.height
        let px = pageMediaBounds.minX + nx * pageMediaBounds.width
        let py = pageMediaBounds.maxY - nyFromTop * pageMediaBounds.height
        return PDFPagePoint(x: px, y: py)
    }

    public func toOverlayPoint(_ pagePoint: PDFPagePoint) -> OverlayViewPoint {
        guard pageMediaBounds.width > 0, pageMediaBounds.height > 0 else {
            return OverlayViewPoint(x: pagePoint.x, y: pagePoint.y)
        }
        let nx = (pagePoint.x - pageMediaBounds.minX) / pageMediaBounds.width
        let nyFromBottom = (pagePoint.y - pageMediaBounds.minY) / pageMediaBounds.height
        let vx = overlayBounds.minX + nx * overlayBounds.width
        let vy = overlayBounds.maxY - nyFromBottom * overlayBounds.height
        return OverlayViewPoint(x: vx, y: vy)
    }

    public func toOverlayRect(_ pageRect: PDFPageRect) -> CGRect {
        let bl = toOverlayPoint(PDFPagePoint(x: pageRect.x, y: pageRect.y))
        let tr = toOverlayPoint(PDFPagePoint(x: pageRect.x + pageRect.width, y: pageRect.y + pageRect.height))
        return CGRect(
            x: min(bl.x, tr.x),
            y: min(bl.y, tr.y),
            width: abs(tr.x - bl.x),
            height: abs(tr.y - bl.y)
        )
    }

    /// 将 Vision 归一化坐标（左下角为原点，0...1）转换到 PDF 页面原生坐标。
    public static func fromVisionNormalizedBox(_ box: CGRect, in pageBounds: CGRect) -> PDFPageRect {
        let rect = CGRect(
            x: pageBounds.minX + box.minX * pageBounds.width,
            y: pageBounds.minY + box.minY * pageBounds.height,
            width: box.width * pageBounds.width,
            height: box.height * pageBounds.height
        )
        return PDFPageRect(rect)
    }
}
