import SwiftUI

/// 个人词典与术语查看编辑页（第 9.10 节）：
/// 数据持久化保存于独立 SQLite 表，不受临时翻译缓存清理影响；支持搜索、发音、备注编辑与删除。
struct PersonalDictionarySheet: View {
    @Bindable var model: PrototypeWorkspaceModel
    @Environment(\.dismiss) private var dismiss

    @State private var searchText: String = ""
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
        NavigationStack {
            List {
                if filteredEntries.isEmpty {
                    ContentUnavailableView(
                        "个人词典暂无匹配词条",
                        systemImage: "book.closed",
                        description: Text("在阅读界面选中词句并点击「保存词典」，即可连同原文例句与语境长期保存。")
                    )
                } else {
                    ForEach(filteredEntries) { entry in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(entry.wordOrPhrase)
                                    .font(.headline)
                                Text("→ \(entry.translation)")
                                    .font(.headline)
                                    .foregroundStyle(Color.accentColor)
                                Spacer()
                                Button {
                                    model.speakSelectionText(entry.wordOrPhrase, languageCode: entry.sourceLanguage)
                                } label: {
                                    Image(systemName: "speaker.wave.2.fill")
                                }
                                .buttonStyle(.borderless)
                            }

                            if !entry.contextSentence.isEmpty {
                                Text(entry.contextSentence)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(3)
                            }

                            if let note = entry.note, !note.isEmpty {
                                Text("个人笔记：\(note)")
                                    .font(.caption)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
                            }

                            HStack {
                                Text("\(entry.sourceLanguage) → \(entry.targetLanguage) · 第 \(entry.pageIndex + 1) 页")
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                                Spacer()
                                Button("编辑译文/笔记") {
                                    editingEntry = entry
                                    editedTranslation = entry.translation
                                    editedNote = entry.note ?? ""
                                }
                                .font(.caption)
                            }
                        }
                        .padding(.vertical, 4)
                        .swipeActions(edge: .trailing) {
                            Button("删除", role: .destructive) {
                                model.translationEngine.deleteEntry(id: entry.id)
                            }
                        }
                    }
                }
            }
            .searchable(text: $searchText, prompt: "搜索单词、译义或例句")
            .navigationTitle("个人词典（\(model.translationEngine.savedEntries.count)）")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("关闭") { dismiss() }
                }
            }
            .sheet(item: $editingEntry) { entry in
                NavigationStack {
                    Form {
                        Section("词汇与原句") {
                            Text(entry.wordOrPhrase).font(.headline)
                            Text(entry.contextSentence).font(.caption).foregroundStyle(.secondary)
                        }
                        Section("自定义译文与理解笔记（第 9.10 节）") {
                            TextField("主译义", text: $editedTranslation)
                            TextField("笔记 / 语境备注", text: $editedNote, axis: .vertical)
                        }
                    }
                    .navigationTitle("编辑词条")
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("取消") { editingEntry = nil }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("保存") {
                                var updated = entry
                                updated.translation = editedTranslation.trimmingCharacters(in: .whitespacesAndNewlines)
                                let trimmedNote = editedNote.trimmingCharacters(in: .whitespacesAndNewlines)
                                updated.note = trimmedNote.isEmpty ? nil : trimmedNote
                                model.translationEngine.upsertEntry(updated)
                                editingEntry = nil
                            }
                        }
                    }
                }
            }
        }
    }
}
