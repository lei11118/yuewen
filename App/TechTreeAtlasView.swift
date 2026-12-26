import SwiftUI

/// 跃文 v5 · 量化教学式渐进技能树总控视图（彻底取消星云，仅显示已掌握基石 + 所选专业/专精及先修前置）
public struct TechTreeAtlasView: View {
    @Bindable public var model: PrototypeWorkspaceModel
    public var onClose: (() -> Void)?

    @State private var skillTreeSnapshot: TechTreeSkillTreeSnapshot = .empty
    @State private var selectedNodeID: String?
    @State private var focusToken: Int = 0
    @State private var focusTargetPoint: CGPoint?
    @State private var isEditingProfile: Bool = false
    @State private var isShowingSpecPicker: Bool = false
    @State private var isShowingBackdropSettings: Bool = false
    @State private var focusedTreeID: String?

    private var atelierPalette: TechTreeAtelierPalette {
        TechTreeAtelierPalette.resolve(
            palette: model.skillTreePalettePreset,
            backdrop: model.skillTreeBackdropPreset
        )
    }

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

    private var projection: TechTreeVisibilityProjection {
        model.techTreeVisibilityProjection
    }

    private var shouldShowOnboarding: Bool {
        !model.techTreeProgress.learnerProfile.hasCompletedOnboarding || isEditingProfile
    }

    private var selectedNode: TechTreeNode? {
        guard let selectedNodeID, projection.visibleNodeIDs.contains(selectedNodeID) else {
            return nil
        }
        return activeGraph.node(for: selectedNodeID)
    }

    private var nextFrontierNode: TechTreeNode? {
        if let firstQuest = projection.visibleMetrics.recommendedQuests.first {
            return firstQuest.node
        }
        return projection.visibleNodes.first { node in
            let st = activeGraph.unlockState(
                for: node.id,
                masteredIDs: model.techTreeProgress.masteredNodeIDs,
                inProgressIDs: model.techTreeProgress.inProgressNodeIDs
            )
            return st == .inProgress || st == .available
        }
    }

    private var layoutStateKey: String {
        let p = model.techTreeProgress
        let lp = p.learnerProfile
        return "\(activeGraph.id)|\(model.isTechTreeLoaded)|\(lp.hasCompletedOnboarding)|\(lp.selectedMajorIDs.joined(separator: ","))|\(lp.selectedSpecializationIDs.joined(separator: ","))|\(lp.collapseMasteredFoundation)|\(lp.preferredDisplayMode.rawValue)|\(p.masteredNodeIDs.count)|\(p.inProgressNodeIDs.count)|\(p.completedUnitIDsByNode.count)"
    }

