import SwiftUI
import UniformTypeIdentifiers

/// 文库工作区主视图（第 4.1 / 15.1 / 15.2 章）：
/// 统一托管 PDF 与 EPUB 沙盒资料管理、文件夹整理、格式标识、阅读进度、SHA-256 校验、拖放导入及快捷导出备份入口。
public struct LibraryStudioView: View {
    @Bindable var model: PrototypeWorkspaceModel
    let onOpenImporter: () -> Void
    let onOpenBackupSettings: () -> Void

    @State private var searchText: String = ""
    @State private var selectedFolder: String = "全部"
    @State private var integrityResults: [String: Bool] = [:]
    @State private var editingFolderAsset: LibraryAssetRecord?
    @State private var newFolderNameInput: String = ""

    public init(
        model: PrototypeWorkspaceModel,
        onOpenImporter: @escaping () -> Void,
        onOpenBackupSettings: @escaping () -> Void = {}
    ) {
        self.model = model
        self.onOpenImporter = onOpenImporter
        self.onOpenBackupSettings = onOpenBackupSettings
    }

    private var availableFolders: [String] {
        let custom = Set(model.libraryAssets.map(\.folderName)).sorted()
        return ["全部"] + custom
    }

    private var filteredAssets: [LibraryAssetRecord] {
        model.libraryAssets.filter { asset in
            let matchesFolder = (selectedFolder == "全部") || (asset.folderName == selectedFolder)
            let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            let matchesQuery = q.isEmpty
                || asset.displayName.localizedCaseInsensitiveContains(q)
                || asset.folderName.localizedCaseInsensitiveContains(q)
            return matchesFolder && matchesQuery
        }
    }

    public var body: some View {
        VStack(spacing: 0) {
            // 顶部书房抬头与导入操作栏
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("个人文库")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(YuewenTheme.Colors.primaryText)
                    Text("支持 PDF 与 EPUB 原生阅读批注 · 沙盒安全副本与 SHA-256 核验")
                        .font(.caption)
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                }

                Spacer()

                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                    TextField("搜索资料名称或文件夹...", text: $searchText)
                        .textFieldStyle(.plain)
                        .frame(width: 210)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(YuewenTheme.Colors.deskBackground, in: RoundedRectangle(cornerRadius: 9))

                Button {
                    onOpenBackupSettings()
                } label: {
                    Label("备份与目录设置", systemImage: "externaldrive.badge.checkmark")
                }
                .font(.caption.weight(.medium))
                .buttonStyle(.bordered)
                .tint(YuewenTheme.Colors.sumiInk)

                Button {
                    onOpenImporter()
                } label: {
                    Label("导入 PDF / EPUB", systemImage: "doc.badge.plus")
                }
                .font(.caption.weight(.semibold))
                .buttonStyle(.borderedProminent)
                .tint(YuewenTheme.Colors.sumiInk)
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 14)
            .background(YuewenTheme.Colors.paperSurface)

