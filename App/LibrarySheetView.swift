import SwiftUI
import UniformTypeIdentifiers

/// 藏书阁（02 / ARCHIVE · 瑞士国际排印典藏陈列室）：
/// - 非对称海报页眉 + 3 栏数据分隔刻度 + 锐角网格书目海报卡；
/// - 保留全部导入、拖放、整理资料夹、SHA-256 校验与快速开卷工作流。
public struct LibraryStudioView: View {
    @Bindable var model: PrototypeWorkspaceModel
    let onOpenImporter: () -> Void
    let onOpenBackupSettings: () -> Void

    @State private var selectedFilter: LibraryFilter = .all
    @State private var selectedFolder: String = "全部"
    @State private var searchText: String = ""
    @State private var editingFolderAsset: LibraryAssetRecord?
    @State private var targetFolderName: String = ""
    @State private var integrityInspectAsset: LibraryAssetRecord?
    @State private var integrityResult: Bool?

    private enum LibraryFilter: String, CaseIterable, Identifiable {
        case all = "全部"
        case pdf = "PDF"
        case epub = "EPUB"
        var id: String { rawValue }
    }

    public init(
        model: PrototypeWorkspaceModel,
        onOpenImporter: @escaping () -> Void,
        onOpenBackupSettings: @escaping () -> Void
    ) {
        self.model = model
        self.onOpenImporter = onOpenImporter
        self.onOpenBackupSettings = onOpenBackupSettings
    }

    private var availableFolders: [String] {
        let dynamic = Set(model.libraryAssets.map(\.folderName))
        return ["全部"] + dynamic.sorted()
    }

