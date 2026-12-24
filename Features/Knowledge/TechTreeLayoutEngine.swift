import CoreGraphics
import Foundation

/// 科技树排版布局模式：同心扩圈知识云（默认）、横向学段脉络、纵向梯阶。
public enum TechTreeLayoutDirection: String, CaseIterable, Codable, Hashable, Sendable {
    case concentricCloud = "concentric_cloud"
    case leftToRight = "left_to_right"
    case topToBottom = "top_to_bottom"
}

/// 同心知识云的学段圆环描边元信息（最外层用于刻画「人类已知教科书边界环」）。
public struct TechTreeConcentricRing: Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let stage: TechTreeTextbookStage
    public let title: String
    public let englishLabel: String
    public let radius: CGFloat
    public let isOutermostHorizon: Bool

    public init(
        id: String,
        stage: TechTreeTextbookStage,
        title: String,
        englishLabel: String,
        radius: CGFloat,
        isOutermostHorizon: Bool = false
    ) {
        self.id = id
        self.stage = stage
        self.title = title
        self.englishLabel = englishLabel
        self.radius = radius
        self.isOutermostHorizon = isOutermostHorizon
    }
}

/// 同心知识云 9 大领域方位扇区元信息。
public struct TechTreeCloudSector: Identifiable, Equatable, Hashable, Sendable {
    public var id: TechTreeDomain { domain }
    public let domain: TechTreeDomain
    public let title: String
    public let accentHex: String
    public let centerAngleRadians: Double
    public let startAngleRadians: Double
    public let endAngleRadians: Double
    public let nodeCount: Int

    public init(
        domain: TechTreeDomain,
        title: String,
        accentHex: String,
        centerAngleRadians: Double,
        startAngleRadians: Double,
        endAngleRadians: Double,
        nodeCount: Int
    ) {
        self.domain = domain
        self.title = title
        self.accentHex = accentHex
        self.centerAngleRadians = centerAngleRadians
        self.startAngleRadians = startAngleRadians
        self.endAngleRadians = endAngleRadians
        self.nodeCount = nodeCount
    }
}

/// 同心知识云中各研究方向星座区块元信息（按 `(domain, researchDirection)` 聚类）。
public struct TechTreeDirectionClusterLayout: Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let domain: TechTreeDomain
    public let disciplineCode: String
    public let firstLevelDiscipline: String
    public let researchDirection: String
    public let center: CGPoint
    public let startAngleRadians: Double
    public let endAngleRadians: Double
    public let innerRadius: CGFloat
    public let outerRadius: CGFloat
    public let nodeCount: Int
    public let apexNodeIDs: [String]

    public var midAngleRadians: Double {
        (startAngleRadians + endAngleRadians) * 0.5
    }

    public init(
        id: String,
        domain: TechTreeDomain,
        disciplineCode: String,
        firstLevelDiscipline: String,
        researchDirection: String,
        center: CGPoint,
        startAngleRadians: Double,
        endAngleRadians: Double,
        innerRadius: CGFloat,
        outerRadius: CGFloat,
        nodeCount: Int,
        apexNodeIDs: [String]
    ) {
        self.id = id
        self.domain = domain
        self.disciplineCode = disciplineCode
        self.firstLevelDiscipline = firstLevelDiscipline
        self.researchDirection = researchDirection
        self.center = center
        self.startAngleRadians = startAngleRadians
        self.endAngleRadians = endAngleRadians
        self.innerRadius = innerRadius
        self.outerRadius = outerRadius
        self.nodeCount = nodeCount
        self.apexNodeIDs = apexNodeIDs
    }
}

/// 512pt 世界空间栅格索引键（用于高密度知识星云 120Hz 视口零分配裁剪）。
public struct TechTreeSpatialCell: Hashable, Sendable {
    public let gx: Int
    public let gy: Int

    public init(gx: Int, gy: Int) {
        self.gx = gx
        self.gy = gy
    }
}

/// 单个科技树节点的布局结果。
public struct TechTreeNodeLayout: Identifiable, Equatable, Hashable, Sendable {
    public var id: String { nodeID }
    public let nodeID: String
    public let position: CGPoint
    public let size: CGSize
    public let frame: CGRect
    public let layer: Int
    public let lane: Int
    public let domain: TechTreeDomain
    public let tier: TechTreeTier

    public init(
        nodeID: String,
        position: CGPoint,
        size: CGSize,
        layer: Int,
        lane: Int,
        domain: TechTreeDomain,
        tier: TechTreeTier
    ) {
        self.nodeID = nodeID
        self.position = position
        self.size = size
        self.frame = CGRect(
            x: position.x - size.width * 0.5,
            y: position.y - size.height * 0.5,
            width: size.width,
            height: size.height
        )
        self.layer = layer
        self.lane = lane
        self.domain = domain
        self.tier = tier
    }
}

/// 单条有向依赖边的贝塞尔路径布局结果。
public struct TechTreeEdgeLayout: Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let fromID: String
    public let toID: String
    public let fromPoint: CGPoint
    public let toPoint: CGPoint
    public let control1: CGPoint
    public let control2: CGPoint
    public let isCrossDomain: Bool

    public init(
        fromID: String,
        toID: String,
        fromPoint: CGPoint,
        toPoint: CGPoint,
        control1: CGPoint,
        control2: CGPoint,
        isCrossDomain: Bool
    ) {
        self.id = "\(fromID)->\(toID)"
        self.fromID = fromID
        self.toID = toID
        self.fromPoint = fromPoint
        self.toPoint = toPoint
        self.control1 = control1
        self.control2 = control2
        self.isCrossDomain = isCrossDomain
    }
}

/// 分层阶梯带（用于绘制星图背景阶梯柱与 Tier 标尺）。
public struct TechTreeTierBand: Identifiable, Equatable, Hashable, Sendable {
    public var id: Int { layer }
    public let layer: Int
    public let tier: TechTreeTier
    public let title: String
    public let subtitle: String
    public let frame: CGRect

    public init(
        layer: Int,
        tier: TechTreeTier,
        title: String,
        subtitle: String,
        frame: CGRect
    ) {
        self.layer = layer
        self.tier = tier
        self.title = title
        self.subtitle = subtitle
        self.frame = frame
    }
}

/// 领域泳道分区（用于绘制行业分区背板与导览锚点）。
public struct TechTreeDomainZone: Identifiable, Equatable, Hashable, Sendable {
    public var id: TechTreeDomain { domain }
    public let domain: TechTreeDomain
    public let title: String
    public let accentHex: String
    public let frame: CGRect
    public let nodeCount: Int

    public init(
        domain: TechTreeDomain,
        title: String,
        accentHex: String,
        frame: CGRect,
        nodeCount: Int
    ) {
        self.domain = domain
        self.title = title
        self.accentHex = accentHex
        self.frame = frame
        self.nodeCount = nodeCount
    }
}

/// 二级微知识点卫星星粒布局结果（围绕所属教科书课程主星按黄金角螺旋排布）。
public struct TechTreeSatelliteUnitLayout: Identifiable, Equatable, Hashable, Sendable {
    public var id: String { "\(nodeID)::\(unitID)" }
    public let unitID: String
    public let nodeID: String
    public let title: String
    public let textbookRef: String
    public let xp: Int
    public let indexInNode: Int
    public let worldPosition: CGPoint
    public let radius: CGFloat
    public let domain: TechTreeDomain

    public init(
        unitID: String,
        nodeID: String,
        title: String,
        textbookRef: String,
        xp: Int,
        indexInNode: Int,
        worldPosition: CGPoint,
        radius: CGFloat,
        domain: TechTreeDomain
    ) {
        self.unitID = unitID
        self.nodeID = nodeID
        self.title = title
        self.textbookRef = textbookRef
        self.xp = xp
        self.indexInNode = indexInNode
        self.worldPosition = worldPosition
        self.radius = radius
        self.domain = domain
    }
}

