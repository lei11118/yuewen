import SwiftUI
import UIKit

private enum LibraryCategoryFilter: Hashable, Identifiable {
    case all
    case pdf
    case epub
    case folder(String)

    var id: String {
        switch self {
        case .all: return "all"
        case .pdf: return "pdf"
        case .epub: return "epub"
        case .folder(let name): return "folder:\(name)"
        }
    }

    var title: String {
        switch self {
        case .all: return "全部"
        case .pdf: return "册子"
        case .epub: return "书卷"
        case .folder(let name): return name
        }
    }

    var symbolName: String {
        switch self {
        case .all: return "square.grid.2x2"
        case .pdf: return "doc.on.doc"
        case .epub: return "book.closed"
        case .folder: return "folder"
        }
    }
}

private struct CuratedSampleBook: Identifiable {
    let id: String
    let accessibilityID: String
    let title: String
    let subtitle: String
    let format: DocumentMediaFormat
    let categoryLabel: String
    let accent: Color

    var visualKind: BookVisualKind {
        format == .epub ? .boundVolume : .sheafOfPages
    }

    var coverRequest: BookCoverRequest {
        switch id {
        case "multiPage":
            return .builtInMultiPagePDF(title: title)
        case "singleColumn":
            return .bundledFixture(name: "clean_single_column", title: title)
        case "twoColumn":
            return .bundledFixture(name: "two_column_academic", title: title)
        default:
            return .builtInDemoEPUB(title: title, author: "Yuewen Editorial Press")
        }
    }
}

/// 跃文 V7.2 · 极简植物艺术书斋首页：
/// - 典雅宋楷与人文西文排印，清晰分明的 Claude 式色阶堆叠与 1pt 边界；
/// - 摒弃机械格式文字标签，直接以「一沓散页册子（PDF）」与「装帧精装书（EPUB）」图形化形态区分藏品并自动抓取真实封面；
/// - 右侧留白展陈每日金句、左下真实封面 3D 预览座与右下极简光变色 1/4 金葵花。
public struct HomeLibraryView: View {
    @Bindable public var model: PrototypeWorkspaceModel
    public let onTapOpenDocuments: () -> Void
    public let onOpenBackdropSettings: () -> Void
    public let onOpenDictionary: () -> Void
    public let onOpenBackupSettings: () -> Void
    public let onOpenSearch: () -> Void
    public let onOpenBookWithTransition: ((BookOpeningDescriptor, @escaping @MainActor () -> Void) -> Void)?
    public let isSunflowerGlidingAway: Bool

    @State private var selectedCategory: LibraryCategoryFilter = .all
    @State private var quoteManualStep: Int = 0
    @State private var sunflowerPulse: Int = 0
    @State private var loadedCovers: [String: UIImage] = [:]
    @State private var hoveredBookKey: String?
    @Namespace private var categoryPillNamespace
    @Environment(\.colorScheme) private var colorScheme

    public init(
        model: PrototypeWorkspaceModel,
        onTapOpenDocuments: @escaping () -> Void,
        onOpenBackdropSettings: @escaping () -> Void,
        onOpenDictionary: @escaping () -> Void,
        onOpenBackupSettings: @escaping () -> Void,
        onOpenSearch: @escaping () -> Void = {},
        onOpenBookWithTransition: ((BookOpeningDescriptor, @escaping @MainActor () -> Void) -> Void)? = nil,
        isSunflowerGlidingAway: Bool = false
    ) {
        self.model = model
        self.onTapOpenDocuments = onTapOpenDocuments
        self.onOpenBackdropSettings = onOpenBackdropSettings
        self.onOpenDictionary = onOpenDictionary
        self.onOpenBackupSettings = onOpenBackupSettings
        self.onOpenSearch = onOpenSearch
        self.onOpenBookWithTransition = onOpenBookWithTransition
        self.isSunflowerGlidingAway = isSunflowerGlidingAway
    }

