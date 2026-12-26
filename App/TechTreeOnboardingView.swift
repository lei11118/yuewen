import SwiftUI

/// 量化教学技能树 · 两步极简引导向导（暖宣纸 × 深墨绿 × 鎏金精装学籍风）
/// - 第 1 步：勾选小学 -> 初中 -> 高中已修课程（支持国内主科/新高考3+1+2快捷预设与逐门自选）
/// - 第 2 步：从 1,086 个真实大学专业（12 门类 · 93 专业类 · MOE 2025 + NCES CIP 2020）选择专业，预览即将显影的本科阶层与前置
public struct TechTreeOnboardingView: View {
    public let graph: TechTreeGraph
    public let majorCatalog: TechTreeMajorCatalog
    public let initialClaimedK12IDs: Set<String>
    public let initialMajorID: String?
    public let onComplete: (Set<String>, String?) -> Void
    public let onDismiss: (() -> Void)?

    @State private var step: Int = 1
    @State private var selectedK12IDs: Set<String>
    @State private var selectedMajorID: String?
    @State private var activeGateCode: String = ""
    @State private var activeGroupCode: String = ""
    @State private var majorSearchQuery: String = ""
    @State private var highSchoolTrack: TechTreeHighSchoolPrimaryTrack = .physics

    public init(
        graph: TechTreeGraph,
        majorCatalog: TechTreeMajorCatalog,
        initialClaimedK12IDs: Set<String>,
        initialMajorID: String?,
        onComplete: @escaping (Set<String>, String?) -> Void,
        onDismiss: (() -> Void)? = nil
    ) {
        self.graph = graph
        self.majorCatalog = majorCatalog
        self.initialClaimedK12IDs = initialClaimedK12IDs
        self.initialMajorID = initialMajorID
        self.onComplete = onComplete
        self.onDismiss = onDismiss
        self._selectedK12IDs = State(initialValue: initialClaimedK12IDs)
        self._selectedMajorID = State(initialValue: initialMajorID)
    }

    private var k12NodesByStage: [(stage: TechTreeTextbookStage, nodes: [TechTreeNode])] {
        [TechTreeTextbookStage.elementary, .middleSchool, .highSchool].map { st in
            let list = graph.nodes
                .filter { $0.stage == st }
                .sorted { lhs, rhs in
                    if lhs.curriculumRole != rhs.curriculumRole {
                        return lhs.curriculumRole.rawValue < rhs.curriculumRole.rawValue
                    }
                    if lhs.customOrder != rhs.customOrder { return lhs.customOrder < rhs.customOrder }
                    return lhs.id < rhs.id
                }
            return (st, list)
        }
    }

    private var allGates: [TechTreeMajorCategoryGroup] {
        majorCatalog.gates()
    }

    private var groupsInActiveGate: [TechTreeMajorCategoryGroup] {
        majorCatalog.groups(inGate: activeGateCode.isEmpty ? nil : activeGateCode)
    }

    private var filteredMajors: [TechTreeMajorSpec] {
        majorCatalog.filteredMajors(
            gateCode: activeGateCode.isEmpty ? nil : activeGateCode,
            groupCode: activeGroupCode.isEmpty ? nil : activeGroupCode,
            query: majorSearchQuery
        )
    }

    private var previewStats: (ugCount: Int, prereqCount: Int, dirCount: Int, sampleDirs: [String]) {
        guard let mid = selectedMajorID, let major = majorCatalog.major(for: mid) else {
            return (0, 0, 0, [])
        }
        let ugSet = Set(major.undergraduateNodeIDs)
        let nodeMap = Dictionary(uniqueKeysWithValues: graph.nodes.map { ($0.id, $0) })
        var prereqs = Set<String>()
        for id in ugSet {
            for p in nodeMap[id]?.prerequisiteIDs ?? [] where !ugSet.contains(p) && !selectedK12IDs.contains(p) {
                prereqs.insert(p)
            }
        }
        let sfMap = Dictionary(uniqueKeysWithValues: graph.subfields.map { ($0.id, $0.title) })
        let sampleTitles = major.unlockableDirectionIDs.prefix(4).compactMap { sfMap[$0] }
        return (ugSet.count, prereqs.count, major.unlockableDirectionIDs.count, sampleTitles)
    }

