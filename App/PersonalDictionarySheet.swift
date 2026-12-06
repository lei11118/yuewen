import SwiftUI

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
            Group {
                if filteredEntries.isEmpty {
                    YuewenEmptyState(
                        icon: "character.book.closed",
                        title: "个人词典暂无条目",
                        subtitle: "阅读时选中生词并在译卡点击「词典」，即可将词条连同所在原句长久收藏。"
                    )
                } else {
                    List {
                        ForEach(filteredEntries) { entry in
                            VStack(alignment: .leading, spacing: 5) {
                                HStack {
                                    Text(entry.wordOrPhrase)
                                        .font(.headline)
                                        .foregroundStyle(YuewenTheme.Colors.primaryText)
                                    Text(entry.translation)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(YuewenTheme.Colors.inkJade)
                                    Spacer()
                                    Button {
                                        model.speakSelectionText(entry.wordOrPhrase, languageCode: entry.sourceLanguage)
                                    } label: {
                                        Image(systemName: "speaker.wave.2")
                                            .font(.caption)
                                            .foregroundStyle(YuewenTheme.Colors.inkJade)
                                    }
                                    .buttonStyle(.plain)
                                }

                                if !entry.contextSentence.isEmpty {
                                    Text(entry.contextSentence)
                                        .font(.caption)
                                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                        .lineLimit(2)
                                }

                                if let note = entry.note, !note.isEmpty {
                                    Text(note)
                                        .font(.caption2)
                                        .foregroundStyle(YuewenTheme.Colors.scholarAmber)
                                }
                            }
                            .padding(.vertical, 4)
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
                                .tint(YuewenTheme.Colors.inkJade)
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                    .scrollContentBackground(.hidden)
                }
            }
            .background(YuewenTheme.Colors.deskBackground)
            .searchable(text: $searchText, prompt: "搜索生词、译文或例句")
            .navigationTitle("个人词典（\(model.translationEngine.savedEntries.count)）")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .sheet(item: $editingEntry) { entry in
                NavigationStack {
                    Form {
                        Section("词汇") {
                            Text(entry.wordOrPhrase)
                                .font(.headline)
                        }
                        Section("译文与注记") {
                            TextField("译文", text: $editedTranslation)
                            TextField("补充注记（可选）", text: $editedNote, axis: .vertical)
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
                                updated.translation = editedTranslation
                                updated.note = editedNote.isEmpty ? nil : editedNote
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
