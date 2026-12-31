import Foundation
import SwiftUI

/// 独立可视化记忆空间（Memory Sanctuary Space）：
/// - 作为顶层独立入口（首页 + 阅读器抽屉双入口直达），不再藏匿于「个人词典」内部；
/// - 三大清晰工作区：① 统计总览（KPI + 稳定性分布柱状图 + FSRS-6 留存校准曲线 + 材料组策略与 w20 画像）；
///   ② 卡库管理（全类型闪卡检索、筛选、新建概念/公式卡、原文跳转与删除）；
///   ③ 沉浸复习（融合生词/概念/原页截屏遮挡 + 手写推演草稿板 + 极速二键 + 前台单调时钟）。
public struct MemorySanctuarySpaceView: View {
    @Bindable public var model: PrototypeWorkspaceModel
    public let onClose: () -> Void

    private enum SpaceTab: String, CaseIterable, Identifiable {
        case overview = "统计总览"
        case library = "卡库管理"
        case review = "沉浸复习"

        var id: String { rawValue }
        var icon: String {
            switch self {
            case .overview: return "chart.bar.xaxis"
            case .library: return "square.stack.3d.up"
            case .review: return "bolt.heart"
            }
        }
    }

    private enum LibraryFilter: String, CaseIterable, Identifiable {
        case all = "全部"
        case occlusion = "原页遮挡"
        case conceptFormula = "公式概念"
        case vocabulary = "词汇短语"
        case leech = "水蛭卡"

        var id: String { rawValue }
    }

    @Environment(\.scenePhase) private var scenePhase

    @State private var activeTab: SpaceTab = .overview
    @State private var libraryFilter: LibraryFilter = .all
    @State private var searchQuery: String = ""
    @State private var showNewCardComposer: Bool = false
    @State private var newCardTitle: String = ""
    @State private var newCardPrompt: String = ""
    @State private var newCardAnswer: String = ""
    @State private var newCardKind: MemoryMaterialKind = .formulaDerivation

    // 沉浸复习状态（严格前台单调双时钟：纯检索耗时冻结于首次落笔/揭幕，总交互耗时追踪至提交；队列快照防中途跳卡）
    @State private var reviewScope: UnifiedMemoryFilterScope = .all
    @State private var cachedReviewQueue: [UnifiedReviewItem] = []
    @State private var isAnswerRevealed: Bool = false
    @State private var isContextHintRevealed: Bool = false
    @State private var activeHintLevel: HintDisclosureLevel = .none
    @State private var isScratchpadVisible: Bool = false
    @State private var hasHandwrittenAttempt: Bool = false
    @State private var activeCardID: UUID? = nil
    @State private var foregroundStartUptime: TimeInterval = ProcessInfo.processInfo.systemUptime
    @State private var accumulatedRetrievalSeconds: TimeInterval = 0
    @State private var accumulatedTotalSeconds: TimeInterval = 0
    @State private var isClockRunning: Bool = false
    @State private var isRetrievalFrozen: Bool = false
    @State private var lastActionToast: String? = nil
    @State private var toastDismissTask: Task<Void, Never>? = nil

    public init(model: PrototypeWorkspaceModel, onClose: @escaping () -> Void) {
        self.model = model
        self.onClose = onClose
    }

    private var allVocabEntries: [SavedDictionaryEntry] {
        model.lookup.translationEngine.savedEntries
    }

    private var allKnowledgeCards: [MemoryCardRecord] {
        model.memory.memoryManager.cards
    }

    private var allUnifiedItems: [UnifiedReviewItem] {
        let vocabItems = allVocabEntries.map { UnifiedReviewItem.vocabulary($0) }
        let maskByCardID = Dictionary(
            model.memory.memoryManager.occlusions.compactMap { mask in
                mask.linkedCardID.map { ($0, mask) }
            },
            uniquingKeysWith: { first, _ in first }
        )
        let cardItems = allKnowledgeCards.map { card in
            UnifiedReviewItem.knowledgeCard(card, occlusion: maskByCardID[card.id])
        }
        return cardItems + vocabItems
    }

    private var allDueCount: Int {
        model.memory.quickDueCount(from: allVocabEntries)
    }

    private var isReviewClockEligible: Bool {
        activeTab == .review && scenePhase == .active && !cachedReviewQueue.isEmpty
    }

