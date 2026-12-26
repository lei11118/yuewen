import CoreGraphics
import Foundation

/// 纵向攀登技能树分层语义带类型（自底向上逐阶攀登）。
public enum TechTreeSkillBandKind: String, Codable, Hashable, Sendable {
    case foundation = "foundation"
    case prereqBridge = "prereq_bridge"
    case majorCore = "major_core"
    case promotionGate = "promotion_gate"
    case specialization = "specialization"
}

/// 纵向攀登技能树的水平阶段分区带。
public struct TechTreeSkillBand: Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let subtitle: String
    public let kind: TechTreeSkillBandKind
    public let frame: CGRect
    public let layerIndex: Int

    public init(
        id: String,
        title: String,
        subtitle: String,
        kind: TechTreeSkillBandKind,
        frame: CGRect,
        layerIndex: Int
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.kind = kind
        self.frame = frame
        self.layerIndex = layerIndex
    }
}

/// 纵向攀登画布中的单个精装节点定位与职责元数据。
public struct TechTreeSkillNodePlacement: Identifiable, Equatable, Hashable, Sendable {
    public var id: String { node.id }
    public let node: TechTreeNode
    public let role: TechTreeVisibleNodeRole
    public let bridgeSourceDomain: TechTreeDomain?
    public let layer: Int
    public let center: CGPoint
    public let frame: CGRect

    public init(
        node: TechTreeNode,
        role: TechTreeVisibleNodeRole,
        bridgeSourceDomain: TechTreeDomain?,
        layer: Int,
        center: CGPoint,
        size: CGSize
    ) {
        self.node = node
        self.role = role
        self.bridgeSourceDomain = bridgeSourceDomain
        self.layer = layer
        self.center = center
        self.frame = CGRect(
            x: center.x - size.width * 0.5,
            y: center.y - size.height * 0.5,
            width: size.width,
            height: size.height
        )
    }
}

/// 纵向攀登画布中的平滑 S 型垂直贝塞尔有向连线（起点在下方先修节点顶部，终点在上方后继节点底部）。
public struct TechTreeSkillEdgePlacement: Identifiable, Equatable, Hashable, Sendable {
    public var id: String { "\(fromID)->\(toID)" }
    public let fromID: String
    public let toID: String
    public let fromPoint: CGPoint
    public let toPoint: CGPoint
    public let control1: CGPoint
    public let control2: CGPoint
    public let isCrossDomain: Bool
}

/// 纵向攀登 RPG 天赋树完整布局快照（自底向上攀登 · 零重叠 · 自动定位学习前线）。
public struct TechTreeSkillTreeSnapshot: Equatable, Sendable {
    public let canvasSize: CGSize
    public let cardSize: CGSize
    public let bands: [TechTreeSkillBand]
    public let nodePlacements: [TechTreeSkillNodePlacement]
    public let nodeByID: [String: TechTreeSkillNodePlacement]
    public let edgePlacements: [TechTreeSkillEdgePlacement]
    public let foundationPlinthCenter: CGPoint?
    public let promotionGateCenter: CGPoint?
    public let suggestedFocusPoint: CGPoint

    public static let empty = TechTreeSkillTreeSnapshot(
        canvasSize: CGSize(width: 960, height: 640),
        cardSize: TechTreeSkillTreeLayout.defaultCardSize,
        bands: [],
        nodePlacements: [],
        nodeByID: [:],
        edgePlacements: [],
        foundationPlinthCenter: nil,
        promotionGateCenter: nil,
        suggestedFocusPoint: CGPoint(x: 480, y: 320)
    )
}

/// 量化教学纵向攀登技能树排版引擎（专用于迷雾显影后的个人可见子图，自底向上攀登）。
public enum TechTreeSkillTreeLayout {
    public static let defaultCardSize = CGSize(width: 196, height: 76)
    private static let horizontalGap: CGFloat = 34
    private static let verticalRowPitch: CGFloat = 148
    private static let promotionSlotPitch: CGFloat = 126
    private static let horizontalPadding: CGFloat = 96
    private static let topMargin: CGFloat = 104
    private static let bottomMargin: CGFloat = 112
    private static let maxCardsPerWrappedRow: Int = 6

