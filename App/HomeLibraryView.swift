import SwiftUI
import UIKit

@MainActor
private final class HomeAnchorRectCache {
    var rects: [String: CGRect] = [:]
}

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

/// 跃文 V8.2 · 精装对开手账首页（左窄栏奶油纸页索引 × 装订书脊 × 右侧大比例硬壳双框精装封面）：
/// - 取消生硬外围留边，左栏奶油纸页紧贴视口左缘并通过立体书脊凹槽衔接全幅深墨绿硬壳封面；
/// - 右侧硬壳板配备双层烫金盲压边框、对数黄金螺线（`φ = 1.618 · √2`）构图线与折棱金属雕版花卉；
/// - 融入可下拉丝带续读、轻点诗签拓印剪贴板、悬停光影随动及左栏翻页活码角标等克制巧思。
public struct HomeLibraryView: View {
    @Bindable public var model: PrototypeWorkspaceModel
    public let onTapOpenDocuments: () -> Void
    public let onOpenBackdropSettings: (_ anchor: CGRect?) -> Void
    public let onOpenDictionary: (_ anchor: CGRect?) -> Void
    public let onOpenBackupSettings: (_ anchor: CGRect?) -> Void
    public let onOpenSearch: (_ anchor: CGRect?) -> Void
    public let onOpenTechTree: ((_ anchor: CGRect?) -> Void)?
    public let onOpenBookWithTransition: ((BookOpeningDescriptor, @escaping @MainActor () -> Void) -> Void)?
    public let isSunflowerGlidingAway: Bool

    @State private var selectedCategory: LibraryCategoryFilter = .all
    @State private var quoteManualStep: Int = 0
    @State private var sunflowerPulse: Int = 0
    @State private var loadedCovers: [String: UIImage] = [:]
    @State private var loadedPageCounts: [String: Int] = [:]
    @State private var previewPageProgress: [String: Int] = [:]
    @State private var hoveredBookKey: String?
    @State private var anchorCache = HomeAnchorRectCache()
    @State private var quoteUnderlineTrim: CGFloat = 1.0
    @State private var slipInsertFlash: Bool = false
    @State private var ribbonPullOffset: CGFloat = 0
    @State private var spiralTraceProgress: CGFloat = 0.0
    @State private var boardLightPhase: Double = 0.22
    @State private var quoteCopiedToastVisible: Bool = false
    @Namespace private var filterTabNamespace
    @Environment(\.colorScheme) private var colorScheme

