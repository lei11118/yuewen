import PDFKit
import SwiftUI
import UIKit

enum ReaderInspectorTab: String, CaseIterable, Identifiable {
    case translateAndDict = "译注"
    case annotationsAndOcclusion = "批注遮挡"
    case ocrReview = "OCR 校对"
    var id: String { rawValue }
}

// MARK: - 左侧极简工作室导航栏 & 窄屏底部导航条

struct YuewenAtelierRail: View {
    @Bindable var model: PrototypeWorkspaceModel
    let onOpenSearch: () -> Void
    let onOpenSettings: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(YuewenTheme.Colors.inkJade.opacity(0.14))
                    .frame(width: 34, height: 34)
                Text("跃")
                    .font(.system(size: 16, weight: .bold, design: .serif))
                    .foregroundStyle(YuewenTheme.Colors.inkJade)
            }
            .padding(.top, 12)
            .accessibilityHidden(true)

            VStack(spacing: 6) {
                ForEach(YuewenAppSpace.allCases) { space in
                    let active = model.activeSpace == space
                    Button {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            model.activeSpace = space
                        }
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: space.iconName)
                                .font(.system(size: 16, weight: active ? .semibold : .regular))
                            Text(space.title)
                                .font(.system(size: 10, weight: active ? .semibold : .medium))
                        }
                        .foregroundStyle(active ? YuewenTheme.Colors.inkJade : YuewenTheme.Colors.secondaryText)
                        .frame(width: 44, height: 46)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(active ? YuewenTheme.Colors.inkJade.opacity(0.12) : Color.clear)
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(space.title)
                    .accessibilityIdentifier("space.\(space.rawValue)")
                }
            }

            Spacer()

            VStack(spacing: 8) {
                Button(action: onOpenSearch) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                        .frame(width: 40, height: 38)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("全局检索")
                .accessibilityIdentifier("space.search")

                Button(action: onOpenSettings) {
                    Image(systemName: "gearshape")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                        .frame(width: 40, height: 38)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("设置与备份")
                .accessibilityIdentifier("space.settings")
            }
            .padding(.bottom, 14)
        }
        .frame(width: 54)
        .background(YuewenTheme.Colors.railSurface)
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
                            .font(.system(size: 10, weight: active ? .semibold : .medium))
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
        .background(YuewenTheme.Colors.railSurface)
    }
}

// MARK: - 阅览单一数据源顶栏

struct ReaderTopStrip: View {
    @Bindable var model: PrototypeWorkspaceModel
    @Binding var showingPagePopover: Bool
    let onOpenImporter: () -> Void
    let onOpenDictionary: () -> Void
    let onOpenOCRInDrawer: () -> Void
    let onExportMergedPDF: () -> Void
    let onExportAnnotationsJSON: () -> Void

    private var isBookmarked: Bool {
        model.currentBookmarks.contains(model.activePageIndex)
    }

    private var isWritingMode: Bool {
        model.workspaceTool != .readSelect
    }

