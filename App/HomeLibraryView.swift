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
        case .all: return "全部馆藏"
        case .pdf: return "学术 PDF"
        case .epub: return "电子书 EPUB"
        case .folder(let name): return name
        }
    }
}

private struct CuratedSampleBook: Identifiable {
    let id: String
    let accessibilityID: String
    let title: String
    let subtitle: String
    let badge: String
    let format: DocumentMediaFormat
    let categoryLabel: String
    let accent: Color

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

/// 跃文 V7.1 · 植物建筑派首页（借鉴 Claude 官网式色阶堆叠与清晰 1pt 边界哲学）：
/// - Layer 0 温润骨白底纸 (#F6F7F2) → Layer 1 松雾绿分布井 (#EAF1EC) → Layer 2 素瓷白书卡 (#FFFFFF) → 深林翠/琥珀金交互点缀；
/// - 左侧各类书籍分布栏展示自动读取真实首页/封面的迷你 3D 立体书；
/// - 右侧画布呈现每日刷新金句、交互式 3D 真实封面书本预览、与右下角带「移动光变色」效果的极简平面 1/4 金葵花。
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
                subtitle: "多义词组消歧（river bank / cognitive load）与跨页书写区",
                badge: "2P PDF",
                format: .pdf,
                categoryLabel: "语言研读",
                accent: YuewenTheme.Colors.botanicalEmerald
            ),
            CuratedSampleBook(
                id: "singleColumn",
                accessibilityID: "home.sample.singleColumn",
                title: "单栏英文文献",
                subtitle: "核心向量字符精准定位与长按词句译注样本",
                badge: "1P PDF",
                format: .pdf,
                categoryLabel: "英文期刊",
                accent: YuewenTheme.Colors.celadonJade
            ),
            CuratedSampleBook(
                id: "twoColumn",
                accessibilityID: "home.sample.twoColumn",
                title: "双栏学术排版",
                subtitle: "双栏行序重建与跨栏连续选词校验样本",
                badge: "2-COL PDF",
                format: .pdf,
                categoryLabel: "论文集",
                accent: YuewenTheme.Colors.botanicalEmerald
            ),
            CuratedSampleBook(
                id: "epub",
                accessibilityID: "home.sample.epub",
                title: "On Retrieval Practice",
                subtitle: "EPUB 原生流式排版 · 间隔提取学习法研读本",
                badge: "EPUB",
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

    private func bookCount(for category: LibraryCategoryFilter) -> Int {
        switch category {
        case .all:
            return model.libraryAssets.count + curatedSamples.count
        case .pdf:
            return model.libraryAssets.filter { $0.mediaFormat == .pdf }.count
                + curatedSamples.filter { $0.format == .pdf }.count
        case .epub:
            return model.libraryAssets.filter { $0.mediaFormat == .epub }.count
                + curatedSamples.filter { $0.format == .epub }.count
        case .folder(let name):
            return model.libraryAssets.filter { $0.folderName == name }.count
        }
    }

    private var coverLoadTaskKey: String {
        let assetKeys = model.libraryAssets.map(\.assetID).joined(separator: ",")
        return "\(assetKeys)|samples:\(curatedSamples.count)"
    }

    public var body: some View {
        GeometryReader { geo in
            let isCompactWidth = geo.size.width < 760
            let leftRailWidth = min(max(350, geo.size.width * 0.40), 445)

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

    // MARK: - 异步预取全部书籍真实首页/封面缩略图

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

    // MARK: - 左上角：账户与设置栏

    private var topAccountAndUtilityBar: some View {
        HStack(spacing: 12) {
            Button {
                onOpenBackupSettings()
            } label: {
                HStack(spacing: 11) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(YuewenTheme.Colors.botanicalEmerald)
                            .frame(width: 36, height: 36)
                        Image(systemName: "person.crop.circle")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Color.white)
                    }

                    VStack(alignment: .leading, spacing: 1.5) {
                        HStack(spacing: 6) {
                            Text("账户与设置")
                                .font(.system(size: 13.5, weight: .bold))
                                .foregroundStyle(YuewenTheme.Colors.primaryText)
                            RoundedRectangle(cornerRadius: 2, style: .continuous)
                                .fill(YuewenTheme.Colors.sunflowerGold)
                                .frame(width: 6, height: 6)
                        }
                        Text(model.engineKind == .openAICompatible ? "云端释义已连接 · 个人书斋" : "离线本机账户 · 隐私优先")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                            .lineLimit(1)
                    }

                    Image(systemName: "chevron.right")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                        .padding(.leading, 4)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(HardRainGlassSurface(cornerRadius: 14, accentTint: YuewenTheme.Colors.botanicalEmerald))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("账户与系统设置")
            .accessibilityIdentifier("home.accountSettingsBtn")

            Spacer()

            HStack(spacing: 9) {
                Button(action: onOpenBackdropSettings) {
                    Label("底色光影", systemImage: "leaf")
                }
                .buttonStyle(SwissButtonStyle(.outline, compact: true))
                .accessibilityIdentifier("home.backdropBtn")

                Button(action: onOpenDictionary) {
                    Label("词典 \(model.translationEngine.savedEntries.count)", systemImage: "character.book.closed")
                }
                .buttonStyle(SwissButtonStyle(.outline, compact: true))
                .accessibilityIdentifier("home.dictionaryBtn")

                Button(action: onOpenSearch) {
                    Label("检索", systemImage: "magnifyingglass")
                }
                .buttonStyle(SwissButtonStyle(.outline, compact: true))
                .accessibilityIdentifier("home.searchBtn")
            }
        }
    }

    // MARK: - 左侧栏：Layer 1 松雾绿容器 × Layer 2 纯白真实封面书卡

    private var leftDistributionColumn: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text("跃文")
                            .font(.system(size: 27, weight: .bold, design: .serif))
                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                        YuewenBadge("馆藏书卷", tint: YuewenTheme.Colors.botanicalEmerald, filled: false)
                    }
                    Text("自动抓取真实封面 · 轻点即展卷精读")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                }

                Spacer()

                Button(action: onTapOpenDocuments) {
                    HStack(spacing: 6) {
                        Image(systemName: "plus.rectangle.on.folder")
                            .font(.system(size: 13, weight: .semibold))
                        Text("导入")
                            .font(.system(size: 12.5, weight: .bold))
                    }
                }
                .buttonStyle(SwissButtonStyle(.primary, compact: true))
                .accessibilityLabel("打开或导入资料")
                .accessibilityIdentifier("home.openDocumentsBtn")
            }

            // 类别分布筛选条 + 比例尺
            VStack(alignment: .leading, spacing: 9) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(availableCategories) { category in
                            let isSelected = (selectedCategory == category)
                            let count = bookCount(for: category)
                            Button {
                                withAnimation(YuewenMotion.fluidMorph) {
                                    selectedCategory = category
                                }
                            } label: {
                                HStack(spacing: 5) {
                                    Text(category.title)
                                        .font(.system(size: 12, weight: isSelected ? .bold : .medium))
                                    Text("\(count)")
                                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1.5)
                                        .background(
                                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                .fill(isSelected ? Color.white.opacity(0.24) : YuewenTheme.Colors.botanicalVeil)
                                        )
                                }
                                .foregroundStyle(isSelected ? Color.white : YuewenTheme.Colors.primaryText)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 6.5)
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

                distributionProportionBar
            }

            // 书籍分布列表（带真实立体微缩封面）
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 11) {
                    if !filteredAssets.isEmpty {
                        sectionHeader(title: "我的书卷", count: filteredAssets.count)
                        ForEach(filteredAssets) { asset in
                            importedAssetRow(asset)
                        }
                    }

                    if !filteredSamples.isEmpty {
                        sectionHeader(title: "精选典范样章", count: filteredSamples.count)
                        ForEach(filteredSamples) { sample in
                            sampleBookRow(sample)
                        }
                    }

                    if filteredAssets.isEmpty && filteredSamples.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("此分类尚无书卷")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(YuewenTheme.Colors.primaryText)
                            Text("点击右上角「导入」收纳 PDF 文献或 EPUB 图书至此。")
                                .font(.system(size: 11.5))
                                .foregroundStyle(YuewenTheme.Colors.secondaryText)
                        }
                        .padding(14)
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
        .padding(16)
        .background(
            // Claude 官网式层层堆叠底井：清晰 1pt 外边界 + 分明苔绿雾底色块
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(YuewenTheme.Colors.botanicalVeil)
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 1.0)
                )
        )
    }

    private var distributionProportionBar: some View {
        let total = max(1, model.libraryAssets.count + curatedSamples.count)
        let pdfTotal = model.libraryAssets.filter { $0.mediaFormat == .pdf }.count
            + curatedSamples.filter { $0.format == .pdf }.count
        let epubTotal = max(0, total - pdfTotal)
        let pdfRatio = CGFloat(pdfTotal) / CGFloat(total)

        return VStack(alignment: .leading, spacing: 5) {
            GeometryReader { barGeo in
                HStack(spacing: 3) {
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(YuewenTheme.Colors.botanicalEmerald)
                        .frame(width: max(12, (barGeo.size.width - 3) * pdfRatio))

                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(YuewenTheme.Colors.sunflowerGold)
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 5)

            HStack(spacing: 12) {
                HStack(spacing: 4) {
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(YuewenTheme.Colors.botanicalEmerald)
                        .frame(width: 7, height: 7)
                    Text("PDF \(pdfTotal) 卷")
                }
                HStack(spacing: 4) {
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(YuewenTheme.Colors.sunflowerGold)
                        .frame(width: 7, height: 7)
                    Text("EPUB \(epubTotal) 卷")
                }
                Spacer()
                Text("共 \(total) 册")
            }
            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
            .foregroundStyle(YuewenTheme.Colors.secondaryText)
        }
        .padding(.horizontal, 2)
    }

    private func sectionHeader(title: String, count: Int) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.system(size: 11.5, weight: .bold))
                .foregroundStyle(YuewenTheme.Colors.secondaryText)
            Rectangle()
                .fill(YuewenTheme.Colors.hairlineBorder)
                .frame(height: 0.9)
            Text("\(count)")
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(YuewenTheme.Colors.botanicalEmerald)
        }
        .padding(.top, 2)
    }

    private func importedAssetRow(_ asset: LibraryAssetRecord) -> some View {
        let isEPUB = (asset.mediaFormat == .epub)
        let accent = isEPUB ? YuewenTheme.Colors.sunflowerGold : YuewenTheme.Colors.botanicalEmerald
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
                    formatLabel: isEPUB ? "EPUB" : "PDF",
                    coverImage: cover
                )
            ) {
                model.openLibraryAsset(asset, activateReader: false)
            }
        } label: {
            HStack(spacing: 12) {
                BookCover3DPreview(
                    title: asset.displayName,
                    formatLabel: isEPUB ? "EPUB" : "PDF",
                    accent: accent,
                    coverImage: cover,
                    width: 40,
                    height: 54
                )

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(asset.displayName)
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                            .lineLimit(1)
                        Spacer()
                        YuewenBadge(isEPUB ? "EPUB" : "PDF", tint: accent, filled: false)
                    }

                    HStack(spacing: 8) {
                        Text(asset.folderName)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                        Text("·")
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                        Text("第 \(asset.lastReadPage + 1) / \(max(1, asset.pageCount)) \(isEPUB ? "章" : "页")")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                    }

                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            RoundedRectangle(cornerRadius: 2, style: .continuous)
                                .fill(accent.opacity(0.14))
                            RoundedRectangle(cornerRadius: 2, style: .continuous)
                                .fill(accent)
                                .frame(width: max(8, g.size.width * CGFloat(min(1.0, progress))))
                        }
                    }
                    .frame(height: 3)
                }
            }
            .padding(10)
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
            Button("移除书卷", role: .destructive) {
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
                    formatLabel: sample.badge,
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
            HStack(spacing: 12) {
                BookCover3DPreview(
                    title: sample.title,
                    formatLabel: sample.badge,
                    accent: sample.accent,
                    coverImage: cover,
                    width: 40,
                    height: 54
                )

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(sample.title)
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                            .lineLimit(1)
                        Spacer()
                        YuewenBadge(sample.badge, tint: sample.accent, filled: false)
                    }

                    Text(sample.subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(10)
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

    // MARK: - 右侧艺术主画布：每日金句 + 真实封面 3D 预览 + 极简光变色 1/4 金葵花

    private struct PreviewedBookPresentation {
        let title: String
        let subtitle: String
        let formatLabel: String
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
                    subtitle: "第 \(asset.lastReadPage + 1) / \(max(1, asset.pageCount)) \(isEPUB ? "章" : "页")",
                    formatLabel: isEPUB ? "EPUB" : "PDF",
                    accent: isEPUB ? YuewenTheme.Colors.sunflowerGold : YuewenTheme.Colors.botanicalEmerald,
                    coverImage: loadedCovers[req.cacheKey],
                    openAction: { model.openLibraryAsset(asset, activateReader: false) }
                )
            }
            if let sample = curatedSamples.first(where: { $0.coverRequest.cacheKey == hoveredKey }) {
                return PreviewedBookPresentation(
                    title: sample.title,
                    subtitle: sample.categoryLabel,
                    formatLabel: sample.badge,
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
                subtitle: "第 \(firstAsset.lastReadPage + 1) / \(max(1, firstAsset.pageCount)) \(isEPUB ? "章" : "页")",
                formatLabel: isEPUB ? "EPUB" : "PDF",
                accent: isEPUB ? YuewenTheme.Colors.sunflowerGold : YuewenTheme.Colors.botanicalEmerald,
                coverImage: loadedCovers[key],
                openAction: { model.openLibraryAsset(firstAsset, activateReader: false) }
            )
        }

        let fallback = filteredSamples.first ?? curatedSamples[0]
        return PreviewedBookPresentation(
            title: fallback.title,
            subtitle: fallback.categoryLabel,
            formatLabel: fallback.badge,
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
            // 清晰无糊边 Layer-2 素瓷平面画框（参考 Claude 边界分明、层次纯色对比风格）
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(YuewenTheme.Colors.porcelainSurface)
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 1.0)
                )

            // 1) 右下角极简平面 1/4 金葵花（移动或点按触发光变色扫掠）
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
                    .frame(width: height != nil ? 310 : 440, height: height != nil ? 310 : 440)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))

            // 2) 上方空旷留白每日金句 + 左下真实封面 3D 预览座
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .center, spacing: 10) {
                    HStack(spacing: 7) {
                        Text(dateSeal.dayNumber)
                            .font(.system(size: 16, weight: .bold, design: .serif))
                            .foregroundStyle(YuewenTheme.Colors.botanicalEmerald)
                        Rectangle()
                            .fill(YuewenTheme.Colors.hairlineBorder)
                            .frame(width: 1, height: 14)
                        Text("\(dateSeal.monthLabel) · \(dateSeal.weekdayLabel)")
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(YuewenTheme.Colors.botanicalVeil)
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 1.0)
                            )
                    )

                    YuewenBadge("每日清签 · \(quote.botanicalNote)", tint: YuewenTheme.Colors.sunflowerGold, filled: false)

                    Spacer()

                    Button {
                        withAnimation(YuewenMotion.fluidMorph) {
                            quoteManualStep += 1
                            sunflowerPulse += 1
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.trianglehead.2.clockwise")
                                .font(.system(size: 11, weight: .semibold))
                            Text("换一签")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .foregroundStyle(YuewenTheme.Colors.botanicalEmerald)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5.5)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(YuewenTheme.Colors.botanicalVeil)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .strokeBorder(YuewenTheme.Colors.strongBorder, lineWidth: 1.0)
                                )
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("home.refreshQuoteBtn")
                }

                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .top, spacing: 14) {
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(YuewenTheme.Colors.botanicalEmerald)
                            .frame(width: 3, height: 60)
                            .padding(.top, 4)

                        Text("“\(quote.quoteCN)”")
                            .font(.system(size: 25, weight: .semibold, design: .serif))
                            .lineSpacing(8)
                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if let quoteEN = quote.quoteEN, !quoteEN.isEmpty {
                        Text(quoteEN)
                            .font(.system(size: 13.5, weight: .regular, design: .serif))
                            .italic()
                            .lineSpacing(4)
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                            .padding(.leading, 17)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    HStack(spacing: 8) {
                        Spacer()
                        Text("—— \(quote.author)")
                            .font(.system(size: 12.5, weight: .bold, design: .serif))
                            .foregroundStyle(YuewenTheme.Colors.botanicalEmerald)
                        Text(quote.source)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                    }
                }
                .id(quote.id)
                .transition(.asymmetric(
                    insertion: .opacity.combined(with: .offset(y: 8)),
                    removal: .opacity.combined(with: .offset(y: -6))
                ))
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("home.dailyQuote")

                Spacer(minLength: 10)

                // 左下真实封面 3D 预览座（紧靠松雾底框，与右侧极简金葵花隔空呼应）
                HStack(alignment: .bottom, spacing: 16) {
                    BookCover3DPreview(
                        title: featured.title,
                        formatLabel: featured.formatLabel,
                        accent: featured.accent,
                        coverImage: featured.coverImage,
                        width: 96,
                        height: 132,
                        interactiveTilt: true
                    )
                    .onTapGesture {
                        launchBook(
                            descriptor: BookOpeningDescriptor(
                                title: featured.title,
                                category: featured.subtitle,
                                formatLabel: featured.formatLabel,
                                coverImage: featured.coverImage
                            ),
                            loadBookData: featured.openAction
                        )
                    }
                    .accessibilityIdentifier("home.featuredBook3D")

                    VStack(alignment: .leading, spacing: 6) {
                        YuewenBadge("3D 真实封面预览", tint: featured.accent, filled: false)

                        Text(featured.title)
                            .font(.system(size: 14.5, weight: .bold, design: .serif))
                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                            .lineLimit(2)

                        Text("\(featured.formatLabel) · \(featured.subtitle)")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)

                        if model.currentPDFURL != nil {
                            Button {
                                launchBook(
                                    descriptor: BookOpeningDescriptor(
                                        title: model.currentDocumentTitle,
                                        category: model.currentMediaFormat == .epub ? "继续 EPUB" : "继续 PDF",
                                        formatLabel: model.currentMediaFormat == .epub ? "EPUB" : "PDF",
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
                                        formatLabel: featured.formatLabel,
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
                    .padding(12)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(YuewenTheme.Colors.botanicalVeil)
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 1.0)
                            )
                    )
                    .frame(maxWidth: 230, alignment: .leading)

                    Spacer()
                }
            }
            .padding(26)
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
