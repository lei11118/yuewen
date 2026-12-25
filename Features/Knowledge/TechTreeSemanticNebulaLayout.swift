import CoreGraphics
import Foundation

// MARK: - 非同心圆多尺度语义知识星云布局引擎（24 学科应力图 × 186 门户分支岛 × 空洞轮廓）

extension TechTreeLayoutEngine {

    private struct SubfieldBucket {
        let id: String
        let discipline: TechTreeDomain
        let spec: TechTreeSubfieldSpec?
        var nodes: [TechTreeNode]
        var nodeIDs: Set<String>
    }

    private struct GridHalfKey: Hashable {
        let ix: Int
        let iy: Int
    }

    private struct ContourSegment {
        let a: GridHalfKey
        let b: GridHalfKey
        let pa: CGPoint
        let pb: CGPoint
    }

    public static func computeSemanticNebulaLayout(for graph: TechTreeGraph) -> TechTreeLayoutSnapshot {
        let orderedNodes = graph.topologicalOrder()
        let nodeByID = Dictionary(uniqueKeysWithValues: orderedNodes.map { ($0.id, $0) })

        var prereqsByID: [String: [String]] = [:]
        var outgoingByID: [String: [String]] = [:]
        prereqsByID.reserveCapacity(orderedNodes.count)
        outgoingByID.reserveCapacity(orderedNodes.count)
        for n in orderedNodes {
            prereqsByID[n.id] = []
            outgoingByID[n.id] = []
        }
        for n in orderedNodes {
            var seen = Set<String>()
            for pID in n.prerequisiteIDs where nodeByID[pID] != nil && pID != n.id && seen.insert(pID).inserted {
                prereqsByID[n.id, default: []].append(pID)
                outgoingByID[pID, default: []].append(n.id)
            }
        }

        // 1. 按 24 大学科聚合节点（学科是星域大陆，不再作为中心核心节点）
        var nodesByDiscipline: [TechTreeDomain: [TechTreeNode]] = [:]
        for n in orderedNodes {
            nodesByDiscipline[n.domain, default: []].append(n)
        }
        let activeDomains = TechTreeDomain.allCases.filter { !(nodesByDiscipline[$0] ?? []).isEmpty }
        let domainCount = activeDomains.count
        let domainIndex: [TechTreeDomain: Int] = Dictionary(uniqueKeysWithValues: activeDomains.enumerated().map { ($0.element, $0.offset) })

        // 2. 构建跨学科前驱联系权重矩阵，并以 Kamada-Kawai 应力极小化 + 大陆分离计算非同心排布
        var discCrossCounts = Array(repeating: Array(repeating: 0.0, count: domainCount), count: domainCount)
        var discConnectivity = Array(repeating: 0.0, count: domainCount)
        for n in orderedNodes {
            guard let di = domainIndex[n.domain] else { continue }
            for pID in prereqsByID[n.id] ?? [] {
                guard let pNode = nodeByID[pID], let dj = domainIndex[pNode.domain], di != dj else { continue }
                discCrossCounts[di][dj] += 1.0
                discCrossCounts[dj][di] += 1.0
                discConnectivity[di] += 1.0
                discConnectivity[dj] += 1.0
            }
        }

        var discRadii = Array(repeating: CGFloat(300), count: domainCount)
        for i in 0..<domainCount {
            let cnt = Double(nodesByDiscipline[activeDomains[i]]?.count ?? 1)
            discRadii[i] = CGFloat(235.0 + sqrt(cnt) * 52.0)
        }

        let discCenters = placeMacroDisciplines(
            count: domainCount,
            radii: discRadii,
            crossCounts: discCrossCounts,
            connectivity: discConnectivity
        )
        var discCenterByDomain: [TechTreeDomain: CGPoint] = [:]
        var discRadiusByDomain: [TechTreeDomain: CGFloat] = [:]
        for i in 0..<domainCount {
            discCenterByDomain[activeDomains[i]] = discCenters[i]
            discRadiusByDomain[activeDomains[i]] = discRadii[i]
        }

        // 3. 按研究分支 subfieldID 分组，并在各学科内部以跨学科门户（Portal）力学+互斥碰撞安置分支岛屿
        var sfBucketsByID: [String: SubfieldBucket] = [:]
        var orderedSubfieldIDs: [String] = []
        var sfIDOfNode: [String: String] = [:]
        sfIDOfNode.reserveCapacity(orderedNodes.count)

        for n in orderedNodes {
            let sfKey = n.subfieldID.isEmpty ? "\(n.domain.rawValue)::\(n.researchDirection)" : n.subfieldID
            sfIDOfNode[n.id] = sfKey
            if sfBucketsByID[sfKey] == nil {
                sfBucketsByID[sfKey] = SubfieldBucket(
                    id: sfKey,
                    discipline: n.domain,
                    spec: graph.subfield(for: sfKey),
                    nodes: [n],
                    nodeIDs: [n.id]
                )
                orderedSubfieldIDs.append(sfKey)
            } else {
                sfBucketsByID[sfKey]!.nodes.append(n)
                sfBucketsByID[sfKey]!.nodeIDs.insert(n.id)
            }
        }
        orderedSubfieldIDs.sort { a, b in
            let sa = sfBucketsByID[a]!
            let sb = sfBucketsByID[b]!
            if sa.discipline.sortIndex != sb.discipline.sortIndex {
                return sa.discipline.sortIndex < sb.discipline.sortIndex
            }
            let oa = sa.spec?.order ?? 999
            let ob = sb.spec?.order ?? 999
            return oa == ob ? a < b : oa < ob
        }

        var sfRadiusByID: [String: CGFloat] = [:]
        for sfID in orderedSubfieldIDs {
            let cnt = Double(sfBucketsByID[sfID]!.nodes.count)
            sfRadiusByID[sfID] = CGFloat(105.0 + sqrt(cnt) * 32.0)
        }

        var sfCenterByID = placeSubfieldIslands(
            activeDomains: activeDomains,
            orderedSubfieldIDs: orderedSubfieldIDs,
            sfBucketsByID: sfBucketsByID,
            sfRadiusByID: sfRadiusByID,
            discCenterByDomain: discCenterByDomain,
            discRadiusByDomain: discRadiusByDomain,
            sfIDOfNode: sfIDOfNode,
            nodeByID: nodeByID,
            prereqsByID: prereqsByID,
            outgoingByID: outgoingByID
        )

        // 4. 在各分支岛内按局域拓扑序 + 多分支张角排布统一专题节点，并做 28 轮弹簧+空间哈希绝对零重叠弛豫
        var rawPositions = placeAndRelaxTopicNodes(
            orderedNodes: orderedNodes,
            orderedSubfieldIDs: orderedSubfieldIDs,
            sfBucketsByID: sfBucketsByID,
            sfCenterByID: sfCenterByID,
            sfRadiusByID: sfRadiusByID,
            discCenterByDomain: discCenterByDomain,
            discRadiusByDomain: discRadiusByDomain,
            sfIDOfNode: sfIDOfNode,
            nodeByID: nodeByID,
            prereqsByID: prereqsByID,
            outgoingByID: outgoingByID
        )

        // 5. 世界坐标系平移归正（左上角留出 320pt 宇宙安全留白）
        var minX = CGFloat.greatestFiniteMagnitude
        var minY = CGFloat.greatestFiniteMagnitude
        var maxX = -CGFloat.greatestFiniteMagnitude
        var maxY = -CGFloat.greatestFiniteMagnitude
        for pt in rawPositions.values {
            minX = min(minX, pt.x)
            minY = min(minY, pt.y)
            maxX = max(maxX, pt.x)
            maxY = max(maxY, pt.y)
        }
        if minX == .greatestFiniteMagnitude {
            minX = 0; minY = 0; maxX = 800; maxY = 600
        }

        let padding: CGFloat = 320.0
        let shiftX = padding - minX
        let shiftY = padding - minY
        let canvasSize = CGSize(
            width: max(1200, (maxX - minX) + padding * 2.0),
            height: max(900, (maxY - minY) + padding * 2.0)
        )

        for nid in rawPositions.keys {
            let p = rawPositions[nid]!
            rawPositions[nid] = CGPoint(x: p.x + shiftX, y: p.y + shiftY)
        }
        for dom in discCenterByDomain.keys {
            let c = discCenterByDomain[dom]!
            discCenterByDomain[dom] = CGPoint(x: c.x + shiftX, y: c.y + shiftY)
        }
        for sfID in sfCenterByID.keys {
            let c = sfCenterByID[sfID]!
            sfCenterByID[sfID] = CGPoint(x: c.x + shiftX, y: c.y + shiftY)
        }

        let worldCenter = CGPoint(x: canvasSize.width * 0.5, y: canvasSize.height * 0.5)

        // 构建统一尺寸的 TechTreeNodeLayout（无画布二级卫星豆，satelliteUnitsByNode = [:]）
        let unifiedNodeSize = CGSize(width: 44.0, height: 44.0)
        var nodeLayouts: [TechTreeNodeLayout] = []
        nodeLayouts.reserveCapacity(orderedNodes.count)
        var layoutByID: [String: TechTreeNodeLayout] = [:]
        layoutByID.reserveCapacity(orderedNodes.count)

        for (idx, node) in orderedNodes.enumerated() {
            let pos = rawPositions[node.id] ?? worldCenter
            let nl = TechTreeNodeLayout(
                nodeID: node.id,
                position: pos,
                size: unifiedNodeSize,
                layer: node.stage.rawValue,
                lane: idx,
                domain: node.domain,
                subfieldID: sfIDOfNode[node.id],
                tier: node.tier
            )
            nodeLayouts.append(nl)
            layoutByID[node.id] = nl
        }

        // 6. 构建有向贝塞尔依附边 + 宏观学科桥接光束
        var edgeLayouts: [TechTreeEdgeLayout] = []
        edgeLayouts.reserveCapacity(orderedNodes.count * 2)
        var bridgeBucket: [String: (TechTreeDomain, TechTreeDomain, Int)] = [:]

        for node in orderedNodes {
            guard let targetLayout = layoutByID[node.id] else { continue }
            for prereqID in prereqsByID[node.id] ?? [] {
                guard let sourceLayout = layoutByID[prereqID],
                      let sourceNode = nodeByID[prereqID] else { continue }

                let p0 = sourceLayout.position
                let p1 = targetLayout.position
                let isCrossDomain = sourceNode.domain != node.domain
                let isCrossSubfield = sfIDOfNode[prereqID] != sfIDOfNode[node.id]

                let dx = p1.x - p0.x
                let dy = p1.y - p0.y
                let dist = max(1.0, hypot(dx, dy))
                let nx = -dy / dist
                let ny = dx / dist
                let bend: CGFloat = isCrossDomain ? min(72.0, dist * 0.14) : (isCrossSubfield ? min(36.0, dist * 0.11) : min(18.0, dist * 0.08))

                let midX = (p0.x + p1.x) * 0.5
                let midY = (p0.y + p1.y) * 0.5
                let c1 = CGPoint(x: p0.x + (midX - p0.x) * 0.65 + nx * bend, y: p0.y + (midY - p0.y) * 0.65 + ny * bend)
                let c2 = CGPoint(x: p1.x + (midX - p1.x) * 0.65 + nx * bend, y: p1.y + (midY - p1.y) * 0.65 + ny * bend)

                edgeLayouts.append(
                    TechTreeEdgeLayout(
                        fromID: prereqID,
                        toID: node.id,
                        fromPoint: p0,
                        toPoint: p1,
                        control1: c1,
                        control2: c2,
                        isCrossDomain: isCrossDomain
                    )
                )

                if isCrossDomain {
                    let d1 = sourceNode.domain
                    let d2 = node.domain
                    let a = d1.rawValue < d2.rawValue ? d1 : d2
                    let b = d1.rawValue < d2.rawValue ? d2 : d1
                    let key = "\(a.rawValue)<->\(b.rawValue)"
                    let prev = bridgeBucket[key]?.2 ?? 0
                    bridgeBucket[key] = (a, b, prev + 1)
                }
            }
        }

        // 7. 使用 Marching Squares 标量密度场为 24 大学科与 186 研究分支生成带内部空洞的平滑星域边界轮廓
        var macroTerritories: [TechTreeTerritoryContour] = []
        macroTerritories.reserveCapacity(activeDomains.count)
        var macroCentroidByDomain: [TechTreeDomain: CGPoint] = [:]

        for dom in activeDomains {
            let nodes = nodesByDiscipline[dom] ?? []
            let pts = nodes.compactMap { layoutByID[$0.id]?.position }
            let frontiers = nodes.filter { $0.isTeachableFrontierEdge || $0.tier == .frontier }.compactMap { layoutByID[$0.id]?.position }
            let extracted = extractNebulaContours(
                points: pts,
                gridStep: 44.0,
                sigma: 74.0,
                threshold: 0.145,
                smoothingPasses: 2
            )
            let apexIDs = nodes.filter { $0.isDirectionApex || $0.tier == .frontier }.map(\.id)
            let subfieldsCount = graph.subfields(for: dom).count
            macroCentroidByDomain[dom] = extracted.centroid
            macroTerritories.append(
                TechTreeTerritoryContour(
                    id: dom.rawValue,
                    discipline: dom,
                    subfieldID: nil,
                    title: dom.title,
                    englishTitle: dom.englishSubtitle,
                    classificationCode: dom.shortTitle,
                    accentHex: dom.accentHex,
                    unsolvedFrontierSummary: "\(dom.title)共包含 \(subfieldsCount) 个研究子分支与 \(apexIDs.count) 个教学边界前沿。",
                    outerPolygons: extracted.outers,
                    holePolygons: extracted.holes,
                    centroid: extracted.centroid,
                    boundingRect: extracted.boundingRect,
                    nodeCount: nodes.count,
                    apexNodeIDs: apexIDs,
                    frontierMarkers: frontiers
                )
            )
        }

        var subfieldTerritories: [TechTreeTerritoryContour] = []
        subfieldTerritories.reserveCapacity(orderedSubfieldIDs.count)
        var directionClusters: [TechTreeDirectionClusterLayout] = []
        directionClusters.reserveCapacity(orderedSubfieldIDs.count)

        for sfID in orderedSubfieldIDs {
            let bucket = sfBucketsByID[sfID]!
            let pts = bucket.nodes.compactMap { layoutByID[$0.id]?.position }
            let frontiers = bucket.nodes.filter { $0.isTeachableFrontierEdge || $0.tier == .frontier }.compactMap { layoutByID[$0.id]?.position }
            let extracted = extractNebulaContours(
                points: pts,
                gridStep: 24.0,
                sigma: 46.0,
                threshold: 0.185,
                smoothingPasses: 2
            )
            let spec = bucket.spec
            let title = spec?.title ?? bucket.nodes.first?.researchDirection ?? sfID
            let enTitle = spec?.englishTitle ?? sfID
            let code = spec?.classificationCode ?? bucket.nodes.first?.disciplineCode ?? ""
            let hex = spec?.accentHex ?? bucket.discipline.accentHex
            let voidSummary = spec?.unsolvedFrontierSummary ?? bucket.nodes.first(where: { !$0.frontierVoidTopic.isEmpty })?.frontierVoidTopic ?? ""
            let apexIDs = bucket.nodes.filter { $0.isDirectionApex || $0.tier == .frontier }.map(\.id)

            subfieldTerritories.append(
                TechTreeTerritoryContour(
                    id: sfID,
                    discipline: bucket.discipline,
                    subfieldID: sfID,
                    title: title,
                    englishTitle: enTitle,
                    classificationCode: code,
                    accentHex: hex,
                    unsolvedFrontierSummary: voidSummary,
                    outerPolygons: extracted.outers,
                    holePolygons: extracted.holes,
                    centroid: extracted.centroid,
                    boundingRect: extracted.boundingRect,
                    nodeCount: bucket.nodes.count,
                    apexNodeIDs: apexIDs,
                    frontierMarkers: frontiers
                )
            )

            let approxR = max(60.0, hypot(extracted.boundingRect.width, extracted.boundingRect.height) * 0.5)
            directionClusters.append(
                TechTreeDirectionClusterLayout(
                    id: sfID,
                    domain: bucket.discipline,
                    disciplineCode: code,
                    firstLevelDiscipline: bucket.discipline.title,
                    researchDirection: title,
                    center: extracted.centroid,
                    startAngleRadians: 0,
                    endAngleRadians: .pi * 2.0,
                    innerRadius: 0,
                    outerRadius: approxR,
                    nodeCount: bucket.nodes.count,
                    apexNodeIDs: apexIDs
                )
            )
        }

        // 8. 构造宏观跨学科连桥光束
        var interDisciplineBridges: [TechTreeDisciplineBridge] = []
        interDisciplineBridges.reserveCapacity(bridgeBucket.count)
        for (_, item) in bridgeBucket.sorted(by: { $0.value.2 > $1.value.2 }) {
            let pA = macroCentroidByDomain[item.0] ?? discCenterByDomain[item.0] ?? worldCenter
            let pB = macroCentroidByDomain[item.1] ?? discCenterByDomain[item.1] ?? worldCenter
            let dx = pB.x - pA.x
            let dy = pB.y - pA.y
            let d = max(1.0, hypot(dx, dy))
            let nx = -dy / d
            let ny = dx / d
            let ctrl = CGPoint(x: (pA.x + pB.x) * 0.5 + nx * min(90.0, d * 0.09), y: (pA.y + pB.y) * 0.5 + ny * min(90.0, d * 0.09))
            interDisciplineBridges.append(
                TechTreeDisciplineBridge(
                    fromDiscipline: item.0,
                    toDiscipline: item.1,
                    fromPoint: pA,
                    toPoint: pB,
                    controlPoint: ctrl,
                    edgeCount: item.2
                )
            )
        }

        let maxSpanRadius = max(canvasSize.width, canvasSize.height) * 0.5

        return TechTreeLayoutSnapshot(
            graphID: graph.id,
            revision: graph.revision,
            direction: .concentricCloud,
            canvasSize: canvasSize,
            tierBands: [],
            domainZones: [],
            concentricRings: [],
            cloudSectors: [],
            directionClusters: directionClusters,
            macroTerritories: macroTerritories,
            subfieldTerritories: subfieldTerritories,
            interDisciplineBridges: interDisciplineBridges,
            cloudCenter: worldCenter,
            outerHorizonRadius: maxSpanRadius,
            nodeLayouts: nodeLayouts,
            edgeLayouts: edgeLayouts,
            satelliteUnitsByNode: [:]
        )
    }

