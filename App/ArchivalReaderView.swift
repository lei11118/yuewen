import PDFKit
import SwiftUI

@MainActor
private final class WeakPDFViewBox {
    weak var view: PDFView?
}

/// M1 阅读态核心容器 (`ArchivalReaderView`)：
/// - 默认 100% Zero-UI 纯文档画布：无常驻顶底栏、无常驻胶囊按钮、无首页 3D 植物或装饰 Metal 管线；
/// - 仅通过**右侧边缘向内滑动手势**或 **Apple Pencil 轻捏 / 双击** 呼出工具抽屉或双层弧盘；
/// - 落笔书写或点击空白处立即回归纯静阅览态，进入时向 `DiagnosticsTracker` 登记严格生命周期隔离计数。
public struct ArchivalReaderView: View {
    @Bindable public var model: PrototypeWorkspaceModel
    public let onTapOpenDocumentPicker: () -> Void
    public let onExportPDFURL: (URL) -> Void

    @State private var screenGeometry = StageScreenGeometrySnapshot()
    @State private var pdfViewBox = WeakPDFViewBox()
    @State private var isPageScrubberOpen: Bool = false
    @State private var scrubberDraftPage: Double = 1
    @State private var directPageInput: String = ""

    private var reading: ReadingSession { model.reading }
    private var writing: WritingSession { model.writing }
    private var lookup: LookupSession { model.lookup }

    public init(
        model: PrototypeWorkspaceModel,
        onTapOpenDocumentPicker: @escaping () -> Void,
        onExportPDFURL: @escaping (URL) -> Void
    ) {
        self.model = model
        self.onTapOpenDocumentPicker = onTapOpenDocumentPicker
        self.onExportPDFURL = onExportPDFURL
    }

    private var archivalPaperColor: Color {
        let tokens = YuewenPaletteTokens.resolve(reading.activePalettePreset(isReaderActive: true))
        switch reading.activeBackdropPreset(isReaderActive: true) {
        case .deepNordicGlass:
            return tokens.groundColor
        case .rainMistSlate:
            return Color(red: 0.886, green: 0.922, blue: 0.896)
        case .warmParchmentFrost:
            return Color(red: 0.973, green: 0.937, blue: 0.882)
        case .pureFrostedWhite, .customPhoto:
            return Color(red: 0.969, green: 0.953, blue: 0.914)
        }
    }

