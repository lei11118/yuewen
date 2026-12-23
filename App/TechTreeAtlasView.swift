import SwiftUI
import UniformTypeIdentifiers

/// 跃文 R4/R5 · 全行业全知识可视化学习科技树星图视图
/// - 延续「深墨绿 `#112F23` × 暖杏纸 `#FCF4E6` × 橙棕 `#E67E37`」精装书斋双色棱角美学；
/// - 后台 `TechTreeLayoutEngine` actor 异步计算 Sugiyama DAG 布局，主线程仅做 60/120fps 手势平移缩放与高亮渲染；
/// - 完全独立于文档/生词/书签系统，支持 9 大领域筛选、搜索飞跃定位、完整前置与下一步路径高亮、节点详情抽屉及 JSON/CSV/OPML/Markdown 自主导入向导。
public struct TechTreeAtlasView: View {
    @Bindable public var model: PrototypeWorkspaceModel
    public var onClose: (() -> Void)?

    @State private var layoutEngine = TechTreeLayoutEngine()
    @State private var layoutSnapshot: TechTreeLayoutSnapshot?
    @State private var isComputingLayout: Bool = false
    @State private var layoutDirection: TechTreeLayoutDirection = .concentricCloud

    @State private var domainFilter: TechTreeDomain?
    @State private var searchQuery: String = ""
    @State private var activeSearchMatchIndex: Int = 0
    @State private var selectedNodeID: String?
    @State private var isDashboardOpen: Bool = false

    @State private var panOffset: CGSize = .zero
    @GestureState private var dragDelta: CGSize = .zero
    @State private var zoomScale: CGFloat = 0.24
    @GestureState private var magnifyDelta: CGFloat = 1.0
    @State private var viewportSize: CGSize = CGSize(width: 1024, height: 768)
    @State private var didFitInitialCanvasForGraphKey: String = ""

    @State private var showImportWizard: Bool = false
    @State private var showResetConfirm: Bool = false

    @Environment(\.colorScheme) private var colorScheme

    public init(
        model: PrototypeWorkspaceModel,
        onClose: (() -> Void)? = nil
    ) {
        self.model = model
        self.onClose = onClose
    }

    private var activeGraph: TechTreeGraph {
        model.activeTechTree
    }

    private var layoutTaskKey: String {
        "\(activeGraph.id)#\(activeGraph.revision)#\(activeGraph.nodes.count)#\(layoutDirection.rawValue)"
    }

