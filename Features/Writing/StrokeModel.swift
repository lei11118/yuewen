import CoreGraphics
import Foundation
import StrokeShaderTypes
import simd

public enum StrokeBrushKind: String, Codable, CaseIterable, Sendable {
    case neutralPen = "neutralPen"
    case fountainPen = "fountainPen"
    case brushPen = "brushPen"
    case graphitePencil = "graphitePencil"
    case highlighter = "highlighter"

    public var displayName: String {
        switch self {
        case .neutralPen: return "中性笔 (L1)"
        case .fountainPen: return "钢笔 (L2)"
        case .brushPen: return "软毫毛笔 (L2)"
        case .graphitePencil: return "铅笔 (L2)"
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
    /// 跨页连续书写时将各页切片关联为同一原子手势组，支持跨页整体撤销/重做。
    public var groupID: UUID?

    enum CodingKeys: String, CodingKey {
        case id, pageIndex, brush, brushVersion, baseWidth, hexColor, alpha, samples, translationOffset, groupID
    }

    public init(
        id: UUID = UUID(),
        pageIndex: Int,
        brush: StrokeBrushKind,
        brushVersion: Int = 1,
        baseWidth: CGFloat,
        hexColor: String,
        alpha: CGFloat,
        samples: [RawTouchSample],
        translationOffset: PDFPagePoint = PDFPagePoint(x: 0, y: 0),
        groupID: UUID? = nil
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
        self.groupID = groupID
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        pageIndex = try c.decode(Int.self, forKey: .pageIndex)
        brush = try c.decode(StrokeBrushKind.self, forKey: .brush)
        brushVersion = try c.decode(Int.self, forKey: .brushVersion)
        baseWidth = try c.decode(CGFloat.self, forKey: .baseWidth)
        hexColor = try c.decode(String.self, forKey: .hexColor)
        alpha = try c.decode(CGFloat.self, forKey: .alpha)
        samples = try c.decode([RawTouchSample].self, forKey: .samples)
        translationOffset = try c.decodeIfPresent(PDFPagePoint.self, forKey: .translationOffset) ?? PDFPagePoint(x: 0, y: 0)
        groupID = try c.decodeIfPresent(UUID.self, forKey: .groupID)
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

/// L1/L2 书写建模与高质量三角网格生成器：
/// - 速度自适应降噪（保留急转折，消除低速手指/采样锯齿）
/// - 向心 Catmull-Rom 样条加密插值（无自交尖点、高曲率光滑过渡）
/// - 无重叠光滑斜接条带 + 解析半圆笔帽，配合 Metal fwidth 屏幕空间亚像素抗锯齿
public enum StrokeGeometryBuilder {

    public struct DenseNode {
        public let pt: CGPoint
        public let halfWidth: CGFloat
        public let isSharpCorner: Bool
    }

    public static func buildDenseCurveNodes(
        samples: [RawTouchSample],
        predictedTail: [TransientPredictedSample] = [],
        translationOffset: PDFPagePoint = PDFPagePoint(x: 0, y: 0),
        brush: StrokeBrushKind,
        baseWidth: CGFloat,
        pointConverter: (PDFPagePoint) -> CGPoint
    ) -> [DenseNode] {
        var combined: [(point: CGPoint, timestamp: TimeInterval, force: CGFloat, altitude: CGFloat, roll: CGFloat)] = samples.map {
            let pagePt = PDFPagePoint(x: $0.x + translationOffset.x, y: $0.y + translationOffset.y)
            return (pointConverter(pagePt), $0.timestamp, $0.force, $0.altitudeAngle, $0.rollAngle)
        }

        let lastTime = combined.last?.timestamp ?? 0
        let lastAlt = combined.last?.altitude ?? (.pi / 2)
        let lastRoll = combined.last?.roll ?? 0
        for (idx, pred) in predictedTail.enumerated() {
            let pagePt = PDFPagePoint(x: pred.point.x + translationOffset.x, y: pred.point.y + translationOffset.y)
            combined.append((pointConverter(pagePt), lastTime + Double(idx + 1) * 0.004, pred.force, lastAlt, lastRoll))
        }

        guard !combined.isEmpty else { return [] }

        // 1. 保留忠实高频采样轨迹（仅过滤 <0.25pt 的重复点，绝不压缩原笔迹弧度）
        var deduped = [combined[0]]
        if combined.count > 2 {
            for i in 1..<(combined.count - 1) {
                let prev = deduped[deduped.count - 1].point
                let cur = combined[i].point
                if hypot(cur.x - prev.x, cur.y - prev.y) >= 0.25 {
                    deduped.append(combined[i])
                }
            }
        }
        if combined.count >= 2 {
            deduped.append(combined[combined.count - 1])
        }

        // 2. 检测急转折（> 38°）并做仅针对平缓段的 3 点轻微防抖平滑
        var sharpMask = [Bool](repeating: false, count: deduped.count)
        if deduped.count >= 3 {
            for i in 1..<(deduped.count - 1) {
                let v1 = CGVector(dx: deduped[i].point.x - deduped[i - 1].point.x, dy: deduped[i].point.y - deduped[i - 1].point.y)
                let v2 = CGVector(dx: deduped[i + 1].point.x - deduped[i].point.x, dy: deduped[i + 1].point.y - deduped[i].point.y)
                let l1 = hypot(v1.dx, v1.dy)
                let l2 = hypot(v2.dx, v2.dy)
                if l1 > 1.2 && l2 > 1.2 {
                    let dot = max(-1.0, min(1.0, (v1.dx * v2.dx + v1.dy * v2.dy) / (l1 * l2)))
                    if acos(dot) > (.pi * 38.0 / 180.0) {
                        sharpMask[i] = true
                    }
                }
            }
        }

        var smoothedPoints = deduped.map(\.point)
        if deduped.count >= 3 {
            for i in 1..<(deduped.count - 1) where !sharpMask[i] {
                let pPrev = deduped[i - 1].point
                let pCurr = deduped[i].point
                let pNext = deduped[i + 1].point
                let span = hypot(pNext.x - pPrev.x, pNext.y - pPrev.y)
                if span < 8.0 {
                    smoothedPoints[i] = CGPoint(
                        x: pPrev.x * 0.08 + pCurr.x * 0.84 + pNext.x * 0.08,
                        y: pPrev.y * 0.08 + pCurr.y * 0.84 + pNext.y * 0.08
                    )
                }
            }
        }

        // 3. 按 W = f(p, theta, v, roll) 计算每个节点的半宽
        var evaluated: [DenseNode] = []
        evaluated.reserveCapacity(deduped.count)
        var smoothedForce = deduped[0].force

        for i in 0..<deduped.count {
            let cur = deduped[i]
            let pt = smoothedPoints[i]
            let speed: CGFloat
            let directionAngle: CGFloat
            if i > 0 {
                let prevPt = smoothedPoints[i - 1]
                let dt = max(0.0005, cur.timestamp - deduped[i - 1].timestamp)
                let dx = pt.x - prevPt.x
                let dy = pt.y - prevPt.y
                speed = hypot(dx, dy) / CGFloat(dt)
                directionAngle = atan2(dy, dx)
            } else {
                speed = 0
                if deduped.count >= 2 {
                    directionAngle = atan2(smoothedPoints[1].y - pt.y, smoothedPoints[1].x - pt.x)
                } else {
                    directionAngle = 0
                }
            }

            let sharp = sharpMask[i]
            smoothedForce = sharp ? cur.force : (smoothedForce * 0.6 + cur.force * 0.4)
            var width = effectiveWidth(
                brush: brush,
                baseWidth: baseWidth,
                force: smoothedForce,
                speed: speed,
                altitude: cur.altitude,
                roll: cur.roll,
                directionAngle: directionAngle
            )

            // 起笔自然轻触渐变；停笔收尾保持实时手写态完全一致，不因抬笔预测清空而突发缩放
            if (brush == .neutralPen || brush == .fountainPen || brush == .brushPen) && deduped.count >= 2 && i == 0 {
                let startTaper: CGFloat = brush == .brushPen ? 0.62 : (brush == .fountainPen ? 0.72 : 0.84)
                width *= startTaper
            } else if brush == .graphitePencil {
                let grain = 0.92 + 0.10 * abs(sin(pt.x * 1.13 + pt.y * 0.91))
                width *= grain
            }

            evaluated.append(DenseNode(pt: pt, halfWidth: max(0.45, width * 0.5), isSharpCorner: sharp))
        }

        guard evaluated.count >= 2 else { return evaluated }

        // 4. 向心 Catmull-Rom 样条加密（alpha = 0.5），急转折处不跨角平滑以保留清晰笔锋
        var denseNodes: [DenseNode] = []
        denseNodes.reserveCapacity(evaluated.count * 4)

        for i in 0..<(evaluated.count - 1) {
            let a = evaluated[i]
            let b = evaluated[i + 1]
            let dist = hypot(b.pt.x - a.pt.x, b.pt.y - a.pt.y)
            denseNodes.append(a)

            guard dist > 1.35 else { continue }
            let steps = min(14, max(2, Int(ceil(dist / 1.45))))

            if a.isSharpCorner || b.isSharpCorner {
                for s in 1..<steps {
                    let t = CGFloat(s) / CGFloat(steps)
                    let px = a.pt.x + (b.pt.x - a.pt.x) * t
                    let py = a.pt.y + (b.pt.y - a.pt.y) * t
                    let hw = a.halfWidth + (b.halfWidth - a.halfWidth) * t
                    denseNodes.append(DenseNode(pt: CGPoint(x: px, y: py), halfWidth: hw, isSharpCorner: false))
                }
                continue
            }

            let p0 = (i > 0 && !a.isSharpCorner) ? evaluated[i - 1].pt : extrapolatedMirror(from: b.pt, through: a.pt)
            let p3 = (i + 2 < evaluated.count && !b.isSharpCorner) ? evaluated[i + 2].pt : extrapolatedMirror(from: a.pt, through: b.pt)

            for s in 1..<steps {
                let u = CGFloat(s) / CGFloat(steps)
                let pt = centripetalCatmullRomPoint(p0: p0, p1: a.pt, p2: b.pt, p3: p3, t: u)
                let smoothU = u * u * (3.0 - 2.0 * u)
                let hw = a.halfWidth + (b.halfWidth - a.halfWidth) * smoothU
                denseNodes.append(DenseNode(pt: pt, halfWidth: hw, isSharpCorner: false))
            }
        }

        if let last = evaluated.last {
            denseNodes.append(last)
        }
        return denseNodes
    }

    public static func buildTriangleVertices(
        samples: [RawTouchSample],
        predictedTail: [TransientPredictedSample] = [],
        translationOffset: PDFPagePoint = PDFPagePoint(x: 0, y: 0),
        brush: StrokeBrushKind,
        baseWidth: CGFloat,
        colorSIMD: SIMD4<Float>,
        pointConverter: (PDFPagePoint) -> CGPoint
    ) -> [StrokeMetalVertex] {
        let densePoints = buildDenseCurveNodes(
            samples: samples,
            predictedTail: predictedTail,
            translationOffset: translationOffset,
            brush: brush,
            baseWidth: baseWidth,
            pointConverter: pointConverter
        )
        guard !densePoints.isEmpty else { return [] }

        // 单点落笔：绘制单个解析圆盘（仅 2 个三角形，着色器平滑计算半径）
        if densePoints.count == 1 {
            return buildAnalyticFullDisc(center: densePoints[0].pt, halfWidth: Float(densePoints[0].halfWidth), color: colorSIMD)
        }

        // 先构造相邻非零长度段
        var segments: [(p0: CGPoint, p1: CGPoint, w0: CGFloat, w1: CGFloat, dir: SIMD2<Float>, normal: SIMD2<Float>, isSharpEnd: Bool)] = []
        segments.reserveCapacity(densePoints.count)
        for i in 0..<(densePoints.count - 1) {
            let a = densePoints[i]
            let b = densePoints[i + 1]
            let dx = Float(b.pt.x - a.pt.x)
            let dy = Float(b.pt.y - a.pt.y)
            let len = hypot(dx, dy)
            guard len > 0.01 else { continue }
            let dir = SIMD2<Float>(dx / len, dy / len)
            let normal = SIMD2<Float>(-dir.y, dir.x)
            segments.append((a.pt, b.pt, a.halfWidth, b.halfWidth, dir, normal, b.isSharpCorner))
        }

        guard !segments.isEmpty else {
            return buildAnalyticFullDisc(center: densePoints[0].pt, halfWidth: Float(densePoints[0].halfWidth), color: colorSIMD)
        }

        let aaPad: Float = 1.6
        var triangles: [StrokeMetalVertex] = []
        triangles.reserveCapacity(segments.count * 6 + 48)

        // 起笔半圆帽（严格向外延伸，与第一段零重叠）
        triangles.append(contentsOf: buildAnalyticHalfCap(
            center: segments[0].p0,
            outwardDir: -segments[0].dir,
            halfWidth: Float(segments[0].w0),
            aaPad: aaPad,
            color: colorSIMD
        ))

        for i in 0..<segments.count {
            let seg = segments[i]
            let w0 = Float(seg.w0)
            let w1 = Float(seg.w1)
            let outer0 = w0 + aaPad
            let outer1 = w1 + aaPad

            // 起端法线：若与前一段平滑相连（点积 >= 0.85），使用共享斜接法线实现无叠色无缝拼接
            let nStart: SIMD2<Float>
            let miterScaleStart: Float
            if i > 0 {
                let prev = segments[i - 1]
                let dotVal = simd_dot(prev.dir, seg.dir)
                if !prev.isSharpEnd && dotVal >= 0.85 {
                    let avg = simd_normalize(prev.normal + seg.normal)
                    let cosHalf = max(0.65, simd_dot(avg, seg.normal))
                    nStart = avg
                    miterScaleStart = min(1.18, 1.0 / cosHalf)
                } else {
                    nStart = seg.normal
                    miterScaleStart = 1.0
                }
            } else {
                nStart = seg.normal
                miterScaleStart = 1.0
            }

            // 末端法线：若与下一段平滑相连，使用同款共享斜接法线，确保零重叠与零裂隙
            let nEnd: SIMD2<Float>
            let miterScaleEnd: Float
            let needsCornerBridge: Bool
            if i + 1 < segments.count {
                let next = segments[i + 1]
                let dotVal = simd_dot(seg.dir, next.dir)
                if !seg.isSharpEnd && dotVal >= 0.85 {
                    let avg = simd_normalize(seg.normal + next.normal)
                    let cosHalf = max(0.65, simd_dot(avg, seg.normal))
                    nEnd = avg
                    miterScaleEnd = min(1.18, 1.0 / cosHalf)
                    needsCornerBridge = false
                } else {
                    nEnd = seg.normal
                    miterScaleEnd = 1.0
                    needsCornerBridge = true
                }
            } else {
                nEnd = seg.normal
                miterScaleEnd = 1.0
                needsCornerBridge = false
            }

            let p0 = SIMD2<Float>(Float(seg.p0.x), Float(seg.p0.y))
            let p1 = SIMD2<Float>(Float(seg.p1.x), Float(seg.p1.y))

            let off0 = nStart * (outer0 * miterScaleStart)
            let off1 = nEnd * (outer1 * miterScaleEnd)

            let aL = StrokeMetalVertex(position: p0 + off0, color: colorSIMD, localCoord: SIMD2(0, -outer0), halfWidth: w0)
            let aR = StrokeMetalVertex(position: p0 - off0, color: colorSIMD, localCoord: SIMD2(0, outer0), halfWidth: w0)
            let bL = StrokeMetalVertex(position: p1 + off1, color: colorSIMD, localCoord: SIMD2(0, -outer1), halfWidth: w1)
            let bR = StrokeMetalVertex(position: p1 - off1, color: colorSIMD, localCoord: SIMD2(0, outer1), halfWidth: w1)

            triangles.append(contentsOf: [aL, aR, bL, aR, bR, bL])

            // 仅在急转折处补外侧扇形过渡，避免半透明荧光笔整条线产生念珠状暗斑
            if needsCornerBridge, i + 1 < segments.count {
                let next = segments[i + 1]
                let cross = seg.dir.x * next.dir.y - seg.dir.y * next.dir.x
                let outerSideSign: Float = cross >= 0 ? -1.0 : 1.0
                let fromN = seg.normal * outerSideSign
                let toN = next.normal * outerSideSign
                let midN = simd_length(fromN + toN) > 0.01 ? simd_normalize(fromN + toN) : seg.dir
                let radius = Float(seg.w1)
                let outR = radius + aaPad
                let cornerScale = min(1.42, 1.0 / max(0.5, simd_dot(midN, fromN)))

                let cVert = StrokeMetalVertex(position: p1, color: colorSIMD, localCoord: SIMD2(0, 0), halfWidth: radius)
                let vA = StrokeMetalVertex(position: p1 + fromN * outR, color: colorSIMD, localCoord: fromN * outR, halfWidth: radius)
                let vM = StrokeMetalVertex(position: p1 + midN * (outR * cornerScale), color: colorSIMD, localCoord: midN * (outR * cornerScale), halfWidth: radius)
                let vB = StrokeMetalVertex(position: p1 + toN * outR, color: colorSIMD, localCoord: toN * outR, halfWidth: radius)
                triangles.append(contentsOf: [cVert, vA, vM, cVert, vM, vB])
            }
        }

        // 收笔半圆帽（严格向外延伸，零重叠）
        if let tailSeg = segments.last {
            triangles.append(contentsOf: buildAnalyticHalfCap(
                center: tailSeg.p1,
                outwardDir: tailSeg.dir,
                halfWidth: Float(tailSeg.w1),
                aaPad: aaPad,
                color: colorSIMD
            ))
        }

        return triangles
    }

    public static func effectiveWidth(
        brush: StrokeBrushKind,
        baseWidth: CGFloat,
        force: CGFloat,
        speed: CGFloat,
        altitude: CGFloat,
        roll: CGFloat = 0,
        directionAngle: CGFloat = 0
    ) -> CGFloat {
        switch brush {
        case .highlighter:
            let rollMod = 1.0 + 0.08 * sin(roll)
            let tiltMod = 1.0 + max(0.0, (1.1 - altitude) * 0.05)
            return max(6.0, baseWidth * 4.5 * rollMod * tiltMod)
        case .fountainPen:
            let clampedForce = max(0.06, min(1.0, force))
            let nibAngle = (.pi / 4.0) + roll
            let directionalRatio = 0.40 + 0.72 * abs(sin(directionAngle - nibAngle))
            let pressureFactor = 0.42 + 1.18 * pow(clampedForce, 0.72)
            let speedNorm = min(1.0, speed / 1200.0)
            let speedFactor = 1.0 - 0.26 * speedNorm
            return max(0.7, baseWidth * 1.22 * directionalRatio * pressureFactor * speedFactor)
        case .brushPen:
            let clampedForce = max(0.04, min(1.0, force))
            let pressureFactor = 0.28 + 1.56 * pow(clampedForce, 0.64)
            let speedNorm = min(1.0, speed / 1100.0)
            let speedFactor = 1.0 - 0.34 * speedNorm
            let tiltSpread = 1.0 + max(0.0, (1.1 - altitude) * 0.42)
            return max(0.75, baseWidth * 1.48 * pressureFactor * speedFactor * tiltSpread)
        case .graphitePencil:
            let clampedForce = max(0.05, min(1.0, force))
            let tiltShading = 1.0 + max(0.0, (1.15 - altitude) * 1.35)
            let pressureFactor = 0.62 + 0.64 * clampedForce
            return max(0.9, baseWidth * 0.92 * pressureFactor * tiltShading)
        case .neutralPen:
            let clampedForce = max(0.05, min(1.0, force))
            let pressureFactor = 0.54 + 0.86 * pow(clampedForce, 0.85)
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

    private static func extrapolatedMirror(from anchor: CGPoint, through pivot: CGPoint) -> CGPoint {
        CGPoint(x: pivot.x * 2.0 - anchor.x, y: pivot.y * 2.0 - anchor.y)
    }

    private static func centripetalCatmullRomPoint(
        p0: CGPoint,
        p1: CGPoint,
        p2: CGPoint,
        p3: CGPoint,
        t: CGFloat
    ) -> CGPoint {
        func knotInterval(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
            let d = hypot(b.x - a.x, b.y - a.y)
            return max(0.001, pow(d, 0.5))
        }
        let t0: CGFloat = 0
        let t1 = t0 + knotInterval(p0, p1)
        let t2 = t1 + knotInterval(p1, p2)
        let t3 = t2 + knotInterval(p2, p3)
        let u = t1 + (t2 - t1) * t

        func lerpPt(_ a: CGPoint, _ b: CGPoint, _ w: CGFloat) -> CGPoint {
            CGPoint(x: a.x + (b.x - a.x) * w, y: a.y + (b.y - a.y) * w)
        }

        let a1 = lerpPt(p0, p1, (u - t0) / (t1 - t0))
        let a2 = lerpPt(p1, p2, (u - t1) / (t2 - t1))
        let a3 = lerpPt(p2, p3, (u - t2) / (t3 - t2))

        let b1 = lerpPt(a1, a2, (u - t0) / (t2 - t0))
        let b2 = lerpPt(a2, a3, (u - t1) / (t3 - t1))

        return lerpPt(b1, b2, (u - t1) / (t2 - t1))
    }

    private static func buildAnalyticFullDisc(center: CGPoint, halfWidth: Float, color: SIMD4<Float>) -> [StrokeMetalVertex] {
        let outR = halfWidth + 1.6
        let c = SIMD2<Float>(Float(center.x), Float(center.y))
        let tl = StrokeMetalVertex(position: c + SIMD2(-outR, -outR), color: color, localCoord: SIMD2(-outR, -outR), halfWidth: halfWidth)
        let tr = StrokeMetalVertex(position: c + SIMD2(outR, -outR), color: color, localCoord: SIMD2(outR, -outR), halfWidth: halfWidth)
        let bl = StrokeMetalVertex(position: c + SIMD2(-outR, outR), color: color, localCoord: SIMD2(-outR, outR), halfWidth: halfWidth)
        let br = StrokeMetalVertex(position: c + SIMD2(outR, outR), color: color, localCoord: SIMD2(outR, outR), halfWidth: halfWidth)
        return [tl, tr, bl, tr, br, bl]
    }

    private static func buildAnalyticHalfCap(
        center: CGPoint,
        outwardDir: SIMD2<Float>,
        halfWidth: Float,
        aaPad: Float,
        color: SIMD4<Float>
    ) -> [StrokeMetalVertex] {
        let outR = halfWidth + aaPad
        let perp = SIMD2<Float>(-outwardDir.y, outwardDir.x)
        let c = SIMD2<Float>(Float(center.x), Float(center.y))

        let vBaseLeft = StrokeMetalVertex(position: c + perp * outR, color: color, localCoord: SIMD2(0, -outR), halfWidth: halfWidth)
        let vBaseRight = StrokeMetalVertex(position: c - perp * outR, color: color, localCoord: SIMD2(0, outR), halfWidth: halfWidth)
        let vTipLeft = StrokeMetalVertex(position: c + perp * outR + outwardDir * outR, color: color, localCoord: SIMD2(outR, -outR), halfWidth: halfWidth)
        let vTipRight = StrokeMetalVertex(position: c - perp * outR + outwardDir * outR, color: color, localCoord: SIMD2(outR, outR), halfWidth: halfWidth)
        return [vBaseLeft, vBaseRight, vTipLeft, vBaseRight, vTipRight, vTipLeft]
    }
}

/// CoreGraphics 矢量笔迹渲染器：供 PDF 合并批注导出与预览复用（第 11.10 节），
/// 在导出页面坐标中渲染与 Metal 一致的平滑 Catmull-Rom 曲线。
public enum StrokeCoreGraphicsRenderer {
    public static func draw(
        strokes: [StrokeRecord],
        in context: CGContext,
        pointConverter: (PDFPagePoint) -> CGPoint,
        widthScale: CGFloat = 1.0
    ) {
        for stroke in strokes where !stroke.samples.isEmpty {
            let colorSIMD = StrokeGeometryBuilder.simdColor(hex: stroke.hexColor, alpha: stroke.alpha)
            let cgColor = CGColor(
                srgbRed: CGFloat(colorSIMD.x),
                green: CGFloat(colorSIMD.y),
                blue: CGFloat(colorSIMD.z),
                alpha: CGFloat(colorSIMD.w)
            )
            let dense = StrokeGeometryBuilder.buildDenseCurveNodes(
                samples: stroke.samples,
                predictedTail: [],
                translationOffset: stroke.translationOffset,
                brush: stroke.brush,
                baseWidth: stroke.baseWidth,
                pointConverter: pointConverter
            )
            guard !dense.isEmpty else { continue }

            context.saveGState()
            context.setLineCap(.round)
            context.setLineJoin(.round)

            if dense.count == 1 {
                let r = dense[0].halfWidth * widthScale
                context.setFillColor(cgColor)
                context.fillEllipse(in: CGRect(x: dense[0].pt.x - r, y: dense[0].pt.y - r, width: r * 2, height: r * 2))
                context.restoreGState()
                continue
            }

            if stroke.brush == .highlighter {
                // 荧光笔放入孤立透明层以不透明着墨并整体按 stroke.alpha 合成，保证任意转折/往返绝不产生叠加暗三角
                let opaqueColor = CGColor(
                    srgbRed: CGFloat(colorSIMD.x),
                    green: CGFloat(colorSIMD.y),
                    blue: CGFloat(colorSIMD.z),
                    alpha: 1.0
                )
                context.setAlpha(CGFloat(colorSIMD.w))
                context.beginTransparencyLayer(auxiliaryInfo: nil)
                context.setStrokeColor(opaqueColor)
                context.setFillColor(opaqueColor)
                for i in 0..<(dense.count - 1) {
                    let a = dense[i]
                    let b = dense[i + 1]
                    context.setLineWidth(((a.halfWidth + b.halfWidth) * 0.5) * 2.0 * widthScale)
                    context.beginPath()
                    context.move(to: a.pt)
                    context.addLine(to: b.pt)
                    context.strokePath()
                }
                context.endTransparencyLayer()
            } else {
                context.setStrokeColor(cgColor)
                for i in 0..<(dense.count - 1) {
                    let a = dense[i]
                    let b = dense[i + 1]
                    context.setLineWidth(((a.halfWidth + b.halfWidth) * 0.5) * 2.0 * widthScale)
                    context.beginPath()
                    context.move(to: a.pt)
                    context.addLine(to: b.pt)
                    context.strokePath()
                }
            }
            context.restoreGState()
        }
    }
}

/// 第 4.2 节基础几何绘图规整器（在开启几何辅助模式后，将手绘直线、矩形或圆/椭圆平滑规整为干净矢量采样）。
public enum StrokeGeometrySnapper {
    public enum DetectedShapeKind: String, Sendable {
        case line
        case rectangle
        case ellipse
    }

    public struct SnapResult: Sendable {
        public let kind: DetectedShapeKind
        public let samples: [RawTouchSample]
    }

    public static func snapIfRecognizable(samples: [RawTouchSample]) -> SnapResult? {
        guard samples.count >= 6 else { return nil }
        let start = samples[0].pagePoint
        let end = samples[samples.count - 1].pagePoint
        let chord = hypot(end.x - start.x, end.y - start.y)

        var pathLen: CGFloat = 0
        var minX = start.x
        var maxX = start.x
        var minY = start.y
        var maxY = start.y
        for i in 1..<samples.count {
            let p0 = samples[i - 1]
            let p1 = samples[i]
            pathLen += hypot(p1.x - p0.x, p1.y - p0.y)
            minX = min(minX, p1.x)
            maxX = max(maxX, p1.x)
            minY = min(minY, p1.y)
            maxY = max(maxY, p1.y)
        }
        guard pathLen >= 24.0 else { return nil }

        // 1. 直线检测：首尾弦长接近路径总长，且各点到直线的最大偏离可控
        if chord >= 24.0, chord / pathLen >= 0.92 {
            let maxDeviation = maxDistanceFromSegment(samples: samples, a: start, b: end)
            if maxDeviation <= max(7.0, chord * 0.045) {
                let interpolated = interpolatePolyline([start, end], pointsPerEdge: 18, baseSample: samples[0], endTimestamp: samples[samples.count - 1].timestamp)
                return SnapResult(kind: .line, samples: interpolated)
            }
        }

        // 闭合形状判定：首尾距离相对外接框对角线足够接近
        let diag = hypot(maxX - minX, maxY - minY)
        guard diag >= 30.0, chord <= max(28.0, diag * 0.28) else { return nil }

        // 2. 椭圆/圆检测：各点到外接中心椭圆方程均方根误差极小
        let cx = (minX + maxX) * 0.5
        let cy = (minY + maxY) * 0.5
        let rx = max(6.0, (maxX - minX) * 0.5)
        let ry = max(6.0, (maxY - minY) * 0.5)
        var radialErrors: [CGFloat] = []
        radialErrors.reserveCapacity(samples.count)
        for s in samples {
            let nx = (s.x - cx) / rx
            let ny = (s.y - cy) / ry
            radialErrors.append(abs(hypot(nx, ny) - 1.0))
        }
        let meanRadialErr = radialErrors.reduce(0, +) / CGFloat(radialErrors.count)
        if meanRadialErr < 0.145 {
            var ellipsePts: [PDFPagePoint] = []
            let count = 36
            let startTheta = atan2(start.y - cy, start.x - cx)
            for k in 0...count {
                let theta = startTheta + CGFloat(k) * (.pi * 2.0) / CGFloat(count)
                ellipsePts.append(PDFPagePoint(x: cx + cos(theta) * rx, y: cy + sin(theta) * ry))
            }
            let snapped = resamplePoints(ellipsePts, baseSample: samples[0], endTimestamp: samples[samples.count - 1].timestamp)
            return SnapResult(kind: .ellipse, samples: snapped)
        }

        // 3. 矩形检测：各点贴近外接框四条边
        var edgeErrors: CGFloat = 0
        for s in samples {
            let dxEdge = min(abs(s.x - minX), abs(s.x - maxX))
            let dyEdge = min(abs(s.y - minY), abs(s.y - maxY))
            edgeErrors += min(dxEdge, dyEdge)
        }
        if (edgeErrors / CGFloat(samples.count)) <= max(7.5, diag * 0.06) {
            let corners = [
                PDFPagePoint(x: minX, y: minY),
                PDFPagePoint(x: maxX, y: minY),
                PDFPagePoint(x: maxX, y: maxY),
                PDFPagePoint(x: minX, y: maxY),
                PDFPagePoint(x: minX, y: minY)
            ]
            let snapped = interpolatePolyline(corners, pointsPerEdge: 10, baseSample: samples[0], endTimestamp: samples[samples.count - 1].timestamp)
            return SnapResult(kind: .rectangle, samples: snapped)
        }

        return nil
    }

    private static func maxDistanceFromSegment(samples: [RawTouchSample], a: PDFPagePoint, b: PDFPagePoint) -> CGFloat {
        let dx = b.x - a.x
        let dy = b.y - a.y
        let lenSq = dx * dx + dy * dy
        guard lenSq > 1e-6 else { return 0 }
        var maxDist: CGFloat = 0
        for s in samples {
            let t = max(0, min(1, ((s.x - a.x) * dx + (s.y - a.y) * dy) / lenSq))
            let px = a.x + t * dx
            let py = a.y + t * dy
            maxDist = max(maxDist, hypot(s.x - px, s.y - py))
        }
        return maxDist
    }

    private static func interpolatePolyline(
        _ vertices: [PDFPagePoint],
        pointsPerEdge: Int,
        baseSample: RawTouchSample,
        endTimestamp: TimeInterval
    ) -> [RawTouchSample] {
        var pts: [PDFPagePoint] = []
        for i in 0..<(vertices.count - 1) {
            let a = vertices[i]
            let b = vertices[i + 1]
            let count = (i == vertices.count - 2) ? pointsPerEdge : max(1, pointsPerEdge - 1)
            for s in 0...count {
                if i > 0 && s == 0 { continue }
                let t = CGFloat(s) / CGFloat(pointsPerEdge)
                pts.append(PDFPagePoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
            }
        }
        return resamplePoints(pts, baseSample: baseSample, endTimestamp: endTimestamp)
    }

    private static func resamplePoints(
        _ points: [PDFPagePoint],
        baseSample: RawTouchSample,
        endTimestamp: TimeInterval
    ) -> [RawTouchSample] {
        let total = max(1, points.count - 1)
        let span = max(0.05, endTimestamp - baseSample.timestamp)
        return points.enumerated().map { idx, pt in
            RawTouchSample(
                point: pt,
                timestamp: baseSample.timestamp + span * (Double(idx) / Double(total)),
                force: max(0.45, baseSample.force),
                altitudeAngle: .pi / 2,
                azimuthAngle: baseSample.azimuthAngle,
                rollAngle: baseSample.rollAngle
            )
        }
    }
}
