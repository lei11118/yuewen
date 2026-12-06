import PDFKit
import SwiftUI
import UIKit
import UniformTypeIdentifiers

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

private struct WorkspaceShareURL: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

public struct PrototypeRootView: View {
    @State private var model: PrototypeWorkspaceModel
    @State private var showingLibrary = false
    @State private var showingImporter = false
    @State private var showingSettings = false
    @State private var showingDictionary = false
    @State private var showingLabSheet = false
    @State private var showingOCRCorrection = false
    @State private var showingPageJumper = false
    @State private var labTab: LabPanelTab = .b3Canvas
    @State private var pendingShareItem: WorkspaceShareURL?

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
                onOpenLibrary: { showingLibrary = true },
                onOpenImporter: { showingImporter = true },
                onOpenSettings: { showingSettings = true },
                onOpenDictionary: { showingDictionary = true },
                onOpenLab: { tab in
                    labTab = tab
                    showingLabSheet = true
                },
                onExportMergedPDF: {
                    if let url = model.exportMergedAnnotatedPDF(), model.defaultExportFolderName == nil {
                        pendingShareItem = WorkspaceShareURL(url: url)
                    }
                },
                onExportAnnotationsJSON: {
                    if let url = model.exportStandaloneAnnotationsJSON(), model.defaultExportFolderName == nil {
                        pendingShareItem = WorkspaceShareURL(url: url)
                    }
                },
                onOpenPageJumper: { showingPageJumper = true }
            )

            Divider()

            WorkspaceCanvasStageView(
                pdfConfig: IntegratedPDFWorkspaceView(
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
                    restorePageIndex: model.restorePageIndex,
                    restoreZoomScale: model.restoreZoomScale,
                    jumpToPageToken: model.jumpToPageToken,
                    requestedPageIndex: model.requestedPageIndex,
                    onSelectTextAtPoint: { pageIndex, pagePoint in
                        model.handleTapSelection(pageIndex: pageIndex, pagePoint: pagePoint)
                    },
                    onSelectTextRange: { pageIndex, startPt, endPt in
                        model.handleRangeSelection(pageIndex: pageIndex, from: startPt, to: endPt)
                    },
                    onCanvasMutated: {
                        model.onCanvasStrokeMutated()
                    },
                    onReadingStateChanged: { pageIdx, zoom in
                        model.updateReadingPosition(pageIndex: pageIdx, zoomScale: zoom)
                    }
                ),
                arcController: model.arcController,
                gesturePreferences: model.gesturePreferences,
                onSelectArcSlot: { slot in
                    model.handleArcSlotSelection(slot)
                },
                onExecutePencilShortcut: { action, loc, bounds in
                    model.executePencilShortcut(action, at: loc, containerBounds: bounds)
                },
                onTwoFingerUndo: {
                    model.undoStroke()
                },
                onThreeFingerRedo: {
                    model.redoStroke()
                }
            )
            .overlay(alignment: .topCenter) {
                if model.workspaceTool == .neutralPen || model.workspaceTool == .highlighter {
                    InkPropertiesSubPill(model: model)
                        .padding(.top, 10)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .overlay(alignment: .bottomLeading) {
                if model.activeSelection == nil {
                    ReadingStatusHintPill(
                        model: model,
                        hintText: currentModeHint,
                        onOpenPageJumper: { showingPageJumper = true }
                    )
                    .padding(14)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if model.activeSelection != nil {
                    FloatingTranslationCardView(
                        model: model,
                        onOpenEngineSettings: { showingSettings = true },
                        onOpenOCRCorrection: { showingOCRCorrection = true }
                    )
                    .padding(16)
                }
            }
        }
        .sheet(isPresented: $showingLibrary) {
            LibrarySheetView(model: model, onOpenImporter: { showingImporter = true })
        }
        .sheet(isPresented: $showingImporter) {
            PDFDocumentPicker(
                onPick: { pickedURL in
                    showingImporter = false
                    model.importExternalPDF(from: pickedURL)
                },
                onCancel: { showingImporter = false }
            )
        }
        .sheet(isPresented: $showingSettings) {
            BackupAndSettingsSheet(model: model, onOpenLabB2: {
                showingSettings = false
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 250_000_000)
                    labTab = .b2ContextLab
                    showingLabSheet = true
                }
            })
        }
        .sheet(isPresented: $showingDictionary) {
            PersonalDictionarySheet(model: model)
        }
        .sheet(isPresented: $showingOCRCorrection) {
            OCRCorrectionSheet(model: model)
        }
        .sheet(isPresented: $showingPageJumper) {
            PageJumpAndBookmarksSheet(model: model)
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
        .sheet(item: $pendingShareItem) { item in
            ShareActivitySheet(urls: [item.url])
        }
        .alert("操作提示", isPresented: Binding(
            get: { model.importErrorMessage != nil },
            set: { if !$0 { model.importErrorMessage = nil } }
        )) {
            Button("确定", role: .cancel) { model.importErrorMessage = nil }
        } message: {
            Text(model.importErrorMessage ?? "")
        }
        .alert("备份恢复完成 · 请重新核对安全凭据", isPresented: Binding(
            get: { model.restoreReportNeedingCredentialAlert != nil },
            set: { if !$0 { model.restoreReportNeedingCredentialAlert = nil } }
        )) {
            Button("前往核对 API Key") {
                model.restoreReportNeedingCredentialAlert = nil
                showingSettings = true
            }
            Button("稍后处理", role: .cancel) {
                model.restoreReportNeedingCredentialAlert = nil
            }
        } message: {
            if let report = model.restoreReportNeedingCredentialAlert {
                Text("已恢复 \(report.restoredAssetCount) 份资料、\(report.restoredStrokeCount) 条笔迹、\(report.restoredHighlightCount) 条高亮与 \(report.restoredDictionaryCount) 条个人词典。按安全规范，备份不包含 API Key，请前往设置重新核对录入。")
            }
        }
        .onOpenURL { incomingURL in
            let ext = incomingURL.pathExtension.lowercased()
            if ext == "pdf" {
                model.importExternalPDF(from: incomingURL)
            } else if ext == "zip" {
                Task { await model.restoreFullBackup(from: incomingURL) }
            }
        }
        #if canImport(Translation)
        .attachSystemTranslation(bridge: model.systemTranslationBridge)
        #endif
    }

    private var currentModeHint: String {
        switch model.workspaceTool {
        case .readSelect:
            return "选词模式：点按单词或长按拖选翻译 · 单指滚动"
        default:
            if model.allowFingerWriting {
                return "手指书写已开启：单指/Pencil 直接\(model.workspaceTool.title) · 双指翻页 · 轻捏Pencil唤出弧盘"
            }
            return "书写就绪：Pencil 直接\(model.workspaceTool.title) · 轻捏Pencil唤起弧盘(悬浮边缘伸长) · 单指翻页/选词"
        }
    }
}

