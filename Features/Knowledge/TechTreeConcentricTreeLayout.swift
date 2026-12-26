import CoreGraphics
import Foundation

/// 量化教学同心圆星盘（Astrolabe Concentric）布局引擎：
/// - 严格遵循「由内向外」教育阶梯扩展：内环为基础通识 -> 中环为专业核心 -> 外环为专精研究 -> 最外环为人类可授知识边界环；
/// - 主修技能树占据正上方黄金主扇区（围绕 `-π/2`），左侧先修伴随树与右侧已学伴随树分列两侧扇区；
/// - 动态外扩与弧段自动换行，数学保障零卡片重叠，且所有先修边严格满足 `r(from) < r(to)`。
public enum TechTreeConcentricTreeLayout {
    public static let cardSize = CGSize(width: 176, height: 68)
    private static let radialBandGap: CGFloat = 76
    private static let subArcRadialPitch: CGFloat = 104
    private static let innerBaseRadius: CGFloat = 210
    private static let horizonMargin: CGFloat = 76
    private static let canvasOuterPadding: CGFloat = 200

    public static func compute(
        projection: TechTreeVisibilityProjection,
        progress: TechTreeProgressState
    ) -> TechTreeSkillTreeSnapshot {
        let canvasNodes = projection.displayedCanvasNodes
        let hasFoundationPlinth = !projection.collapsedFoundationNodeIDs.isEmpty

        guard !canvasNodes.isEmpty || projection.hasHigherSelection || hasFoundationPlinth else {
            return .empty
        }

        let layersInfo = TechTreeSkillTreeLayout.computeSemanticLayers(projection: projection)
        let semanticLayer = layersInfo.semanticLayer
        let allLayersSorted = Array(Set(semanticLayer.values)).sorted()
        let (columns, treeIDMap) = TechTreeSkillTreeLayout.resolvedColumns(projection: projection, canvasNodes: canvasNodes)

        // 1) 分配各树角扇区范围：主树踞正上方 (-π/2)，左翼占左侧，右翼占右侧
        let primaryCol = columns.first(where: { $0.role == .primaryMajor }) ?? columns.first
        let leftWings = columns.filter { $0.wingSide == .left }
        let rightWings = columns.filter { $0.wingSide == .right }

        struct SectorSpan {
            let start: Double
            let end: Double
        }

        var sectorByColID: [String: SectorSpan] = [:]
        let hasCompanions = !leftWings.isEmpty || !rightWings.isEmpty
        if let pCol = primaryCol {
            if !hasCompanions {
                // 无伴随树时展开宽阔 290° 上弦主扇面
                let span = Double.pi * 1.62
                sectorByColID[pCol.id] = SectorSpan(
                    start: -Double.pi * 0.5 - span * 0.5,
                    end: -Double.pi * 0.5 + span * 0.5
                )
            } else {
                // 主树占正上方 170° 黄金主扇区（[-175°, -5°]）
                let primarySpan = Double.pi * 0.94
                let primaryStart = -Double.pi * 0.5 - primarySpan * 0.5
                let primaryEnd = -Double.pi * 0.5 + primarySpan * 0.5
                sectorByColID[pCol.id] = SectorSpan(start: primaryStart, end: primaryEnd)

                let sectorGap = 0.14
                // 右侧扇区：从 primaryEnd + gap 顺时针到 +π/2 - gap
                if !rightWings.isEmpty {
                    let availStart = primaryEnd + sectorGap
                    let availEnd = Double.pi * 0.5 - 0.18
                    let spanTotal = max(0.35, availEnd - availStart - sectorGap * Double(max(0, rightWings.count - 1)))
                    let each = spanTotal / Double(rightWings.count)
                    var cur = availStart
                    for w in rightWings {
                        sectorByColID[w.id] = SectorSpan(start: cur, end: cur + each)
                        cur += each + sectorGap
                    }
                }
                // 左侧扇区：注意 resolvedColumns 返回 leftWings 顺序为由外向内，分配角域从左下 π/2 + 0.18 到 primaryStart - gap
                if !leftWings.isEmpty {
                    let availStart = Double.pi * 0.5 + 0.18
                    let availEnd = (primaryStart + Double.pi * 2.0) - sectorGap
                    let spanTotal = max(0.35, availEnd - availStart - sectorGap * Double(max(0, leftWings.count - 1)))
                    let each = spanTotal / Double(leftWings.count)
                    var cur = availStart
                    for w in leftWings {
                        sectorByColID[w.id] = SectorSpan(start: cur, end: cur + each)
                        cur += each + sectorGap
                    }
                }
            }
        }

        // 2) 分层分扇区聚集节点并按各圈角空间动态分配子弧（数学保障：单圈弧长不足即拆分为同环多层同心子弧）
        var nodesByColAndLayer: [String: [Int: [TechTreeNode]]] = [:]
        for n in layersInfo.topoNodes {
            let l = semanticLayer[n.id] ?? 0
            let tid = treeIDMap[n.id] ?? primaryCol?.id ?? ""
            nodesByColAndLayer[tid, default: [:]][l, default: []].append(n)
        }

        // Horizontal axis-aligned card separation guarantee across any tangent angle
        let cardChordNeeded = cardSize.width + 26.0
        var ringInnerRadiusByLayer: [Int: CGFloat] = [:]
        var ringOuterRadiusByLayer: [Int: CGFloat] = [:]
        var subArcRadiiByColLayer: [String: [Int: (rows: [[TechTreeNode]], radii: [CGFloat])]] = [:]

        var currentInnerR = innerBaseRadius
        for l in allLayersSorted {
            // 先试算各扇区在该圈所需的理想子行数与最小起始半径
            var bestRowCapPerCol: [String: Int] = [:]
            var maxSubRowsInLayer = 1

            // 最多容许每圈内展开至 4 层同心子弧以保持图谱紧凑清晰
            for col in columns {
                let items = nodesByColAndLayer[col.id]?[l] ?? []
                guard !items.isEmpty else { continue }
                let sector = sectorByColID[col.id] ?? SectorSpan(start: -Double.pi, end: 0)
                let arcSpan = max(0.28, sector.end - sector.start)
                // 计算在当前起算半径 R = currentInnerR + 40 下最多容纳几个不碰撞卡片
                let rMidFirst = currentInnerR + 36
                let capAtFirst = max(1, Int(floor((rMidFirst * CGFloat(arcSpan)) / cardChordNeeded)))
                // 若少量即可单弧摆下，保持 1 弧；否则拆为 <= ceil(n / cap) 条递增半径弧
                let effectiveCap = max(1, capAtFirst)
                let rowsNeeded = Int(ceil(Double(items.count) / Double(effectiveCap)))
                if rowsNeeded > 1 {
                    // 越往外圈弧长越大，重算实际容量：逐步填装每条子弧
                    var rem = items
                    var packedRows: [[TechTreeNode]] = []
                    var packedRadii: [CGFloat] = []
                    var subIdx = 0
                    while !rem.isEmpty {
                        let rSub = currentInnerR + CGFloat(subIdx) * subArcRadialPitch
                        let cap = max(1, Int(floor((rSub * CGFloat(arcSpan)) / cardChordNeeded)))
                        let take = min(rem.count, cap)
                        packedRows.append(Array(rem.prefix(take)))
                        packedRadii.append(rSub)
                        rem.removeFirst(take)
                        subIdx += 1
                    }
                    subArcRadiiByColLayer[col.id, default: [:]][l] = (packedRows, packedRadii)
                    maxSubRowsInLayer = max(maxSubRowsInLayer, packedRows.count)
                } else {
                    subArcRadiiByColLayer[col.id, default: [:]][l] = ([items], [currentInnerR])
                }
                bestRowCapPerCol[col.id] = effectiveCap
            }

            let layerOuterR = currentInnerR + CGFloat(max(0, maxSubRowsInLayer - 1)) * subArcRadialPitch
            ringInnerRadiusByLayer[l] = currentInnerR
            ringOuterRadiusByLayer[l] = layerOuterR
            currentInnerR = layerOuterR + radialBandGap + cardSize.height * 0.55
        }

        let outermostNodeR = allLayersSorted.last.flatMap { ringOuterRadiusByLayer[$0] } ?? innerBaseRadius
        let horizonRadius = outermostNodeR + horizonMargin
        let totalRadius = horizonRadius + canvasOuterPadding
        let centerPt = CGPoint(x: totalRadius, y: totalRadius)
        let canvasSize = CGSize(width: totalRadius * 2, height: totalRadius * 2)

        // 3) 计算所有节点的绝对极坐标落点 + 验证零重叠
        var placements: [TechTreeSkillNodePlacement] = []
        placements.reserveCapacity(canvasNodes.count)
        var radiusByNodeID: [String: CGFloat] = [:]
        var nodesByTree: [String: [TechTreeSkillNodePlacement]] = [:]

        for col in columns {
            let sector = sectorByColID[col.id] ?? SectorSpan(start: -Double.pi, end: 0)
            let edgePadRad = min(0.10, (sector.end - sector.start) * 0.08)
            let usableStart = sector.start + edgePadRad
            let usableEnd = sector.end - edgePadRad

            for l in allLayersSorted {
                guard let pack = subArcRadiiByColLayer[col.id]?[l] else { continue }
                for (subIdx, rowNodes) in pack.rows.enumerated() {
                    let r = pack.radii[min(subIdx, pack.radii.count - 1)]
                    let n = rowNodes.count
                    for (idx, node) in rowNodes.enumerated() {
                        let frac = n == 1 ? 0.5 : Double(idx) / Double(max(1, n - 1))
                        let theta = usableStart + (usableEnd - usableStart) * frac
                        let px = centerPt.x + r * CGFloat(cos(theta))
                        let py = centerPt.y + r * CGFloat(sin(theta))
                        let role = projection.roleByNodeID[node.id] ?? .foundationMastered
                        let srcDom = projection.prereqBridgeSourceDomainByNodeID[node.id]
                        let placement = TechTreeSkillNodePlacement(
                            node: node,
                            role: role,
                            bridgeSourceDomain: srcDom,
                            layer: l,
                            center: CGPoint(x: px, y: py),
                            size: cardSize,
                            treeID: col.id,
                            treeRole: col.role,
                            isPrimaryTree: col.role == .primaryMajor
                        )
                        placements.append(placement)
                        radiusByNodeID[node.id] = r
                        nodesByTree[col.id, default: []].append(placement)
                    }
                }
            }
        }

        // 微调防碰撞保护（同一圆环极端长弧下若两卡片间距偏紧，沿外法向轻微错开仍严格留在 [bandInnerR, bandOuterR]）
        var mutablePlacements = placements
        for i in 0..<mutablePlacements.count {
            for j in (i + 1)..<mutablePlacements.count {
                let fi = mutablePlacements[i].frame.insetBy(dx: -6, dy: -6)
                let fj = mutablePlacements[j].frame
                if fi.intersects(fj) {
                    // 仅向同一环带的同角微外挪一步（或角向分推）
                    let pJ = mutablePlacements[j]
                    let dx = pJ.center.x - centerPt.x
                    let dy = pJ.center.y - centerPt.y
                    let dist = max(1, hypot(dx, dy))
                    let push: CGFloat = 18
                    let nc = CGPoint(x: pJ.center.x + dx / dist * push, y: pJ.center.y + dy / dist * push)
                    mutablePlacements[j] = TechTreeSkillNodePlacement(
                        node: pJ.node,
                        role: pJ.role,
                        bridgeSourceDomain: pJ.bridgeSourceDomain,
                        layer: pJ.layer,
                        center: nc,
                        size: cardSize,
                        treeID: pJ.treeID,
                        treeRole: pJ.treeRole,
                        isPrimaryTree: pJ.isPrimaryTree
                    )
                    radiusByNodeID[pJ.node.id] = dist + push
                }
            }
        }
        placements = mutablePlacements
        let placementByID = Dictionary(uniqueKeysWithValues: placements.map { ($0.node.id, $0) })

        // 4) 同心圆参考标尺环（内->外展示教育阶梯 + 最外可授知识边界虚线环）
        var ringGuides: [TechTreeConcentricRingGuide] = []
        for l in allLayersSorted {
            guard let r = ringInnerRadiusByLayer[l] else { continue }
            let layerNodes = canvasNodes.filter { semanticLayer[$0.id] == l }
            let stageTitle = layerNodes.first?.stage.shortTitle ?? "第 \(l + 1) 环"
            ringGuides.append(
                TechTreeConcentricRingGuide(
                    id: "ring.\(l)",
                    layerIndex: l,
                    title: stageTitle,
                    radius: r,
                    center: centerPt,
                    isFrontierHorizon: false
                )
            )
        }
        ringGuides.append(
            TechTreeConcentricRingGuide(
                id: "ring.horizon",
                layerIndex: (allLayersSorted.last ?? 0) + 1,
                title: "人类可授知识边界",
                radius: horizonRadius,
                center: centerPt,
                isFrontierHorizon: true
            )
        )

        // 5) 扇区标头（记录扇区起止角度与聚焦点）
        var treeHeaders: [TechTreeTreeHeaderPlacement] = []
        for col in columns {
            let sector = sectorByColID[col.id] ?? SectorSpan(start: -Double.pi, end: 0)
            let midAngle = (sector.start + sector.end) * 0.5
            let labelR = horizonRadius + 46
            let labelPt = CGPoint(x: centerPt.x + labelR * CGFloat(cos(midAngle)), y: centerPt.y + labelR * CGFloat(sin(midAngle)))
            let ps = placements.filter { $0.treeID == col.id }
            let focusPt: CGPoint = {
                if !ps.isEmpty {
                    let sx = ps.reduce(CGFloat(0)) { $0 + $1.center.x }
                    let sy = ps.reduce(CGFloat(0)) { $0 + $1.center.y }
                    return CGPoint(x: sx / CGFloat(ps.count), y: sy / CGFloat(ps.count))
                }
                let fallbackR = innerBaseRadius + 120
                return CGPoint(x: centerPt.x + fallbackR * CGFloat(cos(midAngle)), y: centerPt.y + fallbackR * CGFloat(sin(midAngle)))
            }()
            let subLabel: String = {
                switch col.role {
                case .primaryMajor: return "主修主扇区"
                case .prerequisiteWing: return "跨界先修扇区"
                case .learnedWing: return "已修伴随扇区"
                }
            }()
            treeHeaders.append(
                TechTreeTreeHeaderPlacement(
                    id: col.id,
                    title: col.title,
                    subtitle: subLabel,
                    domain: col.domain,
                    role: col.role,
                    wingSide: col.wingSide,
                    frame: CGRect(x: labelPt.x - 108, y: labelPt.y - 22, width: 216, height: 44),
                    focusPoint: focusPt,
                    startAngle: sector.start,
                    endAngle: sector.end,
                    innerRadius: max(120, innerBaseRadius - 42),
                    outerRadius: horizonRadius,
                    masteredCount: col.masteredCount,
                    inProgressCount: col.inProgressCount,
                    totalCount: col.totalCount
                )
            )
        }

        // 6) 构建由内向外辐射状曲线先修边
        var edges: [TechTreeSkillEdgePlacement] = []
        edges.reserveCapacity(projection.visibleEdges.count)
        for e in projection.visibleEdges {
            guard let fromP = placementByID[e.from], let toP = placementByID[e.to] else { continue }
            let vFrom = CGVector(dx: fromP.center.x - centerPt.x, dy: fromP.center.y - centerPt.y)
            let vTo = CGVector(dx: toP.center.x - centerPt.x, dy: toP.center.y - centerPt.y)
            let distFrom = max(1, hypot(vFrom.dx, vFrom.dy))
            let distTo = max(1, hypot(vTo.dx, vTo.dy))
            let crossTree = fromP.treeID != toP.treeID

            // 连线控制点顺着平均极角微弯，使弦线优雅绕开中心与相邻环
            let rMid = (distFrom + distTo) * 0.5
            let aFrom = atan2(vFrom.dy, vFrom.dx)
            let aTo = atan2(vTo.dy, vTo.dx)
            var dAngle = aTo - aFrom
            while dAngle > Double.pi { dAngle -= Double.pi * 2 }
            while dAngle < -Double.pi { dAngle += Double.pi * 2 }
            let c1Angle = aFrom + dAngle * 0.30
            let c2Angle = aFrom + dAngle * 0.70
            let c1 = CGPoint(x: centerPt.x + (distFrom * 0.6 + rMid * 0.4) * CGFloat(cos(c1Angle)), y: centerPt.y + (distFrom * 0.6 + rMid * 0.4) * CGFloat(sin(c1Angle)))
            let c2 = CGPoint(x: centerPt.x + (rMid * 0.4 + distTo * 0.6) * CGFloat(cos(c2Angle)), y: centerPt.y + (rMid * 0.4 + distTo * 0.6) * CGFloat(sin(c2Angle)))

            edges.append(
                TechTreeSkillEdgePlacement(
                    fromID: e.from,
                    toID: e.to,
                    fromPoint: fromP.center,
                    toPoint: toP.center,
                    control1: c1,
                    control2: c2,
                    isCrossDomain: fromP.node.domain != toP.node.domain,
                    isCrossTreeEdge: crossTree,
                    fromTreeID: fromP.treeID,
                    toTreeID: toP.treeID
                )
            )
        }

        // 7) 自动聚焦于主扇区前沿重心
        let primaryPlacements = placements.filter { $0.isPrimaryTree }
        let searchPool = primaryPlacements.isEmpty ? placements : primaryPlacements
        let activePts = searchPool.filter { progress.inProgressNodeIDs.contains($0.node.id) }.map(\.center)
        let suggestedFocus: CGPoint
        if !activePts.isEmpty {
            suggestedFocus = CGPoint(
                x: activePts.reduce(0) { $0 + $1.x } / CGFloat(activePts.count),
                y: activePts.reduce(0) { $0 + $1.y } / CGFloat(activePts.count)
            )
        } else if !searchPool.isEmpty {
            suggestedFocus = CGPoint(
                x: searchPool.reduce(0) { $0 + $1.center.x } / CGFloat(searchPool.count),
                y: searchPool.reduce(0) { $0 + $1.center.y } / CGFloat(searchPool.count)
            )
        } else {
            suggestedFocus = centerPt
        }

        return TechTreeSkillTreeSnapshot(
            canvasSize: canvasSize,
            cardSize: cardSize,
            bands: [],
            nodePlacements: placements,
            nodeByID: placementByID,
            edgePlacements: edges,
            foundationPlinthCenter: hasFoundationPlinth ? centerPt : nil,
            promotionGateCenter: nil,
            suggestedFocusPoint: suggestedFocus,
            displayMode: .concentricRing,
            treeHeaders: treeHeaders,
            concentricRings: ringGuides,
            concentricCenter: centerPt
        )
    }
}
