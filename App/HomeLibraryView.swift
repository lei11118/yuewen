import SwiftUI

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
}

/// 跃文 V7.0 · 素瓷绿野首页：
/// - 左上角：账户与设置核心入口及词典/主题光影快捷徽标（全部采用圆矩形）；
/// - 左侧栏：各类书籍分布筛选栏、馆藏占比条、书籍列表与内置学术典范；
/// - 右侧艺术留白画布：每日清晨刷新的双语文雅金句 + 右下角立体翡翠描边 1/4 金葵花 3D 模型；
/// - 点开任何书籍，金葵花平滑退场，真书 3D 封面掀开并融为超净无干扰阅读舞台。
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
    @State private var didAppear: Bool = false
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

    public var body: some View {
        GeometryReader { geo in
            let isCompactWidth = geo.size.width < 760
            let leftRailWidth = min(max(345, geo.size.width * 0.39), 440)

            VStack(alignment: .leading, spacing: 18) {
                // 顶部左锚：账户设置入口 + 光影/词典/搜索辅助胶囊
                topAccountAndUtilityBar
                    .opacity(isSunflowerGlidingAway ? 0 : (didAppear ? 1 : 0))
                    .offset(y: isSunflowerGlidingAway ? -16 : (didAppear ? 0 : -8))
                    .animation(YuewenMotion.fluidMorph, value: isSunflowerGlidingAway)
                    .animation(YuewenMotion.gentleSettle, value: didAppear)

                if isCompactWidth {
                    ScrollView {
                        VStack(spacing: 18) {
                            leftDistributionColumn
                            rightArtisticShowcase(height: 390)
                        }
                    }
                } else {
                    HStack(alignment: .top, spacing: 26) {
                        leftDistributionColumn
                            .frame(width: leftRailWidth)
                            .frame(maxHeight: .infinity)
                            .offset(x: isSunflowerGlidingAway ? -38 : (didAppear ? 0 : -14))
                            .opacity(isSunflowerGlidingAway ? 0.0 : (didAppear ? 1.0 : 0.0))
                            .animation(YuewenMotion.sunflowerGlide, value: isSunflowerGlidingAway)
                            .animation(YuewenMotion.gentleSettle, value: didAppear)

                        rightArtisticShowcase(height: nil)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
            .padding(.horizontal, 26)
            .padding(.top, 16)
            .padding(.bottom, 22)
        }
        .onAppear {
            if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
                didAppear = true
            } else {
                withAnimation(YuewenMotion.gentleSettle) {
                    didAppear = true
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home.stage")
    }

    // MARK: - 左上角：账户与设置栏

    private var topAccountAndUtilityBar: some View {
        HStack(spacing: 12) {
            Button {
                onOpenBackupSettings()
            } label: {
                HStack(spacing: 11) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [
                                        YuewenTheme.Colors.botanicalEmerald,
                                        YuewenTheme.Colors.celadonJade
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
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
                        .foregroundStyle(YuewenTheme.Colors.secondaryText.opacity(0.75))
                        .padding(.leading, 4)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(HardRainGlassSurface(cornerRadius: 15, accentTint: YuewenTheme.Colors.botanicalEmerald))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("账户与系统设置")
            .accessibilityIdentifier("home.accountSettingsBtn")

            Spacer()

            HStack(spacing: 10) {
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

    // MARK: - 左侧栏：各类书籍分布栏

    private var leftDistributionColumn: some View {
        VStack(alignment: .leading, spacing: 16) {
            // 刊头微标与导入新卷
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text("跃文")
                            .font(.system(size: 27, weight: .bold, design: .serif))
                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                        YuewenBadge("馆藏书卷", tint: YuewenTheme.Colors.botanicalEmerald, filled: false)
                    }
                    Text("分类览目 · 轻点即展卷精读")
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

            // 类别筛选胶囊栏 + 馆藏占比分布条
            VStack(alignment: .leading, spacing: 9) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(availableCategories) { category in
                            let isSelected = (selectedCategory == category)
                            let count = bookCount(for: category)
                            Button {
                                withAnimation(YuewenMotion.fluidMorph) {
                                    selectedCategory = category
                                    sunflowerPulse += 1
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
                                                .fill(isSelected ? Color.white.opacity(0.24) : YuewenTheme.Colors.botanicalEmerald.opacity(0.11))
                                        )
                                }
                                .foregroundStyle(isSelected ? Color.white : YuewenTheme.Colors.primaryText)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 6.5)
                                .background {
                                    if isSelected {
                                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                                            .fill(YuewenTheme.Colors.botanicalEmerald)
                                            .matchedGeometryEffect(id: "activeCategoryPill", in: categoryPillNamespace)
                                    } else {
                                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                                            .fill(YuewenTheme.Colors.botanicalVeil.opacity(0.75))
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                                    .strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.75)
                                            )
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("home.category.\(category.id)")
                        }
                    }
                }

                // 分类构成比例条（PDF / EPUB / 典范馆藏）
                distributionProportionBar
            }

            // 书籍分布滚动列表
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 12) {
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
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(YuewenTheme.Colors.botanicalVeil.opacity(0.6))
                        )
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .padding(18)
        .background(HardRainGlassSurface(cornerRadius: 22, accentTint: YuewenTheme.Colors.botanicalEmerald))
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
                        .frame(width: max(10, (barGeo.size.width - 3) * pdfRatio))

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
                .frame(height: 0.75)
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

        return Button {
            launchBook(
                descriptor: BookOpeningDescriptor(
                    title: asset.displayName,
                    category: asset.folderName,
                    formatLabel: isEPUB ? "EPUB" : "PDF"
                )
            ) {
                model.openLibraryAsset(asset, activateReader: false)
            }
        } label: {
            HStack(spacing: 12) {
                // 书脊色条
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(accent)
                    .frame(width: 4.5, height: 42)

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
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .fill(YuewenTheme.Colors.elevatedCard)
                    .overlay(
                        RoundedRectangle(cornerRadius: 15, style: .continuous)
                            .strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.85)
                    )
            )
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("移除书卷", role: .destructive) {
                model.deleteLibraryAsset(asset)
            }
        }
    }

    private func sampleBookRow(_ sample: CuratedSampleBook) -> some View {
        Button {
            launchBook(
                descriptor: BookOpeningDescriptor(
                    title: sample.title,
                    category: sample.categoryLabel,
                    formatLabel: sample.badge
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
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [sample.accent, sample.accent.opacity(0.65)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: 4.5, height: 42)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(sample.title)
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                            .lineLimit(1)
                        Spacer()
                        YuewenBadge(sample.badge, tint: sample.accent, filled: true)
                    }

                    Text(sample.subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Image(systemName: "book.closed")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(sample.accent.opacity(0.85))
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .fill(YuewenTheme.Colors.elevatedCard)
                    .overlay(
                        RoundedRectangle(cornerRadius: 15, style: .continuous)
                            .strokeBorder(sample.accent.opacity(0.22), lineWidth: 0.9)
                    )
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(sample.title)
        .accessibilityIdentifier(sample.accessibilityID)
    }

    // MARK: - 右侧艺术主画布：每日金句 + 四分之一 3D 绿意金葵花

    @ViewBuilder
    private func rightArtisticShowcase(height: CGFloat?) -> some View {
        let quote = DailyQuoteProvider.quote(for: Date(), manualStep: quoteManualStep)
        let dateSeal = DailyQuoteProvider.formattedDateSeal(for: Date())
        let isDark = (colorScheme == .dark)

        ZStack(alignment: .topLeading) {
            // 极淡植物光影衬底框，无生硬线条，彻底突出白绿画卷质感
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: isDark
                            ? [
                                Color(red: 0.065, green: 0.145, blue: 0.105).opacity(0.65),
                                Color(red: 0.045, green: 0.105, blue: 0.075).opacity(0.42)
                            ]
                            : [
                                Color.white.opacity(0.62),
                                Color(red: 0.922, green: 0.965, blue: 0.935).opacity(0.50)
                            ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.8)
                )

            // 1) 右下角四分之一精细 3D 绿白描边金葵花雕塑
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
                    .frame(width: height != nil ? 330 : 460, height: height != nil ? 330 : 460)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))

            // 2) 上方空旷留白处：每日金句艺术排版
            VStack(alignment: .leading, spacing: 20) {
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
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(YuewenTheme.Colors.porcelainSurface)
                            .overlay(
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.8)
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
                                .fill(YuewenTheme.Colors.porcelainSurface)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .strokeBorder(YuewenTheme.Colors.botanicalEmerald.opacity(0.24), lineWidth: 0.8)
                                )
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("home.refreshQuoteBtn")
                }

                // 主体双语每日金句（平滑切换动效）
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .top, spacing: 14) {
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [
                                        YuewenTheme.Colors.botanicalEmerald,
                                        YuewenTheme.Colors.sunflowerGold
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .frame(width: 3, height: 64)
                            .padding(.top, 4)

                        Text("“\(quote.quoteCN)”")
                            .font(.system(size: 24, weight: .semibold, design: .serif))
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
                    insertion: .opacity.combined(with: .offset(y: 10)),
                    removal: .opacity.combined(with: .offset(y: -8))
                ))
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("home.dailyQuote")

                Spacer()

                // 左下角低干扰「回到正在阅读文档」入口（仅在已有打开文档时呈现）
                if model.currentPDFURL != nil {
                    Button {
                        launchBook(
                            descriptor: BookOpeningDescriptor(
                                title: model.currentDocumentTitle,
                                category: model.currentMediaFormat == .epub ? "继续 EPUB" : "继续 PDF",
                                formatLabel: model.currentMediaFormat == .epub ? "EPUB" : "PDF"
                            )
                        ) {
                            // 保留当前已加载文档页码与笔迹直接延续进入
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "book.pages")
                                .font(.system(size: 12.5, weight: .semibold))
                            Text("继续研读 · \(model.currentDocumentTitle)")
                                .font(.system(size: 12, weight: .semibold))
                                .lineLimit(1)
                        }
                    }
                    .buttonStyle(SwissButtonStyle(.primary, compact: true))
                    .accessibilityIdentifier("home.resumeCurrentBtn")
                }
            }
            .padding(28)
            .opacity(isSunflowerGlidingAway ? 0 : 1)
            .offset(y: isSunflowerGlidingAway ? -14 : 0)
            .animation(YuewenMotion.sunflowerGlide, value: isSunflowerGlidingAway)
        }
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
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
