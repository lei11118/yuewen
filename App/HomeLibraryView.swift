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

/// 跃文 V8.0 · 反差统一美学首页（左拟物黄白手写纸页 × 右深色墨绿暖杏镂空雕版）：
/// - 严格遵循黄金分割 φ (38.2% : 61.8%)、纸张 √2 比例与斐波那契切角阶梯，拒绝廉价全圆胶囊模板感；
/// - 左侧以黄白色手工稿纸配合朱橙竖栏格线、钢笔手迹画线、藏书票印签与实体叠册/硬壳图书构成浓郁阅读质感；
/// - 右侧在深邃墨绿矿石板面上以负空间阴刻镂空（`金葵/山百合/疏寒梅/折山茶/岁寒松/黄道仪`）透出流转光带，点击不同书籍与功能键皆从点击坐标触发专属物理动效。
public struct HomeLibraryView: View {
    @Bindable public var model: PrototypeWorkspaceModel
    public let onTapOpenDocuments: () -> Void
    public let onOpenBackdropSettings: (_ anchor: CGRect?) -> Void
    public let onOpenDictionary: (_ anchor: CGRect?) -> Void
    public let onOpenBackupSettings: (_ anchor: CGRect?) -> Void
    public let onOpenSearch: (_ anchor: CGRect?) -> Void
    public let onOpenBookWithTransition: ((BookOpeningDescriptor, @escaping @MainActor () -> Void) -> Void)?
    public let isSunflowerGlidingAway: Bool

    @State private var selectedCategory: LibraryCategoryFilter = .all
    @State private var quoteManualStep: Int = 0
    @State private var sunflowerPulse: Int = 0
    @State private var loadedCovers: [String: UIImage] = [:]
    @State private var hoveredBookKey: String?
    @State private var anchorCache = HomeAnchorRectCache()
    @State private var quoteUnderlineTrim: CGFloat = 1.0
    @State private var slipInsertFlash: Bool = false
    @Namespace private var inkUnderlineNamespace
    @Environment(\.colorScheme) private var colorScheme

