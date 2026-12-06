import PDFKit
import SwiftUI
import UIKit
import UniformTypeIdentifiers

public enum WorkspaceTool: String, CaseIterable, Identifiable, Sendable {
    case readSelect = "readSelect"
    case neutralPen = "neutralPen"
    case fountainPen = "fountainPen"
    case graphitePencil = "graphitePencil"
    case highlighter = "highlighter"
    case eraser = "eraser"
    case lasso = "lasso"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .readSelect: return "选词"
        case .neutralPen: return "中性笔"
        case .fountainPen: return "钢笔"
        case .graphitePencil: return "铅笔"
        case .highlighter: return "荧光笔"
        case .eraser: return "橡皮"
        case .lasso: return "套索"
        }
    }

    public var iconName: String {
        switch self {
        case .readSelect: return "text.cursor"
        case .neutralPen: return "pencil.line"
        case .fountainPen: return "paintbrush.pointed"
        case .graphitePencil: return "pencil"
        case .highlighter: return "highlighter"
        case .eraser: return "eraser"
        case .lasso: return "lasso"
        }
    }

    public var writingToolMode: WritingToolMode? {
        switch self {
        case .readSelect: return nil
        case .neutralPen: return .neutralPen
        case .fountainPen: return .fountainPen
        case .graphitePencil: return .graphitePencil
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

/// 跃文（Folio Atelier · 金石手稿）全景协同主工作台：
/// - 摒弃常驻左导航条占用幅宽，以顶部 52pt 出版级刊头解放全部纸面宽度；
/// - 屏幕内一切浮窗（语境翻译、导航缩放目录、词典、全域检索、设置）均基于可自由拖动与拉伸缩放的统一窗口容器；
/// - 跨 PDF / EPUB / 笔记 / 记忆卡全文本均支持自由划选拖拽与快捷译注收藏闭环。
public struct PrototypeRootView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @State private var model: PrototypeWorkspaceModel
    @State private var showingImporter = false
    @State private var showingSettings = false
    @State private var showingDictionary = false
    @State private var showingSearchSpotlight = false
    @State private var showingLabSheet = false
    @State private var showingPagePopover = false
    @State private var labTab: LabPanelTab = .b3Canvas
    @State private var inspectorTab: ReaderInspectorTab = .translateAndDict
    @State private var pendingShareItem: WorkspaceShareURL?

    public init() {
        self._model = State(initialValue: PrototypeWorkspaceModel())
    }

    public init(model: PrototypeWorkspaceModel) {
        self._model = State(initialValue: model)
    }

    private var useCompactLayout: Bool {
        horizontalSizeClass == .compact
    }

    public var body: some View {
        ZStack {
            VStack(spacing: 0) {
                if !useCompactLayout && !model.isZenImmersionMode {
                    YuewenTopMasthead(
                        model: model,
                        showingPagePopover: $showingPagePopover,
                        onOpenImporter: { showingImporter = true },
                        onOpenDictionary: { showingDictionary = true },
                        onOpenOCRInDrawer: {
                            inspectorTab = .ocrReview
                            withAnimation(.easeInOut(duration: 0.2)) {
                                model.showingInspectorDrawer = true
                            }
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
                        onOpenSearch: { showingSearchSpotlight = true },
                        onOpenSettings: { showingSettings = true }
                    )
                }

                workspaceStage
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                if useCompactLayout && !model.isZenImmersionMode {
                    Divider().overlay(YuewenTheme.Colors.hairlineBorder)
                    YuewenCompactTabBar(
                        model: model,
                        onOpenSearch: { showingSearchSpotlight = true },
                        onOpenSettings: { showingSettings = true }
                    )
                }
            }

            // 1. 可自由移动与缩放的页码 · 视图比例 · 目录 · 书签导航浮窗（透传底层阅读交互）
            if showingPagePopover {
                FloatingResizableWindow(
                    windowID: "navigator",
                    title: "页码 · 缩放 · 目录",
                    minSize: CGSize(width: 280, height: 240),
                    defaultSize: CGSize(width: 340, height: 340),
                    initialNormalizedOrigin: CGPoint(x: 0.72, y: 0.28),
                    allowsBackgroundInteraction: true,
                    onClose: { showingPagePopover = false }
                ) {
                    NavigatorWindowContentView(
                        model: model,
                        onClose: { showingPagePopover = false }
                    )
                }
                .zIndex(20)
            }

            // 2. 可随时呼出、全屏自由移动与拉伸尺寸的悬浮语境翻译窗（不遮挡阅读滚屏）
            if model.isFloatingTranslatorOpen {
                FloatingResizableWindow(
                    windowID: "translation",
                    title: "语境译注 · 旁注词笺",
                    subtitle: model.activeSelection.map { "第 \($0.pageIndex + 1) 页" },
                    minSize: CGSize(width: 300, height: 220),
                    defaultSize: CGSize(width: 400, height: 380),
                    initialNormalizedOrigin: CGPoint(x: 0.76, y: 0.68),
                    allowsBackgroundInteraction: true,
                    closeIdentifier: "translation.dismiss",
                    onClose: { model.dismissActiveTranslation() }
                ) {
                    FloatingTranslationCardView(
                        model: model,
                        embeddedInDrawer: false,
                        onOpenEngineSettings: { showingSettings = true },
                        onOpenOCRInDrawer: {
                            inspectorTab = .ocrReview
                            model.showingInspectorDrawer = true
                        }
                    )
                }
                .zIndex(25)
            }

            // 3. 可自由移动与拉伸大小的个人词典浮窗
            if showingDictionary {
                FloatingResizableWindow(
                    windowID: "dictionary",
                    title: "个人词典（\(model.translationEngine.savedEntries.count)）",
                    minSize: CGSize(width: 340, height: 280),
                    defaultSize: CGSize(width: 480, height: 480),
                    initialNormalizedOrigin: CGPoint(x: 0.28, y: 0.52),
                    allowsBackgroundInteraction: true,
                    onClose: { showingDictionary = false }
                ) {
                    PersonalDictionarySheet(model: model)
                }
                .zIndex(30)
            }

            // 4. 可自由移动与拉伸大小的全域检索浮窗
            if showingSearchSpotlight {
                FloatingResizableWindow(
                    windowID: "search",
                    title: "全域检阅",
                    minSize: CGSize(width: 380, height: 320),
                    defaultSize: CGSize(width: 620, height: 500),
                    allowsBackgroundInteraction: false,
                    onClose: { showingSearchSpotlight = false }
                ) {
                    GlobalSearchSheet(model: model, onClose: { showingSearchSpotlight = false })
                }
                .zIndex(40)
            }

            // 5. 可自由移动与拉伸大小的偏好设置与数据安全窗
            if showingSettings {
                FloatingResizableWindow(
                    windowID: "settings",
                    title: "系统偏好与数据安全",
                    minSize: CGSize(width: 420, height: 360),
                    defaultSize: CGSize(width: 620, height: 560),
                    allowsBackgroundInteraction: false,
                    onClose: { showingSettings = false }
                ) {
                    BackupAndSettingsSheet(
                        model: model,
                        onOpenLabB2: {
                            showingSettings = false
                            Task { @MainActor in
                                try? await Task.sleep(nanoseconds: 160_000_000)
                                labTab = .b3Canvas
                                showingLabSheet = true
                            }
                        },
                        onClose: { showingSettings = false }
                    )
                }
                .zIndex(45)
            }

            // 6. 可自由移动与拉伸大小的内核实验台窗
            if showingLabSheet {
                FloatingResizableWindow(
                    windowID: "lab",
                    title: "B1/B2/B3 内核工程验证台",
                    minSize: CGSize(width: 440, height: 360),
                    defaultSize: CGSize(width: 680, height: 560),
                    allowsBackgroundInteraction: false,
                    onClose: { showingLabSheet = false }
                ) {
                    PrototypeLabSheet(
                        model: model,
                        selectedTab: $labTab,
                        onOpenImporter: {
                            showingLabSheet = false
                            Task { @MainActor in
                                try? await Task.sleep(nanoseconds: 160_000_000)
                                showingImporter = true
                            }
                        },
                        onOpenSettings: {
                            showingLabSheet = false
                            Task { @MainActor in
                                try? await Task.sleep(nanoseconds: 160_000_000)
                                showingSettings = true
                            }
                        }
                    )
                }
                .zIndex(50)
            }
        }
        .background(YuewenTheme.Colors.deskBackground)
        .sheet(isPresented: $showingImporter) {
            SystemDocumentPicker(
                mode: .documentImport,
                onPick: { pickedURL in
                    showingImporter = false
                    model.importExternalDocument(from: pickedURL)
                },
                onCancel: { showingImporter = false }
            )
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
        .alert("恢复完成 · 请核对凭证", isPresented: Binding(
            get: { model.restoreReportNeedingCredentialAlert != nil },
            set: { if !$0 { model.restoreReportNeedingCredentialAlert = nil } }
        )) {
            Button("前往设置") {
                model.restoreReportNeedingCredentialAlert = nil
                showingSettings = true
            }
            Button("稍后", role: .cancel) {
                model.restoreReportNeedingCredentialAlert = nil
            }
        } message: {
            if let report = model.restoreReportNeedingCredentialAlert {
                Text("已恢复 \(report.restoredAssetCount) 份资料、\(report.restoredStrokeCount) 条笔迹、\(report.restoredDictionaryCount) 条词典与 \(report.restoredMemoryCardCount) 张记忆卡片。安全备份不含 API Key，请核对。")
            }
        }
        .onOpenURL { incomingURL in
            let ext = incomingURL.pathExtension.lowercased()
            if ext == "pdf" || ext == "epub" {
                model.importExternalDocument(from: incomingURL)
            } else if ext == "zip" {
                Task { await model.restoreFullBackup(from: incomingURL) }
            }
        }
        #if canImport(Translation)
        .attachSystemTranslation(bridge: model.systemTranslationBridge)
        #endif
    }

    @ViewBuilder
    private var workspaceStage: some View {
        switch model.activeSpace {
        case .reader:
            readerSpaceBody
        case .library:
            LibraryStudioView(
                model: model,
                onOpenImporter: { showingImporter = true },
                onOpenBackupSettings: { showingSettings = true }
            )
        case .knowledge:
            KnowledgeStudioView(model: model)
        case .memory:
            MemoryStudioView(model: model)
        }
    }

    // MARK: - 阅览空间主体

    private var readerSpaceBody: some View {
        HStack(spacing: 0) {
            ZStack(alignment: .bottom) {
                if model.currentMediaFormat == .epub {
                    EPUBReaderView(model: model)
                } else {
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
                            geometryAssistEnabled: model.geometryAssistEnabled,
                            granularity: model.selectionGranularity,
                            activeSelection: model.activeSelection,
                            savedHighlights: model.savedHighlights,
                            occlusionMasks: model.memoryManager.occlusions.filter {
                                $0.documentFingerprint == model.currentDocumentFingerprint
                            },
                            isAddingOcclusionMask: model.isAddingOcclusionMask,
                            revisionToken: model.canvasRevisionToken,
                            restorePageIndex: model.restorePageIndex,
                            restoreZoomScale: model.restoreZoomScale,
                            jumpToPageToken: model.jumpToPageToken,
                            requestedPageIndex: model.requestedPageIndex,
                            zoomRequestToken: model.zoomRequestToken,
                            requestedZoomScale: model.requestedZoomScale,
                            onSelectTextAtPoint: { pageIndex, pagePoint in
                                model.handleTapSelection(pageIndex: pageIndex, pagePoint: pagePoint)
                            },
                            onSelectTextRange: { pageIndex, startPt, endPt in
                                model.handleRangeSelection(pageIndex: pageIndex, from: startPt, to: endPt)
                            },
                            onSelectTextRangeLive: { pageIndex, startPt, endPt, isFinal in
                                model.handleRangeSelection(pageIndex: pageIndex, from: startPt, to: endPt, isFinal: isFinal)
                            },
                            onAdjustSelectionEdge: { pageIndex, isStartEdge, pagePt, isFinal in
                                model.adjustSelectionEdge(pageIndex: pageIndex, isStartEdge: isStartEdge, to: pagePt, isFinal: isFinal)
                            },
                            onCanvasMutated: {
                                model.onCanvasStrokeMutated()
                            },
                            onReadingStateChanged: { pageIdx, zoom in
                                model.updateReadingPosition(pageIndex: pageIdx, zoomScale: zoom)
                            },
                            onCreateOcclusionMask: { pageIdx, rect in
                                model.addOcclusionOnCurrentPage(
                                    normalizedRect: (Double(rect.minX), Double(rect.minY), Double(rect.width), Double(rect.height)),
                                    label: "第\(pageIdx + 1)页遮挡",
                                    answerNote: "",
                                    pageIndex: pageIdx,
                                    alsoCreateReviewCard: true
                                )
                                model.isAddingOcclusionMask = false
                            },
                            onDeleteOcclusionMask: { id in
                                model.removeOcclusionMask(id: id)
                            },
                            onCreateCardFromMask: { mask in
                                model.openOrCreateMemoryCardForOcclusion(mask)
                            }
                        ),
                        arcController: model.arcController,
                        gesturePreferences: model.gesturePreferences,
                        onSelectArcSlot: { slot in
                            model.handleArcSlotSelection(slot)
                        },
                        onSelectOuterArcSlot: { outerSlot in
                            model.handleOuterArcSlotSelection(outerSlot)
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
                }

                // 框选自由遮挡提示胶囊
                if model.isAddingOcclusionMask {
                    VStack {
                        HStack(spacing: 10) {
                            Image(systemName: "rectangle.dashed")
                                .foregroundStyle(YuewenTheme.Colors.inkJade)
                            Text("在正文页面拖拽框选，即可生成真实遮挡蒙版")
                                .font(.caption.weight(.medium))
                            Button("完成") {
                                model.isAddingOcclusionMask = false
                            }
                            .font(.caption.weight(.semibold))
                            .buttonStyle(.borderedProminent)
                            .tint(YuewenTheme.Colors.inkJade)
                            .controlSize(.mini)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(YuewenTheme.frostedBarBackground(cornerRadius: 20))
                        .padding(.top, 12)
                        Spacer()
                    }
                }

                // 底部「砚台」浮岛书写工具条
                if !model.isZenImmersionMode && model.workspaceTool != .readSelect && model.currentMediaFormat == .pdf {
                    BottomInkDock(model: model)
                        .padding(.bottom, 14)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                // 全屏专注恢复悬浮角标
                if model.isZenImmersionMode {
                    VStack {
                        HStack {
                            Button {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    model.isZenImmersionMode = false
                                }
                            } label: {
                                Label("退出专注", systemImage: "arrow.down.right.and.arrow.up.left")
                                    .font(.caption.weight(.medium))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(YuewenTheme.Colors.paperSurface.opacity(0.95), in: Capsule())
                                    .overlay(Capsule().strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.8))
                            }
                            .buttonStyle(.plain)
                            Spacer()
                            Button {
                                let b = model.arcController.containerBounds
                                model.arcController.toggle(at: CGPoint(x: max(180, b.width * 0.68), y: max(220, b.height - 175)), within: b)
                            } label: {
                                Image(systemName: "circle.dashed")
                                    .padding(8)
                                    .background(YuewenTheme.Colors.paperSurface.opacity(0.95), in: Circle())
                                    .overlay(Circle().strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.8))
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(14)
                        Spacer()
                    }
                }
            }

            // 右侧多功能抽屉
            if model.showingInspectorDrawer && !model.isZenImmersionMode {
                Divider().overlay(YuewenTheme.Colors.hairlineBorder)
                ReaderInspectorDrawerView(
                    model: model,
                    selectedTab: $inspectorTab,
                    onOpenEngineSettings: { showingSettings = true },
                    onOpenDictionary: { showingDictionary = true },
                    onExportMergedPDF: {
                        if let url = model.exportMergedAnnotatedPDF(), model.defaultExportFolderName == nil {
                            pendingShareItem = WorkspaceShareURL(url: url)
                        }
                    },
                    onExportAnnotationsJSON: {
                        if let url = model.exportStandaloneAnnotationsJSON(), model.defaultExportFolderName == nil {
                            pendingShareItem = WorkspaceShareURL(url: url)
                        }
                    }
                )
                .frame(width: 340)
                .background(YuewenTheme.Colors.paperSurface)
                .transition(.move(edge: .trailing))
            }
        }
    }
}
