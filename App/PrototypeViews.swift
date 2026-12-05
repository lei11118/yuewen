import PDFKit
import SwiftUI
import UIKit

public enum WorkspaceTool: String, CaseIterable, Identifiable, Sendable {
    case readSelect = "readSelect"
    case neutralPen = "neutralPen"
    case highlighter = "highlighter"
    case eraser = "eraser"
    case lasso = "lasso"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .readSelect: return "选词"
        case .neutralPen: return "中性笔"
        case .highlighter: return "荧光笔"
        case .eraser: return "橡皮"
        case .lasso: return "套索"
        }
    }

    public var iconName: String {
        switch self {
        case .readSelect: return "text.cursor"
        case .neutralPen: return "pencil.tip"
        case .highlighter: return "highlighter"
        case .eraser: return "eraser"
        case .lasso: return "lasso"
        }
    }

    public var writingToolMode: WritingToolMode? {
        switch self {
        case .readSelect: return nil
        case .neutralPen: return .neutralPen
        case .highlighter: return .highlighter
        case .eraser: return .eraser
        case .lasso: return .lasso
        }
    }
}

public enum LabPanelTab: String, CaseIterable, Identifiable {
    case b1Reading = "B1 文字与 OCR"
    case b2ContextLab = "B2 语境翻译实验室"
    case b3Canvas = "B3 自研手写画板"

    public var id: String { rawValue }
}

@MainActor
@Observable
public final class PrototypeWorkspaceModel {
    public var currentPDFURL: URL?
    public var currentDocumentTitle: String = "内置样本：单栏英文"
    public var currentDocumentFingerprint: String = ""
    public var importedPDFs: [ImportedPDFRecord] = []
    public var importErrorMessage: String?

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

    public var workspaceTool: WorkspaceTool = .neutralPen
    public var allowFingerWriting: Bool = false
    public var brushHexColor: String = "#1E293B"
    public var baseStrokeWidth: CGFloat = 2.4
    public var canvasRevisionToken: Int = 0
    private var cachedPDFDocument: PDFDocument?

    public var effectiveToolMode: WritingToolMode {
        workspaceTool.writingToolMode ?? .neutralPen
    }

    public var effectiveInputPolicy: TouchInputPolicy {
        if workspaceTool == .readSelect {
            return .passThroughToReader
        }
        return allowFingerWriting ? .pencilOrFinger : .pencilOnly
    }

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

