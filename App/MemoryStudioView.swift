import SwiftUI

/// 科学记忆工坊（第 13 章 P1 核心平台）：
/// - 正式 FSRS-5 调度今日待复习队列；
/// - 主动提取（不可跳过至评分）+ 三级渐进式提示（第 13.8 节）+ 独立自研手写回答草稿区（第 13.12 节）；
/// - 严格 4 档评分语义（Again / Hard / Good / Easy，第 13.13 节）与不可变原始训练记录（第 13.14 节）；
/// - 循证多维能力评价：无训练维度严禁虚构，真实显示“尚未评估”（第 13.16 节）。
public struct MemoryStudioView: View {
    @Bindable var model: PrototypeWorkspaceModel

    @State private var selectedSectionTab: MemoryStudioSection = .reviewSession
    @State private var currentHintLevel: HintDisclosureLevel = .none
    @State private var answerRevealed: Bool = false
    @State private var answerEditor = StrokeEditor()
    @State private var answerRevision: Int = 0
    @State private var showingNewCardSheet: Bool = false

    @State private var draftTitle: String = ""
    @State private var draftPrompt: String = ""
    @State private var draftHint1: String = ""
    @State private var draftAnswer: String = ""
    @State private var draftKind: MemoryMaterialKind = .concept
    @State private var draftDim: MemoryAbilityDimension = .activeRecall

    public enum MemoryStudioSection: String, CaseIterable, Identifiable {
        case reviewSession = "今日提取训练"
        case allCards = "卡片与遮挡库"
        case abilityMetrics = "循证能力矩阵"
        public var id: String { rawValue }
    }

    public init(model: PrototypeWorkspaceModel) {
        self.model = model
    }