    public init(
        model: PrototypeWorkspaceModel,
        onTapOpenDocuments: @escaping () -> Void,
        onOpenBackdropSettings: @escaping (_ anchor: CGRect?) -> Void,
        onOpenDictionary: @escaping (_ anchor: CGRect?) -> Void,
        onOpenBackupSettings: @escaping (_ anchor: CGRect?) -> Void,
        onOpenSearch: @escaping (_ anchor: CGRect?) -> Void = { _ in },
        onOpenTechTree: ((_ anchor: CGRect?) -> Void)? = nil,
        onOpenBookWithTransition: ((BookOpeningDescriptor, @escaping @MainActor () -> Void) -> Void)? = nil,
        isSunflowerGlidingAway: Bool = false
    ) {
        self.model = model
        self.onTapOpenDocuments = onTapOpenDocuments
        self.onOpenBackdropSettings = onOpenBackdropSettings
        self.onOpenDictionary = onOpenDictionary
        self.onOpenBackupSettings = onOpenBackupSettings
        self.onOpenSearch = onOpenSearch
        self.onOpenTechTree = onOpenTechTree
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
                accent: YuewenTheme.PaperLedger.spineLeather
            ),
            CuratedSampleBook(
                id: "singleColumn",
                accessibilityID: "home.sample.singleColumn",
                title: "单栏英文文献",
                subtitle: "向量字符精准点选译注",
                format: .pdf,
                categoryLabel: "英文期刊",
                accent: YuewenTheme.PaperLedger.spineLeather
            ),
            CuratedSampleBook(
                id: "twoColumn",
                accessibilityID: "home.sample.twoColumn",
                title: "双栏学术排版",
                subtitle: "跨栏连贯阅读与取词",
                format: .pdf,
                categoryLabel: "论文集",
                accent: YuewenTheme.PaperLedger.spineLeather
            ),
            CuratedSampleBook(
                id: "epub",
                accessibilityID: "home.sample.epub",
                title: "On Retrieval Practice",
                subtitle: "自由流式排印 · 记忆提取研读",
                format: .epub,
                categoryLabel: "认知随笔",
                accent: YuewenTheme.PaperLedger.spineOrangeBand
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
        case .all: return model.libraryAssets
        case .pdf: return model.libraryAssets.filter { $0.mediaFormat == .pdf }
        case .epub: return model.libraryAssets.filter { $0.mediaFormat == .epub }
        case .folder(let name): return model.libraryAssets.filter { $0.folderName == name }
        }
    }

    private var filteredSamples: [CuratedSampleBook] {
        switch selectedCategory {
        case .all: return curatedSamples
        case .pdf: return curatedSamples.filter { $0.format == .pdf }
        case .epub: return curatedSamples.filter { $0.format == .epub }
        case .folder: return []
        }
    }

    private var coverLoadTaskKey: String {
        let assetKeys = model.libraryAssets.map(\.assetID).joined(separator: ",")
        return "\(assetKeys)|samples:\(curatedSamples.count)"
    }

    public var body: some View {
        let tokens = YuewenPaletteTokens.resolve(model.palettePreset)

        GeometryReader { geo in
            responsiveColumns(in: geo, tokens: tokens)
        }
        .onPreferenceChange(YuewenAnchorRectsKey.self) { next in
            anchorCache.rects.merge(next, uniquingKeysWith: { _, latest in latest })
        }
        .task(id: coverLoadTaskKey) {
            await preloadVisibleBookCovers()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home.stage")
    }

    @ViewBuilder
    private func responsiveColumns(in geo: GeometryProxy, tokens: YuewenPaletteTokens) -> some View {
        let isCompactWidth = geo.size.width < 760
        let isLandscape = geo.size.width >= geo.size.height
        let spineWidth: CGFloat = 10
        let rawLeftW = isLandscape ? geo.size.width * 0.242 : geo.size.width * 0.282
        let leftLedgerWidth = min(max(248, rawLeftW), 308)

        if isCompactWidth {
            ScrollView {
                VStack(spacing: YuewenMath.fib13) {
                    leftSkeuomorphicPaperLedger(tokens: tokens)
                    rightDarkCarvedMonolith(
                        stageSize: CGSize(width: geo.size.width - 16, height: 580),
                        isLandscape: false,
                        tokens: tokens
                    )
                    .frame(height: 580)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 8)
            }
        } else {
            let rightWidth = max(420, geo.size.width - leftLedgerWidth - spineWidth)
            HStack(alignment: .top, spacing: 0) {
                leftSkeuomorphicPaperLedger(tokens: tokens)
                    .frame(width: leftLedgerWidth)
                    .frame(maxHeight: .infinity)
                    .offset(x: isSunflowerGlidingAway ? -34 : 0)
                    .opacity(isSunflowerGlidingAway ? 0.0 : 1.0)
                    .animation(YuewenMotion.sunflowerGlide, value: isSunflowerGlidingAway)

                centerSpineSeam(tokens: tokens)
                    .frame(width: spineWidth)
                    .frame(maxHeight: .infinity)

                rightDarkCarvedMonolith(
                    stageSize: CGSize(width: rightWidth, height: geo.size.height),
                    isLandscape: isLandscape,
                    tokens: tokens
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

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
            if loadedCovers[req.cacheKey] == nil || loadedPageCounts[req.cacheKey] == nil {
                let img = await BookCoverService.shared.loadCover(for: req)
                let cnt = BookCoverService.shared.cachedPageCount(for: req)
                if !Task.isCancelled {
                    loadedCovers[req.cacheKey] = img
                    if let cnt {
                        loadedPageCounts[req.cacheKey] = cnt
                    }
                }
            }
        }
    }

    // MARK: - 中央拟物书脊装订铰链缝

    private func centerSpineSeam(tokens: YuewenPaletteTokens) -> some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color.black.opacity(0.22),
                    tokens.elevatedColor.opacity(0.95),
                    tokens.surfaceColor
                ],
                startPoint: .leading,
                endPoint: .trailing
            )

            VStack(spacing: 18) {
                ForEach(0..<32, id: \.self) { _ in
                    Rectangle()
                        .fill(tokens.sparkColor.opacity(0.26))
                        .frame(width: 4.5, height: 1.0)
                }
            }

            HStack(spacing: 0) {
                Rectangle()
                    .fill(Color.black.opacity(0.32))
                    .frame(width: 1.0)
                Spacer()
                Rectangle()
                    .fill(tokens.sparkColor.opacity(0.35))
                    .frame(width: 0.9)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: - 左栏：奶油纸页索引手账 × 可拉续读丝带 × 藏书卡签

    private func leftSkeuomorphicPaperLedger(tokens: YuewenPaletteTokens) -> some View {
        ZStack(alignment: .topLeading) {
            YuewenTheme.PaperLedger.paperBase
                .ignoresSafeArea(edges: .bottom)

            Image(uiImage: FrostedGrainTextureProvider.tileImage)
                .resizable(resizingMode: .tile)
                .opacity(0.24)
                .ignoresSafeArea(edges: .bottom)
                .allowsHitTesting(false)
                .accessibilityHidden(true)

            // 右边缘手账页叠厚感（紧邻中央装订书脊的柔阴影）
            HStack {
                Spacer()
                LinearGradient(
                    colors: [Color.clear, Color.black.opacity(0.085)],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(width: 14)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 11) {
                // 1) 左上角「藏书票 · 账户与设置」印签卡片
                accountExLibrisButton

                // 2) 手账标题与「+ 收录」胶囊标签
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("跃文手账")
                            .font(YuewenFonts.displaySerif(size: 25, bold: true))
                            .tracking(1.0)
                            .foregroundStyle(YuewenTheme.PaperLedger.inkPrimary)
                        Text("EX LIBRIS · VOL. VIII")
                            .font(YuewenFonts.manuscriptHand(size: 10, italic: true))
                            .foregroundStyle(YuewenTheme.PaperLedger.inkSecondary)
                    }

                    Spacer()

                    Button {
                        withAnimation(YuewenMotion.snappyTap) {
                            slipInsertFlash = true
                        }
                        Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 140_000_000)
                            slipInsertFlash = false
                            onTapOpenDocuments()
                        }
                    } label: {
                        let pillShape = ArchitecturalChamferShape(topLeading: 1, topTrailing: 7, bottomTrailing: 1, bottomLeading: 5)
                        HStack(spacing: 4) {
                            Image(systemName: "plus")
                                .font(.system(size: 10.5, weight: .bold))
                            Text("收录")
                                .font(YuewenFonts.displaySerif(size: 12, bold: true))
                        }
                        .foregroundStyle(YuewenTheme.PaperLedger.paperBase)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            pillShape.fill(YuewenTheme.PaperLedger.spineLeather)
                                .overlay(pillShape.strokeBorder(YuewenTheme.PaperLedger.spineOrangeBand.opacity(0.65), lineWidth: 0.9))
                        )
                        .scaleEffect(slipInsertFlash ? 1.06 : 1.0)
                        .offset(y: slipInsertFlash ? -2 : 0)
                    }
                    .buttonStyle(.plain)
                    .trackYuewenAnchor("home.openDocumentsBtn")
                    .accessibilityLabel("打开或导入资料")
                    .accessibilityIdentifier("home.openDocumentsBtn")
                }

                // 3) 收敛边框分节过滤器轨道（全部 | 册子 | 书卷）
                categorySegmentedTrack

                // 4) 框线索引书籍卡签列表
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 8) {
                        let assetBaseIndex = 1
                        ForEach(Array(filteredAssets.enumerated()), id: \.element.id) { idx, asset in
                            paperImportedAssetRow(asset, ordinal: assetBaseIndex + idx)
                        }

                        let sampleOffset = filteredAssets.count + 1
                        ForEach(Array(filteredSamples.enumerated()), id: \.element.id) { idx, sample in
                            paperSampleBookRow(sample, ordinal: sampleOffset + idx)
                        }

                        if filteredAssets.isEmpty && filteredSamples.isEmpty {
                            Text("纸页留白待墨，点「收录」纳入卷宗。")
                                .font(YuewenFonts.manuscriptHand(size: 13.5, italic: false))
                                .foregroundStyle(YuewenTheme.PaperLedger.inkSecondary)
                                .padding(.vertical, 20)
                        }
                    }
                    .padding(.vertical, 2)
                }

                // 5) 静读藏书尾跋印记（收束左栏底部留白，增添手账典藏感）
                ledgerFooterColophon
            }
            .padding(.horizontal, 15)
            .padding(.top, 20)
            .padding(.bottom, 14)

            // 左上方可下拉丝带书签条（轻拉或轻点即可直达最近阅读位置）
            interactiveBookmarkRibbon
                .offset(x: 19, y: -2)
        }
    }

    private var categorySegmentedTrack: some View {
        let trackShape = ArchitecturalChamferShape(uniform: 5)
        let activeShape = ArchitecturalChamferShape(uniform: 4)
        let useEqualFill = availableCategories.count <= 3

        let buttonsRow = HStack(spacing: 3) {
            ForEach(availableCategories) { category in
                let isSelected = (selectedCategory == category)
                Button {
                    withAnimation(YuewenMotion.snappyTap) {
                        selectedCategory = category
                        sunflowerPulse += 1
                    }
                } label: {
                    HStack(spacing: 4) {
                        InkCategoryNibIcon(category: category, highlighted: isSelected)
                            .frame(width: 13, height: 13)
                        Text(category.title)
                            .font(isSelected
                                ? YuewenFonts.displaySerif(size: 12.5, bold: true)
                                : YuewenFonts.manuscriptHand(size: 12.5, italic: false))
                            .foregroundStyle(
                                isSelected
                                    ? YuewenTheme.PaperLedger.inkPrimary
                                    : YuewenTheme.PaperLedger.inkSecondary
                            )
                            .lineLimit(1)
                    }
                    .frame(maxWidth: useEqualFill ? .infinity : nil, minHeight: 28)
                    .padding(.horizontal, useEqualFill ? 4 : 9)
                    .padding(.vertical, 3)
                    .background(
                        Group {
                            if isSelected {
                                activeShape
                                    .fill(YuewenTheme.PaperLedger.paperBase)
                                    .overlay(activeShape.strokeBorder(YuewenTheme.PaperLedger.inkPrimary.opacity(0.24), lineWidth: 0.85))
                                    .shadow(color: Color.black.opacity(0.06), radius: 2, y: 1)
                                    .matchedGeometryEffect(id: "ledgerCatPill", in: filterTabNamespace)
                            }
                        }
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("home.category.\(category.id)")
            }
        }
        .padding(3)

        return Group {
            if useEqualFill {
                buttonsRow
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    buttonsRow
                }
            }
        }
        .background(
            trackShape
                .fill(YuewenTheme.PaperLedger.paperUnderSheet.opacity(0.50))
                .overlay(trackShape.strokeBorder(YuewenTheme.PaperLedger.inkPrimary.opacity(0.16), lineWidth: 0.9))
        )
    }

    private var interactiveBookmarkRibbon: some View {
        let stretchHeight = 20 + max(0, min(26, ribbonPullOffset))
        return ZStack(alignment: .topLeading) {
            Path { p in
                p.move(to: CGPoint(x: 0, y: 0))
                p.addLine(to: CGPoint(x: 13, y: 0))
                p.addLine(to: CGPoint(x: 13, y: stretchHeight))
                p.addLine(to: CGPoint(x: 6.5, y: stretchHeight - 5.5))
                p.addLine(to: CGPoint(x: 0, y: stretchHeight))
                p.closeSubpath()
            }
            .fill(YuewenTheme.PaperLedger.marginOrangeRule)
            .overlay(
                Path { p in
                    p.move(to: CGPoint(x: 3.2, y: 0))
                    p.addLine(to: CGPoint(x: 3.2, y: stretchHeight - 3.5))
                }
                .stroke(YuewenTheme.PaperLedger.paperBase.opacity(0.72), lineWidth: 0.9)
            )
            .frame(width: 14, height: stretchHeight + 2)

            if ribbonPullOffset > 8 {
                Text("松手续读")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(YuewenTheme.PaperLedger.paperBase)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(YuewenTheme.PaperLedger.spineLeather)
                    .offset(x: 18, y: max(4, ribbonPullOffset - 2))
            }
        }
        .contentShape(Rectangle().inset(by: -8))
        .onTapGesture {
            resumeTopRecentBook()
        }
        .gesture(
            DragGesture(minimumDistance: 3)
                .onChanged { val in
                    ribbonPullOffset = max(0, min(26, val.translation.height))
                }
                .onEnded { val in
                    let pulled = val.translation.height > 12
                    withAnimation(YuewenMotion.snappyTap) {
                        ribbonPullOffset = 0
                    }
                    if pulled {
                        resumeTopRecentBook()
                    }
                }
        )
        .accessibilityLabel("丝带书签：轻点或下拉直接续读上次文稿")
        .accessibilityIdentifier("home.ribbonResumeBtn")
    }

    @MainActor
    private func resumeTopRecentBook() {
        if let firstAsset = model.libraryAssets.first {
            let fileURL = model.assetsDirectory.appendingPathComponent(firstAsset.localFileName)
            let isEPUB = (firstAsset.mediaFormat == .epub)
            let req = BookCoverRequest.importedAsset(
                assetID: firstAsset.assetID,
                fileURL: fileURL,
                format: firstAsset.mediaFormat,
                title: firstAsset.displayName,
                subtitle: firstAsset.folderName
            )
            launchBook(
                descriptor: BookOpeningDescriptor(
                    title: firstAsset.displayName,
                    category: firstAsset.folderName,
                    formatLabel: "",
                    visualKind: isEPUB ? .boundVolume : .sheafOfPages,
                    originFrame: anchorCache.rects["book.asset.\(firstAsset.assetID)"],
                    coverImage: loadedCovers[req.cacheKey] ?? BookCoverService.shared.cachedCover(for: req)
                )
            ) {
                model.openLibraryAsset(firstAsset, activateReader: false)
            }
        } else if let firstSample = curatedSamples.first {
            let req = firstSample.coverRequest
            launchBook(
                descriptor: BookOpeningDescriptor(
                    title: firstSample.title,
                    category: firstSample.categoryLabel,
                    formatLabel: "",
                    visualKind: firstSample.visualKind,
                    originFrame: anchorCache.rects[firstSample.accessibilityID],
                    coverImage: loadedCovers[req.cacheKey] ?? BookCoverService.shared.cachedCover(for: req)
                )
            ) {
                Task { @MainActor in
                    let url = await Self.prepareBuiltInMultiPageSamplePDFURL()
                    await model.openLocalPDFAsync(at: url, title: "学术样章：跨页多义词典")
                }
            }
        }
    }

    private var ledgerFooterColophon: some View {
        let totalCount = model.libraryAssets.count + curatedSamples.count
        let dictCount = model.translationEngine.savedEntries.count
        return HStack(spacing: 6) {
            Rectangle()
                .fill(YuewenTheme.PaperLedger.inkSecondary.opacity(0.28))
                .frame(height: 0.7)
            Text("藏卷 \(totalCount) · 词条 \(dictCount)")
                .font(YuewenFonts.manuscriptHand(size: 10, italic: true))
                .foregroundStyle(YuewenTheme.PaperLedger.inkSecondary.opacity(0.76))
                .fixedSize()
            Rectangle()
                .fill(YuewenTheme.PaperLedger.inkSecondary.opacity(0.28))
                .frame(height: 0.7)
        }
        .padding(.top, 2)
        .accessibilityHidden(true)
    }

    private var accountExLibrisButton: some View {
        let stampShape = ArchitecturalChamferShape(uniform: 5)
        let btnID = "home.accountSettingsBtn"
        return Button {
            onOpenBackupSettings(anchorCache.rects[btnID])
        } label: {
            HStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(YuewenTheme.PaperLedger.marginOrangeRule)
                        .frame(width: 28, height: 28)
                        .overlay(
                            RoundedRectangle(cornerRadius: 2.5)
                                .inset(by: 2)
                                .strokeBorder(YuewenTheme.PaperLedger.paperBase.opacity(0.85), lineWidth: 0.85)
                        )
                    Text("阅")
                        .font(YuewenFonts.calligraphySignature(size: 15))
                        .foregroundStyle(YuewenTheme.PaperLedger.paperBase)
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text("账户与设置")
                        .font(YuewenFonts.displaySerif(size: 13.5, bold: true))
                        .foregroundStyle(YuewenTheme.PaperLedger.inkPrimary)
                    Text(model.engineKind == .openAICompatible ? "EX LIBRIS · 云端秘钥" : "EX LIBRIS · 本机档案")
                        .font(YuewenFonts.manuscriptHand(size: 10, italic: true))
                        .foregroundStyle(YuewenTheme.PaperLedger.inkSecondary)
                        .lineLimit(1)
                }

                Spacer()

                Image(systemName: "arrow.up.right")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(YuewenTheme.PaperLedger.inkSecondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                stampShape.fill(YuewenTheme.PaperLedger.paperUnderSheet.opacity(0.42))
                    .overlay(
                        stampShape.strokeBorder(YuewenTheme.PaperLedger.inkPrimary.opacity(0.24), lineWidth: 0.9)
                    )
            )
        }
        .buttonStyle(.plain)
        .trackYuewenAnchor(btnID)
        .accessibilityLabel("账户与设置")
        .accessibilityIdentifier(btnID)
    }

    private func paperImportedAssetRow(_ asset: LibraryAssetRecord, ordinal: Int) -> some View {
        let isEPUB = (asset.mediaFormat == .epub)
        let accent = isEPUB ? YuewenTheme.PaperLedger.spineOrangeBand : YuewenTheme.PaperLedger.spineLeather
        let visualKind: BookVisualKind = isEPUB ? .boundVolume : .sheafOfPages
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
        let anchorID = "book.asset.\(asset.assetID)"
        let total = max(1, loadedPageCounts[req.cacheKey] ?? asset.pageCount)
        let flippedPage = previewPageProgress[req.cacheKey] ?? 1
        let pageBadgeText = flippedPage > 1
            ? "p.\(flippedPage)/\(total)\(isEPUB ? "c" : "p")"
            : "\(total)\(isEPUB ? "章" : "p")"

        let openBookAction: @MainActor () -> Void = {
            launchBook(
                descriptor: BookOpeningDescriptor(
                    title: asset.displayName,
                    category: asset.folderName,
                    formatLabel: "",
                    visualKind: visualKind,
                    originFrame: anchorCache.rects[anchorID],
                    coverImage: cover
                )
            ) {
                model.openLibraryAsset(asset, activateReader: false)
            }
        }

        return ledgerBookCardShell(
            cacheKey: req.cacheKey,
            anchorID: anchorID,
            isHovered: isHovered,
            isAccentHighlight: flippedPage > 1 || asset.lastReadPage > 0,
            isEPUB: isEPUB
        ) {
            BookCover3DPreview(
                title: asset.displayName,
                kind: visualKind,
                accent: accent,
                coverImage: cover,
                width: 44,
                height: 60,
                interactiveTilt: true,
                request: req,
                onTapOpen: { openBookAction() },
                onPreviewPageChanged: { cur, count in
                    previewPageProgress[req.cacheKey] = cur
                    loadedPageCounts[req.cacheKey] = count
                }
            )
            .rotationEffect(.degrees(isHovered ? -2.0 : 0))
            .accessibilityIdentifier("book.preview.\(asset.assetID)")

            Button {
                openBookAction()
            } label: {
                HStack(alignment: .bottom, spacing: 4) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(String(format: "No.%02d", ordinal))
                            .font(YuewenFonts.manuscriptHand(size: 10, italic: true))
                            .foregroundStyle(YuewenTheme.PaperLedger.marginOrangeRule)
                        Text(asset.displayName)
                            .font(YuewenFonts.displaySerif(size: 13, bold: true))
                            .foregroundStyle(YuewenTheme.PaperLedger.inkPrimary)
                            .lineLimit(1)
                        Text("\(asset.folderName) · 第 \(asset.lastReadPage + 1) 页")
                            .font(YuewenFonts.manuscriptHand(size: 10.5, italic: false))
                            .foregroundStyle(YuewenTheme.PaperLedger.inkSecondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 2)
                    Text(pageBadgeText)
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(
                            flippedPage > 1
                                ? YuewenTheme.PaperLedger.paperBase
                                : YuewenTheme.PaperLedger.inkSecondary
                        )
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(
                            RoundedRectangle(cornerRadius: 3)
                                .fill(flippedPage > 1
                                    ? YuewenTheme.PaperLedger.marginOrangeRule
                                    : YuewenTheme.PaperLedger.paperUnderSheet.opacity(0.65))
                        )
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .contextMenu {
            Button("移出手账书目", role: .destructive) {
                model.deleteLibraryAsset(asset)
            }
        }
    }

    private func paperSampleBookRow(_ sample: CuratedSampleBook, ordinal: Int) -> some View {
        let req = sample.coverRequest
        let cover = loadedCovers[req.cacheKey] ?? BookCoverService.shared.cachedCover(for: req)
        let isHovered = (hoveredBookKey == req.cacheKey)
        let anchorID = sample.accessibilityID
        let isEPUB = (sample.visualKind == .boundVolume)
        let rawCount = loadedPageCounts[req.cacheKey] ?? (isEPUB ? 3 : (sample.id == "multiPage" ? 2 : 1))
        let displayTotal = isEPUB ? max(1, rawCount - 1) : rawCount
        let flippedPage = previewPageProgress[req.cacheKey] ?? 1
        let pageBadgeText = flippedPage > 1
            ? "p.\(flippedPage)/\(displayTotal)\(isEPUB ? "c" : "p")"
            : "\(displayTotal)\(isEPUB ? "章" : "p")"

        let openSampleAction: @MainActor () -> Void = {
            launchBook(
                descriptor: BookOpeningDescriptor(
                    title: sample.title,
                    category: sample.categoryLabel,
                    formatLabel: "",
                    visualKind: sample.visualKind,
                    originFrame: anchorCache.rects[anchorID],
                    coverImage: cover
                )
            ) {
                switch sample.id {
                case "multiPage":
                    Task { @MainActor in
                        let url = await Self.prepareBuiltInMultiPageSamplePDFURL()
                        await model.openLocalPDFAsync(at: url, title: "学术样章：跨页多义词典")
                    }
                case "singleColumn":
                    if let url = Bundle.main.url(forResource: "clean_single_column", withExtension: "pdf", subdirectory: "Fixtures")
                        ?? Bundle.main.url(forResource: "clean_single_column", withExtension: "pdf") {
                        Task { @MainActor in
                            await model.openLocalPDFAsync(at: url, title: "内置样本：单栏英文")
                        }
                    }
                case "twoColumn":
                    if let url = Bundle.main.url(forResource: "two_column_academic", withExtension: "pdf", subdirectory: "Fixtures")
                        ?? Bundle.main.url(forResource: "two_column_academic", withExtension: "pdf") {
                        Task { @MainActor in
                            await model.openLocalPDFAsync(at: url, title: "内置样本：双栏排版")
                        }
                    }
                default:
                    Task { @MainActor in
                        let url = await Self.prepareBuiltInDemoEPUBURL()
                        await model.openLocalEPUBAsync(at: url, title: "On Retrieval Practice (EPUB 示例)")
                    }
                }
            }
        }

        return ledgerBookCardShell(
            cacheKey: req.cacheKey,
            anchorID: anchorID,
            isHovered: isHovered,
            isAccentHighlight: ordinal == 1 || flippedPage > 1,
            isEPUB: isEPUB
        ) {
            BookCover3DPreview(
                title: sample.title,
                kind: sample.visualKind,
                accent: sample.accent,
                coverImage: cover,
                width: 44,
                height: 60,
                interactiveTilt: true,
                request: req,
                onTapOpen: { openSampleAction() },
                onPreviewPageChanged: { cur, count in
                    previewPageProgress[req.cacheKey] = cur
                    loadedPageCounts[req.cacheKey] = count
                }
            )
            .rotationEffect(.degrees(isHovered ? -2.0 : 0))
            .accessibilityIdentifier("book.preview.\(sample.id)")

            Button {
                openSampleAction()
            } label: {
                HStack(alignment: .bottom, spacing: 4) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(String(format: "No.%02d", ordinal))
                            .font(YuewenFonts.manuscriptHand(size: 10, italic: true))
                            .foregroundStyle(YuewenTheme.PaperLedger.marginOrangeRule)
                        Text(sample.title)
                            .font(YuewenFonts.displaySerif(size: 13, bold: true))
                            .foregroundStyle(YuewenTheme.PaperLedger.inkPrimary)
                            .lineLimit(1)
                        Text(sample.subtitle)
                            .font(YuewenFonts.manuscriptHand(size: 10.5, italic: false))
                            .foregroundStyle(YuewenTheme.PaperLedger.inkSecondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 2)
                    Text(pageBadgeText)
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(
                            flippedPage > 1
                                ? YuewenTheme.PaperLedger.paperBase
                                : YuewenTheme.PaperLedger.inkSecondary
                        )
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(
                            RoundedRectangle(cornerRadius: 3)
                                .fill(flippedPage > 1
                                    ? YuewenTheme.PaperLedger.marginOrangeRule
                                    : YuewenTheme.PaperLedger.paperUnderSheet.opacity(0.65))
                        )
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(sample.title)
            .accessibilityIdentifier(sample.accessibilityID)
        }
    }

    private func ledgerBookCardShell<Content: View>(
        cacheKey: String,
        anchorID: String,
        isHovered: Bool,
        isAccentHighlight: Bool,
        isEPUB: Bool,
        @ViewBuilder content: () -> Content
    ) -> some View {
        let cardShape = YuewenAtelierTokens.chamferShape(topLeading: 1.5, topTrailing: 8, bottomTrailing: 1.5, bottomLeading: 5)
        return HStack(spacing: 9) {
            content()
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 8)
        .background(
            cardShape
                .fill(isHovered ? YuewenTheme.PaperLedger.paperBase : YuewenTheme.PaperLedger.paperUnderSheet.opacity(0.36))
                .overlay(
                    cardShape.strokeBorder(
                        isAccentHighlight || isHovered
                            ? YuewenTheme.PaperLedger.marginOrangeRule.opacity(isHovered ? 0.88 : 0.48)
                            : YuewenTheme.PaperLedger.inkPrimary.opacity(0.18),
                        lineWidth: isAccentHighlight || isHovered ? 1.05 : 0.85
                    )
                )
        )
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(isEPUB ? YuewenTheme.PaperLedger.marginOrangeRule.opacity(0.85) : YuewenTheme.PaperLedger.spineLeather.opacity(0.82))
                .frame(width: 2.5)
                .padding(.vertical, 7)
        }
        .overlay(alignment: .trailing) {
            if isAccentHighlight || isHovered {
                Rectangle()
                    .fill(isEPUB ? YuewenTheme.PaperLedger.marginOrangeRule : YuewenTheme.PaperLedger.spineLeather)
                    .frame(width: 2.5, height: 22)
                    .padding(.trailing, 1)
            }
        }
        .trackYuewenAnchor(anchorID)
        .onHover { inside in
            withAnimation(YuewenMotion.snappyTap) {
                hoveredBookKey = inside ? cacheKey : (hoveredBookKey == cacheKey ? nil : hoveredBookKey)
                if inside { sunflowerPulse += 1 }
            }
        }
    }

    // MARK: - 右侧栏：无接缝硬壳精装封皮 × 双框盲压线 × 黄金螺线构图与折棱金葵

    @ViewBuilder
    private func rightDarkCarvedMonolith(stageSize: CGSize, isLandscape: Bool, tokens: YuewenPaletteTokens) -> some View {
        let quote = DailyQuoteProvider.quote(for: Date(), manualStep: quoteManualStep)
        let dateSeal = DailyQuoteProvider.formattedDateSeal(for: Date())
        let isDark = (colorScheme == .dark)
        let plateSide: CGFloat = isLandscape
            ? max(420, min(stageSize.width * 0.78, stageSize.height * 0.80))
            : max(390, min(stageSize.width * 0.86, stageSize.height * 0.56))

        ZStack(alignment: .topLeading) {
            // 1) 全幅硬壳精装封面底板
            tokens.surfaceColor
                .ignoresSafeArea(edges: .bottom)

            // 细微表面肌理光泽
            Image(uiImage: FrostedGrainTextureProvider.tileImage)
                .resizable(resizingMode: .tile)
                .opacity(isDark ? 0.14 : 0.18)
                .ignoresSafeArea(edges: .bottom)
                .allowsHitTesting(false)
                .accessibilityHidden(true)

            // 双层细金线盲压边框 + 直角折线饰边
            blindTooledCoverBorders(tokens: tokens)
                .allowsHitTesting(false)
                .accessibilityHidden(true)

            // 2) 全板对数黄金螺线（φ = 1.618 · √2）数理构图背景层（延展至顶部与中央，不被花盘方框截断）
            FolioMathematicalBlueprintCanvas(
                palettePreset: model.palettePreset,
                flowerSide: plateSide,
                lightPhase: boardLightPhase,
                spiralTraceProgress: spiralTraceProgress
            )

            // 3) 右下角巨幅折棱黄铜雕版花盘
            VStack {
                Spacer()
                HStack {
                    Spacer()
                    GoldenSunflower3DView(
                        motif: model.carvedMotif,
                        palettePreset: model.palettePreset,
                        isDarkTheme: isDark,
                        plateSurfaceColor: tokens.surfaceColor,
                        interactionPulse: sunflowerPulse,
                        isGlidingAway: isSunflowerGlidingAway
                    ) {
                        triggerFlowerAndSpiralPulse()
                    }
                    .frame(width: plateSide, height: plateSide)
                }
            }

            // 4) 前封图文内容层：统一单行顶栏 + 诗签正反拓印 + 底左单行微雕章阵列
            VStack(alignment: .leading, spacing: 0) {
                // 单行整合天眉：日期与硬壳印铭 + 透明铜绿工具四键
                let isCompactHeader = stageSize.width < 600
                HStack(alignment: .center, spacing: isCompactHeader ? 8 : 10) {
                    HStack(spacing: isCompactHeader ? 5 : 6) {
                        Rectangle()
                            .fill(tokens.sparkColor)
                            .frame(width: 5, height: 5)
                        Text("\(dateSeal.monthLabel) · \(dateSeal.dayNumber)日 · \(dateSeal.weekdayLabel)")
                            .font(YuewenFonts.humanistUI(size: 11, weight: .semibold))
                            .tracking(isCompactHeader ? 0.5 : 0.8)
                            .foregroundStyle(tokens.secondaryColor)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                        Text("|")
                            .font(.system(size: 11, weight: .light))
                            .foregroundStyle(tokens.hairlineColor)
                        Text(isCompactHeader ? "FOLIO · φ × √2" : "HARDCOVER FOLIO · φ × √2")
                            .font(YuewenFonts.humanistUI(size: 10, weight: .bold))
                            .tracking(isCompactHeader ? 0.7 : 0.9)
                            .foregroundStyle(tokens.sparkColor.opacity(0.90))
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                    }

                    Spacer(minLength: 8)

                    HStack(spacing: isCompactHeader ? 5 : 6) {
                        techTreeAtlasEntryPill(tokens: tokens)
                        monolithGlassUtilityPill(
                            title: "光影",
                            icon: "sun.max",
                            id: "home.backdropBtn",
                            tokens: tokens,
                            action: { onOpenBackdropSettings(anchorCache.rects["home.backdropBtn"]) }
                        )
                        monolithGlassUtilityPill(
                            title: model.translationEngine.savedEntries.isEmpty
                                ? "词典"
                                : "词典 \(model.translationEngine.savedEntries.count)",
                            icon: "book.closed",
                            id: "home.dictionaryBtn",
                            tokens: tokens,
                            action: { onOpenDictionary(anchorCache.rects["home.dictionaryBtn"]) }
                        )
                        monolithGlassUtilityPill(
                            title: "检索",
                            icon: "magnifyingglass",
                            id: "home.searchBtn",
                            tokens: tokens,
                            action: { onOpenSearch(anchorCache.rects["home.searchBtn"]) }
                        )
                    }
                }
                .padding(.bottom, 12)

                Rectangle()
                    .fill(tokens.hairlineColor.opacity(0.65))
                    .frame(height: 0.8)
                    .padding(.bottom, isLandscape ? 26 : 30)

                // 每日金句烫印（轻点句身即可拓印到剪贴板，右下旁嵌精致「↻ 换一签」活字印钮）
                dailyQuoteSection(quote: quote, isLandscape: isLandscape, tokens: tokens)

                Spacer(minLength: 16)
            }
            .padding(.horizontal, 28)
            .padding(.top, 22)
            .padding(.bottom, 22)
            .opacity(isSunflowerGlidingAway ? 0 : 1)
            .offset(y: isSunflowerGlidingAway ? -14 : 0)
            .animation(YuewenMotion.sunflowerGlide, value: isSunflowerGlidingAway)
        }
    }

    private func blindTooledCoverBorders(tokens: YuewenPaletteTokens) -> some View {
        ZStack {
            Rectangle()
                .inset(by: 11)
                .strokeBorder(tokens.sparkColor.opacity(0.30), lineWidth: 0.85)
            Rectangle()
                .inset(by: 15)
                .strokeBorder(tokens.hairlineColor.opacity(0.55), lineWidth: 0.65)
        }
        .padding(.bottom, 4)
    }

    private func dailyQuoteSection(quote: DailyQuoteEntry, isLandscape: Bool, tokens: YuewenPaletteTokens) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 14) {
                    Rectangle()
                        .fill(tokens.sparkColor.opacity(0.88))
                        .frame(width: 2.5, height: isLandscape ? 64 : 74)
                        .padding(.top, 5)

                    Text("“\(quote.quoteCN)”")
                        .font(YuewenFonts.displaySerif(size: isLandscape ? 25 : 27, bold: true))
                        .lineSpacing(9)
                        .foregroundStyle(tokens.primaryColor)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let quoteEN = quote.quoteEN, !quoteEN.isEmpty {
                    Text(quoteEN)
                        .font(YuewenFonts.poeticItalic(size: 14.5))
                        .lineSpacing(4)
                        .foregroundStyle(tokens.secondaryColor)
                        .padding(.leading, 16)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                UIPasteboard.general.string = "“\(quote.quoteCN)” —— \(quote.author)·\(quote.source)"
                UISelectionFeedbackGenerator().selectionChanged()
                withAnimation(YuewenMotion.snappyTap) {
                    quoteCopiedToastVisible = true
                }
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                    withAnimation(YuewenMotion.snappyTap) {
                        quoteCopiedToastVisible = false
                    }
                }
            }
            .id(quote.id)
            .transition(.asymmetric(
                insertion: .opacity.combined(with: .offset(y: 8)),
                removal: .opacity.combined(with: .offset(y: -6))
            ))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("home.dailyQuote")

            HStack(spacing: 10) {
                Rectangle()
                    .fill(tokens.sparkColor.opacity(0.65))
                    .frame(height: 0.9)
                    .scaleEffect(x: quoteUnderlineTrim, anchor: .leading)

                if quoteCopiedToastVisible {
                    let toastShape = ArchitecturalChamferShape(topLeading: 0, topTrailing: 4, bottomTrailing: 0, bottomLeading: 3)
                    Text("✓ 已拓印金句")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(tokens.groundColor)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(toastShape.fill(tokens.sparkColor))
                        .transition(.opacity.combined(with: .scale(scale: 0.9)))
                        .accessibilityIdentifier("home.quoteCopiedToast")
                }

                Text("—— \(quote.author) · \(quote.source)")
                    .font(YuewenFonts.calligraphySignature(size: 13))
                    .foregroundStyle(tokens.sparkColor)
                    .fixedSize()

                Button {
                    triggerFlowerAndSpiralPulse()
                } label: {
                    let refreshShape = ArchitecturalChamferShape(topLeading: 1, topTrailing: 5, bottomTrailing: 1, bottomLeading: 4)
                    HStack(spacing: 3) {
                        Image(systemName: "arrow.trianglehead.2.clockwise")
                            .font(.system(size: 9.5, weight: .semibold))
                        Text("换一签")
                            .font(YuewenFonts.humanistUI(size: 10.5, weight: .medium))
                    }
                    .foregroundStyle(tokens.secondaryColor)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
                    .background(
                        refreshShape
                            .fill(tokens.elevatedColor.opacity(0.55))
                            .overlay(refreshShape.strokeBorder(tokens.hairlineColor.opacity(0.85), lineWidth: 0.75))
                    )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("home.refreshQuoteBtn")
            }
        }
    }

    @MainActor
    private func triggerFlowerAndSpiralPulse() {
        quoteUnderlineTrim = 0.0
        withAnimation(YuewenMotion.fluidMorph) {
            quoteManualStep += 1
            sunflowerPulse += 1
        }
        withAnimation(YuewenMotion.inkWriteStroke) {
            quoteUnderlineTrim = 1.0
        }
        triggerSpiralBeamOnly()
    }

    @MainActor
    private func triggerSpiralBeamOnly() {
        sunflowerPulse += 1
        withAnimation(YuewenMotion.sunflowerGlide) {
            boardLightPhase += 0.14
        }
        spiralTraceProgress = 0.02
        withAnimation(.easeInOut(duration: 0.85)) {
            spiralTraceProgress = 1.0
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 900_000_000)
            spiralTraceProgress = 0.0
        }
    }

    private func techTreeAtlasEntryPill(tokens: YuewenPaletteTokens) -> some View {
        let metrics = model.techTreeMetrics
        let badgeText = metrics.isAllKnowledgeConquered
            ? "MAX · 未至境"
            : "Lv.\(metrics.level) · \(metrics.completedKnowledgeUnits)/\(metrics.totalKnowledgeUnits)"
        let pillShape = YuewenAtelierTokens.chamferShape(topLeading: 1, topTrailing: 6, bottomTrailing: 1, bottomLeading: 4)
        let btnID = "home.techTreeButton"

        return Button {
            if let onOpenTechTree {
                onOpenTechTree(anchorCache.rects[btnID])
            } else {
                model.showTechTreeAtlas = true
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: metrics.isAllKnowledgeConquered ? "sparkles" : "point.3.connected.trianglepath.dotted")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(tokens.sparkColor)
                Text("知识云")
                    .font(YuewenFonts.humanistUI(size: 11, weight: .bold))
                    .foregroundStyle(tokens.primaryColor)
                Text(badgeText)
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(tokens.groundColor)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(
                        ArchitecturalChamferShape(topLeading: 0, topTrailing: 3, bottomTrailing: 0, bottomLeading: 2)
                            .fill(tokens.sparkColor)
                    )
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                pillShape
                    .fill(tokens.elevatedColor.opacity(0.72))
                    .overlay(pillShape.strokeBorder(tokens.sparkColor.opacity(0.58), lineWidth: 0.95))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .trackYuewenAnchor(btnID)
        .accessibilityLabel("全教科书知识节点云，等级 \(metrics.level)，已掌握 \(metrics.completedKnowledgeUnits) 共 \(metrics.totalKnowledgeUnits) 知识点")
        .accessibilityIdentifier(btnID)
    }

    private func monolithGlassUtilityPill(
        title: String,
        icon: String,
        id: String,
        tokens: YuewenPaletteTokens,
        action: @escaping () -> Void
    ) -> some View {
        let pillShape = YuewenAtelierTokens.chamferShape(topLeading: 1, topTrailing: 6, bottomTrailing: 1, bottomLeading: 4)
        return Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(tokens.sparkColor.opacity(0.92))
                Text(title)
                    .font(YuewenFonts.humanistUI(size: 11, weight: .semibold))
                    .foregroundStyle(tokens.primaryColor.opacity(0.92))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5.5)
            .background(
                pillShape
                    .fill(tokens.elevatedColor.opacity(0.56))
                    .overlay(pillShape.strokeBorder(tokens.sparkColor.opacity(0.32), lineWidth: 0.85))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .trackYuewenAnchor(id)
        .accessibilityIdentifier(id)
    }

    // MARK: - 统一书卷打开动画协调

    private static func prepareBuiltInMultiPageSamplePDFURL() async -> URL {
        await Task.detached(priority: .userInitiated) {
            let outURL = FileManager.default.temporaryDirectory.appendingPathComponent("YuewenMultiPageAcademicSample.pdf")
            let pageRect = CGRect(x: 0, y: 0, width: 612, height: 792)
            let renderer = UIGraphicsPDFRenderer(bounds: pageRect)
            let data = renderer.pdfData { ctx in
                let titleAttrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: 20, weight: .bold),
                    .foregroundColor: UIColor(red: 0.10, green: 0.13, blue: 0.18, alpha: 1.0)
                ]
                let bodyAttrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont(name: "Georgia", size: 15) ?? UIFont.systemFont(ofSize: 15),
                    .foregroundColor: UIColor(red: 0.14, green: 0.17, blue: 0.22, alpha: 1.0)
                ]
                let metaAttrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.monospacedSystemFont(ofSize: 11, weight: .medium),
                    .foregroundColor: UIColor(red: 0.35, green: 0.42, blue: 0.50, alpha: 1.0)
                ]

                ctx.beginPage()
                "Yuewen Multi-Page Academic Reader · Page 1".draw(in: CGRect(x: 56, y: 54, width: 500, height: 34), withAttributes: titleAttrs)
                "1. Polysemy & Contextual Disambiguation".draw(in: CGRect(x: 56, y: 98, width: 500, height: 24), withAttributes: metaAttrs)
                let p1 = """
                The engineer walked along the river bank before dusk while observing spring currents. \
                By contrast, a central bank adjusts monetary reserves and credit stability across global markets.

                When electrical charge is conserved inside an isolated physical system, coil spring calibration ensures reliable experimental baselines.
                """
                p1.draw(in: CGRect(x: 56, y: 136, width: 500, height: 320), withAttributes: bodyAttrs)

                let footerP1 = "Cross-page ink annotations may start near this bottom margin and continue cleanly onto Page 2."
                footerP1.draw(in: CGRect(x: 56, y: 690, width: 500, height: 60), withAttributes: metaAttrs)

                ctx.beginPage()
                "2. Active Retrieval & Cognitive Load · Page 2".draw(in: CGRect(x: 56, y: 54, width: 500, height: 34), withAttributes: titleAttrs)
                let p2 = """
                Learners practicing active retrieval strengthen durable synaptic pathways over spaced intervals, \
                significantly outperforming passive re-reading under comparable cognitive load.

                Precise cross-language reading connects contextual inference directly with personal dictionary consolidation.
                """
                p2.draw(in: CGRect(x: 56, y: 110, width: 500, height: 320), withAttributes: bodyAttrs)
            }
            try? data.write(to: outURL, options: .atomic)
            return outURL
        }.value
    }

    private static func prepareBuiltInDemoEPUBURL() async -> URL {
        await Task.detached(priority: .userInitiated) {
            let epubData = EPUBDocumentService.buildSampleEPUBData(
                title: "On Retrieval Practice & Spacing (Yuewen EPUB Sample)",
                author: "Yuewen Editorial Press",
                chapters: [
                    (
                        title: "Chapter 1 · Why Active Retrieval Strengthens Memory",
                        bodyHTML: """
                        <p>When learners engage in active retrieval practice rather than passive re-reading, durable synaptic pathways consolidate more reliably across spaced intervals.</p>
                        <p>In multilingual academic study, encountering polysemous words like bank or pitch demands immediate contextual inference rather than isolated dictionary glosses.</p>
                        """
                    ),
                    (
                        title: "Chapter 2 · Contextual Inference in Cross-Language Study",
                        bodyHTML: """
                        <p>Readable fluid glass annotations keep attention focused on primary texts while preserving vector precision and bilingual comprehension.</p>
                        """
                    )
                ]
            )
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("YuewenSampleBook.epub")
            try? epubData.write(to: url, options: .atomic)
            return url
        }.value
    }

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

