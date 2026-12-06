import PDFKit
import SwiftUI
import UIKit

enum ReaderInspectorTab: String, CaseIterable, Identifiable {
    case translateAndDict = "译注"
    case annotationsAndOcclusion = "批注遮挡"
    case ocrReview = "OCR 校对"
    var id: String { rawValue }
}

// MARK: - 顶部「金石手稿」全景刊头导航（释放 100% 横向纸面宽度）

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
            HStack(spacing: 10) {
                // 朱石印「跃」徽标 + 四大空间文字刊签
                HStack(spacing: 2) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(YuewenTheme.Colors.inkJade)
                            .frame(width: 26, height: 26)
                        Text("跃")
                            .font(.system(size: 13.5, weight: .bold, design: .serif))
                            .foregroundStyle(Color.white)
                    }
                    .padding(.trailing, 8)
                    .accessibilityHidden(true)

                    ForEach(YuewenAppSpace.allCases) { space in
                        let active = model.activeSpace == space
                        Button {
                            withAnimation(.easeInOut(duration: 0.16)) {
                                model.activeSpace = space
                            }
                        } label: {
                            VStack(spacing: 2) {
                                Text(space.title)
                                    .font(.system(size: 13.5, weight: active ? .bold : .medium, design: .serif))
                                    .foregroundStyle(active ? YuewenTheme.Colors.inkJade : YuewenTheme.Colors.secondaryText)
                                    .padding(.horizontal, 9)
                                    .padding(.top, 4)
                                Rectangle()
                                    .fill(active ? YuewenTheme.Colors.inkJade : Color.clear)
                                    .frame(width: 18, height: 2)
                            }
                            .frame(height: 34)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(space.title)
                        .accessibilityIdentifier("space.\(space.rawValue)")
                    }
                }

                // 仅在阅览空间展示多文档书签夹与阅读批注控制台
                if model.activeSpace == .reader {
                    Rectangle()
                        .fill(YuewenTheme.Colors.hairlineBorder)
                        .frame(width: 1, height: 20)
                        .padding(.horizontal, 2)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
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
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(YuewenTheme.Colors.inkJade)
                                    .frame(width: 26, height: 26)
                                    .background(YuewenTheme.Colors.elevatedCard, in: Circle())
                                    .overlay(Circle().strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.8))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("导入资料")
                            .accessibilityIdentifier("reader.importBtn")
                        }
                    }

                    Spacer(minLength: 4)

                    // 阅读 / 书写模式切换器
                    if model.currentMediaFormat == .pdf {
                        HStack(spacing: 2) {
                            Button {
                                withAnimation(.easeInOut(duration: 0.14)) {
                                    model.isAddingOcclusionMask = false
                                    model.workspaceTool = .readSelect
                                }
                            } label: {
                                Label("阅读", systemImage: "text.cursor")
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 5)
                                    .foregroundStyle(!isWritingMode ? Color.white : YuewenTheme.Colors.secondaryText)
                                    .background(!isWritingMode ? YuewenTheme.Colors.inkJade : Color.clear, in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("阅读模式")
                            .accessibilityIdentifier("reader.mode.read")

                            Button {
                                withAnimation(.easeInOut(duration: 0.14)) {
                                    if model.workspaceTool == .readSelect {
                                        model.workspaceTool = model.activePenSubBrush
                                    }
                                }
                            } label: {
                                Label("书写", systemImage: "pencil.tip")
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 5)
                                    .foregroundStyle(isWritingMode ? Color.white : YuewenTheme.Colors.secondaryText)
                                    .background(isWritingMode ? YuewenTheme.Colors.inkJade : Color.clear, in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("书写模式")
                            .accessibilityIdentifier("reader.mode.write")
                        }
                        .padding(2)
                        .background(YuewenTheme.Colors.elevatedCard, in: Capsule())
                        .overlay(Capsule().strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.8))
                    }

                    // 常驻可一键唤起/关闭「可拖拽缩放悬浮译卡」
                    Button {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            model.isFloatingTranslatorOpen.toggle()
                        }
                    } label: {
                        Label("悬浮译", systemImage: "character.bubble")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(model.isFloatingTranslatorOpen ? Color.white : YuewenTheme.Colors.inkJade)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(
                                model.isFloatingTranslatorOpen ? YuewenTheme.Colors.inkJade : YuewenTheme.Colors.elevatedCard,
                                in: Capsule()
                            )
                            .overlay(Capsule().strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.8))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("悬浮翻译窗")
                    .accessibilityIdentifier("reader.floatingTranslateToggle")

                    // 页码 / 缩放 / 目录 / 书签浮窗开关
                    Button {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            showingPagePopover.toggle()
                        }
                    } label: {
                        Text("\(model.activePageIndex + 1)/\(max(1, model.currentDocumentPageCount))")
                            .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(showingPagePopover ? Color.white : YuewenTheme.Colors.primaryText)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(
                                showingPagePopover ? YuewenTheme.Colors.sumiInk : YuewenTheme.Colors.elevatedCard,
                                in: Capsule()
                            )
                            .overlay(Capsule().strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.8))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("页码目录与缩放")
                    .accessibilityIdentifier("reader.pageJump")

                    // 书签收藏
                    Button {
                        model.toggleCurrentPageBookmark()
                    } label: {
                        Image(systemName: isBookmarked ? "bookmark.fill" : "bookmark")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(isBookmarked ? YuewenTheme.Colors.vermilionSeal : YuewenTheme.Colors.primaryText)
                            .frame(width: 28, height: 28)
                            .background(YuewenTheme.Colors.elevatedCard, in: Circle())
                            .overlay(Circle().strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.8))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("本页书签")
                    .accessibilityIdentifier("reader.bookmark")

                    // 右侧多功能抽屉
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            model.showingInspectorDrawer.toggle()
                        }
                    } label: {
                        Image(systemName: "sidebar.right")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(model.showingInspectorDrawer ? Color.white : YuewenTheme.Colors.primaryText)
                            .frame(width: 28, height: 28)
                            .background(
                                model.showingInspectorDrawer ? YuewenTheme.Colors.inkJade : YuewenTheme.Colors.elevatedCard,
                                in: Circle()
                            )
                            .overlay(Circle().strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.8))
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
                            withAnimation(.easeInOut(duration: 0.2)) {
                                model.isZenImmersionMode = true
                            }
                        } label: {
                            Label("专注阅读全屏", systemImage: "arrow.up.left.and.arrow.down.right")
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                            .frame(width: 28, height: 28)
                            .background(YuewenTheme.Colors.elevatedCard, in: Circle())
                            .overlay(Circle().strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.8))
                    }
                    .accessibilityLabel("更多功能")
                    .accessibilityIdentifier("reader.moreBtn")
                } else {
                    Spacer(minLength: 8)
                }

                // 全局检索与系统设置（全空间常驻可一键触达）
                HStack(spacing: 6) {
                    Button(action: onOpenSearch) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                            .frame(width: 28, height: 28)
                            .background(YuewenTheme.Colors.elevatedCard, in: Circle())
                            .overlay(Circle().strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.8))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("全局检索")
                    .accessibilityIdentifier("space.search")

                    Button(action: onOpenSettings) {
                        Image(systemName: "gearshape")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                            .frame(width: 28, height: 28)
                            .background(YuewenTheme.Colors.elevatedCard, in: Circle())
                            .overlay(Circle().strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.8))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("设置与备份")
                    .accessibilityIdentifier("space.settings")
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(YuewenTheme.Colors.paperSurface)

            YuewenDoubleHairline()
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
            Button(action: onSelect) {
                HStack(spacing: 5) {
                    Text(format == .epub ? "EPUB" : "PDF")
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .foregroundStyle(format == .epub ? YuewenTheme.Colors.inkJade : YuewenTheme.Colors.sumiInk)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(
                            (format == .epub ? YuewenTheme.Colors.inkJade : YuewenTheme.Colors.sumiInk).opacity(0.11),
                            in: RoundedRectangle(cornerRadius: 4)
                        )
                    Text(title)
                        .font(.system(size: 11.5, weight: isActive ? .semibold : .regular))
                        .lineLimit(1)
                        .frame(maxWidth: 145, alignment: .leading)
                }
                .foregroundStyle(isActive ? YuewenTheme.Colors.primaryText : YuewenTheme.Colors.secondaryText)
            }
            .buttonStyle(.plain)

            if let onClose {
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(isActive ? YuewenTheme.Colors.elevatedCard : Color.clear, in: Capsule())
        .overlay(Capsule().strokeBorder(isActive ? YuewenTheme.Colors.hairlineBorder : Color.clear, lineWidth: 0.75))
    }
}