private struct WorkspaceTopBar: View {
    @Bindable var model: PrototypeWorkspaceModel
    let onOpenLibrary: () -> Void
    let onOpenImporter: () -> Void
    let onOpenSettings: () -> Void
    let onOpenDictionary: () -> Void
    let onOpenLab: (LabPanelTab) -> Void
    let onExportMergedPDF: () -> Void
    let onExportAnnotationsJSON: () -> Void
    let onOpenPageJumper: () -> Void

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
                onOpenLibrary()
            } label: {
                Label("资料库", systemImage: "books.vertical")
            }
            .buttonStyle(.bordered)

            Button {
                onOpenPageJumper()
            } label: {
                HStack(spacing: 4) {
                    Text(model.currentDocumentTitle)
                        .lineLimit(1)
                    Text("\(model.activePageIndex + 1)/\(model.currentDocumentPageCount)")
                        .font(.caption.monospacedDigit())
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Color.secondary.opacity(0.14), in: Capsule())
                }
                .frame(maxWidth: 200, alignment: .leading)
            }
            .buttonStyle(.plain)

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

            Button {
                let bounds = model.arcController.containerBounds
                model.arcController.toggle(at: CGPoint(x: bounds.midX, y: bounds.midY), within: bounds)
            } label: {
                Label("弧盘", systemImage: "circle.dashed")
            }
            .buttonStyle(.bordered)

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
                Label("词典(\(model.translationEngine.savedEntries.count))", systemImage: "book.closed")
            }
            .buttonStyle(.bordered)

            Menu {
                Button("导入 PDF...", systemImage: "doc.badge.plus") { onOpenImporter() }
                Button("跳转页码与书签", systemImage: "bookmark") { onOpenPageJumper() }
                Divider()
                Button("导出合并批注 PDF", systemImage: "doc.richtext") { onExportMergedPDF() }
                Button("独立导出批注 JSON", systemImage: "curlybraces") { onExportAnnotationsJSON() }
                Button("备份、手势与引擎设置...", systemImage: "gearshape") { onOpenSettings() }
                Divider()
                Menu("技术实验室 (B1/B2/B3)") {
                    Button("B3 自研手写独立画板") { onOpenLab(.b3Canvas) }
                    Button("B2 语境翻译对照实验台") { onOpenLab(.b2ContextLab) }
                    Button("B1 PDF/OCR 文本解析透视") { onOpenLab(.b1Reading) }
                    Button("当前页回放 Pencil 样本") { model.replayPencilFixture() }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .buttonStyle(.bordered)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}

private struct InkPropertiesSubPill: View {
    @Bindable var model: PrototypeWorkspaceModel

    var body: some View {
        HStack(spacing: 10) {
            if model.workspaceTool == .neutralPen {
                HStack(spacing: 6) {
                    ForEach(PrototypeWorkspaceModel.availableInkColors, id: \.hex) { item in
                        let c = StrokeGeometryBuilder.simdColor(hex: item.hex, alpha: 1.0)
                        let selected = model.brushHexColor.caseInsensitiveCompare(item.hex) == .orderedSame
                        Button {
                            model.brushHexColor = item.hex
                        } label: {
                            Circle()
                                .fill(Color(red: Double(c.x), green: Double(c.y), blue: Double(c.z)))
                                .frame(width: 18, height: 18)
                                .overlay(
                                    Circle()
                                        .strokeBorder(Color.accentColor, lineWidth: selected ? 2.5 : 0)
                                        .padding(-3)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }

                Divider().frame(height: 16)
            }

            HStack(spacing: 6) {
                ForEach(PrototypeWorkspaceModel.availableStrokeWeights, id: \.name) { item in
                    let isSelected = abs(model.baseStrokeWidth - item.width) < 0.1
                    Button(item.name) {
                        model.baseStrokeWidth = item.width
                    }
                    .font(.caption.weight(isSelected ? .semibold : .regular))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(isSelected ? Color.accentColor.opacity(0.18) : Color.clear, in: Capsule())
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.35), lineWidth: 0.6))
        .shadow(color: Color.black.opacity(0.08), radius: 8, y: 3)
    }
}

private struct ReadingStatusHintPill: View {
    @Bindable var model: PrototypeWorkspaceModel
    let hintText: String
    let onOpenPageJumper: () -> Void

    var body: some View {
        let bookmarked = model.currentBookmarks.contains(model.activePageIndex)
        HStack(spacing: 8) {
            Button {
                model.toggleCurrentPageBookmark()
            } label: {
                Image(systemName: bookmarked ? "bookmark.fill" : "bookmark")
                    .foregroundStyle(bookmarked ? Color.orange : Color.secondary)
            }
            .buttonStyle(.plain)

            Button {
                onOpenPageJumper()
            } label: {
                Text("P\(model.activePageIndex + 1)/\(model.currentDocumentPageCount)")
                    .font(.caption.monospacedDigit().weight(.medium))
            }
            .buttonStyle(.plain)

            Text("·").foregroundStyle(.tertiary)

            Text(hintText)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.secondary.opacity(0.18), lineWidth: 0.5))
    }
}

private struct FloatingTranslationCardView: View {
    @Bindable var model: PrototypeWorkspaceModel
    let onOpenEngineSettings: () -> Void
    let onOpenOCRCorrection: () -> Void
    @State private var showExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 8) {
                Text(model.activeSelection?.selectedNormalizedText ?? "")
                    .font(.headline)
                    .lineLimit(2)

                Button {
                    if let txt = model.activeSelection?.selectedNormalizedText {
                        model.speakSelectionText(txt)
                    }
                } label: {
                    Image(systemName: "speaker.wave.2.circle.fill")
                        .font(.title3)
                        .foregroundStyle(Color.accentColor)
                }
                .buttonStyle(.plain)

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
                .frame(width: 180)

                Button {
                    model.activeSelection = nil
                    model.translationResult = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
            }

            if let sel = model.activeSelection {
                let effectiveContext = model.ocrCorrectionsByPage[sel.pageIndex]?.correctedText ?? sel.contextSentence
                if !effectiveContext.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text("自动抽取上下文（不整篇发送）")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Spacer()
                            if sel.sourceKind == .visionOCR || model.ocrCorrectionsByPage[sel.pageIndex] != nil {
                                Button("校正 OCR") {
                                    onOpenOCRCorrection()
                                }
                                .font(.caption2.weight(.medium))
                            }
                        }
                        Text(effectiveContext)
                            .font(.caption)
                            .foregroundStyle(.primary)
                            .lineLimit(3)
                            .padding(7)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                    }
                }
            }

            if model.isTranslating {
                ProgressView("正在结合上下文翻译...")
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

            HStack(spacing: 8) {
                Button("高亮") {
                    model.addHighlightFromCurrentSelection()
                }
                .buttonStyle(.bordered)

                Button("存词典") {
                    model.saveCurrentTranslationToDictionary()
                }
                .buttonStyle(.borderedProminent)
                .disabled(model.translationResult == nil)

                Spacer()

                Picker("源", selection: $model.sourceLanguageOverride) {
                    Text("自动").tag("auto")
                    Text("英").tag("en")
                    Text("中").tag("zh-Hans")
                    Text("日").tag("ja")
                }
                .onChange(of: model.sourceLanguageOverride) { _, _ in
                    model.persistPreferences()
                    Task { await model.translateCurrentSelection() }
                }

                Text("→").font(.caption).foregroundStyle(.secondary)

                Picker("目标", selection: $model.targetLanguage) {
                    Text("中").tag("zh-Hans")
                    Text("英").tag("en")
                    Text("日").tag("ja")
                }
                .onChange(of: model.targetLanguage) { _, _ in
                    model.persistPreferences()
                    Task { await model.translateCurrentSelection() }
                }

                Button(showExpanded ? "收起" : "详情") {
                    showExpanded.toggle()
                }
                .font(.caption)
            }
        }
        .padding(14)
        .frame(maxWidth: 460)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        .shadow(color: Color.black.opacity(0.16), radius: 14, y: 5)
    }
}