    public var body: some View {
        VStack(spacing: 0) {
            onboardingHeader
            Divider()
                .background(YuewenTheme.PaperLedger.inkSecondary.opacity(0.22))

            if step == 1 {
                stepOneK12View
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("techtree.onboarding.step1")
            } else {
                stepTwoMajorView
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("techtree.onboarding.step2")
            }
        }
        .background(YuewenTheme.PaperLedger.paperBase)
        .ignoresSafeArea(.keyboard, edges: .bottom)
    }

    @ViewBuilder
    private var onboardingHeader: some View {
        HStack(spacing: 14) {
            if let onDismiss {
                Button {
                    onDismiss()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 12, weight: .bold))
                        Text("返回")
                            .font(YuewenFonts.humanistUI(size: 13, weight: .semibold))
                    }
                    .foregroundStyle(YuewenTheme.PaperLedger.inkPrimary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        ArchitecturalChamferShape(uniform: 4)
                            .fill(YuewenTheme.PaperLedger.paperUnderSheet.opacity(0.8))
                            .overlay(ArchitecturalChamferShape(uniform: 4).strokeBorder(YuewenTheme.PaperLedger.inkPrimary.opacity(0.2), lineWidth: 0.9))
                    )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("techtree.onboarding.closeBtn")
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(step == 1 ? "个人学习技能树 · 第 1/2 步：确认基础课程" : "个人学习技能树 · 第 2/2 步：选择大学专业")
                    .font(YuewenFonts.displaySerif(size: 17, bold: true))
                    .foregroundStyle(YuewenTheme.PaperLedger.inkPrimary)
                Text(step == 1
                     ? "仅会显示你已掌握的技能；勾选小学、初中、高中已修课程作为攀登起点"
                     : "已收录全球 \(majorCatalog.majors.count) 个真实本科专业（\(majorCatalog.gateCount) 门类 · \(majorCatalog.groupCount) 专业类），选定后仅展开本专业路径与所需先修前置")
                    .font(YuewenFonts.humanistUI(size: 11.5, weight: .medium))
                    .foregroundStyle(YuewenTheme.PaperLedger.inkSecondary)
            }

            Spacer()

            HStack(spacing: 6) {
                stepBadge(index: 1, title: "小学→高中")
                Image(systemName: "arrow.right")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(YuewenTheme.PaperLedger.inkSecondary.opacity(0.6))
                stepBadge(index: 2, title: "大学专业")
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(YuewenTheme.PaperLedger.paperUnderSheet.opacity(0.45))
    }

    private func stepBadge(index: Int, title: String) -> some View {
        let isActive = step == index
        let isDone = step > index
        let bg = isActive ? YuewenTheme.PaperLedger.spineLeather : (isDone ? YuewenTheme.PaperLedger.spineOrangeBand.opacity(0.22) : YuewenTheme.PaperLedger.paperBase)
        let fg = isActive ? YuewenTheme.PaperLedger.paperBase : YuewenTheme.PaperLedger.inkPrimary
        return HStack(spacing: 4) {
            Text("\(index)")
                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
            Text(title)
                .font(YuewenFonts.humanistUI(size: 11, weight: .semibold))
        }
        .foregroundStyle(fg)
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(
            ArchitecturalChamferShape(uniform: 4)
                .fill(bg)
                .overlay(ArchitecturalChamferShape(uniform: 4).strokeBorder(YuewenTheme.PaperLedger.inkPrimary.opacity(isActive ? 0.0 : 0.2), lineWidth: 0.8))
        )
    }

    // MARK: - 第 1 步：K-12 课程勾选

