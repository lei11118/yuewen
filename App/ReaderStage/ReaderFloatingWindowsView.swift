import SwiftUI
import UIKit

/// 阅读舞台内可按需唤出的浮动模块：页码滑块、详释浮窗、编辑译文浮窗、目录列表、EPUB 排印面板。
public struct ReaderPageScrubberBar: View {
    @Bindable public var reading: ReadingSession
    public let viewport: CGSize
    @Binding public var isOpen: Bool
    @Binding public var scrubberDraftPage: Double
    @Binding public var directPageInput: String

    private struct ScrubberQuickJumpItem: Identifiable {
        let id: String
        let targetPage: Int
    }

    public init(
        reading: ReadingSession,
        viewport: CGSize,
        isOpen: Binding<Bool>,
        scrubberDraftPage: Binding<Double>,
        directPageInput: Binding<String>
    ) {
        self.reading = reading
        self.viewport = viewport
        _isOpen = isOpen
        _scrubberDraftPage = scrubberDraftPage
        _directPageInput = directPageInput
    }

    private var panelShape: ArchitecturalChamferShape {
        ArchitecturalChamferShape(
            topLeading: 1,
            topTrailing: YuewenMath.fib13,
            bottomTrailing: 1,
            bottomLeading: YuewenMath.fib8
        )
    }

    private var chipShape: ArchitecturalChamferShape {
        ArchitecturalChamferShape(topLeading: 0, topTrailing: 4, bottomTrailing: 0, bottomLeading: 3)
    }

    public var body: some View {
        let total = max(1, reading.currentDocumentPageCount)
        let currentOneBased = max(1, min(total, Int(scrubberDraftPage.rounded())))
        let pct = Int((Double(currentOneBased) / Double(total) * 100.0).rounded())
        let barY = min(viewport.height - 104, max(88, viewport.height * 0.82))
        let barWidth = min(430, max(300, viewport.width - 40))

        VStack(alignment: .leading, spacing: 10) {
            headerRow(currentOneBased: currentOneBased, total: total, pct: pct)
            Slider(value: $scrubberDraftPage, in: 1...Double(total), step: 1)
                .tint(YuewenTheme.Colors.sunflowerGold)
                .onChange(of: scrubberDraftPage) { _, newVal in
                    let targetZeroBased = max(0, min(total - 1, Int(newVal.rounded()) - 1))
                    if targetZeroBased != reading.activePageIndex {
                        reading.jumpToPage(targetZeroBased)
                    }
                }
            quickJumpRow(currentOneBased: currentOneBased, total: total)
            if !reading.currentBookmarks.isEmpty {
                bookmarksStrip(bookmarks: reading.currentBookmarks.sorted())
            }
        }
        .padding(14)
        .frame(width: barWidth)
        .background(
            panelShape
                .fill(YuewenTheme.Colors.porcelainSurface.opacity(0.96))
                .overlay(panelShape.strokeBorder(YuewenTheme.Colors.sunflowerGold.opacity(0.68), lineWidth: 1.05))
                .shadow(color: Color.black.opacity(0.28), radius: 5, x: 1, y: 3)
        )
        .position(x: viewport.width * 0.5, y: barY)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reader.pageScrubberBar")
    }

