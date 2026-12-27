import PDFKit
import SwiftUI

@MainActor
private final class WeakPDFViewBox {
    weak var view: PDFView?
}

/// V5.0 超净全屏阅读舞台：
/// - 屏幕无常驻顶栏、无底部工具坞、无侧边抽屉，阅读面 100% 舒展干净；
/// - 仅保留一枚可自由拖动位置的「液态水滴胶囊」，轻点即向周边空间散发弹出各类常用工具（返回首页/打开资料、物理直尺、笔刷抽屉、检索/词典、背景设置、弧形工具盘）；
/// - 统一集成：跨页无压缩矢量书写、自研物理光学折射直尺、Pencil 悬停双窗/词组多窗与轻捏自动朗读、手指双击/长按选择与上方编辑工具栏。
public struct FluidReaderStageView: View {
    @Bindable public var model: PrototypeWorkspaceModel
    public let onTapOpenDocumentPicker: () -> Void
    public let onExportPDFURL: (URL) -> Void

    @State private var screenGeometry = StageScreenGeometrySnapshot()
    @State private var pdfViewBox = WeakPDFViewBox()

    // 可自由移动的液态胶囊坐标 & 拖曳粘性剪切
    @State private var capsulePosition: CGPoint?
    @GestureState private var capsuleDragTranslation: CGSize = .zero

    // 可移动笔刷/墨迹抽屉坐标 & 硬质->液态转变态
    @State private var inkDrawerOffset: CGSize = .zero
    @GestureState private var inkDrawerDrag: CGSize = .zero
    @State private var inkDrawerMorphProgress: CGFloat = 0.96
    @State private var capsuleRippleDate: Date?
    @State private var inkDrawerRippleDate: Date?

    // 快速页码滑动与书签跳转条状态
    @State private var isPageScrubberOpen: Bool = false
    @State private var scrubberDraftPage: Double = 1
    @State private var directPageInput: String = ""

    public init(
        model: PrototypeWorkspaceModel,
        onTapOpenDocumentPicker: @escaping () -> Void,
        onExportPDFURL: @escaping (URL) -> Void
    ) {
        self.model = model
        self.onTapOpenDocumentPicker = onTapOpenDocumentPicker
        self.onExportPDFURL = onExportPDFURL
    }