    public static func compute(
        projection: TechTreeVisibilityProjection,
        progress: TechTreeProgressState
    ) -> TechTreeSkillTreeSnapshot {
        let canvasNodes = projection.displayedCanvasNodes
        let hasFoundationPlinth = !projection.collapsedFoundationNodeIDs.isEmpty

        guard !canvasNodes.isEmpty || projection.hasHigherSelection || hasFoundationPlinth else {
            return .empty
        }

        let nodeByID = Dictionary(uniqueKeysWithValues: canvasNodes.map { ($0.id, $0) })
        let canvasIDSet = Set(nodeByID.keys)

        // 构建可见画布子图的有向边，保障跨节点父子依赖满足 layer(prereq) < layer(node)
        var prereqsInCanvas: [String: [String]] = [:]
        var outgoingInCanvas: [String: [String]] = [:]
        for n in canvasNodes {
            let validPrereqs = n.prerequisiteIDs.filter { canvasIDSet.contains($0) && $0 != n.id }
            let deduped = Array(NSOrderedSet(array: validPrereqs)) as? [String] ?? validPrereqs
            prereqsInCanvas[n.id] = deduped
            for p in deduped {
                outgoingInCanvas[p, default: []].append(n.id)
            }
        }

        // 1) 为可见节点按拓扑序分配「自底向上语义爬升阶层」
        // 阶层序号越大的节点越靠上方 (y 更小):
        //   基础/先修 (0..3) -> 专业本科 + 下游专精先修 (4..) -> [晋升大门空档] -> 研究方向专精 -> 教学终点
        let topoNodes = topologicalSort(nodes: canvasNodes, prereqs: prereqsInCanvas, outgoing: outgoingInCanvas)
        var semanticLayer: [String: Int] = [:]

        // 识别哪些节点位于 majorCore 之后（防止专精分支拉出的 Stage 3 先修课反压到 majorCore 下方）
        var hasMajorAncestor = Set<String>()
        for n in topoNodes {
            let role = projection.roleByNodeID[n.id] ?? .foundationMastered
            if role == .majorCore || (prereqsInCanvas[n.id] ?? []).contains(where: { hasMajorAncestor.contains($0) }) {
                hasMajorAncestor.insert(n.id)
            }
        }

        // Pass A: 基础学段与「位于专业本科之前的先修前置」
        for n in topoNodes {
            let role = projection.roleByNodeID[n.id] ?? .foundationMastered
            if role == .foundationMastered || (role == .prereqBridge && !hasMajorAncestor.contains(n.id)) {
                var base: Int = n.stage <= .highSchool ? n.stage.rawValue : 3
                for p in prereqsInCanvas[n.id] ?? [] {
                    if let pl = semanticLayer[p] {
                        base = max(base, pl + 1)
                    }
                }
                semanticLayer[n.id] = base
            }
        }

        let maxPrereqFoundationLayer = semanticLayer.values.max() ?? -1
        let majorStartLayer = max(1, maxPrereqFoundationLayer + 1)

        // Pass B: 大学专业本科阶层 + 建立在本科课之上的专精先修桥接节点
        for n in topoNodes {
            let role = projection.roleByNodeID[n.id] ?? .foundationMastered
            guard semanticLayer[n.id] == nil, role != .specialization else { continue }
            var l = majorStartLayer
            for p in prereqsInCanvas[n.id] ?? [] {
                if let pl = semanticLayer[p] {
                    l = max(l, pl + 1)
                }
            }
            semanticLayer[n.id] = l
        }

        let maxMajorLayer = max(
            majorStartLayer,
            semanticLayer.values.max() ?? majorStartLayer
        )
        let hasPromotionGate = projection.hasHigherSelection
        let specStartLayer = maxMajorLayer + (hasPromotionGate ? 2 : 1)

        // Pass C: 研究方向专精阶层（在晋升门上方向上生长至教学终点）
        for n in topoNodes {
            let role = projection.roleByNodeID[n.id] ?? .foundationMastered
            guard role == .specialization else { continue }
            var l = specStartLayer
            for p in prereqsInCanvas[n.id] ?? [] {
                if let pl = semanticLayer[p] {
                    l = max(l, pl + 1)
                }
            }
            semanticLayer[n.id] = l
        }

        // Pass D: 严格拓扑松弛保底，确保任何可见有向边绝对满足 semanticLayer[p] < semanticLayer[n]
        for n in topoNodes {
            var l = semanticLayer[n.id] ?? 0
            for p in prereqsInCanvas[n.id] ?? [] {
                if let pl = semanticLayer[p] {
                    l = max(l, pl + 1)
                }
            }
            semanticLayer[n.id] = l
        }

        // 2) 若单个拓扑层节点过多（>6），按每行最多 maxCardsPerWrappedRow 温和拆分为多子排，避免画布过宽失控
        let rawLayersSorted = Array(Set(semanticLayer.values)).sorted()
        var subRowNodes: [(bandKind: TechTreeSkillBandKind, rawLayer: Int, nodes: [TechTreeNode])] = []

        // 维护连续 Barycenter 序号以减小边交叉
        var xOrderByID: [String: Double] = [:]
        var layerBuckets: [Int: [TechTreeNode]] = Dictionary(grouping: topoNodes) { semanticLayer[$0.id] ?? 0 }

        func bandKindForLayer(_ rawL: Int, nodes: [TechTreeNode]) -> TechTreeSkillBandKind {
            if nodes.contains(where: { projection.roleByNodeID[$0.id] == .specialization }) {
                return .specialization
            }
            if nodes.contains(where: { projection.roleByNodeID[$0.id] == .majorCore }) {
                return .majorCore
            }
            if nodes.contains(where: { projection.roleByNodeID[$0.id] == .prereqBridge }) {
                return .prereqBridge
            }
            return .foundation
        }

        for l in rawLayersSorted {
            layerBuckets[l]?.sort { lhs, rhs in
                if lhs.domain != rhs.domain { return lhs.domain.sortIndex < rhs.domain.sortIndex }
                if lhs.customOrder != rhs.customOrder { return lhs.customOrder < rhs.customOrder }
                return lhs.id < rhs.id
            }
            for (idx, n) in (layerBuckets[l] ?? []).enumerated() {
                xOrderByID[n.id] = Double(idx)
            }
        }

        // 4 轮双向重心法优化每层顺序
        for _ in 0..<4 {
            for l in rawLayersSorted {
                guard let cur = layerBuckets[l], cur.count > 1 else { continue }
                let sorted = cur.sorted { lhs, rhs in
                    let bL = barycenter(of: lhs.id, neighbors: prereqsInCanvas[lhs.id] ?? [], orderMap: xOrderByID, fallback: xOrderByID[lhs.id] ?? 0)
                    let bR = barycenter(of: rhs.id, neighbors: prereqsInCanvas[rhs.id] ?? [], orderMap: xOrderByID, fallback: xOrderByID[rhs.id] ?? 0)
                    if abs(bL - bR) > 0.01 { return bL < bR }
                    return lhs.customOrder < rhs.customOrder
                }
                layerBuckets[l] = sorted
                for (i, n) in sorted.enumerated() { xOrderByID[n.id] = Double(i) }
            }
            for l in rawLayersSorted.reversed() {
                guard let cur = layerBuckets[l], cur.count > 1 else { continue }
                let sorted = cur.sorted { lhs, rhs in
                    let bL = barycenter(of: lhs.id, neighbors: outgoingInCanvas[lhs.id] ?? [], orderMap: xOrderByID, fallback: xOrderByID[lhs.id] ?? 0)
                    let bR = barycenter(of: rhs.id, neighbors: outgoingInCanvas[rhs.id] ?? [], orderMap: xOrderByID, fallback: xOrderByID[rhs.id] ?? 0)
                    if abs(bL - bR) > 0.01 { return bL < bR }
                    return lhs.customOrder < rhs.customOrder
                }
                layerBuckets[l] = sorted
                for (i, n) in sorted.enumerated() { xOrderByID[n.id] = Double(i) }
            }
        }

        for l in rawLayersSorted {
            guard let items = layerBuckets[l], !items.isEmpty else { continue }
            let kind = bandKindForLayer(l, nodes: items)
            if items.count <= maxCardsPerWrappedRow {
                subRowNodes.append((kind, l, items))
            } else {
                var idx = 0
                while idx < items.count {
                    let end = min(items.count, idx + maxCardsPerWrappedRow)
                    subRowNodes.append((kind, l, Array(items[idx..<end])))
                    idx = end
                }
            }
        }

        // 3) 自底向上排列每行 Y 坐标：数组尾部（最高阶）位于最小 Y（顶部），首部（最基础）位于最大 Y（底部）
        let maxCols = max(3, subRowNodes.map { $0.nodes.count }.max() ?? 3)
        let pitchX = defaultCardSize.width + horizontalGap
        let neededWidth = CGFloat(maxCols) * pitchX - horizontalGap + horizontalPadding * 2
        let canvasWidth = max(1080, neededWidth)
        let centerX = canvasWidth * 0.5

        // 从顶到底逆序计算每一行的实际 Y 坐标，并在 majorCore 与 specialization 之间插入晋升大门槽位
        var totalContentHeight: CGFloat = topMargin
        let reversedRows = Array(subRowNodes.enumerated().reversed())
        var yByRowIndex: [Int: CGFloat] = [:]
        var promotionGateY: CGFloat?
        var insertedGate = false

        // 若尚未选择专精但已选专业，则将晋升大门置于最高阶之上（页面最顶部第一视觉落脚点）
        let hasSpecRows = subRowNodes.contains { $0.bandKind == .specialization }
        if hasPromotionGate && !hasSpecRows {
            promotionGateY = totalContentHeight + promotionSlotPitch * 0.45
            totalContentHeight += promotionSlotPitch
            insertedGate = true
        }

        for (originalIdx, row) in reversedRows {
            if hasPromotionGate && !insertedGate && row.bandKind != .specialization {
                // 刚刚跨越了所有专精行，进入本科最高行前插入晋升门
                promotionGateY = totalContentHeight + promotionSlotPitch * 0.42
                totalContentHeight += promotionSlotPitch
                insertedGate = true
            }
            let rowCenterY = totalContentHeight + defaultCardSize.height * 0.5
            yByRowIndex[originalIdx] = rowCenterY
            totalContentHeight += verticalRowPitch
        }

        if hasPromotionGate && !insertedGate {
            promotionGateY = topMargin + promotionSlotPitch * 0.42
            totalContentHeight += promotionSlotPitch
        }

        let plinthCenter: CGPoint?
        if hasFoundationPlinth {
            let py = totalContentHeight + 48
            plinthCenter = CGPoint(x: centerX, y: py)
            totalContentHeight += 120
        } else {
            plinthCenter = nil
        }
        let canvasHeight = max(720, totalContentHeight + bottomMargin)

        // 4) 生成节点放置坐标与阶段横幅带
        var placements: [TechTreeSkillNodePlacement] = []
        placements.reserveCapacity(canvasNodes.count)
        var bands: [TechTreeSkillBand] = []

        var majorRowCounter = 0
        var specRowCounter = 0
        for (rowIdx, row) in subRowNodes.enumerated() {
            guard let rowY = yByRowIndex[rowIdx] else { continue }
            let count = row.nodes.count
            let rowSpanWidth = CGFloat(count) * defaultCardSize.width + CGFloat(max(0, count - 1)) * horizontalGap
            let startX = centerX - rowSpanWidth * 0.5 + defaultCardSize.width * 0.5

            for (colIdx, node) in row.nodes.enumerated() {
                let cx = startX + CGFloat(colIdx) * pitchX
                let role = projection.roleByNodeID[node.id] ?? .foundationMastered
                let srcDom = projection.prereqBridgeSourceDomainByNodeID[node.id]
                let placement = TechTreeSkillNodePlacement(
                    node: node,
                    role: role,
                    bridgeSourceDomain: srcDom,
                    layer: rowIdx,
                    center: CGPoint(x: cx, y: rowY),
                    size: defaultCardSize
                )
                placements.append(placement)
            }

            let (bandTitle, bandSub): (String, String) = {
                switch row.bandKind {
                case .foundation:
                    let st = row.nodes.first?.stage.shortTitle ?? "基础"
                    return ("已修基础学段 · \(st)", "Foundation Tier")
                case .prereqBridge:
                    return ("先修前置桥接层", "Cross-Disciplinary Prerequisites")
                case .majorCore:
                    majorRowCounter += 1
                    return ("专业本科阶梯 · 第 \(majorRowCounter) 阶", projection.primaryMajorProgression?.major.title ?? "Undergraduate Core")
                case .promotionGate:
                    return ("晋升研究方向专精门", "Promotion Gate")
                case .specialization:
                    specRowCounter += 1
                    let dirTitle = row.nodes.first?.researchDirection ?? "研究方向专精"
                    return ("专精研究方向 · 第 \(specRowCounter) 阶", dirTitle)
                }
            }()
            bands.append(
                TechTreeSkillBand(
                    id: "band.\(rowIdx)",
                    title: bandTitle,
                    subtitle: bandSub,
                    kind: row.bandKind,
                    frame: CGRect(x: 42, y: rowY - verticalRowPitch * 0.45, width: canvasWidth - 84, height: verticalRowPitch * 0.90),
                    layerIndex: rowIdx
                )
            )
        }

        if let pY = promotionGateY {
            bands.append(
                TechTreeSkillBand(
                    id: "band.promotion_gate",
                    title: "晋升门 · 研究方向专精开启",
                    subtitle: "本科修毕 80%（或目标方向前置全清）后可开启高阶研究方向",
                    kind: .promotionGate,
                    frame: CGRect(x: 42, y: pY - 48, width: canvasWidth - 84, height: 96),
                    layerIndex: -1
                )
            )
        }

        let placementByID = Dictionary(uniqueKeysWithValues: placements.map { ($0.node.id, $0) })

        // 5) 构建自底向上的平滑 S 型贝塞尔连线
        var edges: [TechTreeSkillEdgePlacement] = []
        edges.reserveCapacity(projection.visibleEdges.count)
        for e in projection.visibleEdges {
            guard let fromP = placementByID[e.from], let toP = placementByID[e.to] else {
                continue
            }
            let fromPt = CGPoint(x: fromP.center.x, y: fromP.frame.minY)
            let toPt = CGPoint(x: toP.center.x, y: toP.frame.maxY)
            let dy = toPt.y - fromPt.y
            let c1 = CGPoint(x: fromPt.x, y: fromPt.y + dy * 0.45)
            let c2 = CGPoint(x: toPt.x, y: toPt.y - dy * 0.45)
            edges.append(
                TechTreeSkillEdgePlacement(
                    fromID: e.from,
                    toID: e.to,
                    fromPoint: fromPt,
                    toPoint: toPt,
                    control1: c1,
                    control2: c2,
                    isCrossDomain: fromP.node.domain != toP.node.domain
                )
            )
        }

        // 6) 计算打开画布时的自动聚焦点（优先定位到当前「研习中/可开启」的前线节点重心）
        var frontierPoints: [CGPoint] = []
        for p in placements {
            if progress.inProgressNodeIDs.contains(p.node.id) {
                frontierPoints.append(p.center)
            }
        }
        if frontierPoints.isEmpty {
            let graph = TechTreeGraph(id: "vis", title: "vis", nodes: projection.visibleNodes)
            for p in placements {
                let st = graph.unlockState(for: p.node.id, masteredIDs: progress.masteredNodeIDs, inProgressIDs: progress.inProgressNodeIDs)
                if st == .available {
                    frontierPoints.append(p.center)
                }
            }
        }
        let suggestedFocus: CGPoint
        if !frontierPoints.isEmpty {
            let sumX = frontierPoints.reduce(CGFloat(0)) { $0 + $1.x }
            let sumY = frontierPoints.reduce(CGFloat(0)) { $0 + $1.y }
            suggestedFocus = CGPoint(x: sumX / CGFloat(frontierPoints.count), y: sumY / CGFloat(frontierPoints.count))
        } else if let pY = promotionGateY, !projection.majorProgressions.isEmpty {
            suggestedFocus = CGPoint(x: centerX, y: pY + 80)
        } else if let last = placements.last {
            suggestedFocus = last.center
        } else {
            suggestedFocus = CGPoint(x: centerX, y: canvasHeight * 0.5)
        }

        return TechTreeSkillTreeSnapshot(
            canvasSize: CGSize(width: canvasWidth, height: canvasHeight),
            cardSize: defaultCardSize,
            bands: bands,
            nodePlacements: placements,
            nodeByID: placementByID,
            edgePlacements: edges,
            foundationPlinthCenter: plinthCenter,
            promotionGateCenter: promotionGateY.map { CGPoint(x: centerX, y: $0) },
            suggestedFocusPoint: suggestedFocus
        )
    }