    // MARK: - Phase 1: Kamada-Kawai 跨学科力学星域质心

    private static func placeMacroDisciplines(
        count: Int,
        radii: [CGFloat],
        crossCounts: [[Double]],
        connectivity: [Double]
    ) -> [CGPoint] {
        guard count > 0 else { return [] }
        if count == 1 { return [.zero] }

        // 计算跨学科最短图距用于全图应力弹簧平衡
        var distMatrix = Array(repeating: Array(repeating: 4.5, count: count), count: count)
        for i in 0..<count {
            distMatrix[i][i] = 0.0
            for j in 0..<count where i != j {
                let w = crossCounts[i][j]
                if w > 0 {
                    distMatrix[i][j] = max(0.85, 1.85 - min(1.0, log2(1.0 + w) * 0.25))
                }
            }
        }
        for k in 0..<count {
            for i in 0..<count {
                for j in 0..<count {
                    let viaK = distMatrix[i][k] + distMatrix[k][j]
                    if viaK < distMatrix[i][j] {
                        distMatrix[i][j] = viaK
                    }
                }
            }
        }

        // 按跨学科连接度降序排序初始化非对称有机大陆群岛（零同心圆！）
        let sortedByHub = (0..<count).sorted { a, b in
            if connectivity[a] != connectivity[b] {
                return connectivity[a] > connectivity[b]
            }
            return a < b
        }

        var centers = Array(repeating: CGPoint.zero, count: count)
        let goldenAngle = Double.pi * (3.0 - sqrt(5.0))
        for (rank, idx) in sortedByHub.enumerated() {
            if rank == 0 {
                centers[idx] = CGPoint(x: 40, y: -30)
            } else {
                let r = 560.0 + pow(Double(rank), 0.62) * 520.0 + 180.0 * sin(Double(rank) * 1.45)
                let theta = Double(rank) * goldenAngle + 0.28 * cos(Double(rank) * 0.9)
                centers[idx] = CGPoint(
                    x: CGFloat(cos(theta) * r * 1.18), // 宽屏黄金比例伸展 (约 1.35:1)
                    y: CGFloat(sin(theta) * r * 0.88)
                )
            }
        }

        // 115 步 Kamada-Kawai 应力极小化 + 大陆强互斥通道分离
        for iter in 0..<115 {
            let decay = 1.0 - Double(iter) / 150.0
            var disp = Array(repeating: CGPoint.zero, count: count)

            for i in 0..<count {
                var fx: Double = 0
                var fy: Double = 0
                var wSum: Double = 0

                for j in 0..<count where i != j {
                    let dx = Double(centers[i].x - centers[j].x)
                    let dy = Double(centers[i].y - centers[j].y)
                    let actualDist = max(1.0, hypot(dx, dy))

                    let ideal = Double(radii[i] + radii[j] + 195.0) * (1.0 + 0.34 * max(0.0, distMatrix[i][j] - 1.0))
                    let dij = max(0.8, distMatrix[i][j])
                    let kij = 1.0 / (dij * dij)

                    // 弹簧力导向目标距离
                    let ux = dx / actualDist
                    let uy = dy / actualDist
                    let springErr = ideal - actualDist
                    fx += kij * springErr * ux * 0.55
                    fy += kij * springErr * uy * 0.55
                    wSum += kij

                    // 大陆间不可侵入物理屏障（保留足够星际航道）
                    let minSep = Double(radii[i] + radii[j]) * 1.20
                    if actualDist < minSep {
                        let overlap = minSep - actualDist
                        fx += ux * overlap * 0.52
                        fy += uy * overlap * 0.52
                    }
                }

                // 轻柔纵横比牵引以适配 iPad 横向视口比例
                fx -= Double(centers[i].x) * 0.008 * decay
                fy -= Double(centers[i].y) * 0.012 * decay
                let normScale = max(1.0, wSum)
                disp[i] = CGPoint(x: CGFloat((fx / normScale) * 0.72 * decay), y: CGFloat((fy / normScale) * 0.72 * decay))
            }

            for i in 0..<count {
                centers[i].x += disp[i].x
                centers[i].y += disp[i].y
            }
        }

        // 最后 20 轮纯刚体分隔保证 24 大学科星域互不侵入
        for _ in 0..<20 {
            for i in 0..<count {
                for j in (i + 1)..<count {
                    let dx = centers[i].x - centers[j].x
                    let dy = centers[i].y - centers[j].y
                    let dist = max(1.0, hypot(dx, dy))
                    let minSep = (radii[i] + radii[j]) * 1.18
                    if dist < minSep {
                        let push = (minSep - dist) * 0.52
                        let ux = dx / dist
                        let uy = dy / dist
                        centers[i].x += ux * push
                        centers[i].y += uy * push
                        centers[j].x -= ux * push
                        centers[j].y -= uy * push
                    }
                }
            }
        }

        let avgX = centers.reduce(0.0) { $0 + $1.x } / CGFloat(count)
        let avgY = centers.reduce(0.0) { $0 + $1.y } / CGFloat(count)
        return centers.map { CGPoint(x: $0.x - avgX, y: $0.y - avgY) }
    }

