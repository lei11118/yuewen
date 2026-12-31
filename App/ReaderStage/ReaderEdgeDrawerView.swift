import SwiftUI

/// 仅通过右侧边缘向内滑动手势呼出的超轻量化阅读控制抽屉（默认完全隐身，零常驻视觉噪音）。
public struct ReaderEdgeDrawerView: View {
    @Bindable public var reading: ReadingSession
    @Bindable public var writing: WritingSession
    public let onCloseDrawer: () -> Void
    public let onReturnHome: () -> Void
    public let onOpenPageScrubber: () -> Void
    public let onToggleInkDrawer: () -> Void
    public let onToggleRuler: () -> Void
    public let onOpenDocumentPicker: () -> Void
    public let onToggleSearch: () -> Void
    public let onToggleDictionary: () -> Void
    public let onToggleBackdropSettings: () -> Void
    public let onToggleTOC: () -> Void
    public let onToggleEPUBTypography: () -> Void
    public let memoryDueCount: Int
    public let onToggleMemorySpace: () -> Void
    public let onToggleOcclusionCapture: () -> Void

    private struct DrawerActionSpec: Identifiable {
        let id: String
        let accessID: String
        let title: String
        let icon: String
        let isActive: Bool
        let action: () -> Void
    }

    public init(
        reading: ReadingSession,
        writing: WritingSession,
        onCloseDrawer: @escaping () -> Void,
        onReturnHome: @escaping () -> Void,
        onOpenPageScrubber: @escaping () -> Void,
        onToggleInkDrawer: @escaping () -> Void,
        onToggleRuler: @escaping () -> Void,
        onOpenDocumentPicker: @escaping () -> Void,
        onToggleSearch: @escaping () -> Void,
        onToggleDictionary: @escaping () -> Void,
        onToggleBackdropSettings: @escaping () -> Void,
        onToggleTOC: @escaping () -> Void,
        onToggleEPUBTypography: @escaping () -> Void,
        memoryDueCount: Int = 0,
        onToggleMemorySpace: @escaping () -> Void = {},
        onToggleOcclusionCapture: @escaping () -> Void = {}
    ) {
        self.reading = reading
        self.writing = writing
        self.onCloseDrawer = onCloseDrawer
        self.onReturnHome = onReturnHome
        self.onOpenPageScrubber = onOpenPageScrubber
        self.onToggleInkDrawer = onToggleInkDrawer
        self.onToggleRuler = onToggleRuler
        self.onOpenDocumentPicker = onOpenDocumentPicker
        self.onToggleSearch = onToggleSearch
        self.onToggleDictionary = onToggleDictionary
        self.onToggleBackdropSettings = onToggleBackdropSettings
        self.onToggleTOC = onToggleTOC
        self.onToggleEPUBTypography = onToggleEPUBTypography
        self.memoryDueCount = memoryDueCount
        self.onToggleMemorySpace = onToggleMemorySpace
        self.onToggleOcclusionCapture = onToggleOcclusionCapture
    }

    private var drawerShape: ArchitecturalChamferShape {
        ArchitecturalChamferShape(
            topLeading: YuewenMath.fib13,
            topTrailing: 2,
            bottomTrailing: 2,
            bottomLeading: YuewenMath.fib8
        )
    }

    private var tileShape: ArchitecturalChamferShape {
        ArchitecturalChamferShape(
            topLeading: 0,
            topTrailing: YuewenMath.fib8,
            bottomTrailing: 0,
            bottomLeading: YuewenMath.fib5
        )
    }