    private static func topologicalSort(
        nodes: [TechTreeNode],
        prereqs: [String: [String]],
        outgoing: [String: [String]]
    ) -> [TechTreeNode] {
        let map = Dictionary(uniqueKeysWithValues: nodes.map { ($0.id, $0) })
        var inDeg = Dictionary(uniqueKeysWithValues: nodes.map { ($0.id, prereqs[$0.id]?.count ?? 0) })
        var queue = nodes
            .filter { (inDeg[$0.id] ?? 0) == 0 }
            .sorted { lhs, rhs in
                if lhs.stage != rhs.stage { return lhs.stage < rhs.stage }
                if lhs.customOrder != rhs.customOrder { return lhs.customOrder < rhs.customOrder }
                return lhs.id < rhs.id
            }
            .map(\.id)
        var result: [TechTreeNode] = []
        var cursor = 0
        var seen = Set<String>()
        while cursor < queue.count {
            let cur = queue[cursor]
            cursor += 1
            if let n = map[cur], seen.insert(cur).inserted {
                result.append(n)
            }
            for next in outgoing[cur] ?? [] {
                let rem = (inDeg[next] ?? 0) - 1
                inDeg[next] = rem
                if rem == 0 {
                    queue.append(next)
                }
            }
        }
        if result.count < nodes.count {
            for n in nodes where !seen.contains(n.id) {
                result.append(n)
            }
        }
        return result
    }

    private static func barycenter(
        of id: String,
        neighbors: [String],
        orderMap: [String: Double],
        fallback: Double
    ) -> Double {
        let vals = neighbors.compactMap { orderMap[$0] }
        guard !vals.isEmpty else { return fallback }
        return vals.reduce(0, +) / Double(vals.count)
    }
}
