import SwiftUI

/// 科学记忆工作室（§13 科学记忆系统）：
/// - 沉浸式「今日待学」卡片舞台，默认折叠手写草稿区并支持 3 阶渐进提示；
/// - 清晰分拆「今日待学 / 卡片库 / 学习档案」，消除杂乱工程声明与拥挤堆叠。
public struct MemoryStudioView: View {
    @Bindable var model: PrototypeWorkspaceModel

    @State private var selectedTab: MemoryStudioTab = .reviewStage
    @State private var selectedCardID: UUID?
    @State private var hintLevel: HintDisclosureLevel = .none
    @State private var showFullAnswer: Bool = false
    @State private var showScratchpad: Bool = false
    @State private var answerSketchEditor = StrokeEditor()
    @State private var sketchRevision: Int = 0
    @State private var reviewMode: ReviewTrainingMode = .dueReview

    @State private var showAddCardSheet: Bool = false
    @State private var newTitle: String = ""
    @State private var newPrompt: String = ""
    @State private var newAnswer: String = ""
    @State private var newKind: MemoryMaterialKind = .concept
    @State private var newDimension: MemoryAbilityDimension = .activeRecall
    @State private var cardSearchText: String = ""
    @State private var editingCard: MemoryCardRecord?
    @State private var editTitle: String = ""
    @State private var editPrompt: String = ""
    @State private var editHint: String = ""
    @State private var editAnswer: String = ""
    @State private var editKind: MemoryMaterialKind = .concept
    @State private var editDimension: MemoryAbilityDimension = .activeRecall

    private enum MemoryStudioTab: String, CaseIterable, Identifiable {
        case reviewStage = "今日待学"
        case deckLibrary = "卡片库"
        case analytics = "学习档案"
        var id: String { rawValue }
    }

    private enum ReviewTrainingMode: String, CaseIterable, Identifiable {
        case dueReview = "到期提取"
        case continuousRelearn = "连续巩固"
        var id: String { rawValue }
    }

    public init(model: PrototypeWorkspaceModel) {
        self.model = model
    }

    private var dueCards: [MemoryCardRecord] {
        model.memoryManager.dueCards()
    }

    private var activeQueue: [MemoryCardRecord] {
        reviewMode == .dueReview ? dueCards : model.memoryManager.cards
    }

    private var currentCard: MemoryCardRecord? {
        if let id = selectedCardID, let match = model.memoryManager.cards.first(where: { $0.id == id }) {
            return match
        }
        return activeQueue.first ?? model.memoryManager.cards.first
    }

    public var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider().overlay(YuewenTheme.Colors.hairlineBorder)

