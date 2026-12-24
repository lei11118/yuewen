import QuartzCore
import SwiftUI
import UniformTypeIdentifiers

/// 预计算的星云帧间渲染只读缓存（仅在图谱、进度、搜索或棱镜切换时重建，120Hz 平移/捏合零分配）。
public struct StarCloudRenderCache: Equatable, Sendable {
    public let nodesByID: [String: TechTreeNode]
    public let statusByID: [String: TechTreeNodeStatus]
    public let doneUnitsByID: [String: Int]
    public let totalUnitsByID: [String: Int]
    public let degreeStatsByID: [String: (inDeg: Int, outDeg: Int, crossDomainLinks: Int)]
    public let retentionByID: [String: Double]
    public let completedDirectionIDs: Set<String>
    public let subgraphIDs: Set<String>?
    public let searchMatchedNodeIDs: Set<String>
    public let searchMatchedUnitIDs: Set<String>

    public static func == (lhs: StarCloudRenderCache, rhs: StarCloudRenderCache) -> Bool {
        lhs.nodesByID.count == rhs.nodesByID.count
            && lhs.statusByID == rhs.statusByID
            && lhs.doneUnitsByID == rhs.doneUnitsByID
            && lhs.totalUnitsByID == rhs.totalUnitsByID
            && lhs.completedDirectionIDs == rhs.completedDirectionIDs
            && lhs.subgraphIDs == rhs.subgraphIDs
            && lhs.searchMatchedNodeIDs == rhs.searchMatchedNodeIDs
            && lhs.searchMatchedUnitIDs == rhs.searchMatchedUnitIDs
    }

    public static func build(
        graph: TechTreeGraph,
        progress: TechTreeProgressState,
        focusedNodeID: String?,
        localGraphDepth: Int?,
        searchQuery: String
    ) -> StarCloudRenderCache {
        let nodesByID = Dictionary(uniqueKeysWithValues: graph.nodes.map { ($0.id, $0) })
        let degreeStats = graph.nodeDegreeStats()
        let now = Date()

        var statusByID: [String: TechTreeNodeStatus] = [:]
        var doneUnitsByID: [String: Int] = [:]
        var totalUnitsByID: [String: Int] = [:]
        var retentionByID: [String: Double] = [:]
        var dirCounters: [String: (total: Int, mastered: Int, apexCount: Int, apexDone: Int)] = [:]

        statusByID.reserveCapacity(graph.nodes.count)
        doneUnitsByID.reserveCapacity(graph.nodes.count)
        totalUnitsByID.reserveCapacity(graph.nodes.count)
        retentionByID.reserveCapacity(graph.nodes.count)

        for node in graph.nodes {
            let status = graph.unlockState(
                for: node.id,
                masteredIDs: progress.masteredNodeIDs,
                inProgressIDs: progress.inProgressNodeIDs
            )
            statusByID[node.id] = status
            let units = node.resolvedKnowledgeUnits(includingCustom: progress.customUnitsByNode)
            totalUnitsByID[node.id] = units.count
            if status == .mastered {
                doneUnitsByID[node.id] = units.count
            } else {
                let valid = Set(units.map(\.id))
                doneUnitsByID[node.id] = (progress.completedUnitIDsByNode[node.id] ?? []).intersection(valid).count
            }
            retentionByID[node.id] = progress.retentionScore(for: node.id, now: now)

            if node.stage >= .undergraduate {
                let dirID = "\(node.domain.rawValue)::\(node.researchDirection)"
                var agg = dirCounters[dirID] ?? (0, 0, 0, 0)
                agg.total += 1
                if status == .mastered { agg.mastered += 1 }
                if node.isDirectionApex {
                    agg.apexCount += 1
                    if status == .mastered { agg.apexDone += 1 }
                }
                dirCounters[dirID] = agg
            }
        }

        let completedDirections = Set(dirCounters.compactMap { key, agg -> String? in
            guard agg.total > 0, agg.mastered == agg.total, (agg.apexCount == 0 || agg.apexDone >= agg.apexCount) else {
                return nil
            }
            return key
        })

        let subgraphIDs: Set<String>?
        if let focusedNodeID, let depth = localGraphDepth, depth > 0 {
            subgraphIDs = graph.subgraphNeighborhood(around: focusedNodeID, depth: depth)
        } else {
            subgraphIDs = nil
        }

        var matchedNodes = Set<String>()
        var matchedUnits = Set<String>()
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if !q.isEmpty {
            for hit in graph.matchingKnowledgeNodes(query: q, customUnitsByNode: progress.customUnitsByNode) {
                matchedNodes.insert(hit.node.id)
                matchedUnits.formUnion(hit.matchedUnitIDs)
            }
        }

        return StarCloudRenderCache(
            nodesByID: nodesByID,
            statusByID: statusByID,
            doneUnitsByID: doneUnitsByID,
            totalUnitsByID: totalUnitsByID,
            degreeStatsByID: degreeStats,
            retentionByID: retentionByID,
            completedDirectionIDs: completedDirections,
            subgraphIDs: subgraphIDs,
            searchMatchedNodeIDs: matchedNodes,
            searchMatchedUnitIDs: matchedUnits
        )
    }
}

/// 高帧率 GPU 知识星云绘制画布（仅订阅 `camera` 变化，与外层 Chrome 严格隔离）。
public struct StarCloudStageCanvasView: View {
    public let camera: StarCloudViewportCamera
    public let snapshot: TechTreeLayoutSnapshot
    public let cache: StarCloudRenderCache
    public let customUnitsByNode: [String: [TechTreeKnowledgeUnit]]
    public let completedUnitIDsByNode: [String: Set<String>]
    public let bookmarkedGoalIDs: Set<String>
    public let focusedNodeID: String?
    public let highlightedAncestors: Set<String>
    public let highlightedDescendants: Set<String>
    public let domainFilter: TechTreeDomain?
    public let stageFilter: TechTreeTextbookStage?
    public let directionFilter: String?
    public let lens: TechTreeAtlasLens
    public let isAllKnowledgeConquered: Bool
    public let isDark: Bool

    public init(
        camera: StarCloudViewportCamera,
        snapshot: TechTreeLayoutSnapshot,
        cache: StarCloudRenderCache,
        customUnitsByNode: [String: [TechTreeKnowledgeUnit]],
        completedUnitIDsByNode: [String: Set<String>],
        bookmarkedGoalIDs: Set<String>,
        focusedNodeID: String?,
        highlightedAncestors: Set<String>,
        highlightedDescendants: Set<String>,
        domainFilter: TechTreeDomain?,
        stageFilter: TechTreeTextbookStage?,
        directionFilter: String? = nil,
        lens: TechTreeAtlasLens,
        isAllKnowledgeConquered: Bool,
        isDark: Bool
    ) {
        self.camera = camera
        self.snapshot = snapshot
        self.cache = cache
        self.customUnitsByNode = customUnitsByNode
        self.completedUnitIDsByNode = completedUnitIDsByNode
        self.bookmarkedGoalIDs = bookmarkedGoalIDs
        self.focusedNodeID = focusedNodeID
        self.highlightedAncestors = highlightedAncestors
        self.highlightedDescendants = highlightedDescendants
        self.domainFilter = domainFilter
        self.stageFilter = stageFilter
        self.directionFilter = directionFilter
        self.lens = lens
        self.isAllKnowledgeConquered = isAllKnowledgeConquered
        self.isDark = isDark
    }

    private static let dustStarsNear: [(x: CGFloat, y: CGFloat, r: CGFloat, op: Double, warm: Bool)] = (0..<56).map { idx in
        let a = Double(idx * 137 + 19)
        let b = Double(idx * 293 + 71)
        let x = CGFloat((sin(a) * 0.5 + 0.5))
        let y = CGFloat((cos(b) * 0.5 + 0.5))
        let r = CGFloat(0.75 + Double(idx % 3) * 0.45)
        let op = 0.16 + Double(idx % 4) * 0.08
        return (x, y, r, op, idx % 5 == 0)
    }

    private static let dustStarsFar: [(x: CGFloat, y: CGFloat, r: CGFloat, op: Double)] = (0..<88).map { idx in
        let a = Double(idx * 197 + 43)
        let b = Double(idx * 359 + 11)
        let x = CGFloat((sin(a) * 0.5 + 0.5))
        let y = CGFloat((cos(b) * 0.5 + 0.5))
        let r = CGFloat(0.55 + Double(idx % 2) * 0.35)
        let op = 0.08 + Double(idx % 5) * 0.04
        return (x, y, r, op)
    }

    private var needsContinuousAnimation: Bool {
        focusedNodeID != nil
            || camera.hasActiveEffects
            || lens == .questFrontier
            || cache.statusByID.values.contains(.inProgress)
    }

