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
        case .fountainPen: return "pencil.and.outline"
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

private enum ReaderInspectorTab: String, CaseIterable, Identifiable {
    case translateAndDict = "译注摘录"
    case annotationsAndOcclusion = "批注遮挡"
    case glossaryTerms = "本页术语"
    var id: String { rawValue }
}

private struct WorkspaceShareURL: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

/// 跃文（Yuewen Atelier）商业级 iPadOS 原生多空间工作台入口：
/// - 左侧极简折叠工作室导航轨（阅览 / 文库 / 智库 / 记忆 + 全文检索 + 设置备份），支持一键全屏沉浸；
/// - 阅览空间顶部为多文档标签栏与工具胶囊，绝不遮挡正文底行；搭配视频同款边缘悬浮渐进伸长 360° 弧形工具盘；
/// - 右侧自适应检查抽屉承载语境翻译、个人词典笔记、一键摘录知识节点、自由遮挡与非破坏性导出。
public struct PrototypeRootView: View {
    @State private var model: PrototypeWorkspaceModel
    @State private var showingImporter = false
    @State private var showingSettings = false
    @State private var showingDictionary = false
    @State private var showingSearchSpotlight = false
    @State private var showingLabSheet = false
    @State private var showingOCRCorrection = false
    @State private var showingPageJumper = false
    @State private var showingAddOcclusionSheet = false
    @State private var labTab: LabPanelTab = .b3Canvas
    @State private var inspectorTab: ReaderInspectorTab = .translateAndDict
    @State private var pendingShareItem: WorkspaceShareURL?

    public init() {
        self._model = State(initialValue: PrototypeWorkspaceModel())
    }

    public init(model: PrototypeWorkspaceModel) {
        self._model = State(initialValue: model)
    }