    private func headerRow(currentOneBased: Int, total: Int, pct: Int) -> some View {
        HStack(spacing: 8) {
            Rectangle().fill(YuewenTheme.Colors.sunflowerGold).frame(width: 14, height: 3)
            Text("第 \(currentOneBased) / \(total) 页")
                .font(YuewenFonts.displaySerif(size: 13.5, bold: true))
                .foregroundStyle(YuewenTheme.Colors.primaryText)
            Text("\(pct)%")
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
            Spacer()
            Button {
                withAnimation(YuewenMotion.snappyTap) { isOpen = false }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(YuewenTheme.Colors.primaryText)
                    .frame(width: 30, height: 30)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关闭页码滑块")
            .accessibilityIdentifier("reader.pageScrubber.closeBtn")
        }
    }

    private func quickJumpRow(currentOneBased: Int, total: Int) -> some View {
        let items: [ScrubberQuickJumpItem] = [
            ScrubberQuickJumpItem(id: "首页", targetPage: 0),
            ScrubberQuickJumpItem(id: "-10", targetPage: max(0, reading.activePageIndex - 10)),
            ScrubberQuickJumpItem(id: "+10", targetPage: min(total - 1, reading.activePageIndex + 10)),
            ScrubberQuickJumpItem(id: "末页", targetPage: total - 1)
        ]

        return HStack(spacing: 6) {
            ForEach(items) { item in
                Button {
                    scrubberDraftPage = Double(item.targetPage + 1)
                    reading.jumpToPage(item.targetPage)
                } label: {
                    Text(item.id)
                        .font(YuewenFonts.humanistUI(size: 11, weight: .semibold))
                        .foregroundStyle(YuewenTheme.Colors.primaryText)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(
                            chipShape
                                .fill(YuewenTheme.Colors.botanicalVeil.opacity(0.85))
                                .overlay(chipShape.strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.9))
                        )
                }
                .buttonStyle(.plain)
            }

            Spacer(minLength: 4)

            TextField("页码", text: $directPageInput)
                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(YuewenTheme.Colors.primaryText)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.center)
                .frame(width: 54)
                .padding(.vertical, 4)
                .background(
                    chipShape
                        .fill(YuewenTheme.Colors.botanicalVeil.opacity(0.72))
                        .overlay(chipShape.strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.9))
                )
                .accessibilityIdentifier("reader.pageJumpField")