    public var body: some View {
        GeometryReader { geo in
            ZStack {
                // 0. 零噪音静态单色衬底（零图片纹理、零 3D 植物、零 TimelineView）
                archivalPaperColor
                    .ignoresSafeArea()
                    .allowsHitTesting(false)

                // 1. 全幅无遮挡阅读/书写主场
                readerCanvasBody(viewportSize: geo.size)
                    .zIndex(0)

                // 1b. 轻量右缘内滑触发窄带（默认完全透明零视觉痕迹，位于标尺覆盖层上方接收手指左滑呼出控制台）
                if !model.isEdgeDrawerOpen {
                    rightEdgeSwipeTriggerStrip
                        .zIndex(20)
                }

                // 2. 自研无限长物理光学折射直尺覆盖层
                PhysicalRulerOverlay(
                    rulerState: Binding(
                        get: { writing.rulerState },
                        set: { writing.rulerState = $0 }
                    ),
                    snapshotSourceViewProvider: { pdfViewBox.view },
                    refreshToken: writing.canvasRevisionToken + reading.activePageIndex * 31
                )
                .zIndex(12)

                // 2b. 自定义区域框选截屏遮盖制卡覆盖层
                if writing.workspaceTool == .occlusionCapture {
                    OcclusionRegionCaptureOverlayView(
                        model: model,
                        pdfViewProvider: { pdfViewBox.view },
                        onDismiss: {
                            writing.workspaceTool = writing.previousNonEraserOrOtherTool
                        }
                    )
                    .zIndex(30)
                    .onAppear {
                        lookup.clearHoverLookup()
                        lookup.dismissActiveTranslation()
                    }
                }

                // 3. Pencil 悬停词/词组实时智能弹窗
                if let hover = lookup.hoverLookupTarget,
                   !screenGeometry.hoverPrimaryScreenRect.isEmpty,
                   !writing.arcController.machine.isPresented {
                    HoverTranslationPopupsView(
                        lookup: hover,
                        primaryScreenRect: screenGeometry.hoverPrimaryScreenRect,
                        wordScreenRects: screenGeometry.hoverWordScreenRects,
                        lastSpokenText: lookup.lastSpokenHoverText,
                        onTapSpeak: {
                            lookup.speakSelectionText(hover.spokenText, languageCode: hover.sourceLanguage)
                            lookup.lastSpokenHoverText = hover.spokenText
                        },
                        onOpenSelectionDetail: {
                            lookup.selectCustomTextSnippet(
                                hover.spokenText,
                                context: hover.contextSentence,
                                pageIndex: hover.pageIndex
                            )
                            lookup.openDetailTranslationForSelection()
                        },
                        onSaveToDictionary: { lookup.saveHoverLookupToDictionary($0) }
                    )
                    .zIndex(24)
                }

                // 4. 手指选区上方编辑条
                if let sel = lookup.activeSelection, !writing.arcController.machine.isPresented {
                    SelectionCalloutBar(
                        selectionScreenRect: screenGeometry.selectionScreenRect,
                        selectedText: sel.selectedNormalizedText,
                        onCopy: { lookup.copyCurrentSelectionToPasteboard() },
                        onTranslate: { lookup.openDetailTranslationForSelection() },
                        onEdit: { lookup.beginEditingCurrentSelection() },
                        onQuery: { lookup.queryCurrentSelection() },
                        onShare: { lookup.shareCurrentSelection() },
                        onCreateOcclusion: { _ = model.createOcclusionCardFromCurrentSelection() },
                        onSpeak: { lookup.speakSelectionText(sel.selectedNormalizedText) },
                        onDismiss: { lookup.dismissActiveTranslation() }
                    )
                    .zIndex(28)
                }

                // 5. 右缘内滑呼出控制抽屉 + 笔刷盒
                if model.isEdgeDrawerOpen {
                    edgeDrawerOverlay(viewport: geo.size)
                        .zIndex(35)
                }

                if writing.isInkDrawerOpen {
                    InkBrushMorphDrawerView(
                        writing: writing,
                        reading: reading,
                        viewport: geo.size,
                        onExportPDFURL: { _ in
                            if let url = model.exportMergedAnnotatedPDF() {
                                onExportPDFURL(url)
                            }
                        }
                    )
                    .zIndex(38)
                }

                // 6. 可自由调整大小的浮窗群与快速页码滑块
                floatingWindowsOverlay(viewport: geo.size)
                    .zIndex(42)

                if isPageScrubberOpen, reading.currentDocumentPageCount > 1 {
                    ReaderPageScrubberBar(
                        reading: reading,
                        viewport: geo.size,
                        isOpen: $isPageScrubberOpen,
                        scrubberDraftPage: $scrubberDraftPage,
                        directPageInput: $directPageInput
                    )
                    .zIndex(40)
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .scale(scale: 0.96)),
                        removal: .opacity
                    ))
                }

                if reading.isLoadingDocument {
                    hardcoverLoadingBanner(in: geo.size)
                        .zIndex(58)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }

