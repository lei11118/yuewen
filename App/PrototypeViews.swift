import SwiftUI
import UIKit

private struct WorkspaceShareItem: Identifiable {
    let id = UUID()
    let items: [Any]
}

/// 跃文 V5.0 根入口视图：
/// 白色磨砂纹理 + 自定义背景打底 -> 首页「打开资料」极简架 -> 超净阅读舞台（单液态胶囊）。
public struct PrototypeRootView: View {
    @State private var model: PrototypeWorkspaceModel
    @State private var showingImporter = false
    @State private var pendingShareItem: WorkspaceShareItem?

    public init(model: PrototypeWorkspaceModel? = nil) {
        _model = State(initialValue: model ?? PrototypeWorkspaceModel())
    }

    private var resolvedColorScheme: ColorScheme? {
        switch model.backdropPreset {
        case .deepNordicGlass:
            return .dark
        case .pureFrostedWhite, .rainMistSlate, .warmParchmentFrost:
            return .light
        case .customPhoto:
            return nil
        }
    }

    public var body: some View {
        ZStack {
            FrostedBackdropCanvas(
                preset: model.backdropPreset,
                customImageURL: model.customBackdropImageURL,
                customImageToken: model.customBackdropVersionToken,
                frostDensity: model.backdropFrostDensity,
                rainIntensity: model.rainIntensity,
                isPaused: model.isReaderActive
            )

            if !model.isReaderActive {
                ZStack {
                    HomeLibraryView(
                        model: model,
                        onTapOpenDocuments: { showingImporter = true },
                        onOpenBackdropSettings: { model.isBackdropSettingsOpen = true },
                        onOpenDictionary: { model.isDictionarySheetOpen = true },
                        onOpenBackupSettings: { model.isBackupSettingsOpen = true }
                    )

                    if model.isBackdropSettingsOpen {
                        BackdropSettingsView(
                            model: model,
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
                            subtitle: "GLOSSARY",
                            minSize: CGSize(width: 340, height: 280),
                            defaultSize: CGSize(width: 540, height: 460),
                            initialNormalizedOrigin: CGPoint(x: 0.5, y: 0.5),
                            allowsBackgroundInteraction: true,
                            closeIdentifier: "dictionary.closeBtn",
                            onClose: { model.isDictionarySheetOpen = false }
                        ) {
                            PersonalDictionarySheet(model: model)
                        }
                        .zIndex(32)
                    }

                    if model.isBackupSettingsOpen {
                        ResizableFloatingWindow(
                            windowID: "settings",
                            title: "系统设置与安全备份",
                            subtitle: "PENCIL & BACKUP",
                            minSize: CGSize(width: 380, height: 340),
                            defaultSize: CGSize(width: 600, height: 540),
                            initialNormalizedOrigin: CGPoint(x: 0.5, y: 0.5),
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
                    insertion: .opacity.combined(with: .scale(scale: 0.99)),
                    removal: .opacity
                ))
            }
        }
        .preferredColorScheme(resolvedColorScheme)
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
                model.importExternalDocument(from: incomingURL)
            } else if ext == "zip" {
                Task { await model.restoreFullBackup(from: incomingURL) }
            }
        }
        #if canImport(Translation)
        .attachSystemTranslation(bridge: model.systemTranslationBridge)
        #endif
        .task {
            await applyLaunchVerificationSceneIfNeeded()
        }
    }

    @MainActor
    private func applyLaunchVerificationSceneIfNeeded() async {
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-YUEWEN_SCENE_DARK_FROST") {
            model.backdropPreset = .deepNordicGlass
        } else if args.contains("-YUEWEN_SCENE_MIST_FROST") {
            model.backdropPreset = .rainMistSlate
        }

        if args.contains("-YUEWEN_SCENE_OPEN_MULTIPAGE") || args.contains("-YUEWEN_SCENE_SINGLE_HOVER") || args.contains("-YUEWEN_SCENE_PHRASE_HOVER") || args.contains("-YUEWEN_SCENE_RULER_CROSSPAGE") || args.contains("-YUEWEN_SCENE_ARC_EXTENDED") {
            model.loadBuiltInMultiPageSamplePDF()
            try? await Task.sleep(nanoseconds: 220_000_000)
            await model.loadPageLayer(pageIndex: 0)
            await model.loadPageLayer(pageIndex: 1)
        }

        if args.contains("-YUEWEN_SCENE_SINGLE_HOVER"),
           let layer = await model.pageLayerIfCachedOrLoad(pageIndex: 0),
           let targetRun = layer.originalRuns.first(where: { $0.text.lowercased().contains("engineer") })
            ?? layer.originalRuns.first(where: { $0.text.lowercased().contains("dusk") }) {
            let pt = PDFPagePoint(x: targetRun.bounds.cgRect.midX, y: targetRun.bounds.cgRect.midY)
            model.updateHoverLookup(pageIndex: 0, pagePoint: pt)
        } else if args.contains("-YUEWEN_SCENE_PHRASE_HOVER"),
                  let layer = await model.pageLayerIfCachedOrLoad(pageIndex: 0),
                  let riverRun = layer.originalRuns.first(where: { $0.text.lowercased().contains("river") }) {
            let pt = PDFPagePoint(x: riverRun.bounds.cgRect.midX, y: riverRun.bounds.cgRect.midY)
            model.updateHoverLookup(pageIndex: 0, pagePoint: pt)
        } else if args.contains("-YUEWEN_SCENE_RULER_CROSSPAGE") {
            model.rulerState.isVisible = true
            model.rulerState.center = CGPoint(x: 500, y: 460)
            model.rulerState.angleRadians = -18.0 * .pi / 180.0
            model.rulerState.twoFingerMidpoint = CGPoint(x: 500, y: 410)
            // 提交沿 -18° 光学直尺边缘磁吸书写的钢笔直线 + 跨第1/2页连贯矢量笔迹组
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
            model.commitCrossPageStrokeGroup([rulerStroke,
                StrokeRecord(pageIndex: 0, brush: .fountainPen, baseWidth: 3.0, hexColor: "#1E5494", alpha: 1.0, samples: s0, groupID: gid),
                StrokeRecord(pageIndex: 1, brush: .fountainPen, baseWidth: 3.0, hexColor: "#1E5494", alpha: 1.0, samples: s1, groupID: gid)
            ])
        } else if args.contains("-YUEWEN_SCENE_ARC_EXTENDED") {
            let b = model.arcController.containerBounds
            model.arcController.open(at: CGPoint(x: b.midX + 60, y: b.midY + 40), within: b)
            model.arcController.toggleEdgeExpansion()
            model.arcController.expandCounterClockwiseWing()
        }
    }
}
