import SwiftUI
import UIKit

/// 跃文 V7.0 · 超净 EPUB 原生书卷阅读器：
/// - 仿真实打开书本的素瓷白绿版心（大圆矩形纸页 + 典雅衬线排印），默认零冗余顶栏、零侧栏遮挡；
/// - 轻触页脚章回微标可随需唤出轻量浮动目录与字号排版窗；
/// - 手指长按或拖选任意英文/中文段落即时唤出绿意毛玻璃词句译注动作条。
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
                                // 极简书页顶部留白引标（非工具栏，如同实体印刷书版眉）
                                HStack(spacing: 8) {
                                    Text(book.title)
                                        .font(.system(size: 11.5, weight: .semibold, design: .serif))
                                        .foregroundStyle(YuewenTheme.Colors.secondaryText.opacity(0.85))
                                        .lineLimit(1)
                                    Spacer()
                                    if !book.author.isEmpty {
                                        Text(book.author)
                                            .font(.system(size: 11, weight: .medium))
                                            .foregroundStyle(YuewenTheme.Colors.secondaryText.opacity(0.75))
                                    }
                                }

                                // 章节题头（素雅植物金线点缀）
                                VStack(alignment: .leading, spacing: 8) {
                                    Text(String(format: "CHAPTER %02d", safeIdx + 1))
                                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                        .tracking(1.1)
                                        .foregroundStyle(YuewenTheme.Colors.botanicalEmerald)

                                    Text(ch.title)
                                        .font(.system(size: 26, weight: .bold, design: model.epubUseSerifFont ? .serif : .default))
                                        .foregroundStyle(YuewenTheme.Colors.primaryText)
                                        .fixedSize(horizontal: false, vertical: true)

                                    HStack(spacing: 6) {
                                        RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                                            .fill(YuewenTheme.Colors.botanicalEmerald)
                                            .frame(width: 28, height: 2.5)
                                        RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                                            .fill(YuewenTheme.Colors.sunflowerGold.opacity(0.8))
                                            .frame(width: 8, height: 2.5)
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

                                ForEach(Array(ch.paragraphs.enumerated()), id: \.offset) { _, para in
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

                                Spacer(minLength: 16)

                                // 印书书脚：纤细底线 + 上下章切换 + 轻点呼出目录/字号调节
                                VStack(spacing: 12) {
                                    SwissRule(weight: 0.8, color: YuewenTheme.Colors.hairlineBorder)

                                    HStack {
                                        Button {
                                            liveSnippet = ""
                                            withAnimation(YuewenMotion.fluidMorph) {
                                                model.updateEPUBChapterLayer(chapterIndex: max(0, safeIdx - 1))
                                            }
                                        } label: {
                                            Label("上一章", systemImage: "chevron.left")
                                        }
                                        .disabled(safeIdx == 0)
                                        .buttonStyle(SwissButtonStyle(.outline, compact: true))
                                        .accessibilityIdentifier("epub.prevChapter")

                                        Spacer()

                                        HStack(spacing: 8) {
                                            Button {
                                                withAnimation(YuewenMotion.windowPresent) {
                                                    showTOCFloatingWindow.toggle()
                                                }
                                            } label: {
                                                Text("第 \(safeIdx + 1) / \(max(1, chapters.count)) 章 · 目录")
                                                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                                    .foregroundStyle(YuewenTheme.Colors.botanicalEmerald)
                                                    .padding(.horizontal, 10)
                                                    .padding(.vertical, 5)
                                                    .background(
                                                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                                                            .fill(YuewenTheme.Colors.botanicalVeil.opacity(0.7))
                                                    )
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
                                                    .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                                    .frame(width: 30, height: 28)
                                                    .background(
                                                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                                                            .fill(YuewenTheme.Colors.botanicalVeil.opacity(0.55))
                                                    )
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
                                        }
                                        .disabled(safeIdx >= chapters.count - 1)
                                        .buttonStyle(SwissButtonStyle(.primary, compact: true))
                                        .accessibilityIdentifier("epub.nextChapter")
                                    }
                                }
                            }
                            .padding(.horizontal, isWide ? 56 : 26)
                            .padding(.vertical, 42)
                            .frame(maxWidth: 740, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 20, style: .continuous)
                                    .fill(YuewenTheme.Colors.porcelainSurface)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                                            .strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.9)
                                    )
                                    .shadow(
                                        color: YuewenTheme.Colors.botanicalEmerald.opacity(0.08),
                                        radius: 24,
                                        x: 0,
                                        y: 10
                                    )
                            )
                            .padding(.horizontal, isWide ? 36 : 14)
                            .padding(.vertical, 28)
                            .frame(maxWidth: .infinity)
                        }
                    }
                    .scrollIndicators(.hidden)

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
                            VStack(spacing: 14) {
                                HStack(spacing: 10) {
                                    Button("A-") {
                                        model.epubFontSize = max(13, model.epubFontSize - 1.5)
                                    }
                                    .buttonStyle(SwissButtonStyle(.outline, compact: true))

                                    Text("\(Int(model.epubFontSize)) pt")
                                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                                        .foregroundStyle(YuewenTheme.Colors.botanicalEmerald)
                                        .frame(minWidth: 54)

                                    Button("A+") {
                                        model.epubFontSize = min(26, model.epubFontSize + 1.5)
                                    }
                                    .buttonStyle(SwissButtonStyle(.outline, compact: true))

                                    Spacer()

                                    Button(model.epubUseSerifFont ? "宋体衬线" : "无衬线") {
                                        model.epubUseSerifFont.toggle()
                                    }
                                    .buttonStyle(SwissButtonStyle(.cobalt, compact: true))
                                }
                            }
                            .padding(18)
                        }
                        .zIndex(32)
                    }
                }
            } else {
                ContentUnavailableView(
                    "未加载 EPUB 书卷",
                    systemImage: "book.closed",
                    description: Text("请从首页书架打开或导入 EPUB 图书。")
                )
            }
        }
    }

    private func chapterDirectoryList(chapters: [EPUBChapter], currentIndex: Int) -> some View {
        List(chapters) { ch in
            let selected = ch.index == currentIndex
            Button {
                liveSnippet = ""
                model.updateEPUBChapterLayer(chapterIndex: ch.index)
                showTOCFloatingWindow = false
            } label: {
                HStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(selected ? YuewenTheme.Colors.botanicalEmerald : Color.clear)
                        .frame(width: 3.5, height: 18)
                    Text(ch.title)
                        .font(.callout.weight(selected ? .bold : .regular))
                        .foregroundStyle(YuewenTheme.Colors.primaryText)
                }
            }
            .listRowBackground(selected ? YuewenTheme.Colors.botanicalVeil.opacity(0.75) : Color.clear)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }
}
