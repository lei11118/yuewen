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
    public let cloudCenter: CGPoint?
    public let outerHorizonRadius: CGFloat
    public let nodeLayouts: [TechTreeNodeLayout]
    public let edgeLayouts: [TechTreeEdgeLayout]
    public let satelliteUnitsByNode: [String: [TechTreeSatelliteUnitLayout]]
    public let totalSatelliteCount: Int
    public let nodeLayoutByID: [String: TechTreeNodeLayout]

    public init(
        graphID: String,
        revision: Int,
        direction: TechTreeLayoutDirection,
        canvasSize: CGSize,
        tierBands: [TechTreeTierBand],
        domainZones: [TechTreeDomainZone],
        concentricRings: [TechTreeConcentricRing] = [],
        cloudSectors: [TechTreeCloudSector] = [],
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
        self.cloudCenter = cloudCenter
        self.outerHorizonRadius = outerHorizonRadius
        self.nodeLayouts = nodeLayouts
        self.edgeLayouts = edgeLayouts
        self.satelliteUnitsByNode = satelliteUnitsByNode
        self.totalSatelliteCount = satelliteUnitsByNode.values.reduce(0) { $0 + $1.count }
        self.nodeLayoutByID = Dictionary(uniqueKeysWithValues: nodeLayouts.map { ($0.nodeID, $0) })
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
        // 按 6 大教育学段作为语义基准层，同时保证所有依赖边严格由低 Layer 指向高 Layer。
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

        // 统计实际包含节点的领域（按 sortIndex 排列）
        let presentDomains = TechTreeDomain.allCases.filter { domain in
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
            let inferredStage = TechTreeTextbookStage(rawValue: min(5, layer)) ?? .frontierHorizon
            let tier = inferredStage.defaultTier
            let centerMajor = layerMajorStart + CGFloat(layer) * layerPitch + bandPitchCenterOffset
            let bandTitle = layer <= 5 ? inferredStage.title : "\(inferredStage.shortTitle) · L\(layer)"
            let bandSubtitle = layer <= 5 ? inferredStage.englishLabel : "Extended Frontier · Layer \(layer)"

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

    // MARK: - 同心扩圈「全教科书知识节点云」布局引擎（严格几何零重叠 + 最外层边界环）

    private static func computeConcentricCloudLayout(for graph: TechTreeGraph) -> TechTreeLayoutSnapshot {
        let orderedNodes = graph.topologicalOrder()
        let nodeByID = Dictionary(uniqueKeysWithValues: orderedNodes.map { ($0.id, $0) })

        let presentDomains = TechTreeDomain.allCases.filter { dom in
            orderedNodes.contains { $0.domain == dom }
        }
        let domainList = presentDomains.isEmpty ? [.foundations] : presentDomains
        let domainCount = domainList.count

        let regularSize = CGSize(width: 40, height: 40)
        let milestoneSize = CGSize(width: 46, height: 46)
        let maxDiag = hypot(milestoneSize.width, milestoneSize.height)
        // 为 360+ 主星与 2,600+ 微知识点卫星星云留足安全弦距与径向步距
        let minChordGap = maxDiag + 48.0
        let minRadialStep = maxDiag + 42.0

        // 为呈现 Obsidian 星云聚落感，同时保持高密度学段径向舒展，每环每域至多 4 星
        let maxItemsPerSectorPerRing = 4

        struct CloudRingSpec {
            let stage: TechTreeTextbookStage
            let subIndex: Int
            let isFirstSubRingOfStage: Bool
            var domainBuckets: [TechTreeDomain: [TechTreeNode]]
        }

        var ringSpecs: [CloudRingSpec] = []
        let presentStages = TechTreeTextbookStage.allCases.filter { stage in
            orderedNodes.contains { $0.stage == stage }
        }
        let stagesToBuild = presentStages.isEmpty ? [.elementary] : presentStages

        for stage in stagesToBuild {
            let stageNodes = orderedNodes.filter { $0.stage == stage }
            var maxCountInAnyDomain = 0
            var byDomain: [TechTreeDomain: [TechTreeNode]] = [:]
            for dom in domainList {
                let items = stageNodes
                    .filter { $0.domain == dom }
                    .sorted { lhs, rhs in
                        if lhs.customOrder != rhs.customOrder { return lhs.customOrder < rhs.customOrder }
                        return lhs.id < rhs.id
                    }
                byDomain[dom] = items
                maxCountInAnyDomain = max(maxCountInAnyDomain, items.count)
            }
            let subRingCount = max(1, Int(ceil(Double(maxCountInAnyDomain) / Double(maxItemsPerSectorPerRing))))
            for sub in 0..<subRingCount {
                var sliceBuckets: [TechTreeDomain: [TechTreeNode]] = [:]
                for dom in domainList {
                    let items = byDomain[dom] ?? []
                    guard !items.isEmpty else {
                        sliceBuckets[dom] = []
                        continue
                    }
                    let start = (items.count * sub) / subRingCount
                    let end = (items.count * (sub + 1)) / subRingCount
                    sliceBuckets[dom] = Array(items[start..<end])
                }
                ringSpecs.append(
                    CloudRingSpec(
                        stage: stage,
                        subIndex: sub,
                        isFirstSubRingOfStage: sub == 0,
                        domainBuckets: sliceBuckets
                    )
                )
            }
        }

        // 计算每条同心子环的最小防碰撞角度与安全半径
        let wedgeSpan = (2.0 * Double.pi) / Double(max(1, domainCount))
        let startAngleBase = -Double.pi / 2.0 - wedgeSpan * 0.5
        let sectorPadding = min(0.08, wedgeSpan * 0.14)

        var ringRadii: [CGFloat] = []
        ringRadii.reserveCapacity(ringSpecs.count)
        var currentRadius: CGFloat = 340.0

        for (rIdx, spec) in ringSpecs.enumerated() {
            var itemAngles: [Double] = []
            for (dIdx, dom) in domainList.enumerated() {
                let count = spec.domainBuckets[dom]?.count ?? 0
                guard count > 0 else { continue }
                let sStart = startAngleBase + Double(dIdx) * wedgeSpan + sectorPadding
                let sEnd = startAngleBase + Double(dIdx + 1) * wedgeSpan - sectorPadding
                let usable = max(0.04, sEnd - sStart)
                for k in 0..<count {
                    let t = (Double(k) + 0.5) / Double(count)
                    itemAngles.append(sStart + t * usable)
                }
            }
            itemAngles.sort()

            var minAngularGap = Double.pi * 2.0
            if itemAngles.count >= 2 {
                for i in 0..<itemAngles.count {
                    let a0 = itemAngles[i]
                    let a1 = (i + 1 < itemAngles.count) ? itemAngles[i + 1] : (itemAngles[0] + Double.pi * 2.0)
                    minAngularGap = min(minAngularGap, max(0.004, a1 - a0))
                }
            }

            let safeSin = max(0.002, sin(minAngularGap * 0.5))
            let requiredRadiusForChord = minChordGap / (2.0 * CGFloat(safeSin))
            let minRingR = rIdx == 0 ? CGFloat(240.0) : (currentRadius + minRadialStep)
            let chosenRadius = max(minRingR, requiredRadiusForChord)
            ringRadii.append(chosenRadius)
            currentRadius = chosenRadius
        }

        let outermostNodeRadius = ringRadii.last ?? 240.0
        let outerHorizonRadius = outermostNodeRadius + maxDiag * 0.75 + 56.0
        let canvasHalf = outerHorizonRadius + 210.0
        let center = CGPoint(x: canvasHalf, y: canvasHalf)
        let canvasSize = CGSize(width: canvasHalf * 2.0, height: canvasHalf * 2.0)

        // 构建同心环元信息
        var concentricRings: [TechTreeConcentricRing] = []
        for (rIdx, spec) in ringSpecs.enumerated() where spec.isFirstSubRingOfStage || spec.stage == .frontierHorizon {
            concentricRings.append(
                TechTreeConcentricRing(
                    id: "ring.\(spec.stage.rawValue).\(spec.subIndex)",
                    stage: spec.stage,
                    title: spec.stage.title,
                    englishLabel: spec.stage.englishLabel,
                    radius: ringRadii[rIdx],
                    isOutermostHorizon: spec.stage == .frontierHorizon
                )
            )
        }

        // 构建 9 大领域方位扇区
        var cloudSectors: [TechTreeCloudSector] = []
        for (dIdx, dom) in domainList.enumerated() {
            let s0 = startAngleBase + Double(dIdx) * wedgeSpan
            let s1 = s0 + wedgeSpan
            let cnt = orderedNodes.filter { $0.domain == dom }.count
            cloudSectors.append(
                TechTreeCloudSector(
                    domain: dom,
                    title: dom.title,
                    accentHex: dom.accentHex,
                    centerAngleRadians: (s0 + s1) * 0.5,
                    startAngleRadians: s0,
                    endAngleRadians: s1,
                    nodeCount: cnt
                )
            )
        }

        // 分配星点极坐标位置，并注入轻微确定性星云微扰 + 黄金角卫星知识星粒
        var nodeLayouts: [TechTreeNodeLayout] = []
        nodeLayouts.reserveCapacity(orderedNodes.count)
        var layoutByID: [String: TechTreeNodeLayout] = [:]
        var satelliteUnitsByNode: [String: [TechTreeSatelliteUnitLayout]] = [:]
        satelliteUnitsByNode.reserveCapacity(orderedNodes.count)
        var recentRingStartIndex = 0
        var prevRingStartIndex = 0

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

        let goldenAngle = 2.39996322972865332

        for (rIdx, spec) in ringSpecs.enumerated() {
            let r = ringRadii[rIdx]
            let thisRingStart = nodeLayouts.count
            var laneCounter = 0
            for (dIdx, dom) in domainList.enumerated() {
                let items = spec.domainBuckets[dom] ?? []
                guard !items.isEmpty else { continue }
                let sStart = startAngleBase + Double(dIdx) * wedgeSpan + sectorPadding
                let sEnd = startAngleBase + Double(dIdx + 1) * wedgeSpan - sectorPadding
                let usable = max(0.04, sEnd - sStart)

                for (k, node) in items.enumerated() {
                    let t = (Double(k) + 0.5) / Double(items.count)
                    let baseTheta = sStart + t * usable
                    let sz = (node.isMilestone || node.stage == .frontierHorizon) ? milestoneSize : regularSize
                    let (jAngle, jRad) = deterministicUnitPair(node.id)
                    let angleJitter = (spec.stage == .frontierHorizon) ? 0.0 : jAngle * min(0.024, usable / Double(max(2, items.count * 6)))
                    let radialJitter = (spec.stage == .frontierHorizon) ? 0.0 : CGFloat(jRad) * 8.0

                    let jitteredPos = CGPoint(
                        x: center.x + (r + radialJitter) * CGFloat(cos(baseTheta + angleJitter)),
                        y: center.y + (r + radialJitter) * CGFloat(sin(baseTheta + angleJitter))
                    )
                    let basePos = CGPoint(
                        x: center.x + r * CGFloat(cos(baseTheta)),
                        y: center.y + r * CGFloat(sin(baseTheta))
                    )
                    let checkWindow = nodeLayouts[prevRingStartIndex..<nodeLayouts.count]
                    let tooClose = checkWindow.contains { existing in
                        hypot(existing.position.x - jitteredPos.x, existing.position.y - jitteredPos.y) < (maxDiag + 18.0)
                    }
                    let finalPos = tooClose ? basePos : jitteredPos

                    let layout = TechTreeNodeLayout(
                        nodeID: node.id,
                        position: finalPos,
                        size: sz,
                        layer: rIdx,
                        lane: laneCounter,
                        domain: node.domain,
                        tier: node.tier
                    )
                    nodeLayouts.append(layout)
                    layoutByID[node.id] = layout
                    laneCounter += 1

                    let units = node.resolvedKnowledgeUnits
                    if !units.isEmpty {
                        var satellites: [TechTreeSatelliteUnitLayout] = []
                        satellites.reserveCapacity(units.count)
                        let phaseOffset = (jAngle + 1.0) * Double.pi
                        for (uIdx, unit) in units.enumerated() {
                            let orbitR = CGFloat(20.0 + 5.6 * sqrt(Double(uIdx) + 0.65))
                            let theta = phaseOffset + Double(uIdx) * goldenAngle
                            let worldPt = CGPoint(
                                x: finalPos.x + orbitR * CGFloat(cos(theta)),
                                y: finalPos.y + orbitR * CGFloat(sin(theta))
                            )
                            satellites.append(
                                TechTreeSatelliteUnitLayout(
                                    unitID: unit.id,
                                    nodeID: node.id,
                                    title: unit.title,
                                    textbookRef: unit.textbookRef,
                                    xp: unit.xp,
                                    indexInNode: uIdx,
                                    worldPosition: worldPt,
                                    radius: 3.1,
                                    domain: node.domain
                                )
                            )
                        }
                        satelliteUnitsByNode[node.id] = satellites
                    }
                }
            }
            prevRingStartIndex = recentRingStartIndex
            recentRingStartIndex = thisRingStart
        }

        // 构建 Obsidian 式星轨弧线（中心到中心星连线，同域纤直、跨域微弧跃迁）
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
                let arcLift: CGFloat = isCrossDomain ? 42.0 : 14.0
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
