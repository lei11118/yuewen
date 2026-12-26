import CoreGraphics
import Foundation

/// 科技树排版布局模式：纵向攀登技能树（默认）、横向学段脉络、纵向梯阶与旧版兼容别名。
public enum TechTreeLayoutDirection: String, CaseIterable, Codable, Hashable, Sendable {
    case verticalClimbTree = "vertical_climb_tree"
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

/// 多尺度语义知识星云中的学科/研究方向星域疆域轮廓（支持平滑外边界、内部空洞孔洞及教学边界锚点）。
public struct TechTreeTerritoryContour: Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let discipline: TechTreeDomain
    public let subfieldID: String?
    public let title: String
    public let englishTitle: String
    public let classificationCode: String
    public let accentHex: String
    public let unsolvedFrontierSummary: String
    public let outerPolygons: [[CGPoint]]
    public let holePolygons: [[CGPoint]]
    public let centroid: CGPoint
    public let boundingRect: CGRect
    public let nodeCount: Int
    public let apexNodeIDs: [String]
    public let frontierMarkers: [CGPoint]

    public var isMacroDiscipline: Bool {
        subfieldID == nil
    }

    public init(
        id: String,
        discipline: TechTreeDomain,
        subfieldID: String? = nil,
        title: String,
        englishTitle: String,
        classificationCode: String = "",
        accentHex: String,
        unsolvedFrontierSummary: String = "",
        outerPolygons: [[CGPoint]],
        holePolygons: [[CGPoint]] = [],
        centroid: CGPoint,
        boundingRect: CGRect,
        nodeCount: Int,
        apexNodeIDs: [String] = [],
        frontierMarkers: [CGPoint] = []
    ) {
        self.id = id
        self.discipline = discipline
        self.subfieldID = subfieldID
        self.title = title
        self.englishTitle = englishTitle
        self.classificationCode = classificationCode
        self.accentHex = accentHex
        self.unsolvedFrontierSummary = unsolvedFrontierSummary
        self.outerPolygons = outerPolygons
        self.holePolygons = holePolygons
        self.centroid = centroid
        self.boundingRect = boundingRect
        self.nodeCount = nodeCount
        self.apexNodeIDs = apexNodeIDs
        self.frontierMarkers = frontierMarkers
    }
}