            Button {
                let parsed = Int(directPageInput.trimmingCharacters(in: .whitespacesAndNewlines)) ?? currentOneBased
                let clamped = max(1, min(total, parsed))
                scrubberDraftPage = Double(clamped)
                reading.jumpToPage(clamped - 1)
                directPageInput = ""
            } label: {
                Text("跳转")
                    .font(YuewenFonts.humanistUI(size: 11, weight: .bold))
                    .foregroundStyle(YuewenTheme.Colors.deskBackground)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(chipShape.fill(YuewenTheme.Colors.sunflowerGold))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("reader.pageJumpConfirmBtn")
        }
    }

    private func bookmarksStrip(bookmarks: [Int]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(bookmarks, id: \.self) { idx in
                    let isCurrent = (idx == reading.activePageIndex)
                    let fg: Color = isCurrent ? YuewenTheme.Colors.deskBackground : YuewenTheme.Colors.sunflowerGold
                    let bg: Color = isCurrent ? YuewenTheme.Colors.sunflowerGold : YuewenTheme.Colors.botanicalVeil.opacity(0.75)
                    Button {
                        scrubberDraftPage = Double(idx + 1)
                        reading.jumpToPage(idx)
                    } label: {
                        Text("★ P.\(idx + 1)")
                            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(fg)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(
                                chipShape
                                    .fill(bg)
                                    .overlay(chipShape.strokeBorder(YuewenTheme.Colors.sunflowerGold.opacity(0.55), lineWidth: 0.85))
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

public struct ReaderDetailTranslationWindow: View {
    @Bindable public var lookup: LookupSession
    public let selection: PrototypeTextSelection

    public init(lookup: LookupSession, selection: PrototypeTextSelection) {
        self.lookup = lookup
        self.selection = selection
    }

    public var body: some View {
        ResizableFloatingWindow(
            windowID: "detailTranslation",
            title: "语境与词典详释",
            subtitle: selection.selectedNormalizedText,
            minSize: CGSize(width: 310, height: 240),
            defaultSize: YuewenMath.goldenWindowSize(width: 520),
            initialNormalizedOrigin: CGPoint(x: 0.50, y: 0.54),
            entranceStyle: .bookUnfold,
            allowsBackgroundInteraction: true,
            closeIdentifier: "detailTranslation.closeBtn",
            onClose: { lookup.isDetailTranslationWindowOpen = false }
        ) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        SelectableEditorialTextView(
                            text: selection.selectedNormalizedText,
                            font: .systemFont(ofSize: 18, weight: .bold),
                            textColor: UIColor(YuewenTheme.Colors.primaryText),
                            lineSpacing: 4,
                            onTranslateSelection: { s, c in lookup.selectCustomTextSnippet(s, context: c) },
                            onSpeakSelection: { txt in lookup.speakSelectionText(txt) }
                        )
                        Spacer()
                        Button { lookup.speakSelectionText(selection.selectedNormalizedText) } label: {
                            Label("朗读", systemImage: "speaker.wave.2")
                        }
                        .buttonStyle(SwissButtonStyle(.outline, compact: true))
                    }

                    if let res = lookup.translationResult {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Text("语境翻译 · 上下文对齐")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(YuewenTheme.Colors.swissCobalt)
                                if lookup.isTranslating {
                                    ProgressView().controlSize(.mini)
                                }
                            }
                            SelectableEditorialTextView(
                                text: res.primaryTranslation,
                                font: .systemFont(ofSize: 15, weight: .semibold),
                                textColor: UIColor(YuewenTheme.Colors.primaryText),
                                lineSpacing: 5,
                                onTranslateSelection: { s, c in lookup.selectCustomTextSnippet(s, context: c) }
                            )
                        }

                        if let sense = res.senseNote, !sense.isEmpty {
                            SwissRule()
                            VStack(alignment: .leading, spacing: 4) {
                                Text("词典释义（\(lookup.activeDictionaryPack.shortBadge)）")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(YuewenTheme.Colors.swissOchre)
                                SelectableEditorialTextView(
                                    text: sense,
                                    font: .systemFont(ofSize: 13.5),
                                    textColor: UIColor(YuewenTheme.Colors.secondaryText),
                                    lineSpacing: 5,
                                    onTranslateSelection: { s, c in lookup.selectCustomTextSnippet(s, context: c) }
                                )
                            }
                        }

                        if !res.otherMeanings.isEmpty || !res.relatedPhrases.isEmpty {
                            YuewenAtelierSectionCard(
                                title: "结构化词条参考",
                                badge: lookup.activeDictionaryPack.shortBadge,
                                accentTint: YuewenAtelierTokens.vermilionAmber,
                                padding: 10
                            ) {
                                VStack(alignment: .leading, spacing: 6) {
                                    if !res.otherMeanings.isEmpty {
                                        Text("延伸义项：\(res.otherMeanings.prefix(3).joined(separator: " · "))")
                                            .font(YuewenFonts.humanistUI(size: 12, weight: .regular))
                                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                                    }
                                    if !res.relatedPhrases.isEmpty {
                                        Text("常用搭配：\(res.relatedPhrases.prefix(3).joined(separator: " / "))")
                                            .font(YuewenFonts.humanistUI(size: 11.5, weight: .medium))
                                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                    }
                                }
                            }
                        }

                        HStack(spacing: 8) {
                            Button("收入个人词典") { lookup.saveCurrentTranslationToDictionary() }
                                .buttonStyle(SwissButtonStyle(.cobalt, compact: true))
                            Button("高亮标黄原文") { lookup.addHighlightFromCurrentSelection() }
                                .buttonStyle(SwissButtonStyle(.outline, compact: true))
                            Button("修改译文") { lookup.beginEditingCurrentSelection() }
                                .buttonStyle(SwissButtonStyle(.outline, compact: true))
                        }
                    } else if lookup.isTranslating {
                        ProgressView("解析语境释义中…")
                    } else {
                        VStack(alignment: .leading, spacing: 8) {
                            if let err = lookup.translationErrorMessage {
                                Text(err).font(.caption).foregroundStyle(YuewenTheme.Colors.swissRed)
                            }
                            Button("重试翻译") { Task { await lookup.translateCurrentSelection() } }
                                .buttonStyle(SwissButtonStyle(.cobalt, compact: true))
                        }
                    }

                    if !selection.contextSentence.isEmpty {
                        SwissRule()
                        Text("原文上下文")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                        SelectableEditorialTextView(
                            text: selection.contextSentence,
                            font: .italicSystemFont(ofSize: 13),
                            textColor: UIColor(YuewenTheme.Colors.secondaryText),
                            lineSpacing: 5,
                            onTranslateSelection: { s, c in lookup.selectCustomTextSnippet(s, context: c) },
                            onSpeakSelection: { txt in lookup.speakSelectionText(txt) }
                        )
                    }
                }
                .padding(16)
            }
        }
    }
}

