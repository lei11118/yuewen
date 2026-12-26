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
public struct TechTreeTreeHeaderPlacement: Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let subtitle: String
    public let domain: TechTreeDomain
    public let role: TechTreeTreeRole
    public let wingSide: TechTreeWingSide
    public let frame: CGRect
    public let focusPoint: CGPoint
    public let startAngle: Double
    public let endAngle: Double
    public let innerRadius: CGFloat
    public let outerRadius: CGFloat
    public let masteredCount: Int
    public let inProgressCount: Int
    public let totalCount: Int

    public init(
        id: String,
        title: String,
        subtitle: String,
        domain: TechTreeDomain,
        role: TechTreeTreeRole,
        wingSide: TechTreeWingSide,
        frame: CGRect,
        focusPoint: CGPoint,
        startAngle: Double = 0,
        endAngle: Double = 0,
        innerRadius: CGFloat = 0,
        outerRadius: CGFloat = 0,
        masteredCount: Int,
        inProgressCount: Int,
        totalCount: Int
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.domain = domain
        self.role = role
        self.wingSide = wingSide
        self.frame = frame
        self.focusPoint = focusPoint
        self.startAngle = startAngle
        self.endAngle = endAngle
        self.innerRadius = innerRadius
        self.outerRadius = outerRadius
        self.masteredCount = masteredCount
        self.inProgressCount = inProgressCount
        self.totalCount = totalCount
    }
}

public struct TechTreeConcentricRingGuide: Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let layerIndex: Int
    public let title: String
    public let radius: CGFloat
    public let center: CGPoint
    public let isFrontierHorizon: Bool

    public init(
        id: String,
        layerIndex: Int,
        title: String,
        radius: CGFloat,
        center: CGPoint,
        isFrontierHorizon: Bool = false
    ) {
        self.id = id
        self.layerIndex = layerIndex
        self.title = title
        self.radius = radius
        self.center = center
        self.isFrontierHorizon = isFrontierHorizon
    }
}

public struct TechTreeSkillNodePlacement: Identifiable, Equatable, Hashable, Sendable {
    public var id: String { node.id }
    public let node: TechTreeNode
    public let role: TechTreeVisibleNodeRole
    public let bridgeSourceDomain: TechTreeDomain?
    public let layer: Int
    public let center: CGPoint
    public let frame: CGRect
    public let treeID: String
    public let treeRole: TechTreeTreeRole
    public let isPrimaryTree: Bool

    public init(
        node: TechTreeNode,
        role: TechTreeVisibleNodeRole,
        bridgeSourceDomain: TechTreeDomain?,
        layer: Int,
        center: CGPoint,
        size: CGSize,
        treeID: String = "",
        treeRole: TechTreeTreeRole = .primaryMajor,
        isPrimaryTree: Bool = true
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
        self.treeID = treeID
        self.treeRole = treeRole
        self.isPrimaryTree = isPrimaryTree
    }
}

/// 画布中的平滑有向连线（纵梯模式自底向上，同心圆模式由内向外）。
public struct TechTreeSkillEdgePlacement: Identifiable, Equatable, Hashable, Sendable {
    public var id: String { "\(fromID)->\(toID)" }
    public let fromID: String
    public let toID: String
    public let fromPoint: CGPoint
    public let toPoint: CGPoint
    public let control1: CGPoint
    public let control2: CGPoint
    public let isCrossDomain: Bool
    public let isCrossTreeEdge: Bool
    public let fromTreeID: String
    public let toTreeID: String

    public init(
        fromID: String,
        toID: String,
        fromPoint: CGPoint,
        toPoint: CGPoint,
        control1: CGPoint,
        control2: CGPoint,
        isCrossDomain: Bool,
        isCrossTreeEdge: Bool = false,
        fromTreeID: String = "",
        toTreeID: String = ""
    ) {
        self.fromID = fromID
        self.toID = toID
        self.fromPoint = fromPoint
        self.toPoint = toPoint
        self.control1 = control1
        self.control2 = control2
        self.isCrossDomain = isCrossDomain
        self.isCrossTreeEdge = isCrossTreeEdge
        self.fromTreeID = fromTreeID
        self.toTreeID = toTreeID
    }
}

