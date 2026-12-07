import SwiftUI
import UIKit

/// 原生瑞士出版网格 EPUB 章节阅读视图（§8.1 / §8.5）：
/// - 全正文由原生 `SelectableEditorialTextView` 渲染，拖拽选词即时联动悬浮译注、智库建卡、记忆制卡与发音；
/// - 0pt 锐角高对比版心 + 2pt 瑞士分割线 + 极简无阴影微操作带。
public struct EPUBReaderView: View {
    @Bindable var model: PrototypeWorkspaceModel
    @State private var showTOCSidebar: Bool = true
    @State private var showTOCFloatingWindow: Bool = false
    @State private var liveSnippet: String = ""
    @State private var liveContext: String = ""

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

                ZStack {
                    HStack(spacing: 0) {
                        if isWide && showTOCSidebar {
                            chapterDirectoryList(chapters: chapters, currentIndex: safeIdx, dismissOnPick: false)
                                .frame(width: 236)
                                .background(YuewenTheme.Colors.paperSurface)
                            SwissRule(axis: .vertical, weight: 1, color: YuewenTheme.Colors.primaryText)
                        }

                        VStack(spacing: 0) {
                            epubReaderControlBar(
                                book: book,
                                chapterCount: chapters.count,
                                currentIndex: safeIdx,
                                isWide: isWide
                            )

                            SwissRule(weight: 1, color: YuewenTheme.Colors.primaryText)

                            ZStack(alignment: .bottom) {
                                ScrollView {
                                    VStack(alignment: .leading, spacing: 22) {
                                        if let ch = currentChapter {
                                            VStack(alignment: .leading, spacing: 8) {
                                                HStack {
                                                    Text(book.title.uppercased())
                                                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                                        .tracking(1.1)
                                                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                                    Spacer()
                                                    Text(String(format: "CH %02d", safeIdx + 1))
                                                        .font(.system(size: 11, weight: .black, design: .monospaced))
                                                        .foregroundStyle(YuewenTheme.Colors.swissRed)
                                                }
                                                Text(ch.title)
                                                    .font(.system(size: 28, weight: .black, design: model.epubUseSerifFont ? .serif : .default))
                                                    .foregroundStyle(YuewenTheme.Colors.primaryText)
                                                SwissRule(weight: 2.0, color: YuewenTheme.Colors.primaryText)
                                                    .padding(.top, 2)
                                            }
                                            .padding(.bottom, 4)

                                            let bodyParagraphs = Array(ch.paragraphs.drop(while: {
                                                $0.trimmingCharacters(in: .whitespacesAndNewlines) == ch.title.trimmingCharacters(in: .whitespacesAndNewlines)
                                            }))

                                            ForEach(Array(bodyParagraphs.enumerated()), id: \.offset) { _, para in
                                                let uiFont = model.epubUseSerifFont
                                                    ? (UIFont(descriptor: UIFont.preferredFont(forTextStyle: .body).fontDescriptor.withDesign(.serif) ?? UIFont.preferredFont(forTextStyle: .body).fontDescriptor, size: model.epubFontSize))
                                                    : UIFont.systemFont(ofSize: model.epubFontSize)

                                                SelectableEditorialTextView(
                                                    text: para,
                                                    font: uiFont,
                                                    textColor: UIColor(YuewenTheme.Colors.primaryText),
                                                    lineSpacing: 8.5,
                                                    onTranslateSelection: { snippet, fullCtx in
                                                        model.selectCustomTextSnippet(snippet, context: fullCtx, pageIndex: ch.index)
                                                    },
                                                    onSpeakSelection: { txt in
                                                        model.speakSelectionText(txt)
                                                    },
                                                    onEditSelection: { snippet, fullCtx in
                                                        model.selectCustomTextSnippet(snippet, context: fullCtx, pageIndex: ch.index)
                                                        model.beginEditingCurrentSelection()
                                                    },
                                                    onQuerySelection: { snippet in
                                                        model.selectCustomTextSnippet(snippet, context: para, pageIndex: ch.index)
                                                        model.queryCurrentSelection()
                                                    },
                                                    onSelectionChanged: { snippet, fullCtx in
                                                        liveSnippet = snippet
                                                        if !snippet.isEmpty {
                                                            liveContext = fullCtx
                                                        }
                                                    }
                                                )
                                            }

                                            if let firstPara = bodyParagraphs.first, !extractLookupTokens(from: firstPara).isEmpty {
                                                VStack(alignment: .leading, spacing: 8) {
                                                    Text("KEY VOCABULARY · 本章关键词汇速览")
                                                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                                    ScrollView(.horizontal, showsIndicators: false) {
                                                        HStack(spacing: 6) {
                                                            ForEach(extractLookupTokens(from: firstPara), id: \.self) { token in
                                                                Button(token) {
                                                                    model.selectWordInEPUB(
                                                                        word: token,
                                                                        contextSentence: firstPara,
                                                                        chapterIndex: ch.index
                                                                    )
                                                                }
                                                                .buttonStyle(SwissButtonStyle(.outline, compact: true))
                                                            }
                                                        }
                                                    }
                                                }
                                                .padding(.top, 6)
                                            }

                                            SwissRule(weight: 1.5, color: YuewenTheme.Colors.primaryText)
                                                .padding(.top, 10)

                                            HStack {
                                                Button {
                                                    liveSnippet = ""
                                                    model.updateEPUBChapterLayer(chapterIndex: max(0, safeIdx - 1))
                                                } label: {
                                                    Label("上一章", systemImage: "chevron.left")
                                                }
                                                .disabled(safeIdx == 0)
                                                .buttonStyle(SwissButtonStyle(.outline))
                                                .accessibilityIdentifier("epub.prevChapter")

                                                Spacer()

                                                Text(String(format: "CH %02d / %02d", safeIdx + 1, chapters.count))
                                                    .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                                                    .foregroundStyle(YuewenTheme.Colors.secondaryText)

                                                Spacer()

                                                Button {
                                                    liveSnippet = ""
                                                    model.updateEPUBChapterLayer(chapterIndex: min(chapters.count - 1, safeIdx + 1))
                                                } label: {
                                                    Label("下一章", systemImage: "chevron.right")
                                                }
                                                .disabled(safeIdx >= chapters.count - 1)
                                                .buttonStyle(SwissButtonStyle(.primary))
                                                .accessibilityIdentifier("epub.nextChapter")
                                            }
                                            .padding(.top, 4)
                                        }
                                    }
                                    .padding(.horizontal, isWide ? 48 : 24)
                                    .padding(.vertical, 36)
                                    .frame(maxWidth: 700, alignment: .leading)
                                    .background(YuewenTheme.Colors.elevatedCard)
                                    .overlay(
                                        Rectangle()
                                            .strokeBorder(YuewenTheme.Colors.primaryText, lineWidth: 1.0)
                                    )
                                    .padding(.horizontal, isWide ? 28 : 12)
                                    .padding(.vertical, 24)
                                    .frame(maxWidth: .infinity)
                                }
                                .background(YuewenTheme.Colors.deskBackground)

                                // 正文拖选即时动作条（0pt 锐角瑞士工具带）
                                if !liveSnippet.isEmpty {
                                    HStack(spacing: 8) {
                                        Rectangle()
                                            .fill(YuewenTheme.Colors.swissRed)
                                            .frame(width: 6, height: 6)
                                        Text("「\(String(liveSnippet.prefix(22)))\(liveSnippet.count > 22 ? "…" : "")」")
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                                            .lineLimit(1)

                                        Button("复制") {
                                            UIPasteboard.general.string = liveSnippet
                                        }
                                        .buttonStyle(SwissButtonStyle(.outline, compact: true))

                                        Button("翻译") {
                                            model.selectCustomTextSnippet(liveSnippet, context: liveContext, pageIndex: safeIdx)
                                            model.openDetailTranslationForSelection()
                                        }
                                        .buttonStyle(SwissButtonStyle(.signal, compact: true))

                                        Button("编辑") {
                                            model.selectCustomTextSnippet(liveSnippet, context: liveContext, pageIndex: safeIdx)
                                            model.beginEditingCurrentSelection()
                                        }
                                        .buttonStyle(SwissButtonStyle(.outline, compact: true))

                                        Button("查询") {
                                            model.selectCustomTextSnippet(liveSnippet, context: liveContext, pageIndex: safeIdx)
                                            model.queryCurrentSelection()
                                        }
                                        .buttonStyle(SwissButtonStyle(.outline, compact: true))

                                        Button("共享") {
                                            model.selectCustomTextSnippet(liveSnippet, context: liveContext, pageIndex: safeIdx)
                                            model.shareCurrentSelection()
                                        }
                                        .buttonStyle(SwissButtonStyle(.outline, compact: true))
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(YuewenTheme.frostedBarBackground())
                                    .padding(.bottom, 16)
                                    .transition(.move(edge: .bottom).combined(with: .opacity))
                                }
                            }
                        }
                    }

                    if !isWide && showTOCFloatingWindow {
                        ResizableFloatingWindow(
                            windowID: "epubTOC",
                            title: "章节目录",
                            minSize: CGSize(width: 240, height: 220),
                            defaultSize: CGSize(width: 280, height: 360),
                            initialNormalizedOrigin: CGPoint(x: 0.35, y: 0.42),
                            allowsBackgroundInteraction: false,
                            onClose: { showTOCFloatingWindow = false }
                        ) {
                            chapterDirectoryList(chapters: chapters, currentIndex: safeIdx, dismissOnPick: true)
                        }
                        .zIndex(30)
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
        isWide: Bool
    ) -> some View {
        HStack(spacing: 10) {
            Button {
                withAnimation(.easeInOut(duration: 0.14)) {
                    if isWide {
                        showTOCSidebar.toggle()
                    } else {
                        showTOCFloatingWindow.toggle()
                    }
                }
            } label: {
                Label("目录", systemImage: "list.bullet.indent")
            }
            .buttonStyle(SwissButtonStyle(.outline, compact: true))
            .accessibilityIdentifier("epub.tocToggle")

            Text(book.author.uppercased())
                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                .foregroundStyle(YuewenTheme.Colors.secondaryText)
                .lineLimit(1)

            Spacer()

            HStack(spacing: 0) {
                Button("A-") {
                    model.epubFontSize = max(13, model.epubFontSize - 1.5)
                }
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .frame(width: 30, height: 26)
                .background(YuewenTheme.Colors.paperSurface)

                Rectangle().fill(YuewenTheme.Colors.primaryText).frame(width: 1, height: 26)

                Button("A+") {
                    model.epubFontSize = min(26, model.epubFontSize + 1.5)
                }
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .frame(width: 30, height: 26)
                .background(YuewenTheme.Colors.paperSurface)

                Rectangle().fill(YuewenTheme.Colors.primaryText).frame(width: 1, height: 26)

                Button(model.epubUseSerifFont ? "宋体" : "无衬线") {
                    model.epubUseSerifFont.toggle()
                }
                .font(.system(size: 11, weight: .bold))
                .padding(.horizontal, 10)
                .frame(height: 26)
                .background(YuewenTheme.Colors.deskBackground)
            }
            .buttonStyle(.plain)
            .foregroundStyle(YuewenTheme.Colors.primaryText)
            .overlay(Rectangle().strokeBorder(YuewenTheme.Colors.primaryText, lineWidth: 1))

            YuewenBadge("\(currentIndex + 1)/\(max(1, chapterCount)) 章", tint: YuewenTheme.Colors.swissRed, filled: true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(YuewenTheme.Colors.paperSurface)
    }

    private func chapterDirectoryList(chapters: [EPUBChapter], currentIndex: Int, dismissOnPick: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("CONTENTS · 书目章回")
                .font(.system(size: 10.5, weight: .black, design: .monospaced))
                .foregroundStyle(YuewenTheme.Colors.secondaryText)
                .padding(.horizontal, 14)
                .padding(.top, 12)

            List(chapters) { ch in
                let selected = ch.index == currentIndex
                Button {
                    liveSnippet = ""
                    model.updateEPUBChapterLayer(chapterIndex: ch.index)
                    if dismissOnPick { showTOCFloatingWindow = false }
                } label: {
                    HStack(spacing: 8) {
                        Rectangle()
                            .fill(selected ? YuewenTheme.Colors.swissRed : Color.clear)
                            .frame(width: 3, height: 18)
                        Text(ch.title)
                            .font(.caption.weight(selected ? .bold : .regular))
                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                    }
                }
                .listRowBackground(selected ? YuewenTheme.Colors.deskBackground : Color.clear)
            }
            .listStyle(.plain)
        }
    }

    private func extractLookupTokens(from text: String) -> [String] {
        var seen: Set<String> = []
        var result: [String] = []
        for raw in text.split(whereSeparator: { !$0.isLetter && $0 != "-" }) {
            let word = String(raw)
            let key = word.lowercased()
            guard word.count >= 4, !seen.contains(key) else { continue }
            seen.insert(key)
            result.append(word)
            if result.count >= 8 { break }
        }
        return result
    }
}