private struct OCRCorrectionSheet: View {
    @Bindable var model: PrototypeWorkspaceModel
    @Environment(\.dismiss) private var dismiss
    @State private var editedText: String = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("第 \(model.activePageIndex + 1) 页 OCR 手工纠错（第 10.3 节）") {
                    Text("仅作用于当前文档当前页，用于修正 OCR 误识字词；不会建立跨文档自动替换规则库。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextEditor(text: $editedText)
                        .frame(minHeight: 220)
                }
            }
            .navigationTitle("当前页识别文字纠正")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存纠正") {
                        model.saveManualOCRCorrection(text: editedText, forPageIndex: model.activePageIndex)
                        dismiss()
                    }
                }
            }
            .onAppear {
                editedText = model.ocrCorrectionsByPage[model.activePageIndex]?.correctedText
                    ?? model.currentPageLayer?.readingText
                    ?? ""
            }
        }
    }
}

private struct PageJumpAndBookmarksSheet: View {
    @Bindable var model: PrototypeWorkspaceModel
    @Environment(\.dismiss) private var dismiss
    @State private var targetPageInput: Int = 1

    var body: some View {
        NavigationStack {
            Form {
                Section("跳转页面（共 \(model.currentDocumentPageCount) 页）") {
                    Stepper("第 \(targetPageInput) 页", value: $targetPageInput, in: 1...max(1, model.currentDocumentPageCount))
                    Button("立即跳转") {
                        model.jumpToPage(targetPageInput - 1)
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                }

                Section("当前文档书签（\(model.currentBookmarks.count)）") {
                    if model.currentBookmarks.isEmpty {
                        Text("暂无书签，可在阅读左下角点击书签图标添加。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(model.currentBookmarks.sorted(), id: \.self) { pageIdx in
                            Button("第 \(pageIdx + 1) 页") {
                                model.jumpToPage(pageIdx)
                                dismiss()
                            }
                        }
                    }
                }
            }
            .navigationTitle("页码导航与书签")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("关闭") { dismiss() }
                }
            }
            .onAppear {
                targetPageInput = model.activePageIndex + 1
            }
        }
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
            .navigationTitle("阶段 a/V0.1 核心实验室")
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
