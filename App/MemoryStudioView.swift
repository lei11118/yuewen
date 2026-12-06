import SwiftUI
import UIKit

/// 科学记忆台（04 / MEMORY · 博朗 / Rams 精密认知仪器与 0pt 物理索引卡匣）：
/// - 双栏锐角索引卡提取台 + 伴随 6 维实测雷达驾驶舱与连续 4 格 FSRS-5 评估矩阵；
/// - 卡片内题干、提示语境与参考答案全部支持自由划选文字并直接调用翻译、朗读或复制；
/// - 「制卡」与「编辑」弹窗采用可自由拖动拉伸尺寸的 0pt 瑞士浮窗容器。
public struct MemoryStudioView: View {
    @Bindable var model: PrototypeWorkspaceModel

    @State private var selectedTab: MemoryStudioTab = .reviewStage
    @State private var reviewMode: ReviewQueueMode = .dueReview
    @State private var selectedCardID: UUID?
    @State private var hintLevel: HintDisclosureLevel = .none
    @State private var showFullAnswer: Bool = false
    @State private var showScratchpad: Bool = false
    @State private var answerSketchEditor = StrokeEditor()
    @State private var sketchRevision: Int = 0

    @State private var showAddCardWindow: Bool = false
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

    private enum ReviewQueueMode: String, CaseIterable, Identifiable {
        case dueReview = "到期提取"
        case continuous = "连续巩固"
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
        if let id = selectedCardID, let match = activeQueue.first(where: { $0.id == id }) {
            return match
        }
        return activeQueue.first ?? model.memoryManager.cards.first
    }

