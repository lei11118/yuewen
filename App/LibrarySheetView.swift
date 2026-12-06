import SwiftUI
import UniformTypeIdentifiers

/// 资料库工作区（§15 文件管理与资料库）：
/// - 统一卡片式 PDF / EPUB 管理、分类筛选与阅读进度显示；
/// - 文件校验详情与文件夹整理收纳进操作菜单，主界面零工程术语干扰。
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
        VStack(spacing: 0) {
            headerBar
            Divider().overlay(YuewenTheme.Colors.hairlineBorder)

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    filterAndSearchRow

                    if filteredAssets.isEmpty {
                        YuewenPaperCard(cornerRadius: 16, padding: 26) {
                            YuewenEmptyState(
                                icon: "books.vertical",
                                title: model.libraryAssets.isEmpty ? "资料库暂无藏书" : "无匹配资料",
                                subtitle: "支持导入 PDF 与 EPUB 书籍，也可拖放文件至此处入库。"
                            )
                        }
                    } else {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 250, maximum: 340), spacing: 14)], spacing: 14) {
                            ForEach(filteredAssets) { asset in
                                assetCard(asset)
                            }
                        }
                    }

                    // 轻量内嵌快速示例书籍架
                    VStack(alignment: .leading, spacing: 10) {
                        Text("内置示例读物")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)

                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 190, maximum: 260), spacing: 12)], spacing: 12) {
                            sampleCard("单栏英文论文", subtitle: "语境查词与批注", tag: "PDF", id: "library.sample.pdf.single") {
                                model.loadFixturePDF(named: "clean_single_column", title: "内置样本：单栏英文")
                                model.activeSpace = .reader
                            }
                            sampleCard("双栏学术论文", subtitle: "自动分栏阅读顺序", tag: "PDF", id: "library.sample.pdf.twoCol") {
                                model.loadFixturePDF(named: "two_column_academic", title: "内置样本：双栏论文")
                                model.activeSpace = .reader
                            }
                            sampleCard("扫描版 OCR", subtitle: "原生图像文字识别", tag: "OCR", id: "library.sample.ocr") {
                                model.loadFixturePDF(named: "scanned_image_only", title: "内置样本：扫描 OCR")
                                model.activeSpace = .reader
                            }
                            sampleCard("跨语 EPUB 示范", subtitle: "纯净排版流与点按查词", tag: "EPUB", id: "library.sample.epub") {
                                model.loadBuiltInDemoEPUB()
                            }
                        }
                    }
                    .padding(.top, 6)
                }
                .padding(20)
            }
            .onDrop(of: [.fileURL], isTargeted: nil) { providers in
                handleDrop(providers: providers)
            }
        }
        .background(YuewenTheme.Colors.deskBackground)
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

    private var headerBar: some View {
        HStack(spacing: 12) {
            Text("文库")
                .font(.title3.weight(.bold))
                .foregroundStyle(YuewenTheme.Colors.primaryText)

            YuewenBadge("\(model.libraryAssets.count) 份资料", tint: YuewenTheme.Colors.inkJade)

            Spacer()

            Button("备份与存储", action: onOpenBackupSettings)
                .buttonStyle(.bordered)
                .controlSize(.small)

            Button(action: onOpenImporter) {
                Label("导入资料", systemImage: "plus")
                    .font(.caption.weight(.semibold))
            }
            .buttonStyle(.borderedProminent)
            .tint(YuewenTheme.Colors.inkJade)
            .controlSize(.small)
            .accessibilityIdentifier("library.importBtn")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(YuewenTheme.Colors.paperSurface)
    }

    private var filterAndSearchRow: some View {
        HStack(spacing: 10) {
            Picker("格式", selection: $selectedFilter) {
                ForEach(LibraryFilter.allCases) { f in
                    Text(f.rawValue).tag(f)
                }
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 210)

            Menu {
                ForEach(availableFolders, id: \.self) { folder in
                    Button(folder) { selectedFolder = folder }
                }
            } label: {
                Label(selectedFolder, systemImage: "folder")
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(YuewenTheme.Colors.elevatedCard, in: Capsule())
                    .overlay(Capsule().strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.7))
            }

            Spacer()

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.caption)
                    .foregroundStyle(YuewenTheme.Colors.secondaryText)
                TextField("搜索书名...", text: $searchText)
                    .font(.caption)
                    .textFieldStyle(.plain)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .frame(maxWidth: 220)
            .background(YuewenTheme.Colors.elevatedCard, in: Capsule())
            .overlay(Capsule().strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.7))
        }
    }

    private func assetCard(_ asset: LibraryAssetRecord) -> some View {
        let isActive = asset.assetID == model.currentDocumentFingerprint
        let progressRatio = Double(asset.lastReadPage + 1) / Double(max(1, asset.pageCount))
        let badgeTint = asset.mediaFormat == .epub ? YuewenTheme.Colors.inkJade : YuewenTheme.Colors.sumiInk

        return YuewenPaperCard(cornerRadius: 14, padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center) {
                    YuewenBadge(asset.mediaFormat.badgeText, tint: badgeTint)
                    Text(asset.folderName)
                        .font(.caption2)
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                        .lineLimit(1)
                    Spacer()
                    if isActive {
                        Image(systemName: "book.fill")
                            .font(.caption2)
                            .foregroundStyle(YuewenTheme.Colors.inkJade)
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
                            .font(.caption)
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                            .frame(width: 24, height: 24)
                    }
                }

                Button {
                    model.openLibraryAsset(asset)
                    model.activeSpace = .reader
                } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(asset.displayName)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)

                        ProgressView(value: min(1.0, progressRatio))
                            .tint(badgeTint)

                        HStack {
                            Text("第 \(asset.lastReadPage + 1) / \(max(1, asset.pageCount)) \(asset.mediaFormat == .epub ? "章" : "页")")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(YuewenTheme.Colors.secondaryText)
                            Spacer()
                            Text(formatBytes(asset.fileSizeBytes))
                                .font(.caption2)
                                .foregroundStyle(YuewenTheme.Colors.secondaryText)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(isActive ? YuewenTheme.Colors.inkJade.opacity(0.45) : Color.clear, lineWidth: 1.3)
        )
    }

    private func sampleCard(_ title: String, subtitle: String, tag: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            YuewenPaperCard(cornerRadius: 13, padding: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        YuewenBadge(tag, tint: tag == "EPUB" ? YuewenTheme.Colors.inkJade : YuewenTheme.Colors.sumiInk)
                        Spacer()
                        Image(systemName: "arrow.up.right")
                            .font(.caption2)
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                    }
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(YuewenTheme.Colors.primaryText)
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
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

/// 兼容弹窗式文库入口（复用统一样式与状态）。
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
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                                    }
                                    Text("\(asset.folderName) · 第 \(asset.lastReadPage + 1)/\(max(1, asset.pageCount)) \(asset.mediaFormat == .epub ? "章" : "页")")
                                        .font(.caption)
                                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                }
                                Spacer()
                                if asset.assetID == model.currentDocumentFingerprint {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(YuewenTheme.Colors.inkJade)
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