    // MARK: - Phase 2: 门户锚定的研究分支子岛屿排布

    private static func placeSubfieldIslands(
        activeDomains: [TechTreeDomain],
        orderedSubfieldIDs: [String],
        sfBucketsByID: [String: SubfieldBucket],
        sfRadiusByID: [String: CGFloat],
        discCenterByDomain: [TechTreeDomain: CGPoint],
        discRadiusByDomain: [TechTreeDomain: CGFloat],
        sfIDOfNode: [String: String],
        nodeByID: [String: TechTreeNode],
        prereqsByID: [String: [String]],
        outgoingByID: [String: [String]]
    ) -> [String: CGPoint] {
        // 统计同域与跨域分支边权
        var intraSfLinks: [String: [String: Double]] = [:]
        var portalVecBySf: [String: CGPoint] = [:]

        for sfID in orderedSubfieldIDs {
            let bucket = sfBucketsByID[sfID]!
            let myCenter = discCenterByDomain[bucket.discipline] ?? .zero
            var portalSumX: CGFloat = 0
            var portalSumY: CGFloat = 0

            for node in bucket.nodes {
                let neighbors = (prereqsByID[node.id] ?? []) + (outgoingByID[node.id] ?? [])
                for nbID in neighbors {
                    guard let nbNode = nodeByID[nbID], let nbSf = sfIDOfNode[nbID], nbSf != sfID else { continue }
                    if nbNode.domain == bucket.discipline {
                        intraSfLinks[sfID, default: [:]][nbSf, default: 0] += 1.0
                    } else if let otherCenter = discCenterByDomain[nbNode.domain] {
                        let dx = otherCenter.x - myCenter.x
                        let dy = otherCenter.y - myCenter.y
                        let len = max(1.0, hypot(dx, dy))
                        portalSumX += dx / len
                        portalSumY += dy / len
                    }
                }
            }
            let pLen = hypot(portalSumX, portalSumY)
            if pLen > 0.01 {
                portalVecBySf[sfID] = CGPoint(x: portalSumX / pLen, y: portalSumY / pLen)
            }
        }

        // 初始化各分支岛位置
        var sfCenters: [String: CGPoint] = [:]
        let goldenAngle = Double.pi * (3.0 - sqrt(5.0))

        for dom in activeDomains {
            let dCenter = discCenterByDomain[dom] ?? .zero
            let dRadius = discRadiusByDomain[dom] ?? 320.0
            let sfs = orderedSubfieldIDs.filter { sfBucketsByID[$0]?.discipline == dom }

            for (idx, sfID) in sfs.enumerated() {
                let frac = Double(idx + 1) / Double(max(1, sfs.count + 1))
                let theta = Double(idx) * goldenAngle + 0.4 * sin(Double(idx) * 1.7)
                let spreadR = dRadius * CGFloat(0.28 + 0.56 * sqrt(frac))
                var pt = CGPoint(
                    x: dCenter.x + CGFloat(cos(theta)) * spreadR,
                    y: dCenter.y + CGFloat(sin(theta)) * spreadR
                )
                if let pVec = portalVecBySf[sfID] {
                    pt.x += pVec.x * dRadius * 0.34
                    pt.y += pVec.y * dRadius * 0.34
                }
                sfCenters[sfID] = pt
            }

            // 58 轮分域分支岛力平衡
            for iter in 0..<58 {
                let alpha = CGFloat(1.0 - Double(iter) / 72.0)
                var forces: [String: CGPoint] = Dictionary(uniqueKeysWithValues: sfs.map { ($0, .zero) })

                for i in 0..<sfs.count {
                    let sA = sfs[i]
                    let rA = sfRadiusByID[sA] ?? 150.0
                    let cA = sfCenters[sA]!

                    // 1. 外部跨学科门户向量吸引（使连接邻近学科的研究分支驻留接壤海岸线）
                    if let pVec = portalVecBySf[sA] {
                        let targetAnchor = CGPoint(x: dCenter.x + pVec.x * dRadius * 0.62, y: dCenter.y + pVec.y * dRadius * 0.62)
                        forces[sA]!.x += (targetAnchor.x - cA.x) * 0.055
                        forces[sA]!.y += (targetAnchor.y - cA.y) * 0.055
                    }

                    // 2. 同域分支前置知识弹簧
                    if let neighbors = intraSfLinks[sA] {
                        for (sB, weight) in neighbors {
                            guard let cB = sfCenters[sB] else { continue }
                            let rB = sfRadiusByID[sB] ?? 150.0
                            let dx = cB.x - cA.x
                            let dy = cB.y - cA.y
                            let dist = max(1.0, hypot(dx, dy))
                            let ideal = (rA + rB) * 1.16 + 44.0
                            let pull = (dist - ideal) * CGFloat(min(0.14, 0.045 * log2(1.0 + weight)))
                            forces[sA]!.x += (dx / dist) * pull
                            forces[sA]!.y += (dy / dist) * pull
                        }
                    }

                    // 3. 强互不重叠斥力（保证清晰岛屿港湾）
                    for j in (i + 1)..<sfs.count {
                        let sB = sfs[j]
                        let rB = sfRadiusByID[sB] ?? 150.0
                        let cB = sfCenters[sB]!
                        let dx = cA.x - cB.x
                        let dy = cA.y - cB.y
                        let dist = max(1.0, hypot(dx, dy))
                        let minSep = (rA + rB) * 1.16
                        if dist < minSep {
                            let push = (minSep - dist) * 0.46
                            let ux = dx / dist
                            let uy = dy / dist
                            forces[sA]!.x += ux * push
                            forces[sA]!.y += uy * push
                            forces[sB]!.x -= ux * push
                            forces[sB]!.y -= uy * push
                        }
                    }

                    // 4. 柔和收拢在学科盆地内但不强行做成死板圆圈
                    let dxO = cA.x - dCenter.x
                    let dyO = cA.y - dCenter.y
                    let distO = hypot(dxO, dyO)
                    let maxR = max(dRadius * 0.94, 180.0)
                    if distO > maxR {
                        let back = (distO - maxR) * 0.25
                        forces[sA]!.x -= (dxO / distO) * back
                        forces[sA]!.y -= (dyO / distO) * back
                    }
                }

                for sfID in sfs {
                    sfCenters[sfID]!.x += forces[sfID]!.x * alpha
                    sfCenters[sfID]!.y += forces[sfID]!.y * alpha
                }
            }
        }

        return sfCenters
    }

