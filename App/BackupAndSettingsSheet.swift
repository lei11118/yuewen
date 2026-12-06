import SwiftUI
import UniformTypeIdentifiers

struct BackupAndSettingsSheet: View {
    @Bindable var model: PrototypeWorkspaceModel
    let onOpenLabB2: () -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var apiKeyInput: String = KeychainStore.readSecret(account: ContextTranslationEngine.apiKeyAccount) ?? ""
    @State private var testStatus: String = ""
    @State private var showingFolderPicker = false
    @State private var showingRestorePicker = false
    @State private var shareFileURL: URL?
    @State private var isWorkingBackup = false
    @State private var showDeveloperTools = false

    var body: some View {
        NavigationStack {
            Form {
                Section("一、Apple Pencil 与手写体验") {
                    Picker("轻捏手势 (Squeeze)", selection: $model.gesturePreferences.squeezeAction) {
                        ForEach(PencilShortcutAction.allCases) { act in
                            Text(act.title).tag(act)
                        }
                    }

                    Picker("轻点两下 (Double-Tap)", selection: $model.gesturePreferences.doubleTapAction) {
                        ForEach(PencilShortcutAction.allCases) { act in
                            Text(act.title).tag(act)
                        }
                    }

                    Toggle("笔尖悬停预览与倾角指示环", isOn: $model.gesturePreferences.enableHoverNibPreview)
                    Toggle("双指轻点撤销 / 三指轻点重做", isOn: $model.gesturePreferences.enableTwoFingerUndoThreeFingerRedo)

                    Button("预览弧形工具盘") {
                        dismiss()
                        Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 250_000_000)
                            let b = model.arcController.containerBounds
                            model.arcController.open(
                                at: CGPoint(x: max(180, b.width * 0.68), y: max(220, b.height - 175)),
                                within: b
                            )
                        }
                    }
                    .tint(YuewenTheme.Colors.inkJade)
                }

                Section("二、语境翻译与模型接口") {
                    Picker("默认翻译引擎", selection: $model.engineKind) {
                        ForEach(TranslationEngineKind.allCases) { kind in
                            Text(kind.displayName).tag(kind)
                        }
                    }

                    HStack {
                        Text("常用接口预设")
                        Spacer()
                        Button("OpenAI") {
                            model.openAIConfig.providerPresetName = "OpenAI"
                            model.openAIConfig.baseURLString = "https://api.openai.com/v1"
                            model.openAIConfig.modelName = "gpt-4o-mini"
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button("DeepSeek") {
                            model.openAIConfig.providerPresetName = "DeepSeek"
                            model.openAIConfig.baseURLString = "https://api.deepseek.com/v1"
                            model.openAIConfig.modelName = "deepseek-chat"
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }

                    TextField("API Base URL", text: $model.openAIConfig.baseURLString)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("模型名称", text: $model.openAIConfig.modelName)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("API Key（安全保存在本机 Keychain）", text: $apiKeyInput)

                    HStack {
                        Button("保存设置") {
                            let trimmed = apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines)
                            if trimmed.isEmpty {
                                _ = KeychainStore.deleteSecret(account: ContextTranslationEngine.apiKeyAccount)
                            } else {
                                _ = KeychainStore.saveSecret(trimmed, account: ContextTranslationEngine.apiKeyAccount)
                                if model.engineKind == .systemAppleTranslation {
                                    model.engineKind = .openAICompatible
                                }
                            }
                            testStatus = "配置已保存至本机。"
                            model.persistPreferences()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(YuewenTheme.Colors.inkJade)

                        Button("测试连通") {
                            Task {
                                testStatus = "连接测试中..."
                                do {
                                    let reply = try await OpenAICompatibleClient().testConnection(
                                        config: model.openAIConfig,
                                        apiKey: apiKeyInput
                                    )
                                    testStatus = "连接正常：\(reply)"
                                } catch {
                                    testStatus = "连接失败：\(error.localizedDescription)"
                                }
                            }
                        }
                        .buttonStyle(.bordered)
                    }

                    if !testStatus.isEmpty {
                        Text(testStatus)
                            .font(.caption)
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                    }
                }

                Section("三、导出与个人数据备份") {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("默认导出目录")
                            Text(model.defaultExportFolderName ?? "未固定（每次导出唤起系统分享）")
                                .font(.caption)
                                .foregroundStyle(YuewenTheme.Colors.secondaryText)
                        }
                        Spacer()
                        Button("选择目录") { showingFolderPicker = true }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        if model.defaultExportFolderName != nil {
                            Button("清除") { model.clearDefaultExportFolder() }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                        }
                    }

                    Button("导出含手写批注的 PDF") {
                        if let url = model.exportMergedAnnotatedPDF(), model.defaultExportFolderName == nil {
                            shareFileURL = url
                        }
                    }

                    Button("导出结构化批注 JSON") {
                        if let url = model.exportStandaloneAnnotationsJSON(), model.defaultExportFolderName == nil {
                            shareFileURL = url
                        }
                    }

                    Button("创建全量压缩备份 (.yuewenbackup)") {
                        guard !isWorkingBackup else { return }
                        isWorkingBackup = true
                        Task {
                            let url = await model.createFullBackup()
                            isWorkingBackup = false
                            if let url, model.defaultExportFolderName == nil {
                                shareFileURL = url
                            }
                        }
                    }

                    Button("从备份文件恢复...") {
                        showingRestorePicker = true
                    }

                    if let status = model.backupStatusMessage {
                        Text(status)
                            .font(.caption)
                            .foregroundStyle(YuewenTheme.Colors.inkJade)
                    }
                }

                Section("四、隐私存储与调试") {
                    Button("清理临时翻译缓存", role: .destructive) {
                        Task { await model.translationEngine.purgeTemporaryCacheOnly() }
                    }

                    DisclosureGroup("开发者工程工具", isExpanded: $showDeveloperTools) {
                        Button("打开工程验证台（B1/B2/B3）") {
                            onOpenLabB2()
                        }
                    }
                }
            }
            .navigationTitle("设置与数据安全")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        model.persistPreferences()
                        dismiss()
                    }
                }
            }
            .accessibilityIdentifier("settings.sheet")
        }
        .sheet(isPresented: $showingFolderPicker) {
            SystemDocumentPicker(
                mode: .folderSelect,
                onPick: { url in
                    showingFolderPicker = false
                    model.setDefaultExportFolder(url)
                },
                onCancel: { showingFolderPicker = false }
            )
        }
        .sheet(isPresented: $showingRestorePicker) {
            SystemDocumentPicker(
                mode: .backupImport,
                onPick: { url in
                    showingRestorePicker = false
                    Task { await model.restoreFullBackup(from: url) }
                },
                onCancel: { showingRestorePicker = false }
            )
        }
        .sheet(item: Binding(
            get: { shareFileURL.map(ShareableURLItem.init(url:)) },
            set: { shareFileURL = $0?.url }
        )) { item in
            ShareActivitySheet(urls: [item.url])
        }
        .onDisappear {
            model.persistPreferences()
        }
    }
}

private struct ShareableURLItem: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}
