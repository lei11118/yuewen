import SwiftUI
import UniformTypeIdentifiers

/// 本地资料库（第 4.1 / 15.1 / 15.2 节）：
/// 支持文件名搜索、简单文件夹整理（不强制先分类）、导入与沙盒拷贝、阅读进度恢复及 SHA-256 文件完整性核验。
struct LibrarySheetView: View {
    @Bindable var model: PrototypeWorkspaceModel
    let onOpenImporter: () -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var searchText: String = ""
    @State private var selectedFolder: String = "全部"
    @State private var integrityResults: [String: Bool] = [:]
    @State private var editingFolderAsset: LibraryAssetRecord?
    @State private var newFolderNameInput: String = ""

    private var availableFolders: [String] {
        let custom = Set(model.libraryAssets.map(\.folderName)).sorted()
        return ["全部"] + custom
    }

    private var filteredAssets: [LibraryAssetRecord] {
        model.libraryAssets.filter { asset in
            let matchesFolder = (selectedFolder == "全部") || (asset.folderName == selectedFolder)
            let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            let matchesQuery = q.isEmpty || asset.displayName.localizedCaseInsensitiveContains(q)
            return matchesFolder && matchesQuery
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if !availableFolders.isEmpty {
                    Section {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(availableFolders, id: \.self) { folder in
                                    Button(folder) {
                                        selectedFolder = folder
                                    }
                                    .buttonStyle(.bordered)
                                    .tint(selectedFolder == folder ? .accentColor : .secondary)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }

                Section {
                    if filteredAssets.isEmpty {
                        ContentUnavailableView(
                            "暂无匹配 PDF 资料",
                            systemImage: "books.vertical",
                            description: Text("点击右上角「导入 PDF」或将 PDF 直接拖放至此窗口（默认沙盒复制，绝不移动外部原文件）。")
                        )
                    } else {
                        ForEach(filteredAssets) { asset in
                            assetRow(asset)
                        }
                    }
                } header: {
                    Text("已导入沙盒资料（\(filteredAssets.count)）")
                }

                Section("内置演示与验收样本") {
                    fixtureRow("单栏英文（跨行连字符）", resource: "clean_single_column", title: "内置样本：单栏英文")
                    fixtureRow("双栏学术论文", resource: "two_column_academic", title: "内置样本：双栏论文")
                    fixtureRow("纯扫描位图（OCR）", resource: "scanned_image_only", title: "内置样本：扫描 OCR")
                    fixtureRow("乱码回退样本", resource: "garbled_cmap", title: "内置样本：乱码回退")
                }
            }
            .searchable(text: $searchText, prompt: "按资料名称搜索")
            .navigationTitle("本地资料库")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("导入 PDF", systemImage: "doc.badge.plus") {
                        dismiss()
                        Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 250_000_000)
                            onOpenImporter()
                        }
                    }
                    .buttonStyle(.borderedProminent)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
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
    }

    @ViewBuilder
    private func assetRow(_ asset: LibraryAssetRecord) -> some View {
        let isCurrent = asset.assetID == model.currentDocumentFingerprint
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(asset.displayName)
                        .font(.headline)
                        .foregroundStyle(isCurrent ? Color.accentColor : Color.primary)
                    if isCurrent {
                        Text("正在阅读")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.15), in: Capsule())
                    }
                }
                HStack(spacing: 10) {
                    Label(asset.folderName, systemImage: "folder")
                    Text("\(asset.pageCount) 页 · 上次第 \(asset.lastReadPage + 1) 页")
                    Text(ByteCountFormatter.string(fromByteCount: asset.fileSizeBytes, countStyle: .file))
                }
                .font(.caption)
                .foregroundStyle(.secondary)

                if let ok = integrityResults[asset.assetID] {
                    Label(
                        ok ? "SHA-256 完整性校验通过" : "文件校验异常",
                        systemImage: ok ? "checkmark.shield.fill" : "exclamationmark.triangle.fill"
                    )
                    .font(.caption2)
                    .foregroundStyle(ok ? Color.green : Color.red)
                }
            }

            Spacer()

            Button("校验") {
                integrityResults[asset.assetID] = model.verifyAssetIntegrity(asset)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Button {
                model.openLibraryAsset(asset)
                dismiss()
            } label: {
                Text("打开")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            model.openLibraryAsset(asset)
            dismiss()
        }
        .swipeActions(edge: .trailing) {
            Button("移除副本", role: .destructive) {
                model.deleteLibraryAsset(asset)
            }
            Button("改文件夹") {
                newFolderNameInput = asset.folderName
                editingFolderAsset = asset
            }
            .tint(.blue)
        }
    }

    private func fixtureRow(_ label: String, resource: String, title: String) -> some View {
        Button {
            model.loadFixturePDF(named: resource, title: title)
            dismiss()
        } label: {
            HStack {
                Label(label, systemImage: "doc.richtext")
                Spacer()
                Text("打开")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }) else {
            return false
        }
        let targetFolder = selectedFolder == "全部" ? "默认资料夹" : selectedFolder
        let workspaceModel = model
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
            guard let data = item as? Data,
                  let url = URL(dataRepresentation: data, relativeTo: nil),
                  url.pathExtension.lowercased() == "pdf" else {
                return
            }
            Task { @MainActor in
                workspaceModel.importExternalPDF(from: url, folderName: targetFolder)
            }
        }
        return true
    }
}