/// 多技能树完整布局快照（同时支持纵梯视图与同心圆星盘视图）。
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
    public let displayMode: TechTreeDisplayMode
    public let treeHeaders: [TechTreeTreeHeaderPlacement]
    public let concentricRings: [TechTreeConcentricRingGuide]
    public let concentricCenter: CGPoint

    public init(
        canvasSize: CGSize,
        cardSize: CGSize,
        bands: [TechTreeSkillBand],
        nodePlacements: [TechTreeSkillNodePlacement],
        nodeByID: [String: TechTreeSkillNodePlacement]? = nil,
        edgePlacements: [TechTreeSkillEdgePlacement],
        foundationPlinthCenter: CGPoint?,
        promotionGateCenter: CGPoint?,
        suggestedFocusPoint: CGPoint,
        displayMode: TechTreeDisplayMode = .verticalLadder,
        treeHeaders: [TechTreeTreeHeaderPlacement] = [],
        concentricRings: [TechTreeConcentricRingGuide] = [],
        concentricCenter: CGPoint = .zero
    ) {
        self.canvasSize = canvasSize
        self.cardSize = cardSize
        self.bands = bands
        self.nodePlacements = nodePlacements
        self.nodeByID = nodeByID ?? Dictionary(uniqueKeysWithValues: nodePlacements.map { ($0.id, $0) })
        self.edgePlacements = edgePlacements
        self.foundationPlinthCenter = foundationPlinthCenter
        self.promotionGateCenter = promotionGateCenter
        self.suggestedFocusPoint = suggestedFocusPoint
        self.displayMode = displayMode
        self.treeHeaders = treeHeaders
        self.concentricRings = concentricRings
        self.concentricCenter = concentricCenter
    }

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

/// 量化教学多技能树纵向攀登排版引擎（主树居中鎏金双脊，先修与已学伴随树左右对称分列，自底向上攀登 · 零重叠）。
public enum TechTreeSkillTreeLayout {
    public static let defaultCardSize = CGSize(width: 196, height: 76)
    private static let horizontalGap: CGFloat = 28
    private static let columnGap: CGFloat = 76
    private static let verticalRowPitch: CGFloat = 144
    private static let promotionSlotPitch: CGFloat = 124
    private static let horizontalPadding: CGFloat = 88
    private static let topMargin: CGFloat = 148
    private static let bottomMargin: CGFloat = 120
    private static let primaryMaxPerRow: Int = 4
    private static let wingMaxPerRow: Int = 2

    public struct SemanticLayersResult {
        public let topoNodes: [TechTreeNode]
        public let semanticLayer: [String: Int]
        public let prereqsInCanvas: [String: [String]]
        public let outgoingInCanvas: [String: [String]]
        public let promotionGateAfterLayer: Int?
    }

    public static func resolvedColumns(
        projection: TechTreeVisibilityProjection,
        canvasNodes: [TechTreeNode]
    ) -> (ordered: [TechTreeSkillTreeColumnSpec], treeIDByNodeID: [String: String]) {
        let cols = projection.orderedTreeColumns
        if !cols.isEmpty {
            let left = cols.filter { $0.wingSide == .left }.reversed()
            let center = cols.filter { $0.wingSide == .center }
            let right = cols.filter { $0.wingSide == .right }
            return (Array(left) + center + right, projection.treeIDByNodeID)
        }
        guard !canvasNodes.isEmpty else { return ([], [:]) }
        let dom = projection.primaryMajorProgression?.major.primaryDomain
            ?? canvasNodes.first?.domain
            ?? .mathematics
        let title = projection.primaryMajorProgression?.major.title ?? dom.shortTitle
        let tid = "tree.primary.\(dom.rawValue)"
        let fallbackCol = TechTreeSkillTreeColumnSpec(
            id: tid,
            title: title,
            domain: dom,
            role: .primaryMajor,
            wingSide: .center,
            nodeIDs: canvasNodes.map(\.id),
            masteredCount: 0,
            inProgressCount: 0,
            totalCount: canvasNodes.count
        )
        let map = Dictionary(uniqueKeysWithValues: canvasNodes.map { ($0.id, tid) })
        return ([fallbackCol], map)
    }