    public var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !needsContinuousAnimation)) { timeline in
            Canvas(rendersAsynchronously: false) { context, size in
                let _ = timeline.date
                let nowMediaTime = CACurrentMediaTime()
                if snapshot.direction == .concentricCloud {
                    drawConcentricCloud(context: &context, size: size, mediaTime: nowMediaTime)
                } else {
                    drawLinearDAG(context: &context, size: size, mediaTime: nowMediaTime)
                }
            }
        }
        .allowsHitTesting(false)
    }

    // MARK: - 同心知识星云渲染（3 级光学 LOD + 512pt 栅格视口裁剪 + 研究方向星座 + 峰顶信标光锥）

    private func drawConcentricCloud(context: inout GraphicsContext, size: CGSize, mediaTime: TimeInterval) {
        let zoom = camera.zoomScale
        let pan = camera.panOffset
        let visWorld = camera.visibleWorldRect(for: size, screenMargin: 130)

        @inline(__always)
        func toScreen(_ pt: CGPoint) -> CGPoint {
            CGPoint(x: pt.x * zoom + pan.width, y: pt.y * zoom + pan.height)
        }

        // 0A. 深空星幕底色与双层视差星尘（随相机产生微弱宇宙景深视差）
        drawParallaxSpaceDust(context: &context, size: size, pan: pan, zoom: zoom)

        // 0B. 9 大领域扇区星云晕彩 + 放射分割线
        if let cloudCenter = snapshot.cloudCenter {
            let centerScreen = toScreen(cloudCenter)
            let outerScreenR = max(60, snapshot.outerHorizonRadius * zoom)

            for sector in snapshot.cloudSectors {
                let accent = Color(hexString: sector.accentHex)
                let domainDimmed = (domainFilter != nil && domainFilter != sector.domain)
                let nebulaAlpha = domainDimmed ? 0.015 : 0.055

                var wedge = Path()
                wedge.move(to: centerScreen)
                wedge.addArc(
                    center: centerScreen,
                    radius: outerScreenR,
                    startAngle: .radians(sector.startAngleRadians),
                    endAngle: .radians(sector.endAngleRadians),
                    clockwise: false
                )
                wedge.closeSubpath()
                context.fill(
                    wedge,
                    with: .radialGradient(
                        Gradient(colors: [accent.opacity(nebulaAlpha * 1.4), accent.opacity(nebulaAlpha * 0.25), .clear]),
                        center: centerScreen,
                        startRadius: outerScreenR * 0.14,
                        endRadius: outerScreenR * 1.05
                    )
                )

                var ray = Path()
                ray.move(to: centerScreen)
                ray.addLine(to: CGPoint(
                    x: centerScreen.x + cos(sector.startAngleRadians) * (outerScreenR + 40),
                    y: centerScreen.y + sin(sector.startAngleRadians) * (outerScreenR + 40)
                ))
                context.stroke(ray, with: .color(Color.white.opacity(0.065)), lineWidth: 0.7)

                // 外圈天文扇区标识铭文
                let labelR = outerScreenR + max(24, min(46, 32 * zoom))
                let labelPt = CGPoint(
                    x: centerScreen.x + cos(sector.centerAngleRadians) * labelR,
                    y: centerScreen.y + sin(sector.centerAngleRadians) * labelR
                )
                if CGRect(origin: .zero, size: size).insetBy(dx: -80, dy: -40).contains(labelPt) {
                    let sectorText = Text("\(sector.domain.shortTitle) · \(sector.nodeCount)")
                        .font(.system(size: max(9.5, min(13, 11.5 * sqrt(zoom * 2.2))), weight: .bold, design: .rounded))
                        .foregroundStyle(accent.opacity(domainDimmed ? 0.25 : 0.90))
                    context.draw(sectorText, at: labelPt, anchor: .center)
                }
            }

            // 0B-2. 研究方向星座切片晕带 + 方向界标铭文 + 永久「峰顶信标光锥」
            for cluster in snapshot.directionClusters {
                let isDirMatch = (directionFilter == nil || directionFilter == cluster.researchDirection)
                let isExplicitFocusDir = (directionFilter == cluster.researchDirection)
                let isCompletedDir = cache.completedDirectionIDs.contains(cluster.id) || isAllKnowledgeConquered
                let dirAccent = Color(hexString: cluster.domain.accentHex)

                if zoom >= 0.20 && (isExplicitFocusDir || isCompletedDir || directionFilter == nil) {
                    let rInner = max(20, cluster.innerRadius * zoom)
                    let rOuter = max(rInner + 12, cluster.outerRadius * zoom)
                    var arcBand = Path()
                    arcBand.addArc(
                        center: centerScreen,
                        radius: rOuter,
                        startAngle: .radians(cluster.startAngleRadians),
                        endAngle: .radians(cluster.endAngleRadians),
                        clockwise: false
                    )
                    arcBand.addArc(
                        center: centerScreen,
                        radius: rInner,
                        startAngle: .radians(cluster.endAngleRadians),
                        endAngle: .radians(cluster.startAngleRadians),
                        clockwise: true
                    )
                    arcBand.closeSubpath()

                    let bandFillOpacity: Double = isExplicitFocusDir ? 0.14 : (isCompletedDir ? 0.11 : (isDirMatch ? 0.032 : 0.008))
                    context.fill(arcBand, with: .color(dirAccent.opacity(bandFillOpacity)))
                    if isExplicitFocusDir || isCompletedDir {
                        context.stroke(
                            arcBand,
                            with: .color((isCompletedDir ? Color(hexString: "#FACC15") : dirAccent).opacity(0.45)),
                            lineWidth: isExplicitFocusDir ? 1.3 : 0.9
                        )
                    }
                }

                // 永久「峰顶信标光锥」：凡已修毕方向全部可教教材，向星云外缘永久投射锥形灯塔光束
                if isCompletedDir {
                    let coneRInner = max(24, (cluster.outerRadius - 12) * zoom)
                    let coneROuter = outerScreenR + max(48, 92 * zoom)
                    let midAng = cluster.midAngleRadians
                    let halfSpread = max(0.024, (cluster.endAngleRadians - cluster.startAngleRadians) * 0.42)
                    let pTipLeft = CGPoint(
                        x: centerScreen.x + cos(midAng - halfSpread * 0.3) * coneRInner,
                        y: centerScreen.y + sin(midAng - halfSpread * 0.3) * coneRInner
                    )
                    let pFarLeft = CGPoint(
                        x: centerScreen.x + cos(midAng - halfSpread * 1.15) * coneROuter,
                        y: centerScreen.y + sin(midAng - halfSpread * 1.15) * coneROuter
                    )
                    let pFarRight = CGPoint(
                        x: centerScreen.x + cos(midAng + halfSpread * 1.15) * coneROuter,
                        y: centerScreen.y + sin(midAng + halfSpread * 1.15) * coneROuter
                    )
                    let pTipRight = CGPoint(
                        x: centerScreen.x + cos(midAng + halfSpread * 0.3) * coneRInner,
                        y: centerScreen.y + sin(midAng + halfSpread * 0.3) * coneRInner
                    )

                    var cone = Path()
                    cone.move(to: pTipLeft)
                    cone.addLine(to: pFarLeft)
                    cone.addArc(
                        center: centerScreen,
                        radius: coneROuter,
                        startAngle: .radians(midAng - halfSpread * 1.15),
                        endAngle: .radians(midAng + halfSpread * 1.15),
                        clockwise: false
                    )
                    cone.addLine(to: pTipRight)
                    cone.closeSubpath()

                    context.fill(
                        cone,
                        with: .radialGradient(
                            Gradient(colors: [
                                Color(hexString: "#FACC15").opacity(0.32),
                                dirAccent.opacity(0.14),
                                .clear
                            ]),
                            center: CGPoint(
                                x: centerScreen.x + cos(midAng) * coneRInner,
                                y: centerScreen.y + sin(midAng) * coneRInner
                            ),
                            startRadius: 2,
                            endRadius: max(30, coneROuter - coneRInner)
                        )
                    )
                }

                // 在 0.26..0.92 缩放段绘制 59 枚研究方向星座短铭文
                if zoom >= 0.26 && zoom < 0.92 && (isDirMatch || isCompletedDir) {
                    let midAng = cluster.midAngleRadians
                    let tagR = (cluster.outerRadius + 14) * zoom
                    let tagPt = CGPoint(
                        x: centerScreen.x + cos(midAng) * tagR,
                        y: centerScreen.y + sin(midAng) * tagR
                    )
                    if CGRect(origin: .zero, size: size).insetBy(dx: -70, dy: -36).contains(tagPt) {
                        let shortDir = cluster.researchDirection.count > 9
                            ? String(cluster.researchDirection.prefix(8)) + "…"
                            : cluster.researchDirection
                        let dirLabel = Text(isCompletedDir ? "★ \(shortDir)" : shortDir)
                            .font(.system(size: max(8.0, min(10.5, 9.2 * sqrt(zoom * 1.9))), weight: isExplicitFocusDir || isCompletedDir ? .bold : .medium, design: .rounded))
                            .foregroundStyle((isCompletedDir ? Color(hexString: "#FDE68A") : dirAccent).opacity(isExplicitFocusDir ? 0.95 : 0.72))
                        context.draw(dirLabel, at: tagPt, anchor: .center)
                    }
                }
            }

            // 0C. 5 阶真实教科书学段圆环与最外层可授学边界环
            let horizonColor = isAllKnowledgeConquered ? Color(hexString: "#FACC15") : Color(hexString: "#E67E37")
            for ring in snapshot.concentricRings {
                let rScreen = ring.radius * zoom
                let circleRect = CGRect(
                    x: centerScreen.x - rScreen,
                    y: centerScreen.y - rScreen,
                    width: rScreen * 2,
                    height: rScreen * 2
                )
                if ring.isOutermostHorizon {
                    context.stroke(
                        Path(ellipseIn: circleRect),
                        with: .color(horizonColor.opacity(isAllKnowledgeConquered ? 0.65 : 0.26)),
                        style: StrokeStyle(lineWidth: isAllKnowledgeConquered ? 2.2 : 1.1, dash: [6, 5])
                    )
                } else {
                    context.stroke(
                        Path(ellipseIn: circleRect),
                        with: .color(Color.white.opacity(0.085)),
                        style: StrokeStyle(lineWidth: 0.75, dash: [3, 5])
                    )
                }

                if zoom >= 0.20 {
                    let ang = -Double.pi * 0.44
                    let tagPt = CGPoint(
                        x: centerScreen.x + cos(ang) * rScreen,
                        y: centerScreen.y + sin(ang) * rScreen - 8
                    )
                    let tag = Text(ring.stage.shortTitle)
                        .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(ring.isOutermostHorizon ? horizonColor.opacity(0.9) : Color.white.opacity(0.38))
                    context.draw(tag, at: tagPt, anchor: .bottomLeading)
                }
            }

            // 最外层「人类可授之学外沿边界环」
            let horizonOuterRect = CGRect(
                x: centerScreen.x - outerScreenR,
                y: centerScreen.y - outerScreenR,
                width: outerScreenR * 2,
                height: outerScreenR * 2
            )
            let breath = isAllKnowledgeConquered ? (0.45 + 0.35 * sin(mediaTime * 2.2)) : 0.32
            context.stroke(
                Path(ellipseIn: horizonOuterRect),
                with: .color(horizonColor.opacity(breath)),
                style: StrokeStyle(lineWidth: isAllKnowledgeConquered ? 2.6 : 1.4, dash: isAllKnowledgeConquered ? [] : [8, 6])
            )
        }

        // 1. 视口裁剪后绘制依赖星轨与脉冲光子流
        let focus = focusedNodeID
        let visibleEdgeIndices = snapshot.visibleEdgeIndices(in: visWorld, margin: 55)
        for eIdx in visibleEdgeIndices {
            let edge = snapshot.edgeLayouts[eIdx]

            let isLocalVisible = cache.subgraphIDs.map { $0.contains(edge.fromID) && $0.contains(edge.toID) } ?? true
            let isAncestorEdge = (focus != nil) && (edge.toID == focus || (highlightedAncestors.contains(edge.fromID) && highlightedAncestors.contains(edge.toID)))
            let isDescendantEdge = (focus != nil) && (edge.fromID == focus || (highlightedDescendants.contains(edge.fromID) && highlightedDescendants.contains(edge.toID)))

            let fromNode = cache.nodesByID[edge.fromID]
            let toNode = cache.nodesByID[edge.toID]
            let matchesDomain = domainFilter == nil || fromNode?.domain == domainFilter || toNode?.domain == domainFilter
            let matchesStage = stageFilter == nil || fromNode?.stage == stageFilter || toNode?.stage == stageFilter
            let matchesDirection = directionFilter == nil || fromNode?.researchDirection == directionFilter || toNode?.researchDirection == directionFilter
            let matchesAllFilters = matchesDomain && matchesStage && matchesDirection

            let fromStatus = cache.statusByID[edge.fromID] ?? .locked
            let toStatus = cache.statusByID[edge.toID] ?? .locked

            var lineOpacity: Double = 0.14
            var lineWidth: CGFloat = 0.8
            var edgeColor = fromNode.map { Color(hexString: $0.domain.accentHex) } ?? Color.white

            if !isLocalVisible {
                lineOpacity = 0.03
            } else if isAncestorEdge {
                edgeColor = Color(hexString: "#E67E37")
                lineOpacity = 0.88
                lineWidth = 2.0
            } else if isDescendantEdge {
                edgeColor = Color(hexString: "#3ECF8E")
                lineOpacity = 0.88
                lineWidth = 2.0
            } else if lens == .crossDomainHub && edge.isCrossDomain {
                edgeColor = Color(hexString: "#FACC15")
                lineOpacity = matchesAllFilters ? 0.68 : 0.10
                lineWidth = 1.45
            } else if lens == .questFrontier && (toStatus == .available || toStatus == .inProgress) {
                edgeColor = Color(hexString: "#F59E3F")
                lineOpacity = matchesAllFilters ? 0.56 : 0.08
                lineWidth = 1.25
            } else if fromStatus == .mastered && toStatus == .mastered {
                edgeColor = Color(hexString: "#3ECF8E")
                lineOpacity = matchesAllFilters ? 0.34 : 0.05
                lineWidth = 1.1
            } else if !matchesAllFilters {
                lineOpacity = 0.03
            } else if edge.isCrossDomain {
                lineOpacity = 0.18
            }

            let p0 = toScreen(edge.fromPoint)
            let p1 = toScreen(edge.toPoint)
            let c1 = toScreen(edge.control1)
            let c2 = toScreen(edge.control2)

            var path = Path()
            path.move(to: p0)
            path.addCurve(to: p1, control1: c1, control2: c2)
            context.stroke(path, with: .color(edgeColor.opacity(lineOpacity)), lineWidth: lineWidth)

            // 沿已激活主干道、跨界枢纽或开荒路径发射动态光子流颗粒
            let shouldPulse = isLocalVisible && (isAncestorEdge || isDescendantEdge || (lens == .questFrontier && toStatus == .inProgress) || (toStatus == .inProgress && fromStatus == .mastered))
            if shouldPulse {
                let speed = isAncestorEdge || isDescendantEdge ? 0.58 : 0.35
                let rawT = (mediaTime * speed + Double(abs(edge.id.hashValue % 97)) * 0.013)
                let t = rawT - floor(rawT)
                let photonPt = cubicBezierPoint(p0: p0, c1: c1, c2: c2, p1: p1, t: CGFloat(t))
                let photonRect = CGRect(x: photonPt.x - 2.6, y: photonPt.y - 2.6, width: 5.2, height: 5.2)
                context.fill(Path(ellipseIn: photonRect), with: .color(Color.white.opacity(0.92)))
                context.stroke(
                    Path(ellipseIn: photonRect.insetBy(dx: -2, dy: -2)),
                    with: .color(edgeColor.opacity(0.65)),
                    lineWidth: 1.2
                )
            }
        }

        // 2. 光学分层 + 512pt 空间哈希栅格裁剪绘制 486 主课程星标与 2,783+ 卫星微知识点星粒
        let visibleNodeIndices = snapshot.visibleNodeIndices(in: visWorld.insetBy(dx: -85, dy: -85))
        for nIdx in visibleNodeIndices {
            let nl = snapshot.nodeLayouts[nIdx]
            guard let node = cache.nodesByID[nl.nodeID] else { continue }

            let status = cache.statusByID[nl.nodeID] ?? .locked
            let doneUnits = cache.doneUnitsByID[nl.nodeID] ?? 0
            let totalUnits = max(1, cache.totalUnitsByID[nl.nodeID] ?? 1)
            let isFocused = (focus == nl.nodeID)
            let isMatchedSearch = cache.searchMatchedNodeIDs.contains(nl.nodeID)
            let isLocalVisible = cache.subgraphIDs?.contains(nl.nodeID) ?? true
            let matchesDomain = domainFilter == nil || node.domain == domainFilter
            let matchesStage = stageFilter == nil || node.stage == stageFilter
            let matchesDirection = directionFilter == nil || node.researchDirection == directionFilter
            let matchesFilters = matchesDomain && matchesStage && matchesDirection

            var starOpacity: Double = 1.0
            if !isLocalVisible {
                starOpacity = 0.08
            } else if !matchesFilters && !isFocused && !isMatchedSearch {
                starOpacity = 0.12
            } else if !cache.searchMatchedNodeIDs.isEmpty && !isMatchedSearch && !isFocused {
                starOpacity = 0.25
            }

            let starColor = resolvedStarColor(for: node, status: status)
            let screenPt = toScreen(nl.position)
            let starRadius = max(3.0, min(14.5, ((node.isMilestone || node.isDirectionApex) ? 7.8 : 5.4) * sqrt(max(0.28, zoom)) * (isFocused ? 1.25 : 1.0)))

            // 2A. 绘制该课程所属微知识点卫星星粒（缩放 < 0.36 时跳过全量遍历以保 120Hz 流畅度）
            let showInteractiveSatellites = isFocused || zoom >= 1.05
            let shouldDrawSatellites = showInteractiveSatellites || zoom >= 0.36 || isMatchedSearch
            if shouldDrawSatellites, let sats = snapshot.satelliteUnitsByNode[nl.nodeID], !sats.isEmpty {
                let completedSet = completedUnitIDsByNode[nl.nodeID] ?? []
                for sat in sats {
                    let satScreen = toScreen(sat.worldPosition)
                    guard CGRect(origin: .zero, size: size).insetBy(dx: -36, dy: -36).contains(satScreen) else { continue }
                    let isSatDone = (status == .mastered) || completedSet.contains(sat.unitID)
                    let isSatSearchHit = cache.searchMatchedUnitIDs.contains(sat.unitID)

                    if showInteractiveSatellites {
                        var tether = Path()
                        tether.move(to: screenPt)
                        tether.addLine(to: satScreen)
                        context.stroke(
                            tether,
                            with: .color((isSatDone ? Color(hexString: "#3ECF8E") : starColor).opacity(0.26 * starOpacity)),
                            lineWidth: 0.75
                        )
                    }

                    let satR: CGFloat = isSatSearchHit ? 5.0 : (showInteractiveSatellites ? 3.8 : (zoom >= 0.45 ? 1.85 : 1.2))
                    let satRect = CGRect(x: satScreen.x - satR, y: satScreen.y - satR, width: satR * 2, height: satR * 2)
                    let satTint = isSatSearchHit
                        ? Color(hexString: "#FACC15")
                        : (isSatDone ? Color(hexString: "#3ECF8E") : starColor.opacity(showInteractiveSatellites ? 0.82 : 0.46))

                    if isSatDone || !showInteractiveSatellites || isSatSearchHit {
                        context.fill(Path(ellipseIn: satRect), with: .color(satTint.opacity(starOpacity)))
                    } else {
                        context.fill(Path(ellipseIn: satRect), with: .color(Color(hexString: "#0B1624").opacity(0.85 * starOpacity)))
                        context.stroke(Path(ellipseIn: satRect), with: .color(satTint.opacity(0.88 * starOpacity)), lineWidth: 1.0)
                    }

                    // 深度放大或命中微知识点搜索时展示卫星短标签
                    if isSatSearchHit || (zoom >= 1.55 && starOpacity > 0.5) || (isFocused && zoom >= 0.92) {
                        let shortUnitTitle = sat.title.count > 12 ? String(sat.title.prefix(11)) + "…" : sat.title
                        let uText = Text(shortUnitTitle)
                            .font(.system(size: isSatSearchHit ? 9.0 : 8.0, weight: isSatSearchHit ? .bold : .medium, design: .rounded))
                            .foregroundStyle((isSatSearchHit ? Color(hexString: "#FDE68A") : Color.white.opacity(0.76)).opacity(starOpacity))
                        context.draw(uText, at: CGPoint(x: satScreen.x, y: satScreen.y + satR + 5), anchor: .top)
                    }
                }
            }

            // 如果用户追加了个人自建微知识点星粒，外围加绘青金虚环标记
            if let customList = customUnitsByNode[nl.nodeID], !customList.isEmpty {
                let customRingR = starRadius + 6.5
                context.stroke(
                    Path(ellipseIn: CGRect(x: screenPt.x - customRingR, y: screenPt.y - customRingR, width: customRingR * 2, height: customRingR * 2)),
                    with: .color(Color(hexString: "#38BDF8").opacity(0.72 * starOpacity)),
                    style: StrokeStyle(lineWidth: 1.0, dash: [2, 2])
                )
            }

            // 2B. 绘制主课程分类星核、晕光、完成度圆弧与状态标识
            let haloRadius = starRadius * (isFocused || isMatchedSearch ? 2.6 : (node.isMilestone ? 2.1 : 1.7))
            let haloRect = CGRect(x: screenPt.x - haloRadius, y: screenPt.y - haloRadius, width: haloRadius * 2, height: haloRadius * 2)
            let haloAlpha = (status == .locked ? 0.14 : (status == .mastered ? 0.42 : 0.30)) * starOpacity
            context.fill(
                Path(ellipseIn: haloRect),
                with: .radialGradient(
                    Gradient(colors: [starColor.opacity(haloAlpha), .clear]),
                    center: screenPt,
                    startRadius: 0,
                    endRadius: haloRadius
                )
            )

            // 选中 / 搜索高亮瞄准环
            if isFocused || isMatchedSearch {
                let ringR = starRadius + (isMatchedSearch ? 8 : 6)
                let ringColor = isMatchedSearch ? Color(hexString: "#FACC15") : Color(hexString: "#E67E37")
                context.stroke(
                    Path(ellipseIn: CGRect(x: screenPt.x - ringR, y: screenPt.y - ringR, width: ringR * 2, height: ringR * 2)),
                    with: .color(ringColor.opacity(0.95)),
                    style: StrokeStyle(lineWidth: isFocused ? 2.0 : 1.5, dash: isMatchedSearch && !isFocused ? [4, 3] : [])
                )
            }

            // 主星体核心
            let coreRect = CGRect(x: screenPt.x - starRadius, y: screenPt.y - starRadius, width: starRadius * 2, height: starRadius * 2)
            context.fill(
                Path(ellipseIn: coreRect),
                with: .color((status == .locked ? Color(hexString: "#1E293B") : starColor).opacity(starOpacity))
            )
            context.stroke(
                Path(ellipseIn: coreRect),
                with: .color(Color.white.opacity((status == .locked ? 0.32 : 0.88) * starOpacity)),
                lineWidth: isFocused ? 1.6 : 0.9
            )

            // 半完成度进度圆弧（研习中直观可见 completed/total）
            if doneUnits > 0 && status != .mastered {
                let progFrac = Double(doneUnits) / Double(totalUnits)
                let arcR = starRadius + 3.0
                var progArc = Path()
                progArc.addArc(
                    center: screenPt,
                    radius: arcR,
                    startAngle: .degrees(-90),
                    endAngle: .degrees(-90 + 360 * progFrac),
                    clockwise: false
                )
                context.stroke(progArc, with: .color(Color(hexString: "#F59E3F").opacity(0.95 * starOpacity)), lineWidth: 1.6)
            }

            // 里程碑十字星芒 / 研究方向顶点菱冠 / 已收藏星标冠冕
            if node.isDirectionApex && starOpacity > 0.3 {
                let dR = starRadius * 1.9
                var diamond = Path()
                diamond.move(to: CGPoint(x: screenPt.x, y: screenPt.y - dR))
                diamond.addLine(to: CGPoint(x: screenPt.x + dR, y: screenPt.y))
                diamond.addLine(to: CGPoint(x: screenPt.x, y: screenPt.y + dR))
                diamond.addLine(to: CGPoint(x: screenPt.x - dR, y: screenPt.y))
                diamond.closeSubpath()
                let apexTone = (status == .mastered) ? Color(hexString: "#FACC15") : Color.white
                context.stroke(diamond, with: .color(apexTone.opacity((status == .mastered ? 0.92 : 0.48) * starOpacity)), lineWidth: status == .mastered ? 1.3 : 0.9)
            } else if node.isMilestone && starOpacity > 0.3 {
                let span = starRadius * 1.65
                var cross = Path()
                cross.move(to: CGPoint(x: screenPt.x - span, y: screenPt.y))
                cross.addLine(to: CGPoint(x: screenPt.x + span, y: screenPt.y))
                cross.move(to: CGPoint(x: screenPt.x, y: screenPt.y - span))
                cross.addLine(to: CGPoint(x: screenPt.x, y: screenPt.y + span))
                context.stroke(cross, with: .color(Color.white.opacity(0.55 * starOpacity)), lineWidth: 0.8)
            }
            if bookmarkedGoalIDs.contains(nl.nodeID) {
                let crownPt = CGPoint(x: screenPt.x + starRadius + 2, y: screenPt.y - starRadius - 2)
                context.fill(Path(ellipseIn: CGRect(x: crownPt.x - 2.6, y: crownPt.y - 2.6, width: 5.2, height: 5.2)), with: .color(Color(hexString: "#FACC15")))
            }

            // 2C. 光学层级主星文字标注（防视口遮挡拥挤）
            let showTitle = isFocused
                || isMatchedSearch
                || highlightedAncestors.contains(nl.nodeID)
                || highlightedDescendants.contains(nl.nodeID)
                || (zoom >= 0.68 && starOpacity > 0.35)
                || (zoom >= 0.36 && (node.isMilestone || node.isDirectionApex || lens == .questFrontier && status == .available) && starOpacity > 0.45)

            if showTitle {
                let maxChars = isFocused ? 20 : (zoom >= 1.1 ? 16 : 11)
                let shortTitle = node.title.count > maxChars ? String(node.title.prefix(maxChars - 1)) + "…" : node.title
                let labelPt = CGPoint(x: screenPt.x, y: screenPt.y + starRadius + 5.5)
                let isBright = isFocused || isMatchedSearch || status != .locked
                let text = Text(shortTitle)
                    .font(.system(size: isFocused ? 11.0 : (zoom >= 0.9 ? 10.0 : 9.0), weight: isFocused || node.isMilestone || node.isDirectionApex ? .bold : .medium, design: .rounded))
                    .foregroundStyle((isMatchedSearch ? Color(hexString: "#FDE68A") : (isBright ? Color.white : Color.white.opacity(0.62))).opacity(starOpacity))
                context.draw(text, at: labelPt, anchor: .top)
            }
        }

        // 3. 四重专属突破 GPU 特效与交互瞬时波纹
        drawBreakthroughEffects(context: &context, toScreen: toScreen, zoom: zoom, currentMediaTime: mediaTime)
    }

    // MARK: - 横脉 / 纵梯线性 DAG 视图（同享 120Hz 原生相机）

    private func drawLinearDAG(context: inout GraphicsContext, size: CGSize, mediaTime: TimeInterval) {
        let zoom = camera.zoomScale
        let pan = camera.panOffset
        let visWorld = camera.visibleWorldRect(for: size, screenMargin: 150)

        @inline(__always)
        func toScreen(_ pt: CGPoint) -> CGPoint {
            CGPoint(x: pt.x * zoom + pan.width, y: pt.y * zoom + pan.height)
        }
        @inline(__always)
        func toScreenRect(_ rect: CGRect) -> CGRect {
            CGRect(
                x: rect.minX * zoom + pan.width,
                y: rect.minY * zoom + pan.height,
                width: rect.width * zoom,
                height: rect.height * zoom
            )
        }

        if isDark {
            drawParallaxSpaceDust(context: &context, size: size, pan: pan, zoom: zoom)
        }

        for zone in snapshot.domainZones where visWorld.intersects(zone.frame) {
            let accent = Color(hexString: zone.accentHex)
            let sr = toScreenRect(zone.frame)
            context.fill(Path(roundedRect: sr, cornerRadius: 8 * zoom), with: .color(accent.opacity(isDark ? 0.08 : 0.07)))
            context.stroke(Path(roundedRect: sr, cornerRadius: 8 * zoom), with: .color(accent.opacity(0.32)), lineWidth: 1.0)
            let title = Text(zone.title)
                .font(.system(size: max(9, min(14, 12 * zoom)), weight: .bold, design: .rounded))
                .foregroundStyle(accent.opacity(0.92))
            context.draw(title, at: CGPoint(x: sr.minX + 10, y: sr.minY + 12), anchor: .topLeading)
        }

        for band in snapshot.tierBands where visWorld.intersects(band.frame) {
            let sr = toScreenRect(band.frame)
            context.stroke(
                Path(roundedRect: sr, cornerRadius: 6 * zoom),
                with: .color((isDark ? Color.white : YuewenAtelierTokens.deepAtelierEmerald).opacity(0.14)),
                style: StrokeStyle(lineWidth: 0.8, dash: [5, 5])
            )
            let bandTitle = Text(band.title)
                .font(.system(size: max(8.5, min(12, 10.5 * zoom)), weight: .bold, design: .monospaced))
                .foregroundStyle((isDark ? Color.white : YuewenAtelierTokens.deepAtelierEmerald).opacity(0.6))
            context.draw(bandTitle, at: CGPoint(x: sr.minX + 8, y: sr.minY + 8), anchor: .topLeading)
        }

        let focus = focusedNodeID
        for edge in snapshot.edgeLayouts {
            let minX = min(edge.fromPoint.x, edge.toPoint.x) - 40
            let maxX = max(edge.fromPoint.x, edge.toPoint.x) + 40
            let minY = min(edge.fromPoint.y, edge.toPoint.y) - 40
            let maxY = max(edge.fromPoint.y, edge.toPoint.y) + 40
            guard maxX >= visWorld.minX, minX <= visWorld.maxX, maxY >= visWorld.minY, minY <= visWorld.maxY else { continue }

            let isAnc = (focus != nil) && (edge.toID == focus || (highlightedAncestors.contains(edge.fromID) && highlightedAncestors.contains(edge.toID)))
            let isDesc = (focus != nil) && (edge.fromID == focus || (highlightedDescendants.contains(edge.fromID) && highlightedDescendants.contains(edge.toID)))
            let color: Color = isAnc ? Color(hexString: "#E67E37") : (isDesc ? Color(hexString: "#3ECF8E") : (isDark ? Color.white.opacity(0.24) : YuewenAtelierTokens.deepAtelierEmerald.opacity(0.25)))

            var p = Path()
            p.move(to: toScreen(edge.fromPoint))
            p.addCurve(to: toScreen(edge.toPoint), control1: toScreen(edge.control1), control2: toScreen(edge.control2))
            context.stroke(p, with: .color(color), lineWidth: (isAnc || isDesc) ? 2.0 : 1.0)
        }

        for nl in snapshot.nodeLayouts where visWorld.intersects(nl.frame) {
            guard let node = cache.nodesByID[nl.nodeID] else { continue }
            let status = cache.statusByID[nl.nodeID] ?? .locked
            let starColor = resolvedStarColor(for: node, status: status)
            let isFocused = (focus == nl.nodeID)
            let isMatched = cache.searchMatchedNodeIDs.contains(nl.nodeID)
            let sr = toScreenRect(nl.frame)

            let matchesFilter = (domainFilter == nil || node.domain == domainFilter) && (stageFilter == nil || node.stage == stageFilter)
            let alpha: Double = (matchesFilter || isFocused || isMatched) ? 1.0 : 0.22

            let fill = isDark
                ? Color(hexString: "#0E1D19").opacity(0.92 * alpha)
                : YuewenAtelierTokens.warmApricotPaper.opacity(0.96 * alpha)
            context.fill(Path(roundedRect: sr, cornerRadius: 5 * zoom), with: .color(fill))
            context.stroke(
                Path(roundedRect: sr, cornerRadius: 5 * zoom),
                with: .color((isFocused || isMatched ? Color(hexString: "#E67E37") : starColor).opacity(alpha)),
                lineWidth: (isFocused || isMatched) ? 2.0 : 1.1
            )

            if sr.width >= 38 {
                let done = cache.doneUnitsByID[nl.nodeID] ?? 0
                let total = max(1, cache.totalUnitsByID[nl.nodeID] ?? 1)
                let label = Text("\(node.title) (\(done)/\(total))")
                    .font(.system(size: max(8.5, min(12, 10.5 * zoom)), weight: .semibold, design: .rounded))
                    .foregroundStyle((isDark ? Color.white : YuewenAtelierTokens.deepAtelierEmerald).opacity(alpha))
                context.draw(label, at: CGPoint(x: sr.midX, y: sr.midY), anchor: .center)
            }
        }

        drawBreakthroughEffects(context: &context, toScreen: toScreen, zoom: zoom, currentMediaTime: mediaTime)
    }

    private func drawParallaxSpaceDust(context: inout GraphicsContext, size: CGSize, pan: CGSize, zoom: CGFloat) {
        let w = max(1, size.width)
        let h = max(1, size.height)
        for dust in Self.dustStarsFar {
            let sx = ((dust.x * w + pan.width * 0.14).truncatingRemainder(dividingBy: w) + w).truncatingRemainder(dividingBy: w)
            let sy = ((dust.y * h + pan.height * 0.14).truncatingRemainder(dividingBy: h) + h).truncatingRemainder(dividingBy: h)
            context.fill(
                Path(ellipseIn: CGRect(x: sx, y: sy, width: dust.r * 2, height: dust.r * 2)),
                with: .color(Color.white.opacity(dust.op))
            )
        }
        for dust in Self.dustStarsNear {
            let sx = ((dust.x * w + pan.width * 0.34).truncatingRemainder(dividingBy: w) + w).truncatingRemainder(dividingBy: w)
            let sy = ((dust.y * h + pan.height * 0.34).truncatingRemainder(dividingBy: h) + h).truncatingRemainder(dividingBy: h)
            let tint = dust.warm ? Color(hexString: "#FDE68A") : Color(hexString: "#A5F3FC")
            context.fill(
                Path(ellipseIn: CGRect(x: sx, y: sy, width: dust.r * 2, height: dust.r * 2)),
                with: .color(tint.opacity(dust.op * (0.75 + 0.25 * min(1.5, zoom))))
            )
        }
    }

    private func drawBreakthroughEffects(
        context: inout GraphicsContext,
        toScreen: (CGPoint) -> CGPoint,
        zoom: CGFloat,
        currentMediaTime: TimeInterval
    ) {
        drawRipples(context: &context, toScreen: toScreen, currentMediaTime: currentMediaTime)

        // 1) 一重：学阶跃迁光束能量弧线（Conduit Arc）
        for arc in camera.conduitArcs {
            let elapsed = currentMediaTime - arc.createdAt
            guard elapsed >= 0 && elapsed < arc.duration else { continue }
            let t = CGFloat(elapsed / arc.duration)
            let p0 = toScreen(arc.fromWorld)
            let p1 = toScreen(arc.toWorld)
            let mid = CGPoint(x: (p0.x + p1.x) * 0.5, y: (p0.y + p1.y) * 0.5 - 32 * zoom)
            var path = Path()
            path.move(to: p0)
            path.addQuadCurve(to: p1, control: mid)
            let fade = Double(sin(min(1.0, Double(t)) * .pi))
            let tint = Color(hexString: arc.colorHex)
            context.stroke(path, with: .color(tint.opacity(0.85 * fade)), lineWidth: 2.6)

            let pulsePt = CGPoint(
                x: (1 - t) * (1 - t) * p0.x + 2 * (1 - t) * t * mid.x + t * t * p1.x,
                y: (1 - t) * (1 - t) * p0.y + 2 * (1 - t) * t * mid.y + t * t * p1.y
            )
            let orb = CGRect(x: pulsePt.x - 5.5, y: pulsePt.y - 5.5, width: 11, height: 11)
            context.fill(Path(ellipseIn: orb), with: .color(Color.white.opacity(0.95 * fade)))
            context.stroke(Path(ellipseIn: orb.insetBy(dx: -4, dy: -4)), with: .color(Color(hexString: "#FACC15").opacity(0.8 * fade)), lineWidth: 1.5)
        }

        // 2) 二重：学科「奇点」双层反旋星盘锁定 + 下游节点涟漪（Harmonic Astrolabe Lock-on）
        for astro in camera.astrolabeLocks {
            let elapsed = currentMediaTime - astro.createdAt
            guard elapsed >= 0 && elapsed < astro.duration else { continue }
            let prog = elapsed / astro.duration
            let fade = min(1.0, (1.0 - prog) * 1.45)
            let centerPt = toScreen(astro.worldCenter)
            let tint = Color(hexString: astro.colorHex)
            let outerR = CGFloat(24.0 + 34.0 * sin(min(0.5, prog) * .pi)) * max(0.75, sqrt(zoom))
            let innerR = outerR * 0.64

            for seg in 0..<4 {
                let baseA = Double(seg) * (.pi * 0.5) + prog * 3.8
                var outerArc = Path()
                outerArc.addArc(center: centerPt, radius: outerR, startAngle: .radians(baseA), endAngle: .radians(baseA + 0.92), clockwise: false)
                context.stroke(outerArc, with: .color(Color(hexString: "#FACC15").opacity(0.9 * fade)), lineWidth: 2.2)

                let revA = Double(seg) * (.pi * 0.5) - prog * 5.2
                var innerArc = Path()
                innerArc.addArc(center: centerPt, radius: innerR, startAngle: .radians(revA), endAngle: .radians(revA + 0.78), clockwise: false)
                context.stroke(innerArc, with: .color(tint.opacity(0.9 * fade)), lineWidth: 1.7)
            }

            for downstreamWorld in astro.downstreamWorldPoints {
                let dp = toScreen(downstreamWorld)
                var link = Path()
                link.move(to: centerPt)
                link.addLine(to: dp)
                context.stroke(link, with: .color(Color(hexString: "#3ECF8E").opacity(0.55 * fade)), lineWidth: 1.3)
                let waveT = CGFloat(min(1.0, prog * 1.5))
                let bx = centerPt.x + (dp.x - centerPt.x) * waveT
                let by = centerPt.y + (dp.y - centerPt.y) * waveT
                context.fill(Path(ellipseIn: CGRect(x: bx - 3, y: by - 3, width: 6, height: 6)), with: .color(Color(hexString: "#FDE68A").opacity(fade)))
            }
        }

        // 3) 三重：研究方向登顶多米诺点亮波与外缘灯塔爆发（Domino Star Chain + Beacon Burst）
        for domino in camera.dominoChains {
            let elapsed = currentMediaTime - domino.createdAt
            guard elapsed >= 0 && elapsed < domino.totalDuration else { continue }
            let tint = Color(hexString: domino.colorHex)
            let count = domino.orderedWorldPoints.count
            for (idx, wp) in domino.orderedWorldPoints.enumerated() {
                let triggerAt = Double(idx) * domino.stepDelay
                let localElapsed = elapsed - triggerAt
                guard localElapsed >= 0 else { continue }
                let localT = min(1.0, localElapsed / 0.85)
                let fade = Double(1.0 - localT)
                let sc = toScreen(wp)
                let ringR = CGFloat(8.0 + 30.0 * localT)
                context.stroke(
                    Path(ellipseIn: CGRect(x: sc.x - ringR, y: sc.y - ringR, width: ringR * 2, height: ringR * 2)),
                    with: .color((idx == count - 1 ? Color(hexString: "#FACC15") : tint).opacity(0.9 * fade)),
                    lineWidth: idx == count - 1 ? 2.6 : 1.7
                )
            }

            let peakTime = Double(max(0, count - 1)) * domino.stepDelay
            if elapsed >= peakTime {
                let bProg = min(1.0, (elapsed - peakTime) / 1.2)
                let centerSc = toScreen(domino.cloudCenter)
                let r0 = max(40, (domino.outerHorizonRadius - 90) * zoom)
                let r1 = r0 + CGFloat(140 * bProg) * max(0.5, zoom)
                var beam = Path()
                beam.move(to: CGPoint(
                    x: centerSc.x + cos(domino.beaconAngleRadians) * r0,
                    y: centerSc.y + sin(domino.beaconAngleRadians) * r0
                ))
                beam.addLine(to: CGPoint(
                    x: centerSc.x + cos(domino.beaconAngleRadians) * r1,
                    y: centerSc.y + sin(domino.beaconAngleRadians) * r1
                ))
                context.stroke(beam, with: .color(Color(hexString: "#FACC15").opacity(0.95 * (1.0 - bProg * 0.6))), lineWidth: 3.2)
            }
        }

        // 4) 四重巅峰：已修毕人类可授之学 —— 九大旋臂协同光波 + 360° 黄金边界圆环合拢
        for pulse in camera.grandAtlasPulses {
            let elapsed = currentMediaTime - pulse.createdAt
            guard elapsed >= 0 && elapsed < pulse.duration else { continue }
            let t = CGFloat(elapsed / pulse.duration)
            let fade = Double(min(1.0, (1.0 - t) * 1.35))
            let centerSc = toScreen(pulse.cloudCenter)
            let maxR = max(60, pulse.outerHorizonRadius * zoom)

            let curWaveR = maxR * min(1.0, t * 1.35)
            for ang in pulse.sectorAngles {
                var arm = Path()
                arm.move(to: centerSc)
                arm.addLine(to: CGPoint(
                    x: centerSc.x + cos(ang) * curWaveR,
                    y: centerSc.y + sin(ang) * curWaveR
                ))
                context.stroke(arm, with: .color(Color(hexString: "#FACC15").opacity(0.75 * fade)), lineWidth: 2.2)
            }

            let sweepFrac = min(1.0, elapsed / (pulse.duration * 0.65))
            var goldenCircle = Path()
            goldenCircle.addArc(
                center: centerSc,
                radius: maxR,
                startAngle: .degrees(-90),
                endAngle: .degrees(-90 + 360.0 * sweepFrac),
                clockwise: false
            )
            context.stroke(goldenCircle, with: .color(Color(hexString: "#FACC15").opacity(0.95 * fade)), lineWidth: 3.6)
        }
    }

    private func drawRipples(context: inout GraphicsContext, toScreen: (CGPoint) -> CGPoint, currentMediaTime: TimeInterval) {
        for ripple in camera.ripples {
            let elapsed = currentMediaTime - ripple.createdAt
            guard elapsed >= 0 && elapsed < 0.85 else { continue }
            let t = CGFloat(elapsed / 0.85)
            let easeOut = 1.0 - pow(1.0 - t, 3.0)
            let sc = toScreen(ripple.worldCenter)
            let r = 8.0 + (ripple.isUnlockBurst ? 56.0 : 38.0) * easeOut
            let tint = Color(hexString: ripple.colorHex)
            context.stroke(
                Path(ellipseIn: CGRect(x: sc.x - r, y: sc.y - r, width: r * 2, height: r * 2)),
                with: .color(tint.opacity(Double(1.0 - t) * 0.85)),
                lineWidth: 2.2 * (1.0 - t)
            )
            if ripple.isUnlockBurst {
                for i in 0..<6 {
                    let ang = Double(i) * (Double.pi / 3.0) + Double(t) * 0.7
                    let sparkR = r * 0.82
                    let sp = CGPoint(x: sc.x + cos(ang) * sparkR, y: sc.y + sin(ang) * sparkR)
                    context.fill(
                        Path(ellipseIn: CGRect(x: sp.x - 1.8, y: sp.y - 1.8, width: 3.6, height: 3.6)),
                        with: .color(Color(hexString: "#FACC15").opacity(Double(1.0 - t)))
                    )
                }
            }
        }
    }

    private func resolvedStarColor(for node: TechTreeNode, status: TechTreeNodeStatus) -> Color {
        switch lens {
        case .domainNebula:
            if status == .mastered { return Color(hexString: "#3ECF8E") }
            if status == .inProgress { return Color(hexString: "#F59E3F") }
            return Color(hexString: node.domain.accentHex)

        case .questFrontier:
            switch status {
            case .mastered: return Color(hexString: "#22664D")
            case .inProgress: return Color(hexString: "#F59E3F")
            case .available: return Color(hexString: "#FACC15")
            case .locked: return Color(hexString: "#475569")
            }

        case .crossDomainHub:
            let deg = cache.degreeStatsByID[node.id]
            let score = (deg?.inDeg ?? 0) + (deg?.outDeg ?? 0) + (deg?.crossDomainLinks ?? 0) * 2
            if score >= 8 { return Color(hexString: "#FACC15") }
            if score >= 5 { return Color(hexString: "#38BDF8") }
            if score >= 3 { return Color(hexString: "#A78BFA") }
            return Color(hexString: "#64748B")

        case .memoryRetention:
            let ret = cache.retentionByID[node.id] ?? 0
            if ret >= 0.80 { return Color(hexString: "#3ECF8E") }
            if ret >= 0.45 { return Color(hexString: "#F59E3F") }
            if ret > 0.05 { return Color(hexString: "#EF4444") }
            return Color(hexString: "#334155")
        }
    }

    private func cubicBezierPoint(p0: CGPoint, c1: CGPoint, c2: CGPoint, p1: CGPoint, t: CGFloat) -> CGPoint {
        let mt = 1.0 - t
        let mt2 = mt * mt
        let t2 = t * t
        let a = mt2 * mt
        let b = 3.0 * mt2 * t
        let c = 3.0 * mt * t2
        let d = t2 * t
        return CGPoint(
            x: a * p0.x + b * c1.x + c * c2.x + d * p1.x,
            y: a * p0.y + b * c1.y + c * c2.y + d * p1.y
        )
    }
}

