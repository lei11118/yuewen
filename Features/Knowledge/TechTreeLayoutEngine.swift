import CoreGraphics
import Foundation

/// 科技树分层布局主轴方向。
public enum TechTreeLayoutDirection: String, CaseIterable, Codable, Hashable, Sendable {
    case leftToRight = "left_to_right"
    case topToBottom = "top_to_bottom"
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

/// 完整科技树布局快照（纯值类型 Sendable，可直接被 SwiftUI Canvas 消费）。
public struct TechTreeLayoutSnapshot: Equatable, Hashable, Sendable {
    public let graphID: String
    public let revision: Int
    public let direction: TechTreeLayoutDirection
    public let canvasSize: CGSize
    public let tierBands: [TechTreeTierBand]
    public let domainZones: [TechTreeDomainZone]
    public let nodeLayouts: [TechTreeNodeLayout]
    public let edgeLayouts: [TechTreeEdgeLayout]
    public let nodeLayoutByID: [String: TechTreeNodeLayout]

    public init(
        graphID: String,
        revision: Int,
        direction: TechTreeLayoutDirection,
        canvasSize: CGSize,
        tierBands: [TechTreeTierBand],
        domainZones: [TechTreeDomainZone],
        nodeLayouts: [TechTreeNodeLayout],
        edgeLayouts: [TechTreeEdgeLayout]
    ) {
        self.graphID = graphID
        self.revision = revision
        self.direction = direction
        self.canvasSize = canvasSize
        self.tierBands = tierBands
        self.domainZones = domainZones
        self.nodeLayouts = nodeLayouts
        self.edgeLayouts = edgeLayouts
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
        direction: TechTreeLayoutDirection = .leftToRight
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
        // 保持语义 Tier 对齐，同时保证所有依赖边严格由低 Layer 指向高 Layer。
        var layerByID: [String: Int] = [:]
        for node in orderedNodes {
            let baseLayer = max(0, node.tier.rawValue)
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

        // 构建 Tier 分层带
        var tierBands: [TechTreeTierBand] = []
        let bandPitchCenterOffset = layerPitch * 0.5
        for layer in layerIndices {
            let tier = TechTreeTier(rawValue: min(3, layer)) ?? .frontier
            let centerMajor = layerMajorStart + CGFloat(layer) * layerPitch + bandPitchCenterOffset
            let bandTitle = layer <= 3 ? tier.title : "\(tier.title) · L\(layer)"
            let bandSubtitle = layer <= 3 ? tier.englishLabel : "Extended Depth · Layer \(layer)"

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