    private var filteredAssets: [LibraryAssetRecord] {
        model.libraryAssets.filter { asset in
            let matchesFormat: Bool = switch selectedFilter {
            case .all: true
            case .pdf: asset.mediaFormat == .pdf
            case .epub: asset.mediaFormat == .epub
            }
            let matchesFolder = (selectedFolder == "全部") || (asset.folderName == selectedFolder)
            let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            let matchesQuery = q.isEmpty
                || asset.displayName.localizedCaseInsensitiveContains(q)
                || asset.folderName.localizedCaseInsensitiveContains(q)
            return matchesFormat && matchesFolder && matchesQuery
        }
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                swissArchiveMasthead
                SwissRule(weight: 1.5, color: YuewenTheme.Colors.primaryText)
                filterAndSearchRow

                if !filteredAssets.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("COLLECTION · 个人典藏 (\(filteredAssets.count))")
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .tracking(1.1)
                                .foregroundStyle(YuewenTheme.Colors.secondaryText)
                            Spacer()
                        }

                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 270, maximum: 360), spacing: 14)], spacing: 14) {
                            ForEach(filteredAssets) { asset in
                                monographAssetCard(asset)
                            }
                        }
                    }
                } else {
                    deskHeroAndDropBanner
                }

                // 瑞士展览海报风格内置典范读物
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        HStack(spacing: 6) {
                            Rectangle()
                                .fill(YuewenTheme.Colors.swissRed)
                                .frame(width: 8, height: 8)
                            Text("SPECIMENS · 内置标准测试典藏")
                                .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                                .tracking(1.1)
                                .foregroundStyle(YuewenTheme.Colors.primaryText)
                        }
                        Spacer()
                        Text("OFFLINE READY")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                    }

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 220, maximum: 295), spacing: 14)], spacing: 14) {
                        swissSpecimenPoster(
                            indexCode: "01",
                            tag: "PDF",
                            title: "单栏英文论文",
                            englishSubtitle: "SINGLE-COLUMN LAYOUT",
                            detail: "语境精准查词与低延迟墨迹批注",
                            bandColor: YuewenTheme.Colors.primaryText,
                            inverted: false,
                            id: "library.sample.pdf.single"
                        ) {
                            model.loadFixturePDF(named: "clean_single_column", title: "内置样本：单栏英文")
                            model.activeSpace = .reader
                        }

                        swissSpecimenPoster(
                            indexCode: "02",
                            tag: "PDF",
                            title: "双栏学术论文",
                            englishSubtitle: "TWO-COLUMN ACADEMIC FLOW",
                            detail: "自动识别学术双栏阅读流序",
                            bandColor: YuewenTheme.Colors.swissCobalt,
                            inverted: false,
                            id: "library.sample.pdf.twoCol"
                        ) {
                            model.loadFixturePDF(named: "two_column_academic", title: "内置样本：双栏论文")
                            model.activeSpace = .reader
                        }

                        swissSpecimenPoster(
                            indexCode: "03",
                            tag: "OCR",
                            title: "扫描版文献 OCR",
                            englishSubtitle: "VISION LAYER RECOGNITION",
                            detail: "原生版面图像识别与同屏校对",
                            bandColor: YuewenTheme.Colors.swissRed,
                            inverted: false,
                            id: "library.sample.ocr"
                        ) {
                            model.loadFixturePDF(named: "scanned_image_only", title: "内置样本：扫描 OCR")
                            model.activeSpace = .reader
                        }

                        swissSpecimenPoster(
                            indexCode: "04",
                            tag: "EPUB",
                            title: "跨语 EPUB 示范",
                            englishSubtitle: "REFLOWABLE MONOGRAPH",
                            detail: "全文本拖选翻译与章回目录排版",
                            bandColor: YuewenTheme.Colors.swissRed,
                            inverted: true,
                            id: "library.sample.epub"
                        ) {
                            model.loadBuiltInDemoEPUB()
                        }
                    }
                }
            }
            .padding(24)
            .frame(maxWidth: 1180)
            .frame(maxWidth: .infinity)
        }
        .background(YuewenTheme.Colors.deskBackground)
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            handleDrop(providers: providers)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("library.studio")
        .alert("修改所属资料夹", isPresented: Binding(
            get: { editingFolderAsset != nil },
            set: { if !$0 { editingFolderAsset = nil } }
        )) {
            TextField("资料夹名称", text: $targetFolderName)
            Button("保存") {
                if let asset = editingFolderAsset, !targetFolderName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    model.updateAssetFolder(asset, folderName: targetFolderName)
                }
                editingFolderAsset = nil
            }
            Button("取消", role: .cancel) { editingFolderAsset = nil }
        }
        .alert("文件详情与完整性", isPresented: Binding(
            get: { integrityInspectAsset != nil },
            set: { if !$0 { integrityInspectAsset = nil } }
        )) {
            Button("关闭", role: .cancel) { integrityInspectAsset = nil }
        } message: {
            if let asset = integrityInspectAsset {
                let status = (integrityResult ?? false) ? "完好（SHA-256 核验通过）" : "文件校验异常"
                Text("\(asset.displayName)\n格式：\(asset.mediaFormat.badgeText) · 大小：\(formatBytes(asset.fileSizeBytes))\n状态：\(status)")
            }
        }
    }

    private var swissArchiveMasthead: some View {
        HStack(alignment: .bottom, spacing: 20) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text("02 / ARCHIVE")
                        .font(.system(size: 11, weight: .black, design: .monospaced))
                        .foregroundStyle(YuewenTheme.Colors.swissRed)
                    Text("·")
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                    Text("ZÜRICH MONOGRAPH INDEX")
                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                        .tracking(1.4)
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                }

                Text("文献与个人目录")
                    .font(.system(size: 36, weight: .black))
                    .tracking(-1.0)
                    .foregroundStyle(YuewenTheme.Colors.primaryText)
            }

            Spacer(minLength: 16)

            // 3 栏数据分隔刻度（无外框，只用 1pt 垂直格线）
            HStack(spacing: 14) {
                archiveStatColumn(number: model.libraryAssets.count, label: "馆藏册")
                Rectangle().fill(YuewenTheme.Colors.hairlineBorder).frame(width: 1, height: 34)
                archiveStatColumn(number: model.knowledgeManager.nodes.count, label: "智库节点")
                Rectangle().fill(YuewenTheme.Colors.hairlineBorder).frame(width: 1, height: 34)
                archiveStatColumn(number: model.memoryManager.cards.count, label: "记忆卡")
            }

            HStack(spacing: 8) {
                Button("备份与存储", action: onOpenBackupSettings)
                    .buttonStyle(SwissButtonStyle(.outline))

                Button(action: onOpenImporter) {
                    Label("导入 PDF / EPUB", systemImage: "plus")
                }
                .buttonStyle(SwissButtonStyle(.signal))
                .accessibilityIdentifier("library.importBtn")
            }
        }
    }

    private func archiveStatColumn(number: Int, label: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(String(format: "%02d", number))
                .font(.system(size: 22, weight: .black, design: .monospaced))
                .foregroundStyle(YuewenTheme.Colors.primaryText)
            Text(label)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(YuewenTheme.Colors.secondaryText)
        }
    }

    private var deskHeroAndDropBanner: some View {
        HStack(spacing: 14) {
            HStack(spacing: 0) {
                Rectangle()
                    .fill(YuewenTheme.Colors.swissRed)
                    .frame(width: 6)

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        YuewenBadge("ACTIVE FOLIO", tint: YuewenTheme.Colors.swissRed, filled: true)
                        Spacer()
                        Text(String(format: "PAGE %02d / %02d", model.activePageIndex + 1, max(1, model.currentDocumentPageCount)))
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                    }
                    Text(model.currentDocumentTitle)
                        .font(.system(size: 21, weight: .black))
                        .foregroundStyle(YuewenTheme.Colors.primaryText)
                    Text("已收录词典 \(model.translationEngine.savedEntries.count) 条 · 自由遮挡 \(model.memoryManager.occlusions.count) 处")
                        .font(.caption)
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                    Spacer(minLength: 4)
                    Button {
                        model.activeSpace = .reader
                    } label: {
                        Label("回到正页继续研读", systemImage: "arrow.right")
                    }
                    .buttonStyle(SwissButtonStyle(.primary, compact: true))
                }
                .padding(18)
            }
            .frame(maxWidth: .infinity)
            .frame(minHeight: 146, alignment: .leading)
            .background(YuewenTheme.Colors.elevatedCard)
            .overlay(Rectangle().strokeBorder(YuewenTheme.Colors.primaryText, lineWidth: 1.25))

            VStack(spacing: 8) {
                Text("DROP · FILE")
                    .font(.system(size: 10.5, weight: .black, design: .monospaced))
                    .foregroundStyle(YuewenTheme.Colors.swissRed)
                Text("拖放 PDF / EPUB 入库")
                    .font(.system(size: 14, weight: .black))
                    .foregroundStyle(YuewenTheme.Colors.primaryText)
                Text("SHA-256 校验留存，批注不改原件")
                    .font(.caption2)
                    .foregroundStyle(YuewenTheme.Colors.secondaryText)
                    .multilineTextAlignment(.center)
                Button("浏览文件导入", action: onOpenImporter)
                    .buttonStyle(SwissButtonStyle(.outline, compact: true))
            }
            .padding(18)
            .frame(width: 280)
            .frame(minHeight: 146)
            .background(YuewenTheme.Colors.paperSurface)
            .overlay(
                Rectangle()
                    .strokeBorder(style: StrokeStyle(lineWidth: 1.2, dash: [5, 4]))
                    .foregroundStyle(YuewenTheme.Colors.primaryText)
            )
        }
    }

    private var filterAndSearchRow: some View {
        HStack(spacing: 12) {
            SwissSegmentedBar(options: LibraryFilter.allCases, selection: $selectedFilter, compact: true) { $0.rawValue }
                .frame(maxWidth: 210)

            Menu {
                ForEach(availableFolders, id: \.self) { folder in
                    Button(folder) { selectedFolder = folder }
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "folder")
                    Text(selectedFolder)
                }
                .font(.system(size: 11.5, weight: .bold))
                .foregroundStyle(YuewenTheme.Colors.primaryText)
                .padding(.horizontal, 10)
                .frame(height: 30)
                .background(YuewenTheme.Colors.paperSurface)
                .overlay(Rectangle().strokeBorder(YuewenTheme.Colors.primaryText, lineWidth: 1))
            }

            Spacer()

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(YuewenTheme.Colors.primaryText)
                TextField("检索书名或资料夹...", text: $searchText)
                    .font(.caption)
                    .textFieldStyle(.plain)
            }
            .padding(.horizontal, 10)
            .frame(height: 30)
            .frame(maxWidth: 250)
            .background(YuewenTheme.Colors.paperSurface)
            .overlay(Rectangle().strokeBorder(YuewenTheme.Colors.primaryText, lineWidth: 1))
        }
    }

    private func monographAssetCard(_ asset: LibraryAssetRecord) -> some View {
        let isActive = asset.assetID == model.currentDocumentFingerprint
        let progressRatio = Double(asset.lastReadPage + 1) / Double(max(1, asset.pageCount))
        let spineTint = asset.mediaFormat == .epub ? YuewenTheme.Colors.swissCobalt : YuewenTheme.Colors.primaryText

        return HStack(spacing: 0) {
            Rectangle()
                .fill(isActive ? YuewenTheme.Colors.swissRed : spineTint)
                .frame(width: 8)

            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center) {
                    YuewenBadge(asset.mediaFormat.badgeText, tint: spineTint, filled: isActive)
                    Text(asset.folderName)
                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                        .lineLimit(1)
                    Spacer()
                    if isActive {
                        Rectangle()
                            .fill(YuewenTheme.Colors.swissRed)
                            .frame(width: 7, height: 7)
                    }
                    Menu {
                        Button("整理资料夹") {
                            targetFolderName = asset.folderName
                            editingFolderAsset = asset
                        }
                        Button("文件详情与校验") {
                            integrityResult = model.verifyAssetIntegrity(asset)
                            integrityInspectAsset = asset
                        }
                        Divider()
                        Button("移出文库", role: .destructive) {
                            model.deleteLibraryAsset(asset)
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                            .frame(width: 24, height: 24)
                    }
                }

                Button {
                    model.openLibraryAsset(asset)
                    model.activeSpace = .reader
                } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(asset.displayName)
                            .font(.system(size: 16, weight: .black))
                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)

                        GeometryReader { barGeo in
                            ZStack(alignment: .leading) {
                                Rectangle().fill(YuewenTheme.Colors.hairlineBorder)
                                Rectangle()
                                    .fill(isActive ? YuewenTheme.Colors.swissRed : spineTint)
                                    .frame(width: barGeo.size.width * min(1.0, max(0.04, progressRatio)))
                            }
                        }
                        .frame(height: 3)

                        HStack {
                            Text("P\(asset.lastReadPage + 1)/\(max(1, asset.pageCount)) \(asset.mediaFormat == .epub ? "CH" : "PG")")
                                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(YuewenTheme.Colors.secondaryText)
                            Spacer()
                            Text(formatBytes(asset.fileSizeBytes))
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(YuewenTheme.Colors.secondaryText)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
            .padding(14)
        }
        .background(YuewenTheme.Colors.elevatedCard)
        .overlay(
            Rectangle().strokeBorder(
                isActive ? YuewenTheme.Colors.swissRed : YuewenTheme.Colors.primaryText,
                lineWidth: isActive ? 1.5 : 1.0
            )
        )
    }

    private func swissSpecimenPoster(
        indexCode: String,
        tag: String,
        title: String,
        englishSubtitle: String,
        detail: String,
        bandColor: Color,
        inverted: Bool,
        id: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("\(indexCode) / \(tag)")
                        .font(.system(size: 11, weight: .black, design: .monospaced))
                        .foregroundStyle(Color.white)
                    Spacer()
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Color.white)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(bandColor)

                VStack(alignment: .leading, spacing: 8) {
                    Text(englishSubtitle)
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .tracking(1.0)
                        .foregroundStyle(inverted ? Color.white.opacity(0.68) : YuewenTheme.Colors.secondaryText)

                    Text(title)
                        .font(.system(size: 19, weight: .black))
                        .foregroundStyle(inverted ? Color.white : YuewenTheme.Colors.primaryText)

                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(inverted ? Color.white.opacity(0.76) : YuewenTheme.Colors.secondaryText)
                        .lineLimit(2)

                    Spacer(minLength: 4)

                    SwissRule(weight: 1.5, color: inverted ? YuewenTheme.Colors.swissRed : YuewenTheme.Colors.primaryText)
                }
                .padding(14)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 132, alignment: .topLeading)
                .background(inverted ? YuewenTheme.Colors.primaryText : YuewenTheme.Colors.elevatedCard)
            }
            .overlay(Rectangle().strokeBorder(YuewenTheme.Colors.primaryText, lineWidth: 1.25))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }) else {
            return false
        }
        let targetFolder = selectedFolder == "全部" ? "默认资料夹" : selectedFolder
        let workspaceModel = model
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
            guard let data = item as? Data,
                  let url = URL(dataRepresentation: data, relativeTo: nil) else {
                return
            }
            let ext = url.pathExtension.lowercased()
            guard ext == "pdf" || ext == "epub" else { return }
            Task { @MainActor in
                workspaceModel.importExternalDocument(from: url, folderName: targetFolder)
            }
        }
        return true
    }

    private func formatBytes(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }
}

struct LibrarySheetView: View {
    @Bindable var model: PrototypeWorkspaceModel
    let onOpenImporter: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if model.libraryAssets.isEmpty {
                    YuewenEmptyState(
                        icon: "books.vertical",
                        title: "资料库暂无文件",
                        subtitle: "导入后将安全存放本地副本，方便跨页标注与复习。"
                    )
                } else {
                    ForEach(model.libraryAssets) { asset in
                        Button {
                            model.openLibraryAsset(asset)
                            dismiss()
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        YuewenBadge(asset.mediaFormat.badgeText)
                                        Text(asset.displayName)
                                            .font(.subheadline.weight(.bold))
                                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                                    }
                                    Text("\(asset.folderName) · 第 \(asset.lastReadPage + 1)/\(max(1, asset.pageCount)) \(asset.mediaFormat == .epub ? "章" : "页")")
                                        .font(.caption)
                                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                }
                                Spacer()
                                if asset.assetID == model.currentDocumentFingerprint {
                                    Rectangle()
                                        .fill(YuewenTheme.Colors.swissRed)
                                        .frame(width: 8, height: 8)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("资料库")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("导入") {
                        dismiss()
                        onOpenImporter()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }
}