    public static func computeSemanticLayers(
        projection: TechTreeVisibilityProjection
    ) -> SemanticLayersResult {
        let canvasNodes = projection.displayedCanvasNodes
        let canvasIDSet = Set(canvasNodes.map(\.id))

        var prereqsInCanvas: [String: [String]] = [:]
        var outgoingInCanvas: [String: [String]] = [:]
        for n in canvasNodes {
            let validPrereqs = n.prerequisiteIDs.filter { canvasIDSet.contains($0) && $0 != n.id }
            var deduped: [String] = []
            var seen = Set<String>()
            for p in validPrereqs where seen.insert(p).inserted {
                deduped.append(p)
            }
            prereqsInCanvas[n.id] = deduped
            for p in deduped {
                outgoingInCanvas[p, default: []].append(n.id)
            }
        }

        let topoNodes = topologicalSort(nodes: canvasNodes, prereqs: prereqsInCanvas, outgoing: outgoingInCanvas)
        var semanticLayer: [String: Int] = [:]

        var hasMajorAncestor = Set<String>()
        for n in topoNodes {
            let role = projection.roleByNodeID[n.id] ?? .foundationMastered
            if role == .majorCore || (prereqsInCanvas[n.id] ?? []).contains(where: { hasMajorAncestor.contains($0) }) {
                hasMajorAncestor.insert(n.id)
            }
        }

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

        let maxMajorLayer = max(majorStartLayer, semanticLayer.values.max() ?? majorStartLayer)
        let hasPromotionGate = projection.hasHigherSelection
        let specStartLayer = maxMajorLayer + (hasPromotionGate ? 1 : 0)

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

        // Strict topological relaxation across ALL intra-tree & cross-tree edges
        for n in topoNodes {
            var l = semanticLayer[n.id] ?? 0
            for p in prereqsInCanvas[n.id] ?? [] {
                if let pl = semanticLayer[p] {
                    l = max(l, pl + 1)
                }
            }
            semanticLayer[n.id] = l
        }

        let gateBoundary = hasPromotionGate ? maxMajorLayer : nil
        return SemanticLayersResult(
            topoNodes: topoNodes,
            semanticLayer: semanticLayer,
            prereqsInCanvas: prereqsInCanvas,
            outgoingInCanvas: outgoingInCanvas,
            promotionGateAfterLayer: gateBoundary
        )
    }