    public var body: some View {
        let dueCards = model.memoryManager.dueCards()

        VStack(spacing: 0) {
            // 顶部科学记忆指标横幅
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("科学记忆工坊")
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(YuewenTheme.Colors.primaryText)
                    Text("FSRS-5.0 · 渐进提示分离 · 不可变训练日志")
                        .font(.caption2)
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                }

                Picker("子页签", selection: $selectedSectionTab) {
                    ForEach(MemoryStudioSection.allCases) { sec in
                        Text(sec.rawValue).tag(sec)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 380)

                Spacer()

                YuewenBadge("今日待练 \(dueCards.count)", tint: dueCards.isEmpty ? YuewenTheme.Colors.sageVerified : YuewenTheme.Colors.vermilionSeal)
                YuewenBadge("总材料 \(model.memoryManager.cards.count)", tint: YuewenTheme.Colors.sumiInk)

                Button {
                    showingNewCardSheet = true
                } label: {
                    Label("新建记忆卡", systemImage: "plus")
                }
                .font(.caption.weight(.semibold))
                .buttonStyle(.borderedProminent)
                .tint(YuewenTheme.Colors.sumiInk)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(YuewenTheme.Colors.paperSurface)

            Divider().overlay(YuewenTheme.Colors.hairlineBorder)

            switch selectedSectionTab {
            case .reviewSession:
                activeRecallSessionPane(dueCards: dueCards)
            case .allCards:
                cardsAndOcclusionsBrowser
            case .abilityMetrics:
                abilityAssessmentPane
            }
        }
        .background(YuewenTheme.Colors.deskBackground)
        .sheet(isPresented: $showingNewCardSheet) {
            NavigationStack {
                Form {
                    Section("记忆材料基础信息（第 13.9 节）") {
                        TextField("卡片标题（如：泰勒公式余项）", text: $draftTitle)
                        Picker("材料类型", selection: $draftKind) {
                            ForEach(MemoryMaterialKind.allCases) { k in
                                Text(k.title).tag(k)
                            }
                        }
                        Picker("核心评估能力维度", selection: $draftDim) {
                            ForEach(MemoryAbilityDimension.allCases) { d in
                                Text(d.title).tag(d)
                            }
                        }
                    }
                    Section("提取问题与渐进线索") {
                        TextField("主动提取题目（不含直接答案）", text: $draftPrompt, axis: .vertical)
                        TextField("可选 1 级提示线索", text: $draftHint1)
                    }
                    Section("参考答案") {
                        TextField("标准答案与要点", text: $draftAnswer, axis: .vertical)
                    }
                }
                .navigationTitle("新建主动提取卡片")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") { showingNewCardSheet = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("保存卡片") {
                            _ = model.addCustomMemoryCard(
                                title: draftTitle,
                                promptText: draftPrompt.isEmpty ? draftTitle : draftPrompt,
                                hints: draftHint1.isEmpty ? [] : [draftHint1],
                                answerText: draftAnswer,
                                materialKind: draftKind,
                                dimension: draftDim
                            )
                            draftTitle = ""
                            draftPrompt = ""
                            draftHint1 = ""
                            draftAnswer = ""
                            showingNewCardSheet = false
                        }
                        .disabled(draftTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || draftAnswer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
        }
    }

    // MARK: - 主动提取练习会话

    @ViewBuilder
    private func activeRecallSessionPane(dueCards: [MemoryCardRecord]) -> some View {
        if let card = dueCards.first {
            let relatedPrereqs = model.memoryManager.relatedPrerequisiteContext(for: card, knowledge: model.knowledgeManager)
            let intervalPreview = FSRSScheduler.previewIntervalDays(state: card.fsrsState)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    // 题目主卡片
                    YuewenPaperCard {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                YuewenBadge(card.materialKind.title, tint: YuewenTheme.Colors.sumiInk)
                                YuewenBadge(card.targetDimension.title, tint: YuewenTheme.Colors.scholarAmber)
                                Spacer()
                                Text(String(format: "S=%.1fd · D=%.1f · 历史 %d 次", card.fsrsState.stability, card.fsrsState.difficulty, card.fsrsState.reps))
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(YuewenTheme.Colors.secondaryText)
                            }

                            Text(card.title)
                                .font(.title3.weight(.bold))
                                .foregroundStyle(YuewenTheme.Colors.primaryText)

                            Text(card.promptText)
                                .font(.body)
                                .foregroundStyle(YuewenTheme.Colors.primaryText)
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(YuewenTheme.Colors.deskBackground, in: RoundedRectangle(cornerRadius: 10))

                            // 只读图谱协同先修提示（第 13.17 节）
                            if !relatedPrereqs.isEmpty {
                                HStack(spacing: 6) {
                                    Image(systemName: "link.circle")
                                        .foregroundStyle(YuewenTheme.Colors.sumiInk)
                                    Text("相关知识上下文：")
                                        .font(.caption.weight(.semibold))
                                    ForEach(Array(relatedPrereqs.prefix(3).enumerated()), id: \.offset) { _, item in
                                        Text("[\(item.relationLabel)] \(item.nodeTitle)")
                                            .font(.caption2)
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 3)
                                            .background(YuewenTheme.Colors.sumiInk.opacity(0.08), in: Capsule())
                                    }
                                }
                            }

                            // 渐进式提示阶梯（第 13.8 节）
                            if currentHintLevel >= .keywords && !card.hints.isEmpty {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("已开启 \(currentHintLevel.title)：")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(YuewenTheme.Colors.scholarAmber)
                                    Text(card.hints[0])
                                        .font(.callout)
                                        .foregroundStyle(YuewenTheme.Colors.primaryText)
                                    if currentHintLevel >= .partialStructure && card.hints.count > 1 {
                                        Text(card.hints[1])
                                            .font(.callout)
                                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                                    }
                                }
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(YuewenTheme.Colors.scholarAmber.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
                            }

                            HStack(spacing: 10) {
                                if currentHintLevel < .partialStructure && !card.hints.isEmpty && !answerRevealed {
                                    Button(currentHintLevel == .none ? "需要 1 级关键词提示" : "进一步查看结构提示") {
                                        currentHintLevel = currentHintLevel == .none ? .keywords : .partialStructure
                                    }
                                    .font(.caption)
                                    .buttonStyle(.bordered)
                                    .tint(YuewenTheme.Colors.scholarAmber)
                                }

                                Spacer()

                                if let snap = card.sourceSnapshot {
                                    Button("回看原文 (P\(snap.pageIndex + 1))") {
                                        model.navigateToSourceCitation(
                                            documentFingerprint: snap.documentFingerprint,
                                            pageIndex: snap.pageIndex
                                        )
                                    }
                                    .font(.caption)
                                    .buttonStyle(.bordered)
                                }
                            }
                        }
                    }