            switch selectedTab {
            case .reviewStage:
                focusedReviewStage
            case .deckLibrary:
                deckLibraryPane
            case .analytics:
                learningAnalyticsPane
            }
        }
        .background(YuewenTheme.Colors.deskBackground)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("memory.studio")
        .sheet(isPresented: $showAddCardSheet) {
            NavigationStack {
                Form {
                    Section("卡片信息") {
                        TextField("标题", text: $newTitle)
                        Picker("类型", selection: $newKind) {
                            ForEach(MemoryMaterialKind.allCases) { k in
                                Text(k.title).tag(k)
                            }
                        }
                        Picker("训练维度", selection: $newDimension) {
                            ForEach(MemoryAbilityDimension.allCases) { d in
                                Text(d.title).tag(d)
                            }
                        }
                    }
                    Section("正面提问") {
                        TextEditor(text: $newPrompt)
                            .frame(minHeight: 72)
                    }
                    Section("参考答案 / 推导") {
                        TextEditor(text: $newAnswer)
                            .frame(minHeight: 92)
                    }
                }
                .navigationTitle("新建记忆卡")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") { showAddCardSheet = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("保存") {
                            let created = model.addCustomMemoryCard(
                                title: newTitle.isEmpty ? "新记忆卡" : newTitle,
                                promptText: newPrompt,
                                hints: [],
                                answerText: newAnswer,
                                materialKind: newKind,
                                dimension: newDimension
                            )
                            selectedCardID = created.id
                            newTitle = ""
                            newPrompt = ""
                            newAnswer = ""
                            showAddCardSheet = false
                        }
                        .disabled(newPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
        }
        .sheet(item: $editingCard) { card in
            NavigationStack {
                Form {
                    Section("卡片信息") {
                        LabeledContent("标题") {
                            TextField("标题", text: $editTitle)
                                .multilineTextAlignment(.trailing)
                        }
                        Picker("类型", selection: $editKind) {
                            ForEach(MemoryMaterialKind.allCases) { k in
                                Text(k.title).tag(k)
                            }
                        }
                        Picker("训练维度", selection: $editDimension) {
                            ForEach(MemoryAbilityDimension.allCases) { d in
                                Text(d.title).tag(d)
                            }
                        }
                    }
                    Section("正面提问") {
                        TextEditor(text: $editPrompt)
                            .frame(minHeight: 72)
                    }
                    Section("一阶提示（可选）") {
                        TextField("关键词或语境提示", text: $editHint)
                    }
                    Section("参考答案 / 推导") {
                        TextEditor(text: $editAnswer)
                            .frame(minHeight: 92)
                    }
                }
                .navigationTitle("编辑记忆卡")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") { editingCard = nil }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("保存") {
                            var updated = card
                            updated.title = editTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                ? card.title
                                : editTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                            updated.promptText = editPrompt
                            let cleanHint = editHint.trimmingCharacters(in: .whitespacesAndNewlines)
                            updated.hints = cleanHint.isEmpty ? [] : [cleanHint]
                            updated.answerText = editAnswer
                            updated.materialKind = editKind
                            updated.targetDimension = editDimension
                            model.saveMemoryCard(updated)
                            editingCard = nil
                        }
                        .disabled(editPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
        }
    }

    // MARK: - 顶部栏

    private var headerBar: some View {
        HStack(spacing: 12) {
            Text("记忆")
                .font(.title3.weight(.bold))
                .foregroundStyle(YuewenTheme.Colors.primaryText)

            YuewenBadge(
                "待学 \(dueCards.count) / 共 \(model.memoryManager.cards.count)",
                tint: dueCards.isEmpty ? YuewenTheme.Colors.sageVerified : YuewenTheme.Colors.vermilionSeal
            )

            Spacer()

            Picker("记忆分页", selection: $selectedTab) {
                ForEach(MemoryStudioTab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 320)

            Button {
                showAddCardSheet = true
            } label: {
                Label("制卡", systemImage: "plus")
                    .font(.caption.weight(.semibold))
            }
            .buttonStyle(.borderedProminent)
            .tint(YuewenTheme.Colors.inkJade)
            .controlSize(.small)
            .accessibilityIdentifier("memory.newCard")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(YuewenTheme.Colors.paperSurface)
    }

    // MARK: - 沉浸式提取练习舞台

    private var focusedReviewStage: some View {
        ScrollView {
            VStack(spacing: 16) {
                HStack {
                    Picker("练习模式", selection: $reviewMode) {
                        ForEach(ReviewTrainingMode.allCases) { m in
                            Text(m.rawValue).tag(m)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 210)
                    Spacer()
                }
                .frame(maxWidth: 660)

                if let card = currentCard {
                    let previewDays = FSRSScheduler.previewIntervalDays(
                        state: card.fsrsState,
                        parameters: model.memoryManager.parameters
                    )

                    YuewenPaperCard(cornerRadius: 18, padding: 22) {
                        VStack(alignment: .leading, spacing: 14) {
                            // 来源与类型标签
                            HStack(spacing: 8) {
                                YuewenBadge(card.materialKind.title, tint: YuewenTheme.Colors.inkJade)
                                YuewenBadge(card.targetDimension.title, tint: YuewenTheme.Colors.sumiInk)
                                Spacer()
                                Button {
                                    editTitle = card.title
                                    editPrompt = card.promptText
                                    editHint = card.hints.first ?? ""
                                    editAnswer = card.answerText
                                    editKind = card.materialKind
                                    editDimension = card.targetDimension
                                    editingCard = card
                                } label: {
                                    Label("编辑", systemImage: "pencil")
                                        .font(.caption2.weight(.medium))
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                                .accessibilityIdentifier("memory.editCard")

                                if let snap = card.sourceSnapshot {
                                    Button("查看原文 · 第\(snap.pageIndex + 1)页 →") {
                                        model.navigateToSourceCitation(
                                            documentFingerprint: snap.documentFingerprint,
                                            pageIndex: snap.pageIndex
                                        )
                                    }
                                    .font(.caption2.weight(.semibold))
                                    .buttonStyle(.bordered)
                                    .controlSize(.mini)
                                    .tint(YuewenTheme.Colors.inkJade)
                                }
                            }

                            Text(card.title)
                                .font(.headline)
                                .foregroundStyle(YuewenTheme.Colors.secondaryText)

                            Text(card.promptText)
                                .font(.title3.weight(.medium))
                                .lineSpacing(5)
                                .foregroundStyle(YuewenTheme.Colors.primaryText)

                            // 关联前置概念（仅人工知识网）
                            let prereqs = model.memoryManager.relatedPrerequisiteContext(
                                for: card,
                                knowledge: model.knowledgeManager
                            )
                            if !prereqs.isEmpty {
                                Text("前置概念：\(prereqs.map(\.nodeTitle).joined(separator: "、"))")
                                    .font(.caption)
                                    .foregroundStyle(YuewenTheme.Colors.scholarAmber)
                            }

                            // 3 阶渐进提示条
                            if !card.hints.isEmpty {
                                HStack(spacing: 8) {
                                    ForEach([HintDisclosureLevel.keywords, .partialStructure], id: \.rawValue) { level in
                                        let active = hintLevel >= level
                                        Button(level == .keywords ? "1阶提示" : "2阶结构") {
                                            withAnimation(.easeInOut(duration: 0.15)) {
                                                hintLevel = active ? .none : level
                                            }
                                        }
                                        .font(.caption2.weight(.medium))
                                        .buttonStyle(.bordered)
                                        .controlSize(.mini)
                                        .tint(active ? YuewenTheme.Colors.scholarAmber : .secondary)
                                    }
                                }
                                if hintLevel >= .keywords, let h1 = card.hints.first {
                                    Text("提示：\(h1)")
                                        .font(.caption)
                                        .padding(10)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .background(YuewenTheme.Colors.scholarAmber.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                                }
                            }

                            // 按需展开手写草稿板（默写或推导时才占用高度）
                            HStack {
                                Button {
                                    withAnimation(.easeInOut(duration: 0.18)) {
                                        showScratchpad.toggle()
                                    }
                                } label: {
                                    Label(showScratchpad ? "收起草稿区" : "手写草稿", systemImage: "pencil.and.outline")
                                        .font(.caption.weight(.medium))
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)

                                if showScratchpad && answerSketchEditor.canUndo {
                                    Button("清空笔迹") {
                                        answerSketchEditor.clearAll()
                                        sketchRevision += 1
                                    }
                                    .font(.caption)
                                    .buttonStyle(.plain)
                                    .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                }
                                Spacer()
                            }

                            if showScratchpad {
                                KnowledgeSketchPadView(
                                    editor: answerSketchEditor,
                                    revision: sketchRevision,
                                    isReadOnly: false
                                )
                                .frame(height: 150)
                                .background(Color.white, in: RoundedRectangle(cornerRadius: 10))
                                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.7))
                            }

                            Divider()

                            // 翻转揭示 / FSRS 四档评分
                            if !showFullAnswer {
                                Button {
                                    withAnimation(.easeInOut(duration: 0.16)) {
                                        showFullAnswer = true
                                        hintLevel = .fullAnswer
                                    }
                                } label: {
                                    Text("显示参考答案")
                                        .font(.subheadline.weight(.semibold))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 11)
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(YuewenTheme.Colors.inkJade)
                                .accessibilityIdentifier("memory.revealAnswer")
                            } else {
                                VStack(alignment: .leading, spacing: 10) {
                                    Text("参考答案")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(YuewenTheme.Colors.inkJade)
                                    Text(card.answerText)
                                        .font(.body)
                                        .lineSpacing(4)
                                        .foregroundStyle(YuewenTheme.Colors.primaryText)
                                        .padding(12)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .background(YuewenTheme.Colors.paperSurface, in: RoundedRectangle(cornerRadius: 10))

                                    HStack(spacing: 8) {
                                        ForEach(MemoryReviewRating.allCases) { rating in
                                            let days: Double = previewDays[rating] ?? 1.0
                                            let dayLabel = days < 1.0 ? "< 1 天" : "\(Int(round(days))) 天"
                                            Button {
                                                let hadSketch = !answerSketchEditor.strokes.isEmpty
                                                _ = model.submitMemoryReview(
                                                    cardID: card.id,
                                                    rating: rating,
                                                    hintLevelUsed: hintLevel,
                                                    hadHandwrittenAttempt: hadSketch,
                                                    trainingMode: reviewMode == .dueReview ? "due" : "continuous"
                                                )
                                                resetCardInteractionState()
                                                advanceToNextCard(after: card.id)
                                            } label: {
                                                VStack(spacing: 2) {
                                                    Text(rating.shortLabel)
                                                        .font(.caption.weight(.semibold))
                                                    Text(dayLabel)
                                                        .font(.caption2)
                                                        .opacity(0.85)
                                                }
                                                .frame(maxWidth: .infinity)
                                                .padding(.vertical, 8)
                                            }
                                            .buttonStyle(.borderedProminent)
                                            .tint(ratingColor(rating))
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .frame(maxWidth: 660)
                } else {
                    YuewenEmptyState(
                        icon: "checkmark.seal",
                        title: "今日待复习已全部完成",
                        subtitle: "切换至「连续巩固」或点右上角「制卡」新增记忆内容。"
                    )
                    .frame(maxWidth: 520)
                }
            }
            .padding(22)
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: - 卡片库

    private var deckLibraryPane: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(YuewenTheme.Colors.secondaryText)
                TextField("筛选记忆卡片...", text: $cardSearchText)
                    .textFieldStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(YuewenTheme.Colors.elevatedCard, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.7))
            .padding(14)

            let cards = model.memoryManager.cards.filter { card in
                let q = cardSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !q.isEmpty else { return true }
                return card.title.localizedCaseInsensitiveContains(q)
                    || card.promptText.localizedCaseInsensitiveContains(q)
                    || card.answerText.localizedCaseInsensitiveContains(q)
            }

            if cards.isEmpty {
                YuewenEmptyState(icon: "rectangle.stack", title: "暂无记忆卡片", subtitle: "阅读取词后点「记忆」，或使用自由遮挡制卡。")
            } else {
                List {
                    ForEach(cards) { card in
                        Button {
                            selectedCardID = card.id
                            resetCardInteractionState()
                            selectedTab = .reviewStage
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(card.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(YuewenTheme.Colors.primaryText)
                                    Spacer()
                                    YuewenBadge(card.materialKind.title, tint: YuewenTheme.Colors.inkJade)
                                    Text("间隔 \(card.fsrsState.scheduledDays) 天")
                                        .font(.caption2)
                                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                }
                                Text(card.promptText)
                                    .font(.caption)
                                    .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                    .lineLimit(2)
                            }
                            .padding(.vertical, 4)
                        }
                        .swipeActions {
                            Button(role: .destructive) {
                                model.deleteMemoryCard(id: card.id)
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
            }
        }
    }

    // MARK: - 学习档案（循证真实记录统计）

    private var learningAnalyticsPane: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                let evals = model.memoryManager.evaluateAbilityDimensions()
                Text("学习能力维度的训练记录（共 \(model.memoryManager.reviewLogs.count) 次练习）")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(YuewenTheme.Colors.primaryText)

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 12)], spacing: 12) {
                    ForEach(MemoryAbilityDimension.allCases) { dim in
                        let status = evals[dim] ?? .unassessed
                        YuewenPaperCard(cornerRadius: 12, padding: 14) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(dim.title)
                                    .font(.subheadline.weight(.semibold))
                                Text(status.displaySummary)
                                    .font(.caption)
                                    .foregroundStyle(YuewenTheme.Colors.secondaryText)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            }
            .padding(18)
        }
    }

    private func resetCardInteractionState() {
        hintLevel = .none
        showFullAnswer = false
        showScratchpad = false
        answerSketchEditor.clearAll()
        sketchRevision += 1
    }

    private func advanceToNextCard(after reviewedID: UUID) {
        let next = activeQueue.first(where: { $0.id != reviewedID })
        selectedCardID = next?.id
    }

    private func ratingColor(_ rating: MemoryReviewRating) -> Color {
        switch rating {
        case .again: return YuewenTheme.Colors.vermilionSeal
        case .hard: return YuewenTheme.Colors.scholarAmber
        case .good: return YuewenTheme.Colors.inkJade
        case .easy: return YuewenTheme.Colors.sageVerified
        }
    }
}
