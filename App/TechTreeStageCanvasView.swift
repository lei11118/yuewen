import SwiftUI

/// 跃文 v5 · 精装学籍风「纵向攀登」量化技能树画布（彻底取消星云，纯自底向上阶梯爬塔 + 三态棱角卡片 + S 型贝塞尔连线）
public struct TechTreeStageCanvasView: View {
    public let graph: TechTreeGraph
    public let projection: TechTreeVisibilityProjection
    public let snapshot: TechTreeSkillTreeSnapshot
    public let progress: TechTreeProgressState
    public let selectedNodeID: String?
    public let focusToken: Int
    public let focusTargetPoint: CGPoint?
    public let onSelectNode: (String) -> Void
    public let onTapEmpty: () -> Void
    public let onToggleFoundationCollapse: () -> Void
    public let onTapPromotionGate: () -> Void

    @State private var zoomScale: CGFloat = 0.92
    @State private var panOffset: CGSize = .zero
    @State private var dragStartOffset: CGSize = .zero
    @State private var pinchBaseScale: CGFloat = 0.92
    @State private var isDragging: Bool = false
    @State private var isPinching: Bool = false
    @State private var didInitialFocus: Bool = false
    @State private var viewportSize: CGSize = CGSize(width: 1024, height: 680)

    public init(
        graph: TechTreeGraph,
        projection: TechTreeVisibilityProjection,
        snapshot: TechTreeSkillTreeSnapshot,
        progress: TechTreeProgressState,
        selectedNodeID: String?,
        focusToken: Int,
        focusTargetPoint: CGPoint?,
        onSelectNode: @escaping (String) -> Void,
        onTapEmpty: @escaping () -> Void,
        onToggleFoundationCollapse: @escaping () -> Void,
        onTapPromotionGate: @escaping () -> Void
    ) {
        self.graph = graph
        self.projection = projection
        self.snapshot = snapshot
        self.progress = progress
        self.selectedNodeID = selectedNodeID
        self.focusToken = focusToken
        self.focusTargetPoint = focusTargetPoint
        self.onSelectNode = onSelectNode
        self.onTapEmpty = onTapEmpty
        self.onToggleFoundationCollapse = onToggleFoundationCollapse
        self.onTapPromotionGate = onTapPromotionGate
    }

    private var highlightChainIDs: Set<String> {
        guard let selectedNodeID else { return [] }
        var ids = Set([selectedNodeID])
        ids.formUnion(graph.ancestors(of: selectedNodeID).filter { projection.visibleNodeIDs.contains($0) })
        ids.formUnion(graph.descendants(of: selectedNodeID).filter { projection.visibleNodeIDs.contains($0) })
        return ids
    }

    public var body: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack(alignment: .bottomLeading) {
                YuewenTheme.PaperLedger.paperBase
                    .ignoresSafeArea()

                // 底层建筑坐标网格纸底纹
                draftingGridBackground(size: size)

                // 可平移缩放技能树世界舞台
                worldStageView
                    .frame(width: snapshot.canvasSize.width, height: snapshot.canvasSize.height)
                    .scaleEffect(zoomScale, anchor: .topLeading)
                    .offset(panOffset)
                    .frame(width: size.width, height: size.height, alignment: .topLeading)
                    .clipped()
                    .contentShape(Rectangle())
                    .simultaneousGesture(dragGesture)
                    .simultaneousGesture(pinchGesture)

                // 左下角轻量缩放标尺控制条
                zoomToolbar(viewportSize: size)
                    .padding(16)
            }
            .onAppear {
                viewportSize = size
                if !didInitialFocus {
                    didInitialFocus = true
                    centerCamera(on: snapshot.suggestedFocusPoint, in: size, animated: false)
                }
            }
            .onChange(of: geo.size) { _, newSize in
                viewportSize = newSize
            }
            .onChange(of: focusToken) { _, _ in
                let target = focusTargetPoint ?? snapshot.suggestedFocusPoint
                centerCamera(on: target, in: viewportSize, animated: true)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("techtree.climbingCanvas")
    }