    private var curatedSamples: [CuratedSampleBook] {
        [
            CuratedSampleBook(
                id: "multiPage",
                accessibilityID: "home.sample.multiPage",
                title: "学术双页跨页样章",
                subtitle: "语境消歧与跨页矢量手迹",
                format: .pdf,
                categoryLabel: "语言研读",
                accent: YuewenTheme.Colors.botanicalEmerald
            ),
            CuratedSampleBook(
                id: "singleColumn",
                accessibilityID: "home.sample.singleColumn",
                title: "单栏英文文献",
                subtitle: "向量字符精准点选译注",
                format: .pdf,
                categoryLabel: "英文期刊",
                accent: YuewenTheme.Colors.celadonJade
            ),
            CuratedSampleBook(
                id: "twoColumn",
                accessibilityID: "home.sample.twoColumn",
                title: "双栏学术排版",
                subtitle: "跨栏连贯阅读与取词",
                format: .pdf,
                categoryLabel: "论文集",
                accent: YuewenTheme.Colors.botanicalEmerald
            ),
            CuratedSampleBook(
                id: "epub",
                accessibilityID: "home.sample.epub",
                title: "On Retrieval Practice",
                subtitle: "自由流式排印 · 记忆提取研读",
                format: .epub,
                categoryLabel: "认知随笔",
                accent: YuewenTheme.Colors.sunflowerGold
            )
        ]
    }

    private var availableCategories: [LibraryCategoryFilter] {
        var result: [LibraryCategoryFilter] = [.all, .pdf, .epub]
        var seenFolders = Set<String>()
        for asset in model.libraryAssets {
            let folder = asset.folderName.trimmingCharacters(in: .whitespacesAndNewlines)
            if !folder.isEmpty && seenFolders.insert(folder).inserted {
                result.append(.folder(folder))
            }
        }
        return result
    }

    private var filteredAssets: [LibraryAssetRecord] {
        switch selectedCategory {
        case .all:
            return model.libraryAssets
        case .pdf:
            return model.libraryAssets.filter { $0.mediaFormat == .pdf }
        case .epub:
            return model.libraryAssets.filter { $0.mediaFormat == .epub }
        case .folder(let name):
            return model.libraryAssets.filter { $0.folderName == name }
        }
    }

    private var filteredSamples: [CuratedSampleBook] {
        switch selectedCategory {
        case .all:
            return curatedSamples
        case .pdf:
            return curatedSamples.filter { $0.format == .pdf }
        case .epub:
            return curatedSamples.filter { $0.format == .epub }
        case .folder:
            return []
        }
    }

    private var coverLoadTaskKey: String {
        let assetKeys = model.libraryAssets.map(\.assetID).joined(separator: ",")
        return "\(assetKeys)|samples:\(curatedSamples.count)"
    }

