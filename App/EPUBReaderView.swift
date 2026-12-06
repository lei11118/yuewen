import SwiftUI
import UIKit

/// 原生出版级 EPUB 章节版心阅读视图（§8.1 / §8.5）：
/// - 采用系统原生可自由拖拽划选的正文渲染（`SelectableEditorialTextView`），滑选任意字符/短语/长句均可直接调用「跃文翻译 / 朗读 / 加入智库 / 制记忆卡 / 复制」；
/// - 典籍双线刊头 + 衬线排版 + 底部悬浮章内划词快捷条，目录支持常驻边栏或自由拖拽缩放浮窗。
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
                            Rectangle()
                                .fill(YuewenTheme.Colors.hairlineBorder)
                                .frame(width: 1)
                        }

                        VStack(spacing: 0) {
                            epubReaderControlBar(
                                book: book,
                                chapterCount: chapters.count,
                                currentIndex: safeIdx,
                                isWide: isWide
                            )

                            Divider().overlay(YuewenTheme.Colors.hairlineBorder)

                            ZStack(alignment: .bottom) {
                                ScrollView {
                                    VStack(alignment: .leading, spacing: 22) {
                                        if let ch = currentChapter {
                                            VStack(alignment: .leading, spacing: 8) {
                                                HStack {
                                                    Text(book.title.uppercased())
                                                        .font(.system(size: 10.5, weight: .semibold, design: .serif))
                                                        .tracking(1.1)
                                                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                                    Spacer()
                                                    Text("第 \(safeIdx + 1) 章")
                                                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                                        .foregroundStyle(YuewenTheme.Colors.inkJade)
                                                }
                                                Text(ch.title)
                                                    .font(.system(size: 26, weight: .bold, design: model.epubUseSerifFont ? .serif : .default))
                                                    .foregroundStyle(YuewenTheme.Colors.primaryText)
                                                YuewenDoubleHairline()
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
                                                    onSaveToKnowledge: { snippet, fullCtx in
                                                        model.selectCustomTextSnippet(snippet, context: fullCtx, pageIndex: ch.index)
                                                        _ = model.captureSelectionAsKnowledgeNode()
                                                    },
                                                    onSaveToMemory: { snippet, fullCtx in
                                                        model.selectCustomTextSnippet(snippet, context: fullCtx, pageIndex: ch.index)
                                                        _ = model.createMemoryCardFromSelection()
                                                    },
                                                    onSelectionChanged: { snippet, fullCtx in
                                                        liveSnippet = snippet
                                                        if !snippet.isEmpty {
                                                            liveContext = fullCtx
                                                        }
                                                    }
                                                )
                                            }

                                            // 段落末速查示范词卡（仅在无主动文本拖选时提供零阻力一点查词，避免干扰拖拽）
                                            if let firstPara = bodyParagraphs.first, !extractLookupTokens(from: firstPara).isEmpty {
                                                VStack(alignment: .leading, spacing: 8) {
                                                    Text("本章重点词汇速览")
                                                        .font(.system(size: 11, weight: .semibold, design: .serif))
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
                                                                .font(.caption.weight(.medium))
                                                                .padding(.horizontal, 10)
                                                                .padding(.vertical, 5)
                                                                .background(YuewenTheme.Colors.paperSurface, in: Capsule())
                                                                .overlay(Capsule().strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.7))
                                                                .foregroundStyle(YuewenTheme.Colors.primaryText)
                                                            }
                                                        }
                                                    }
                                                }
                                                .padding(.top, 6)
                                            }

                                            YuewenDoubleHairline()
                                                .padding(.top, 10)

                                            HStack {
                                                Button {
                                                    liveSnippet = ""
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
                                                    liveSnippet = ""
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
                                    .padding(.horizontal, isWide ? 48 : 24)
                                    .padding(.vertical, 36)
                                    .frame(maxWidth: 700, alignment: .leading)
                                    .background(YuewenTheme.Colors.elevatedCard, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.85)
                                    )
                                    .shadow(color: Color.black.opacity(0.05), radius: 14, y: 4)
                                    .padding(.horizontal, isWide ? 28 : 12)
                                    .padding(.vertical, 24)
                                    .frame(maxWidth: .infinity)
                                }
                                .background(YuewenTheme.Colors.deskBackground)

                                // 当用户在正文中拖选任意一段文字时，底部自动浮出即时操作微带
                                if !liveSnippet.isEmpty {
                                    HStack(spacing: 8) {
                                        Text("「\(String(liveSnippet.prefix(22)))\(liveSnippet.count > 22 ? "…" : "")」")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                                            .lineLimit(1)

                                        Button("翻译") {
                                            model.selectCustomTextSnippet(liveSnippet, context: liveContext, pageIndex: safeIdx)
                                        }
                                        .font(.caption.weight(.semibold))
                                        .buttonStyle(.borderedProminent)
                                        .tint(YuewenTheme.Colors.inkJade)
                                        .controlSize(.mini)

                                        Button("复制") {
                                            UIPasteboard.general.string = liveSnippet
                                        }
                                        .font(.caption.weight(.medium))
                                        .buttonStyle(.bordered)
                                        .controlSize(.mini)

                                        Button("入智库") {
                                            model.selectCustomTextSnippet(liveSnippet, context: liveContext, pageIndex: safeIdx)
                                            _ = model.captureSelectionAsKnowledgeNode()
                                        }
                                        .font(.caption.weight(.medium))
                                        .buttonStyle(.bordered)
                                        .controlSize(.mini)

                                        Button("制卡") {
                                            model.selectCustomTextSnippet(liveSnippet, context: liveContext, pageIndex: safeIdx)
                                            _ = model.createMemoryCardFromSelection()
                                        }
                                        .font(.caption.weight(.medium))
                                        .buttonStyle(.bordered)
                                        .controlSize(.mini)
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(YuewenTheme.frostedBarBackground(cornerRadius: 18))
                                    .padding(.bottom, 16)
                                    .transition(.move(edge: .bottom).combined(with: .opacity))
                                }
                            }
                        }
                    }

                    if !isWide && showTOCFloatingWindow {
                        FloatingResizableWindow(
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
                withAnimation(.easeInOut(duration: 0.16)) {
                    if isWide {
                        showTOCSidebar.toggle()
                    } else {
                        showTOCFloatingWindow.toggle()
                    }
                }
            } label: {
                Label("目录", systemImage: "list.bullet.indent")
                    .font(.caption.weight(.medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .accessibilityIdentifier("epub.tocToggle")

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
                .background(YuewenTheme.Colors.elevatedCard, in: Capsule())

                Button("A+") {
                    model.epubFontSize = min(26, model.epubFontSize + 1.5)
                }
                .font(.caption.weight(.semibold))
                .frame(width: 28, height: 26)
                .background(YuewenTheme.Colors.elevatedCard, in: Capsule())

                Button(model.epubUseSerifFont ? "宋体" : "无衬线") {
                    model.epubUseSerifFont.toggle()
                }
                .font(.caption.weight(.medium))
                .padding(.horizontal, 8)
                .frame(height: 26)
                .background(YuewenTheme.Colors.elevatedCard, in: Capsule())
            }
            .buttonStyle(.plain)
            .foregroundStyle(YuewenTheme.Colors.primaryText)

            YuewenBadge("\(currentIndex + 1)/\(max(1, chapterCount)) 章", tint: YuewenTheme.Colors.inkJade)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(YuewenTheme.Colors.paperSurface)
    }

    private func chapterDirectoryList(chapters: [EPUBChapter], currentIndex: Int, dismissOnPick: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("书目章回")
                .font(.system(size: 12, weight: .bold, design: .serif))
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
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(selected ? YuewenTheme.Colors.inkJade : Color.clear)
                            .frame(width: 3, height: 18)
                        Text(ch.title)
                            .font(.caption.weight(selected ? .semibold : .regular))
                            .foregroundStyle(selected ? YuewenTheme.Colors.inkJade : YuewenTheme.Colors.primaryText)
                    }
                }
                .listRowBackground(selected ? YuewenTheme.Colors.inkJade.opacity(0.08) : Color.clear)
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