    @ViewBuilder
    private var stepOneK12View: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Text("快捷选课：")
                        .font(YuewenFonts.humanistUI(size: 11.5, weight: .bold))
                        .foregroundStyle(YuewenTheme.PaperLedger.inkSecondary)

                    quickPresetChip("已完成小学主科", id: "techtree.onboarding.preset.elem") {
                        applyChinaPreset(TechTreeChinaStageClaimProfile.recommendedDefault(for: .elementary))
                    }
                    quickPresetChip("已完成初中主科", id: "techtree.onboarding.preset.mid") {
                        applyChinaPreset(TechTreeChinaStageClaimProfile.recommendedDefault(for: .middleSchool))
                    }
                    quickPresetChip("高中·物理物化生全套", id: "techtree.onboarding.preset.hsPhys") {
                        highSchoolTrack = .physics
                        applyChinaPreset(TechTreeChinaStageClaimProfile(
                            maxStage: .highSchool,
                            onlyBigThreeSubjects: false,
                            includeMiddleMinorExamSubjects: true,
                            highSchoolPrimaryChoice: .physics,
                            highSchoolSecondaryChoices: ["化学", "生物"]
                        ))
                    }
                    quickPresetChip("高中·历史政史地全套", id: "techtree.onboarding.preset.hsHist") {
                        highSchoolTrack = .history
                        applyChinaPreset(TechTreeChinaStageClaimProfile(
                            maxStage: .highSchool,
                            onlyBigThreeSubjects: false,
                            includeMiddleMinorExamSubjects: true,
                            highSchoolPrimaryChoice: .history,
                            highSchoolSecondaryChoices: ["政治", "地理"]
                        ))
                    }
                    quickPresetChip("全选基础素养+主科", id: "techtree.onboarding.preset.all") {
                        selectedK12IDs = Set(graph.nodes.filter { $0.stage <= .highSchool }.map(\.id))
                    }
                    quickPresetChip("清空重选", id: "techtree.onboarding.preset.clear") {
                        selectedK12IDs.removeAll()
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
            }
            .background(YuewenTheme.PaperLedger.paperBase)