// MARK: - Pencil 悬停与长按雷达探针浮窗

public struct StarCloudHoverProbeBubble: View {
    public let probe: StarCloudHoverProbe
    public let viewportSize: CGSize

    public var body: some View {
        let clampX = min(max(132, probe.screenPoint.x), max(132, viewportSize.width - 132))
        let showBelow = probe.screenPoint.y < 140
        let posY = showBelow ? probe.screenPoint.y + 62 : probe.screenPoint.y - 62

        let shape = YuewenAtelierTokens.chamferShape(topLeading: 2, topTrailing: 8, bottomTrailing: 2, bottomLeading: 6)
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Circle()
                    .fill(Color(hexString: probe.node.domain.accentHex))
                    .frame(width: 7, height: 7)
                Text(probe.node.subjectTag)
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                Text(probe.node.curriculumRole.displayTitle)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.72))
                Spacer(minLength: 4)
                Text("\(probe.doneUnits)/\(probe.totalUnits)")
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(Color(hexString: "#3ECF8E"))
            }

            Text(probe.node.title)
                .font(YuewenFonts.humanistUI(size: 12, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(1)

            if let sat = probe.satelliteUnit {
                SwissRule(axis: .horizontal, weight: 0.6, color: .white.opacity(0.16))
                HStack(spacing: 4) {
                    Image(systemName: "sparkle")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Color(hexString: "#FACC15"))
                    Text(sat.title)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color(hexString: "#FDE68A"))
                        .lineLimit(2)
                }
                Text("\(sat.textbookRef) · 点击此星粒直达打卡 (+\(sat.xp) XP)")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(.white.opacity(0.7))
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(width: 244)
        .background(
            shape
                .fill(Color(hexString: "#081411").opacity(0.95))
                .overlay(shape.strokeBorder(Color(hexString: probe.node.domain.accentHex).opacity(0.7), lineWidth: 1))
        )
        .position(x: clampX, y: posY)
        .allowsHitTesting(false)
    }
}