    public static func compute(
        projection: TechTreeVisibilityProjection,
        progress: TechTreeProgressState
    ) -> TechTreeSkillTreeSnapshot {
        let canvasNodes = projection.displayedCanvasNodes
        let hasFoundationPlinth = !projection.collapsedFoundationNodeIDs.isEmpty

        guard !canvasNodes.isEmpty || projection.hasHigherSelection || hasFoundationPlinth else {
            return .empty
        }

        let layersInfo = computeSemanticLayers(projection: projection)
        let topoNodes = layersInfo.topoNodes
        let semanticLayer = layersInfo.semanticLayer
        let prereqsInCanvas = layersInfo.prereqsInCanvas
        let outgoingInCanvas = layersInfo.outgoingInCanvas

        let (columns, treeIDMap) = resolvedColumns(projection: projection, canvasNodes: canvasNodes)
        let hasPromotionGate = projection.hasHigherSelection
        let allLayersSorted = Array(Set(semanticLayer.values)).sorted()

        // 1) 为每棵树在每个全局 semanticLayer 上分配子行 (确保跨树先修边也严格满足 fromY > toY)
        struct ColumnLayerChunk {
            let subRows: [[TechTreeNode]]
        }

        var xOrderByID: [String: Double] = [:]
        var globalLayerBuckets = Dictionary(grouping: topoNodes) { semanticLayer[$0.id] ?? 0 }
        for l in allLayersSorted {
            globalLayerBuckets[l]?.sort { lhs, rhs in
                if lhs.domain != rhs.domain { return lhs.domain.sortIndex < rhs.domain.sortIndex }
                if lhs.customOrder != rhs.customOrder { return lhs.customOrder < rhs.customOrder }
                return lhs.id < rhs.id
            }
            for (idx, n) in (globalLayerBuckets[l] ?? []).enumerated() {
                xOrderByID[n.id] = Double(idx)
            }
        }
        for _ in 0..<3 {
            for l in allLayersSorted {
                guard let cur = globalLayerBuckets[l], cur.count > 1 else { continue }
                let sorted = cur.sorted { lhs, rhs in
                    let bL = barycenter(of: lhs.id, neighbors: prereqsInCanvas[lhs.id] ?? [], orderMap: xOrderByID, fallback: xOrderByID[lhs.id] ?? 0)
                    let bR = barycenter(of: rhs.id, neighbors: prereqsInCanvas[rhs.id] ?? [], orderMap: xOrderByID, fallback: xOrderByID[rhs.id] ?? 0)
                    if abs(bL - bR) > 0.01 { return bL < bR }
                    return lhs.customOrder < rhs.customOrder
                }
                globalLayerBuckets[l] = sorted
                for (i, n) in sorted.enumerated() { xOrderByID[n.id] = Double(i) }
            }
            for l in allLayersSorted.reversed() {
                guard let cur = globalLayerBuckets[l], cur.count > 1 else { continue }
                let sorted = cur.sorted { lhs, rhs in
                    let bL = barycenter(of: lhs.id, neighbors: outgoingInCanvas[lhs.id] ?? [], orderMap: xOrderByID, fallback: xOrderByID[lhs.id] ?? 0)
                    let bR = barycenter(of: rhs.id, neighbors: outgoingInCanvas[rhs.id] ?? [], orderMap: xOrderByID, fallback: xOrderByID[rhs.id] ?? 0)
                    if abs(bL - bR) > 0.01 { return bL < bR }
                    return lhs.customOrder < rhs.customOrder
                }
                globalLayerBuckets[l] = sorted
                for (i, n) in sorted.enumerated() { xOrderByID[n.id] = Double(i) }
            }
        }

        // Partition ordered nodes per (colID, layer)
        var colLayerChunks: [String: [Int: ColumnLayerChunk]] = [:]
        var maxSubRowsForLayer: [Int: Int] = [:]
        var maxNodesPerRowForCol: [String: Int] = [:]
        for col in columns {
            let maxPerRow = (col.role == .primaryMajor) ? primaryMaxPerRow : wingMaxPerRow
            var byLayer: [Int: ColumnLayerChunk] = [:]
            var colMaxW = 1
            for l in allLayersSorted {
                let nodesInColAndLayer = (globalLayerBuckets[l] ?? []).filter {
                    (treeIDMap[$0.id] ?? columns.first?.id) == col.id
                }
                guard !nodesInColAndLayer.isEmpty else { continue }
                var rows: [[TechTreeNode]] = []
                var idx = 0
                while idx < nodesInColAndLayer.count {
                    let end = min(nodesInColAndLayer.count, idx + maxPerRow)
                    let slice = Array(nodesInColAndLayer[idx..<end])
                    rows.append(slice)
                    colMaxW = max(colMaxW, slice.count)
                    idx = end
                }
                byLayer[l] = ColumnLayerChunk(subRows: rows)
                maxSubRowsForLayer[l] = max(maxSubRowsForLayer[l] ?? 0, rows.count)
            }
            colLayerChunks[col.id] = byLayer
            maxNodesPerRowForCol[col.id] = colMaxW
        }

        // 2) 计算每列精确横坐标（主技能树严格居中或与伴随树按对称水平槽排开）
        let pitchX = defaultCardSize.width + horizontalGap
        let colWidths: [String: CGFloat] = Dictionary(uniqueKeysWithValues: columns.map { col in
            let maxCount = max(col.role == .primaryMajor ? 2 : 1, maxNodesPerRowForCol[col.id] ?? 1)
            let w = CGFloat(maxCount) * defaultCardSize.width + CGFloat(max(0, maxCount - 1)) * horizontalGap + 56
            return (col.id, w)
        })

        // 计算左右翼对称总宽以确保 Primary 绝对突出且画布对称协调
        let totalColsW = columns.reduce(CGFloat(0)) { $0 + (colWidths[$1.id] ?? 260) }
            + CGFloat(max(0, columns.count - 1)) * columnGap
        let canvasWidth = max(1120, totalColsW + horizontalPadding * 2)
        var curX = (canvasWidth - totalColsW) * 0.5
        var colBoundsX: [String: ClosedRange<CGFloat>] = [:]
        var colCenterX: [String: CGFloat] = [:]
        for col in columns {
            let w = colWidths[col.id] ?? 260
            colBoundsX[col.id] = curX...(curX + w)
            colCenterX[col.id] = curX + w * 0.5
            curX += w + columnGap
        }
        let primaryColID = columns.first(where: { $0.role == .primaryMajor })?.id ?? columns.first?.id ?? ""
        let primaryCenterX = colCenterX[primaryColID] ?? (canvasWidth * 0.5)

        // 3) 自顶向下逆序分配每一全局 semanticLayer 的严格 Y 坐标 band
        // layer 越大 Y 越小（更靠上），并在本科与专精边界插入晋升门槽位
        var totalY: CGFloat = topMargin
        var rowYByLayerAndSubRow: [Int: [CGFloat]] = [:]
        var promotionGateY: CGFloat?
        var insertedGate = false

        let hasSpecLayer = topoNodes.contains { projection.roleByNodeID[$0.id] == .specialization }
        if hasPromotionGate && !hasSpecLayer {
            promotionGateY = totalY + promotionSlotPitch * 0.45
            totalY += promotionSlotPitch
            insertedGate = true
        }

        for l in allLayersSorted.reversed() {
            let layerNodes = globalLayerBuckets[l] ?? []
            let isSpecLayer = layerNodes.contains { projection.roleByNodeID[$0.id] == .specialization }
            if hasPromotionGate && !insertedGate && !isSpecLayer {
                promotionGateY = totalY + promotionSlotPitch * 0.42
                totalY += promotionSlotPitch
                insertedGate = true
            }
            let rowCount = max(1, maxSubRowsForLayer[l] ?? 1)
            var ys: [CGFloat] = []
            // 同一 layer 内子行逆序排放（保持低层在下，高层在上）
            for _ in 0..<rowCount {
                ys.append(totalY + defaultCardSize.height * 0.5)
                totalY += verticalRowPitch
            }
            rowYByLayerAndSubRow[l] = ys.reversed()
        }

        if hasPromotionGate && !insertedGate {
            promotionGateY = topMargin + promotionSlotPitch * 0.42
            totalY += promotionSlotPitch
        }

        let plinthCenter: CGPoint?
        if hasFoundationPlinth {
            plinthCenter = CGPoint(x: primaryCenterX, y: totalY + 46)
            totalY += 120
        } else {
            plinthCenter = nil
        }
        let canvasHeight = max(760, totalY + bottomMargin)

        // 4) 放置节点卡片与横幅带
        var placements: [TechTreeSkillNodePlacement] = []
        placements.reserveCapacity(canvasNodes.count)
        var nodeIDsByTree: [String: [TechTreeSkillNodePlacement]] = [:]

        for col in columns {
            let cX = colCenterX[col.id] ?? primaryCenterX
            let byLayer = colLayerChunks[col.id] ?? [:]
            for l in allLayersSorted {
                guard let chunk = byLayer[l], let ys = rowYByLayerAndSubRow[l] else { continue }
                for (subIdx, rowNodes) in chunk.subRows.enumerated() {
                    let yVal = ys[min(subIdx, ys.count - 1)]
                    let rowW = CGFloat(rowNodes.count) * defaultCardSize.width + CGFloat(max(0, rowNodes.count - 1)) * horizontalGap
                    let startX = cX - rowW * 0.5 + defaultCardSize.width * 0.5
                    for (ci, node) in rowNodes.enumerated() {
                        let cx = startX + CGFloat(ci) * pitchX
                        let role = projection.roleByNodeID[node.id] ?? .foundationMastered
                        let srcDom = projection.prereqBridgeSourceDomainByNodeID[node.id]
                        let placement = TechTreeSkillNodePlacement(
                            node: node,
                            role: role,
                            bridgeSourceDomain: srcDom,
                            layer: l,
                            center: CGPoint(x: cx, y: yVal),
                            size: defaultCardSize,
                            treeID: col.id,
                            treeRole: col.role,
                            isPrimaryTree: col.role == .primaryMajor
                        )
                        placements.append(placement)
                        nodeIDsByTree[col.id, default: []].append(placement)
                    }
                }
            }
        }

        // 生成分栏头与树轮廓区域
        var treeHeaders: [TechTreeTreeHeaderPlacement] = []
        for col in columns {
            let ps = nodeIDsByTree[col.id] ?? []
            let bounds = colBoundsX[col.id] ?? (primaryCenterX - 140)...(primaryCenterX + 140)
            let minY = ps.map(\.frame.minY).min() ?? topMargin
            let maxY = ps.map(\.frame.maxY).max() ?? (topMargin + 220)
            let colRect = CGRect(
                x: bounds.lowerBound,
                y: minY - 78,
                width: bounds.upperBound - bounds.lowerBound,
                height: (maxY - minY) + 106
            )
            let subLabel: String = {
                switch col.role {
                case .primaryMajor: return "主修核心技能树"
                case .prerequisiteWing: return "跨界先修支撑"
                case .learnedWing: return "已修伴随学科"
                }
            }()
            let focusPt: CGPoint = {
                if !ps.isEmpty {
                    let sx = ps.reduce(CGFloat(0)) { $0 + $1.center.x }
                    let sy = ps.reduce(CGFloat(0)) { $0 + $1.center.y }
                    return CGPoint(x: sx / CGFloat(ps.count), y: sy / CGFloat(ps.count))
                }
                return CGPoint(x: (bounds.lowerBound + bounds.upperBound) * 0.5, y: colRect.midY)
            }()
            treeHeaders.append(
                TechTreeTreeHeaderPlacement(
                    id: col.id,
                    title: col.title,
                    subtitle: subLabel,
                    domain: col.domain,
                    role: col.role,
                    wingSide: col.wingSide,
                    frame: colRect,
                    focusPoint: focusPt,
                    masteredCount: col.masteredCount,
                    inProgressCount: col.inProgressCount,
                    totalCount: col.totalCount
                )
            )
        }

        // 生成主横幅带（沿着全局阶层标示）
        var bands: [TechTreeSkillBand] = []
        var majorBandCounter = 0
        var specBandCounter = 0
        for l in allLayersSorted {
            guard let ys = rowYByLayerAndSubRow[l], let nodesL = globalLayerBuckets[l], !nodesL.isEmpty else { continue }
            let bandMinY = (ys.min() ?? topMargin) - verticalRowPitch * 0.44
            let bandMaxY = (ys.max() ?? topMargin) + verticalRowPitch * 0.44
            let kind: TechTreeSkillBandKind = {
                if nodesL.contains(where: { projection.roleByNodeID[$0.id] == .specialization }) { return .specialization }
                if nodesL.contains(where: { projection.roleByNodeID[$0.id] == .majorCore }) { return .majorCore }
                if nodesL.contains(where: { projection.roleByNodeID[$0.id] == .prereqBridge }) { return .prereqBridge }
                return .foundation
            }()
            let (bandTitle, bandSub): (String, String) = {
                switch kind {
                case .foundation:
                    let st = nodesL.first?.stage.shortTitle ?? "通识"
                    return ("基础学段 · \(st)", "Foundation Tier")
                case .prereqBridge:
                    return ("先修前置阶层", "Prerequisite Bridges")
                case .majorCore:
                    majorBandCounter += 1
                    return ("专业本科阶梯 · 第 \(majorBandCounter) 阶", projection.primaryMajorProgression?.major.title ?? "Core Curriculum")
                case .promotionGate:
                    return ("晋升专精之门", "Specialization Gate")
                case .specialization:
                    specBandCounter += 1
                    return ("研究方向专精 · 第 \(specBandCounter) 阶", nodesL.first?.researchDirection ?? "Research Frontiers")
                }
            }()
            bands.append(
                TechTreeSkillBand(
                    id: "band.\(l)",
                    title: bandTitle,
                    subtitle: bandSub,
                    kind: kind,
                    frame: CGRect(x: 36, y: bandMinY, width: canvasWidth - 72, height: bandMaxY - bandMinY),
                    layerIndex: l
                )
            )
        }
        if let pY = promotionGateY, let pBounds = colBoundsX[primaryColID] {
            bands.append(
                TechTreeSkillBand(
                    id: "band.promotion_gate",
                    title: "晋升门 · 研究方向专精开启",
                    subtitle: "本科核心修毕 80%（或目标方向前置全清）后开启高阶研究专精",
                    kind: .promotionGate,
                    frame: CGRect(x: pBounds.lowerBound, y: pY - 42, width: pBounds.upperBound - pBounds.lowerBound, height: 84),
                    layerIndex: -1
                )
            )
        }

        let placementByID = Dictionary(uniqueKeysWithValues: placements.map { ($0.node.id, $0) })

        // 5) 构建自底向上的平滑有向贝塞尔连线（区分树内 vs 跨树连线）
        var edges: [TechTreeSkillEdgePlacement] = []
        edges.reserveCapacity(projection.visibleEdges.count)
        for e in projection.visibleEdges {
            guard let fromP = placementByID[e.from], let toP = placementByID[e.to] else { continue }
            let crossTree = fromP.treeID != toP.treeID
            let fromPt = CGPoint(x: fromP.center.x, y: fromP.frame.minY)
            let toPt = CGPoint(x: toP.center.x, y: toP.frame.maxY)
            let dy = toPt.y - fromPt.y
            let dx = toPt.x - fromPt.x
            let c1 = crossTree
                ? CGPoint(x: fromPt.x + dx * 0.25, y: fromPt.y + dy * 0.55)
                : CGPoint(x: fromPt.x, y: fromPt.y + dy * 0.45)
            let c2 = crossTree
                ? CGPoint(x: toPt.x - dx * 0.25, y: toPt.y - dy * 0.55)
                : CGPoint(x: toPt.x, y: toPt.y - dy * 0.45)
            edges.append(
                TechTreeSkillEdgePlacement(
                    fromID: e.from,
                    toID: e.to,
                    fromPoint: fromPt,
                    toPoint: toPt,
                    control1: c1,
                    control2: c2,
                    isCrossDomain: fromP.node.domain != toP.node.domain,
                    isCrossTreeEdge: crossTree,
                    fromTreeID: fromP.treeID,
                    toTreeID: toP.treeID
                )
            )
        }

        // 6) 默认聚焦主技能树的活跃前沿
        let primaryPlacements = placements.filter { $0.isPrimaryTree }
        let searchPool = primaryPlacements.isEmpty ? placements : primaryPlacements
        var frontierPoints: [CGPoint] = []
        for p in searchPool where progress.inProgressNodeIDs.contains(p.node.id) {
            frontierPoints.append(p.center)
        }
        if frontierPoints.isEmpty {
            let visGraph = TechTreeGraph(id: "vis", title: "vis", nodes: projection.visibleNodes)
            for p in searchPool {
                let st = visGraph.unlockState(for: p.node.id, masteredIDs: progress.masteredNodeIDs, inProgressIDs: progress.inProgressNodeIDs)
                if st == .available {
                    frontierPoints.append(p.center)
                }
            }
        }
        let suggestedFocus: CGPoint
        if !frontierPoints.isEmpty {
            let sx = frontierPoints.reduce(CGFloat(0)) { $0 + $1.x }
            let sy = frontierPoints.reduce(CGFloat(0)) { $0 + $1.y }
            suggestedFocus = CGPoint(x: sx / CGFloat(frontierPoints.count), y: sy / CGFloat(frontierPoints.count))
        } else if !searchPool.isEmpty {
            let sx = searchPool.reduce(CGFloat(0)) { $0 + $1.center.x }
            let sy = searchPool.reduce(CGFloat(0)) { $0 + $1.center.y }
            suggestedFocus = CGPoint(x: sx / CGFloat(searchPool.count), y: sy / CGFloat(searchPool.count))
        } else if let pY = promotionGateY {
            suggestedFocus = CGPoint(x: primaryCenterX, y: pY + 72)
        } else {
            suggestedFocus = CGPoint(x: primaryCenterX, y: canvasHeight * 0.5)
        }

        return TechTreeSkillTreeSnapshot(
            canvasSize: CGSize(width: canvasWidth, height: canvasHeight),
            cardSize: defaultCardSize,
            bands: bands,
            nodePlacements: placements,
            nodeByID: placementByID,
            edgePlacements: edges,
            foundationPlinthCenter: plinthCenter,
            promotionGateCenter: promotionGateY.map { CGPoint(x: primaryCenterX, y: $0) },
            suggestedFocusPoint: suggestedFocus,
            displayMode: .verticalLadder,
            treeHeaders: treeHeaders,
            concentricRings: [],
            concentricCenter: .zero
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
