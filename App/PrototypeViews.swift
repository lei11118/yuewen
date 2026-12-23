import SwiftUI
import UIKit

private struct WorkspaceShareItem: Identifiable {
    let id = UUID()
    let items: [Any]
}

/// 跃文 V7.0 根入口视图：
/// 素瓷白绿植物光影底布 -> 左栏书籍分布 × 右画布 1/4 3D 金葵花与每日金句 -> 3D 翻开实体书 -> 超净纯阅读舞台。
public struct PrototypeRootView: View {
    @State private var model: PrototypeWorkspaceModel
    @State private var showingImporter = false
    @State private var pendingShareItem: WorkspaceShareItem?
    @State private var openingBookDescriptor: BookOpeningDescriptor?
    @State private var isSunflowerGlidingAway = false
    @State private var bookOpenPhase: CGFloat = 0.0
    @State private var bookTransitionTask: Task<Void, Never>?
    @State private var modalAnchorRect: CGRect?

    public init(model: PrototypeWorkspaceModel? = nil) {
        _model = State(initialValue: model ?? PrototypeWorkspaceModel())
    }

    private var resolvedColorScheme: ColorScheme? {
        if model.activeBackdropPreset == .customPhoto {
            return model.activePalettePreset.isDarkFirst ? .dark : .light
        }
        return model.activeBackdropPreset.preferredColorScheme
    }