    // MARK: - Phase 3: 分支内 DAG 拓扑演进 + 空间哈希零重叠弛豫

    private static func placeAndRelaxTopicNodes(
        orderedNodes: [TechTreeNode],
        orderedSubfieldIDs: [String],
        sfBucketsByID: [String: SubfieldBucket],
        sfCenterByID: [String: CGPoint],
        sfRadiusByID: [String: CGFloat],
        discCenterByDomain: [TechTreeDomain: CGPoint],
        discRadiusByDomain: [TechTreeDomain: CGFloat],
        sfIDOfNode: [String: String],
        nodeByID: [String: TechTreeNode],
        prereqsByID: [String: [String]],
        outgoingByID: [String: [String]]
    ) -> [String: CGPoint] {
        var positions: [String: CGPoint] = [:]
        positions.reserveCapacity(orderedNodes.count)
        var homeSfCenter: [String: CGPoint] = [:]
        homeSfCenter.reserveCapacity(orderedNodes.count)
        var homeSfRadius: [String: CGFloat] = [:]
        homeSfRadius.reserveCapacity(orderedNodes.count)

        let goldenAngle = Double.pi * (3.0 - sqrt(5.0))

        for sfID in orderedSubfieldIDs {
            let bucket = sfBucketsByID[sfID]!
            let sfCenter = sfCenterByID[sfID] ?? discCenterByDomain[bucket.discipline] ?? .zero
            let sfR = sfRadiusByID[sfID] ?? 180.0
            let discCenter = discCenterByDomain[bucket.discipline] ?? sfCenter

            // 局域拓扑排名（仅看本分支内部边）
            var localRank: [String: Int] = [:]
            for n in bucket.nodes {
                var r = 0
                for p in prereqsByID[n.id] ?? [] where bucket.nodeIDs.contains(p) {
                    r = max(r, (localRank[p] ?? 0) + 1)
                }
                localRank[n.id] = r
            }
            let maxRank = max(1, localRank.values.max() ?? 1)

            // 生长轴从学科内部朝向外界前沿或跨领域出口
            let rawDir = CGPoint(x: sfCenter.x - discCenter.x, y: sfCenter.y - discCenter.y)
            let dLen = hypot(rawDir.x, rawDir.y)
            let seedDeg = sfID.utf8.reduce(0) { ($0 * 31 + Int($1)) % 360 }
            let seedAngle = Double(seedDeg) * (.pi / 180.0)
            let axis: CGPoint = dLen > 8.0
                ? CGPoint(x: rawDir.x / dLen, y: rawDir.y / dLen)
                : CGPoint(x: CGFloat(cos(seedAngle)), y: CGFloat(sin(seedAngle)))
            let perp = CGPoint(x: -axis.y, y: axis.x)

            var nodesByRank: [Int: [TechTreeNode]] = [:]
            for n in bucket.nodes {
                nodesByRank[localRank[n.id] ?? 0, default: []].append(n)
            }

            for n in bucket.nodes {
                let rank = localRank[n.id] ?? 0
                let rankFrac = Double(rank) / Double(maxRank) - 0.5 // [-0.5, 0.5]
                let siblings = nodesByRank[rank] ?? [n]
                let slotIdx = siblings.firstIndex(where: { $0.id == n.id }) ?? 0
                let slotCentered = Double(slotIdx) - Double(siblings.count - 1) * 0.5

                // 将平行分支明显叉开，形成有机分叉半岛与知识空隙
                let along = CGFloat(rankFrac) * (sfR * 1.45)
                let across = CGFloat(slotCentered) * 76.0 + CGFloat(sin(Double(rank) * 1.35 + seedAngle) * 28.0)
                let jitterAngle = Double(slotIdx + rank * 7) * goldenAngle
                let jx = CGFloat(cos(jitterAngle) * 18.0)
                let jy = CGFloat(sin(jitterAngle) * 18.0)

                positions[n.id] = CGPoint(
                    x: sfCenter.x + axis.x * along + perp.x * across + jx,
                    y: sfCenter.y + axis.y * along + perp.y * across + jy
                )
                homeSfCenter[n.id] = sfCenter
                homeSfRadius[n.id] = sfR
            }
        }

        // 28 轮 DAG 弹簧 + 前沿外延微移 + 空间哈希零重叠推斥
        let minCenterDist: CGFloat = 72.0
        let allIDs = orderedNodes.map(\.id)
        for iter in 0..<28 {
            let decay = CGFloat(1.0 - Double(iter) / 36.0)
            var forces: [String: CGPoint] = Dictionary(uniqueKeysWithValues: orderedNodes.map { ($0.id, .zero) })

            for n in orderedNodes {
                guard let pA = positions[n.id] else { continue }
                let sfA = sfIDOfNode[n.id]
                for pID in prereqsByID[n.id] ?? [] {
                    guard let pB = positions[pID] else { continue }
                    let sameSf = sfIDOfNode[pID] == sfA
                    let sameDom = nodeByID[pID]?.domain == n.domain
                    let dx = pB.x - pA.x
                    let dy = pB.y - pA.y
                    let dist = max(1.0, hypot(dx, dy))
                    let ideal: CGFloat = sameSf ? 92.0 : (sameDom ? 162.0 : 280.0)
                    let strength: CGFloat = sameSf ? 0.085 : (sameDom ? 0.025 : 0.008)
                    let f = (dist - ideal) * strength
                    let ux = dx / dist
                    let uy = dy / dist
                    forces[n.id, default: .zero].x += ux * f
                    forces[n.id, default: .zero].y += uy * f
                    forces[pID, default: .zero].x -= ux * f
                    forces[pID, default: .zero].y -= uy * f
                }

                // 前沿未至节点轻轻向所在分支海岸线外缘牵引
                if n.tier == .frontier || n.isTeachableFrontierEdge {
                    let sC = homeSfCenter[n.id] ?? pA
                    let dx = pA.x - sC.x
                    let dy = pA.y - sC.y
                    let d = max(1.0, hypot(dx, dy))
                    forces[n.id, default: .zero].x += (dx / d) * 10.5 * decay
                    forces[n.id, default: .zero].y += (dy / d) * 10.5 * decay
                }

                // 轻度限制节点不飞离其所属研究分支岛
                let sC = homeSfCenter[n.id] ?? pA
                let maxR = (homeSfRadius[n.id] ?? 180.0) * 1.18
                let dxC = pA.x - sC.x
                let dyC = pA.y - sC.y
                let distC = hypot(dxC, dyC)
                if distC > maxR {
                    let pull = (distC - maxR) * 0.16
                    forces[n.id, default: .zero].x -= (dxC / distC) * pull
                    forces[n.id, default: .zero].y -= (dyC / distC) * pull
                }
            }

            for n in orderedNodes {
                guard let force = forces[n.id] else { continue }
                positions[n.id, default: .zero].x += force.x * decay
                positions[n.id, default: .zero].y += force.y * decay
            }

            _ = applySpatialHashSeparation(
                orderedIDs: allIDs,
                positions: &positions,
                minDistance: minCenterDist
            )
        }

        // 最后最多 36 轮纯粹空间哈希收敛（零重叠即提前停止），数学上保证 44×44 外接框零交叠
        for _ in 0..<36 {
            let moved = applySpatialHashSeparation(
                orderedIDs: allIDs,
                positions: &positions,
                minDistance: minCenterDist,
                enforceAxisAABB: true
            )
            if !moved {
                break
            }
        }

        return positions
    }