public struct ReaderSelectionEditWindow: View {
    @Bindable public var lookup: LookupSession
    public let selection: PrototypeTextSelection

    public init(lookup: LookupSession, selection: PrototypeTextSelection) {
        self.lookup = lookup
        self.selection = selection
    }

    public var body: some View {
        ResizableFloatingWindow(
            windowID: "selectionEdit",
            title: "编辑译文与个人注释",
            subtitle: selection.selectedNormalizedText,
            minSize: CGSize(width: 320, height: 260),
            defaultSize: CGSize(width: 440, height: 340),
            initialNormalizedOrigin: CGPoint(x: 0.52, y: 0.42),
            allowsBackgroundInteraction: true,
            closeIdentifier: "selectionEdit.closeBtn",
            onClose: { lookup.isSelectionEditSheetOpen = false }
        ) {
            VStack(alignment: .leading, spacing: 12) {
                Text("词条：\(selection.selectedNormalizedText)")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(YuewenTheme.Colors.primaryText)

                let fieldShape = ArchitecturalChamferShape(topLeading: 0, topTrailing: 6, bottomTrailing: 0, bottomLeading: 4)
                TextField("自定义释义", text: $lookup.selectionEditTranslationDraft)
                    .font(.system(size: 13.5))
                    .foregroundStyle(YuewenTheme.Colors.primaryText)
                    .textFieldStyle(.plain)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(YuewenTheme.Colors.botanicalVeil)
                    .clipShape(fieldShape)
                    .overlay(fieldShape.strokeBorder(YuewenTheme.Colors.strongBorder, lineWidth: 0.9))
                    .accessibilityIdentifier("selectionEdit.translationField")

                TextEditor(text: $lookup.selectionEditNoteDraft)
                    .font(.system(size: 13.5))
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .background(YuewenTheme.Colors.botanicalVeil)
                    .clipShape(fieldShape)
                    .overlay(fieldShape.strokeBorder(YuewenTheme.Colors.strongBorder, lineWidth: 0.9))

                HStack {
                    Spacer()
                    Button("取消") { lookup.isSelectionEditSheetOpen = false }
                        .buttonStyle(SwissButtonStyle(.outline, compact: true))
                    Button("保存并更新词典") { lookup.saveEditedSelectionTranslation() }
                        .buttonStyle(SwissButtonStyle(.cobalt, compact: true))
                        .accessibilityIdentifier("selectionEdit.saveBtn")
                }
            }
            .padding(16)
        }
    }
}

public struct ReaderOutlineListView: View {
    @Bindable public var reading: ReadingSession
    public let onClose: () -> Void

    public init(reading: ReadingSession, onClose: @escaping () -> Void) {
        self.reading = reading
        self.onClose = onClose
    }

