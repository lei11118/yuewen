import SwiftUI
import UniformTypeIdentifiers

/// 藏书阁（Editorial Monograph Folio Archive）：
/// - 摆脱空洞空白框，采用出版级刊头 + 案头在读书目主卡片 + 线装精装典藏封面陈列架；
/// - 每册文献左侧配有实体装帧书脊线、手工纸面色相与阅读进度刻度，支持直接拖放导入与文件夹整理。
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
            VStack(alignment: .leading, spacing: 24) {
                editorialMastheadBanner
                YuewenDoubleHairline()
                filterAndSearchRow

                // 案头正在研读 + 个人藏书书架
                if !filteredAssets.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("个人书阁典藏 (\(filteredAssets.count))")
                            .font(.system(size: 13, weight: .bold, design: .serif))
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)

                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 270, maximum: 360), spacing: 16)], spacing: 16) {
                            ForEach(filteredAssets) { asset in
                                monographAssetCard(asset)
                            }
                        }
                    }
                } else {
                    deskHeroAndDropBanner
                }

                // 精装典范文献书架（真精装封面书脊比例）
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("内置精装典范读物")
                            .font(.system(size: 14, weight: .bold, design: .serif))
                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                        Spacer()
                        Text("随点随读 · 离线即开")
                            .font(.caption2)
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                    }

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 215, maximum: 290), spacing: 16)], spacing: 16) {
                        monographSampleBook(
                            title: "单栏英文论文",
                            englishSubtitle: "Cross-Language Reading",
                            detail: "语境精准查词与 Metal 批注",
                            tag: "PDF",
                            spineColor: YuewenTheme.Colors.sumiInk,
                            coverTint: Color(red: 0.96, green: 0.97, blue: 0.99),
                            id: "library.sample.pdf.single"
                        ) {
                            model.loadFixturePDF(named: "clean_single_column", title: "内置样本：单栏英文")
                            model.activeSpace = .reader
                        }

                        monographSampleBook(
                            title: "双栏学术论文",
                            englishSubtitle: "Layout Column Flow",
                            detail: "自动识别学术双栏阅读流序",
                            tag: "PDF",
                            spineColor: Color(red: 0.24, green: 0.34, blue: 0.28),
                            coverTint: Color(red: 0.96, green: 0.98, blue: 0.96),
                            id: "library.sample.pdf.twoCol"
                        ) {
                            model.loadFixturePDF(named: "two_column_academic", title: "内置样本：双栏论文")
                            model.activeSpace = .reader
                        }

                        monographSampleBook(
                            title: "扫描版文献 OCR",
                            englishSubtitle: "Vision Layer Engine",
                            detail: "原生版面图像 OCR 识别与同屏校对",
                            tag: "OCR",
                            spineColor: YuewenTheme.Colors.vermilionSeal,
                            coverTint: Color(red: 0.99, green: 0.96, blue: 0.95),
                            id: "library.sample.ocr"
                        ) {
                            model.loadFixturePDF(named: "scanned_image_only", title: "内置样本：扫描 OCR")
                            model.activeSpace = .reader
                        }

                        monographSampleBook(
                            title: "跨语 EPUB 示范",
                            englishSubtitle: "Editorial Monograph",
                            detail: "全文本拖选翻译与章回目录排版",
                            tag: "EPUB",
                            spineColor: YuewenTheme.Colors.inkJade,
                            coverTint: Color(red: 0.95, green: 0.98, blue: 0.96),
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

    private var editorialMastheadBanner: some View {
        HStack(alignment: .bottom, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text("FOLIO ARCHIVE · 案头藏书阁")
                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                    .tracking(1.6)
                    .foregroundStyle(YuewenTheme.Colors.inkJade)
                Text("典籍与个人文献目录")
                    .font(.system(size: 28, weight: .bold, design: .serif))
                    .foregroundStyle(YuewenTheme.Colors.primaryText)
                HStack(spacing: 14) {
                    Label("馆藏 \(model.libraryAssets.count) 册", systemImage: "books.vertical")
                    Label("智库 \(model.knowledgeManager.nodes.count) 篇", systemImage: "point.3.connected.trianglepath.dotted")
                    Label("记忆 \(model.memoryManager.cards.count) 卡", systemImage: "brain.head.profile")
                }
                .font(.caption)
                .foregroundStyle(YuewenTheme.Colors.secondaryText)
            }

            Spacer()

            HStack(spacing: 10) {
                Button("备份与存储", action: onOpenBackupSettings)
                    .buttonStyle(.bordered)
                    .controlSize(.regular)

                Button(action: onOpenImporter) {
                    Label("导入 PDF / EPUB", systemImage: "plus")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(YuewenTheme.Colors.inkJade)
                .controlSize(.regular)
                .accessibilityIdentifier("library.importBtn")
            }
        }
    }

    private var deskHeroAndDropBanner: some View {
        HStack(spacing: 16) {
            // 正在案头卷宗主卡
            HStack(spacing: 0) {
                Rectangle()
                    .fill(YuewenTheme.Colors.inkJade)
                    .frame(width: 8)

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        YuewenBadge("当前案头在读", tint: YuewenTheme.Colors.inkJade)
                        Spacer()
                        Text("第 \(model.activePageIndex + 1) / \(max(1, model.currentDocumentPageCount)) 页")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                    }
                    Text(model.currentDocumentTitle)
                        .font(.system(size: 19, weight: .bold, design: .serif))
                        .foregroundStyle(YuewenTheme.Colors.primaryText)
                    Text("已采集词典 \(model.translationEngine.savedEntries.count) 条 · 遮挡蒙版 \(model.memoryManager.occlusions.count) 处")
                        .font(.caption)
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                    Spacer(minLength: 4)
                    Button {
                        model.activeSpace = .reader
                    } label: {
                        Label("回到正页继续研读", systemImage: "arrow.right")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(YuewenTheme.Colors.inkJade)
                    .controlSize(.small)
                }
                .padding(18)
            }
            .frame(maxWidth: .infinity, minHeight: 146, alignment: .leading)
            .background(YuewenTheme.Colors.elevatedCard, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.9))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

            // 紧凑型拖放收书卡
            VStack(spacing: 8) {
                Image(systemName: "arrow.down.doc")
                    .font(.system(size: 22, weight: .light))
                    .foregroundStyle(YuewenTheme.Colors.inkJade)
                Text("拖放 PDF / EPUB 入库")
                    .font(.system(size: 14, weight: .semibold, design: .serif))
                Text("本地副本加密留存，批注永不损坏原文件")
                    .font(.caption2)
                    .foregroundStyle(YuewenTheme.Colors.secondaryText)
                    .multilineTextAlignment(.center)
                Button("浏览文件导入", action: onOpenImporter)
                    .font(.caption2.weight(.semibold))
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
            .padding(18)
            .frame(width: 280)
            .frame(minHeight: 146)
            .background(YuewenTheme.Colors.paperSurface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                    .foregroundStyle(YuewenTheme.Colors.brassRule)
            )
        }
    }

    private var filterAndSearchRow: some View {
        HStack(spacing: 12) {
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
                    .background(YuewenTheme.Colors.elevatedCard, in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.75))
            }

            Spacer()

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.caption)
                    .foregroundStyle(YuewenTheme.Colors.secondaryText)
                TextField("检索书名或资料夹...", text: $searchText)
                    .font(.caption)
                    .textFieldStyle(.plain)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .frame(maxWidth: 240)
            .background(YuewenTheme.Colors.elevatedCard, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.75))
        }
    }

    private func monographAssetCard(_ asset: LibraryAssetRecord) -> some View {
        let isActive = asset.assetID == model.currentDocumentFingerprint
        let progressRatio = Double(asset.lastReadPage + 1) / Double(max(1, asset.pageCount))
        let spineTint = asset.mediaFormat == .epub ? YuewenTheme.Colors.inkJade : YuewenTheme.Colors.sumiInk

        return HStack(spacing: 0) {
            Rectangle()
                .fill(spineTint)
                .frame(width: 9)

            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center) {
                    YuewenBadge(asset.mediaFormat.badgeText, tint: spineTint)
                    Text(asset.folderName)
                        .font(.caption2)
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                        .lineLimit(1)
                    Spacer()
                    if isActive {
                        Image(systemName: "bookmark.fill")
                            .font(.caption2)
                            .foregroundStyle(YuewenTheme.Colors.vermilionSeal)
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
                            .font(.system(size: 16, weight: .bold, design: .serif))
                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)

                        ProgressView(value: min(1.0, progressRatio))
                            .tint(spineTint)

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
            .padding(14)
        }
        .background(YuewenTheme.Colors.elevatedCard, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(isActive ? spineTint.opacity(0.6) : YuewenTheme.Colors.hairlineBorder, lineWidth: isActive ? 1.4 : 0.85)
        )
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .shadow(color: Color.black.opacity(0.04), radius: 8, y: 3)
    }

    private func monographSampleBook(
        title: String,
        englishSubtitle: String,
        detail: String,
        tag: String,
        spineColor: Color,
        coverTint: Color,
        id: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 0) {
                // 书脊装订边
                ZStack {
                    spineColor
                    Rectangle()
                        .fill(Color.white.opacity(0.24))
                        .frame(width: 1)
                        .offset(x: 3)
                }
                .frame(width: 14)

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        YuewenBadge(tag, tint: spineColor)
                        Spacer()
                        Image(systemName: "arrow.up.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(spineColor)
                    }

                    Text(englishSubtitle.uppercased())
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .tracking(0.9)
                        .foregroundStyle(spineColor.opacity(0.75))

                    Text(title)
                        .font(.system(size: 17, weight: .bold, design: .serif))
                        .foregroundStyle(YuewenTheme.Colors.primaryText)

                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                        .lineLimit(2)

                    Spacer(minLength: 4)

                    YuewenDoubleHairline(accentColor: spineColor.opacity(0.45))
                }
                .padding(16)
                .frame(maxWidth: .infinity, minHeight: 156, alignment: .topLeading)
                .background(YuewenTheme.Colors.elevatedCard)
            }
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.9)
            )
            .shadow(color: Color.black.opacity(0.045), radius: 8, y: 3)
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