/// 宏观学科大陆之间的聚合知识流桥接光丝束（用于极小缩放全览）。
public struct TechTreeDisciplineBridge: Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let fromDiscipline: TechTreeDomain
    public let toDiscipline: TechTreeDomain
    public let fromPoint: CGPoint
    public let toPoint: CGPoint
    public let controlPoint: CGPoint
    public let edgeCount: Int

    public init(
        fromDiscipline: TechTreeDomain,
        toDiscipline: TechTreeDomain,
        fromPoint: CGPoint,
        toPoint: CGPoint,
        controlPoint: CGPoint,
        edgeCount: Int
    ) {
        let a = min(fromDiscipline.rawValue, toDiscipline.rawValue)
        let b = max(fromDiscipline.rawValue, toDiscipline.rawValue)
        self.id = "\(a)<->\(b)"
        self.fromDiscipline = fromDiscipline
        self.toDiscipline = toDiscipline
        self.fromPoint = fromPoint
        self.toPoint = toPoint
        self.controlPoint = controlPoint
        self.edgeCount = edgeCount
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
    public let subfieldID: String?
    public let tier: TechTreeTier

    public init(
        nodeID: String,
        position: CGPoint,
        size: CGSize,
        layer: Int,
        lane: Int,
        domain: TechTreeDomain,
        subfieldID: String? = nil,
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
        self.subfieldID = subfieldID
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
    public let macroTerritories: [TechTreeTerritoryContour]
    public let subfieldTerritories: [TechTreeTerritoryContour]
    public let interDisciplineBridges: [TechTreeDisciplineBridge]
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
        macroTerritories: [TechTreeTerritoryContour] = [],
        subfieldTerritories: [TechTreeTerritoryContour] = [],
        interDisciplineBridges: [TechTreeDisciplineBridge] = [],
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
        self.macroTerritories = macroTerritories
        self.subfieldTerritories = subfieldTerritories
        self.interDisciplineBridges = interDisciplineBridges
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

    public func macroTerritory(for discipline: TechTreeDomain) -> TechTreeTerritoryContour? {
        macroTerritories.first { $0.discipline == discipline }
    }

    public func subfieldTerritory(for subfieldID: String) -> TechTreeTerritoryContour? {
        subfieldTerritories.first { $0.subfieldID == subfieldID || $0.id == subfieldID }
    }

    /// 命中当前屏幕缩放层级对应的星域轮廓（微观/中观优先命中研究分支，宏观命中大学科）。
    public func territoryContaining(worldPoint: CGPoint, at zoomScale: CGFloat) -> TechTreeTerritoryContour? {
        if zoomScale >= 0.42 {
            for sf in subfieldTerritories where sf.boundingRect.contains(worldPoint) {
                if Self.polygonSetContains(worldPoint, outers: sf.outerPolygons, holes: sf.holePolygons) {
                    return sf
                }
            }
        }
        for macro in macroTerritories where macro.boundingRect.contains(worldPoint) {
            if Self.polygonSetContains(worldPoint, outers: macro.outerPolygons, holes: macro.holePolygons) {
                return macro
            }
        }
        return nil
    }

    private static func polygonSetContains(_ pt: CGPoint, outers: [[CGPoint]], holes: [[CGPoint]]) -> Bool {
        let inOuter = outers.contains { poly in pointInPolygon(pt, polygon: poly) }
        guard inOuter else { return false }
        let inHole = holes.contains { hole in pointInPolygon(pt, polygon: hole) }
        return !inHole
    }

    private static func pointInPolygon(_ p: CGPoint, polygon: [CGPoint]) -> Bool {
        guard polygon.count >= 3 else { return false }
        var inside = false
        var j = polygon.count - 1
        for i in 0..<polygon.count {
            let pi = polygon[i]
            let pj = polygon[j]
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
            return computeSemanticNebulaLayout(for: graph)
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

        // 统计实际包含节点的领域（按星图近邻光谱环顺序排列，O(N)）
        var presentDomainSet = Set<TechTreeDomain>()
        for node in orderedNodes { presentDomainSet.insert(node.domain) }
        let presentDomains = TechTreeDomain.spectralRingOrder.filter { presentDomainSet.contains($0) }
        let domainList = presentDomains.isEmpty ? [.mathematics] : presentDomains
        let domainOrderIndex = Dictionary(uniqueKeysWithValues: domainList.enumerated().map { ($0.element, $0.offset) })

        // 2. 初始化同层节点排序，仅记录每层实际非空领域（避免深链 24 × maxLayer 空桶退化）
        let layerCount = maxLayer + 1
        var layerDomainBuckets: [[TechTreeDomain: [TechTreeNode]]] = Array(repeating: [:], count: layerCount)
        var presentDomainsByLayer: [[TechTreeDomain]] = Array(repeating: [], count: layerCount)

        for node in orderedNodes {
            let l = layerByID[node.id] ?? 0
            if layerDomainBuckets[l][node.domain] == nil {
                presentDomainsByLayer[l].append(node.domain)
            }
            layerDomainBuckets[l][node.domain, default: []].append(node)
        }
        for layer in layerIndices {
            presentDomainsByLayer[layer].sort { (domainOrderIndex[$0] ?? 0) < (domainOrderIndex[$1] ?? 0) }
            for domain in presentDomainsByLayer[layer] {
                layerDomainBuckets[layer][domain]?.sort { lhs, rhs in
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
            for domain in presentDomainsByLayer[layer] {
                let bucket = layerDomainBuckets[layer][domain] ?? []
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
                var changedLayer = false
                for domain in presentDomainsByLayer[layer] {
                    guard let bucket = layerDomainBuckets[layer][domain], bucket.count > 1 else { continue }
                    changedLayer = true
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
                    layerDomainBuckets[layer][domain] = sorted
                }
                if changedLayer {
                    refreshLaneIndices(for: layer)
                }
            }

            // Upward pass: 依据下游后继节点的重心调整上游层排序
            for layer in layerIndices.dropLast().reversed() {
                var changedLayer = false
                for domain in presentDomainsByLayer[layer] {
                    guard let bucket = layerDomainBuckets[layer][domain], bucket.count > 1 else { continue }
                    changedLayer = true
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
                    layerDomainBuckets[layer][domain] = sorted
                }
                if changedLayer {
                    refreshLaneIndices(for: layer)
                }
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

        // 计算每条领域泳道在垂直交轴方向上所需要的最小容纳跨度（单趟遍历非空桶，O(N)）
        let defaultMinCellSpan: CGFloat = direction == .leftToRight ? 112 : 240
        var domainMinorSpan: [TechTreeDomain: CGFloat] = Dictionary(uniqueKeysWithValues: domainList.map { ($0, defaultMinCellSpan) })
        var domainNodeCount: [TechTreeDomain: Int] = Dictionary(uniqueKeysWithValues: domainList.map { ($0, 0) })

        for layer in layerIndices {
            for domain in presentDomainsByLayer[layer] {
                guard let bucket = layerDomainBuckets[layer][domain], !bucket.isEmpty else { continue }
                domainNodeCount[domain, default: 0] += bucket.count
                let sumCards = bucket.reduce(CGFloat(0)) { partial, node in
                    let sz = cardSize(for: node)
                    return partial + (direction == .leftToRight ? sz.height : sz.width)
                }
                let gaps = CGFloat(max(0, bucket.count - 1)) * itemGap
                domainMinorSpan[domain] = max(domainMinorSpan[domain] ?? defaultMinCellSpan, sumCards + gaps + domainPadding * 2)
            }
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

            for domain in presentDomainsByLayer[layer] {
                guard let bucket = layerDomainBuckets[layer][domain], !bucket.isEmpty else { continue }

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

    // computeSemanticNebulaLayout implemented in TechTreeSemanticNebulaLayout.swift

    /// 为迷雾显影子图计算纵向攀登或同心圆多技能树布局（保持旧签名兼容）。
    public nonisolated static func computeSkillTreeLayout(
        projection: TechTreeVisibilityProjection,
        progress: TechTreeProgressState,
        mode: TechTreeDisplayMode = .verticalLadder
    ) -> TechTreeSkillTreeSnapshot {
        switch mode {
        case .verticalLadder:
            return TechTreeSkillTreeLayout.compute(projection: projection, progress: progress)
        case .concentricRing:
            return TechTreeConcentricTreeLayout.compute(projection: projection, progress: progress)
        }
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