                if let banner = lookup.selectionActionBanner {
                    Text(banner)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(YuewenTheme.Colors.primaryText)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(LiquidPuddleSurface(accentTint: YuewenTheme.Colors.swissCobalt, seed: 0x4241_4E4E))
                        .position(x: geo.size.width * 0.5, y: 42)
                        .zIndex(60)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .onAppear {
                model.diagnostics.registerArchivalReaderMount(1)
                scrubberDraftPage = Double(max(1, reading.activePageIndex + 1))
            }
            .onDisappear {
                model.diagnostics.registerArchivalReaderMount(-1)
            }
            .onChange(of: writing.rulerState.isVisible) { _, isVisible in
                writing.arcController.rulerActive = isVisible
            }
            .onChange(of: reading.currentDocumentFingerprint) { _, _ in
                isPageScrubberOpen = false
                directPageInput = ""
                scrubberDraftPage = Double(max(1, reading.activePageIndex + 1))
            }
            .onChange(of: reading.activePageIndex) { _, newPage in
                let target = Double(max(1, newPage + 1))
                if Int(scrubberDraftPage.rounded()) != Int(target) {
                    scrubberDraftPage = target
                }
            }
        }
    }

    @ViewBuilder
    private func readerCanvasBody(viewportSize: CGSize) -> some View {
        WorkspaceCanvasStageView(
            pdfConfig: IntegratedPDFWorkspaceView(
                documentURL: reading.currentPDFURL,
                documentFingerprint: reading.currentDocumentFingerprint,
                editor: writing.strokeEditor,
                diagnostics: model.diagnostics,
                toolMode: writing.effectiveToolMode,
                eraserMode: writing.eraserMode,
                eraserScreenRadius: writing.eraserScreenRadius,
                inputPolicy: writing.effectiveInputPolicy,
                brushHexColor: writing.brushHexColor,
                baseWidth: writing.baseStrokeWidth,
                geometryAssistEnabled: writing.geometryAssistEnabled,
                granularity: lookup.selectionGranularity,
                activeSelection: lookup.activeSelection,
                savedHighlights: lookup.savedHighlights,
                hoverLookup: lookup.hoverLookupTarget,
                rulerState: writing.rulerState,
                revisionToken: writing.canvasRevisionToken,
                restorePageIndex: reading.restorePageIndex,
                restoreZoomScale: reading.restoreZoomScale,
                jumpToPageToken: reading.jumpToPageToken,
                requestedPageIndex: reading.requestedPageIndex,
                zoomRequestToken: reading.zoomRequestToken,
                requestedZoomScale: reading.requestedZoomScale,
                onSelectTextAtPoint: { pageIdx, point in lookup.handleTapSelection(pageIndex: pageIdx, pagePoint: point) },
                onSelectTextRange: { pageIdx, fromPt, toPt in lookup.handleRangeSelection(pageIndex: pageIdx, from: fromPt, to: toPt, isFinal: true) },
                onSelectTextRangeLive: { pageIdx, fromPt, toPt, isFinal in lookup.handleRangeSelection(pageIndex: pageIdx, from: fromPt, to: toPt, isFinal: isFinal) },
                onAdjustSelectionEdge: { pageIdx, isStart, point, isFinal in lookup.adjustSelectionEdge(pageIndex: pageIdx, isStartEdge: isStart, to: point, isFinal: isFinal) },
                onCanvasMutated: { writing.onCanvasStrokeMutated() },
                onCommitCrossPageStrokes: { slices in writing.commitCrossPageStrokeGroup(slices) },
                onReadingStateChanged: { pageIdx, zoomScale in reading.updateReadingPosition(pageIndex: pageIdx, zoomScale: zoomScale) },
                onHoverPagePoint: { pageIdx, pt in lookup.updateHoverLookup(pageIndex: pageIdx, pagePoint: pt) },
                onHoverCleared: { lookup.clearHoverLookup() },
                onScreenGeometryChanged: { snapshot in
                    if screenGeometry != snapshot { screenGeometry = snapshot }
                },
                onVisibleViewportChanged: { clips in lookup.updateVisibleViewport(clipsByPage: clips) }
            ),
            arcController: writing.arcController,
            gesturePreferences: writing.gesturePreferences,
            hasActiveHoverLookup: { lookup.hoverLookupTarget != nil },
            onSelectArcSlot: { slot in writing.handleArcSlotSelection(slot) },
            onSelectOuterArcSlot: { outer in writing.handleOuterArcSlotSelection(outer) },
            onExecutePencilShortcut: { action, loc, bounds in writing.executePencilShortcut(action, at: loc, containerBounds: bounds) },
            onTwoFingerUndo: { writing.undoStroke() },
            onThreeFingerRedo: { writing.redoStroke() },
            onRightEdgeSwipeReveal: {
                withAnimation(YuewenMotion.fluidMorph) {
                    model.isEdgeDrawerOpen = true
                }
            },
            onWritingStrokeBegan: {
                if model.isEdgeDrawerOpen {
                    withAnimation(YuewenMotion.snappyTap) {
                        model.isEdgeDrawerOpen = false
                    }
                }
            },
            onAttachPDFView: { pdfView in
                Task { @MainActor in
                    pdfViewBox.view = pdfView
                }
            }
        )
        .frame(width: viewportSize.width, height: viewportSize.height)
    }

    private var rightEdgeSwipeTriggerStrip: some View {
        HStack(spacing: 0) {
            Spacer(minLength: 0)
            Color.black.opacity(0.001)
                .frame(width: 22)
                .contentShape(Rectangle())
                .highPriorityGesture(
                    DragGesture(minimumDistance: 6, coordinateSpace: .global)
                        .onChanged { val in
                            triggerRightEdgeRevealIfMatched(val.translation)
                        }
                        .onEnded { val in
                            triggerRightEdgeRevealIfMatched(val.translation)
                        }
                )
                .accessibilityHidden(true)
        }
        .ignoresSafeArea()
    }

    private func triggerRightEdgeRevealIfMatched(_ translation: CGSize) {
        guard !model.isEdgeDrawerOpen,
              translation.width <= -14,
              abs(translation.width) >= abs(translation.height) * 0.75 else {
            return
        }
        withAnimation(YuewenMotion.fluidMorph) {
            model.isEdgeDrawerOpen = true
        }
    }

    @ViewBuilder
    private func edgeDrawerOverlay(viewport: CGSize) -> some View {
        ZStack(alignment: .trailing) {
            Color.black.opacity(0.001)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture {
                    withAnimation(YuewenMotion.snappyTap) {
                        model.isEdgeDrawerOpen = false
                    }
                }
                .accessibilityLabel("收起右侧控制抽屉")
                .accessibilityIdentifier("edgeDrawer.dismissBackdrop")

            ReaderEdgeDrawerView(
                reading: reading,
                writing: writing,
                onCloseDrawer: {
                    withAnimation(YuewenMotion.snappyTap) { model.isEdgeDrawerOpen = false }
                },
                onReturnHome: {
                    model.isEdgeDrawerOpen = false
                    withAnimation(YuewenMotion.fluidMorph) { model.returnHome() }
                },
                onOpenPageScrubber: {
                    model.isEdgeDrawerOpen = false
                    scrubberDraftPage = Double(max(1, reading.activePageIndex + 1))
                    directPageInput = ""
                    withAnimation(YuewenMotion.snappyTap) { isPageScrubberOpen.toggle() }
                },
                onToggleInkDrawer: {
                    model.isEdgeDrawerOpen = false
                    withAnimation(YuewenMotion.fluidMorph) { writing.isInkDrawerOpen.toggle() }
                },
                onToggleRuler: {
                    withAnimation(YuewenMotion.fluidMorph) { writing.toggleRuler(in: viewport) }
                },
                onOpenDocumentPicker: {
                    model.isEdgeDrawerOpen = false
                    onTapOpenDocumentPicker()
                },
                onToggleSearch: {
                    model.isEdgeDrawerOpen = false
                    model.isSearchSheetOpen.toggle()
                },
                onToggleDictionary: {
                    model.isEdgeDrawerOpen = false
                    model.isDictionarySheetOpen.toggle()
                },
                onToggleBackdropSettings: {
                    model.isEdgeDrawerOpen = false
                    model.isBackdropSettingsOpen.toggle()
                },
                onToggleTOC: {
                    model.isEdgeDrawerOpen = false
                    model.isTOCWindowOpen.toggle()
                },
                onToggleEPUBTypography: {
                    model.isEdgeDrawerOpen = false
                    model.isEPUBTypographyOpen.toggle()
                },
                memoryDueCount: model.memory.quickDueCount(from: model.translationEngine.savedEntries),
                onToggleMemorySpace: {
                    model.isEdgeDrawerOpen = false
                    model.isMemorySpaceOpen.toggle()
                },
                onToggleOcclusionCapture: {
                    model.isEdgeDrawerOpen = false
                    writing.isInkDrawerOpen = false
                    writing.workspaceTool = (writing.workspaceTool == .occlusionCapture) ? writing.previousNonEraserOrOtherTool : .occlusionCapture
                }
            )
            .padding(.trailing, 14)
            .padding(.vertical, 28)
            .transition(.move(edge: .trailing).combined(with: .opacity))
        }
    }

    @ViewBuilder
    private func floatingWindowsOverlay(viewport: CGSize) -> some View {
        Group {
            if lookup.isDetailTranslationWindowOpen, let sel = lookup.activeSelection {
                ReaderDetailTranslationWindow(lookup: lookup, selection: sel)
            }

            if lookup.isSelectionEditSheetOpen, let sel = lookup.activeSelection {
                ReaderSelectionEditWindow(lookup: lookup, selection: sel)
            }

            if model.isSearchSheetOpen {
                ResizableFloatingWindow(
                    windowID: "search",
                    title: "检索",
                    subtitle: "DOCUMENTS & DICT",
                    minSize: CGSize(width: 340, height: 280),
                    defaultSize: YuewenMath.goldenWindowSize(width: 580),
                    initialNormalizedOrigin: CGPoint(x: 0.34, y: 0.45),
                    entranceStyle: .reticleZoom,
                    allowsBackgroundInteraction: true,
                    closeIdentifier: "search.closeBtn",
                    onClose: { model.isSearchSheetOpen = false }
                ) {
                    GlobalSearchSheet(model: model, onClose: { model.isSearchSheetOpen = false })
                }
            }

            if model.isDictionarySheetOpen {
                ResizableFloatingWindow(
                    windowID: "dictionary",
                    title: "个人词典",
                    subtitle: "GLOSSARY · φ",
                    minSize: CGSize(width: 340, height: 280),
                    defaultSize: YuewenMath.goldenWindowSize(width: 580),
                    initialNormalizedOrigin: CGPoint(x: 0.65, y: 0.48),
                    entranceStyle: .bookUnfold,
                    allowsBackgroundInteraction: true,
                    closeIdentifier: "dictionary.closeBtn",
                    onClose: { model.isDictionarySheetOpen = false }
                ) {
                    PersonalDictionarySheet(model: model)
                }
            }

            if model.isBackdropSettingsOpen {
                BackdropSettingsView(
                    model: model,
                    onOpenBackupSettings: {
                        model.isBackdropSettingsOpen = false
                        model.isBackupSettingsOpen = true
                    },
                    onClose: { model.isBackdropSettingsOpen = false }
                )
            }

            if model.isBackupSettingsOpen {
                ResizableFloatingWindow(
                    windowID: "settings",
                    title: "系统设置与安全备份",
                    subtitle: "EX LIBRIS · BACKUP",
                    minSize: CGSize(width: 380, height: 340),
                    defaultSize: YuewenMath.dinPageSize(width: 448),
                    initialNormalizedOrigin: CGPoint(x: 0.50, y: 0.50),
                    entranceStyle: .scaleFromAnchor,
                    allowsBackgroundInteraction: true,
                    closeIdentifier: "settings.closeBtn",
                    onClose: { model.isBackupSettingsOpen = false }
                ) {
                    BackupAndSettingsSheet(model: model, onClose: { model.isBackupSettingsOpen = false })
                }
            }

            if model.isTOCWindowOpen {
                ResizableFloatingWindow(
                    windowID: "readerTOC",
                    title: reading.currentMediaFormat == .epub ? "书目章回" : "文档目录",
                    subtitle: reading.currentDocumentTitle,
                    minSize: CGSize(width: 280, height: 240),
                    defaultSize: CGSize(width: 360, height: 420),
                    initialNormalizedOrigin: CGPoint(x: 0.28, y: 0.50),
                    entranceStyle: .bookUnfold,
                    allowsBackgroundInteraction: true,
                    closeIdentifier: "readerTOC.closeBtn",
                    onClose: { model.isTOCWindowOpen = false }
                ) {
                    ReaderOutlineListView(reading: reading, onClose: { model.isTOCWindowOpen = false })
                }
            }

            if model.isEPUBTypographyOpen, reading.currentMediaFormat == .epub {
                ResizableFloatingWindow(
                    windowID: "epubTypography",
                    title: "版心字号与纸温",
                    subtitle: "EPUB TYPOGRAPHY",
                    minSize: CGSize(width: 300, height: 196),
                    defaultSize: CGSize(width: 368, height: 242),
                    initialNormalizedOrigin: CGPoint(x: 0.50, y: 0.72),
                    entranceStyle: .scaleFromAnchor,
                    allowsBackgroundInteraction: true,
                    closeIdentifier: "epubTypography.closeBtn",
                    onClose: { model.isEPUBTypographyOpen = false }
                ) {
                    ReaderEPUBTypographyPanel(reading: reading)
                }
            }

            if model.isMemorySpaceOpen {
                ResizableFloatingWindow(
                    windowID: "memorySpace",
                    title: "记忆空间",
                    subtitle: "FSRS-6 · SSP-MMC · FIRe",
                    minSize: CGSize(width: 520, height: 440),
                    defaultSize: CGSize(width: 820, height: 640),
                    initialNormalizedOrigin: CGPoint(x: 0.50, y: 0.50),
                    entranceStyle: .bookUnfold,
                    allowsBackgroundInteraction: true,
                    closeIdentifier: "memorySpace.closeBtn",
                    onClose: { model.isMemorySpaceOpen = false }
                ) {
                    MemorySanctuarySpaceView(model: model, onClose: { model.isMemorySpaceOpen = false })
                }
            }
        }
    }

    @ViewBuilder
    private func hardcoverLoadingBanner(in viewport: CGSize) -> some View {
        let barShape = ArchitecturalChamferShape(topLeading: 1, topTrailing: YuewenMath.fib8, bottomTrailing: 1, bottomLeading: YuewenMath.fib5)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                    .tint(YuewenAtelierTokens.vermilionAmber)
                Text(reading.loadingStageDescription ?? "正在排印精装书页…")
                    .font(YuewenFonts.humanistUI(size: 12, weight: .semibold))
                    .foregroundStyle(YuewenAtelierTokens.warmApricotPaper)
                    .lineLimit(1)
                if let progress = reading.loadingProgress {
                    Text("\(Int((progress * 100).rounded()))%")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                }
            }
            if let progress = reading.loadingProgress {
                GeometryReader { barGeo in
                    ZStack(alignment: .leading) {
                        Rectangle().fill(YuewenAtelierTokens.warmApricotPaper.opacity(0.18))
                        Rectangle()
                            .fill(YuewenAtelierTokens.vermilionAmber)
                            .frame(width: max(8, barGeo.size.width * max(0.05, min(1.0, progress))))
                    }
                }
                .frame(height: 2.5)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .frame(width: min(320, viewport.width - 120))
        .background(
            barShape
                .fill(YuewenAtelierTokens.deepAtelierEmerald.opacity(0.96))
                .overlay(barShape.strokeBorder(YuewenAtelierTokens.vermilionAmber.opacity(0.65), lineWidth: 1.0))
                .shadow(color: Color.black.opacity(0.28), radius: 4, y: 2)
        )
        .allowsHitTesting(false)
        .position(x: viewport.width * 0.5, y: 44)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("reader.loadingBanner")
    }
}