        self.importedPDFs = LocalPDFImporter.listImportedPDFs()
        loadFixturePDF(named: "clean_single_column", title: "内置样本：单栏英文")
    }

    public func loadFixturePDF(named name: String, title: String) {
        let url = Bundle.main.url(forResource: name, withExtension: "pdf", subdirectory: "Fixtures")
            ?? Bundle.main.url(forResource: name, withExtension: "pdf")
        guard let url else { return }
        openLocalPDF(at: url, title: title)
    }

    public func importExternalPDF(from externalURL: URL) {
        do {
            let record = try LocalPDFImporter.importPDF(from: externalURL)
            importedPDFs = LocalPDFImporter.listImportedPDFs()
            openLocalPDF(
                at: record.localURL,
                title: "\(record.displayName) (\(record.pageCount) 页)",
                precomputedFingerprint: record.fingerprint
            )
            importErrorMessage = nil
        } catch {
            importErrorMessage = error.localizedDescription
        }
    }

    public func openLocalPDF(at url: URL, title: String, precomputedFingerprint: String? = nil) {
        currentPDFURL = url
        currentDocumentTitle = title
        currentDocumentFingerprint = precomputedFingerprint ?? DocumentTextExtractor.fingerprint(for: url)
        cachedPDFDocument = PDFDocument(url: url)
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
        guard let doc = cachedPDFDocument ?? currentPDFURL.flatMap({ PDFDocument(url: $0) }) else { return }
        cachedPDFDocument = doc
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

    public func handleRangeSelection(pageIndex: Int, from startPoint: PDFPagePoint, to endPoint: PDFPagePoint) {
        Task {
            if currentPageLayer?.pageIndex != pageIndex {
                await loadPageLayer(pageIndex: pageIndex)
            }
            guard let layer = currentPageLayer else { return }
            guard let selection = selectionEngine.selectRange(
                from: startPoint,
                to: endPoint,
                granularity: .customRange,
                in: layer,
                documentFingerprint: currentDocumentFingerprint
            ) else {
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
            // 被更新选区取消，静默丢弃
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

    public func undoStroke() {
        strokeEditor.undo()
        diagnostics.updateStrokeStats(strokes: strokeEditor.strokes.count, samples: strokeEditor.totalSampleCount)
        canvasRevisionToken += 1
    }

    public func redoStroke() {
        strokeEditor.redo()
        diagnostics.updateStrokeStats(strokes: strokeEditor.strokes.count, samples: strokeEditor.totalSampleCount)
        canvasRevisionToken += 1
    }

    public func clearAllStrokes() {
        strokeEditor.clearAll()
        diagnostics.updateStrokeStats(strokes: strokeEditor.strokes.count, samples: strokeEditor.totalSampleCount)
        canvasRevisionToken += 1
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

public struct PrototypeRootView: View {
    @State private var model: PrototypeWorkspaceModel
    @State private var showingImporter = false
    @State private var showingSettings = false
    @State private var showingDictionary = false
    @State private var showingLabSheet = false
    @State private var labTab: LabPanelTab = .b3Canvas

    public init() {
        self._model = State(initialValue: PrototypeWorkspaceModel())
    }

    public init(model: PrototypeWorkspaceModel) {
        self._model = State(initialValue: model)
    }

    public var body: some View {
        VStack(spacing: 0) {
            WorkspaceTopBar(
                model: model,
                onOpenImporter: { showingImporter = true },
                onOpenSettings: { showingSettings = true },
                onOpenDictionary: { showingDictionary = true },
                onOpenLab: { tab in
                    labTab = tab
                    showingLabSheet = true
                }
            )

            Divider()

            IntegratedPDFWorkspaceView(
                documentURL: model.currentPDFURL,
                documentFingerprint: model.currentDocumentFingerprint,
                editor: model.strokeEditor,
                diagnostics: model.diagnostics,
                toolMode: model.effectiveToolMode,
                inputPolicy: model.effectiveInputPolicy,
                brushHexColor: model.brushHexColor,
                baseWidth: model.baseStrokeWidth,
                granularity: model.selectionGranularity,
                activeSelection: model.activeSelection,
                savedHighlights: model.savedHighlights,
                revisionToken: model.canvasRevisionToken,
                onSelectTextAtPoint: { pageIndex, pagePoint in
                    model.handleTapSelection(pageIndex: pageIndex, pagePoint: pagePoint)
                },
                onSelectTextRange: { pageIndex, startPt, endPt in
                    model.handleRangeSelection(pageIndex: pageIndex, from: startPt, to: endPt)
                },
                onCanvasMutated: {
                    model.diagnostics.updateStrokeStats(
                        strokes: model.strokeEditor.strokes.count,
                        samples: model.strokeEditor.totalSampleCount
                    )
                }
            )
            .overlay(alignment: .bottomLeading) {
                // 左下角操作提示条，明确告知当前模式下的手指与 Pencil 行为
                if model.activeSelection == nil {
                    HStack(spacing: 8) {
                        Image(systemName: model.workspaceTool == .readSelect ? "hand.tap" : (model.allowFingerWriting ? "hand.draw" : "applepencil"))
                            .foregroundStyle(.secondary)
                        Text(currentModeHint)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding(14)
                    .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if model.activeSelection != nil {
                    FloatingTranslationCardView(
                        model: model,
                        onOpenEngineSettings: { showingSettings = true }
                    )
                    .padding(16)
                }
            }
        }
        .sheet(isPresented: $showingImporter) {
            PDFDocumentPicker(
                onPick: { pickedURL in
                    showingImporter = false
                    model.importExternalPDF(from: pickedURL)
                },
                onCancel: {
                    showingImporter = false
                }
            )
        }
        .sheet(isPresented: $showingSettings) {
            PrototypeSettingsSheet(model: model, onOpenLabB2: {
                showingSettings = false
                labTab = .b2ContextLab
                showingLabSheet = true
            })
        }
        .sheet(isPresented: $showingDictionary) {
            PersonalDictionarySheet(entries: model.translationEngine.savedEntries)
        }
        .sheet(isPresented: $showingLabSheet) {
            PrototypeLabSheet(model: model, selectedTab: $labTab, onOpenImporter: {
                showingLabSheet = false
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 250_000_000)
                    showingImporter = true
                }
            }, onOpenSettings: {
                showingLabSheet = false
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 250_000_000)
                    showingSettings = true
                }
            })
        }
        .alert("导入 PDF 失败", isPresented: Binding(
            get: { model.importErrorMessage != nil },
            set: { if !$0 { model.importErrorMessage = nil } }
        )) {
            Button("确定", role: .cancel) { model.importErrorMessage = nil }
        } message: {
            Text(model.importErrorMessage ?? "")
        }
        #if canImport(Translation)
        .attachSystemTranslation(bridge: model.systemTranslationBridge)
        #endif
    }

    private var currentModeHint: String {
        switch model.workspaceTool {
        case .readSelect:
            return "选词模式：点击单词或长按拖动选区翻译；滑动翻页"
        default:
            if model.allowFingerWriting {
                return "手指书写已开启：单指/Pencil 直接\(model.workspaceTool.title)，双指拖动翻页缩放"
            }
            return "书写就绪：Apple Pencil 直接\(model.workspaceTool.title)；单指翻页/点击文字翻译（无 Pencil 请开启上方「手指可写」）"
        }
    }
}

private struct WorkspaceTopBar: View {
    @Bindable var model: PrototypeWorkspaceModel
    let onOpenImporter: () -> Void
    let onOpenSettings: () -> Void
    let onOpenDictionary: () -> Void
    let onOpenLab: (LabPanelTab) -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            toolbarButtonsRow
            ScrollView(.horizontal, showsIndicators: false) {
                toolbarButtonsRow
            }
        }
        .background(.bar)
    }

    private var toolbarButtonsRow: some View {
        HStack(spacing: 8) {
            Button {
                onOpenImporter()
            } label: {
                Label("导入 PDF", systemImage: "doc.badge.plus")
            }
            .buttonStyle(.borderedProminent)

            Menu {
                if !model.importedPDFs.isEmpty {
                    Section("已导入文件") {
                        ForEach(model.importedPDFs) { rec in
                            Button("\(rec.displayName) (\(rec.pageCount)页)") {
                                model.openLocalPDF(
                                    at: rec.localURL,
                                    title: "\(rec.displayName) (\(rec.pageCount) 页)",
                                    precomputedFingerprint: rec.fingerprint
                                )
                            }
                        }
                    }
                }
                Section("内置测试样本") {
                    Button("单栏英文（含连字符）") {
                        model.loadFixturePDF(named: "clean_single_column", title: "内置样本：单栏英文")
                    }
                    Button("双栏学术论文") {
                        model.loadFixturePDF(named: "two_column_academic", title: "内置样本：双栏论文")
                    }
                    Button("纯扫描位图（OCR）") {
                        model.loadFixturePDF(named: "scanned_image_only", title: "内置样本：扫描 OCR")
                    }
                    Button("乱码回退样本") {
                        model.loadFixturePDF(named: "garbled_cmap", title: "内置样本：乱码回退")
                    }
                }
            } label: {
                Label(model.currentDocumentTitle, systemImage: "doc.text")
                    .lineLimit(1)
                    .frame(maxWidth: 165, alignment: .leading)
            }
            .buttonStyle(.bordered)

            Divider().frame(height: 22)

            HStack(spacing: 3) {
                ForEach(WorkspaceTool.allCases) { tool in
                    Button {
                        model.workspaceTool = tool
                    } label: {
                        Label(tool.title, systemImage: tool.iconName)
                            .labelStyle(.titleAndIcon)
                            .font(.callout)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .background(
                                model.workspaceTool == tool ? Color.accentColor.opacity(0.16) : Color.clear,
                                in: RoundedRectangle(cornerRadius: 8)
                            )
                            .contentShape(RoundedRectangle(cornerRadius: 8))
                            .foregroundStyle(model.workspaceTool == tool ? Color.accentColor : Color.primary)
                    }
                    .buttonStyle(.plain)
                }
            }

            Toggle(isOn: $model.allowFingerWriting) {
                Label("手指可写", systemImage: "hand.draw")
                    .font(.callout)
            }
            .toggleStyle(.button)
            .tint(.orange)
            .disabled(model.workspaceTool == .readSelect)
            .opacity(model.workspaceTool == .readSelect ? 0.45 : 1.0)

            Button {
                model.undoStroke()
            } label: {
                Image(systemName: "arrow.uturn.backward")
            }
            .buttonStyle(.bordered)
            .disabled(!model.strokeEditor.canUndo)

            Button {
                model.redoStroke()
            } label: {
                Image(systemName: "arrow.uturn.forward")
            }
            .buttonStyle(.bordered)
            .disabled(!model.strokeEditor.canRedo)

            Divider().frame(height: 22)

            Button {
                onOpenSettings()
            } label: {
                HStack(spacing: 5) {
                    Circle()
                        .fill(model.engineKind == .openAICompatible ? Color.blue : Color.orange)
                        .frame(width: 8, height: 8)
                    Text(model.engineKind == .openAICompatible ? "语境翻译" : "系统直译")
                        .font(.callout.weight(.medium))
                }
            }
            .buttonStyle(.bordered)

            Button {
                onOpenDictionary()
            } label: {
                Label("词典 (\(model.translationEngine.savedEntries.count))", systemImage: "book.closed")
            }
            .buttonStyle(.bordered)

            Menu {
                Button("B3 自研手写独立画板") { onOpenLab(.b3Canvas) }
                Button("B2 语境翻译对照实验台") { onOpenLab(.b2ContextLab) }
                Button("B1 PDF/OCR 文本解析透视") { onOpenLab(.b1Reading) }
                Divider()
                Button("在当前页回放 Pencil 样本") { model.replayPencilFixture() }
            } label: {
                Label("实验室", systemImage: "flask")
            }
            .buttonStyle(.bordered)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}

private struct FloatingTranslationCardView: View {
    @Bindable var model: PrototypeWorkspaceModel
    let onOpenEngineSettings: () -> Void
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
                .frame(width: 185)

                Button {
                    model.activeSelection = nil
                    model.translationResult = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
            }

            // 直观展示本次自动抽取的语境句
            if let sel = model.activeSelection, !sel.contextSentence.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    Text("自动抽取上下文（不整篇发送）")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(sel.contextSentence)
                        .font(.caption)
                        .foregroundStyle(.primary)
                        .lineLimit(3)
                        .padding(7)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                }
            }

            if model.isTranslating {
                ProgressView("正在翻译...")
            } else if let err = model.translationErrorMessage {
                Text(err)
                    .font(.callout)
                    .foregroundStyle(.red)
                HStack {
                    Button("重试") {
                        Task { await model.translateCurrentSelection() }
                    }
                    .buttonStyle(.bordered)
                    Button("切换/配置引擎") {
                        onOpenEngineSettings()
                    }
                    .buttonStyle(.borderedProminent)
                }
            } else if let res = model.translationResult {
                HStack {
                    Text(res.mode.badgeTitle)
                        .font(.caption2.weight(.medium))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(
                            res.mode == .contextAware ? Color.blue.opacity(0.15) : Color.orange.opacity(0.18),
                            in: Capsule()
                        )
                    Spacer()
                    if res.mode == .basicDirect {
                        Button("开启语境翻译 →") {
                            onOpenEngineSettings()
                        }
                        .font(.caption.weight(.medium))
                    }
                }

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
        .frame(maxWidth: 440)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        .shadow(radius: 8)
    }
}

struct PrototypeLabSheet: View {
    @Bindable var model: PrototypeWorkspaceModel
    @Binding var selectedTab: LabPanelTab
    let onOpenImporter: () -> Void
    let onOpenSettings: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                DiagnosticsOverlayView(diagnostics: model.diagnostics)
                    .padding(.top, 8)

                Picker("实验室面板", selection: $selectedTab) {
                    ForEach(LabPanelTab.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .padding()

                Divider()

                switch selectedTab {
                case .b1Reading:
                    B1VerificationView(model: model, onOpenImporter: onOpenImporter)
                case .b2ContextLab:
                    B2VerificationView(model: model, onOpenSettings: onOpenSettings)
                case .b3Canvas:
                    B3VerificationView(model: model)
                }
            }
            .navigationTitle("阶段 a 核心原型实验室")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }
}

private struct B1VerificationView: View {
    @Bindable var model: PrototypeWorkspaceModel
    let onOpenImporter: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    Button("导入 PDF...") { onOpenImporter() }
                        .buttonStyle(.borderedProminent)
                    Button("单栏样本") { model.loadFixturePDF(named: "clean_single_column", title: "内置样本：单栏英文") }
                    Button("双栏样本") { model.loadFixturePDF(named: "two_column_academic", title: "内置样本：双栏论文") }
                    Button("扫描 OCR 样本") { model.loadFixturePDF(named: "scanned_image_only", title: "内置样本：扫描 OCR") }
                    Button("乱码回退样本") { model.loadFixturePDF(named: "garbled_cmap", title: "内置样本：乱码回退") }
                }
                .buttonStyle(.bordered)
            }

            if let layer = model.currentPageLayer {
                Text("当前文档：\(model.currentDocumentTitle) · 第 \(layer.pageIndex + 1) 页 · 来源：\(layer.sourceKind.rawValue) · 词元数：\(layer.originalRuns.count)")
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
    let onOpenSettings: () -> Void
    @State private var customWord: String = "bank"
    @State private var customContext: String = "The engineer walked along the river bank before dusk."
    @State private var mockDemoExplanation: String = ""

    var body: some View {
        Form {
            Section("一、多义词场景快捷填充（验证上下文消歧）") {
                HStack {
                    Button("bank · 河岸") {
                        customWord = "bank"
                        customContext = "The engineer walked along the river bank before dusk."
                    }
                    Button("bank · 银行") {
                        customWord = "bank"
                        customContext = "The central bank adjusted interest rates to stabilize inflation."
                    }
                    Button("spring · 弹簧") {
                        customWord = "spring"
                        customContext = "A helical spring stores mechanical energy when compressed."
                    }
                }
                .buttonStyle(.bordered)
            }

            Section("二、请求参数预览（Target 与 Context 严格分离）") {
                TextField("目标词/短语 (TARGET)", text: $customWord)
                TextField("所在语境句 (CONTEXT)", text: $customContext, axis: .vertical)
                Picker("当前默认引擎", selection: $model.engineKind) {
                    ForEach(TranslationEngineKind.allCases) { kind in
                        Text(kind.displayName).tag(kind)
                    }
                }
                HStack {
                    Button("使用当前引擎翻译") {
                        mockDemoExplanation = ""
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
                    .buttonStyle(.borderedProminent)

                    Button("离线结构演示 (Mock)") {
                        mockDemoExplanation = buildMockContextDemo(target: customWord, context: customContext)
                    }
                    .buttonStyle(.bordered)

                    Button("配置 API Key") {
                        onOpenSettings()
                    }
                    .buttonStyle(.bordered)
                }
            }

            if !mockDemoExplanation.isEmpty {
                Section("离线结构演示（Mock，非真实模型调用）") {
                    Text(mockDemoExplanation)
                        .font(.caption.monospaced())
                }
            }

            if let res = model.translationResult {
                Section("真实引擎输出结果（\(res.mode.badgeTitle)）") {
                    Text("主译义：\(res.primaryTranslation)")
                    if let note = res.senseNote { Text("说明：\(note)") }
                    Text("发送上下文：\(res.contextText.isEmpty ? "（未注入上下文）" : res.contextText)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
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

    private func buildMockContextDemo(target: String, context: String) -> String {
        let lower = context.lowercased()
        let inferred: String
        if target.lowercased() == "bank" && lower.contains("river") {
            inferred = "河岸；堤岸（依据 river 语境消歧）"
        } else if target.lowercased() == "bank" && (lower.contains("central") || lower.contains("rate")) {
            inferred = "银行（依据 central / interest rates 语境消歧）"
        } else if target.lowercased() == "spring" && (lower.contains("coil") || lower.contains("helical") || lower.contains("energy")) {
            inferred = "弹簧（依据 helical / mechanical energy 语境消歧）"
        } else {
            inferred = "示例：将仅输出目标词「\(target)」在该句中的释义，不整句翻译"
        }
        return """
        [Mock 演示] 发送至语境翻译引擎的结构化载荷：
        TARGET: \(target)
        CONTEXT: \(context)
        预期语境译义: \(inferred)
        （请点击「配置 API Key」以测试真实模型返回。）
        """
    }
}

private struct B3VerificationView: View {
    @Bindable var model: PrototypeWorkspaceModel
    @State private var standalonePolicy: TouchInputPolicy = .pencilOrFinger
    @State private var standaloneTool: WritingToolMode = .neutralPen
    @State private var localRevision: Int = 0

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    Picker("工具", selection: $standaloneTool) {
                        ForEach(WritingToolMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 320)

                    Picker("输入", selection: $standalonePolicy) {
                        Text("Pencil + 手指").tag(TouchInputPolicy.pencilOrFinger)
                        Text("仅 Pencil").tag(TouchInputPolicy.pencilOnly)
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 200)

                    Button("撤销") {
                        model.undoStroke()
                        localRevision += 1
                    }
                    .disabled(!model.strokeEditor.canUndo)

                    Button("重做") {
                        model.redoStroke()
                        localRevision += 1
                    }
                    .disabled(!model.strokeEditor.canRedo)

                    Button("回放触点样本") {
                        model.replayPencilFixture()
                        localRevision += 1
                    }

                    Button("清空") {
                        model.clearAllStrokes()
                        localRevision += 1
                    }
                }
                .padding(10)
            }

            StandalonePencilCanvasWrapper(
                editor: model.strokeEditor,
                diagnostics: model.diagnostics,
                toolMode: standaloneTool,
                inputPolicy: standalonePolicy,
                brushHexColor: model.brushHexColor,
                baseStrokeWidth: model.baseStrokeWidth,
                revisionToken: localRevision + model.canvasRevisionToken,
                onCanvasMutated: {
                    model.diagnostics.updateStrokeStats(
                        strokes: model.strokeEditor.strokes.count,
                        samples: model.strokeEditor.totalSampleCount
                    )
                }
            )
            .background(Color.white)
            .border(Color.secondary.opacity(0.25))
            .padding()
        }
    }
}

private struct StandalonePencilCanvasWrapper: UIViewRepresentable {
    let editor: StrokeEditor
    let diagnostics: DiagnosticsTracker
    let toolMode: WritingToolMode
    let inputPolicy: TouchInputPolicy
    let brushHexColor: String
    let baseStrokeWidth: CGFloat
    let revisionToken: Int
    let onCanvasMutated: @MainActor () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> PencilCanvasView {
        let view = PencilCanvasView(pageIndex: 0, pageMediaBounds: CGRect(x: 0, y: 0, width: 612, height: 792), editor: editor)
        view.diagnostics = diagnostics
        view.toolMode = toolMode
        view.inputPolicy = inputPolicy
        view.brushHexColor = brushHexColor
        view.baseStrokeWidth = baseStrokeWidth
        view.onCanvasMutated = onCanvasMutated
        context.coordinator.record(tool: toolMode, policy: inputPolicy, color: brushHexColor, width: baseStrokeWidth, revision: revisionToken)
        view.syncFromEditor(forceInvalidate: false)
        return view
    }

    func updateUIView(_ uiView: PencilCanvasView, context: Context) {
        let coord = context.coordinator
        uiView.onCanvasMutated = onCanvasMutated
        if coord.lastTool != toolMode {
            uiView.toolMode = toolMode
        }
        if coord.lastPolicy != inputPolicy {
            uiView.inputPolicy = inputPolicy
        }
        if coord.lastColor != brushHexColor {
            uiView.brushHexColor = brushHexColor
        }
        if coord.lastWidth != baseStrokeWidth {
            uiView.baseStrokeWidth = baseStrokeWidth
        }
        if coord.lastRevision != revisionToken {
            uiView.syncFromEditor(forceInvalidate: true)
        }
        coord.record(tool: toolMode, policy: inputPolicy, color: brushHexColor, width: baseStrokeWidth, revision: revisionToken)
    }

    @MainActor
    final class Coordinator {
        var lastTool: WritingToolMode?
        var lastPolicy: TouchInputPolicy?
        var lastColor: String?
        var lastWidth: CGFloat?
        var lastRevision: Int = -1

        func record(tool: WritingToolMode, policy: TouchInputPolicy, color: String, width: CGFloat, revision: Int) {
            lastTool = tool
            lastPolicy = policy
            lastColor = color
            lastWidth = width
            lastRevision = revision
        }
    }
}

private struct PrototypeSettingsSheet: View {
    @Bindable var model: PrototypeWorkspaceModel
    let onOpenLabB2: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var apiKeyInput: String = KeychainStore.readSecret(account: ContextTranslationEngine.apiKeyAccount) ?? ""
    @State private var testStatus: String = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("预设服务商（快速填充）") {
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
                }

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

                    Button("保存 API Key 并启用语境翻译") {
                        KeychainStore.saveSecret(apiKeyInput, account: ContextTranslationEngine.apiKeyAccount)
                        if !apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            model.engineKind = .openAICompatible
                            testStatus = "已保存至 Keychain，并已切换默认引擎为「语境翻译」。"
                        } else {
                            testStatus = "API Key 为空，仍保持当前引擎设置。"
                        }
                    }

                    Button("测试连接（验证语境消歧）") {
                        Task {
                            do {
                                let reply = try await OpenAICompatibleClient().testConnection(config: model.openAIConfig, apiKey: apiKeyInput)
                                testStatus = "连接成功：\(reply)"
                            } catch {
                                testStatus = "连接失败：\(error.localizedDescription)"
                            }
                        }
                    }

                    Button("前往 B2 语境对比实验台") {
                        onOpenLabB2()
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
            .navigationTitle("翻译引擎与语境设置")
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
