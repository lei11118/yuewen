import PDFKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
@Observable
public final class PrototypeWorkspaceModel {
    public var selectedTab: PrototypeTab = .integrated
    public var currentPDFURL: URL?
    public var currentDocumentFingerprint: String = ""
    public var activePageIndex: Int = 0
    public var currentPageLayer: PageTextLayer?
    public var activeSelection: PrototypeTextSelection?
    public var selectionGranularity: SelectionGranularity = .word
    public var savedHighlights: [TextHighlightAnnotation] = []

    public var engineKind: TranslationEngineKind = .systemAppleTranslation
    public var openAIConfig: OpenAIAPIConfiguration = OpenAIAPIConfiguration()
    public var targetLanguage: String = "zh-Hans"
    public var sourceLanguageOverride: String = "auto"
    public var translationResult: ContextTranslationResult?
    public var translationErrorMessage: String?
    public var isTranslating: Bool = false

    public var toolMode: WritingToolMode = .neutralPen
    public var inputPolicy: TouchInputPolicy = .pencilOnly
    public var brushHexColor: String = "#1E293B"
    public var baseStrokeWidth: CGFloat = 2.4
    public var canvasRevisionToken: Int = 0

    public let diagnostics = DiagnosticsTracker()
    public let textExtractor = DocumentTextExtractor()
    public let selectionEngine = RangeSelectionEngine()
    public let strokeEditor = StrokeEditor()
    public var translationEngine: ContextTranslationEngine

    #if canImport(Translation)
    public let systemTranslationBridge: SystemTranslationBridge
    #endif

    public init() {
        #if canImport(Translation)
        let bridge = SystemTranslationBridge()
        self.systemTranslationBridge = bridge
        self.translationEngine = ContextTranslationEngine(directProvider: bridge)
        #else
        self.translationEngine = ContextTranslationEngine()
        #endif

        loadFixturePDF(named: "clean_single_column")
    }

    public func loadFixturePDF(named name: String) {
        let url = Bundle.main.url(forResource: name, withExtension: "pdf", subdirectory: "Fixtures")
            ?? Bundle.main.url(forResource: name, withExtension: "pdf")
        guard let url else { return }
        openPDF(at: url)
    }

    public func openPDF(at url: URL) {
        currentPDFURL = url
        currentDocumentFingerprint = DocumentTextExtractor.fingerprint(for: url)
        activePageIndex = 0
        currentPageLayer = nil
        activeSelection = nil
        translationResult = nil
        translationErrorMessage = nil
        canvasRevisionToken += 1

        Task {
            await loadPageLayer(pageIndex: 0)
        }
    }

    public func loadPageLayer(pageIndex: Int) async {
        guard let url = currentPDFURL, let doc = PDFDocument(url: url) else { return }
        activePageIndex = pageIndex
        currentPageLayer = await textExtractor.pageTextLayer(
            for: doc,
            documentFingerprint: currentDocumentFingerprint,
            pageIndex: pageIndex,
            diagnostics: diagnostics
        )
    }

    public func handleTapSelection(pageIndex: Int, pagePoint: PDFPagePoint) {
        Task {
            if currentPageLayer?.pageIndex != pageIndex {
                await loadPageLayer(pageIndex: pageIndex)
            }
            guard let layer = currentPageLayer else { return }
            guard let selection = selectionEngine.select(
                at: pagePoint,
                granularity: selectionGranularity,
                in: layer,
                documentFingerprint: currentDocumentFingerprint
            ) else {
                activeSelection = nil
                translationResult = nil
                return
            }
            activeSelection = selection
            canvasRevisionToken += 1
            await translateCurrentSelection()
        }
    }

    public func updateGranularity(_ granularity: SelectionGranularity) {
        selectionGranularity = granularity
        guard let current = activeSelection, let layer = currentPageLayer else { return }
        if let updated = selectionEngine.selectNormalizedRange(
            current.normalizedRange,
            granularity: granularity,
            in: layer,
            documentFingerprint: currentDocumentFingerprint
        ) {
            activeSelection = updated
            canvasRevisionToken += 1
            Task { await translateCurrentSelection() }
        }
    }