    private static func applySpatialHashSeparation(
        orderedIDs: [String],
        positions: inout [String: CGPoint],
        minDistance: CGFloat,
        enforceAxisAABB: Bool = false
    ) -> Bool {
        let cellSide = max(minDistance + 6.0, 78.0)
        var grid: [TechTreeSpatialCell: [Int]] = [:]
        grid.reserveCapacity(orderedIDs.count / 2)

        for (i, id) in orderedIDs.enumerated() {
            guard let p = positions[id] else { continue }
            let cell = TechTreeSpatialCell(gx: Int(floor(p.x / cellSide)), gy: Int(floor(p.y / cellSide)))
            grid[cell, default: []].append(i)
        }

        var adjustments = Array(repeating: CGPoint.zero, count: orderedIDs.count)
        let neighborOffsets = [(-1, -1), (0, -1), (1, -1), (-1, 0), (0, 0), (1, 0), (-1, 1), (0, 1), (1, 1)]
        var hadOverlap = false
        let aabbMinSpan: CGFloat = 48.0

        for i in 0..<orderedIDs.count {
            guard let pA = positions[orderedIDs[i]] else { continue }
            let gx = Int(floor(pA.x / cellSide))
            let gy = Int(floor(pA.y / cellSide))

            for (ox, oy) in neighborOffsets {
                guard let bucket = grid[TechTreeSpatialCell(gx: gx + ox, gy: gy + oy)] else { continue }
                for j in bucket where j > i {
                    guard let pB = positions[orderedIDs[j]] else { continue }
                    let dx = pA.x - pB.x
                    let dy = pA.y - pB.y
                    let distSq = dx * dx + dy * dy
                    let axisOverlap = enforceAxisAABB && abs(dx) < aabbMinSpan && abs(dy) < aabbMinSpan
                    if distSq < minDistance * minDistance || axisOverlap {
                        hadOverlap = true
                        let dist = sqrt(distSq)
                        let targetDist = axisOverlap ? max(minDistance, aabbMinSpan * 1.45) : minDistance
                        let push = (targetDist - dist) * 0.56
                        let ux: CGFloat
                        let uy: CGFloat
                        if dist > 0.001 {
                            ux = dx / dist
                            uy = dy / dist
                        } else {
                            let angle = Double((i + j) % 12) * (.pi / 6.0)
                            ux = CGFloat(cos(angle))
                            uy = CGFloat(sin(angle))
                        }
                        adjustments[i].x += ux * push
                        adjustments[i].y += uy * push
                        adjustments[j].x -= ux * push
                        adjustments[j].y -= uy * push
                    }
                }
            }
        }

        if hadOverlap {
            for i in 0..<orderedIDs.count {
                positions[orderedIDs[i]]!.x += adjustments[i].x
                positions[orderedIDs[i]]!.y += adjustments[i].y
            }
        }
        return hadOverlap
    }