            Divider().background(YuewenTheme.PaperLedger.ruledInkLine)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ForEach(k12NodesByStage, id: \.stage) { section in
                        k12StageSectionView(stage: section.stage, nodes: section.nodes)
                    }
                }
                .padding(20)
            }

            Divider().background(YuewenTheme.PaperLedger.inkSecondary.opacity(0.25))

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("已确认掌握基础课程：\(selectedK12IDs.count) 门")
                        .font(YuewenFonts.humanistUI(size: 13, weight: .bold))
                        .foregroundStyle(YuewenTheme.PaperLedger.inkPrimary)
                    Text("开启技能树后也可随时点击右上角「选课与专业」增补或调整")
                        .font(YuewenFonts.humanistUI(size: 11, weight: .regular))
                        .foregroundStyle(YuewenTheme.PaperLedger.inkSecondary)
                }

                Spacer()

                Button {
                    withAnimation(YuewenMotion.snappyTap) {
                        step = 2
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text("下一步：选择大学专业")
                            .font(YuewenFonts.humanistUI(size: 13, weight: .bold))
                        Image(systemName: "arrow.right")
                            .font(.system(size: 12, weight: .bold))
                    }
                    .foregroundStyle(YuewenTheme.PaperLedger.paperBase)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(
                        ArchitecturalChamferShape(topLeading: 1, topTrailing: 8, bottomTrailing: 1, bottomLeading: 5)
                            .fill(YuewenTheme.PaperLedger.spineLeather)
                            .overlay(ArchitecturalChamferShape(topLeading: 1, topTrailing: 8, bottomTrailing: 1, bottomLeading: 5).strokeBorder(YuewenTheme.PaperLedger.spineOrangeBand, lineWidth: 1.0))
                    )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("techtree.onboarding.nextBtn")
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(YuewenTheme.PaperLedger.paperUnderSheet.opacity(0.55))
        }
    }

    private func quickPresetChip(_ title: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(YuewenFonts.humanistUI(size: 11.5, weight: .semibold))
                .foregroundStyle(YuewenTheme.PaperLedger.inkPrimary)
                .padding(.horizontal, 11)
                .padding(.vertical, 5.5)
                .background(
                    ArchitecturalChamferShape(uniform: 4)
                        .fill(YuewenTheme.PaperLedger.paperUnderSheet.opacity(0.75))
                        .overlay(ArchitecturalChamferShape(uniform: 4).strokeBorder(YuewenTheme.PaperLedger.spineLeather.opacity(0.28), lineWidth: 0.9))
                )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    private func applyChinaPreset(_ profile: TechTreeChinaStageClaimProfile) {
        let eligible = Set(graph.eligibleChinaMainSubjectNodeIDs(for: profile))
        var expanded = eligible
        for id in eligible {
            for aid in graph.ancestors(of: id) {
                if let anc = graph.node(for: aid),
                   anc.curriculumRole != .literacyExtension,
                   anc.curriculumRole != .higherEducation,
                   anc.stage <= profile.maxStage {
                    expanded.insert(aid)
                }
            }
        }
        selectedK12IDs = expanded
    }

    @ViewBuilder
    private func k12StageSectionView(stage: TechTreeTextbookStage, nodes: [TechTreeNode]) -> some View {
        let stageSelectedCount = nodes.filter { selectedK12IDs.contains($0.id) }.count
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Rectangle()
                    .fill(YuewenTheme.PaperLedger.marginOrangeRule)
                    .frame(width: 4, height: 18)
                Text(stage.title)
                    .font(YuewenFonts.displaySerif(size: 15, bold: true))
                    .foregroundStyle(YuewenTheme.PaperLedger.inkPrimary)
                Text("\(stageSelectedCount)/\(nodes.count) 已选")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(YuewenTheme.PaperLedger.inkSecondary)
                Spacer()
                Button(stageSelectedCount == nodes.count ? "取消本阶全选" : "全选本阶") {
                    if stageSelectedCount == nodes.count {
                        for n in nodes { selectedK12IDs.remove(n.id) }
                    } else {
                        for n in nodes { selectedK12IDs.insert(n.id) }
                    }
                }
                .font(YuewenFonts.humanistUI(size: 11, weight: .semibold))
                .foregroundStyle(YuewenTheme.PaperLedger.spineLeather)
                .buttonStyle(.plain)
            }

            let columns = [GridItem(.adaptive(minimum: 220, maximum: 300), spacing: 10)]
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(nodes) { node in
                    k12CourseCard(node: node)
                }
            }
        }
        .padding(14)
        .background(
            ArchitecturalChamferShape(uniform: 6)
                .fill(Color.white.opacity(0.42))
                .overlay(ArchitecturalChamferShape(uniform: 6).strokeBorder(YuewenTheme.PaperLedger.ruledInkLine, lineWidth: 0.9))
        )
    }

    private func k12CourseCard(node: TechTreeNode) -> some View {
        let isOn = selectedK12IDs.contains(node.id)
        let cardShape = ArchitecturalChamferShape(topLeading: 1, topTrailing: 6, bottomTrailing: 1, bottomLeading: 4)
        return Button {
            if isOn {
                selectedK12IDs.remove(node.id)
            } else {
                selectedK12IDs.insert(node.id)
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: isOn ? "checkmark.square.fill" : "square")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(isOn ? YuewenTheme.PaperLedger.spineOrangeBand : YuewenTheme.PaperLedger.inkSecondary.opacity(0.55))

                VStack(alignment: .leading, spacing: 2) {
                    Text(node.title)
                        .font(YuewenFonts.humanistUI(size: 12, weight: .semibold))
                        .foregroundStyle(isOn ? YuewenTheme.PaperLedger.paperBase : YuewenTheme.PaperLedger.inkPrimary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    HStack(spacing: 5) {
                        Text(node.subjectTag)
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(isOn ? YuewenTheme.PaperLedger.spineOrangeBand : YuewenTheme.PaperLedger.inkSecondary)
                        Text("·")
                            .foregroundStyle(YuewenTheme.PaperLedger.inkSecondary.opacity(0.5))
                        Text(node.curriculumRole.displayTitle)
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(isOn ? YuewenTheme.PaperLedger.paperBase.opacity(0.75) : YuewenTheme.PaperLedger.inkSecondary.opacity(0.8))
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
            .background(
                cardShape
                    .fill(isOn ? YuewenTheme.PaperLedger.spineLeather : YuewenTheme.PaperLedger.paperBase)
                    .overlay(cardShape.strokeBorder(isOn ? YuewenTheme.PaperLedger.spineOrangeBand : YuewenTheme.PaperLedger.inkPrimary.opacity(0.18), lineWidth: isOn ? 1.15 : 0.85))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("techtree.onboarding.k12.\(node.id)")
    }

    // MARK: - 第 2 步：1,086 大学专业选择（12 门类 × 93 专业类 + 搜索）

    @ViewBuilder
    private var stepTwoMajorView: some View {
        VStack(spacing: 0) {
            // 搜索 + 93专业类条
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(YuewenTheme.PaperLedger.inkSecondary)
                    TextField("搜索专业名称 / 教育部代码 / CIP（如 计算机、080901、Cognitive）", text: $majorSearchQuery)
                        .font(YuewenFonts.humanistUI(size: 12.5, weight: .regular))
                        .foregroundStyle(YuewenTheme.PaperLedger.inkPrimary)
                        .textFieldStyle(.plain)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .submitLabel(.search)
                        .accessibilityIdentifier("techtree.onboarding.majorSearch")
                    if !majorSearchQuery.isEmpty {
                        Button {
                            majorSearchQuery = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(YuewenTheme.PaperLedger.inkSecondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(
                    ArchitecturalChamferShape(uniform: 4)
                        .fill(Color.white.opacity(0.85))
                        .overlay(ArchitecturalChamferShape(uniform: 4).strokeBorder(YuewenTheme.PaperLedger.inkPrimary.opacity(0.22), lineWidth: 0.9))
                )

                Text("共 \(filteredMajors.count) 个匹配专业")
                    .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(YuewenTheme.PaperLedger.inkSecondary)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 9)
            .background(YuewenTheme.PaperLedger.paperBase)

            Divider().background(YuewenTheme.PaperLedger.ruledInkLine)

            HStack(spacing: 0) {
                // 左侧 12 学科门类栏
                ScrollView {
                    VStack(spacing: 4) {
                        gateTabButton(code: "", title: "全部门类", count: majorCatalog.majors.count)
                        ForEach(allGates) { g in
                            gateTabButton(code: g.code, title: "\(g.code) \(g.title)", count: g.count)
                        }
                    }
                    .padding(10)
                }
                .frame(width: 174)
                .background(YuewenTheme.PaperLedger.paperUnderSheet.opacity(0.42))

                Divider().background(YuewenTheme.PaperLedger.ruledInkLine)

                // 右侧专业类筛选条 + 专业卡片网格
                VStack(spacing: 0) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            groupFilterChip(code: "", title: "全部专业类 (\(groupsInActiveGate.count))")
                            ForEach(groupsInActiveGate) { grp in
                                groupFilterChip(code: grp.code, title: "\(grp.title) · \(grp.count)")
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                    }
                    .background(Color.white.opacity(0.32))

                    Divider().background(YuewenTheme.PaperLedger.ruledInkLine)

                    ScrollView {
                        LazyVGrid(
                            columns: [GridItem(.adaptive(minimum: 230, maximum: 320), spacing: 10)],
                            spacing: 10
                        ) {
                            ForEach(filteredMajors) { major in
                                majorOptionCard(major)
                            }
                        }
                        .padding(14)
                    }
                }
            }

            // 选中专业预览与底栏按钮
            if let mid = selectedMajorID, let major = majorCatalog.major(for: mid) {
                let stats = previewStats
                HStack(spacing: 12) {
                    Image(systemName: "graduationcap.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(YuewenTheme.PaperLedger.spineOrangeBand)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("已选专业：\(major.code) \(major.title)（\(major.gateTitle) · \(major.groupTitle)）")
                            .font(YuewenFonts.humanistUI(size: 12.5, weight: .bold))
                            .foregroundStyle(YuewenTheme.PaperLedger.inkPrimary)
                        Text("展开 \(stats.ugCount) 门本科核心专题 + \(stats.prereqCount) 门跨学科先修前置 · 修毕 80% 可开启 \(stats.dirCount) 个研究方向（如：\(stats.sampleDirs.joined(separator: "、"))）")
                            .font(YuewenFonts.humanistUI(size: 11, weight: .medium))
                            .foregroundStyle(YuewenTheme.PaperLedger.inkSecondary)
                            .lineLimit(2)
                    }
                    Spacer()
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 9)
                .background(YuewenTheme.PaperLedger.spineOrangeBand.opacity(0.11))
            }

            Divider().background(YuewenTheme.PaperLedger.inkSecondary.opacity(0.25))

            HStack(spacing: 10) {
                Button {
                    withAnimation(YuewenMotion.snappyTap) {
                        step = 1
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.left")
                            .font(.system(size: 11, weight: .bold))
                        Text("上一步")
                            .font(YuewenFonts.humanistUI(size: 12.5, weight: .semibold))
                    }
                    .foregroundStyle(YuewenTheme.PaperLedger.inkPrimary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(
                        ArchitecturalChamferShape(uniform: 4)
                            .fill(YuewenTheme.PaperLedger.paperBase)
                            .overlay(ArchitecturalChamferShape(uniform: 4).strokeBorder(YuewenTheme.PaperLedger.inkPrimary.opacity(0.24), lineWidth: 0.9))
                    )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("techtree.onboarding.backBtn")

                Spacer()

                Button {
                    onComplete(selectedK12IDs, nil)
                } label: {
                    Text("暂不选专业，仅看已掌握技能")
                        .font(YuewenFonts.humanistUI(size: 12, weight: .semibold))
                        .foregroundStyle(YuewenTheme.PaperLedger.inkSecondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(
                            ArchitecturalChamferShape(uniform: 4)
                                .fill(Color.white.opacity(0.5))
                                .overlay(ArchitecturalChamferShape(uniform: 4).strokeBorder(YuewenTheme.PaperLedger.inkSecondary.opacity(0.28), lineWidth: 0.85))
                        )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("techtree.onboarding.skipMajorBtn")

                Button {
                    onComplete(selectedK12IDs, selectedMajorID)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 12, weight: .bold))
                        Text("开启技能树")
                            .font(YuewenFonts.humanistUI(size: 13.5, weight: .bold))
                    }
                    .foregroundStyle(YuewenTheme.PaperLedger.paperBase)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
                    .background(
                        ArchitecturalChamferShape(topLeading: 1, topTrailing: 8, bottomTrailing: 1, bottomLeading: 5)
                            .fill(YuewenTheme.PaperLedger.spineLeather)
                            .overlay(ArchitecturalChamferShape(topLeading: 1, topTrailing: 8, bottomTrailing: 1, bottomLeading: 5).strokeBorder(YuewenTheme.PaperLedger.spineOrangeBand, lineWidth: 1.0))
                    )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("techtree.onboarding.startBtn")
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(YuewenTheme.PaperLedger.paperUnderSheet.opacity(0.55))
        }
    }

    private func gateTabButton(code: String, title: String, count: Int) -> some View {
        let isActive = activeGateCode == code
        return Button {
            activeGateCode = code
            activeGroupCode = ""
        } label: {
            HStack {
                Text(title)
                    .font(YuewenFonts.humanistUI(size: 11.5, weight: isActive ? .bold : .medium))
                    .foregroundStyle(isActive ? YuewenTheme.PaperLedger.paperBase : YuewenTheme.PaperLedger.inkPrimary)
                    .lineLimit(1)
                Spacer()
                Text("\(count)")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(isActive ? YuewenTheme.PaperLedger.spineOrangeBand : YuewenTheme.PaperLedger.inkSecondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                ArchitecturalChamferShape(uniform: 4)
                    .fill(isActive ? YuewenTheme.PaperLedger.spineLeather : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("techtree.onboarding.gate.\(code.isEmpty ? "all" : code)")
    }

    private func groupFilterChip(code: String, title: String) -> some View {
        let isActive = activeGroupCode == code
        return Button {
            activeGroupCode = code
        } label: {
            Text(title)
                .font(YuewenFonts.humanistUI(size: 11, weight: isActive ? .bold : .medium))
                .foregroundStyle(isActive ? YuewenTheme.PaperLedger.paperBase : YuewenTheme.PaperLedger.inkPrimary)
                .padding(.horizontal, 9)
                .padding(.vertical, 4.5)
                .background(
                    ArchitecturalChamferShape(uniform: 3)
                        .fill(isActive ? YuewenTheme.PaperLedger.spineLeather : YuewenTheme.PaperLedger.paperBase)
                        .overlay(ArchitecturalChamferShape(uniform: 3).strokeBorder(YuewenTheme.PaperLedger.inkPrimary.opacity(isActive ? 0 : 0.18), lineWidth: 0.8))
                )
        }
        .buttonStyle(.plain)
    }

    private func majorOptionCard(_ major: TechTreeMajorSpec) -> some View {
        let isSelected = selectedMajorID == major.id
        let cardShape = ArchitecturalChamferShape(topLeading: 1, topTrailing: 7, bottomTrailing: 1, bottomLeading: 4)
        return Button {
            if isSelected {
                selectedMajorID = nil
            } else {
                selectedMajorID = major.id
            }
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(major.code)
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(isSelected ? YuewenTheme.PaperLedger.spineOrangeBand : YuewenTheme.PaperLedger.inkSecondary)
                    Spacer()
                    Text(major.source == "NCES-CIP-2020" ? "NCES-CIP" : "教育部目录")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(isSelected ? YuewenTheme.PaperLedger.paperBase.opacity(0.8) : YuewenTheme.PaperLedger.inkSecondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(
                            Capsule().fill(isSelected ? Color.white.opacity(0.14) : YuewenTheme.PaperLedger.paperUnderSheet.opacity(0.7))
                        )
                }

                Text(major.title)
                    .font(YuewenFonts.displaySerif(size: 14, bold: true))
                    .foregroundStyle(isSelected ? YuewenTheme.PaperLedger.paperBase : YuewenTheme.PaperLedger.inkPrimary)
                    .lineLimit(1)

                HStack {
                    Text("\(major.gateTitle) · \(major.groupTitle)")
                        .font(YuewenFonts.humanistUI(size: 10.5, weight: .medium))
                        .foregroundStyle(isSelected ? YuewenTheme.PaperLedger.paperBase.opacity(0.78) : YuewenTheme.PaperLedger.inkSecondary)
                        .lineLimit(1)
                    Spacer()
                    Text("\(major.undergraduateNodeIDs.count)课 / \(major.unlockableDirectionIDs.count)方向")
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(isSelected ? YuewenTheme.PaperLedger.spineOrangeBand : YuewenTheme.PaperLedger.inkSecondary.opacity(0.85))
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                cardShape
                    .fill(isSelected ? YuewenTheme.PaperLedger.spineLeather : Color.white.opacity(0.68))
                    .overlay(cardShape.strokeBorder(isSelected ? YuewenTheme.PaperLedger.spineOrangeBand : YuewenTheme.PaperLedger.inkPrimary.opacity(0.18), lineWidth: isSelected ? 1.3 : 0.85))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("techtree.onboarding.major.\(major.id)")
    }
}
