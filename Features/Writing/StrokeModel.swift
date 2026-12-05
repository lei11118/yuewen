import CoreGraphics
import Foundation
import StrokeShaderTypes
import simd

public enum StrokeBrushKind: String, Codable, CaseIterable, Sendable {
    case neutralPen = "neutralPen"
    case highlighter = "highlighter"

    public var displayName: String {
        switch self {
        case .neutralPen: return "中性笔 (L1)"
        case .highlighter: return "荧光笔 (L1)"
        }
    }
}

/// 持久化触点采样（严格不包含任何 predicted 预测点，符合第 11.4 节）。
public struct RawTouchSample: Hashable, Codable, Sendable {
    public var x: CGFloat
    public var y: CGFloat
    public var timestamp: TimeInterval
    public var force: CGFloat
    public var altitudeAngle: CGFloat
    public var azimuthAngle: CGFloat
    public var rollAngle: CGFloat
    public var estimationUpdateIndex: Int?

    public init(
        point: PDFPagePoint,
        timestamp: TimeInterval,
        force: CGFloat,
        altitudeAngle: CGFloat = .pi / 2,
        azimuthAngle: CGFloat = 0,
        rollAngle: CGFloat = 0,
        estimationUpdateIndex: Int? = nil
    ) {
        self.x = point.x
        self.y = point.y
        self.timestamp = timestamp
        self.force = force
        self.altitudeAngle = altitudeAngle
        self.azimuthAngle = azimuthAngle
        self.rollAngle = rollAngle
        self.estimationUpdateIndex = estimationUpdateIndex
    }

    public var pagePoint: PDFPagePoint {
        PDFPagePoint(x: x, y: y)
    }
}

/// 临时预测触点结构（特意不实现 Codable，仅用于前端即时预览渲染，下一帧丢弃）。
public struct TransientPredictedSample: Sendable {
    public let point: PDFPagePoint
    public let force: CGFloat

    public init(point: PDFPagePoint, force: CGFloat) {
        self.point = point
        self.force = force
    }
}

public struct StrokeRecord: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    public let pageIndex: Int
    public let brush: StrokeBrushKind
    public let brushVersion: Int
    public let baseWidth: CGFloat
    public let hexColor: String
    public let alpha: CGFloat
    public var samples: [RawTouchSample]
    public var translationOffset: PDFPagePoint

    public init(
        id: UUID = UUID(),
        pageIndex: Int,
        brush: StrokeBrushKind,
        brushVersion: Int = 1,
        baseWidth: CGFloat,
        hexColor: String,
        alpha: CGFloat,
        samples: [RawTouchSample],
        translationOffset: PDFPagePoint = PDFPagePoint(x: 0, y: 0)
    ) {
        self.id = id
        self.pageIndex = pageIndex
        self.brush = brush
        self.brushVersion = brushVersion
        self.baseWidth = baseWidth
        self.hexColor = hexColor
        self.alpha = alpha
        self.samples = samples
        self.translationOffset = translationOffset
    }

    public func translatedPoint(for sample: RawTouchSample) -> PDFPagePoint {
        PDFPagePoint(x: sample.x + translationOffset.x, y: sample.y + translationOffset.y)
    }

    public var boundingRect: PDFPageRect {
        guard let first = samples.first else {
            return PDFPageRect(x: 0, y: 0, width: 0, height: 0)
        }
        var minX = first.x + translationOffset.x
        var maxX = minX
        var minY = first.y + translationOffset.y
        var maxY = minY
        for s in samples {
            let px = s.x + translationOffset.x
            let py = s.y + translationOffset.y
            minX = min(minX, px)
            maxX = max(maxX, px)
            minY = min(minY, py)
            maxY = max(maxY, py)
        }
        let pad = max(4.0, baseWidth * 1.6)
        return PDFPageRect(x: minX - pad, y: minY - pad, width: (maxX - minX) + pad * 2, height: (maxY - minY) + pad * 2)
    }
}