    // MARK: - Phase 4: 标量密度场 Marching Squares 凹壳 + 空洞提取与 Chaikin 平滑

    private static func extractNebulaContours(
        points: [CGPoint],
        gridStep: CGFloat,
        sigma: CGFloat,
        threshold: Double,
        smoothingPasses: Int
    ) -> (outers: [[CGPoint]], holes: [[CGPoint]], centroid: CGPoint, boundingRect: CGRect) {
        guard !points.isEmpty else {
            return ([], [], .zero, .zero)
        }

        let countCG = CGFloat(points.count)
        let cx = points.reduce(0.0) { $0 + $1.x } / countCG
        let cy = points.reduce(0.0) { $0 + $1.y } / countCG
        let centroid = CGPoint(x: cx, y: cy)

        var minX = CGFloat.greatestFiniteMagnitude
        var minY = CGFloat.greatestFiniteMagnitude
        var maxX = -CGFloat.greatestFiniteMagnitude
        var maxY = -CGFloat.greatestFiniteMagnitude
        for pt in points where pt.x.isFinite && pt.y.isFinite {
            minX = min(minX, pt.x)
            minY = min(minY, pt.y)
            maxX = max(maxX, pt.x)
            maxY = max(maxY, pt.y)
        }
        guard minX.isFinite, maxX.isFinite, minY.isFinite, maxY.isFinite else {
            return ([], [], .zero, .zero)
        }

        let pad = sigma * 2.3 + gridStep * 2.0
        let x0 = minX - pad
        let y0 = minY - pad
        let spanW = (maxX - minX) + pad * 2.0
        let spanH = (maxY - minY) + pad * 2.0
        let nx = max(6, Int(ceil(spanW / gridStep)))
        let ny = max(6, Int(ceil(spanH / gridStep)))

        // 构建 (nx+1) x (ny+1) 高斯核密度网格
        let stride = nx + 1
        var field = Array(repeating: 0.0, count: (nx + 1) * (ny + 1))
        let cutoff = sigma * 2.6
        let invTwoSigmaSq = 1.0 / (2.0 * Double(sigma * sigma))
        let reachCellsX = Int(ceil(cutoff / gridStep))
        let reachCellsY = Int(ceil(cutoff / gridStep))

        for pt in points {
            let pgx = Int(round((pt.x - x0) / gridStep))
            let pgy = Int(round((pt.y - y0) / gridStep))
            let gxStart = max(1, pgx - reachCellsX)
            let gxEnd = min(nx - 1, pgx + reachCellsX)
            let gyStart = max(1, pgy - reachCellsY)
            let gyEnd = min(ny - 1, pgy + reachCellsY)
            guard gxStart <= gxEnd, gyStart <= gyEnd else { continue }

            for gy in gyStart...gyEnd {
                let wy = y0 + CGFloat(gy) * gridStep
                let dy = Double(wy - pt.y)
                let dySq = dy * dy
                let rowOffset = gy * stride
                for gx in gxStart...gxEnd {
                    let wx = x0 + CGFloat(gx) * gridStep
                    let dx = Double(wx - pt.x)
                    let d2 = dx * dx + dySq
                    if d2 <= Double(cutoff * cutoff) {
                        field[rowOffset + gx] += exp(-d2 * invTwoSigmaSq)
                    }
                }
            }
        }

        // 确保外围边线严格为 0 以便封闭所有等高环
        for gx in 0...nx {
            field[gx] = 0
            field[ny * stride + gx] = 0
        }
        for gy in 0...ny {
            field[gy * stride] = 0
            field[gy * stride + nx] = 0
        }

        func interp(_ v1: Double, _ v2: Double, _ p1: CGPoint, _ p2: CGPoint) -> CGPoint {
            let denom = v2 - v1
            let t: CGFloat = abs(denom) < 1e-6 ? 0.5 : CGFloat(max(0.02, min(0.98, (threshold - v1) / denom)))
            return CGPoint(x: p1.x + (p2.x - p1.x) * t, y: p1.y + (p2.y - p1.y) * t)
        }

        var adjacency: [GridHalfKey: [ContourSegment]] = [:]
        var segments: [ContourSegment] = []

        func addSeg(_ kA: GridHalfKey, _ pA: CGPoint, _ kB: GridHalfKey, _ pB: CGPoint) {
            let seg = ContourSegment(a: kA, b: kB, pa: pA, pb: pB)
            segments.append(seg)
            adjacency[kA, default: []].append(seg)
            adjacency[kB, default: []].append(seg)
        }

        for gy in 0..<ny {
            let wyTop = y0 + CGFloat(gy) * gridStep
            let wyBot = wyTop + gridStep
            for gx in 0..<nx {
                let wxLeft = x0 + CGFloat(gx) * gridStep
                let wxRight = wxLeft + gridStep

                let v0 = field[gy * stride + gx]             // top-left
                let v1 = field[gy * stride + (gx + 1)]       // top-right
                let v2 = field[(gy + 1) * stride + (gx + 1)] // bottom-right
                let v3 = field[(gy + 1) * stride + gx]       // bottom-left

                let mask = (v0 >= threshold ? 8 : 0)
                    | (v1 >= threshold ? 4 : 0)
                    | (v2 >= threshold ? 2 : 0)
                    | (v3 >= threshold ? 1 : 0)
                if mask == 0 || mask == 15 { continue }

                let p0 = CGPoint(x: wxLeft, y: wyTop)
                let p1 = CGPoint(x: wxRight, y: wyTop)
                let p2 = CGPoint(x: wxRight, y: wyBot)
                let p3 = CGPoint(x: wxLeft, y: wyBot)

                let kTop = GridHalfKey(ix: 2 * gx + 1, iy: 2 * gy)
                let kRight = GridHalfKey(ix: 2 * gx + 2, iy: 2 * gy + 1)
                let kBot = GridHalfKey(ix: 2 * gx + 1, iy: 2 * gy + 2)
                let kLeft = GridHalfKey(ix: 2 * gx, iy: 2 * gy + 1)

                lazy var ptTop = interp(v0, v1, p0, p1)
                lazy var ptRight = interp(v1, v2, p1, p2)
                lazy var ptBot = interp(v3, v2, p3, p2)
                lazy var ptLeft = interp(v0, v3, p0, p3)

                switch mask {
                case 1, 14: addSeg(kLeft, ptLeft, kBot, ptBot)
                case 2, 13: addSeg(kBot, ptBot, kRight, ptRight)
                case 3, 12: addSeg(kLeft, ptLeft, kRight, ptRight)
                case 4, 11: addSeg(kTop, ptTop, kRight, ptRight)
                case 6, 9:  addSeg(kTop, ptTop, kBot, ptBot)
                case 7, 8:  addSeg(kLeft, ptLeft, kTop, ptTop)
                case 5:
                    let avg = 0.25 * (v0 + v1 + v2 + v3)
                    if avg >= threshold {
                        addSeg(kLeft, ptLeft, kTop, ptTop)
                        addSeg(kBot, ptBot, kRight, ptRight)
                    } else {
                        addSeg(kLeft, ptLeft, kBot, ptBot)
                        addSeg(kTop, ptTop, kRight, ptRight)
                    }
                case 10:
                    let avg = 0.25 * (v0 + v1 + v2 + v3)
                    if avg >= threshold {
                        addSeg(kTop, ptTop, kRight, ptRight)
                        addSeg(kLeft, ptLeft, kBot, ptBot)
                    } else {
                        addSeg(kLeft, ptLeft, kTop, ptTop)
                        addSeg(kRight, ptRight, kBot, ptBot)
                    }
                default: break
                }
            }
        }

        // 将连续边缝合为闭合环路
        var visitedEdgeKeys = Set<String>()
        func segID(_ s: ContourSegment) -> String {
            let p1 = "\(s.a.ix),\(s.a.iy)"
            let p2 = "\(s.b.ix),\(s.b.iy)"
            return p1 < p2 ? "\(p1)-\(p2)" : "\(p2)-\(p1)"
        }

        var rawRings: [[CGPoint]] = []
        for startSeg in segments {
            let sid = segID(startSeg)
            guard !visitedEdgeKeys.contains(sid) else { continue }
            visitedEdgeKeys.insert(sid)

            var ring: [CGPoint] = [startSeg.pa, startSeg.pb]
            var currentKey = startSeg.b
            let endKey = startSeg.a

            var steps = 0
            while currentKey != endKey, steps < 4096 {
                steps += 1
                guard let candidates = adjacency[currentKey] else { break }
                var picked: ContourSegment?
                for cand in candidates {
                    if visitedEdgeKeys.insert(segID(cand)).inserted {
                        picked = cand
                        break
                    }
                }
                guard let nextSeg = picked else { break }
                if nextSeg.a == currentKey {
                    ring.append(nextSeg.pb)
                    currentKey = nextSeg.b
                } else {
                    ring.append(nextSeg.pa)
                    currentKey = nextSeg.a
                }
            }

            if ring.count >= 4 {
                if currentKey == endKey { ring.removeLast() }
                let smoothed = smoothClosedPolygon(ring, passes: smoothingPasses, maxVertices: 92)
                if polygonArea(smoothed) >= 900.0 {
                    rawRings.append(smoothed)
                }
            }
        }

        // 若单点极端稀疏未能成环，兜底生成柔软包围圈
        if rawRings.isEmpty {
            let fallbackR = max(58.0, sigma * 1.1)
            let steps = 16
            var ring: [CGPoint] = []
            for k in 0..<steps {
                let ang = Double(k) * (2.0 * .pi / Double(steps))
                ring.append(CGPoint(x: cx + CGFloat(cos(ang)) * fallbackR, y: cy + CGFloat(sin(ang)) * fallbackR))
            }
            rawRings = [ring]
        }

        // 嵌套奇偶测试区分外轮廓（偶数包含）与内部教学空洞（奇数包含）
        var outers: [[CGPoint]] = []
        var holes: [[CGPoint]] = []

        for (i, ringA) in rawRings.enumerated() {
            let testPt = ringA[0]
            var containCount = 0
            for (j, ringB) in rawRings.enumerated() where i != j {
                if Self.contourContains(testPt, in: ringB) {
                    containCount += 1
                }
            }
            if containCount % 2 == 0 {
                outers.append(ringA)
            } else {
                holes.append(ringA)
            }
        }

        if outers.isEmpty, let largest = rawRings.max(by: { polygonArea($0) < polygonArea($1) }) {
            outers = [largest]
            holes.removeAll { $0 == largest }
        }

        var bMinX = CGFloat.greatestFiniteMagnitude
        var bMinY = CGFloat.greatestFiniteMagnitude
        var bMaxX = -CGFloat.greatestFiniteMagnitude
        var bMaxY = -CGFloat.greatestFiniteMagnitude
        for poly in outers {
            for pt in poly {
                bMinX = min(bMinX, pt.x)
                bMinY = min(bMinY, pt.y)
                bMaxX = max(bMaxX, pt.x)
                bMaxY = max(bMaxY, pt.y)
            }
        }
        let rect = CGRect(x: bMinX, y: bMinY, width: max(1, bMaxX - bMinX), height: max(1, bMaxY - bMinY))
        return (outers, holes, centroid, rect)
    }