    private var trimmedSearch: String {
        searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var searchMatchedNodes: [TechTreeNode] {
        guard !trimmedSearch.isEmpty else { return [] }
        let q = trimmedSearch
        return activeGraph.nodes.filter { node in
            node.title.localizedCaseInsensitiveContains(q)
                || node.subtitle.localizedCaseInsensitiveContains(q)
                || node.summary.localizedCaseInsensitiveContains(q)
                || node.id.localizedCaseInsensitiveContains(q)
                || node.keyConcepts.contains(where: { $0.localizedCaseInsensitiveContains(q) })
        }
    }

    private var searchMatchedIDs: Set<String> {
        Set(searchMatchedNodes.map(\.id))
    }

    private var focusNodeID: String? {
        if let selectedNodeID, activeGraph.node(for: selectedNodeID) != nil {
            return selectedNodeID
        }
        if !searchMatchedNodes.isEmpty {
            let safeIdx = max(0, min(activeSearchMatchIndex, searchMatchedNodes.count - 1))
            return searchMatchedNodes[safeIdx].id
        }
        return nil
    }

    private var highlightedPathContext: (ancestors: Set<String>, descendants: Set<String>) {
        guard let focusID = focusNodeID else { return ([], []) }
        let anc = Set(activeGraph.ancestors(of: focusID))
        let desc = Set(activeGraph.descendants(of: focusID))
        return (anc, desc)
    }

    private var masteredCount: Int {
        activeGraph.nodes.filter { model.techTreeProgress.masteredNodeIDs.contains($0.id) }.count
    }

    private var inProgressCount: Int {
        activeGraph.nodes.filter { model.techTreeProgress.inProgressNodeIDs.contains($0.id) }.count
    }

    private var effectiveZoom: CGFloat {
        max(0.11, min(1.85, zoomScale * magnifyDelta))
    }

    private var completedUnitCountsByNode: [String: Int] {
        var counts: [String: Int] = [:]
        counts.reserveCapacity(activeGraph.nodes.count)
        for node in activeGraph.nodes {
            counts[node.id] = model.techTreeProgress.completedUnitIDs(for: node).count
        }
        return counts
    }

    private var effectivePan: CGSize {
        CGSize(
            width: panOffset.width + dragDelta.width,
            height: panOffset.height + dragDelta.height
        )
    }

    public var body: some View {
        let isDark = (colorScheme == .dark)
        let groundColor: Color = {
            if layoutDirection == .concentricCloud {
                return isDark ? Color(red: 0.016, green: 0.047, blue: 0.035) : Color(red: 0.031, green: 0.075, blue: 0.055)
            }
            return isDark ? YuewenAtelierTokens.deepForestGround : YuewenAtelierTokens.warmApricotPaper
        }()

        ZStack {
            groundColor.ignoresSafeArea()

            Image(uiImage: FrostedGrainTextureProvider.tileImage)
                .resizable(resizingMode: .tile)
                .opacity(layoutDirection == .concentricCloud ? 0.08 : (isDark ? 0.14 : 0.22))
                .ignoresSafeArea()
                .allowsHitTesting(false)

            VStack(spacing: 0) {
                topCommandHeader
                domainFilterRibbon
                SwissRule(axis: .horizontal, weight: 1.0, color: YuewenAtelierTokens.emeraldSpineBorder.opacity(0.55))

                GeometryReader { canvasGeo in
                    ZStack(alignment: .trailing) {
                        starMapViewport(in: canvasGeo.size)

                        if isDashboardOpen {
                            quantifiedDashboardOverlay(in: canvasGeo.size)
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                                .transition(.move(edge: .top).combined(with: .opacity))
                                .zIndex(16)
                        }

                        if let nodeID = selectedNodeID, let node = activeGraph.node(for: nodeID) {
                            nodeDetailDrawer(for: node, containerWidth: canvasGeo.size.width)
                                .transition(.move(edge: .trailing).combined(with: .opacity))
                                .zIndex(20)
                        }
                    }
                    .onAppear {
                        viewportSize = canvasGeo.size
                        fitCanvasIfNeeded(for: canvasGeo.size)
                    }
                    .onChange(of: canvasGeo.size) { _, newSize in
                        viewportSize = newSize
                        fitCanvasIfNeeded(for: newSize)
                    }
                }
            }

            if model.isShowingFrontierAscensionOverlay {
                TechTreeUnchartedFrontierOverlay(
                    metrics: model.techTreeMetrics,
                    graphTitle: activeGraph.title,
                    onClose: {
                        withAnimation(YuewenMotion.fluidMorph) {
                            model.isShowingFrontierAscensionOverlay = false
                        }
                    }
                )
                .zIndex(50)
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
        }
        .overlay(alignment: .top) {
            Rectangle()
                .fill(YuewenAtelierTokens.vermilionAmber.opacity(0.85))
                .frame(height: 2.5)
                .ignoresSafeArea(edges: .top)
                .allowsHitTesting(false)
        }
        .task(id: layoutTaskKey) {
            await computeLayoutInBackground()
        }
        .sheet(isPresented: $showImportWizard) {
            TechTreeImportWizardSheet(
                model: model,
                onImported: { importedGraph in
                    domainFilter = nil
                    selectedNodeID = importedGraph.nodes.first?.id
                    didFitInitialCanvasForGraphKey = ""
                    showImportWizard = false
                },
                onClose: { showImportWizard = false }
            )
        }
        .alert("重置当前科技树进度", isPresented: $showResetConfirm) {
            Button("确认清空", role: .destructive) {
                model.resetActiveTechTreeProgress()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将清除「\(activeGraph.title)」的已掌握、研习中、关注目标与树内笔记记录，不影响任何阅读文档或生词本。")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("techtree.atlas")
        .preferredColorScheme(layoutDirection == .concentricCloud ? .dark : nil)
    }

    // MARK: - 顶部命令栏（切换树 · 搜索定位 · 导入 · 视角控制）

    private var topCommandHeader: some View {
        let isDark = (colorScheme == .dark)
        let titleColor = isDark ? YuewenAtelierTokens.warmApricotPaper : YuewenAtelierTokens.deepAtelierEmerald
        let secondaryColor = isDark ? YuewenAtelierTokens.warmApricotMuted.opacity(0.82) : YuewenAtelierTokens.deepAtelierEmerald.opacity(0.72)
        let metrics = model.techTreeMetrics
        let pct = Int((metrics.masteryRatio * 100.0).rounded())

        return VStack(spacing: 8) {
            HStack(spacing: 10) {
                // 1. 返回 / 关闭按钮
                Button {
                    if let onClose {
                        onClose()
                    } else {
                        model.isPresentingTechTreeAtlas = false
                    }
                } label: {
                    let closeShape = YuewenAtelierTokens.chamferShape(topLeading: 1, topTrailing: 6, bottomTrailing: 1, bottomLeading: 4)
                    HStack(spacing: 5) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 11.5, weight: .bold))
                        Text("返回")
                            .font(YuewenFonts.humanistUI(size: 12, weight: .semibold))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .foregroundStyle(titleColor)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 7)
                    .background(
                        closeShape
                            .fill(isDark ? YuewenAtelierTokens.deepAtelierEmerald : YuewenAtelierTokens.warmApricotMuted.opacity(0.7))
                            .overlay(closeShape.strokeBorder(YuewenAtelierTokens.emeraldSpineBorder, lineWidth: 1.0))
                    )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("techtree.closeBtn")

                // 2. 当前科技树切换菜单 + 可量化升级指标
                Menu {
                    ForEach(model.techTreeGraphs) { graph in
                        Button {
                            selectedNodeID = nil
                            domainFilter = nil
                            didFitInitialCanvasForGraphKey = ""
                            model.selectTechTree(id: graph.id)
                        } label: {
                            HStack {
                                Text(graph.title)
                                if graph.id == model.activeTechTreeID {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }

                    Divider()
                    Section("学段资质认定（一键点亮已修阶段）") {
                        Button("我已学完 · 小学筑基 K1–K6") {
                            model.claimTextbookStageMastered(.elementary)
                        }
                        Button("我已学完 · 小学 + 初中通识") {
                            model.claimTextbookStageMastered(.middleSchool)
                        }
                        Button("我已学完 · 小学 + 初中 + 高中分科") {
                            model.claimTextbookStageMastered(.highSchool)
                        }
                    }

                    if activeGraph.id != BuiltInAllIndustryTechTree.graphID {
                        Divider()
                        Button("切回内置全教科书知识云") {
                            selectedNodeID = nil
                            domainFilter = nil
                            didFitInitialCanvasForGraphKey = ""
                            model.selectTechTree(id: BuiltInAllIndustryTechTree.graphID)
                        }
                        Button("删除当前自定义科技树", role: .destructive) {
                            let targetID = activeGraph.id
                            selectedNodeID = nil
                            domainFilter = nil
                            didFitInitialCanvasForGraphKey = ""
                            model.deleteCustomTechTree(id: targetID)
                        }
                    }

                    Divider()
                    Button("重置当前树学习进度", role: .destructive) {
                        showResetConfirm = true
                    }
                } label: {
                    HStack(spacing: 8) {
                        Rectangle()
                            .fill(YuewenAtelierTokens.vermilionAmber)
                            .frame(width: 3, height: 24)
                        VStack(alignment: .leading, spacing: 1) {
                            HStack(spacing: 5) {
                                Text(activeGraph.title)
                                    .font(YuewenFonts.displaySerif(size: 15.5, bold: true))
                                    .foregroundStyle(titleColor)
                                    .lineLimit(1)
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                            }
                            Text("Lv.\(metrics.level)《\(metrics.rankTitle)》· 知识点 \(metrics.completedKnowledgeUnits)/\(metrics.totalKnowledgeUnits) (\(pct)%) · \(metrics.earnedXP)/\(metrics.totalXP) XP")
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .foregroundStyle(metrics.isAllKnowledgeConquered ? YuewenAtelierTokens.vermilionAmber : secondaryColor)
                                .lineLimit(1)
                        }
                    }
                }
                .accessibilityIdentifier("techtree.treePicker")

                Spacer(minLength: 6)

                // 3. 搜索节点框
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                    TextField("定位教材类别、知识点或 ID...", text: $searchQuery)
                        .font(YuewenFonts.humanistUI(size: 12.5, weight: .regular))
                        .foregroundStyle(titleColor)
                        .textFieldStyle(.plain)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .frame(minWidth: 140, maxWidth: 210)
                        .accessibilityIdentifier("techtree.searchField")
                        .onChange(of: searchQuery) { _, _ in
                            activeSearchMatchIndex = 0
                            if let firstMatch = searchMatchedNodes.first {
                                focusOnNode(id: firstMatch.id, selectDrawer: false)
                            }
                        }

                    if !searchMatchedNodes.isEmpty {
                        Text("\(activeSearchMatchIndex + 1)/\(searchMatchedNodes.count)")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                        Button {
                            activeSearchMatchIndex = (activeSearchMatchIndex + 1) % searchMatchedNodes.count
                            let target = searchMatchedNodes[activeSearchMatchIndex]
                            focusOnNode(id: target.id, selectDrawer: true)
                        } label: {
                            Image(systemName: "scope")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("定位下一个匹配节点")
                        .accessibilityIdentifier("techtree.searchNextBtn")
                    }

                    if !searchQuery.isEmpty {
                        Button {
                            searchQuery = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(secondaryColor)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    YuewenAtelierTokens.chamferShape(topLeading: 1, topTrailing: 6, bottomTrailing: 1, bottomLeading: 4)
                        .fill(isDark ? YuewenAtelierTokens.deepAtelierEmerald.opacity(0.9) : Color.white.opacity(0.85))
                        .overlay(
                            YuewenAtelierTokens.chamferShape(topLeading: 1, topTrailing: 6, bottomTrailing: 1, bottomLeading: 4)
                                .strokeBorder(YuewenAtelierTokens.emeraldSpineBorder.opacity(0.85), lineWidth: 0.9)
                        )
                )

                // 4. 升级雷达 + 星云/横脉/纵梯切换 + 全图 + 未至境碑铭 + 导入
                HStack(spacing: 6) {
                    toolbarActionButton(
                        title: isDashboardOpen ? "收起" : "雷达",
                        icon: "gauge.with.dots.needle.67percent",
                        id: "techtree.dashboardToggleBtn"
                    ) {
                        withAnimation(YuewenMotion.fluidMorph) {
                            isDashboardOpen.toggle()
                        }
                    }

                    let dirTitle: String = {
                        switch layoutDirection {
                        case .concentricCloud: return "星云"
                        case .leftToRight: return "横脉"
                        case .topToBottom: return "纵梯"
                        }
                    }()
                    let dirIcon: String = {
                        switch layoutDirection {
                        case .concentricCloud: return "circle.circle"
                        case .leftToRight: return "arrow.right.to.line"
                        case .topToBottom: return "arrow.down.to.line"
                        }
                    }()
                    toolbarActionButton(
                        title: dirTitle,
                        icon: dirIcon,
                        id: "techtree.directionBtn"
                    ) {
                        withAnimation(YuewenMotion.fluidMorph) {
                            switch layoutDirection {
                            case .concentricCloud: layoutDirection = .leftToRight
                            case .leftToRight: layoutDirection = .topToBottom
                            case .topToBottom: layoutDirection = .concentricCloud
                            }
                            didFitInitialCanvasForGraphKey = ""
                        }
                    }

                    toolbarActionButton(
                        title: "全图",
                        icon: "arrow.up.left.and.arrow.down.right",
                        id: "techtree.fitAllBtn"
                    ) {
                        withAnimation(YuewenMotion.fluidMorph) {
                            fitToCanvas(viewport: viewportSize)
                        }
                    }

                    if metrics.isAllKnowledgeConquered {
                        toolbarActionButton(
                            title: "未至境",
                            icon: "sparkles",
                            id: "techtree.frontierCertBtn"
                        ) {
                            withAnimation(YuewenMotion.fluidMorph) {
                                model.isShowingFrontierAscensionOverlay = true
                            }
                        }
                    }

                    Button {
                        showImportWizard = true
                    } label: {
                        let btnShape = YuewenAtelierTokens.chamferShape(topLeading: 1, topTrailing: 6, bottomTrailing: 1, bottomLeading: 4)
                        HStack(spacing: 4) {
                            Image(systemName: "square.and.arrow.down")
                                .font(.system(size: 11, weight: .bold))
                            Text("导入")
                                .font(YuewenFonts.humanistUI(size: 11.5, weight: .bold))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        .foregroundStyle(YuewenAtelierTokens.warmApricotPaper)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6.5)
                        .background(
                            btnShape
                                .fill(YuewenAtelierTokens.vermilionAmber)
                                .overlay(btnShape.strokeBorder(YuewenAtelierTokens.warmApricotPaper.opacity(0.45), lineWidth: 0.9))
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("techtree.importButton")
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
        }
    }

    private func toolbarActionButton(
        title: String,
        icon: String,
        id: String,
        action: @escaping () -> Void
    ) -> some View {
        let isDark = (colorScheme == .dark)
        let shape = YuewenAtelierTokens.chamferShape(topLeading: 1, topTrailing: 6, bottomTrailing: 1, bottomLeading: 4)
        return Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                Text(title)
                    .font(YuewenFonts.humanistUI(size: 11.5, weight: .semibold))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundStyle(isDark ? YuewenAtelierTokens.warmApricotPaper : YuewenAtelierTokens.deepAtelierEmerald)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6.5)
            .background(
                shape
                    .fill(isDark ? YuewenAtelierTokens.deepAtelierEmerald : YuewenAtelierTokens.warmApricotMuted.opacity(0.7))
                    .overlay(shape.strokeBorder(YuewenAtelierTokens.emeraldSpineBorder.opacity(0.85), lineWidth: 0.9))
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    // MARK: - 9 大行业领域过滤条

    private var domainFilterRibbon: some View {
        let isDark = (colorScheme == .dark)
        let activeDomains = TechTreeDomain.allCases.filter { d in
            activeGraph.nodes.contains { $0.domain == d }
        }

        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                domainFilterPill(
                    title: "全部领域",
                    countText: "\(masteredCount)/\(activeGraph.nodes.count)",
                    accentColor: YuewenAtelierTokens.vermilionAmber,
                    isSelected: domainFilter == nil,
                    id: "techtree.domain.all",
                    isDark: isDark
                ) {
                    withAnimation(YuewenMotion.fluidMorph) {
                        domainFilter = nil
                        fitToCanvas(viewport: viewportSize)
                    }
                }

                ForEach(activeDomains) { domain in
                    let domainNodes = activeGraph.nodes.filter { $0.domain == domain }
                    let domainMastered = domainNodes.filter { model.techTreeProgress.masteredNodeIDs.contains($0.id) }.count
                    let isSelected = (domainFilter == domain)
                    domainFilterPill(
                        title: domain.shortTitle,
                        countText: "\(domainMastered)/\(domainNodes.count)",
                        accentColor: Color(hexString: domain.accentHex),
                        isSelected: isSelected,
                        id: "techtree.domain.\(domain.rawValue)",
                        isDark: isDark
                    ) {
                        withAnimation(YuewenMotion.fluidMorph) {
                            domainFilter = (domainFilter == domain) ? nil : domain
                            if let chosen = domainFilter {
                                focusOnDomainZone(chosen)
                            } else {
                                fitToCanvas(viewport: viewportSize)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
        }
    }

    private func domainFilterPill(
        title: String,
        countText: String,
        accentColor: Color,
        isSelected: Bool,
        id: String,
        isDark: Bool,
        action: @escaping () -> Void
    ) -> some View {
        let shape = YuewenAtelierTokens.chamferShape(topLeading: 1, topTrailing: 6, bottomTrailing: 1, bottomLeading: 4)
        return Button(action: action) {
            HStack(spacing: 5) {
                Rectangle()
                    .fill(accentColor)
                    .frame(width: 4, height: 11)
                Text(title)
                    .font(YuewenFonts.humanistUI(size: 11.5, weight: isSelected ? .bold : .medium))
                    .foregroundStyle(
                        isSelected
                            ? YuewenAtelierTokens.warmApricotPaper
                            : (isDark ? YuewenAtelierTokens.warmApricotPaper : YuewenAtelierTokens.deepAtelierEmerald)
                    )
                Text(countText)
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(
                        isSelected
                            ? YuewenAtelierTokens.vermilionAmber
                            : (isDark ? YuewenAtelierTokens.warmApricotMuted.opacity(0.75) : YuewenAtelierTokens.deepAtelierEmerald.opacity(0.65))
                    )
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(
                shape
                    .fill(
                        isSelected
                            ? YuewenAtelierTokens.deepAtelierEmerald
                            : (isDark ? YuewenAtelierTokens.deepAtelierEmerald.opacity(0.45) : YuewenAtelierTokens.warmApricotMuted.opacity(0.62))
                    )
                    .overlay(
                        shape.strokeBorder(
                            isSelected ? YuewenAtelierTokens.vermilionAmber : YuewenAtelierTokens.emeraldSpineBorder.opacity(0.55),
                            lineWidth: isSelected ? 1.2 : 0.8
                        )
                    )
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    // MARK: - 交互式星图画布视口（Pan / Zoom + Canvas 脉络线 + 棱角节点）

    @ViewBuilder
    private func starMapViewport(in size: CGSize) -> some View {
        ZStack(alignment: .bottomLeading) {
            if let snapshot = layoutSnapshot {
                let pathCtx = highlightedPathContext

                ZStack(alignment: .topLeading) {
                    TechTreeStarMapContentView(
                        graph: activeGraph,
                        snapshot: snapshot,
                        masteredIDs: model.techTreeProgress.masteredNodeIDs,
                        inProgressIDs: model.techTreeProgress.inProgressNodeIDs,
                        bookmarkedIDs: model.techTreeProgress.bookmarkedGoalNodeIDs,
                        completedUnitCountsByNode: completedUnitCountsByNode,
                        isAllKnowledgeConquered: model.techTreeMetrics.isAllKnowledgeConquered,
                        showDenseStarLabels: effectiveZoom >= 0.48 || domainFilter != nil,
                        selectedNodeID: selectedNodeID,
                        focusNodeID: focusNodeID,
                        ancestorIDs: pathCtx.ancestors,
                        descendantIDs: pathCtx.descendants,
                        searchMatchedIDs: searchMatchedIDs,
                        domainFilter: domainFilter,
                        isDark: (colorScheme == .dark) || snapshot.direction == .concentricCloud,
                        onSelectNode: { nodeID in
                            withAnimation(YuewenMotion.snappyTap) {
                                selectedNodeID = (selectedNodeID == nodeID) ? nil : nodeID
                            }
                        }
                    )
                    .scaleEffect(effectiveZoom, anchor: .topLeading)
                    .offset(effectivePan)

                    if !isDashboardOpen {
                        compactQuestQuickHUD
                            .padding(.top, 12)
                            .padding(.leading, 14)
                    }
                }
                .frame(width: size.width, height: size.height, alignment: .topLeading)
                .clipped()
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 3)
                        .updating($dragDelta) { value, state, _ in
                            state = value.translation
                        }
                        .onEnded { value in
                            panOffset.width += value.translation.width
                            panOffset.height += value.translation.height
                        }
                )
                .simultaneousGesture(
                    MagnifyGesture(minimumScaleDelta: 0.01)
                        .updating($magnifyDelta) { value, state, _ in
                            state = value.magnification
                        }
                        .onEnded { value in
                            let oldZoom = zoomScale
                            let newZoom = max(0.11, min(1.85, oldZoom * value.magnification))
                            let anchorPoint = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
                            let factor = newZoom / max(0.01, oldZoom)
                            panOffset.width = anchorPoint.x - (anchorPoint.x - panOffset.width) * factor
                            panOffset.height = anchorPoint.y - (anchorPoint.y - panOffset.height) * factor
                            zoomScale = newZoom
                        }
                )

                // 左下角图例与缩放指示浮标
                bottomAtlasLegendAndZoomBar(in: size)
                    .padding(14)
            } else {
                VStack(spacing: 12) {
                    ProgressView()
                        .tint(YuewenAtelierTokens.vermilionAmber)
                    Text(isComputingLayout ? "正在后台计算星图层次布局…" : "正在载入全行业知识脉络…")
                        .font(YuewenFonts.humanistUI(size: 13, weight: .semibold))
                        .foregroundStyle(colorScheme == .dark ? YuewenAtelierTokens.warmApricotPaper : YuewenAtelierTokens.deepAtelierEmerald)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func bottomAtlasLegendAndZoomBar(in size: CGSize) -> some View {
        let isDark = (colorScheme == .dark)
        let cardShape = YuewenAtelierTokens.chamferShape(topLeading: 1, topTrailing: 8, bottomTrailing: 1, bottomLeading: 5)
        let fg = isDark ? YuewenAtelierTokens.warmApricotPaper : YuewenAtelierTokens.deepAtelierEmerald

        return HStack(spacing: 12) {
            HStack(spacing: 10) {
                legendDot(color: YuewenAtelierTokens.vermilionAmber, label: "前置路径")
                legendDot(color: Color(hexString: "#33A271"), label: "已掌握 / 后继")
                legendDot(color: Color(hexString: "#D99B16"), label: "研习中")
                if !model.techTreeValidationWarnings.isEmpty {
                    Text("· \(model.techTreeValidationWarnings.count) 条结构提示")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                }
            }

            Divider().frame(height: 14)

            HStack(spacing: 6) {
                Button {
                    withAnimation(YuewenMotion.snappyTap) {
                        zoomAtCenter(factor: 0.82, viewport: size)
                    }
                } label: {
                    Image(systemName: "minus.magnifyingglass")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(fg)
                        .frame(width: 26, height: 24)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("techtree.zoomOutBtn")

                Text("\(Int((effectiveZoom * 100).rounded()))%")
                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                    .frame(minWidth: 38)

                Button {
                    withAnimation(YuewenMotion.snappyTap) {
                        zoomAtCenter(factor: 1.22, viewport: size)
                    }
                } label: {
                    Image(systemName: "plus.magnifyingglass")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(fg)
                        .frame(width: 26, height: 24)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("techtree.zoomInBtn")

                let overviewShape = YuewenAtelierTokens.chamferShape(topLeading: 1, topTrailing: 5, bottomTrailing: 1, bottomLeading: 3)
                Button {
                    withAnimation(YuewenMotion.fluidMorph) {
                        fitOverviewToSingleScreen(viewport: size)
                    }
                } label: {
                    Text("全景一屏")
                        .font(YuewenFonts.humanistUI(size: 10.5, weight: .semibold))
                        .foregroundStyle(fg)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            overviewShape
                                .fill(isDark ? YuewenAtelierTokens.deepForestGround.opacity(0.65) : YuewenAtelierTokens.warmApricotMuted.opacity(0.75))
                                .overlay(overviewShape.strokeBorder(YuewenAtelierTokens.emeraldSpineBorder.opacity(0.75), lineWidth: 0.85))
                        )
                        .contentShape(overviewShape)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("techtree.fitOverviewBtn")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(
            cardShape
                .fill(isDark ? YuewenAtelierTokens.deepAtelierEmerald.opacity(0.92) : YuewenAtelierTokens.warmApricotPaper.opacity(0.94))
                .overlay(cardShape.strokeBorder(YuewenAtelierTokens.emeraldSpineBorder.opacity(0.85), lineWidth: 1.0))
                .shadow(color: Color.black.opacity(0.24), radius: 4, y: 2)
        )
    }

    private func legendDot(color: Color, label: String) -> some View {
        HStack(spacing: 4) {
            Rectangle()
                .fill(color)
                .frame(width: 8, height: 3)
            Text(label)
                .font(YuewenFonts.humanistUI(size: 10.5, weight: .medium))
                .foregroundStyle(colorScheme == .dark ? YuewenAtelierTokens.warmApricotMuted : YuewenAtelierTokens.deepAtelierEmerald)
        }
    }

    // MARK: - 节点详情抽屉（前置依赖 · 下一步路线 · 进度状态 · 独立笔记）

    private func nodeDetailDrawer(for node: TechTreeNode, containerWidth: CGFloat) -> some View {
        let isDark = (colorScheme == .dark)
        let status = model.techTreeNodeStatus(for: node.id)
        let isBookmarked = model.techTreeProgress.bookmarkedGoalNodeIDs.contains(node.id)
        let prereqNodes = node.prerequisiteIDs.compactMap { activeGraph.node(for: $0) }
        let nextNodes = activeGraph.nextStepNodes(for: node.id)
        let unmasteredPrereqs = prereqNodes.filter { !model.techTreeProgress.masteredNodeIDs.contains($0.id) }
        let units = node.resolvedKnowledgeUnits
        let completedUnitIDs = model.techTreeProgress.completedUnitIDs(for: node)
        let doneUnitsCount = (status == .mastered) ? units.count : completedUnitIDs.count
        let totalUnitsCount = max(1, units.count)
        let unitRatio = Double(doneUnitsCount) / Double(totalUnitsCount)
        let earnedNodeXP = (status == .mastered)
            ? node.totalXP
            : units.reduce(0) { completedUnitIDs.contains($1.id) ? ($0 + $1.xp) : $0 }

        let drawerWidth = min(404, max(312, containerWidth * 0.37))
        let noteBinding = Binding<String>(
            get: { model.techTreeProgress.personalNotes[node.id] ?? "" },
            set: { model.updateTechTreeNodeNote($0, nodeID: node.id) }
        )

        return ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                // 顶眉：领域 + 学段 + 里程碑 + 关闭
                HStack(spacing: 6) {
                    YuewenBadge(node.domain.shortTitle, tint: Color(hexString: node.domain.accentHex), filled: true)
                    YuewenBadge(node.stage.shortTitle, tint: YuewenAtelierTokens.vermilionAmber, filled: false)
                    if node.isMilestone {
                        YuewenBadge("关键枢纽", tint: Color(hexString: "#D99B16"), filled: true)
                    }
                    Spacer()
                    Button {
                        withAnimation(YuewenMotion.snappyTap) {
                            selectedNodeID = nil
                        }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                            .frame(width: 28, height: 28)
                            .background(
                                YuewenAtelierTokens.chamferShape(topLeading: 1, topTrailing: 5, bottomTrailing: 1, bottomLeading: 3)
                                    .fill(YuewenTheme.Colors.botanicalVeil)
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("techtree.detailCloseBtn")
                }

                // 标题与英文副题
                VStack(alignment: .leading, spacing: 3) {
                    Text(node.title)
                        .font(YuewenFonts.displaySerif(size: 20, bold: true))
                        .foregroundStyle(YuewenTheme.Colors.primaryText)
                    if !node.subtitle.isEmpty {
                        Text(node.subtitle)
                            .font(YuewenFonts.poeticItalic(size: 13))
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                    }
                }

                // 量化战绩与 XP 进度条
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        YuewenBadge(status.title, tint: statusTintColor(status), filled: true)
                        Text("\(doneUnitsCount)/\(totalUnitsCount) 知识点 · \(earnedNodeXP)/\(node.totalXP) XP")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                        Spacer()
                        Button {
                            model.toggleTechTreeGoalBookmark(node.id)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: isBookmarked ? "star.fill" : "star")
                                    .font(.system(size: 11, weight: .bold))
                                Text(isBookmarked ? "已设目标" : "设目标")
                                    .font(YuewenFonts.humanistUI(size: 11, weight: .semibold))
                            }
                            .foregroundStyle(isBookmarked ? YuewenAtelierTokens.warmApricotPaper : YuewenAtelierTokens.vermilionAmber)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(
                                YuewenAtelierTokens.chamferShape(topLeading: 1, topTrailing: 5, bottomTrailing: 1, bottomLeading: 3)
                                    .fill(isBookmarked ? YuewenAtelierTokens.vermilionAmber : YuewenAtelierTokens.vermilionAmber.opacity(0.14))
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("techtree.detail.bookmarkBtn")
                    }

                    GeometryReader { barGeo in
                        ZStack(alignment: .leading) {
                            Rectangle()
                                .fill(YuewenTheme.Colors.hairlineBorder.opacity(0.4))
                            Rectangle()
                                .fill(status == .mastered ? Color(hexString: "#33A271") : YuewenAtelierTokens.vermilionAmber)
                                .frame(width: max(0, barGeo.size.width * unitRatio))
                        }
                    }
                    .frame(height: 4)
                    Text("所属学段：\(node.stage.title) · 预计 \(node.estimatedHours) 学时")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                }

                // 状态切换操作组
                HStack(spacing: 6) {
                    statusActionButton(
                        title: status == .mastered ? "全课已通关 ✓" : "一键通关此类别",
                        active: status == .mastered,
                        tint: Color(hexString: "#33A271"),
                        id: "techtree.status.mastered"
                    ) {
                        model.toggleTechTreeNodeMastered(node.id)
                    }
                    statusActionButton(
                        title: status == .inProgress ? "研习中 ●" : "设为研习中",
                        active: status == .inProgress,
                        tint: YuewenAtelierTokens.vermilionAmber,
                        id: "techtree.status.inProgress"
                    ) {
                        model.toggleTechTreeNodeInProgress(node.id)
                    }
                    if status == .mastered || status == .inProgress {
                        statusActionButton(
                            title: "重置",
                            active: false,
                            tint: YuewenTheme.Colors.secondaryText,
                            id: "techtree.status.reset"
                        ) {
                            model.setTechTreeNodeStatus(.available, nodeID: node.id)
                        }
                    }
                }

                if !unmasteredPrereqs.isEmpty && status == .locked {
                    VStack(alignment: .leading, spacing: 7) {
                        Text("尚有 \(unmasteredPrereqs.count) 项前置课程未掌握；若你已具备相关基础，可一键认领全部前置以开启本类别打怪：")
                            .font(.caption)
                            .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                        Button {
                            withAnimation(YuewenMotion.snappyTap) {
                                model.unlockTechTreeAncestors(for: node.id)
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "lock.open.fill")
                                    .font(.system(size: 11, weight: .bold))
                                Text("我已掌握前置 · 一键解锁此类别")
                                    .font(YuewenFonts.humanistUI(size: 11.5, weight: .bold))
                            }
                            .foregroundStyle(YuewenAtelierTokens.warmApricotPaper)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6.5)
                            .background(
                                YuewenAtelierTokens.chamferShape(topLeading: 1, topTrailing: 5, bottomTrailing: 1, bottomLeading: 3)
                                    .fill(YuewenAtelierTokens.vermilionAmber)
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("techtree.detail.unlockPrereqsBtn")
                    }
                    .padding(9)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        YuewenAtelierTokens.chamferShape(topLeading: 1, topTrailing: 6, bottomTrailing: 1, bottomLeading: 4)
                            .fill(YuewenAtelierTokens.vermilionAmber.opacity(0.12))
                    )
                }

                // 核心功能：教科书知识点逐条打勾升级清单
                YuewenAtelierSectionCard(
                    title: "教科书知识点清单 · 打卡得 XP",
                    badge: "\(doneUnitsCount)/\(totalUnitsCount)",
                    accentTint: YuewenAtelierTokens.vermilionAmber,
                    padding: 11
                ) {
                    VStack(spacing: 6) {
                        ForEach(units) { unit in
                            let isDone = (status == .mastered) || completedUnitIDs.contains(unit.id)
                            Button {
                                withAnimation(YuewenMotion.snappyTap) {
                                    model.toggleTechTreeKnowledgeUnit(unit.id, in: node)
                                }
                            } label: {
                                let uShape = YuewenAtelierTokens.chamferShape(topLeading: 1, topTrailing: 4, bottomTrailing: 1, bottomLeading: 3)
                                HStack(alignment: .top, spacing: 8) {
                                    Image(systemName: isDone ? "checkmark.square.fill" : "square")
                                        .font(.system(size: 14, weight: .bold))
                                        .foregroundStyle(isDone ? Color(hexString: "#33A271") : YuewenAtelierTokens.vermilionAmber)
                                        .padding(.top, 1)

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(unit.title)
                                            .font(YuewenFonts.humanistUI(size: 12, weight: isDone ? .medium : .semibold))
                                            .foregroundStyle(isDone ? YuewenTheme.Colors.secondaryText : YuewenTheme.Colors.primaryText)
                                            .strikethrough(isDone, color: YuewenTheme.Colors.secondaryText.opacity(0.6))
                                            .multilineTextAlignment(.leading)

                                        if !unit.textbookRef.isEmpty {
                                            Text(unit.textbookRef)
                                                .font(.system(size: 10, weight: .medium))
                                                .foregroundStyle(YuewenTheme.Colors.secondaryText.opacity(0.85))
                                        }
                                    }

                                    Spacer(minLength: 4)

                                    Text("+\(unit.xp) XP")
                                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                        .foregroundStyle(isDone ? Color(hexString: "#33A271") : YuewenAtelierTokens.vermilionAmber)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 2)
                                        .background(
                                            RoundedRectangle(cornerRadius: 3)
                                                .fill((isDone ? Color(hexString: "#33A271") : YuewenAtelierTokens.vermilionAmber).opacity(0.14))
                                        )
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 6.5)
                                .background(
                                    uShape
                                        .fill(isDone
                                            ? Color(hexString: "#33A271").opacity(0.10)
                                            : YuewenTheme.Colors.botanicalVeil.opacity(0.5))
                                        .overlay(uShape.strokeBorder(
                                            isDone ? Color(hexString: "#33A271").opacity(0.42) : YuewenTheme.Colors.hairlineBorder,
                                            lineWidth: 0.8
                                        ))
                                )
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("techtree.unit.\(unit.id)")
                        }
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("techtree.unitsChecklist")
                }

                // 简介与核心概念
                if !node.summary.isEmpty || !node.keyConcepts.isEmpty {
                    YuewenAtelierSectionCard(
                        title: "知识概要与核心概念",
                        accentTint: Color(hexString: node.domain.accentHex),
                        padding: 11
                    ) {
                        if !node.summary.isEmpty {
                            Text(node.summary)
                                .font(YuewenFonts.humanistUI(size: 12.5, weight: .regular))
                                .foregroundStyle(YuewenTheme.Colors.primaryText)
                                .lineSpacing(4)
                        }
                        if !node.keyConcepts.isEmpty {
                            FlowConceptTagsView(concepts: node.keyConcepts)
                                .padding(.top, 2)
                        }
                    }
                }

                // 前置依赖（可点击跳转）
                YuewenAtelierSectionCard(
                    title: "前置依赖 (Prerequisites)",
                    badge: "\(prereqNodes.count)",
                    accentTint: YuewenAtelierTokens.vermilionAmber,
                    padding: 11
                ) {
                    if prereqNodes.isEmpty {
                        Text("本节点为学习起点，无需前置先修。")
                            .font(.caption)
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                    } else {
                        VStack(spacing: 6) {
                            ForEach(prereqNodes) { prereq in
                                pathwayNavigationRow(
                                    node: prereq,
                                    directionIcon: "arrow.backward.circle",
                                    idPrefix: "techtree.prereq"
                                )
                            }
                        }
                    }
                }

                // 下一步路线（可点击跳转）
                YuewenAtelierSectionCard(
                    title: "下一步路线 (Next Steps)",
                    badge: "\(nextNodes.count)",
                    accentTint: Color(hexString: "#33A271"),
                    padding: 11
                ) {
                    if nextNodes.isEmpty {
                        Text("已达本分支前沿终点，可跨领域探索关联学科。")
                            .font(.caption)
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                    } else {
                        VStack(spacing: 6) {
                            ForEach(nextNodes) { nextNode in
                                pathwayNavigationRow(
                                    node: nextNode,
                                    directionIcon: "arrow.forward.circle.fill",
                                    idPrefix: "techtree.nextStep"
                                )
                            }
                        }
                    }
                }

                // 树内独立学习笔记
                YuewenAtelierSectionCard(
                    title: "研习笔记（仅存于科技树）",
                    accentTint: YuewenAtelierTokens.emeraldSpineBorder,
                    padding: 11
                ) {
                    TextField("记录你的学习路径心得、参考教材或阶段目标…", text: noteBinding, axis: .vertical)
                        .font(YuewenFonts.humanistUI(size: 12.5, weight: .regular))
                        .foregroundStyle(YuewenTheme.Colors.primaryText)
                        .lineLimit(2...6)
                        .textFieldStyle(.plain)
                        .padding(8)
                        .background(
                            YuewenAtelierTokens.chamferShape(topLeading: 1, topTrailing: 5, bottomTrailing: 1, bottomLeading: 3)
                                .fill(isDark ? YuewenAtelierTokens.deepForestGround.opacity(0.65) : YuewenAtelierTokens.warmApricotMuted.opacity(0.45))
                                .overlay(
                                    YuewenAtelierTokens.chamferShape(topLeading: 1, topTrailing: 5, bottomTrailing: 1, bottomLeading: 3)
                                        .strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.85)
                                )
                        )
                        .accessibilityIdentifier("techtree.detail.noteField")
                }
            }
            .padding(14)
        }
        .frame(width: drawerWidth)
        .frame(maxHeight: .infinity)
        .background(
            YuewenIndexCardSurface(
                cornerRadius: YuewenMath.fib13,
                accentTint: YuewenAtelierTokens.vermilionAmber
            )
        )
        .padding(.vertical, 10)
        .padding(.trailing, 10)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("techtree.detailDrawer")
    }

    private func statusActionButton(
        title: String,
        active: Bool,
        tint: Color,
        id: String,
        action: @escaping () -> Void
    ) -> some View {
        let shape = YuewenAtelierTokens.chamferShape(topLeading: 1, topTrailing: 6, bottomTrailing: 1, bottomLeading: 4)
        return Button(action: action) {
            Text(title)
                .font(YuewenFonts.humanistUI(size: 11.5, weight: .bold))
                .foregroundStyle(active ? YuewenAtelierTokens.warmApricotPaper : YuewenTheme.Colors.primaryText)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
                .background(
                    shape
                        .fill(active ? tint : YuewenTheme.Colors.botanicalVeil.opacity(0.75))
                        .overlay(shape.strokeBorder(active ? tint : YuewenTheme.Colors.hairlineBorder, lineWidth: 0.9))
                )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    private func pathwayNavigationRow(
        node: TechTreeNode,
        directionIcon: String,
        idPrefix: String
    ) -> some View {
        let st = model.techTreeNodeStatus(for: node.id)
        let rowShape = YuewenAtelierTokens.chamferShape(topLeading: 1, topTrailing: 5, bottomTrailing: 1, bottomLeading: 3)
        return Button {
            focusOnNode(id: node.id, selectDrawer: true)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: st == .mastered ? "checkmark.seal.fill" : directionIcon)
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(statusTintColor(st))
                VStack(alignment: .leading, spacing: 1) {
                    Text(node.title)
                        .font(YuewenFonts.displaySerif(size: 12.5, bold: true))
                        .foregroundStyle(YuewenTheme.Colors.primaryText)
                        .lineLimit(1)
                    Text("\(node.domain.shortTitle) · \(node.tier.title) · \(st.title)")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                        .lineLimit(1)
                }
                Spacer()
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .background(
                rowShape
                    .fill(YuewenTheme.Colors.botanicalVeil.opacity(0.55))
                    .overlay(rowShape.strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.8))
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("\(idPrefix).\(node.id)")
    }

    private func statusTintColor(_ status: TechTreeNodeStatus) -> Color {
        switch status {
        case .mastered: return Color(hexString: "#33A271")
        case .inProgress: return YuewenAtelierTokens.vermilionAmber
        case .available: return Color(hexString: "#4FA6A0")
        case .locked: return YuewenTheme.Colors.secondaryText
        }
    }

    // MARK: - 量化升级雷达 HUD 与快捷任务导航

    private var compactQuestQuickHUD: some View {
        let isDark = (colorScheme == .dark)
        let metrics = model.techTreeMetrics
        let shape = YuewenAtelierTokens.chamferShape(topLeading: 1, topTrailing: 9, bottomTrailing: 1, bottomLeading: 5)
        let fg = isDark ? YuewenAtelierTokens.warmApricotPaper : YuewenAtelierTokens.deepAtelierEmerald
        let pct = Int((metrics.masteryRatio * 100.0).rounded())

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Button {
                    withAnimation(YuewenMotion.fluidMorph) {
                        isDashboardOpen = true
                    }
                } label: {
                    HStack(spacing: 7) {
                        Text("Lv.\(metrics.level)")
                            .font(.system(size: 11.5, weight: .black, design: .monospaced))
                            .foregroundStyle(YuewenAtelierTokens.warmApricotPaper)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2.5)
                            .background(
                                YuewenAtelierTokens.chamferShape(topLeading: 1, topTrailing: 4, bottomTrailing: 1, bottomLeading: 2)
                                    .fill(metrics.isAllKnowledgeConquered ? Color(hexString: "#33A271") : YuewenAtelierTokens.vermilionAmber)
                            )

                        VStack(alignment: .leading, spacing: 1.5) {
                            Text("\(metrics.rankTitle) · \(metrics.completedKnowledgeUnits)/\(metrics.totalKnowledgeUnits) 知识点 (\(pct)%)")
                                .font(YuewenFonts.humanistUI(size: 11, weight: .bold))
                                .foregroundStyle(fg)
                            GeometryReader { g in
                                ZStack(alignment: .leading) {
                                    Rectangle().fill(YuewenTheme.Colors.hairlineBorder.opacity(0.45))
                                    Rectangle()
                                        .fill(metrics.isAllKnowledgeConquered ? Color(hexString: "#33A271") : YuewenAtelierTokens.vermilionAmber)
                                        .frame(width: max(4, g.size.width * metrics.levelProgressRatio))
                                }
                            }
                            .frame(width: 210, height: 3)
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("techtree.quickHUD.expandBtn")

                if let nextQuest = metrics.recommendedQuests.first {
                    Divider().frame(height: 18)
                    Button {
                        focusOnNode(id: nextQuest.node.id, selectDrawer: true)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "location.north.fill")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                            VStack(alignment: .leading, spacing: 0) {
                                Text("推荐攻克：\(nextQuest.node.title)")
                                    .font(YuewenFonts.humanistUI(size: 10.5, weight: .bold))
                                    .foregroundStyle(fg)
                                    .lineLimit(1)
                                Text("\(nextQuest.node.stage.shortTitle) · +\(nextQuest.remainingXP) XP")
                                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("techtree.quickQuestBtn")
                } else if metrics.isAllKnowledgeConquered {
                    Divider().frame(height: 18)
                    Button {
                        withAnimation(YuewenMotion.fluidMorph) {
                            model.isShowingFrontierAscensionOverlay = true
                        }
                    } label: {
                        Text("已触及未至区域 · 查看碑铭 ↗")
                            .font(YuewenFonts.humanistUI(size: 10.5, weight: .bold))
                            .foregroundStyle(Color(hexString: "#33A271"))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 7)
        .background(
            shape
                .fill(isDark ? YuewenAtelierTokens.deepAtelierEmerald.opacity(0.92) : YuewenAtelierTokens.warmApricotPaper.opacity(0.94))
                .overlay(shape.strokeBorder(YuewenAtelierTokens.vermilionAmber.opacity(0.65), lineWidth: 1.0))
                .shadow(color: Color.black.opacity(0.24), radius: 5, y: 2)
        )
    }

    private func quantifiedDashboardOverlay(in containerSize: CGSize) -> some View {
        let isDark = (colorScheme == .dark)
        let metrics = model.techTreeMetrics
        let panelWidth = min(410, max(320, containerSize.width * 0.39))
        let pct = Int((metrics.masteryRatio * 100.0).rounded())

        return ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    HStack(spacing: 6) {
                        Image(systemName: "shield.lefthalf.filled")
                            .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                        Text("打怪升级雷达 · 全系统量化")
                            .font(YuewenFonts.displaySerif(size: 15.5, bold: true))
                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                    }
                    Spacer()
                    Button {
                        withAnimation(YuewenMotion.fluidMorph) {
                            isDashboardOpen = false
                        }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                            .frame(width: 26, height: 26)
                            .background(Circle().fill(YuewenTheme.Colors.botanicalVeil))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("techtree.dashboardCloseBtn")
                }

                // 总等级与战力条
                YuewenAtelierSectionCard(
                    title: "Lv.\(metrics.level) · \(metrics.rankTitle)",
                    badge: "\(pct)%",
                    accentTint: YuewenAtelierTokens.vermilionAmber,
                    padding: 10
                ) {
                    VStack(alignment: .leading, spacing: 8) {
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Rectangle().fill(YuewenTheme.Colors.hairlineBorder.opacity(0.4))
                                Rectangle()
                                    .fill(metrics.isAllKnowledgeConquered ? Color(hexString: "#33A271") : YuewenAtelierTokens.vermilionAmber)
                                    .frame(width: max(4, geo.size.width * metrics.masteryRatio))
                            }
                        }
                        .frame(height: 6)

                        HStack(spacing: 12) {
                            dashboardStatMetric(label: "教科书知识点", value: "\(metrics.completedKnowledgeUnits)/\(metrics.totalKnowledgeUnits)")
                            dashboardStatMetric(label: "课程类别", value: "\(metrics.masteredNodes)/\(metrics.totalNodes)")
                            dashboardStatMetric(label: "累计学时", value: "\(metrics.completedHours)/\(metrics.totalHours)h")
                            dashboardStatMetric(label: "总经验 XP", value: "\(metrics.earnedXP)/\(metrics.totalXP)")
                        }
                    }
                }

                // 六大学段完成度 + 快捷认定
                YuewenAtelierSectionCard(
                    title: "六阶教育学段完成度",
                    badge: "K1–Horizon",
                    accentTint: Color(hexString: "#33A271"),
                    padding: 10
                ) {
                    VStack(spacing: 7) {
                        ForEach(metrics.stageBreakdowns) { s in
                            HStack(spacing: 8) {
                                Text(s.stage.shortTitle)
                                    .font(YuewenFonts.humanistUI(size: 11, weight: .bold))
                                    .foregroundStyle(YuewenTheme.Colors.primaryText)
                                    .frame(width: 68, alignment: .leading)
                                GeometryReader { bar in
                                    ZStack(alignment: .leading) {
                                        Rectangle().fill(YuewenTheme.Colors.hairlineBorder.opacity(0.35))
                                        Rectangle()
                                            .fill(s.stage == .frontierHorizon ? YuewenAtelierTokens.vermilionAmber : Color(hexString: "#33A271"))
                                            .frame(width: max(0, bar.size.width * s.ratio))
                                    }
                                }
                                .frame(height: 5)
                                Text("\(s.completedUnits)/\(s.totalUnits)")
                                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                    .frame(width: 58, alignment: .trailing)
                            }
                        }

                        Divider().padding(.vertical, 2)

                        HStack(spacing: 6) {
                            stageClaimPill(title: "认领小学", stage: .elementary, id: "techtree.claim.elementary", isDark: isDark)
                            stageClaimPill(title: "认领初中", stage: .middleSchool, id: "techtree.claim.middleSchool", isDark: isDark)
                            stageClaimPill(title: "认领高中", stage: .highSchool, id: "techtree.claim.highSchool", isDark: isDark)
                        }
                    }
                }

                // 下一步攻克指南
                YuewenAtelierSectionCard(
                    title: "该向哪里努力 · 推荐下一战",
                    badge: "\(metrics.recommendedQuests.count)",
                    accentTint: YuewenAtelierTokens.vermilionAmber,
                    padding: 10
                ) {
                    if metrics.recommendedQuests.isEmpty {
                        Text(metrics.isAllKnowledgeConquered
                            ? "你已攻克系统内全部教科书与已知边界！可点击上方开启「未至境碑铭」。"
                            : "当前暂无可解锁路线，请检查树结构。")
                            .font(.caption)
                            .foregroundStyle(Color(hexString: "#33A271"))
                    } else {
                        VStack(spacing: 6) {
                            ForEach(metrics.recommendedQuests) { q in
                                Button {
                                    isDashboardOpen = false
                                    focusOnNode(id: q.node.id, selectDrawer: true)
                                } label: {
                                    let qShape = YuewenAtelierTokens.chamferShape(topLeading: 1, topTrailing: 5, bottomTrailing: 1, bottomLeading: 3)
                                    HStack(spacing: 8) {
                                        Rectangle()
                                            .fill(Color(hexString: q.node.domain.accentHex))
                                            .frame(width: 3, height: 28)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(q.node.title)
                                                .font(YuewenFonts.displaySerif(size: 12, bold: true))
                                                .foregroundStyle(YuewenTheme.Colors.primaryText)
                                                .lineLimit(1)
                                            Text("\(q.reason) · \(q.completedUnits)/\(q.totalUnits)")
                                                .font(.system(size: 10, weight: .medium))
                                                .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                                .lineLimit(1)
                                        }
                                        Spacer()
                                        Text("+\(q.remainingXP) XP")
                                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                            .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 6)
                                    .background(
                                        qShape
                                            .fill(YuewenTheme.Colors.botanicalVeil.opacity(0.55))
                                            .overlay(qShape.strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.8))
                                    )
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("techtree.quest.\(q.node.id)")
                            }
                        }
                    }
                }
            }
            .padding(14)
        }
        .frame(width: panelWidth)
        .frame(maxHeight: min(640, containerSize.height - 28))
        .background(
            YuewenIndexCardSurface(
                cornerRadius: YuewenMath.fib13,
                accentTint: YuewenAtelierTokens.vermilionAmber
            )
        )
        .padding(.top, 10)
        .padding(.leading, 10)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("techtree.dashboardSheet")
    }

    private func dashboardStatMetric(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value)
                .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                .foregroundStyle(YuewenTheme.Colors.primaryText)
            Text(label)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(YuewenTheme.Colors.secondaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func stageClaimPill(title: String, stage: TechTreeTextbookStage, id: String, isDark: Bool) -> some View {
        let shape = YuewenAtelierTokens.chamferShape(topLeading: 1, topTrailing: 4, bottomTrailing: 1, bottomLeading: 3)
        return Button {
            withAnimation(YuewenMotion.fluidMorph) {
                model.claimTextbookStageMastered(stage)
            }
        } label: {
            Text(title)
                .font(YuewenFonts.humanistUI(size: 10.5, weight: .bold))
                .foregroundStyle(isDark ? YuewenAtelierTokens.warmApricotPaper : YuewenAtelierTokens.deepAtelierEmerald)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 5)
                .background(
                    shape
                        .fill(Color(hexString: "#33A271").opacity(0.18))
                        .overlay(shape.strokeBorder(Color(hexString: "#33A271").opacity(0.65), lineWidth: 0.85))
                )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    // MARK: - 后台计算与视口镜头聚焦

    private func computeLayoutInBackground() async {
        isComputingLayout = true
        let graph = activeGraph
        let direction = layoutDirection
        let engine = layoutEngine
        let snapshot = await engine.layout(for: graph, direction: direction)
        guard !Task.isCancelled else { return }
        layoutSnapshot = snapshot
        isComputingLayout = false
        fitCanvasIfNeeded(for: viewportSize)
    }

    private func fitCanvasIfNeeded(for size: CGSize) {
        guard size.width > 100, size.height > 100,
              layoutSnapshot != nil,
              didFitInitialCanvasForGraphKey != layoutTaskKey else {
            return
        }
        didFitInitialCanvasForGraphKey = layoutTaskKey
        fitToCanvas(viewport: size)
    }

    private func fitToCanvas(viewport: CGSize) {
        guard let snapshot = layoutSnapshot, viewport.width > 60, viewport.height > 60 else { return }
        let sx = (viewport.width - 28) / max(1, snapshot.canvasSize.width)
        let sy = (viewport.height - 28) / max(1, snapshot.canvasSize.height)
        let fullFit = min(sx, sy)

        let fitScale: CGFloat
        if snapshot.direction == .concentricCloud {
            fitScale = max(0.12, min(1.0, fullFit))
        } else if fullFit >= 0.44 {
            fitScale = min(1.0, fullFit)
        } else {
            let axisFit = (snapshot.direction == .leftToRight) ? sx : sy
            fitScale = max(0.44, min(1.0, axisFit))
        }

        zoomScale = fitScale
        let scaledW = snapshot.canvasSize.width * fitScale
        let scaledH = snapshot.canvasSize.height * fitScale

        let offsetX: CGFloat = (scaledW <= viewport.width - 16 || snapshot.direction == .leftToRight || snapshot.direction == .concentricCloud)
            ? (viewport.width - scaledW) * 0.5
            : 12
        let offsetY: CGFloat = (scaledH <= viewport.height - 16 || snapshot.direction == .concentricCloud)
            ? (viewport.height - scaledH) * 0.5
            : 10

        panOffset = CGSize(width: offsetX, height: offsetY)
    }

    private func fitOverviewToSingleScreen(viewport: CGSize) {
        guard let snapshot = layoutSnapshot, viewport.width > 60, viewport.height > 60 else { return }
        let sx = (viewport.width - 40) / max(1, snapshot.canvasSize.width)
        let sy = (viewport.height - 40) / max(1, snapshot.canvasSize.height)
        let fitScale = max(0.11, min(1.0, min(sx, sy)))
        zoomScale = fitScale
        let scaledW = snapshot.canvasSize.width * fitScale
        let scaledH = snapshot.canvasSize.height * fitScale
        panOffset = CGSize(
            width: (viewport.width - scaledW) * 0.5,
            height: max(12, (viewport.height - scaledH) * 0.5)
        )
    }

    private func zoomAtCenter(factor: CGFloat, viewport: CGSize) {
        let oldZoom = zoomScale
        let newZoom = max(0.11, min(1.85, oldZoom * factor))
        let ratio = newZoom / max(0.01, oldZoom)
        let center = CGPoint(x: viewport.width * 0.5, y: viewport.height * 0.5)
        panOffset = CGSize(
            width: center.x - (center.x - panOffset.width) * ratio,
            height: center.y - (center.y - panOffset.height) * ratio
        )
        zoomScale = newZoom
    }

    private func focusOnDomainZone(_ domain: TechTreeDomain) {
        guard let snapshot = layoutSnapshot, viewportSize.width > 80 else {
            return
        }
        let targetRect: CGRect?
        if let zone = snapshot.domainZones.first(where: { $0.domain == domain }) {
            targetRect = zone.frame
        } else {
            let matching = snapshot.nodeLayouts.filter { $0.domain == domain }.map(\.frame)
            targetRect = matching.reduce(nil) { partial, rect in
                partial.map { $0.union(rect) } ?? rect
            }?.insetBy(dx: -80, dy: -80)
        }
        guard let zoneFrame = targetRect else { return }
        let targetScale = max(0.24, min(0.95, min(
            (viewportSize.width - 60) / max(1, zoneFrame.width),
            (viewportSize.height - 60) / max(1, zoneFrame.height)
        )))
        zoomScale = targetScale
        panOffset = CGSize(
            width: viewportSize.width * 0.5 - zoneFrame.midX * targetScale,
            height: viewportSize.height * 0.5 - zoneFrame.midY * targetScale
        )
    }

    private func focusOnNode(id: String, selectDrawer: Bool) {
        if selectDrawer {
            selectedNodeID = id
        }
        guard let snapshot = layoutSnapshot,
              let nodeLayout = snapshot.nodeLayoutByID[id],
              viewportSize.width > 80 else {
            return
        }
        let targetScale = max(zoomScale, layoutDirection == .concentricCloud ? 0.92 : 0.78)
        let effectiveViewportWidth = selectDrawer ? max(240, viewportSize.width - 360) : viewportSize.width
        withAnimation(YuewenMotion.fluidMorph) {
            zoomScale = targetScale
            panOffset = CGSize(
                width: effectiveViewportWidth * 0.5 - nodeLayout.position.x * targetScale,
                height: viewportSize.height * 0.48 - nodeLayout.position.y * targetScale
            )
        }
    }
}

// MARK: - 隔离星图渲染层（仅在图数据/状态变化时重绘，保障拖曳与缩放 60/120fps）

private struct TechTreeStarMapContentView: View, @MainActor Equatable {
    let graph: TechTreeGraph
    let snapshot: TechTreeLayoutSnapshot
    let masteredIDs: Set<String>
    let inProgressIDs: Set<String>
    let bookmarkedIDs: Set<String>
    let completedUnitCountsByNode: [String: Int]
    let isAllKnowledgeConquered: Bool
    let showDenseStarLabels: Bool
    let selectedNodeID: String?
    let focusNodeID: String?
    let ancestorIDs: Set<String>
    let descendantIDs: Set<String>
    let searchMatchedIDs: Set<String>
    let domainFilter: TechTreeDomain?
    let isDark: Bool
    let onSelectNode: (String) -> Void

    static func == (lhs: TechTreeStarMapContentView, rhs: TechTreeStarMapContentView) -> Bool {
        lhs.graph.id == rhs.graph.id
            && lhs.graph.revision == rhs.graph.revision
            && lhs.graph.nodes.count == rhs.graph.nodes.count
            && lhs.snapshot == rhs.snapshot
            && lhs.masteredIDs == rhs.masteredIDs
            && lhs.inProgressIDs == rhs.inProgressIDs
            && lhs.bookmarkedIDs == rhs.bookmarkedIDs
            && lhs.completedUnitCountsByNode == rhs.completedUnitCountsByNode
            && lhs.isAllKnowledgeConquered == rhs.isAllKnowledgeConquered
            && lhs.showDenseStarLabels == rhs.showDenseStarLabels
            && lhs.selectedNodeID == rhs.selectedNodeID
            && lhs.focusNodeID == rhs.focusNodeID
            && lhs.ancestorIDs == rhs.ancestorIDs
            && lhs.descendantIDs == rhs.descendantIDs
            && lhs.searchMatchedIDs == rhs.searchMatchedIDs
            && lhs.domainFilter == rhs.domainFilter
            && lhs.isDark == rhs.isDark
    }

    var body: some View {
        let nodeByID = Dictionary(uniqueKeysWithValues: graph.nodes.map { ($0.id, $0) })
        let isCloudMode = (snapshot.direction == .concentricCloud)

        ZStack(alignment: .topLeading) {
            Canvas { ctx, size in
                if isCloudMode {
                    drawConcentricCloudAstrolabe(in: &ctx, canvasSize: size)
                } else {
                    drawTierBands(in: &ctx, canvasSize: size)
                    drawDomainZones(in: &ctx)
                }
                drawEdges(in: &ctx)
            }
            .frame(width: snapshot.canvasSize.width, height: snapshot.canvasSize.height)
            .allowsHitTesting(false)

            // 节点交互层：星云模式下采用 Obsidian 式彩色星点；横/纵模式下使用精装详情印章卡
            ForEach(snapshot.nodeLayouts) { layout in
                if let node = nodeByID[layout.nodeID] {
                    let status = graph.unlockState(
                        for: node.id,
                        masteredIDs: masteredIDs,
                        inProgressIDs: inProgressIDs
                    )
                    let totalU = max(1, node.resolvedKnowledgeUnits.count)
                    let doneU = status == .mastered ? totalU : (completedUnitCountsByNode[node.id] ?? 0)
                    let isFocus = (focusNodeID == node.id)
                    let isAncestor = ancestorIDs.contains(node.id)
                    let isDescendant = descendantIDs.contains(node.id)
                    let isSearchMatch = searchMatchedIDs.contains(node.id)
                    let isDimmed = (domainFilter != nil && node.domain != domainFilter)
                        && !isFocus && !isAncestor && !isDescendant && !isSearchMatch

                    if isCloudMode {
                        let showLabel = showDenseStarLabels
                            || isFocus
                            || isAncestor
                            || isDescendant
                            || isSearchMatch
                            || node.stage == .frontierHorizon
                            || (node.isMilestone && !isDimmed)
                        TechTreeStarDotButton(
                            node: node,
                            status: status,
                            completedUnits: doneU,
                            totalUnits: totalU,
                            showLabel: showLabel,
                            isSelected: selectedNodeID == node.id,
                            isAncestorHighlighted: isAncestor,
                            isDescendantHighlighted: isDescendant,
                            isSearchMatched: isSearchMatch,
                            isBookmarked: bookmarkedIDs.contains(node.id),
                            isDimmed: isDimmed
                        ) {
                            onSelectNode(node.id)
                        }
                        .frame(width: layout.size.width, height: layout.size.height)
                        .position(layout.position)
                    } else {
                        TechTreeNodeSealButton(
                            node: node,
                            status: status,
                            completedUnits: doneU,
                            totalUnits: totalU,
                            isSelected: selectedNodeID == node.id,
                            isAncestorHighlighted: isAncestor,
                            isDescendantHighlighted: isDescendant,
                            isSearchMatched: isSearchMatch,
                            isBookmarked: bookmarkedIDs.contains(node.id),
                            isDimmed: isDimmed,
                            isDark: isDark
                        ) {
                            onSelectNode(node.id)
                        }
                        .frame(width: layout.size.width, height: layout.size.height)
                        .position(layout.position)
                    }
                }
            }
        }
        .frame(width: snapshot.canvasSize.width, height: snapshot.canvasSize.height)
    }

    private func drawConcentricCloudAstrolabe(in ctx: inout GraphicsContext, canvasSize: CGSize) {
        let center = snapshot.cloudCenter ?? CGPoint(x: canvasSize.width * 0.5, y: canvasSize.height * 0.5)
        let horizonColor = isAllKnowledgeConquered ? Color(hexString: "#FACC15") : YuewenAtelierTokens.vermilionAmber
        let horizonR = max(240, snapshot.outerHorizonRadius)
        let unchartedOuterR = horizonR + 180.0

        // 0. 绘制细微天文背景星尘（确定性伪随机点阵，营造真正星图深空质感）
        for idx in 0..<180 {
            let h1 = Double((idx * 73856093) ^ 19349663)
            let ang = h1.truncatingRemainder(dividingBy: 360.0) * Double.pi / 180.0
            let radFrac = 0.14 + Double(((idx * 83492791) % 1000)) / 1000.0 * 0.94
            let r = horizonR * CGFloat(radFrac)
            let pt = CGPoint(x: center.x + cos(ang) * r, y: center.y + sin(ang) * r)
            let sz: CGFloat = (idx % 7 == 0) ? 2.4 : 1.3
            ctx.fill(
                Path(ellipseIn: CGRect(x: pt.x - sz * 0.5, y: pt.y - sz * 0.5, width: sz, height: sz)),
                with: .color(Color.white.opacity((idx % 5 == 0) ? 0.35 : 0.15))
            )
        }

        // 1. 9 大专业领域彩色星云扇区底晕（不同学科区域使用截然不同的星图星云主色调）
        for sector in snapshot.cloudSectors {
            let sectorAccent = Color(hexString: sector.accentHex)
            let isFilteredActive = (domainFilter == nil || domainFilter == sector.domain)
            let startDeg = Angle(radians: sector.startAngleRadians)
            let endDeg = Angle(radians: sector.endAngleRadians)
            let innerNebulaR: CGFloat = 115.0

            var wedge = Path()
            wedge.addArc(center: center, radius: innerNebulaR, startAngle: startDeg, endAngle: endDeg, clockwise: false)
            wedge.addArc(center: center, radius: horizonR, startAngle: endDeg, endAngle: startDeg, clockwise: true)
            wedge.closeSubpath()

            let washOpacity: Double = {
                if domainFilter == sector.domain { return 0.17 }
                return isFilteredActive ? 0.085 : 0.02
            }()
            ctx.fill(wedge, with: .color(sectorAccent.opacity(washOpacity)))

            // 扇区外沿弧线彩带与中心方位星芒线
            var rimArc = Path()
            rimArc.addArc(center: center, radius: horizonR - 3, startAngle: startDeg, endAngle: endDeg, clockwise: false)
            ctx.stroke(rimArc, with: .color(sectorAccent.opacity(isFilteredActive ? 0.65 : 0.16)), style: StrokeStyle(lineWidth: 2.6, lineCap: .butt))

            let angle = sector.centerAngleRadians
            let innerPt = CGPoint(x: center.x + cos(angle) * innerNebulaR, y: center.y + sin(angle) * innerNebulaR)
            let rimPt = CGPoint(x: center.x + cos(angle) * horizonR, y: center.y + sin(angle) * horizonR)
            let deepSpacePt = CGPoint(x: center.x + cos(angle) * unchartedOuterR, y: center.y + sin(angle) * unchartedOuterR)

            var ray = Path()
            ray.move(to: innerPt)
            ray.addLine(to: rimPt)
            ctx.stroke(ray, with: .color(sectorAccent.opacity(isFilteredActive ? 0.22 : 0.06)), style: StrokeStyle(lineWidth: 1.0, dash: [4, 6]))

            var deepRay = Path()
            deepRay.move(to: rimPt)
            deepRay.addLine(to: deepSpacePt)
            ctx.stroke(deepRay, with: .color((isAllKnowledgeConquered ? horizonColor : sectorAccent).opacity(isAllKnowledgeConquered ? 0.78 : 0.28)), style: StrokeStyle(lineWidth: isAllKnowledgeConquered ? 2.2 : 1.1, dash: [8, 7]))

            // 扇区分界子午线
            var sep = Path()
            sep.move(to: CGPoint(x: center.x + cos(sector.startAngleRadians) * innerNebulaR, y: center.y + sin(sector.startAngleRadians) * innerNebulaR))
            sep.addLine(to: CGPoint(x: center.x + cos(sector.startAngleRadians) * horizonR, y: center.y + sin(sector.startAngleRadians) * horizonR))
            ctx.stroke(sep, with: .color(Color.white.opacity(0.14)), style: StrokeStyle(lineWidth: 0.9, dash: [5, 7]))

            // 领域星座名牌沿外环周长排布
            let labelR = horizonR + 54.0
            let labelPos = CGPoint(x: center.x + cos(angle) * labelR, y: center.y + sin(angle) * labelR)
            let domLabel = Text("\(sector.title) · \(sector.nodeCount)")
                .font(.system(size: 14.5, weight: .bold, design: .serif))
                .foregroundStyle(sectorAccent.opacity(isFilteredActive ? 0.96 : 0.28))
            ctx.draw(domLabel, at: labelPos, anchor: .center)
        }

        // 2. 六大学段轨道同心圈（小学 -> 初中 -> 高中 -> 本科 -> 研博 -> 最外层边界）
        for ring in snapshot.concentricRings {
            let rect = CGRect(
                x: center.x - ring.radius,
                y: center.y - ring.radius,
                width: ring.radius * 2.0,
                height: ring.radius * 2.0
            )
            let ringCol = ring.isOutermostHorizon
                ? horizonColor.opacity(0.75)
                : Color.white.opacity(0.16)
            ctx.stroke(
                Path(ellipseIn: rect),
                with: .color(ringCol),
                style: StrokeStyle(lineWidth: ring.isOutermostHorizon ? 2.2 : 1.0, dash: ring.isOutermostHorizon ? [] : [5, 7])
            )
            let ringTag = Text(ring.stage.shortTitle)
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundStyle(ring.isOutermostHorizon ? horizonColor : Color.white.opacity(0.56))
            ctx.draw(ringTag, at: CGPoint(x: center.x, y: center.y - ring.radius + 11), anchor: .center)
        }

        // 3. 最外层「已知人类教科书边界」主光环 + 外部「真正人类未至区域」标识
        let horizonCircle = CGRect(x: center.x - horizonR, y: center.y - horizonR, width: horizonR * 2.0, height: horizonR * 2.0)
        ctx.stroke(
            Path(ellipseIn: horizonCircle),
            with: .color(horizonColor.opacity(isAllKnowledgeConquered ? 0.96 : 0.72)),
            style: StrokeStyle(lineWidth: isAllKnowledgeConquered ? 4.2 : 2.4, dash: isAllKnowledgeConquered ? [] : [14, 9])
        )

        let horizonTopBanner = Text(
            isAllKnowledgeConquered
                ? "★ 人类已知教科书最外层边界已全部打通 · 可触碰真正人类未至区域 ★"
                : "KNOWN HUMAN CURRICULUM HORIZON · 已知世界最外层边界"
        )
        .font(.system(size: 15, weight: .black, design: .serif))
        .foregroundStyle(horizonColor)
        ctx.draw(horizonTopBanner, at: CGPoint(x: center.x, y: center.y - horizonR - 22), anchor: .center)

        let horizonBottomBanner = Text("THE UNCHARTED FRONTIER · 真正人类未至区域")
            .font(.system(size: 13.5, weight: .bold, design: .monospaced))
            .foregroundStyle(horizonColor.opacity(0.86))
        ctx.draw(horizonBottomBanner, at: CGPoint(x: center.x, y: center.y + horizonR + 24), anchor: .center)

        // 4. 中心人类启蒙原点
        let coreCircle = CGRect(x: center.x - 95, y: center.y - 95, width: 190, height: 190)
        ctx.fill(Path(ellipseIn: coreCircle), with: .color(horizonColor.opacity(0.08)))
        ctx.stroke(Path(ellipseIn: coreCircle), with: .color(horizonColor.opacity(0.45)), lineWidth: 1.4)
        let coreZh = Text("启蒙原点")
            .font(.system(size: 14, weight: .bold, design: .serif))
            .foregroundStyle(YuewenAtelierTokens.warmApricotPaper)
        let coreEn = Text("CORE SPARK")
            .font(.system(size: 11, weight: .semibold, design: .monospaced))
            .foregroundStyle(YuewenAtelierTokens.warmApricotMuted)
        ctx.draw(coreZh, at: CGPoint(x: center.x, y: center.y - 9), anchor: .center)
        ctx.draw(coreEn, at: CGPoint(x: center.x, y: center.y + 9), anchor: .center)
    }

    private func drawTierBands(in ctx: inout GraphicsContext, canvasSize: CGSize) {
        let bandFill = isDark
            ? YuewenAtelierTokens.deepAtelierEmerald.opacity(0.24)
            : YuewenAtelierTokens.warmApricotMuted.opacity(0.32)
        let borderCol = YuewenAtelierTokens.emeraldSpineBorder.opacity(0.35)
        let labelColor = isDark ? YuewenAtelierTokens.vermilionAmber : YuewenAtelierTokens.deepAtelierEmerald

        for band in snapshot.tierBands {
            if band.layer % 2 == 0 {
                ctx.fill(Path(band.frame), with: .color(bandFill))
            }
            var divider = Path()
            if snapshot.direction == .leftToRight {
                divider.move(to: CGPoint(x: band.frame.maxX, y: band.frame.minY))
                divider.addLine(to: CGPoint(x: band.frame.maxX, y: band.frame.maxY))
            } else {
                divider.move(to: CGPoint(x: band.frame.minX, y: band.frame.maxY))
                divider.addLine(to: CGPoint(x: band.frame.maxX, y: band.frame.maxY))
            }
            ctx.stroke(divider, with: .color(borderCol), style: StrokeStyle(lineWidth: 0.9, dash: [5, 5]))

            let titleText = Text("\(band.title) · \(band.subtitle)")
                .font(.system(size: 13, weight: .bold, design: .serif))
                .foregroundStyle(labelColor.opacity(0.88))
            let anchorPt = snapshot.direction == .leftToRight
                ? CGPoint(x: band.frame.midX, y: band.frame.minY + 18)
                : CGPoint(x: band.frame.minX + 18, y: band.frame.minY + 18)
            ctx.draw(titleText, at: anchorPt, anchor: snapshot.direction == .leftToRight ? .center : .topLeading)
        }
    }

    private func drawDomainZones(in ctx: inout GraphicsContext) {
        for zone in snapshot.domainZones {
            let accent = Color(hexString: zone.accentHex)
            let isFilteredActive = (domainFilter == nil || domainFilter == zone.domain)
            let strokeOpacity: Double = isFilteredActive ? 0.34 : 0.08
            ctx.stroke(
                Path(zone.frame),
                with: .color(accent.opacity(strokeOpacity)),
                lineWidth: domainFilter == zone.domain ? 1.8 : 0.9
            )

            let label = Text("\(zone.title) (\(zone.nodeCount))")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(accent.opacity(isFilteredActive ? 0.9 : 0.3))
            ctx.draw(label, at: CGPoint(x: zone.frame.minX + 12, y: zone.frame.minY + 12), anchor: .topLeading)
        }
    }

    private func drawEdges(in ctx: inout GraphicsContext) {
        let nodeByID = Dictionary(uniqueKeysWithValues: graph.nodes.map { ($0.id, $0) })
        let hasFocus = (focusNodeID != nil)
        let isCloud = (snapshot.direction == .concentricCloud)

        for edge in snapshot.edgeLayouts {
            let fromNode = nodeByID[edge.fromID]
            let sourceAccent = fromNode.map { Color(hexString: $0.domain.accentHex) } ?? Color(hexString: "#52B788")
            let isUpstream = hasFocus && (
                (ancestorIDs.contains(edge.fromID) && (ancestorIDs.contains(edge.toID) || edge.toID == focusNodeID))
            )
            let isDownstream = hasFocus && (
                ((edge.fromID == focusNodeID || descendantIDs.contains(edge.fromID)) && descendantIDs.contains(edge.toID))
            )
            let bothMastered = masteredIDs.contains(edge.fromID) && masteredIDs.contains(edge.toID)
            let matchesDomain: Bool = {
                guard let filter = domainFilter else { return true }
                return fromNode?.domain == filter || nodeByID[edge.toID]?.domain == filter
            }()

            let edgeColor: Color
            let lineWidth: CGFloat
            let dash: [CGFloat]

            if isUpstream {
                edgeColor = YuewenAtelierTokens.vermilionAmber
                lineWidth = isCloud ? 3.2 : 4.6
                dash = []
            } else if isDownstream {
                edgeColor = Color(hexString: "#3ECF8E")
                lineWidth = isCloud ? 3.0 : 4.2
                dash = []
            } else if bothMastered {
                edgeColor = sourceAccent.opacity(matchesDomain ? (isCloud ? 0.88 : 0.85) : 0.14)
                lineWidth = isCloud ? 2.2 : 3.4
                dash = []
            } else if hasFocus {
                edgeColor = sourceAccent.opacity(matchesDomain ? 0.14 : 0.04)
                lineWidth = isCloud ? 0.9 : 2.0
                dash = edge.isCrossDomain ? [5, 5] : []
            } else {
                let isAvailableFrontier = masteredIDs.contains(edge.fromID) || (fromNode?.prerequisiteIDs.isEmpty == true)
                if edge.isCrossDomain {
                    edgeColor = sourceAccent.opacity(matchesDomain ? (isCloud ? 0.28 : 0.44) : 0.06)
                    lineWidth = isCloud ? 1.2 : 2.8
                    dash = isCloud ? [4, 5] : [8, 6]
                } else if isAvailableFrontier {
                    edgeColor = sourceAccent.opacity(matchesDomain ? (isCloud ? 0.46 : 0.56) : 0.10)
                    lineWidth = isCloud ? 1.6 : 3.2
                    dash = []
                } else {
                    edgeColor = sourceAccent.opacity(matchesDomain ? (isCloud ? 0.24 : 0.34) : 0.06)
                    lineWidth = isCloud ? 1.15 : 2.8
                    dash = []
                }
            }

            var path = Path()
            path.move(to: edge.fromPoint)
            path.addCurve(to: edge.toPoint, control1: edge.control1, control2: edge.control2)
            ctx.stroke(path, with: .color(edgeColor), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, dash: dash))

            // 仅在横脉/纵梯矩形连线模式与星云高亮聚焦态绘制精致小箭头，星云全图保持纯净 Obsidian 星轨感
            if !isCloud || isUpstream || isDownstream {
                let tangent = CGPoint(x: edge.toPoint.x - edge.control2.x, y: edge.toPoint.y - edge.control2.y)
                let len = hypot(tangent.x, tangent.y)
                if len > 0.1 {
                    let ux = tangent.x / len
                    let uy = tangent.y / len
                    let arrowLen: CGFloat = isCloud ? 9.0 : ((isUpstream || isDownstream) ? 12.5 : 9.5)
                    let p1 = CGPoint(
                        x: edge.toPoint.x - ux * arrowLen + uy * (arrowLen * 0.45),
                        y: edge.toPoint.y - uy * arrowLen - ux * (arrowLen * 0.45)
                    )
                    let p2 = CGPoint(
                        x: edge.toPoint.x - ux * arrowLen - uy * (arrowLen * 0.45),
                        y: edge.toPoint.y - uy * arrowLen + ux * (arrowLen * 0.45)
                    )
                    var arrow = Path()
                    arrow.move(to: edge.toPoint)
                    arrow.addLine(to: p1)
                    arrow.addLine(to: p2)
                    arrow.closeSubpath()
                    ctx.fill(arrow, with: .color(edgeColor))
                }
            }
        }
    }
}

/// Obsidian 式彩色星云发光星点节点（节点用点表示，缩放聚焦时平滑显现清晰标题，点击开启教科书清单打怪抽屉）。
private struct TechTreeStarDotButton: View {
    let node: TechTreeNode
    let status: TechTreeNodeStatus
    let completedUnits: Int
    let totalUnits: Int
    let showLabel: Bool
    let isSelected: Bool
    let isAncestorHighlighted: Bool
    let isDescendantHighlighted: Bool
    let isSearchMatched: Bool
    let isBookmarked: Bool
    let isDimmed: Bool
    let action: () -> Void

    var body: some View {
        let domainAccent = Color(hexString: node.domain.accentHex)
        let isHorizon = (node.stage == .frontierHorizon)
        let dotDiameter: CGFloat = isHorizon ? 22 : (node.isMilestone ? 18 : 13.5)
        let ratio = totalUnits > 0 ? CGFloat(min(1.0, max(0.0, Double(completedUnits) / Double(totalUnits)))) : 0

        let ringStrokeColor: Color = {
            if isSelected || isSearchMatched { return Color.white }
            if isAncestorHighlighted { return YuewenAtelierTokens.vermilionAmber }
            if isDescendantHighlighted { return Color(hexString: "#3ECF8E") }
            if status == .mastered { return Color(hexString: "#3ECF8E") }
            if isHorizon { return YuewenAtelierTokens.vermilionAmber }
            return domainAccent
        }()

        let coreFillColor: Color = {
            if status == .mastered { return domainAccent }
            if status == .inProgress { return domainAccent.opacity(0.88) }
            if status == .available || isHorizon { return domainAccent.opacity(0.76) }
            return domainAccent.opacity(0.32)
        }()

        Button(action: action) {
            ZStack {
                // 外层星晕
                if status == .mastered || isSelected || isHorizon || isSearchMatched {
                    Circle()
                        .fill(ringStrokeColor.opacity(isSelected ? 0.34 : 0.22))
                        .frame(width: dotDiameter + 14, height: dotDiameter + 14)
                }

                // 研习中环形定量进度条
                if status == .inProgress && ratio > 0 {
                    Circle()
                        .stroke(Color.white.opacity(0.18), lineWidth: 2.2)
                        .frame(width: dotDiameter + 7, height: dotDiameter + 7)
                    Circle()
                        .trim(from: 0, to: ratio)
                        .stroke(YuewenAtelierTokens.vermilionAmber, style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .frame(width: dotDiameter + 7, height: dotDiameter + 7)
                }

                // 选中/前沿/高亮星轨外圈
                if isSelected || isAncestorHighlighted || isDescendantHighlighted || isSearchMatched || isHorizon {
                    Circle()
                        .stroke(ringStrokeColor, lineWidth: isSelected ? 2.2 : 1.5)
                        .frame(width: dotDiameter + 8, height: dotDiameter + 8)
                }

                // 主体星点
                Circle()
                    .fill(coreFillColor)
                    .frame(width: dotDiameter, height: dotDiameter)
                    .overlay(
                        Circle()
                            .stroke(Color.white.opacity(status == .locked ? 0.22 : 0.65), lineWidth: 0.9)
                    )

                if status == .mastered {
                    Circle()
                        .fill(Color.white.opacity(0.92))
                        .frame(width: 4.5, height: 4.5)
                } else if isBookmarked {
                    Image(systemName: "star.fill")
                        .font(.system(size: 7, weight: .bold))
                        .foregroundStyle(Color.white)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .overlay(alignment: .bottom) {
                if showLabel {
                    Text(node.title)
                        .font(.system(size: (isSelected || isHorizon) ? 10.5 : 9.5, weight: (isSelected || isHorizon) ? .bold : .semibold))
                        .foregroundStyle(isSelected ? Color.white : Color.white.opacity(isDimmed ? 0.25 : 0.88))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            Capsule()
                                .fill(Color.black.opacity(isSelected ? 0.82 : 0.56))
                                .overlay(
                                    Capsule().stroke(
                                        (isSelected ? YuewenAtelierTokens.vermilionAmber : domainAccent).opacity(0.55),
                                        lineWidth: 0.6
                                    )
                                )
                        )
                        .offset(y: 19)
                        .allowsHitTesting(false)
                }
            }
        }
        .buttonStyle(.plain)
        .opacity(isDimmed ? 0.20 : 1.0)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(node.title)，\(node.domain.shortTitle)，\(node.stage.shortTitle)，\(completedUnits)/\(totalUnits)，\(status.title)")
        .accessibilityIdentifier("techtree.node.\(node.id)")
    }
}

private struct TechTreeNodeSealButton: View {
    let node: TechTreeNode
    let status: TechTreeNodeStatus
    let completedUnits: Int
    let totalUnits: Int
    let isSelected: Bool
    let isAncestorHighlighted: Bool
    let isDescendantHighlighted: Bool
    let isSearchMatched: Bool
    let isBookmarked: Bool
    let isDimmed: Bool
    let isDark: Bool
    let action: () -> Void

    var body: some View {
        let domainAccent = Color(hexString: node.domain.accentHex)
        let shape = YuewenAtelierTokens.chamferShape(
            topLeading: 1.5,
            topTrailing: node.isMilestone ? 11 : 7,
            bottomTrailing: 1.5,
            bottomLeading: node.isMilestone ? 7 : 5
        )
        let unitRatio = totalUnits > 0 ? min(1.0, max(0.0, Double(completedUnits) / Double(totalUnits))) : 0.0

        let bgColor: Color = {
            if status == .mastered {
                return isDark ? Color(red: 0.086, green: 0.255, blue: 0.184) : Color(red: 0.914, green: 0.961, blue: 0.933)
            }
            if node.stage == .frontierHorizon {
                return isDark ? Color(red: 0.15, green: 0.13, blue: 0.09) : Color(red: 0.98, green: 0.94, blue: 0.87)
            }
            if isSelected {
                return isDark ? YuewenAtelierTokens.deepAtelierEmerald : YuewenAtelierTokens.warmApricotPaper
            }
            return isDark ? YuewenAtelierTokens.deepAtelierEmerald.opacity(0.92) : YuewenAtelierTokens.warmApricotPaper
        }()

        let borderColor: Color = {
            if isSelected || isSearchMatched { return YuewenAtelierTokens.vermilionAmber }
            if isAncestorHighlighted { return YuewenAtelierTokens.vermilionAmber.opacity(0.9) }
            if isDescendantHighlighted { return Color(hexString: "#33A271") }
            if status == .mastered { return Color(hexString: "#33A271") }
            if status == .inProgress { return Color(hexString: "#D99B16") }
            if node.stage == .frontierHorizon { return YuewenAtelierTokens.vermilionAmber.opacity(0.85) }
            if status == .available { return domainAccent.opacity(0.85) }
            return isDark ? YuewenAtelierTokens.emeraldSpineBorder.opacity(0.55) : YuewenAtelierTokens.deepAtelierEmerald.opacity(0.24)
        }()

        let textPrimary = isDark ? YuewenAtelierTokens.warmApricotPaper : YuewenAtelierTokens.deepAtelierEmerald
        let textSecondary = isDark ? YuewenAtelierTokens.warmApricotMuted.opacity(0.8) : YuewenAtelierTokens.deepAtelierEmerald.opacity(0.66)

        Button(action: action) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Image(systemName: statusIconName)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(statusColor(domainAccent: domainAccent))
                    Text(node.domain.shortTitle)
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(domainAccent)
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    if isBookmarked {
                        Image(systemName: "star.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                    }
                    Text("\(completedUnits)/\(totalUnits)")
                        .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(completedUnits > 0 ? Color(hexString: "#33A271") : textSecondary)
                }

                Text(node.title)
                    .font(YuewenFonts.displaySerif(size: 12, bold: true))
                    .foregroundStyle(textPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                Spacer(minLength: 0)

                HStack(spacing: 4) {
                    Text(node.stage.shortTitle)
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(node.stage == .frontierHorizon ? YuewenAtelierTokens.vermilionAmber : textSecondary)
                    Spacer()
                    Text("\(node.estimatedHours)h")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundStyle(textSecondary)
                }

                GeometryReader { pGeo in
                    ZStack(alignment: .leading) {
                        Rectangle().fill(textSecondary.opacity(0.18))
                        Rectangle()
                            .fill(status == .mastered ? Color(hexString: "#33A271") : YuewenAtelierTokens.vermilionAmber)
                            .frame(width: max(0, pGeo.size.width * unitRatio))
                    }
                }
                .frame(height: 2.5)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(
                shape
                    .fill(bgColor)
                    .overlay(shape.strokeBorder(borderColor, lineWidth: (isSelected || isAncestorHighlighted || isDescendantHighlighted || isSearchMatched) ? 2.0 : 1.0))
                    .overlay(alignment: .leading) {
                        Rectangle()
                            .fill(domainAccent)
                            .frame(width: 3)
                            .padding(.vertical, 7)
                    }
            )
            .opacity(isDimmed ? 0.24 : (status == .locked && !isSelected && !isAncestorHighlighted && !isDescendantHighlighted ? 0.72 : 1.0))
            .shadow(color: Color.black.opacity(isSelected ? 0.35 : 0.16), radius: isSelected ? 6 : 2.5, y: 2)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(node.title)，\(node.domain.shortTitle)，\(node.stage.shortTitle)，\(completedUnits)/\(totalUnits)，\(status.title)")
        .accessibilityIdentifier("techtree.node.\(node.id)")
    }

    private var statusIconName: String {
        switch status {
        case .mastered: return "checkmark.seal.fill"
        case .inProgress: return "flame.fill"
        case .available: return "circle.inset.filled"
        case .locked: return "lock.fill"
        }
    }

    private func statusColor(domainAccent: Color) -> Color {
        switch status {
        case .mastered: return Color(hexString: "#33A271")
        case .inProgress: return Color(hexString: "#D99B16")
        case .available: return domainAccent
        case .locked: return YuewenTheme.Colors.secondaryText
        }
    }
}

// MARK: - 多格式科技树大纲自主导入向导（JSON / CSV / OPML / Markdown）

private struct TechTreeImportWizardSheet: View {
    @Bindable var model: PrototypeWorkspaceModel
    let onImported: (TechTreeGraph) -> Void
    let onClose: () -> Void

    @State private var selectedFormatHint: TechTreeImportFormat = .markdown
    @State private var customGraphTitle: String = ""
    @State private var rawOutlineText: String = Self.sampleMarkdownTemplate
    @State private var previewResult: TechTreeImportResult?
    @State private var localErrorText: String?
    @State private var showFilePicker: Bool = false
    @State private var isImporting: Bool = false

    @Environment(\.colorScheme) private var colorScheme

    private static let allowedImportTypes: [UTType] = {
        var types: [UTType] = [.json, .commaSeparatedText, .xml, .plainText]
        if let opml = UTType(filenameExtension: "opml") { types.append(opml) }
        if let md = UTType(filenameExtension: "md") { types.append(md) }
        return types
    }()

    var body: some View {
        let isDark = (colorScheme == .dark)
        let titleColor = isDark ? YuewenAtelierTokens.warmApricotPaper : YuewenAtelierTokens.deepAtelierEmerald

        VStack(spacing: 0) {
            HStack(spacing: 10) {
                importChamferButton(
                    title: "关闭",
                    icon: "xmark",
                    primary: false,
                    identifier: "techtree.import.closeBtn"
                ) {
                    onClose()
                }

                Spacer(minLength: 8)

                VStack(spacing: 1) {
                    Text("导入学习科技树")
                        .font(YuewenFonts.displaySerif(size: 16, bold: true))
                        .foregroundStyle(titleColor)
                    Text("JSON · CSV · OPML · MARKDOWN")
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                }

                Spacer(minLength: 8)

                YuewenBadge(selectedFormatHint.displayName, tint: YuewenAtelierTokens.vermilionAmber, filled: false)
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 10)

            SwissRule(axis: .horizontal, weight: 0.9, color: YuewenTheme.Colors.hairlineBorder)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    YuewenAtelierSectionCard(
                        title: "自主导入学习科技树大纲",
                        subtitle: "支持 JSON / CSV / OPML / Markdown · 两遍扫描与前向引用校验",
                        badge: "DAG VALIDATED",
                        accentTint: YuewenAtelierTokens.vermilionAmber
                    ) {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 8) {
                                importChamferButton(
                                    title: "从文件导入 (.json/.csv/.opml/.md)",
                                    icon: "doc.badge.plus",
                                    primary: true,
                                    identifier: "techtree.import.fileBtn"
                                ) {
                                    showFilePicker = true
                                }

                                Spacer()

                                importChamferButton(
                                    title: "粘贴剪贴板",
                                    icon: "doc.on.clipboard",
                                    primary: false,
                                    identifier: "techtree.import.pasteBtn"
                                ) {
                                    if let clip = UIPasteboard.general.string, !clip.isEmpty {
                                        rawOutlineText = clip
                                        runLocalValidationPreview()
                                    }
                                }
                            }

                            Text("快速填充示范模板（也可直接编辑下方文本）：")
                                .font(.caption)
                                .foregroundStyle(YuewenTheme.Colors.secondaryText)

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    templateFillButton("JSON 模板", format: .json, template: Self.sampleJSONTemplate)
                                    templateFillButton("CSV 模板", format: .csv, template: Self.sampleCSVTemplate)
                                    templateFillButton("OPML 模板", format: .opml, template: Self.sampleOPMLTemplate)
                                    templateFillButton("Markdown 模板", format: .markdown, template: Self.sampleMarkdownTemplate)
                                }
                            }
                        }
                    }

                    YuewenAtelierSectionCard(
                        title: "大纲内容与校验预览",
                        badge: selectedFormatHint.displayName,
                        accentTint: YuewenTheme.Colors.botanicalEmerald
                    ) {
                        VStack(alignment: .leading, spacing: 10) {
                            TextField("可选：自定义科技树名称（留空则自动提取）", text: $customGraphTitle)
                                .font(YuewenFonts.humanistUI(size: 13, weight: .medium))
                                .textFieldStyle(.plain)
                                .padding(9)
                                .background(
                                    YuewenAtelierTokens.chamferShape(topLeading: 1, topTrailing: 5, bottomTrailing: 1, bottomLeading: 3)
                                        .fill(YuewenTheme.Colors.botanicalVeil.opacity(0.6))
                                        .overlay(
                                            YuewenAtelierTokens.chamferShape(topLeading: 1, topTrailing: 5, bottomTrailing: 1, bottomLeading: 3)
                                                .strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.9)
                                        )
                                )
                                .accessibilityIdentifier("techtree.import.titleField")

                            TextEditor(text: $rawOutlineText)
                                .font(.system(size: 12, design: .monospaced))
                                .scrollContentBackground(.hidden)
                                .frame(minHeight: 200, maxHeight: 280)
                                .padding(8)
                                .background(
                                    YuewenAtelierTokens.chamferShape(topLeading: 1, topTrailing: 6, bottomTrailing: 1, bottomLeading: 4)
                                        .fill(YuewenTheme.Colors.botanicalVeil.opacity(0.48))
                                        .overlay(
                                            YuewenAtelierTokens.chamferShape(topLeading: 1, topTrailing: 6, bottomTrailing: 1, bottomLeading: 4)
                                                .strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.9)
                                        )
                                )
                                .accessibilityIdentifier("techtree.import.textEditor")

                            HStack(spacing: 10) {
                                importChamferButton(
                                    title: "校验与预览",
                                    icon: "checkmark.shield",
                                    primary: false,
                                    identifier: "techtree.import.previewBtn"
                                ) {
                                    runLocalValidationPreview()
                                }

                                Spacer()

                                importChamferButton(
                                    title: isImporting ? "正在导入…" : "确认导入并切换星图",
                                    icon: "arrow.down.doc.fill",
                                    primary: true,
                                    disabled: isImporting,
                                    identifier: "techtree.import.confirmBtn"
                                ) {
                                    Task { await performImportFromEditor() }
                                }
                            }
                        }
                    }

                    if let errorMsg = localErrorText ?? model.techTreeImportError {
                        YuewenAtelierSectionCard(
                            title: "导入校验未通过",
                            badge: "ERROR",
                            accentTint: YuewenTheme.Colors.swissRed
                        ) {
                            Text(errorMsg)
                                .font(YuewenFonts.humanistUI(size: 12.5, weight: .medium))
                                .foregroundStyle(YuewenTheme.Colors.swissRed)
                        }
                        .accessibilityIdentifier("techtree.import.errorBanner")
                    }

                    if let preview = previewResult {
                        YuewenAtelierSectionCard(
                            title: "校验通过 · \(preview.graph.title)",
                            subtitle: "格式：\(preview.detectedFormat.displayName)",
                            badge: "\(preview.graph.nodes.count) 节点",
                            accentTint: Color(hexString: "#33A271")
                        ) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("起点节点 \(preview.report.rootNodeIDs.count) 个 · 有向依赖边 \(preview.report.edgeCount) 条 · 前沿终点 \(preview.report.frontierNodeIDs.count) 个")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(YuewenTheme.Colors.primaryText)

                                if !preview.warnings.isEmpty {
                                    VStack(alignment: .leading, spacing: 4) {
                                        ForEach(preview.warnings, id: \.self) { warning in
                                            Text("⚠ \(warning)")
                                                .font(.caption)
                                                .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                                        }
                                    }
                                    .accessibilityIdentifier("techtree.import.warningsBanner")
                                }
                            }
                        }
                        .accessibilityIdentifier("techtree.import.previewCard")
                    }
                }
                .padding(16)
            }
            .scrollContentBackground(.hidden)
        }
        .atelierSheetSurface(showsTopAccentBar: true)
        .fileImporter(
            isPresented: $showFilePicker,
            allowedContentTypes: Self.allowedImportTypes,
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                let accessed = url.startAccessingSecurityScopedResource()
                defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                if let data = try? Data(contentsOf: url) {
                    Task {
                        isImporting = true
                        let outcome = await model.importTechTreeOutline(
                            data: data,
                            fileNameHint: url.lastPathComponent,
                            graphTitle: customGraphTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : customGraphTitle
                        )
                        isImporting = false
                        switch outcome {
                        case .success(let graph):
                            localErrorText = nil
                            onImported(graph)
                        case .failure(let err):
                            localErrorText = err.localizedDescription
                        }
                    }
                } else {
                    localErrorText = "无法读取所选文件内容，请确认文件权限与编码。"
                }
            case .failure(let err):
                localErrorText = err.localizedDescription
            }
        }
    }

    private func importChamferButton(
        title: String,
        icon: String,
        primary: Bool,
        disabled: Bool = false,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        let isDark = (colorScheme == .dark)
        let shape = ArchitecturalChamferShape(
            topLeading: 1,
            topTrailing: YuewenMath.fib8,
            bottomTrailing: 1,
            bottomLeading: YuewenMath.fib5
        )
        let fillColor: Color = primary
            ? YuewenAtelierTokens.vermilionAmber
            : (isDark ? YuewenAtelierTokens.deepAtelierEmerald : YuewenAtelierTokens.warmApricotMuted.opacity(0.75))
        let strokeColor: Color = primary
            ? YuewenAtelierTokens.warmApricotPaper.opacity(0.50)
            : YuewenAtelierTokens.emeraldSpineBorder.opacity(0.85)
        let fgColor: Color = primary
            ? YuewenAtelierTokens.warmApricotPaper
            : (isDark ? YuewenAtelierTokens.warmApricotPaper : YuewenAtelierTokens.deepAtelierEmerald)

        return Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(primary ? YuewenAtelierTokens.warmApricotPaper : YuewenAtelierTokens.vermilionAmber)
                Text(title)
                    .font(YuewenFonts.humanistUI(size: 12, weight: primary ? .bold : .semibold))
                    .foregroundStyle(fgColor)
                    .lineLimit(1)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7.5)
            .background(
                shape
                    .fill(fillColor)
                    .overlay(shape.strokeBorder(strokeColor, lineWidth: 0.95))
            )
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.55 : 1.0)
        .accessibilityIdentifier(identifier)
    }

    private func templateFillButton(_ title: String, format: TechTreeImportFormat, template: String) -> some View {
        let active = (selectedFormatHint == format)
        let shape = ArchitecturalChamferShape(topLeading: 1, topTrailing: 5, bottomTrailing: 1, bottomLeading: 3)
        return Button {
            selectedFormatHint = format
            rawOutlineText = template
            runLocalValidationPreview()
        } label: {
            Text(title)
                .font(YuewenFonts.humanistUI(size: 11.5, weight: active ? .bold : .medium))
                .foregroundStyle(active ? YuewenAtelierTokens.warmApricotPaper : YuewenTheme.Colors.primaryText)
                .lineLimit(1)
                .padding(.horizontal, 10)
                .padding(.vertical, 5.5)
                .background(
                    shape
                        .fill(active ? YuewenAtelierTokens.deepAtelierEmerald : YuewenTheme.Colors.botanicalVeil)
                        .overlay(shape.strokeBorder(active ? YuewenAtelierTokens.vermilionAmber : YuewenTheme.Colors.hairlineBorder, lineWidth: 0.9))
                )
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("techtree.import.sample.\(format.rawValue)")
    }

    private func runLocalValidationPreview() {
        localErrorText = nil
        previewResult = nil
        let data = Data(rawOutlineText.utf8)
        let titleArg = customGraphTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            let parsed = try TechTreeOutlineImporter.importOutline(
                data: data,
                fileNameHint: nil,
                graphTitle: titleArg.isEmpty ? nil : titleArg
            )
            previewResult = parsed
            selectedFormatHint = parsed.detectedFormat
        } catch {
            localErrorText = error.localizedDescription
        }
    }

    private func performImportFromEditor() async {
        isImporting = true
        localErrorText = nil
        let data = Data(rawOutlineText.utf8)
        let titleArg = customGraphTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let result = await model.importTechTreeOutline(
            data: data,
            fileNameHint: nil,
            graphTitle: titleArg.isEmpty ? nil : titleArg
        )
        isImporting = false
        switch result {
        case .success(let graph):
            onImported(graph)
        case .failure(let err):
            localErrorText = err.localizedDescription
        }
    }

    private static let sampleMarkdownTemplate = """
    # AI 全栈系统学习路线
    - 离散数学与概率基础 [id: math_base] [domain: foundations] [tier: 0] [hours: 20] [concepts: 逻辑, 概率, 线性代数]
      - 机器学习核心原理 [id: ml_core] [domain: computing_ai] [tier: 1] [prereq: math_base, opt_theory] [hours: 36]
        - 大语言模型架构与对齐 [id: llm_arch] [domain: computing_ai] [tier: 2] [milestone: true] [hours: 48]
          - 具身智能与多模态系统 [id: embodied_ai] [domain: computing_ai] [tier: 3] [hours: 50]
    - 最优化理论基础 [id: opt_theory] [domain: foundations] [tier: 0] [hours: 18]
    """

    private static let sampleJSONTemplate = """
    {
      "title": "金融科技量化树",
      "nodes": [
        { "id": "econ_base", "title": "微观与宏观经济直觉", "domain": "economics_business", "tier": 0, "hours": 16, "prerequisites": [] },
        { "id": "stat_quant", "title": "随机过程与统计建模", "domain": "foundations", "tier": 1, "hours": 32, "prerequisites": ["econ_base"] },
        { "id": "risk_pricing", "title": "衍生品定价与风险对冲", "domain": "economics_business", "tier": 2, "hours": 40, "prerequisites": ["stat_quant"], "isMilestone": true }
      ]
    }
    """

    private static let sampleCSVTemplate = """
    id,title,domain,tier,prerequisites,hours,concepts
    bio_cell,细胞分子生物学基础,life_medicine,0,,16,细胞器;DNA复制
    genomics,基因组学与生物信息,life_medicine,1,bio_cell,28,测序;比对算法
    protein_ai,AI 蛋白质结构预测,computing_ai,3,genomics,45,AlphaFold;扩散模型
    """

    private static let sampleOPMLTemplate = """
    <?xml version="1.0" encoding="UTF-8"?>
    <opml version="2.0">
      <head><title>建筑工程与智慧城市科技树</title></head>
      <body>
        <outline id="arch_hist" text="建筑史与空间比例" domain="humanities_arts" tier="0">
          <outline id="struct_mech" text="结构力学与材料耐受" domain="engineering_tech" tier="1">
            <outline id="smart_grid" text="零碳建筑与智慧微电网" domain="engineering_tech" tier="3" milestone="true" />
          </outline>
        </outline>
      </body>
    </opml>
    """
}

// MARK: - 辅助组件：流式概念标签 & Hex 颜色解析

private struct FlowConceptTagsView: View {
    let concepts: [String]

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 86), spacing: 6)], alignment: .leading, spacing: 6) {
            ForEach(concepts, id: \.self) { concept in
                Text(concept)
                    .font(YuewenFonts.humanistUI(size: 11, weight: .semibold))
                    .foregroundStyle(YuewenTheme.Colors.primaryText)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .frame(maxWidth: .infinity)
                    .background(
                        YuewenAtelierTokens.chamferShape(topLeading: 1, topTrailing: 5, bottomTrailing: 1, bottomLeading: 3)
                            .fill(YuewenTheme.Colors.botanicalVeil.opacity(0.68))
                            .overlay(
                                YuewenAtelierTokens.chamferShape(topLeading: 1, topTrailing: 5, bottomTrailing: 1, bottomLeading: 3)
                                    .strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.75)
                            )
                    )
            }
        }
    }
}

private extension Color {
    init(hexString: String) {
        let cleaned = hexString.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var rgb: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&rgb)
        let r = Double((rgb >> 16) & 0xFF) / 255.0
        let g = Double((rgb >> 8) & 0xFF) / 255.0
        let b = Double(rgb & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b)
    }
}

// MARK: - 「人类未至区域触碰者」全通关升格仪式浮层

private struct TechTreeUnchartedFrontierOverlay: View {
    let metrics: TechTreeQuantifiedMetrics
    let graphTitle: String
    let onClose: () -> Void

    var body: some View {
        let outerShape = YuewenAtelierTokens.chamferShape(topLeading: 3, topTrailing: 18, bottomTrailing: 3, bottomLeading: 12)
        let pillShape = YuewenAtelierTokens.chamferShape(topLeading: 1, topTrailing: 6, bottomTrailing: 1, bottomLeading: 4)

        ZStack {
            Color.black.opacity(0.68)
                .ignoresSafeArea()
                .onTapGesture { onClose() }

            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 10) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(Color(hexString: "#FACC15"))
                    Text("KNOWN HORIZON · 全域通关")
                        .font(.system(size: 11, weight: .black, design: .monospaced))
                        .foregroundStyle(Color(hexString: "#FACC15"))
                    Spacer()
                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(YuewenAtelierTokens.warmApricotPaper)
                            .frame(width: 30, height: 30)
                            .background(Circle().fill(Color.white.opacity(0.12)))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("techtree.frontierAscension.closeBtn")
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("人类已知教科书体系 · 已全部修毕")
                        .font(YuewenFonts.displaySerif(size: 24, bold: true))
                        .foregroundStyle(YuewenAtelierTokens.warmApricotPaper)

                    Text("「你已学完系统内全部既定学科与最外层知识边界——从此刻起，你已越过已知世界的最外环，成为了新的、可以触碰真正人类未至区域的人。」")
                        .font(YuewenFonts.humanistUI(size: 14, weight: .semibold))
                        .foregroundStyle(Color(hexString: "#FDE68A"))
                        .lineSpacing(5)
                }

                Text("所属图谱：\(graphTitle) · 等级达成 Lv.\(metrics.level) MAX（\(metrics.rankTitle)）")
                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(YuewenAtelierTokens.warmApricotMuted)

                HStack(spacing: 12) {
                    frontierChronicleBox(title: "攻克课程类别", value: "\(metrics.masteredNodes)/\(metrics.totalNodes)")
                    frontierChronicleBox(title: "教科书知识点", value: "\(metrics.completedKnowledgeUnits)/\(metrics.totalKnowledgeUnits)")
                    frontierChronicleBox(title: "累计积淀 XP", value: "\(metrics.earnedXP) XP")
                    frontierChronicleBox(title: "折合系统学时", value: "\(metrics.totalHours) h")
                }

                HStack {
                    Text("提示：九大星域的最外层边界光环现已全部转为金色，你可继续在星图中审视任何人类未知探索方向，或自主导入全新前沿研究大纲。")
                        .font(.caption)
                        .foregroundStyle(YuewenAtelierTokens.warmApricotMuted.opacity(0.85))
                    Spacer(minLength: 10)
                    Button(action: onClose) {
                        Text("踏入未至之境 · 继续探索")
                            .font(YuewenFonts.humanistUI(size: 13, weight: .bold))
                            .foregroundStyle(YuewenAtelierTokens.deepForestGround)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 9)
                            .background(pillShape.fill(Color(hexString: "#FACC15")))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(24)
            .frame(maxWidth: 620)
            .background(
                outerShape
                    .fill(
                        LinearGradient(
                            colors: [Color(red: 0.027, green: 0.098, blue: 0.071), Color(red: 0.016, green: 0.055, blue: 0.039)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay(outerShape.strokeBorder(Color(hexString: "#FACC15").opacity(0.85), lineWidth: 1.8))
                    .shadow(color: Color(hexString: "#FACC15").opacity(0.22), radius: 26, y: 8)
            )
            .padding(24)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("techtree.frontierAscensionOverlay")
        }
    }

    private func frontierChronicleBox(title: String, value: String) -> some View {
        let shape = YuewenAtelierTokens.chamferShape(topLeading: 1, topTrailing: 5, bottomTrailing: 1, bottomLeading: 3)
        return VStack(alignment: .leading, spacing: 3) {
            Text(value)
                .font(.system(size: 15, weight: .black, design: .monospaced))
                .foregroundStyle(Color(hexString: "#FACC15"))
            Text(title)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(YuewenAtelierTokens.warmApricotMuted)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            shape
                .fill(Color.white.opacity(0.06))
                .overlay(shape.strokeBorder(Color(hexString: "#FACC15").opacity(0.32), lineWidth: 0.9))
        )
    }
}