/// 匹配 `Fixtures/sample_pencil_recording.json` 的录制回放格式。
public struct StrokeRecordingFixture: Codable, Sendable {
    public struct FixtureSample: Codable, Sendable {
        public let x: CGFloat
        public let y: CGFloat
        public let timestamp: TimeInterval
        public let force: CGFloat
        public let altitudeAngle: CGFloat
        public let azimuthAngle: CGFloat
        public let rollAngle: CGFloat
        public let isPredicted: Bool
    }

    public let version: Int
    public let deviceHint: String
    public let pageIndex: Int
    public let brush: StrokeBrushKind
    public let baseWidth: CGFloat
    public let hexColor: String
    public let samples: [FixtureSample]

    public func toConfirmedSamples() -> [RawTouchSample] {
        samples
            .filter { !$0.isPredicted }
            .map {
                RawTouchSample(
                    point: PDFPagePoint(x: $0.x, y: $0.y),
                    timestamp: $0.timestamp,
                    force: $0.force,
                    altitudeAngle: $0.altitudeAngle,
                    azimuthAngle: $0.azimuthAngle,
                    rollAngle: $0.rollAngle
                )
            }
    }
}

// StrokeMetalVertex 由 Features/Writing/StrokeShaderTypes.h 提供 C ABI 定义，确保 Swift 与 Metal 内存布局一致。

/// L1 书写建模与三角网格生成器：实现 W = f(p, theta, v, phi) 连续压感、转折保留与抗锯齿边缘。
public enum StrokeGeometryBuilder {

