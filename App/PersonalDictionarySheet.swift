import SwiftUI
import UIKit

struct PersonalDictionarySheet: View {
    @Bindable var model: PrototypeWorkspaceModel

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
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.caption)
                    .foregroundStyle(YuewenTheme.Colors.secondaryText)
                TextField("搜索生词、译文或语境例句...", text: $searchText)
                    .font(.callout)
                    .textFieldStyle(.plain)
                if !searchText.isEmpty {
                    Button { searchText = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(10)
            .background(YuewenTheme.Colors.paperSurface, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.7))
            .padding(12)

            Divider().overlay(YuewenTheme.Colors.hairlineBorder)

            if let entry = editingEntry {
                Form {
                    Section("词汇") {
                        Text(entry.wordOrPhrase)
                            .font(.headline)
                            .textSelection(.enabled)
                    }
                    Section("译文与注记") {
                        TextField("译文", text: $editedTranslation)
                        TextField("补充注记（可选）", text: $editedNote, axis: .vertical)
                    }
                    Section {
                        HStack {
                            Button("取消") { editingEntry = nil }
                                .buttonStyle(.bordered)
                            Spacer()
                            Button("保存修改") {
                                var updated = entry
                                updated.translation = editedTranslation
                                updated.note = editedNote.isEmpty ? nil : editedNote
                                model.translationEngine.upsertEntry(updated)
                                editingEntry = nil
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(YuewenTheme.Colors.inkJade)
                        }
                    }
                }
            } else if filteredEntries.isEmpty {
                YuewenEmptyState(
                    icon: "character.book.closed",
                    title: "个人词典暂无条目",
                    subtitle: "选中文本并在悬浮翻译窗点击「词典」，即可将词条连同所在原句长久收录。"
                )
                Spacer(minLength: 0)
            } else {
                List {
                    ForEach(filteredEntries) { entry in
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Text(entry.wordOrPhrase)
                                    .font(.system(size: 16, weight: .bold, design: .serif))
                                    .foregroundStyle(YuewenTheme.Colors.primaryText)
                                    .textSelection(.enabled)
                                Text(entry.translation)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(YuewenTheme.Colors.inkJade)
                                    .textSelection(.enabled)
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
                                    .foregroundStyle(YuewenTheme.Colors.scholarAmber)
                                    .textSelection(.enabled)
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
                .listStyle(.plain)
            }
        }
        .background(YuewenTheme.Colors.elevatedCard)
    }
}