    public init(
        model: PrototypeWorkspaceModel,
        onTapOpenDocuments: @escaping () -> Void,
        onOpenBackdropSettings: @escaping (_ anchor: CGRect?) -> Void,
        onOpenDictionary: @escaping (_ anchor: CGRect?) -> Void,
        onOpenBackupSettings: @escaping (_ anchor: CGRect?) -> Void,
        onOpenSearch: @escaping (_ anchor: CGRect?) -> Void = { _ in },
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
        let isCompactWidth = geo.size.width < 780
        // 黄金切分：左拟物账本纸页占 1/φ² ≈ 38.2%（宽屏稳锁 340...455pt 之间）
        let rawLeftW = (geo.size.width - YuewenMath.fib55) * YuewenMath.invPhi2
        let leftLedgerWidth = min(max(340, rawLeftW), 455)

        if isCompactWidth {
            ScrollView {
                VStack(spacing: YuewenMath.fib21) {
                    leftSkeuomorphicPaperLedger(tokens: tokens)
                    rightDarkCarvedMonolith(height: 500, tokens: tokens)
                }
                .padding(YuewenMath.fib13)
            }
        } else {
            HStack(alignment: .top, spacing: YuewenMath.fib21) {
                leftSkeuomorphicPaperLedger(tokens: tokens)
                    .frame(width: leftLedgerWidth)
                    .frame(maxHeight: .infinity)
                    .offset(x: isSunflowerGlidingAway ? -34 : 0)
                    .opacity(isSunflowerGlidingAway ? 0.0 : 1.0)
                    .animation(YuewenMotion.sunflowerGlide, value: isSunflowerGlidingAway)

                rightDarkCarvedMonolith(height: nil, tokens: tokens)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(.horizontal, YuewenMath.fib21)
            .padding(.top, YuewenMath.fib13)
            .padding(.bottom, YuewenMath.fib21)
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
            if loadedCovers[req.cacheKey] == nil {
                let img = await BookCoverService.shared.loadCover(for: req)
                if !Task.isCancelled {
                    loadedCovers[req.cacheKey] = img
                }
            }
        }
    }

    // MARK: - 左栏：黄白稿纸拟物手账 × 藏书票印签账户 × 手写 ink 笔迹与拟物书籍

    private func leftSkeuomorphicPaperLedger(tokens: YuewenPaletteTokens) -> some View {
        let topShape = ArchitecturalChamferShape(
            topLeading: 1,
            topTrailing: YuewenMath.fib13,
            bottomTrailing: 2,
            bottomLeading: 2
        )

        return ZStack(alignment: .topLeading) {
            // 拟物厚纸叠层底边（真纸张右下微错厚度，棱角硬朗）
            topShape
                .fill(YuewenTheme.PaperLedger.paperDeepEdge)
                .overlay(topShape.strokeBorder(YuewenTheme.PaperLedger.inkPrimary.opacity(0.45), lineWidth: 0.9))
                .offset(x: 6, y: 6)

            topShape
                .fill(YuewenTheme.PaperLedger.paperUnderSheet)
                .overlay(topShape.strokeBorder(YuewenTheme.PaperLedger.inkPrimary.opacity(0.35), lineWidth: 0.9))
                .offset(x: 3, y: 3)

            // 主黄白色稿纸正文区：手绘横行格子线 + 朱橙双直栏边界线 + 微纸纤纹理
            ZStack(alignment: .topLeading) {
                topShape
                    .fill(YuewenTheme.PaperLedger.paperBase)

                PaperLedgerLinesOverlay()
                    .clipShape(topShape)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)

                Image(uiImage: FrostedGrainTextureProvider.tileImage)
                    .resizable(resizingMode: .tile)
                    .opacity(0.28)
                    .clipShape(topShape)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: YuewenMath.fib13) {
                    // 1) 左上角拟物化「藏书票 · 账户与设置」墨迹印签
                    accountExLibrisButton

                    // 2) 报头手迹与右上角铜绿金属收录索引耳签
                    HStack(alignment: .bottom) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("跃文手账")
                                .font(YuewenFonts.displaySerif(size: 27, bold: true))
                                .tracking(1.2)
                                .foregroundStyle(YuewenTheme.PaperLedger.inkPrimary)
                            Text("EX LIBRIS · VOL. VIII")
                                .font(YuewenFonts.manuscriptHand(size: 10.5, italic: true))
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
                            let clipShape = ArchitecturalChamferShape(
                                topLeading: 0,
                                topTrailing: YuewenMath.fib8,
                                bottomTrailing: 0,
                                bottomLeading: YuewenMath.fib5
                            )
                            HStack(spacing: 5) {
                                Image(systemName: "plus")
                                    .font(.system(size: 11, weight: .bold))
                                Text("收录")
                                    .font(YuewenFonts.displaySerif(size: 12.5, bold: true))
                            }
                            .foregroundStyle(YuewenTheme.PaperLedger.paperBase)
                            .padding(.horizontal, YuewenMath.fib13)
                            .padding(.vertical, 7)
                            .background(
                                clipShape.fill(YuewenTheme.PaperLedger.spineLeather)
                                    .overlay(clipShape.strokeBorder(YuewenTheme.PaperLedger.spineOrangeBand, lineWidth: 1.0))
                            )
                            .scaleEffect(slipInsertFlash ? 1.06 : 1.0)
                            .offset(y: slipInsertFlash ? -3 : 0)
                        }
                        .buttonStyle(.plain)
                        .trackYuewenAnchor("home.openDocumentsBtn")
                        .accessibilityLabel("打开或导入资料")
                        .accessibilityIdentifier("home.openDocumentsBtn")
                    }
                    .padding(.leading, 22)

                    // 3) 纸上手写笔迹分类切签（自绘下划笔锋线 + 手写册子/书卷线描）
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: YuewenMath.fib13) {
                            ForEach(availableCategories) { category in
                                let isSelected = (selectedCategory == category)
                                Button {
                                    withAnimation(YuewenMotion.inkWriteStroke) {
                                        selectedCategory = category
                                        sunflowerPulse += 1
                                    }
                                } label: {
                                    VStack(spacing: 4) {
                                        HStack(spacing: 5) {
                                            InkCategoryNibIcon(category: category, highlighted: isSelected)
                                                .frame(width: 15, height: 15)
                                            Text(category.title)
                                                .font(isSelected
                                                    ? YuewenFonts.displaySerif(size: 13.5, bold: true)
                                                    : YuewenFonts.manuscriptHand(size: 13.5, italic: false))
                                                .foregroundStyle(
                                                    isSelected
                                                        ? YuewenTheme.PaperLedger.inkPrimary
                                                        : YuewenTheme.PaperLedger.inkSecondary
                                                )
                                        }
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 3)
                                        .background(
                                            isSelected
                                                ? YuewenTheme.PaperLedger.spineOrangeBand.opacity(0.16)
                                                : Color.clear
                                        )

                                        // 手写钢笔下划线
                                        if isSelected {
                                            HandDrawnInkStroke(curvature: 1.4)
                                                .stroke(YuewenTheme.PaperLedger.marginOrangeRule, style: StrokeStyle(lineWidth: 2.0, lineCap: .square))
                                                .frame(height: 4)
                                                .matchedGeometryEffect(id: "paperInkTab", in: inkUnderlineNamespace)
                                        } else {
                                            Color.clear.frame(height: 4)
                                        }
                                    }
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("home.category.\(category.id)")
                            }
                        }
                        .padding(.leading, 22)
                    }

                    HandDrawnInkStroke(curvature: 0.7)
                        .stroke(YuewenTheme.PaperLedger.inkPrimary.opacity(0.45), lineWidth: 1.0)
                        .frame(height: 4)
                        .padding(.leading, 20)

                    // 4) 纸页目录栏内藏书条目（直接置于稿纸格线之间，附手写番号与墨线阅读进度尺）
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 0) {
                            let assetBaseIndex = 1
                            ForEach(Array(filteredAssets.enumerated()), id: \.element.id) { idx, asset in
                                paperImportedAssetRow(asset, ordinal: assetBaseIndex + idx)
                            }

                            let sampleOffset = filteredAssets.count + 1
                            ForEach(Array(filteredSamples.enumerated()), id: \.element.id) { idx, sample in
                                paperSampleBookRow(sample, ordinal: sampleOffset + idx)
                            }

                            if filteredAssets.isEmpty && filteredSamples.isEmpty {
                                Text("纸页留白待墨，点右上「收录」纳入卷宗。")
                                    .font(YuewenFonts.manuscriptHand(size: 14, italic: false))
                                    .foregroundStyle(YuewenTheme.PaperLedger.inkSecondary)
                                    .padding(.vertical, 24)
                                    .padding(.leading, 24)
                            }
                        }
                    }
                }
                .padding(.horizontal, YuewenMath.fib13)
                .padding(.top, YuewenMath.fib21)
                .padding(.bottom, YuewenMath.fib13)
            }
            .overlay(
                topShape.strokeBorder(YuewenTheme.PaperLedger.inkPrimary.opacity(0.75), lineWidth: 1.15)
            )
            // 左上方物理墨绿织物/丝带书签条（双燕尾棱角）
            topBookmarkRibbon
                .offset(x: 24, y: -3)
        }
    }

    private var topBookmarkRibbon: some View {
        Path { p in
            p.move(to: CGPoint(x: 0, y: 0))
            p.addLine(to: CGPoint(x: 14, y: 0))
            p.addLine(to: CGPoint(x: 14, y: 20))
            p.addLine(to: CGPoint(x: 7, y: 14))
            p.addLine(to: CGPoint(x: 0, y: 20))
            p.closeSubpath()
        }
        .fill(YuewenTheme.PaperLedger.marginOrangeRule)
        .overlay(
            Path { p in
                p.move(to: CGPoint(x: 3.5, y: 0))
                p.addLine(to: CGPoint(x: 3.5, y: 16))
            }
            .stroke(YuewenTheme.PaperLedger.paperBase.opacity(0.65), lineWidth: 1.0)
        )
        .frame(width: 14, height: 22)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var accountExLibrisButton: some View {
        let stampShape = ArchitecturalChamferShape(
            topLeading: 1,
            topTrailing: YuewenMath.fib8,
            bottomTrailing: 1,
            bottomLeading: YuewenMath.fib5
        )
        let btnID = "home.accountSettingsBtn"
        return Button {
            onOpenBackupSettings(anchorCache.rects[btnID])
        } label: {
            HStack(spacing: YuewenMath.fib8) {
                // 朱橙落款方印章
                ZStack {
                    Rectangle()
                        .fill(YuewenTheme.PaperLedger.marginOrangeRule)
                        .frame(width: 30, height: 30)
                        .overlay(
                            Rectangle()
                                .inset(by: 2)
                                .strokeBorder(YuewenTheme.PaperLedger.paperBase.opacity(0.85), lineWidth: 0.9)
                        )
                    Text("阅")
                        .font(YuewenFonts.calligraphySignature(size: 16))
                        .foregroundStyle(YuewenTheme.PaperLedger.paperBase)
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text("账户与设置")
                        .font(YuewenFonts.displaySerif(size: 14, bold: true))
                        .foregroundStyle(YuewenTheme.PaperLedger.inkPrimary)
                    Text(model.engineKind == .openAICompatible ? "EX LIBRIS · 云端秘钥" : "EX LIBRIS · 本机档案")
                        .font(YuewenFonts.manuscriptHand(size: 10.5, italic: true))
                        .foregroundStyle(YuewenTheme.PaperLedger.inkSecondary)
                        .lineLimit(1)
                }

                Spacer()

                Image(systemName: "arrow.up.right")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(YuewenTheme.PaperLedger.inkPrimary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                stampShape.fill(YuewenTheme.PaperLedger.paperUnderSheet.opacity(0.55))
                    .overlay(
                        stampShape.strokeBorder(YuewenTheme.PaperLedger.inkPrimary.opacity(0.70), lineWidth: 1.0)
                    )
                    .overlay(
                        stampShape.inset(by: 2.5).strokeBorder(YuewenTheme.PaperLedger.marginOrangeRule.opacity(0.42), lineWidth: 0.6)
                    )
            )
            .padding(.leading, 22)
        }
        .buttonStyle(.plain)
        .trackYuewenAnchor(btnID)
        .accessibilityLabel("账户与系统设置")
        .accessibilityIdentifier(btnID)
    }

    private func paperImportedAssetRow(_ asset: LibraryAssetRecord, ordinal: Int) -> some View {
        let isEPUB = (asset.mediaFormat == .epub)
        let accent = isEPUB ? YuewenTheme.PaperLedger.spineOrangeBand : YuewenTheme.PaperLedger.spineLeather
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
        let anchorID = "book.asset.\(asset.assetID)"

        return VStack(spacing: 0) {
            Button {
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
            } label: {
                HStack(spacing: YuewenMath.fib13) {
                    BookCover3DPreview(
                        title: asset.displayName,
                        kind: visualKind,
                        accent: accent,
                        coverImage: cover,
                        width: 40,
                        height: 56
                    )
                    .rotationEffect(.degrees(isHovered ? -2.2 : 0))

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(String(format: "No.%02d", ordinal))
                                .font(YuewenFonts.manuscriptHand(size: 11, italic: true))
                                .foregroundStyle(YuewenTheme.PaperLedger.marginOrangeRule)
                            Text(asset.displayName)
                                .font(YuewenFonts.displaySerif(size: 14.5, bold: true))
                                .foregroundStyle(YuewenTheme.PaperLedger.inkPrimary)
                                .lineLimit(1)
                        }

                        Text("\(asset.folderName) · 批注至第 \(asset.lastReadPage + 1) 页")
                            .font(YuewenFonts.manuscriptHand(size: 11.5, italic: false))
                            .foregroundStyle(YuewenTheme.PaperLedger.inkSecondary)

                        // 手工笔迹墨线进度条（无塑料渐变条）
                        GeometryReader { g in
                            let fillW = max(10, g.size.width * CGFloat(min(1.0, progress)))
                            ZStack(alignment: .leading) {
                                Rectangle()
                                    .fill(YuewenTheme.PaperLedger.inkPrimary.opacity(0.16))
                                    .frame(height: 1.0)
                                HStack(spacing: 0) {
                                    Rectangle()
                                        .fill(YuewenTheme.PaperLedger.inkPrimary)
                                        .frame(width: fillW, height: 1.8)
                                    Rectangle()
                                        .fill(YuewenTheme.PaperLedger.marginOrangeRule)
                                        .frame(width: 4, height: 5)
                                }
                            }
                        }
                        .frame(height: 6)
                    }

                    Spacer(minLength: 4)
                }
                .padding(.vertical, 10)
                .padding(.leading, 22)
                .padding(.trailing, 8)
                .background(
                    isHovered
                        ? YuewenTheme.PaperLedger.paperUnderSheet.opacity(0.6)
                        : Color.clear
                )
            }
            .buttonStyle(.plain)
            .trackYuewenAnchor(anchorID)
            .onHover { inside in
                withAnimation(YuewenMotion.snappyTap) {
                    hoveredBookKey = inside ? req.cacheKey : (hoveredBookKey == req.cacheKey ? nil : hoveredBookKey)
                    if inside { sunflowerPulse += 1 }
                }
            }
            .contextMenu {
                Button("移出手账书目", role: .destructive) {
                    model.deleteLibraryAsset(asset)
                }
            }

            HandDrawnInkStroke(curvature: ordinal % 2 == 0 ? 0.6 : -0.6)
                .stroke(YuewenTheme.PaperLedger.ruledInkLine, lineWidth: 0.9)
                .frame(height: 3)
                .padding(.leading, 22)
        }
    }

    private func paperSampleBookRow(_ sample: CuratedSampleBook, ordinal: Int) -> some View {
        let req = sample.coverRequest
        let cover = loadedCovers[req.cacheKey] ?? BookCoverService.shared.cachedCover(for: req)
        let isHovered = (hoveredBookKey == req.cacheKey)
        let anchorID = sample.accessibilityID

        return VStack(spacing: 0) {
            Button {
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
                HStack(spacing: YuewenMath.fib13) {
                    BookCover3DPreview(
                        title: sample.title,
                        kind: sample.visualKind,
                        accent: sample.accent,
                        coverImage: cover,
                        width: 40,
                        height: 56
                    )
                    .rotationEffect(.degrees(isHovered ? -2.2 : 0))

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(String(format: "No.%02d", ordinal))
                                .font(YuewenFonts.manuscriptHand(size: 11, italic: true))
                                .foregroundStyle(YuewenTheme.PaperLedger.marginOrangeRule)
                            Text(sample.title)
                                .font(YuewenFonts.displaySerif(size: 14.5, bold: true))
                                .foregroundStyle(YuewenTheme.PaperLedger.inkPrimary)
                                .lineLimit(1)
                        }

                        Text(sample.subtitle)
                            .font(YuewenFonts.manuscriptHand(size: 11.5, italic: false))
                            .foregroundStyle(YuewenTheme.PaperLedger.inkSecondary)
                            .lineLimit(1)

                        // 手工笔锋标线（按序号呈略错位黄金长度韵律）
                        HStack(spacing: 0) {
                            Rectangle()
                                .fill(YuewenTheme.PaperLedger.inkPrimary.opacity(0.62))
                                .frame(width: ordinal % 2 == 0 ? 78 : 54, height: 1.4)
                            Rectangle()
                                .fill(YuewenTheme.PaperLedger.marginOrangeRule)
                                .frame(width: 4, height: 4)
                        }
                    }

                    Spacer(minLength: 4)
                }
                .padding(.vertical, 10)
                .padding(.leading, 22)
                .padding(.trailing, 8)
                .background(
                    isHovered
                        ? YuewenTheme.PaperLedger.paperUnderSheet.opacity(0.6)
                        : Color.clear
                )
            }
            .buttonStyle(.plain)
            .trackYuewenAnchor(anchorID)
            .onHover { inside in
                withAnimation(YuewenMotion.snappyTap) {
                    hoveredBookKey = inside ? req.cacheKey : (hoveredBookKey == req.cacheKey ? nil : hoveredBookKey)
                    if inside { sunflowerPulse += 1 }
                }
            }
            .accessibilityLabel(sample.title)
            .accessibilityIdentifier(sample.accessibilityID)

            HandDrawnInkStroke(curvature: ordinal % 2 == 0 ? -0.7 : 0.7)
                .stroke(YuewenTheme.PaperLedger.ruledInkLine, lineWidth: 0.9)
                .frame(height: 3)
                .padding(.leading, 22)
        }
    }

    // MARK: - 右侧栏：深邃墨绿暖杏建筑石板 × 每日诗签 × 3D 展柜 × 阴刻镂空植物/星盘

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
                    accent: isEPUB ? YuewenTheme.PaperLedger.spineOrangeBand : YuewenTheme.PaperLedger.spineLeather,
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
                accent: isEPUB ? YuewenTheme.PaperLedger.spineOrangeBand : YuewenTheme.PaperLedger.spineLeather,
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
    private func rightDarkCarvedMonolith(height: CGFloat?, tokens: YuewenPaletteTokens) -> some View {
        let quote = DailyQuoteProvider.quote(for: Date(), manualStep: quoteManualStep)
        let dateSeal = DailyQuoteProvider.formattedDateSeal(for: Date())
        let isDark = (colorScheme == .dark)
        let featured = resolveFeaturedPreview()
        let monolithShape = ArchitecturalChamferShape(
            topLeading: 2,
            topTrailing: YuewenMath.fib21,
            bottomTrailing: 2,
            bottomLeading: YuewenMath.fib13
        )

        ZStack(alignment: .topLeading) {
            monolithShape
                .fill(tokens.surfaceColor)
                .overlay(
                    monolithShape.strokeBorder(tokens.strongBorderColor, lineWidth: 1.1)
                )
                .overlay(
                    monolithShape.inset(by: 4).strokeBorder(tokens.sparkColor.opacity(0.20), lineWidth: 0.65)
                )

            // 1) 右下黄金象限：深色阴刻掏空雕版（金葵/山百合/疏寒梅/折山茶/岁寒松/黄道仪）
            VStack {
                Spacer()
                HStack {
                    Spacer()
                    let plateSide: CGFloat = (height != nil) ? 276 : 326
                    GoldenSunflower3DView(
                        motif: model.carvedMotif,
                        palettePreset: model.palettePreset,
                        isDarkTheme: isDark,
                        interactionPulse: sunflowerPulse,
                        isGlidingAway: isSunflowerGlidingAway
                    ) {
                        withAnimation(YuewenMotion.sunflowerGlide) {
                            sunflowerPulse += 1
                            quoteManualStep += 1
                        }
                    }
                    .frame(width: plateSide, height: plateSide)
                }
            }
            .clipShape(monolithShape)

            // 2) 前景层：顶部功能条 + 每日金句 + 左下真实封面座与雕版意象选印签
            VStack(alignment: .leading, spacing: YuewenMath.fib21) {
                HStack(alignment: .center, spacing: YuewenMath.fib8) {
                    // 日期索引刻码
                    HStack(spacing: 6) {
                        Rectangle()
                            .fill(tokens.sparkColor)
                            .frame(width: 6, height: 6)
                        Text("\(dateSeal.monthLabel) · \(dateSeal.dayNumber)日 · \(dateSeal.weekdayLabel)")
                            .font(YuewenFonts.humanistUI(size: 11.5, weight: .semibold))
                            .tracking(0.9)
                            .foregroundStyle(tokens.secondaryColor)
                    }

                    Spacer()

                    // 锐角功能键组：光影 / 词典 / 检索（每枚皆报送自身点击锚点坐标）
                    HStack(spacing: 0) {
                        monolithUtilityBtn(
                            title: "光影",
                            icon: "circle.lefthalf.filled",
                            id: "home.backdropBtn",
                            tokens: tokens,
                            action: { onOpenBackdropSettings(anchorCache.rects["home.backdropBtn"]) }
                        )
                        Rectangle().fill(tokens.hairlineColor).frame(width: 1, height: 15)
                        monolithUtilityBtn(
                            title: model.translationEngine.savedEntries.isEmpty
                                ? "词典"
                                : "词典 \(model.translationEngine.savedEntries.count)",
                            icon: "character.book.closed",
                            id: "home.dictionaryBtn",
                            tokens: tokens,
                            action: { onOpenDictionary(anchorCache.rects["home.dictionaryBtn"]) }
                        )
                        Rectangle().fill(tokens.hairlineColor).frame(width: 1, height: 15)
                        monolithUtilityBtn(
                            title: "检索",
                            icon: "magnifyingglass",
                            id: "home.searchBtn",
                            tokens: tokens,
                            action: { onOpenSearch(anchorCache.rects["home.searchBtn"]) }
                        )
                    }
                    .background(
                        ArchitecturalChamferShape(topLeading: 1, topTrailing: YuewenMath.fib8, bottomTrailing: 1, bottomLeading: YuewenMath.fib5)
                            .fill(tokens.elevatedColor)
                            .overlay(
                                ArchitecturalChamferShape(topLeading: 1, topTrailing: YuewenMath.fib8, bottomTrailing: 1, bottomLeading: YuewenMath.fib5)
                                    .strokeBorder(tokens.strongBorderColor.opacity(0.8), lineWidth: 1.0)
                            )
                    )
                }

                // 每日一签区（配微橙竖脊 + 换一签动态线擦）
                VStack(alignment: .leading, spacing: YuewenMath.fib13) {
                    HStack(alignment: .center) {
                        Text("DAILY PROSE · 黄金 φ 静读室")
                            .font(YuewenFonts.humanistUI(size: 10, weight: .bold))
                            .tracking(1.4)
                            .foregroundStyle(tokens.sparkColor.opacity(0.88))

                        Spacer()

                        Button {
                            sunflowerPulse += 1
                            quoteUnderlineTrim = 0.0
                            withAnimation(YuewenMotion.fluidMorph) {
                                quoteManualStep += 1
                            }
                            withAnimation(YuewenMotion.inkWriteStroke) {
                                quoteUnderlineTrim = 1.0
                            }
                        } label: {
                            let s = ArchitecturalChamferShape(topLeading: 0, topTrailing: YuewenMath.fib5, bottomTrailing: 0, bottomLeading: 3)
                            HStack(spacing: 5) {
                                Image(systemName: "arrow.trianglehead.2.clockwise")
                                    .font(.system(size: 10.5, weight: .semibold))
                                Text("换一签")
                                    .font(YuewenFonts.humanistUI(size: 11.5, weight: .semibold))
                            }
                            .foregroundStyle(tokens.primaryColor)
                            .padding(.horizontal, YuewenMath.fib13)
                            .padding(.vertical, 5)
                            .background(
                                s.fill(tokens.elevatedColor)
                                    .overlay(s.strokeBorder(tokens.sparkColor.opacity(0.65), lineWidth: 1.0))
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("home.refreshQuoteBtn")
                    }

                    HStack(alignment: .top, spacing: YuewenMath.fib13) {
                        Rectangle()
                            .fill(tokens.sparkColor)
                            .frame(width: 3, height: 64)
                            .padding(.top, 4)

                        Text("“\(quote.quoteCN)”")
                            .font(YuewenFonts.displaySerif(size: 25, bold: true))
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

                    HStack(spacing: 12) {
                        Rectangle()
                            .fill(tokens.sparkColor.opacity(0.75))
                            .frame(height: 1.0)
                            .scaleEffect(x: quoteUnderlineTrim, anchor: .leading)
                        Text("—— \(quote.author) · \(quote.source)")
                            .font(YuewenFonts.calligraphySignature(size: 13))
                            .foregroundStyle(tokens.sparkColor)
                    }
                }
                .id(quote.id)
                .transition(.asymmetric(
                    insertion: .opacity.combined(with: .offset(y: 10)),
                    removal: .opacity.combined(with: .offset(y: -8))
                ))
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("home.dailyQuote")

                Spacer(minLength: YuewenMath.fib13)

                // 左下独立 √2 3D 展阅台 + 雕版意象选切换带（零重叠）
                HStack(alignment: .bottom, spacing: YuewenMath.fib21) {
                    VStack(alignment: .leading, spacing: YuewenMath.fib8) {
                        BookCover3DPreview(
                            title: featured.title,
                            kind: featured.kind,
                            accent: featured.accent,
                            coverImage: featured.coverImage,
                            width: 92,
                            height: 130,
                            interactiveTilt: true
                        )
                        .trackYuewenAnchor("home.featuredBook3D")
                        .onTapGesture {
                            launchBook(
                                descriptor: BookOpeningDescriptor(
                                    title: featured.title,
                                    category: featured.subtitle,
                                    formatLabel: "",
                                    visualKind: featured.kind,
                                    originFrame: anchorCache.rects["home.featuredBook3D"],
                                    coverImage: featured.coverImage
                                ),
                                loadBookData: featured.openAction
                            )
                        }
                        .accessibilityIdentifier("home.featuredBook3D")

                        Text(featured.title)
                            .font(YuewenFonts.displaySerif(size: 13.5, bold: true))
                            .foregroundStyle(tokens.primaryColor)
                            .lineLimit(1)

                        let resumeAnchorID = model.currentPDFURL != nil ? "home.resumeCurrentBtn" : "home.openFeaturedBtn"
                        let currentVisual: BookVisualKind = model.currentPDFURL != nil
                            ? (model.currentMediaFormat == .epub ? .boundVolume : .sheafOfPages)
                            : featured.kind

                        Button {
                            if model.currentPDFURL != nil {
                                launchBook(
                                    descriptor: BookOpeningDescriptor(
                                        title: model.currentDocumentTitle,
                                        category: "",
                                        formatLabel: "",
                                        visualKind: currentVisual,
                                        originFrame: anchorCache.rects[resumeAnchorID],
                                        coverImage: featured.coverImage
                                    )
                                ) {}
                            } else {
                                launchBook(
                                    descriptor: BookOpeningDescriptor(
                                        title: featured.title,
                                        category: featured.subtitle,
                                        formatLabel: "",
                                        visualKind: featured.kind,
                                        originFrame: anchorCache.rects[resumeAnchorID],
                                        coverImage: featured.coverImage
                                    ),
                                    loadBookData: featured.openAction
                                )
                            }
                        } label: {
                            Label(model.currentPDFURL != nil ? "继续研读" : "展卷精读", systemImage: "book.pages")
                        }
                        .buttonStyle(SwissButtonStyle(.primary, compact: true))
                        .trackYuewenAnchor(resumeAnchorID)
                        .accessibilityIdentifier(resumeAnchorID)
                    }
                    .frame(maxWidth: 196, alignment: .leading)

                    Spacer(minLength: 8)

                    // 镂空雕版意象快捷切换印签阵（3×2 精密建筑图鉴排布，安置于雕版正上方边缘，绝不拥挤或遮挡）
                    VStack(alignment: .trailing, spacing: 6) {
                        Text("阴刻雕版 · \(model.carvedMotif.title)")
                            .font(YuewenFonts.humanistUI(size: 10, weight: .bold))
                            .tracking(0.8)
                            .foregroundStyle(tokens.secondaryColor)

                        let rows: [[CarvedMotifKind]] = [
                            [.sunflower, .lily, .plumBlossom],
                            [.camellia, .pineNeedles, .astrolabe]
                        ]
                        VStack(alignment: .trailing, spacing: 4) {
                            ForEach(rows.indices, id: \.self) { rIdx in
                                HStack(spacing: 4) {
                                    ForEach(rows[rIdx]) { motif in
                                        let active = (model.carvedMotif == motif)
                                        let tabShape = ArchitecturalChamferShape(topLeading: 0, topTrailing: 5, bottomTrailing: 0, bottomLeading: 3)
                                        Button {
                                            model.setCarvedMotif(motif)
                                            sunflowerPulse += 1
                                        } label: {
                                            Text(motif.title)
                                                .font(YuewenFonts.displaySerif(size: 11, bold: active))
                                                .foregroundStyle(active ? tokens.groundColor : tokens.primaryColor)
                                                .padding(.horizontal, 9)
                                                .padding(.vertical, 4.5)
                                                .background(
                                                    tabShape.fill(active ? tokens.sparkColor : tokens.elevatedColor.opacity(0.94))
                                                        .overlay(tabShape.strokeBorder(active ? tokens.primaryColor : tokens.hairlineColor, lineWidth: 0.9))
                                                )
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityIdentifier("home.motif.\(motif.rawValue)")
                                    }
                                }
                            }
                        }
                    }
                    .padding(.bottom, height != nil ? 284 : 334)
                }
            }
            .padding(YuewenMath.fib21)
            .opacity(isSunflowerGlidingAway ? 0 : 1)
            .offset(y: isSunflowerGlidingAway ? -14 : 0)
            .animation(YuewenMotion.sunflowerGlide, value: isSunflowerGlidingAway)
        }
        .frame(height: height)
        .clipShape(monolithShape)
    }

    private func monolithUtilityBtn(
        title: String,
        icon: String,
        id: String,
        tokens: YuewenPaletteTokens,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(tokens.sparkColor)
                Text(title)
                    .font(YuewenFonts.humanistUI(size: 12, weight: .semibold))
                    .foregroundStyle(tokens.primaryColor)
            }
            .padding(.horizontal, YuewenMath.fib13)
            .padding(.vertical, 7)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .trackYuewenAnchor(id)
        .accessibilityIdentifier(id)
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

// MARK: - 拟物化黄白手账稿纸纹理与手绘墨迹构件

private struct PaperLedgerLinesOverlay: View {
    var body: some View {
        Canvas { ctx, size in
            // 1. 左侧朱橙双竖格边线
            let m1 = Path { p in
                p.move(to: CGPoint(x: 24, y: 0))
                p.addLine(to: CGPoint(x: 24, y: size.height))
            }
            let m2 = Path { p in
                p.move(to: CGPoint(x: 28, y: 0))
                p.addLine(to: CGPoint(x: 28, y: size.height))
            }
            ctx.stroke(m1, with: .color(YuewenTheme.PaperLedger.marginOrangeRule.opacity(0.45)), lineWidth: 1.0)
            ctx.stroke(m2, with: .color(YuewenTheme.PaperLedger.marginOrangeRule.opacity(0.24)), lineWidth: 0.75)

            // 2. 间隔 28pt 的水平细墨格子线
            var y: CGFloat = 34
            while y < size.height - 14 {
                let row = Path { p in
                    p.move(to: CGPoint(x: 12, y: y))
                    p.addLine(to: CGPoint(x: size.width - 12, y: y))
                }
                ctx.stroke(row, with: .color(YuewenTheme.PaperLedger.ruledInkLine), lineWidth: 0.65)
                y += 28
            }

            // 3. 右下角精密定位角规线
            let mark = Path { p in
                p.move(to: CGPoint(x: size.width - 24, y: size.height - 12))
                p.addLine(to: CGPoint(x: size.width - 12, y: size.height - 12))
                p.addLine(to: CGPoint(x: size.width - 12, y: size.height - 24))
            }
            ctx.stroke(mark, with: .color(YuewenTheme.PaperLedger.inkSecondary.opacity(0.45)), lineWidth: 1.0)
        }
    }
}

private struct HandDrawnInkStroke: Shape {
    var curvature: CGFloat = 1.0

    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.midY))
        p.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.midY),
            control: CGPoint(x: rect.midX, y: rect.midY + curvature)
        )
        return p
    }
}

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
                // 手绘四象限十字格标
                let p = Path { path in
                    path.addRect(CGRect(x: 2, y: 2, width: w * 0.40, height: h * 0.40))
                    path.addRect(CGRect(x: w * 0.56, y: 2, width: w * 0.32, height: h * 0.40))
                    path.addRect(CGRect(x: 2, y: h * 0.56, width: w * 0.40, height: h * 0.32))
                    path.addRect(CGRect(x: w * 0.56, y: h * 0.56, width: w * 0.32, height: h * 0.32))
                }
                ctx.stroke(p, with: .color(stroke), lineWidth: 1.15)
            case .pdf:
                // 手绘「一沓散页带夹」
                let back = Path { path in
                    path.move(to: CGPoint(x: 4, y: 4))
                    path.addLine(to: CGPoint(x: w - 1, y: 4))
                    path.addLine(to: CGPoint(x: w - 1, y: h - 3))
                }
                let front = Path { path in
                    path.addRect(CGRect(x: 1.5, y: 2, width: w - 5.5, height: h - 4))
                }
                let line = Path { path in
                    path.move(to: CGPoint(x: 3.5, y: 6.5))
                    path.addLine(to: CGPoint(x: w - 6, y: 6.5))
                }
                ctx.stroke(back, with: .color(stroke.opacity(0.55)), lineWidth: 1.0)
                ctx.stroke(front, with: .color(stroke), lineWidth: 1.15)
                ctx.stroke(line, with: .color(accent), lineWidth: 1.2)
            case .epub:
                // 手绘「立脊精装图书」
                let spine = Path { path in
                    path.addRect(CGRect(x: 2, y: 1.5, width: 3.2, height: h - 3))
                }
                let cover = Path { path in
                    path.addRect(CGRect(x: 5.2, y: 1.5, width: w - 7, height: h - 3))
                }
                ctx.fill(spine, with: .color(highlighted ? accent : stroke))
                ctx.stroke(cover, with: .color(stroke), lineWidth: 1.15)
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
                ctx.stroke(folder, with: .color(stroke), lineWidth: 1.15)
            }
        }
    }
}