    public static func buildTriangleVertices(
        samples: [RawTouchSample],
        predictedTail: [TransientPredictedSample] = [],
        translationOffset: PDFPagePoint = PDFPagePoint(x: 0, y: 0),
        brush: StrokeBrushKind,
        baseWidth: CGFloat,
        colorSIMD: SIMD4<Float>,
        pointConverter: (PDFPagePoint) -> CGPoint
    ) -> [StrokeMetalVertex] {
        var combined: [(point: CGPoint, timestamp: TimeInterval, force: CGFloat, altitude: CGFloat)] = samples.map {
            let pagePt = PDFPagePoint(x: $0.x + translationOffset.x, y: $0.y + translationOffset.y)
            return (pointConverter(pagePt), $0.timestamp, $0.force, $0.altitudeAngle)
        }

        let lastTime = combined.last?.timestamp ?? 0
        for (idx, pred) in predictedTail.enumerated() {
            let pagePt = PDFPagePoint(x: pred.point.x + translationOffset.x, y: pred.point.y + translationOffset.y)
            combined.append((pointConverter(pagePt), lastTime + Double(idx + 1) * 0.004, pred.force, .pi / 2))
        }

        guard !combined.isEmpty else { return [] }

        // 单点落笔绘制圆形笔点
        if combined.count == 1 {
            let pt = combined[0].point
            let radius = Float(max(0.8, effectiveWidth(brush: brush, baseWidth: baseWidth, force: combined[0].force, speed: 0, altitude: combined[0].altitude) * 0.5))
            return buildDiscCap(center: pt, radius: radius, color: colorSIMD)
        }

        // 计算每点半宽与方向，保留锐利转折
        struct EvaluatedNode {
            let pt: CGPoint
            let halfWidth: CGFloat
            let isSharpCorner: Bool
        }

        var evaluated: [EvaluatedNode] = []
        evaluated.reserveCapacity(combined.count)
        var smoothedForce = combined[0].force

        for i in 0..<combined.count {
            let cur = combined[i]
            let speed: CGFloat
            if i > 0 {
                let prev = combined[i - 1]
                let dt = max(0.0005, cur.timestamp - prev.timestamp)
                let dist = hypot(cur.point.x - prev.point.x, cur.point.y - prev.point.y)
                speed = dist / CGFloat(dt)
            } else {
                speed = 0
            }

            // 检查是否出现急转折（> 38°），若为急转折则保留拐点不平滑抹圆
            var sharp = false
            if i > 0 && i + 1 < combined.count {
                let v1 = CGVector(dx: cur.point.x - combined[i - 1].point.x, dy: cur.point.y - combined[i - 1].point.y)
                let v2 = CGVector(dx: combined[i + 1].point.x - cur.point.x, dy: combined[i + 1].point.y - cur.point.y)
                let l1 = hypot(v1.dx, v1.dy)
                let l2 = hypot(v2.dx, v2.dy)
                if l1 > 1.5 && l2 > 1.5 {
                    let dot = max(-1.0, min(1.0, (v1.dx * v2.dx + v1.dy * v2.dy) / (l1 * l2)))
                    let angle = acos(dot)
                    if angle > (.pi * 38.0 / 180.0) {
                        sharp = true
                    }
                }
            }

            smoothedForce = sharp ? cur.force : (smoothedForce * 0.6 + cur.force * 0.4)
            var width = effectiveWidth(brush: brush, baseWidth: baseWidth, force: smoothedForce, speed: speed, altitude: cur.altitude)

            // 起笔与收笔轻微锥形收锋（仅对中性笔）
            if brush == .neutralPen {
                if i == 0 {
                    width *= 0.65
                } else if i == combined.count - 1 && predictedTail.isEmpty {
                    width *= 0.58
                }
            }

            evaluated.append(EvaluatedNode(pt: cur.point, halfWidth: max(0.45, width * 0.5), isSharpCorner: sharp))
        }

        // 平滑子段插值（遇到 sharp corner 保留硬折点，防止文字撇捺变糊）
        var densePoints: [(pt: CGPoint, halfWidth: CGFloat)] = []
        densePoints.reserveCapacity(evaluated.count * 3)
        for i in 0..<(evaluated.count - 1) {
            let a = evaluated[i]
            let b = evaluated[i + 1]
            let dist = hypot(b.pt.x - a.pt.x, b.pt.y - a.pt.y)
            densePoints.append((a.pt, a.halfWidth))
            if dist > 2.5 && !a.isSharpCorner && !b.isSharpCorner {
                let steps = min(6, max(2, Int(dist / 2.5)))
                for s in 1..<steps {
                    let t = CGFloat(s) / CGFloat(steps)
                    let px = a.pt.x + (b.pt.x - a.pt.x) * t
                    let py = a.pt.y + (b.pt.y - a.pt.y) * t
                    let hw = a.halfWidth + (b.halfWidth - a.halfWidth) * t
                    densePoints.append((CGPoint(x: px, y: py), hw))
                }
            }
        }
        if let last = evaluated.last {
            densePoints.append((last.pt, last.halfWidth))
        }

        guard densePoints.count >= 2 else { return [] }

        var triangles: [StrokeMetalVertex] = []
        triangles.reserveCapacity(densePoints.count * 6 + 32)

        // 起笔圆帽
        triangles.append(contentsOf: buildDiscCap(center: densePoints[0].pt, radius: Float(densePoints[0].halfWidth), color: colorSIMD))

        for i in 0..<(densePoints.count - 1) {
            let p0 = densePoints[i].pt
            let p1 = densePoints[i + 1].pt
            let w0 = densePoints[i].halfWidth
            let w1 = densePoints[i + 1].halfWidth

            let dx = p1.x - p0.x
            let dy = p1.y - p0.y
            let len = hypot(dx, dy)
            guard len > 0.01 else { continue }

            let nx = -dy / len
            let ny = dx / len

            // 增加 +1.0pt AA 边缘羽化带，配合片段着色器 smoothstep 消除锯齿
            let aaPad: CGFloat = 1.0
            let outer0 = w0 + aaPad
            let outer1 = w1 + aaPad
            let ratio0 = Float(outer0 / max(0.45, w0))
            let ratio1 = Float(outer1 / max(0.45, w1))

            let aLeft = StrokeMetalVertex(
                position: SIMD2(Float(p0.x + nx * outer0), Float(p0.y + ny * outer0)),
                color: colorSIMD,
                edgeSignedDistance: -ratio0
            )
            let aRight = StrokeMetalVertex(
                position: SIMD2(Float(p0.x - nx * outer0), Float(p0.y - ny * outer0)),
                color: colorSIMD,
                edgeSignedDistance: ratio0
            )
            let bLeft = StrokeMetalVertex(
                position: SIMD2(Float(p1.x + nx * outer1), Float(p1.y + ny * outer1)),
                color: colorSIMD,
                edgeSignedDistance: -ratio1
            )
            let bRight = StrokeMetalVertex(
                position: SIMD2(Float(p1.x - nx * outer1), Float(p1.y - ny * outer1)),
                color: colorSIMD,
                edgeSignedDistance: ratio1
            )

            triangles.append(contentsOf: [aLeft, aRight, bLeft, aRight, bRight, bLeft])

            // 线段连接处补圆形接头以防拐点缺口
            if i + 1 < densePoints.count - 1 {
                triangles.append(contentsOf: buildDiscCap(center: p1, radius: Float(w1), color: colorSIMD))
            }
        }

        if let tail = densePoints.last {
            triangles.append(contentsOf: buildDiscCap(center: tail.pt, radius: Float(tail.halfWidth), color: colorSIMD))
        }
        return triangles
    }