    public var body: some View {
        VStack(spacing: 0) {
            topNavigationHeader
            Divider().opacity(0.35)

            Group {
                switch activeTab {
                case .overview:
                    overviewDashboardView
                case .library:
                    cardLibraryManagementView
                case .review:
                    immersiveReviewStageView
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color.clear)
        .onAppear {
            reloadReviewQueue(resetClock: activeTab == .review)
        }
        .onDisappear {
            pauseReviewClocks()
            toastDismissTask?.cancel()
            toastDismissTask = nil
        }
        .onChange(of: scenePhase) { _, phase in
            handleScenePhaseChange(phase)
        }
        .onChange(of: activeTab) { _, nextTab in
            if nextTab == .review {
                reloadReviewQueue(resetClock: true)
            } else {
                pauseReviewClocks()
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("memorySpace.root")
    }

    // MARK: - Top Navigation Header

    private var topNavigationHeader: some View {
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "brain.head.profile")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                VStack(alignment: .leading, spacing: 1) {
                    Text("记忆空间 · Memory Sanctuary")
                        .font(YuewenFonts.displaySerif(size: 16, bold: true))
                        .foregroundStyle(YuewenTheme.Colors.primaryText)
                    Text("FSRS-6 · SSP-MMC 180d 稳态调度 · FIRe 隐式传导")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                }
            }

            Spacer(minLength: 10)

            // 三标签切换器
            HStack(spacing: 4) {
                ForEach(SpaceTab.allCases) { tab in
                    let active = (activeTab == tab)
                    let badgeText: String? = (tab == .review && allDueCount > 0) ? "\(allDueCount)" : nil
                    Button {
                        withAnimation(YuewenMotion.snappyTap) {
                            activeTab = tab
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: tab.icon)
                                .font(.system(size: 11.5, weight: .semibold))
                            Text(tab.rawValue)
                                .font(YuewenFonts.humanistUI(size: 12.5, weight: active ? .bold : .medium))
                            if let badgeText {
                                Text(badgeText)
                                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                                    .foregroundStyle(active ? YuewenAtelierTokens.deepAtelierEmerald : YuewenAtelierTokens.warmApricotPaper)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(active ? YuewenAtelierTokens.warmApricotPaper : YuewenAtelierTokens.vermilionAmber)
                            }
                        }
                        .foregroundStyle(active ? YuewenAtelierTokens.warmApricotPaper : YuewenTheme.Colors.primaryText)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(active ? YuewenAtelierTokens.deepAtelierEmerald : YuewenTheme.Colors.botanicalVeil)
                        .overlay(
                            Rectangle().strokeBorder(
                                active ? YuewenAtelierTokens.vermilionAmber.opacity(0.85) : YuewenTheme.Colors.hairlineBorder,
                                lineWidth: 0.9
                            )
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("memorySpace.tab.\(tab.rawValue)")
                }
            }

            if let toast = lastActionToast {
                Text(toast)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(YuewenTheme.Colors.botanicalEmerald)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(YuewenTheme.Colors.botanicalVeil)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .background(YuewenTheme.Colors.porcelainSurface)
    }

    // MARK: - Tab 1: Overview Dashboard (KPI + Charts)

    private var overviewDashboardView: some View {
        let summary = model.memory.calibrationSummary()
        let fatigue = model.memory.unifiedFatigueState(asOf: Date())
        let totalItems = allUnifiedItems.count
        let graduatedCount = allUnifiedItems.filter { model.memory.isGraduated(item: $0) }.count
        let gradRatio = totalItems > 0 ? Double(graduatedCount) / Double(totalItems) : 0.0
        let occlusionCardIDs = Set(model.memory.memoryManager.occlusions.compactMap(\.linkedCardID))
        let occlusionCount = allKnowledgeCards.filter { $0.materialKind == .visualOcclusion || occlusionCardIDs.contains($0.id) }.count
        let now = Date()
        let vocabDue = allVocabEntries.reduce(into: 0) { acc, entry in
            let st = model.memory.vocabFSRSStates[entry.id]
            if st == nil || st?.phase == .new || (st?.dueAt ?? now) <= now { acc += 1 }
        }
        let knowledgeDue = max(0, allDueCount - vocabDue)

        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // 1. 主行动条：一键开启今日融合复习 + 帕累托档位
                heroReviewBanner(
                    dueCount: allDueCount,
                    vocabDue: vocabDue,
                    knowledgeDue: knowledgeDue,
                    fatigue: fatigue
                )

                // 2. 四大核心 KPI 瓷砖
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                    kpiMetricTile(
                        title: "今日待复习",
                        value: "\(allDueCount)",
                        footnote: "词汇 \(vocabDue) · 遮挡/概念 \(knowledgeDue)",
                        tint: allDueCount > 0 ? YuewenAtelierTokens.vermilionAmber : YuewenTheme.Colors.botanicalEmerald
                    )
                    kpiMetricTile(
                        title: "今日已完成",
                        value: "\(model.memory.totalReviewedTodayCount)",
                        footnote: "词汇 \(model.memory.vocabReviewedTodayCount) · 知识 \(model.memory.knowledgeReviewedTodayCount)",
                        tint: YuewenTheme.Colors.botanicalEmerald
                    )
                    kpiMetricTile(
                        title: "180天稳态毕业",
                        value: "\(graduatedCount)/\(totalItems)",
                        footnote: String(format: "稳态进度 %.1f%% · 遮挡卡 %d", gradRatio * 100.0, occlusionCount),
                        tint: YuewenTheme.Colors.swissCobalt
                    )
                    kpiMetricTile(
                        title: "算法累计省时",
                        value: String(format: "%.1f 分", summary.estimatedSavedMinutes),
                        footnote: "FIRe 免刷 \(summary.fireSavedReviewCount) 次",
                        tint: YuewenAtelierTokens.deepAtelierEmerald
                    )
                }

                // 3. 双栏可视化图表：稳定性分布直方图 + 留存校准曲线
                HStack(alignment: .top, spacing: 12) {
                    stabilityDistributionCard
                        .frame(maxWidth: .infinity)
                    retentionCalibrationCard(summary: summary)
                        .frame(maxWidth: .infinity)
                }

                // 4. 个人大脑遗忘参数 w20 & 三大材料组分布
                personalModelProfileCard(summary: summary)
            }
            .padding(16)
        }
    }

    private func heroReviewBanner(
        dueCount: Int,
        vocabDue: Int,
        knowledgeDue: Int,
        fatigue: MemorySessionFatigueState
    ) -> some View {
        let shape = ArchitecturalChamferShape(topLeading: 2, topTrailing: 12, bottomTrailing: 2, bottomLeading: 10)
        return HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text(dueCount > 0 ? "今日有 \(dueCount) 张记忆卡待提取" : "今日到期队列已清空")
                        .font(YuewenFonts.displaySerif(size: 18, bold: true))
                        .foregroundStyle(YuewenAtelierTokens.warmApricotPaper)
                    if fatigue.isElevated {
                        Text("建议休息")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(YuewenAtelierTokens.deepAtelierEmerald)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(YuewenAtelierTokens.vermilionAmber)
                    }
                }
                Text("目标稳态 S ≥ \(Int(model.memory.sspMMCTargetDays)) 天 · 词汇 \(vocabDue) 张 · 公式/概念/原页遮挡 \(knowledgeDue) 张")
                    .font(YuewenFonts.humanistUI(size: 12, weight: .medium))
                    .foregroundStyle(YuewenAtelierTokens.warmApricotPaper.opacity(0.84))

                // 帕累托档位快速切换
                HStack(spacing: 6) {
                    Text("调度偏好")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(YuewenAtelierTokens.warmApricotPaper.opacity(0.72))
                    ForEach(RetentionParetoPreset.allCases) { preset in
                        let selected = (model.memory.activeParetoPreset == preset)
                        Button {
                            model.memory.activeParetoPreset = preset
                        } label: {
                            Text(preset.title)
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(selected ? YuewenAtelierTokens.deepAtelierEmerald : YuewenAtelierTokens.warmApricotPaper)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(selected ? YuewenAtelierTokens.vermilionAmber : Color.white.opacity(0.12))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 2)
            }

            Spacer()

            Button {
                withAnimation(YuewenMotion.snappyTap) {
                    activeTab = .review
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 12, weight: .bold))
                    Text(dueCount > 0 ? "开始沉浸复习" : "进入复习台")
                        .font(YuewenFonts.displaySerif(size: 14, bold: true))
                }
                .foregroundStyle(YuewenAtelierTokens.deepAtelierEmerald)
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .background(YuewenAtelierTokens.warmApricotPaper)
                .overlay(Rectangle().strokeBorder(YuewenAtelierTokens.vermilionAmber, lineWidth: 1.2))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("memorySpace.startReviewBtn")
        }
        .padding(16)
        .background(
            shape
                .fill(YuewenAtelierTokens.deepAtelierEmerald)
                .overlay(shape.strokeBorder(YuewenAtelierTokens.vermilionAmber.opacity(0.65), lineWidth: 1.1))
        )
    }

    private func kpiMetricTile(title: String, value: String, footnote: String, tint: Color) -> some View {
        let shape = ArchitecturalChamferShape(topLeading: 1, topTrailing: 8, bottomTrailing: 1, bottomLeading: 6)
        return VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(YuewenTheme.Colors.secondaryText)
            Text(value)
                .font(.system(size: 22, weight: .bold, design: .monospaced))
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(footnote)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(YuewenTheme.Colors.secondaryText)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(
            shape
                .fill(YuewenTheme.Colors.porcelainSurface)
                .overlay(shape.strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.9))
        )
    }

    private var stabilityDistributionCard: some View {
        var newCnt = 0
        var shortCnt = 0
        var midCnt = 0
        var longCnt = 0
        var gradCnt = 0
        let target = model.memory.sspMMCTargetDays

        for item in allUnifiedItems {
            let st = model.memory.fsrsState(for: item)
            if st.phase == .new || st.stability <= 0.1 {
                newCnt += 1
            } else if st.stability < 7.0 {
                shortCnt += 1
            } else if st.stability < 30.0 {
                midCnt += 1
            } else if st.stability < target {
                longCnt += 1
            } else {
                gradCnt += 1
            }
        }
        let buckets: [(String, Int, Color)] = [
            ("新学", newCnt, YuewenTheme.Colors.secondaryText),
            ("<7天", shortCnt, YuewenAtelierTokens.vermilionAmber),
            ("7–30天", midCnt, YuewenTheme.Colors.swissCobalt),
            ("30–180天", longCnt, YuewenTheme.Colors.botanicalEmerald),
            ("稳态毕业", gradCnt, YuewenAtelierTokens.deepAtelierEmerald)
        ]
        let maxCount = max(1, buckets.map(\.1).max() ?? 1)

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("记忆稳定性分布（S）")
                    .font(YuewenFonts.displaySerif(size: 14, bold: true))
                    .foregroundStyle(YuewenTheme.Colors.primaryText)
                Spacer()
                Text("总计 \(allUnifiedItems.count) 张")
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(YuewenTheme.Colors.secondaryText)
            }

            HStack(alignment: .bottom, spacing: 10) {
                ForEach(buckets, id: \.0) { label, count, color in
                    VStack(spacing: 5) {
                        Text("\(count)")
                            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(color)
                        GeometryReader { geo in
                            let barH = max(6, geo.size.height * CGFloat(count) / CGFloat(maxCount))
                            VStack {
                                Spacer(minLength: 0)
                                Rectangle()
                                    .fill(color.opacity(count == 0 ? 0.18 : 0.88))
                                    .frame(height: barH)
                            }
                        }
                        .frame(height: 92)
                        Text(label)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .padding(14)
        .background(YuewenTheme.Colors.porcelainSurface)
        .overlay(Rectangle().strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.9))
    }

    private func retentionCalibrationCard(summary: PersonalMemoryCalibrationSummary) -> some View {
        let validBins = summary.bins.filter { $0.sampleCount > 0 }
        let ece: Double = {
            let total = validBins.reduce(0) { $0 + $1.sampleCount }
            guard total > 0 else { return 0 }
            let weighted = validBins.reduce(0.0) { acc, b in
                acc + abs(b.observedRetention - b.meanPredictedRetention) * Double(b.sampleCount)
            }
            return weighted / Double(total)
        }()

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("FSRS-6 留存校准曲线")
                    .font(YuewenFonts.displaySerif(size: 14, bold: true))
                    .foregroundStyle(YuewenTheme.Colors.primaryText)
                Spacer()
                Text(validBins.isEmpty ? "待积累复习样本" : String(format: "ECE %.1f%% · %d次", ece * 100.0, summary.totalExplicitEvaluated))
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(YuewenTheme.Colors.botanicalEmerald)
            }

            if validBins.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "chart.xyaxis.line")
                        .font(.system(size: 22))
                        .foregroundStyle(YuewenTheme.Colors.secondaryText.opacity(0.55))
                    Text("完成几次复习后，此处将实时绘制「预测留存 vs 实测答对率」校准对比")
                        .font(.system(size: 11.5))
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, minHeight: 112)
            } else {
                HStack(alignment: .bottom, spacing: 8) {
                    ForEach(validBins) { bin in
                        VStack(spacing: 4) {
                            Text("\(Int((bin.observedRetention * 100).rounded()))%")
                                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(YuewenTheme.Colors.botanicalEmerald)
                            GeometryReader { geo in
                                let obsH = max(4, geo.size.height * CGFloat(bin.observedRetention))
                                let predOffset = min(max(0, geo.size.height - 2.0), max(0, geo.size.height * CGFloat(bin.meanPredictedRetention)))
                                ZStack(alignment: .bottom) {
                                    Rectangle()
                                        .fill(YuewenTheme.Colors.botanicalVeil)
                                    Rectangle()
                                        .fill(YuewenTheme.Colors.botanicalEmerald.opacity(0.82))
                                        .frame(height: obsH)
                                    Rectangle()
                                        .fill(YuewenAtelierTokens.vermilionAmber)
                                        .frame(height: 2.0)
                                        .offset(y: -predOffset)
                                }
                            }
                            .frame(height: 86)
                            Text(bin.label)
                                .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                HStack(spacing: 12) {
                    Label("绿柱：实测答对率", systemImage: "square.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(YuewenTheme.Colors.botanicalEmerald)
                    Label("橙线：FSRS 预测留存", systemImage: "minus")
                        .font(.system(size: 10))
                        .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                }
            }
        }
        .padding(14)
        .background(YuewenTheme.Colors.porcelainSurface)
        .overlay(Rectangle().strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.9))
    }

    private func personalModelProfileCard(summary: PersonalMemoryCalibrationSummary) -> some View {
        let vocabCount = allVocabEntries.count + allKnowledgeCards.filter { $0.materialKind == .vocabulary || $0.materialKind == .term }.count
        let conceptCount = allKnowledgeCards.filter { $0.materialKind == .concept || $0.materialKind == .definition || $0.materialKind == .custom }.count
        let derivationCount = allKnowledgeCards.filter { $0.materialKind == .formulaDerivation || $0.materialKind == .theorem || $0.materialKind == .visualOcclusion }.count

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("个人记忆动力学画像 & 材料分组")
                    .font(YuewenFonts.displaySerif(size: 14, bold: true))
                    .foregroundStyle(YuewenTheme.Colors.primaryText)
                Spacer()
                Text(summary.isUsingPersonalWeights ? "已启用个性化 FSRS-6 权重" : "冷启动官方先验（满 400 次复习自动拟合）")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(summary.isUsingPersonalWeights ? YuewenTheme.Colors.botanicalEmerald : YuewenTheme.Colors.secondaryText)
            }

            HStack(spacing: 10) {
                profileSubBadge(
                    title: "个人遗忘衰减 w20",
                    value: String(format: "%.4f", summary.personalDecayW20),
                    sub: String(format: "全局先验 %.4f", summary.globalDefaultDecayW20)
                )
                profileSubBadge(
                    title: "ACT-R 时延斜率",
                    value: String(format: "%.2fs", summary.actrLatencySlopeSeconds),
                    sub: "低提取留存耗时惩罚"
                )
                profileSubBadge(
                    title: "词汇 / 概念 / 遮挡推导",
                    value: "\(vocabCount) / \(conceptCount) / \(derivationCount)",
                    sub: "三大独立 SSP-MMC 策略组"
                )
            }
        }
        .padding(14)
        .background(YuewenTheme.Colors.porcelainSurface)
        .overlay(Rectangle().strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.9))
    }

    private func profileSubBadge(title: String, value: String, sub: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 10.5, weight: .bold))
                .foregroundStyle(YuewenTheme.Colors.secondaryText)
            Text(value)
                .font(.system(size: 15, weight: .bold, design: .monospaced))
                .foregroundStyle(YuewenTheme.Colors.primaryText)
            Text(sub)
                .font(.system(size: 10))
                .foregroundStyle(YuewenTheme.Colors.secondaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(YuewenTheme.Colors.botanicalVeil.opacity(0.65))
    }

    // MARK: - Tab 2: Card Library Management

    private var filteredLibraryItems: [UnifiedReviewItem] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return allUnifiedItems.filter { item in
            let matchesType: Bool = {
                switch libraryFilter {
                case .all: return true
                case .occlusion: return item.isOcclusion
                case .conceptFormula: return !item.isVocabulary && !item.isOcclusion
                case .vocabulary: return item.isVocabulary
                case .leech: return model.memory.leechHint(for: item) != nil
                }
            }()
            guard matchesType else { return false }
            if q.isEmpty { return true }
            if item.title.lowercased().contains(q) { return true }
            switch item {
            case .vocabulary(let entry):
                return entry.translation.lowercased().contains(q)
            case .knowledgeCard(let card, _):
                return card.promptText.lowercased().contains(q) || card.answerText.lowercased().contains(q)
            }
        }
    }

    private var cardLibraryManagementView: some View {
        VStack(spacing: 0) {
            // 搜索 + 筛选 + 新建卡按钮
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12))
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                    TextField("搜索记忆卡标题、释义或推导内容…", text: $searchQuery)
                        .font(.system(size: 12.5))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(YuewenTheme.Colors.porcelainSurface)
                .overlay(Rectangle().strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.9))

                ForEach(LibraryFilter.allCases) { f in
                    let active = (libraryFilter == f)
                    Button {
                        libraryFilter = f
                    } label: {
                        Text(f.rawValue)
                            .font(.system(size: 11.5, weight: active ? .bold : .medium))
                            .foregroundStyle(active ? YuewenAtelierTokens.warmApricotPaper : YuewenTheme.Colors.primaryText)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6)
                            .background(active ? YuewenAtelierTokens.deepAtelierEmerald : YuewenTheme.Colors.porcelainSurface)
                            .overlay(Rectangle().strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.8))
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    withAnimation(YuewenMotion.snappyTap) {
                        showNewCardComposer.toggle()
                    }
                } label: {
                    Label("新建闪卡", systemImage: "plus")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(YuewenAtelierTokens.warmApricotPaper)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(YuewenAtelierTokens.vermilionAmber)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("memorySpace.newCardBtn")
            }
            .padding(12)

            if showNewCardComposer {
                newCardComposerInlinePanel
                    .padding(.horizontal, 12)
                    .padding(.bottom, 10)
            }

            Divider().opacity(0.3)

            if filteredLibraryItems.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "rectangle.stack.badge.plus")
                        .font(.system(size: 28))
                        .foregroundStyle(YuewenTheme.Colors.secondaryText.opacity(0.55))
                    Text("当前筛选下暂无记忆卡")
                        .font(YuewenFonts.displaySerif(size: 15, bold: true))
                        .foregroundStyle(YuewenTheme.Colors.primaryText)
                    Text("在阅读器中使用「遮盖制卡」工具框选任意区域，或点击右上角「新建闪卡」即可立即入库。")
                        .font(.system(size: 12))
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(filteredLibraryItems) { item in
                            libraryItemRow(item)
                        }
                    }
                    .padding(12)
                }
            }
        }
    }

    private var newCardComposerInlinePanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("快速创建概念 / 公式闪卡")
                    .font(YuewenFonts.displaySerif(size: 13.5, bold: true))
                Spacer()
                ForEach([
                    (MemoryMaterialKind.formulaDerivation, "公式推导"),
                    (MemoryMaterialKind.theorem, "定理"),
                    (MemoryMaterialKind.concept, "概念"),
                    (MemoryMaterialKind.vocabulary, "词汇")
                ], id: \.0) { kind, label in
                    let active = (newCardKind == kind)
                    Button {
                        newCardKind = kind
                    } label: {
                        Text(label)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(active ? YuewenAtelierTokens.warmApricotPaper : YuewenTheme.Colors.primaryText)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(active ? YuewenAtelierTokens.deepAtelierEmerald : YuewenTheme.Colors.botanicalVeil)
                    }
                    .buttonStyle(.plain)
                }
            }
            TextField("标题（如：高斯散度定理）", text: $newCardTitle)
                .textFieldStyle(.roundedBorder)
            TextField("提问线索 / 提示", text: $newCardPrompt)
                .textFieldStyle(.roundedBorder)
            TextField("标准答案 / 推导步骤", text: $newCardAnswer)
                .textFieldStyle(.roundedBorder)
            HStack {
                Spacer()
                Button("取消") { showNewCardComposer = false }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(YuewenTheme.Colors.secondaryText)
                Button("保存至卡库") {
                    let t = newCardTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !t.isEmpty else { return }
                    _ = model.createManualKnowledgeCard(
                        title: t,
                        promptText: newCardPrompt.isEmpty ? t : newCardPrompt,
                        answerText: newCardAnswer.isEmpty ? "（待补充）" : newCardAnswer,
                        materialKind: newCardKind
                    )
                    newCardTitle = ""
                    newCardPrompt = ""
                    newCardAnswer = ""
                    showNewCardComposer = false
                    reloadReviewQueue(resetClock: false)
                    showToast("已保存至记忆卡库")
                }
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(YuewenAtelierTokens.warmApricotPaper)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(YuewenAtelierTokens.deepAtelierEmerald)
                .buttonStyle(.plain)
            }
        }
        .padding(12)
        .background(YuewenTheme.Colors.porcelainSurface)
        .overlay(Rectangle().strokeBorder(YuewenAtelierTokens.vermilionAmber.opacity(0.65), lineWidth: 1.0))
    }

    private func libraryItemRow(_ item: UnifiedReviewItem) -> some View {
        let state = model.memory.fsrsState(for: item)
        let isGrad = model.memory.isGraduated(item: item)
        let leech = model.memory.leechHint(for: item)
        let subtitle: String = {
            switch item {
            case .vocabulary(let entry): return entry.translation
            case .knowledgeCard(let card, _): return card.answerText.isEmpty ? card.promptText : card.answerText
            }
        }()
        let typeTag: String = item.isOcclusion ? "原页遮挡" : (item.isVocabulary ? "词汇" : "公式/概念")
        let daysLeft = max(0, Int(ceil(state.dueAt.timeIntervalSinceNow / 86400.0)))

        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(typeTag)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(YuewenAtelierTokens.warmApricotPaper)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(item.isOcclusion ? YuewenAtelierTokens.vermilionAmber : YuewenAtelierTokens.deepAtelierEmerald)

                    Text(item.title)
                        .font(YuewenFonts.displaySerif(size: 14, bold: true))
                        .foregroundStyle(YuewenTheme.Colors.primaryText)
                        .lineLimit(1)

                    if isGrad {
                        Text("稳态毕业")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(YuewenTheme.Colors.botanicalEmerald)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(YuewenTheme.Colors.botanicalVeil)
                    }
                    if leech != nil {
                        Text("水蛭卡")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(Color.red)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.red.opacity(0.12))
                    }
                }
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(YuewenTheme.Colors.secondaryText)
                    .lineLimit(2)
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 3) {
                Text(String(format: "S %.1fd · D %.1f", state.stability, state.difficulty))
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(YuewenTheme.Colors.primaryText)
                Text(state.dueAt <= Date() ? "已到期" : "\(daysLeft) 天后复习")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(state.dueAt <= Date() ? YuewenAtelierTokens.vermilionAmber : YuewenTheme.Colors.secondaryText)
            }

            if let fp = item.documentFingerprint {
                Button {
                    onClose()
                    model.navigateToSourceCitation(documentFingerprint: fp, pageIndex: item.pageIndex)
                } label: {
                    Image(systemName: "arrow.up.right.square")
                        .font(.system(size: 14))
                        .foregroundStyle(YuewenTheme.Colors.swissCobalt)
                }
                .buttonStyle(.plain)
                .help("跳转至原书页")
            }

            Button {
                deleteItem(item)
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 13))
                    .foregroundStyle(Color.red.opacity(0.78))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(YuewenTheme.Colors.porcelainSurface)
        .overlay(Rectangle().strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.85))
    }

    private func deleteItem(_ item: UnifiedReviewItem) {
        switch item {
        case .vocabulary(let entry):
            model.lookup.translationEngine.deleteEntry(id: entry.id)
            model.memory.handleDeletedVocabularyEntry(id: entry.id)
        case .knowledgeCard(let card, _):
            model.memory.handleDeletedKnowledgeCard(id: card.id)
        }
        reloadReviewQueue(resetClock: activeTab == .review)
        showToast("已从卡库移除")
    }

    // MARK: - Tab 3: Immersive Unified Review Stage

    private var immersiveReviewStageView: some View {
        let queue = cachedReviewQueue
        let current = queue.first
        let fatigue = model.memory.unifiedFatigueState(asOf: Date())

        return VStack(spacing: 12) {
            // 顶部范围过滤 & 撤销按钮
            HStack(spacing: 8) {
                ForEach(UnifiedMemoryFilterScope.allCases) { scope in
                    let active = (reviewScope == scope)
                    Button {
                        reviewScope = scope
                        reloadReviewQueue(resetClock: true)
                    } label: {
                        Text(scope.title)
                            .font(.system(size: 11.5, weight: active ? .bold : .medium))
                            .foregroundStyle(active ? YuewenAtelierTokens.warmApricotPaper : YuewenTheme.Colors.primaryText)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(active ? YuewenAtelierTokens.deepAtelierEmerald : YuewenTheme.Colors.porcelainSurface)
                            .overlay(Rectangle().strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.8))
                    }
                    .buttonStyle(.plain)
                }

                Spacer()

                if model.memory.canUndoLastReview {
                    Button {
                        if model.memory.undoLastReview() {
                            reloadReviewQueue(resetClock: true)
                            showToast("已撤销上一张评分")
                        }
                    } label: {
                        Label("撤销上一张", systemImage: "arrow.uturn.backward")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(YuewenTheme.Colors.swissCobalt)
                    }
                    .buttonStyle(.plain)
                }

                Text("队列剩余 \(queue.count) 张")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(YuewenTheme.Colors.secondaryText)
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)

            if fatigue.isElevated {
                HStack(spacing: 10) {
                    Image(systemName: "cup.and.saucer.fill")
                        .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                    Text("工作记忆疲劳熔断已触发：最近窗口错误率或反应时明显上升，建议休息 10 分钟以保持编码效率。")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(YuewenTheme.Colors.primaryText)
                    Spacer()
                    Button("继续复习") {
                        model.memory.acknowledgeVocabFatigueAndContinue()
                        reloadReviewQueue(resetClock: true)
                    }
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(YuewenAtelierTokens.warmApricotPaper)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(YuewenAtelierTokens.deepAtelierEmerald)
                    .buttonStyle(.plain)
                }
                .padding(10)
                .background(YuewenAtelierTokens.vermilionAmber.opacity(0.14))
                .padding(.horizontal, 16)
            }

            if let item = current {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        reviewCardBody(item)

                        if isScratchpadVisible {
                            HandwritingRecallScratchpadView(
                                hasHandwrittenAttempt: $hasHandwrittenAttempt,
                                resetToken: item.id,
                                height: 158,
                                onFirstStrokeBegan: { freezeRetrievalTimer() }
                            )
                        }
                    }
                    .padding(.horizontal, 16)
                }

                // 底部极速二键操作栏
                reviewBottomActionBar(for: item)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 14)
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 38))
                        .foregroundStyle(YuewenTheme.Colors.botanicalEmerald)
                    Text("当前队列已全部复习完成")
                        .font(YuewenFonts.displaySerif(size: 18, bold: true))
                        .foregroundStyle(YuewenTheme.Colors.primaryText)
                    Text("今日已完成 \(model.memory.totalReviewedTodayCount) 次有效提取，FSRS-6 已为您排定下一次最优稳态复习时间。")
                        .font(.system(size: 12.5))
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear {
            reloadReviewQueue(resetClock: true)
        }
    }

    @ViewBuilder
    private func reviewCardBody(_ item: UnifiedReviewItem) -> some View {
        let state = model.memory.fsrsState(for: item)
        let cardShape = ArchitecturalChamferShape(topLeading: 2, topTrailing: 12, bottomTrailing: 2, bottomLeading: 10)

        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(item.isOcclusion ? "原页截屏遮挡卡" : (item.isVocabulary ? "语境词汇卡" : "公式 / 概念卡"))
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(YuewenAtelierTokens.warmApricotPaper)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(item.isOcclusion ? YuewenAtelierTokens.vermilionAmber : YuewenAtelierTokens.deepAtelierEmerald)

                Spacer()

                Text(String(format: "稳定性 S = %.1f 天 · 难度 %.1f", state.stability, state.difficulty))
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(YuewenTheme.Colors.secondaryText)
            }

            switch item {
            case .vocabulary(let entry):
                let isMatureCard = state.phase == .review && state.stability >= 7.0
                Text(entry.wordOrPhrase)
                    .font(YuewenFonts.displaySerif(size: 26, bold: true))
                    .foregroundStyle(YuewenTheme.Colors.primaryText)
                if !entry.contextSentence.isEmpty {
                    if !isMatureCard || isContextHintRevealed || isAnswerRevealed {
                        Text(entry.contextSentence)
                            .font(YuewenFonts.humanistUI(size: 14, weight: .regular))
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(YuewenTheme.Colors.botanicalVeil.opacity(0.6))
                    } else {
                        Button {
                            withAnimation(YuewenMotion.snappyTap) {
                                isContextHintRevealed = true
                                if activeHintLevel < .keywords {
                                    activeHintLevel = .keywords
                                }
                            }
                        } label: {
                            Label("熟词脱境测试 · 轻点展开原书语境提示", systemImage: "text.quote")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(YuewenTheme.Colors.botanicalVeil.opacity(0.75))
                                .overlay(Rectangle().strokeBorder(YuewenAtelierTokens.vermilionAmber.opacity(0.55), lineWidth: 0.8))
                        }
                        .buttonStyle(.plain)
                    }
                }
                if isAnswerRevealed {
                    Divider()
                    Text(entry.translation)
                        .font(YuewenFonts.humanistUI(size: 16, weight: .semibold))
                        .foregroundStyle(YuewenTheme.Colors.botanicalEmerald)
                }

            case .knowledgeCard(let card, let mask):
                Text(card.title)
                    .font(YuewenFonts.displaySerif(size: 20, bold: true))
                    .foregroundStyle(YuewenTheme.Colors.primaryText)

                if let mask {
                    OcclusionPageSnippetView(
                        mask: mask,
                        pdfURL: resolvePDFURL(for: mask.documentFingerprint),
                        isUnveiled: $isAnswerRevealed,
                        onUnveiled: { freezeRetrievalTimer() }
                    )
                } else if !card.promptText.isEmpty && card.promptText != card.title {
                    Text(card.promptText)
                        .font(YuewenFonts.humanistUI(size: 14.5, weight: .medium))
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                }

                if isAnswerRevealed, !card.answerText.isEmpty {
                    Divider()
                    Text(card.answerText)
                        .font(YuewenFonts.humanistUI(size: 14.5, weight: .semibold))
                        .foregroundStyle(YuewenTheme.Colors.botanicalEmerald)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            cardShape
                .fill(YuewenTheme.Colors.porcelainSurface)
                .overlay(cardShape.strokeBorder(YuewenTheme.Colors.strongBorder.opacity(0.55), lineWidth: 1.0))
        )
    }

    private func reviewBottomActionBar(for item: UnifiedReviewItem) -> some View {
        HStack(spacing: 10) {
            Button {
                withAnimation(YuewenMotion.snappyTap) {
                    isScratchpadVisible.toggle()
                }
            } label: {
                Label(isScratchpadVisible ? "收起手写板" : "手写推演", systemImage: "pencil.and.outline")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(isScratchpadVisible ? YuewenAtelierTokens.warmApricotPaper : YuewenTheme.Colors.primaryText)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 11)
                    .background(isScratchpadVisible ? YuewenAtelierTokens.deepAtelierEmerald : YuewenTheme.Colors.porcelainSurface)
                    .overlay(Rectangle().strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.9))
            }
            .buttonStyle(.plain)

            if !isAnswerRevealed {
                Button {
                    freezeRetrievalTimer()
                    withAnimation(YuewenMotion.snappyTap) {
                        isAnswerRevealed = true
                    }
                } label: {
                    Text("显示答案 / 揭幕对照")
                        .font(YuewenFonts.displaySerif(size: 15, bold: true))
                        .foregroundStyle(YuewenAtelierTokens.warmApricotPaper)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(YuewenAtelierTokens.deepAtelierEmerald)
                        .overlay(Rectangle().strokeBorder(YuewenAtelierTokens.vermilionAmber, lineWidth: 1.1))
                }
                .buttonStyle(.plain)
            } else {
                Button {
                    commitReview(item: item, remembered: false)
                } label: {
                    VStack(spacing: 2) {
                        Text("忘了")
                            .font(YuewenFonts.displaySerif(size: 15, bold: true))
                        Text("重新强化")
                            .font(.system(size: 10, weight: .medium))
                    }
                    .foregroundStyle(Color.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(Color(red: 0.72, green: 0.24, blue: 0.20))
                }
                .buttonStyle(.plain)

                Button {
                    commitReview(item: item, remembered: true)
                } label: {
                    VStack(spacing: 2) {
                        Text("记得")
                            .font(YuewenFonts.displaySerif(size: 15, bold: true))
                        Text(model.memory.previewFSRSIntervalText(for: item, rating: .good))
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                    }
                    .foregroundStyle(YuewenAtelierTokens.warmApricotPaper)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(YuewenAtelierTokens.deepAtelierEmerald)
                    .overlay(Rectangle().strokeBorder(YuewenAtelierTokens.vermilionAmber, lineWidth: 1.0))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func commitReview(item: UnifiedReviewItem, remembered: Bool) {
        let elapsedRetrieval = currentForegroundRetrievalSeconds()
        let elapsedTotal = max(elapsedRetrieval, currentForegroundTotalSeconds())
        let latencyMs = max(250, min(600_000, Int((elapsedRetrieval * 1000.0).rounded())))
        let totalMs = max(latencyMs, min(600_000, Int((elapsedTotal * 1000.0).rounded())))

        switch item {
        case .vocabulary(let entry):
            _ = model.reviewVocabularyEntryBinary(
                entry.id,
                remembered: remembered,
                recallLatencyMs: latencyMs,
                totalInteractionMs: totalMs,
                hintLevelUsed: activeHintLevel,
                hadHandwrittenAttempt: hasHandwrittenAttempt
            )
        case .knowledgeCard(let card, _):
            _ = model.memory.reviewKnowledgeCardBinary(
                card.id,
                remembered: remembered,
                recallLatencyMs: latencyMs,
                totalInteractionMs: totalMs,
                hintLevelUsed: activeHintLevel,
                hadHandwrittenAttempt: hasHandwrittenAttempt
            )
        }
        reloadReviewQueue(resetClock: true)
    }

    // MARK: - Queue Snapshot & Foreground Dual Monotonic Clocks

    private func reloadReviewQueue(resetClock: Bool) {
        let nextQueue = model.memory.unifiedDueQueue(
            from: allVocabEntries,
            filter: reviewScope,
            includeAheadWhenEmpty: false
        )
        cachedReviewQueue = nextQueue
        if resetClock {
            resetRetrievalTimer(for: nextQueue.first?.id)
        } else if nextQueue.isEmpty {
            pauseReviewClocks()
        }
    }

    private func resetRetrievalTimer(for cardID: UUID?) {
        activeCardID = cardID
        isAnswerRevealed = false
        isContextHintRevealed = false
        activeHintLevel = .none
        hasHandwrittenAttempt = false
        accumulatedRetrievalSeconds = 0
        accumulatedTotalSeconds = 0
        isRetrievalFrozen = false
        isClockRunning = (activeTab == .review && scenePhase == .active && cardID != nil)
        foregroundStartUptime = ProcessInfo.processInfo.systemUptime
    }

    private func pauseReviewClocks() {
        guard isClockRunning else { return }
        let delta = max(0, ProcessInfo.processInfo.systemUptime - foregroundStartUptime)
        if !isRetrievalFrozen {
            accumulatedRetrievalSeconds += delta
        }
        accumulatedTotalSeconds += delta
        isClockRunning = false
    }

    private func resumeReviewClocksIfEligible() {
        guard !isClockRunning, isReviewClockEligible else { return }
        foregroundStartUptime = ProcessInfo.processInfo.systemUptime
        isClockRunning = true
    }

    private func freezeRetrievalTimer() {
        guard !isRetrievalFrozen else { return }
        if isClockRunning {
            let nowUptime = ProcessInfo.processInfo.systemUptime
            let delta = max(0, nowUptime - foregroundStartUptime)
            accumulatedRetrievalSeconds += delta
            accumulatedTotalSeconds += delta
            foregroundStartUptime = nowUptime
        }
        isRetrievalFrozen = true
    }

    private func currentForegroundRetrievalSeconds() -> TimeInterval {
        if isRetrievalFrozen { return accumulatedRetrievalSeconds }
        let live = isClockRunning ? max(0, ProcessInfo.processInfo.systemUptime - foregroundStartUptime) : 0
        return accumulatedRetrievalSeconds + live
    }

    private func currentForegroundTotalSeconds() -> TimeInterval {
        let live = isClockRunning ? max(0, ProcessInfo.processInfo.systemUptime - foregroundStartUptime) : 0
        return accumulatedTotalSeconds + live
    }

    private func handleScenePhaseChange(_ phase: ScenePhase) {
        if phase == .active {
            resumeReviewClocksIfEligible()
        } else {
            pauseReviewClocks()
        }
    }

    private func resolvePDFURL(for documentFingerprint: String) -> URL? {
        if documentFingerprint == model.reading.currentDocumentFingerprint {
            return model.reading.currentPDFURL
        }
        if let asset = model.reading.libraryAssets.first(where: { $0.assetID == documentFingerprint }) {
            return model.assetsDirectory.appendingPathComponent(asset.localFileName)
        }
        return nil
    }

    private func showToast(_ message: String) {
        toastDismissTask?.cancel()
        lastActionToast = message
        toastDismissTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            guard !Task.isCancelled else { return }
            if lastActionToast == message {
                lastActionToast = nil
            }
        }
    }
}