    public var body: some View {
        ZStack {
            VStack(spacing: 0) {
                headerBar
                SwissRule(weight: 1.5, color: YuewenTheme.Colors.primaryText)

                switch selectedTab {
                case .reviewStage:
                    focusedReviewSalon
                case .deckLibrary:
                    deckLibraryPane
                case .analytics:
                    learningAnalyticsPane
                }
            }
            .background(YuewenTheme.Colors.deskBackground)

            if showAddCardWindow {
                FloatingResizableWindow(
                    windowID: "memoryAddCard",
                    title: "制作新记忆卡",
                    minSize: CGSize(width: 360, height: 320),
                    defaultSize: CGSize(width: 480, height: 470),
                    allowsBackgroundInteraction: false,
                    onClose: { showAddCardWindow = false }
                ) {
                    addCardWindowBody
                }
                .zIndex(35)
            }

            if let card = editingCard {
                FloatingResizableWindow(
                    windowID: "memoryEditCard",
                    title: "编辑记忆卡",
                    minSize: CGSize(width: 360, height: 340),
                    defaultSize: CGSize(width: 500, height: 510),
                    allowsBackgroundInteraction: false,
                    onClose: { editingCard = nil }
                ) {
                    editCardWindowBody(for: card)
                }
                .zIndex(36)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("memory.studio")
    }

    // MARK: - 独立拆分浮窗体（避免编译器类型推断复杂度过高）

    private var addCardWindowBody: some View {
        VStack(spacing: 0) {
            Form {
                Section("卡片信息") {
                    LabeledContent("标题") {
                        TextField("记忆标题", text: $newTitle)
                            .multilineTextAlignment(.trailing)
                    }
                    Picker("类型", selection: $newKind) {
                        ForEach(MemoryMaterialKind.allCases) { k in Text(k.title).tag(k) }
                    }
                    Picker("训练维度", selection: $newDimension) {
                        ForEach(MemoryAbilityDimension.allCases) { d in Text(d.title).tag(d) }
                    }
                }
                Section("正面提问") {
                    TextEditor(text: $newPrompt).frame(minHeight: 72)
                }
                Section("参考答案 / 推导") {
                    TextEditor(text: $newAnswer).frame(minHeight: 92)
                }
            }
            SwissRule(weight: 1, color: YuewenTheme.Colors.primaryText)
            HStack {
                Button("取消") { showAddCardWindow = false }
                    .buttonStyle(SwissButtonStyle(.outline, compact: true))
                Spacer()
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
                    showAddCardWindow = false
                }
                .buttonStyle(SwissButtonStyle(.primary, compact: true))
                .disabled(newPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(14)
            .background(YuewenTheme.Colors.paperSurface)
        }
    }

    private func editCardWindowBody(for card: MemoryCardRecord) -> some View {
        VStack(spacing: 0) {
            Form {
                Section("卡片信息") {
                    LabeledContent("标题") {
                        TextField("标题", text: $editTitle)
                            .multilineTextAlignment(.trailing)
                    }
                    Picker("类型", selection: $editKind) {
                        ForEach(MemoryMaterialKind.allCases) { k in Text(k.title).tag(k) }
                    }
                    Picker("训练维度", selection: $editDimension) {
                        ForEach(MemoryAbilityDimension.allCases) { d in Text(d.title).tag(d) }
                    }
                }
                Section("正面提问") {
                    TextEditor(text: $editPrompt).frame(minHeight: 68)
                }
                Section("一阶提示（可选）") {
                    TextField("关键词或语境提示", text: $editHint)
                }
                Section("参考答案 / 推导") {
                    TextEditor(text: $editAnswer).frame(minHeight: 88)
                }
            }
            SwissRule(weight: 1, color: YuewenTheme.Colors.primaryText)
            HStack {
                Button("取消") { editingCard = nil }
                    .buttonStyle(SwissButtonStyle(.outline, compact: true))
                Spacer()
                Button("保存修改") {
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
                .buttonStyle(SwissButtonStyle(.primary, compact: true))
                .disabled(editPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(14)
            .background(YuewenTheme.Colors.paperSurface)
        }
    }

    // MARK: - 顶部栏

    private var headerBar: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text("04 / MEMORY · FSRS-5 INSTRUMENT")
                    .font(.system(size: 9.5, weight: .black, design: .monospaced))
                    .tracking(1.2)
                    .foregroundStyle(YuewenTheme.Colors.swissRed)
                Text("科学记忆回廊")
                    .font(.system(size: 17, weight: .black))
                    .foregroundStyle(YuewenTheme.Colors.primaryText)
            }

            YuewenBadge(
                "待学 \(dueCards.count) / 共 \(model.memoryManager.cards.count)",
                tint: dueCards.isEmpty ? YuewenTheme.Colors.primaryText : YuewenTheme.Colors.swissRed,
                filled: true
            )

            Spacer()

            SwissSegmentedBar(options: MemoryStudioTab.allCases, selection: $selectedTab, compact: true) { $0.rawValue }
                .frame(maxWidth: 310)

            Button {
                showAddCardWindow = true
            } label: {
                Label("制卡", systemImage: "plus")
            }
            .buttonStyle(SwissButtonStyle(.signal, compact: true))
            .accessibilityIdentifier("memory.newCard")
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(YuewenTheme.Colors.paperSurface)
    }

    // MARK: - 双栏主动回忆舞台 + 右侧精密雷达仪表

    private var focusedReviewSalon: some View {
        GeometryReader { geo in
            let isWide = geo.size.width >= 820
            if isWide {
                HStack(alignment: .top, spacing: 0) {
                    ScrollView {
                        primaryRecallColumn
                            .padding(24)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    SwissRule(axis: .vertical, weight: 1, color: YuewenTheme.Colors.primaryText)

                    ScrollView {
                        liveCompanionCockpit
                            .padding(18)
                    }
                    .frame(width: 320)
                    .background(YuewenTheme.Colors.paperSurface)
                }
            } else {
                ScrollView {
                    VStack(spacing: 20) {
                        primaryRecallColumn
                        liveCompanionCockpit
                    }
                    .padding(18)
                }
            }
        }
    }

    private var primaryRecallColumn: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                SwissSegmentedBar(options: ReviewQueueMode.allCases, selection: $reviewMode, compact: true) { $0.rawValue }
                    .frame(width: 210)
                Spacer()
                Text("FSRS-5 ENGINE")
                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(YuewenTheme.Colors.secondaryText)
            }

            if let card = currentCard {
                let previewDays = FSRSScheduler.previewIntervalDays(
                    state: card.fsrsState,
                    parameters: model.memoryManager.parameters
                )

                // 0pt 物理双层卡匣迭印（锐角边框偏移，零模糊阴影）
                ZStack(alignment: .topLeading) {
                    if activeQueue.count > 1 {
                        Rectangle()
                            .fill(YuewenTheme.Colors.paperSurface)
                            .overlay(Rectangle().strokeBorder(YuewenTheme.Colors.primaryText, lineWidth: 1))
                            .offset(x: 6, y: 6)
                    }

                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 8) {
                            YuewenBadge(card.materialKind.title, tint: YuewenTheme.Colors.primaryText, filled: true)
                            YuewenBadge(card.targetDimension.title, tint: YuewenTheme.Colors.swissCobalt)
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
                            }
                            .buttonStyle(SwissButtonStyle(.outline, compact: true))
                            .accessibilityIdentifier("memory.editCard")

                            if let snap = card.sourceSnapshot {
                                Button("查看原文 · P\(snap.pageIndex + 1) →") {
                                    model.navigateToSourceCitation(
                                        documentFingerprint: snap.documentFingerprint,
                                        pageIndex: snap.pageIndex
                                    )
                                }
                                .buttonStyle(SwissButtonStyle(.outline, compact: true))
                            }
                        }
                        .padding(.horizontal, 22)
                        .padding(.top, 18)
                        .padding(.bottom, 12)

                        // 瑞士国际索引卡标志性 2pt 信号红横线
                        Rectangle()
                            .fill(YuewenTheme.Colors.swissRed)
                            .frame(height: 2.0)

                        VStack(alignment: .leading, spacing: 14) {
                            Text(card.title.uppercased())
                                .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                .textSelection(.enabled)

                            SelectableEditorialTextView(
                                text: card.promptText,
                                font: .systemFont(ofSize: 21, weight: .bold),
                                textColor: UIColor(YuewenTheme.Colors.primaryText),
                                lineSpacing: 5.5,
                                onTranslateSelection: { snippet, ctx in
                                    model.selectCustomTextSnippet(snippet, context: ctx, pageIndex: card.sourceSnapshot?.pageIndex)
                                },
                                onSpeakSelection: { txt in model.speakSelectionText(txt) }
                            )

                            let prereqs = model.memoryManager.relatedPrerequisiteContext(
                                for: card,
                                knowledge: model.knowledgeManager
                            )
                            if !prereqs.isEmpty {
                                Text("PREREQUISITE · 前置概念：\(prereqs.map(\.nodeTitle).joined(separator: "、"))")
                                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                                    .foregroundStyle(YuewenTheme.Colors.swissCobalt)
                            }

                            if !card.hints.isEmpty {
                                HStack(spacing: 6) {
                                    ForEach([HintDisclosureLevel.keywords, .partialStructure], id: \.rawValue) { level in
                                        let active = hintLevel >= level
                                        Button(level == .keywords ? "1阶提示" : "2阶结构") {
                                            withAnimation(.easeInOut(duration: 0.14)) {
                                                hintLevel = active ? .none : level
                                            }
                                        }
                                        .buttonStyle(SwissButtonStyle(active ? .cobalt : .outline, compact: true))
                                    }
                                }
                                if hintLevel >= .keywords, let h1 = card.hints.first {
                                    HStack(spacing: 0) {
                                        Rectangle()
                                            .fill(YuewenTheme.Colors.swissCobalt)
                                            .frame(width: 3)
                                        SelectableEditorialTextView(
                                            text: "提示：\(h1)",
                                            font: .preferredFont(forTextStyle: .caption1),
                                            textColor: UIColor(YuewenTheme.Colors.primaryText),
                                            lineSpacing: 4,
                                            onTranslateSelection: { snippet, ctx in
                                                model.selectCustomTextSnippet(snippet, context: ctx)
                                            },
                                            onSpeakSelection: { txt in model.speakSelectionText(txt) }
                                        )
                                        .padding(10)
                                    }
                                    .background(YuewenTheme.Colors.deskBackground)
                                    .overlay(Rectangle().strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.9))
                                }
                            }

                            HStack {
                                Button {
                                    withAnimation(.easeInOut(duration: 0.16)) { showScratchpad.toggle() }
                                } label: {
                                    Label(showScratchpad ? "收起草稿纸" : "方格默写纸", systemImage: "pencil.and.outline")
                                }
                                .buttonStyle(SwissButtonStyle(showScratchpad ? .primary : .outline, compact: true))

                                if showScratchpad && answerSketchEditor.canUndo {
                                    Button("清空笔迹") {
                                        answerSketchEditor.clearAll()
                                        sketchRevision += 1
                                    }
                                    .buttonStyle(SwissButtonStyle(.ghost, compact: true))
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
                                .background(YuewenTheme.Colors.paperSurface)
                                .overlay(Rectangle().strokeBorder(YuewenTheme.Colors.primaryText, lineWidth: 1))
                            }

                            SwissRule(weight: 1.5, color: YuewenTheme.Colors.primaryText)

                            if !showFullAnswer {
                                Button {
                                    withAnimation(.easeInOut(duration: 0.14)) {
                                        showFullAnswer = true
                                        hintLevel = .fullAnswer
                                    }
                                } label: {
                                    Text("翻转揭示参考答案")
                                        .font(.system(size: 13.5, weight: .black))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 12)
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(YuewenTheme.Colors.paperSurface)
                                .background(YuewenTheme.Colors.primaryText)
                                .overlay(Rectangle().strokeBorder(YuewenTheme.Colors.primaryText, lineWidth: 1))
                                .accessibilityIdentifier("memory.revealAnswer")
                            } else {
                                VStack(alignment: .leading, spacing: 12) {
                                    Text("ANSWER · 参考答案")
                                        .font(.system(size: 10.5, weight: .black, design: .monospaced))
                                        .foregroundStyle(YuewenTheme.Colors.swissRed)

                                    HStack(spacing: 0) {
                                        Rectangle()
                                            .fill(YuewenTheme.Colors.swissRed)
                                            .frame(width: 3)
                                        SelectableEditorialTextView(
                                            text: card.answerText,
                                            font: .preferredFont(forTextStyle: .body),
                                            textColor: UIColor(YuewenTheme.Colors.primaryText),
                                            lineSpacing: 5,
                                            onTranslateSelection: { snippet, ctx in
                                                model.selectCustomTextSnippet(snippet, context: ctx)
                                            },
                                            onSpeakSelection: { txt in model.speakSelectionText(txt) }
                                        )
                                        .padding(12)
                                    }
                                    .background(YuewenTheme.Colors.deskBackground)
                                    .overlay(Rectangle().strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.9))

                                    // 连续 4 格 FSRS-5 锐角评分矩阵
                                    HStack(spacing: 0) {
                                        ForEach(Array(MemoryReviewRating.allCases.enumerated()), id: \.element.id) { idx, rating in
                                            if idx > 0 {
                                                Rectangle()
                                                    .fill(YuewenTheme.Colors.primaryText)
                                                    .frame(width: 1)
                                            }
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
                                                        .font(.system(size: 13, weight: .black))
                                                    Text(dayLabel)
                                                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                                        .opacity(0.85)
                                                }
                                                .foregroundStyle(ratingForegroundColor(rating))
                                                .frame(maxWidth: .infinity)
                                                .padding(.vertical, 10)
                                                .background(ratingBackgroundColor(rating))
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                    .overlay(Rectangle().strokeBorder(YuewenTheme.Colors.primaryText, lineWidth: 1.25))
                                }
                            }
                        }
                        .padding(22)
                    }
                    .background(YuewenTheme.Colors.elevatedCard)
                    .overlay(Rectangle().strokeBorder(YuewenTheme.Colors.primaryText, lineWidth: 1.5))
                }
            } else {
                YuewenPaperCard(padding: 24) {
                    YuewenEmptyState(
                        icon: "checkmark.seal",
                        title: "今日待复习已全部清零",
                        subtitle: "切换「连续巩固」重温已有卡片，或点右上角「制卡」添置新知。"
                    )
                }
            }
        }
        .frame(maxWidth: 680)
    }

    private var liveCompanionCockpit: some View {
        let evals = model.memoryManager.evaluateAbilityDimensions()
        return VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text("LIVE COCKPIT")
                    .font(.system(size: 9.5, weight: .black, design: .monospaced))
                    .tracking(1.2)
                    .foregroundStyle(YuewenTheme.Colors.swissRed)
                Text("今日节律与认知能力")
                    .font(.system(size: 15, weight: .black))
            }

            CognitiveRadarCanvasView(evaluations: evals)
                .frame(height: 196)
                .frame(maxWidth: .infinity)
                .background(YuewenTheme.Colors.elevatedCard)
                .overlay(Rectangle().strokeBorder(YuewenTheme.Colors.primaryText, lineWidth: 1.25))

            HStack(spacing: 0) {
                metricBox(title: "待学队列", value: "\(dueCards.count)")
                Rectangle().fill(YuewenTheme.Colors.hairlineBorder).frame(width: 1)
                metricBox(title: "累计训练", value: "\(model.memoryManager.reviewLogs.count)")
                Rectangle().fill(YuewenTheme.Colors.hairlineBorder).frame(width: 1)
                metricBox(title: "遮挡锚点", value: "\(model.memoryManager.occlusions.count)")
            }
            .overlay(Rectangle().strokeBorder(YuewenTheme.Colors.primaryText, lineWidth: 1))

            SwissRule(weight: 1.25, color: YuewenTheme.Colors.primaryText)

            Text("QUEUE · 队列速览 (\(activeQueue.count))")
                .font(.system(size: 10.5, weight: .black, design: .monospaced))
                .foregroundStyle(YuewenTheme.Colors.secondaryText)

            if activeQueue.isEmpty {
                Text("当前队列暂无卡片")
                    .font(.caption)
                    .foregroundStyle(YuewenTheme.Colors.secondaryText)
            } else {
                VStack(spacing: 4) {
                    ForEach(activeQueue.prefix(8)) { item in
                        let isCur = item.id == currentCard?.id
                        Button {
                            selectedCardID = item.id
                            resetCardInteractionState()
                        } label: {
                            HStack(spacing: 8) {
                                Rectangle()
                                    .fill(isCur ? YuewenTheme.Colors.swissRed : Color.clear)
                                    .frame(width: 3, height: 24)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(item.title)
                                        .font(.caption.weight(isCur ? .black : .medium))
                                        .foregroundStyle(YuewenTheme.Colors.primaryText)
                                        .lineLimit(1)
                                    Text("INTERVAL \(item.fsrsState.scheduledDays)D")
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                }
                                Spacer()
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .background(isCur ? YuewenTheme.Colors.deskBackground : YuewenTheme.Colors.elevatedCard)
                            .overlay(Rectangle().strokeBorder(isCur ? YuewenTheme.Colors.primaryText : YuewenTheme.Colors.hairlineBorder, lineWidth: isCur ? 1 : 0.7))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func metricBox(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.system(size: 20, weight: .black, design: .monospaced))
                .foregroundStyle(YuewenTheme.Colors.primaryText)
            Text(title)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(YuewenTheme.Colors.secondaryText)
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(YuewenTheme.Colors.elevatedCard)
    }

    // MARK: - 卡片库

    private var deckLibraryPane: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "magnifyingglass")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(YuewenTheme.Colors.primaryText)
                TextField("筛选记忆卡片标题、题干或答案...", text: $cardSearchText)
                    .textFieldStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(YuewenTheme.Colors.paperSurface)
            .overlay(Rectangle().strokeBorder(YuewenTheme.Colors.primaryText, lineWidth: 1))
            .padding(14)

            let cards = model.memoryManager.cards.filter { card in
                let q = cardSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !q.isEmpty else { return true }
                return card.title.localizedCaseInsensitiveContains(q)
                    || card.promptText.localizedCaseInsensitiveContains(q)
                    || card.answerText.localizedCaseInsensitiveContains(q)
            }

            if cards.isEmpty {
                YuewenEmptyState(icon: "rectangle.stack", title: "暂无记忆卡片", subtitle: "阅读划选文本后点击「记忆」，或使用自由遮挡框选制卡。")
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
                                        .font(.system(size: 15, weight: .black))
                                        .foregroundStyle(YuewenTheme.Colors.primaryText)
                                    Spacer()
                                    YuewenBadge(card.materialKind.title, tint: YuewenTheme.Colors.primaryText, filled: true)
                                    Text("\(card.fsrsState.scheduledDays)D")
                                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                        .foregroundStyle(YuewenTheme.Colors.swissRed)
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
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
        }
    }

    // MARK: - 学习档案（6 维循证雷达矩阵 + 真实复习记录）

    private var learningAnalyticsPane: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                let evals = model.memoryManager.evaluateAbilityDimensions()
                HStack(alignment: .top, spacing: 20) {
                    CognitiveRadarCanvasView(evaluations: evals)
                        .frame(width: 280, height: 240)
                        .background(YuewenTheme.Colors.elevatedCard)
                        .overlay(Rectangle().strokeBorder(YuewenTheme.Colors.primaryText, lineWidth: 1.25))

                    VStack(alignment: .leading, spacing: 10) {
                        Text("六维学习能力实证评估")
                            .font(.system(size: 22, weight: .black))
                        Text("全部数值基于真实 FSRS 复习次数、正确率与手写尝试记录计算（已录得 \(model.memoryManager.reviewLogs.count) 次练习），不虚构预测指标。")
                            .font(.caption)
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)

                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), spacing: 10)], spacing: 10) {
                            ForEach(MemoryAbilityDimension.allCases) { dim in
                                let status = evals[dim] ?? .unassessed
                                YuewenPaperCard(padding: 12) {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(dim.title)
                                            .font(.caption.weight(.black))
                                            .foregroundStyle(YuewenTheme.Colors.swissRed)
                                        Text(status.displaySummary)
                                            .font(.caption2)
                                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                        }
                    }
                }
            }
            .padding(22)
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

    private func ratingBackgroundColor(_ rating: MemoryReviewRating) -> Color {
        switch rating {
        case .again: return YuewenTheme.Colors.swissRed
        case .hard: return YuewenTheme.Colors.paperSurface
        case .good: return YuewenTheme.Colors.primaryText
        case .easy: return YuewenTheme.Colors.swissCobalt
        }
    }

    private func ratingForegroundColor(_ rating: MemoryReviewRating) -> Color {
        switch rating {
        case .again: return .white
        case .hard: return YuewenTheme.Colors.primaryText
        case .good: return YuewenTheme.Colors.paperSurface
        case .easy: return .white
        }
    }
}