    var body: some View {
        HStack(spacing: 10) {
            // 文档多标签与快速导入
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
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(YuewenTheme.Colors.inkJade)
                            .frame(width: 28, height: 28)
                            .background(YuewenTheme.Colors.paperSurface, in: Circle())
                            .overlay(Circle().strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.7))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("导入资料")
                    .accessibilityIdentifier("reader.importBtn")
                }
            }

            Spacer(minLength: 8)

            // 二元模式分段器：阅读取词 vs 批注书写
            if model.currentMediaFormat == .pdf {
                HStack(spacing: 2) {
                    Button {
                        withAnimation(.easeInOut(duration: 0.14)) {
                            model.isAddingOcclusionMask = false
                            model.workspaceTool = .readSelect
                        }
                    } label: {
                        Label("阅读", systemImage: "text.cursor")
                            .font(.system(size: 12, weight: .semibold))
                            .padding(.horizontal, 10)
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
                            .font(.system(size: 12, weight: .semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .foregroundStyle(isWritingMode ? Color.white : YuewenTheme.Colors.secondaryText)
                            .background(isWritingMode ? YuewenTheme.Colors.inkJade : Color.clear, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("书写模式")
                    .accessibilityIdentifier("reader.mode.write")
                }
                .padding(2)
                .background(YuewenTheme.Colors.paperSurface, in: Capsule())
                .overlay(Capsule().strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.7))
            }

            // 页码快速跳转 Popover
            Button {
                showingPagePopover.toggle()
            } label: {
                Text("\(model.activePageIndex + 1)/\(max(1, model.currentDocumentPageCount))")
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(YuewenTheme.Colors.primaryText)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(YuewenTheme.Colors.paperSurface, in: Capsule())
                    .overlay(Capsule().strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.7))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("页面跳转")
            .accessibilityIdentifier("reader.pageJump")
            .popover(isPresented: $showingPagePopover, arrowEdge: .top) {
                PageJumpAndBookmarksPopover(model: model, isPresented: $showingPagePopover)
            }

            // 书签开关
            Button {
                model.toggleCurrentPageBookmark()
            } label: {
                Image(systemName: isBookmarked ? "bookmark.fill" : "bookmark")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(isBookmarked ? YuewenTheme.Colors.vermilionSeal : YuewenTheme.Colors.secondaryText)
                    .frame(width: 30, height: 28)
                    .background(YuewenTheme.Colors.paperSurface, in: Circle())
                    .overlay(Circle().strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.7))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("当前页书签")
            .accessibilityIdentifier("reader.bookmark")

            // 侧栏抽屉开关
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    model.showingInspectorDrawer.toggle()
                }
            } label: {
                Image(systemName: "sidebar.right")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(model.showingInspectorDrawer ? Color.white : YuewenTheme.Colors.primaryText)
                    .frame(width: 32, height: 28)
                    .background(
                        model.showingInspectorDrawer ? YuewenTheme.Colors.inkJade : YuewenTheme.Colors.paperSurface,
                        in: Capsule()
                    )
                    .overlay(Capsule().strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.7))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("侧栏抽屉")
            .accessibilityIdentifier("reader.inspectorToggle")

            // 更多（样本切换、同屏 OCR、词典、导出、沉浸全屏）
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
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(YuewenTheme.Colors.primaryText)
                    .frame(width: 30, height: 28)
                    .background(YuewenTheme.Colors.paperSurface, in: Circle())
                    .overlay(Circle().strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.7))
            }
            .accessibilityLabel("更多功能")
            .accessibilityIdentifier("reader.moreBtn")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(YuewenTheme.Colors.railSurface.opacity(0.92))
    }

    private func docTitleChip(
        title: String,
        isActive: Bool,
        format: DocumentMediaFormat,
        onSelect: @escaping () -> Void,
        onClose: (() -> Void)?
    ) -> some View {
        HStack(spacing: 6) {
            Button(action: onSelect) {
                HStack(spacing: 6) {
                    Text(format == .epub ? "EPUB" : "PDF")
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .foregroundStyle(format == .epub ? YuewenTheme.Colors.inkJade : YuewenTheme.Colors.sumiInk)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(
                            (format == .epub ? YuewenTheme.Colors.inkJade : YuewenTheme.Colors.sumiInk).opacity(0.11),
                            in: Capsule()
                        )
                    Text(title)
                        .font(.system(size: 12, weight: isActive ? .semibold : .regular))
                        .lineLimit(1)
                        .frame(maxWidth: 180, alignment: .leading)
                }
            }
            .buttonStyle(.plain)

            if let onClose {
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                }
                .buttonStyle(.plain)
            }
        }
        .foregroundStyle(isActive ? YuewenTheme.Colors.primaryText : YuewenTheme.Colors.secondaryText)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(isActive ? YuewenTheme.Colors.elevatedCard : YuewenTheme.Colors.paperSurface.opacity(0.6), in: Capsule())
        .overlay(
            Capsule().strokeBorder(
                isActive ? YuewenTheme.Colors.inkJade.opacity(0.32) : YuewenTheme.Colors.hairlineBorder,
                lineWidth: 0.8
            )
        )
    }
}

// MARK: - 页码与书签内联弹出面板（零阻断页面阅读）

private enum NavPopoverTab: String, CaseIterable, Identifiable {
    case pageAndZoom = "页码缩放"
    case outline = "目录"
    case bookmarks = "书签"
    var id: String { rawValue }
}

