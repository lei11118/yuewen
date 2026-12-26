import SwiftUI

/// 高性能 120Hz 不可变绘制缓存（仅当图谱布局、学习状态或选中节点变更时重建，平移缩放全程零 Diff）。
private struct TechTreeCanvasRenderCache: Equatable {
    struct CachedNode: Equatable {
        let id: String
        let node: TechTreeNode
        let status: TechTreeNodeStatus
        let role: TechTreeVisibleNodeRole
        let frame: CGRect
        let center: CGPoint
        let title: String
        let metaLine: String
        let isPrimaryTree: Bool
        let isHorizonApex: Bool
        let unitsDone: Int
        let unitsTotal: Int
        let chamferPath: Path
    }

    struct CachedEdge: Equatable {
        let id: String
        let fromID: String
        let toID: String
        let path: Path
        let bounds: CGRect
        let isCrossTree: Bool
        let isCrossDomain: Bool
        let isHighlighted: Bool
    }

    struct CachedHeaderPill: Equatable {
        let header: TechTreeTreeHeaderPlacement
        let pillRect: CGRect
    }

    let nodes: [CachedNode]
    let edges: [CachedEdge]
    let headerPills: [CachedHeaderPill]
    let foundationRect: CGRect?
    let promotionGateRect: CGRect?

    static func build(
        graph: TechTreeGraph,
        snapshot: TechTreeSkillTreeSnapshot,
        progress: TechTreeProgressState,
        selectedNodeID: String?
    ) -> TechTreeCanvasRenderCache {
        var nodes: [CachedNode] = []
        nodes.reserveCapacity(snapshot.nodePlacements.count)

        let selectedConnected: Set<String> = {
            guard let sel = selectedNodeID else { return [] }
            var s = Set<String>([sel])
            for e in snapshot.edgePlacements {
                if e.fromID == sel { s.insert(e.toID) }
                if e.toID == sel { s.insert(e.fromID) }
            }
            return s
        }()
        _ = selectedConnected

        for p in snapshot.nodePlacements {
            let status = graph.unlockState(
                for: p.node.id,
                masteredIDs: progress.masteredNodeIDs,
                inProgressIDs: progress.inProgressNodeIDs
            )
            let units = p.node.resolvedKnowledgeUnits(includingCustom: progress.customUnitsByNode)
            let totalU = units.count
            let doneU = (status == .mastered) ? totalU : progress.completedUnitIDs(for: p.node).count
            let prefix = p.node.stage.shortTitle
            let meta = totalU > 0
                ? "\(prefix) · \(p.node.domain.shortTitle) · \(doneU)/\(totalU)"
                : "\(prefix) · \(p.node.domain.shortTitle)"
            let path = TechTreeStageCanvasView.chamferPath(
                in: p.frame,
                tl: 1.5,
                tr: p.isPrimaryTree ? 9.0 : 6.0,
                br: 1.5,
                bl: p.isPrimaryTree ? 5.5 : 3.5
            )
            nodes.append(
                CachedNode(
                    id: p.node.id,
                    node: p.node,
                    status: status,
                    role: p.role,
                    frame: p.frame,
                    center: p.center,
                    title: p.node.title,
                    metaLine: meta,
                    isPrimaryTree: p.isPrimaryTree,
                    isHorizonApex: p.node.isDirectionApex || p.node.isTeachableFrontierEdge,
                    unitsDone: doneU,
                    unitsTotal: totalU,
                    chamferPath: path
                )
            )
        }

        var edges: [CachedEdge] = []
        edges.reserveCapacity(snapshot.edgePlacements.count)
        for e in snapshot.edgePlacements {
            var path = Path()
            path.move(to: e.fromPoint)
            path.addCurve(to: e.toPoint, control1: e.control1, control2: e.control2)
            let bounds = path.boundingRect.insetBy(dx: -12, dy: -12)
            let isHL = (selectedNodeID != nil) && (e.fromID == selectedNodeID || e.toID == selectedNodeID)
            edges.append(
                CachedEdge(
                    id: e.id,
                    fromID: e.fromID,
                    toID: e.toID,
                    path: path,
                    bounds: bounds,
                    isCrossTree: e.isCrossTreeEdge,
                    isCrossDomain: e.isCrossDomain,
                    isHighlighted: isHL
                )
            )
        }

        let headerPills: [CachedHeaderPill] = snapshot.treeHeaders.map { h in
            let pillRect: CGRect
            if snapshot.displayMode == .concentricRing {
                pillRect = h.frame
            } else {
                pillRect = CGRect(
                    x: h.frame.midX - 108,
                    y: h.frame.minY + 10,
                    width: 216,
                    height: 44
                )
            }
            return CachedHeaderPill(header: h, pillRect: pillRect)
        }

        let fRect = snapshot.foundationPlinthCenter.map {
            CGRect(x: $0.x - 138, y: $0.y - 28, width: 276, height: 56)
        }
        let gRect = snapshot.promotionGateCenter.map {
            CGRect(x: $0.x - 160, y: $0.y - 28, width: 320, height: 56)
        }

        return TechTreeCanvasRenderCache(
            nodes: nodes,
            edges: edges,
            headerPills: headerPills,
            foundationRect: fRect,
            promotionGateRect: gRect
        )
    }
}