            Divider().overlay(YuewenTheme.Colors.hairlineBorder)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // 文件夹筛选带
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(availableFolders, id: \.self) { folder in
                                let selected = selectedFolder == folder
                                Button(folder) {
                                    selectedFolder = folder
                                }
                                .font(.caption.weight(selected ? .semibold : .regular))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(
                                    selected ? YuewenTheme.Colors.sumiInk : YuewenTheme.Colors.paperSurface,
                                    in: Capsule()
                                )
                                .foregroundStyle(selected ? Color.white : YuewenTheme.Colors.primaryText)
                                .overlay(Capsule().strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: selected ? 0 : 0.7))
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    if filteredAssets.isEmpty {
                        YuewenPaperCard {
                            ContentUnavailableView(
                                "暂无匹配资料",
                                systemImage: "books.vertical",
                                description: Text("点击右上角「导入 PDF / EPUB」或将外部文件直接拖放至此，默认安全复制入库，绝不移动外部原文件。")
                            )
                        }
                    } else {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 14)], spacing: 14) {
                            ForEach(filteredAssets) { asset in
                                assetCard(asset)
                            }
                        }
                    }

                    // 内置示范阅读材料（PDF + EPUB）
                    VStack(alignment: .leading, spacing: 10) {
                        Text("随行样书与跨语言示范文本")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)

                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 12)], spacing: 12) {
                            sampleCard("学术样章：单栏英文", badge: "PDF", desc: "支持连字符自动拼接与语境取词", tint: YuewenTheme.Colors.sumiInk) {
                                model.loadFixturePDF(named: "clean_single_column", title: "内置样本：单栏英文")
                                model.activeSpace = .reader
                            }
                            sampleCard("双栏论文排版样例", badge: "PDF", desc: "同高双栏自动恢复阅读流", tint: YuewenTheme.Colors.sumiInk) {
                                model.loadFixturePDF(named: "two_column_academic", title: "内置样本：双栏论文")
                                model.activeSpace = .reader
                            }
                            sampleCard("纯扫描影像文本识别", badge: "OCR", desc: "自动触发 Vision 本地 OCR", tint: YuewenTheme.Colors.scholarAmber) {
                                model.loadFixturePDF(named: "scanned_image_only", title: "内置样本：扫描 OCR")
                                model.activeSpace = .reader
                            }
                            sampleCard("体验跨语言 EPUB 章节", badge: "EPUB", desc: "流式排版 + 点击生词直译", tint: YuewenTheme.Colors.sageVerified) {
                                loadBuiltInDemoEPUB()
                            }
                        }
                    }
                    .padding(.top, 8)
                }
                .padding(22)
            }
            .background(YuewenTheme.Colors.deskBackground)
        }
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            handleDrop(providers: providers)
        }
        .alert("调整所在文件夹", isPresented: Binding(
            get: { editingFolderAsset != nil },
            set: { if !$0 { editingFolderAsset = nil } }
        )) {
            TextField("文件夹名称", text: $newFolderNameInput)
            Button("保存") {
                if let target = editingFolderAsset {
                    model.updateAssetFolder(target, folderName: newFolderNameInput)
                }
                editingFolderAsset = nil
            }
            Button("取消", role: .cancel) { editingFolderAsset = nil }
        }
    }

    @ViewBuilder
    private func assetCard(_ asset: LibraryAssetRecord) -> some View {
        let isCurrent = asset.assetID == model.currentDocumentFingerprint
        let progress = asset.pageCount > 0 ? Double(asset.lastReadPage + 1) / Double(asset.pageCount) : 0

        YuewenPaperCard(cornerRadius: 14, padding: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 8) {
                    YuewenBadge(
                        asset.mediaFormat.badgeText,
                        tint: asset.mediaFormat == .epub ? YuewenTheme.Colors.sageVerified : YuewenTheme.Colors.sumiInk
                    )
                    Text(asset.displayName)
                        .font(.headline)
                        .foregroundStyle(isCurrent ? YuewenTheme.Colors.sumiInk : YuewenTheme.Colors.primaryText)
                        .lineLimit(2)
                    Spacer()
                    if isCurrent {
                        YuewenBadge("正在阅读", tint: YuewenTheme.Colors.vermilionSeal)
                    }
                }

                ProgressView(value: min(1.0, max(0.0, progress)))
                    .tint(YuewenTheme.Colors.sumiInk)

                HStack(spacing: 10) {
                    Label(asset.folderName, systemImage: "folder")
                    Text("第 \(asset.lastReadPage + 1)/\(asset.pageCount) \(asset.mediaFormat == .epub ? "章" : "页")")
                        .monospacedDigit()
                    Text(ByteCountFormatter.string(fromByteCount: asset.fileSizeBytes, countStyle: .file))
                }
                .font(.caption)
                .foregroundStyle(YuewenTheme.Colors.secondaryText)

                if let ok = integrityResults[asset.assetID] {
                    Label(
                        ok ? "SHA-256 完整性校验通过" : "文件校验异常",
                        systemImage: ok ? "checkmark.shield.fill" : "exclamationmark.triangle.fill"
                    )
                    .font(.caption2)
                    .foregroundStyle(ok ? YuewenTheme.Colors.sageVerified : YuewenTheme.Colors.vermilionSeal)
                }

                Divider().overlay(YuewenTheme.Colors.hairlineBorder)

                HStack(spacing: 8) {
                    Button("打开阅读") {
                        model.openLibraryAsset(asset)
                    }
                    .font(.caption.weight(.semibold))
                    .buttonStyle(.borderedProminent)
                    .tint(YuewenTheme.Colors.sumiInk)

                    Button("改文件夹") {
                        newFolderNameInput = asset.folderName
                        editingFolderAsset = asset
                    }
                    .font(.caption)
                    .buttonStyle(.bordered)

                    Button("校验") {
                        integrityResults[asset.assetID] = model.verifyAssetIntegrity(asset)
                    }
                    .font(.caption)
                    .buttonStyle(.bordered)

                    Spacer()

                    Button(role: .destructive) {
                        model.deleteLibraryAsset(asset)
                    } label: {
                        Image(systemName: "trash")
                            .font(.caption)
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
    }

    private func sampleCard(_ title: String, badge: String, desc: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            YuewenPaperCard(cornerRadius: 12, padding: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        YuewenBadge(badge, tint: tint)
                        Spacer()
                        Image(systemName: "arrow.right.circle")
                            .foregroundStyle(tint)
                    }
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(YuewenTheme.Colors.primaryText)
                    Text(desc)
                        .font(.caption2)
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                        .lineLimit(2)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func loadBuiltInDemoEPUB() {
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
                    title: "Chapter 2 · Autonomous Knowledge Synthesis",
                    bodyHTML: """
                    <p>Human-authored knowledge nodes preserve nuanced causal assumptions and cross-disciplinary analogies alongside immutable source citations.</p>
                    """
                )
            ]
        )
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("YuewenSampleBook.epub")
        try? epubData.write(to: url, options: .atomic)
        model.openLocalEPUB(at: url, title: "On Retrieval Practice (EPUB 示例)")
        model.activeSpace = .reader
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
}

/// 弹窗包装视图，保留快速浮窗唤醒兼容。
struct LibrarySheetView: View {
    @Bindable var model: PrototypeWorkspaceModel
    let onOpenImporter: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            LibraryStudioView(
                model: model,
                onOpenImporter: {
                    dismiss()
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 200_000_000)
                        onOpenImporter()
                    }
                }
            )
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}
