import SwiftUI

/// 设置、Apple Pencil 手势、默认导出目录及完整备份恢复弹窗（第 9 / 15.3 / 15.5 / 17.3 / 19 章）。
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

    var body: some View {
        NavigationStack {
            Form {
                Section("一、Apple Pencil 交互与弧形工具盘手势（第 17.3 节）") {
                    Picker("轻捏手势 (Apple Pencil Pro Squeeze)", selection: $model.gesturePreferences.squeezeAction) {
                        ForEach(PencilShortcutAction.allCases) { act in
                            Text(act.title).tag(act)
                        }
                    }
                    Picker("轻点两下 (Double-Tap)", selection: $model.gesturePreferences.doubleTapAction) {
                        ForEach(PencilShortcutAction.allCases) { act in
                            Text(act.title).tag(act)
                        }
                    }
                    Toggle("笔尖悬停预览与倾角/旋转指示环", isOn: $model.gesturePreferences.enableHoverNibPreview)
                    Toggle("双指轻点撤销 / 三指轻点重做", isOn: $model.gesturePreferences.enableTwoFingerUndoThreeFingerRedo)

                    Button("在画板中央试开「可伸长弧形工具盘」") {
                        dismiss()
                        Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 250_000_000)
                            model.arcController.open(at: CGPoint(x: 512, y: 460), within: CGRect(x: 0, y: 0, width: 1024, height: 1024))
                        }
                    }
                }

                Section("二、语境翻译服务商快速预设与兼容 API") {
                    HStack {
                        Button("OpenAI") {
                            model.openAIConfig.providerPresetName = "OpenAI"
                            model.openAIConfig.baseURLString = "https://api.openai.com/v1"
                            model.openAIConfig.modelName = "gpt-4o-mini"
                        }
                        Button("DeepSeek") {
                            model.openAIConfig.providerPresetName = "DeepSeek"
                            model.openAIConfig.baseURLString = "https://api.deepseek.com/v1"
                            model.openAIConfig.modelName = "deepseek-chat"
                        }
                    }
                    .buttonStyle(.bordered)

                    Picker("默认翻译引擎（绝不静默切换）", selection: $model.engineKind) {
                        ForEach(TranslationEngineKind.allCases) { kind in
                            Text(kind.displayName).tag(kind)
                        }
                    }
                    TextField("API Base URL", text: $model.openAIConfig.baseURLString)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("模型名称", text: $model.openAIConfig.modelName)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("API Key（仅存系统 Keychain）", text: $apiKeyInput)

                    Button("保存 API Key 并启用语境翻译") {
                        KeychainStore.saveSecret(apiKeyInput, account: ContextTranslationEngine.apiKeyAccount)
                        if !apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            model.engineKind = .openAICompatible
                            testStatus = "已安全存入系统 Keychain，并开启语境翻译。"
                        } else {
                            testStatus = "API Key 为空，保持当前引擎不变。"
                        }
                        model.persistPreferences()
                    }

                    Button("测试兼容 API 连接") {
                        Task {
                            do {
                                let reply = try await OpenAICompatibleClient().testConnection(config: model.openAIConfig, apiKey: apiKeyInput)
                                testStatus = "连接成功：\(reply)"
                            } catch {
                                testStatus = "连接失败：\(error.localizedDescription)"
                            }
                        }
                    }

                    Button("打开 B2 语境对比实验室") {
                        onOpenLabB2()
                    }

                    if !testStatus.isEmpty {
                        Text(testStatus).font(.caption).foregroundStyle(.secondary)
                    }
                }

                Section("三、导出投送与默认目标文件夹（第 11.10 / 15.3 节）") {
                    HStack {
                        Text("默认导出目录")
                        Spacer()
                        Text(model.defaultExportFolderName ?? "未设置（导出后唤起系统分享）")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    HStack {
                        Button("选择默认目录...") {
                            showingFolderPicker = true
                        }
                        .buttonStyle(.bordered)

                        if model.defaultExportFolderName != nil {
                            Button("清除", role: .destructive) {
                                model.clearDefaultExportFolder()
                            }
                            .buttonStyle(.bordered)
                        }
                    }

                    Button("导出合并批注 PDF（不改原文件）") {
                        if let url = model.exportMergedAnnotatedPDF(), model.defaultExportFolderName == nil {
                            shareFileURL = url
                        }
                    }

                    Button("独立导出批注 JSON 数据") {
                        if let url = model.exportStandaloneAnnotationsJSON(), model.defaultExportFolderName == nil {
                            shareFileURL = url
                        }
                    }
                }

                Section("四、完整备份、校验与安全恢复（第 15.5 节）") {
                    Text("完整备份打包本地 PDF、笔迹、高亮、OCR 纠错、词典与偏好设置，附带 SHA-256 校验；严禁导出 API Key。")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Button {
                        isWorkingBackup = true
                        Task {
                            let url = await model.createFullBackup()
                            isWorkingBackup = false
                            if let url, model.defaultExportFolderName == nil {
                                shareFileURL = url
                            }
                        }
                    } label: {
                        if isWorkingBackup {
                            ProgressView("正在生成校验备份...")
                        } else {
                            Label("生成完整校验备份 (.yuewenbackup.zip)", systemImage: "externaldrive.badge.plus")
                        }
                    }
                    .disabled(isWorkingBackup)

                    Button("从备份文件恢复（SHA-256 校验 + 回滚保护）") {
                        showingRestorePicker = true
                    }

                    if let status = model.backupStatusMessage {
                        Text(status)
                            .font(.caption)
                            .foregroundStyle(Color.accentColor)
                    }
                }

                Section("五、临时缓存清理（独立保留个人词典）") {
                    Button("清理临时翻译缓存", role: .destructive) {
                        Task { await model.translationEngine.purgeTemporaryCacheOnly() }
                    }
                }

                Section("六、工程诊断与验证工具（仅供调试验收）") {
                    Button("打开 B1 / B2 / B3 工程诊断实验台") {
                        onOpenLabB2()
                    }
                }
            }
            .navigationTitle("设置 · 手势 · 备份与导出")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        model.persistPreferences()
                        dismiss()
                    }
                }
            }
            .sheet(isPresented: $showingFolderPicker) {
                SystemDocumentPicker(
                    mode: .folderAuthorization,
                    onPick: { url in
                        showingFolderPicker = false
                        model.setDefaultExportFolder(url)
                    },
                    onCancel: { showingFolderPicker = false }
                )
            }
            .sheet(isPresented: $showingRestorePicker) {
                SystemDocumentPicker(
                    mode: .backupArchiveImport,
                    onPick: { url in
                        showingRestorePicker = false
                        Task { await model.restoreFullBackup(from: url) }
                    },
                    onCancel: { showingRestorePicker = false }
                )
            }
            .sheet(item: Binding(
                get: { shareFileURL.map(ShareableURLItem.init(url:)) },
                set: { if $0 == nil { shareFileURL = nil } }
            )) { item in
                ShareActivitySheet(urls: [item.url])
            }
            .onDisappear {
                model.persistPreferences()
            }
        }
    }
}

private struct ShareableURLItem: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}
