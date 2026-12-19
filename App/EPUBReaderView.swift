import SwiftUI
import UIKit

/// 跃文 V8.0 · 精装实书翻阅感 EPUB 原生书卷阅读器：
/// - 置身深墨绿桌面之上，外露深林织布硬壳外封边（5pt）、朱橙线脊装订暗纹、微错书口切页厚度与微橙暖杏书页纸面；
/// - 内页版心恪守零多余控件的“翻开精装本的干净”，正文采用深松墨绿印刷字墨与衬线优雅行距。
public struct EPUBReaderView: View {
    @Bindable var model: PrototypeWorkspaceModel
    @State private var showTOCFloatingWindow: Bool = false
    @State private var showTypographyPopover: Bool = false
    @State private var liveSnippet: String = ""
    @State private var liveContext: String = ""

    public init(model: PrototypeWorkspaceModel) {
        self.model = model
    }

    public var body: some View {
        GeometryReader { geo in
            let isWide = geo.size.width >= 760
            if let book = model.currentEPUBBook {
                let chapters = book.chapters
                let safeIdx = max(0, min(model.activePageIndex, max(0, chapters.count - 1)))
                let currentChapter = chapters.indices.contains(safeIdx) ? chapters[safeIdx] : nil

                ZStack(alignment: .bottom) {
                    ScrollView {
                        if let ch = currentChapter {
                            VStack(alignment: .leading, spacing: 20) {
                                // 极简书页顶部留白引标（如同实体印刷精装书版眉）
                                HStack(spacing: 8) {
                                    Text(book.title)
                                        .font(YuewenFonts.displaySerif(size: 11.5, bold: true))
                                        .foregroundStyle(YuewenTheme.PaperLedger.inkSecondary)
                                        .lineLimit(1)
                                    Spacer()
                                    if !book.author.isEmpty {
                                        Text(book.author)
                                            .font(YuewenFonts.manuscriptHand(size: 11, italic: true))
                                            .foregroundStyle(YuewenTheme.PaperLedger.inkSecondary)
                                    }
                                }

                                // 章节题头（微橙装订饰线点缀）
                                VStack(alignment: .leading, spacing: 8) {
                                    Text(String(format: "CHAPTER %02d", safeIdx + 1))
                                        .font(YuewenFonts.humanistUI(size: 10.5, weight: .bold))
                                        .tracking(1.4)
                                        .foregroundStyle(YuewenTheme.PaperLedger.marginOrangeRule)

                                    Text(ch.title)
                                        .font(.system(size: 26, weight: .bold, design: model.epubUseSerifFont ? .serif : .default))
                                        .foregroundStyle(YuewenTheme.PaperLedger.inkPrimary)
                                        .fixedSize(horizontal: false, vertical: true)

                                    HStack(spacing: 4) {
                                        Rectangle()
                                            .fill(YuewenTheme.PaperLedger.spineLeather)
                                            .frame(width: 34, height: 2.5)
                                        Rectangle()
                                            .fill(YuewenTheme.PaperLedger.marginOrangeRule)
                                            .frame(width: 10, height: 2.5)
                                    }
                                    .padding(.top, 2)
                                }

                                let uiFont = model.epubUseSerifFont
                                    ? UIFont(
                                        descriptor: UIFont.preferredFont(forTextStyle: .body).fontDescriptor.withDesign(.serif)
                                            ?? UIFont.preferredFont(forTextStyle: .body).fontDescriptor,
                                        size: model.epubFontSize
                                    )
                                    : UIFont.systemFont(ofSize: model.epubFontSize)

                                if !ch.blocks.isEmpty {
                                    ForEach(Array(ch.blocks.enumerated()), id: \.offset) { _, block in
                                        epubBlockView(block, book: book, chapter: ch, uiFont: uiFont)
                                    }
                                } else {
                                    let filteredParas = ch.paragraphs.enumerated().compactMap { idx, p -> String? in
                                        let trimmed = p.trimmingCharacters(in: .whitespacesAndNewlines)
                                        if idx < 2 && trimmed.caseInsensitiveCompare(ch.title.trimmingCharacters(in: .whitespacesAndNewlines)) == .orderedSame {
                                            return nil
                                        }
                                        return p
                                    }

                                    ForEach(Array(filteredParas.enumerated()), id: \.offset) { _, para in
                                        SelectableEditorialTextView(
                                            text: para,
                                            font: uiFont,
                                            textColor: UIColor(YuewenTheme.PaperLedger.inkPrimary),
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
                                }

                                Spacer(minLength: 28)

                                // 印书书脚：纤细底线 + 上下章切换 + 轻点呼出目录/字号调节
                                VStack(spacing: 12) {
                                    SwissRule(weight: 0.8, color: YuewenTheme.PaperLedger.inkSecondary.opacity(0.28))

                                    HStack {
                                        Button {
                                            liveSnippet = ""
                                            withAnimation(YuewenMotion.fluidMorph) {
                                                model.updateEPUBChapterLayer(chapterIndex: max(0, safeIdx - 1))
                                            }
                                        } label: {
                                            Label("上一章", systemImage: "chevron.left")
                                                .font(YuewenFonts.humanistUI(size: 11.5, weight: .semibold))
                                                .foregroundStyle(safeIdx == 0 ? YuewenTheme.PaperLedger.inkSecondary.opacity(0.45) : YuewenTheme.PaperLedger.inkPrimary)
                                                .padding(.horizontal, 12)
                                                .padding(.vertical, 6)
                                                .background(
                                                    ArchitecturalChamferShape(topLeading: 0, topTrailing: 5, bottomTrailing: 0, bottomLeading: 3)
                                                        .strokeBorder(YuewenTheme.PaperLedger.inkSecondary.opacity(0.45), lineWidth: 0.9)
                                                )
                                        }
                                        .disabled(safeIdx == 0)
                                        .buttonStyle(.plain)
                                        .accessibilityIdentifier("epub.prevChapter")

                                        Spacer()

                                        let tabShape = ArchitecturalChamferShape(topLeading: 0, topTrailing: 5, bottomTrailing: 0, bottomLeading: 3)
                                        HStack(spacing: 8) {
                                            Button {
                                                withAnimation(YuewenMotion.windowPresent) {
                                                    showTOCFloatingWindow.toggle()
                                                }
                                            } label: {
                                                Text("第 \(safeIdx + 1) / \(max(1, chapters.count)) 章 · 目录")
                                                    .font(YuewenFonts.manuscriptHand(size: 12, italic: false))
                                                    .foregroundStyle(YuewenTheme.PaperLedger.spineLeather)
                                                    .padding(.horizontal, 10)
                                                    .padding(.vertical, 5)
                                                    .background(tabShape.fill(YuewenTheme.PaperLedger.paperUnderSheet))
                                                    .overlay(tabShape.strokeBorder(YuewenTheme.PaperLedger.inkSecondary.opacity(0.4), lineWidth: 0.8))
                                            }
                                            .buttonStyle(.plain)
                                            .accessibilityIdentifier("epub.tocToggle")

                                            Button {
                                                withAnimation(YuewenMotion.windowPresent) {
                                                    showTypographyPopover.toggle()
                                                }
                                            } label: {
                                                Image(systemName: "textformat.size")
                                                    .font(.system(size: 12, weight: .semibold))
                                                    .foregroundStyle(YuewenTheme.PaperLedger.inkPrimary)
                                                    .frame(width: 30, height: 28)
                                                    .background(tabShape.fill(YuewenTheme.PaperLedger.paperUnderSheet))
                                                    .overlay(tabShape.strokeBorder(YuewenTheme.PaperLedger.inkSecondary.opacity(0.4), lineWidth: 0.8))
                                            }
                                            .buttonStyle(.plain)
                                            .accessibilityLabel("调整字号与字体")
                                        }

                                        Spacer()

                                        Button {
                                            liveSnippet = ""
                                            withAnimation(YuewenMotion.fluidMorph) {
                                                model.updateEPUBChapterLayer(chapterIndex: min(chapters.count - 1, safeIdx + 1))
                                            }
                                        } label: {
                                            Label("下一章", systemImage: "chevron.right")
                                                .font(YuewenFonts.humanistUI(size: 11.5, weight: .semibold))
                                                .foregroundStyle(YuewenTheme.PaperLedger.paperBase)
                                                .padding(.horizontal, 12)
                                                .padding(.vertical, 6)
                                                .background(
                                                    tabShape.fill(YuewenTheme.PaperLedger.spineLeather)
                                                        .overlay(tabShape.strokeBorder(YuewenTheme.PaperLedger.marginOrangeRule.opacity(0.6), lineWidth: 0.9))
                                                )
                                        }
                                        .disabled(safeIdx >= chapters.count - 1)
                                        .buttonStyle(.plain)
                                        .accessibilityIdentifier("epub.nextChapter")
                                    }
                                }
                            }
                            .padding(.horizontal, isWide ? 56 : 26)
                            .padding(.vertical, 42)
                            .frame(maxWidth: 740, minHeight: min(max(560, geo.size.height - 92), 920), alignment: .topLeading)
                            .background {
                                // 精装开卷拟物化实体框架：硬壳墨绿包边 + 左侧装订竖脊橙线 + 切页层叠厚纸页
                                let sheetShape = ArchitecturalChamferShape(topLeading: 1, topTrailing: YuewenMath.fib8, bottomTrailing: 2, bottomLeading: 1)
                                ZStack(alignment: .leading) {
                                    // 外围精装布面硬封壳
                                    sheetShape
                                        .fill(YuewenTheme.PaperLedger.spineLeather)
                                        .overlay(sheetShape.strokeBorder(YuewenTheme.PaperLedger.spineOrangeBand.opacity(0.55), lineWidth: 1.2))
                                        .padding(-6)

                                    // 右侧底层厚书页边缘阶层
                                    sheetShape
                                        .fill(YuewenTheme.PaperLedger.paperDeepEdge)
                                        .offset(x: 4, y: 3)

                                    // 温润微橙暖杏色精装书页纸心
                                    sheetShape
                                        .fill(Color(red: 0.988, green: 0.957, blue: 0.902))
                                        .overlay(
                                            sheetShape.strokeBorder(YuewenTheme.PaperLedger.inkPrimary.opacity(0.55), lineWidth: 1.0)
                                        )

                                    // 左侧书脊锁线缝隙线
                                    Rectangle()
                                        .fill(YuewenTheme.PaperLedger.marginOrangeRule.opacity(0.35))
                                        .frame(width: 1.5)
                                        .padding(.leading, 10)
                                        .padding(.vertical, 14)
                                }
                                .shadow(color: Color.black.opacity(0.32), radius: 5, x: 2, y: 3)
                            }
                            .padding(.horizontal, isWide ? 42 : 18)
                            .padding(.vertical, 32)
                            .frame(maxWidth: .infinity)
                        }
                    }
                    .scrollIndicators(.hidden)
                    .onAppear {
                        if let ch = currentChapter {
                            model.updateVisibleEPUBChapterForTranslation(chapter: ch)
                        }
                    }
                    .onChange(of: safeIdx) { _, _ in
                        if let ch = currentChapter {
                            model.updateVisibleEPUBChapterForTranslation(chapter: ch)
                        }
                    }

                    // 正文拖选即时动作条（全圆矩形绿意液态玻璃）
                    if !liveSnippet.isEmpty {
                        HStack(spacing: 8) {
                            RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                                .fill(YuewenTheme.Colors.botanicalEmerald)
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
                            .buttonStyle(SwissButtonStyle(.cobalt, compact: true))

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
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(LiquidPuddleSurface(cornerRadius: 16, accentTint: YuewenTheme.Colors.botanicalEmerald))
                        .padding(.bottom, 22)
                        .transition(.asymmetric(
                            insertion: .scale(scale: 0.92).combined(with: .opacity),
                            removal: .opacity
                        ))
                    }

                    if showTOCFloatingWindow {
                        ResizableFloatingWindow(
                            windowID: "epubTOC",
                            title: "书目章回",
                            subtitle: book.title,
                            minSize: CGSize(width: 260, height: 220),
                            defaultSize: CGSize(width: 320, height: 380),
                            initialNormalizedOrigin: CGPoint(x: 0.5, y: 0.5),
                            allowsBackgroundInteraction: false,
                            onClose: { showTOCFloatingWindow = false }
                        ) {
                            chapterDirectoryList(chapters: chapters, currentIndex: safeIdx)
                        }
                        .zIndex(30)
                    }

                    if showTypographyPopover {
                        ResizableFloatingWindow(
                            windowID: "epubTypography",
                            title: "版心字号",
                            subtitle: "TYPOGRAPHY",
                            minSize: CGSize(width: 260, height: 160),
                            defaultSize: CGSize(width: 320, height: 190),
                            initialNormalizedOrigin: CGPoint(x: 0.5, y: 0.72),
                            allowsBackgroundInteraction: false,
                            onClose: { showTypographyPopover = false }
                        ) {
                            YuewenAtelierSectionCard(
                                title: "版心排印",
                                badge: "\(Int(model.epubFontSize.rounded())) PT",
                                accentTint: YuewenAtelierTokens.vermilionAmber,
                                padding: 12
                            ) {
                                HStack(spacing: 10) {
                                    Button("A-") {
                                        model.updateEPUBTypographyAsync(fontSize: model.epubFontSize - 1.5)
                                    }
                                    .buttonStyle(SwissButtonStyle(.outline, compact: true))

                                    Text("\(Int(model.epubFontSize.rounded())) pt")
                                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                                        .foregroundStyle(YuewenTheme.Colors.botanicalEmerald)
                                        .frame(minWidth: 54)

                                    Button("A+") {
                                        model.updateEPUBTypographyAsync(fontSize: model.epubFontSize + 1.5)
                                    }
                                    .buttonStyle(SwissButtonStyle(.outline, compact: true))

                                    Spacer()

                                    Button(model.epubUseSerifFont ? "宋体衬线" : "无衬线") {
                                        model.updateEPUBTypographyAsync(useSerif: !model.epubUseSerifFont)
                                    }
                                    .buttonStyle(SwissButtonStyle(.cobalt, compact: true))
                                }
                            }
                            .padding(14)
                            .atelierSheetSurface(showsTopAccentBar: false)
                        }
                        .zIndex(32)
                    }
                }
            } else {
                YuewenEmptyState(
                    icon: "book.closed",
                    title: "未加载 EPUB 书卷",
                    subtitle: "请从首页书架打开或导入 EPUB 图书。"
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .atelierSheetSurface(showsTopAccentBar: false)
            }
        }
    }

    @ViewBuilder
    private func epubBlockView(
        _ block: EPUBContentBlock,
        book: EPUBBookContent,
        chapter: EPUBChapter,
        uiFont: UIFont
    ) -> some View {
        switch block {
        case .heading(let level, let text):
            Text(text)
                .font(.system(size: max(18, 24 - CGFloat(level) * 2), weight: .bold, design: model.epubUseSerifFont ? .serif : .default))
                .foregroundStyle(YuewenTheme.PaperLedger.inkPrimary)
                .padding(.top, 6)
        case .paragraph(let text, let isQuote):
            HStack(alignment: .top, spacing: 10) {
                if isQuote {
                    Rectangle()
                        .fill(YuewenTheme.PaperLedger.marginOrangeRule.opacity(0.7))
                        .frame(width: 2.5)
                }
                SelectableEditorialTextView(
                    text: text,
                    font: uiFont,
                    textColor: UIColor(isQuote ? YuewenTheme.PaperLedger.inkSecondary : YuewenTheme.PaperLedger.inkPrimary),
                    lineSpacing: 8.5,
                    onTranslateSelection: { snippet, fullCtx in
                        model.selectCustomTextSnippet(snippet, context: fullCtx, pageIndex: chapter.index)
                    },
                    onSpeakSelection: { txt in
                        model.speakSelectionText(txt)
                    },
                    onEditSelection: { snippet, fullCtx in
                        model.selectCustomTextSnippet(snippet, context: fullCtx, pageIndex: chapter.index)
                        model.beginEditingCurrentSelection()
                    },
                    onQuerySelection: { snippet in
                        model.selectCustomTextSnippet(snippet, context: text, pageIndex: chapter.index)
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
        case .image(let archivePath, let alt):
            if let imgData = book.loadResourceData(archivePath: archivePath),
               let uiImg = UIImage(data: imgData) {
                VStack(spacing: 6) {
                    Image(uiImage: uiImg)
                        .resizable()
                        .scaledToFit()
                        .frame(maxHeight: 360)
                        .clipShape(YuewenAtelierTokens.chamferShape(topLeading: 1, topTrailing: 6, bottomTrailing: 1, bottomLeading: 4))
                    if !alt.isEmpty {
                        Text(alt)
                            .font(YuewenFonts.manuscriptHand(size: 11, italic: true))
                            .foregroundStyle(YuewenTheme.PaperLedger.inkSecondary)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
            } else if !alt.isEmpty {
                Text("[\(alt)]")
                    .font(.caption)
                    .foregroundStyle(YuewenTheme.PaperLedger.inkSecondary)
                    .padding(8)
            }
        case .thematicBreak:
            SwissRule(axis: .horizontal, weight: 0.8, color: YuewenTheme.PaperLedger.marginOrangeRule.opacity(0.4))
                .padding(.vertical, 6)
        }
    }

    private func chapterDirectoryList(chapters: [EPUBChapter], currentIndex: Int) -> some View {
        ScrollView {
            LazyVStack(spacing: 6) {
                ForEach(chapters) { ch in
                    let selected = ch.index == currentIndex
                    let indent = CGFloat(min(4, max(0, ch.level))) * 14.0
                    Button {
                        liveSnippet = ""
                        model.updateEPUBChapterLayer(chapterIndex: ch.index)
                        showTOCFloatingWindow = false
                    } label: {
                        HStack(spacing: 10) {
                            Rectangle()
                                .fill(selected ? YuewenAtelierTokens.vermilionAmber : Color.clear)
                                .frame(width: 3, height: 18)
                            if ch.level > 0 {
                                Rectangle()
                                    .fill(YuewenTheme.Colors.hairlineBorder)
                                    .frame(width: 6, height: 1)
                                    .padding(.leading, max(0, indent - 8))
                            }
                            Text(ch.title)
                                .font(ch.level == 0
                                    ? YuewenFonts.displaySerif(size: 13.5, bold: selected)
                                    : YuewenFonts.humanistUI(size: 12.5, weight: selected ? .bold : .regular))
                                .foregroundStyle(YuewenTheme.Colors.primaryText)
                                .lineLimit(2)
                            Spacer()
                            Text("CH \(ch.index + 1)")
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundStyle(selected ? YuewenAtelierTokens.vermilionAmber : YuewenTheme.Colors.secondaryText)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(
                            YuewenAtelierTokens.chamferShape(topLeading: 1, topTrailing: 5, bottomTrailing: 1, bottomLeading: 3)
                                .fill(selected ? YuewenTheme.Colors.botanicalVeil : Color.clear)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(12)
        }
        .atelierSheetSurface(showsTopAccentBar: false)
    }
}
