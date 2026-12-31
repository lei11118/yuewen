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

    public var shaderBrushMode: UInt32 {
        switch self {
        case .neutralPen: return UInt32(STROKE_BRUSH_NEUTRAL)
        case .fountainPen: return UInt32(STROKE_BRUSH_FOUNTAIN)
        case .brushPen: return UInt32(STROKE_BRUSH_CALLIGRAPHY)
        case .graphitePencil: return UInt32(STROKE_BRUSH_GRAPHITE)
        case .highlighter: return UInt32(STROKE_BRUSH_HIGHLIGHTER)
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
    public let altitudeAngle: CGFloat?
    public let azimuthAngle: CGFloat?
    public let rollAngle: CGFloat?

    public init(
        point: PDFPagePoint,
        force: CGFloat,
        altitudeAngle: CGFloat? = nil,
        azimuthAngle: CGFloat? = nil,
        rollAngle: CGFloat? = nil
    ) {
        self.point = point
        self.force = force
        self.altitudeAngle = altitudeAngle
        self.azimuthAngle = azimuthAngle
        self.rollAngle = rollAngle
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

/// L1/L2 物理书写建模与高质量三角网格生成器：
/// - 完全无损保留所有原始触点，配合向心 Catmull-Rom 样条加密插值（急转折保角）；
/// - 完整支持 Apple Pencil Pro `rollAngle`（扁头钢笔/书法笔锋旋转）、`azimuthAngle`、`altitudeAngle`；
/// - 基于压力、速度、驻留时长实时计算干湿墨量 `inkDeposit` 并锁定 72 DPI PDF 页面空间 `pageUV`；
/// - 对急甩笔（速度与角加速度超阈值）按笔画 UUID 确定性生成 3–12 个微墨滴 Quad 直接并入 `MTLBuffer`。
public enum StrokeGeometryBuilder {

    public struct DenseNode: Sendable {
        public let pt: CGPoint
        public let pagePt: PDFPagePoint
        public let halfWidth: CGFloat
        public let isSharpCorner: Bool
        public let inkDeposit: Float
        public let roll: CGFloat
        public let azimuth: CGFloat
        public let altitude: CGFloat

        public init(
            pt: CGPoint,
            pagePt: PDFPagePoint = PDFPagePoint(x: 0, y: 0),
            halfWidth: CGFloat,
            isSharpCorner: Bool,
            inkDeposit: Float = 0.78,
            roll: CGFloat = 0,
            azimuth: CGFloat = 0,
            altitude: CGFloat = .pi / 2
        ) {
            self.pt = pt
            self.pagePt = pagePt
            self.halfWidth = halfWidth
            self.isSharpCorner = isSharpCorner
            self.inkDeposit = inkDeposit
            self.roll = roll
            self.azimuth = azimuth
            self.altitude = altitude
        }
    }

    /// 确定性 SplitMix64 伪随机数生成器（以笔画 UUID 为种子，缩放重绘 100% 一致，零额外持久化存储）。
    private struct DeterministicSplitMix64 {
        private var state: UInt64

        init(uuid: UUID, salt: UInt64 = 0) {
            let b = uuid.uuid
            let hi = (UInt64(b.0) << 56) | (UInt64(b.1) << 48) | (UInt64(b.2) << 40) | (UInt64(b.3) << 32)
                | (UInt64(b.4) << 24) | (UInt64(b.5) << 16) | (UInt64(b.6) << 8) | UInt64(b.7)
            let lo = (UInt64(b.8) << 56) | (UInt64(b.9) << 48) | (UInt64(b.10) << 40) | (UInt64(b.11) << 32)
                | (UInt64(b.12) << 24) | (UInt64(b.13) << 16) | (UInt64(b.14) << 8) | UInt64(b.15)
            let mixed = hi ^ (lo &* 0x9E37_79B9_7F4A_7C15) ^ salt
            self.state = mixed == 0 ? 0xD1B5_4A32_D192_ED03 : mixed
        }

        mutating func nextUInt64() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }

        mutating func nextUnitFloat() -> Float {
            Float(Double(nextUInt64() >> 11) * (1.0 / Double(UInt64(1) << 53)))
        }

        mutating func nextRange(_ low: Float, _ high: Float) -> Float {
            low + (high - low) * nextUnitFloat()
        }
    }

    public static func computeInkDeposit(
        brush: StrokeBrushKind,
        force: CGFloat,
        speed: CGFloat,
        dwell: TimeInterval,
        altitude: CGFloat
    ) -> Float {
        let clampedForce = Float(max(0.05, min(1.0, force)))
        let speedNorm = Float(min(1.0, max(0.0, speed / 1100.0)))
        let dwellBoost = Float(min(0.32, max(0.0, (dwell - 0.012) * 3.8)))
        let tiltExposure = Float(max(0.0, min(1.0, ((.pi / 2.0) - altitude) / 1.1)))

        switch brush {
        case .highlighter:
            return 0.85
        case .neutralPen:
            let base = 0.72 + 0.24 * clampedForce - 0.14 * speedNorm + dwellBoost * 0.45
            return max(0.38, min(1.10, base))
        case .fountainPen:
            let base = 0.56 + 0.52 * powf(clampedForce, 0.78) - 0.34 * speedNorm + dwellBoost * 0.95
            return max(0.18, min(1.28, base))
        case .brushPen:
            let base = 0.42 + 0.66 * powf(clampedForce, 0.68) - 0.46 * speedNorm + dwellBoost * 1.10 - 0.08 * tiltExposure
            return max(0.12, min(1.32, base))
        case .graphitePencil:
            // 铅笔倾角越低（侧锋），石墨颗粒越松散；压力越大填谷越实
            let base = 0.26 + 0.68 * clampedForce - 0.22 * tiltExposure - 0.12 * speedNorm + dwellBoost * 0.35
            return max(0.10, min(1.08, base))
        }
    }

    public static func buildDenseCurveNodes(
        samples: [RawTouchSample],
        predictedTail: [TransientPredictedSample] = [],
        translationOffset: PDFPagePoint = PDFPagePoint(x: 0, y: 0),
        brush: StrokeBrushKind,
        baseWidth: CGFloat,
        widthScale: CGFloat = 1.0,
        pointConverter: (PDFPagePoint) -> CGPoint
    ) -> [DenseNode] {
        var combined: [(point: CGPoint, rawPoint: PDFPagePoint, timestamp: TimeInterval, force: CGFloat, altitude: CGFloat, azimuth: CGFloat, roll: CGFloat)] = samples.map {
            let pagePt = PDFPagePoint(x: $0.x + translationOffset.x, y: $0.y + translationOffset.y)
            return (pointConverter(pagePt), pagePt, $0.timestamp, $0.force, $0.altitudeAngle, $0.azimuthAngle, $0.rollAngle)
        }

        let lastTime = combined.last?.timestamp ?? 0
        let lastAlt = combined.last?.altitude ?? (.pi / 2)
        let lastAz = combined.last?.azimuth ?? 0
        let lastRoll = combined.last?.roll ?? 0
        for (idx, pred) in predictedTail.enumerated() {
            let pagePt = PDFPagePoint(x: pred.point.x + translationOffset.x, y: pred.point.y + translationOffset.y)
            combined.append((
                pointConverter(pagePt),
                pagePt,
                lastTime + Double(idx + 1) * 0.004,
                pred.force,
                pred.altitudeAngle ?? lastAlt,
                pred.azimuthAngle ?? lastAz,
                pred.rollAngle ?? lastRoll
            ))
        }

        guard !combined.isEmpty else { return [] }

        // 1. 完全非压缩保留所有原始触点（仅剔除完全重合的零距重复采样 <0.0001pt，绝不丢点压缩或均值平滑变形）
        var deduped = [combined[0]]
        if combined.count > 2 {
            for i in 1..<(combined.count - 1) {
                let prev = deduped[deduped.count - 1].rawPoint
                let cur = combined[i].rawPoint
                if hypot(cur.x - prev.x, cur.y - prev.y) >= 0.0001 {
                    deduped.append(combined[i])
                }
            }
        }
        if combined.count >= 2 {
            deduped.append(combined[combined.count - 1])
        }

        // 2. 检测急转折（> 38°）以保留锐利笔锋（不做坐标位置平滑偏移，确保落笔即所得）
        var sharpMask = [Bool](repeating: false, count: deduped.count)
        if deduped.count >= 3 {
            for i in 1..<(deduped.count - 1) {
                let v1 = CGVector(dx: deduped[i].rawPoint.x - deduped[i - 1].rawPoint.x, dy: deduped[i].rawPoint.y - deduped[i - 1].rawPoint.y)
                let v2 = CGVector(dx: deduped[i + 1].rawPoint.x - deduped[i].rawPoint.x, dy: deduped[i + 1].rawPoint.y - deduped[i].rawPoint.y)
                let l1 = hypot(v1.dx, v1.dy)
                let l2 = hypot(v2.dx, v2.dy)
                if l1 > 0.25 && l2 > 0.25 {
                    let dot = Double(max(-1.0, min(1.0, (v1.dx * v2.dx + v1.dy * v2.dy) / (l1 * l2))))
                    if Foundation.acos(dot) > (Double.pi * 38.0 / 180.0) {
                        sharpMask[i] = true
                    }
                }
            }
        }

        let exactPoints = deduped.map(\.point)

        // 3. 按原始物理页面坐标系速度 + 原始压感 + Pencil Pro roll/azimuth/altitude 计算节点半宽与干湿着墨量
        var evaluated: [DenseNode] = []
        evaluated.reserveCapacity(deduped.count)
        let safeScale = max(0.05, widthScale)

        for i in 0..<deduped.count {
            let cur = deduped[i]
            let pt = exactPoints[i]
            let speed: CGFloat
            let dwell: TimeInterval
            let directionAngle: CGFloat
            if i > 0 {
                let prevRaw = deduped[i - 1].rawPoint
                let dt = max(0.0005, cur.timestamp - deduped[i - 1].timestamp)
                let rawDx = cur.rawPoint.x - prevRaw.x
                let rawDy = cur.rawPoint.y - prevRaw.y
                let stepDist = hypot(rawDx, rawDy)
                speed = stepDist / CGFloat(dt)
                // 单位距离停留时长估算驻留渗墨
                dwell = stepDist < 2.2 ? min(0.18, dt) : dt * Double(max(0.0, 1.0 - min(1.0, stepDist / 14.0)))
                directionAngle = atan2(exactPoints[i].y - exactPoints[i - 1].y, exactPoints[i].x - exactPoints[i - 1].x)
            } else {
                speed = 0
                dwell = 0.025
                if deduped.count >= 2 {
                    directionAngle = atan2(exactPoints[1].y - pt.y, exactPoints[1].x - pt.x)
                } else {
                    directionAngle = 0
                }
            }

            let sharp = sharpMask[i]
            var width = effectiveWidth(
                brush: brush,
                baseWidth: baseWidth,
                force: cur.force,
                speed: speed,
                altitude: cur.altitude,
                azimuth: cur.azimuth,
                roll: cur.roll,
                directionAngle: directionAngle
            ) * safeScale

            if (brush == .neutralPen || brush == .fountainPen || brush == .brushPen) && deduped.count >= 2 && i == 0 {
                let startTaper: CGFloat = brush == .brushPen ? 0.62 : (brush == .fountainPen ? 0.72 : 0.84)
                width *= startTaper
            } else if brush == .graphitePencil {
                let grain = 0.92 + 0.10 * abs(sin(cur.rawPoint.x * 1.13 + cur.rawPoint.y * 0.91))
                width *= grain
            }

            let deposit = computeInkDeposit(
                brush: brush,
                force: cur.force,
                speed: speed,
                dwell: dwell,
                altitude: cur.altitude
            )

            evaluated.append(DenseNode(
                pt: pt,
                pagePt: cur.rawPoint,
                halfWidth: max(0.25, width * 0.5),
                isSharpCorner: sharp,
                inkDeposit: deposit,
                roll: cur.roll,
                azimuth: cur.azimuth,
                altitude: cur.altitude
            ))
        }

        guard evaluated.count >= 2 else { return evaluated }

        // 4. 向心 Catmull-Rom 样条高密度矢量加密（alpha = 0.5），急转折处保持原角直连不跨角圆化
        var denseNodes: [DenseNode] = []
        denseNodes.reserveCapacity(evaluated.count * 5)

        for i in 0..<(evaluated.count - 1) {
            let a = evaluated[i]
            let b = evaluated[i + 1]
            let dist = hypot(b.pt.x - a.pt.x, b.pt.y - a.pt.y)
            denseNodes.append(a)

            guard dist > 0.35 else { continue }
            let steps = min(48, max(2, Int(ceil(dist / 0.95))))

            if a.isSharpCorner || b.isSharpCorner {
                for s in 1..<steps {
                    let t = CGFloat(s) / CGFloat(steps)
                    let px = a.pt.x + (b.pt.x - a.pt.x) * t
                    let py = a.pt.y + (b.pt.y - a.pt.y) * t
                    let pageX = a.pagePt.x + (b.pagePt.x - a.pagePt.x) * t
                    let pageY = a.pagePt.y + (b.pagePt.y - a.pagePt.y) * t
                    let hw = a.halfWidth + (b.halfWidth - a.halfWidth) * t
                    let dep = a.inkDeposit + (b.inkDeposit - a.inkDeposit) * Float(t)
                    denseNodes.append(DenseNode(
                        pt: CGPoint(x: px, y: py),
                        pagePt: PDFPagePoint(x: pageX, y: pageY),
                        halfWidth: hw,
                        isSharpCorner: false,
                        inkDeposit: dep,
                        roll: a.roll + (b.roll - a.roll) * t,
                        azimuth: a.azimuth + (b.azimuth - a.azimuth) * t,
                        altitude: a.altitude + (b.altitude - a.altitude) * t
                    ))
                }
                continue
            }

            let p0 = (i > 0 && !a.isSharpCorner) ? evaluated[i - 1].pt : extrapolatedMirror(from: b.pt, through: a.pt)
            let p3 = (i + 2 < evaluated.count && !b.isSharpCorner) ? evaluated[i + 2].pt : extrapolatedMirror(from: a.pt, through: b.pt)
            let rp0 = (i > 0 && !a.isSharpCorner) ? evaluated[i - 1].pagePt.cgPoint : extrapolatedMirror(from: b.pagePt.cgPoint, through: a.pagePt.cgPoint)
            let rp3 = (i + 2 < evaluated.count && !b.isSharpCorner) ? evaluated[i + 2].pagePt.cgPoint : extrapolatedMirror(from: a.pagePt.cgPoint, through: b.pagePt.cgPoint)

            for s in 1..<steps {
                let u = CGFloat(s) / CGFloat(steps)
                let pt = centripetalCatmullRomPoint(p0: p0, p1: a.pt, p2: b.pt, p3: p3, t: u)
                let pageCG = centripetalCatmullRomPoint(p0: rp0, p1: a.pagePt.cgPoint, p2: b.pagePt.cgPoint, p3: rp3, t: u)
                let smoothU = u * u * (3.0 - 2.0 * u)
                let hw = a.halfWidth + (b.halfWidth - a.halfWidth) * smoothU
                let dep = a.inkDeposit + (b.inkDeposit - a.inkDeposit) * Float(smoothU)
                denseNodes.append(DenseNode(
                    pt: pt,
                    pagePt: PDFPagePoint(pageCG),
                    halfWidth: hw,
                    isSharpCorner: false,
                    inkDeposit: dep,
                    roll: a.roll + (b.roll - a.roll) * smoothU,
                    azimuth: a.azimuth + (b.azimuth - a.azimuth) * smoothU,
                    altitude: a.altitude + (b.altitude - a.altitude) * smoothU
                ))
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
        widthScale: CGFloat = 1.0,
        aaPadding: Float = 1.25,
        colorSIMD: SIMD4<Float>,
        strokeID: UUID? = nil,
        pointConverter: (PDFPagePoint) -> CGPoint
    ) -> [StrokeMetalVertex] {
        let densePoints = buildDenseCurveNodes(
            samples: samples,
            predictedTail: predictedTail,
            translationOffset: translationOffset,
            brush: brush,
            baseWidth: baseWidth,
            widthScale: widthScale,
            pointConverter: pointConverter
        )
        guard !densePoints.isEmpty else { return [] }

        let brushMode = brush.shaderBrushMode
        let safeScale = max(0.05, Float(widthScale))
        let pageUnitsPerViewPt = 1.0 / safeScale

        // 单点落笔：绘制单个解析圆盘（仅 2 个三角形，着色器平滑计算半径与纸纹）
        if densePoints.count == 1 {
            let n0 = densePoints[0]
            return buildAnalyticFullDisc(
                center: n0.pt,
                pageCenter: SIMD2<Float>(Float(n0.pagePt.x), Float(n0.pagePt.y)),
                halfWidth: Float(n0.halfWidth),
                pageUnitsPerViewPt: pageUnitsPerViewPt,
                aaPad: aaPadding,
                color: colorSIMD,
                inkDeposit: n0.inkDeposit,
                brushMode: brushMode,
                flags: UInt32(STROKE_VERTEX_FLAG_NONE)
            )
        }

        // 构造相邻非零长度段
        struct SegmentData {
            let p0: CGPoint
            let p1: CGPoint
            let uv0: SIMD2<Float>
            let uv1: SIMD2<Float>
            let w0: CGFloat
            let w1: CGFloat
            let dep0: Float
            let dep1: Float
            let dir: SIMD2<Float>
            let normal: SIMD2<Float>
            let isSharpEnd: Bool
        }

        var segments: [SegmentData] = []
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
            segments.append(SegmentData(
                p0: a.pt,
                p1: b.pt,
                uv0: SIMD2<Float>(Float(a.pagePt.x), Float(a.pagePt.y)),
                uv1: SIMD2<Float>(Float(b.pagePt.x), Float(b.pagePt.y)),
                w0: a.halfWidth,
                w1: b.halfWidth,
                dep0: a.inkDeposit,
                dep1: b.inkDeposit,
                dir: dir,
                normal: normal,
                isSharpEnd: b.isSharpCorner
            ))
        }

        guard !segments.isEmpty else {
            let n0 = densePoints[0]
            return buildAnalyticFullDisc(
                center: n0.pt,
                pageCenter: SIMD2<Float>(Float(n0.pagePt.x), Float(n0.pagePt.y)),
                halfWidth: Float(n0.halfWidth),
                pageUnitsPerViewPt: pageUnitsPerViewPt,
                aaPad: aaPadding,
                color: colorSIMD,
                inkDeposit: n0.inkDeposit,
                brushMode: brushMode,
                flags: UInt32(STROKE_VERTEX_FLAG_NONE)
            )
        }

        let aaPad: Float = max(0.5, aaPadding)
        var triangles: [StrokeMetalVertex] = []
        triangles.reserveCapacity(segments.count * 6 + 96)

        // 起笔半圆帽（严格向外延伸，与第一段零重叠）
        triangles.append(contentsOf: buildAnalyticHalfCap(
            center: segments[0].p0,
            pageCenter: segments[0].uv0,
            outwardDir: -segments[0].dir,
            halfWidth: Float(segments[0].w0),
            pageUnitsPerViewPt: pageUnitsPerViewPt,
            aaPad: aaPad,
            color: colorSIMD,
            inkDeposit: segments[0].dep0,
            brushMode: brushMode
        ))

        for i in 0..<segments.count {
            let seg = segments[i]
            let w0 = Float(seg.w0)
            let w1 = Float(seg.w1)
            let outer0 = w0 + aaPad
            let outer1 = w1 + aaPad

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
            let uvOff0 = off0 * pageUnitsPerViewPt
            let uvOff1 = off1 * pageUnitsPerViewPt

            let aL = StrokeMetalVertex(
                position: p0 + off0,
                color: colorSIMD,
                localCoord: SIMD2(0, -outer0),
                pageUV: seg.uv0 + uvOff0,
                halfWidth: w0,
                inkDeposit: seg.dep0,
                brushMode: brushMode,
                flags: UInt32(STROKE_VERTEX_FLAG_NONE)
            )
            let aR = StrokeMetalVertex(
                position: p0 - off0,
                color: colorSIMD,
                localCoord: SIMD2(0, outer0),
                pageUV: seg.uv0 - uvOff0,
                halfWidth: w0,
                inkDeposit: seg.dep0,
                brushMode: brushMode,
                flags: UInt32(STROKE_VERTEX_FLAG_NONE)
            )
            let bL = StrokeMetalVertex(
                position: p1 + off1,
                color: colorSIMD,
                localCoord: SIMD2(0, -outer1),
                pageUV: seg.uv1 + uvOff1,
                halfWidth: w1,
                inkDeposit: seg.dep1,
                brushMode: brushMode,
                flags: UInt32(STROKE_VERTEX_FLAG_NONE)
            )
            let bR = StrokeMetalVertex(
                position: p1 - off1,
                color: colorSIMD,
                localCoord: SIMD2(0, outer1),
                pageUV: seg.uv1 - uvOff1,
                halfWidth: w1,
                inkDeposit: seg.dep1,
                brushMode: brushMode,
                flags: UInt32(STROKE_VERTEX_FLAG_NONE)
            )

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

                let dA = fromN * outR
                let dM = midN * (outR * cornerScale)
                let dB = toN * outR

                let cVert = StrokeMetalVertex(position: p1, color: colorSIMD, localCoord: SIMD2(0, 0), pageUV: seg.uv1, halfWidth: radius, inkDeposit: seg.dep1, brushMode: brushMode, flags: UInt32(STROKE_VERTEX_FLAG_NONE))
                let vA = StrokeMetalVertex(position: p1 + dA, color: colorSIMD, localCoord: dA, pageUV: seg.uv1 + dA * pageUnitsPerViewPt, halfWidth: radius, inkDeposit: seg.dep1, brushMode: brushMode, flags: UInt32(STROKE_VERTEX_FLAG_NONE))
                let vM = StrokeMetalVertex(position: p1 + dM, color: colorSIMD, localCoord: dM, pageUV: seg.uv1 + dM * pageUnitsPerViewPt, halfWidth: radius, inkDeposit: seg.dep1, brushMode: brushMode, flags: UInt32(STROKE_VERTEX_FLAG_NONE))
                let vB = StrokeMetalVertex(position: p1 + dB, color: colorSIMD, localCoord: dB, pageUV: seg.uv1 + dB * pageUnitsPerViewPt, halfWidth: radius, inkDeposit: seg.dep1, brushMode: brushMode, flags: UInt32(STROKE_VERTEX_FLAG_NONE))
                triangles.append(contentsOf: [cVert, vA, vM, cVert, vM, vB])
            }
        }

        // 收笔半圆帽（严格向外延伸，零重叠）
        if let tailSeg = segments.last {
            triangles.append(contentsOf: buildAnalyticHalfCap(
                center: tailSeg.p1,
                pageCenter: tailSeg.uv1,
                outwardDir: tailSeg.dir,
                halfWidth: Float(tailSeg.w1),
                pageUnitsPerViewPt: pageUnitsPerViewPt,
                aaPad: aaPad,
                color: colorSIMD,
                inkDeposit: tailSeg.dep1,
                brushMode: brushMode
            ))
        }

        // 确定性动态泼溅：仅对钢笔/毛笔且存在急甩笔（速度与角加速度超阈值）时，以笔画 UUID 为种子生成 3–12 个微墨滴 Quad
        if let strokeID, (brush == .fountainPen || brush == .brushPen) {
            let splatters = buildDeterministicSplatterVertices(
                samples: samples,
                translationOffset: translationOffset,
                strokeID: strokeID,
                brush: brush,
                baseWidth: baseWidth,
                widthScale: widthScale,
                aaPadding: aaPad,
                colorSIMD: colorSIMD,
                pointConverter: pointConverter
            )
            if !splatters.isEmpty {
                triangles.append(contentsOf: splatters)
            }
        }

        return triangles
    }

    /// 确定性动态泼溅微墨滴生成器：
    /// - 检测采样序列中的急甩笔峰值（页面速度 >= 620 pt/s 且角加速度 >= 35 rad/s²，或急甩尖峰速度 >= 1080 pt/s）；
    /// - 以 `strokeID`（UUID）为种子通过 SplitMix64 生成 3–12 个微墨滴 Quad 直接并入 `MTLBuffer` 顶点流；
    /// - 不增加任何持久化采样点，任意缩放与瓦片重烘均 100% 位置/半径一致。
    public static func buildDeterministicSplatterVertices(
        samples: [RawTouchSample],
        translationOffset: PDFPagePoint = PDFPagePoint(x: 0, y: 0),
        strokeID: UUID,
        brush: StrokeBrushKind,
        baseWidth: CGFloat,
        widthScale: CGFloat = 1.0,
        aaPadding: Float = 1.0,
        colorSIMD: SIMD4<Float>,
        pointConverter: (PDFPagePoint) -> CGPoint
    ) -> [StrokeMetalVertex] {
        guard (brush == .fountainPen || brush == .brushPen), samples.count >= 4 else {
            return []
        }

        let speedThreshold: CGFloat = brush == .brushPen ? 560.0 : 680.0
        let angularAccelThreshold: CGFloat = brush == .brushPen ? 28.0 : 38.0
        let peakFlickSpeedThreshold: CGFloat = brush == .brushPen ? 980.0 : 1160.0

        var bestIndex: Int?
        var bestIntensity: CGFloat = 0
        var bestDir = SIMD2<Float>(1, 0)
        var bestLateral = SIMD2<Float>(0, 1)

        var prevHeading: CGFloat?
        var prevAngVel: CGFloat = 0

        for i in 1..<samples.count {
            let a = samples[i - 1]
            let b = samples[i]
            let dt = max(0.001, b.timestamp - a.timestamp)
            let dx = b.x - a.x
            let dy = b.y - a.y
            let dist = hypot(dx, dy)
            guard dist > 0.2 else { continue }
            let speed = dist / CGFloat(dt)
            let heading = atan2(dy, dx)

            var angAccel: CGFloat = 0
            if let lastHeading = prevHeading {
                var dTheta = heading - lastHeading
                while dTheta > .pi { dTheta -= 2.0 * .pi }
                while dTheta < -.pi { dTheta += 2.0 * .pi }
                let angVel = dTheta / CGFloat(dt)
                angAccel = abs(angVel - prevAngVel) / CGFloat(dt)
                prevAngVel = angVel
            }
            prevHeading = heading

            let passesCompound = (speed >= speedThreshold && angAccel >= angularAccelThreshold)
            let passesPeakFlick = (speed >= peakFlickSpeedThreshold && i >= samples.count - 4)
            if passesCompound || passesPeakFlick {
                let speedFactor = min(2.0, speed / speedThreshold)
                let accelFactor = min(2.0, max(0.4, angAccel / max(1.0, angularAccelThreshold)))
                let intensity = speedFactor * 0.65 + accelFactor * 0.35
                if intensity > bestIntensity {
                    bestIntensity = intensity
                    bestIndex = i
                    let len = Float(dist)
                    let dir = SIMD2<Float>(Float(dx) / len, Float(dy) / len)
                    bestDir = dir
                    bestLateral = SIMD2<Float>(-dir.y, dir.x)
                }
            }
        }

        guard let anchorIdx = bestIndex else {
            return []
        }

        var rng = DeterministicSplitMix64(uuid: strokeID, salt: UInt64(anchorIdx) &+ 0x51A7_7E21)
        let normalizedPower = Float(min(1.0, max(0.0, (bestIntensity - 0.85) / 1.15)))
        let dropletCount = max(3, min(12, 3 + Int((normalizedPower * 7.0 + rng.nextUnitFloat() * 3.0).rounded())))

        let anchorSample = samples[anchorIdx]
        let anchorPagePt = PDFPagePoint(x: anchorSample.x + translationOffset.x, y: anchorSample.y + translationOffset.y)
        let safeScale = max(0.05, Float(widthScale))
        let pageUnitsPerViewPt = 1.0 / safeScale
        let baseRadiusPage = Float(max(0.55, baseWidth * (brush == .brushPen ? 0.34 : 0.25)))
        let brushMode = brush.shaderBrushMode

        var verts: [StrokeMetalVertex] = []
        verts.reserveCapacity(dropletCount * 6)

        for _ in 0..<dropletCount {
            let forwardDist = rng.nextRange(Float(baseWidth) * 1.4, Float(baseWidth) * (5.2 + 5.8 * normalizedPower))
            let lateralSpread = rng.nextRange(-1.0, 1.0) * (Float(baseWidth) * 2.4 + forwardDist * 0.38)
            let dropPagePt = PDFPagePoint(
                x: anchorPagePt.x + CGFloat(bestDir.x * forwardDist + bestLateral.x * lateralSpread),
                y: anchorPagePt.y + CGFloat(bestDir.y * forwardDist + bestLateral.y * lateralSpread)
            )
            let dropViewPt = pointConverter(dropPagePt)
            let radiusPage = max(0.32, baseRadiusPage * rng.nextRange(0.45, 1.35))
            let radiusView = max(0.35, radiusPage * safeScale)
            let dropAlpha = colorSIMD.w * rng.nextRange(0.58, 0.96)
            let dropColor = SIMD4<Float>(colorSIMD.x, colorSIMD.y, colorSIMD.z, dropAlpha)
            let dropDeposit = rng.nextRange(0.65, 1.15)

            verts.append(contentsOf: buildAnalyticFullDisc(
                center: dropViewPt,
                pageCenter: SIMD2<Float>(Float(dropPagePt.x), Float(dropPagePt.y)),
                halfWidth: radiusView,
                pageUnitsPerViewPt: pageUnitsPerViewPt,
                aaPad: max(0.45, aaPadding),
                color: dropColor,
                inkDeposit: dropDeposit,
                brushMode: brushMode,
                flags: UInt32(STROKE_VERTEX_FLAG_SPLATTER)
            ))
        }

        return verts
    }

    public static func effectiveWidth(
        brush: StrokeBrushKind,
        baseWidth: CGFloat,
        force: CGFloat,
        speed: CGFloat,
        altitude: CGFloat,
        azimuth: CGFloat = 0,
        roll: CGFloat = 0,
        directionAngle: CGFloat = 0
    ) -> CGFloat {
        switch brush {
        case .highlighter:
            let nibAngle = (.pi / 6.0) + roll
            let rollMod = 0.86 + 0.24 * abs(sin(directionAngle - nibAngle))
            let tiltMod = 1.0 + max(0.0, (1.1 - altitude) * 0.08)
            return max(6.0, baseWidth * 4.5 * rollMod * tiltMod)
        case .fountainPen:
            // 扁头钢笔/书法笔锋旋转：由 Apple Pencil Pro rollAngle 与 azimuthAngle 共同决定扁刃法向
            let clampedForce = max(0.06, min(1.0, force))
            let nibAngle = (.pi / 4.0) + roll + azimuth * 0.18
            let directionalRatio = 0.34 + 0.82 * abs(sin(directionAngle - nibAngle))
            let pressureFactor = 0.42 + 1.18 * pow(clampedForce, 0.72)
            let speedNorm = min(1.0, speed / 1200.0)
            let speedFactor = 1.0 - 0.26 * speedNorm
            return max(0.7, baseWidth * 1.24 * directionalRatio * pressureFactor * speedFactor)
        case .brushPen:
            // 软毫毛笔：压感主导腹宽，低倾角卧锋+方位顺锋展宽，滚转调锋面
            let clampedForce = max(0.04, min(1.0, force))
            let pressureFactor = 0.28 + 1.56 * pow(clampedForce, 0.64)
            let speedNorm = min(1.0, speed / 1100.0)
            let speedFactor = 1.0 - 0.34 * speedNorm
            let tiltSpread = 1.0 + max(0.0, (1.15 - altitude) * 0.48)
            let rollFlair = 0.88 + 0.24 * abs(sin(directionAngle - (roll + azimuth * 0.25)))
            return max(0.75, baseWidth * 1.48 * pressureFactor * speedFactor * tiltSpread * rollFlair)
        case .graphitePencil:
            // 铅笔：低 altitude 侧锋排线显著展宽，配合方向与方位角呈现椭圆石墨接触面
            let clampedForce = max(0.05, min(1.0, force))
            let tiltRaw = max(0.0, 1.18 - altitude)
            let azimuthProj = 0.84 + 0.32 * abs(sin(directionAngle - azimuth))
            let tiltShading = 1.0 + tiltRaw * 1.45 * azimuthProj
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

    private static func buildAnalyticFullDisc(
        center: CGPoint,
        pageCenter: SIMD2<Float>,
        halfWidth: Float,
        pageUnitsPerViewPt: Float,
        aaPad: Float = 1.25,
        color: SIMD4<Float>,
        inkDeposit: Float,
        brushMode: UInt32,
        flags: UInt32
    ) -> [StrokeMetalVertex] {
        let outR = halfWidth + max(0.5, aaPad)
        let uvR = outR * pageUnitsPerViewPt
        let c = SIMD2<Float>(Float(center.x), Float(center.y))
        let tl = StrokeMetalVertex(position: c + SIMD2(-outR, -outR), color: color, localCoord: SIMD2(-outR, -outR), pageUV: pageCenter + SIMD2(-uvR, -uvR), halfWidth: halfWidth, inkDeposit: inkDeposit, brushMode: brushMode, flags: flags)
        let tr = StrokeMetalVertex(position: c + SIMD2(outR, -outR), color: color, localCoord: SIMD2(outR, -outR), pageUV: pageCenter + SIMD2(uvR, -uvR), halfWidth: halfWidth, inkDeposit: inkDeposit, brushMode: brushMode, flags: flags)
        let bl = StrokeMetalVertex(position: c + SIMD2(-outR, outR), color: color, localCoord: SIMD2(-outR, outR), pageUV: pageCenter + SIMD2(-uvR, uvR), halfWidth: halfWidth, inkDeposit: inkDeposit, brushMode: brushMode, flags: flags)
        let br = StrokeMetalVertex(position: c + SIMD2(outR, outR), color: color, localCoord: SIMD2(outR, outR), pageUV: pageCenter + SIMD2(uvR, uvR), halfWidth: halfWidth, inkDeposit: inkDeposit, brushMode: brushMode, flags: flags)
        return [tl, tr, bl, tr, br, bl]
    }

    private static func buildAnalyticHalfCap(
        center: CGPoint,
        pageCenter: SIMD2<Float>,
        outwardDir: SIMD2<Float>,
        halfWidth: Float,
        pageUnitsPerViewPt: Float,
        aaPad: Float,
        color: SIMD4<Float>,
        inkDeposit: Float,
        brushMode: UInt32
    ) -> [StrokeMetalVertex] {
        let outR = halfWidth + aaPad
        let perp = SIMD2<Float>(-outwardDir.y, outwardDir.x)
        let c = SIMD2<Float>(Float(center.x), Float(center.y))
        let dBL = perp * outR
        let dBR = -perp * outR
        let dTL = perp * outR + outwardDir * outR
        let dTR = -perp * outR + outwardDir * outR

        let vBaseLeft = StrokeMetalVertex(position: c + dBL, color: color, localCoord: SIMD2(0, -outR), pageUV: pageCenter + dBL * pageUnitsPerViewPt, halfWidth: halfWidth, inkDeposit: inkDeposit, brushMode: brushMode, flags: UInt32(STROKE_VERTEX_FLAG_NONE))
        let vBaseRight = StrokeMetalVertex(position: c + dBR, color: color, localCoord: SIMD2(0, outR), pageUV: pageCenter + dBR * pageUnitsPerViewPt, halfWidth: halfWidth, inkDeposit: inkDeposit, brushMode: brushMode, flags: UInt32(STROKE_VERTEX_FLAG_NONE))
        let vTipLeft = StrokeMetalVertex(position: c + dTL, color: color, localCoord: SIMD2(outR, -outR), pageUV: pageCenter + dTL * pageUnitsPerViewPt, halfWidth: halfWidth, inkDeposit: inkDeposit, brushMode: brushMode, flags: UInt32(STROKE_VERTEX_FLAG_NONE))
        let vTipRight = StrokeMetalVertex(position: c + dTR, color: color, localCoord: SIMD2(outR, outR), pageUV: pageCenter + dTR * pageUnitsPerViewPt, halfWidth: halfWidth, inkDeposit: inkDeposit, brushMode: brushMode, flags: UInt32(STROKE_VERTEX_FLAG_NONE))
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

    /// 判断笔迹末尾是否刻意停顿驻留（GoodNotes / Notability 标准的 Draw-and-Hold 规整手势），
    /// 彻底避免正常书写汉字、英文或公式时误触发自动图形规整。
    public static func hasEndOfStrokeHold(
        samples: [RawTouchSample],
        minimumDwellSeconds: TimeInterval = 0.36,
        maxDriftPoints: CGFloat = 6.5
    ) -> Bool {
        guard samples.count >= 4, let last = samples.last else { return false }
        var earliestWithinHoldTime = last.timestamp
        for sample in samples.reversed() {
            let d = hypot(sample.x - last.x, sample.y - last.y)
            if d <= maxDriftPoints {
                earliestWithinHoldTime = sample.timestamp
            } else {
                break
            }
        }
        return (last.timestamp - earliestWithinHoldTime) >= minimumDwellSeconds
    }

    public static func snapIfRecognizable(
        samples: [RawTouchSample],
        requireEndHold: Bool = false
    ) -> SnapResult? {
        guard samples.count >= 8 else { return nil }
        if requireEndHold && !hasEndOfStrokeHold(samples: samples) {
            return nil
        }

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
        // 过滤常规短字笔画（汉字横竖撇捺、英文字母 l/I/1/- 等通常 < 42pt）
        guard pathLen >= 42.0 else { return nil }

        // 1. 直线检测：首尾弦长严格贴合路径总长（>= 0.955），且最大偏离可控
        if chord >= 42.0, chord / pathLen >= 0.955 {
            let maxDeviation = maxDistanceFromSegment(samples: samples, a: start, b: end)
            if maxDeviation <= min(6.0, max(2.2, chord * 0.032)) {
                let interpolated = interpolatePolyline([start, end], pointsPerEdge: 18, baseSample: samples[0], endTimestamp: samples[samples.count - 1].timestamp)
                return SnapResult(kind: .line, samples: interpolated)
            }
        }

        // 闭合形状判定：外接框足够大（避免把汉字“口/日/O/0”误变图形）且首尾明显闭合
        let boxW = maxX - minX
        let boxH = maxY - minY
        let diag = hypot(boxW, boxH)
        let boxPerimeter = 2.0 * (boxW + boxH)
        guard diag >= 48.0,
              boxW >= 18.0,
              boxH >= 18.0,
              chord <= min(22.0, diag * 0.22),
              pathLen >= boxPerimeter * 0.68,
              pathLen <= boxPerimeter * 1.35 else {
            return nil
        }

        // 2. 椭圆/圆检测：各点到外接中心椭圆方程误差极小且无尖角折返
        let cx = (minX + maxX) * 0.5
        let cy = (minY + maxY) * 0.5
        let rx = max(9.0, boxW * 0.5)
        let ry = max(9.0, boxH * 0.5)
        var radialErrors: [CGFloat] = []
        radialErrors.reserveCapacity(samples.count)
        for s in samples {
            let nx = (s.x - cx) / rx
            let ny = (s.y - cy) / ry
            radialErrors.append(abs(hypot(nx, ny) - 1.0))
        }
        let meanRadialErr = radialErrors.reduce(0, +) / CGFloat(radialErrors.count)
        let sortedRadial = radialErrors.sorted()
        let p90RadialErr = sortedRadial[min(sortedRadial.count - 1, Int(Double(sortedRadial.count) * 0.90))]
        if meanRadialErr < 0.115 && p90RadialErr < 0.24 {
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

        // 3. 矩形检测：各点贴近外接框四条边，且四条边均须实际被笔迹覆盖（防 U/L/口 误判）
        var edgeErrors: CGFloat = 0
        let edgeTol = min(5.5, max(2.5, diag * 0.048))
        var hitLeft = 0
        var hitRight = 0
        var hitTop = 0
        var hitBottom = 0
        for s in samples {
            let dLeft = abs(s.x - minX)
            let dRight = abs(s.x - maxX)
            let dBottom = abs(s.y - minY)
            let dTop = abs(s.y - maxY)
            let dMin = min(min(dLeft, dRight), min(dBottom, dTop))
            edgeErrors += dMin
            if dLeft <= edgeTol { hitLeft += 1 }
            if dRight <= edgeTol { hitRight += 1 }
            if dBottom <= edgeTol { hitBottom += 1 }
            if dTop <= edgeTol { hitTop += 1 }
        }
        let allFourSidesCovered = hitLeft >= 2 && hitRight >= 2 && hitTop >= 2 && hitBottom >= 2
        if allFourSidesCovered && (edgeErrors / CGFloat(samples.count)) <= edgeTol {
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