/// 瑞士精密极坐标雷达绘板（根据 `DimensionEvaluationStatus` 实时绘制）
private struct CognitiveRadarCanvasView: View {
    let evaluations: [MemoryAbilityDimension: DimensionEvaluationStatus]

    private func normalizedScore(for dim: MemoryAbilityDimension) -> Double {
        guard let eval = evaluations[dim] else { return 0.14 }
        switch eval {
        case .unassessed:
            return 0.14
        case .assessed(_, let indepRate, let assistedRate):
            let combined = indepRate + assistedRate * 0.5
            return min(1.0, max(0.24, combined))
        }
    }

    var body: some View {
        ZStack {
            Canvas { context, size in
                let center = CGPoint(x: size.width * 0.5, y: size.height * 0.52)
                let radius = min(size.width, size.height) * 0.33
                let dims = MemoryAbilityDimension.allCases
                let n = dims.count

                for tier in [0.33, 0.66, 1.0] {
                    var poly = Path()
                    for i in 0..<n {
                        let angle = -Double.pi / 2 + Double(i) * (2.0 * Double.pi / Double(n))
                        let pt = CGPoint(
                            x: center.x + CGFloat(cos(angle)) * radius * CGFloat(tier),
                            y: center.y + CGFloat(sin(angle)) * radius * CGFloat(tier)
                        )
                        if i == 0 { poly.move(to: pt) } else { poly.addLine(to: pt) }
                    }
                    poly.closeSubpath()
                    context.stroke(poly, with: .color(YuewenTheme.Colors.primaryText.opacity(0.28)), lineWidth: 0.75)
                }

                for i in 0..<n {
                    let angle = -Double.pi / 2 + Double(i) * (2.0 * Double.pi / Double(n))
                    var spoke = Path()
                    spoke.move(to: center)
                    spoke.addLine(to: CGPoint(
                        x: center.x + CGFloat(cos(angle)) * radius,
                        y: center.y + CGFloat(sin(angle)) * radius
                    ))
                    context.stroke(spoke, with: .color(YuewenTheme.Colors.hairlineBorder), lineWidth: 0.75)
                }

                var dataPoly = Path()
                for i in 0..<n {
                    let angle = -Double.pi / 2 + Double(i) * (2.0 * Double.pi / Double(n))
                    let val = CGFloat(normalizedScore(for: dims[i]))
                    let pt = CGPoint(
                        x: center.x + CGFloat(cos(angle)) * radius * val,
                        y: center.y + CGFloat(sin(angle)) * radius * val
                    )
                    if i == 0 { dataPoly.move(to: pt) } else { dataPoly.addLine(to: pt) }
                }
                dataPoly.closeSubpath()
                context.fill(dataPoly, with: .color(YuewenTheme.Colors.swissRed.opacity(0.16)))
                context.stroke(dataPoly, with: .color(YuewenTheme.Colors.swissRed), lineWidth: 2.0)
            }

            GeometryReader { geo in
                let center = CGPoint(x: geo.size.width * 0.5, y: geo.size.height * 0.52)
                let labelR = min(geo.size.width, geo.size.height) * 0.43
                let dims = MemoryAbilityDimension.allCases
                ForEach(Array(dims.enumerated()), id: \.offset) { i, dim in
                    let angle = -Double.pi / 2 + Double(i) * (2.0 * Double.pi / Double(dims.count))
                    Text(dim.title)
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(YuewenTheme.Colors.primaryText)
                        .position(
                            x: center.x + CGFloat(cos(angle)) * labelR,
                            y: center.y + CGFloat(sin(angle)) * labelR
                        )
                }
            }
        }
    }
}