struct YuewenCompactTabBar: View {
    @Bindable var model: PrototypeWorkspaceModel
    let onOpenSearch: () -> Void
    let onOpenSettings: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            ForEach(YuewenAppSpace.allCases) { space in
                let active = model.activeSpace == space
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        model.activeSpace = space
                    }
                } label: {
                    VStack(spacing: 2) {
                        Image(systemName: space.iconName)
                            .font(.system(size: 15, weight: active ? .semibold : .regular))
                        Text(space.title)
                            .font(.system(size: 10, weight: active ? .semibold : .medium, design: .serif))
                    }
                    .foregroundStyle(active ? YuewenTheme.Colors.inkJade : YuewenTheme.Colors.secondaryText)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(active ? YuewenTheme.Colors.inkJade.opacity(0.11) : Color.clear)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel(space.title)
                .accessibilityIdentifier("space.\(space.rawValue)")
            }

            Button(action: onOpenSearch) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(YuewenTheme.Colors.secondaryText)
                    .frame(width: 38, height: 38)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("全局检索")
            .accessibilityIdentifier("space.search")

            Button(action: onOpenSettings) {
                Image(systemName: "gearshape")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(YuewenTheme.Colors.secondaryText)
                    .frame(width: 38, height: 38)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("设置与备份")
            .accessibilityIdentifier("space.settings")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(YuewenTheme.Colors.paperSurface)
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
            Picker("导航分页", selection: $selectedTab) {
                ForEach(NavPopoverTab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)

            switch selectedTab {
            case .pageAndZoom:
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("第 \(Int(sliderValue)) / \(totalPages) 页")
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                        Spacer()
                        Text("缩放 \(Int(round(model.currentZoomScale * 100)))%")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(YuewenTheme.Colors.inkJade)
                    }

                    if totalPages > 1 {
                        Slider(value: $sliderValue, in: 1...Double(totalPages), step: 1) { editing in
                            if !editing { model.jumpToPage(Int(sliderValue) - 1) }
                        }
                        .tint(YuewenTheme.Colors.inkJade)
                    }

                    HStack(spacing: 8) {
                        Button("首页") { model.jumpToPage(0) }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                        Button("末页") { model.jumpToPage(totalPages - 1) }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                        Spacer()

                        Button("立即跳转") {
                            model.jumpToPage(Int(sliderValue) - 1)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(YuewenTheme.Colors.inkJade)
                        .controlSize(.small)
                    }

                    if model.currentMediaFormat == .pdf {
                        Divider()
                        Text("版面比例预设")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)

                        HStack(spacing: 6) {
                            zoomPresetButton("适应", scale: nil)
                            zoomPresetButton("100%", scale: 1.0)
                            zoomPresetButton("125%", scale: 1.25)
                            zoomPresetButton("150%", scale: 1.5)
                        }
                    }
                }

            case .outline:
                if model.currentMediaFormat == .epub, let book = model.currentEPUBBook {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(book.chapters) { ch in
                                Button {
                                    model.updateEPUBChapterLayer(chapterIndex: ch.index)
                                } label: {
                                    HStack {
                                        Text(ch.title)
                                            .font(.caption.weight(ch.index == model.activePageIndex ? .semibold : .regular))
                                            .foregroundStyle(ch.index == model.activePageIndex ? YuewenTheme.Colors.inkJade : YuewenTheme.Colors.primaryText)
                                            .lineLimit(1)
                                        Spacer()
                                    }
                                    .padding(.vertical, 6)
                                    .padding(.horizontal, 8)
                                }
                                .buttonStyle(.plain)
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
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(model.pdfOutlineItems) { item in
                                Button {
                                    model.jumpToPage(item.pageIndex)
                                } label: {
                                    HStack {
                                        Text(item.title)
                                            .font(.caption.weight(item.pageIndex == model.activePageIndex ? .semibold : .regular))
                                            .foregroundStyle(item.pageIndex == model.activePageIndex ? YuewenTheme.Colors.inkJade : YuewenTheme.Colors.primaryText)
                                            .lineLimit(1)
                                        Spacer()
                                        Text("P\(item.pageIndex + 1)")
                                            .font(.caption2.monospacedDigit())
                                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                    }
                                    .padding(.leading, CGFloat(item.level) * 12)
                                    .padding(.vertical, 5)
                                    .padding(.horizontal, 6)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

            case .bookmarks:
                let marks = model.currentBookmarks.sorted()
                HStack {
                    Text("已收藏页码 (\(marks.count))")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                    Spacer()
                    Button(model.currentBookmarks.contains(model.activePageIndex) ? "取消本页" : "收藏本页") {
                        model.toggleCurrentPageBookmark()
                    }
                    .font(.caption2.weight(.semibold))
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .tint(YuewenTheme.Colors.vermilionSeal)
                }

                if marks.isEmpty {
                    YuewenEmptyState(icon: "bookmark", title: "暂无书签", subtitle: "点击上方「收藏本页」或顶栏书签按钮标定重点页面。")
                } else {
                    ScrollView {
                        VStack(spacing: 6) {
                            ForEach(marks, id: \.self) { p in
                                Button {
                                    model.jumpToPage(p)
                                } label: {
                                    HStack {
                                        Image(systemName: "bookmark.fill")
                                            .font(.caption)
                                            .foregroundStyle(YuewenTheme.Colors.vermilionSeal)
                                        Text("第 \(p + 1) 页")
                                            .font(.caption.weight(.medium))
                                        Spacer()
                                        Image(systemName: "arrow.right")
                                            .font(.caption2)
                                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(YuewenTheme.Colors.paperSurface, in: RoundedRectangle(cornerRadius: 8))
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
        .font(.caption2.weight(.semibold))
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
        .background(isActive ? YuewenTheme.Colors.inkJade : YuewenTheme.Colors.paperSurface, in: Capsule())
        .overlay(Capsule().strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.7))
        .foregroundStyle(isActive ? Color.white : YuewenTheme.Colors.primaryText)
        .buttonStyle(.plain)
    }
}

// MARK: - 浮岛墨砚书写工具条（砚石色槽 + 极简排版，不遮正文）

struct BottomInkDock: View {
    @Bindable var model: PrototypeWorkspaceModel

    private let penBrushes: [WorkspaceTool] = [
        .neutralPen, .fountainPen, .graphitePencil, .highlighter, .eraser, .lasso
    ]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                HStack(spacing: 4) {
                    ForEach(penBrushes) { tool in
                        let selected = model.workspaceTool == tool && !model.isAddingOcclusionMask
                        Button {
                            model.isAddingOcclusionMask = false
                            model.workspaceTool = tool
                        } label: {
                            Image(systemName: tool.iconName)
                                .font(.system(size: 13.5, weight: selected ? .semibold : .regular))
                                .foregroundStyle(selected ? Color.white : YuewenTheme.Colors.primaryText)
                                .frame(width: 28, height: 28)
                                .background(selected ? YuewenTheme.Colors.inkJade : Color.clear, in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(tool.title)
                        .accessibilityIdentifier("inkDock.tool.\(tool.rawValue)")
                    }
                }

                Divider().frame(height: 16)

                // 实体墨池凹槽调色盘
                HStack(spacing: 5) {
                    ForEach(PrototypeWorkspaceModel.availableInkColors, id: \.hex) { item in
                        let active = model.brushHexColor.caseInsensitiveCompare(item.hex) == .orderedSame
                        let c = StrokeGeometryBuilder.simdColor(hex: item.hex, alpha: 1.0)
                        Button {
                            model.brushHexColor = item.hex
                        } label: {
                            ZStack {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(YuewenTheme.Colors.railSurface)
                                    .frame(width: 22, height: 22)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .strokeBorder(active ? YuewenTheme.Colors.inkJade : YuewenTheme.Colors.hairlineBorder, lineWidth: active ? 1.4 : 0.7)
                                    )
                                Circle()
                                    .fill(Color(red: Double(c.x), green: Double(c.y), blue: Double(c.z)))
                                    .frame(width: active ? 13 : 10, height: active ? 13 : 10)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(item.name)
                    }
                }

                // 线宽 3 档
                HStack(spacing: 3) {
                    ForEach(PrototypeWorkspaceModel.availableStrokeWeights, id: \.name) { item in
                        let active = abs(model.baseStrokeWidth - item.width) < 0.2
                        Button {
                            model.baseStrokeWidth = item.width
                        } label: {
                            Text(item.name)
                                .font(.system(size: 11, weight: active ? .semibold : .regular, design: .serif))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .background(active ? YuewenTheme.Colors.inkJade.opacity(0.14) : Color.clear, in: Capsule())
                                .foregroundStyle(active ? YuewenTheme.Colors.inkJade : YuewenTheme.Colors.secondaryText)
                        }
                        .buttonStyle(.plain)
                    }
                }

                Divider().frame(height: 16)

                Button {
                    model.isAddingOcclusionMask.toggle()
                } label: {
                    Label("遮挡", systemImage: "rectangle.dashed")
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .foregroundStyle(model.isAddingOcclusionMask ? Color.white : YuewenTheme.Colors.primaryText)
                        .background(
                            model.isAddingOcclusionMask ? YuewenTheme.Colors.inkJade : YuewenTheme.Colors.railSurface,
                            in: Capsule()
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("框选自由遮挡")
                .accessibilityIdentifier("reader.occlusionToggle")

                Button {
                    model.geometryAssistEnabled.toggle()
                } label: {
                    Image(systemName: "ruler")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(model.geometryAssistEnabled ? Color.white : YuewenTheme.Colors.primaryText)
                        .frame(width: 28, height: 28)
                        .background(
                            model.geometryAssistEnabled ? YuewenTheme.Colors.inkJade : YuewenTheme.Colors.railSurface,
                            in: Circle()
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("几何规整")
                .accessibilityIdentifier("reader.geometryToggle")

                Button {
                    model.allowFingerWriting.toggle()
                } label: {
                    Image(systemName: model.allowFingerWriting ? "hand.draw.fill" : "hand.raised.slash")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(model.allowFingerWriting ? YuewenTheme.Colors.scholarAmber : YuewenTheme.Colors.inkJade)
                        .frame(width: 28, height: 28)
                        .background(
                            (model.allowFingerWriting ? YuewenTheme.Colors.scholarAmber : YuewenTheme.Colors.inkJade).opacity(0.11),
                            in: Circle()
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
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(model.arcController.machine.isPresented ? Color.white : YuewenTheme.Colors.inkJade)
                        .frame(width: 28, height: 28)
                        .background(
                            model.arcController.machine.isPresented ? YuewenTheme.Colors.inkJade : YuewenTheme.Colors.inkJade.opacity(0.12),
                            in: Circle()
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("弧盘")
                .accessibilityIdentifier("reader.arcToggle")

                Divider().frame(height: 16)

                Button { model.undoStroke() } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 12.5, weight: .medium))
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(.plain)
                .disabled(!model.arcController.canUndo)
                .accessibilityLabel("撤销笔迹")
                .accessibilityIdentifier("reader.undoBtn")

                Button { model.redoStroke() } label: {
                    Image(systemName: "arrow.uturn.forward")
                        .font(.system(size: 12.5, weight: .medium))
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(.plain)
                .disabled(!model.arcController.canRedo)
                .accessibilityLabel("重做笔迹")
                .accessibilityIdentifier("reader.redoBtn")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
        }
        .fixedSize(horizontal: true, vertical: false)
        .background(YuewenTheme.frostedBarBackground(cornerRadius: 20))
    }
}

// MARK: - 右侧多功能抽屉（译注词典 + 书签遮挡 + 原图同屏 OCR 核校）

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
            Picker("抽屉分页", selection: $selectedTab) {
                ForEach(ReaderInspectorTab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .padding(12)

            Divider().overlay(YuewenTheme.Colors.hairlineBorder)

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

                HStack {
                    Text("最近收录词条")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                    Spacer()
                    Button("管理全部") { onOpenDictionary() }
                        .font(.caption.weight(.medium))
                }
                .padding(.top, 4)

                let entries = Array(model.translationEngine.savedEntries.prefix(6))
                if entries.isEmpty {
                    Text("暂无个人词典记录")
                        .font(.caption)
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                } else {
                    ForEach(entries) { entry in
                        YuewenPaperCard(cornerRadius: 10, padding: 10) {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(entry.wordOrPhrase)
                                        .font(.subheadline.weight(.semibold))
                                        .textSelection(.enabled)
                                    Text(entry.translation)
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(YuewenTheme.Colors.inkJade)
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
                    Text("页内自由遮挡")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Button {
                        model.workspaceTool = model.activePenSubBrush
                        model.isAddingOcclusionMask.toggle()
                    } label: {
                        Label(model.isAddingOcclusionMask ? "完成框选" : "框选新增", systemImage: "rectangle.dashed")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .tint(YuewenTheme.Colors.inkJade)
                }

                let pageMasks = model.memoryManager.occlusionsForPage(
                    documentFingerprint: model.currentDocumentFingerprint,
                    pageIndex: model.activePageIndex
                )
                if pageMasks.isEmpty {
                    YuewenPaperCard(cornerRadius: 10, padding: 12) {
                        Text("点击「框选新增」后，直接在左侧文档页拖拽画框即可生成遮挡记忆卡片。")
                            .font(.caption)
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                    }
                } else {
                    ForEach(pageMasks) { mask in
                        YuewenPaperCard(cornerRadius: 10, padding: 10) {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(mask.label)
                                        .font(.caption.weight(.semibold))
                                    Text("位置 \(Int(mask.normalizedX * 100))%, \(Int(mask.normalizedY * 100))%")
                                        .font(.caption2)
                                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                }
                                Spacer()
                                Button("制卡") {
                                    model.openOrCreateMemoryCardForOcclusion(mask)
                                }
                                .font(.caption2.weight(.medium))
                                .buttonStyle(.bordered)
                                .controlSize(.mini)

                                Button(role: .destructive) {
                                    model.removeOcclusionMask(id: mask.id)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.caption)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                Divider()

                Text("文档书签 (\(model.currentBookmarks.count))")
                    .font(.subheadline.weight(.semibold))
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
                                Image(systemName: "bookmark.fill")
                                    .foregroundStyle(YuewenTheme.Colors.vermilionSeal)
                                Text("第 \(p + 1) 页")
                                    .font(.caption.weight(.medium))
                                Spacer()
                                Image(systemName: "arrow.right")
                                    .font(.caption2)
                                    .foregroundStyle(YuewenTheme.Colors.secondaryText)
                            }
                            .padding(.vertical, 6)
                            .padding(.horizontal, 10)
                            .background(YuewenTheme.Colors.elevatedCard, in: RoundedRectangle(cornerRadius: 8))
                        }
                        .buttonStyle(.plain)
                    }
                }

                Divider()

                HStack(spacing: 8) {
                    Button("导出含批注 PDF", action: onExportMergedPDF)
                        .buttonStyle(.bordered)
                        .font(.caption)
                    Button("导出 JSON", action: onExportAnnotationsJSON)
                        .buttonStyle(.bordered)
                        .font(.caption)
                }
            }
            .padding(12)
        }
    }

    private var inlineOCRPane: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("第 \(model.activePageIndex + 1) 页文本校对")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if let layer = model.currentPageLayer {
                    YuewenBadge(layer.sourceKind == .visionOCR ? "OCR 识别" : "原生文字层")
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
                        .font(.caption2.weight(.medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)

                Button {
                    model.clearOCRCorrectionForCurrentPage()
                    syncOCRDraft()
                    ocrSavedNotice = false
                } label: {
                    Text("还原原文")
                        .font(.caption2.weight(.medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)

                Button {
                    UIPasteboard.general.string = ocrDraftText
                    ocrSavedNotice = true
                } label: {
                    Text("复制")
                        .font(.caption2.weight(.medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)

                Spacer()

                Text("\(ocrDraftText.count) 字符")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(YuewenTheme.Colors.secondaryText)
            }

            TextEditor(text: $ocrDraftText)
                .font(.callout)
                .padding(8)
                .background(YuewenTheme.Colors.elevatedCard, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.7))

            HStack {
                if ocrSavedNotice {
                    Text("已生效")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(YuewenTheme.Colors.sageVerified)
                }
                Spacer()
                Button("应用并保存") {
                    model.saveManualOCRCorrection(text: ocrDraftText, forPageIndex: model.activePageIndex)
                    ocrSavedNotice = true
                }
                .buttonStyle(.borderedProminent)
                .tint(YuewenTheme.Colors.inkJade)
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

// MARK: - 「旁注词笺」可自由输入 / 可自由选择复制的悬浮译注核心内容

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
            VStack(alignment: .leading, spacing: 11) {
                // 随时手输/粘贴自由翻译入口（保证“悬浮翻译随时可用”）
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.caption)
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                    TextField("输入或粘贴词句直接翻译...", text: $manualQueryText)
                        .font(.caption)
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
                        .font(.caption2.weight(.bold))
                        .buttonStyle(.borderedProminent)
                        .tint(YuewenTheme.Colors.inkJade)
                        .controlSize(.mini)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(YuewenTheme.Colors.paperSurface, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.7))

                if let sel = model.activeSelection {
                    // 头部：衬线大词条（支持直接拖拽选字复制）+ 朗读 + 复制 + 粒度切换
                    HStack(alignment: .top, spacing: 8) {
                        Rectangle()
                            .fill(YuewenTheme.Colors.inkJade)
                            .frame(width: 3, height: 24)
                            .padding(.top, 2)

                        Text(sel.selectedNormalizedText)
                            .font(.system(size: 18, weight: .bold, design: .serif))
                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                            .textSelection(.enabled)

                        Button {
                            model.speakSelectionText(sel.selectedNormalizedText)
                        } label: {
                            Image(systemName: "speaker.wave.2.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(YuewenTheme.Colors.inkJade)
                                .frame(width: 24, height: 24)
                                .background(YuewenTheme.Colors.inkJade.opacity(0.11), in: Circle())
                        }
                        .buttonStyle(.plain)

                        Spacer(minLength: 4)

                        Picker("粒度", selection: Binding(
                            get: { model.selectionGranularity },
                            set: { model.updateGranularity($0) }
                        )) {
                            Text("词").tag(SelectionGranularity.word)
                            Text("短").tag(SelectionGranularity.phrase)
                            Text("句").tag(SelectionGranularity.sentence)
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 108)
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
                                .foregroundStyle(YuewenTheme.Colors.vermilionSeal)
                                .textSelection(.enabled)
                            HStack(spacing: 8) {
                                Button("重试") { Task { await model.translateCurrentSelection() } }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                Button("配置引擎", action: onOpenEngineSettings)
                                    .buttonStyle(.borderedProminent)
                                    .tint(YuewenTheme.Colors.inkJade)
                                    .controlSize(.small)
                            }
                        }
                    } else if let res = model.translationResult {
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 6) {
                                if let pos = res.partOfSpeech, !pos.isEmpty {
                                    YuewenBadge(pos, tint: YuewenTheme.Colors.inkJade)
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
                                    HStack(spacing: 2) {
                                        Text(model.targetLanguage)
                                            .font(.caption2.weight(.medium))
                                        Image(systemName: "chevron.down")
                                            .font(.system(size: 8))
                                    }
                                    .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(YuewenTheme.Colors.paperSurface, in: Capsule())
                                }
                            }

                            SelectableEditorialTextView(
                                text: res.primaryTranslation,
                                font: .systemFont(ofSize: 16.5, weight: .semibold),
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

                    // 动作印章栏
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            Button {
                                UIPasteboard.general.string = model.translationResult?.primaryTranslation ?? sel.selectedNormalizedText
                                actionNotice = "已复制译文"
                            } label: {
                                Label("复制", systemImage: "doc.on.doc")
                                    .font(.caption.weight(.medium))
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                            Button {
                                model.addHighlightFromCurrentSelection()
                                actionNotice = "已高亮原文"
                            } label: {
                                Label("高亮", systemImage: "highlighter")
                                    .font(.caption.weight(.medium))
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                            Button {
                                model.saveCurrentTranslationToDictionary()
                                actionNotice = "已存入词典"
                            } label: {
                                Label("词典", systemImage: "bookmark")
                                    .font(.caption.weight(.semibold))
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(YuewenTheme.Colors.inkJade)
                            .controlSize(.small)
                            .disabled(model.translationResult == nil)
                            .accessibilityIdentifier("translation.saveDict")

                            Button {
                                if model.captureSelectionAsKnowledgeNode() != nil {
                                    actionNotice = "已创建智库节点"
                                }
                            } label: {
                                Label("智库", systemImage: "point.3.connected.trianglepath.dotted")
                                    .font(.caption.weight(.medium))
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .accessibilityIdentifier("translation.saveKnowledge")

                            Button {
                                if model.createMemoryCardFromSelection() != nil {
                                    actionNotice = "已加入复习卡"
                                }
                            } label: {
                                Label("记忆", systemImage: "brain.head.profile")
                                    .font(.caption.weight(.medium))
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .accessibilityIdentifier("translation.saveMemory")
                        }
                    }

                    if let actionNotice {
                        Text(actionNotice)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(YuewenTheme.Colors.inkJade)
                    }

                    // 展开所在上下文原句（例句文本同样完全可选中拖拽划词再查）
                    Button {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            showDetails.toggle()
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(showDetails ? "收起语境详情" : "查看所在语境与更多释义")
                            Image(systemName: showDetails ? "chevron.up" : "chevron.down")
                        }
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("translation.expandToggle")

                    if showDetails {
                        VStack(alignment: .leading, spacing: 8) {
                            let ctx = model.ocrCorrectionsByPage[sel.pageIndex]?.correctedText ?? sel.contextSentence
                            if !ctx.isEmpty {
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
                                .background(YuewenTheme.Colors.paperSurface, in: RoundedRectangle(cornerRadius: 8))
                            }
                            if sel.sourceKind == .visionOCR || model.ocrCorrectionsByPage[sel.pageIndex] != nil {
                                Button("在右侧校对本页 OCR") { onOpenOCRInDrawer() }
                                    .font(.caption2.weight(.medium))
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
                                    .font(.caption2)
                                    .foregroundStyle(YuewenTheme.Colors.secondaryText.opacity(0.8))
                            }
                        }
                    }
                } else {
                    YuewenEmptyState(
                        icon: "character.bubble",
                        title: "拖动选中文本或直接上方输入",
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