    public var body: some View {
        HStack(spacing: 0) {
            if !model.isZenImmersionMode {
                YuewenAtelierRail(
                    model: model,
                    onOpenSearch: { showingSearchSpotlight = true },
                    onOpenDictionary: { showingDictionary = true },
                    onOpenSettings: { showingSettings = true }
                )
            }

            // 主工作空间舞台
            Group {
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
            .frame(maxWidth: .infinity, maxHeight: .infinity)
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
        .sheet(isPresented: $showingOCRCorrection) {
            OCRCorrectionSheet(model: model)
        }
        .sheet(isPresented: $showingPageJumper) {
            PageJumpAndBookmarksSheet(model: model)
        }
        .sheet(isPresented: $showingAddOcclusionSheet) {
            FreeOcclusionComposerSheet(model: model)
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
                Text("已恢复 \(report.restoredAssetCount) 份资料、\(report.restoredStrokeCount) 条笔迹、\(report.restoredHighlightCount) 条高亮、\(report.restoredDictionaryCount) 条词典、\(report.restoredKnowledgeNodeCount) 个知识节点与 \(report.restoredMemoryCardCount) 张记忆卡片。按安全规范，备份不包含 API Key，请前往设置重新核对。")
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

    // MARK: - 阅览空间主体

    private var readerSpaceBody: some View {
        VStack(spacing: 0) {
            if !model.isZenImmersionMode {
                ReaderTopStrip(
                    model: model,
                    onOpenImporter: { showingImporter = true },
                    onOpenPageJumper: { showingPageJumper = true },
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
                ZStack(alignment: .top) {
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
                    }

                    // 顶部轻巧浮动墨迹参数胶囊（仅非全屏或书写中显示，绝不遮挡阅读页面底端文字）
                    if !model.isZenImmersionMode && (model.workspaceTool != .readSelect && model.currentMediaFormat == .pdf) {
                        InkStudioFloatingBar(model: model)
                            .padding(.top, 10)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }

                    // 当前页自由遮挡记忆交互层（第 13.11 节）
                    let pageMasks = model.memoryManager.occlusionsForPage(
                        documentFingerprint: model.currentDocumentFingerprint,
                        pageIndex: model.activePageIndex
                    )
                    if !pageMasks.isEmpty {
                        VStack {
                            Spacer()
                            ActivePageOcclusionStrip(masks: pageMasks, onInspect: {
                                model.showingInspectorDrawer = true
                                inspectorTab = .annotationsAndOcclusion
                            })
                            .padding(14)
                        }
                    }

                    // 全屏专注恢复悬浮按钮
                    if model.isZenImmersionMode {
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
                                    .background(YuewenTheme.Colors.paperSurface.opacity(0.92), in: Capsule())
                                    .overlay(Capsule().strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.8))
                            }
                            .buttonStyle(.plain)
                            Spacer()
                            Button {
                                let bounds = model.arcController.containerBounds
                                model.arcController.toggle(at: CGPoint(x: bounds.midX, y: bounds.midY), within: bounds)
                            } label: {
                                Image(systemName: "circle.dashed")
                                    .padding(8)
                                    .background(YuewenTheme.Colors.paperSurface.opacity(0.92), in: Circle())
                                    .overlay(Circle().strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.8))
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(14)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if !model.showingInspectorDrawer && model.activeSelection != nil {
                        FloatingTranslationCardView(
                            model: model,
                            onOpenEngineSettings: { showingSettings = true },
                            onOpenOCRCorrection: { showingOCRCorrection = true }
                        )
                        .padding(16)
                    }
                }

                // 右侧自适应语境、知识摘录与批注抽屉
                if model.showingInspectorDrawer && !model.isZenImmersionMode {
                    Divider().overlay(YuewenTheme.Colors.hairlineBorder)
                    ReaderInspectorDrawerView(
                        model: model,
                        selectedTab: $inspectorTab,
                        onOpenEngineSettings: { showingSettings = true },
                        onOpenOCRCorrection: { showingOCRCorrection = true },
                        onOpenPageJumper: { showingPageJumper = true },
                        onOpenAddOcclusion: { showingAddOcclusionSheet = true },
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
                    .frame(width: 336)
                    .background(YuewenTheme.Colors.paperSurface)
                    .transition(.move(edge: .trailing))
                }
            }
        }
    }
}

// MARK: - 原创 Atelier 左侧工作室导航轨

private struct YuewenAtelierRail: View {
    @Bindable var model: PrototypeWorkspaceModel
    let onOpenSearch: () -> Void
    let onOpenDictionary: () -> Void
    let onOpenSettings: () -> Void

    var body: some View {
        let dueCount = model.memoryManager.dueCards().count

        VStack(spacing: 14) {
            // 印章徽标「跃文」
            VStack(spacing: 3) {
                Text("文")
                    .font(.system(size: 16, weight: .bold, design: .serif))
                    .foregroundStyle(Color.white)
                    .frame(width: 34, height: 34)
                    .background(YuewenTheme.Colors.vermilionSeal, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .shadow(color: YuewenTheme.Colors.vermilionSeal.opacity(0.28), radius: 5, y: 2)
                Text("跃文")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(YuewenTheme.Colors.secondaryText)
            }
            .padding(.top, 12)

            Divider()
                .frame(width: 28)
                .overlay(YuewenTheme.Colors.hairlineBorder)

            // 4 大核心空间
            ForEach(YuewenAppSpace.allCases) { space in
                let active = model.activeSpace == space
                Button {
                    model.activeSpace = space
                } label: {
                    ZStack(alignment: .topTrailing) {
                        VStack(spacing: 3) {
                            Image(systemName: space.iconName)
                                .font(.system(size: 17, weight: active ? .semibold : .regular))
                                .frame(width: 38, height: 32)
                                .background(
                                    active ? YuewenTheme.Colors.sumiInk : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                                )
                                .foregroundStyle(active ? Color.white : YuewenTheme.Colors.primaryText)

                            Text(space.title)
                                .font(.system(size: 10, weight: active ? .semibold : .regular))
                                .foregroundStyle(active ? YuewenTheme.Colors.sumiInk : YuewenTheme.Colors.secondaryText)
                        }

                        if space == .memory && dueCount > 0 {
                            Text("\(min(99, dueCount))")
                                .font(.system(size: 9, weight: .bold).monospacedDigit())
                                .foregroundStyle(.white)
                                .padding(.horizontal, 4.5)
                                .padding(.vertical, 1.5)
                                .background(YuewenTheme.Colors.vermilionSeal, in: Capsule())
                                .offset(x: 4, y: -3)
                        }
                    }
                    .frame(width: 48)
                }
                .buttonStyle(.plain)
            }

            Divider()
                .frame(width: 28)
                .overlay(YuewenTheme.Colors.hairlineBorder)

            // 全局检索 & 个人词典
            railUtilityButton(icon: "magnifyingglass", title: "检索", action: onOpenSearch)
            railUtilityButton(icon: "book.closed", title: "词典", action: onOpenDictionary)

            Spacer()

            railUtilityButton(icon: "gearshape", title: "设置", action: onOpenSettings)
                .padding(.bottom, 12)
        }
        .frame(width: 60)
        .background(YuewenTheme.Colors.railSurface)
        .overlay(alignment: .trailing) {
            Rectangle()
                .fill(YuewenTheme.Colors.hairlineBorder)
                .frame(width: 0.7)
        }
    }

    private func railUtilityButton(icon: String, title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Image(systemName: icon)
                    .font(.system(size: 16))
                    .foregroundStyle(YuewenTheme.Colors.primaryText)
                Text(title)
                    .font(.system(size: 9.5))
                    .foregroundStyle(YuewenTheme.Colors.secondaryText)
            }
            .frame(width: 46, height: 42)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 顶部多文档标签与工具胶囊条（零底部遮挡）

private struct ReaderTopStrip: View {
    @Bindable var model: PrototypeWorkspaceModel
    let onOpenImporter: () -> Void
    let onOpenPageJumper: () -> Void
    let onExportMergedPDF: () -> Void
    let onExportAnnotationsJSON: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            // 多文档标签栏
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(model.openTabs) { tab in
                        let isActive = tab.id == model.activeTabID
                        HStack(spacing: 6) {
                            Text(tab.mediaFormat.badgeText)
                                .font(.system(size: 9, weight: .bold))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(
                                    isActive ? YuewenTheme.Colors.sumiInk.opacity(0.15) : YuewenTheme.Colors.deskBackground,
                                    in: Capsule()
                                )
                                .foregroundStyle(isActive ? YuewenTheme.Colors.sumiInk : YuewenTheme.Colors.secondaryText)

                            Text(tab.title)
                                .font(.caption.weight(isActive ? .semibold : .regular))
                                .lineLimit(1)
                                .frame(maxWidth: 160, alignment: .leading)
                                .foregroundStyle(isActive ? YuewenTheme.Colors.primaryText : YuewenTheme.Colors.secondaryText)

                            Text("\(tab.pageIndex + 1)/\(max(1, model.currentDocumentPageCount))")
                                .font(.system(size: 10).monospacedDigit())
                                .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                .opacity(isActive ? 1.0 : 0.0)

                            if model.openTabs.count > 1 {
                                Button {
                                    model.closeTab(id: tab.id)
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            isActive ? YuewenTheme.Colors.elevatedCard : YuewenTheme.Colors.deskBackground.opacity(0.6),
                            in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(isActive ? YuewenTheme.Colors.sumiInk.opacity(0.35) : YuewenTheme.Colors.hairlineBorder, lineWidth: 0.7)
                        )
                        .onTapGesture {
                            model.switchTab(to: tab.id)
                        }
                    }

                    Button {
                        onOpenImporter()
                    } label: {
                        Image(systemName: "plus")
                            .font(.caption.weight(.semibold))
                            .frame(width: 28, height: 28)
                            .background(YuewenTheme.Colors.deskBackground, in: Circle())
                            .foregroundStyle(YuewenTheme.Colors.sumiInk)
                    }
                    .buttonStyle(.plain)
                }
            }

            Divider().frame(height: 18)

            // 右侧阅读交互胶囊（选词/书写快捷切换、书签、页码、专注、弧盘、右侧抽屉）
            HStack(spacing: 6) {
                Button {
                    model.workspaceTool = model.workspaceTool == .readSelect ? model.activePenSubBrush : .readSelect
                } label: {
                    Label(
                        model.workspaceTool == .readSelect ? "取词翻译" : "批注书写",
                        systemImage: model.workspaceTool == .readSelect ? "text.cursor" : "pencil.tip"
                    )
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(YuewenTheme.Colors.sumiInk.opacity(0.12), in: Capsule())
                    .foregroundStyle(YuewenTheme.Colors.sumiInk)
                }
                .buttonStyle(.plain)

                Button {
                    model.toggleCurrentPageBookmark()
                } label: {
                    let marked = model.currentBookmarks.contains(model.activePageIndex)
                    Image(systemName: marked ? "bookmark.fill" : "bookmark")
                        .foregroundStyle(marked ? YuewenTheme.Colors.vermilionSeal : YuewenTheme.Colors.secondaryText)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    onOpenPageJumper()
                } label: {
                    Text("P\(model.activePageIndex + 1)/\(model.currentDocumentPageCount)")
                        .font(.caption.monospacedDigit().weight(.medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    let bounds = model.arcController.containerBounds
                    model.arcController.toggle(at: CGPoint(x: bounds.midX, y: bounds.midY), within: bounds)
                } label: {
                    Label("弧盘", systemImage: "circle.dashed")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.85)) {
                        model.showingInspectorDrawer.toggle()
                    }
                } label: {
                    Image(systemName: "sidebar.right")
                        .foregroundStyle(model.showingInspectorDrawer ? YuewenTheme.Colors.sumiInk : YuewenTheme.Colors.primaryText)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Menu {
                    Button("全屏专注阅读", systemImage: "arrow.up.left.and.arrow.down.right") {
                        withAnimation { model.isZenImmersionMode = true }
                    }
                    Divider()
                    Button("导出合并批注 PDF", systemImage: "doc.richtext") { onExportMergedPDF() }
                    Button("独立导出批注 JSON", systemImage: "curlybraces") { onExportAnnotationsJSON() }
                    Button("回放样本笔迹验证", systemImage: "waveform.path.ecg") { model.replayPencilFixture() }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(YuewenTheme.Colors.paperSurface)
    }
}

// MARK: - 顶部轻量书写参数胶囊（中性笔 / 钢笔 / 铅笔 / 几何规整 / 撤销）

private struct InkStudioFloatingBar: View {
    @Bindable var model: PrototypeWorkspaceModel

    var body: some View {
        HStack(spacing: 8) {
            // 核心工具直接切换
            ForEach(WorkspaceTool.allCases) { tool in
                let selected = model.workspaceTool == tool
                Button {
                    model.workspaceTool = tool
                } label: {
                    Image(systemName: tool.iconName)
                        .font(.system(size: 13.5, weight: selected ? .semibold : .regular))
                        .frame(width: 28, height: 28)
                        .background(selected ? YuewenTheme.Colors.sumiInk : Color.clear, in: Circle())
                        .foregroundStyle(selected ? Color.white : YuewenTheme.Colors.primaryText)
                }
                .buttonStyle(.plain)
            }

            Divider().frame(height: 16)

            // 墨色微球
            HStack(spacing: 5) {
                ForEach(PrototypeWorkspaceModel.availableInkColors, id: \.hex) { item in
                    let c = StrokeGeometryBuilder.simdColor(hex: item.hex, alpha: 1.0)
                    let selected = model.brushHexColor.caseInsensitiveCompare(item.hex) == .orderedSame
                    Button {
                        model.brushHexColor = item.hex
                    } label: {
                        Circle()
                            .fill(Color(red: Double(c.x), green: Double(c.y), blue: Double(c.z)))
                            .frame(width: 15, height: 15)
                            .overlay(
                                Circle()
                                    .strokeBorder(YuewenTheme.Colors.sumiInk, lineWidth: selected ? 2.2 : 0)
                                    .padding(-2.5)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }

            Divider().frame(height: 16)

            // 线宽与几何图形辅助规整开关
            ForEach(PrototypeWorkspaceModel.availableStrokeWeights, id: \.name) { item in
                let selected = abs(model.baseStrokeWidth - item.width) < 0.1
                Button(item.name) {
                    model.baseStrokeWidth = item.width
                }
                .font(.caption2.weight(selected ? .semibold : .regular))
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(selected ? YuewenTheme.Colors.sumiInk.opacity(0.14) : Color.clear, in: Capsule())
                .foregroundStyle(selected ? YuewenTheme.Colors.sumiInk : YuewenTheme.Colors.primaryText)
                .buttonStyle(.plain)
            }

            Toggle(isOn: $model.geometryAssistEnabled) {
                Image(systemName: "square.on.circle")
                    .font(.caption)
            }
            .toggleStyle(.button)
            .tint(YuewenTheme.Colors.sumiInk)
            .help("开启基础几何图形规整（直线/矩形/椭圆自动拉直）")

            Toggle(isOn: $model.allowFingerWriting) {
                Image(systemName: "hand.draw")
                    .font(.caption)
            }
            .toggleStyle(.button)
            .tint(YuewenTheme.Colors.scholarAmber)
            .help("允许单指直接书写")

            Button {
                model.undoStroke()
            } label: {
                Image(systemName: "arrow.uturn.backward").font(.caption)
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
            .disabled(!model.strokeEditor.canUndo)

            Button {
                model.redoStroke()
            } label: {
                Image(systemName: "arrow.uturn.forward").font(.caption)
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
            .disabled(!model.strokeEditor.canRedo)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background(.ultraThinMaterial, in: Capsule())
        .background(YuewenTheme.Colors.paperSurface.opacity(0.82), in: Capsule())
        .overlay(Capsule().strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.8))
        .shadow(color: Color.black.opacity(0.08), radius: 10, y: 3)
    }
}

// MARK: - 右侧整合检查抽屉（语境译注 / 批注遮挡 / 本页术语）

private struct ReaderInspectorDrawerView: View {
    @Bindable var model: PrototypeWorkspaceModel
    @Binding var selectedTab: ReaderInspectorTab
    let onOpenEngineSettings: () -> Void
    let onOpenOCRCorrection: () -> Void
    let onOpenPageJumper: () -> Void
    let onOpenAddOcclusion: () -> Void
    let onExportMergedPDF: () -> Void
    let onExportAnnotationsJSON: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Picker("检查抽屉", selection: $selectedTab) {
                ForEach(ReaderInspectorTab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .padding(12)

            Divider().overlay(YuewenTheme.Colors.hairlineBorder)

            switch selectedTab {
            case .translateAndDict:
                ScrollView {
                    if model.activeSelection != nil {
                        FloatingTranslationCardView(
                            model: model,
                            onOpenEngineSettings: onOpenEngineSettings,
                            onOpenOCRCorrection: onOpenOCRCorrection,
                            embeddedInDrawer: true
                        )
                        .padding(12)
                    } else {
                        ContentUnavailableView(
                            "在正文中点选词句",
                            systemImage: "text.cursor",
                            description: Text("支持词、短语、句与段语境直译，并一键存入词典、摘录成知识节点或加入记忆队列。")
                        )
                        .padding(.top, 40)
                    }
                }

            case .annotationsAndOcclusion:
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            Text("第 \(model.activePageIndex + 1) 页批注概览")
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            Button("页码跳转") { onOpenPageJumper() }
                                .font(.caption)
                                .buttonStyle(.bordered)
                        }

                        YuewenPaperCard(cornerRadius: 10, padding: 10) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("手写与高亮")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                Text("当前文档共 \(model.strokeEditor.strokes.count) 条笔迹、\(model.savedHighlights.count) 条文本高亮")
                                    .font(.caption)
                                HStack {
                                    Button("OCR 订正") { onOpenOCRCorrection() }
                                        .font(.caption)
                                        .buttonStyle(.bordered)
                                    Button("导出带批注 PDF") { onExportMergedPDF() }
                                        .font(.caption)
                                        .buttonStyle(.bordered)
                                }
                            }
                        }

                        YuewenPaperCard(cornerRadius: 10, padding: 10) {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Label("自由遮挡记忆（第 13.11 节）", systemImage: "eye.slash")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(YuewenTheme.Colors.vermilionSeal)
                                    Spacer()
                                    Button("+ 新增遮挡") { onOpenAddOcclusion() }
                                        .font(.caption2.weight(.semibold))
                                        .buttonStyle(.borderedProminent)
                                        .tint(YuewenTheme.Colors.vermilionSeal)
                                }

                                let masks = model.memoryManager.occlusionsForPage(
                                    documentFingerprint: model.currentDocumentFingerprint,
                                    pageIndex: model.activePageIndex
                                )
                                if masks.isEmpty {
                                    Text("在重要公式/定义上设置遮挡标签，复习时可先盲背再揭晓。")
                                        .font(.caption2)
                                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                } else {
                                    ForEach(masks) { mask in
                                        HStack {
                                            Text(mask.label).font(.caption.weight(.medium))
                                            Spacer()
                                            Button(role: .destructive) {
                                                model.removeOcclusionMask(id: mask.id)
                                            } label: {
                                                Image(systemName: "trash").font(.caption2)
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }
                            }
                        }

                        if !model.savedHighlights.isEmpty {
                            Text("文本锚点高亮（\(model.savedHighlights.count)）")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(YuewenTheme.Colors.secondaryText)
                            ForEach(model.savedHighlights) { hl in
                                Button {
                                    model.jumpToPage(hl.pageIndex)
                                } label: {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text("P\(hl.pageIndex + 1) · \(hl.snapshotText)")
                                            .font(.caption)
                                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                                            .lineLimit(2)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(8)
                                    .background(YuewenTheme.Colors.deskBackground, in: RoundedRectangle(cornerRadius: 8))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(14)
                }

            case .glossaryTerms:
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("专业术语与本页词典对照（第 4.2 节）")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)

                        let pageText = model.currentPageLayer?.normalizedText.lowercased() ?? ""
                        let matched = model.translationEngine.savedEntries.filter { entry in
                            !entry.wordOrPhrase.isEmpty && (pageText.contains(entry.wordOrPhrase.lowercased()) || entry.documentFingerprint == model.currentDocumentFingerprint)
                        }

                        if matched.isEmpty {
                            Text("当前页暂未命中已保存的个人术语或词典笔记。选词保存后将自动在此汇聚，并注入语境翻译。")
                                .font(.caption)
                                .foregroundStyle(YuewenTheme.Colors.secondaryText)
                        } else {
                            ForEach(matched) { entry in
                                YuewenPaperCard(cornerRadius: 10, padding: 10) {
                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack {
                                            Text(entry.wordOrPhrase)
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundStyle(YuewenTheme.Colors.sumiInk)
                                            Spacer()
                                            Button {
                                                model.speakSelectionText(entry.wordOrPhrase, languageCode: entry.sourceLanguage)
                                            } label: {
                                                Image(systemName: "speaker.wave.2")
                                                    .font(.caption)
                                            }
                                            .buttonStyle(.plain)
                                        }
                                        Text(entry.translation)
                                            .font(.caption.weight(.medium))
                                        if let note = entry.note, !note.isEmpty {
                                            Text("笔记：\(note)")
                                                .font(.caption2)
                                                .foregroundStyle(YuewenTheme.Colors.scholarAmber)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .padding(14)
                }
            }
        }
    }
}

private struct ActivePageOcclusionStrip: View {
    let masks: [FreeOcclusionMask]
    let onInspect: () -> Void
    @State private var revealedIDs: Set<UUID> = []

    var body: some View {
        HStack(spacing: 8) {
            Label("本页遮挡训练（\(masks.count)）", systemImage: "eye.slash.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(YuewenTheme.Colors.vermilionSeal)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(masks) { mask in
                        let shown = revealedIDs.contains(mask.id)
                        Button {
                            if shown {
                                revealedIDs.remove(mask.id)
                            } else {
                                revealedIDs.insert(mask.id)
                            }
                        } label: {
                            Text(shown ? "\(mask.label): \(mask.answerNote)" : "点击揭开：\(mask.label)")
                                .font(.caption2.weight(.medium))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(
                                    shown ? YuewenTheme.Colors.sageVerified.opacity(0.16) : YuewenTheme.Colors.vermilionSeal.opacity(0.15),
                                    in: Capsule()
                                )
                                .foregroundStyle(shown ? YuewenTheme.Colors.sageVerified : YuewenTheme.Colors.vermilionSeal)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Button("管理") { onInspect() }
                .font(.caption2)
                .buttonStyle(.bordered)
                .controlSize(.mini)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(.ultraThinMaterial, in: Capsule())
        .background(YuewenTheme.Colors.paperSurface.opacity(0.85), in: Capsule())
        .overlay(Capsule().strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.8))
        .shadow(color: Color.black.opacity(0.08), radius: 8, y: 3)
    }
}

private struct FreeOcclusionComposerSheet: View {
    @Bindable var model: PrototypeWorkspaceModel
    @Environment(\.dismiss) private var dismiss
    @State private var label: String = ""
    @State private var answerNote: String = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("为第 \(model.activePageIndex + 1) 页添加自由遮挡回忆卡片") {
                    TextField("遮挡标题（如：拉格朗日乘子定义）", text: $label)
                    TextField("标准答案 / 回忆要点", text: $answerNote, axis: .vertical)
                }
            }
            .navigationTitle("新增自由遮挡")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("创建遮挡卡") {
                        _ = model.addOcclusionOnCurrentPage(
                            normalizedRect: (0.15, 0.25, 0.70, 0.14),
                            label: label.isEmpty ? "第 \(model.activePageIndex + 1) 页核心遮挡" : label,
                            answerNote: answerNote
                        )
                        dismiss()
                    }
                    .disabled(answerNote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}

private struct FloatingTranslationCardView: View {
    @Bindable var model: PrototypeWorkspaceModel
    let onOpenEngineSettings: () -> Void
    let onOpenOCRCorrection: () -> Void
    var embeddedInDrawer: Bool = false
    @State private var showExpanded = false
    @State private var actionFeedback: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 8) {
                Text(model.activeSelection?.selectedNormalizedText ?? "")
                    .font(.headline)
                    .foregroundStyle(YuewenTheme.Colors.primaryText)
                    .lineLimit(2)

                Button {
                    if let txt = model.activeSelection?.selectedNormalizedText {
                        model.speakSelectionText(txt)
                    }
                } label: {
                    Image(systemName: "speaker.wave.2.circle.fill")
                        .font(.title3)
                        .foregroundStyle(YuewenTheme.Colors.sumiInk)
                }
                .buttonStyle(.plain)

                Spacer()

                Picker("粒度", selection: Binding(
                    get: { model.selectionGranularity },
                    set: { model.updateGranularity($0) }
                )) {
                    Text("词").tag(SelectionGranularity.word)
                    Text("短").tag(SelectionGranularity.phrase)
                    Text("句").tag(SelectionGranularity.sentence)
                    Text("段").tag(SelectionGranularity.paragraph)
                }
                .pickerStyle(.segmented)
                .frame(width: 148)

                if !embeddedInDrawer {
                    Button {
                        model.activeSelection = nil
                        model.translationResult = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                    }
                }
            }

            if let sel = model.activeSelection {
                let effectiveContext = model.ocrCorrectionsByPage[sel.pageIndex]?.correctedText ?? sel.contextSentence
                if !effectiveContext.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text("语境上下文（仅局部截取，不整篇外发）")
                                .font(.caption2)
                                .foregroundStyle(YuewenTheme.Colors.secondaryText)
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
                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                            .lineLimit(3)
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(YuewenTheme.Colors.deskBackground, in: RoundedRectangle(cornerRadius: 8))
                    }
                }
            }

            if model.isTranslating {
                ProgressView("正在结合语境翻译...")
            } else if let err = model.translationErrorMessage {
                Text(err)
                    .font(.callout)
                    .foregroundStyle(YuewenTheme.Colors.vermilionSeal)
                HStack {
                    Button("重试") {
                        Task { await model.translateCurrentSelection() }
                    }
                    .buttonStyle(.bordered)
                    Button("配置直连引擎") {
                        onOpenEngineSettings()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(YuewenTheme.Colors.sumiInk)
                }
            } else if let res = model.translationResult {
                HStack {
                    YuewenBadge(
                        res.mode.badgeTitle,
                        tint: res.mode == .contextAware ? YuewenTheme.Colors.sumiInk : YuewenTheme.Colors.scholarAmber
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
                    .foregroundStyle(YuewenTheme.Colors.primaryText)

                if let note = res.senseNote, !note.isEmpty {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(YuewenTheme.Colors.secondaryText)
                }

                if showExpanded {
                    VStack(alignment: .leading, spacing: 4) {
                        if let pos = res.partOfSpeech { Text("词性：\(pos)").font(.caption) }
                        if let phonetic = res.phonetic { Text("音标：\(phonetic)").font(.caption) }
                        if !res.otherMeanings.isEmpty { Text("其他释义：\(res.otherMeanings.joined(separator: "；"))").font(.caption) }
                        if !res.relatedPhrases.isEmpty { Text("相关短语：\(res.relatedPhrases.joined(separator: "，"))").font(.caption) }
                        Text("引擎：\(res.engineName) · 缓存命中：\(res.fromCache ? "是" : "否") · \(String(format: "%.1fms", res.elapsedMs))")
                            .font(.caption2)
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                    }
                }
            }

            // 第一排：核心学习闭环动作（高亮 / 存词典 / 摘录至智库 / 加入记忆卡）
            HStack(spacing: 6) {
                Button("高亮") {
                    model.addHighlightFromCurrentSelection()
                    actionFeedback = "已添加文本锚点高亮"
                }
                .font(.caption.weight(.medium))
                .buttonStyle(.bordered)

                Button("存词典") {
                    model.saveCurrentTranslationToDictionary()
                    actionFeedback = "已存入个人词典"
                }
                .font(.caption.weight(.semibold))
                .buttonStyle(.borderedProminent)
                .tint(YuewenTheme.Colors.sumiInk)
                .disabled(model.translationResult == nil)

                Button("摘录智库") {
                    if model.captureSelectionAsKnowledgeNode() != nil {
                        actionFeedback = "已创建带来源快照的知识节点"
                    }
                }
                .font(.caption.weight(.medium))
                .buttonStyle(.bordered)
                .tint(YuewenTheme.Colors.sageVerified)

                Button("加入记忆") {
                    if model.createMemoryCardFromSelection() != nil {
                        actionFeedback = "已纳入 FSRS 记忆队列"
                    }
                }
                .font(.caption.weight(.medium))
                .buttonStyle(.bordered)
                .tint(YuewenTheme.Colors.vermilionSeal)
            }

            if let feedback = actionFeedback {
                Text(feedback)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(YuewenTheme.Colors.sageVerified)
            }

            HStack(spacing: 6) {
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

                Spacer()

                Button(showExpanded ? "收起" : "详情") {
                    showExpanded.toggle()
                }
                .font(.caption)
            }
        }
        .padding(14)
        .frame(maxWidth: embeddedInDrawer ? .infinity : 460)
        .background(YuewenTheme.Colors.elevatedCard, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.9)
        )
        .shadow(color: Color.black.opacity(embeddedInDrawer ? 0.04 : 0.14), radius: embeddedInDrawer ? 6 : 16, y: 4)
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
                Section("跳转页面 / 章节（共 \(model.currentDocumentPageCount) 项）") {
                    Stepper("第 \(targetPageInput)", value: $targetPageInput, in: 1...max(1, model.currentDocumentPageCount))
                    Button("立即跳转") {
                        model.jumpToPage(targetPageInput - 1)
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(YuewenTheme.Colors.sumiInk)
                }

                Section("当前文档书签（\(model.currentBookmarks.count)）") {
                    if model.currentBookmarks.isEmpty {
                        Text("暂无书签，可在顶部栏点击书签图标添加。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(model.currentBookmarks.sorted(), id: \.self) { pageIdx in
                            Button("第 \(pageIdx + 1)") {
                                model.jumpToPage(pageIdx)
                                dismiss()
                            }
                        }
                    }
                }
            }
            .navigationTitle("导航与书签")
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

// MARK: - 工程诊断验证实验室（收纳在 设置 -> 工程诊断工具）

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