    private static func smoothClosedPolygon(_ ring: [CGPoint], passes: Int, maxVertices: Int) -> [CGPoint] {
        var current = ring
        guard current.count >= 3 else { return current }
        for _ in 0..<passes {
            var next: [CGPoint] = []
            next.reserveCapacity(current.count * 2)
            let n = current.count
            for i in 0..<n {
                let p0 = current[i]
                let p1 = current[(i + 1) % n]
                next.append(CGPoint(x: p0.x * 0.75 + p1.x * 0.25, y: p0.y * 0.75 + p1.y * 0.25))
                next.append(CGPoint(x: p0.x * 0.25 + p1.x * 0.75, y: p0.y * 0.25 + p1.y * 0.75))
            }
            current = next
            if current.count > maxVertices * 2 { break }
        }
        if current.count > maxVertices {
            let strideStep = max(1, current.count / maxVertices)
            var subsampled: [CGPoint] = []
            var idx = 0
            while idx < current.count {
                subsampled.append(current[idx])
                idx += strideStep
            }
            return subsampled
        }
        return current
    }

    private static func polygonArea(_ poly: [CGPoint]) -> CGFloat {
        guard poly.count >= 3 else { return 0 }
        var sum: CGFloat = 0
        let n = poly.count
        for i in 0..<n {
            let a = poly[i]
            let b = poly[(i + 1) % n]
            sum += a.x * b.y - b.x * a.y
        }
        return abs(sum) * 0.5
    }

    private static func contourContains(_ p: CGPoint, in poly: [CGPoint]) -> Bool {
        guard poly.count >= 3 else { return false }
        var inside = false
        var j = poly.count - 1
        for i in 0..<poly.count {
            let pi = poly[i]
            let pj = poly[j]
            if (pi.y > p.y) != (pj.y > p.y) {
                let intersectX = (pj.x - pi.x) * (p.y - pi.y) / max(1e-7, pj.y - pi.y) + pi.x
                if p.x < intersectX {
                    inside.toggle()
                }
            }
            j = i
        }
        return inside
    }
}
