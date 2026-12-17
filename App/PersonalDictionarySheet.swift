import SwiftUI
import UIKit

/// 个人词典浮窗（0pt 瑞士国际排版列表 + 可自由划选例句再查）。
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
                    .font(.caption.weight(.bold))
                    .foregroundStyle(YuewenTheme.Colors.primaryText)
                TextField("搜索生词、译文或语境例句...", text: $searchText)
                    .font(.callout)
                    .textFieldStyle(.plain)
                if !searchText.isEmpty {
                    Button { searchText = "" } label: {
                        Image(systemName: "xmark")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.primary.opacity(0.05))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.9)
            )
            .padding(12)

            SwissRule(weight: 1.0, color: YuewenTheme.Colors.primaryText)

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
                                updated.translation = editedTranslation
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
                    title: "个人词典暂无条目",
                    subtitle: "选中文本并在悬浮翻译窗点击「词典」，即可将词条连同所在原句长久收录。"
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
                                Text(entry.translation)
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
        .background(Color.clear)
    }
}