    public static func effectiveWidth(
        brush: StrokeBrushKind,
        baseWidth: CGFloat,
        force: CGFloat,
        speed: CGFloat,
        altitude: CGFloat
    ) -> CGFloat {
        switch brush {
        case .highlighter:
            return max(6.0, baseWidth * 4.5)
        case .neutralPen:
            let clampedForce = max(0.05, min(1.0, force))
            let pressureFactor = 0.55 + 0.85 * pow(clampedForce, 0.85)
            // 快速行笔略细、停顿略重
            let speedNorm = min(1.0, speed / 1400.0)
            let speedFactor = 1.0 - 0.18 * speedNorm
            let tiltFactor = 1.0 + max(0.0, (1.2 - altitude) * 0.08)
            return max(0.8, baseWidth * pressureFactor * speedFactor * tiltFactor)
        }
    }

    public static func simdColor(hex: String, alpha: CGFloat) -> SIMD4<Float> {
        var cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("#") { cleaned.removeFirst() }
        var rgb: UInt64 = 0x1E293B
        Scanner(string: cleaned).scanHexInt64(&rgb)
        let r = Float((rgb >> 16) & 0xFF) / 255.0
        let g = Float((rgb >> 8) & 0xFF) / 255.0
        let b = Float(rgb & 0xFF) / 255.0
        return SIMD4<Float>(r, g, b, Float(alpha))
    }

    private static func buildDiscCap(center: CGPoint, radius: Float, color: SIMD4<Float>) -> [StrokeMetalVertex] {
        let segments = 10
        let aaRadius = radius + 1.0
        let edgeRatio = aaRadius / max(0.45, radius)
        var verts: [StrokeMetalVertex] = []
        verts.reserveCapacity(segments * 3)
        let cPos = SIMD2<Float>(Float(center.x), Float(center.y))
        let cVert = StrokeMetalVertex(position: cPos, color: color, edgeSignedDistance: 0)

        for i in 0..<segments {
            let a0 = (Float(i) / Float(segments)) * Float.pi * 2.0
            let a1 = (Float(i + 1) / Float(segments)) * Float.pi * 2.0
            let p0 = cPos + SIMD2(cos(a0) * aaRadius, sin(a0) * aaRadius)
            let p1 = cPos + SIMD2(cos(a1) * aaRadius, sin(a1) * aaRadius)
            verts.append(cVert)
            verts.append(StrokeMetalVertex(position: p0, color: color, edgeSignedDistance: edgeRatio))
            verts.append(StrokeMetalVertex(position: p1, color: color, edgeSignedDistance: edgeRatio))
        }
        return verts
    }
}
