import PDFKit
import SwiftUI
import UIKit

enum ReaderInspectorTab: String, CaseIterable, Identifiable {
    case translateAndDict = "译注"
    case annotationsAndOcclusion = "批注遮挡"
    case ocrReview = "OCR 校对"
    var id: String { rawValue }
}

private enum TranslationGranularityOption: String, CaseIterable, Identifiable {
    case word = "词"
    case phrase = "短"
    case sentence = "句"
    var id: String { rawValue }

    init(_ g: SelectionGranularity) {
        switch g {
        case .character, .word:
            self = .word
        case .phrase:
            self = .phrase
        case .sentence, .paragraph, .customRange:
            self = .sentence
        }
    }

    var granularity: SelectionGranularity {
        switch self {
        case .word: return .word
        case .phrase: return .phrase
        case .sentence: return .sentence
        }
    }
}

// MARK: - 顶部瑞士国际主义网格刊头导航（Neue Grafik Grid Masthead）

struct YuewenTopMasthead: View {
    @Bindable var model: PrototypeWorkspaceModel
    @Binding var showingPagePopover: Bool
    let onOpenImporter: () -> Void
    let onOpenDictionary: () -> Void
    let onOpenOCRInDrawer: () -> Void
    let onExportMergedPDF: () -> Void
    let onExportAnnotationsJSON: () -> Void
    let onOpenSearch: () -> Void
    let onOpenSettings: () -> Void

    private var isBookmarked: Bool {
        model.currentBookmarks.contains(model.activePageIndex)
    }