    public func translateCurrentSelection() async {
        guard let selection = activeSelection else { return }
        isTranslating = true
        translationErrorMessage = nil
        defer { isTranslating = false }

        let detectedSource = sourceLanguageOverride == "auto"
            ? ContextTranslationEngine.detectLanguageCode(for: selection.contextSentence)
            : sourceLanguageOverride
        let context = ContextTranslationEngine.extractDeterministicContext(from: selection)
        let request = ContextTranslationRequest(
            selectionRevision: selection.selectionRevision,
            targetText: selection.selectedNormalizedText,
            contextText: context,
            sourceLanguage: detectedSource,
            targetLanguage: targetLanguage,
            granularity: selection.granularity
        )

        do {
            let result = try await translationEngine.translate(
                request: request,
                engineKind: engineKind,
                openAIConfig: openAIConfig,
                diagnostics: diagnostics
            )
            if let result {
                translationResult = result
            }
        } catch is CancellationError {
            // 被更新的选区取消，静默丢弃
        } catch {
            translationErrorMessage = error.localizedDescription
        }
    }

    public func addHighlightFromCurrentSelection() {
        guard let sel = activeSelection else { return }
        let annotation = TextHighlightAnnotation(
            documentFingerprint: sel.documentFingerprint,
            pageIndex: sel.pageIndex,
            normalizedRange: sel.normalizedRange,
            snapshotText: sel.selectedNormalizedText,
            pageBounds: sel.pageBounds
        )
        savedHighlights.append(annotation)
        canvasRevisionToken += 1
    }

    public func saveCurrentTranslationToDictionary() {
        guard let sel = activeSelection, let res = translationResult else { return }
        translationEngine.saveUserTranslation(from: sel, result: res)
    }

    public func replayPencilFixture() {
        let url = Bundle.main.url(forResource: "sample_pencil_recording", withExtension: "json", subdirectory: "Fixtures")
            ?? Bundle.main.url(forResource: "sample_pencil_recording", withExtension: "json")
        guard let url,
              let data = try? Data(contentsOf: url),
              let fixture = try? JSONDecoder().decode(StrokeRecordingFixture.self, from: data) else {
            return
        }
        let stroke = StrokeRecord(
            pageIndex: activePageIndex,
            brush: fixture.brush,
            baseWidth: fixture.baseWidth,
            hexColor: fixture.hexColor,
            alpha: fixture.brush == .highlighter ? 0.34 : 1.0,
            samples: fixture.toConfirmedSamples()
        )
        strokeEditor.addStroke(stroke)
        diagnostics.updateStrokeStats(strokes: strokeEditor.strokes.count, samples: strokeEditor.totalSampleCount)
        canvasRevisionToken += 1
    }
}

public enum PrototypeTab: String, CaseIterable, Identifiable {
    case integrated = "协同验证 (B1+B2+B3)"
    case b1Reading = "B1 PDF/OCR 选区"
    case b2Translation = "B2 语境翻译"
    case b3Writing = "B3 自研书写"

    public var id: String { rawValue }
}

public struct PrototypeRootView: View {
    @State private var model = PrototypeWorkspaceModel()
    @State private var showingImporter = false
    @State private var showingSettings = false
    @State private var showingDictionary = false

    public init() {}

    public var body: some View {
        NavigationSplitView {
            List(PrototypeTab.allCases, selection: Binding(
                get: { model.selectedTab },
                set: { if let val = $0 { model.selectedTab = val } }
            )) { tab in
                Text(tab.rawValue)
                    .tag(tab)
            }
            .navigationTitle("阅文 V4 原型")
            .toolbar {
                ToolbarItemGroup(placement: .bottomBar) {
                    Button("词典 (\(model.translationEngine.savedEntries.count))") {
                        showingDictionary = true
                    }
                    Button("设置") {
                        showingSettings = true
                    }
                }
            }
        } detail: {
            VStack(spacing: 0) {
                DiagnosticsOverlayView(diagnostics: model.diagnostics)
                    .padding(.vertical, 6)

                Divider()

                switch model.selectedTab {
                case .integrated:
                    IntegratedPrototypeDetailView(model: model, showingImporter: $showingImporter)
                case .b1Reading:
                    B1VerificationView(model: model, showingImporter: $showingImporter)
                case .b2Translation:
                    B2VerificationView(model: model)
                case .b3Writing:
                    B3VerificationView(model: model)
                }
            }
            .fileImporter(
                isPresented: $showingImporter,
                allowedContentTypes: [.pdf],
                allowsMultipleSelection: false
            ) { result in
                if case .success(let urls) = result, let first = urls.first {
                    let accessed = first.startAccessingSecurityScopedResource()
                    defer { if accessed { first.stopAccessingSecurityScopedResource() } }
                    model.openPDF(at: first)
                }
            }
            .sheet(isPresented: $showingSettings) {
                PrototypeSettingsSheet(model: model)
            }
            .sheet(isPresented: $showingDictionary) {
                PersonalDictionarySheet(entries: model.translationEngine.savedEntries)
            }
        }
        #if canImport(Translation)
        .attachSystemTranslation(bridge: model.systemTranslationBridge)
        #endif
    }
}