/// 星历铜版手卷风（Codex & Astrolabe）单 Canvas 120Hz 技能树交互舞台：
/// - 纵梯视图 / 同心圆星盘双视图同一底层加速管线 + 视口 AABB 裁剪；
/// - 严格遵循 A3 雕版反差：已掌握/研习中饱满实色卡片，其余未修节点为极细高对比清晰线框（零模糊）；
/// - 严格遵循 A2 伴随树逻辑：点击旁树标头仅平滑聚焦镜头到该伴随树，绝不切换主专业。
public struct TechTreeStageCanvasView: View {
    public let graph: TechTreeGraph
    public let projection: TechTreeVisibilityProjection
    public let snapshot: TechTreeSkillTreeSnapshot
    public let progress: TechTreeProgressState
    public let selectedNodeID: String?
    public let focusToken: Int
    public let focusTargetPoint: CGPoint
    public let atelierPalette: TechTreeAtelierPalette
    public let onSelectNode: (String) -> Void
    public let onTapEmpty: () -> Void
    public let onToggleFoundationCollapse: () -> Void
    public let onTapPromotionGate: () -> Void
    public let onFocusTree: ((TechTreeTreeHeaderPlacement) -> Void)?

    @State private var viewportSize: CGSize = CGSize(width: 1180, height: 760)
    @State private var cameraWorldCenter: CGPoint = .zero
    @State private var zoomScale: CGFloat = 0.88

    @State private var dragStartCameraCenter: CGPoint?
    @State private var pinchStartScale: CGFloat?
    @State private var pinchStartCameraCenter: CGPoint?
    @State private var pinchAnchorLocation: CGPoint?

    @State private var renderCache: TechTreeCanvasRenderCache = TechTreeCanvasRenderCache(
        nodes: [],
        edges: [],
        headerPills: [],
        foundationRect: nil,
        promotionGateRect: nil
    )

    public init(
        graph: TechTreeGraph,
        projection: TechTreeVisibilityProjection,
        snapshot: TechTreeSkillTreeSnapshot,
        progress: TechTreeProgressState,
        selectedNodeID: String?,
        focusToken: Int,
        focusTargetPoint: CGPoint,
        atelierPalette: TechTreeAtelierPalette = TechTreeAtelierPalette.resolve(palette: .emeraldApricot, backdrop: .deepNordicGlass),
        onSelectNode: @escaping (String) -> Void,
        onTapEmpty: @escaping () -> Void,
        onToggleFoundationCollapse: @escaping () -> Void,
        onTapPromotionGate: @escaping () -> Void,
        onFocusTree: ((TechTreeTreeHeaderPlacement) -> Void)? = nil
    ) {
        self.graph = graph
        self.projection = projection
        self.snapshot = snapshot
        self.progress = progress
        self.selectedNodeID = selectedNodeID
        self.focusToken = focusToken
        self.focusTargetPoint = focusTargetPoint
        self.atelierPalette = atelierPalette
        self.onSelectNode = onSelectNode
        self.onTapEmpty = onTapEmpty
        self.onToggleFoundationCollapse = onToggleFoundationCollapse
        self.onTapPromotionGate = onTapPromotionGate
        self.onFocusTree = onFocusTree
    }

    private var cacheInvalidationToken: String {
        let mHash = progress.masteredNodeIDs.count
        let iHash = progress.inProgressNodeIDs.count
        let uSum = progress.completedUnitIDsByNode.values.reduce(0) { $0 + $1.count }
        return "\(snapshot.displayMode.rawValue)|\(snapshot.nodePlacements.count)|\(snapshot.edgePlacements.count)|\(snapshot.treeHeaders.count)|\(mHash)|\(iHash)|\(uSum)|\(selectedNodeID ?? "")|\(projection.collapsedFoundationNodeIDs.count)"
    }

