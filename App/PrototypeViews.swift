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
        case .neutralPen: return "pencil.tip"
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

/// 跃文（Yuewen Paper-Atelier）商业级多空间核心工作台：
/// - 自适应侧栏与窄屏底栏，阅读/资料/智库/记忆共用清晰单一主视觉；
/// - 阅览空间内顶部单源控制，底部书写微坞（不挡正文首行）与边缘延展双弧盘联动。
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
        Group {
            if useCompactLayout {
                VStack(spacing: 0) {
                    workspaceStage
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    if !model.isZenImmersionMode {
                        Divider().overlay(YuewenTheme.Colors.hairlineBorder)
                        YuewenCompactTabBar(
                            model: model,
                            onOpenSearch: { showingSearchSpotlight = true },
                            onOpenSettings: { showingSettings = true }
                        )
                    }
                }
            } else {
                HStack(spacing: 0) {
                    if !model.isZenImmersionMode {
                        YuewenAtelierRail(
                            model: model,
                            onOpenSearch: { showingSearchSpotlight = true },
                            onOpenSettings: { showingSettings = true }
                        )
                        Divider().overlay(YuewenTheme.Colors.hairlineBorder)
                    }
                    workspaceStage
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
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
        .sheet(isPresented: $showingSearchSpotlight) {
            GlobalSearchSheet(model: model)
        }
        .sheet(isPresented: $showingSettings) {
            BackupAndSettingsSheet(model: model, onOpenLabB2: {
                showingSettings = false
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 240_000_000)
                    labTab = .b3Canvas
                    showingLabSheet = true
                }
            })
        }
        .sheet(isPresented: $showingDictionary) {
            PersonalDictionarySheet(model: model)
        }
        .sheet(isPresented: $showingLabSheet) {
            PrototypeLabSheet(model: model, selectedTab: $labTab, onOpenImporter: {
                showingLabSheet = false
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 240_000_000)
                    showingImporter = true
                }
            }, onOpenSettings: {
                showingLabSheet = false
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 240_000_000)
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
        VStack(spacing: 0) {
            if !model.isZenImmersionMode {
                ReaderTopStrip(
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
                    }
                )
                Divider().overlay(YuewenTheme.Colors.hairlineBorder)
            }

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

                    // 悬浮翻译卡 + 点外自动关闭衬底
                    if !model.showingInspectorDrawer && model.activeSelection != nil {
                        ZStack(alignment: .bottomTrailing) {
                            Color.black.opacity(0.001)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    model.dismissActiveTranslation()
                                }
                                .accessibilityIdentifier("translation.backdropDismiss")

                            FloatingTranslationCardView(
                                model: model,
                                onOpenEngineSettings: { showingSettings = true },
                                onOpenOCRInDrawer: {
                                    inspectorTab = .ocrReview
                                    model.showingInspectorDrawer = true
                                }
                            )
                            .padding(.horizontal, 16)
                            .padding(.bottom, (model.workspaceTool != .readSelect && model.currentMediaFormat == .pdf) ? 68 : 16)
                        }
                    }

                    // 底部极简书写微坞（不遮挡上方文档正文）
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
}