                    // 独立手写回忆演算区（第 13.12 节：复用 Metal 书写引擎）
                    YuewenPaperCard {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Label("手写主动推导区（Pencil 或单指先写再核对）", systemImage: "pencil.and.outline")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(YuewenTheme.Colors.sumiInk)
                                Spacer()
                                Button("清空笔迹") {
                                    answerEditor.clearAll()
                                    answerRevision += 1
                                }
                                .font(.caption2)
                                .buttonStyle(.bordered)
                            }
                            KnowledgeSketchPadView(editor: answerEditor, revision: answerRevision, isReadOnly: false)
                                .frame(height: 170)
                                .background(YuewenTheme.Colors.paperSurface, in: RoundedRectangle(cornerRadius: 10))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10)
                                        .strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.8)
                                )
                        }
                    }

                    // 核对参考答案 -> FSRS 4 档反馈门控（第 13.6 / 13.13 节）
                    if !answerRevealed {
                        Button {
                            answerRevealed = true
                        } label: {
                            Text("完成思考 · 核对标准答案")
                                .font(.callout.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(YuewenTheme.Colors.sumiInk)
                    } else {
                        YuewenPaperCard {
                            VStack(alignment: .leading, spacing: 12) {
                                Label("标准参考答案（提示状态：\(currentHintLevel.title)）", systemImage: "checkmark.seal")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(YuewenTheme.Colors.sageVerified)

                                Text(card.answerText)
                                    .font(.body)
                                    .foregroundStyle(YuewenTheme.Colors.primaryText)

                                Divider().overlay(YuewenTheme.Colors.hairlineBorder)

                                HStack(spacing: 10) {
                                    ForEach(MemoryReviewRating.allCases) { rating in
                                        let nextDays = intervalPreview[rating] ?? 0
                                        let dayLabel = nextDays < 1 ? "立即重练" : "\(Int(nextDays)) 天后"
                                        Button {
                                            _ = model.submitMemoryReview(
                                                cardID: card.id,
                                                rating: rating,
                                                hintLevelUsed: currentHintLevel,
                                                hadHandwrittenAttempt: !answerEditor.strokes.isEmpty
                                            )
                                            answerRevealed = false
                                            currentHintLevel = .none
                                            answerEditor.clearAll()
                                            answerRevision += 1
                                        } label: {
                                            VStack(spacing: 3) {
                                                Text(rating.shortLabel)
                                                    .font(.callout.weight(.semibold))
                                                Text(dayLabel)
                                                    .font(.caption2.monospacedDigit())
                                                    .opacity(0.85)
                                            }
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 8)
                                        }
                                        .buttonStyle(.borderedProminent)
                                        .tint(colorForRating(rating))
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(24)
                .frame(maxWidth: 820)
                .frame(maxWidth: .infinity)
            }
        } else {
            ContentUnavailableView(
                "今日到期复习已完成",
                systemImage: "sparkles",
                description: Text("你可切换到「卡片与遮挡库」查看全部材料，或在阅读文章时把生词、概念与自由遮挡区域加入训练队列。")
            )
        }
    }

    // MARK: - 卡片库与自由遮挡浏览

    private var cardsAndOcclusionsBrowser: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("全部记忆材料（\(model.memoryManager.cards.count)）")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(YuewenTheme.Colors.primaryText)

                if model.memoryManager.cards.isEmpty {
                    YuewenPaperCard {
                        Text("暂无记忆卡片。可在阅读选词卡片点「加入记忆」，或在知识节点中一键生成，也可导入「个人词典」词条。")
                            .font(.callout)
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                    }
                } else {
                    ForEach(model.memoryManager.cards) { card in
                        YuewenPaperCard(cornerRadius: 12, padding: 12) {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(spacing: 6) {
                                        Text(card.title).font(.headline)
                                        YuewenBadge(card.materialKind.title, tint: YuewenTheme.Colors.sumiInk)
                                        YuewenBadge(card.targetDimension.title, tint: YuewenTheme.Colors.scholarAmber)
                                    }
                                    Text(card.promptText)
                                        .font(.caption)
                                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                        .lineLimit(2)
                                    Text(String(format: "稳定性 S=%.1fd · 难度 D=%.1f · 下次：%@", card.fsrsState.stability, card.fsrsState.difficulty, card.fsrsState.dueAt.formatted(date: .abbreviated, time: .shortened)))
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                }
                                Spacer()
                                Button(role: .destructive) {
                                    model.deleteMemoryCard(id: card.id)
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                    }
                }

                if !model.memoryManager.occlusions.isEmpty {
                    Text("自由遮挡区域（\(model.memoryManager.occlusions.count)）")
                        .font(.subheadline.weight(.semibold))
                        .padding(.top, 8)
                    ForEach(model.memoryManager.occlusions) { mask in
                        YuewenPaperCard(cornerRadius: 12, padding: 12) {
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("\(mask.label) · P\(mask.pageIndex + 1)")
                                        .font(.callout.weight(.semibold))
                                    if !mask.answerNote.isEmpty {
                                        Text("背诵要点：\(mask.answerNote)")
                                            .font(.caption)
                                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                    }
                                }
                                Spacer()
                                Button("定位该页") {
                                    model.navigateToSourceCitation(
                                        documentFingerprint: mask.documentFingerprint,
                                        pageIndex: mask.pageIndex
                                    )
                                }
                                .buttonStyle(.bordered)
                                Button(role: .destructive) {
                                    model.removeOcclusionMask(id: mask.id)
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                    }
                }
            }
            .padding(22)
        }
    }

    // MARK: - 循证多维能力评价（第 13.16 节）

    private var abilityAssessmentPane: some View {
        let eval = model.memoryManager.evaluateAbilityDimensions()

        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("循证能力评估矩阵（无真实训练证据维度严禁虚构，始终如实标明「尚未评估」）")
                    .font(.caption)
                    .foregroundStyle(YuewenTheme.Colors.secondaryText)

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 14)], spacing: 14) {
                    ForEach(MemoryAbilityDimension.allCases) { dim in
                        let status = eval[dim] ?? .unassessed
                        YuewenPaperCard {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text(dim.title)
                                        .font(.headline)
                                    Spacer()
                                    if case .unassessed = status {
                                        YuewenBadge("尚未评估", tint: YuewenTheme.Colors.secondaryText)
                                    } else {
                                        YuewenBadge("有实证记录", tint: YuewenTheme.Colors.sageVerified)
                                    }
                                }

                                Text(status.displaySummary)
                                    .font(.title3.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(YuewenTheme.Colors.sumiInk)

                                if case .assessed(let count, let indepRate, let assistedRate) = status {
                                    Text(String(format: "总练习 %d 次 · 无提示独立 %.0f%% · 借助提示 %.0f%%", count, indepRate * 100, assistedRate * 100))
                                        .font(.caption)
                                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                } else {
                                    Text("完成对应能力类型的记忆提取练习后自动建立评估证据。")
                                        .font(.caption)
                                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                }
                            }
                        }
                    }
                }

                if !model.memoryManager.reviewLogs.isEmpty {
                    Text("最近不可变训练日志（\(min(20, model.memoryManager.reviewLogs.count)) / \(model.memoryManager.reviewLogs.count)）")
                        .font(.subheadline.weight(.semibold))
                        .padding(.top, 8)
                    ForEach(model.memoryManager.reviewLogs.prefix(20)) { log in
                        YuewenPaperCard(cornerRadius: 10, padding: 10) {
                            HStack {
                                YuewenBadge(log.userRating.shortLabel, tint: colorForRating(log.userRating))
                                Text("\(log.evaluatedDimension.title) · \(log.hintLevelUsed.title)")
                                    .font(.caption)
                                Spacer()
                                Text(log.hadHandwrittenAttempt ? "含手写" : "纯思考")
                                    .font(.caption2)
                                    .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                Text(String(format: "→ %.0fd (%@)", log.scheduledNextDays, log.algorithmVersion))
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(YuewenTheme.Colors.sumiInk)
                            }
                        }
                    }
                }
            }
            .padding(22)
        }
    }

    private func colorForRating(_ rating: MemoryReviewRating) -> Color {
        switch rating {
        case .again: return YuewenTheme.Colors.vermilionSeal
        case .hard: return YuewenTheme.Colors.scholarAmber
        case .good: return YuewenTheme.Colors.sageVerified
        case .easy: return YuewenTheme.Colors.sumiInk
        }
    }
}