    @ViewBuilder
    private var worldStageView: some View {
        ZStack(alignment: .topLeading) {
            // 0. 空白画布点击消隐层（置于所有节点按钮下方，避免与节点点击冲突）
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture {
                    onTapEmpty()
                }

            // 1. 阶梯分区背景横幅
            ForEach(snapshot.bands) { band in
                bandBackgroundPlate(band)
            }

            // 2. 平滑 S 型有向贝塞尔依赖边
            Canvas { context, _ in
                drawEdges(in: &context)
            }
            .allowsHitTesting(false)

            // 3. 底部可折叠已修基础归档基石
            if let plinth = snapshot.foundationPlinthCenter {
                foundationPlinthButton
                    .position(plinth)
            } else if projection.hasHigherSelection
                && projection.collapsedFoundationNodeIDs.isEmpty
                && !progress.learnerProfile.collapseMasteredFoundation
                && projection.visibleNodes.contains(where: { progress.masteredNodeIDs.contains($0.id) && projection.roleByNodeID[$0.id] == .foundationMastered }) {
                foundationCollapseHintBar
                    .position(x: snapshot.canvasSize.width * 0.5, y: snapshot.canvasSize.height - 46)
            }

            // 4. 顶部「晋升专精 · 选择研究方向」大门卡
            if let gateCenter = snapshot.promotionGateCenter, let primary = projection.primaryMajorProgression {
                promotionGateCard(progression: primary)
                    .position(gateCenter)
            }

            // 5. 所有可见三态技能卡片（支持点击选择、XCUITest 直达）
            ForEach(snapshot.nodePlacements) { placement in
                nodeCardView(placement)
                    .position(placement.center)
            }
        }
    }

