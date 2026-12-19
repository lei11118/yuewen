import SwiftUI
import UniformTypeIdentifiers

struct BackupAndSettingsSheet: View {
    @Bindable var model: PrototypeWorkspaceModel
    var onClose: () -> Void = {}

    @State private var apiKeyInput: String = KeychainStore.readSecret(account: ContextTranslationEngine.apiKeyAccount) ?? ""
    @State private var testStatus: String = ""
    @State private var showingFolderPicker = false
    @State private var showingRestorePicker = false
    @State private var shareFileURL: URL?
    @State private var isWorkingBackup = false

    var body: some View {
        Form {
            pencilSection
            translationSection
            backupSection
            privacySection
        }
        .scrollContentBackground(.hidden)
        .background(Color.clear)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("settings.sheet")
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
            get: { shareFileURL.map { ShareableURLItem(url: $0) } },
            set: { shareFileURL = $0?.url }
        )) { (item: ShareableURLItem) in
            ShareActivitySheet(urls: [item.url])
        }
        .onDisappear {
            model.persistPreferences()
        }
    }

    @ViewBuilder
    private var pencilSection: some View {
        Section {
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

            Picker("橡皮默认模式", selection: $model.eraserMode) {
                ForEach(EraserMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }

            Toggle("笔尖悬停预览与倾角指示环", isOn: $model.gesturePreferences.enableHoverNibPreview)
                .tint(YuewenTheme.Colors.swissRed)
            Toggle("双指轻点撤销 / 三指轻点重做", isOn: $model.gesturePreferences.enableTwoFingerUndoThreeFingerRedo)
                .tint(YuewenTheme.Colors.swissRed)

            Button("预览弧形工具盘") {
                onClose()
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 180_000_000)
                    let b = model.arcController.containerBounds
                    model.arcController.open(
                        at: CGPoint(x: max(180, b.width * 0.68), y: max(220, b.height - 175)),
                        within: b
                    )
                }
            }
            .buttonStyle(SwissButtonStyle(.signal, compact: true))
        } header: {
            swissSectionHeader("01 / APPLE PENCIL", subtitle: "Apple Pencil 与手写体验")
        }
        .listRowBackground(YuewenTheme.Colors.paperSurface)
    }

    @ViewBuilder
    private var translationSection: some View {
        Section {
            Picker("默认翻译引擎", selection: $model.engineKind) {
                ForEach(TranslationEngineKind.allCases) { kind in
                    Text(kind.displayName).tag(kind)
                }
            }

            Picker("悬停与划词词典库", selection: Binding(
                get: { model.activeDictionaryPack },
                set: { model.setActiveDictionaryPack($0) }
            )) {
                ForEach(DictionaryPackKind.allCases) { pack in
                    Text(pack.title).tag(pack)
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
                .buttonStyle(SwissButtonStyle(.outline, compact: true))

                Button("DeepSeek") {
                    model.openAIConfig.providerPresetName = "DeepSeek"
                    model.openAIConfig.baseURLString = "https://api.deepseek.com/v1"
                    model.openAIConfig.modelName = "deepseek-chat"
                }
                .buttonStyle(SwissButtonStyle(.outline, compact: true))
            }

            LabeledContent("接口地址") {
                TextField("https://api.openai.com/v1", text: $model.openAIConfig.baseURLString)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .multilineTextAlignment(.trailing)
            }
            LabeledContent("模型名称") {
                TextField("gpt-4o-mini", text: $model.openAIConfig.modelName)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .multilineTextAlignment(.trailing)
            }
            LabeledContent("API Key") {
                SecureField("安全保存在 Keychain", text: $apiKeyInput)
                    .multilineTextAlignment(.trailing)
            }

            HStack(spacing: 8) {
                Button("保存设置", action: saveTranslationConfig)
                    .buttonStyle(SwissButtonStyle(.primary, compact: true))

                Button("测试连通", action: runConnectionTest)
                    .buttonStyle(SwissButtonStyle(.outline, compact: true))
            }

            if !testStatus.isEmpty {
                Text(testStatus)
                    .font(.caption)
                    .foregroundStyle(YuewenTheme.Colors.secondaryText)
            }
        } header: {
            swissSectionHeader("02 / TRANSLATION", subtitle: "语境翻译与模型接口")
        }
        .listRowBackground(YuewenTheme.Colors.paperSurface)
    }

    @ViewBuilder
    private var backupSection: some View {
        Section {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("默认导出目录")
                    Text(model.defaultExportFolderName ?? "未固定（每次导出唤起系统分享）")
                        .font(.caption)
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                }
                Spacer()
                Button("选择目录") { showingFolderPicker = true }
                    .buttonStyle(SwissButtonStyle(.outline, compact: true))
                if model.defaultExportFolderName != nil {
                    Button("清除") { model.clearDefaultExportFolder() }
                        .buttonStyle(SwissButtonStyle(.outline, compact: true))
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
                    .foregroundStyle(YuewenTheme.Colors.swissRed)
            }
        } header: {
            swissSectionHeader("03 / ARCHIVE & BACKUP", subtitle: "导出与个人数据备份")
        }
        .listRowBackground(YuewenTheme.Colors.paperSurface)
    }

    @ViewBuilder
    private var privacySection: some View {
        Section {
            Button("清理临时翻译缓存", role: .destructive) {
                Task { await model.translationEngine.purgeTemporaryCacheOnly() }
            }

            Button("强制重跑当前页高精度 OCR（默认直读原生文字层）") {
                Task { await model.rerunOCRForCurrentPage() }
            }
        } header: {
            swissSectionHeader("04 / PRIVACY & OCR", subtitle: "本地隐私与识别重建")
        }
        .listRowBackground(YuewenTheme.Colors.paperSurface)
    }

    private func swissSectionHeader(_ index: String, subtitle: String) -> some View {
        HStack(spacing: 6) {
            Rectangle()
                .fill(YuewenTheme.Colors.swissRed)
                .frame(width: 6, height: 6)
            Text(index)
                .font(.system(size: 10.5, weight: .black, design: .monospaced))
                .foregroundStyle(YuewenTheme.Colors.primaryText)
            Text("· \(subtitle)")
                .font(.system(size: 10.5, weight: .bold))
                .foregroundStyle(YuewenTheme.Colors.secondaryText)
        }
    }

    private func saveTranslationConfig() {
        let trimmed = apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            let deleted = KeychainStore.deleteSecret(account: ContextTranslationEngine.apiKeyAccount)
            testStatus = deleted ? "已清除本机 API Key，配置已保存。" : "清除 Keychain 密钥失败，请重试。"
            model.persistPreferences()
        } else {
            let saved = KeychainStore.saveSecret(trimmed, account: ContextTranslationEngine.apiKeyAccount)
            if saved {
                if model.engineKind == .systemAppleTranslation {
                    model.engineKind = .openAICompatible
                }
                testStatus = "配置已保存至本机 Keychain。"
                model.persistPreferences()
            } else {
                testStatus = "API Key 保存至系统 Keychain 失败，请重试。"
            }
        }
    }

    private func runConnectionTest() {
        Task {
            testStatus = "连接测试中..."
            do {
                let reply: String = try await OpenAICompatibleClient().testConnection(
                    config: model.openAIConfig,
                    apiKey: apiKeyInput
                )
                testStatus = "连接正常：" + reply
            } catch {
                testStatus = "连接失败：" + error.localizedDescription
            }
        }
    }
}

private struct ShareableURLItem: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}