// MARK: - 拟物化左栏手写分类笔尖图标

private struct InkCategoryNibIcon: View {
    let category: LibraryCategoryFilter
    let highlighted: Bool

    var body: some View {
        Canvas { ctx, size in
            let w = size.width
            let h = size.height
            let stroke = highlighted ? YuewenTheme.PaperLedger.inkPrimary : YuewenTheme.PaperLedger.inkSecondary
            let accent = YuewenTheme.PaperLedger.marginOrangeRule

            switch category {
            case .all:
                let p = Path { path in
                    path.addRect(CGRect(x: 2, y: 2, width: w * 0.38, height: h * 0.38))
                    path.addRect(CGRect(x: w * 0.54, y: 2, width: w * 0.32, height: h * 0.38))
                    path.addRect(CGRect(x: 2, y: h * 0.54, width: w * 0.38, height: h * 0.32))
                    path.addRect(CGRect(x: w * 0.54, y: h * 0.54, width: w * 0.32, height: h * 0.32))
                }
                ctx.stroke(p, with: .color(stroke), lineWidth: 1.1)
            case .pdf:
                let back = Path { path in
                    path.move(to: CGPoint(x: 4, y: 3.5))
                    path.addLine(to: CGPoint(x: w - 1, y: 3.5))
                    path.addLine(to: CGPoint(x: w - 1, y: h - 3))
                }
                let front = Path { path in
                    path.addRect(CGRect(x: 1.5, y: 2, width: w - 5, height: h - 4))
                }
                let line = Path { path in
                    path.move(to: CGPoint(x: 3.5, y: 6))
                    path.addLine(to: CGPoint(x: w - 5.5, y: 6))
                }
                ctx.stroke(back, with: .color(stroke.opacity(0.55)), lineWidth: 0.95)
                ctx.stroke(front, with: .color(stroke), lineWidth: 1.1)
                ctx.stroke(line, with: .color(accent), lineWidth: 1.1)
            case .epub:
                let spine = Path { path in
                    path.addRect(CGRect(x: 2, y: 1.5, width: 3.0, height: h - 3))
                }
                let cover = Path { path in
                    path.addRect(CGRect(x: 5.0, y: 1.5, width: w - 6.8, height: h - 3))
                }
                ctx.fill(spine, with: .color(highlighted ? accent : stroke))
                ctx.stroke(cover, with: .color(stroke), lineWidth: 1.1)
            case .folder:
                let folder = Path { path in
                    path.move(to: CGPoint(x: 1.5, y: 3))
                    path.addLine(to: CGPoint(x: w * 0.45, y: 3))
                    path.addLine(to: CGPoint(x: w * 0.56, y: 5))
                    path.addLine(to: CGPoint(x: w - 1.5, y: 5))
                    path.addLine(to: CGPoint(x: w - 1.5, y: h - 2))
                    path.addLine(to: CGPoint(x: 1.5, y: h - 2))
                    path.closeSubpath()
                }
                ctx.stroke(folder, with: .color(stroke), lineWidth: 1.1)
            }
        }
    }
}