private struct PageJumpAndBookmarksPopover: View {
    @Bindable var model: PrototypeWorkspaceModel
    @Binding var isPresented: Bool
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
                VStack(alignment: .leading, spacing: 10) {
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

                    HStack(spacing: 6) {
                        Button("首页") {
                            model.jumpToPage(0)
                            isPresented = false
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button("末页") {
                            model.jumpToPage(totalPages - 1)
                            isPresented = false
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Spacer()

                        Button("前往") {
                            model.jumpToPage(Int(sliderValue) - 1)
                            isPresented = false
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(YuewenTheme.Colors.inkJade)
                        .controlSize(.small)
                    }

                    if model.currentMediaFormat == .pdf {
                        Divider()
                        Text("页面视图比例")
                            .font(.caption.weight(.medium))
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
                                    isPresented = false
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
                    .frame(maxHeight: 220)
                } else if model.pdfOutlineItems.isEmpty {
                    YuewenEmptyState(
                        icon: "list.bullet.indent",
                        title: "无内嵌目录大纲",
                        subtitle: "该 PDF 未包含书签目录树，可使用页码滑块与书签定位。"
                    )
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(model.pdfOutlineItems) { item in
                                Button {
                                    model.jumpToPage(item.pageIndex)
                                    isPresented = false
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
                    .frame(maxHeight: 220)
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
                    YuewenEmptyState(icon: "bookmark", title: "暂无书签", subtitle: "点击上方「收藏本页」或顶栏书签图标标记重点页面。")
                } else {
                    ScrollView {
                        VStack(spacing: 6) {
                            ForEach(marks, id: \.self) { p in
                                Button {
                                    model.jumpToPage(p)
                                    isPresented = false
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
                    .frame(maxHeight: 190)
                }
            }
        }
        .padding(14)
        .frame(width: 310)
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
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity)
        .background(isActive ? YuewenTheme.Colors.inkJade : YuewenTheme.Colors.paperSurface, in: Capsule())
        .overlay(Capsule().strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.7))
        .foregroundStyle(isActive ? Color.white : YuewenTheme.Colors.primaryText)
        .buttonStyle(.plain)
    }
}

// MARK: - 底部极简书写微坞（不遮挡正文首行，单一笔具来源协同弧盘）

struct BottomInkDock: View {
    @Bindable var model: PrototypeWorkspaceModel

    private let penBrushes: [WorkspaceTool] = [
        .neutralPen, .fountainPen, .graphitePencil, .highlighter, .eraser, .lasso
    ]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                // 笔种快切
                HStack(spacing: 4) {
                    ForEach(penBrushes) { tool in
                        let selected = model.workspaceTool == tool && !model.isAddingOcclusionMask
                        Button {
                            model.isAddingOcclusionMask = false
                            model.workspaceTool = tool
                        } label: {
                            Image(systemName: tool.iconName)
                                .font(.system(size: 14, weight: selected ? .semibold : .regular))
                                .foregroundStyle(selected ? Color.white : YuewenTheme.Colors.primaryText)
                                .frame(width: 28, height: 28)
                                .background(selected ? YuewenTheme.Colors.inkJade : Color.clear, in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(tool.title)
                        .accessibilityIdentifier("inkDock.tool.\(tool.rawValue)")
                    }
                }

                Divider().frame(height: 18)

                // 高辨识墨水色点
                HStack(spacing: 6) {
                    ForEach(PrototypeWorkspaceModel.availableInkColors, id: \.hex) { item in
                        let active = model.brushHexColor.caseInsensitiveCompare(item.hex) == .orderedSame
                        let c = StrokeGeometryBuilder.simdColor(hex: item.hex, alpha: 1.0)
                        Button {
                            model.brushHexColor = item.hex
                        } label: {
                            Circle()
                                .fill(Color(red: Double(c.x), green: Double(c.y), blue: Double(c.z)))
                                .frame(width: active ? 19 : 15, height: active ? 19 : 15)
                                .overlay(
                                    Circle().strokeBorder(
                                        active ? YuewenTheme.Colors.elevatedCard : Color.clear,
                                        lineWidth: 2
                                    )
                                )
                                .overlay(
                                    Circle().strokeBorder(
                                        active ? YuewenTheme.Colors.inkJade : Color.black.opacity(0.12),
                                        lineWidth: active ? 1.6 : 0.6
                                    )
                                )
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
                                .font(.system(size: 11, weight: active ? .semibold : .regular))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .background(active ? YuewenTheme.Colors.inkJade.opacity(0.14) : Color.clear, in: Capsule())
                                .foregroundStyle(active ? YuewenTheme.Colors.inkJade : YuewenTheme.Colors.secondaryText)
                        }
                        .buttonStyle(.plain)
                    }
                }

                Divider().frame(height: 18)

                // 页面真实自由遮挡框选切换
                Button {
                    model.isAddingOcclusionMask.toggle()
                } label: {
                    Label("遮挡", systemImage: "rectangle.dashed")
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .foregroundStyle(model.isAddingOcclusionMask ? Color.white : YuewenTheme.Colors.primaryText)
                        .background(
                            model.isAddingOcclusionMask ? YuewenTheme.Colors.inkJade : Color.clear,
                            in: Capsule()
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("框选自由遮挡")
                .accessibilityIdentifier("reader.occlusionToggle")

                // 几何图形规整开关
                Button {
                    model.geometryAssistEnabled.toggle()
                } label: {
                    Image(systemName: "ruler")
                        .font(.system(size: 13, weight: .medium))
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

                // 防误触 / 仅 Pencil 开关
                Button {
                    model.allowFingerWriting.toggle()
                } label: {
                    Image(systemName: model.allowFingerWriting ? "hand.draw.fill" : "hand.raised.slash")
                        .font(.system(size: 13, weight: .medium))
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

                // 弧形工具盘快捷唤起
                Button {
                    let b = model.arcController.containerBounds
                    let anchor = CGPoint(x: max(180, b.width * 0.68), y: max(250, b.height - 215))
                    model.arcController.toggle(at: anchor, within: b)
                } label: {
                    Image(systemName: "circle.dashed")
                        .font(.system(size: 14, weight: .semibold))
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

                Divider().frame(height: 18)

                Button { model.undoStroke() } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 13, weight: .medium))
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(.plain)
                .disabled(!model.strokeEditor.canUndo)
                .accessibilityLabel("撤销笔迹")
                .accessibilityIdentifier("reader.undoBtn")

                Button { model.redoStroke() } label: {
                    Image(systemName: "arrow.uturn.forward")
                        .font(.system(size: 13, weight: .medium))
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(.plain)
                .disabled(!model.strokeEditor.canRedo)
                .accessibilityLabel("重做笔迹")
                .accessibilityIdentifier("reader.redoBtn")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
        }
        .fixedSize(horizontal: true, vertical: false)
        .background(YuewenTheme.frostedBarBackground(cornerRadius: 22))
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
                if model.activeSelection != nil {
                    FloatingTranslationCardView(
                        model: model,
                        embeddedInDrawer: true,
                        onOpenEngineSettings: onOpenEngineSettings,
                        onOpenOCRInDrawer: { selectedTab = .ocrReview }
                    )
                } else {
                    YuewenPaperCard {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("语境译注与摘录")
                                .font(.subheadline.weight(.semibold))
                            Text("点选「阅读」模式下的任意单词、短语或句子，即可获得结合局部语境的翻译，并一键收录词典、制卡或关联至智库。")
                                .font(.caption)
                                .foregroundStyle(YuewenTheme.Colors.secondaryText)
                        }
                    }
                }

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
                            VStack(alignment: .leading, spacing: 3) {
                                HStack {
                                    Text(entry.wordOrPhrase)
                                        .font(.subheadline.weight(.semibold))
                                    Text(entry.translation)
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(YuewenTheme.Colors.inkJade)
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
                                    Text(entry.contextSentence)
                                        .font(.caption2)
                                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                        .lineLimit(2)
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

// MARK: - 轻量化分层悬浮翻译卡（§9.8：默认精简，语境按需展开，点击空白关闭）

struct FloatingTranslationCardView: View {
    @Bindable var model: PrototypeWorkspaceModel
    var embeddedInDrawer: Bool = false
    let onOpenEngineSettings: () -> Void
    let onOpenOCRInDrawer: () -> Void

    @State private var showDetails: Bool = false
    @State private var actionNotice: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // 顶部：原文词条 + 发音 + 粒度 + 语向 + 关闭
            HStack(alignment: .center, spacing: 8) {
                Text(model.activeSelection?.selectedNormalizedText ?? "")
                    .font(.headline)
                    .foregroundStyle(YuewenTheme.Colors.primaryText)
                    .lineLimit(2)

                Button {
                    if let txt = model.activeSelection?.selectedNormalizedText {
                        model.speakSelectionText(txt)
                    }
                } label: {
                    Image(systemName: "speaker.wave.2.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(YuewenTheme.Colors.inkJade)
                        .frame(width: 26, height: 26)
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
                .frame(width: 112)

                if !embeddedInDrawer {
                    Button {
                        model.dismissActiveTranslation()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                            .frame(width: 24, height: 24)
                            .background(YuewenTheme.Colors.railSurface, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("关闭译卡")
                    .accessibilityIdentifier("translation.dismiss")
                }
            }

            // 翻译主译义（首屏核心）
            if model.isTranslating {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("正在语境解析...")
                        .font(.callout)
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                }
                .padding(.vertical, 4)
            } else if let err = model.translationErrorMessage {
                VStack(alignment: .leading, spacing: 6) {
                    Text(err)
                        .font(.caption)
                        .foregroundStyle(YuewenTheme.Colors.vermilionSeal)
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
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        if let pos = res.partOfSpeech, !pos.isEmpty {
                            YuewenBadge(pos, tint: YuewenTheme.Colors.inkJade)
                        }
                        if let phonetic = res.phonetic, !phonetic.isEmpty {
                            Text(phonetic)
                                .font(.caption.monospaced())
                                .foregroundStyle(YuewenTheme.Colors.secondaryText)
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
                            .background(YuewenTheme.Colors.railSurface, in: Capsule())
                        }
                    }

                    Text(res.primaryTranslation)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(YuewenTheme.Colors.primaryText)

                    if let note = res.senseNote, !note.isEmpty {
                        Text(note)
                            .font(.caption)
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                    }
                }
            }

            // 单行紧凑学习闭环操作栏
            HStack(spacing: 6) {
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

            if let actionNotice {
                Text(actionNotice)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(YuewenTheme.Colors.inkJade)
            }

            // 按需展开细节（上下文语境、其他释义、OCR 修正入口、引擎信息）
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
                VStack(alignment: .leading, spacing: 6) {
                    if let sel = model.activeSelection {
                        let ctx = model.ocrCorrectionsByPage[sel.pageIndex]?.correctedText ?? sel.contextSentence
                        if !ctx.isEmpty {
                            Text(ctx)
                                .font(.caption)
                                .foregroundStyle(YuewenTheme.Colors.primaryText)
                                .padding(8)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(YuewenTheme.Colors.railSurface, in: RoundedRectangle(cornerRadius: 8))
                        }
                        if sel.sourceKind == .visionOCR || model.ocrCorrectionsByPage[sel.pageIndex] != nil {
                            Button("在右侧校对本页 OCR") { onOpenOCRInDrawer() }
                                .font(.caption2.weight(.medium))
                        }
                    }

                    if let res = model.translationResult {
                        if !res.otherMeanings.isEmpty {
                            Text("其他释义：\(res.otherMeanings.joined(separator: "；"))")
                                .font(.caption2)
                                .foregroundStyle(YuewenTheme.Colors.secondaryText)
                        }
                        if !res.relatedPhrases.isEmpty {
                            Text("常见搭配：\(res.relatedPhrases.joined(separator: "；"))")
                                .font(.caption2)
                                .foregroundStyle(YuewenTheme.Colors.secondaryText)
                        }
                        Text("\(res.engineName) · \(res.mode.badgeTitle)")
                            .font(.caption2)
                            .foregroundStyle(YuewenTheme.Colors.secondaryText.opacity(0.8))
                    }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: embeddedInDrawer ? .infinity : 390)
        .background(YuewenTheme.cardBackground(cornerRadius: 16))
        .shadow(color: Color.black.opacity(0.11), radius: 14, y: 5)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("translation.floatingCard")
    }
}