    public var body: some View {
        ZStack {
            Canvas(rendersAsynchronously: false) { context, size in
                drawScene(in: &context, size: size)
            }
            .contentShape(Rectangle())
            .gesture(
                SpatialTapGesture(coordinateSpace: .local)
                    .onEnded { value in
                        handleTap(at: value.location)
                    }
            )
            .simultaneousGesture(
                DragGesture(minimumDistance: 4, coordinateSpace: .local)
                    .onChanged { value in
                        if dragStartCameraCenter == nil {
                            dragStartCameraCenter = cameraWorldCenter
                        }
                        guard let base = dragStartCameraCenter else { return }
                        let invScale = 1.0 / max(0.20, zoomScale)
                        let dx = value.translation.width * invScale
                        let dy = value.translation.height * invScale
                        cameraWorldCenter = CGPoint(x: base.x - dx, y: base.y - dy)
                    }
                    .onEnded { _ in
                        dragStartCameraCenter = nil
                    }
            )
            .simultaneousGesture(
                MagnifyGesture()
                    .onChanged { value in
                        if pinchStartScale == nil {
                            pinchStartScale = zoomScale
                            pinchStartCameraCenter = cameraWorldCenter
                            pinchAnchorLocation = CGPoint(
                                x: value.startAnchor.x * viewportSize.width,
                                y: value.startAnchor.y * viewportSize.height
                            )
                        }
                        guard let baseScale = pinchStartScale,
                              let baseCenter = pinchStartCameraCenter,
                              let anchorScreen = pinchAnchorLocation else { return }
                        let clamped = max(0.22, min(2.25, baseScale * value.magnification))
                        let vpCenter = CGPoint(x: viewportSize.width * 0.5, y: viewportSize.height * 0.5)
                        let worldAnchorX = baseCenter.x + (anchorScreen.x - vpCenter.x) / baseScale
                        let worldAnchorY = baseCenter.y + (anchorScreen.y - vpCenter.y) / baseScale
                        zoomScale = clamped
                        cameraWorldCenter = CGPoint(
                            x: worldAnchorX - (anchorScreen.x - vpCenter.x) / clamped,
                            y: worldAnchorY - (anchorScreen.y - vpCenter.y) / clamped
                        )
                    }
                    .onEnded { _ in
                        pinchStartScale = nil
                        pinchStartCameraCenter = nil
                        pinchAnchorLocation = nil
                    }
            )
            .overlay(alignment: .bottomLeading) {
                zoomControlBar
                    .padding(.leading, 18)
                    .padding(.bottom, 18)
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("techtree.climbingCanvas")
            .accessibilityChildren {
                ForEach(renderCache.headerPills, id: \.header.id) { item in
                    Button(item.header.title) {
                        focusCameraSmoothly(on: item.header.focusPoint, targetZoom: max(0.68, min(1.0, zoomScale)))
                        onFocusTree?(item.header)
                    }
                    .accessibilityIdentifier("techtree.treeHeader.\(item.header.id)")
                }
                ForEach(renderCache.nodes.prefix(36), id: \.id) { item in
                    Button(item.title) {
                        onSelectNode(item.id)
                    }
                    .accessibilityIdentifier("techtree.node.\(item.id)")
                }
                if renderCache.promotionGateRect != nil {
                    Button("晋升研究方向专精") {
                        onTapPromotionGate()
                    }
                    .accessibilityIdentifier("techtree.promotionGate")
                }
                if renderCache.foundationRect != nil {
                    Button("已修基础学段") {
                        onToggleFoundationCollapse()
                    }
                    .accessibilityIdentifier("techtree.foundationPlinth")
                }
            }
        }
        .onGeometryChange(for: CGSize.self) { proxy in
            proxy.size
        } action: { newSize in
            if newSize.width > 10 && newSize.height > 10 {
                viewportSize = newSize
            }
        }
        .onAppear {
            rebuildRenderCache()
            cameraWorldCenter = snapshot.suggestedFocusPoint
            zoomScale = initialFitScale(for: viewportSize)
        }
        .onChange(of: cacheInvalidationToken) { _, _ in
            rebuildRenderCache()
        }
        .onChange(of: focusToken) { _, _ in
            focusCameraSmoothly(on: focusTargetPoint, targetZoom: max(0.70, min(1.05, zoomScale)))
        }
    }

    // MARK: - Zoom Strip

    @ViewBuilder
    private var zoomControlBar: some View {
        HStack(spacing: 6) {
            Button {
                let target = max(0.24, zoomScale * 0.78)
                withAnimation(YuewenMotion.snappyTap) { zoomScale = target }
            } label: {
                Image(systemName: "minus")
                    .font(.system(size: 11, weight: .bold))
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("techtree.zoom.out")

            Text("\(Int((zoomScale * 100).rounded()))%")
                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                .frame(minWidth: 38)

            Button {
                let target = min(2.15, zoomScale * 1.25)
                withAnimation(YuewenMotion.snappyTap) { zoomScale = target }
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 11, weight: .bold))
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("techtree.zoom.in")

            Divider().frame(height: 16).opacity(0.35)

            Button {
                focusCameraSmoothly(on: snapshot.suggestedFocusPoint, targetZoom: initialFitScale(for: viewportSize))
            } label: {
                Image(systemName: "scope")
                    .font(.system(size: 11.5, weight: .semibold))
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("回到主树前沿")
            .accessibilityIdentifier("techtree.zoom.fit")
        }
        .foregroundStyle(atelierPalette.headerTextPrimary)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            ArchitecturalChamferShape(uniform: 6)
                .fill(atelierPalette.panelFill)
                .overlay(ArchitecturalChamferShape(uniform: 6).strokeBorder(atelierPalette.panelBorder, lineWidth: 1.0))
        )
    }

    // MARK: - Single-Canvas Drawing Pipeline (AABB Culled)

    private func drawScene(in context: inout GraphicsContext, size: CGSize) {
        let vpCenter = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
        let safeScale = max(0.20, zoomScale)
        let halfW = (size.width * 0.5) / safeScale + 160
        let halfH = (size.height * 0.5) / safeScale + 160
        let visibleWorld = CGRect(
            x: cameraWorldCenter.x - halfW,
            y: cameraWorldCenter.y - halfH,
            width: halfW * 2,
            height: halfH * 2
        )

        context.translateBy(
            x: vpCenter.x - cameraWorldCenter.x * safeScale,
            y: vpCenter.y - cameraWorldCenter.y * safeScale
        )
        context.scaleBy(x: safeScale, y: safeScale)

        // 1. Copperplate Drafting Rules / Astrolabe Concentric Rings
        if snapshot.displayMode == .concentricRing {
            drawConcentricAstrolabeGuides(in: &context, visibleWorld: visibleWorld)
        } else {
            drawVerticalDraftingGuides(in: &context, visibleWorld: visibleWorld)
        }

        // 2. Tree Structural Enclosures (Gilded Dual-Bevel Primary vs Classic Companion Frame)
        drawTreeEnclosuresAndHeaders(in: &context, visibleWorld: visibleWorld)

        // 3. Promotion Gate & Collapsed Foundation Plinth
        drawSpecialAnchors(in: &context, visibleWorld: visibleWorld)

        // 4. Directed Edges (Intra-tree smooth vs Cross-tree dashed copper arc)
        for edge in renderCache.edges where edge.bounds.intersects(visibleWorld) {
            if edge.isHighlighted {
                context.stroke(
                    edge.path,
                    with: .color(atelierPalette.edgeActiveColor),
                    style: StrokeStyle(lineWidth: 2.3, lineCap: .round, lineJoin: .round)
                )
            } else if edge.isCrossTree {
                context.stroke(
                    edge.path,
                    with: .color(atelierPalette.edgeCrossTreeColor),
                    style: StrokeStyle(lineWidth: 1.35, lineCap: .round, dash: [6, 4])
                )
            } else {
                context.stroke(
                    edge.path,
                    with: .color(atelierPalette.edgeIntraColor),
                    style: StrokeStyle(lineWidth: 1.2, lineCap: .round)
                )
            }
        }

        // 5. Nodes (A3 Engraving Contrast: solid gilded/vermilion for mastered & in-progress; thin crisp legible wireframe for others)
        let showMetadata = safeScale >= 0.48
        for item in renderCache.nodes where item.frame.intersects(visibleWorld) {
            drawNodeCard(item, showMetadata: showMetadata, in: &context)
        }
    }

    private func drawVerticalDraftingGuides(in context: inout GraphicsContext, visibleWorld: CGRect) {
        // Horizontal architectural drafting rules matching bands
        for band in snapshot.bands where band.frame.intersects(visibleWorld) {
            let yTop = band.frame.minY
            var line = Path()
            line.move(to: CGPoint(x: max(band.frame.minX, visibleWorld.minX), y: yTop))
            line.addLine(to: CGPoint(x: min(band.frame.maxX, visibleWorld.maxX), y: yTop))
            context.stroke(
                line,
                with: .color(atelierPalette.draftingRuleLine),
                style: StrokeStyle(lineWidth: 0.75, dash: [4, 5])
            )
            if yTop >= visibleWorld.minY - 30 && yTop <= visibleWorld.maxY + 30 {
                let tagText = Text(band.title)
                    .font(.system(size: 10, weight: .semibold, design: .serif))
                    .foregroundColor(atelierPalette.headerTextSecondary.opacity(0.65))
                context.draw(tagText, at: CGPoint(x: band.frame.minX + 6, y: yTop + 10), anchor: .leading)
            }
        }
    }

    private func drawConcentricAstrolabeGuides(in context: inout GraphicsContext, visibleWorld: CGRect) {
        let c = snapshot.concentricCenter
        for ring in snapshot.concentricRings {
            let box = CGRect(x: c.x - ring.radius, y: c.y - ring.radius, width: ring.radius * 2, height: ring.radius * 2)
            guard box.intersects(visibleWorld) else { continue }
            var circle = Path()
            circle.addEllipse(in: box)
            if ring.isFrontierHorizon {
                context.stroke(
                    circle,
                    with: .color(atelierPalette.frontierHorizonStroke),
                    style: StrokeStyle(lineWidth: 1.6, dash: [8, 5])
                )
            } else {
                context.stroke(
                    circle,
                    with: .color(atelierPalette.concentricRingLine),
                    style: StrokeStyle(lineWidth: 0.9, dash: [3, 4])
                )
            }
            // Radial ring label at top-right -π/4 ray
            let lblPos = CGPoint(
                x: c.x + (ring.radius + 8) * CGFloat(cos(-Double.pi * 0.25)),
                y: c.y + (ring.radius + 8) * CGFloat(sin(-Double.pi * 0.25))
            )
            if visibleWorld.contains(lblPos) {
                let lbl = Text(ring.title)
                    .font(.system(size: 10, weight: .semibold, design: .serif))
                    .foregroundColor(ring.isFrontierHorizon ? atelierPalette.frontierHorizonStroke : atelierPalette.headerTextSecondary.opacity(0.75))
                context.draw(lbl, at: lblPos, anchor: .leading)
            }
        }

        // Draw Sector Boundaries & Primary Golden Sector Double Arc
        for item in renderCache.headerPills {
            let h = item.header
            let isPrimary = h.role == .primaryMajor
            let rIn = h.innerRadius
            let rOut = h.outerRadius

            var wedge = Path()
            wedge.addArc(center: c, radius: rOut, startAngle: .radians(h.startAngle), endAngle: .radians(h.endAngle), clockwise: false)
            wedge.addArc(center: c, radius: rIn, startAngle: .radians(h.endAngle), endAngle: .radians(h.startAngle), clockwise: true)
            wedge.closeSubpath()
            if wedge.boundingRect.intersects(visibleWorld) {
                context.fill(wedge, with: .color(isPrimary ? atelierPalette.primaryFrameFill : atelierPalette.companionFrameFill))
                context.stroke(
                    wedge,
                    with: .color(isPrimary ? atelierPalette.primaryFrameOuterGold : atelierPalette.companionFrameStroke),
                    style: StrokeStyle(lineWidth: isPrimary ? 1.5 : 0.85)
                )
                if isPrimary {
                    var innerSector = Path()
                    innerSector.addArc(center: c, radius: max(40, rOut - 6), startAngle: .radians(h.startAngle + 0.012), endAngle: .radians(h.endAngle - 0.012), clockwise: false)
                    innerSector.addArc(center: c, radius: rIn + 6, startAngle: .radians(h.endAngle - 0.012), endAngle: .radians(h.startAngle + 0.012), clockwise: true)
                    innerSector.closeSubpath()
                    context.stroke(innerSector, with: .color(atelierPalette.primaryFrameInnerGold), lineWidth: 0.75)
                }
            }
        }
    }

    private func drawTreeEnclosuresAndHeaders(in context: inout GraphicsContext, visibleWorld: CGRect) {
        if snapshot.displayMode == .verticalLadder {
            for item in renderCache.headerPills {
                let h = item.header
                let isPrimary = h.role == .primaryMajor
                if h.frame.intersects(visibleWorld) {
                    let outer = Self.chamferPath(in: h.frame, tl: 2, tr: isPrimary ? 14 : 8, br: 2, bl: isPrimary ? 10 : 6)
                    context.fill(outer, with: .color(isPrimary ? atelierPalette.primaryFrameFill : atelierPalette.companionFrameFill))
                    context.stroke(
                        outer,
                        with: .color(isPrimary ? atelierPalette.primaryFrameOuterGold : atelierPalette.companionFrameStroke),
                        lineWidth: isPrimary ? 1.5 : 0.85
                    )
                    if isPrimary {
                        let innerRect = h.frame.insetBy(dx: 5.5, dy: 5.5)
                        let inner = Self.chamferPath(in: innerRect, tl: 1, tr: 10, br: 1, bl: 7)
                        context.stroke(inner, with: .color(atelierPalette.primaryFrameInnerGold), lineWidth: 0.75)
                    }
                }
            }
        }

        // Draw crisp interactive Tree Header Pills in both vertical & concentric modes
        for item in renderCache.headerPills where item.pillRect.intersects(visibleWorld) {
            let h = item.header
            let isPrimary = h.role == .primaryMajor
            let pillShape = Self.chamferPath(in: item.pillRect, tl: 1.5, tr: 8, br: 1.5, bl: 5)
            context.fill(
                pillShape,
                with: .color(isPrimary ? atelierPalette.masteredFill.opacity(0.92) : atelierPalette.panelFill)
            )
            context.stroke(
                pillShape,
                with: .color(isPrimary ? atelierPalette.primaryFrameOuterGold : atelierPalette.companionFrameStroke),
                lineWidth: isPrimary ? 1.35 : 0.9
            )

            let badge = Text("\(h.subtitle) · \(h.masteredCount)/\(h.totalCount)")
                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                .foregroundColor(isPrimary ? atelierPalette.masteredTextSecondary : atelierPalette.headerTextSecondary)
            context.draw(badge, at: CGPoint(x: item.pillRect.midX, y: item.pillRect.minY + 12), anchor: .center)

            let title = Text(h.title)
                .font(.system(size: 13, weight: .bold, design: .serif))
                .foregroundColor(isPrimary ? atelierPalette.masteredTextPrimary : atelierPalette.headerTextPrimary)
            context.draw(title, at: CGPoint(x: item.pillRect.midX, y: item.pillRect.minY + 29), anchor: .center)
        }
    }

    private func drawSpecialAnchors(in context: inout GraphicsContext, visibleWorld: CGRect) {
        if let fRect = renderCache.foundationRect, fRect.intersects(visibleWorld) {
            let p = Self.chamferPath(in: fRect, tl: 2, tr: 8, br: 2, bl: 6)
            context.fill(p, with: .color(atelierPalette.panelFill))
            context.stroke(p, with: .color(atelierPalette.primaryFrameInnerGold), lineWidth: 1.0)
            let count = projection.collapsedFoundationNodeIDs.count
            let t = Text("已归档 K-12 基石 (\(count) 门) · 点此展开")
                .font(.system(size: 11.5, weight: .semibold, design: .serif))
                .foregroundColor(atelierPalette.headerTextPrimary)
            context.draw(t, at: CGPoint(x: fRect.midX, y: fRect.midY), anchor: .center)
        }

        if let gRect = renderCache.promotionGateRect, gRect.intersects(visibleWorld) {
            let p = Self.chamferPath(in: gRect, tl: 2, tr: 10, br: 2, bl: 7)
            let unlocked = projection.canUnlockAnySpecialization
            context.fill(p, with: .color(unlocked ? atelierPalette.inProgressFill.opacity(0.92) : atelierPalette.panelFill))
            context.stroke(
                p,
                with: .color(unlocked ? atelierPalette.primaryFrameOuterGold : atelierPalette.availableWireBorder),
                style: StrokeStyle(lineWidth: 1.35, dash: unlocked ? [] : [5, 4])
            )
            let label = unlocked ? "晋升研究专精 · 点击展开分支" : "晋升门 · 修毕本科 80% 开启研究方向"
            let t = Text(label)
                .font(.system(size: 12, weight: .bold, design: .serif))
                .foregroundColor(unlocked ? atelierPalette.inProgressTextPrimary : atelierPalette.headerTextPrimary)
            context.draw(t, at: CGPoint(x: gRect.midX, y: gRect.midY), anchor: .center)
        }
    }

    private func drawNodeCard(_ item: TechTreeCanvasRenderCache.CachedNode, showMetadata: Bool, in context: inout GraphicsContext) {
        let isSelected = (selectedNodeID == item.id)

        // Strict A3 Engraving Contrast
        let fill: Color
        let borderColor: Color
        let borderWidth: CGFloat
        let borderDash: [CGFloat]
        let primaryTextColor: Color
        let secondaryTextColor: Color

        switch item.status {
        case .mastered:
            fill = atelierPalette.masteredFill
            borderColor = atelierPalette.masteredBorder
            borderWidth = item.isPrimaryTree ? 1.55 : 1.15
            borderDash = []
            primaryTextColor = atelierPalette.masteredTextPrimary
            secondaryTextColor = atelierPalette.masteredTextSecondary
        case .inProgress:
            fill = atelierPalette.inProgressFill
            borderColor = atelierPalette.inProgressBorder
            borderWidth = item.isPrimaryTree ? 1.6 : 1.2
            borderDash = []
            primaryTextColor = atelierPalette.inProgressTextPrimary
            secondaryTextColor = atelierPalette.inProgressTextSecondary
        case .available:
            fill = atelierPalette.availableWireFill
            borderColor = atelierPalette.availableWireBorder
            borderWidth = 1.05
            borderDash = []
            primaryTextColor = atelierPalette.wireTextPrimary
            secondaryTextColor = atelierPalette.wireTextSecondary
        case .locked:
            fill = atelierPalette.lockedWireFill
            borderColor = atelierPalette.lockedWireBorder
            borderWidth = 0.75
            borderDash = [3.5, 3]
            primaryTextColor = atelierPalette.wireTextPrimary.opacity(0.88)
            secondaryTextColor = atelierPalette.wireTextSecondary.opacity(0.86)
        }

        context.fill(item.chamferPath, with: .color(fill))
        context.stroke(
            item.chamferPath,
            with: .color(borderColor),
            style: StrokeStyle(lineWidth: borderWidth, dash: borderDash)
        )

        if item.status == .mastered && item.isPrimaryTree {
            let inner = Self.chamferPath(in: item.frame.insetBy(dx: 3.2, dy: 3.2), tl: 1, tr: 6, br: 1, bl: 3.5)
            context.stroke(inner, with: .color(borderColor.opacity(0.45)), lineWidth: 0.6)
        }

        if isSelected {
            let reticle = Self.chamferPath(in: item.frame.insetBy(dx: -4.5, dy: -4.5), tl: 2, tr: 11, br: 2, bl: 7)
            context.stroke(reticle, with: .color(atelierPalette.primaryFrameOuterGold), lineWidth: 2.1)
        }

        // Corner Engraving Seal for Mastered / Apex Frontier
        if item.status == .mastered {
            let seal = Text("✓")
                .font(.system(size: 10.5, weight: .black, design: .rounded))
                .foregroundColor(atelierPalette.masteredTextSecondary)
            context.draw(seal, at: CGPoint(x: item.frame.maxX - 12, y: item.frame.minY + 12), anchor: .center)
        } else if item.isHorizonApex {
            let star = Text("✦")
                .font(.system(size: 10, weight: .bold))
                .foregroundColor(atelierPalette.frontierHorizonStroke)
            context.draw(star, at: CGPoint(x: item.frame.maxX - 12, y: item.frame.minY + 12), anchor: .center)
        }

        // Crisp high-legibility title & metadata (no blur under any state)
        if showMetadata {
            let metaText = Text(item.metaLine)
                .font(.system(size: 9.2, weight: .semibold, design: .monospaced))
                .foregroundColor(secondaryTextColor)
                .lineLimit(1)
            context.draw(
                metaText,
                at: CGPoint(x: item.frame.minX + 10, y: item.frame.minY + 7),
                anchor: .topLeading
            )

            let titleText = Text(item.title)
                .font(.system(size: item.isPrimaryTree ? 12.2 : 11.5, weight: .semibold, design: .serif))
                .foregroundColor(primaryTextColor)
                .lineLimit(2)
            context.draw(
                titleText,
                in: CGRect(x: item.frame.minX + 10, y: item.frame.minY + 23, width: item.frame.width - 20, height: item.frame.height - 30)
            )

            if item.status == .inProgress, item.unitsTotal > 0 {
                let ratio = CGFloat(max(0.08, Double(item.unitsDone) / Double(item.unitsTotal)))
                let barY = item.frame.maxY - 5
                let barW = (item.frame.width - 20) * ratio
                var progBar = Path()
                progBar.addRoundedRect(in: CGRect(x: item.frame.minX + 10, y: barY, width: barW, height: 2.4), cornerSize: CGSize(width: 1, height: 1))
                context.fill(progBar, with: .color(atelierPalette.inProgressBorder))
            }
        } else {
            let titleText = Text(item.title)
                .font(.system(size: 13.5, weight: .bold, design: .serif))
                .foregroundColor(primaryTextColor)
                .lineLimit(2)
            context.draw(
                titleText,
                in: item.frame.insetBy(dx: 8, dy: 8)
            )
        }
    }

    // MARK: - Helpers & Hit Testing

    fileprivate static func chamferPath(
        in rect: CGRect,
        tl: CGFloat,
        tr: CGFloat,
        br: CGFloat,
        bl: CGFloat
    ) -> Path {
        var path = Path()
        let maxCut = min(rect.width, rect.height) * 0.42
        let ctl = min(tl, maxCut)
        let ctr = min(tr, maxCut)
        let cbr = min(br, maxCut)
        let cbl = min(bl, maxCut)

        path.move(to: CGPoint(x: rect.minX + ctl, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - ctr, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + ctr))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - cbr))
        path.addLine(to: CGPoint(x: rect.maxX - cbr, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX + cbl, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - cbl))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + ctl))
        path.closeSubpath()
        return path
    }

    private func rebuildRenderCache() {
        renderCache = TechTreeCanvasRenderCache.build(
            graph: graph,
            snapshot: snapshot,
            progress: progress,
            selectedNodeID: selectedNodeID
        )
    }

    private func screenToWorld(_ pt: CGPoint) -> CGPoint {
        let vpCenter = CGPoint(x: viewportSize.width * 0.5, y: viewportSize.height * 0.5)
        let safeScale = max(0.20, zoomScale)
        return CGPoint(
            x: cameraWorldCenter.x + (pt.x - vpCenter.x) / safeScale,
            y: cameraWorldCenter.y + (pt.y - vpCenter.y) / safeScale
        )
    }

    private func handleTap(at screenPoint: CGPoint) {
        let worldPt = screenToWorld(screenPoint)

        // 1. Check Node cards first (reverse order prioritizes top-drawn / primary)
        for item in renderCache.nodes.reversed() {
            if item.frame.insetBy(dx: -6, dy: -6).contains(worldPt) {
                onSelectNode(item.id)
                return
            }
        }

        // 2. Check Companion/Primary Tree Headers -> focus camera cleanly WITHOUT switching primary major (A2)
        for pill in renderCache.headerPills {
            if pill.pillRect.insetBy(dx: -6, dy: -6).contains(worldPt) {
                focusCameraSmoothly(on: pill.header.focusPoint, targetZoom: max(0.68, min(1.0, zoomScale)))
                onFocusTree?(pill.header)
                return
            }
        }

        // 3. Check Promotion Gate & Foundation Plinth
        if let gRect = renderCache.promotionGateRect, gRect.insetBy(dx: -6, dy: -6).contains(worldPt) {
            onTapPromotionGate()
            return
        }
        if let fRect = renderCache.foundationRect, fRect.insetBy(dx: -6, dy: -6).contains(worldPt) {
            onToggleFoundationCollapse()
            return
        }

        onTapEmpty()
    }

    private func focusCameraSmoothly(on worldPoint: CGPoint, targetZoom: CGFloat) {
        withAnimation(YuewenMotion.fluidDetent) {
            cameraWorldCenter = worldPoint
            zoomScale = max(0.24, min(2.15, targetZoom))
        }
    }

    private func initialFitScale(for size: CGSize) -> CGFloat {
        let cW = max(1, snapshot.canvasSize.width)
        let cH = max(1, snapshot.canvasSize.height)
        let fitW = (size.width * 0.90) / cW
        let fitH = (size.height * 0.86) / cH
        return max(0.45, min(0.96, min(fitW, fitH)))
    }
}