    public var body: some View {
        ZStack {
            FrostedBackdropCanvas(
                preset: model.skillTreeBackdropPreset,
                palettePreset: model.skillTreePalettePreset,
                customImageURL: model.customBackdropImageURL(for: .skillTree),
                customImageToken: model.skillTreeCustomBackdropVersionToken,
                frostDensity: model.skillTreeBackdropFrostDensity,
                rainIntensity: 0,
                isPaused: true
            )
            .ignoresSafeArea()

            if !model.isTechTreeLoaded && model.techTreeGraphs.isEmpty {
                VStack(spacing: 12) {
                    ProgressView()
                        .tint(atelierPalette.masteredBorder)
                    Text("正在装入人类知识技能图谱…")
                        .font(YuewenFonts.displaySerif(size: 15, bold: true))
                        .foregroundStyle(atelierPalette.headerTextPrimary)
                }
                .padding(24)
                .background(
                    ArchitecturalChamferShape(uniform: 8)
                        .fill(atelierPalette.panelFill)
                        .overlay(ArchitecturalChamferShape(uniform: 8).strokeBorder(atelierPalette.panelBorder, lineWidth: 1.0))
                )
            } else if shouldShowOnboarding {
                TechTreeOnboardingView(
                    graph: activeGraph,
                    majorCatalog: model.techTreeMajorCatalog,
                    initialClaimedK12IDs: model.techTreeProgress.learnerProfile.claimedK12NodeIDs,
                    initialMajorID: model.techTreeProgress.learnerProfile.selectedMajorIDs.first,
                    onComplete: { claimedK12, chosenMajor in
                        model.completeTechTreeOnboarding(claimedK12NodeIDs: claimedK12, selectedMajorID: chosenMajor)
                        isEditingProfile = false
                        selectedNodeID = nil
                        rebuildSnapshotAndFocusFrontier()
                    },
                    onDismiss: {
                        if isEditingProfile && model.techTreeProgress.learnerProfile.hasCompletedOnboarding {
                            isEditingProfile = false
                        } else {
                            onClose?()
                        }
                    }
                )
                .environment(\.colorScheme, .light)
            } else {
                skillTreeWorkspaceView
            }

            if isShowingBackdropSettings {
                BackdropSettingsView(
                    model: model,
                    initialScope: .skillTree,
                    onOpenBackupSettings: {
                        isShowingBackdropSettings = false
                        onClose?()
                        model.isBackupSettingsOpen = true
                    },
                    onClose: { isShowingBackdropSettings = false }
                )
                .zIndex(35)
            }

            if let ribbon = model.activeBreakthroughRibbon, model.activeBreakthroughCeremony == nil {
                VStack {
                    Spacer()
                    breakthroughRibbonView(ribbon)
                        .padding(.bottom, 22)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .zIndex(30)
            }

            if let ceremony = model.activeBreakthroughCeremony {
                breakthroughCeremonyOverlay(ceremony)
                    .zIndex(40)
            }
        }
        .preferredColorScheme(atelierPalette.isDarkSurface ? .dark : .light)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("techtree.atlas")
        .task {
            if !model.isTechTreeLoaded {
                await model.loadTechTreeStateAsync()
            }
            rebuildSnapshotAndFocusFrontier()
        }
        .onAppear {
            if model.isTechTreeLoaded || !model.techTreeGraphs.isEmpty {
                rebuildSnapshotAndFocusFrontier()
            }
        }
        .onChange(of: layoutStateKey) { _, _ in
            rebuildSnapshot()
        }
        .sheet(isPresented: $isShowingSpecPicker) {
            TechTreeSpecializationPickerSheet(
                graph: activeGraph,
                projection: projection,
                initialSelectedIDs: model.techTreeProgress.learnerProfile.selectedSpecializationIDs,
                onConfirm: { selectedDirs in
                    model.setTechTreeSpecializationSelection(selectedDirs)
                    isShowingSpecPicker = false
                    rebuildSnapshotAndFocusFrontier()
                },
                onClose: {
                    isShowingSpecPicker = false
                }
            )
            .environment(\.colorScheme, .light)
        }
    }

    // MARK: - 主工作区：星历铜版顶栏 + 多树对称画布 + 伴随树聚焦胶囊栏 + 节点详情抽屉

    @ViewBuilder
    private var skillTreeWorkspaceView: some View {
        VStack(spacing: 0) {
            topStatusBar
            Rectangle()
                .fill(atelierPalette.primaryFrameInnerGold)
                .frame(height: 0.9)

            if projection.orderedTreeColumns.count > 1 {
                companionFocusStrip
                Rectangle()
                    .fill(atelierPalette.draftingRuleLine)
                    .frame(height: 0.7)
            }

            ZStack(alignment: .trailing) {
                if projection.visibleNodes.isEmpty {
                    emptySkillTreeStateView
                } else {
                    TechTreeStageCanvasView(
                        graph: activeGraph,
                        projection: projection,
                        snapshot: skillTreeSnapshot,
                        progress: model.techTreeProgress,
                        selectedNodeID: selectedNodeID,
                        focusToken: focusToken,
                        focusTargetPoint: focusTargetPoint ?? skillTreeSnapshot.suggestedFocusPoint,
                        atelierPalette: atelierPalette,
                        onSelectNode: { id in
                            withAnimation(YuewenMotion.snappyTap) {
                                selectedNodeID = id
                            }
                        },
                        onTapEmpty: {
                            withAnimation(YuewenMotion.snappyTap) {
                                selectedNodeID = nil
                            }
                        },
                        onToggleFoundationCollapse: {
                            model.toggleCollapseMasteredFoundation()
                        },
                        onTapPromotionGate: {
                            isShowingSpecPicker = true
                        },
                        onFocusTree: { header in
                            focusedTreeID = header.id
                        }
                    )
                }

                if let node = selectedNode {
                    nodeInspectorDrawer(node)
                        .environment(\.colorScheme, .light)
                        .padding(14)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
        }
    }

    @ViewBuilder
    private var companionFocusStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Text("多树星域镜头：")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(atelierPalette.headerTextSecondary)

                ForEach(projection.orderedTreeColumns) { col in
                    let isPrimary = col.role == .primaryMajor
                    let isFocused = (focusedTreeID ?? projection.primaryTreeColumn?.id) == col.id
                    let roleLabel: String = switch col.role {
                    case .primaryMajor: "主树"
                    case .prerequisiteWing: "左先修"
                    case .learnedWing: "右已修"
                    }
                    Button {
                        if let header = skillTreeSnapshot.treeHeaders.first(where: { $0.id == col.id }) {
                            focusedTreeID = header.id
                            focusTargetPoint = header.focusPoint
                            focusToken += 1
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Text(roleLabel)
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(isPrimary ? atelierPalette.masteredTextSecondary : atelierPalette.headerTextSecondary)
                            Text(col.title)
                                .font(YuewenFonts.humanistUI(size: 11.5, weight: isPrimary ? .bold : .semibold))
                                .foregroundStyle(isPrimary ? atelierPalette.masteredTextPrimary : atelierPalette.headerTextPrimary)
                            Text("\(col.masteredCount)/\(col.totalCount)")
                                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(isPrimary ? atelierPalette.masteredTextSecondary : atelierPalette.headerTextSecondary)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            ArchitecturalChamferShape(uniform: 4)
                                .fill(isPrimary ? atelierPalette.masteredFill.opacity(0.92) : atelierPalette.panelFill)
                                .overlay(
                                    ArchitecturalChamferShape(uniform: 4).strokeBorder(
                                        isFocused ? atelierPalette.primaryFrameOuterGold : atelierPalette.panelBorder.opacity(0.65),
                                        lineWidth: isFocused ? 1.3 : 0.8
                                    )
                                )
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("techtree.companionPill.\(col.id)")
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 6)
        }
        .background(atelierPalette.panelFill.opacity(0.75))
    }

    @ViewBuilder
    private var topStatusBar: some View {
        let vm = projection.visibleMetrics
        let pct = vm.totalNodes > 0 ? Int((Double(vm.masteredNodes) / Double(vm.totalNodes) * 100).rounded()) : 0
        let primaryMajor = projection.primaryMajorProgression?.major
        let specCount = model.techTreeProgress.learnerProfile.selectedSpecializationIDs.count
        let currentMode = model.techTreeProgress.learnerProfile.preferredDisplayMode

        HStack(spacing: 10) {
            Button {
                onClose?()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 12, weight: .bold))
                    Text("返回")
                        .font(YuewenFonts.humanistUI(size: 12, weight: .semibold))
                }
                .foregroundStyle(atelierPalette.headerTextPrimary)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    ArchitecturalChamferShape(uniform: 4)
                        .fill(atelierPalette.panelFill)
                        .overlay(ArchitecturalChamferShape(uniform: 4).strokeBorder(atelierPalette.panelBorder, lineWidth: 0.9))
                )
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("techtree.closeBtn")

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(primaryMajor?.title ?? "个人已掌握技能树")
                        .font(YuewenFonts.displaySerif(size: 15.5, bold: true))
                        .foregroundStyle(atelierPalette.headerTextPrimary)
                        .lineLimit(1)

                    if let primaryMajor {
                        Text(specCount > 0 ? "专精深造 (\(specCount))" : primaryMajor.gateTitle)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(atelierPalette.masteredTextPrimary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(specCount > 0 ? atelierPalette.inProgressFill : atelierPalette.masteredFill))
                    }
                }
                Text("主技能树居中鎏金框 · 左右对称伴随先修与已修分支")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(atelierPalette.headerTextSecondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 6)

            // 量化学习进度条
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text("\(vm.masteredNodes)/\(vm.totalNodes) 门（\(pct)%）")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundStyle(atelierPalette.headerTextPrimary)
                        Text("· \(vm.completedKnowledgeUnits)/\(vm.totalKnowledgeUnits) 单元 · \(vm.completedHours)h")
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .foregroundStyle(atelierPalette.headerTextSecondary)
                    }
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Rectangle()
                                .fill(atelierPalette.headerTextSecondary.opacity(0.22))
                            Rectangle()
                                .fill(atelierPalette.inProgressFill)
                                .frame(width: vm.totalNodes > 0 ? geo.size.width * min(1.0, Double(vm.masteredNodes) / Double(vm.totalNodes)) : 0)
                        }
                    }
                    .frame(minWidth: 96, maxWidth: 160, minHeight: 4, maxHeight: 4)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                ArchitecturalChamferShape(uniform: 4)
                    .fill(atelierPalette.panelFill)
                    .overlay(ArchitecturalChamferShape(uniform: 4).strokeBorder(atelierPalette.panelBorder, lineWidth: 0.9))
            )

            // 纵梯 / 同心圆 双视图切换器
            HStack(spacing: 3) {
                ForEach(TechTreeDisplayMode.allCases) { mode in
                    let isOn = currentMode == mode
                    Button {
                        model.setTechTreeDisplayMode(mode)
                        rebuildSnapshotAndFocusFrontier()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: mode.symbolName)
                                .font(.system(size: 10.5, weight: .semibold))
                            Text(mode == .verticalLadder ? "纵梯" : "同心圆")
                                .font(YuewenFonts.humanistUI(size: 11, weight: .bold))
                        }
                        .foregroundStyle(isOn ? atelierPalette.masteredTextPrimary : atelierPalette.headerTextSecondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5.5)
                        .background(
                            ArchitecturalChamferShape(uniform: 3)
                                .fill(isOn ? atelierPalette.masteredFill : Color.clear)
                        )
                    }
                    .buttonStyle(.plain)
                    .fixedSize(horizontal: true, vertical: false)
                    .accessibilityIdentifier("techtree.displayMode.\(mode.rawValue)")
                }
            }
            .padding(3)
            .background(
                ArchitecturalChamferShape(uniform: 4)
                    .fill(atelierPalette.panelFill)
                    .overlay(ArchitecturalChamferShape(uniform: 4).strokeBorder(atelierPalette.panelBorder, lineWidth: 0.9))
            )

            if let frontier = nextFrontierNode {
                Button {
                    selectedNodeID = frontier.id
                    if let placement = skillTreeSnapshot.nodeByID[frontier.id] {
                        focusTargetPoint = placement.center
                        focusToken += 1
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "flame.fill")
                            .font(.system(size: 11, weight: .bold))
                        Text("下一关")
                            .font(YuewenFonts.humanistUI(size: 11, weight: .bold))
                    }
                    .foregroundStyle(atelierPalette.inProgressTextPrimary)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(
                        ArchitecturalChamferShape(uniform: 4)
                            .fill(atelierPalette.inProgressFill)
                    )
                }
                .buttonStyle(.plain)
                .fixedSize(horizontal: true, vertical: false)
                .layoutPriority(1)
                .accessibilityIdentifier("techtree.quickQuestBtn")
            }

            Button {
                focusTargetPoint = skillTreeSnapshot.suggestedFocusPoint
                focusToken += 1
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "scope")
                        .font(.system(size: 11, weight: .bold))
                    Text("前线")
                        .font(YuewenFonts.humanistUI(size: 11, weight: .semibold))
                }
                .foregroundStyle(atelierPalette.headerTextPrimary)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(
                    ArchitecturalChamferShape(uniform: 4)
                        .fill(atelierPalette.panelFill)
                        .overlay(ArchitecturalChamferShape(uniform: 4).strokeBorder(atelierPalette.panelBorder, lineWidth: 0.9))
                )
            }
            .buttonStyle(.plain)
            .fixedSize(horizontal: true, vertical: false)
            .layoutPriority(1)
            .accessibilityIdentifier("techtree.focusFrontierBtn")

            Button {
                isShowingBackdropSettings = true
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "paintpalette")
                        .font(.system(size: 11, weight: .bold))
                    Text("外观")
                        .font(YuewenFonts.humanistUI(size: 11, weight: .semibold))
                }
                .foregroundStyle(atelierPalette.headerTextPrimary)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(
                    ArchitecturalChamferShape(uniform: 4)
                        .fill(atelierPalette.panelFill)
                        .overlay(ArchitecturalChamferShape(uniform: 4).strokeBorder(atelierPalette.panelBorder, lineWidth: 0.9))
                )
            }
            .buttonStyle(.plain)
            .fixedSize(horizontal: true, vertical: false)
            .layoutPriority(1)
            .accessibilityIdentifier("techtree.appearanceBtn")

            Button {
                isEditingProfile = true
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 11, weight: .bold))
                    Text("选课与专业")
                        .font(YuewenFonts.humanistUI(size: 11, weight: .semibold))
                }
                .foregroundStyle(atelierPalette.masteredTextPrimary)
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(
                    ArchitecturalChamferShape(uniform: 4)
                        .fill(atelierPalette.masteredFill)
                        .overlay(ArchitecturalChamferShape(uniform: 4).strokeBorder(atelierPalette.primaryFrameOuterGold, lineWidth: 0.9))
                )
            }
            .buttonStyle(.plain)
            .fixedSize(horizontal: true, vertical: false)
            .layoutPriority(1)
            .accessibilityIdentifier("techtree.editProfileBtn")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(atelierPalette.panelFill.opacity(0.92))
    }

    @ViewBuilder
    private var emptySkillTreeStateView: some View {
        VStack(spacing: 14) {
            Image(systemName: "leaf.circle")
                .font(.system(size: 38))
                .foregroundStyle(atelierPalette.masteredBorder)
            Text("当前技能树尚未开启任何课程")
                .font(YuewenFonts.displaySerif(size: 18, bold: true))
                .foregroundStyle(atelierPalette.headerTextPrimary)
            Text("未选专业时，画布严格不提前泄露未掌握内容。请勾选已修过的基础通识课程，或选定专业开启你的成长阶梯。")
                .font(YuewenFonts.humanistUI(size: 13, weight: .regular))
                .foregroundStyle(atelierPalette.headerTextSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
            Button {
                isEditingProfile = true
            } label: {
                Text("勾选基础课 / 选择专业")
                    .font(YuewenFonts.humanistUI(size: 13, weight: .bold))
                    .foregroundStyle(atelierPalette.masteredTextPrimary)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(
                        ArchitecturalChamferShape(uniform: 5)
                            .fill(atelierPalette.masteredFill)
                            .overlay(ArchitecturalChamferShape(uniform: 5).strokeBorder(atelierPalette.primaryFrameOuterGold, lineWidth: 1.0))
                    )
            }
            .buttonStyle(.plain)
        }
        .padding(28)
        .background(
            ArchitecturalChamferShape(uniform: 8)
                .fill(atelierPalette.panelFill)
                .overlay(ArchitecturalChamferShape(uniform: 8).strokeBorder(atelierPalette.panelBorder, lineWidth: 1.0))
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - 右侧极简教学详情抽屉

    @ViewBuilder
    private func nodeInspectorDrawer(_ node: TechTreeNode) -> some View {
        let status = activeGraph.unlockState(
            for: node.id,
            masteredIDs: model.techTreeProgress.masteredNodeIDs,
            inProgressIDs: model.techTreeProgress.inProgressNodeIDs
        )
        let role = projection.roleByNodeID[node.id] ?? .foundationMastered
        let units = node.resolvedKnowledgeUnits(includingCustom: model.techTreeProgress.customUnitsByNode)
        let completedSet = model.techTreeProgress.completedUnitIDs(for: node)
        let visiblePrereqs = node.prerequisiteIDs.compactMap { pid -> TechTreeNode? in
            guard projection.visibleNodeIDs.contains(pid) else { return nil }
            return activeGraph.node(for: pid)
        }
        let unmasteredAncestors = activeGraph.ancestors(of: node.id).filter { !model.techTreeProgress.masteredNodeIDs.contains($0) }

        let drawerShape = ArchitecturalChamferShape(topLeading: 2, topTrailing: 10, bottomTrailing: 2, bottomLeading: 8)
        VStack(alignment: .leading, spacing: 0) {
            // 抽屉页眉
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(role.badgeTitle)
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(YuewenTheme.PaperLedger.paperBase)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(YuewenTheme.PaperLedger.spineLeather))

                        Text(node.stage.shortTitle)
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(YuewenTheme.PaperLedger.inkSecondary)

                        if let bridgeDom = projection.prereqBridgeSourceDomainByNodeID[node.id] {
                            Text("· 来源：\(bridgeDom.shortTitle)")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(Color(red: 0.25, green: 0.36, blue: 0.56))
                        }
                    }

                    Text(node.title)
                        .font(YuewenFonts.displaySerif(size: 16, bold: true))
                        .foregroundStyle(YuewenTheme.PaperLedger.inkPrimary)

                    if !node.subtitle.isEmpty {
                        Text(node.subtitle)
                            .font(YuewenFonts.humanistUI(size: 11, weight: .medium))
                            .foregroundStyle(YuewenTheme.PaperLedger.inkSecondary)
                    }
                }

                Spacer()

                Button {
                    withAnimation(YuewenMotion.snappyTap) {
                        selectedNodeID = nil
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(YuewenTheme.PaperLedger.inkPrimary)
                        .frame(width: 28, height: 28)
                        .background(
                            ArchitecturalChamferShape(uniform: 4)
                                .fill(YuewenTheme.PaperLedger.paperUnderSheet.opacity(0.85))
                        )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("techtree.inspector.closeBtn")
            }
            .padding(14)
            .background(YuewenTheme.PaperLedger.paperUnderSheet.opacity(0.45))

            Divider().background(YuewenTheme.PaperLedger.ruledInkLine)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    // 权威教材出处与预计学时
                    VStack(alignment: .leading, spacing: 5) {
                        Text("经典代表著作")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(YuewenTheme.PaperLedger.inkSecondary)
                        Text(node.primaryTextbook)
                            .font(YuewenFonts.humanistUI(size: 12, weight: .semibold))
                            .foregroundStyle(YuewenTheme.PaperLedger.inkPrimary)
                        Text("预计修读学时：\(node.estimatedHours) h · 总经验：\(node.totalXP(includingCustom: model.techTreeProgress.customUnitsByNode)) XP")
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(YuewenTheme.PaperLedger.inkSecondary)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        ArchitecturalChamferShape(uniform: 4)
                            .fill(Color.white.opacity(0.7))
                            .overlay(ArchitecturalChamferShape(uniform: 4).strokeBorder(YuewenTheme.PaperLedger.ruledInkLine, lineWidth: 0.8))
                    )

                    // 所需前置依赖（支持一键跳转 / 补齐前置）
                    if !visiblePrereqs.isEmpty || !unmasteredAncestors.isEmpty {
                        VStack(alignment: .leading, spacing: 7) {
                            HStack {
                                Text("先修前置节点")
                                    .font(.system(size: 10.5, weight: .bold))
                                    .foregroundStyle(YuewenTheme.PaperLedger.inkSecondary)
                                Spacer()
                                if !unmasteredAncestors.isEmpty {
                                    Button("点亮缺口前置 (\(unmasteredAncestors.count))") {
                                        model.unlockTechTreeAncestors(for: node.id)
                                    }
                                    .font(.system(size: 10.5, weight: .bold))
                                    .foregroundStyle(YuewenTheme.PaperLedger.marginOrangeRule)
                                    .buttonStyle(.plain)
                                }
                            }

                            ForEach(visiblePrereqs) { p in
                                let pDone = model.techTreeProgress.masteredNodeIDs.contains(p.id)
                                Button {
                                    selectedNodeID = p.id
                                    if let pl = skillTreeSnapshot.nodeByID[p.id] {
                                        focusTargetPoint = pl.center
                                        focusToken += 1
                                    }
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: pDone ? "checkmark.circle.fill" : "circle")
                                            .font(.system(size: 11))
                                            .foregroundStyle(pDone ? YuewenTheme.PaperLedger.spineLeather : YuewenTheme.PaperLedger.marginOrangeRule)
                                        Text(p.title)
                                            .font(YuewenFonts.humanistUI(size: 11.5, weight: .medium))
                                            .foregroundStyle(YuewenTheme.PaperLedger.inkPrimary)
                                            .lineLimit(1)
                                        Spacer()
                                        Image(systemName: "arrow.turn.right.up")
                                            .font(.system(size: 10))
                                            .foregroundStyle(YuewenTheme.PaperLedger.inkSecondary)
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 6)
                                    .background(
                                        ArchitecturalChamferShape(uniform: 3)
                                            .fill(Color.white.opacity(0.62))
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    // 教科书章节/知识点打卡清单
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("教学知识点打卡")
                                .font(.system(size: 10.5, weight: .bold))
                                .foregroundStyle(YuewenTheme.PaperLedger.inkSecondary)
                            Spacer()
                            Text("\(status == .mastered ? units.count : completedSet.count)/\(units.count)")
                                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(YuewenTheme.PaperLedger.spineLeather)
                        }

                        ForEach(units) { unit in
                            let unitDone = status == .mastered || completedSet.contains(unit.id)
                            Button {
                                model.toggleTechTreeKnowledgeUnit(unit.id, in: node)
                            } label: {
                                HStack(alignment: .top, spacing: 8) {
                                    Image(systemName: unitDone ? "checkmark.square.fill" : "square")
                                        .font(.system(size: 13.5))
                                        .foregroundStyle(unitDone ? YuewenTheme.PaperLedger.spineLeather : YuewenTheme.PaperLedger.inkSecondary.opacity(0.55))
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(unit.title)
                                            .font(YuewenFonts.humanistUI(size: 12, weight: .medium))
                                            .foregroundStyle(YuewenTheme.PaperLedger.inkPrimary)
                                            .multilineTextAlignment(.leading)
                                        if !unit.textbookRef.isEmpty {
                                            Text(unit.textbookRef)
                                                .font(.system(size: 10))
                                                .foregroundStyle(YuewenTheme.PaperLedger.inkSecondary)
                                        }
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(8)
                                .background(
                                    ArchitecturalChamferShape(uniform: 4)
                                        .fill(unitDone ? YuewenTheme.PaperLedger.spineLeather.opacity(0.08) : Color.white.opacity(0.65))
                                        .overlay(ArchitecturalChamferShape(uniform: 4).strokeBorder(YuewenTheme.PaperLedger.ruledInkLine, lineWidth: 0.7))
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    // 教学终点前沿未决问题提示
                    if node.isDirectionApex || node.isTeachableFrontierEdge {
                        let voidText = node.frontierVoidTopic.isEmpty ? node.apexOpenProblemHint : node.frontierVoidTopic
                        if !voidText.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                Label("可授之学终点 · 未决前沿", systemImage: "crown.fill")
                                    .font(.system(size: 10.5, weight: .bold))
                                    .foregroundStyle(YuewenTheme.PaperLedger.spineOrangeBand)
                                Text(voidText)
                                    .font(YuewenFonts.humanistUI(size: 11.5, weight: .regular))
                                    .foregroundStyle(YuewenTheme.PaperLedger.inkPrimary)
                            }
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                ArchitecturalChamferShape(uniform: 4)
                                    .fill(YuewenTheme.PaperLedger.spineOrangeBand.opacity(0.11))
                                    .overlay(ArchitecturalChamferShape(uniform: 4).strokeBorder(YuewenTheme.PaperLedger.spineOrangeBand.opacity(0.45), lineWidth: 0.9))
                            )
                        }
                    }
                }
                .padding(14)
            }

            Divider().background(YuewenTheme.PaperLedger.inkSecondary.opacity(0.22))

            // 底部一键标记掌握主按钮
            Button {
                model.toggleTechTreeNodeMastered(node.id)
            } label: {
                let isMastered = status == .mastered
                HStack(spacing: 6) {
                    Image(systemName: isMastered ? "arrow.uturn.backward.circle" : "checkmark.seal.fill")
                        .font(.system(size: 13, weight: .bold))
                    Text(isMastered ? "取消掌握（回到未修）" : "标记本课程已掌握")
                        .font(YuewenFonts.humanistUI(size: 13, weight: .bold))
                }
                .foregroundStyle(isMastered ? YuewenTheme.PaperLedger.inkPrimary : YuewenTheme.PaperLedger.paperBase)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(
                    ArchitecturalChamferShape(uniform: 5)
                        .fill(isMastered ? YuewenTheme.PaperLedger.paperUnderSheet : YuewenTheme.PaperLedger.spineLeather)
                        .overlay(ArchitecturalChamferShape(uniform: 5).strokeBorder(isMastered ? YuewenTheme.PaperLedger.inkSecondary.opacity(0.3) : YuewenTheme.PaperLedger.spineOrangeBand, lineWidth: 1.0))
                )
            }
            .buttonStyle(.plain)
            .padding(14)
            .accessibilityIdentifier("techtree.status.mastered")
        }
        .frame(width: 342)
        .frame(maxHeight: .infinity)
        .background(
            drawerShape
                .fill(YuewenTheme.PaperLedger.paperBase.opacity(0.97))
                .overlay(drawerShape.strokeBorder(YuewenTheme.PaperLedger.inkPrimary.opacity(0.25), lineWidth: 1.0))
                .shadow(color: Color.black.opacity(0.14), radius: 14, x: -4, y: 4)
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("techtree.inspectorDrawer")
    }

    // MARK: - 阶层晋升与终点突破仪式弹窗

    private func breakthroughRibbonView(_ event: TechTreeBreakthroughEvent) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkles")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(YuewenTheme.PaperLedger.spineOrangeBand)
            VStack(alignment: .leading, spacing: 2) {
                Text(event.title)
                    .font(YuewenFonts.displaySerif(size: 13.5, bold: true))
                    .foregroundStyle(YuewenTheme.PaperLedger.paperBase)
                Text(event.epitaph)
                    .font(YuewenFonts.humanistUI(size: 11, weight: .medium))
                    .foregroundStyle(YuewenTheme.PaperLedger.paperBase.opacity(0.84))
                    .lineLimit(2)
            }
            Button {
                model.activeBreakthroughRibbon = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(YuewenTheme.PaperLedger.paperBase.opacity(0.75))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(
            ArchitecturalChamferShape(topLeading: 1, topTrailing: 8, bottomTrailing: 1, bottomLeading: 5)
                .fill(YuewenTheme.PaperLedger.spineLeather)
                .overlay(ArchitecturalChamferShape(topLeading: 1, topTrailing: 8, bottomTrailing: 1, bottomLeading: 5).strokeBorder(YuewenTheme.PaperLedger.spineOrangeBand, lineWidth: 1.1))
                .shadow(color: Color.black.opacity(0.22), radius: 12, y: 4)
        )
    }

    private func breakthroughCeremonyOverlay(_ event: TechTreeBreakthroughEvent) -> some View {
        ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    Image(systemName: event.kind == .humanCanonComplete ? "crown.fill" : "seal.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(YuewenTheme.PaperLedger.spineOrangeBand)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(event.title)
                            .font(YuewenFonts.displaySerif(size: 21, bold: true))
                            .foregroundStyle(YuewenTheme.PaperLedger.inkPrimary)
                        Text(event.subtitle)
                            .font(YuewenFonts.humanistUI(size: 12, weight: .semibold))
                            .foregroundStyle(YuewenTheme.PaperLedger.inkSecondary)
                    }
                    Spacer()
                }

                Divider().background(YuewenTheme.PaperLedger.ruledInkLine)

                Text(event.epitaph)
                    .font(YuewenFonts.humanistUI(size: 13.5, weight: .regular))
                    .foregroundStyle(YuewenTheme.PaperLedger.inkPrimary)
                    .lineSpacing(5)

                if !event.openProblemHint.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("前方未知疆域课题")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(YuewenTheme.PaperLedger.spineOrangeBand)
                        Text(event.openProblemHint)
                            .font(YuewenFonts.humanistUI(size: 12, weight: .semibold))
                            .foregroundStyle(YuewenTheme.PaperLedger.inkPrimary)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        ArchitecturalChamferShape(uniform: 4)
                            .fill(YuewenTheme.PaperLedger.spineOrangeBand.opacity(0.11))
                    )
                }

                HStack {
                    Spacer()
                    Button {
                        model.activeBreakthroughCeremony = nil
                    } label: {
                        Text("收下寄语 · 继续前行")
                            .font(YuewenFonts.humanistUI(size: 13, weight: .bold))
                            .foregroundStyle(YuewenTheme.PaperLedger.paperBase)
                            .padding(.horizontal, 20)
                            .padding(.vertical, 10)
                            .background(
                                ArchitecturalChamferShape(uniform: 5)
                                    .fill(YuewenTheme.PaperLedger.spineLeather)
                                    .overlay(ArchitecturalChamferShape(uniform: 5).strokeBorder(YuewenTheme.PaperLedger.spineOrangeBand, lineWidth: 1.0))
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("techtree.canonCompendium.closeBtn")
                }
            }
            .padding(24)
            .frame(maxWidth: 560)
            .background(
                ArchitecturalChamferShape(topLeading: 2, topTrailing: 12, bottomTrailing: 2, bottomLeading: 10)
                    .fill(YuewenTheme.PaperLedger.paperBase)
                    .overlay(ArchitecturalChamferShape(topLeading: 2, topTrailing: 12, bottomTrailing: 2, bottomLeading: 10).strokeBorder(YuewenTheme.PaperLedger.spineOrangeBand, lineWidth: 1.6))
                    .shadow(color: Color.black.opacity(0.28), radius: 24, y: 10)
            )
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("techtree.canonCompendiumOverlay")
        }
    }

    // MARK: - 布局重建辅助

    private func rebuildSnapshot() {
        skillTreeSnapshot = TechTreeLayoutEngine.computeSkillTreeLayout(
            projection: projection,
            progress: model.techTreeProgress,
            mode: model.techTreeProgress.learnerProfile.preferredDisplayMode
        )
    }

    private func rebuildSnapshotAndFocusFrontier() {
        let snap = TechTreeLayoutEngine.computeSkillTreeLayout(
            projection: projection,
            progress: model.techTreeProgress,
            mode: model.techTreeProgress.learnerProfile.preferredDisplayMode
        )
        skillTreeSnapshot = snap
        focusTargetPoint = snap.suggestedFocusPoint
        focusToken += 1
    }
}