    public var body: some View {
        VStack(spacing: 0) {
            if let section = reading.currentOutlineSectionRange {
                let paceShape = ArchitecturalChamferShape(topLeading: 1, topTrailing: YuewenMath.fib8, bottomTrailing: 1, bottomLeading: YuewenMath.fib5)
                HStack(spacing: 10) {
                    Rectangle().fill(YuewenAtelierTokens.vermilionAmber).frame(width: 2.5, height: 24)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(section.title)
                            .font(YuewenFonts.displaySerif(size: 12.5, bold: true))
                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                            .lineLimit(1)
                        let rem = reading.remainingPagesInCurrentChapter
                        let mins = reading.estimatedMinutesRemainingInCurrentChapter
                        Text(rem == 0 ? "本节已近尾声" : "本节余 \(rem) 页 · 约需 \(mins) 分钟")
                            .font(YuewenFonts.humanistUI(size: 10.5, weight: .semibold))
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                    }
                    Spacer(minLength: 4)
                    YuewenBadge(
                        reading.estimatedMinutesRemainingInCurrentChapter == 0
                            ? "章末"
                            : "~\(reading.estimatedMinutesRemainingInCurrentChapter)m",
                        tint: YuewenAtelierTokens.vermilionAmber,
                        filled: false
                    )
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(
                    paceShape
                        .fill(YuewenTheme.Colors.botanicalVeil.opacity(0.65))
                        .overlay(paceShape.strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.85))
                )
                .padding(.horizontal, 12)
                .padding(.top, 10)
                .padding(.bottom, 6)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("reader.toc.pacePill")
            }

            if reading.pdfOutlineItems.isEmpty {
                YuewenEmptyState(icon: "list.bullet.indent", title: "当前文档无目录项", subtitle: "可使用书签与丝带标记关键页码。")
            } else {
                List(reading.pdfOutlineItems) { node in
                    let isCurrent: Bool = {
                        if let next = reading.pdfOutlineItems.first(where: { $0.pageIndex > node.pageIndex }) {
                            return reading.activePageIndex >= node.pageIndex && reading.activePageIndex < next.pageIndex
                        }
                        return reading.activePageIndex >= node.pageIndex
                    }()
                    let indent = CGFloat(min(4, max(0, node.level))) * 14.0
                    Button {
                        reading.jumpToPage(node.pageIndex)
                        onClose()
                    } label: {
                        HStack(spacing: 8) {
                            Rectangle()
                                .fill(isCurrent ? YuewenAtelierTokens.vermilionAmber : Color.clear)
                                .frame(width: 3, height: 16)
                            if node.level > 0 {
                                Rectangle()
                                    .fill(YuewenTheme.Colors.hairlineBorder)
                                    .frame(width: 6, height: 1)
                                    .padding(.leading, max(0, indent - 8))
                            }
                            Text(node.title)
                                .font(node.level == 0
                                    ? YuewenFonts.displaySerif(size: 13.5, bold: isCurrent)
                                    : YuewenFonts.humanistUI(size: 12.5, weight: isCurrent ? .bold : .regular))
                                .foregroundStyle(isCurrent ? YuewenTheme.Colors.primaryText : YuewenTheme.Colors.secondaryText)
                                .lineLimit(2)
                            Spacer()
                            Text("P\(node.pageIndex + 1)")
                                .font(.system(size: 10.5, weight: isCurrent ? .bold : .regular, design: .monospaced))
                                .foregroundStyle(isCurrent ? YuewenAtelierTokens.vermilionAmber : YuewenTheme.Colors.secondaryText)
                        }
                        .padding(.vertical, 2)
                    }
                    .listRowBackground(isCurrent ? YuewenTheme.Colors.botanicalVeil.opacity(0.65) : Color.clear)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
        }
        .atelierSheetSurface(showsTopAccentBar: false)
    }
}

public struct ReaderEPUBTypographyPanel: View {
    @Bindable public var reading: ReadingSession

    public init(reading: ReadingSession) {
        self.reading = reading
    }