    private func draftingGridBackground(size: CGSize) -> some View {
        Canvas { ctx, canvasSize in
            let step: CGFloat = 32
            let offsetX = (panOffset.width.truncatingRemainder(dividingBy: step) + step).truncatingRemainder(dividingBy: step)
            let offsetY = (panOffset.height.truncatingRemainder(dividingBy: step) + step).truncatingRemainder(dividingBy: step)
            var path = Path()
            var x = offsetX
            while x < canvasSize.width {
                path.move(to: CGPoint(x: x, y: 0))
                path.addLine(to: CGPoint(x: x, y: canvasSize.height))
                x += step
            }
            var y = offsetY
            while y < canvasSize.height {
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: canvasSize.width, y: y))
                y += step
            }
            ctx.stroke(path, with: .color(YuewenTheme.PaperLedger.inkPrimary.opacity(0.045)), lineWidth: 0.7)
        }
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private func bandBackgroundPlate(_ band: TechTreeSkillBand) -> some View {
        let isPromo = band.kind == .promotionGate
        let isSpec = band.kind == .specialization
        let fillColor: Color = isPromo
            ? YuewenTheme.PaperLedger.spineOrangeBand.opacity(0.08)
            : (isSpec ? YuewenTheme.PaperLedger.spineLeather.opacity(0.045) : YuewenTheme.PaperLedger.paperUnderSheet.opacity(0.28))

        ZStack(alignment: .topLeading) {
            ArchitecturalChamferShape(uniform: 6)
                .fill(fillColor)
                .overlay(
                    ArchitecturalChamferShape(uniform: 6)
                        .strokeBorder(
                            isPromo ? YuewenTheme.PaperLedger.spineOrangeBand.opacity(0.32) : YuewenTheme.PaperLedger.ruledInkLine,
                            style: StrokeStyle(lineWidth: 0.85, dash: isPromo ? [6, 4] : [])
                        )
                )

            HStack(spacing: 6) {
                Rectangle()
                    .fill(isSpec ? YuewenTheme.PaperLedger.spineOrangeBand : YuewenTheme.PaperLedger.spineLeather.opacity(0.55))
                    .frame(width: 3, height: 14)
                VStack(alignment: .leading, spacing: 1) {
                    Text(band.title)
                        .font(YuewenFonts.humanistUI(size: 11, weight: .bold))
                        .foregroundStyle(YuewenTheme.PaperLedger.inkSecondary)
                    Text(band.subtitle)
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(YuewenTheme.PaperLedger.inkSecondary.opacity(0.68))
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)
        }
        .frame(width: band.frame.width, height: band.frame.height)
        .position(x: band.frame.midX, y: band.frame.midY)
        .allowsHitTesting(false)
    }

    private func drawEdges(in context: inout GraphicsContext) {
        let masteredSet = progress.masteredNodeIDs
        let statusCache = Dictionary(uniqueKeysWithValues: snapshot.nodePlacements.map {
            ($0.node.id, graph.unlockState(for: $0.node.id, masteredIDs: masteredSet, inProgressIDs: progress.inProgressNodeIDs))
        })
        let activeHighlight = selectedNodeID != nil

        for edge in snapshot.edgePlacements {
            var path = Path()
            path.move(to: edge.fromPoint)
            path.addCurve(to: edge.toPoint, control1: edge.control1, control2: edge.control2)

            let fromMastered = masteredSet.contains(edge.fromID)
            let toStatus = statusCache[edge.toID] ?? .locked
            let isOnSelectedChain = highlightChainIDs.contains(edge.fromID) && highlightChainIDs.contains(edge.toID)

            if isOnSelectedChain {
                context.stroke(
                    path,
                    with: .color(YuewenTheme.PaperLedger.marginOrangeRule),
                    style: StrokeStyle(lineWidth: 2.8, lineCap: .round)
                )
            } else if fromMastered && toStatus == .mastered {
                context.stroke(
                    path,
                    with: .color(Color(red: 0.784, green: 0.608, blue: 0.329).opacity(activeHighlight ? 0.35 : 0.85)),
                    style: StrokeStyle(lineWidth: 2.1, lineCap: .round)
                )
            } else if fromMastered && (toStatus == .available || toStatus == .inProgress) {
                context.stroke(
                    path,
                    with: .color(YuewenTheme.PaperLedger.spineLeather.opacity(activeHighlight ? 0.32 : 0.78)),
                    style: StrokeStyle(lineWidth: 1.9, lineCap: .round)
                )
            } else {
                context.stroke(
                    path,
                    with: .color(YuewenTheme.PaperLedger.inkSecondary.opacity(activeHighlight ? 0.14 : 0.34)),
                    style: StrokeStyle(lineWidth: 1.25, lineCap: .round, dash: [5, 4])
                )
            }
        }
    }

    @ViewBuilder
    private func nodeCardView(_ placement: TechTreeSkillNodePlacement) -> some View {
        let node = placement.node
        let status = graph.unlockState(
            for: node.id,
            masteredIDs: progress.masteredNodeIDs,
            inProgressIDs: progress.inProgressNodeIDs
        )
        let units = node.resolvedKnowledgeUnits(includingCustom: progress.customUnitsByNode)
        let doneCount = status == .mastered ? units.count : progress.completedUnitIDs(for: node).count
        let totalUnits = max(1, units.count)
        let ratio = min(1.0, Double(doneCount) / Double(totalUnits))
        let isSelected = selectedNodeID == node.id

        let cardShape = ArchitecturalChamferShape(topLeading: 1, topTrailing: 8, bottomTrailing: 1, bottomLeading: 5)
        let bgColor: Color = {
            switch status {
            case .mastered:
                return YuewenTheme.PaperLedger.spineLeather
            case .available, .inProgress:
                return Color(red: 1.0, green: 0.992, blue: 0.972)
            case .locked:
                return YuewenTheme.PaperLedger.paperUnderSheet.opacity(0.68)
            }
        }()
        let borderColor: Color = {
            if isSelected { return YuewenTheme.PaperLedger.marginOrangeRule }
            switch status {
            case .mastered: return Color(red: 0.831, green: 0.639, blue: 0.349)
            case .inProgress: return YuewenTheme.PaperLedger.marginOrangeRule
            case .available: return YuewenTheme.PaperLedger.spineOrangeBand
            case .locked: return YuewenTheme.PaperLedger.inkSecondary.opacity(0.36)
            }
        }()
        let titleColor: Color = status == .mastered
            ? YuewenTheme.PaperLedger.paperBase
            : (status == .locked ? YuewenTheme.PaperLedger.inkSecondary : YuewenTheme.PaperLedger.inkPrimary)

        let unmasteredPrereqCount = node.prerequisiteIDs.filter { !progress.masteredNodeIDs.contains($0) }.count

        Button {
            onSelectNode(node.id)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    if let bridgeDom = placement.bridgeSourceDomain {
                        Text("先修·\(bridgeDom.shortTitle)")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(status == .mastered ? YuewenTheme.PaperLedger.spineLeather : Color.white)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(Color(red: 0.25, green: 0.36, blue: 0.56)))
                    } else if node.isDirectionApex {
                        Label("终点", systemImage: "crown.fill")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(YuewenTheme.PaperLedger.spineOrangeBand)
                    } else {
                        Text(node.stage.shortTitle)
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(status == .mastered ? YuewenTheme.PaperLedger.spineOrangeBand : YuewenTheme.PaperLedger.inkSecondary.opacity(0.85))
                    }

                    Spacer(minLength: 2)

                    switch status {
                    case .mastered:
                        Image(systemName: "checkmark.seal.fill")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Color(red: 0.89, green: 0.72, blue: 0.42))
                    case .inProgress:
                        Text("研习中")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(YuewenTheme.PaperLedger.marginOrangeRule)
                    case .available:
                        Text("可开启")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(YuewenTheme.PaperLedger.spineLeather)
                    case .locked:
                        Text("差\(unmasteredPrereqCount)前置")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(YuewenTheme.PaperLedger.inkSecondary.opacity(0.75))
                    }
                }

                Text(node.title)
                    .font(YuewenFonts.humanistUI(size: 11.5, weight: .bold))
                    .foregroundStyle(titleColor)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Spacer(minLength: 0)

                // 底部知识点进度微条
                HStack(spacing: 6) {
                    GeometryReader { barGeo in
                        ZStack(alignment: .leading) {
                            Rectangle()
                                .fill(status == .mastered ? Color.white.opacity(0.18) : YuewenTheme.PaperLedger.inkPrimary.opacity(0.12))
                            Rectangle()
                                .fill(status == .mastered ? Color(red: 0.89, green: 0.72, blue: 0.42) : YuewenTheme.PaperLedger.spineOrangeBand)
                                .frame(width: barGeo.size.width * ratio)
                        }
                    }
                    .frame(height: 3)

                    Text("\(doneCount)/\(units.count)")
                        .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(status == .mastered ? YuewenTheme.PaperLedger.paperBase.opacity(0.8) : YuewenTheme.PaperLedger.inkSecondary)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .frame(width: placement.frame.width, height: placement.frame.height)
            .background(
                cardShape
                    .fill(bgColor)
                    .overlay(
                        cardShape.strokeBorder(
                            borderColor,
                            style: StrokeStyle(
                                lineWidth: isSelected ? 2.1 : (status == .locked ? 0.95 : 1.25),
                                dash: status == .locked ? [4, 3] : []
                            )
                        )
                    )
                    .shadow(
                        color: Color.black.opacity(status == .locked ? 0.03 : 0.09),
                        radius: isSelected ? 8 : 4,
                        y: 2
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("techtree.node.\(node.id)")
    }

    private var foundationPlinthButton: some View {
        let count = projection.collapsedFoundationNodeIDs.count
        let shape = ArchitecturalChamferShape(topLeading: 1, topTrailing: 8, bottomTrailing: 1, bottomLeading: 5)
        return Button {
            onToggleFoundationCollapse()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "books.vertical.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(YuewenTheme.PaperLedger.spineOrangeBand)
                VStack(alignment: .leading, spacing: 1) {
                    Text("已掌握归档基础 / 过往课程（共 \(count) 门）")
                        .font(YuewenFonts.humanistUI(size: 12.5, weight: .bold))
                        .foregroundStyle(YuewenTheme.PaperLedger.paperBase)
                    Text("已稳固掌握 · 点击展开完整基础阶梯图")
                        .font(YuewenFonts.humanistUI(size: 10.5, weight: .medium))
                        .foregroundStyle(YuewenTheme.PaperLedger.paperBase.opacity(0.75))
                }
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(YuewenTheme.PaperLedger.spineOrangeBand)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .background(
                shape
                    .fill(YuewenTheme.PaperLedger.spineLeather)
                    .overlay(shape.strokeBorder(YuewenTheme.PaperLedger.spineOrangeBand, lineWidth: 1.1))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("techtree.foundationToggleBtn")
    }

    private var foundationCollapseHintBar: some View {
        Button {
            onToggleFoundationCollapse()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "arrow.down.right.and.arrow.up.left")
                    .font(.system(size: 10.5, weight: .bold))
                Text("收起已掌握基础课，聚焦大学与专精前线")
                    .font(YuewenFonts.humanistUI(size: 11, weight: .semibold))
            }
            .foregroundStyle(YuewenTheme.PaperLedger.inkPrimary)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(
                ArchitecturalChamferShape(uniform: 4)
                    .fill(YuewenTheme.PaperLedger.paperUnderSheet)
                    .overlay(ArchitecturalChamferShape(uniform: 4).strokeBorder(YuewenTheme.PaperLedger.inkPrimary.opacity(0.24), lineWidth: 0.9))
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("techtree.foundationToggleBtn")
    }

    @ViewBuilder
    private func promotionGateCard(progression: TechTreeMajorProgressionSummary) -> some View {
        let unlocked = projection.canUnlockAnySpecialization
        let selectedSpecs = progress.learnerProfile.selectedSpecializationIDs.count
        let pct = Int((progression.progressRatio * 100).rounded())
        let shape = ArchitecturalChamferShape(topLeading: 2, topTrailing: 10, bottomTrailing: 2, bottomLeading: 8)

        Button {
            if unlocked {
                onTapPromotionGate()
            }
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    ArchitecturalChamferShape(uniform: 6)
                        .fill(unlocked ? YuewenTheme.PaperLedger.spineOrangeBand : YuewenTheme.PaperLedger.inkSecondary.opacity(0.25))
                        .frame(width: 40, height: 40)
                    Image(systemName: unlocked ? "crown.fill" : "lock.fill")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(unlocked ? YuewenTheme.PaperLedger.spineLeather : YuewenTheme.PaperLedger.inkSecondary)
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(unlocked ? "晋升专精 · 选择研究方向" : "专精研究方向门（尚需修习前置）")
                            .font(YuewenFonts.displaySerif(size: 14.5, bold: true))
                            .foregroundStyle(unlocked ? YuewenTheme.PaperLedger.paperBase : YuewenTheme.PaperLedger.inkPrimary)

                        if progression.isUndergraduateComplete {
                            Text("本科满贯")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(YuewenTheme.PaperLedger.paperBase)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(YuewenTheme.PaperLedger.marginOrangeRule))
                        }
                    }

                    if unlocked {
                        Text("已解锁 \(projection.availableSpecializationSpecs.count) 个研究方向（已展开 \(selectedSpecs) 个）· 点击选取专精分支")
                            .font(YuewenFonts.humanistUI(size: 11, weight: .medium))
                            .foregroundStyle(YuewenTheme.PaperLedger.paperBase.opacity(0.84))
                    } else {
                        Text("本科进度 \(progression.masteredNodes)/\(progression.totalNodes)（\(pct)%）· 再掌握 \(progression.remainingNodesToUnlockSpec) 门核心课达 80% 开启")
                            .font(YuewenFonts.humanistUI(size: 11, weight: .medium))
                            .foregroundStyle(YuewenTheme.PaperLedger.inkSecondary)
                    }
                }

                if unlocked {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(YuewenTheme.PaperLedger.spineOrangeBand)
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 11)
            .frame(minWidth: 420)
            .background(
                shape
                    .fill(unlocked ? YuewenTheme.PaperLedger.spineLeather : YuewenTheme.PaperLedger.paperUnderSheet.opacity(0.88))
                    .overlay(
                        shape.strokeBorder(
                            unlocked ? YuewenTheme.PaperLedger.spineOrangeBand : YuewenTheme.PaperLedger.inkSecondary.opacity(0.32),
                            style: StrokeStyle(lineWidth: unlocked ? 1.5 : 1.0, dash: unlocked ? [] : [5, 4])
                        )
                    )
                    .shadow(color: Color.black.opacity(unlocked ? 0.14 : 0.04), radius: 8, y: 3)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!unlocked)
        .accessibilityIdentifier("techtree.promotionGateBtn")
    }

    private func zoomToolbar(viewportSize: CGSize) -> some View {
        HStack(spacing: 6) {
            Button {
                adjustZoom(by: -0.14, in: viewportSize)
            } label: {
                Image(systemName: "minus")
                    .font(.system(size: 11, weight: .bold))
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(.plain)

            Text("\(Int((zoomScale * 100).rounded()))%")
                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                .frame(minWidth: 38)

            Button {
                adjustZoom(by: 0.14, in: viewportSize)
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 11, weight: .bold))
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(.plain)
        }
        .foregroundStyle(YuewenTheme.PaperLedger.inkPrimary)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            ArchitecturalChamferShape(uniform: 4)
                .fill(YuewenTheme.PaperLedger.paperBase.opacity(0.92))
                .overlay(ArchitecturalChamferShape(uniform: 4).strokeBorder(YuewenTheme.PaperLedger.inkPrimary.opacity(0.24), lineWidth: 0.9))
        )
    }

    // MARK: - 平滑手势与前线自动聚焦

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 5)
            .onChanged { value in
                if !isDragging {
                    isDragging = true
                    dragStartOffset = panOffset
                }
                panOffset = CGSize(
                    width: dragStartOffset.width + value.translation.width,
                    height: dragStartOffset.height + value.translation.height
                )
            }
            .onEnded { _ in
                isDragging = false
            }
    }

    private var pinchGesture: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                if !isPinching {
                    isPinching = true
                    pinchBaseScale = zoomScale
                }
                let nextScale = max(0.55, min(1.45, pinchBaseScale * value.magnification))
                zoomScale = nextScale
            }
            .onEnded { _ in
                isPinching = false
            }
    }

    private func adjustZoom(by delta: CGFloat, in size: CGSize) {
        let oldScale = zoomScale
        let newScale = max(0.55, min(1.45, oldScale + delta))
        guard abs(newScale - oldScale) > 0.001 else { return }
        let centerScreen = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
        let worldCenter = CGPoint(
            x: (centerScreen.x - panOffset.width) / oldScale,
            y: (centerScreen.y - panOffset.height) / oldScale
        )
        let targetPanX: CGFloat = centerScreen.x - worldCenter.x * newScale
        let targetPanY: CGFloat = centerScreen.y - worldCenter.y * newScale
        let nextOffset = CGSize(width: targetPanX, height: targetPanY)
        withAnimation(YuewenMotion.snappyTap) {
            zoomScale = newScale
            panOffset = nextOffset
        }
    }

    private func centerCamera(on worldPoint: CGPoint, in size: CGSize, animated: Bool) {
        let targetOffset = CGSize(
            width: size.width * 0.5 - worldPoint.x * zoomScale,
            height: size.height * 0.52 - worldPoint.y * zoomScale
        )
        if animated {
            withAnimation(YuewenMotion.fluidMorph) {
                panOffset = targetOffset
            }
        } else {
            panOffset = targetOffset
        }
    }
}