private struct IntegratedPrototypeDetailView: View {
    @Bindable var model: PrototypeWorkspaceModel
    @Binding var showingImporter: Bool

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            IntegratedPDFWorkspaceView(
                documentURL: model.currentPDFURL,
                documentFingerprint: model.currentDocumentFingerprint,
                editor: model.strokeEditor,
                diagnostics: model.diagnostics,
                toolMode: model.toolMode,
                inputPolicy: model.inputPolicy,
                brushHexColor: model.brushHexColor,
                baseWidth: model.baseStrokeWidth,
                granularity: model.selectionGranularity,
                activeSelection: model.activeSelection,
                savedHighlights: model.savedHighlights,
                revisionToken: model.canvasRevisionToken,
                onSelectTextAtPoint: { pageIndex, pagePoint in
                    model.handleTapSelection(pageIndex: pageIndex, pagePoint: pagePoint)
                },
                onCanvasMutated: {
                    model.diagnostics.updateStrokeStats(
                        strokes: model.strokeEditor.strokes.count,
                        samples: model.strokeEditor.totalSampleCount
                    )
                }
            )

            if model.activeSelection != nil {
                FloatingTranslationCardView(model: model)
                    .padding(16)
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .topBarLeading) {
                Menu("样本 PDF") {
                    Button("干净单栏 (含连字符)") { model.loadFixturePDF(named: "clean_single_column") }
                    Button("双栏学术论文") { model.loadFixturePDF(named: "two_column_academic") }
                    Button("纯扫描位图 (OCR)") { model.loadFixturePDF(named: "scanned_image_only") }
                    Button("乱码测试页 (OCR 回退)") { model.loadFixturePDF(named: "garbled_cmap") }
                    Divider()
                    Button("导入本地 PDF...") { showingImporter = true }
                }
                Picker("输入模式", selection: $model.inputPolicy) {
                    ForEach(TouchInputPolicy.allCases) { policy in
                        Text(policy.title).tag(policy)
                    }
                }
                .pickerStyle(.menu)
            }

            ToolbarItemGroup(placement: .topBarTrailing) {
                Picker("书写工具", selection: $model.toolMode) {
                    ForEach(WritingToolMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 320)

                Button {
                    model.strokeEditor.undo()
                    model.canvasRevisionToken += 1
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                }
                .disabled(!model.strokeEditor.canUndo)

                Button {
                    model.strokeEditor.redo()
                    model.canvasRevisionToken += 1
                } label: {
                    Image(systemName: "arrow.uturn.forward")
                }
                .disabled(!model.strokeEditor.canRedo)

                Button("回放笔迹") {
                    model.replayPencilFixture()
                }
            }
        }
    }
}

private struct FloatingTranslationCardView: View {
    @Bindable var model: PrototypeWorkspaceModel
    @State private var showExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(model.activeSelection?.selectedNormalizedText ?? "")
                    .font(.headline)
                    .lineLimit(2)
                Spacer()
                Picker("粒度", selection: Binding(
                    get: { model.selectionGranularity },
                    set: { model.updateGranularity($0) }
                )) {
                    Text("词").tag(SelectionGranularity.word)
                    Text("短语").tag(SelectionGranularity.phrase)
                    Text("句").tag(SelectionGranularity.sentence)
                    Text("段").tag(SelectionGranularity.paragraph)
                }
                .pickerStyle(.segmented)
                .frame(width: 190)

                Button {
                    model.activeSelection = nil
                    model.translationResult = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
            }

