import SwiftUI
import UIKit
import UniformTypeIdentifiers

private struct LiveDictionaryHit: Identifiable, Sendable {
    let word: String
    let translation: String
    let details: StructuredDictionaryDetails?
    var id: String { word }
}

/// 跃文 R2/R5 · 精装双色词汇索引卡与多领域词典分库管理面板：
/// - 专业词典库：支持在 7 套开源多领域大词典间一键切换，后台异步实时查词与结构化词条预览，支持导入自定义 CSV/JSON 词表；
/// - 个人生词本：双色词汇索引卡陈列 + 「生词书摘遮挡自测」巧思，随词呈现语境例句与个人笔记，彻底告别原生灰白表单质感。
struct PersonalDictionarySheet: View {
    enum DictionaryTab: String, CaseIterable, Identifiable {
        case packs = "packs"
        case saved = "saved"
        case review = "review"

        var id: String { rawValue }
        var title: String {
            switch self {
            case .packs: return "统一词库"
            case .saved: return "个人生词本"
            case .review: return "间隔复习"
            }
        }
    }

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.scenePhase) private var scenePhase
    @Bindable var model: PrototypeWorkspaceModel

    @State private var selectedTab: DictionaryTab = .packs
    @State private var searchText: String = ""
    @State private var dictSearchHits: [LiveDictionaryHit] = []
    @State private var expandedHitWords: Set<String> = []
    @State private var dictSearchToken: Int = 0
    @State private var statsEntries: Int = 0
    @State private var statsLemmas: Int = 0
    @State private var statsPhrases: Int = 0
    @State private var statsCustom: Int = 0
    @State private var statsLoaded: Bool = false
    @State private var showingCustomDictImporter = false
    @State private var importFeedback: String?

    // 生词书摘遮挡自测状态
    @State private var isFlashcardMaskMode: Bool = false
    @State private var revealedEntryIDs: Set<UUID> = []
    @State private var manuallyMaskedEntryIDs: Set<UUID> = []

    // FSRS-6 / M5 间隔记忆复习状态（ARTS 二键极简 + 前台活跃单调秒表 + 手写默写闭环 + SSP-MMC）
    @State private var isReviewAnswerRevealed: Bool = false
    @State private var includeAheadCards: Bool = false
    @State private var activeStopwatch = ForegroundActiveStopwatch(startsActive: true)
    @State private var capturedLatencyMs: Int?
    @State private var isScratchpadExpanded: Bool = false
    @State private var hadHandwrittenAttempt: Bool = false
    @State private var scratchpadResetToken: UUID = UUID()
    @State private var exportFeedbackMessage: String?

    @State private var editingEntry: SavedDictionaryEntry?
    @State private var editedTranslation: String = ""
    @State private var editedNote: String = ""

    private var filteredEntries: [SavedDictionaryEntry] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return model.translationEngine.savedEntries }
        return model.translationEngine.savedEntries.filter { entry in
            entry.wordOrPhrase.localizedCaseInsensitiveContains(q)
                || entry.translation.localizedCaseInsensitiveContains(q)
                || entry.contextSentence.localizedCaseInsensitiveContains(q)
                || (entry.note?.localizedCaseInsensitiveContains(q) ?? false)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // 顶部选项卡（专业词典库 / 个人生词本 / FSRS 间隔复习）
            let dueCount = model.dueVocabularyEntries().count
            HStack(spacing: 6) {
                ForEach(DictionaryTab.allCases) { tab in
                    let active = (selectedTab == tab)
                    let tabShape = YuewenAtelierTokens.chamferShape(topLeading: 1, topTrailing: 6, bottomTrailing: 1, bottomLeading: 4)
                    let tabIcon: String = switch tab {
                    case .packs: "books.vertical"
                    case .saved: "bookmark.circle"
                    case .review: "clock.arrow.circlepath"
                    }
                    let tabLabel: String = switch tab {
                    case .packs: tab.title
                    case .saved: "\(tab.title) (\(model.translationEngine.savedEntries.count))"
                    case .review: dueCount > 0 ? "\(tab.title) (\(dueCount))" : tab.title
                    }
                    Button {
                        withAnimation(YuewenMotion.snappyTap) {
                            selectedTab = tab
                            if tab == .review {
                                isReviewAnswerRevealed = false
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: tabIcon)
                                .font(.system(size: 11.5, weight: .semibold))
                            Text(tabLabel)
                                .font(YuewenFonts.humanistUI(size: 12, weight: active ? .bold : .medium))
                                .lineLimit(1)
                        }
                        .foregroundStyle(active ? YuewenAtelierTokens.warmApricotPaper : YuewenTheme.Colors.primaryText)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(
                            tabShape
                                .fill(active ? YuewenAtelierTokens.deepAtelierEmerald : YuewenTheme.Colors.botanicalVeil.opacity(0.75))
                                .overlay(
                                    tabShape.strokeBorder(
                                        active ? YuewenAtelierTokens.vermilionAmber : YuewenTheme.Colors.hairlineBorder,
                                        lineWidth: active ? 1.15 : 0.85
                                    )
                                )
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("dict.tab.\(tab.rawValue)")
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)

            if selectedTab != .review {
                // 检索输入框
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                    TextField(
                        selectedTab == .packs ? "查词或短语（50万+ 统一词条 · 15万+ 短语模板）..." : "搜索生词、译文或语境例句...",
                        text: $searchText
                    )
                    .font(YuewenFonts.humanistUI(size: 13, weight: .regular))
                    .foregroundStyle(YuewenTheme.Colors.primaryText)
                    .textFieldStyle(.plain)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .accessibilityIdentifier("dict.searchField")
                    if !searchText.isEmpty {
                        Button {
                            searchText = ""
                            dictSearchHits = []
                        } label: {
                            Image(systemName: "xmark")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(YuewenTheme.Colors.primaryText)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(10)
                .background(
                    YuewenAtelierTokens.chamferShape(topLeading: 1, topTrailing: 6, bottomTrailing: 1, bottomLeading: 4)
                        .fill(YuewenTheme.Colors.botanicalVeil.opacity(0.55))
                        .overlay(
                            YuewenAtelierTokens.chamferShape(topLeading: 1, topTrailing: 6, bottomTrailing: 1, bottomLeading: 4)
                                .strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.9)
                        )
                )
                .padding(12)
                .onChange(of: searchText) { _, newValue in
                    refreshLiveDictionarySearch(query: newValue)
                }
                .onChange(of: model.activeDictionaryPack) { _, _ in
                    refreshLiveDictionarySearch(query: searchText)
                }
            } else {
                Spacer().frame(height: 10)
            }

            if selectedTab == .packs {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        let chipShape = YuewenAtelierTokens.chamferShape(topLeading: 0, topTrailing: 5, bottomTrailing: 0, bottomLeading: 3)
                        ForEach(DictionaryPackKind.allCases) { pack in
                            let selected = (model.activeDictionaryPack == pack)
                            Button {
                                withAnimation(YuewenMotion.snappyTap) {
                                    model.setActiveDictionaryPack(pack)
                                }
                            } label: {
                                Text(pack.unifiedDomainWeightLabel)
                                    .font(YuewenFonts.humanistUI(size: 11.5, weight: selected ? .bold : .medium))
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .foregroundStyle(selected ? YuewenAtelierTokens.warmApricotPaper : YuewenTheme.Colors.primaryText)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(
                                        chipShape
                                            .fill(selected ? YuewenAtelierTokens.deepAtelierEmerald : YuewenTheme.Colors.botanicalVeil.opacity(0.65))
                                            .overlay(
                                                chipShape.strokeBorder(
                                                    selected ? YuewenAtelierTokens.vermilionAmber : YuewenTheme.Colors.hairlineBorder,
                                                    lineWidth: selected ? 1.15 : 0.8
                                                )
                                            )
                                    )
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("dict.chip.\(pack.rawValue)")
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
                }
            }

            SwissRule(weight: 0.9, color: YuewenTheme.Colors.hairlineBorder)

            switch selectedTab {
            case .packs:
                dictionaryPacksContent
            case .saved:
                savedVocabularyContent
            case .review:
                if horizontalSizeClass == .compact {
                    CompactFragmentReviewView(
                        memory: model.memory,
                        savedEntries: model.translationEngine.savedEntries,
                        onSpeak: { text, lang in
                            model.speakSelectionText(text, languageCode: lang)
                        },
                        onJumpToSourcePage: { fp, page in
                            model.isDictionarySheetOpen = false
                            model.navigateToSourceCitation(documentFingerprint: fp, pageIndex: page)
                        },
                        onExportFormat: { fmt in
                            if let url = model.exportOpenMemoryFile(format: fmt) {
                                exportFeedbackMessage = "已导出开放格式：\(url.lastPathComponent)"
                            }
                        }
                    )
                } else {
                    fsrsReviewDeckView
                }
            }
        }
        .atelierSheetSurface(showsTopAccentBar: false)
        .task {
            let service = model.dictionaryService
            let snap = await Task.detached(priority: .utility) {
                service.extendedStatsSnapshot()
            }.value
            statsEntries = snap.entries
            statsLemmas = snap.lemmas
            statsPhrases = snap.phrases
            statsCustom = snap.custom
            statsLoaded = true
        }
        .fileImporter(
            isPresented: $showingCustomDictImporter,
            allowedContentTypes: [.commaSeparatedText, .tabSeparatedText, .json, .plainText],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                let service = model.dictionaryService
                Task { @MainActor in
                    do {
                        let count = try await Task.detached(priority: .userInitiated) { () -> Int in
                            let accessed = url.startAccessingSecurityScopedResource()
                            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                            let data = try Data(contentsOf: url)
                            return try service.importCustomGlossary(data: data)
                        }.value
                        statsCustom = model.dictionaryService.customEntryCount
                        model.notifyDictionaryLibraryMutated()
                        importFeedback = "已导入自定义词条 \(count) 条（优先于通用词典生效）"
                    } catch {
                        importFeedback = error.localizedDescription
                    }
                }
            case .failure(let err):
                importFeedback = err.localizedDescription
            }
        }
    }

    // MARK: - 专业词典库视图

    @ViewBuilder
    private var dictionaryPacksContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    YuewenAtelierSectionCard(
                        title: "即时查词 · \(model.activeDictionaryPack.unifiedDomainWeightLabel)",
                        badge: "\(dictSearchHits.count) 条",
                        accentTint: YuewenAtelierTokens.vermilionAmber,
                        padding: 12
                    ) {
                        if dictSearchHits.isEmpty {
                            Text("暂未命中该词条；可尝试切换「全领域」或导入自定义 CSV/JSON 词表。")
                                .font(.caption)
                                .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                .padding(.vertical, 4)
                        } else {
                            LazyVStack(spacing: 8) {
                                ForEach(Array(dictSearchHits.enumerated()), id: \.element.id) { idx, item in
                                    liveHitIndexCard(item, index: idx)
                                }
                            }
                        }
                    }
                }

                // 统一离线词库总览与导入自定义词表入口
                YuewenAtelierSectionCard(
                    title: "离线统一词库",
                    badge: statsLoaded ? "\(statsEntries.formatted()) 词" : "预热中",
                    accentTint: YuewenTheme.Colors.botanicalEmerald,
                    padding: 12
                ) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .center) {
                            VStack(alignment: .leading, spacing: 2) {
                                if statsLoaded {
                                    Text("已加载 \(statsEntries.formatted()) 词条 · \(statsLemmas.formatted()) 词形 · \(statsPhrases.formatted()) 短语模板")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(YuewenTheme.Colors.primaryText)
                                } else {
                                    Text("正在后台预载离线统一词库…")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                }
                                if statsCustom > 0 {
                                    Text("已叠加自备专业词表：\(statsCustom.formatted()) 条")
                                        .font(.caption2)
                                        .foregroundStyle(YuewenTheme.Colors.botanicalEmerald)
                                }
                            }
                            Spacer()
                            Button {
                                showingCustomDictImporter = true
                            } label: {
                                Label("导入词表", systemImage: "square.and.arrow.down")
                                    .font(.caption.weight(.semibold))
                            }
                            .buttonStyle(SwissButtonStyle(.cobalt, compact: true))
                            .accessibilityIdentifier("dict.importCustomBtn")
                        }

                        if let importFeedback {
                            HStack {
                                Text(importFeedback)
                                    .font(.caption)
                                    .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                                Spacer()
                                if statsCustom > 0 {
                                    Button("清空自备词表") {
                                        model.dictionaryService.clearCustomGlossary()
                                        statsCustom = 0
                                        model.notifyDictionaryLibraryMutated()
                                        self.importFeedback = "已恢复纯净内置词库"
                                    }
                                    .font(.caption2.weight(.semibold))
                                }
                            }
                        }
                    }
                }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 8)], spacing: 8) {
                    ForEach(DictionaryPackKind.allCases) { pack in
                        let selected = (model.activeDictionaryPack == pack)
                        let shape = YuewenAtelierTokens.chamferShape(topLeading: 1, topTrailing: 7, bottomTrailing: 1, bottomLeading: 4)
                        Button {
                            withAnimation(YuewenMotion.snappyTap) {
                                model.setActiveDictionaryPack(pack)
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(pack.unifiedDomainWeightLabel)
                                        .font(YuewenFonts.displaySerif(size: 13.5, bold: true))
                                        .foregroundStyle(selected ? YuewenAtelierTokens.vermilionAmber : YuewenTheme.Colors.primaryText)
                                    Spacer()
                                    if selected {
                                        Image(systemName: "checkmark.seal.fill")
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                                    }
                                }
                                Text(pack == .general ? "全领域均衡释义排序，融合语境与词性消歧" : "优先置顶\(pack.unifiedDomainWeightLabel)领域义项，其余义项自动保留")
                                    .font(.caption2)
                                    .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                            }
                            .padding(11)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                shape
                                    .fill(selected ? YuewenTheme.Colors.botanicalVeil : YuewenTheme.Colors.porcelainSurface)
                                    .overlay(
                                        shape.strokeBorder(
                                            selected ? YuewenAtelierTokens.vermilionAmber : YuewenTheme.Colors.hairlineBorder,
                                            lineWidth: selected ? 1.4 : 0.85
                                        )
                                    )
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("dict.pack.\(pack.rawValue)")
                    }
                }
            }
            .padding(12)
        }
    }

    private func liveHitIndexCard(_ item: LiveDictionaryHit, index: Int) -> some View {
        let isExpanded = expandedHitWords.contains(item.word)
        let isAlreadySaved = model.translationEngine.savedEntries.contains {
            $0.wordOrPhrase.caseInsensitiveCompare(item.word) == .orderedSame
        }
        let saveBtnShape = YuewenAtelierTokens.chamferShape(topLeading: 1, topTrailing: 4, bottomTrailing: 1, bottomLeading: 3)

        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 8) {
                Text(item.word)
                    .font(YuewenFonts.displaySerif(size: 15, bold: true))
                    .foregroundStyle(YuewenTheme.Colors.primaryText)

                if let ipa = item.details?.ipa, !ipa.isEmpty {
                    Text(ipa)
                        .font(.system(size: 11, weight: .regular, design: .monospaced))
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                }

                if let domain = TranslationSanitizer.sanitizeSingleDomainTag(item.details?.domainBadge) {
                    YuewenBadge(domain, tint: YuewenTheme.Colors.botanicalEmerald, filled: false)
                }

                Spacer()

                Button {
                    let saved = SavedDictionaryEntry(
                        wordOrPhrase: item.word,
                        translation: item.details?.primarySense ?? item.translation,
                        contextSentence: item.details?.examplePairs.first?.source ?? "",
                        sourceLanguage: "en",
                        targetLanguage: model.targetLanguage,
                        documentFingerprint: model.currentDocumentFingerprint,
                        pageIndex: model.activePageIndex,
                        note: item.details?.inflectionRelation
                    )
                    model.translationEngine.upsertEntry(saved)
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: isAlreadySaved ? "checkmark.seal.fill" : "bookmark.badge.plus")
                            .font(.system(size: 10.5, weight: .bold))
                        Text(isAlreadySaved ? "已收录" : "收入生词")
                            .font(YuewenFonts.humanistUI(size: 10.5, weight: .bold))
                    }
                    .foregroundStyle(isAlreadySaved ? YuewenAtelierTokens.warmApricotPaper : YuewenAtelierTokens.vermilionAmber)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        saveBtnShape
                            .fill(isAlreadySaved ? YuewenTheme.Colors.botanicalEmerald : YuewenAtelierTokens.vermilionAmber.opacity(0.14))
                            .overlay(
                                saveBtnShape.strokeBorder(
                                    isAlreadySaved ? YuewenTheme.Colors.botanicalEmerald : YuewenAtelierTokens.vermilionAmber.opacity(0.55),
                                    lineWidth: 0.75
                                )
                            )
                    )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("dict.hit.save.\(index)")

                Button {
                    model.speakSelectionText(item.word, languageCode: "en")
                } label: {
                    Image(systemName: "speaker.wave.2")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(YuewenTheme.Colors.primaryText)
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
            }

            let unifiedSenses = item.details?.effectiveIntegratedSenses ?? []
            if !unifiedSenses.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(Array(unifiedSenses.prefix(4).enumerated()), id: \.offset) { idx, sense in
                        HStack(alignment: .firstTextBaseline, spacing: 5) {
                            Text("\(idx + 1).")
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .foregroundStyle(idx == 0 ? YuewenAtelierTokens.vermilionAmber : YuewenTheme.Colors.secondaryText)
                            if let dTag = TranslationSanitizer.sanitizeSingleDomainTag(sense.domainTag) {
                                YuewenBadge(dTag, tint: YuewenTheme.Colors.botanicalEmerald, filled: false)
                            }
                            Text(TranslationSanitizer.pureTranslation(sense.text, maxSegments: 2))
                                .font(YuewenFonts.humanistUI(size: idx == 0 ? 13.5 : 12.5, weight: idx == 0 ? .semibold : .regular))
                                .foregroundStyle(idx == 0 ? YuewenTheme.Colors.botanicalEmerald : YuewenTheme.Colors.primaryText)
                        }
                    }
                }
            } else {
                Text(item.details?.primarySense ?? item.translation)
                    .font(YuewenFonts.humanistUI(size: 13.5, weight: .semibold))
                    .foregroundStyle(YuewenTheme.Colors.botanicalEmerald)
            }

            if let details = item.details,
               (!details.collocations.isEmpty || !details.examplePairs.isEmpty) {
                Button {
                    withAnimation(YuewenMotion.snappyTap) {
                        if isExpanded {
                            expandedHitWords.remove(item.word)
                        } else {
                            expandedHitWords.insert(item.word)
                        }
                    }
                } label: {
                    Text(isExpanded ? "收起搭配与例句" : "展开搭配与例句")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                }
                .buttonStyle(.plain)

                if isExpanded {
                    if !details.collocations.isEmpty {
                        Text("搭配 · \(details.collocations.prefix(3).joined(separator: " / "))")
                            .font(.caption)
                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                    }
                    if let pair = details.examplePairs.first {
                        Text("\(pair.source) — \(pair.translation)")
                            .font(.caption)
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                    }
                }
            }
        }
        .padding(10)
        .background(
            YuewenIndexCardSurface(
                cornerRadius: YuewenMath.fib5,
                accentTint: YuewenTheme.Colors.botanicalEmerald
            )
        )
    }

    // MARK: - 个人生词本视图（双色词汇索引卡 + 书摘遮挡自测）

    @ViewBuilder
    private var savedVocabularyContent: some View {
        if let entry = editingEntry {
            ScrollView {
                YuewenAtelierSectionCard(
                    title: "编辑词汇释义与注记",
                    subtitle: entry.wordOrPhrase,
                    badge: "EDIT",
                    accentTint: YuewenAtelierTokens.vermilionAmber
                ) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(entry.wordOrPhrase)
                            .font(YuewenFonts.displaySerif(size: 18, bold: true))
                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                            .textSelection(.enabled)

                        VStack(alignment: .leading, spacing: 4) {
                            Text("译文")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(YuewenTheme.Colors.secondaryText)
                            TextField("译文", text: $editedTranslation)
                                .textFieldStyle(.plain)
                                .padding(9)
                                .background(
                                    YuewenAtelierTokens.chamferShape(topLeading: 1, topTrailing: 5, bottomTrailing: 1, bottomLeading: 3)
                                        .fill(YuewenTheme.Colors.botanicalVeil.opacity(0.65))
                                        .overlay(
                                            YuewenAtelierTokens.chamferShape(topLeading: 1, topTrailing: 5, bottomTrailing: 1, bottomLeading: 3)
                                                .strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.9)
                                        )
                                )
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text("补充注记（可选）")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(YuewenTheme.Colors.secondaryText)
                            TextField("补充注记（可选）", text: $editedNote, axis: .vertical)
                                .textFieldStyle(.plain)
                                .lineLimit(2...5)
                                .padding(9)
                                .background(
                                    YuewenAtelierTokens.chamferShape(topLeading: 1, topTrailing: 5, bottomTrailing: 1, bottomLeading: 3)
                                        .fill(YuewenTheme.Colors.botanicalVeil.opacity(0.65))
                                        .overlay(
                                            YuewenAtelierTokens.chamferShape(topLeading: 1, topTrailing: 5, bottomTrailing: 1, bottomLeading: 3)
                                                .strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.9)
                                        )
                                )
                        }

                        HStack {
                            Button("取消") { editingEntry = nil }
                                .buttonStyle(SwissButtonStyle(.outline, compact: true))
                            Spacer()
                            Button("保存修改") {
                                var updated = entry
                                updated.translation = TranslationSanitizer.pureTranslation(editedTranslation, maxSegments: 5)
                                updated.note = editedNote.isEmpty ? nil : editedNote
                                model.translationEngine.upsertEntry(updated)
                                editingEntry = nil
                            }
                            .buttonStyle(SwissButtonStyle(.primary, compact: true))
                        }
                    }
                }
                .padding(12)
            }
        } else if filteredEntries.isEmpty {
            YuewenEmptyState(
                icon: "character.book.closed",
                title: "个人生词本暂无条目",
                subtitle: "在阅读中悬停点击「摘录收藏」或选词详释「收入个人词典」，即可将词条与语境例句收入索引卡。"
            )
            Spacer(minLength: 0)
        } else {
            VStack(spacing: 0) {
                // 生词书摘遮挡自测工具栏
                HStack(spacing: 8) {
                    Button {
                        withAnimation(YuewenMotion.snappyTap) {
                            isFlashcardMaskMode.toggle()
                            revealedEntryIDs.removeAll()
                            manuallyMaskedEntryIDs.removeAll()
                        }
                    } label: {
                        let shape = YuewenAtelierTokens.chamferShape(topLeading: 1, topTrailing: 6, bottomTrailing: 1, bottomLeading: 4)
                        HStack(spacing: 5) {
                            Image(systemName: isFlashcardMaskMode ? "eye.slash.fill" : "eye")
                                .font(.system(size: 11, weight: .bold))
                            Text(isFlashcardMaskMode ? "遮挡自测中" : "开启遮挡自测")
                                .font(YuewenFonts.humanistUI(size: 11.5, weight: .bold))
                        }
                        .foregroundStyle(isFlashcardMaskMode ? YuewenAtelierTokens.warmApricotPaper : YuewenTheme.Colors.primaryText)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5.5)
                        .background(
                            shape
                                .fill(isFlashcardMaskMode ? YuewenAtelierTokens.vermilionAmber : YuewenTheme.Colors.botanicalVeil)
                                .overlay(shape.strokeBorder(YuewenAtelierTokens.vermilionAmber.opacity(0.6), lineWidth: 0.9))
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("dict.flashcard.modeToggle")

                    Spacer()

                    Text("共 \(filteredEntries.count) 张索引卡")
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)

                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(Array(filteredEntries.enumerated()), id: \.element.id) { idx, entry in
                            savedEntryIndexCard(entry, index: idx)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 14)
                }
            }
        }
    }

    private func savedEntryIndexCard(_ entry: SavedDictionaryEntry, index: Int) -> some View {
        let isMasked: Bool = isFlashcardMaskMode
            ? !revealedEntryIDs.contains(entry.id)
            : manuallyMaskedEntryIDs.contains(entry.id)
        let revealID = index == 0 ? "dict.flashcard.reveal" : "dict.flashcard.reveal.\(index)"

        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                Text(entry.wordOrPhrase)
                    .font(YuewenFonts.displaySerif(size: 16.5, bold: true))
                    .foregroundStyle(YuewenTheme.Colors.primaryText)
                    .textSelection(.enabled)

                Spacer()

                Button {
                    toggleCardReveal(entryID: entry.id)
                } label: {
                    Image(systemName: isMasked ? "eye" : "eye.slash")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                        .frame(width: 30, height: 30)
                        .background(
                            YuewenAtelierTokens.chamferShape(topLeading: 1, topTrailing: 4, bottomTrailing: 1, bottomLeading: 2.5)
                                .fill(YuewenAtelierTokens.vermilionAmber.opacity(0.12))
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isMasked ? "揭示释义" : "遮住释义")
                .accessibilityIdentifier(isMasked ? revealID : "\(revealID).hide")

                Button {
                    model.speakSelectionText(entry.wordOrPhrase, languageCode: entry.sourceLanguage)
                } label: {
                    Image(systemName: "speaker.wave.2")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(YuewenTheme.Colors.primaryText)
                        .frame(width: 30, height: 30)
                        .background(
                            YuewenAtelierTokens.chamferShape(topLeading: 1, topTrailing: 4, bottomTrailing: 1, bottomLeading: 2.5)
                                .fill(YuewenTheme.Colors.botanicalVeil)
                        )
                }
                .buttonStyle(.plain)

                Button {
                    editingEntry = entry
                    editedTranslation = entry.translation
                    editedNote = entry.note ?? ""
                } label: {
                    Image(systemName: "square.and.pencil")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                        .frame(width: 30, height: 30)
                }
                .buttonStyle(.plain)

                Button {
                    model.translationEngine.deleteEntry(id: entry.id)
                } label: {
                    Image(systemName: "trash")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(YuewenTheme.Colors.swissRed.opacity(0.85))
                        .frame(width: 30, height: 30)
                }
                .buttonStyle(.plain)
            }

            if isMasked {
                Button {
                    toggleCardReveal(entryID: entry.id)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "hand.tap")
                            .font(.system(size: 11.5, weight: .semibold))
                        Text("轻触揭示释义 · TAP TO REVEAL")
                            .font(YuewenFonts.humanistUI(size: 11.5, weight: .bold))
                    }
                    .foregroundStyle(YuewenAtelierTokens.warmApricotPaper)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(
                        YuewenAtelierTokens.chamferShape(topLeading: 1, topTrailing: 6, bottomTrailing: 1, bottomLeading: 4)
                            .fill(YuewenAtelierTokens.deepAtelierEmerald)
                            .overlay(
                                YuewenAtelierTokens.chamferShape(topLeading: 1, topTrailing: 6, bottomTrailing: 1, bottomLeading: 4)
                                    .strokeBorder(YuewenAtelierTokens.vermilionAmber.opacity(0.72), lineWidth: 0.9)
                            )
                    )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(revealID)
            } else {
                Text(TranslationSanitizer.pureTranslation(entry.translation, maxSegments: 5))
                    .font(YuewenFonts.humanistUI(size: 14, weight: .bold))
                    .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                    .textSelection(.enabled)
            }

            if !entry.contextSentence.isEmpty {
                SwissRule(axis: .horizontal, weight: 0.6, color: YuewenTheme.Colors.hairlineBorder)
                SelectableEditorialTextView(
                    text: entry.contextSentence,
                    font: .preferredFont(forTextStyle: .caption1),
                    textColor: UIColor(YuewenTheme.Colors.secondaryText),
                    lineSpacing: 3.5,
                    onTranslateSelection: { snippet, ctx in
                        model.selectCustomTextSnippet(snippet, context: ctx)
                    },
                    onSpeakSelection: { txt in model.speakSelectionText(txt) }
                )
            }

            if let note = entry.note, !note.isEmpty {
                Text("注记：\(note)")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(YuewenTheme.Colors.botanicalEmerald)
                    .textSelection(.enabled)
            }
        }
        .padding(12)
        .background(
            YuewenIndexCardSurface(
                cornerRadius: YuewenMath.fib8,
                accentTint: YuewenAtelierTokens.vermilionAmber
            )
        )
    }

    private func toggleCardReveal(entryID: UUID) {
        withAnimation(YuewenMotion.snappyTap) {
            if isFlashcardMaskMode {
                if revealedEntryIDs.contains(entryID) {
                    revealedEntryIDs.remove(entryID)
                } else {
                    revealedEntryIDs.insert(entryID)
                }
            } else {
                if manuallyMaskedEntryIDs.contains(entryID) {
                    manuallyMaskedEntryIDs.remove(entryID)
                } else {
                    manuallyMaskedEntryIDs.insert(entryID)
                }
            }
        }
    }

    private func refreshLiveDictionarySearch(query: String) {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        dictSearchToken &+= 1
        let token = dictSearchToken
        guard !q.isEmpty else {
            dictSearchHits = []
            return
        }
        let service = model.dictionaryService
        let pack = model.activeDictionaryPack
        Task {
            let hits = await Task.detached(priority: .userInitiated) { () -> [LiveDictionaryHit] in
                let rawHits = service.searchEntries(keyword: q, pack: pack, limit: 40)
                return rawHits.map { hit in
                    let details = service.lookup(wordOrPhrase: hit.word, pack: pack)?.structuredDetails
                    return LiveDictionaryHit(word: hit.word, translation: hit.translation, details: details)
                }
            }.value
            guard token == dictSearchToken else { return }
            dictSearchHits = hits
        }
    }

    // MARK: - FSRS-5 科学间隔记忆复习卡组

    private struct FSRSRatingSpec: Identifiable {
        let rating: MemoryReviewRating
        let id: String
        let label: String
        let tint: Color
    }

    private var fsrsRatingSpecs: [FSRSRatingSpec] {
        [
            FSRSRatingSpec(rating: .again, id: "again", label: "重来", tint: YuewenAtelierTokens.vermilionAmber),
            FSRSRatingSpec(rating: .hard, id: "hard", label: "困难", tint: YuewenTheme.Colors.swissCobalt),
            FSRSRatingSpec(rating: .good, id: "good", label: "良好", tint: YuewenTheme.Colors.botanicalEmerald),
            FSRSRatingSpec(rating: .easy, id: "easy", label: "简单", tint: YuewenTheme.Colors.sunflowerGold)
        ]
    }

    private var fsrsReviewDeckView: some View {
        let allSaved = model.translationEngine.savedEntries
        let dueEntries = model.dueVocabularyEntries()
        let activeQueue: [SavedDictionaryEntry] = !dueEntries.isEmpty
            ? dueEntries
            : (includeAheadCards ? allSaved : [])

        return ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                fsrsDeckStatusHeader(dueCount: dueEntries.count)
                fsrsDeckBodyContent(allSaved: allSaved, activeQueue: activeQueue)
            }
            .padding(14)
        }
    }

    private func fsrsDeckStatusHeader(dueCount: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("FSRS-6 · 21参数自适应记忆")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                Spacer()
                Text("待巩固 \(dueCount) · 今日 \(model.vocabReviewedTodayCount)")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(YuewenTheme.Colors.secondaryText)

                Menu {
                    Button("端侧拟合 FSRS-6 个人权重") {
                        let report = model.memory.runPersonalFitNow()
                        if report.adoptedPersonalWeights {
                            exportFeedbackMessage = String(
                                format: "FSRS-6 个人权重已通过时序验证并更新（%d 条有效转移 · %.0fms · LogLoss %.3f → %.3f）",
                                report.evaluatedTransitions,
                                report.elapsedMs,
                                report.priorFSRS6LogLoss,
                                report.fittedLogLoss
                            )
                        } else if report.evaluatedTransitions < FSRS6Optimizer.minimumEvaluatedTransitions
                                    || report.validationDistinctDays < FSRS6Optimizer.minimumValidationDistinctDays {
                            exportFeedbackMessage = "当前有效转移 \(report.evaluatedTransitions)/\(FSRS6Optimizer.minimumEvaluatedTransitions) 条（验证区 \(report.validationDistinctDays)/\(FSRS6Optimizer.minimumValidationDistinctDays) 天），达标后自动启用防过拟合个人拟合"
                        } else {
                            exportFeedbackMessage = String(
                                format: "当前官方默认先验在时序验证上已最优（%.0fms · LogLoss %.3f）",
                                report.elapsedMs,
                                report.priorFSRS6LogLoss
                            )
                        }
                    }
                    Divider()
                    ForEach(SSPMMCController.supportedTargetDaysOptions, id: \.self) { days in
                        Button {
                            model.memory.sspMMCTargetDays = days
                        } label: {
                            let mark = abs(model.memory.sspMMCTargetDays - days) < 1.0 ? "✓ " : ""
                            Text("\(mark)稳态目标：\(Int(days)) 天（预测回忆概率 90%）")
                        }
                    }
                    Divider()
                    ForEach(MemoryOpenExportFormat.allCases) { fmt in
                        Button(fmt.displayTitle) {
                            if let url = model.exportOpenMemoryFile(format: fmt) {
                                exportFeedbackMessage = "已导出开放格式：\(url.lastPathComponent)"
                            }
                        }
                    }
                } label: {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(YuewenTheme.Colors.primaryText)
                        .frame(width: 28, height: 24)
                }
                .accessibilityIdentifier("dict.review.exportMenu")
            }

            // M5 顶部非阻塞疲劳熔断轻提示条（仅在 .elevated 时出现，支持“继续正常复习”10 卡冷却解锁）
            if model.memory.vocabFatigueState.isElevated {
                let bannerShape = ArchitecturalChamferShape(topLeading: 0, topTrailing: 6, bottomTrailing: 0, bottomLeading: 4)
                HStack(spacing: 8) {
                    Image(systemName: "waveform.path.ecg")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                    Text(model.memory.vocabFatigueState.bannerMessage)
                        .font(YuewenFonts.humanistUI(size: 11.5, weight: .medium))
                        .foregroundStyle(YuewenTheme.Colors.primaryText)
                        .lineLimit(2)
                    Spacer(minLength: 4)
                    Button("继续正常复习") {
                        withAnimation(YuewenMotion.snappyTap) {
                            model.memory.acknowledgeVocabFatigueAndContinue()
                        }
                    }
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("dict.review.fatigue.continueBtn")
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(
                    bannerShape
                        .fill(YuewenAtelierTokens.vermilionAmber.opacity(0.11))
                        .overlay(bannerShape.strokeBorder(YuewenAtelierTokens.vermilionAmber.opacity(0.55), lineWidth: 0.9))
                )
                .accessibilityIdentifier("dict.review.fatigueBanner")
            }

            // 三档帕累托目标留存率—每日耗时控制器
            HStack(spacing: 6) {
                ForEach(RetentionParetoPreset.allCases) { preset in
                    let selected = (model.memory.activeParetoPreset == preset)
                    let simPt = model.memory.paretoProjection?.point(for: preset)
                    let chipShape = ArchitecturalChamferShape(topLeading: 0, topTrailing: 5, bottomTrailing: 0, bottomLeading: 3)

                    Button {
                        withAnimation(YuewenMotion.snappyTap) {
                            model.memory.activeParetoPreset = preset
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(preset.shortLabel)
                                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(selected ? YuewenAtelierTokens.warmApricotPaper : YuewenTheme.Colors.primaryText)
                            if let pt = simPt {
                                let savingPct = Int((pt.timeSavingRatioVs90Percent * 100.0).rounded())
                                let sub = savingPct > 4
                                    ? String(format: "%.1f分/日 · 省%d%%", pt.estimatedDailyMinutes, savingPct)
                                    : String(format: "%.1f分/日", pt.estimatedDailyMinutes)
                                Text(sub)
                                    .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                                    .foregroundStyle(selected ? YuewenAtelierTokens.warmApricotPaper.opacity(0.86) : YuewenTheme.Colors.secondaryText)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(
                            chipShape
                                .fill(selected ? YuewenAtelierTokens.deepAtelierEmerald : YuewenTheme.Colors.botanicalVeil.opacity(0.65))
                                .overlay(
                                    chipShape.strokeBorder(
                                        selected ? YuewenAtelierTokens.vermilionAmber : YuewenTheme.Colors.hairlineBorder,
                                        lineWidth: selected ? 1.1 : 0.8
                                    )
                                )
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("dict.review.pareto.\(preset.rawValue)")
                }
            }

            if let decision = model.memory.lastVocabARTSDecision {
                Text("ARTS 判定：\(decision.rationale)")
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(YuewenTheme.Colors.botanicalEmerald)
            }

            if let exportMsg = exportFeedbackMessage {
                Text(exportMsg)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
            }
        }
    }

    @ViewBuilder
    private func fsrsDeckBodyContent(
        allSaved: [SavedDictionaryEntry],
        activeQueue: [SavedDictionaryEntry]
    ) -> some View {
        if allSaved.isEmpty {
            fsrsEmptySavedCard
        } else if let currentEntry = activeQueue.first {
            fsrsActiveReviewCard(for: currentEntry)
        } else {
            fsrsQueueClearCard(allSavedCount: allSaved.count)
        }
    }

    private var fsrsEmptySavedCard: some View {
        YuewenAtelierSectionCard(
            title: "尚未收藏任何生词",
            badge: "EMPTY",
            accentTint: YuewenTheme.Colors.botanicalEmerald
        ) {
            Text("在 PDF 或 EPUB 阅读页中划词或用 Pencil 悬停查词后轻点收藏，即可自动编入 FSRS-6 科学间隔记忆队列。")
                .font(YuewenFonts.humanistUI(size: 13, weight: .regular))
                .foregroundStyle(YuewenTheme.Colors.secondaryText)
        }
    }

    private func fsrsActiveReviewCard(for entry: SavedDictionaryEntry) -> some View {
        let cardShape = ArchitecturalChamferShape(
            topLeading: 1,
            topTrailing: YuewenMath.fib13,
            bottomTrailing: 1,
            bottomLeading: YuewenMath.fib8
        )

        return VStack(alignment: .leading, spacing: 12) {
            fsrsCardHeaderRow(for: entry)
            fsrsSteadyStateProgressRow(for: entry)

            if let leech = model.memory.leechHint(for: entry), leech.isHighCostLeech {
                fsrsLeechInterventionRow(for: entry, hint: leech)
            }

            Text(entry.wordOrPhrase)
                .font(YuewenFonts.displaySerif(size: 24, bold: true))
                .foregroundStyle(YuewenTheme.Colors.primaryText)
                .textSelection(.enabled)

            let trimmedContext = entry.contextSentence.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedContext.isEmpty {
                Text("「\(trimmedContext)」")
                    .font(YuewenFonts.poeticItalic(size: 13))
                    .foregroundStyle(YuewenTheme.Colors.secondaryText)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        ArchitecturalChamferShape(uniform: 4)
                            .fill(YuewenTheme.Colors.botanicalVeil.opacity(0.45))
                    )
            }

            if isScratchpadExpanded {
                HandwritingRecallScratchpadView(
                    hasHandwrittenAttempt: $hadHandwrittenAttempt,
                    resetToken: scratchpadResetToken,
                    height: 138
                )
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            if !isReviewAnswerRevealed {
                HStack(spacing: 8) {
                    Button {
                        withAnimation(YuewenMotion.snappyTap) {
                            isScratchpadExpanded.toggle()
                        }
                    } label: {
                        Label(isScratchpadExpanded ? "收起默写板" : "手写默写", systemImage: "pencil.tip")
                            .font(YuewenFonts.humanistUI(size: 12, weight: .semibold))
                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 11)
                            .background(
                                ArchitecturalChamferShape(topLeading: 0, topTrailing: 5, bottomTrailing: 0, bottomLeading: 3)
                                    .fill(YuewenTheme.Colors.botanicalVeil.opacity(0.75))
                                    .overlay(
                                        ArchitecturalChamferShape(topLeading: 0, topTrailing: 5, bottomTrailing: 0, bottomLeading: 3)
                                            .strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.9)
                                    )
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("dict.review.scratchpadToggleBtn")

                    fsrsRevealAnswerButton
                }
            } else {
                fsrsAnswerAndRatingSection(for: entry)
            }
        }
        .padding(16)
        .background(
            cardShape
                .fill(YuewenTheme.Colors.porcelainSurface.opacity(0.88))
                .overlay(cardShape.strokeBorder(YuewenAtelierTokens.vermilionAmber.opacity(0.55), lineWidth: 1.0))
        )
        .contentShape(cardShape)
        .onAppear {
            activeStopwatch.reset(isActive: scenePhase == .active)
            capturedLatencyMs = nil
        }
        .onChange(of: scenePhase) { _, newPhase in
            activeStopwatch.setSceneActive(newPhase == .active)
        }
        .onChange(of: entry.id) { _, _ in
            activeStopwatch.reset(isActive: scenePhase == .active)
            capturedLatencyMs = nil
            hadHandwrittenAttempt = false
            scratchpadResetToken = UUID()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("dict.review.card")
    }

    /// M5 极简 180/365 天稳态进度条与毕业标识。
    private func fsrsSteadyStateProgressRow(for entry: SavedDictionaryEntry) -> some View {
        let targetDays = Int(model.memory.sspMMCTargetDays.rounded())
        let graduated = model.memory.isGraduated(entryID: entry.id)
        let progress = model.memory.graduationProgress(for: entry.id)

        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                if graduated {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(YuewenTheme.Colors.botanicalEmerald)
                    Text("已达 \(targetDays) 天稳态（预测第 \(targetDays) 天回忆概率 90%）")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(YuewenTheme.Colors.botanicalEmerald)
                } else {
                    Text("距 \(targetDays) 天稳态 · \(Int((progress * 100.0).rounded()))%")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                }
                Spacer()
            }

            GeometryReader { geo in
                let w = max(0, geo.size.width)
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(YuewenTheme.Colors.hairlineBorder.opacity(0.45))
                    Capsule()
                        .fill(graduated ? YuewenTheme.Colors.botanicalEmerald : YuewenAtelierTokens.vermilionAmber.opacity(0.85))
                        .frame(width: max(graduated ? w : 4, w * CGFloat(progress)))
                }
            }
            .frame(height: 3)
        }
        .accessibilityIdentifier("dict.review.steadyProgress")
    }

    /// M5 高成本水蛭卡轻胶囊提示：一键展开手写默写板或跳回原书页锚点。
    private func fsrsLeechInterventionRow(
        for entry: SavedDictionaryEntry,
        hint: LeechInterventionHint
    ) -> some View {
        let hasSource = !entry.documentFingerprint.isEmpty
        return HStack(spacing: 6) {
            Image(systemName: "sparkles.rectangle.stack")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
            Text(hint.suggestedActionTitle)
                .font(YuewenFonts.humanistUI(size: 11, weight: .semibold))
                .foregroundStyle(YuewenTheme.Colors.primaryText)
            Spacer(minLength: 4)
            Button("手写拆解") {
                withAnimation(YuewenMotion.snappyTap) {
                    isScratchpadExpanded = true
                }
            }
            .font(.system(size: 10.5, weight: .bold))
            .foregroundStyle(YuewenTheme.Colors.botanicalEmerald)
            .buttonStyle(.plain)
            .accessibilityIdentifier("dict.review.leech.handwriteBtn")

            if hasSource {
                Button("回看原页") {
                    model.isDictionarySheetOpen = false
                    model.navigateToSourceCitation(
                        documentFingerprint: entry.documentFingerprint,
                        pageIndex: entry.pageIndex
                    )
                }
                .font(.system(size: 10.5, weight: .bold))
                .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                .buttonStyle(.plain)
                .accessibilityIdentifier("dict.review.leech.sourcePageBtn")
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(
            Capsule()
                .fill(YuewenTheme.Colors.botanicalVeil.opacity(0.75))
                .overlay(Capsule().strokeBorder(YuewenAtelierTokens.vermilionAmber.opacity(0.45), lineWidth: 0.8))
        )
        .accessibilityIdentifier("dict.review.leechPill")
    }

    private func fsrsCardHeaderRow(for entry: SavedDictionaryEntry) -> some View {
        let cardState = model.fsrsState(for: entry.id)
        let badgeText = cardState.reps == 0
            ? "NEW · 初次识记"
            : "FSRS · S=\(String(format: "%.1f", cardState.stability))d · \(cardState.reps)次"

        return HStack(alignment: .center, spacing: 8) {
            Text(badgeText)
                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
            Spacer()
            Button {
                model.speakSelectionText(entry.wordOrPhrase, languageCode: entry.sourceLanguage)
            } label: {
                Label("朗读", systemImage: "speaker.wave.2")
                    .font(YuewenFonts.humanistUI(size: 11.5, weight: .semibold))
                    .foregroundStyle(YuewenTheme.Colors.primaryText)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        ArchitecturalChamferShape(uniform: 4)
                            .fill(YuewenTheme.Colors.botanicalVeil.opacity(0.75))
                    )
            }
            .buttonStyle(.plain)
        }
    }

    private var fsrsRevealAnswerButton: some View {
        Button {
            withAnimation(YuewenMotion.snappyTap) {
                let rawMs = activeStopwatch.elapsedMilliseconds()
                capturedLatencyMs = ReviewTrainingLogRecord.sanitizeLatencyMs(rawMs)
                isReviewAnswerRevealed = true
            }
        } label: {
            Text("显示释义与笔记")
                .font(YuewenFonts.humanistUI(size: 13, weight: .bold))
                .foregroundStyle(YuewenTheme.Colors.deskBackground)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 11)
                .background(
                    ArchitecturalChamferShape(topLeading: 0, topTrailing: 6, bottomTrailing: 0, bottomLeading: 4)
                        .fill(YuewenTheme.Colors.sunflowerGold)
                )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("dict.review.revealBtn")
    }

    @ViewBuilder
    private func fsrsAnswerAndRatingSection(for entry: SavedDictionaryEntry) -> some View {
        SwissRule(weight: 0.8, color: YuewenTheme.Colors.hairlineBorder)

        Text(entry.translation)
            .font(YuewenFonts.humanistUI(size: 16, weight: .bold))
            .foregroundStyle(YuewenTheme.Colors.primaryText)
            .textSelection(.enabled)

        if let note = entry.note, !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            Text("注记：\(note)")
                .font(YuewenFonts.humanistUI(size: 12.5, weight: .regular))
                .foregroundStyle(YuewenTheme.Colors.secondaryText)
        }

        fsrsRatingButtonsRow(for: entry)
    }

    private func fsrsRatingButtonsRow(for entry: SavedDictionaryEntry) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(model.memory.preferBinaryReviewMode ? "ARTS 极简二键（响应时延自动分级）" : "FSRS-6 四档手动评级")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(YuewenTheme.Colors.secondaryText)
                Spacer()
                Button {
                    withAnimation(YuewenMotion.snappyTap) {
                        model.memory.preferBinaryReviewMode.toggle()
                    }
                } label: {
                    Text(model.memory.preferBinaryReviewMode ? "切换 4 档" : "切换二键")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("dict.review.modeToggleBtn")
            }

            if model.memory.preferBinaryReviewMode {
                HStack(spacing: 10) {
                    binaryRatingButton(
                        title: "忘了",
                        subtitle: model.previewFSRSIntervalText(for: entry.id, rating: .again),
                        tint: Color(red: 0.78, green: 0.24, blue: 0.24),
                        remembered: false,
                        entry: entry,
                        accessibilityID: "dict.review.binary.forgot"
                    )
                    binaryRatingButton(
                        title: hadHandwrittenAttempt ? "记住 · 手写+" : "记住",
                        subtitle: "ARTS 自动排期 · " + model.previewFSRSIntervalText(for: entry.id, rating: .good),
                        tint: YuewenTheme.Colors.botanicalEmerald,
                        remembered: true,
                        entry: entry,
                        accessibilityID: "dict.review.binary.remembered"
                    )
                }
            } else {
                HStack(spacing: 8) {
                    ForEach(fsrsRatingSpecs) { spec in
                        fsrsRatingButton(spec: spec, entry: entry)
                    }
                }
            }
        }
    }

    private func binaryRatingButton(
        title: String,
        subtitle: String,
        tint: Color,
        remembered: Bool,
        entry: SavedDictionaryEntry,
        accessibilityID: String
    ) -> some View {
        let btnShape = ArchitecturalChamferShape(topLeading: 0, topTrailing: 6, bottomTrailing: 0, bottomLeading: 4)
        return Button {
            withAnimation(YuewenMotion.snappyTap) {
                model.reviewVocabularyEntryBinary(
                    entry.id,
                    remembered: remembered,
                    recallLatencyMs: capturedLatencyMs,
                    hintLevelUsed: .none,
                    hadHandwrittenAttempt: hadHandwrittenAttempt
                )
                isReviewAnswerRevealed = false
                hadHandwrittenAttempt = false
                scratchpadResetToken = UUID()
                activeStopwatch.reset(isActive: scenePhase == .active)
            }
        } label: {
            VStack(spacing: 3) {
                Text(title)
                    .font(YuewenFonts.humanistUI(size: 14, weight: .bold))
                    .foregroundStyle(remembered ? YuewenAtelierTokens.warmApricotPaper : YuewenTheme.Colors.primaryText)
                Text(subtitle)
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(remembered ? YuewenAtelierTokens.warmApricotPaper.opacity(0.88) : tint)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 11)
            .background(
                btnShape
                    .fill(remembered ? tint : YuewenTheme.Colors.botanicalVeil.opacity(0.70))
                    .overlay(btnShape.strokeBorder(tint.opacity(0.85), lineWidth: 1.05))
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(accessibilityID)
    }

    private func fsrsRatingButton(spec: FSRSRatingSpec, entry: SavedDictionaryEntry) -> some View {
        let intervalLabel = model.previewFSRSIntervalText(for: entry.id, rating: spec.rating)
        let btnShape = ArchitecturalChamferShape(topLeading: 0, topTrailing: 5, bottomTrailing: 0, bottomLeading: 3)

        return Button {
            withAnimation(YuewenMotion.snappyTap) {
                model.memory.reviewVocabularyEntry(
                    entry.id,
                    rating: spec.rating,
                    recallLatencyMs: capturedLatencyMs,
                    hintLevelUsed: .none,
                    hadHandwrittenAttempt: hadHandwrittenAttempt,
                    allSavedEntries: model.translationEngine.savedEntries
                )
                isReviewAnswerRevealed = false
                hadHandwrittenAttempt = false
                scratchpadResetToken = UUID()
                activeStopwatch.reset(isActive: scenePhase == .active)
            }
        } label: {
            VStack(spacing: 3) {
                Text(spec.label)
                    .font(YuewenFonts.humanistUI(size: 12.5, weight: .bold))
                    .foregroundStyle(YuewenTheme.Colors.primaryText)
                Text(intervalLabel)
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(spec.tint)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9)
            .background(
                btnShape
                    .fill(YuewenTheme.Colors.botanicalVeil.opacity(0.65))
                    .overlay(btnShape.strokeBorder(spec.tint.opacity(0.75), lineWidth: 1.0))
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("dict.review.rate.\(spec.id)")
    }

    private func fsrsQueueClearCard(allSavedCount: Int) -> some View {
        let nextHint = fsrsNextDueHintText()

        return YuewenAtelierSectionCard(
            title: "今日待复习词汇已全部巩固",
            subtitle: "已复习 \(model.vocabReviewedTodayCount) 词",
            badge: "CLEAR",
            accentTint: YuewenTheme.Colors.botanicalEmerald
        ) {
            VStack(alignment: .leading, spacing: 10) {
                Text(nextHint)
                    .font(YuewenFonts.humanistUI(size: 13, weight: .regular))
                    .foregroundStyle(YuewenTheme.Colors.secondaryText)

                Button {
                    withAnimation(YuewenMotion.snappyTap) {
                        includeAheadCards = true
                        isReviewAnswerRevealed = false
                    }
                } label: {
                    Label("提前巩固全部生词 (\(allSavedCount))", systemImage: "arrow.clockwise")
                        .font(YuewenFonts.humanistUI(size: 12.5, weight: .bold))
                }
                .buttonStyle(SwissButtonStyle(.cobalt, compact: true))
                .accessibilityIdentifier("dict.review.studyAheadBtn")
            }
        }
    }

    private func fsrsNextDueHintText() -> String {
        guard let nextDue = model.vocabFSRSStates.values.map(\.dueAt).filter({ $0 > Date() }).min() else {
            return "所有词条已排入远期记忆曲线。"
        }
        let mins = max(1, Int((nextDue.timeIntervalSinceNow / 60.0).rounded(.up)))
        if mins < 60 { return "最近一张复习卡将在约 \(mins) 分钟后到期。" }
        let hrs = max(1, Int((nextDue.timeIntervalSinceNow / 3600.0).rounded(.up)))
        if hrs < 24 { return "最近一张复习卡将在约 \(hrs) 小时后到期。" }
        let days = max(1, Int((nextDue.timeIntervalSinceNow / 86400.0).rounded(.up)))
        return "最近一张复习卡将在约 \(days) 天后到期。"
    }
}