/// 完整科技树布局快照（纯值类型 Sendable，可直接被 SwiftUI Canvas 消费）。
public struct TechTreeLayoutSnapshot: Equatable, Hashable, Sendable {
    public let graphID: String
    public let revision: Int
    public let direction: TechTreeLayoutDirection
    public let canvasSize: CGSize
    public let tierBands: [TechTreeTierBand]
    public let domainZones: [TechTreeDomainZone]
    public let concentricRings: [TechTreeConcentricRing]
    public let cloudSectors: [TechTreeCloudSector]
    public let directionClusters: [TechTreeDirectionClusterLayout]
    public let cloudCenter: CGPoint?
    public let outerHorizonRadius: CGFloat
    public let nodeLayouts: [TechTreeNodeLayout]
    public let edgeLayouts: [TechTreeEdgeLayout]
    public let satelliteUnitsByNode: [String: [TechTreeSatelliteUnitLayout]]
    public let totalSatelliteCount: Int
    public let nodeLayoutByID: [String: TechTreeNodeLayout]
    private let nodeIndicesByCell512: [TechTreeSpatialCell: [Int]]

    public static let spatialCellSize: CGFloat = 512.0

    public init(
        graphID: String,
        revision: Int,
        direction: TechTreeLayoutDirection,
        canvasSize: CGSize,
        tierBands: [TechTreeTierBand],
        domainZones: [TechTreeDomainZone],
        concentricRings: [TechTreeConcentricRing] = [],
        cloudSectors: [TechTreeCloudSector] = [],
        directionClusters: [TechTreeDirectionClusterLayout] = [],
        cloudCenter: CGPoint? = nil,
        outerHorizonRadius: CGFloat = 0,
        nodeLayouts: [TechTreeNodeLayout],
        edgeLayouts: [TechTreeEdgeLayout],
        satelliteUnitsByNode: [String: [TechTreeSatelliteUnitLayout]] = [:]
    ) {
        self.graphID = graphID
        self.revision = revision
        self.direction = direction
        self.canvasSize = canvasSize
        self.tierBands = tierBands
        self.domainZones = domainZones
        self.concentricRings = concentricRings
        self.cloudSectors = cloudSectors
        self.directionClusters = directionClusters
        self.cloudCenter = cloudCenter
        self.outerHorizonRadius = outerHorizonRadius
        self.nodeLayouts = nodeLayouts
        self.edgeLayouts = edgeLayouts
        self.satelliteUnitsByNode = satelliteUnitsByNode
        self.totalSatelliteCount = satelliteUnitsByNode.values.reduce(0) { $0 + $1.count }
        self.nodeLayoutByID = Dictionary(uniqueKeysWithValues: nodeLayouts.map { ($0.nodeID, $0) })

        var buckets: [TechTreeSpatialCell: [Int]] = [:]
        buckets.reserveCapacity(max(8, nodeLayouts.count / 3))
        let cellSide = Self.spatialCellSize
        for (idx, nl) in nodeLayouts.enumerated() {
            let cell = TechTreeSpatialCell(
                gx: Int(floor(nl.position.x / cellSide)),
                gy: Int(floor(nl.position.y / cellSide))
            )
            buckets[cell, default: []].append(idx)
        }
        self.nodeIndicesByCell512 = buckets
    }

    /// 通过 512pt 空间哈希栅格快速提取当前可见视口内的节点下标。
    public func visibleNodeIndices(in worldRect: CGRect) -> [Int] {
        guard !nodeLayouts.isEmpty else { return [] }
        let cellSide = Self.spatialCellSize
        let minGX = Int(floor(worldRect.minX / cellSide))
        let maxGX = Int(floor(worldRect.maxX / cellSide))
        let minGY = Int(floor(worldRect.minY / cellSide))
        let maxGY = Int(floor(worldRect.maxY / cellSide))

        let cellSpanCount = (maxGX - minGX + 1) * (maxGY - minGY + 1)
        if cellSpanCount > 220 || cellSpanCount > nodeIndicesByCell512.count * 3 {
            return Array(nodeLayouts.indices)
        }

        var result: [Int] = []
        result.reserveCapacity(min(nodeLayouts.count, 96))
        for gx in minGX...maxGX {
            for gy in minGY...maxGY {
                if let indices = nodeIndicesByCell512[TechTreeSpatialCell(gx: gx, gy: gy)] {
                    for idx in indices where worldRect.contains(nodeLayouts[idx].position) {
                        result.append(idx)
                    }
                }
            }
        }
        return result
    }

    /// 快速过滤与可见世界矩形相交的依赖边下标。
    public func visibleEdgeIndices(in worldRect: CGRect, margin: CGFloat = 55) -> [Int] {
        let minX = worldRect.minX - margin
        let maxX = worldRect.maxX + margin
        let minY = worldRect.minY - margin
        let maxY = worldRect.maxY + margin
        var result: [Int] = []
        result.reserveCapacity(min(edgeLayouts.count, 192))
        for (idx, edge) in edgeLayouts.enumerated() {
            let eMinX = min(edge.fromPoint.x, edge.toPoint.x)
            let eMaxX = max(edge.fromPoint.x, edge.toPoint.x)
            guard eMaxX >= minX, eMinX <= maxX else { continue }
            let eMinY = min(edge.fromPoint.y, edge.toPoint.y)
            let eMaxY = max(edge.fromPoint.y, edge.toPoint.y)
            guard eMaxY >= minY, eMinY <= maxY else { continue }
            result.append(idx)
        }
        return result
    }
}