    public var body: some View {
        GeometryReader { geo in
            ZStack {
                // 1. 全幅无遮挡阅读/书写主场
                readerCanvasBody(viewportSize: geo.size)
                    .zIndex(0)

                // 1b. 三档护眼纸温滤镜（默认日光素杏为零叠色，暮纸羊皮/深夜墨翠轻柔护眼且 100% 透传触控）
                paperWarmthOverlay
                    .zIndex(4)

                // 2. 自研无限长物理光学折射直尺覆盖层 + 专注行聚光带（1指拖拽、2指旋转并在两指中间显示角度水滴徽章）
                PhysicalRulerOverlay(
                    rulerState: $model.rulerState,
                    snapshotSourceViewProvider: { pdfViewBox.view },
                    refreshToken: model.canvasRevisionToken + model.activePageIndex * 31,
                    isSpotlightEnabled: $model.isLineSpotlightEnabled,
                    spotlightVerticalRatio: $model.spotlightVerticalRatio,
                    showsSpotlightToggle: true
                )
                .zIndex(12)

                // 3. Pencil 悬停词/词组实时智能弹窗（单词：上下两小窗；词组：逐词小窗 + 统领大窗）
                if let hover = model.hoverLookupTarget,
                   !screenGeometry.hoverPrimaryScreenRect.isEmpty,
                   !model.arcController.machine.isPresented {
                    HoverTranslationPopupsView(
                        lookup: hover,
                        primaryScreenRect: screenGeometry.hoverPrimaryScreenRect,
                        wordScreenRects: screenGeometry.hoverWordScreenRects,
                        lastSpokenText: model.lastSpokenHoverText,
                        onTapSpeak: {
                            model.speakSelectionText(hover.spokenText, languageCode: hover.sourceLanguage)
                            model.lastSpokenHoverText = hover.spokenText
                        },
                        onOpenSelectionDetail: {
                            model.selectCustomTextSnippet(
                                hover.spokenText,
                                context: hover.contextSentence,
                                pageIndex: hover.pageIndex
                            )
                            model.openDetailTranslationForSelection()
                        },
                        onSaveToDictionary: { model.saveHoverLookupToDictionary($0) }
                    )
                    .zIndex(24)
                }

                // 4. 手指长按或双击选中文字后的上方自由操作条（复制 · 翻译 · 编辑 · 查询 · 共享）
                if let sel = model.activeSelection, !model.arcController.machine.isPresented {
                    SelectionCalloutBar(
                        selectionScreenRect: screenGeometry.selectionScreenRect,
                        selectedText: sel.selectedNormalizedText,
                        onCopy: { model.copyCurrentSelectionToPasteboard() },
                        onTranslate: { model.openDetailTranslationForSelection() },
                        onEdit: { model.beginEditingCurrentSelection() },
                        onQuery: { model.queryCurrentSelection() },
                        onShare: { model.shareCurrentSelection() },
                        onSpeak: { model.speakSelectionText(sel.selectedNormalizedText) },
                        onDismiss: { model.dismissActiveTranslation() }
                    )
                    .zIndex(28)
                }

                // 5. 唯一的液态水滴效果胶囊 + 点击后向外散发弹出的工具花瓣 + 可演变笔刷抽屉
                movableCapsuleAndRadialPetals(in: geo.size)
                    .zIndex(35)

                if model.isInkDrawerOpen {
                    inkBrushMorphDrawer(in: geo.size)
                        .zIndex(38)
                }

                // 6. 所有可自由拖动、自由调整大小的液态浮窗群
                if model.isDetailTranslationWindowOpen, let sel = model.activeSelection {
                    detailTranslationFloatingWindow(for: sel)
                        .zIndex(42)
                }

                if model.isSelectionEditSheetOpen, let sel = model.activeSelection {
                    selectionEditFloatingWindow(for: sel)
                        .zIndex(44)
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
                    .zIndex(46)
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
                    .zIndex(48)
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
                    .zIndex(50)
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
                    .zIndex(52)
                }

                if model.isTOCWindowOpen {
                    ResizableFloatingWindow(
                        windowID: "readerTOC",
                        title: model.currentMediaFormat == .epub ? "书目章回" : "文档目录",
                        subtitle: model.currentDocumentTitle,
                        minSize: CGSize(width: 280, height: 240),
                        defaultSize: CGSize(width: 360, height: 420),
                        initialNormalizedOrigin: CGPoint(x: 0.28, y: 0.50),
                        entranceStyle: .bookUnfold,
                        allowsBackgroundInteraction: true,
                        closeIdentifier: "readerTOC.closeBtn",
                        onClose: { model.isTOCWindowOpen = false }
                    ) {
                        readerOutlineListView
                    }
                    .zIndex(54)
                }

                if model.isEPUBTypographyOpen, model.currentMediaFormat == .epub {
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
                        epubTypographyPanel
                    }
                    .zIndex(55)
                }

                // 6b. 丝带双位书签快速回溯角标（仅在已钉住丝带且胶囊收起时轻栖右上角，绝不遮挡左上角 Showcase Harness）
                if !model.isCapsuleExpanded, let primaryPage = model.ribbonPrimaryPageIndex {
                    collapsedRibbonPeekTab(primaryPage: primaryPage, viewport: geo.size)
                        .zIndex(34)
                }

                // 6b-2. 阅读器快速页码滑块与书签快跳栏
                if isPageScrubberOpen, model.currentDocumentPageCount > 1 {
                    pageJumpScrubberBar(in: geo.size)
                        .zIndex(39)
                        .transition(.asymmetric(
                            insertion: .opacity.combined(with: .scale(scale: 0.96)),
                            removal: .opacity
                        ))
                }

                // 6c. 精装书卷非阻塞加载过渡条（仅当后台解析/渲染重排版进行中显示）
                if model.isLoadingDocument {
                    hardcoverLoadingBanner(in: geo.size)
                        .zIndex(58)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }

                // 7. 轻量操作反馈液态小提示
                if let banner = model.selectionActionBanner {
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
            .onChange(of: model.rulerState.isVisible) { _, isVisible in
                model.arcController.rulerActive = isVisible
            }
            .onChange(of: model.isInkDrawerOpen) { _, isOpen in
                if isOpen {
                    inkDrawerMorphProgress = 0.0
                    inkDrawerRippleDate = Date()
                    withAnimation(YuewenMotion.windowPresent) {
                        inkDrawerMorphProgress = 0.96
                    }
                }
            }
            .onChange(of: model.isCapsuleExpanded) { _, expanded in
                if !expanded && isPageScrubberOpen {
                    withAnimation(YuewenMotion.snappyTap) {
                        isPageScrubberOpen = false
                    }
                }
            }
            .onChange(of: model.currentDocumentFingerprint) { _, _ in
                isPageScrubberOpen = false
                directPageInput = ""
                scrubberDraftPage = Double(max(1, model.activePageIndex + 1))
            }
            .onChange(of: model.activePageIndex) { _, newPage in
                let target = Double(max(1, newPage + 1))
                if Int(scrubberDraftPage.rounded()) != Int(target) {
                    scrubberDraftPage = target
                }
            }
        }
    }

    // MARK: - 主文档阅读画布（PDF 与 EPUB 完全统一走同一矢量舞台与全部 Pencil/擦除/直尺/弧盘能力）

    @ViewBuilder
    private func readerCanvasBody(viewportSize: CGSize) -> some View {
        WorkspaceCanvasStageView(
            pdfConfig: IntegratedPDFWorkspaceView(
                documentURL: model.currentPDFURL,
                documentFingerprint: model.currentDocumentFingerprint,
                editor: model.strokeEditor,
                diagnostics: model.diagnostics,
                toolMode: model.effectiveToolMode,
                eraserMode: model.eraserMode,
                eraserScreenRadius: model.eraserScreenRadius,
                inputPolicy: model.effectiveInputPolicy,
                brushHexColor: model.brushHexColor,
                baseWidth: model.baseStrokeWidth,
                geometryAssistEnabled: model.geometryAssistEnabled,
                granularity: model.selectionGranularity,
                activeSelection: model.activeSelection,
                savedHighlights: model.savedHighlights,
                hoverLookup: model.hoverLookupTarget,
                rulerState: model.rulerState,
                revisionToken: model.canvasRevisionToken,
                restorePageIndex: model.restorePageIndex,
                restoreZoomScale: model.restoreZoomScale,
                jumpToPageToken: model.jumpToPageToken,
                requestedPageIndex: model.requestedPageIndex,
                zoomRequestToken: model.zoomRequestToken,
                requestedZoomScale: model.requestedZoomScale,
                onSelectTextAtPoint: { pageIdx, point in
                    model.handleTapSelection(pageIndex: pageIdx, pagePoint: point)
                },
                onSelectTextRange: { pageIdx, fromPt, toPt in
                    model.handleRangeSelection(pageIndex: pageIdx, from: fromPt, to: toPt, isFinal: true)
                },
                onSelectTextRangeLive: { pageIdx, fromPt, toPt, isFinal in
                    model.handleRangeSelection(pageIndex: pageIdx, from: fromPt, to: toPt, isFinal: isFinal)
                },
                onAdjustSelectionEdge: { pageIdx, isStart, point, isFinal in
                    model.adjustSelectionEdge(pageIndex: pageIdx, isStartEdge: isStart, to: point, isFinal: isFinal)
                },
                onCanvasMutated: {
                    model.onCanvasStrokeMutated()
                },
                onCommitCrossPageStrokes: { slices in
                    model.commitCrossPageStrokeGroup(slices)
                },
                onReadingStateChanged: { pageIdx, zoomScale in
                    model.updateReadingPosition(pageIndex: pageIdx, zoomScale: zoomScale)
                },
                onHoverPagePoint: { pageIdx, pt in
                    model.updateHoverLookup(pageIndex: pageIdx, pagePoint: pt)
                },
                onHoverCleared: {
                    model.clearHoverLookup()
                },
                onScreenGeometryChanged: { snapshot in
                    if screenGeometry != snapshot {
                        screenGeometry = snapshot
                    }
                },
                onVisibleViewportChanged: { clips in
                    model.updateVisibleViewport(clipsByPage: clips)
                }
            ),
            arcController: model.arcController,
            gesturePreferences: model.gesturePreferences,
            hasActiveHoverLookup: { model.hoverLookupTarget != nil },
            onSelectArcSlot: { slot in
                model.handleArcSlotSelection(slot)
            },
            onSelectOuterArcSlot: { outer in
                model.handleOuterArcSlotSelection(outer)
            },
            onExecutePencilShortcut: { action, loc, bounds in
                model.executePencilShortcut(action, at: loc, containerBounds: bounds)
            },
            onTwoFingerUndo: {
                model.undoStroke()
            },
            onThreeFingerRedo: {
                model.redoStroke()
            },
            onAttachPDFView: { pdfView in
                Task { @MainActor in
                    pdfViewBox.view = pdfView
                }
            }
        )
        .frame(width: viewportSize.width, height: viewportSize.height)
    }

    // MARK: - 可自由移动的液态水滴胶囊 + 点击向外散发工具花瓣

    @ViewBuilder
    private func movableCapsuleAndRadialPetals(in viewport: CGSize) -> some View {
        let defaultPos = CGPoint(x: viewport.width - 42, y: viewport.height - 44)
        let saved = capsulePosition ?? defaultPos
        let minEdgeX: CGFloat = model.isCapsuleExpanded ? 188 : 34
        let minEdgeY: CGFloat = model.isCapsuleExpanded ? 46 : 36
        let livePos = CGPoint(
            x: max(minEdgeX, min(viewport.width - minEdgeX, saved.x + capsuleDragTranslation.width)),
            y: max(minEdgeY, min(viewport.height - minEdgeY, saved.y + capsuleDragTranslation.height))
        )

        // 根据胶囊所在屏幕象限朝内侧扇形展开 7 枚无碰撞棱角切片（移除跨X的重叠旧按钮，绝不互叠且高于底栏）
        let isNearRight = livePos.x > viewport.width * 0.52
        let isNearBottom = livePos.y > viewport.height * 0.48
        let centerDeg: Double = {
            if isNearBottom {
                return isNearRight ? -132.0 : -48.0
            } else {
                return isNearRight ? 132.0 : 48.0
            }
        }()

        let petalSpecs: [(id: String, title: String, icon: String, active: Bool, action: () -> Void)] = [
            ("home", "返回书斋", "house", false, {
                model.isCapsuleExpanded = false
                withAnimation(YuewenMotion.sunflowerGlide) {
                    model.returnHome()
                }
            }),
            ("ruler", "直尺", "ruler", model.rulerState.isVisible, {
                withAnimation(YuewenMotion.fluidMorph) {
                    model.toggleRuler(in: viewport)
                }
            }),
            ("ink", "笔刷盒", "paintbrush.pointed", model.isInkDrawerOpen, {
                model.isCapsuleExpanded = false
                withAnimation(YuewenMotion.fluidMorph) {
                    model.isInkDrawerOpen.toggle()
                }
            }),
            ("openFile", "打开资料", "folder.badge.plus", false, {
                model.isCapsuleExpanded = false
                onTapOpenDocumentPicker()
            }),
            ("search", "检索", "magnifyingglass", model.isSearchSheetOpen, {
                model.isCapsuleExpanded = false
                model.isSearchSheetOpen.toggle()
            }),
            ("dict", "词典", "character.book.closed", model.isDictionarySheetOpen, {
                model.isCapsuleExpanded = false
                model.isDictionarySheetOpen.toggle()
            }),
            ("backdrop", "背景/设置", "photo.artframe", model.isBackdropSettingsOpen, {
                model.isCapsuleExpanded = false
                model.isBackdropSettingsOpen.toggle()
            })
        ]

        ZStack {
            if model.isCapsuleExpanded {
                // 轻点胶囊以外任意处平滑收回发散的工具组
                Color.black.opacity(0.001)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture {
                        withAnimation(YuewenMotion.fluidMorph) {
                            model.isCapsuleExpanded = false
                        }
                    }
                    .accessibilityLabel("收起悬浮胶囊工具")
                    .accessibilityIdentifier("capsule.dismissBackdrop")
            }

            // 斐波那契辐射棱角工具切片（随核心书签角标方向向内优雅绽开，摒弃果冻大圆角）
            ZStack(alignment: .topLeading) {
                Color.clear
                    .frame(width: viewport.width, height: viewport.height)
                    .allowsHitTesting(false)

                let waferShape = ArchitecturalChamferShape(
                    topLeading: 1,
                    topTrailing: model.isCapsuleExpanded ? YuewenMath.fib13 : YuewenMath.fib8,
                    bottomTrailing: 1,
                    bottomLeading: model.isCapsuleExpanded ? YuewenMath.fib8 : YuewenMath.fib5
                )

                capsulePillBody
                    .background(
                        waferShape
                            .fill(YuewenTheme.Colors.porcelainSurface.opacity(model.isCapsuleExpanded ? 0.96 : 0.90))
                            .overlay(
                                waferShape.strokeBorder(YuewenTheme.Colors.sunflowerGold.opacity(0.68), lineWidth: 1.05)
                            )
                            .shadow(color: Color.black.opacity(0.28), radius: 2, x: 1, y: 2)
                    )
                    .opacity(model.isCapsuleExpanded || capsuleDragTranslation != .zero ? 1.0 : 0.85)
                    .gesture(
                        DragGesture(minimumDistance: 6)
                            .updating($capsuleDragTranslation) { val, state, _ in
                                state = val.translation
                            }
                            .onEnded { val in
                                let clampX: CGFloat = model.isCapsuleExpanded ? 188 : 34
                                let clampY: CGFloat = model.isCapsuleExpanded ? 46 : 36
                                let nx = max(clampX, min(viewport.width - clampX, saved.x + val.translation.width))
                                let ny = max(clampY, min(viewport.height - clampY, saved.y + val.translation.height))
                                capsuleRippleDate = Date()
                                withAnimation(YuewenMotion.gentleSettle) {
                                    capsulePosition = CGPoint(x: nx, y: ny)
                                }
                            }
                    )
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("reader.capsule")
                    .alignmentGuide(.leading) { d in -(livePos.x - d.width * 0.5) }
                    .alignmentGuide(.top) { d in -(livePos.y - d.height * 0.5) }

                if model.isCapsuleExpanded {
                    let tileShape = ArchitecturalChamferShape(
                        topLeading: 0,
                        topTrailing: YuewenMath.fib8,
                        bottomTrailing: 0,
                        bottomLeading: YuewenMath.fib5
                    )
                    ForEach(Array(petalSpecs.enumerated()), id: \.element.id) { idx, spec in
                        // 内圈 3 枚 [0,1,2]（半径 108pt，步进 44°）；外圈 4 枚 [3,4,5,6]（半径 186pt，步进 36°），保证零重合且完全避开底部状态胶囊
                        let isInnerRing = idx < 3
                        let ringRadius: Double = isInnerRing ? 108.0 : 186.0
                        let offsetAngleDeg: Double = {
                            if isInnerRing {
                                return centerDeg + Double(idx - 1) * 44.0
                            } else {
                                return centerDeg + (Double(idx - 3) - 1.5) * 36.0
                            }
                        }()
                        let rad = offsetAngleDeg * .pi / 180.0
                        let verticalBias: CGFloat = isNearBottom ? -58 : 58
                        let rawX = livePos.x + cos(rad) * (ringRadius * 1.18)
                        let rawY = (livePos.y + verticalBias) + sin(rad) * ringRadius
                        let px = max(44, min(viewport.width - 44, rawX))
                        let py = max(42, min(viewport.height - (isNearBottom ? 76 : 42), rawY))

                        Button(action: spec.action) {
                            VStack(spacing: 3) {
                                Image(systemName: spec.icon)
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .foregroundStyle(spec.active ? YuewenTheme.Colors.deskBackground : YuewenTheme.Colors.sunflowerGold)
                                Text(spec.title)
                                    .font(YuewenFonts.humanistUI(size: 9.5, weight: .bold))
                                    .foregroundStyle(spec.active ? YuewenTheme.Colors.deskBackground : YuewenTheme.Colors.primaryText)
                                    .lineLimit(1)
                            }
                            .frame(width: 62, height: 48)
                            .background(
                                tileShape
                                    .fill(spec.active ? YuewenTheme.Colors.sunflowerGold : YuewenTheme.Colors.porcelainSurface)
                                    .overlay(
                                        tileShape.strokeBorder(
                                            spec.active ? YuewenTheme.Colors.primaryText : YuewenTheme.Colors.strongBorder,
                                            lineWidth: 1.05
                                        )
                                    )
                                    .shadow(color: Color.black.opacity(0.24), radius: 2, x: 1, y: 1.5)
                            )
                            .contentShape(tileShape)
                        }
                        .buttonStyle(.plain)
                        .transition(.asymmetric(
                            insertion: .scale(scale: 0.4).combined(with: .opacity),
                            removal: .opacity
                        ))
                        .animation(YuewenMotion.fluidMorph.delay(Double(idx) * 0.018), value: model.isCapsuleExpanded)
                        .accessibilityLabel(spec.title)
                        .accessibilityIdentifier("capsule.petal.\(spec.id)")
                        .offset(x: px - 31, y: py - 24)
                    }
                }
            }
            .frame(width: viewport.width, height: viewport.height, alignment: .topLeading)
        }
    }

    @ViewBuilder
    private var capsulePillBody: some View {
        if model.isCapsuleExpanded {
            // 将展开态内部按钮拆为同级兄弟节点，避免 SwiftUI 嵌套 Button 吞点击或合并无障碍标识
            HStack(spacing: 6) {
                Button {
                    capsuleRippleDate = Date()
                    withAnimation(YuewenMotion.fluidMorph) {
                        model.isCapsuleExpanded = false
                    }
                } label: {
                    HStack(spacing: 8) {
                        RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                            .fill(inkSwiftColor(hex: model.brushHexColor))
                            .frame(width: 11, height: 11)
                            .overlay(RoundedRectangle(cornerRadius: 3.5, style: .continuous).strokeBorder(Color.white, lineWidth: 1.4))

                        Text(shortDocumentName)
                            .font(.system(size: 12.5, weight: .bold))
                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                            .lineLimit(1)
                    }
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("收起阅读工具")

                Button {
                    scrubberDraftPage = Double(max(1, model.activePageIndex + 1))
                    directPageInput = ""
                    withAnimation(YuewenMotion.snappyTap) {
                        isPageScrubberOpen.toggle()
                    }
                } label: {
                    Text("\(model.activePageIndex + 1)/\(max(1, model.currentDocumentPageCount))")
                        .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(isPageScrubberOpen ? YuewenAtelierTokens.vermilionAmber : YuewenTheme.Colors.botanicalEmerald)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(
                            ArchitecturalChamferShape(uniform: 3)
                                .fill(isPageScrubberOpen ? YuewenTheme.Colors.sunflowerGold.opacity(0.20) : Color.clear)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("页码跳转与书签定位")
                .accessibilityIdentifier("reader.pageScrubberBtn")

                Button {
                    model.toggleCurrentPageBookmark()
                } label: {
                    Image(systemName: model.currentBookmarks.contains(model.activePageIndex) ? "bookmark.fill" : "bookmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(model.currentBookmarks.contains(model.activePageIndex) ? YuewenTheme.Colors.sunflowerGold : YuewenTheme.Colors.secondaryText)
                        .frame(minWidth: 28, minHeight: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("书签")
                .accessibilityIdentifier("reader.bookmarkBtn")

                Button {
                    model.toggleRibbonPeekJump()
                } label: {
                    let hasRibbon = (model.ribbonPrimaryPageIndex != nil)
                    Image(systemName: hasRibbon ? "bookmark.circle.fill" : "bookmark.circle")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(hasRibbon ? YuewenAtelierTokens.vermilionAmber : YuewenTheme.Colors.secondaryText)
                        .frame(minWidth: 28, minHeight: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .simultaneousGesture(
                    LongPressGesture(minimumDuration: 0.45).onEnded { _ in
                        model.pinCurrentPageAsPrimaryRibbon()
                    }
                )
                .accessibilityLabel(model.ribbonPrimaryPageIndex == nil ? "钉住丝带双位书签" : "丝带双位快速跳转")
                .accessibilityIdentifier("reader.ribbon.peek")

                if !model.pdfOutlineItems.isEmpty {
                    Button {
                        model.isCapsuleExpanded = false
                        model.isTOCWindowOpen.toggle()
                    } label: {
                        Image(systemName: "list.bullet.indent")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                            .frame(minWidth: 28, minHeight: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("目录")
                    .accessibilityIdentifier("reader.tocBtn")
                }

                if model.currentMediaFormat == .epub {
                    Button {
                        model.isCapsuleExpanded = false
                        model.isEPUBTypographyOpen.toggle()
                    } label: {
                        Image(systemName: "textformat.size")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                            .frame(minWidth: 28, minHeight: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("字号与字体")
                    .accessibilityIdentifier("epub.typographyToggle")
                }

                Button {
                    capsuleRippleDate = Date()
                    withAnimation(YuewenMotion.fluidMorph) {
                        model.isCapsuleExpanded = false
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: model.workspaceTool.iconName)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)

                        Image(systemName: "xmark")
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(YuewenTheme.Colors.botanicalEmerald)
                    }
                    .frame(minWidth: 28, minHeight: 28)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("关闭工具胶囊")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        } else {
            Button {
                capsuleRippleDate = Date()
                withAnimation(YuewenMotion.fluidMorph) {
                    model.isCapsuleExpanded = true
                }
            } label: {
                // 超净书页角标：无文字标题/页码遮挡，保持真书阅读纯粹感
                Image(systemName: "leaf")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(YuewenTheme.Colors.sunflowerGold)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("展开阅读工具")
        }
    }

    private var shortDocumentName: String {
        let raw = model.currentDocumentTitle
        return raw.count <= 10 ? raw : String(raw.prefix(9)) + "…"
    }

    // MARK: - 快速页码滑块与书签快跳条

    private struct ScrubberQuickJumpItem: Identifiable {
        let id: String
        let targetPage: Int
    }

    private var scrubberPanelShape: ArchitecturalChamferShape {
        ArchitecturalChamferShape(
            topLeading: 1,
            topTrailing: YuewenMath.fib13,
            bottomTrailing: 1,
            bottomLeading: YuewenMath.fib8
        )
    }

    private var scrubberChipShape: ArchitecturalChamferShape {
        ArchitecturalChamferShape(topLeading: 0, topTrailing: 4, bottomTrailing: 0, bottomLeading: 3)
    }

    private func pageJumpScrubberBar(in viewport: CGSize) -> some View {
        let total = max(1, model.currentDocumentPageCount)
        let currentOneBased = max(1, min(total, Int(scrubberDraftPage.rounded())))
        let pct = Int((Double(currentOneBased) / Double(total) * 100.0).rounded())
        let defaultPos = CGPoint(x: viewport.width - 42, y: viewport.height - 44)
        let saved = capsulePosition ?? defaultPos
        let isCapsuleNearBottom = saved.y > viewport.height * 0.48
        let barY = isCapsuleNearBottom
            ? max(88, min(140, viewport.height * 0.16))
            : min(viewport.height - 104, viewport.height * 0.84)
        let barWidth = min(430, max(300, viewport.width - 40))

        return scrubberPanelBody(total: total, currentOneBased: currentOneBased, pct: pct)
            .padding(14)
            .frame(width: barWidth)
            .background(scrubberPanelBackground)
            .position(x: viewport.width * 0.5, y: barY)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("reader.pageScrubberBar")
    }

    private var scrubberPanelBackground: some View {
        let shape = scrubberPanelShape
        return shape
            .fill(YuewenTheme.Colors.porcelainSurface.opacity(0.96))
            .overlay(shape.strokeBorder(YuewenTheme.Colors.sunflowerGold.opacity(0.68), lineWidth: 1.05))
            .shadow(color: Color.black.opacity(0.28), radius: 5, x: 1, y: 3)
    }

    private func scrubberPanelBody(total: Int, currentOneBased: Int, pct: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            scrubberHeaderRow(currentOneBased: currentOneBased, total: total, pct: pct)
            scrubberPageSlider(total: total)
            scrubberQuickJumpRow(currentOneBased: currentOneBased, total: total)
            if !model.currentBookmarks.isEmpty {
                scrubberBookmarksStrip(bookmarks: model.currentBookmarks.sorted())
            }
        }
    }

    private func scrubberHeaderRow(currentOneBased: Int, total: Int, pct: Int) -> some View {
        HStack(spacing: 8) {
            Rectangle()
                .fill(YuewenTheme.Colors.sunflowerGold)
                .frame(width: 14, height: 3)
            Text("第 \(currentOneBased) / \(total) 页")
                .font(YuewenFonts.displaySerif(size: 13.5, bold: true))
                .foregroundStyle(YuewenTheme.Colors.primaryText)
            Text("\(pct)%")
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
            Spacer()
            Button {
                withAnimation(YuewenMotion.snappyTap) {
                    isPageScrubberOpen = false
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(YuewenTheme.Colors.primaryText)
                    .frame(width: 30, height: 30)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关闭页码滑块")
            .accessibilityIdentifier("reader.pageScrubber.closeBtn")
        }
    }

    private func scrubberPageSlider(total: Int) -> some View {
        Slider(
            value: $scrubberDraftPage,
            in: 1...Double(total),
            step: 1
        )
        .tint(YuewenTheme.Colors.sunflowerGold)
        .onChange(of: scrubberDraftPage) { _, newVal in
            let targetZeroBased = max(0, min(total - 1, Int(newVal.rounded()) - 1))
            if targetZeroBased != model.activePageIndex {
                model.jumpToPage(targetZeroBased)
            }
        }
    }

    private func scrubberQuickJumpRow(currentOneBased: Int, total: Int) -> some View {
        let items: [ScrubberQuickJumpItem] = [
            ScrubberQuickJumpItem(id: "首页", targetPage: 0),
            ScrubberQuickJumpItem(id: "-10", targetPage: max(0, model.activePageIndex - 10)),
            ScrubberQuickJumpItem(id: "+10", targetPage: min(total - 1, model.activePageIndex + 10)),
            ScrubberQuickJumpItem(id: "末页", targetPage: total - 1)
        ]
        let chipShape = scrubberChipShape

        return HStack(spacing: 6) {
            ForEach(items) { item in
                scrubberQuickJumpButton(item: item, chipShape: chipShape)
            }

            Spacer(minLength: 4)

            TextField("页码", text: $directPageInput)
                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(YuewenTheme.Colors.primaryText)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.center)
                .frame(width: 54)
                .padding(.vertical, 4)
                .background(
                    chipShape
                        .fill(YuewenTheme.Colors.botanicalVeil.opacity(0.72))
                        .overlay(chipShape.strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.9))
                )
                .accessibilityIdentifier("reader.pageJumpField")

            Button {
                let parsed = Int(directPageInput.trimmingCharacters(in: .whitespacesAndNewlines)) ?? currentOneBased
                let clamped = max(1, min(total, parsed))
                scrubberDraftPage = Double(clamped)
                model.jumpToPage(clamped - 1)
                directPageInput = ""
            } label: {
                Text("跳转")
                    .font(YuewenFonts.humanistUI(size: 11, weight: .bold))
                    .foregroundStyle(YuewenTheme.Colors.deskBackground)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(chipShape.fill(YuewenTheme.Colors.sunflowerGold))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("reader.pageJumpConfirmBtn")
        }
    }

    private func scrubberQuickJumpButton(item: ScrubberQuickJumpItem, chipShape: ArchitecturalChamferShape) -> some View {
        Button {
            scrubberDraftPage = Double(item.targetPage + 1)
            model.jumpToPage(item.targetPage)
        } label: {
            Text(item.id)
                .font(YuewenFonts.humanistUI(size: 11, weight: .semibold))
                .foregroundStyle(YuewenTheme.Colors.primaryText)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(
                    chipShape
                        .fill(YuewenTheme.Colors.botanicalVeil.opacity(0.85))
                        .overlay(chipShape.strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.9))
                )
        }
        .buttonStyle(.plain)
    }

    private func scrubberBookmarksStrip(bookmarks: [Int]) -> some View {
        let chipShape = scrubberChipShape
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(bookmarks, id: \.self) { idx in
                    scrubberBookmarkButton(pageIndex: idx, chipShape: chipShape)
                }
            }
        }
    }

    private func scrubberBookmarkButton(pageIndex: Int, chipShape: ArchitecturalChamferShape) -> some View {
        let isCurrent = (pageIndex == model.activePageIndex)
        let fgColor: Color = isCurrent ? YuewenTheme.Colors.deskBackground : YuewenTheme.Colors.sunflowerGold
        let fillColor: Color = isCurrent ? YuewenTheme.Colors.sunflowerGold : YuewenTheme.Colors.botanicalVeil.opacity(0.75)

        return Button {
            scrubberDraftPage = Double(pageIndex + 1)
            model.jumpToPage(pageIndex)
        } label: {
            Text("★ P.\(pageIndex + 1)")
                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                .foregroundStyle(fgColor)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    chipShape
                        .fill(fillColor)
                        .overlay(chipShape.strokeBorder(YuewenTheme.Colors.sunflowerGold.opacity(0.55), lineWidth: 0.85))
                )
        }
        .buttonStyle(.plain)
    }

    // MARK: - 笔型/墨色与硬质→液态真实形变浮盒

    @ViewBuilder
    private func inkBrushMorphDrawer(in viewport: CGSize) -> some View {
        let brushes: [WorkspaceTool] = [
            .neutralPen, .fountainPen, .brushPen, .graphitePencil, .highlighter, .eraser, .lasso, .readSelect
        ]
        let isDragging = inkDrawerDrag != .zero
        let activeMorph: CGFloat = isDragging ? 1.0 : inkDrawerMorphProgress

        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Rectangle()
                    .fill(YuewenTheme.Colors.sunflowerGold)
                    .frame(width: 18, height: 3)
                Text("书写笔型与导出")
                    .font(YuewenFonts.displaySerif(size: 13, bold: true))
                    .foregroundStyle(YuewenTheme.Colors.primaryText)
                Spacer()
                Button {
                    withAnimation(YuewenMotion.windowPresent) {
                        model.isInkDrawerOpen = false
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(YuewenTheme.Colors.primaryText)
                        .frame(width: 36, height: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("关闭笔盒")
                .accessibilityIdentifier("ink.closeBtn")
            }

            // 全套多笔型选择栏（锋利切角槽）
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    let chipShape = ArchitecturalChamferShape(topLeading: 0, topTrailing: 5, bottomTrailing: 0, bottomLeading: 3)
                    ForEach(brushes) { tool in
                        let selected = (model.workspaceTool == tool)
                        Button {
                            model.workspaceTool = tool
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: tool.iconName)
                                    .font(.system(size: 11.5, weight: .semibold))
                                Text(tool.title)
                                    .font(YuewenFonts.humanistUI(size: 11.5, weight: selected ? .bold : .medium))
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                            .foregroundStyle(selected ? YuewenTheme.Colors.deskBackground : YuewenTheme.Colors.primaryText)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5.5)
                            .background(
                                chipShape
                                    .fill(selected ? YuewenTheme.Colors.sunflowerGold : YuewenTheme.Colors.botanicalVeil)
                                    .overlay(
                                        chipShape.strokeBorder(
                                            selected ? YuewenTheme.Colors.primaryText : YuewenTheme.Colors.hairlineBorder,
                                            lineWidth: 0.9
                                        )
                                    )
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("ink.tool.\(tool.rawValue)")
                    }
                }
            }

            HStack(spacing: 12) {
                // 墨色方块签
                HStack(spacing: 6) {
                    ForEach(PrototypeWorkspaceModel.availableInkColors, id: \.hex) { item in
                        let active = model.brushHexColor.caseInsensitiveCompare(item.hex) == .orderedSame
                        Button {
                            model.brushHexColor = item.hex
                        } label: {
                            Rectangle()
                                .fill(inkSwiftColor(hex: item.hex))
                                .frame(width: active ? 22 : 18, height: active ? 22 : 18)
                                .overlay(
                                    Rectangle().strokeBorder(active ? YuewenTheme.Colors.sunflowerGold : YuewenTheme.Colors.strongBorder, lineWidth: active ? 2.0 : 1.0)
                                )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(item.name)
                    }
                }

                Divider().frame(height: 18)

                // 线宽三挡
                HStack(spacing: 4) {
                    let wShape = ArchitecturalChamferShape(topLeading: 0, topTrailing: 4, bottomTrailing: 0, bottomLeading: 2)
                    ForEach(PrototypeWorkspaceModel.availableStrokeWeights, id: \.name) { w in
                        let active = abs(model.baseStrokeWidth - w.width) < 0.2
                        Button(w.name) {
                            model.baseStrokeWidth = w.width
                        }
                        .font(YuewenFonts.humanistUI(size: 11, weight: active ? .bold : .medium))
                        .foregroundStyle(active ? YuewenTheme.Colors.deskBackground : YuewenTheme.Colors.primaryText)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            wShape
                                .fill(active ? YuewenTheme.Colors.sunflowerGold : YuewenTheme.Colors.botanicalVeil)
                                .overlay(wShape.strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.8))
                        )
                        .buttonStyle(.plain)
                    }
                }

                Spacer(minLength: 4)

                // 撤销 / 重做 / 规整 / 导出
                Button { model.undoStroke() } label: {
                    Image(systemName: "arrow.uturn.backward")
                }
                .disabled(!model.strokeEditor.canUndo)

                Button { model.redoStroke() } label: {
                    Image(systemName: "arrow.uturn.forward")
                }
                .disabled(!model.strokeEditor.canRedo)

                Button {
                    model.allowFingerWriting.toggle()
                } label: {
                    Text(model.allowFingerWriting ? "指绘开" : "指绘")
                        .font(.system(size: 10.5, weight: .bold))
                }
                .foregroundStyle(model.allowFingerWriting ? YuewenTheme.Colors.swissCobalt : YuewenTheme.Colors.secondaryText)
                .accessibilityIdentifier("ink.fingerToggle")

                Button {
                    model.geometryAssistEnabled.toggle()
                } label: {
                    Text(model.geometryAssistEnabled ? "规整开" : "规整")
                        .font(.system(size: 10.5, weight: .bold))
                }
                .foregroundStyle(model.geometryAssistEnabled ? YuewenTheme.Colors.swissCobalt : YuewenTheme.Colors.secondaryText)

                Button {
                    model.isInkDrawerOpen = false
                    let center = CGPoint(x: max(200, viewport.width * 0.54), y: max(220, viewport.height * 0.52))
                    model.arcController.open(at: center, within: CGRect(origin: .zero, size: viewport))
                } label: {
                    Label("弧盘", systemImage: "circle.dashed")
                        .font(.system(size: 10.5, weight: .bold))
                }
                .foregroundStyle(YuewenTheme.Colors.sunflowerGold)
                .accessibilityIdentifier("ink.openArcBtn")

                Button {
                    withAnimation(YuewenMotion.snappyTap) {
                        model.isLineSpotlightEnabled.toggle()
                    }
                } label: {
                    Image(systemName: model.isLineSpotlightEnabled ? "light.beacon.max.fill" : "light.beacon.max")
                        .font(.system(size: 12, weight: .semibold))
                }
                .foregroundStyle(model.isLineSpotlightEnabled ? YuewenAtelierTokens.vermilionAmber : YuewenTheme.Colors.secondaryText)
                .accessibilityLabel("行聚光带")
                .accessibilityIdentifier("reader.spotlightBtn")

                Button {
                    let allWarmths = ReadingPaperWarmth.allCases
                    if let idx = allWarmths.firstIndex(of: model.readingPaperWarmth) {
                        withAnimation(YuewenMotion.snappyTap) {
                            model.readingPaperWarmth = allWarmths[(idx + 1) % allWarmths.count]
                        }
                    }
                } label: {
                    Image(systemName: model.readingPaperWarmth.iconName)
                        .font(.system(size: 12, weight: .semibold))
                }
                .foregroundStyle(model.readingPaperWarmth == .dayApricot ? YuewenTheme.Colors.secondaryText : YuewenAtelierTokens.vermilionAmber)
                .accessibilityLabel("切换纸温：\(model.readingPaperWarmth.title)")
                .accessibilityIdentifier("reader.paperWarmthBtn")

                Button {
                    if let url = model.exportMergedAnnotatedPDF() {
                        onExportPDFURL(url)
                    }
                } label: {
                    Image(systemName: "square.and.arrow.up")
                }
            }
            .buttonStyle(.plain)
            .font(.system(size: 13, weight: .semibold))

            if model.workspaceTool == .eraser {
                Divider().opacity(0.35)
                HStack(spacing: 10) {
                    let modeShape = ArchitecturalChamferShape(topLeading: 0, topTrailing: 5, bottomTrailing: 0, bottomLeading: 3)
                    HStack(spacing: 5) {
                        ForEach(EraserMode.allCases) { mode in
                            let active = (model.eraserMode == mode)
                            Button(mode.title) {
                                model.eraserMode = mode
                            }
                            .font(YuewenFonts.humanistUI(size: 11.5, weight: active ? .bold : .medium))
                            .foregroundStyle(active ? YuewenTheme.Colors.deskBackground : YuewenTheme.Colors.primaryText)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(
                                modeShape
                                    .fill(active ? YuewenTheme.Colors.sunflowerGold : YuewenTheme.Colors.botanicalVeil)
                                    .overlay(modeShape.strokeBorder(active ? YuewenTheme.Colors.primaryText : YuewenTheme.Colors.hairlineBorder, lineWidth: 0.9))
                            )
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("ink.eraserMode.\(mode.rawValue)")
                        }
                    }

                    Divider().frame(height: 16)

                    HStack(spacing: 4) {
                        Text("半径")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                        ForEach(PrototypeWorkspaceModel.availableEraserSizes, id: \.name) { preset in
                            let active = abs(model.eraserScreenRadius - preset.radius) < 1.5
                            Button(preset.name) {
                                model.eraserScreenRadius = preset.radius
                            }
                            .font(YuewenFonts.humanistUI(size: 11, weight: active ? .bold : .medium))
                            .foregroundStyle(active ? YuewenTheme.Colors.deskBackground : YuewenTheme.Colors.primaryText)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(
                                modeShape
                                    .fill(active ? YuewenTheme.Colors.sunflowerGold : YuewenTheme.Colors.botanicalVeil)
                                    .overlay(modeShape.strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.8))
                            )
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("ink.eraserSize.\(preset.name)")
                        }
                    }

                    Spacer(minLength: 4)

                    Button {
                        model.clearCurrentPageStrokes()
                    } label: {
                        Label("清空本页", systemImage: "trash")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(YuewenTheme.Colors.swissRed)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(
                                modeShape
                                    .fill(YuewenTheme.Colors.swissRed.opacity(0.10))
                                    .overlay(modeShape.strokeBorder(YuewenTheme.Colors.swissRed.opacity(0.35), lineWidth: 0.8))
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("ink.clearPageBtn")
                }
            }
        }
        .padding(14)
        .frame(width: min(676, viewport.width - 28))
        .background(
            RigidToLiquidMorphSurface(
                morphProgress: activeMorph,
                cornerRadius: 18,
                shear: inkDrawerDrag,
                accentTint: YuewenTheme.Colors.swissCobalt,
                rainSeed: 0x494E_4B44_5241,
                rippleDate: inkDrawerRippleDate
            )
        )
        .gesture(
            DragGesture(minimumDistance: 4)
                .updating($inkDrawerDrag) { val, state, _ in
                    state = val.translation
                }
                .onEnded { val in
                    inkDrawerOffset.width += val.translation.width
                    inkDrawerOffset.height += val.translation.height
                    inkDrawerRippleDate = Date()
                }
        )
        .rotation3DEffect(
            .degrees(inkDrawerMorphProgress > 0.1 ? 0 : -18),
            axis: (x: 1, y: 0, z: 0),
            anchor: .top,
            perspective: 0.45
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reader.inkDrawer")
        .position(
            x: max(220, min(viewport.width - 220, viewport.width * 0.5 + inkDrawerOffset.width + inkDrawerDrag.width)),
            y: max(model.workspaceTool == .eraser ? 104 : 78, min(viewport.height - 96, (model.workspaceTool == .eraser ? 104 : 78) + inkDrawerOffset.height + inkDrawerDrag.height))
        )
    }

    // MARK: - 选区详释与用户自由编辑可调液态窗

    @ViewBuilder
    private func detailTranslationFloatingWindow(for selection: PrototypeTextSelection) -> some View {
        ResizableFloatingWindow(
            windowID: "detailTranslation",
            title: "语境与词典详释",
            subtitle: selection.selectedNormalizedText,
            minSize: CGSize(width: 310, height: 240),
            defaultSize: YuewenMath.goldenWindowSize(width: 520),
            initialNormalizedOrigin: CGPoint(x: 0.50, y: 0.54),
            entranceStyle: .bookUnfold,
            allowsBackgroundInteraction: true,
            closeIdentifier: "detailTranslation.closeBtn",
            onClose: { model.isDetailTranslationWindowOpen = false }
        ) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        SelectableEditorialTextView(
                            text: selection.selectedNormalizedText,
                            font: .systemFont(ofSize: 18, weight: .bold),
                            textColor: UIColor(YuewenTheme.Colors.primaryText),
                            lineSpacing: 4,
                            onTranslateSelection: { s, c in model.selectCustomTextSnippet(s, context: c) },
                            onSpeakSelection: { txt in model.speakSelectionText(txt) }
                        )
                        Spacer()
                        Button {
                            model.speakSelectionText(selection.selectedNormalizedText)
                        } label: {
                            Label("朗读", systemImage: "speaker.wave.2")
                        }
                        .buttonStyle(SwissButtonStyle(.outline, compact: true))
                    }

                    if let res = model.translationResult {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Text("语境翻译 · 上下文对齐")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(YuewenTheme.Colors.swissCobalt)
                                if model.isTranslating {
                                    ProgressView()
                                        .controlSize(.mini)
                                }
                            }
                            SelectableEditorialTextView(
                                text: res.primaryTranslation,
                                font: .systemFont(ofSize: 15, weight: .semibold),
                                textColor: UIColor(YuewenTheme.Colors.primaryText),
                                lineSpacing: 5,
                                onTranslateSelection: { s, c in model.selectCustomTextSnippet(s, context: c) }
                            )
                        }

                        if let sense = res.senseNote, !sense.isEmpty {
                            SwissRule()
                            VStack(alignment: .leading, spacing: 4) {
                                Text("词典释义（\(model.activeDictionaryPack.shortBadge)）")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(YuewenTheme.Colors.swissOchre)
                                SelectableEditorialTextView(
                                    text: sense,
                                    font: .systemFont(ofSize: 13.5),
                                    textColor: UIColor(YuewenTheme.Colors.secondaryText),
                                    lineSpacing: 5,
                                    onTranslateSelection: { s, c in model.selectCustomTextSnippet(s, context: c) }
                                )
                            }
                        }

                        if !res.otherMeanings.isEmpty || !res.relatedPhrases.isEmpty {
                            YuewenAtelierSectionCard(
                                title: "结构化词条参考",
                                badge: model.activeDictionaryPack.shortBadge,
                                accentTint: YuewenAtelierTokens.vermilionAmber,
                                padding: 10
                            ) {
                                VStack(alignment: .leading, spacing: 6) {
                                    if !res.otherMeanings.isEmpty {
                                        Text("延伸义项：\(res.otherMeanings.prefix(3).joined(separator: " · "))")
                                            .font(YuewenFonts.humanistUI(size: 12, weight: .regular))
                                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                                    }
                                    if !res.relatedPhrases.isEmpty {
                                        Text("常用搭配：\(res.relatedPhrases.prefix(3).joined(separator: " / "))")
                                            .font(YuewenFonts.humanistUI(size: 11.5, weight: .medium))
                                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                                    }
                                }
                            }
                        }

                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 8) {
                                detailActionButtons
                            }
                            VStack(alignment: .leading, spacing: 6) {
                                detailActionButtons
                            }
                        }
                    } else if model.isTranslating {
                        ProgressView("解析语境释义中…")
                    } else {
                        VStack(alignment: .leading, spacing: 8) {
                            if let err = model.translationErrorMessage {
                                Text(err)
                                    .font(.caption)
                                    .foregroundStyle(YuewenTheme.Colors.swissRed)
                            }
                            Button("重试翻译") {
                                Task { await model.translateCurrentSelection() }
                            }
                            .buttonStyle(SwissButtonStyle(.cobalt, compact: true))
                        }
                    }

                    if !selection.contextSentence.isEmpty {
                        SwissRule()
                        Text("原文上下文")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                        SelectableEditorialTextView(
                            text: selection.contextSentence,
                            font: .italicSystemFont(ofSize: 13),
                            textColor: UIColor(YuewenTheme.Colors.secondaryText),
                            lineSpacing: 5,
                            onTranslateSelection: { s, c in model.selectCustomTextSnippet(s, context: c) },
                            onSpeakSelection: { txt in model.speakSelectionText(txt) }
                        )
                    }
                }
                .padding(16)
            }
        }
    }

    @ViewBuilder
    private func selectionEditFloatingWindow(for selection: PrototypeTextSelection) -> some View {
        ResizableFloatingWindow(
            windowID: "selectionEdit",
            title: "编辑译文与个人注释",
            subtitle: selection.selectedNormalizedText,
            minSize: CGSize(width: 320, height: 260),
            defaultSize: CGSize(width: 440, height: 340),
            initialNormalizedOrigin: CGPoint(x: 0.52, y: 0.42),
            allowsBackgroundInteraction: true,
            closeIdentifier: "selectionEdit.closeBtn",
            onClose: { model.isSelectionEditSheetOpen = false }
        ) {
            VStack(alignment: .leading, spacing: 12) {
                Text("词条：\(selection.selectedNormalizedText)")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(YuewenTheme.Colors.primaryText)

                let fieldShape = ArchitecturalChamferShape(topLeading: 0, topTrailing: 6, bottomTrailing: 0, bottomLeading: 4)
                TextField("自定义释义", text: $model.selectionEditTranslationDraft)
                    .font(.system(size: 13.5))
                    .foregroundStyle(YuewenTheme.Colors.primaryText)
                    .textFieldStyle(.plain)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(YuewenTheme.Colors.botanicalVeil)
                    .clipShape(fieldShape)
                    .overlay(
                        fieldShape
                            .strokeBorder(YuewenTheme.Colors.strongBorder, lineWidth: 0.9)
                    )
                    .accessibilityIdentifier("selectionEdit.translationField")

                TextEditor(text: $model.selectionEditNoteDraft)
                    .font(.system(size: 13.5))
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .background(YuewenTheme.Colors.botanicalVeil)
                    .clipShape(fieldShape)
                    .overlay(
                        fieldShape
                            .strokeBorder(YuewenTheme.Colors.strongBorder, lineWidth: 0.9)
                    )

                HStack {
                    Spacer()
                    Button("取消") {
                        model.isSelectionEditSheetOpen = false
                    }
                    .buttonStyle(SwissButtonStyle(.outline, compact: true))

                    Button("保存并更新词典") {
                        model.saveEditedSelectionTranslation()
                    }
                    .buttonStyle(SwissButtonStyle(.cobalt, compact: true))
                    .accessibilityIdentifier("selectionEdit.saveBtn")
                }
            }
            .padding(16)
        }
    }

    @ViewBuilder
    private var detailActionButtons: some View {
        Button("收入个人词典") {
            model.saveCurrentTranslationToDictionary()
        }
        .buttonStyle(SwissButtonStyle(.cobalt, compact: true))

        Button("高亮标黄原文") {
            model.addHighlightFromCurrentSelection()
        }
        .buttonStyle(SwissButtonStyle(.outline, compact: true))

        Button("修改译文") {
            model.beginEditingCurrentSelection()
        }
        .buttonStyle(SwissButtonStyle(.outline, compact: true))
    }

    @ViewBuilder
    private var readerOutlineListView: some View {
        VStack(spacing: 0) {
            if let section = model.currentOutlineSectionRange {
                let paceShape = ArchitecturalChamferShape(topLeading: 1, topTrailing: YuewenMath.fib8, bottomTrailing: 1, bottomLeading: YuewenMath.fib5)
                HStack(spacing: 10) {
                    Rectangle()
                        .fill(YuewenAtelierTokens.vermilionAmber)
                        .frame(width: 2.5, height: 24)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(section.title)
                            .font(YuewenFonts.displaySerif(size: 12.5, bold: true))
                            .foregroundStyle(YuewenTheme.Colors.primaryText)
                            .lineLimit(1)
                        let rem = model.remainingPagesInCurrentChapter
                        let mins = model.estimatedMinutesRemainingInCurrentChapter
                        Text(rem == 0 ? "本节已近尾声" : "本节余 \(rem) 页 · 约需 \(mins) 分钟")
                            .font(YuewenFonts.humanistUI(size: 10.5, weight: .semibold))
                            .foregroundStyle(YuewenTheme.Colors.secondaryText)
                    }
                    Spacer(minLength: 4)
                    YuewenBadge(
                        model.estimatedMinutesRemainingInCurrentChapter == 0
                            ? "章末"
                            : "~\(model.estimatedMinutesRemainingInCurrentChapter)m",
                        tint: YuewenAtelierTokens.vermilionAmber,
                        filled: false
                    )
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(
                    paceShape
                        .fill(YuewenTheme.Colors.botanicalVeil.opacity(0.65))
                        .overlay(paceShape.strokeBorder(YuewenTheme.Colors.hairlineBorder, lineWidth: 0.85))
                )
                .padding(.horizontal, 12)
                .padding(.top, 10)
                .padding(.bottom, 6)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("reader.toc.pacePill")
            }

            if model.pdfOutlineItems.isEmpty {
                YuewenEmptyState(
                    icon: "list.bullet.indent",
                    title: "当前文档无目录项",
                    subtitle: "可使用书签与丝带标记关键页码。"
                )
            } else {
                List(model.pdfOutlineItems) { node in
                    let isCurrent: Bool = {
                        if let next = model.pdfOutlineItems.first(where: { $0.pageIndex > node.pageIndex }) {
                            return model.activePageIndex >= node.pageIndex && model.activePageIndex < next.pageIndex
                        }
                        return model.activePageIndex >= node.pageIndex
                    }()
                    let indent = CGFloat(min(4, max(0, node.level))) * 14.0
                    Button {
                        model.jumpToPage(node.pageIndex)
                        model.isTOCWindowOpen = false
                    } label: {
                        HStack(spacing: 8) {
                            Rectangle()
                                .fill(isCurrent ? YuewenAtelierTokens.vermilionAmber : Color.clear)
                                .frame(width: 3, height: 16)
                            if node.level > 0 {
                                Rectangle()
                                    .fill(YuewenTheme.Colors.hairlineBorder)
                                    .frame(width: 6, height: 1)
                                    .padding(.leading, max(0, indent - 8))
                            }
                            Text(node.title)
                                .font(node.level == 0
                                    ? YuewenFonts.displaySerif(size: 13.5, bold: isCurrent)
                                    : YuewenFonts.humanistUI(size: 12.5, weight: isCurrent ? .bold : .regular))
                                .foregroundStyle(isCurrent ? YuewenTheme.Colors.primaryText : YuewenTheme.Colors.secondaryText)
                                .lineLimit(2)
                            Spacer()
                            Text("P\(node.pageIndex + 1)")
                                .font(.system(size: 10.5, weight: isCurrent ? .bold : .regular, design: .monospaced))
                                .foregroundStyle(isCurrent ? YuewenAtelierTokens.vermilionAmber : YuewenTheme.Colors.secondaryText)
                        }
                        .padding(.vertical, 2)
                    }
                    .listRowBackground(isCurrent ? YuewenTheme.Colors.botanicalVeil.opacity(0.65) : Color.clear)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
        }
        .atelierSheetSurface(showsTopAccentBar: false)
    }

    @ViewBuilder
    private var epubTypographyPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            YuewenAtelierSectionCard(
                title: "版心排印",
                badge: "\(Int(model.epubFontSize.rounded())) PT",
                accentTint: YuewenAtelierTokens.vermilionAmber,
                padding: 12
            ) {
                HStack(spacing: 10) {
                    Button("A-") {
                        model.updateEPUBTypographyAsync(fontSize: model.epubFontSize - 1.5)
                    }
                    .buttonStyle(SwissButtonStyle(.outline, compact: true))
                    .accessibilityIdentifier("epub.fontMinusBtn")

                    Text("\(Int(model.epubFontSize.rounded())) pt")
                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                        .foregroundStyle(YuewenTheme.Colors.botanicalEmerald)
                        .frame(minWidth: 48)

                    Button("A+") {
                        model.updateEPUBTypographyAsync(fontSize: model.epubFontSize + 1.5)
                    }
                    .buttonStyle(SwissButtonStyle(.outline, compact: true))
                    .accessibilityIdentifier("epub.fontPlusBtn")

                    Spacer()

                    Button(model.epubUseSerifFont ? "宋体衬线" : "无衬线") {
                        model.updateEPUBTypographyAsync(useSerif: !model.epubUseSerifFont)
                    }
                    .buttonStyle(SwissButtonStyle(.cobalt, compact: true))
                    .accessibilityIdentifier("epub.serifToggleBtn")
                }
            }

            HStack(spacing: 6) {
                let chipShape = ArchitecturalChamferShape(topLeading: 1, topTrailing: 6, bottomTrailing: 1, bottomLeading: 4)
                ForEach(ReadingPaperWarmth.allCases) { warmth in
                    let active = (model.readingPaperWarmth == warmth)
                    Button {
                        withAnimation(YuewenMotion.snappyTap) {
                            model.readingPaperWarmth = warmth
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: warmth.iconName)
                                .font(.system(size: 10.5, weight: .semibold))
                            Text(warmth.shortTitle)
                                .font(YuewenFonts.humanistUI(size: 11, weight: active ? .bold : .medium))
                        }
                        .foregroundStyle(active ? YuewenAtelierTokens.warmApricotPaper : YuewenTheme.Colors.primaryText)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5.5)
                        .background(
                            chipShape
                                .fill(active ? YuewenAtelierTokens.deepAtelierEmerald : YuewenTheme.Colors.botanicalVeil)
                                .overlay(
                                    chipShape.strokeBorder(
                                        active ? YuewenAtelierTokens.vermilionAmber : YuewenTheme.Colors.hairlineBorder,
                                        lineWidth: 0.9
                                    )
                                )
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("reader.warmth.\(warmth.rawValue)")
                }

                Spacer(minLength: 4)

                Button {
                    withAnimation(YuewenMotion.snappyTap) {
                        model.isLineSpotlightEnabled.toggle()
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: model.isLineSpotlightEnabled ? "light.beacon.max.fill" : "light.beacon.max")
                            .font(.system(size: 10.5, weight: .semibold))
                        Text("聚光")
                            .font(YuewenFonts.humanistUI(size: 11, weight: .bold))
                    }
                    .foregroundStyle(model.isLineSpotlightEnabled ? YuewenAtelierTokens.warmApricotPaper : YuewenTheme.Colors.primaryText)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5.5)
                    .background(
                        chipShape
                            .fill(model.isLineSpotlightEnabled ? YuewenAtelierTokens.deepAtelierEmerald : YuewenTheme.Colors.botanicalVeil)
                            .overlay(
                                chipShape.strokeBorder(
                                    model.isLineSpotlightEnabled ? YuewenAtelierTokens.vermilionAmber : YuewenTheme.Colors.hairlineBorder,
                                    lineWidth: 0.9
                                )
                            )
                    )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("epub.spotlightToggle")
            }

            Text("异步防抖重排矢量书页，当前章节进度与书签平滑保持。")
                .font(.caption2)
                .foregroundStyle(YuewenTheme.Colors.secondaryText)
        }
        .padding(14)
        .atelierSheetSurface(showsTopAccentBar: false)
    }

    @ViewBuilder
    private var paperWarmthOverlay: some View {
        switch model.readingPaperWarmth {
        case .dayApricot:
            EmptyView()
        case .duskParchment:
            Color(red: 0.933, green: 0.851, blue: 0.710)
                .opacity(0.24)
                .blendMode(.multiply)
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        case .nightEmerald:
            Color(red: 0.035, green: 0.110, blue: 0.082)
                .opacity(0.30)
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private func collapsedRibbonPeekTab(primaryPage: Int, viewport: CGSize) -> some View {
        let ribbonShape = ArchitecturalChamferShape(topLeading: 0, topTrailing: 0, bottomTrailing: 6, bottomLeading: 6)
        let isAtPrimary = (model.activePageIndex == primaryPage)
        let hasPeek = (model.ribbonPeekPageIndex != nil && model.ribbonPeekPageIndex != primaryPage)
        let labelText = isAtPrimary && hasPeek
            ? "P\((model.ribbonPeekPageIndex ?? 0) + 1)"
            : "P\(primaryPage + 1)"

        Button {
            model.toggleRibbonPeekJump()
        } label: {
            VStack(spacing: 2) {
                Image(systemName: isAtPrimary ? "arrow.uturn.forward" : "arrow.uturn.backward")
                    .font(.system(size: 9.5, weight: .bold))
                Text(labelText)
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
            }
            .foregroundStyle(YuewenAtelierTokens.warmApricotPaper)
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
            .background(
                ribbonShape
                    .fill(isAtPrimary ? YuewenAtelierTokens.deepAtelierEmerald : YuewenAtelierTokens.vermilionAmber)
                    .overlay(
                        ribbonShape.strokeBorder(YuewenAtelierTokens.warmApricotPaper.opacity(0.55), lineWidth: 0.85)
                    )
                    .shadow(color: Color.black.opacity(0.22), radius: 2, y: 1.5)
            )
        }
        .buttonStyle(.plain)
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.45).onEnded { _ in
                model.pinCurrentPageAsPrimaryRibbon()
            }
        )
        .accessibilityLabel("丝带双位书签快速回溯")
        .accessibilityIdentifier("reader.ribbon.peek")
        .position(x: max(60, viewport.width - 42), y: 24)
    }

    @ViewBuilder
    private func hardcoverLoadingBanner(in viewport: CGSize) -> some View {
        let barShape = ArchitecturalChamferShape(topLeading: 1, topTrailing: YuewenMath.fib8, bottomTrailing: 1, bottomLeading: YuewenMath.fib5)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                    .tint(YuewenAtelierTokens.vermilionAmber)
                Text(model.loadingStageDescription ?? "正在排印精装书页…")
                    .font(YuewenFonts.humanistUI(size: 12, weight: .semibold))
                    .foregroundStyle(YuewenAtelierTokens.warmApricotPaper)
                    .lineLimit(1)
                if let progress = model.loadingProgress {
                    Text("\(Int((progress * 100).rounded()))%")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(YuewenAtelierTokens.vermilionAmber)
                }
            }
            if let progress = model.loadingProgress {
                GeometryReader { barGeo in
                    ZStack(alignment: .leading) {
                        Rectangle()
                            .fill(YuewenAtelierTokens.warmApricotPaper.opacity(0.18))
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
                .overlay(
                    barShape.strokeBorder(YuewenAtelierTokens.vermilionAmber.opacity(0.65), lineWidth: 1.0)
                )
                .shadow(color: Color.black.opacity(0.28), radius: 4, y: 2)
        )
        .allowsHitTesting(false)
        .position(x: viewport.width * 0.5, y: 44)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("reader.loadingBanner")
    }

    private func inkSwiftColor(hex: String) -> Color {
        let c = StrokeGeometryBuilder.simdColor(hex: hex, alpha: 1.0)
        return Color(red: Double(c.x), green: Double(c.y), blue: Double(c.z))
    }
}