// MARK: - 右下角交互式缩略雷达小地图（Minimap）

public struct StarCloudMinimapView: View {
    public let camera: StarCloudViewportCamera
    public let snapshot: TechTreeLayoutSnapshot
    public let cache: StarCloudRenderCache
    public let viewportSize: CGSize
    public let onCenterWorldPoint: (CGPoint) -> Void

    private let mapSide: CGFloat = 116

    public var body: some View {
        let canvasW = max(1, snapshot.canvasSize.width)
        let canvasH = max(1, snapshot.canvasSize.height)
        let scaleToMini = (mapSide - 12) / max(canvasW, canvasH)
        let offsetX = (mapSide - canvasW * scaleToMini) * 0.5
        let offsetY = (mapSide - canvasH * scaleToMini) * 0.5

        let visWorld = camera.visibleWorldRect(for: viewportSize, screenMargin: 0)
        let vx = offsetX + visWorld.minX * scaleToMini
        let vy = offsetY + visWorld.minY * scaleToMini
        let vw = max(12, min(mapSide, visWorld.width * scaleToMini))
        let vh = max(12, min(mapSide, visWorld.height * scaleToMini))
        let boxRect = CGRect(x: vx, y: vy, width: vw, height: vh)
            .intersection(CGRect(x: 2, y: 2, width: mapSide - 4, height: mapSide - 4))

        let shape = YuewenAtelierTokens.chamferShape(topLeading: 2, topTrailing: 8, bottomTrailing: 2, bottomLeading: 6)

        Canvas { context, _ in
            for nl in snapshot.nodeLayouts {
                let status = cache.statusByID[nl.nodeID] ?? .locked
                let mx = offsetX + nl.position.x * scaleToMini
                let my = offsetY + nl.position.y * scaleToMini
                let color: Color = status == .mastered
                    ? Color(hexString: "#3ECF8E")
                    : (status == .inProgress ? Color(hexString: "#F59E3F") : Color(hexString: nl.domain.accentHex).opacity(0.65))
                context.fill(Path(ellipseIn: CGRect(x: mx - 1.2, y: my - 1.2, width: 2.4, height: 2.4)), with: .color(color))
            }
            if !boxRect.isNull {
                context.fill(Path(roundedRect: boxRect, cornerRadius: 2), with: .color(YuewenAtelierTokens.vermilionAmber.opacity(0.14)))
                context.stroke(Path(roundedRect: boxRect, cornerRadius: 2), with: .color(YuewenAtelierTokens.vermilionAmber.opacity(0.95)), lineWidth: 1.2)
            }
        }
        .frame(width: mapSide, height: mapSide)
        .background(
            shape
                .fill(Color(hexString: "#06110E").opacity(0.9))
                .overlay(shape.strokeBorder(YuewenAtelierTokens.emeraldSpineBorder.opacity(0.9), lineWidth: 1))
        )
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    let worldX = (value.location.x - offsetX) / max(0.0001, scaleToMini)
                    let worldY = (value.location.y - offsetY) / max(0.0001, scaleToMini)
                    onCenterWorldPoint(CGPoint(x: worldX, y: worldY))
                }
        )
        .accessibilityIdentifier("techtree.minimap")
    }
}