    public var body: some View {
        let chipShape = ArchitecturalChamferShape(topLeading: 1, topTrailing: 6, bottomTrailing: 1, bottomLeading: 4)
        VStack(alignment: .leading, spacing: 12) {
            YuewenAtelierSectionCard(
                title: "版心排印",
                badge: "\(Int(reading.epubFontSize.rounded())) PT",
                accentTint: YuewenAtelierTokens.vermilionAmber,
                padding: 12
            ) {
                HStack(spacing: 10) {
                    Button("A-") { reading.updateEPUBTypographyAsync(fontSize: reading.epubFontSize - 1.5) }
                        .buttonStyle(SwissButtonStyle(.outline, compact: true))
                        .accessibilityIdentifier("epub.fontMinusBtn")

                    Text("\(Int(reading.epubFontSize.rounded())) pt")
                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                        .foregroundStyle(YuewenTheme.Colors.botanicalEmerald)
                        .frame(minWidth: 48)

                    Button("A+") { reading.updateEPUBTypographyAsync(fontSize: reading.epubFontSize + 1.5) }
                        .buttonStyle(SwissButtonStyle(.outline, compact: true))
                        .accessibilityIdentifier("epub.fontPlusBtn")

                    Spacer()

                    Button(reading.epubUseSerifFont ? "宋体衬线" : "无衬线") {
                        reading.updateEPUBTypographyAsync(useSerif: !reading.epubUseSerifFont)
                    }
                    .buttonStyle(SwissButtonStyle(.cobalt, compact: true))
                    .accessibilityIdentifier("epub.serifToggleBtn")
                }
            }

            HStack(spacing: 6) {
                ForEach(ReadingPaperWarmth.allCases) { warmth in
                    let active = (reading.readingPaperWarmth == warmth)
                    let fg: Color = active ? YuewenAtelierTokens.warmApricotPaper : YuewenTheme.Colors.primaryText
                    let bg: Color = active ? YuewenAtelierTokens.deepAtelierEmerald : YuewenTheme.Colors.botanicalVeil
                    let bd: Color = active ? YuewenAtelierTokens.vermilionAmber : YuewenTheme.Colors.hairlineBorder
                    Button {
                        withAnimation(YuewenMotion.snappyTap) { reading.readingPaperWarmth = warmth }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: warmth.iconName).font(.system(size: 10.5, weight: .semibold))
                            Text(warmth.shortTitle).font(YuewenFonts.humanistUI(size: 11, weight: active ? .bold : .medium))
                        }
                        .foregroundStyle(fg)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5.5)
                        .background(chipShape.fill(bg).overlay(chipShape.strokeBorder(bd, lineWidth: 0.9)))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("reader.warmth.\(warmth.rawValue)")
                }

                Spacer(minLength: 4)

                Button {
                    withAnimation(YuewenMotion.snappyTap) { reading.isLineSpotlightEnabled.toggle() }
                } label: {
                    let on = reading.isLineSpotlightEnabled
                    HStack(spacing: 4) {
                        Image(systemName: on ? "light.beacon.max.fill" : "light.beacon.max")
                            .font(.system(size: 10.5, weight: .semibold))
                        Text("聚光").font(YuewenFonts.humanistUI(size: 11, weight: .bold))
                    }
                    .foregroundStyle(on ? YuewenAtelierTokens.warmApricotPaper : YuewenTheme.Colors.primaryText)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5.5)
                    .background(
                        chipShape
                            .fill(on ? YuewenAtelierTokens.deepAtelierEmerald : YuewenTheme.Colors.botanicalVeil)
                            .overlay(chipShape.strokeBorder(on ? YuewenAtelierTokens.vermilionAmber : YuewenTheme.Colors.hairlineBorder, lineWidth: 0.9))
                    )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("epub.spotlightToggle")
            }

            Text("异步防抖重排矢量书页，当前章节进度与书签平滑保持。")
                .font(.caption2)
                .foregroundStyle(YuewenTheme.Colors.secondaryText)
        }
        .padding(14)
        .atelierSheetSurface(showsTopAccentBar: false)
    }
}