            if model.isTranslating {
                ProgressView("正在翻译...")
            } else if let err = model.translationErrorMessage {
                Text(err)
                    .font(.callout)
                    .foregroundStyle(.red)
                Button("重试") {
                    Task { await model.translateCurrentSelection() }
                }
                .buttonStyle(.bordered)
            } else if let res = model.translationResult {
                Text(res.mode.badgeTitle)
                    .font(.caption2)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(res.mode == .contextAware ? Color.blue.opacity(0.15) : Color.orange.opacity(0.18), in: Capsule())

                Text(res.primaryTranslation)
                    .font(.title3.weight(.semibold))

                if let note = res.senseNote, !note.isEmpty {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if showExpanded {
                    VStack(alignment: .leading, spacing: 4) {
                        if let pos = res.partOfSpeech { Text("词性：\(pos)").font(.caption) }
                        if let phonetic = res.phonetic { Text("音标：\(phonetic)").font(.caption) }
                        if !res.otherMeanings.isEmpty { Text("其他释义：\(res.otherMeanings.joined(separator: "；"))").font(.caption) }
                        if !res.relatedPhrases.isEmpty { Text("相关短语：\(res.relatedPhrases.joined(separator: "，"))").font(.caption) }
                        Text("上下文：\(res.contextText)").font(.caption2).foregroundStyle(.secondary)
                        Text("引擎：\(res.engineName) · 缓存命中：\(res.fromCache ? "是" : "否") · \(String(format: "%.1fms", res.elapsedMs))")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            HStack {
                Button("文本高亮") {
                    model.addHighlightFromCurrentSelection()
                }
                .buttonStyle(.bordered)

                Button("保存词典") {
                    model.saveCurrentTranslationToDictionary()
                }
                .buttonStyle(.borderedProminent)
                .disabled(model.translationResult == nil)

                Spacer()

                Picker("目标语言", selection: $model.targetLanguage) {
                    Text("中").tag("zh-Hans")
                    Text("英").tag("en")
                    Text("日").tag("ja")
                }
                .onChange(of: model.targetLanguage) { _, _ in
                    Task { await model.translateCurrentSelection() }
                }

                Button(showExpanded ? "收起" : "展开") {
                    showExpanded.toggle()
                }
                .font(.caption)
            }
        }
        .padding(14)
        .frame(maxWidth: 420)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        .shadow(radius: 8)
    }
}

private struct B1VerificationView: View {
    @Bindable var model: PrototypeWorkspaceModel
    @Binding var showingImporter: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button("加载单栏样本") { model.loadFixturePDF(named: "clean_single_column") }
                Button("加载双栏样本") { model.loadFixturePDF(named: "two_column_academic") }
                Button("加载扫描 OCR 样本") { model.loadFixturePDF(named: "scanned_image_only") }
                Button("加载乱码回退样本") { model.loadFixturePDF(named: "garbled_cmap") }
                Button("导入 PDF...") { showingImporter = true }
            }
            .buttonStyle(.bordered)

            if let layer = model.currentPageLayer {
                Text("页码 \(layer.pageIndex + 1) · 来源：\(layer.sourceKind.rawValue) · 原生片段数：\(layer.originalRuns.count)")
                    .font(.subheadline.weight(.medium))

                HStack(alignment: .top, spacing: 12) {
                    GroupBox("Reading Text（分栏重排后）") {
                        ScrollView {
                            Text(layer.readingText)
                                .font(.caption.monospaced())
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    GroupBox("Normalized Text（连字符与空白规整）") {
                        ScrollView {
                            Text(layer.normalizedText)
                                .font(.caption.monospaced())
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            } else {
                ContentUnavailableView("正在解析当前 PDF 页...", systemImage: "doc.text.magnifyingglass")
            }
        }
        .padding()
    }
}

private struct B2VerificationView: View {
    @Bindable var model: PrototypeWorkspaceModel
    @State private var customWord: String = "bank"
    @State private var customContext: String = "The engineer walked along the river bank before dusk."

    var body: some View {
        Form {
            Section("手动语境翻译测试") {
                TextField("目标词/短语", text: $customWord)
                TextField("上下文句子", text: $customContext, axis: .vertical)
                Picker("默认引擎", selection: $model.engineKind) {
                    ForEach(TranslationEngineKind.allCases) { kind in
                        Text(kind.displayName).tag(kind)
                    }
                }
                Button("执行语境翻译") {
                    Task {
                        let req = ContextTranslationRequest(
                            selectionRevision: 9999,
                            targetText: customWord,
                            contextText: customContext,
                            sourceLanguage: ContextTranslationEngine.detectLanguageCode(for: customContext),
                            targetLanguage: model.targetLanguage,
                            granularity: .word
                        )
                        model.translationErrorMessage = nil
                        do {
                            model.translationResult = try await model.translationEngine.translate(
                                request: req,
                                engineKind: model.engineKind,
                                openAIConfig: model.openAIConfig,
                                diagnostics: model.diagnostics
                            )
                        } catch {
                            model.translationErrorMessage = error.localizedDescription
                        }
                    }
                }
            }

            if let res = model.translationResult {
                Section("输出结果（\(res.mode.badgeTitle)）") {
                    Text("主译义：\(res.primaryTranslation)")
                    if let note = res.senseNote { Text("说明：\(note)") }
                    Text("耗时：\(String(format: "%.2f ms", res.elapsedMs)) · 缓存命中：\(res.fromCache ? "是" : "否")")
                }
            }
            if let err = model.translationErrorMessage {
                Section("错误信息") {
                    Text(err).foregroundStyle(.red)
                }
            }
        }
    }
}

private struct B3VerificationView: View {
    @Bindable var model: PrototypeWorkspaceModel

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Picker("工具", selection: $model.toolMode) {
                    ForEach(WritingToolMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 340)

                Picker("输入", selection: $model.inputPolicy) {
                    Text("仅 Pencil").tag(TouchInputPolicy.pencilOnly)
                    Text("Pencil + 手指").tag(TouchInputPolicy.pencilOrFinger)
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 220)

                Button("回放触点样本") {
                    model.replayPencilFixture()
                }
                Button("清空") {
                    model.strokeEditor.clearAll()
                    model.canvasRevisionToken += 1
                }
            }
            .padding(10)

            StandalonePencilCanvasWrapper(model: model)
                .background(Color.white)
                .border(Color.secondary.opacity(0.25))
                .padding()
        }
    }
}

private struct StandalonePencilCanvasWrapper: UIViewRepresentable {
    var model: PrototypeWorkspaceModel

    func makeUIView(context: Context) -> PencilCanvasView {
        let view = PencilCanvasView(pageIndex: 0, pageMediaBounds: CGRect(x: 0, y: 0, width: 612, height: 792), editor: model.strokeEditor)
        view.diagnostics = model.diagnostics
        return view
    }

    func updateUIView(_ uiView: PencilCanvasView, context: Context) {
        uiView.toolMode = model.toolMode
        uiView.inputPolicy = model.inputPolicy
        uiView.brushHexColor = model.brushHexColor
        uiView.baseStrokeWidth = model.baseStrokeWidth
        _ = model.canvasRevisionToken
        uiView.syncFromEditor(invalidateCache: true)
    }
}

private struct PrototypeSettingsSheet: View {
    @Bindable var model: PrototypeWorkspaceModel
    @Environment(\.dismiss) private var dismiss
    @State private var apiKeyInput: String = KeychainStore.readSecret(account: ContextTranslationEngine.apiKeyAccount) ?? ""
    @State private var testStatus: String = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("翻译引擎配置（遵循第 9.6 节：不自动偷换引擎）") {
                    Picker("默认引擎", selection: $model.engineKind) {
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
                    SecureField("API Key（存入系统 Keychain）", text: $apiKeyInput)
                    Button("保存 API Key 到 Keychain") {
                        KeychainStore.saveSecret(apiKeyInput, account: ContextTranslationEngine.apiKeyAccount)
                        testStatus = "已保存至系统 Keychain。"
                    }
                    Button("测试连接") {
                        Task {
                            do {
                                let reply = try await OpenAICompatibleClient().testConnection(config: model.openAIConfig, apiKey: apiKeyInput)
                                testStatus = "连接成功：\(reply)"
                            } catch {
                                testStatus = "连接失败：\(error.localizedDescription)"
                            }
                        }
                    }
                    if !testStatus.isEmpty {
                        Text(testStatus).font(.caption)
                    }
                }
                Section("缓存与隐私") {
                    Button("清理临时翻译缓存（保留个人词典）", role: .destructive) {
                        Task { await model.translationEngine.purgeTemporaryCacheOnly() }
                    }
                }
            }
            .navigationTitle("原型设置")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}

private struct PersonalDictionarySheet: View {
    let entries: [SavedDictionaryEntry]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(entries) { entry in
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(entry.wordOrPhrase) → \(entry.translation)")
                        .font(.headline)
                    Text(entry.contextSentence)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("个人词典（独立保存）")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }
}
