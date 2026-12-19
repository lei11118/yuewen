import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// 跃文词典与多领域离线分库管理面板：
/// - 专业词典库：支持在 7 套开源多领域大词典（通用综合 / 学术留学 / 数理工程 / 计算机AI / 金融经管 / 医学生物 / 法学双语）间一键切换，即时预览 29.8 万+ 词条纯中文译文，并支持导入自定义 CSV/JSON 词表；
/// - 个人生词本：收录用户收藏及修改的专属词条、例句与笔记，支持随时划选再查。
struct PersonalDictionarySheet: View {
    enum DictionaryTab: String, CaseIterable, Identifiable {
        case packs = "packs"
        case saved = "saved"

        var id: String { rawValue }
        var title: String {
            switch self {
            case .packs: return "专业词典库"
            case .saved: return "个人生词本"
            }
        }
    }

    @Bindable var model: PrototypeWorkspaceModel

    @State private var selectedTab: DictionaryTab = .packs
    @State private var searchText: String = ""
    @State private var dictSearchHits: [(word: String, translation: String)] = []
    @State private var dictSearchToken: Int = 0
    @State private var statsEntries: Int = 0
    @State private var statsLemmas: Int = 0
    @State private var statsCustom: Int = 0
    @State private var statsLoaded: Bool = false
    @State private var showingCustomDictImporter = false
    @State private var importFeedback: String?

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
            // 顶部选项卡（专业词典库 / 个人生词本）
            HStack(spacing: 6) {
                ForEach(DictionaryTab.allCases) { tab in
                    let active = (selectedTab == tab)
                    let tabShape = ArchitecturalChamferShape(topLeading: 0, topTrailing: 5, bottomTrailing: 0, bottomLeading: 3)
                    Button {
                        withAnimation(YuewenMotion.snappyTap) {
                            selectedTab = tab
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: tab == .packs ? "books.vertical" : "bookmark.circle")
                                .font(.system(size: 11.5, weight: .semibold))
                            Text(tab == .packs ? tab.title : "\(tab.title) (\(model.translationEngine.savedEntries.count))")
                                .font(YuewenFonts.humanistUI(size: 12, weight: active ? .bold : .medium))
                        }
                        .foregroundStyle(active ? YuewenTheme.Colors.deskBackground : YuewenTheme.Colors.primaryText)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(
                            tabShape
                                .fill(active ? YuewenTheme.Colors.sunflowerGold : YuewenTheme.Colors.botanicalVeil)
                                .overlay(tabShape.strokeBorder(active ? YuewenTheme.Colors.sunflowerGold : YuewenTheme.Colors.hairlineBorder, lineWidth: 0.9))
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("dict.tab.\(tab.rawValue)")
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)

            // 检索输入框
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(YuewenTheme.Colors.primaryText)
                TextField(
                    selectedTab == .packs ? "查词试译（覆盖 29.8 万开源词条，按当前词典库实时出译）..." : "搜索生词、译文或语境例句...",
                    text: $searchText
                )
                .font(.callout)
                .textFieldStyle(.plain)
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
            .padding(9)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color.primary.opacity(0.05))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.9)
            )
            .padding(12)
            .onChange(of: searchText) { _, newValue in
                refreshLiveDictionarySearch(query: newValue)
            }
            .onChange(of: model.activeDictionaryPack) { _, _ in
                refreshLiveDictionarySearch(query: searchText)
            }

            if selectedTab == .packs {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        let chipShape = ArchitecturalChamferShape(topLeading: 0, topTrailing: 5, bottomTrailing: 0, bottomLeading: 3)
                        ForEach(DictionaryPackKind.allCases) { pack in
                            let selected = (model.activeDictionaryPack == pack)
                            Button {
                                withAnimation(YuewenMotion.snappyTap) {
                                    model.setActiveDictionaryPack(pack)
                                }
                            } label: {
                                Text(pack.shortBadge)
                                    .font(YuewenFonts.humanistUI(size: 11.5, weight: selected ? .bold : .medium))
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .foregroundStyle(selected ? YuewenTheme.Colors.deskBackground : YuewenTheme.Colors.primaryText)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(
                                        chipShape
                                            .fill(selected ? YuewenTheme.Colors.sunflowerGold : YuewenTheme.Colors.botanicalVeil.opacity(0.65))
                                            .overlay(
                                                chipShape.strokeBorder(
                                                    selected ? YuewenTheme.Colors.sunflowerGold : YuewenTheme.Colors.hairlineBorder,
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

            SwissRule(weight: 1.0, color: YuewenTheme.Colors.primaryText)

            if selectedTab == .packs {
                dictionaryPacksContent
            } else {
                savedVocabularyContent
            }
        }
        .background(Color.clear)
        .task {
            let service = model.dictionaryService
            let snap = await Task.detached(priority: .utility) {
                service.statsSnapshot()
            }.value
            statsEntries = snap.entries
            statsLemmas = snap.lemmas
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
                let accessed = url.startAccessingSecurityScopedResource()
                defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                if let data = try? Data(contentsOf: url) {
                    do {
                        let count = try model.dictionaryService.importCustomGlossary(data: data)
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

    @ViewBuilder
    private var dictionaryPacksContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("当前「\(model.activeDictionaryPack.title)」即时查词结果")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(YuewenTheme.Colors.swissCobalt)
                            Spacer()
                            Text("\(dictSearchHits.count) 条")
                                .font(.caption2.monospaced())
                                .foregroundStyle(YuewenTheme.Colors.secondaryText)
                        }

                        if dictSearchHits.isEmpty {
                            Text("暂未命中该词条；可尝试切换「通用综合大词典」或导入自定义 CSV/JSON 词表。")
                                .font(.caption)
                                .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                .padding(.vertical, 4)
                        } else {
                            ForEach(dictSearchHits, id: \.word) { item in
                                HStack(alignment: .firstTextBaseline, spacing: 10) {
                                    Text(item.word)
                                        .font(.system(size: 14.5, weight: .bold))
                                        .foregroundStyle(YuewenTheme.Colors.primaryText)
                                    Text(item.translation)
                                        .font(.system(size: 13.5))
                                        .foregroundStyle(YuewenTheme.Colors.swissCobalt)
                                    Spacer()
                                    Button {
                                        model.speakSelectionText(item.word, languageCode: "en")
                                    } label: {
                                        Image(systemName: "speaker.wave.2")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                            .frame(width: 28, height: 28)
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.vertical, 4)
                                Divider().opacity(0.35)
                            }
                        }
                    }
                    SwissRule()
                }

                // 词典总览与导入自定义词典按钮
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 2) {
                        if statsLoaded {
                            Text("已内置开源多领域词库：\(statsEntries.formatted()) 词条 · \(statsLemmas.formatted()) 词形")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(YuewenTheme.Colors.primaryText)
                        } else {
                            Text("正在后台预载多领域开源词库…")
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
                        Label("导入词典", systemImage: "square.and.arrow.down")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(SwissButtonStyle(.cobalt, compact: true))
                    .accessibilityIdentifier("dict.importCustomBtn")
                }

                if let importFeedback {
                    HStack {
                        Text(importFeedback)
                            .font(.caption)
                            .foregroundStyle(YuewenTheme.Colors.sunflowerGold)
                        Spacer()
                        if statsCustom > 0 {
                            Button("清空自备词表") {
                                model.dictionaryService.clearCustomGlossary()
                                statsCustom = 0
                                model.notifyDictionaryLibraryMutated()
                                self.importFeedback = "已恢复纯净内置词典库"
                            }
                            .font(.caption2.weight(.semibold))
                        }
                    }
                }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 8)], spacing: 8) {
                    ForEach(DictionaryPackKind.allCases) { pack in
                        let selected = (model.activeDictionaryPack == pack)
                        let shape = ArchitecturalChamferShape(topLeading: 0, topTrailing: 6, bottomTrailing: 0, bottomLeading: 4)
                        Button {
                            withAnimation(YuewenMotion.snappyTap) {
                                model.setActiveDictionaryPack(pack)
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(pack.title)
                                        .font(YuewenFonts.displaySerif(size: 13.5, bold: true))
                                        .foregroundStyle(selected ? YuewenTheme.Colors.sunflowerGold : YuewenTheme.Colors.primaryText)
                                    Spacer()
                                    if selected {
                                        Image(systemName: "checkmark.seal.fill")
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(YuewenTheme.Colors.sunflowerGold)
                                    }
                                }
                                Text(pack.subtitle)
                                    .font(.caption2)
                                    .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                            }
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                shape
                                    .fill(selected ? YuewenTheme.Colors.botanicalVeil : YuewenTheme.Colors.botanicalVeil.opacity(0.45))
                                    .overlay(
                                        shape.strokeBorder(
                                            selected ? YuewenTheme.Colors.sunflowerGold : YuewenTheme.Colors.hairlineBorder,
                                            lineWidth: selected ? 1.5 : 0.85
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

    @ViewBuilder
    private var savedVocabularyContent: some View {
        if let entry = editingEntry {
            Form {
                Section("词汇") {
                    Text(entry.wordOrPhrase)
                        .font(.headline.weight(.black))
                        .textSelection(.enabled)
                }
                Section("译文与注记") {
                    TextField("译文", text: $editedTranslation)
                    TextField("补充注记（可选）", text: $editedNote, axis: .vertical)
                }
                Section {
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
        } else if filteredEntries.isEmpty {
            YuewenEmptyState(
                icon: "character.book.closed",
                title: "个人生词本暂无条目",
                subtitle: "选中文本并在详释窗点击「收入个人词典」，即可将词条与上下文长久收藏。"
            )
            Spacer(minLength: 0)
        } else {
            List {
                ForEach(filteredEntries) { entry in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(entry.wordOrPhrase)
                                .font(.system(size: 16, weight: .black))
                                .foregroundStyle(YuewenTheme.Colors.primaryText)
                                .textSelection(.enabled)
                            Text(TranslationSanitizer.pureTranslation(entry.translation, maxSegments: 4))
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(YuewenTheme.Colors.swissRed)
                                .textSelection(.enabled)
                            Spacer()
                            Button {
                                model.speakSelectionText(entry.wordOrPhrase, languageCode: entry.sourceLanguage)
                            } label: {
                                Image(systemName: "speaker.wave.2")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(YuewenTheme.Colors.primaryText)
                                    .frame(width: 34, height: 34)
                                    .background(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(Color.primary.opacity(0.05))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.85)
                                    )
                            }
                            .buttonStyle(.plain)
                        }

                        if !entry.contextSentence.isEmpty {
                            SelectableEditorialTextView(
                                text: entry.contextSentence,
                                font: .preferredFont(forTextStyle: .caption1),
                                textColor: UIColor(YuewenTheme.Colors.secondaryText),
                                lineSpacing: 3,
                                onTranslateSelection: { snippet, ctx in
                                    model.selectCustomTextSnippet(snippet, context: ctx)
                                },
                                onSpeakSelection: { txt in model.speakSelectionText(txt) }
                            )
                        }

                        if let note = entry.note, !note.isEmpty {
                            Text(note)
                                .font(.caption2)
                                .foregroundStyle(YuewenTheme.Colors.swissCobalt)
                                .textSelection(.enabled)
                        }
                    }
                    .padding(.vertical, 5)
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            model.translationEngine.deleteEntry(id: entry.id)
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                        Button("编辑") {
                            editingEntry = entry
                            editedTranslation = entry.translation
                            editedNote = entry.note ?? ""
                        }
                        .tint(YuewenTheme.Colors.primaryText)
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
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
            let hits = await Task.detached(priority: .userInitiated) {
                service.searchEntries(keyword: q, pack: pack, limit: 40)
            }.value
            guard token == dictSearchToken else { return }
            dictSearchHits = hits
        }
    }
}
