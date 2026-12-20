import SwiftUI
import UniformTypeIdentifiers

/// 跃文 R5 · 精装书斋系统设置与安全备份浮窗（全面告别原生灰白 Form，统一双色棱角结构卡片）。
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
        ScrollView {
            VStack(alignment: .leading, spacing: YuewenMath.fib13) {
                pencilSectionCard
                translationSectionCard
                backupSectionCard
                privacySectionCard
            }
            .padding(14)
        }
        .atelierSheetSurface(showsTopAccentBar: false)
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

    // MARK: - 01 / APPLE PENCIL

    private var pencilSectionCard: some View {
        YuewenAtelierSectionCard(
            title: "Apple Pencil 与手写体验",
            badge: "01 / PENCIL",
            accentTint: YuewenAtelierTokens.vermilionAmber
        ) {
            VStack(alignment: .leading, spacing: 12) {
                settingsPickerRow(title: "轻捏手势 (Squeeze)") {
                    Picker("轻捏手势 (Squeeze)", selection: $model.gesturePreferences.squeezeAction) {
                        ForEach(PencilShortcutAction.allCases) { act in
                            Text(shortShortcutLabel(act))
                                .lineLimit(1)
                                .tag(act)
                        }
                    }
                    .pickerStyle(.menu)
                    .tint(YuewenAtelierTokens.vermilionAmber)
                }

                settingsPickerRow(title: "轻点两下 (Double-Tap)") {
                    Picker("轻点两下 (Double-Tap)", selection: $model.gesturePreferences.doubleTapAction) {
                        ForEach(PencilShortcutAction.allCases) { act in
                            Text(shortShortcutLabel(act))
                                .lineLimit(1)
                                .tag(act)
                        }
                    }
                    .pickerStyle(.menu)
                    .tint(YuewenAtelierTokens.vermilionAmber)
                }

                settingsPickerRow(title: "橡皮默认模式") {
                    Picker("橡皮默认模式", selection: $model.eraserMode) {
                        ForEach(EraserMode.allCases) { mode in
                            Text(mode.title)
                                .lineLimit(1)
                                .tag(mode)
                        }
                    }
                    .pickerStyle(.menu)
                    .tint(YuewenAtelierTokens.vermilionAmber)
                }

                Toggle("笔尖悬停预览与倾角指示环", isOn: $model.gesturePreferences.enableHoverNibPreview)
                    .font(YuewenFonts.humanistUI(size: 13, weight: .medium))
                    .foregroundStyle(YuewenTheme.Colors.primaryText)
                    .tint(YuewenAtelierTokens.vermilionAmber)

                Toggle("双指轻点撤销 / 三指轻点重做", isOn: $model.gesturePreferences.enableTwoFingerUndoThreeFingerRedo)
                    .font(YuewenFonts.humanistUI(size: 13, weight: .medium))
                    .foregroundStyle(YuewenTheme.Colors.primaryText)
                    .tint(YuewenAtelierTokens.vermilionAmber)

                HStack {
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
                    Spacer()
                }
            }
        }
    }

    // MARK: - 02 / TRANSLATION

    private var translationSectionCard: some View {
        YuewenAtelierSectionCard(
            title: "语境翻译与模型接口",
            badge: "02 / TRANSLATION",
            accentTint: YuewenTheme.Colors.botanicalEmerald
        ) {
            VStack(alignment: .leading, spacing: 12) {
                settingsPickerRow(title: "默认翻译引擎") {
                    Picker("默认翻译引擎", selection: $model.engineKind) {
                        ForEach(TranslationEngineKind.allCases) { kind in
                            Text(shortEngineLabel(kind))
                                .lineLimit(1)
                                .tag(kind)
                        }
                    }
                    .pickerStyle(.menu)
                    .tint(YuewenAtelierTokens.vermilionAmber)
                }

                settingsPickerRow(title: "悬停与划词词典库") {
                    Picker("悬停与划词词典库", selection: Binding(
                        get: { model.activeDictionaryPack },
                        set: { model.setActiveDictionaryPack($0) }
                    )) {
                        ForEach(DictionaryPackKind.allCases) { pack in
                            Text(pack.title)
                                .lineLimit(1)
                                .tag(pack)
                        }
                    }
                    .pickerStyle(.menu)
                    .tint(YuewenAtelierTokens.vermilionAmber)
                }

                HStack(spacing: 8) {
                    Text("常用接口预设")
                        .font(YuewenFonts.humanistUI(size: 12.5, weight: .semibold))
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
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

                atelierInputRow(title: "接口地址") {
                    TextField("https://api.openai.com/v1", text: $model.openAIConfig.baseURLString)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .multilineTextAlignment(.trailing)
                }

                atelierInputRow(title: "模型名称") {
                    TextField("gpt-4o-mini", text: $model.openAIConfig.modelName)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .multilineTextAlignment(.trailing)
                }

                atelierInputRow(title: "API Key") {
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
                        .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                }
            }
        }
    }

    // MARK: - 03 / ARCHIVE & BACKUP

    private var backupSectionCard: some View {
        YuewenAtelierSectionCard(
            title: "导出与个人数据备份",
            badge: "03 / BACKUP",
            accentTint: YuewenAtelierTokens.vermilionAmber
        ) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("默认导出目录")
                            .font(YuewenFonts.humanistUI(size: 13, weight: .semibold))
                            .foregroundStyle(YuewenTheme.Colors.primaryText)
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

                VStack(alignment: .leading, spacing: 8) {
                    atelierActionRowButton("导出含手写批注的 PDF", icon: "doc.richtext") {
                        if let url = model.exportMergedAnnotatedPDF(), model.defaultExportFolderName == nil {
                            shareFileURL = url
                        }
                    }

                    atelierActionRowButton("导出结构化批注 JSON", icon: "curlybraces") {
                        if let url = model.exportStandaloneAnnotationsJSON(), model.defaultExportFolderName == nil {
                            shareFileURL = url
                        }
                    }

                    atelierActionRowButton(isWorkingBackup ? "正在压缩备份…" : "创建全量压缩备份 (.yuewenbackup)", icon: "archivebox") {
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

                    atelierActionRowButton("从备份文件恢复...", icon: "arrow.counterclockwise") {
                        showingRestorePicker = true
                    }
                }

                if let status = model.backupStatusMessage {
                    Text(status)
                        .font(.caption)
                        .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                }
            }
        }
    }

    // MARK: - 04 / PRIVACY & OCR

    private var privacySectionCard: some View {
        YuewenAtelierSectionCard(
            title: "本地隐私与识别重建",
            badge: "04 / PRIVACY",
            accentTint: YuewenTheme.Colors.botanicalEmerald
        ) {
            VStack(alignment: .leading, spacing: 8) {
                atelierActionRowButton("强制重跑当前页高精度 OCR（默认直读原生文字层）", icon: "viewfinder") {
                    Task { await model.rerunOCRForCurrentPage() }
                }

                Button(role: .destructive) {
                    Task { await model.translationEngine.purgeTemporaryCacheOnly() }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "trash")
                            .font(.caption.weight(.bold))
                        Text("清理临时翻译缓存")
                            .font(YuewenFonts.humanistUI(size: 12.5, weight: .semibold))
                    }
                }
                .buttonStyle(SwissButtonStyle(.signal, compact: true))
            }
        }
    }

    // MARK: - 辅助行控件

    private func shortShortcutLabel(_ act: PencilShortcutAction) -> String {
        switch act {
        case .followSystem:
            return "跟随系统"
        case .toggleArcPalette:
            return "弧形工具盘"
        case .switchPrevious:
            return "切换上一工具"
        case .switchEraser:
            return "橡皮擦切换"
        case .undo:
            return "撤销上一笔"
        case .ignore:
            return "不响应"
        }
    }

    private func shortEngineLabel(_ kind: TranslationEngineKind) -> String {
        switch kind {
        case .systemAppleTranslation:
            return "设备端系统翻译"
        case .openAICompatible:
            return "兼容 API 云端"
        }
    }

    private func settingsPickerRow<PickerContent: View>(
        title: String,
        @ViewBuilder picker: () -> PickerContent
    ) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Text(title)
                .font(YuewenFonts.humanistUI(size: 13, weight: .medium))
                .foregroundStyle(YuewenTheme.Colors.primaryText)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
            Spacer(minLength: 8)
            picker()
                .labelsHidden()
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: 195, alignment: .trailing)
        }
        .frame(minHeight: 36)
    }

    private func atelierInputRow<FieldContent: View>(
        title: String,
        @ViewBuilder field: () -> FieldContent
    ) -> some View {
        let shape = YuewenAtelierTokens.chamferShape(topLeading: 1, topTrailing: 5, bottomTrailing: 1, bottomLeading: 3)
        return HStack(spacing: 10) {
            Text(title)
                .font(YuewenFonts.humanistUI(size: 12.5, weight: .semibold))
                .foregroundStyle(YuewenTheme.Colors.secondaryText)
                .frame(width: 68, alignment: .leading)
            field()
                .font(YuewenFonts.humanistUI(size: 12.5, weight: .regular))
                .foregroundStyle(YuewenTheme.Colors.primaryText)
                .textFieldStyle(.plain)
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(
                    shape
                        .fill(YuewenTheme.Colors.botanicalVeil.opacity(0.60))
                        .overlay(shape.strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.85))
                )
        }
    }

    private func atelierActionRowButton(
        _ title: String,
        icon: String,
        action: @escaping () -> Void
    ) -> some View {
        let shape = YuewenAtelierTokens.chamferShape(topLeading: 1, topTrailing: 5, bottomTrailing: 1, bottomLeading: 3)
        return Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                Text(title)
                    .font(YuewenFonts.humanistUI(size: 12.5, weight: .semibold))
                    .foregroundStyle(YuewenTheme.Colors.primaryText)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(YuewenTheme.Colors.secondaryText)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                shape
                    .fill(YuewenTheme.Colors.botanicalVeil.opacity(0.55))
                    .overlay(shape.strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.85))
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - 配置保存与测试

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
