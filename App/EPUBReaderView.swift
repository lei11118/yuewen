import SwiftUI

/// 原生 EPUB 章节阅读视图（§8.1 / §8.5）：
/// - 纯净书刊排版流 + 可调节字号与字体风格，杜绝全文词元药丸按钮噪声；
/// - 轻点段落即可按需唤出该段速查条或整段语境翻译，不干扰连续专注阅读。
public struct EPUBReaderView: View {
    @Bindable var model: PrototypeWorkspaceModel
    @State private var showTOCSidebar: Bool = true
    @State private var showTOCPopover: Bool = false
    @State private var selectedParagraphIndex: Int?
    @State private var searchQuery: String = ""

    public init(model: PrototypeWorkspaceModel) {
        self.model = model
    }

    public var body: some View {
        GeometryReader { geo in
            let isWide = geo.size.width >= 820
            if let book = model.currentEPUBBook {
                let chapters = book.chapters
                let safeIdx = max(0, min(model.activePageIndex, max(0, chapters.count - 1)))
                let currentChapter = chapters.indices.contains(safeIdx) ? chapters[safeIdx] : nil

                HStack(spacing: 0) {
                    if isWide && showTOCSidebar {
                        chapterDirectoryList(chapters: chapters, currentIndex: safeIdx, dismissOnPick: false)
                            .frame(width: 224)
                            .background(YuewenTheme.Colors.paperSurface)
                        Divider().overlay(YuewenTheme.Colors.hairlineBorder)
                    }

                    VStack(spacing: 0) {
                        epubReaderControlBar(
                            book: book,
                            chapterCount: chapters.count,
                            currentIndex: safeIdx,
                            isWide: isWide,
                            chapters: chapters
                        )

                        Divider().overlay(YuewenTheme.Colors.hairlineBorder)

                        ScrollView {
                            VStack(alignment: .leading, spacing: 20) {
                                if let ch = currentChapter {
                                    VStack(alignment: .leading, spacing: 6) {
                                        Text(book.title)
                                            .font(.caption.weight(.medium))
                                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                        Text(ch.title)
                                            .font(.system(size: 24, weight: .bold, design: model.epubUseSerifFont ? .serif : .default))
                                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                                    }
                                    .padding(.bottom, 6)

                                    let bodyParagraphs = Array(ch.paragraphs.drop(while: {
                                        $0.trimmingCharacters(in: .whitespacesAndNewlines) == ch.title.trimmingCharacters(in: .whitespacesAndNewlines)
                                    }))
                                    ForEach(Array(bodyParagraphs.enumerated()), id: \.offset) { pIdx, para in
                                        let isFocused = selectedParagraphIndex == pIdx
                                        VStack(alignment: .leading, spacing: 10) {
                                            Text(para)
                                                .font(
                                                    .system(
                                                        size: model.epubFontSize,
                                                        weight: .regular,
                                                        design: model.epubUseSerifFont ? .serif : .default
                                                    )
                                                )
                                                .lineSpacing(8)
                                                .foregroundStyle(YuewenTheme.Colors.primaryText)
                                                .textSelection(.enabled)
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                                .padding(.leading, isFocused ? 12 : 0)
                                                .overlay(alignment: .leading) {
                                                    if isFocused {
                                                        RoundedRectangle(cornerRadius: 2)
                                                            .fill(YuewenTheme.Colors.inkJade)
                                                            .frame(width: 3)
                                                    }
                                                }
                                                .contentShape(Rectangle())
                                                .onTapGesture {
                                                    withAnimation(.easeInOut(duration: 0.16)) {
                                                        selectedParagraphIndex = (selectedParagraphIndex == pIdx) ? nil : pIdx
                                                    }
                                                }

                                            // 仅针对当前轻点选中的单一段落按需展现速查条，未点选段落保持纯净书页排版
                                            if isFocused {
                                                focusedParagraphToolbar(paragraph: para, chapterIndex: ch.index)
                                                    .transition(.opacity.combined(with: .move(edge: .top)))
                                            }
                                        }
                                    }

                                    Divider()
                                        .padding(.top, 12)

                                    HStack {
                                        Button {
                                            selectedParagraphIndex = nil
                                            model.updateEPUBChapterLayer(chapterIndex: max(0, safeIdx - 1))
                                        } label: {
                                            Label("上一章", systemImage: "chevron.left")
                                        }
                                        .disabled(safeIdx == 0)
                                        .buttonStyle(.bordered)
                                        .accessibilityIdentifier("epub.prevChapter")

                                        Spacer()

                                        Text("第 \(safeIdx + 1) / \(chapters.count) 章")
                                            .font(.caption.monospacedDigit())
                                            .foregroundStyle(YuewenTheme.Colors.secondaryText)

                                        Spacer()

                                        Button {
                                            selectedParagraphIndex = nil
                                            model.updateEPUBChapterLayer(chapterIndex: min(chapters.count - 1, safeIdx + 1))
                                        } label: {
                                            Label("下一章", systemImage: "chevron.right")
                                        }
                                        .disabled(safeIdx >= chapters.count - 1)
                                        .buttonStyle(.borderedProminent)
                                        .tint(YuewenTheme.Colors.inkJade)
                                        .accessibilityIdentifier("epub.nextChapter")
                                    }
                                    .padding(.top, 4)
                                }
                            }
                            .padding(.horizontal, isWide ? 44 : 24)
                            .padding(.vertical, 34)
                            .frame(maxWidth: 680, alignment: .leading)
                            .background(YuewenTheme.Colors.elevatedCard, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.75)
                            )
                            .shadow(color: Color.black.opacity(0.045), radius: 14, y: 4)
                            .padding(.horizontal, isWide ? 28 : 12)
                            .padding(.vertical, 22)
                            .frame(maxWidth: .infinity)
                        }
                        .background(YuewenTheme.Colors.deskBackground)
                    }
                }
            } else {
                ContentUnavailableView(
                    "未加载 EPUB 文档",
                    systemImage: "book.closed",
                    description: Text("请从文库打开或通过顶栏导入 EPUB 书籍。")
                )
            }
        }
    }

    private func epubReaderControlBar(
        book: EPUBBookContent,
        chapterCount: Int,
        currentIndex: Int,
        isWide: Bool,
        chapters: [EPUBChapter]
    ) -> some View {
        HStack(spacing: 10) {
            if isWide {
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) { showTOCSidebar.toggle() }
                } label: {
                    Label("目录", systemImage: "list.bullet.indent")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityIdentifier("epub.tocToggle")
            } else {
                Button {
                    showTOCPopover.toggle()
                } label: {
                    Label("目录", systemImage: "list.bullet.indent")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .popover(isPresented: $showTOCPopover) {
                    chapterDirectoryList(chapters: chapters, currentIndex: currentIndex, dismissOnPick: true)
                        .frame(width: 260, height: 320)
                }
                .accessibilityIdentifier("epub.tocToggle")
            }

            Text(book.author)
                .font(.caption)
                .foregroundStyle(YuewenTheme.Colors.secondaryText)
                .lineLimit(1)

            Spacer()

            HStack(spacing: 4) {
                Button("A-") {
                    model.epubFontSize = max(13, model.epubFontSize - 1.5)
                }
                .font(.caption.weight(.semibold))
                .frame(width: 28, height: 26)
                .background(YuewenTheme.Colors.paperSurface, in: Capsule())

                Button("A+") {
                    model.epubFontSize = min(26, model.epubFontSize + 1.5)
                }
                .font(.caption.weight(.semibold))
                .frame(width: 28, height: 26)
                .background(YuewenTheme.Colors.paperSurface, in: Capsule())

                Button(model.epubUseSerifFont ? "宋体" : "无衬线") {
                    model.epubUseSerifFont.toggle()
                }
                .font(.caption.weight(.medium))
                .padding(.horizontal, 8)
                .frame(height: 26)
                .background(YuewenTheme.Colors.paperSurface, in: Capsule())
            }
            .buttonStyle(.plain)
            .foregroundStyle(YuewenTheme.Colors.primaryText)

            YuewenBadge("\(currentIndex + 1)/\(max(1, chapterCount)) 章", tint: YuewenTheme.Colors.inkJade)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(YuewenTheme.Colors.paperSurface.opacity(0.9))
    }

    private func chapterDirectoryList(chapters: [EPUBChapter], currentIndex: Int, dismissOnPick: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("章节目录")
                .font(.caption.weight(.semibold))
                .foregroundStyle(YuewenTheme.Colors.secondaryText)
                .padding(.horizontal, 12)
                .padding(.top, 12)

            List(chapters) { ch in
                let selected = ch.index == currentIndex
                Button {
                    selectedParagraphIndex = nil
                    model.updateEPUBChapterLayer(chapterIndex: ch.index)
                    if dismissOnPick { showTOCPopover = false }
                } label: {
                    Text(ch.title)
                        .font(.caption.weight(selected ? .semibold : .regular))
                        .foregroundStyle(selected ? YuewenTheme.Colors.inkJade : YuewenTheme.Colors.primaryText)
                }
                .listRowBackground(selected ? YuewenTheme.Colors.inkJade.opacity(0.10) : Color.clear)
            }
            .listStyle(.plain)
        }
    }

    private func focusedParagraphToolbar(paragraph: String, chapterIndex: Int) -> some View {
        let words = extractLookupTokens(from: paragraph)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Button {
                    model.selectWordInEPUB(
                        word: String(paragraph.prefix(64)),
                        contextSentence: paragraph,
                        chapterIndex: chapterIndex
                    )
                } label: {
                    Label("整段语境翻译", systemImage: "text.bubble")
                        .font(.caption2.weight(.semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(YuewenTheme.Colors.inkJade)
                .controlSize(.mini)

                if !words.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 5) {
                            ForEach(words, id: \.self) { token in
                                Button(token) {
                                    model.selectWordInEPUB(
                                        word: token,
                                        contextSentence: paragraph,
                                        chapterIndex: chapterIndex
                                    )
                                }
                                .font(.caption2)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(YuewenTheme.Colors.paperSurface, in: Capsule())
                                .overlay(Capsule().strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.6))
                                .foregroundStyle(YuewenTheme.Colors.primaryText)
                            }
                        }
                    }
                }
            }
        }
        .padding(8)
        .background(YuewenTheme.Colors.railSurface, in: RoundedRectangle(cornerRadius: 10))
    }

    private func extractLookupTokens(from text: String) -> [String] {
        var seen: Set<String> = []
        var result: [String] = []
        for raw in text.split(whereSeparator: { !$0.isLetter && $0 != "-" }) {
            let word = String(raw)
            let key = word.lowercased()
            guard word.count >= 3, !seen.contains(key) else { continue }
            seen.insert(key)
            result.append(word)
            if result.count >= 10 { break }
        }
        return result
    }
}