    public var body: some View {
        GeometryReader { geo in
            let isCompactWidth = geo.size.width < 760
            let leftRailWidth = min(max(320, geo.size.width * 0.36), 410)

            VStack(alignment: .leading, spacing: 18) {
                topAccountAndUtilityBar
                    .opacity(isSunflowerGlidingAway ? 0 : 1)
                    .offset(y: isSunflowerGlidingAway ? -14 : 0)
                    .animation(YuewenMotion.fluidMorph, value: isSunflowerGlidingAway)

                if isCompactWidth {
                    ScrollView {
                        VStack(spacing: 18) {
                            leftDistributionColumn
                            rightArtisticShowcase(height: 410)
                        }
                    }
                } else {
                    HStack(alignment: .top, spacing: 22) {
                        leftDistributionColumn
                            .frame(width: leftRailWidth)
                            .frame(maxHeight: .infinity)
                            .offset(x: isSunflowerGlidingAway ? -32 : 0)
                            .opacity(isSunflowerGlidingAway ? 0.0 : 1.0)
                            .animation(YuewenMotion.sunflowerGlide, value: isSunflowerGlidingAway)

                        rightArtisticShowcase(height: nil)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
            .padding(.horizontal, 26)
            .padding(.top, 16)
            .padding(.bottom, 22)
        }
        .task(id: coverLoadTaskKey) {
            await preloadVisibleBookCovers()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home.stage")
    }

    // MARK: - 异步预取全部书籍真实首页/封面

    @MainActor
    private func preloadVisibleBookCovers() async {
        var requests: [BookCoverRequest] = curatedSamples.map(\.coverRequest)
        for asset in model.libraryAssets {
            let fileURL = model.assetsDirectory.appendingPathComponent(asset.localFileName)
            requests.append(
                .importedAsset(
                    assetID: asset.assetID,
                    fileURL: fileURL,
                    format: asset.mediaFormat,
                    title: asset.displayName,
                    subtitle: asset.folderName
                )
            )
        }
        for req in requests {
            if loadedCovers[req.cacheKey] == nil {
                let img = await BookCoverService.shared.loadCover(for: req)
                if !Task.isCancelled {
                    loadedCovers[req.cacheKey] = img
                }
            }
        }
    }

    // MARK: - 左上角：精简账户与设置 + 右上收拢工具条

    private var topAccountAndUtilityBar: some View {
        HStack(spacing: 12) {
            Button {
                onOpenBackupSettings()
            } label: {
                HStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(YuewenTheme.Colors.botanicalEmerald)
                        .frame(width: 34, height: 34)
                        .overlay {
                            Image(systemName: "person.crop.circle")
                                .font(.system(size: 15.5, weight: .semibold))
                                .foregroundStyle(Color.white)
                        }

                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 5) {
                            Text("账户与设置")
                                .font(YuewenFonts.displaySerif(size: 14, bold: true))
                                .foregroundStyle(YuewenTheme.Colors.primaryText)
                            RoundedRectangle(cornerRadius: 2, style: .continuous)
                                .fill(YuewenTheme.Colors.sunflowerGold)
                                .frame(width: 5.5, height: 5.5)
                        }
                        Text(model.engineKind == .openAICompatible ? "云端直连 · 个人书斋" : "本机静读账户")
                            .font(YuewenFonts.humanistUI(size: 10.5, weight: .medium))
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                            .lineLimit(1)
                    }

                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                        .padding(.leading, 2)
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .background(HardRainGlassSurface(cornerRadius: 13))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("账户与系统设置")
            .accessibilityIdentifier("home.accountSettingsBtn")

            Spacer()

            // 收拢为单一干净的圆矩形工具带，大幅降低视觉杂音
            HStack(spacing: 2) {
                utilityGroupButton(title: "光影", icon: "leaf", id: "home.backdropBtn", action: onOpenBackdropSettings)
                utilityDivider
                utilityGroupButton(
                    title: model.translationEngine.savedEntries.isEmpty
                        ? "词典"
                        : "词典 \(model.translationEngine.savedEntries.count)",
                    icon: "character.book.closed",
                    id: "home.dictionaryBtn",
                    action: onOpenDictionary
                )
                utilityDivider
                utilityGroupButton(title: "检索", icon: "magnifyingglass", id: "home.searchBtn", action: onOpenSearch)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 5)
            .background(HardRainGlassSurface(cornerRadius: 13))
        }
    }

    private var utilityDivider: some View {
        Rectangle()
            .fill(YuewenTheme.Colors.hairlineBorder)
            .frame(width: 1, height: 16)
    }

    private func utilityGroupButton(
        title: String,
        icon: String,
        id: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .medium))
                Text(title)
                    .font(YuewenFonts.humanistUI(size: 12, weight: .medium))
            }
            .foregroundStyle(YuewenTheme.Colors.primaryText)
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    // MARK: - 左侧栏：极简分类分布 + 图形化册子/书卷

    private var leftDistributionColumn: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack(alignment: .center) {
                Text("跃文")
                    .font(YuewenFonts.displaySerif(size: 30, bold: true))
                    .tracking(1.0)
                    .foregroundStyle(YuewenTheme.Colors.primaryText)

                Spacer()

                Button(action: onTapOpenDocuments) {
                    HStack(spacing: 5) {
                        Image(systemName: "plus")
                            .font(.system(size: 12, weight: .bold))
                        Text("收录")
                            .font(YuewenFonts.humanistUI(size: 12.5, weight: .semibold))
                    }
                }
                .buttonStyle(SwissButtonStyle(.primary, compact: true))
                .accessibilityLabel("打开或导入资料")
                .accessibilityIdentifier("home.openDocumentsBtn")
            }

            // 图形化分类筛选（以「散页叠册」与「精装书卷」图标直接区分形态，零文字格式标记）
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(availableCategories) { category in
                        let isSelected = (selectedCategory == category)
                        Button {
                            withAnimation(YuewenMotion.fluidMorph) {
                                selectedCategory = category
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: category.symbolName)
                                    .font(.system(size: 11.5, weight: .medium))
                                Text(category.title)
                                    .font(YuewenFonts.humanistUI(size: 12.5, weight: isSelected ? .semibold : .medium))
                            }
                            .foregroundStyle(isSelected ? Color.white : YuewenTheme.Colors.primaryText)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background {
                                if isSelected {
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(YuewenTheme.Colors.botanicalEmerald)
                                        .matchedGeometryEffect(id: "activeCategoryPill", in: categoryPillNamespace)
                                } else {
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(YuewenTheme.Colors.porcelainSurface)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                .strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 1.0)
                                        )
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("home.category.\(category.id)")
                    }
                }
            }

            Rectangle()
                .fill(YuewenTheme.Colors.hairlineBorder)
                .frame(height: 1)

            // 书籍列表（纯图形区分：一沓散页册子 vs 精装立体图书）
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 11) {
                    if !filteredAssets.isEmpty {
                        ForEach(filteredAssets) { asset in
                            importedAssetRow(asset)
                        }
                    }

                    if !filteredSamples.isEmpty {
                        ForEach(filteredSamples) { sample in
                            sampleBookRow(sample)
                        }
                    }

                    if filteredAssets.isEmpty && filteredSamples.isEmpty {
                        Text("此间尚无藏书，点击右上「收录」即可纳入。")
                            .font(YuewenFonts.displaySerif(size: 13.5, bold: false))
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                            .padding(16)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 13, style: .continuous)
                                    .fill(YuewenTheme.Colors.porcelainSurface)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                                            .strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 1.0)
                                    )
                            )
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(YuewenTheme.Colors.botanicalVeil)
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 1.0)
                )
        )
    }

    private func importedAssetRow(_ asset: LibraryAssetRecord) -> some View {
        let isEPUB = (asset.mediaFormat == .epub)
        let accent = isEPUB ? YuewenTheme.Colors.sunflowerGold : YuewenTheme.Colors.botanicalEmerald
        let visualKind: BookVisualKind = isEPUB ? .boundVolume : .sheafOfPages
        let progress = Double(asset.lastReadPage + 1) / Double(max(1, asset.pageCount))
        let fileURL = model.assetsDirectory.appendingPathComponent(asset.localFileName)
        let req = BookCoverRequest.importedAsset(
            assetID: asset.assetID,
            fileURL: fileURL,
            format: asset.mediaFormat,
            title: asset.displayName,
            subtitle: asset.folderName
        )
        let cover = loadedCovers[req.cacheKey] ?? BookCoverService.shared.cachedCover(for: req)
        let isHovered = (hoveredBookKey == req.cacheKey)

        return Button {
            launchBook(
                descriptor: BookOpeningDescriptor(
                    title: asset.displayName,
                    category: asset.folderName,
                    formatLabel: "",
                    coverImage: cover
                )
            ) {
                model.openLibraryAsset(asset, activateReader: false)
            }
        } label: {
            HStack(spacing: 13) {
                BookCover3DPreview(
                    title: asset.displayName,
                    kind: visualKind,
                    accent: accent,
                    coverImage: cover,
                    width: 42,
                    height: 56
                )

                VStack(alignment: .leading, spacing: 5) {
                    Text(asset.displayName)
                        .font(YuewenFonts.displaySerif(size: 14.5, bold: true))
                        .foregroundStyle(YuewenTheme.Colors.primaryText)
                        .lineLimit(1)

                    Text("\(asset.folderName) · 读至第 \(asset.lastReadPage + 1) 处")
                        .font(YuewenFonts.humanistUI(size: 11.5, weight: .regular))
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)

                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            RoundedRectangle(cornerRadius: 2, style: .continuous)
                                .fill(accent.opacity(0.15))
                            RoundedRectangle(cornerRadius: 2, style: .continuous)
                                .fill(accent)
                                .frame(width: max(8, g.size.width * CGFloat(min(1.0, progress))))
                        }
                    }
                    .frame(height: 2.5)
                }

                Spacer(minLength: 4)
            }
            .padding(11)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(YuewenTheme.Colors.porcelainSurface)
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(
                                isHovered ? accent : YuewenTheme.Colors.hairlineBorder,
                                lineWidth: isHovered ? 1.4 : 1.0
                            )
                    )
            )
        }
        .buttonStyle(.plain)
        .onHover { inside in
            withAnimation(YuewenMotion.snappyTap) {
                hoveredBookKey = inside ? req.cacheKey : (hoveredBookKey == req.cacheKey ? nil : hoveredBookKey)
                if inside { sunflowerPulse += 1 }
            }
        }
        .contextMenu {
            Button("移出书斋", role: .destructive) {
                model.deleteLibraryAsset(asset)
            }
        }
    }

    private func sampleBookRow(_ sample: CuratedSampleBook) -> some View {
        let req = sample.coverRequest
        let cover = loadedCovers[req.cacheKey] ?? BookCoverService.shared.cachedCover(for: req)
        let isHovered = (hoveredBookKey == req.cacheKey)

        return Button {
            launchBook(
                descriptor: BookOpeningDescriptor(
                    title: sample.title,
                    category: sample.categoryLabel,
                    formatLabel: "",
                    coverImage: cover
                )
            ) {
                switch sample.id {
                case "multiPage":
                    model.loadBuiltInMultiPageSamplePDF(activateReader: false)
                case "singleColumn":
                    model.loadFixturePDF(named: "clean_single_column", title: "内置样本：单栏英文", activateReader: false)
                case "twoColumn":
                    model.loadFixturePDF(named: "two_column_academic", title: "内置样本：双栏排版", activateReader: false)
                default:
                    model.loadBuiltInDemoEPUB(activateReader: false)
                }
            }
        } label: {
            HStack(spacing: 13) {
                BookCover3DPreview(
                    title: sample.title,
                    kind: sample.visualKind,
                    accent: sample.accent,
                    coverImage: cover,
                    width: 42,
                    height: 56
                )

                VStack(alignment: .leading, spacing: 5) {
                    Text(sample.title)
                        .font(YuewenFonts.displaySerif(size: 14.5, bold: true))
                        .foregroundStyle(YuewenTheme.Colors.primaryText)
                        .lineLimit(1)

                    Text(sample.subtitle)
                        .font(YuewenFonts.humanistUI(size: 11.5, weight: .regular))
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)
            }
            .padding(11)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(YuewenTheme.Colors.porcelainSurface)
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(
                                isHovered ? sample.accent : YuewenTheme.Colors.hairlineBorder,
                                lineWidth: isHovered ? 1.4 : 1.0
                            )
                    )
            )
        }
        .buttonStyle(.plain)
        .onHover { inside in
            withAnimation(YuewenMotion.snappyTap) {
                hoveredBookKey = inside ? req.cacheKey : (hoveredBookKey == req.cacheKey ? nil : hoveredBookKey)
                if inside { sunflowerPulse += 1 }
            }
        }
        .accessibilityLabel(sample.title)
        .accessibilityIdentifier(sample.accessibilityID)
    }

    // MARK: - 右侧艺术留白画布：每日金句 + 3D 立体预览座（零遮挡交叠）+ 极简光变色 1/4 金葵花

    private struct PreviewedBookPresentation {
        let title: String
        let subtitle: String
        let kind: BookVisualKind
        let accent: Color
        let coverImage: UIImage?
        let openAction: @MainActor () -> Void
    }

    private func resolveFeaturedPreview() -> PreviewedBookPresentation {
        if let hoveredKey = hoveredBookKey {
            if let asset = model.libraryAssets.first(where: { "asset_\($0.assetID)" == hoveredKey }) {
                let isEPUB = (asset.mediaFormat == .epub)
                let req = BookCoverRequest.importedAsset(
                    assetID: asset.assetID,
                    fileURL: model.assetsDirectory.appendingPathComponent(asset.localFileName),
                    format: asset.mediaFormat,
                    title: asset.displayName,
                    subtitle: asset.folderName
                )
                return PreviewedBookPresentation(
                    title: asset.displayName,
                    subtitle: asset.folderName,
                    kind: isEPUB ? .boundVolume : .sheafOfPages,
                    accent: isEPUB ? YuewenTheme.Colors.sunflowerGold : YuewenTheme.Colors.botanicalEmerald,
                    coverImage: loadedCovers[req.cacheKey],
                    openAction: { model.openLibraryAsset(asset, activateReader: false) }
                )
            }
            if let sample = curatedSamples.first(where: { $0.coverRequest.cacheKey == hoveredKey }) {
                return PreviewedBookPresentation(
                    title: sample.title,
                    subtitle: sample.categoryLabel,
                    kind: sample.visualKind,
                    accent: sample.accent,
                    coverImage: loadedCovers[sample.coverRequest.cacheKey],
                    openAction: {
                        switch sample.id {
                        case "multiPage": model.loadBuiltInMultiPageSamplePDF(activateReader: false)
                        case "singleColumn": model.loadFixturePDF(named: "clean_single_column", title: "内置样本：单栏英文", activateReader: false)
                        case "twoColumn": model.loadFixturePDF(named: "two_column_academic", title: "内置样本：双栏排版", activateReader: false)
                        default: model.loadBuiltInDemoEPUB(activateReader: false)
                        }
                    }
                )
            }
        }

        if let firstAsset = filteredAssets.first {
            let isEPUB = (firstAsset.mediaFormat == .epub)
            let key = "asset_\(firstAsset.assetID)"
            return PreviewedBookPresentation(
                title: firstAsset.displayName,
                subtitle: firstAsset.folderName,
                kind: isEPUB ? .boundVolume : .sheafOfPages,
                accent: isEPUB ? YuewenTheme.Colors.sunflowerGold : YuewenTheme.Colors.botanicalEmerald,
                coverImage: loadedCovers[key],
                openAction: { model.openLibraryAsset(firstAsset, activateReader: false) }
            )
        }

        let fallback = filteredSamples.first ?? curatedSamples[0]
        return PreviewedBookPresentation(
            title: fallback.title,
            subtitle: fallback.categoryLabel,
            kind: fallback.visualKind,
            accent: fallback.accent,
            coverImage: loadedCovers[fallback.coverRequest.cacheKey],
            openAction: {
                switch fallback.id {
                case "multiPage": model.loadBuiltInMultiPageSamplePDF(activateReader: false)
                case "singleColumn": model.loadFixturePDF(named: "clean_single_column", title: "内置样本：单栏英文", activateReader: false)
                case "twoColumn": model.loadFixturePDF(named: "two_column_academic", title: "内置样本：双栏排版", activateReader: false)
                default: model.loadBuiltInDemoEPUB(activateReader: false)
                }
            }
        )
    }

    @ViewBuilder
    private func rightArtisticShowcase(height: CGFloat?) -> some View {
        let quote = DailyQuoteProvider.quote(for: Date(), manualStep: quoteManualStep)
        let dateSeal = DailyQuoteProvider.formattedDateSeal(for: Date())
        let isDark = (colorScheme == .dark)
        let featured = resolveFeaturedPreview()

        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(YuewenTheme.Colors.porcelainSurface)
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 1.0)
                )

            // 1) 右下角极简平面 1/4 金葵花（移动/滑扫呈现实时光变色）
            VStack {
                Spacer()
                HStack {
                    Spacer()
                    GoldenSunflower3DView(
                        isDarkTheme: isDark,
                        interactionPulse: sunflowerPulse,
                        isGlidingAway: isSunflowerGlidingAway
                    ) {
                        withAnimation(YuewenMotion.sunflowerGlide) {
                            sunflowerPulse += 1
                            quoteManualStep += 1
                        }
                    }
                    .frame(width: height != nil ? 265 : 330, height: height != nil ? 265 : 330)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))

            // 2) 上方空旷处每日艺术金句 + 左下清朗立体 3D 真实封面预览（与金葵花完全分离）
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .center) {
                    Text("\(dateSeal.monthLabel) · \(dateSeal.dayNumber)日 · \(dateSeal.weekdayLabel)")
                        .font(YuewenFonts.humanistUI(size: 12, weight: .semibold))
                        .tracking(0.8)
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)

                    Spacer()

                    Button {
                        withAnimation(YuewenMotion.fluidMorph) {
                            quoteManualStep += 1
                            sunflowerPulse += 1
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.trianglehead.2.clockwise")
                                .font(.system(size: 11, weight: .medium))
                            Text("换一签")
                                .font(YuewenFonts.humanistUI(size: 11.5, weight: .medium))
                        }
                        .foregroundStyle(YuewenTheme.Colors.botanicalEmerald)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(YuewenTheme.Colors.botanicalVeil)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 1.0)
                                )
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("home.refreshQuoteBtn")
                }

                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .top, spacing: 14) {
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(YuewenTheme.Colors.botanicalEmerald)
                            .frame(width: 2.5, height: 58)
                            .padding(.top, 5)

                        Text("“\(quote.quoteCN)”")
                            .font(YuewenFonts.displaySerif(size: 25, bold: true))
                            .lineSpacing(9)
                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if let quoteEN = quote.quoteEN, !quoteEN.isEmpty {
                        Text(quoteEN)
                            .font(YuewenFonts.poeticItalic(size: 14))
                            .lineSpacing(4)
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                            .padding(.leading, 16.5)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    HStack {
                        Spacer()
                        Text("—— \(quote.author) · \(quote.source)")
                            .font(YuewenFonts.calligraphySignature(size: 13))
                            .foregroundStyle(YuewenTheme.Colors.botanicalEmerald)
                    }
                }
                .id(quote.id)
                .transition(.asymmetric(
                    insertion: .opacity.combined(with: .offset(y: 8)),
                    removal: .opacity.combined(with: .offset(y: -6))
                ))
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("home.dailyQuote")

                Spacer(minLength: 12)

                // 左下角独立精简 3D 预览座：展示「一沓册子」或「立体书卷」真实封面，与右下角金葵花保持纯粹呼吸留白
                VStack(alignment: .leading, spacing: 10) {
                    BookCover3DPreview(
                        title: featured.title,
                        kind: featured.kind,
                        accent: featured.accent,
                        coverImage: featured.coverImage,
                        width: 90,
                        height: 124,
                        interactiveTilt: true
                    )
                    .onTapGesture {
                        launchBook(
                            descriptor: BookOpeningDescriptor(
                                title: featured.title,
                                category: featured.subtitle,
                                formatLabel: "",
                                coverImage: featured.coverImage
                            ),
                            loadBookData: featured.openAction
                        )
                    }
                    .accessibilityIdentifier("home.featuredBook3D")

                    VStack(alignment: .leading, spacing: 6) {
                        Text(featured.title)
                            .font(YuewenFonts.displaySerif(size: 13.5, bold: true))
                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                            .lineLimit(1)

                        if model.currentPDFURL != nil {
                            Button {
                                launchBook(
                                    descriptor: BookOpeningDescriptor(
                                        title: model.currentDocumentTitle,
                                        category: "",
                                        formatLabel: "",
                                        coverImage: featured.coverImage
                                    )
                                ) {}
                            } label: {
                                Label("继续研读", systemImage: "book.pages")
                            }
                            .buttonStyle(SwissButtonStyle(.primary, compact: true))
                            .accessibilityIdentifier("home.resumeCurrentBtn")
                        } else {
                            Button {
                                launchBook(
                                    descriptor: BookOpeningDescriptor(
                                        title: featured.title,
                                        category: featured.subtitle,
                                        formatLabel: "",
                                        coverImage: featured.coverImage
                                    ),
                                    loadBookData: featured.openAction
                                )
                            } label: {
                                Label("展卷精读", systemImage: "arrow.up.right")
                            }
                            .buttonStyle(SwissButtonStyle(.primary, compact: true))
                        }
                    }
                }
                .frame(maxWidth: 185, alignment: .leading)
            }
            .padding(28)
            .opacity(isSunflowerGlidingAway ? 0 : 1)
            .offset(y: isSunflowerGlidingAway ? -14 : 0)
            .animation(YuewenMotion.sunflowerGlide, value: isSunflowerGlidingAway)
        }
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    // MARK: - 统一书卷打开动画协调

    private func launchBook(
        descriptor: BookOpeningDescriptor,
        loadBookData: @escaping @MainActor () -> Void
    ) {
        if let onOpenBookWithTransition {
            onOpenBookWithTransition(descriptor, loadBookData)
        } else {
            withAnimation(YuewenMotion.fluidMorph) {
                loadBookData()
                model.isReaderActive = true
            }
        }
    }
}
