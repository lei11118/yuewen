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
        return "\(activeGraph.id)|\(lp.hasCompletedOnboarding)|\(lp.selectedMajorIDs.joined(separator: ","))|\(lp.selectedSpecializationIDs.joined(separator: ","))|\(lp.collapseMasteredFoundation)|\(p.masteredNodeIDs.count)|\(p.inProgressNodeIDs.count)|\(p.completedUnitIDsByNode.count)"
    }

    public var body: some View {
        ZStack {
            if shouldShowOnboarding {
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
            } else {
                skillTreeWorkspaceView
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
        .environment(\.colorScheme, .light)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("techtree.atlas")
        .onAppear {
            rebuildSnapshotAndFocusFrontier()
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

    // MARK: - 主工作区：极简顶部状态栏 + 纵向攀登画布 + 右侧极简教学抽屉

    @ViewBuilder
    private var skillTreeWorkspaceView: some View {
        VStack(spacing: 0) {
            topStatusBar
            Divider().background(YuewenTheme.PaperLedger.inkSecondary.opacity(0.24))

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
                        focusTargetPoint: focusTargetPoint,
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
                        }
                    )
                }

                if let node = selectedNode {
                    nodeInspectorDrawer(node)
                        .padding(14)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
        }
        .background(YuewenTheme.PaperLedger.paperBase)
    }

    @ViewBuilder
    private var topStatusBar: some View {
        let vm = projection.visibleMetrics
        let pct = vm.totalNodes > 0 ? Int((Double(vm.masteredNodes) / Double(vm.totalNodes) * 100).rounded()) : 0
        let primaryMajor = projection.primaryMajorProgression?.major
        let specCount = model.techTreeProgress.learnerProfile.selectedSpecializationIDs.count

        HStack(spacing: 12) {
            Button {
                onClose?()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 12, weight: .bold))
                    Text("返回")
                        .font(YuewenFonts.humanistUI(size: 12.5, weight: .semibold))
                }
                .foregroundStyle(YuewenTheme.PaperLedger.inkPrimary)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    ArchitecturalChamferShape(uniform: 4)
                        .fill(YuewenTheme.PaperLedger.paperUnderSheet.opacity(0.85))
                        .overlay(ArchitecturalChamferShape(uniform: 4).strokeBorder(YuewenTheme.PaperLedger.inkPrimary.opacity(0.2), lineWidth: 0.9))
                )
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("techtree.closeBtn")

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(primaryMajor?.title ?? "个人已掌握技能树")
                        .font(YuewenFonts.displaySerif(size: 16, bold: true))
                        .foregroundStyle(YuewenTheme.PaperLedger.inkPrimary)
                        .lineLimit(1)

                    if let primaryMajor {
                        Text(specCount > 0 ? "专精深造 (\(specCount))" : "大学专业 · \(primaryMajor.gateTitle)")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(YuewenTheme.PaperLedger.paperBase)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(specCount > 0 ? YuewenTheme.PaperLedger.marginOrangeRule : YuewenTheme.PaperLedger.spineLeather))
                    }
                }
                Text("仅显现已掌握、当前所选专业/专精及其先修前置")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(YuewenTheme.PaperLedger.inkSecondary)
            }

            Spacer(minLength: 8)

            // 量化学习进度条
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text("本阶进度 \(vm.masteredNodes)/\(vm.totalNodes) 门（\(pct)%）")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundStyle(YuewenTheme.PaperLedger.inkPrimary)
                        Text("· \(vm.completedKnowledgeUnits)/\(vm.totalKnowledgeUnits) 单元 · \(vm.completedHours)h")
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .foregroundStyle(YuewenTheme.PaperLedger.inkSecondary)
                    }
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Rectangle()
                                .fill(YuewenTheme.PaperLedger.inkPrimary.opacity(0.12))
                            Rectangle()
                                .fill(YuewenTheme.PaperLedger.spineOrangeBand)
                                .frame(width: vm.totalNodes > 0 ? geo.size.width * min(1.0, Double(vm.masteredNodes) / Double(vm.totalNodes)) : 0)
                        }
                    }
                    .frame(minWidth: 100, maxWidth: 180, minHeight: 4, maxHeight: 4)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(
                ArchitecturalChamferShape(uniform: 4)
                    .fill(Color.white.opacity(0.72))
                    .overlay(ArchitecturalChamferShape(uniform: 4).strokeBorder(YuewenTheme.PaperLedger.ruledInkLine, lineWidth: 0.9))
            )

            Spacer(minLength: 8)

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
                            .font(YuewenFonts.humanistUI(size: 11.5, weight: .bold))
                    }
                    .foregroundStyle(YuewenTheme.PaperLedger.paperBase)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6.5)
                    .background(
                        ArchitecturalChamferShape(uniform: 4)
                            .fill(YuewenTheme.PaperLedger.marginOrangeRule)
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
                    Text("定位前线")
                        .font(YuewenFonts.humanistUI(size: 11.5, weight: .semibold))
                }
                .foregroundStyle(YuewenTheme.PaperLedger.inkPrimary)
                .padding(.horizontal, 10)
                .padding(.vertical, 6.5)
                .background(
                    ArchitecturalChamferShape(uniform: 4)
                        .fill(YuewenTheme.PaperLedger.paperBase)
                        .overlay(ArchitecturalChamferShape(uniform: 4).strokeBorder(YuewenTheme.PaperLedger.inkPrimary.opacity(0.24), lineWidth: 0.9))
                )
            }
            .buttonStyle(.plain)
            .fixedSize(horizontal: true, vertical: false)
            .layoutPriority(1)
            .accessibilityIdentifier("techtree.focusFrontierBtn")

            Button {
                isEditingProfile = true
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 11, weight: .bold))
                    Text("选课与专业")
                        .font(YuewenFonts.humanistUI(size: 11.5, weight: .semibold))
                }
                .foregroundStyle(YuewenTheme.PaperLedger.paperBase)
                .padding(.horizontal, 11)
                .padding(.vertical, 6.5)
                .background(
                    ArchitecturalChamferShape(uniform: 4)
                        .fill(YuewenTheme.PaperLedger.spineLeather)
                )
            }
            .buttonStyle(.plain)
            .fixedSize(horizontal: true, vertical: false)
            .layoutPriority(1)
            .accessibilityIdentifier("techtree.editProfileBtn")
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 9)
        .background(YuewenTheme.PaperLedger.paperUnderSheet.opacity(0.5))
    }

    @ViewBuilder
    private var emptySkillTreeStateView: some View {
        VStack(spacing: 14) {
            Image(systemName: "leaf.circle")
                .font(.system(size: 38))
                .foregroundStyle(YuewenTheme.PaperLedger.spineLeather)
            Text("当前技能树尚未开启任何课程")
                .font(YuewenFonts.displaySerif(size: 18, bold: true))
                .foregroundStyle(YuewenTheme.PaperLedger.inkPrimary)
            Text("未选专业时，画布严格不提前泄露未掌握内容。请勾选已修过的中小学基础课程，或选定大学专业开启你的成长阶梯。")
                .font(YuewenFonts.humanistUI(size: 13, weight: .regular))
                .foregroundStyle(YuewenTheme.PaperLedger.inkSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
            Button {
                isEditingProfile = true
            } label: {
                Text("勾选基础课 / 选择大学专业")
                    .font(YuewenFonts.humanistUI(size: 13, weight: .bold))
                    .foregroundStyle(YuewenTheme.PaperLedger.paperBase)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(
                        ArchitecturalChamferShape(uniform: 5)
                            .fill(YuewenTheme.PaperLedger.spineLeather)
                    )
            }
            .buttonStyle(.plain)
        }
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
                        Text("教科书与参考体系")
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
            progress: model.techTreeProgress
        )
    }

    private func rebuildSnapshotAndFocusFrontier() {
        let snap = TechTreeLayoutEngine.computeSkillTreeLayout(
            projection: projection,
            progress: model.techTreeProgress
        )
        skillTreeSnapshot = snap
        focusTargetPoint = snap.suggestedFocusPoint
        focusToken += 1
    }
}