    private var shortTitle: String {
        let raw = reading.currentDocumentTitle
        return raw.count <= 14 ? raw : String(raw.prefix(13)) + "…"
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            headerSection
            SwissRule(weight: 0.9, color: YuewenTheme.Colors.hairlineBorder)
            pageAndBookmarkSection
            actionGridSection
            Spacer(minLength: 4)
            returnHomeFooter
        }
        .padding(16)
        .frame(width: 284)
        .background(
            drawerShape
                .fill(YuewenTheme.Colors.porcelainSurface.opacity(0.96))
                .overlay(drawerShape.strokeBorder(YuewenTheme.Colors.strongBorder, lineWidth: 1.1))
                .shadow(color: Color.black.opacity(0.26), radius: 8, x: -3, y: 2)
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reader.edgeDrawer")
    }

    private var headerSection: some View {
        HStack(spacing: 8) {
            Rectangle()
                .fill(YuewenTheme.Colors.sunflowerGold)
                .frame(width: 3, height: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(shortTitle)
                    .font(YuewenFonts.displaySerif(size: 13.5, bold: true))
                    .foregroundStyle(YuewenTheme.Colors.primaryText)
                    .lineLimit(1)
                Text("ARCHIVAL READER · \(writing.workspaceTool.title)")
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(YuewenTheme.Colors.secondaryText)
            }
            Spacer(minLength: 4)
            Button {
                onCloseDrawer()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(YuewenTheme.Colors.primaryText)
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("收起控制抽屉")
            .accessibilityIdentifier("reader.edgeDrawer.closeBtn")
        }
    }

    private var pageAndBookmarkSection: some View {
        HStack(spacing: 8) {
            Button {
                onOpenPageScrubber()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "book.pages")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                    Text("P.\(reading.activePageIndex + 1)/\(max(1, reading.currentDocumentPageCount))")
                        .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(YuewenTheme.Colors.primaryText)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity)
                .background(
                    tileShape
                        .fill(YuewenTheme.Colors.botanicalVeil.opacity(0.75))
                        .overlay(tileShape.strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.9))
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("页码跳转与书签定位")
            .accessibilityIdentifier("reader.pageScrubberBtn")

            Button {
                reading.toggleCurrentPageBookmark()
            } label: {
                let isMarked = reading.currentBookmarks.contains(reading.activePageIndex)
                Image(systemName: isMarked ? "bookmark.fill" : "bookmark")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(isMarked ? YuewenTheme.Colors.sunflowerGold : YuewenTheme.Colors.primaryText)
                    .frame(width: 40, height: 34)
                    .background(
                        tileShape
                            .fill(YuewenTheme.Colors.botanicalVeil.opacity(0.75))
                            .overlay(tileShape.strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.9))
                    )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("书签")
            .accessibilityIdentifier("reader.bookmarkBtn")

            Button {
                reading.toggleRibbonPeekJump()
            } label: {
                let hasRibbon = (reading.ribbonPrimaryPageIndex != nil)
                Image(systemName: hasRibbon ? "bookmark.circle.fill" : "bookmark.circle")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(hasRibbon ? YuewenAtelierTokens.vermilionAmber : YuewenTheme.Colors.primaryText)
                    .frame(width: 40, height: 34)
                    .background(
                        tileShape
                            .fill(YuewenTheme.Colors.botanicalVeil.opacity(0.75))
                            .overlay(tileShape.strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.9))
                    )
            }
            .buttonStyle(.plain)
            .simultaneousGesture(
                LongPressGesture(minimumDuration: 0.45).onEnded { _ in
                    reading.pinCurrentPageAsPrimaryRibbon()
                }
            )
            .accessibilityLabel(reading.ribbonPrimaryPageIndex == nil ? "钉住丝带双位书签" : "丝带双位快速跳转")
            .accessibilityIdentifier("reader.ribbon.peek")
        }
    }

    private var actionSpecs: [DrawerActionSpec] {
        var list: [DrawerActionSpec] = [
            DrawerActionSpec(id: "ink", accessID: "capsule.petal.ink", title: "笔刷盒", icon: "paintbrush.pointed", isActive: writing.isInkDrawerOpen, action: onToggleInkDrawer),
            DrawerActionSpec(id: "occlusion", accessID: "capsule.petal.occlusion", title: "遮盖制卡", icon: "viewfinder.rectangular", isActive: writing.workspaceTool == .occlusionCapture, action: onToggleOcclusionCapture),
            DrawerActionSpec(id: "memory", accessID: "capsule.petal.memory", title: memoryDueCount > 0 ? "记忆空间(\(memoryDueCount))" : "记忆空间", icon: "brain.head.profile", isActive: false, action: onToggleMemorySpace),
            DrawerActionSpec(id: "ruler", accessID: "capsule.petal.ruler", title: "物理直尺", icon: "ruler", isActive: writing.rulerState.isVisible, action: onToggleRuler),
            DrawerActionSpec(id: "openFile", accessID: "capsule.petal.openFile", title: "打开资料", icon: "folder.badge.plus", isActive: false, action: onOpenDocumentPicker),
            DrawerActionSpec(id: "search", accessID: "capsule.petal.search", title: "全文检索", icon: "magnifyingglass", isActive: false, action: onToggleSearch),
            DrawerActionSpec(id: "dict", accessID: "capsule.petal.dict", title: "个人词典", icon: "character.book.closed", isActive: false, action: onToggleDictionary),
            DrawerActionSpec(id: "backdrop", accessID: "capsule.petal.backdrop", title: "纸感/设置", icon: "photo.artframe", isActive: false, action: onToggleBackdropSettings)
        ]
        if !reading.pdfOutlineItems.isEmpty {
            list.insert(
                DrawerActionSpec(id: "toc", accessID: "reader.tocBtn", title: "书目目录", icon: "list.bullet.indent", isActive: false, action: onToggleTOC),
                at: 3
            )
        }
        if reading.currentMediaFormat == .epub {
            list.insert(
                DrawerActionSpec(id: "typography", accessID: "epub.typographyToggle", title: "版心排印", icon: "textformat.size", isActive: false, action: onToggleEPUBTypography),
                at: 4
            )
        }
        return list
    }

    private var actionGridSection: some View {
        let cols = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]
        return LazyVGrid(columns: cols, spacing: 8) {
            ForEach(actionSpecs) { spec in
                actionTileButton(spec: spec)
            }
        }
    }

    private func actionTileButton(spec: DrawerActionSpec) -> some View {
        let fgIcon: Color = spec.isActive ? YuewenTheme.Colors.deskBackground : YuewenTheme.Colors.sunflowerGold
        let fgText: Color = spec.isActive ? YuewenTheme.Colors.deskBackground : YuewenTheme.Colors.primaryText
        let fill: Color = spec.isActive ? YuewenTheme.Colors.sunflowerGold : YuewenTheme.Colors.botanicalVeil.opacity(0.75)

        return Button(action: spec.action) {
            HStack(spacing: 7) {
                Image(systemName: spec.icon)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(fgIcon)
                Text(spec.title)
                    .font(YuewenFonts.humanistUI(size: 11.5, weight: .semibold))
                    .foregroundStyle(fgText)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 10)
            .background(
                tileShape
                    .fill(fill)
                    .overlay(tileShape.strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.9))
            )
            .contentShape(tileShape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(spec.title)
        .accessibilityIdentifier(spec.accessID)
    }

    private var returnHomeFooter: some View {
        Button {
            onReturnHome()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "house")
                    .font(.system(size: 13, weight: .semibold))
                Text("返回书斋主页")
                    .font(YuewenFonts.humanistUI(size: 12.5, weight: .bold))
            }
            .foregroundStyle(YuewenAtelierTokens.warmApricotPaper)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 11)
            .background(
                tileShape
                    .fill(YuewenAtelierTokens.deepAtelierEmerald)
                    .overlay(tileShape.strokeBorder(YuewenAtelierTokens.vermilionAmber.opacity(0.75), lineWidth: 1.0))
            )
            .contentShape(tileShape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("返回书斋")
        .accessibilityIdentifier("capsule.petal.home")
    }
}