// MARK: - 九大学科精通度九边形雷达蛛网图

public struct StarCloudDomainRadarView: View {
    public let breakdowns: [TechTreeDomainBreakdown]
    public let onSelectDomain: (TechTreeDomain) -> Void

    public var body: some View {
        let domains = TechTreeDomain.allCases
        VStack(spacing: 8) {
            Canvas { context, size in
                let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
                let radius = min(size.width, size.height) * 0.34
                let count = max(3, domains.count)

                for ring in [0.25, 0.5, 0.75, 1.0] {
                    var poly = Path()
                    for (idx, _) in domains.enumerated() {
                        let ang = -Double.pi * 0.5 + Double(idx) * (2.0 * Double.pi / Double(count))
                        let pt = CGPoint(x: center.x + cos(ang) * radius * ring, y: center.y + sin(ang) * radius * ring)
                        if idx == 0 { poly.move(to: pt) } else { poly.addLine(to: pt) }
                    }
                    poly.closeSubpath()
                    context.stroke(poly, with: .color(YuewenTheme.Colors.hairlineBorder.opacity(ring == 1.0 ? 0.85 : 0.45)), lineWidth: 0.8)
                }

                var valuePath = Path()
                for (idx, dom) in domains.enumerated() {
                    let ratio = breakdowns.first(where: { $0.domain == dom })?.ratio ?? 0
                    let r = max(0.06, min(1.0, ratio))
                    let ang = -Double.pi * 0.5 + Double(idx) * (2.0 * Double.pi / Double(count))
                    let pt = CGPoint(x: center.x + cos(ang) * radius * r, y: center.y + sin(ang) * radius * r)
                    if idx == 0 { valuePath.move(to: pt) } else { valuePath.addLine(to: pt) }

                    let spokeEnd = CGPoint(x: center.x + cos(ang) * radius, y: center.y + sin(ang) * radius)
                    var spoke = Path()
                    spoke.move(to: center)
                    spoke.addLine(to: spokeEnd)
                    context.stroke(spoke, with: .color(YuewenTheme.Colors.hairlineBorder.opacity(0.4)), lineWidth: 0.7)

                    let labelPt = CGPoint(x: center.x + cos(ang) * (radius + 22), y: center.y + sin(ang) * (radius + 22))
                    let pctText = "\(dom.shortTitle.prefix(2)) \(Int(round(ratio * 100)))%"
                    let label = Text(pctText)
                        .font(.system(size: 8.5, weight: .bold, design: .rounded))
                        .foregroundStyle(Color(hexString: dom.accentHex))
                    context.draw(label, at: labelPt, anchor: .center)
                }
                valuePath.closeSubpath()
                context.fill(valuePath, with: .color(Color(hexString: "#3ECF8E").opacity(0.28)))
                context.stroke(valuePath, with: .color(Color(hexString: "#3ECF8E")), lineWidth: 1.8)
            }
            .frame(height: 218)

            HStack(spacing: 4) {
                ForEach(domains) { dom in
                    Button {
                        onSelectDomain(dom)
                    } label: {
                        Text(String(dom.shortTitle.prefix(2)))
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(Color(hexString: dom.accentHex))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 3)
                            .background(RoundedRectangle(cornerRadius: 3).fill(Color(hexString: dom.accentHex).opacity(0.14)))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .accessibilityIdentifier("techtree.radarChart")
    }
}

// MARK: - 国内基础教育主科资质认领确认窗（严格隔离素养拓展课）

public struct TechTreeChinaStageClaimSheet: View {
    public let graph: TechTreeGraph
    @State public var profile: TechTreeChinaStageClaimProfile
    public let onConfirm: (TechTreeChinaStageClaimProfile) -> Void
    public let onCancel: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    public init(
        graph: TechTreeGraph,
        initialStage: TechTreeTextbookStage,
        onConfirm: @escaping (TechTreeChinaStageClaimProfile) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.graph = graph
        _profile = State(initialValue: TechTreeChinaStageClaimProfile.recommendedDefault(for: initialStage))
        self.onConfirm = onConfirm
        self.onCancel = onCancel
    }

    private var eligibleNodes: [TechTreeNode] {
        let ids = Set(graph.eligibleChinaMainSubjectNodeIDs(for: profile))
        return graph.nodes.filter { ids.contains($0.id) }.sorted { $0.stage < $1.stage }
    }

    private var excludedNodes: [TechTreeNode] {
        let ids = Set(graph.excludedNonCoreExtensionNodeIDs(for: profile.maxStage))
        return graph.nodes.filter { ids.contains($0.id) }.sorted { $0.stage < $1.stage }
    }

    public var body: some View {
        let isDark = (colorScheme == .dark)
        let titleColor = isDark ? YuewenAtelierTokens.warmApricotPaper : YuewenAtelierTokens.deepAtelierEmerald
        let shape = YuewenAtelierTokens.chamferShape(topLeading: 2, topTrailing: 10, bottomTrailing: 2, bottomLeading: 8)

        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("国内基础教育主科认领")
                        .font(YuewenFonts.displaySerif(size: 18, bold: true))
                        .foregroundStyle(titleColor)
                    Text("严格依照中国中小学与新高考口径，仅点亮语数英物化生史地政主科")
                        .font(.caption)
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                }
                Spacer()
                Button("取消") { onCancel() }
                    .font(YuewenFonts.humanistUI(size: 12.5, weight: .semibold))
                    .foregroundStyle(YuewenTheme.Colors.secondaryText)
                    .accessibilityIdentifier("techtree.claim.cancelBtn")
            }

            // 1. 学段三档选择
            HStack(spacing: 8) {
                ForEach([TechTreeTextbookStage.elementary, .middleSchool, .highSchool], id: \.rawValue) { stage in
                    let active = (profile.maxStage == stage)
                    Button {
                        profile = TechTreeChinaStageClaimProfile.recommendedDefault(for: stage)
                    } label: {
                        Text(stage.shortTitle)
                            .font(YuewenFonts.humanistUI(size: 12.5, weight: .bold))
                            .foregroundStyle(active ? YuewenAtelierTokens.warmApricotPaper : titleColor)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(
                                YuewenAtelierTokens.chamferShape(topLeading: 1, topTrailing: 6, bottomTrailing: 1, bottomLeading: 4)
                                    .fill(active ? YuewenAtelierTokens.vermilionAmber : YuewenTheme.Colors.botanicalVeil.opacity(0.6))
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("techtree.claim.stageOption.\(stage.rawValue)")
                }
            }

            // 2. 学科精细勾选（严格国内教纲）
            YuewenAtelierSectionCard(
                title: "主科范围与新高考选科设定",
                badge: profile.onlyBigThreeSubjects ? "仅语数英" : "含选考文化科",
                accentTint: Color(hexString: "#3ECF8E"),
                padding: 10
            ) {
                VStack(alignment: .leading, spacing: 8) {
                    Toggle("仅认领「语文 · 数学 · 英语」三大绝对主科", isOn: $profile.onlyBigThreeSubjects)
                        .font(.caption.weight(.semibold))
                        .tint(Color(hexString: "#3ECF8E"))

                    if !profile.onlyBigThreeSubjects && profile.maxStage >= .middleSchool {
                        Toggle("计入初中「历史 · 道法 · 地理 · 生物」文化小四门", isOn: $profile.includeMiddleMinorExamSubjects)
                            .font(.caption)
                            .tint(YuewenAtelierTokens.vermilionAmber)
                    }

                    if !profile.onlyBigThreeSubjects && profile.maxStage >= .highSchool {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("新高考「3+1+2」选科配置：")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                            HStack(spacing: 8) {
                                Text("首选 1 科：")
                                    .font(.caption2)
                                    .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                ForEach(TechTreeHighSchoolPrimaryTrack.allCases) { track in
                                    let chosen = profile.highSchoolPrimaryChoice == track
                                    Button {
                                        profile.highSchoolPrimaryChoice = track
                                    } label: {
                                        Text(track.rawValue)
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(chosen ? .white : titleColor)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 4)
                                            .background(RoundedRectangle(cornerRadius: 4).fill(chosen ? Color(hexString: "#3ECF8E") : YuewenTheme.Colors.botanicalVeil))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            HStack(spacing: 6) {
                                Text("再选 2 科：")
                                    .font(.caption2)
                                    .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                ForEach(["化学", "生物", "政治", "地理"], id: \.self) { subj in
                                    let picked = profile.highSchoolSecondaryChoices.contains(subj)
                                    Button {
                                        if picked && profile.highSchoolSecondaryChoices.count > 1 {
                                            profile.highSchoolSecondaryChoices.remove(subj)
                                        } else if !picked {
                                            if profile.highSchoolSecondaryChoices.count >= 2,
                                               let first = profile.highSchoolSecondaryChoices.sorted().first {
                                                profile.highSchoolSecondaryChoices.remove(first)
                                            }
                                            profile.highSchoolSecondaryChoices.insert(subj)
                                        }
                                    } label: {
                                        Text(subj)
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(picked ? .white : titleColor)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 4)
                                            .background(RoundedRectangle(cornerRadius: 4).fill(picked ? YuewenAtelierTokens.vermilionAmber : YuewenTheme.Colors.botanicalVeil))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
            }

            // 3. 点亮清单 vs 已隔离拓展课对比预览
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("即将点亮主科课程（\(eligibleNodes.count) 项）")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Color(hexString: "#3ECF8E"))
                        ForEach(eligibleNodes) { node in
                            HStack(spacing: 6) {
                                Text("[\(node.stage.shortTitle)·\(node.subjectTag)]")
                                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                                    .foregroundStyle(Color(hexString: "#3ECF8E"))
                                Text(node.title)
                                    .font(.caption)
                                    .foregroundStyle(titleColor)
                                    .lineLimit(1)
                            }
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color(hexString: "#3ECF8E").opacity(0.08)))
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("techtree.claim.includedSection")

                    VStack(alignment: .leading, spacing: 5) {
                        Text("已隔离保留不误点亮的拓展课程（\(excludedNodes.count) 项）")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                        Text("包含：信息技术编程、通用技术、劳动与农耕、财经理财、健康心理、科研通识等非统考主科，保持未探索以便按需自主点亮：")
                            .font(.caption2)
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                        ForEach(excludedNodes.prefix(8)) { node in
                            HStack(spacing: 6) {
                                Text("[\(node.stage.shortTitle)·\(node.subjectTag)]")
                                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                                Text(node.title)
                                    .font(.caption2)
                                    .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                    .lineLimit(1)
                            }
                        }
                        if excludedNodes.count > 8 {
                            Text("…及另外 \(excludedNodes.count - 8) 项素养拓展课程均已保持隔离")
                                .font(.caption2)
                                .foregroundStyle(YuewenTheme.Colors.secondaryText.opacity(0.8))
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 6).fill(YuewenAtelierTokens.vermilionAmber.opacity(0.08)))
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("techtree.claim.excludedSection")
                }
            }
            .frame(maxHeight: 240)

            HStack(spacing: 10) {
                Button {
                    onCancel()
                } label: {
                    Text("返回")
                        .font(YuewenFonts.humanistUI(size: 13, weight: .semibold))
                        .foregroundStyle(titleColor)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 6).stroke(YuewenTheme.Colors.hairlineBorder, lineWidth: 1))
                }
                .buttonStyle(.plain)

                Button {
                    onConfirm(profile)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.seal.fill")
                        Text("确认认领 \(eligibleNodes.count) 项主科（认领后 4 秒内可撤回）")
                    }
                    .font(YuewenFonts.humanistUI(size: 13, weight: .bold))
                    .foregroundStyle(YuewenAtelierTokens.warmApricotPaper)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color(hexString: "#33A271")))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("techtree.claim.confirmBtn")
            }
        }
        .padding(18)
        .frame(maxWidth: 560)
        .background(
            shape
                .fill(isDark ? Color(hexString: "#0C1814") : YuewenAtelierTokens.warmApricotPaper)
                .overlay(shape.strokeBorder(YuewenAtelierTokens.emeraldSpineBorder, lineWidth: 1.2))
                .shadow(color: .black.opacity(0.32), radius: 22, y: 12)
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("techtree.claim.confirmSheet")
    }
}

// MARK: - 节点抽屉微专注心流计时器胶囊

public struct TechTreeNodeFocusTimerView: View {
    public let nodeID: String
    public let loggedMinutes: Int
    public let onCompleteMinutes: (Int) -> Void

