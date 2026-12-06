import SwiftUI
import UIKit

// MARK: - 开发者工程诊断实验室（默认折叠收纳在设置页末端）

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

                Picker("诊断面板", selection: $selectedTab) {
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
            .navigationTitle("开发者工程诊断台")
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
                    Button("导入 PDF/EPUB...") { onOpenImporter() }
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
                ContentUnavailableView("正在解析当前页...", systemImage: "doc.text.magnifyingglass")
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
                    Text("耗时：\(String(format: "%.2f ms", res.elapsedMs)) · 缓存命中：\(res.fromCache ? "是" : "否")")
                }
            }
        }
    }

    private func buildMockContextDemo(target: String, context: String) -> String {
        "TARGET: \(target)\nCONTEXT: \(context)"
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
                    .frame(maxWidth: 420)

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
                    model.onCanvasStrokeMutated()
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
        if coord.lastTool != toolMode { uiView.toolMode = toolMode }
        if coord.lastPolicy != inputPolicy { uiView.inputPolicy = inputPolicy }
        if coord.lastColor != brushHexColor { uiView.brushHexColor = brushHexColor }
        if coord.lastWidth != baseStrokeWidth { uiView.baseStrokeWidth = baseStrokeWidth }
        if coord.lastRevision != revisionToken { uiView.syncFromEditor(forceInvalidate: true) }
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
