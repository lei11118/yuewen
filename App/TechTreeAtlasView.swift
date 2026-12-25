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
    @State private var stageFilter: TechTreeTextbookStage?
    @State private var directionFilter: String?
    @State private var activeLens: TechTreeAtlasLens = .domainNebula
    @State private var localGraphDepth: Int?
    @State private var searchQuery: String = ""
    @State private var activeSearchMatchIndex: Int = 0
    @State private var selectedNodeID: String?
    @State private var isDashboardOpen: Bool = false

    @State private var camera = StarCloudViewportCamera()
    @State private var viewportSize: CGSize = CGSize(width: 1024, height: 768)
    @State private var didFitInitialCanvasForGraphKey: String = ""
    @State private var renderCache: StarCloudRenderCache = StarCloudRenderCache(
        nodesByID: [:],
        statusByID: [:],
        doneUnitsByID: [:],
        totalUnitsByID: [:],
        degreeStatsByID: [:],
        retentionByID: [:],
        completedDirectionIDs: [],
        subgraphIDs: nil,
        searchMatchedNodeIDs: [],
        searchMatchedUnitIDs: []
    )

    @State private var pendingClaimStageModal: TechTreeTextbookStage?
    @State private var showMinimap: Bool = true
    @State private var showAddCustomUnitComposer: Bool = false
    @State private var customUnitTitleInput: String = ""
    @State private var customUnitRefInput: String = ""
    @State private var showProgressExporter: Bool = false
    @State private var showProgressImporter: Bool = false
    @State private var exportProgressDocument: TechTreeProgressJSONDocument?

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

    private var searchMatchedResults: [(node: TechTreeNode, matchedUnitIDs: Set<String>, matchedUnitTitle: String?)] {
        guard !trimmedSearch.isEmpty else { return [] }
        return activeGraph.matchingKnowledgeNodes(
            query: trimmedSearch,
            customUnitsByNode: model.techTreeProgress.customUnitsByNode
        )
    }

    private var searchMatchedNodes: [TechTreeNode] {
        searchMatchedResults.map(\.node)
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

    private var activeRenderCache: StarCloudRenderCache {
        if renderCache.nodesByID.count == activeGraph.nodes.count && !renderCache.nodesByID.isEmpty {
            return renderCache
        }
        return StarCloudRenderCache.build(
            graph: activeGraph,
            progress: model.techTreeProgress,
            focusedNodeID: focusNodeID,
            localGraphDepth: localGraphDepth,
            searchQuery: searchQuery
        )
    }

    private func rebuildRenderCache() {
        renderCache = StarCloudRenderCache.build(
            graph: activeGraph,
            progress: model.techTreeProgress,
            focusedNodeID: focusNodeID,
            localGraphDepth: localGraphDepth,
            searchQuery: searchQuery
        )
    }

    public var body: some View {
        let isDark = (colorScheme == .dark)
        let groundColor: Color = {
            if layoutDirection == .concentricCloud {
                return Color(hexString: "#04080F")
            }
            return isDark ? YuewenAtelierTokens.deepForestGround : YuewenAtelierTokens.warmApricotPaper
        }()

        ZStack {
            groundColor.ignoresSafeArea()

            VStack(spacing: 0) {
                topCommandHeader
                domainFilterRibbon
                if domainFilter != nil {
                    directionFilterRibbon
                }
                observatoryLensRibbon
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

                        VStack(spacing: 8) {
                            if let toast = model.techTreeUnlockToastMessage {
                                HStack(spacing: 6) {
                                    Image(systemName: "sparkles")
                                        .foregroundStyle(Color(hexString: "#FACC15"))
                                    Text(toast)
                                        .font(YuewenFonts.humanistUI(size: 12, weight: .semibold))
                                        .foregroundStyle(.white)
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(
                                    Capsule()
                                        .fill(Color(hexString: "#0C1E18").opacity(0.95))
                                        .overlay(Capsule().strokeBorder(Color(hexString: "#3ECF8E").opacity(0.8), lineWidth: 1))
                                )
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                                .accessibilityIdentifier("techtree.unlockToast")
                            }

                            if let undoMsg = model.techTreeUndoBannerMessage {
                                HStack(spacing: 10) {
                                    Image(systemName: "arrow.uturn.backward.circle.fill")
                                        .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                                    Text(undoMsg)
                                        .font(YuewenFonts.humanistUI(size: 11.5, weight: .semibold))
                                        .foregroundStyle(.white)
                                        .lineLimit(1)
                                    Button("立即撤回") {
                                        withAnimation(YuewenMotion.snappyTap) {
                                            model.undoLastTechTreeClaim()
                                        }
                                    }
                                    .font(YuewenFonts.humanistUI(size: 11.5, weight: .bold))
                                    .foregroundStyle(Color(hexString: "#FACC15"))
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 4)
                                    .background(Capsule().fill(Color(hexString: "#FACC15").opacity(0.18)))
                                    .accessibilityIdentifier("techtree.undoClaimBtn")
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(
                                    Capsule()
                                        .fill(Color(hexString: "#0A1713").opacity(0.96))
                                        .overlay(Capsule().strokeBorder(YuewenAtelierTokens.vermilionAmber.opacity(0.85), lineWidth: 1.1))
                                )
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                                .accessibilityIdentifier("techtree.undoBanner")
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                        .padding(.bottom, 18)
                        .zIndex(28)
                    }
                    .onAppear {
                        viewportSize = canvasGeo.size
                        rebuildRenderCache()
                        fitCanvasIfNeeded(for: canvasGeo.size)
                    }
                    .onChange(of: canvasGeo.size) { _, newSize in
                        viewportSize = newSize
                        fitCanvasIfNeeded(for: newSize)
                    }
                }
            }

            if let claimStage = pendingClaimStageModal {
                ZStack {
                    Color.black.opacity(0.55)
                        .ignoresSafeArea()
                        .onTapGesture {
                            pendingClaimStageModal = nil
                        }
                    TechTreeChinaStageClaimSheet(
                        graph: activeGraph,
                        initialStage: claimStage,
                        onConfirm: { profile in
                            withAnimation(YuewenMotion.fluidMorph) {
                                model.claimTextbookStageMastered(profile: profile)
                                pendingClaimStageModal = nil
                            }
                        },
                        onCancel: {
                            withAnimation(YuewenMotion.snappyTap) {
                                pendingClaimStageModal = nil
                            }
                        }
                    )
                    .padding(20)
                }
                .zIndex(42)
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }

            if let ribbonEvent = model.activeBreakthroughRibbon, model.activeBreakthroughCeremony == nil {
                VStack {
                    TechTreeBreakthroughRibbonBanner(event: ribbonEvent) {
                        withAnimation(YuewenMotion.snappyTap) {
                            model.activeBreakthroughRibbon = nil
                        }
                    }
                    .padding(.top, 92)
                    .padding(.horizontal, 20)
                    Spacer()
                }
                .zIndex(45)
                .transition(.move(edge: .top).combined(with: .opacity))
            }

            if let ceremonyEvent = model.activeBreakthroughCeremony {
                TechTreeBreakthroughCeremonyOverlay(
                    event: ceremonyEvent,
                    metrics: model.techTreeMetrics,
                    graphTitle: activeGraph.title,
                    onClose: {
                        withAnimation(YuewenMotion.fluidMorph) {
                            model.activeBreakthroughCeremony = nil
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
        .onChange(of: model.techTreeProgress) { _, _ in
            rebuildRenderCache()
        }
        .onChange(of: model.latestBreakthroughFXEvent) { _, newEvent in
            if let newEvent {
                triggerBreakthroughCameraFX(newEvent)
            }
        }
        .onChange(of: selectedNodeID) { _, newVal in
            if newVal == nil { localGraphDepth = nil }
            rebuildRenderCache()
        }
        .onChange(of: localGraphDepth) { _, _ in
            rebuildRenderCache()
        }
        .onChange(of: searchQuery) { _, _ in
            rebuildRenderCache()
        }
        .onChange(of: activeSearchMatchIndex) { _, _ in
            rebuildRenderCache()
        }
        .fileExporter(
            isPresented: $showProgressExporter,
            document: exportProgressDocument,
            contentType: .json,
            defaultFilename: "yuewen_techtree_progress_\(Int(Date().timeIntervalSince1970))"
        ) { _ in }
        .fileImporter(
            isPresented: $showProgressImporter,
            allowedContentTypes: [.json],
            allowsMultipleSelection: false
        ) { result in
            guard case .success(let urls) = result, let url = urls.first else { return }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url) else { return }
            Task { @MainActor in
                _ = try? await model.importTechTreeProgressJSON(data)
            }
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
                    Section("国内基础教育主科认领（严格隔离拓展课）") {
                        Button("认领 · 小学筑基（语文 · 数学 · 英语）") {
                            pendingClaimStageModal = .elementary
                        }
                        Button("认领 · 初中通识（语数英物化 + 选小四门）") {
                            pendingClaimStageModal = .middleSchool
                        }
                        Button("认领 · 高中分科（语数英 + 3+1+2）") {
                            pendingClaimStageModal = .highSchool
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
                            title: "可授之学",
                            icon: "book.closed.fill",
                            id: "techtree.frontierCertBtn"
                        ) {
                            withAnimation(YuewenMotion.fluidMorph) {
                                model.showHumanCanonCompendiumIfConquered()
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

    // MARK: - 9 大行业领域过滤条 + 天文棱镜 / 学段 / 局部图模式条

    private var observatoryLensRibbon: some View {
        let isDark = (colorScheme == .dark)
        let fg = isDark ? YuewenAtelierTokens.warmApricotPaper : YuewenAtelierTokens.deepAtelierEmerald
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    ForEach(TechTreeAtlasLens.allCases) { lensItem in
                        let active = (activeLens == lensItem)
                        Button {
                            withAnimation(YuewenMotion.snappyTap) {
                                activeLens = lensItem
                            }
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: lensItem.symbolName)
                                    .font(.system(size: 9.5, weight: .bold))
                                Text(lensItem.title)
                                    .font(.system(size: 10.5, weight: active ? .bold : .medium))
                            }
                            .foregroundStyle(active ? YuewenAtelierTokens.warmApricotPaper : fg.opacity(0.82))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(
                                Capsule().fill(active ? YuewenAtelierTokens.vermilionAmber : Color.white.opacity(isDark ? 0.08 : 0.45))
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("techtree.lens.\(lensItem.rawValue)")
                    }
                }

                Divider().frame(height: 14)

                HStack(spacing: 4) {
                    stageFilterChip(title: "全学段", stage: nil, fg: fg, isDark: isDark)
                    ForEach(TechTreeTextbookStage.allCases, id: \.rawValue) { st in
                        stageFilterChip(title: st.shortTitle, stage: st, fg: fg, isDark: isDark)
                    }
                }

                Divider().frame(height: 14)

                if selectedNodeID != nil {
                    let isLocal = (localGraphDepth != nil)
                    Button {
                        withAnimation(YuewenMotion.snappyTap) {
                            localGraphDepth = isLocal ? nil : 2
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: isLocal ? "scope" : "circle.hexagongrid")
                                .font(.system(size: 10, weight: .bold))
                            Text(isLocal ? "局域 2 跳 · 点击还原" : "Obsidian 局域聚焦")
                                .font(.system(size: 10.5, weight: .bold))
                        }
                        .foregroundStyle(isLocal ? .white : Color(hexString: "#3ECF8E"))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(
                            Capsule().fill(isLocal ? Color(hexString: "#33A271") : Color(hexString: "#3ECF8E").opacity(0.15))
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("techtree.localGraphBtn")
                }

                if let hit = searchMatchedResults.first, let unitTitle = hit.matchedUnitTitle {
                    HStack(spacing: 4) {
                        Image(systemName: "sparkle")
                            .font(.system(size: 9.5))
                            .foregroundStyle(Color(hexString: "#FACC15"))
                        Text("命中星粒：\(unitTitle)")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(Color(hexString: "#FDE68A"))
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
                    .background(Capsule().fill(Color(hexString: "#FACC15").opacity(0.14)))
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 7)
        }
    }

    private func stageFilterChip(title: String, stage: TechTreeTextbookStage?, fg: Color, isDark: Bool) -> some View {
        let active = (stageFilter == stage)
        return Button {
            withAnimation(YuewenMotion.snappyTap) {
                stageFilter = (stageFilter == stage && stage != nil) ? nil : stage
            }
        } label: {
            Text(title)
                .font(.system(size: 10, weight: active ? .bold : .medium))
                .foregroundStyle(active ? Color(hexString: "#06110E") : fg.opacity(0.76))
                .padding(.horizontal, 7.5)
                .padding(.vertical, 3.5)
                .background(
                    Capsule().fill(active ? Color(hexString: "#3ECF8E") : Color.white.opacity(isDark ? 0.06 : 0.35))
                )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("techtree.stageFilter.\(stage.map { "\($0.rawValue)" } ?? "all")")
    }

    private var domainFilterRibbon: some View {
        let isDark = (colorScheme == .dark)
        let activeDomains = TechTreeDomain.spectralRingOrder.filter { d in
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
                        directionFilter = nil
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
                            let nextDom: TechTreeDomain? = (domainFilter == domain) ? nil : domain
                            domainFilter = nextDom
                            directionFilter = nil
                            if let chosen = nextDom {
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

    private var directionFilterRibbon: some View {
        let isDark = (colorScheme == .dark)
        let fg = isDark ? YuewenAtelierTokens.warmApricotPaper : YuewenAtelierTokens.deepAtelierEmerald
        let dirItems = model.techTreeMetrics.directionBreakdowns.filter { dir in
            domainFilter == nil || dir.domain == domainFilter
        }
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                Button {
                    withAnimation(YuewenMotion.snappyTap) {
                        directionFilter = nil
                        if let domainFilter {
                            focusOnDomainZone(domainFilter)
                        }
                    }
                } label: {
                    Text("全部研究方向 (\(dirItems.count))")
                        .font(.system(size: 10.5, weight: directionFilter == nil ? .bold : .medium))
                        .foregroundStyle(directionFilter == nil ? Color(hexString: "#06110E") : fg.opacity(0.84))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(directionFilter == nil ? Color(hexString: "#FACC15") : Color.white.opacity(isDark ? 0.08 : 0.45)))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("techtree.directionFilter.all")

                ForEach(dirItems) { dir in
                    let active = (directionFilter == dir.researchDirection)
                    let accent = Color(hexString: dir.domain.accentHex)
                    Button {
                        withAnimation(YuewenMotion.fluidMorph) {
                            let next = active ? nil : dir.researchDirection
                            directionFilter = next
                            if let next {
                                focusOnDirectionCluster(domain: dir.domain, direction: next)
                            } else {
                                focusOnDomainZone(dir.domain)
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            if dir.isCompleted {
                                Image(systemName: "star.fill")
                                    .font(.system(size: 8.5, weight: .bold))
                                    .foregroundStyle(Color(hexString: "#FACC15"))
                            }
                            Text(dir.researchDirection)
                                .font(.system(size: 10.5, weight: active || dir.isCompleted ? .bold : .medium))
                            Text("\(dir.masteredNodes)/\(dir.totalNodes)")
                                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                .opacity(0.82)
                        }
                        .foregroundStyle(active ? YuewenAtelierTokens.warmApricotPaper : (dir.isCompleted ? Color(hexString: "#FDE68A") : fg.opacity(0.88)))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(
                            Capsule()
                                .fill(active ? accent.opacity(0.88) : Color.white.opacity(isDark ? 0.07 : 0.42))
                                .overlay(
                                    Capsule().strokeBorder(dir.isCompleted ? Color(hexString: "#FACC15").opacity(0.75) : accent.opacity(0.32), lineWidth: 0.85)
                                )
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("techtree.directionFilter.\(dir.disciplineCode).\(dir.researchDirection)")
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 7)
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

    // MARK: - 120Hz 原生惯性物理星云画布视口（GPU Canvas + UIKit 多点触控与悬停探测）

    @ViewBuilder
    private func starMapViewport(in size: CGSize) -> some View {
        ZStack(alignment: .bottomLeading) {
            if let snapshot = layoutSnapshot {
                let pathCtx = highlightedPathContext
                let cache = activeRenderCache
                let isStageDark = (colorScheme == .dark) || snapshot.direction == .concentricCloud

                ZStack(alignment: .topLeading) {
                    StarCloudStageCanvasView(
                        camera: camera,
                        snapshot: snapshot,
                        cache: cache,
                        customUnitsByNode: model.techTreeProgress.customUnitsByNode,
                        completedUnitIDsByNode: model.techTreeProgress.completedUnitIDsByNode,
                        bookmarkedGoalIDs: model.techTreeProgress.bookmarkedGoalNodeIDs,
                        focusedNodeID: focusNodeID,
                        highlightedAncestors: pathCtx.ancestors,
                        highlightedDescendants: pathCtx.descendants,
                        domainFilter: domainFilter,
                        stageFilter: stageFilter,
                        directionFilter: directionFilter,
                        lens: activeLens,
                        isAllKnowledgeConquered: model.techTreeMetrics.isAllKnowledgeConquered,
                        isDark: isStageDark
                    )

                    StarCloudGestureCanvasHost(
                        camera: camera,
                        snapshot: snapshot,
                        nodesByID: cache.nodesByID,
                        focusedNodeID: focusNodeID,
                        progress: model.techTreeProgress,
                        resolveStatus: { nodeID in
                            cache.statusByID[nodeID] ?? .locked
                        },
                        onTapNode: { nodeID in
                            withAnimation(YuewenMotion.snappyTap) {
                                selectedNodeID = (selectedNodeID == nodeID) ? nil : nodeID
                            }
                        },
                        onTapSatelliteUnit: { sat in
                            if let targetNode = cache.nodesByID[sat.nodeID] {
                                withAnimation(YuewenMotion.snappyTap) {
                                    model.toggleTechTreeKnowledgeUnit(sat.unitID, in: targetNode)
                                    selectedNodeID = sat.nodeID
                                }
                            }
                        },
                        onTapEmpty: {
                            withAnimation(YuewenMotion.snappyTap) {
                                selectedNodeID = nil
                            }
                        }
                    )

                    if let probe = camera.hoverProbe {
                        StarCloudHoverProbeBubble(probe: probe, viewportSize: size)
                            .zIndex(14)
                    }

                    if !isDashboardOpen {
                        compactQuestQuickHUD
                            .padding(.top, 12)
                            .padding(.leading, 14)
                            .zIndex(12)
                    }
                }
                .frame(width: size.width, height: size.height, alignment: .topLeading)
                .clipped()

                bottomAtlasLegendAndZoomBar(in: size)
                    .padding(14)

                if selectedNodeID == nil {
                    VStack(alignment: .trailing, spacing: 6) {
                        if showMinimap {
                            StarCloudMinimapView(
                                camera: camera,
                                snapshot: snapshot,
                                cache: cache,
                                viewportSize: size,
                                onCenterWorldPoint: { worldPt in
                                    camera.snapImmediate(worldPoint: worldPt, zoom: camera.zoomScale, viewportSize: size)
                                }
                            )
                        }
                        Button {
                            withAnimation(YuewenMotion.snappyTap) {
                                showMinimap.toggle()
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: showMinimap ? "map.fill" : "map")
                                    .font(.system(size: 9.5, weight: .bold))
                                Text(showMinimap ? "收起星图雷达" : "星图雷达")
                                    .font(.system(size: 10, weight: .semibold))
                            }
                            .foregroundStyle(.white.opacity(0.88))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4.5)
                            .background(Capsule().fill(Color(hexString: "#06110E").opacity(0.9)))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("techtree.minimapToggleBtn")
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .padding(14)
                }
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
                    zoomAtCenter(factor: 0.78, viewport: size)
                } label: {
                    Image(systemName: "minus.magnifyingglass")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(fg)
                        .frame(width: 26, height: 24)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("techtree.zoomOutBtn")

                Text("\(Int((camera.zoomScale * 100).rounded()))%")
                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                    .frame(minWidth: 38)

                Button {
                    zoomAtCenter(factor: 1.28, viewport: size)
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
                    fitOverviewToSingleScreen(viewport: size)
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
        let units = node.resolvedKnowledgeUnits(includingCustom: model.techTreeProgress.customUnitsByNode)
        let customUnitIDs = Set((model.techTreeProgress.customUnitsByNode[node.id] ?? []).map(\.id))
        let completedUnitIDs = model.techTreeProgress.completedUnitIDs(for: node)
        let doneUnitsCount = (status == .mastered) ? units.count : completedUnitIDs.count
        let totalUnitsCount = max(1, units.count)
        let unitRatio = Double(doneUnitsCount) / Double(totalUnitsCount)
        let earnedNodeXP = (status == .mastered)
            ? node.totalXP(includingCustom: model.techTreeProgress.customUnitsByNode)
            : units.reduce(0) { completedUnitIDs.contains($1.id) ? ($0 + $1.xp) : $0 }
        let retention = model.techTreeProgress.retentionScore(for: node.id)
        let missingPath = activeGraph.missingPrerequisiteChain(
            to: node.id,
            masteredIDs: model.techTreeProgress.masteredNodeIDs,
            customUnitsByNode: model.techTreeProgress.customUnitsByNode
        )

        let drawerWidth = min(404, max(312, containerWidth * 0.37))
        let noteBinding = Binding<String>(
            get: { model.techTreeProgress.personalNotes[node.id] ?? "" },
            set: { model.updateTechTreeNodeNote($0, nodeID: node.id) }
        )

        return ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                // 顶眉：领域 + 学段 + 方向顶点/奇点 + 关闭
                HStack(spacing: 6) {
                    YuewenBadge(node.domain.shortTitle, tint: Color(hexString: node.domain.accentHex), filled: true)
                    YuewenBadge(node.stage.shortTitle, tint: YuewenAtelierTokens.vermilionAmber, filled: false)
                    YuewenBadge("\(node.subjectTag) · \(node.curriculumRole.displayTitle)", tint: Color(hexString: "#3ECF8E"), filled: false)
                    if node.isDirectionApex {
                        YuewenBadge("方向顶点", tint: Color(hexString: "#FACC15"), filled: true)
                    } else if node.isMilestone {
                        YuewenBadge("奇点", tint: Color(hexString: "#D99B16"), filled: true)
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

                // 标题、学科分类编号与研究方向聚焦锚点
                VStack(alignment: .leading, spacing: 5) {
                    Text(node.title)
                        .font(YuewenFonts.displaySerif(size: 20, bold: true))
                        .foregroundStyle(YuewenTheme.Colors.primaryText)
                    if !node.subtitle.isEmpty {
                        Text(node.subtitle)
                            .font(YuewenFonts.poeticItalic(size: 13))
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                    }
                    HStack(spacing: 6) {
                        Text("[\(node.disciplineCode)] \(node.firstLevelDiscipline) · \(node.researchDirection)")
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Color(hexString: node.domain.accentHex))
                            .lineLimit(1)
                        Spacer()
                        if node.stage >= .undergraduate {
                            Button {
                                withAnimation(YuewenMotion.fluidMorph) {
                                    domainFilter = node.domain
                                    let isCur = (directionFilter == node.researchDirection)
                                    directionFilter = isCur ? nil : node.researchDirection
                                    if !isCur {
                                        focusOnDirectionCluster(domain: node.domain, direction: node.researchDirection)
                                    }
                                }
                            } label: {
                                Text(directionFilter == node.researchDirection ? "取消方向聚焦" : "聚焦此方向星座")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(directionFilter == node.researchDirection ? YuewenAtelierTokens.warmApricotPaper : Color(hexString: node.domain.accentHex))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(
                                        Capsule().fill(
                                            directionFilter == node.researchDirection
                                                ? Color(hexString: node.domain.accentHex)
                                                : Color(hexString: node.domain.accentHex).opacity(0.14)
                                        )
                                    )
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("techtree.detail.focusDirectionBtn")
                        }
                    }
                }

                // 国内外代表性定型教材双轨对照
                if !node.primaryTextbookCN.isEmpty || !node.primaryTextbookGlobal.isEmpty {
                    YuewenAtelierSectionCard(
                        title: "国内外代表性经典教材",
                        badge: "双轨定本",
                        accentTint: Color(hexString: node.domain.accentHex),
                        padding: 10
                    ) {
                        VStack(alignment: .leading, spacing: 5) {
                            if !node.primaryTextbookCN.isEmpty {
                                HStack(alignment: .top, spacing: 6) {
                                    Text("中")
                                        .font(.system(size: 9.5, weight: .black))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 2)
                                        .background(RoundedRectangle(cornerRadius: 3).fill(Color(hexString: "#33A271")))
                                    Text(node.primaryTextbookCN)
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundStyle(YuewenTheme.Colors.primaryText)
                                }
                            }
                            if !node.primaryTextbookGlobal.isEmpty {
                                HStack(alignment: .top, spacing: 6) {
                                    Text("外")
                                        .font(.system(size: 9.5, weight: .black))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 2)
                                        .background(RoundedRectangle(cornerRadius: 3).fill(YuewenAtelierTokens.vermilionAmber))
                                    Text(node.primaryTextbookGlobal)
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundStyle(YuewenTheme.Colors.primaryText)
                                }
                            }
                        }
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("techtree.detail.textbooksCard")
                }

                if node.isDirectionApex || (node.isMilestone && !node.milestoneEpitaph.isEmpty) {
                    let quoteText = !node.milestoneEpitaph.isEmpty
                        ? node.milestoneEpitaph
                        : TechTreeGraph.defaultSingularityQuote(for: node)
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 5) {
                            Image(systemName: node.isDirectionApex ? "scope" : "sparkles")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(Color(hexString: "#FACC15"))
                            Text(node.isDirectionApex ? "该方向可授之学顶点 · 书外未决之问" : "学科关键承重墙")
                                .font(.system(size: 10.5, weight: .bold))
                                .foregroundStyle(Color(hexString: "#FACC15"))
                        }
                        Text(quoteText)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                            .lineSpacing(3)
                        if node.isDirectionApex && !node.apexOpenProblemHint.isEmpty {
                            Text("未答边界：\(node.apexOpenProblemHint)")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                        }
                    }
                    .padding(9)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(Color(hexString: "#FACC15").opacity(0.10))
                            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color(hexString: "#FACC15").opacity(0.35), lineWidth: 0.8))
                    )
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
                    Text("所属学段：\(node.stage.title) · 预计 \(node.estimatedHours) 学时 · 记忆保持 \(Int(round(retention * 100)))%")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)

                    if status == .mastered || doneUnitsCount > 0 {
                        Button {
                            model.markTechTreeNodeReviewed(node.id)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "waveform.path.ecg")
                                    .font(.system(size: 10, weight: .bold))
                                Text("温故巩固（重置复习衰减热度）")
                                    .font(.system(size: 10.5, weight: .semibold))
                            }
                            .foregroundStyle(Color(hexString: "#3ECF8E"))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(Color(hexString: "#3ECF8E").opacity(0.14)))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("techtree.detail.reviewBtn")
                    }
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

                if !missingPath.orderedMissingNodes.isEmpty && status == .locked {
                    VStack(alignment: .leading, spacing: 7) {
                        Text("目标晋升缺口路线：距解锁「\(node.title)」尚差 \(missingPath.orderedMissingNodes.count) 门课程 · \(missingPath.totalMissingUnits) 条知识点（约 \(missingPath.totalMissingHours) 学时）")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(YuewenAtelierTokens.vermilionAmber)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 5) {
                                ForEach(missingPath.orderedMissingNodes.prefix(8)) { step in
                                    Button {
                                        focusOnNode(id: step.id, selectDrawer: true)
                                    } label: {
                                        Text("\(step.subjectTag): \(step.title)")
                                            .font(.system(size: 9.5, weight: .semibold))
                                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                                            .lineLimit(1)
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 3.5)
                                            .background(RoundedRectangle(cornerRadius: 4).fill(YuewenTheme.Colors.botanicalVeil))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }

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
                    .accessibilityIdentifier("techtree.detail.pathPlannerCard")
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

                                    if customUnitIDs.contains(unit.id) {
                                        Button {
                                            model.removeCustomTechTreeUnit(unit.id, from: node)
                                        } label: {
                                            Image(systemName: "trash")
                                                .font(.system(size: 10))
                                                .foregroundStyle(Color(hexString: "#EF4444"))
                                        }
                                        .buttonStyle(.plain)
                                    }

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

                        VStack(alignment: .leading, spacing: 6) {
                            Button {
                                withAnimation(YuewenMotion.snappyTap) {
                                    showAddCustomUnitComposer.toggle()
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: showAddCustomUnitComposer ? "minus.circle" : "plus.circle.fill")
                                        .font(.system(size: 11, weight: .bold))
                                    Text("追加个人微知识点星粒")
                                        .font(YuewenFonts.humanistUI(size: 11.5, weight: .bold))
                                }
                                .foregroundStyle(Color(hexString: "#38BDF8"))
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("techtree.detail.addCustomUnitToggle")

                            if showAddCustomUnitComposer {
                                TextField("输入个人扩充知识点（例：Sturm-Liouville 本征展开）", text: $customUnitTitleInput)
                                    .font(.caption)
                                    .textFieldStyle(.roundedBorder)
                                    .accessibilityIdentifier("techtree.detail.customUnitField")
                                HStack(spacing: 6) {
                                    TextField("教材出处/讲义备注（可选）", text: $customUnitRefInput)
                                        .font(.caption2)
                                        .textFieldStyle(.roundedBorder)
                                    Button("加入星群") {
                                        model.addCustomTechTreeUnit(
                                            title: customUnitTitleInput,
                                            textbookRef: customUnitRefInput,
                                            xp: 26,
                                            to: node
                                        )
                                        customUnitTitleInput = ""
                                        customUnitRefInput = ""
                                        showAddCustomUnitComposer = false
                                    }
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(RoundedRectangle(cornerRadius: 4).fill(Color(hexString: "#38BDF8")))
                                    .buttonStyle(.plain)
                                    .accessibilityIdentifier("techtree.detail.customUnitSubmitBtn")
                                }
                            }
                        }
                        .padding(.top, 4)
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

                YuewenAtelierSectionCard(
                    title: "心流研习计时器",
                    badge: "POMODORO",
                    accentTint: Color(hexString: "#F59E3F"),
                    padding: 11
                ) {
                    TechTreeNodeFocusTimerView(
                        nodeID: node.id,
                        loggedMinutes: model.techTreeProgress.loggedMinutesByNode[node.id] ?? 0
                    ) { mins in
                        model.logTechTreeStudyMinutes(mins, for: node.id)
                    }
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
                                Text("推荐研习：\(nextQuest.node.title)")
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
                            model.showHumanCanonCompendiumIfConquered()
                        }
                    } label: {
                        Text("已修毕人类可授之学 · 手账 ↗")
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
                        Text("学海进度雷达 · 全系统量化")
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

                // 五大学段完成度 + 快捷认定
                YuewenAtelierSectionCard(
                    title: "五阶教育学段完成度",
                    badge: "K1–专著",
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
                                            .fill(s.stage == .graduateResearch ? YuewenAtelierTokens.vermilionAmber : Color(hexString: "#33A271"))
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
                    title: "该向哪里努力 · 推荐下一步先修",
                    badge: "\(metrics.recommendedQuests.count)",
                    accentTint: YuewenAtelierTokens.vermilionAmber,
                    padding: 10
                ) {
                    if metrics.recommendedQuests.isEmpty {
                        Text(metrics.isAllKnowledgeConquered
                            ? "你已修毕全谱系可授教材与经典专著，可开启顶部「可授之学」查看全景手账。"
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

                YuewenAtelierSectionCard(
                    title: "九大学科精通雷达",
                    badge: "点击领域直达星域",
                    accentTint: Color(hexString: "#3ECF8E"),
                    padding: 10
                ) {
                    StarCloudDomainRadarView(breakdowns: metrics.domainBreakdowns) { selectedDom in
                        isDashboardOpen = false
                        domainFilter = selectedDom
                        focusOnDomainZone(selectedDom)
                    }
                }

                if !model.techTreeProgress.bookmarkedGoalNodeIDs.isEmpty {
                    let bookmarkedNodes = activeGraph.nodes.filter { model.techTreeProgress.bookmarkedGoalNodeIDs.contains($0.id) }
                    YuewenAtelierSectionCard(
                        title: "目标学习路线与研习计划",
                        badge: "\(bookmarkedNodes.count) 项",
                        accentTint: Color(hexString: "#FACC15"),
                        padding: 10
                    ) {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(bookmarkedNodes.prefix(5)) { targetNode in
                                let gap = activeGraph.missingPrerequisiteChain(
                                    to: targetNode.id,
                                    masteredIDs: model.techTreeProgress.masteredNodeIDs,
                                    customUnitsByNode: model.techTreeProgress.customUnitsByNode
                                )
                                Button {
                                    isDashboardOpen = false
                                    focusOnNode(id: targetNode.id, selectDrawer: true)
                                } label: {
                                    HStack {
                                        Text(targetNode.title)
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                                            .lineLimit(1)
                                        Spacer()
                                        Text(gap.orderedMissingNodes.isEmpty ? "前置已通 ✓" : "差 \(gap.orderedMissingNodes.count) 科 / \(gap.totalMissingHours)h")
                                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                            .foregroundStyle(gap.orderedMissingNodes.isEmpty ? Color(hexString: "#33A271") : YuewenAtelierTokens.vermilionAmber)
                                    }
                                    .padding(.vertical, 3)
                                }
                                .buttonStyle(.plain)
                            }

                            Button {
                                var md = "# 跃文学习星图 · 目标推进清单\n\n"
                                for n in bookmarkedNodes {
                                    let gap = activeGraph.missingPrerequisiteChain(
                                        to: n.id,
                                        masteredIDs: model.techTreeProgress.masteredNodeIDs,
                                        customUnitsByNode: model.techTreeProgress.customUnitsByNode
                                    )
                                    md += "## \(n.title)（\(n.stage.shortTitle) · \(n.subjectTag)）\n"
                                    if gap.orderedMissingNodes.isEmpty {
                                        md += "- 状态：所有前置已修完，可直接攻克！\n\n"
                                    } else {
                                        md += "- 距解锁还差 \(gap.orderedMissingNodes.count) 科（约 \(gap.totalMissingHours) 学时）：" + gap.orderedMissingNodes.map(\.title).joined(separator: " → ") + "\n\n"
                                    }
                                }
                                UIPasteboard.general.string = md
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "doc.on.doc")
                                    Text("复制 Markdown 学习计划")
                                }
                                .font(.caption.weight(.bold))
                                .foregroundStyle(Color(hexString: "#3ECF8E"))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                                .background(RoundedRectangle(cornerRadius: 4).fill(Color(hexString: "#3ECF8E").opacity(0.14)))
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("techtree.copyStudyPlanBtn")
                        }
                    }
                }

                YuewenAtelierSectionCard(
                    title: "编年史成就勋章",
                    badge: "\(metrics.achievements.filter(\.unlocked).count)/\(metrics.achievements.count)",
                    accentTint: Color(hexString: "#A78BFA"),
                    padding: 10
                ) {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                        ForEach(metrics.achievements) { ach in
                            HStack(spacing: 6) {
                                Image(systemName: ach.iconName)
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(ach.unlocked ? Color(hexString: ach.accentHex) : YuewenTheme.Colors.secondaryText.opacity(0.4))
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(ach.title)
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(ach.unlocked ? YuewenTheme.Colors.primaryText : YuewenTheme.Colors.secondaryText)
                                    Text(ach.subtitle)
                                        .font(.system(size: 8.5))
                                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                        .lineLimit(2)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(6)
                            .background(RoundedRectangle(cornerRadius: 5).fill(YuewenTheme.Colors.botanicalVeil.opacity(ach.unlocked ? 0.85 : 0.35)))
                        }
                    }
                }

                YuewenAtelierSectionCard(
                    title: "星图进度档案备份",
                    badge: "仅科技树数据",
                    accentTint: YuewenAtelierTokens.emeraldSpineBorder,
                    padding: 10
                ) {
                    HStack(spacing: 8) {
                        Button {
                            if let data = try? model.exportTechTreeProgressJSON() {
                                exportProgressDocument = TechTreeProgressJSONDocument(data: data)
                                showProgressExporter = true
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "square.and.arrow.up")
                                Text("导出进度 JSON")
                            }
                            .font(.caption.weight(.bold))
                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 4).stroke(YuewenTheme.Colors.hairlineBorder, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("techtree.exportProgressBtn")

                        Button {
                            showProgressImporter = true
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "square.and.arrow.down")
                                Text("恢复进度 JSON")
                            }
                            .font(.caption.weight(.bold))
                            .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 4).fill(YuewenAtelierTokens.vermilionAmber.opacity(0.14)))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("techtree.importProgressBtn")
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
                pendingClaimStageModal = stage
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

    // MARK: - 后台计算与 120Hz 原生相机聚焦

    private func computeLayoutInBackground() async {
        isComputingLayout = true
        let graph = activeGraph
        let direction = layoutDirection
        let engine = layoutEngine
        let snapshot = await engine.layout(for: graph, direction: direction)
        guard !Task.isCancelled else { return }
        layoutSnapshot = snapshot
        isComputingLayout = false
        rebuildRenderCache()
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
        camera.fitSnapshotImmediate(snapshot, viewportSize: viewport)
    }

    private func fitOverviewToSingleScreen(viewport: CGSize) {
        guard let snapshot = layoutSnapshot, viewport.width > 60, viewport.height > 60 else { return }
        camera.fitSnapshot(snapshot, viewportSize: viewport)
    }

    private func zoomAtCenter(factor: CGFloat, viewport: CGSize) {
        camera.zoomAroundViewportCenter(factor: factor, viewportSize: viewport)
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
        let targetScale = max(0.32, min(1.05, min(
            (viewportSize.width - 72) / max(1, zoneFrame.width),
            (viewportSize.height - 96) / max(1, zoneFrame.height)
        )))
        camera.flyTo(
            worldPoint: CGPoint(x: zoneFrame.midX, y: zoneFrame.midY),
            targetZoom: targetScale,
            viewportSize: viewportSize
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
        let targetScale = max(camera.zoomScale, layoutDirection == .concentricCloud ? 1.18 : 0.88)
        let drawerShiftScreenX: CGFloat = selectDrawer ? min(180, viewportSize.width * 0.16) : 0
        let worldShiftX = drawerShiftScreenX / max(0.01, targetScale)
        camera.flyTo(
            worldPoint: CGPoint(x: nodeLayout.position.x + worldShiftX, y: nodeLayout.position.y),
            targetZoom: targetScale,
            viewportSize: viewportSize
        )
        camera.triggerRipple(at: nodeLayout.position, colorHex: nodeLayout.domain.accentHex)
    }

    private func focusOnDirectionCluster(domain: TechTreeDomain, direction: String) {
        guard let snapshot = layoutSnapshot, viewportSize.width > 80 else { return }
        if let cluster = snapshot.directionClusters.first(where: { $0.domain == domain && $0.researchDirection == direction }) {
            let radialExtent = max(240, cluster.outerRadius - cluster.innerRadius)
            let spanW = max(280, radialExtent * 1.45)
            let zoom = max(0.36, min(1.05, min(viewportSize.width - 96, viewportSize.height - 120) / spanW))
            camera.flyTo(worldPoint: cluster.center, targetZoom: zoom, viewportSize: viewportSize)
            camera.triggerRipple(at: cluster.center, colorHex: domain.accentHex, isUnlockBurst: true)
            return
        }
        focusOnDomainZone(domain)
    }

    private func triggerBreakthroughCameraFX(_ event: TechTreeBreakthroughEvent) {
        guard let snapshot = layoutSnapshot else { return }
        let anchorNL = snapshot.nodeLayoutByID[event.anchorNodeID]

        switch event.kind {
        case .stageTransition:
            if let anchorNL {
                let firstPrereq = activeGraph.node(for: anchorNL.nodeID)?.prerequisiteIDs.compactMap { snapshot.nodeLayoutByID[$0] }.first
                let fromPt = firstPrereq?.position ?? snapshot.cloudCenter ?? anchorNL.position
                camera.triggerConduitArc(from: fromPt, to: anchorNL.position, colorHex: event.accentHex)
                camera.triggerRipple(at: anchorNL.position, colorHex: event.accentHex, isUnlockBurst: true)
            }

        case .singularity:
            if let anchorNL {
                let downstream = event.relatedNodeIDs.compactMap { snapshot.nodeLayoutByID[$0]?.position }
                camera.triggerSingularityAstrolabe(at: anchorNL.position, downstreamPoints: downstream, colorHex: event.accentHex)
                camera.triggerRipple(at: anchorNL.position, colorHex: event.accentHex, isUnlockBurst: true)
            }

        case .directionApex:
            let orderedPts = event.relatedNodeIDs.compactMap { snapshot.nodeLayoutByID[$0]?.position }
            let cluster = snapshot.directionClusters.first { $0.domain == event.domain && $0.researchDirection == event.directionName }
            let center = snapshot.cloudCenter ?? CGPoint(x: snapshot.canvasSize.width * 0.5, y: snapshot.canvasSize.height * 0.5)
            camera.triggerDirectionApexChain(
                orderedPoints: orderedPts.isEmpty ? (anchorNL.map { [$0.position] } ?? []) : orderedPts,
                cloudCenter: center,
                beaconAngleRadians: cluster?.midAngleRadians ?? 0,
                outerHorizonRadius: snapshot.outerHorizonRadius,
                colorHex: event.accentHex
            )

        case .humanCanonComplete:
            if viewportSize.width > 80 {
                camera.fitSnapshot(snapshot, viewportSize: viewportSize)
            }
            let center = snapshot.cloudCenter ?? CGPoint(x: snapshot.canvasSize.width * 0.5, y: snapshot.canvasSize.height * 0.5)
            camera.triggerGrandAtlasPulse(
                center: center,
                sectorAngles: snapshot.cloudSectors.map(\.centerAngleRadians),
                outerHorizonRadius: snapshot.outerHorizonRadius
            )
        }
    }
}

public struct TechTreeProgressJSONDocument: FileDocument {
    public static var readableContentTypes: [UTType] { [.json] }
    public var data: Data

    public init(data: Data) {
        self.data = data
    }

    public init(configuration: ReadConfiguration) throws {
        self.data = configuration.file.regularFileContents ?? Data()
    }

    public func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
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

extension Color {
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

// MARK: - 学术突破四重礼赞浮层（学习纪要提示条 / 学科登顶手札 / 已修毕人类可授之学全景手账）

private struct TechTreeBreakthroughRibbonBanner: View {
    let event: TechTreeBreakthroughEvent
    let onDismiss: () -> Void

    var body: some View {
        let shape = YuewenAtelierTokens.chamferShape(topLeading: 2, topTrailing: 10, bottomTrailing: 2, bottomLeading: 8)
        let accent = Color(hexString: event.accentHex)
        let iconName = event.kind == .singularity ? "circle.hexagongrid.fill" : "arrow.up.right.circle.fill"

        HStack(alignment: .top, spacing: 12) {
            Image(systemName: iconName)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(event.kind == .singularity ? Color(hexString: "#FACC15") : accent)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(event.kind == .singularity ? "学科理论奇点突破" : "学阶跃迁")
                        .font(.system(size: 10, weight: .black, design: .monospaced))
                        .foregroundStyle(Color(hexString: "#FACC15"))
                    if !event.subtitle.isEmpty {
                        Text("· \(event.subtitle)")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(YuewenAtelierTokens.warmApricotMuted)
                    }
                }
                Text(event.title)
                    .font(YuewenFonts.displaySerif(size: 15, bold: true))
                    .foregroundStyle(YuewenAtelierTokens.warmApricotPaper)
                if !event.epitaph.isEmpty {
                    Text(event.epitaph)
                        .font(YuewenFonts.humanistUI(size: 12, weight: .regular))
                        .foregroundStyle(YuewenAtelierTokens.warmApricotMuted)
                        .lineSpacing(3)
                        .lineLimit(3)
                }
            }

            Spacer(minLength: 6)

            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(YuewenAtelierTokens.warmApricotMuted)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(Color.white.opacity(0.1)))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("techtree.breakthroughRibbon.closeBtn")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: 580)
        .background(
            shape
                .fill(Color(red: 0.03, green: 0.09, blue: 0.07).opacity(0.96))
                .overlay(shape.strokeBorder(accent.opacity(0.75), lineWidth: 1.2))
                .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("techtree.breakthroughRibbon")
    }
}

private struct TechTreeBreakthroughCeremonyOverlay: View {
    let event: TechTreeBreakthroughEvent
    let metrics: TechTreeQuantifiedMetrics
    let graphTitle: String
    let onClose: () -> Void

    var body: some View {
        let isCanonComplete = (event.kind == .humanCanonComplete)
        let outerShape = YuewenAtelierTokens.chamferShape(topLeading: 3, topTrailing: 18, bottomTrailing: 3, bottomLeading: 12)
        let pillShape = YuewenAtelierTokens.chamferShape(topLeading: 1, topTrailing: 6, bottomTrailing: 1, bottomLeading: 4)
        let accent = isCanonComplete ? Color(hexString: "#FACC15") : Color(hexString: event.accentHex)

        ZStack {
            Color.black.opacity(isCanonComplete ? 0.72 : 0.62)
                .ignoresSafeArea()
                .onTapGesture { onClose() }

            VStack(alignment: .leading, spacing: 15) {
                HStack(spacing: 10) {
                    Image(systemName: isCanonComplete ? "book.closed.fill" : "scope")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(accent)
                    Text(isCanonComplete
                        ? "ALL TEACHABLE KNOWLEDGE COMPLETED · 全谱系修毕"
                        : "DIRECTION SUMMIT · \(event.disciplineName)")
                        .font(.system(size: 10.5, weight: .black, design: .monospaced))
                        .foregroundStyle(accent)
                    Spacer()
                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(YuewenAtelierTokens.warmApricotPaper)
                            .frame(width: 30, height: 30)
                            .background(Circle().fill(Color.white.opacity(0.12)))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("techtree.canonCompendium.closeBtn")
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text(event.title)
                        .font(YuewenFonts.displaySerif(size: isCanonComplete ? 25 : 22, bold: true))
                        .foregroundStyle(YuewenAtelierTokens.warmApricotPaper)

                    if !event.subtitle.isEmpty && !isCanonComplete {
                        Text(event.subtitle)
                            .font(.system(size: 12.5, weight: .bold))
                            .foregroundStyle(accent)
                    }

                    Text(event.epitaph)
                        .font(YuewenFonts.humanistUI(size: 13.5, weight: .medium))
                        .foregroundStyle(Color(hexString: "#FDE68A"))
                        .lineSpacing(5)
                }

                if !event.openProblemHint.isEmpty && !isCanonComplete {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("前方尚未写进教科书的真问题")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                        Text(event.openProblemHint)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(YuewenAtelierTokens.warmApricotPaper)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        pillShape
                            .fill(Color.white.opacity(0.06))
                            .overlay(pillShape.strokeBorder(YuewenAtelierTokens.vermilionAmber.opacity(0.45), lineWidth: 0.9))
                    )
                }

                if !event.completedTextbooks.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(isCanonComplete ? "已修毕代表性经典教材（部分）：" : "本方向已修毕经典教材：")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(YuewenAtelierTokens.warmApricotMuted)
                        Text(event.completedTextbooks.joined(separator: "  ·  "))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(YuewenAtelierTokens.warmApricotPaper.opacity(0.9))
                            .lineLimit(2)
                    }
                }

                if isCanonComplete {
                    HStack(spacing: 12) {
                        ceremonyStatBox(title: "攻克课程", value: "\(metrics.masteredNodes)/\(metrics.totalNodes)")
                        ceremonyStatBox(title: "教材章节", value: "\(metrics.completedKnowledgeUnits)/\(metrics.totalKnowledgeUnits)")
                        ceremonyStatBox(title: "方向顶点", value: "\(metrics.directionApexNodesMastered)/\(metrics.directionApexNodesTotal)")
                        ceremonyStatBox(title: "系统学时", value: "\(metrics.totalHours) h")
                    }
                } else {
                    Text("所属图谱：\(graphTitle) · 折合研究学时 \(event.totalDirectionHours) h · 该研究方向已在星图外缘永久点亮「峰顶信标光锥」")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(YuewenAtelierTokens.warmApricotMuted)
                }

                HStack {
                    Text(isCanonComplete
                        ? "所属图谱：\(graphTitle) · 全部可教定本与方向信标已永久点亮。"
                        : "你已踏上这一隅可教知识的最外沿，前路交由自由探索。")
                        .font(.caption)
                        .foregroundStyle(YuewenAtelierTokens.warmApricotMuted.opacity(0.85))
                    Spacer(minLength: 10)
                    Button(action: onClose) {
                        Text(isCanonComplete ? "合上手账，去向书外的真问题" : "继续拓展其他方向")
                            .font(YuewenFonts.humanistUI(size: 13, weight: .bold))
                            .foregroundStyle(YuewenAtelierTokens.deepForestGround)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 9)
                            .background(pillShape.fill(accent))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(24)
            .frame(maxWidth: 640)
            .background(
                outerShape
                    .fill(
                        LinearGradient(
                            colors: [Color(red: 0.027, green: 0.098, blue: 0.071), Color(red: 0.016, green: 0.055, blue: 0.039)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay(outerShape.strokeBorder(accent.opacity(0.88), lineWidth: 1.8))
                    .shadow(color: accent.opacity(0.24), radius: 26, y: 8)
            )
            .padding(24)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(isCanonComplete ? "techtree.canonCompendiumOverlay" : "techtree.directionSummitOverlay")
        }
    }

    private func ceremonyStatBox(title: String, value: String) -> some View {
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