    private var isWritingMode: Bool {
        model.workspaceTool != .readSelect
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                // 瑞士极简黑白红徽标「跃 ■」 + 编号导航条 01-04
                HStack(spacing: 0) {
                    HStack(spacing: 0) {
                        ZStack {
                            Rectangle()
                                .fill(YuewenTheme.Colors.primaryText)
                                .frame(width: 26, height: 26)
                            Text("跃")
                                .font(.system(size: 13, weight: .black))
                                .foregroundStyle(YuewenTheme.Colors.paperSurface)
                        }
                        Rectangle()
                            .fill(YuewenTheme.Colors.swissRed)
                            .frame(width: 5, height: 26)
                    }
                    .padding(.trailing, 10)
                    .accessibilityHidden(true)

                    ForEach(Array(YuewenAppSpace.allCases.enumerated()), id: \.element.id) { index, space in
                        let active = model.activeSpace == space
                        Button {
                            withAnimation(.easeInOut(duration: 0.14)) {
                                model.activeSpace = space
                            }
                        } label: {
                            VStack(spacing: 0) {
                                HStack(spacing: 4) {
                                    Text(String(format: "%02d", index + 1))
                                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                        .foregroundStyle(active ? YuewenTheme.Colors.swissRed : YuewenTheme.Colors.secondaryText.opacity(0.75))
                                    Text(space.title)
                                        .font(.system(size: 13, weight: active ? .black : .medium))
                                        .foregroundStyle(active ? YuewenTheme.Colors.primaryText : YuewenTheme.Colors.secondaryText)
                                }
                                .padding(.horizontal, 9)
                                .frame(height: 39)
                                Rectangle()
                                    .fill(active ? YuewenTheme.Colors.swissRed : Color.clear)
                                    .frame(height: 3)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(space.title)
                        .accessibilityIdentifier("space.\(space.rawValue)")
                    }
                }

                // 仅在阅览空间展示多文档标签与阅读批注控制台
                if model.activeSpace == .reader {
                    Rectangle()
                        .fill(YuewenTheme.Colors.hairlineBorder)
                        .frame(width: 1, height: 22)
                        .padding(.horizontal, 2)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 4) {
                            if model.openTabs.isEmpty {
                                docTitleChip(
                                    title: model.currentDocumentTitle,
                                    isActive: true,
                                    format: model.currentMediaFormat,
                                    onSelect: {},
                                    onClose: nil
                                )
                            } else {
                                ForEach(model.openTabs) { tab in
                                    docTitleChip(
                                        title: tab.title,
                                        isActive: tab.id == model.activeTabID,
                                        format: tab.mediaFormat,
                                        onSelect: { model.switchTab(to: tab.id) },
                                        onClose: model.openTabs.count > 1 ? { model.closeTab(id: tab.id) } : nil
                                    )
                                }
                            }

                            Button(action: onOpenImporter) {
                                Image(systemName: "plus")
                                    .font(.system(size: 11.5, weight: .bold))
                                    .foregroundStyle(YuewenTheme.Colors.primaryText)
                                    .frame(width: 26, height: 26)
                                    .background(YuewenTheme.Colors.deskBackground)
                                    .overlay(Rectangle().strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("导入资料")
                            .accessibilityIdentifier("reader.importBtn")
                        }
                    }

                    Spacer(minLength: 4)

                    // 阅读 / 书写 锐角双格切换器
                    if model.currentMediaFormat == .pdf {
                        HStack(spacing: 0) {
                            Button {
                                withAnimation(.easeInOut(duration: 0.12)) {
                                    model.isAddingOcclusionMask = false
                                    model.workspaceTool = .readSelect
                                }
                            } label: {
                                Label("阅读", systemImage: "text.cursor")
                                    .font(.system(size: 11, weight: .bold))
                                    .padding(.horizontal, 9)
                                    .frame(height: 26)
                                    .foregroundStyle(!isWritingMode ? YuewenTheme.Colors.paperSurface : YuewenTheme.Colors.primaryText)
                                    .background(!isWritingMode ? YuewenTheme.Colors.primaryText : YuewenTheme.Colors.paperSurface)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("阅读模式")
                            .accessibilityIdentifier("reader.mode.read")

                            Rectangle()
                                .fill(YuewenTheme.Colors.primaryText)
                                .frame(width: 1, height: 26)

                            Button {
                                withAnimation(.easeInOut(duration: 0.12)) {
                                    if model.workspaceTool == .readSelect {
                                        model.workspaceTool = model.activePenSubBrush
                                    }
                                }
                            } label: {
                                Label("书写", systemImage: "pencil.tip")
                                    .font(.system(size: 11, weight: .bold))
                                    .padding(.horizontal, 9)
                                    .frame(height: 26)
                                    .foregroundStyle(isWritingMode ? Color.white : YuewenTheme.Colors.primaryText)
                                    .background(isWritingMode ? YuewenTheme.Colors.primaryText : YuewenTheme.Colors.paperSurface)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("书写模式")
                            .accessibilityIdentifier("reader.mode.write")
                        }
                        .overlay(Rectangle().strokeBorder(YuewenTheme.Colors.primaryText, lineWidth: 1))
                    }

                    // 悬浮翻译窗切换（激活为国际信号红）
                    Button {
                        withAnimation(.easeInOut(duration: 0.14)) {
                            model.isFloatingTranslatorOpen.toggle()
                        }
                    } label: {
                        Label("悬浮译", systemImage: "character.bubble")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(model.isFloatingTranslatorOpen ? Color.white : YuewenTheme.Colors.primaryText)
                            .padding(.horizontal, 9)
                            .frame(height: 26)
                            .background(model.isFloatingTranslatorOpen ? YuewenTheme.Colors.swissRed : YuewenTheme.Colors.paperSurface)
                            .overlay(
                                Rectangle().strokeBorder(
                                    model.isFloatingTranslatorOpen ? YuewenTheme.Colors.swissRed : YuewenTheme.Colors.primaryText,
                                    lineWidth: 1
                                )
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("悬浮翻译窗")
                    .accessibilityIdentifier("reader.floatingTranslateToggle")

                    // 页码 / 缩放 / 目录 / 书签浮窗开关
                    Button {
                        withAnimation(.easeInOut(duration: 0.14)) {
                            showingPagePopover.toggle()
                        }
                    } label: {
                        Text("\(model.activePageIndex + 1)/\(max(1, model.currentDocumentPageCount))")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundStyle(showingPagePopover ? YuewenTheme.Colors.paperSurface : YuewenTheme.Colors.primaryText)
                            .padding(.horizontal, 8)
                            .frame(height: 26)
                            .background(showingPagePopover ? YuewenTheme.Colors.primaryText : YuewenTheme.Colors.paperSurface)
                            .overlay(Rectangle().strokeBorder(YuewenTheme.Colors.primaryText, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("页码目录与缩放")
                    .accessibilityIdentifier("reader.pageJump")

                    // 书签收藏
                    Button {
                        model.toggleCurrentPageBookmark()
                    } label: {
                        Image(systemName: isBookmarked ? "bookmark.fill" : "bookmark")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(isBookmarked ? Color.white : YuewenTheme.Colors.primaryText)
                            .frame(width: 26, height: 26)
                            .background(isBookmarked ? YuewenTheme.Colors.swissRed : YuewenTheme.Colors.paperSurface)
                            .overlay(
                                Rectangle().strokeBorder(
                                    isBookmarked ? YuewenTheme.Colors.swissRed : YuewenTheme.Colors.hairlineBorder,
                                    lineWidth: 1
                                )
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("本页书签")
                    .accessibilityIdentifier("reader.bookmark")

                    // 右侧多功能抽屉
                    Button {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            model.showingInspectorDrawer.toggle()
                        }
                    } label: {
                        Image(systemName: "sidebar.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(model.showingInspectorDrawer ? YuewenTheme.Colors.paperSurface : YuewenTheme.Colors.primaryText)
                            .frame(width: 26, height: 26)
                            .background(model.showingInspectorDrawer ? YuewenTheme.Colors.primaryText : YuewenTheme.Colors.paperSurface)
                            .overlay(Rectangle().strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("侧栏抽屉")
                    .accessibilityIdentifier("reader.inspectorToggle")

                    Menu {
                        Menu("切换示例读物") {
                            Button("单栏英文论文 (PDF)") {
                                model.loadFixturePDF(named: "clean_single_column", title: "内置样本：单栏英文")
                            }
                            Button("双栏排版论文 (PDF)") {
                                model.loadFixturePDF(named: "two_column_academic", title: "内置样本：双栏论文")
                            }
                            Button("扫描版 OCR (PDF)") {
                                model.loadFixturePDF(named: "scanned_image_only", title: "内置样本：扫描 OCR")
                            }
                            Button("电子书示范章节 (EPUB)") {
                                model.loadBuiltInDemoEPUB()
                            }
                        }

                        if model.currentMediaFormat == .pdf {
                            Button {
                                onOpenOCRInDrawer()
                            } label: {
                                Label("同屏核校本页 OCR", systemImage: "text.viewfinder")
                            }
                        }

                        Button {
                            onOpenDictionary()
                        } label: {
                            Label("个人词典 (\(model.translationEngine.savedEntries.count))", systemImage: "character.book.closed")
                        }

                        Divider()

                        Menu("导出与分享") {
                            Button("导出含批注 PDF", action: onExportMergedPDF)
                            Button("导出结构化批注 JSON", action: onExportAnnotationsJSON)
                        }

                        Button {
                            withAnimation(.easeInOut(duration: 0.16)) {
                                model.isZenImmersionMode = true
                            }
                        } label: {
                            Label("专注阅读全屏", systemImage: "arrow.up.left.and.arrow.down.right")
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                            .frame(width: 26, height: 26)
                            .background(YuewenTheme.Colors.paperSurface)
                            .overlay(Rectangle().strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 1))
                    }
                    .accessibilityLabel("更多功能")
                    .accessibilityIdentifier("reader.moreBtn")
                } else {
                    Spacer(minLength: 8)
                }

                Rectangle()
                    .fill(YuewenTheme.Colors.hairlineBorder)
                    .frame(width: 1, height: 22)
                    .padding(.horizontal, 2)

                // 全局检索与系统设置
                HStack(spacing: 4) {
                    Button(action: onOpenSearch) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                            .frame(width: 26, height: 26)
                            .background(YuewenTheme.Colors.paperSurface)
                            .overlay(Rectangle().strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("全局检索")
                    .accessibilityIdentifier("space.search")

                    Button(action: onOpenSettings) {
                        Image(systemName: "gearshape")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                            .frame(width: 26, height: 26)
                            .background(YuewenTheme.Colors.paperSurface)
                            .overlay(Rectangle().strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("设置与备份")
                    .accessibilityIdentifier("space.settings")
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 44)
            .background(YuewenTheme.Colors.paperSurface)

            SwissRule(weight: 1.5, color: YuewenTheme.Colors.primaryText)
        }
    }

    private func docTitleChip(
        title: String,
        isActive: Bool,
        format: DocumentMediaFormat,
        onSelect: @escaping () -> Void,
        onClose: (() -> Void)?
    ) -> some View {
        HStack(spacing: 5) {
            if isActive {
                Rectangle()
                    .fill(YuewenTheme.Colors.swissRed)
                    .frame(width: 2.5, height: 18)
            }
            Button(action: onSelect) {
                HStack(spacing: 5) {
                    Text(format == .epub ? "EPUB" : "PDF")
                        .font(.system(size: 8.5, weight: .black, design: .monospaced))
                        .foregroundStyle(isActive ? YuewenTheme.Colors.paperSurface : YuewenTheme.Colors.primaryText)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1.5)
                        .background(isActive ? (format == .epub ? YuewenTheme.Colors.swissCobalt : YuewenTheme.Colors.primaryText) : YuewenTheme.Colors.hairlineBorder.opacity(0.4))
                    Text(title)
                        .font(.system(size: 11, weight: isActive ? .bold : .regular))
                        .lineLimit(1)
                        .frame(maxWidth: 138, alignment: .leading)
                }
                .foregroundStyle(isActive ? YuewenTheme.Colors.primaryText : YuewenTheme.Colors.secondaryText)
            }
            .buttonStyle(.plain)

            if let onClose {
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 7)
        .frame(height: 26)
        .background(isActive ? YuewenTheme.Colors.deskBackground : YuewenTheme.Colors.paperSurface)
        .overlay(
            Rectangle().strokeBorder(
                isActive ? YuewenTheme.Colors.primaryText : YuewenTheme.Colors.hairlineBorder,
                lineWidth: isActive ? 1 : 0.75
            )
        )
    }
}

struct YuewenCompactTabBar: View {
    @Bindable var model: PrototypeWorkspaceModel
    let onOpenSearch: () -> Void
    let onOpenSettings: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            SwissRule(weight: 1.5, color: YuewenTheme.Colors.primaryText)
            HStack(spacing: 0) {
                ForEach(YuewenAppSpace.allCases) { space in
                    let active = model.activeSpace == space
                    Button {
                        withAnimation(.easeInOut(duration: 0.14)) {
                            model.activeSpace = space
                        }
                    } label: {
                        VStack(spacing: 3) {
                            Rectangle()
                                .fill(active ? YuewenTheme.Colors.swissRed : Color.clear)
                                .frame(height: 2.5)
                            Image(systemName: space.iconName)
                                .font(.system(size: 14, weight: active ? .bold : .regular))
                            Text(space.title)
                                .font(.system(size: 10, weight: active ? .bold : .medium))
                        }
                        .foregroundStyle(active ? YuewenTheme.Colors.primaryText : YuewenTheme.Colors.secondaryText)
                        .frame(maxWidth: .infinity)
                        .padding(.bottom, 6)
                        .background(active ? YuewenTheme.Colors.deskBackground : Color.clear)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(space.title)
                    .accessibilityIdentifier("space.\(space.rawValue)")
                }

                Rectangle()
                    .fill(YuewenTheme.Colors.hairlineBorder)
                    .frame(width: 1, height: 34)

                Button(action: onOpenSearch) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(YuewenTheme.Colors.primaryText)
                        .frame(width: 42, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("全局检索")
                .accessibilityIdentifier("space.search")

                Button(action: onOpenSettings) {
                    Image(systemName: "gearshape")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(YuewenTheme.Colors.primaryText)
                        .frame(width: 42, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("设置与备份")
                .accessibilityIdentifier("space.settings")
            }
            .background(YuewenTheme.Colors.paperSurface)
        }
    }
}

// MARK: - 可自由拖拽缩放的页码 · 视图缩放 · 目录大纲 · 书签导航浮窗

struct NavigatorWindowContentView: View {
    @Bindable var model: PrototypeWorkspaceModel
    let onClose: () -> Void

    private enum NavPopoverTab: String, CaseIterable, Identifiable {
        case pageAndZoom = "页码缩放"
        case outline = "目录"
        case bookmarks = "书签"
        var id: String { rawValue }
    }

    @State private var selectedTab: NavPopoverTab = .pageAndZoom
    @State private var sliderValue: Double = 1

    private var totalPages: Int {
        max(1, model.currentDocumentPageCount)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SwissSegmentedBar(options: NavPopoverTab.allCases, selection: $selectedTab, compact: true) { $0.rawValue }

            switch selectedTab {
            case .pageAndZoom:
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(String(format: "PAGE %02d / %02d", Int(sliderValue), totalPages))
                            .font(.system(size: 14, weight: .black, design: .monospaced))
                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                        Spacer()
                        Text("ZOOM \(Int(round(model.currentZoomScale * 100)))%")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundStyle(YuewenTheme.Colors.swissRed)
                    }

                    if totalPages > 1 {
                        Slider(value: $sliderValue, in: 1...Double(totalPages), step: 1) { editing in
                            if !editing { model.jumpToPage(Int(sliderValue) - 1) }
                        }
                        .tint(YuewenTheme.Colors.swissRed)
                    }

                    HStack(spacing: 6) {
                        Button("首页") { model.jumpToPage(0) }
                            .buttonStyle(SwissButtonStyle(.outline, compact: true))

                        Button("末页") { model.jumpToPage(totalPages - 1) }
                            .buttonStyle(SwissButtonStyle(.outline, compact: true))

                        Spacer()

                        Button("立即跳转") {
                            model.jumpToPage(Int(sliderValue) - 1)
                        }
                        .buttonStyle(SwissButtonStyle(.primary, compact: true))
                    }

                    if model.currentMediaFormat == .pdf {
                        SwissRule(weight: 1, color: YuewenTheme.Colors.hairlineBorder)
                        Text("LAYOUT PRESET · 版面比例")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)

                        HStack(spacing: 0) {
                            zoomPresetButton("适应", scale: nil)
                            zoomPresetButton("100%", scale: 1.0)
                            zoomPresetButton("125%", scale: 1.25)
                            zoomPresetButton("150%", scale: 1.5)
                        }
                        .overlay(Rectangle().strokeBorder(YuewenTheme.Colors.primaryText, lineWidth: 1))
                    }
                }

            case .outline:
                if model.currentMediaFormat == .epub, let book = model.currentEPUBBook {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(book.chapters) { ch in
                                let active = ch.index == model.activePageIndex
                                Button {
                                    model.updateEPUBChapterLayer(chapterIndex: ch.index)
                                } label: {
                                    HStack(spacing: 8) {
                                        if active {
                                            Rectangle()
                                                .fill(YuewenTheme.Colors.swissRed)
                                                .frame(width: 3, height: 16)
                                        }
                                        Text(ch.title)
                                            .font(.system(size: 12, weight: active ? .bold : .regular))
                                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                                            .lineLimit(1)
                                        Spacer()
                                    }
                                    .padding(.vertical, 8)
                                    .padding(.horizontal, 8)
                                    .background(active ? YuewenTheme.Colors.deskBackground : Color.clear)
                                }
                                .buttonStyle(.plain)
                                SwissRule(weight: 0.75, color: YuewenTheme.Colors.hairlineBorder)
                            }
                        }
                    }
                } else if model.pdfOutlineItems.isEmpty {
                    YuewenEmptyState(
                        icon: "list.bullet.indent",
                        title: "无内嵌目录大纲",
                        subtitle: "该 PDF 未携带书签目录树，可用滑块或收藏书签定位。"
                    )
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(model.pdfOutlineItems) { item in
                                let active = item.pageIndex == model.activePageIndex
                                Button {
                                    model.jumpToPage(item.pageIndex)
                                } label: {
                                    HStack(spacing: 6) {
                                        if active {
                                            Rectangle()
                                                .fill(YuewenTheme.Colors.swissRed)
                                                .frame(width: 3, height: 14)
                                        }
                                        Text(item.title)
                                            .font(.system(size: 12, weight: active ? .bold : .regular))
                                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                                            .lineLimit(1)
                                        Spacer()
                                        Text(String(format: "P%02d", item.pageIndex + 1))
                                            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                            .foregroundStyle(active ? YuewenTheme.Colors.swissRed : YuewenTheme.Colors.secondaryText)
                                    }
                                    .padding(.leading, CGFloat(item.level) * 12 + 6)
                                    .padding(.trailing, 6)
                                    .padding(.vertical, 7)
                                    .background(active ? YuewenTheme.Colors.deskBackground : Color.clear)
                                }
                                .buttonStyle(.plain)
                                SwissRule(weight: 0.75, color: YuewenTheme.Colors.hairlineBorder)
                            }
                        }
                    }
                }

            case .bookmarks:
                let marks = model.currentBookmarks.sorted()
                HStack {
                    Text("BOOKMARKS · 已收藏 (\(marks.count))")
                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                    Spacer()
                    Button(model.currentBookmarks.contains(model.activePageIndex) ? "取消本页" : "收藏本页") {
                        model.toggleCurrentPageBookmark()
                    }
                    .buttonStyle(SwissButtonStyle(.signal, compact: true))
                }

                if marks.isEmpty {
                    YuewenEmptyState(icon: "bookmark", title: "暂无书签", subtitle: "点击上方「收藏本页」或顶栏书签按钮标定重点页面。")
                } else {
                    ScrollView {
                        VStack(spacing: 4) {
                            ForEach(marks, id: \.self) { p in
                                Button {
                                    model.jumpToPage(p)
                                } label: {
                                    HStack {
                                        Rectangle()
                                            .fill(YuewenTheme.Colors.swissRed)
                                            .frame(width: 6, height: 6)
                                        Text("第 \(p + 1) 页")
                                            .font(.system(size: 12, weight: .bold))
                                        Spacer()
                                        Text("P\(p + 1)")
                                            .font(.system(size: 10, design: .monospaced))
                                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 7)
                                    .background(YuewenTheme.Colors.deskBackground)
                                    .overlay(Rectangle().strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.8))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .onAppear {
            sliderValue = Double(model.activePageIndex + 1)
        }
    }

    private func zoomPresetButton(_ title: String, scale: CGFloat?) -> some View {
        let isActive: Bool = if let scale {
            abs(model.currentZoomScale - scale) < 0.08
        } else {
            model.requestedZoomScale == nil
        }
        return Button(title) {
            model.setPDFZoomPreset(scale)
        }
        .font(.system(size: 11, weight: .bold, design: .monospaced))
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
        .background(isActive ? YuewenTheme.Colors.primaryText : YuewenTheme.Colors.paperSurface)
        .foregroundStyle(isActive ? YuewenTheme.Colors.paperSurface : YuewenTheme.Colors.primaryText)
        .buttonStyle(.plain)
    }
}

// MARK: - 瑞士网格精密书写工具条（Rams Instrument Bar）

struct BottomInkDock: View {
    @Bindable var model: PrototypeWorkspaceModel

    private let penBrushes: [WorkspaceTool] = [
        .neutralPen, .fountainPen, .graphitePencil, .highlighter, .eraser, .lasso
    ]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                HStack(spacing: 2) {
                    ForEach(penBrushes) { tool in
                        let selected = model.workspaceTool == tool && !model.isAddingOcclusionMask
                        Button {
                            model.isAddingOcclusionMask = false
                            model.workspaceTool = tool
                        } label: {
                            ZStack(alignment: .bottom) {
                                Image(systemName: tool.iconName)
                                    .font(.system(size: 13, weight: selected ? .bold : .regular))
                                    .foregroundStyle(selected ? YuewenTheme.Colors.paperSurface : YuewenTheme.Colors.primaryText)
                                    .frame(width: 28, height: 28)
                                    .background(selected ? YuewenTheme.Colors.primaryText : Color.clear)
                                    .overlay(
                                        Rectangle().strokeBorder(
                                            selected ? YuewenTheme.Colors.primaryText : YuewenTheme.Colors.hairlineBorder,
                                            lineWidth: 0.75
                                        )
                                    )
                                if selected {
                                    Rectangle()
                                        .fill(YuewenTheme.Colors.swissRed)
                                        .frame(width: 28, height: 2.5)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(tool.title)
                        .accessibilityIdentifier("inkDock.tool.\(tool.rawValue)")
                    }
                }

                Rectangle()
                    .fill(YuewenTheme.Colors.hairlineBorder)
                    .frame(width: 1, height: 20)

                // 方格实体墨池色块
                HStack(spacing: 4) {
                    ForEach(PrototypeWorkspaceModel.availableInkColors, id: \.hex) { item in
                        let active = model.brushHexColor.caseInsensitiveCompare(item.hex) == .orderedSame
                        let c = StrokeGeometryBuilder.simdColor(hex: item.hex, alpha: 1.0)
                        Button {
                            model.brushHexColor = item.hex
                        } label: {
                            ZStack {
                                Rectangle()
                                    .fill(YuewenTheme.Colors.paperSurface)
                                    .frame(width: 22, height: 22)
                                    .overlay(
                                        Rectangle().strokeBorder(
                                            active ? YuewenTheme.Colors.swissRed : YuewenTheme.Colors.hairlineBorder,
                                            lineWidth: active ? 2 : 0.8
                                        )
                                    )
                                Rectangle()
                                    .fill(Color(red: Double(c.x), green: Double(c.y), blue: Double(c.z)))
                                    .frame(width: active ? 13 : 10, height: active ? 13 : 10)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(item.name)
                    }
                }

                // 线宽 3 档锐角格
                HStack(spacing: 0) {
                    ForEach(PrototypeWorkspaceModel.availableStrokeWeights, id: \.name) { item in
                        let active = abs(model.baseStrokeWidth - item.width) < 0.2
                        Button {
                            model.baseStrokeWidth = item.width
                        } label: {
                            Text(item.name)
                                .font(.system(size: 11, weight: .bold))
                                .padding(.horizontal, 7)
                                .frame(height: 24)
                                .background(active ? YuewenTheme.Colors.primaryText : YuewenTheme.Colors.paperSurface)
                                .foregroundStyle(active ? YuewenTheme.Colors.paperSurface : YuewenTheme.Colors.primaryText)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .overlay(Rectangle().strokeBorder(YuewenTheme.Colors.primaryText, lineWidth: 1))

                Rectangle()
                    .fill(YuewenTheme.Colors.hairlineBorder)
                    .frame(width: 1, height: 20)

                Button {
                    model.isAddingOcclusionMask.toggle()
                } label: {
                    Label("遮挡", systemImage: "rectangle.dashed")
                        .font(.system(size: 11, weight: .bold))
                        .padding(.horizontal, 8)
                        .frame(height: 26)
                        .foregroundStyle(model.isAddingOcclusionMask ? Color.white : YuewenTheme.Colors.primaryText)
                        .background(model.isAddingOcclusionMask ? YuewenTheme.Colors.swissRed : YuewenTheme.Colors.paperSurface)
                        .overlay(
                            Rectangle().strokeBorder(
                                model.isAddingOcclusionMask ? YuewenTheme.Colors.swissRed : YuewenTheme.Colors.primaryText,
                                lineWidth: 1
                            )
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("框选自由遮挡")
                .accessibilityIdentifier("reader.occlusionToggle")

                Button {
                    model.geometryAssistEnabled.toggle()
                } label: {
                    Image(systemName: "ruler")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(model.geometryAssistEnabled ? YuewenTheme.Colors.paperSurface : YuewenTheme.Colors.primaryText)
                        .frame(width: 26, height: 26)
                        .background(model.geometryAssistEnabled ? YuewenTheme.Colors.primaryText : YuewenTheme.Colors.paperSurface)
                        .overlay(Rectangle().strokeBorder(YuewenTheme.Colors.primaryText, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("几何规整")
                .accessibilityIdentifier("reader.geometryToggle")

                Button {
                    model.allowFingerWriting.toggle()
                } label: {
                    Image(systemName: model.allowFingerWriting ? "hand.draw.fill" : "hand.raised.slash")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(model.allowFingerWriting ? Color.white : YuewenTheme.Colors.primaryText)
                        .frame(width: 26, height: 26)
                        .background(model.allowFingerWriting ? YuewenTheme.Colors.swissCobalt : YuewenTheme.Colors.paperSurface)
                        .overlay(
                            Rectangle().strokeBorder(
                                model.allowFingerWriting ? YuewenTheme.Colors.swissCobalt : YuewenTheme.Colors.primaryText,
                                lineWidth: 1
                            )
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel(model.allowFingerWriting ? "指笔同写" : "仅 Pencil 书写")
                .accessibilityIdentifier("reader.pencilOnlyToggle")

                Button {
                    let b = model.arcController.containerBounds
                    let anchor = CGPoint(x: max(180, b.width * 0.68), y: max(250, b.height - 215))
                    model.arcController.toggle(at: anchor, within: b)
                } label: {
                    Image(systemName: "circle.dashed")
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundStyle(model.arcController.machine.isPresented ? Color.white : YuewenTheme.Colors.primaryText)
                        .frame(width: 26, height: 26)
                        .background(model.arcController.machine.isPresented ? YuewenTheme.Colors.swissRed : YuewenTheme.Colors.paperSurface)
                        .overlay(
                            Rectangle().strokeBorder(
                                model.arcController.machine.isPresented ? YuewenTheme.Colors.swissRed : YuewenTheme.Colors.primaryText,
                                lineWidth: 1
                            )
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("弧盘")
                .accessibilityIdentifier("reader.arcToggle")

                Rectangle()
                    .fill(YuewenTheme.Colors.hairlineBorder)
                    .frame(width: 1, height: 20)

                Button { model.undoStroke() } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(model.arcController.canUndo ? YuewenTheme.Colors.primaryText : YuewenTheme.Colors.secondaryText.opacity(0.35))
                        .frame(width: 26, height: 26)
                        .overlay(Rectangle().strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.8))
                }
                .buttonStyle(.plain)
                .disabled(!model.arcController.canUndo)
                .accessibilityLabel("撤销笔迹")
                .accessibilityIdentifier("reader.undoBtn")

                Button { model.redoStroke() } label: {
                    Image(systemName: "arrow.uturn.forward")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(model.arcController.canRedo ? YuewenTheme.Colors.primaryText : YuewenTheme.Colors.secondaryText.opacity(0.35))
                        .frame(width: 26, height: 26)
                        .overlay(Rectangle().strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.8))
                }
                .buttonStyle(.plain)
                .disabled(!model.arcController.canRedo)
                .accessibilityLabel("重做笔迹")
                .accessibilityIdentifier("reader.redoBtn")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
        }
        .fixedSize(horizontal: true, vertical: false)
        .background(YuewenTheme.frostedBarBackground())
    }
}

// MARK: - 右侧多功能瑞士抽屉（译注词典 + 书签遮挡 + 原图同屏 OCR 核校）

struct ReaderInspectorDrawerView: View {
    @Bindable var model: PrototypeWorkspaceModel
    @Binding var selectedTab: ReaderInspectorTab
    let onOpenEngineSettings: () -> Void
    let onOpenDictionary: () -> Void
    let onExportMergedPDF: () -> Void
    let onExportAnnotationsJSON: () -> Void

    @State private var ocrDraftText: String = ""
    @State private var ocrSavedNotice: Bool = false

    var body: some View {
        VStack(spacing: 0) {
            SwissSegmentedBar(options: ReaderInspectorTab.allCases, selection: $selectedTab, compact: true) { $0.rawValue }
                .padding(12)

            SwissRule(weight: 1.0, color: YuewenTheme.Colors.primaryText)

            switch selectedTab {
            case .translateAndDict:
                translateAndDictionaryPane
            case .annotationsAndOcclusion:
                bookmarksAndOcclusionPane
            case .ocrReview:
                inlineOCRPane
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reader.inspectorDrawer")
    }

    private var translateAndDictionaryPane: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                FloatingTranslationCardView(
                    model: model,
                    embeddedInDrawer: true,
                    onOpenEngineSettings: onOpenEngineSettings,
                    onOpenOCRInDrawer: { selectedTab = .ocrReview }
                )

                SwissRule(weight: 1, color: YuewenTheme.Colors.hairlineBorder)

                HStack {
                    Text("LEXICON · 最近收录词条")
                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                    Spacer()
                    Button("管理全部") { onOpenDictionary() }
                        .buttonStyle(SwissButtonStyle(.ghost, compact: true))
                }

                let entries = Array(model.translationEngine.savedEntries.prefix(6))
                if entries.isEmpty {
                    Text("暂无个人词典记录")
                        .font(.caption)
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                } else {
                    ForEach(entries) { entry in
                        YuewenPaperCard(padding: 10) {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(entry.wordOrPhrase)
                                        .font(.system(size: 13.5, weight: .bold))
                                        .textSelection(.enabled)
                                    Text(entry.translation)
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(YuewenTheme.Colors.swissRed)
                                        .textSelection(.enabled)
                                    Spacer()
                                    Button {
                                        model.speakSelectionText(entry.wordOrPhrase, languageCode: entry.sourceLanguage)
                                    } label: {
                                        Image(systemName: "speaker.wave.2")
                                            .font(.caption)
                                    }
                                    .buttonStyle(.plain)
                                }
                                if !entry.contextSentence.isEmpty {
                                    SelectableEditorialTextView(
                                        text: entry.contextSentence,
                                        font: .preferredFont(forTextStyle: .caption2),
                                        textColor: .secondaryLabel,
                                        lineSpacing: 3,
                                        onTranslateSelection: { snippet, ctx in
                                            model.selectCustomTextSnippet(snippet, context: ctx)
                                        },
                                        onSpeakSelection: { txt in
                                            model.speakSelectionText(txt)
                                        }
                                    )
                                }
                            }
                        }
                    }
                }
            }
            .padding(12)
        }
    }

    private var bookmarksAndOcclusionPane: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("OCCLUSION · 页内自由遮挡")
                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                    Spacer()
                    Button {
                        model.workspaceTool = model.activePenSubBrush
                        model.isAddingOcclusionMask.toggle()
                    } label: {
                        Label(model.isAddingOcclusionMask ? "完成框选" : "框选新增", systemImage: "rectangle.dashed")
                    }
                    .buttonStyle(SwissButtonStyle(model.isAddingOcclusionMask ? .signal : .outline, compact: true))
                }

                let pageMasks = model.memoryManager.occlusionsForPage(
                    documentFingerprint: model.currentDocumentFingerprint,
                    pageIndex: model.activePageIndex
                )
                if pageMasks.isEmpty {
                    YuewenPaperCard(padding: 12) {
                        Text("点击「框选新增」后，直接在左侧文档页拖拽画框即可生成遮挡记忆卡片。")
                            .font(.caption)
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                    }
                } else {
                    ForEach(pageMasks) { mask in
                        YuewenPaperCard(padding: 10) {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(mask.label)
                                        .font(.caption.weight(.bold))
                                    Text(String(format: "X:%02d%% Y:%02d%%", Int(mask.normalizedX * 100), Int(mask.normalizedY * 100)))
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                }
                                Spacer()
                                Button("制卡") {
                                    model.openOrCreateMemoryCardForOcclusion(mask)
                                }
                                .buttonStyle(SwissButtonStyle(.primary, compact: true))

                                Button(role: .destructive) {
                                    model.removeOcclusionMask(id: mask.id)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.caption)
                                        .foregroundStyle(YuewenTheme.Colors.swissRed)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                SwissRule(weight: 1, color: YuewenTheme.Colors.hairlineBorder)

                Text("BOOKMARKS · 文档书签 (\(model.currentBookmarks.count))")
                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(YuewenTheme.Colors.secondaryText)
                let sortedMarks = model.currentBookmarks.sorted()
                if sortedMarks.isEmpty {
                    Text("尚未添加任何书签")
                        .font(.caption)
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                } else {
                    ForEach(sortedMarks, id: \.self) { p in
                        Button {
                            model.jumpToPage(p)
                        } label: {
                            HStack {
                                Rectangle()
                                    .fill(YuewenTheme.Colors.swissRed)
                                    .frame(width: 6, height: 6)
                                Text("第 \(p + 1) 页")
                                    .font(.caption.weight(.bold))
                                Spacer()
                                Image(systemName: "arrow.right")
                                    .font(.caption2)
                                    .foregroundStyle(YuewenTheme.Colors.secondaryText)
                            }
                            .padding(.vertical, 7)
                            .padding(.horizontal, 10)
                            .background(YuewenTheme.Colors.deskBackground)
                            .overlay(Rectangle().strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.8))
                        }
                        .buttonStyle(.plain)
                    }
                }

                SwissRule(weight: 1, color: YuewenTheme.Colors.hairlineBorder)

                HStack(spacing: 8) {
                    Button("导出含批注 PDF", action: onExportMergedPDF)
                        .buttonStyle(SwissButtonStyle(.outline, compact: true))
                    Button("导出 JSON", action: onExportAnnotationsJSON)
                        .buttonStyle(SwissButtonStyle(.outline, compact: true))
                }
            }
            .padding(12)
        }
    }

    private var inlineOCRPane: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("PAGE \(model.activePageIndex + 1) · OCR 校对")
                    .font(.system(size: 11.5, weight: .black, design: .monospaced))
                Spacer()
                if let layer = model.currentPageLayer {
                    YuewenBadge(
                        layer.sourceKind == .visionOCR ? "OCR 识别" : "原生文字层",
                        tint: layer.sourceKind == .visionOCR ? YuewenTheme.Colors.swissRed : YuewenTheme.Colors.primaryText
                    )
                }
            }

            HStack(spacing: 6) {
                Button {
                    Task {
                        await model.rerunOCRForCurrentPage()
                        syncOCRDraft()
                        ocrSavedNotice = false
                    }
                } label: {
                    Label("重新识别", systemImage: "viewfinder")
                }
                .buttonStyle(SwissButtonStyle(.outline, compact: true))

                Button("还原原文") {
                    model.clearOCRCorrectionForCurrentPage()
                    syncOCRDraft()
                    ocrSavedNotice = false
                }
                .buttonStyle(SwissButtonStyle(.outline, compact: true))

                Button("复制") {
                    UIPasteboard.general.string = ocrDraftText
                    ocrSavedNotice = true
                }
                .buttonStyle(SwissButtonStyle(.outline, compact: true))

                Spacer()

                Text("\(ocrDraftText.count) CHARS")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(YuewenTheme.Colors.secondaryText)
            }

            TextEditor(text: $ocrDraftText)
                .font(.callout)
                .padding(8)
                .background(YuewenTheme.Colors.deskBackground)
                .overlay(Rectangle().strokeBorder(YuewenTheme.Colors.primaryText, lineWidth: 1))

            HStack {
                if ocrSavedNotice {
                    Text("SAVED · 已生效")
                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(YuewenTheme.Colors.swissRed)
                }
                Spacer()
                Button("应用并保存") {
                    model.saveManualOCRCorrection(text: ocrDraftText, forPageIndex: model.activePageIndex)
                    ocrSavedNotice = true
                }
                .buttonStyle(SwissButtonStyle(.primary, compact: true))
            }
        }
        .padding(12)
        .onAppear { syncOCRDraft() }
        .onChange(of: model.activePageIndex) { _, _ in
            ocrSavedNotice = false
            syncOCRDraft()
        }
    }

    private func syncOCRDraft() {
        ocrDraftText = model.ocrCorrectionsByPage[model.activePageIndex]?.correctedText
            ?? model.currentPageLayer?.readingText
            ?? ""
    }
}

// MARK: - 瑞士排印悬浮翻译词笺（可自由选中拖拽再译）

struct FloatingTranslationCardView: View {
    @Bindable var model: PrototypeWorkspaceModel
    var embeddedInDrawer: Bool = false
    let onOpenEngineSettings: () -> Void
    let onOpenOCRInDrawer: () -> Void

    @State private var showDetails: Bool = false
    @State private var actionNotice: String?
    @State private var manualQueryText: String = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                // 随时手输/粘贴自由翻译入口
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(YuewenTheme.Colors.primaryText)
                    TextField("输入或粘贴词句直接翻译...", text: $manualQueryText)
                        .font(.system(size: 12))
                        .textFieldStyle(.plain)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .accessibilityIdentifier("translation.manualInput")
                        .onSubmit {
                            model.selectCustomTextSnippet(manualQueryText)
                        }
                    if !manualQueryText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Button("译") {
                            model.selectCustomTextSnippet(manualQueryText)
                        }
                        .buttonStyle(SwissButtonStyle(.signal, compact: true))
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(YuewenTheme.Colors.deskBackground)
                .overlay(Rectangle().strokeBorder(YuewenTheme.Colors.primaryText, lineWidth: 1))

                if let sel = model.activeSelection {
                    // 头部：信号红粗线标定 + 黑体大词条 + 朗读 + 粒度格子
                    HStack(alignment: .top, spacing: 8) {
                        Rectangle()
                            .fill(YuewenTheme.Colors.swissRed)
                            .frame(width: 3, height: 24)
                            .padding(.top, 2)

                        Text(sel.selectedNormalizedText)
                            .font(.system(size: 19, weight: .black))
                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                            .textSelection(.enabled)

                        Button {
                            model.speakSelectionText(sel.selectedNormalizedText)
                        } label: {
                            Image(systemName: "speaker.wave.2.fill")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(YuewenTheme.Colors.primaryText)
                                .frame(width: 24, height: 24)
                                .background(YuewenTheme.Colors.deskBackground)
                                .overlay(Rectangle().strokeBorder(YuewenTheme.Colors.primaryText, lineWidth: 1))
                        }
                        .buttonStyle(.plain)

                        Spacer(minLength: 4)

                        SwissSegmentedBar(
                            options: TranslationGranularityOption.allCases,
                            selection: Binding(
                                get: { TranslationGranularityOption(model.selectionGranularity) },
                                set: { model.updateGranularity($0.granularity) }
                            ),
                            compact: true
                        ) { $0.rawValue }
                        .frame(width: 102)
                    }

                    // 译义主内容（完全可选中拖拽部分译文、复制或再查）
                    if model.isTranslating {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("正在结合上下文语境解析...")
                                .font(.callout)
                                .foregroundStyle(YuewenTheme.Colors.secondaryText)
                        }
                        .padding(.vertical, 4)
                    } else if let err = model.translationErrorMessage {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(err)
                                .font(.caption)
                                .foregroundStyle(YuewenTheme.Colors.swissRed)
                                .textSelection(.enabled)
                            HStack(spacing: 8) {
                                Button("重试") { Task { await model.translateCurrentSelection() } }
                                    .buttonStyle(SwissButtonStyle(.outline, compact: true))
                                Button("配置引擎", action: onOpenEngineSettings)
                                    .buttonStyle(SwissButtonStyle(.primary, compact: true))
                            }
                        }
                    } else if let res = model.translationResult {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 6) {
                                if let pos = res.partOfSpeech, !pos.isEmpty {
                                    YuewenBadge(pos, tint: YuewenTheme.Colors.swissRed, filled: true)
                                }
                                if let phonetic = res.phonetic, !phonetic.isEmpty {
                                    Text(phonetic)
                                        .font(.caption.monospaced())
                                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                        .textSelection(.enabled)
                                }
                                Spacer()
                                Menu {
                                    Button("译至简体中文 (zh-Hans)") {
                                        model.targetLanguage = "zh-Hans"
                                        Task { await model.translateCurrentSelection() }
                                    }
                                    Button("译至英语 (en)") {
                                        model.targetLanguage = "en"
                                        Task { await model.translateCurrentSelection() }
                                    }
                                    Button("译至日语 (ja)") {
                                        model.targetLanguage = "ja"
                                        Task { await model.translateCurrentSelection() }
                                    }
                                } label: {
                                    HStack(spacing: 3) {
                                        Text(model.targetLanguage.uppercased())
                                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                                        Image(systemName: "chevron.down")
                                            .font(.system(size: 8, weight: .bold))
                                    }
                                    .foregroundStyle(YuewenTheme.Colors.primaryText)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(YuewenTheme.Colors.deskBackground)
                                    .overlay(Rectangle().strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.8))
                                }
                            }

                            SelectableEditorialTextView(
                                text: res.primaryTranslation,
                                font: .systemFont(ofSize: 16.5, weight: .bold),
                                textColor: UIColor(YuewenTheme.Colors.primaryText),
                                lineSpacing: 4,
                                onTranslateSelection: { snippet, ctx in
                                    model.selectCustomTextSnippet(snippet, context: ctx)
                                },
                                onSpeakSelection: { txt in model.speakSelectionText(txt) }
                            )

                            if let note = res.senseNote, !note.isEmpty {
                                SelectableEditorialTextView(
                                    text: note,
                                    font: .preferredFont(forTextStyle: .caption1),
                                    textColor: UIColor(YuewenTheme.Colors.secondaryText),
                                    lineSpacing: 3,
                                    onTranslateSelection: { snippet, ctx in
                                        model.selectCustomTextSnippet(snippet, context: ctx)
                                    }
                                )
                            }
                        }
                    }

                    SwissRule(weight: 1, color: YuewenTheme.Colors.hairlineBorder)

                    // 动作按钮矩阵
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            Button {
                                UIPasteboard.general.string = model.translationResult?.primaryTranslation ?? sel.selectedNormalizedText
                                actionNotice = "COPIED · 已复制译文"
                            } label: {
                                Label("复制", systemImage: "doc.on.doc")
                            }
                            .buttonStyle(SwissButtonStyle(.outline, compact: true))

                            Button {
                                model.addHighlightFromCurrentSelection()
                                actionNotice = "HIGHLIGHTED · 已高亮"
                            } label: {
                                Label("高亮", systemImage: "highlighter")
                            }
                            .buttonStyle(SwissButtonStyle(.outline, compact: true))

                            Button {
                                model.saveCurrentTranslationToDictionary()
                                actionNotice = "SAVED · 已存入词典"
                            } label: {
                                Label("词典", systemImage: "bookmark")
                            }
                            .buttonStyle(SwissButtonStyle(.primary, compact: true))
                            .disabled(model.translationResult == nil)
                            .accessibilityIdentifier("translation.saveDict")

                            Button {
                                if model.captureSelectionAsKnowledgeNode() != nil {
                                    actionNotice = "LINKED · 已入智库"
                                }
                            } label: {
                                Label("智库", systemImage: "point.3.connected.trianglepath.dotted")
                            }
                            .buttonStyle(SwissButtonStyle(.outline, compact: true))
                            .accessibilityIdentifier("translation.saveKnowledge")

                            Button {
                                if model.createMemoryCardFromSelection() != nil {
                                    actionNotice = "QUEUED · 已入记忆库"
                                }
                            } label: {
                                Label("记忆", systemImage: "brain.head.profile")
                            }
                            .buttonStyle(SwissButtonStyle(.outline, compact: true))
                            .accessibilityIdentifier("translation.saveMemory")
                        }
                    }

                    if let actionNotice {
                        Text(actionNotice)
                            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(YuewenTheme.Colors.swissRed)
                    }

                    // 展开所在上下文原句
                    Button {
                        withAnimation(.easeInOut(duration: 0.14)) {
                            showDetails.toggle()
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Rectangle()
                                .fill(YuewenTheme.Colors.swissRed)
                                .frame(width: 6, height: 6)
                            Text(showDetails ? "收起语境详情" : "查看所在语境与更多释义")
                                .font(.system(size: 11, weight: .bold))
                            Spacer()
                            Image(systemName: showDetails ? "chevron.up" : "chevron.down")
                                .font(.system(size: 9, weight: .bold))
                        }
                        .foregroundStyle(YuewenTheme.Colors.primaryText)
                        .padding(.vertical, 5)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("translation.expandToggle")

                    if showDetails {
                        VStack(alignment: .leading, spacing: 8) {
                            let ctx = model.ocrCorrectionsByPage[sel.pageIndex]?.correctedText ?? sel.contextSentence
                            if !ctx.isEmpty {
                                HStack(spacing: 0) {
                                    Rectangle()
                                        .fill(YuewenTheme.Colors.swissRed)
                                        .frame(width: 3)
                                    SelectableEditorialTextView(
                                        text: ctx,
                                        font: .preferredFont(forTextStyle: .caption1),
                                        textColor: UIColor(YuewenTheme.Colors.primaryText),
                                        lineSpacing: 4,
                                        onTranslateSelection: { snippet, fullCtx in
                                            model.selectCustomTextSnippet(snippet, context: fullCtx, pageIndex: sel.pageIndex)
                                        },
                                        onSpeakSelection: { txt in model.speakSelectionText(txt) }
                                    )
                                    .padding(9)
                                }
                                .background(YuewenTheme.Colors.deskBackground)
                                .overlay(Rectangle().strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.8))
                            }
                            if sel.sourceKind == .visionOCR || model.ocrCorrectionsByPage[sel.pageIndex] != nil {
                                Button("在右侧校对本页 OCR") { onOpenOCRInDrawer() }
                                    .buttonStyle(SwissButtonStyle(.ghost, compact: true))
                            }
                            if let res = model.translationResult {
                                if !res.otherMeanings.isEmpty {
                                    Text("其他释义：\(res.otherMeanings.joined(separator: "；"))")
                                        .font(.caption2)
                                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                        .textSelection(.enabled)
                                }
                                if !res.relatedPhrases.isEmpty {
                                    Text("常见搭配：\(res.relatedPhrases.joined(separator: "；"))")
                                        .font(.caption2)
                                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                        .textSelection(.enabled)
                                }
                                Text("\(res.engineName) · \(res.mode.badgeTitle)")
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(YuewenTheme.Colors.secondaryText.opacity(0.85))
                            }
                        }
                    }
                } else {
                    YuewenEmptyState(
                        icon: "character.bubble",
                        title: "拖动选中文本或上方输入",
                        subtitle: "在 PDF / EPUB / 笔记 / 记忆卡中任意划选文字，或在上方输入框输入词句，即可在此自由浮动窗口即时译注。"
                    )
                }
            }
            .padding(14)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("translation.floatingCard")
    }
}
