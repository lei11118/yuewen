import SwiftUI

/// M1 非阅读态硬隔离外壳 (`SanctuaryShellView`)：
/// - 完整承载深墨绿 × 暖杏纸 × 3D 植物雕版 × 克制 Liquid Glass 策展美学及磨砂底布；
/// - 一旦切换至 `ArchivalReaderView`，本视图连同内部 `FrostedBackdropCanvas` 与 `Botanical3DViews`
///   立即从 SwiftUI 视图树卸载销毁，并释放非阅读态内存封面缓存，保证阅读态 0% 装饰 GPU 与 0 活跃 `TimelineView`。
public struct SanctuaryShellView: View {
    @Bindable public var model: PrototypeWorkspaceModel
    @Binding public var modalAnchorRect: CGRect?
    public let isSunflowerGlidingAway: Bool
    public let onTapOpenDocuments: () -> Void
    public let onOpenBookWithTransition: (BookOpeningDescriptor, @escaping @MainActor () -> Void) -> Void

    public init(
        model: PrototypeWorkspaceModel,
        modalAnchorRect: Binding<CGRect?>,
        isSunflowerGlidingAway: Bool,
        onTapOpenDocuments: @escaping () -> Void,
        onOpenBookWithTransition: @escaping (BookOpeningDescriptor, @escaping @MainActor () -> Void) -> Void
    ) {
        self.model = model
        _modalAnchorRect = modalAnchorRect
        self.isSunflowerGlidingAway = isSunflowerGlidingAway
        self.onTapOpenDocuments = onTapOpenDocuments
        self.onOpenBookWithTransition = onOpenBookWithTransition
    }

    public var body: some View {
        let reading = model.reading
        ZStack {
            FrostedBackdropCanvas(
                preset: reading.backdropPreset,
                palettePreset: reading.palettePreset,
                customImageURL: reading.customBackdropImageURL(for: .home),
                customImageToken: reading.customBackdropVersionToken,
                frostDensity: reading.backdropFrostDensity,
                rainIntensity: reading.rainIntensity,
                isPaused: false,
                diagnostics: model.diagnostics
            )

            HomeLibraryView(
                model: model,
                onTapOpenDocuments: onTapOpenDocuments,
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
                onOpenMemorySpace: { anchor in
                    modalAnchorRect = anchor
                    model.isMemorySpaceOpen = true
                },
                onOpenBookWithTransition: onOpenBookWithTransition,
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

            if model.isMemorySpaceOpen {
                ResizableFloatingWindow(
                    windowID: "memorySpace",
                    title: "记忆空间",
                    subtitle: "FSRS-6 · SSP-MMC · FIRe",
                    minSize: CGSize(width: 520, height: 440),
                    defaultSize: CGSize(width: 820, height: 640),
                    initialNormalizedOrigin: CGPoint(x: 0.5, y: 0.5),
                    spawnAnchorRect: modalAnchorRect,
                    entranceStyle: .bookUnfold,
                    allowsBackgroundInteraction: true,
                    closeIdentifier: "memorySpace.closeBtn",
                    onClose: { model.isMemorySpaceOpen = false }
                ) {
                    MemorySanctuarySpaceView(model: model, onClose: { model.isMemorySpaceOpen = false })
                }
                .zIndex(36)
            }
        }
        .onAppear {
            model.diagnostics.registerSanctuaryShellMount(1)
        }
        .onDisappear {
            model.diagnostics.registerSanctuaryShellMount(-1)
            model.purgeNonReadingVisualCaches()
        }
    }
}