    @State private var selectedDurationMinutes: Int = 25
    @State private var remainingSeconds: Int = 25 * 60
    @State private var isRunning: Bool = false
    @State private var timerTask: Task<Void, Never>?

    public var body: some View {
        let m = remainingSeconds / 60
        let s = remainingSeconds % 60
        let timeStr = String(format: "%02d:%02d", m, s)

        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(timeStr)
                    .font(.system(size: 22, weight: .bold, design: .monospaced))
                    .foregroundStyle(isRunning ? Color(hexString: "#F59E3F") : YuewenTheme.Colors.primaryText)

                Spacer()

                ForEach([25, 45], id: \.self) { preset in
                    Button("\(preset)m") {
                        stopTimer()
                        selectedDurationMinutes = preset
                        remainingSeconds = preset * 60
                    }
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(selectedDurationMinutes == preset ? .white : YuewenTheme.Colors.secondaryText)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(RoundedRectangle(cornerRadius: 4).fill(selectedDurationMinutes == preset ? YuewenAtelierTokens.vermilionAmber : YuewenTheme.Colors.botanicalVeil))
                    .buttonStyle(.plain)
                }
            }

            HStack(spacing: 8) {
                Button {
                    if isRunning {
                        stopTimer()
                    } else {
                        startTimer()
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: isRunning ? "pause.fill" : "play.fill")
                        Text(isRunning ? "暂停心流" : "开始专注")
                    }
                    .font(YuewenFonts.humanistUI(size: 11.5, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 5).fill(Color(hexString: "#33A271")))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("techtree.detail.timerToggleBtn")

                Button {
                    let spent = max(1, (selectedDurationMinutes * 60 - remainingSeconds) / 60)
                    let recordMins = spent >= 5 ? spent : selectedDurationMinutes
                    stopTimer()
                    remainingSeconds = selectedDurationMinutes * 60
                    onCompleteMinutes(recordMins)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark.circle.fill")
                        Text("计入时长")
                    }
                    .font(YuewenFonts.humanistUI(size: 11.5, weight: .semibold))
                    .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 5).stroke(YuewenAtelierTokens.vermilionAmber.opacity(0.6), lineWidth: 0.9))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("techtree.detail.timerCommitBtn")
            }

            Text("本类别累计专注 \(loggedMinutes) 分钟")
                .font(.caption2)
                .foregroundStyle(YuewenTheme.Colors.secondaryText)
        }
        .onChange(of: nodeID) { _, _ in
            stopTimer()
            remainingSeconds = selectedDurationMinutes * 60
        }
        .onDisappear {
            stopTimer()
        }
    }

    private func startTimer() {
        stopTimer()
        isRunning = true
        timerTask = Task { @MainActor in
            while isRunning && remainingSeconds > 0 && !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, isRunning else { break }
                if remainingSeconds > 0 {
                    remainingSeconds -= 1
                }
                if remainingSeconds == 0 {
                    isRunning = false
                    onCompleteMinutes(selectedDurationMinutes)
                }
            }
        }
    }

    private func stopTimer() {
        isRunning = false
        timerTask?.cancel()
        timerTask = nil
    }
}