    public var body: some View {
        ZStack {
            FrostedBackdropCanvas(
                preset: model.activeBackdropPreset,
                palettePreset: model.activePalettePreset,
                customImageURL: model.activeCustomBackdropImageURL,
                customImageToken: model.activeCustomBackdropVersionToken,
                frostDensity: model.activeBackdropFrostDensity,
                rainIntensity: model.rainIntensity,
                isPaused: model.isReaderActive
            )

            if !model.isReaderActive {
                ZStack {
                    HomeLibraryView(
                        model: model,
                        onTapOpenDocuments: { showingImporter = true },
                        onOpenBackdropSettings: { anchor in
                            modalAnchorRect = anchor
                            model.isBackdropSettingsOpen = true
                        },
                        onOpenDictionary: { anchor in
                            modalAnchorRect = anchor
                            model.isDictionarySheetOpen = true
                        },
                        onOpenBackupSettings: { anchor in
                            modalAnchorRect = anchor
                            model.isBackupSettingsOpen = true
                        },
                        onOpenSearch: { anchor in
                            modalAnchorRect = anchor
                            model.isSearchSheetOpen = true
                        },
                        onOpenTechTree: { anchor in
                            modalAnchorRect = anchor
                            model.showTechTreeAtlas = true
                        },
                        onOpenBookWithTransition: { descriptor, loadAction in
                            startBookOpeningChoreography(descriptor: descriptor, loadAction: loadAction)
                        },
                        isSunflowerGlidingAway: isSunflowerGlidingAway
                    )

                    if model.isBackdropSettingsOpen {
                        BackdropSettingsView(
                            model: model,
                            initialScope: .home,
                            spawnAnchorRect: modalAnchorRect,
                            onOpenBackupSettings: {
                                model.isBackdropSettingsOpen = false
                                model.isBackupSettingsOpen = true
                            },
                            onClose: { model.isBackdropSettingsOpen = false }
                        )
                        .zIndex(30)
                    }

                    if model.isDictionarySheetOpen {
                        ResizableFloatingWindow(
                            windowID: "dictionary",
                            title: "个人词典",
                            subtitle: "GLOSSARY · φ",
                            minSize: CGSize(width: 340, height: 280),
                            defaultSize: YuewenMath.goldenWindowSize(width: 580),
                            initialNormalizedOrigin: CGPoint(x: 0.5, y: 0.5),
                            spawnAnchorRect: modalAnchorRect,
                            entranceStyle: .bookUnfold,
                            allowsBackgroundInteraction: true,
                            closeIdentifier: "dictionary.closeBtn",
                            onClose: { model.isDictionarySheetOpen = false }
                        ) {
                            PersonalDictionarySheet(model: model)
                        }
                        .zIndex(32)
                    }

                    if model.isSearchSheetOpen {
                        ResizableFloatingWindow(
                            windowID: "homeSearch",
                            title: "全局检索",
                            subtitle: "LIBRARY & GLOSSARY",
                            minSize: CGSize(width: 340, height: 280),
                            defaultSize: YuewenMath.goldenWindowSize(width: 580),
                            initialNormalizedOrigin: CGPoint(x: 0.5, y: 0.5),
                            spawnAnchorRect: modalAnchorRect,
                            entranceStyle: .reticleZoom,
                            allowsBackgroundInteraction: true,
                            closeIdentifier: "globalSearch.closeBtn",
                            onClose: { model.isSearchSheetOpen = false }
                        ) {
                            GlobalSearchSheet(model: model, onClose: { model.isSearchSheetOpen = false })
                        }
                        .zIndex(33)
                    }

                    if model.isBackupSettingsOpen {
                        ResizableFloatingWindow(
                            windowID: "settings",
                            title: "账户与系统设置",
                            subtitle: "EX LIBRIS · BACKUP",
                            minSize: CGSize(width: 380, height: 340),
                            defaultSize: YuewenMath.dinPageSize(width: 448),
                            initialNormalizedOrigin: CGPoint(x: 0.44, y: 0.5),
                            spawnAnchorRect: modalAnchorRect,
                            entranceStyle: .scaleFromAnchor,
                            allowsBackgroundInteraction: true,
                            closeIdentifier: "settings.closeBtn",
                            onClose: { model.isBackupSettingsOpen = false }
                        ) {
                            BackupAndSettingsSheet(model: model, onClose: { model.isBackupSettingsOpen = false })
                        }
                        .zIndex(34)
                    }
                }
                .transition(.asymmetric(
                    insertion: .opacity.combined(with: .scale(scale: 0.985)),
                    removal: .opacity
                ))
            } else {
                FluidReaderStageView(
                    model: model,
                    onTapOpenDocumentPicker: { showingImporter = true },
                    onExportPDFURL: { exportedURL in
                        pendingShareItem = WorkspaceShareItem(items: [exportedURL])
                    }
                )
                .transition(.asymmetric(
                    insertion: .opacity.combined(with: .scale(scale: 0.992)),
                    removal: .opacity
                ))
            }

            if model.isPresentingTechTreeAtlas {
                TechTreeAtlasView(
                    model: model,
                    onClose: { model.isPresentingTechTreeAtlas = false }
                )
                .zIndex(65)
                .transition(.asymmetric(
                    insertion: .opacity.combined(with: .scale(scale: 0.985)),
                    removal: .opacity
                ))
            }

            if let openingBookDescriptor {
                BookOpeningTransitionOverlay(
                    descriptor: openingBookDescriptor,
                    palettePreset: model.palettePreset,
                    isDarkTheme: resolvedColorScheme == .dark,
                    phase: bookOpenPhase
                )
                .zIndex(80)
                .transition(.opacity)
            }

            if ProcessInfo.processInfo.arguments.contains("-YUEWEN_SCENE_SHOWCASE_HARNESS") {
                VStack {
                    HStack(spacing: 4) {
                        showcaseTriggerButton(id: "test.scene.phraseHover", scene: "PHRASE_HOVER")
                        showcaseTriggerButton(id: "test.scene.arcExtended", scene: "ARC_EXTENDED")
                        showcaseTriggerButton(id: "test.scene.rulerCrosspage", scene: "RULER_CROSSPAGE")
                        showcaseTriggerButton(id: "test.scene.cleanup", scene: "CLEANUP")
                        Spacer(minLength: 0)
                    }
                    .padding(.top, 26)
                    .padding(.leading, 8)
                    Spacer(minLength: 0)
                }
                .zIndex(120)
            }
        }
        .preferredColorScheme(resolvedColorScheme)
        .sheet(isPresented: $showingImporter) {
            SystemDocumentPicker(
                mode: .documentImport,
                onPick: { pickedURL in
                    showingImporter = false
                    Task { await model.importExternalDocumentAsync(from: pickedURL) }
                },
                onCancel: { showingImporter = false }
            )
        }
        .sheet(isPresented: $model.isShareSheetOpen) {
            ShareActivitySheet(items: model.shareSheetItems)
        }
        .sheet(item: $pendingShareItem) { share in
            ShareActivitySheet(items: share.items)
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
                model.isBackupSettingsOpen = true
            }
            Button("稍后", role: .cancel) {
                model.restoreReportNeedingCredentialAlert = nil
            }
        } message: {
            if let report = model.restoreReportNeedingCredentialAlert {
                Text("已恢复 \(report.restoredAssetCount) 份资料、\(report.restoredStrokeCount) 条笔迹、\(report.restoredDictionaryCount) 条词典。安全备份不含 API Key，请核对。")
            }
        }
        .onOpenURL { incomingURL in
            let ext = incomingURL.pathExtension.lowercased()
            if ext == "pdf" || ext == "epub" {
                Task { await model.importExternalDocumentAsync(from: incomingURL) }
            } else if ext == "zip" {
                Task { await model.restoreFullBackup(from: incomingURL) }
            }
        }
        .onChange(of: model.isReaderActive) { _, isActive in
            if !isActive {
                bookTransitionTask?.cancel()
                openingBookDescriptor = nil
                bookOpenPhase = 0.0
                withAnimation(YuewenMotion.sunflowerGlide) {
                    isSunflowerGlidingAway = false
                }
            }
        }
        #if canImport(Translation)
        .attachSystemTranslation(bridge: model.systemTranslationBridge)
        #endif
        .task {
            await applyLaunchVerificationSceneIfNeeded()
        }
    }

    @ViewBuilder
    private func showcaseTriggerButton(id: String, scene: String) -> some View {
        Button {
            Task { @MainActor in
                await applyVerificationScene(scene)
            }
        } label: {
            YuewenTheme.Colors.deskBackground
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(id)
        .accessibilityIdentifier(id)
    }

    @MainActor
    private func applyLaunchVerificationSceneIfNeeded() async {
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-YUEWEN_SCENE_OPEN_MULTIPAGE") || args.contains("-YUEWEN_SCENE_SINGLE_HOVER") || args.contains("-YUEWEN_SCENE_PHRASE_HOVER") || args.contains("-YUEWEN_SCENE_RULER_CROSSPAGE") || args.contains("-YUEWEN_SCENE_ARC_EXTENDED") {
            await ensureMultiPageSampleLoadedForScene()
        }

        if args.contains("-YUEWEN_SCENE_DARK_FROST") {
            model.setPalettePreset(.emeraldApricot, scope: model.isReaderActive ? .reader : .home)
        } else if args.contains("-YUEWEN_SCENE_MIST_FROST") {
            model.setBackdropPreset(.rainMistSlate, scope: model.isReaderActive ? .reader : .home)
        }

        if args.contains("-YUEWEN_SCENE_SINGLE_HOVER") {
            await applyVerificationScene("SINGLE_HOVER")
        } else if args.contains("-YUEWEN_SCENE_PHRASE_HOVER") {
            await applyVerificationScene("PHRASE_HOVER")
        } else if args.contains("-YUEWEN_SCENE_RULER_CROSSPAGE") {
            await applyVerificationScene("RULER_CROSSPAGE")
        } else if args.contains("-YUEWEN_SCENE_ARC_EXTENDED") {
            await applyVerificationScene("ARC_EXTENDED")
        } else if args.contains("-YUEWEN_SCENE_TECHTREE_NEAR_COMPLETE") {
            await model.prepareVerificationTechTreeNearComplete()
            model.showTechTreeAtlas = true
        }
    }

    @MainActor
    private func ensureMultiPageSampleLoadedForScene() async {
        if !model.isReaderActive {
            model.loadBuiltInMultiPageSamplePDF()
            try? await Task.sleep(nanoseconds: 220_000_000)
        }
        await model.loadPageLayer(pageIndex: 0)
        await model.loadPageLayer(pageIndex: 1)
    }

    @MainActor
    private func applyVerificationScene(_ scene: String) async {
        await ensureMultiPageSampleLoadedForScene()
        model.clearHoverLookup()
        model.rulerState.isVisible = false
        model.arcController.close()

        switch scene {
        case "SINGLE_HOVER":
            if let layer = await model.pageLayerIfCachedOrLoad(pageIndex: 0),
               let targetRun = layer.originalRuns.first(where: { $0.text.lowercased().contains("engineer") })
                ?? layer.originalRuns.first(where: { $0.text.lowercased().contains("dusk") }) {
                let pt = PDFPagePoint(x: targetRun.bounds.cgRect.midX, y: targetRun.bounds.cgRect.midY)
                model.updateHoverLookup(pageIndex: 0, pagePoint: pt)
            }
        case "PHRASE_HOVER":
            if let layer = await model.pageLayerIfCachedOrLoad(pageIndex: 0),
               let riverRun = layer.originalRuns.first(where: { $0.text.lowercased().contains("river") }) {
                let pt = PDFPagePoint(x: riverRun.bounds.cgRect.midX, y: riverRun.bounds.cgRect.midY)
                model.updateHoverLookup(pageIndex: 0, pagePoint: pt)
            }
        case "RULER_CROSSPAGE":
            model.setBackdropPreset(.rainMistSlate)
            model.rulerState.isVisible = true
            model.rulerState.center = CGPoint(x: 500, y: 460)
            model.rulerState.angleRadians = -18.0 * .pi / 180.0
            model.rulerState.twoFingerMidpoint = CGPoint(x: 500, y: 410)
            let rulerStroke = StrokeRecord(
                pageIndex: 0,
                brush: .fountainPen,
                baseWidth: 3.4,
                hexColor: "#1E5494",
                alpha: 1.0,
                samples: (0...18).map { i in
                    let t = CGFloat(i) / 18.0
                    return RawTouchSample(
                        point: PDFPagePoint(x: 82 + t * 360, y: 365 + t * 117),
                        timestamp: TimeInterval(i) * 0.008,
                        force: 0.55 + 0.25 * sin(CGFloat(i) * 0.35)
                    )
                }
            )
            let gid = UUID()
            let s0 = (0...16).map { i in
                RawTouchSample(
                    point: PDFPagePoint(x: 110 + CGFloat(i) * 18, y: 80 - CGFloat(i) * 5),
                    timestamp: 0.12 + TimeInterval(i) * 0.008,
                    force: 0.45 + 0.35 * sin(CGFloat(i) * 0.3)
                )
            }
            let s1 = (0...16).map { i in
                RawTouchSample(
                    point: PDFPagePoint(x: 110 + CGFloat(i) * 18, y: 740 - CGFloat(i) * 5),
                    timestamp: 0.3 + TimeInterval(i) * 0.008,
                    force: 0.55 + 0.30 * cos(CGFloat(i) * 0.3)
                )
            }
            let hlZigZagSamples = [
                PDFPagePoint(x: 96, y: 245),
                PDFPagePoint(x: 162, y: 256),
                PDFPagePoint(x: 108, y: 215),
                PDFPagePoint(x: 174, y: 224),
                PDFPagePoint(x: 145, y: 192),
                PDFPagePoint(x: 132, y: 212),
                PDFPagePoint(x: 158, y: 214)
            ].enumerated().map { idx, pt in
                RawTouchSample(point: pt, timestamp: 0.4 + TimeInterval(idx) * 0.012, force: 0.5, rollAngle: 0.0)
            }
            let hlStroke = StrokeRecord(
                pageIndex: 0,
                brush: .highlighter,
                baseWidth: 3.2,
                hexColor: "#FACC15",
                alpha: 0.34,
                samples: hlZigZagSamples
            )
            model.commitCrossPageStrokeGroup([
                hlStroke,
                rulerStroke,
                StrokeRecord(pageIndex: 0, brush: .fountainPen, baseWidth: 3.0, hexColor: "#1E5494", alpha: 1.0, samples: s0, groupID: gid),
                StrokeRecord(pageIndex: 1, brush: .fountainPen, baseWidth: 3.0, hexColor: "#1E5494", alpha: 1.0, samples: s1, groupID: gid)
            ])
        case "ARC_EXTENDED":
            model.setBackdropPreset(.deepNordicGlass)
            model.setPalettePreset(.emeraldApricot)
            let b = model.arcController.containerBounds
            model.arcController.open(at: CGPoint(x: b.midX + 60, y: b.midY + 40), within: b)
            model.arcController.toggleEdgeExpansion()
            model.arcController.expandCounterClockwiseWing()
        default:
            break
        }
    }

    /// 联动首页金葵花优雅让开、3D 实体精装书平顺展开、无缝溶入超净阅读纸面。
    @MainActor
    private func startBookOpeningChoreography(
        descriptor: BookOpeningDescriptor,
        loadAction: @escaping @MainActor () -> Void
    ) {
        bookTransitionTask?.cancel()
        openingBookDescriptor = descriptor
        bookOpenPhase = 0.0
        withAnimation(YuewenMotion.sunflowerGlide) {
            isSunflowerGlidingAway = true
        }
        withAnimation(YuewenMotion.bookOpenCurve) {
            bookOpenPhase = 1.0
        }

        bookTransitionTask = Task { @MainActor in
            // 1. 封面/散页拔起至中央时后台装填文档（确保中段 3D 转场清晰可感）
            try? await Task.sleep(nanoseconds: 170_000_000)
            guard !Task.isCancelled else { return }
            loadAction()

            // 2. 内页铺展就绪后切入超净精装阅读视图
            try? await Task.sleep(nanoseconds: 340_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(YuewenMotion.fluidMorph) {
                model.isReaderActive = true
            }

            // 3. 轻柔淡出实体书封面叠加层，回归纯白无干扰书页
            try? await Task.sleep(nanoseconds: 160_000_000)
            guard !Task.isCancelled else { return }
            openingBookDescriptor = nil
            bookOpenPhase = 0.0
            isSunflowerGlidingAway = false
        }
    }
}