/// 后台确定性 Sugiyama 分层 DAG 布局引擎：
/// - 依据 `graph.id + graph.revision + direction` 进行有界缓存；
/// - 结合最长拓扑深度分层 + 领域泳道约束 + 6 轮双向 Barycenter 重心降交叉排序；
/// - 数学上保证零节点重叠，并为所有同域与跨域边生成平滑三次贝塞尔控制点。
public actor TechTreeLayoutEngine {
    private struct CacheKey: Hashable {
        let graphID: String
        let revision: Int
        let direction: TechTreeLayoutDirection
        let nodeCount: Int
    }

    private var cache: [CacheKey: TechTreeLayoutSnapshot] = [:]
    private var cacheOrder: [CacheKey] = []
    private let maxCachedLayouts = 12

    public init() {}

    public func layout(
        for graph: TechTreeGraph,
        direction: TechTreeLayoutDirection = .leftToRight
    ) async -> TechTreeLayoutSnapshot {
        let key = CacheKey(
            graphID: graph.id,
            revision: graph.revision,
            direction: direction,
            nodeCount: graph.nodes.count
        )
        if let cached = cache[key] {
            return cached
        }

        let snapshot = Self.computeLayout(for: graph, direction: direction)

        if cache.count >= maxCachedLayouts, let evicted = cacheOrder.first {
            cacheOrder.removeFirst()
            cache.removeValue(forKey: evicted)
        }
        cache[key] = snapshot
        cacheOrder.removeAll { $0 == key }
        cacheOrder.append(key)

        return snapshot
    }

    public func invalidateCache(for graphID: String? = nil) {
        if let graphID {
            cache = cache.filter { $0.key.graphID != graphID }
            cacheOrder.removeAll { $0.graphID == graphID }
        } else {
            cache.removeAll()
            cacheOrder.removeAll()
        }
    }

    // MARK: - 纯确定性 Sugiyama 分层布局实现

    public static func computeLayout(
        for graph: TechTreeGraph,
        direction: TechTreeLayoutDirection = .concentricCloud
    ) -> TechTreeLayoutSnapshot {
        guard !graph.nodes.isEmpty else {
            return TechTreeLayoutSnapshot(
                graphID: graph.id,
                revision: graph.revision,
                direction: direction,
                canvasSize: CGSize(width: 960, height: 640),
                tierBands: [],
                domainZones: [],
                nodeLayouts: [],
                edgeLayouts: []
            )
        }

        if direction == .concentricCloud {
            return computeConcentricCloudLayout(for: graph)
        }

        let orderedNodes = graph.topologicalOrder()
        let nodeByID = Dictionary(uniqueKeysWithValues: orderedNodes.map { ($0.id, $0) })

        // 构建去重后的正反向邻接表
        var prereqsByID: [String: [String]] = [:]
        var outgoingByID: [String: [String]] = [:]
        for node in orderedNodes {
            prereqsByID[node.id] = []
            outgoingByID[node.id] = []
        }
        for node in orderedNodes {
            var seen = Set<String>()
            for pID in node.prerequisiteIDs where nodeByID[pID] != nil && pID != node.id && seen.insert(pID).inserted {
                prereqsByID[node.id, default: []].append(pID)
                outgoingByID[pID, default: []].append(node.id)
            }
        }

        // 1. 分层分配（Layer Assignment）
        // 按 5 大真实教育学段作为语义基准层，同时保证所有依赖边严格由低 Layer 指向高 Layer。
        var layerByID: [String: Int] = [:]
        for node in orderedNodes {
            let baseLayer = max(0, node.stage.rawValue)
            var minAllowedLayer = baseLayer
            for pID in prereqsByID[node.id] ?? [] {
                if let pLayer = layerByID[pID] {
                    minAllowedLayer = max(minAllowedLayer, pLayer + 1)
                }
            }
            layerByID[node.id] = minAllowedLayer
        }

        let maxLayer = layerByID.values.max() ?? 0
        let layerIndices = Array(0...maxLayer)

        // 统计实际包含节点的领域（按星图近邻光谱环顺序排列）
        let presentDomains = TechTreeDomain.spectralRingOrder.filter { domain in
            orderedNodes.contains { $0.domain == domain }
        }
        let domainList = presentDomains.isEmpty ? [.foundations] : presentDomains

        // 2. 初始化同层节点排序，并按 (layer, domain) 分组进行 Barycenter 重心降交叉迭代
        var layerDomainBuckets: [Int: [TechTreeDomain: [TechTreeNode]]] = [:]
        for layer in layerIndices {
            layerDomainBuckets[layer] = [:]
            for domain in domainList {
                layerDomainBuckets[layer]?[domain] = []
            }
        }
        for node in orderedNodes {
            let l = layerByID[node.id] ?? 0
            layerDomainBuckets[l, default: [:]][node.domain, default: []].append(node)
        }
        for layer in layerIndices {
            for domain in domainList {
                layerDomainBuckets[layer]?[domain]?.sort { lhs, rhs in
                    if lhs.stage >= .undergraduate && rhs.stage >= .undergraduate && lhs.researchDirection != rhs.researchDirection {
                        return lhs.researchDirection < rhs.researchDirection
                    }
                    if lhs.customOrder != rhs.customOrder { return lhs.customOrder < rhs.customOrder }
                    return lhs.id < rhs.id
                }
            }
        }

        // 维护同层线性序号用于计算跨层 Barycenter 重心（按单层原地更新，避免深链 O(N²) 退化）
        var laneIndexByID: [String: Double] = [:]
        laneIndexByID.reserveCapacity(orderedNodes.count)
        func refreshLaneIndices(for layer: Int) {
            var runningLane = 0
            for domain in domainList {
                let bucket = layerDomainBuckets[layer]?[domain] ?? []
                for node in bucket {
                    laneIndexByID[node.id] = Double(runningLane)
                    runningLane += 1
                }
            }
        }
        for layer in layerIndices {
            refreshLaneIndices(for: layer)
        }

        // 6 轮双向 Sugiyama Barycenter 扫描（在各领域泳道内重排节点，最小化同域与跨域交叉边）
        let sweepIterations = 6
        for _ in 0..<sweepIterations {
            // Downward pass: 依据上游前置节点的重心调整下游层排序
            for layer in layerIndices.dropFirst() {
                for domain in domainList {
                    let bucket = layerDomainBuckets[layer]?[domain] ?? []
                    guard bucket.count > 1 else { continue }
                    let sorted = bucket.sorted { lhs, rhs in
                        let bL = barycenterScore(
                            for: lhs.id,
                            neighbors: prereqsByID[lhs.id] ?? [],
                            laneIndexByID: laneIndexByID,
                            fallback: laneIndexByID[lhs.id] ?? 0
                        )
                        let bR = barycenterScore(
                            for: rhs.id,
                            neighbors: prereqsByID[rhs.id] ?? [],
                            laneIndexByID: laneIndexByID,
                            fallback: laneIndexByID[rhs.id] ?? 0
                        )
                        if abs(bL - bR) > 0.001 { return bL < bR }
                        if lhs.customOrder != rhs.customOrder { return lhs.customOrder < rhs.customOrder }
                        return lhs.id < rhs.id
                    }
                    layerDomainBuckets[layer]?[domain] = sorted
                }
                refreshLaneIndices(for: layer)
            }

            // Upward pass: 依据下游后继节点的重心调整上游层排序
            for layer in layerIndices.dropLast().reversed() {
                for domain in domainList {
                    let bucket = layerDomainBuckets[layer]?[domain] ?? []
                    guard bucket.count > 1 else { continue }
                    let sorted = bucket.sorted { lhs, rhs in
                        let bL = barycenterScore(
                            for: lhs.id,
                            neighbors: outgoingByID[lhs.id] ?? [],
                            laneIndexByID: laneIndexByID,
                            fallback: laneIndexByID[lhs.id] ?? 0
                        )
                        let bR = barycenterScore(
                            for: rhs.id,
                            neighbors: outgoingByID[rhs.id] ?? [],
                            laneIndexByID: laneIndexByID,
                            fallback: laneIndexByID[rhs.id] ?? 0
                        )
                        if abs(bL - bR) > 0.001 { return bL < bR }
                        if lhs.customOrder != rhs.customOrder { return lhs.customOrder < rhs.customOrder }
                        return lhs.id < rhs.id
                    }
                    layerDomainBuckets[layer]?[domain] = sorted
                }
                refreshLaneIndices(for: layer)
            }
        }

        // 3. 确定性几何尺寸与绝对无重叠坐标分配
        let regularCardSize = CGSize(width: 188, height: 70)
        let milestoneCardSize = CGSize(width: 204, height: 78)

        func cardSize(for node: TechTreeNode) -> CGSize {
            node.isMilestone ? milestoneCardSize : regularCardSize
        }

        let outerMargin = CGSize(width: 72, height: 76)
        let headerBandAllowance: CGFloat = 54
        let layerPitch: CGFloat = direction == .leftToRight ? 360 : 210
        let itemGap: CGFloat = direction == .leftToRight ? 16 : 22
        let domainPadding: CGFloat = 20
        let domainGap: CGFloat = 24

        // 计算每条领域泳道在垂直交轴方向上所需要的最小容纳跨度（零重叠保证）
        var domainMinorSpan: [TechTreeDomain: CGFloat] = [:]
        var domainNodeCount: [TechTreeDomain: Int] = [:]

        for domain in domainList {
            var maxCellSpan: CGFloat = direction == .leftToRight ? 112 : 240
            var totalInDomain = 0
            for layer in layerIndices {
                let bucket = layerDomainBuckets[layer]?[domain] ?? []
                totalInDomain += bucket.count
                guard !bucket.isEmpty else { continue }
                let sumCards = bucket.reduce(CGFloat(0)) { partial, node in
                    let sz = cardSize(for: node)
                    return partial + (direction == .leftToRight ? sz.height : sz.width)
                }
                let gaps = CGFloat(max(0, bucket.count - 1)) * itemGap
                maxCellSpan = max(maxCellSpan, sumCards + gaps + domainPadding * 2)
            }
            domainMinorSpan[domain] = maxCellSpan
            domainNodeCount[domain] = totalInDomain
        }

        // 计算各领域泳道起点偏移与总交叉轴尺寸
        var domainStartMinor: [TechTreeDomain: CGFloat] = [:]
        var minorCursor: CGFloat = direction == .leftToRight
            ? (outerMargin.height + headerBandAllowance)
            : (outerMargin.width + 64)

        for domain in domainList {
            domainStartMinor[domain] = minorCursor
            minorCursor += (domainMinorSpan[domain] ?? 120) + domainGap
        }
        let totalMinorExtent = minorCursor - domainGap + (direction == .leftToRight ? outerMargin.height : outerMargin.width)

        let layerMajorStart: CGFloat = direction == .leftToRight
            ? (outerMargin.width + 44)
            : (outerMargin.height + headerBandAllowance)
        let totalMajorExtent = layerMajorStart
            + CGFloat(max(1, layerIndices.count)) * layerPitch
            + (direction == .leftToRight ? outerMargin.width : outerMargin.height)

        let canvasSize = direction == .leftToRight
            ? CGSize(width: max(960, totalMajorExtent), height: max(680, totalMinorExtent))
            : CGSize(width: max(960, totalMinorExtent), height: max(680, totalMajorExtent))

        // 构建学段分层带
        var tierBands: [TechTreeTierBand] = []
        let bandPitchCenterOffset = layerPitch * 0.5
        for layer in layerIndices {
            let inferredStage = TechTreeTextbookStage(rawValue: min(4, layer)) ?? .graduateResearch
            let tier = inferredStage.defaultTier
            let centerMajor = layerMajorStart + CGFloat(layer) * layerPitch + bandPitchCenterOffset
            let bandTitle = layer <= 4 ? inferredStage.title : "\(inferredStage.shortTitle) · 阶\(layer + 1)"
            let bandSubtitle = layer <= 4 ? inferredStage.englishLabel : "Advanced Monograph Sequence · Layer \(layer + 1)"

            let bandFrame: CGRect
            if direction == .leftToRight {
                bandFrame = CGRect(
                    x: centerMajor - layerPitch * 0.46,
                    y: outerMargin.height * 0.5,
                    width: layerPitch * 0.92,
                    height: canvasSize.height - outerMargin.height
                )
            } else {
                bandFrame = CGRect(
                    x: outerMargin.width * 0.5,
                    y: centerMajor - layerPitch * 0.45,
                    width: canvasSize.width - outerMargin.width,
                    height: layerPitch * 0.90
                )
            }

            tierBands.append(
                TechTreeTierBand(
                    layer: layer,
                    tier: tier,
                    title: bandTitle,
                    subtitle: bandSubtitle,
                    frame: bandFrame
                )
            )
        }

        // 构建领域分区背板
        var domainZones: [TechTreeDomainZone] = []
        for domain in domainList {
            let start = domainStartMinor[domain] ?? 0
            let span = domainMinorSpan[domain] ?? 120
            let zoneFrame: CGRect
            if direction == .leftToRight {
                zoneFrame = CGRect(
                    x: outerMargin.width * 0.5,
                    y: start,
                    width: canvasSize.width - outerMargin.width,
                    height: span
                )
            } else {
                zoneFrame = CGRect(
                    x: start,
                    y: outerMargin.height * 0.5,
                    width: span,
                    height: canvasSize.height - outerMargin.height
                )
            }
            domainZones.append(
                TechTreeDomainZone(
                    domain: domain,
                    title: domain.title,
                    accentHex: domain.accentHex,
                    frame: zoneFrame,
                    nodeCount: domainNodeCount[domain] ?? 0
                )
            )
        }

        // 分配每个节点的精确位置（在所属 (layer, domain) 单元格内居中排布）
        var nodeLayouts: [TechTreeNodeLayout] = []
        nodeLayouts.reserveCapacity(orderedNodes.count)
        var layoutByID: [String: TechTreeNodeLayout] = [:]

        for layer in layerIndices {
            let majorCenter = layerMajorStart + CGFloat(layer) * layerPitch + bandPitchCenterOffset
            var laneInLayer = 0

            for domain in domainList {
                let bucket = layerDomainBuckets[layer]?[domain] ?? []
                guard !bucket.isEmpty else { continue }

                let zoneStart = domainStartMinor[domain] ?? 0
                let zoneSpan = domainMinorSpan[domain] ?? 120

                let contentExtent = bucket.reduce(CGFloat(0)) { partial, node in
                    let sz = cardSize(for: node)
                    return partial + (direction == .leftToRight ? sz.height : sz.width)
                } + CGFloat(max(0, bucket.count - 1)) * itemGap

                var minorPos = zoneStart + max(domainPadding, (zoneSpan - contentExtent) * 0.5)

                for node in bucket {
                    let sz = cardSize(for: node)
                    let minorExtent = direction == .leftToRight ? sz.height : sz.width
                    let minorCenter = minorPos + minorExtent * 0.5
                    let center = direction == .leftToRight
                        ? CGPoint(x: majorCenter, y: minorCenter)
                        : CGPoint(x: minorCenter, y: majorCenter)

                    let layout = TechTreeNodeLayout(
                        nodeID: node.id,
                        position: center,
                        size: sz,
                        layer: layer,
                        lane: laneInLayer,
                        domain: node.domain,
                        tier: node.tier
                    )
                    nodeLayouts.append(layout)
                    layoutByID[node.id] = layout

                    minorPos += minorExtent + itemGap
                    laneInLayer += 1
                }
            }
        }

        // 4. 生成所有有向依赖边的平滑三次贝塞尔路径
        var edgeLayouts: [TechTreeEdgeLayout] = []
        for node in orderedNodes {
            guard let targetLayout = layoutByID[node.id] else { continue }
            for prereqID in prereqsByID[node.id] ?? [] {
                guard let sourceLayout = layoutByID[prereqID],
                      let sourceNode = nodeByID[prereqID] else {
                    continue
                }

                let isCrossDomain = sourceNode.domain != node.domain
                let fromPoint: CGPoint
                let toPoint: CGPoint
                let control1: CGPoint
                let control2: CGPoint

                if direction == .leftToRight {
                    fromPoint = CGPoint(x: sourceLayout.frame.maxX, y: sourceLayout.position.y)
                    toPoint = CGPoint(x: targetLayout.frame.minX, y: targetLayout.position.y)
                    let dx = max(52, abs(toPoint.x - fromPoint.x) * 0.46)
                    let curveSign: CGFloat = toPoint.x >= fromPoint.x ? 1 : -1
                    control1 = CGPoint(x: fromPoint.x + dx * curveSign, y: fromPoint.y)
                    control2 = CGPoint(x: toPoint.x - dx * curveSign, y: toPoint.y)
                } else {
                    fromPoint = CGPoint(x: sourceLayout.position.x, y: sourceLayout.frame.maxY)
                    toPoint = CGPoint(x: targetLayout.position.x, y: targetLayout.frame.minY)
                    let dy = max(42, abs(toPoint.y - fromPoint.y) * 0.46)
                    let curveSign: CGFloat = toPoint.y >= fromPoint.y ? 1 : -1
                    control1 = CGPoint(x: fromPoint.x, y: fromPoint.y + dy * curveSign)
                    control2 = CGPoint(x: toPoint.x, y: toPoint.y - dy * curveSign)
                }

                edgeLayouts.append(
                    TechTreeEdgeLayout(
                        fromID: prereqID,
                        toID: node.id,
                        fromPoint: fromPoint,
                        toPoint: toPoint,
                        control1: control1,
                        control2: control2,
                        isCrossDomain: isCrossDomain
                    )
                )
            }
        }

        return TechTreeLayoutSnapshot(
            graphID: graph.id,
            revision: graph.revision,
            direction: direction,
            canvasSize: canvasSize,
            tierBands: tierBands,
            domainZones: domainZones,
            nodeLayouts: nodeLayouts,
            edgeLayouts: edgeLayouts
        )
    }

    // MARK: - 混合星系知识星云布局引擎（K12 共享核 × 近邻 9 域扇区 × 研究方向子星座 × 严格零重叠）

    private static func computeConcentricCloudLayout(for graph: TechTreeGraph) -> TechTreeLayoutSnapshot {
        let orderedNodes = graph.topologicalOrder()
        let nodeByID = Dictionary(uniqueKeysWithValues: orderedNodes.map { ($0.id, $0) })

        var prereqsByID: [String: [String]] = [:]
        var outgoingByID: [String: [String]] = [:]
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

        let k12Nodes = orderedNodes.filter { $0.stage <= .highSchool }
        let higherNodes = orderedNodes.filter { $0.stage >= .undergraduate }

        let sectorSourceNodes = higherNodes.isEmpty ? orderedNodes : higherNodes
        let presentDomains = TechTreeDomain.spectralRingOrder.filter { dom in
            sectorSourceNodes.contains { $0.domain == dom }
        }
        let domainList = presentDomains.isEmpty ? [.foundations] : presentDomains
        let domainCount = domainList.count

        let regularSize = CGSize(width: 40, height: 40)
        let milestoneSize = CGSize(width: 46, height: 46)
        let maxDiag = hypot(milestoneSize.width, milestoneSize.height)
        // 为 480+ 主星与 2,780+ 卫星星粒保留绝对防重叠几何边界
        let minChordGap: CGFloat = maxDiag + 26.0   // ~91.05 pt
        let minRadialStep: CGFloat = maxDiag + 22.0 // ~87.05 pt
        let maxRadialJitter: CGFloat = 4.5          // 87.05 - 9.0 = 78.05 > maxDiag (65.05)

        // 1. 按各领域实际高阶课程量与研究方向数分配加权扇区弧度（取代僵硬的 40 度均分）
        struct SectorBounds {
            let start: Double
            let end: Double
            let usableStart: Double
            let usableEnd: Double
            let center: Double
        }

        var domainWeights: [TechTreeDomain: Double] = [:]
        var higherDirectionsByDomain: [TechTreeDomain: [String]] = [:]

        for dom in domainList {
            let domNodes = sectorSourceNodes.filter { $0.domain == dom }
            let dirSet = Array(Set(domNodes.map(\.researchDirection)))
            let dirFirstMeta: [String: (code: String, order: Int)] = {
                var m: [String: (String, Int)] = [:]
                for n in domNodes {
                    let existing = m[n.researchDirection]
                    if existing == nil || (n.disciplineCode, n.customOrder) < (existing!.0, existing!.1) {
                        m[n.researchDirection] = (n.disciplineCode, n.customOrder)
                    }
                }
                return m
            }()
            let sortedDirs = dirSet.sorted { lhs, rhs in
                let ml = dirFirstMeta[lhs] ?? ("9999", Int.max)
                let mr = dirFirstMeta[rhs] ?? ("9999", Int.max)
                if ml.code != mr.code { return ml.code < mr.code }
                if ml.order != mr.order { return ml.order < mr.order }
                return lhs < rhs
            }
            higherDirectionsByDomain[dom] = sortedDirs
            domainWeights[dom] = max(1.0, Double(domNodes.count) + 1.45 * Double(sortedDirs.count))
        }

        let fullCircle = 2.0 * Double.pi
        let sectorMinFloor = min(0.32, (fullCircle * 0.46) / Double(max(1, domainCount)))
        let remainingRadians = max(0.0, fullCircle - sectorMinFloor * Double(domainCount))
        let totalWeight = max(1.0, domainList.reduce(0.0) { $0 + (domainWeights[$1] ?? 1.0) })

        var sectorSpanByDomain: [TechTreeDomain: Double] = [:]
        for dom in domainList {
            let w = domainWeights[dom] ?? 1.0
            sectorSpanByDomain[dom] = sectorMinFloor + remainingRadians * (w / totalWeight)
        }

        let firstSpan = sectorSpanByDomain[domainList[0]] ?? (fullCircle / Double(max(1, domainCount)))
        var cursorAngle = -Double.pi * 0.5 - firstSpan * 0.5
        var sectorBoundsByDomain: [TechTreeDomain: SectorBounds] = [:]
        for dom in domainList {
            let span = sectorSpanByDomain[dom] ?? (fullCircle / Double(max(1, domainCount)))
            let pad = min(0.055, span * 0.08)
            let s0 = cursorAngle
            let s1 = cursorAngle + span
            sectorBoundsByDomain[dom] = SectorBounds(
                start: s0,
                end: s1,
                usableStart: s0 + pad,
                usableEnd: s1 - pad,
                center: (s0 + s1) * 0.5
            )
            cursorAngle = s1
        }

        func normalizeAngle(_ angle: Double, base: Double = -Double.pi) -> Double {
            var a = angle
            while a < base { a += fullCircle }
            while a >= base + fullCircle { a -= fullCircle }
            return a
        }

        // 2. O(V + E) 反向拓扑 DP：计算每颗 K-12 基础课受下游大学专业分布的牵引方位角
        var pullVecX: [String: Double] = [:]
        var pullVecY: [String: Double] = [:]
        pullVecX.reserveCapacity(orderedNodes.count)
        pullVecY.reserveCapacity(orderedNodes.count)

        for n in orderedNodes.reversed() {
            if n.stage >= .undergraduate || higherNodes.isEmpty {
                let theta = sectorBoundsByDomain[n.domain]?.center ?? 0.0
                pullVecX[n.id] = cos(theta)
                pullVecY[n.id] = sin(theta)
            } else {
                var sx = 0.0
                var sy = 0.0
                for childID in outgoingByID[n.id] ?? [] {
                    let cx = pullVecX[childID] ?? 0.0
                    let cy = pullVecY[childID] ?? 0.0
                    let len = hypot(cx, cy)
                    if len > 1e-5 {
                        sx += cx / len
                        sy += cy / len
                    }
                }
                if hypot(sx, sy) < 1e-4 {
                    let fallback = sectorBoundsByDomain[n.domain]?.center ?? 0.0
                    sx = cos(fallback)
                    sy = sin(fallback)
                }
                pullVecX[n.id] = sx
                pullVecY[n.id] = sy
            }
        }

        func deterministicUnitPair(_ key: String) -> (Double, Double) {
            var h: UInt64 = 14_695_981_039_346_656_037
            for b in key.utf8 {
                h ^= UInt64(b)
                h &*= 1_099_511_628_211
            }
            let a = Double(h & 0xFFFF) / 65535.0
            let b = Double((h >> 16) & 0xFFFF) / 65535.0
            return (a * 2.0 - 1.0, b * 2.0 - 1.0)
        }

        // 记录同心环放置条目与阶段标记
        struct PolarPlacement {
            let node: TechTreeNode
            let angle: Double
            let radius: CGFloat
            let ringIndex: Int
        }

        var polarPlacements: [PolarPlacement] = []
        polarPlacements.reserveCapacity(orderedNodes.count)
        var thetaByID: [String: Double] = [:]
        thetaByID.reserveCapacity(orderedNodes.count)

        var concentricRings: [TechTreeConcentricRing] = []
        var nextRingIndex = 0
        var lastPlacedRadius: CGFloat = 0.0

        func minAngleForChord(at radius: CGFloat, gap: CGFloat = minChordGap) -> Double {
            guard radius > gap * 0.52 else { return Double.pi }
            return 2.0 * asin(min(0.98, Double(gap) / (2.0 * Double(radius))))
        }

        // 3. 布局中心 K-12 共享核（Stages 0–2）：沿理想牵引方位角做无碰撞环带分布
        let k12Stages: [TechTreeTextbookStage] = [.elementary, .middleSchool, .highSchool]
        let ringBaseAnchor = sectorBoundsByDomain[domainList[0]]?.start ?? -Double.pi

        for stage in k12Stages {
            let stageItems = k12Nodes.filter { $0.stage == stage }.sorted { lhs, rhs in
                if lhs.customOrder != rhs.customOrder { return lhs.customOrder < rhs.customOrder }
                if lhs.domain.spectralRingIndex != rhs.domain.spectralRingIndex {
                    return lhs.domain.spectralRingIndex < rhs.domain.spectralRingIndex
                }
                return lhs.id < rhs.id
            }
            guard !stageItems.isEmpty else { continue }

            let maxPerK12Ring = 24
            let subRingCount = max(1, Int(ceil(Double(stageItems.count) / Double(maxPerK12Ring))))

            for sub in 0..<subRingCount {
                let sliceStart = (stageItems.count * sub) / subRingCount
                let sliceEnd = (stageItems.count * (sub + 1)) / subRingCount
                let chunk = Array(stageItems[sliceStart..<sliceEnd])
                guard !chunk.isEmpty else { continue }

                let sortedByAzimuth = chunk.map { node -> (node: TechTreeNode, targetTheta: Double) in
                    let raw = atan2(pullVecY[node.id] ?? 0.0, pullVecX[node.id] ?? 1.0)
                    return (node, normalizeAngle(raw, base: ringBaseAnchor))
                }.sorted { lhs, rhs in
                    if abs(lhs.targetTheta - rhs.targetTheta) > 1e-4 { return lhs.targetTheta < rhs.targetTheta }
                    return lhs.node.id < rhs.node.id
                }

                let m = sortedByAzimuth.count
                let minSafeBaseR: CGFloat = (nextRingIndex == 0) ? 190.0 : (lastPlacedRadius + minRadialStep)
                let minCircumferenceR: CGFloat = m <= 1 ? minSafeBaseR : (CGFloat(m) * (minChordGap + 8.0) / CGFloat(fullCircle))
                let chosenR = max(minSafeBaseR, minCircumferenceR)

                let reqStep = minAngleForChord(at: chosenR, gap: minChordGap + 6.0)
                let uniformStep = fullCircle / Double(m)

                // 按圆周最大空隙展开排序，再叠加严格不碰撞的方位吸引
                var assignedAngles = [Double](repeating: 0, count: m)
                if m == 1 {
                    assignedAngles[0] = sortedByAzimuth[0].targetTheta
                } else {
                    var startGapIdx = 0
                    var largestGap = -1.0
                    for i in 0..<m {
                        let a0 = sortedByAzimuth[i].targetTheta
                        let a1 = (i + 1 < m) ? sortedByAzimuth[i + 1].targetTheta : (sortedByAzimuth[0].targetTheta + fullCircle)
                        let g = a1 - a0
                        if g > largestGap {
                            largestGap = g
                            startGapIdx = (i + 1) % m
                        }
                    }

                    let rotated = (0..<m).map { idx -> (node: TechTreeNode, theta: Double) in
                        let src = sortedByAzimuth[(startGapIdx + idx) % m]
                        var th = src.targetTheta
                        if (startGapIdx + idx) >= m { th += fullCircle }
                        return (src.node, th)
                    }
                    let originTheta = rotated[0].theta
                    var unwrapped = [Double](repeating: 0, count: m)
                    for i in 0..<m {
                        let uniformT = originTheta + Double(i) * uniformStep
                        unwrapped[i] = rotated[i].theta * 0.58 + uniformT * 0.42
                    }
                    for i in 1..<m {
                        if unwrapped[i] - unwrapped[i - 1] < reqStep {
                            unwrapped[i] = unwrapped[i - 1] + reqStep
                        }
                    }
                    // 检查尾首相邻是否依然保持安全弦距
                    if (originTheta + fullCircle) - unwrapped[m - 1] < reqStep {
                        let meanAnchor = rotated[0].theta
                        for i in 0..<m {
                            unwrapped[i] = meanAnchor + Double(i) * uniformStep
                        }
                    }
                    for i in 0..<m {
                        let origIdx = (startGapIdx + i) % m
                        assignedAngles[origIdx] = unwrapped[i]
                    }
                }

                // 轻量防错写位置记录
                if sub == 0 {
                    concentricRings.append(
                        TechTreeConcentricRing(
                            id: "ring.\(stage.rawValue).0",
                            stage: stage,
                            title: stage.title,
                            englishLabel: stage.englishLabel,
                            radius: chosenR,
                            isOutermostHorizon: false
                        )
                    )
                }

                for (i, pair) in sortedByAzimuth.enumerated() {
                    let node = pair.node
                    let (_, jRad) = deterministicUnitPair(node.id)
                    let finalR = chosenR + CGFloat(jRad) * maxRadialJitter * 0.75
                    let finalTheta = assignedAngles[i]
                    polarPlacements.append(PolarPlacement(node: node, angle: finalTheta, radius: finalR, ringIndex: nextRingIndex))
                    thetaByID[node.id] = finalTheta
                }

                lastPlacedRadius = chosenR
                nextRingIndex += 1
            }
        }

        // 4. 构建 59 个研究方向星座扇区角边界，并布局 Stages 3–4 专业与专著星域
        struct DirSliceBounds {
            let domain: TechTreeDomain
            let researchDirection: String
            let disciplineCode: String
            let firstLevelDiscipline: String
            let startAngle: Double
            let endAngle: Double
            let usableStart: Double
            let usableEnd: Double
        }

        var dirSlicesByKey: [String: DirSliceBounds] = [:]
        var orderedDirKeys: [String] = []
        let higherNodesByDir = Dictionary(grouping: higherNodes) { "\($0.domain.rawValue)::\($0.researchDirection)" }

        for dom in domainList {
            guard let sec = sectorBoundsByDomain[dom] else { continue }
            let dirs = higherDirectionsByDomain[dom] ?? []
            guard !dirs.isEmpty else { continue }

            let usableSpan = max(0.05, sec.usableEnd - sec.usableStart)
            let gapCount = max(0, dirs.count - 1)
            let dirGap = dirs.count <= 1 ? 0.0 : min(0.032, (usableSpan * 0.22) / Double(gapCount))
            let netSpan = max(0.03, usableSpan - dirGap * Double(gapCount))

            var weights: [Double] = []
            for d in dirs {
                let key = "\(dom.rawValue)::\(d)"
                let nodesInDir = higherNodesByDir[key] ?? []
                weights.append(max(1.0, Double(nodesInDir.count) * 0.75 + 1.2))
            }
            let sumW = max(1.0, weights.reduce(0.0, +))

            var angleCursor = sec.usableStart
            for (idx, d) in dirs.enumerated() {
                let key = "\(dom.rawValue)::\(d)"
                let sliceW = netSpan * (weights[idx] / sumW)
                let sliceEnd = angleCursor + sliceW
                let pad = min(0.012, sliceW * 0.14)
                let nodesInDir = higherNodesByDir[key] ?? []
                let sample = nodesInDir.first
                dirSlicesByKey[key] = DirSliceBounds(
                    domain: dom,
                    researchDirection: d,
                    disciplineCode: sample?.disciplineCode ?? "0000",
                    firstLevelDiscipline: sample?.firstLevelDiscipline ?? dom.shortTitle,
                    startAngle: angleCursor,
                    endAngle: sliceEnd,
                    usableStart: angleCursor + pad,
                    usableEnd: sliceEnd - pad
                )
                orderedDirKeys.append(key)
                angleCursor = sliceEnd + dirGap
            }
        }

        // 计算高阶方向内部相对拓扑深度（Stage 3 与 Stage 4 严格分离分层，顶点星稳居最外沿）
        var ugTrackByID: [String: Int] = [:]
        var gradTrackByID: [String: Int] = [:]

        var maxGradNonApexDepthByDir: [String: Int] = [:]
        for node in orderedNodes where node.stage >= .undergraduate {
            let dirKey = "\(node.domain.rawValue)::\(node.researchDirection)"
            var sameDirDepth = 0
            for pID in prereqsByID[node.id] ?? [] {
                guard let pNode = nodeByID[pID], pNode.stage == node.stage,
                      pNode.domain == node.domain, pNode.researchDirection == node.researchDirection else { continue }
                if node.stage == .undergraduate {
                    sameDirDepth = max(sameDirDepth, (ugTrackByID[pID] ?? 0) + 1)
                } else {
                    sameDirDepth = max(sameDirDepth, (gradTrackByID[pID] ?? 0) + 1)
                }
            }
            if node.stage == .undergraduate {
                ugTrackByID[node.id] = sameDirDepth
            } else {
                gradTrackByID[node.id] = sameDirDepth
                if !node.isDirectionApex {
                    maxGradNonApexDepthByDir[dirKey] = max(maxGradNonApexDepthByDir[dirKey] ?? 0, sameDirDepth)
                }
            }
        }
        // 将研究方向顶点节点统一校准到该方向专著外沿之后（确保峰顶信标向外清晰展开）
        for node in orderedNodes where node.stage == .graduateResearch && node.isDirectionApex {
            let dirKey = "\(node.domain.rawValue)::\(node.researchDirection)"
            let baseMin = (maxGradNonApexDepthByDir[dirKey] ?? 0) + 1
            var prereqApexTrack = baseMin
            for pID in prereqsByID[node.id] ?? [] {
                if let pNode = nodeByID[pID], pNode.stage == .graduateResearch,
                   pNode.domain == node.domain, pNode.researchDirection == node.researchDirection {
                    prereqApexTrack = max(prereqApexTrack, (gradTrackByID[pID] ?? 0) + 1)
                }
            }
            gradTrackByID[node.id] = max(baseMin, prereqApexTrack)
        }

        // 将每个方向子弧内的多个同层节点按局部 Barycenter 排布，并执行贪心无碰撞环带推进
        func placeHigherStageNodes(
            stage: TechTreeTextbookStage,
            initialTracks: [String: Int],
            ringGapMultiplier: CGFloat
        ) {
            let stageNodes = orderedNodes.filter { $0.stage == stage }
            guard !stageNodes.isEmpty else { return }

            var trackNodesMap: [Int: [TechTreeNode]] = [:]
            for n in stageNodes {
                let t = initialTracks[n.id] ?? 0
                trackNodesMap[t, default: []].append(n)
            }

            let sortedInitialTracks = trackNodesMap.keys.sorted()
            var pendingFromPrevious: [TechTreeNode] = []
            var isFirstRingOfStage = true
            var cursorTrack = sortedInitialTracks.first ?? 0
            let maxInitialTrack = sortedInitialTracks.last ?? 0

            while cursorTrack <= maxInitialTrack || !pendingFromPrevious.isEmpty {
                var candidates = pendingFromPrevious
                if let atTrack = trackNodesMap[cursorTrack] {
                    candidates.append(contentsOf: atTrack)
                }
                pendingFromPrevious.removeAll(keepingCapacity: true)

                if candidates.isEmpty {
                    cursorTrack += 1
                    continue
                }

                // 按方向分组，并在各方向子弧内根据前置节点角度排序（Barycenter 光滑化）
                let groupedByDir = Dictionary(grouping: candidates) { "\($0.domain.rawValue)::\($0.researchDirection)" }
                var candidatePolar: [(node: TechTreeNode, targetTheta: Double, isVertex: Bool)] = []
                candidatePolar.reserveCapacity(candidates.count)

                for (dirKey, group) in groupedByDir {
                    let slice = dirSlicesByKey[dirKey]
                    let uStart = slice?.usableStart ?? (sectorBoundsByDomain[group[0].domain]?.usableStart ?? 0.0)
                    let uEnd = slice?.usableEnd ?? (sectorBoundsByDomain[group[0].domain]?.usableEnd ?? 0.2)
                    let midTheta = (uStart + uEnd) * 0.5

                    let orderedGroup = group.sorted { lhs, rhs in
                        if lhs.isDirectionApex != rhs.isDirectionApex { return !lhs.isDirectionApex }
                        let avgPrereqTheta: (TechTreeNode) -> Double = { n in
                            let pts = (prereqsByID[n.id] ?? []).compactMap { thetaByID[$0] }
                            if pts.isEmpty { return midTheta }
                            var sx = 0.0, sy = 0.0
                            for pt in pts { sx += cos(pt); sy += sin(pt) }
                            return atan2(sy, sx)
                        }
                        let aL = normalizeAngle(avgPrereqTheta(lhs), base: uStart - Double.pi * 0.5)
                        let aR = normalizeAngle(avgPrereqTheta(rhs), base: uStart - Double.pi * 0.5)
                        if abs(aL - aR) > 1e-4 { return aL < aR }
                        if lhs.customOrder != rhs.customOrder { return lhs.customOrder < rhs.customOrder }
                        return lhs.id < rhs.id
                    }

                    let cnt = orderedGroup.count
                    for (idx, n) in orderedGroup.enumerated() {
                        let th: Double
                        if cnt == 1 {
                            th = midTheta
                        } else {
                            let frac = Double(idx) / Double(max(1, cnt - 1))
                            th = uStart + frac * max(0.005, uEnd - uStart)
                        }
                        candidatePolar.append((n, normalizeAngle(th, base: ringBaseAnchor), n.isDirectionApex))
                    }
                }

                candidatePolar.sort { lhs, rhs in
                    if abs(lhs.targetTheta - rhs.targetTheta) > 1e-6 { return lhs.targetTheta < rhs.targetTheta }
                    return lhs.node.id < rhs.node.id
                }

                let minStep = isFirstRingOfStage ? (minRadialStep * ringGapMultiplier) : minRadialStep
                let ringBaseR = lastPlacedRadius == 0 ? 220.0 : (lastPlacedRadius + minStep)
                // 允许适度自适应扩径以一次吸纳本层多数星点，上限保证不引爆画布
                let maxSoftR = ringBaseR + 28.0
                let requiredMinGap = minAngleForChord(at: maxSoftR, gap: minChordGap + 4.0)

                // 若单层包含顶点与非顶点混合，优先保留非顶点节点在内圈、顶点可自然顺延至外层，确保峰顶稳踞外缘
                var accepted: [(node: TechTreeNode, theta: Double)] = []
                for item in candidatePolar {
                    if let prev = accepted.last, (item.targetTheta - prev.theta) < requiredMinGap {
                        pendingFromPrevious.append(item.node)
                    } else {
                        accepted.append((item.node, item.targetTheta))
                    }
                }
                // 校验末位与首位跨 2π 回环处是否重叠
                while accepted.count >= 2,
                      (accepted[0].theta + fullCircle - accepted[accepted.count - 1].theta) < requiredMinGap {
                    let popped = accepted.removeLast()
                    pendingFromPrevious.append(popped.node)
                }

                // 若所有剩余节点都是极窄角度冲突，强制兜底收容其中 1 颗推进环，保证环路必定收敛
                if accepted.isEmpty, let forced = candidatePolar.first {
                    accepted.append((forced.node, forced.targetTheta))
                    pendingFromPrevious = candidatePolar.dropFirst().map(\.node)
                }

                var actualMinAngleGap = Double.pi
                if accepted.count >= 2 {
                    for i in 0..<accepted.count {
                        let a0 = accepted[i].theta
                        let a1 = (i + 1 < accepted.count) ? accepted[i + 1].theta : (accepted[0].theta + fullCircle)
                        actualMinAngleGap = min(actualMinAngleGap, max(0.004, a1 - a0))
                    }
                }
                let chordRadius = minChordGap / (2.0 * CGFloat(max(0.003, sin(actualMinAngleGap * 0.5))))
                let finalRingR = max(ringBaseR, chordRadius)

                if isFirstRingOfStage {
                    concentricRings.append(
                        TechTreeConcentricRing(
                            id: "ring.\(stage.rawValue).0",
                            stage: stage,
                            title: stage.title,
                            englishLabel: stage.englishLabel,
                            radius: finalRingR,
                            isOutermostHorizon: (stage == .graduateResearch)
                        )
                    )
                    isFirstRingOfStage = false
                }

                for item in accepted {
                    let (jAngle, jRad) = deterministicUnitPair(item.node.id)
                    let angleJitter = item.node.isDirectionApex ? 0.0 : jAngle * min(0.0045, actualMinAngleGap * 0.08)
                    let radJitter = item.node.isDirectionApex ? 0.0 : CGFloat(jRad) * maxRadialJitter
                    let posR = finalRingR + radJitter
                    let posT = item.theta + angleJitter
                    polarPlacements.append(
                        PolarPlacement(node: item.node, angle: posT, radius: posR, ringIndex: nextRingIndex)
                    )
                    thetaByID[item.node.id] = posT
                }

                lastPlacedRadius = finalRingR
                nextRingIndex += 1
                cursorTrack += 1
            }
        }

        placeHigherStageNodes(stage: .undergraduate, initialTracks: ugTrackByID, ringGapMultiplier: 1.25)
        placeHigherStageNodes(stage: .graduateResearch, initialTracks: gradTrackByID, ringGapMultiplier: 1.22)

        // 5. 计算最终画布几何与所有笛卡尔坐标、卫星微粒与方向星座区块
        let outermostNodeRadius = max(220.0, lastPlacedRadius)
        let outerHorizonRadius = outermostNodeRadius + maxDiag * 0.85 + 68.0
        let canvasHalf = outerHorizonRadius + 240.0
        let center = CGPoint(x: canvasHalf, y: canvasHalf)
        let canvasSize = CGSize(width: canvasHalf * 2.0, height: canvasHalf * 2.0)

        var cloudSectors: [TechTreeCloudSector] = []
        for dom in domainList {
            guard let sb = sectorBoundsByDomain[dom] else { continue }
            let cnt = orderedNodes.filter { $0.domain == dom }.count
            cloudSectors.append(
                TechTreeCloudSector(
                    domain: dom,
                    title: dom.title,
                    accentHex: dom.accentHex,
                    centerAngleRadians: sb.center,
                    startAngleRadians: sb.start,
                    endAngleRadians: sb.end,
                    nodeCount: cnt
                )
            )
        }

        var nodeLayouts: [TechTreeNodeLayout] = []
        nodeLayouts.reserveCapacity(orderedNodes.count)
        var layoutByID: [String: TechTreeNodeLayout] = [:]
        var satelliteUnitsByNode: [String: [TechTreeSatelliteUnitLayout]] = [:]
        satelliteUnitsByNode.reserveCapacity(orderedNodes.count)
        var laneCountersByRing: [Int: Int] = [:]
        let goldenAngle = 2.39996322972865332

        for p in polarPlacements {
            let sz = (p.node.isMilestone || p.node.isDirectionApex) ? milestoneSize : regularSize
            let pos = CGPoint(
                x: center.x + p.radius * CGFloat(cos(p.angle)),
                y: center.y + p.radius * CGFloat(sin(p.angle))
            )
            let lane = laneCountersByRing[p.ringIndex, default: 0]
            laneCountersByRing[p.ringIndex] = lane + 1

            let layout = TechTreeNodeLayout(
                nodeID: p.node.id,
                position: pos,
                size: sz,
                layer: p.ringIndex,
                lane: lane,
                domain: p.node.domain,
                tier: p.node.tier
            )
            nodeLayouts.append(layout)
            layoutByID[p.node.id] = layout

            let units = p.node.resolvedKnowledgeUnits
            if !units.isEmpty {
                let (jAngle, _) = deterministicUnitPair(p.node.id)
                let phaseOffset = (jAngle + 1.0) * Double.pi
                var satellites: [TechTreeSatelliteUnitLayout] = []
                satellites.reserveCapacity(units.count)
                for (uIdx, unit) in units.enumerated() {
                    let orbitR = CGFloat(20.0 + 5.6 * sqrt(Double(uIdx) + 0.65))
                    let theta = phaseOffset + Double(uIdx) * goldenAngle
                    let worldPt = CGPoint(
                        x: pos.x + orbitR * CGFloat(cos(theta)),
                        y: pos.y + orbitR * CGFloat(sin(theta))
                    )
                    satellites.append(
                        TechTreeSatelliteUnitLayout(
                            unitID: unit.id,
                            nodeID: p.node.id,
                            title: unit.title,
                            textbookRef: unit.textbookRef,
                            xp: unit.xp,
                            indexInNode: uIdx,
                            worldPosition: worldPt,
                            radius: 3.1,
                            domain: p.node.domain
                        )
                    )
                }
                satelliteUnitsByNode[p.node.id] = satellites
            }
        }

        // 生成研究方向星座元数据（供视图 LOD 渲染扇区弧带、峰顶信标光锥与筛选锚点飞行）
        var dirPlacementsMap: [String: [PolarPlacement]] = [:]
        for p in polarPlacements where p.node.stage >= .undergraduate {
            dirPlacementsMap["\(p.node.domain.rawValue)::\(p.node.researchDirection)", default: []].append(p)
        }
        var directionClusters: [TechTreeDirectionClusterLayout] = []
        directionClusters.reserveCapacity(orderedDirKeys.count)
        for key in orderedDirKeys {
            guard let slice = dirSlicesByKey[key], let items = dirPlacementsMap[key], !items.isEmpty else { continue }
            var sumX: CGFloat = 0
            var sumY: CGFloat = 0
            var minR: CGFloat = .greatestFiniteMagnitude
            var maxR: CGFloat = 0
            var apexIDs: [String] = []
            for p in items {
                if let nl = layoutByID[p.node.id] {
                    sumX += nl.position.x
                    sumY += nl.position.y
                }
                minR = min(minR, p.radius)
                maxR = max(maxR, p.radius)
                if p.node.isDirectionApex { apexIDs.append(p.node.id) }
            }
            let cnt = CGFloat(items.count)
            directionClusters.append(
                TechTreeDirectionClusterLayout(
                    id: key,
                    domain: slice.domain,
                    disciplineCode: slice.disciplineCode,
                    firstLevelDiscipline: slice.firstLevelDiscipline,
                    researchDirection: slice.researchDirection,
                    center: CGPoint(x: sumX / cnt, y: sumY / cnt),
                    startAngleRadians: slice.startAngle,
                    endAngleRadians: slice.endAngle,
                    innerRadius: max(120, minR - 26),
                    outerRadius: maxR + 30,
                    nodeCount: items.count,
                    apexNodeIDs: apexIDs
                )
            )
        }

        // 构建有向依附星轨曲线（同方向柔直，跨领域弧跃迁）
        var edgeLayouts: [TechTreeEdgeLayout] = []
        for node in orderedNodes {
            guard let targetLayout = layoutByID[node.id] else { continue }
            var seen = Set<String>()
            for prereqID in node.prerequisiteIDs where seen.insert(prereqID).inserted {
                guard let sourceLayout = layoutByID[prereqID],
                      let sourceNode = nodeByID[prereqID] else {
                    continue
                }
                let fromPoint = sourceLayout.position
                let toPoint = targetLayout.position
                let isCrossDomain = sourceNode.domain != node.domain

                let mid = CGPoint(x: (fromPoint.x + toPoint.x) * 0.5, y: (fromPoint.y + toPoint.y) * 0.5)
                let dxMid = mid.x - center.x
                let dyMid = mid.y - center.y
                let distMid = max(1.0, hypot(dxMid, dyMid))
                let arcLift: CGFloat = isCrossDomain ? 48.0 : 12.0
                let liftVec = CGPoint(x: (dxMid / distMid) * arcLift, y: (dyMid / distMid) * arcLift)

                let c1 = CGPoint(
                    x: fromPoint.x + (mid.x - fromPoint.x) * 0.65 + liftVec.x * 0.55,
                    y: fromPoint.y + (mid.y - fromPoint.y) * 0.65 + liftVec.y * 0.55
                )
                let c2 = CGPoint(
                    x: toPoint.x + (mid.x - toPoint.x) * 0.65 + liftVec.x * 0.55,
                    y: toPoint.y + (mid.y - toPoint.y) * 0.65 + liftVec.y * 0.55
                )

                edgeLayouts.append(
                    TechTreeEdgeLayout(
                        fromID: prereqID,
                        toID: node.id,
                        fromPoint: fromPoint,
                        toPoint: toPoint,
                        control1: c1,
                        control2: c2,
                        isCrossDomain: isCrossDomain
                    )
                )
            }
        }

        return TechTreeLayoutSnapshot(
            graphID: graph.id,
            revision: graph.revision,
            direction: .concentricCloud,
            canvasSize: canvasSize,
            tierBands: [],
            domainZones: [],
            concentricRings: concentricRings,
            cloudSectors: cloudSectors,
            directionClusters: directionClusters,
            cloudCenter: center,
            outerHorizonRadius: outerHorizonRadius,
            nodeLayouts: nodeLayouts,
            edgeLayouts: edgeLayouts,
            satelliteUnitsByNode: satelliteUnitsByNode
        )
    }

    private static func barycenterScore(
        for nodeID: String,
        neighbors: [String],
        laneIndexByID: [String: Double],
        fallback: Double
    ) -> Double {
        let lanes = neighbors.compactMap { laneIndexByID[$0] }
        guard !lanes.isEmpty else { return fallback }
        let sum = lanes.reduce(0.0, +)
        return sum / Double(lanes.count)
    }
}
