import AVFoundation
import Foundation
import Observation
import os
import PDFKit
import UIKit

private final class WorkspaceTaskBag: @unchecked Sendable {
    private let lock = OSAllocatedUnfairLock<Void>()
    private var tasks: [String: Task<Void, Never>] = [:]

    func store(_ task: Task<Void, Never>?, forKey key: String) {
        lock.withLock {
            if let task {
                tasks[key] = task
            } else {
                tasks.removeValue(forKey: key)
            }
        }
    }

    func cancelAll() {
        let pending: [Task<Void, Never>] = lock.withLock {
            let values = Array(tasks.values)
            tasks.removeAll()
            return values
        }
        for task in pending {
            task.cancel()
        }
    }
}

/// V5.0 读写工具模式：涵盖所有矢量书写笔型、荧光标记与橡皮/套索/选词阅读。
public enum WorkspaceTool: String, CaseIterable, Identifiable, Sendable {
    case readSelect = "readSelect"
    case neutralPen = "neutralPen"
    case fountainPen = "fountainPen"
    case brushPen = "brushPen"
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
        case .brushPen: return "毛笔"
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
        case .brushPen: return "scribble.variable"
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
        case .brushPen: return .brushPen
        case .graphitePencil: return .graphitePencil
        case .highlighter: return .highlighter
        case .eraser: return .eraser
        case .lasso: return .lasso
        }
    }
}

public struct PDFOutlineNode: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let pageIndex: Int
    public let level: Int
}

public enum ReadingPaperWarmth: String, CaseIterable, Identifiable, Sendable {
    case dayApricot = "day_apricot"
    case duskParchment = "dusk_parchment"
    case nightEmerald = "night_emerald"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .dayApricot: return "日光素杏"
        case .duskParchment: return "暮纸羊皮"
        case .nightEmerald: return "深夜墨翠"
        }
    }

    public var shortTitle: String {
        switch self {
        case .dayApricot: return "日光"
        case .duskParchment: return "羊皮"
        case .nightEmerald: return "墨翠"
        }
    }

    public var iconName: String {
        switch self {
        case .dayApricot: return "sun.max"
        case .duskParchment: return "sunset"
        case .nightEmerald: return "moon.stars"
        }
    }
}

public struct OpenDocumentTab: Identifiable, Hashable, Sendable {
    public let id: String
    public var title: String
    public var fileURL: URL
    public var mediaFormat: DocumentMediaFormat
    public var fingerprint: String
    public var pageIndex: Int
    public var zoomScale: Double
    public var bookmarks: Set<Int>

    public init(
        id: String,
        title: String,
        fileURL: URL,
        mediaFormat: DocumentMediaFormat,
        fingerprint: String,
        pageIndex: Int = 0,
        zoomScale: Double = 0,
        bookmarks: Set<Int> = []
    ) {
        self.id = id
        self.title = title
        self.fileURL = fileURL
        self.mediaFormat = mediaFormat
        self.fingerprint = fingerprint
        self.pageIndex = pageIndex
        self.zoomScale = zoomScale
        self.bookmarks = bookmarks
    }
}

@MainActor
@Observable
public final class PrototypeWorkspaceModel {
    // 极简两阶段流：首页（打开资料） -> 超净阅读画布
    public var isReaderActive: Bool = false {
        didSet {
            if oldValue != isReaderActive {
                syncActiveThemePalette()
            }
        }
    }
    public var openTabs: [OpenDocumentTab] = []
    public var activeTabID: String?

    // 深色优先双色主题：首页硬壳外观与文内研读背景完全独立存储与控制
    public var backdropPreset: BackdropPreset = .deepNordicGlass
    public var palettePreset: YuewenPalettePreset = .emeraldApricot
    public var carvedMotif: CarvedMotifKind = .sunflower
    public var customBackdropFileName: String?
    public var backdropFrostDensity: Double = 0.72
    public var rainIntensity: Double = 0.78
    public var customBackdropVersionToken: Int = 0

    public var readerBackdropPreset: BackdropPreset = .deepNordicGlass
    public var readerPalettePreset: YuewenPalettePreset = .emeraldApricot
    public var readerCustomBackdropFileName: String?
    public var readerBackdropFrostDensity: Double = 0.72
    public var readerCustomBackdropVersionToken: Int = 0
    public var skillTreeBackdropPreset: BackdropPreset = .deepNordicGlass
    public var skillTreePalettePreset: YuewenPalettePreset = .emeraldApricot
    public var skillTreeCustomBackdropFileName: String?
    public var skillTreeBackdropFrostDensity: Double = 0.72
    public var skillTreeCustomBackdropVersionToken: Int = 0

    public var activeBackdropPreset: BackdropPreset {
        isReaderActive ? readerBackdropPreset : backdropPreset
    }

    public var activePalettePreset: YuewenPalettePreset {
        isReaderActive ? readerPalettePreset : palettePreset
    }

    public var activeCustomBackdropImageURL: URL? {
        customBackdropImageURL(for: isReaderActive ? .reader : .home)
    }

    public var activeCustomBackdropVersionToken: Int {
        isReaderActive ? readerCustomBackdropVersionToken : customBackdropVersionToken
    }

    public var activeBackdropFrostDensity: Double {
        isReaderActive ? readerBackdropFrostDensity : backdropFrostDensity
    }

    // 可移动液态胶囊展开态 & 浮动交互面板开关
    public var isCapsuleExpanded: Bool = false
    public var isInkDrawerOpen: Bool = false
    public var isBackdropSettingsOpen: Bool = false
    public var isSearchSheetOpen: Bool = false
    public var isDictionarySheetOpen: Bool = false
    public var isBackupSettingsOpen: Bool = false
    public var isDetailTranslationWindowOpen: Bool = false
    public var isSelectionEditSheetOpen: Bool = false
    public var isShareSheetOpen: Bool = false
    public var isTOCWindowOpen: Bool = false
    public var isEPUBTypographyOpen: Bool = false
    public var selectionEditTranslationDraft: String = ""
    public var selectionEditNoteDraft: String = ""
    public var shareSheetItems: [String] = []
    public var selectionActionBanner: String?

    // 文档与资料库状态
    public var libraryAssets: [LibraryAssetRecord] = []
    public var currentPDFURL: URL?
    public var currentSourceEPUBURL: URL?
    public var currentMediaFormat: DocumentMediaFormat = .pdf
    public var currentEPUBBook: EPUBBookContent?
    public var epubChapterStartPages: [Int] = []
    public var currentDocumentTitle: String = "内置样本：单栏英文"
    public var currentDocumentFingerprint: String = ""
    public var currentDocumentPageCount: Int = 1
    public var currentBookmarks: Set<Int> = []
    public var pdfOutlineItems: [PDFOutlineNode] = []
    public var restorePageIndex: Int?
    public var restoreZoomScale: Double?
    public var jumpToPageToken: Int = 0
    public var requestedPageIndex: Int = 0
    public var zoomRequestToken: Int = 0
    public var requestedZoomScale: CGFloat?
    public var importErrorMessage: String?

    // R3 非阻塞异步加载状态
    public var isLoadingDocument: Bool = false
    public var loadingStageDescription: String?
    public var loadingProgress: Double?

    // R4 全行业知识科技树状态（完全独立于阅读文档/生词/书签）
    public var techTreeGraphs: [TechTreeGraph] = []
    public private(set) var isTechTreeLoaded: Bool = false
    public var activeTechTreeID: String = BuiltInAllIndustryTechTree.graphID
    public var techTreeProgress: TechTreeProgressState = TechTreeProgressState(graphID: BuiltInAllIndustryTechTree.graphID)
    public private(set) var techTreeMetrics: TechTreeQuantifiedMetrics = TechTreeGraph(
        id: BuiltInAllIndustryTechTree.graphID,
        title: "人类知识技能树",
        nodes: []
    ).computeQuantifiedMetrics(progress: TechTreeProgressState(graphID: BuiltInAllIndustryTechTree.graphID))
    public private(set) var techTreeVisibilityProjection: TechTreeVisibilityProjection = .empty
    public var techTreeValidationWarnings: [String] = []
    public var techTreeImportError: String?
    public var isPresentingTechTreeAtlas: Bool = false
    public var activeBreakthroughCeremony: TechTreeBreakthroughEvent?
    public var activeBreakthroughRibbon: TechTreeBreakthroughEvent?
    public var latestBreakthroughFXEvent: TechTreeBreakthroughEvent?
    public var techTreeUndoSnapshot: TechTreeProgressState?
    public var techTreeUndoBannerMessage: String?
    public var techTreeUnlockToastMessage: String?

    public var showTechTreeAtlas: Bool {
        get { isPresentingTechTreeAtlas }
        set { isPresentingTechTreeAtlas = newValue }
    }

    public var activeTechTree: TechTreeGraph {
        techTreeGraphs.first(where: { $0.id == activeTechTreeID }) ?? BuiltInAllIndustryTechTree.graph
    }

    // R5 精装阅读实用小巧思状态（丝带双位书签、阅读聚光带、纸温滤镜、章节节奏估算）
    public var ribbonPrimaryPageIndex: Int?
    public var ribbonPeekPageIndex: Int?
    public var readingPaperWarmth: ReadingPaperWarmth = .dayApricot
    public var isLineSpotlightEnabled: Bool = false
    public var spotlightVerticalRatio: CGFloat = 0.48
    public var estimatedSecondsPerPage: Double = 75.0

    // 阅读、选区与 Pencil 悬停释义状态
    public var activePageIndex: Int = 0
    public var currentZoomScale: CGFloat = 1.0
    public var currentPageLayer: PageTextLayer?
    public var activeSelection: PrototypeTextSelection?
    public var selectionGranularity: SelectionGranularity = .word
    public var savedHighlights: [TextHighlightAnnotation] = []
    public var ocrCorrectionsByPage: [Int: OCRPageCorrection] = [:]

    public var hoverLookupTarget: HoverLookupResult?
    public var lastSpokenHoverText: String?

    // 翻译与词典设置
    public var engineKind: TranslationEngineKind = .systemAppleTranslation
    public var activeDictionaryPack: DictionaryPackKind = .general
    public var dictionaryRevisionToken: Int = 0
    public var openAIConfig: OpenAIAPIConfiguration = OpenAIAPIConfiguration()
    public var targetLanguage: String = "zh-Hans"
    public var sourceLanguageOverride: String = "auto"
    public var ocrLanguages: [String] = ["en-US", "zh-Hans"]
    public var translationResult: ContextTranslationResult?
    public var translationErrorMessage: String?
    public var isTranslating: Bool = false
    public var isFloatingTranslatorOpen: Bool = false

    // 书写工具与自研物理直尺状态
    public var activePenSubBrush: WorkspaceTool = .neutralPen
    public var workspaceTool: WorkspaceTool = .neutralPen {
        didSet {
            if workspaceTool != oldValue {
                if workspaceTool == .neutralPen || workspaceTool == .fountainPen || workspaceTool == .brushPen || workspaceTool == .graphitePencil {
                    activePenSubBrush = workspaceTool
                }
                if let slot = ArcPaletteSlotKind(rawValue: workspaceTool.rawValue) {
                    arcController.selectedSlot = slot
                } else if workspaceTool == .graphitePencil {
                    arcController.selectedSlot = .precisionTarget
                }
                if workspaceTool != .eraser && workspaceTool != .readSelect {
                    previousNonEraserOrOtherTool = workspaceTool
                }
            }
        }
    }
    public var previousNonEraserOrOtherTool: WorkspaceTool = .neutralPen
    public var allowFingerWriting: Bool = false
    public var geometryAssistEnabled: Bool = false {
        didSet { arcController.geometryAssistActive = geometryAssistEnabled }
    }
    public var brushHexColor: String = "#1B232E" {
        didSet { arcController.currentInkHex = brushHexColor }
    }
    public var baseStrokeWidth: CGFloat = 2.4
    public var eraserMode: EraserMode = .partial {
        didSet {
            guard shouldPersistDefaults else { return }
            UserDefaults.standard.set(eraserMode.rawValue, forKey: Self.keyEraserMode)
        }
    }
    public var eraserScreenRadius: CGFloat = 18.0 {
        didSet {
            guard shouldPersistDefaults else { return }
            UserDefaults.standard.set(Double(eraserScreenRadius), forKey: Self.keyEraserRadius)
        }
    }
    public var gesturePreferences: PencilGesturePreferences = PencilGesturePreferences()
    public var canvasRevisionToken: Int = 0
    public var rulerState = PhysicalRulerState()

    // EPUB 排版设置
    public var epubFontSize: CGFloat = 17.5
    public var epubUseSerifFont: Bool = true

    // 导出与备份状态
    public var defaultExportFolderName: String?
    public var lastExportedURL: URL?
    public var backupStatusMessage: String?
    public var restoreReportNeedingCredentialAlert: BackupRestoreReport?

    public var effectiveToolMode: WritingToolMode {
        workspaceTool.writingToolMode ?? .neutralPen
    }

    public var effectiveInputPolicy: TouchInputPolicy {
        if workspaceTool == .readSelect {
            return .passThroughToReader
        }
        return allowFingerWriting ? .pencilOrFinger : .pencilOnly
    }

    // 核心引擎与持久化仓
    public let diagnostics = DiagnosticsTracker()
    public let textExtractor = DocumentTextExtractor()
    public let selectionEngine = RangeSelectionEngine()
    public let strokeEditor = StrokeEditor()
    public let arcController = ArcPaletteController()
    public let databaseStore: UserDatabaseStore
    public let techTreeStore: TechTreeStore
    public let assetsDirectory: URL
    public var translationEngine: ContextTranslationEngine
    public let viewportTranslator: ViewportContextTranslator
    public let dictionaryService: DictionaryDatabaseService = .shared

    // 搜索结果
    public var searchResults: [GlobalSearchHit] = []

    private var cachedPDFDocument: PDFDocument?
    private let speechSynthesizer = AVSpeechSynthesizer()
    @ObservationIgnored
    private var annotationSaveTask: Task<Void, Never>? {
        didSet { taskBag.store(annotationSaveTask, forKey: "annotationSave") }
    }
    @ObservationIgnored
    private var readingStateSaveTask: Task<Void, Never>? {
        didSet { taskBag.store(readingStateSaveTask, forKey: "readingStateSave") }
    }
    @ObservationIgnored
    private var techTreeRibbonClearTask: Task<Void, Never>?
    @ObservationIgnored
    private var bannerClearTask: Task<Void, Never>? {
        didSet { taskBag.store(bannerClearTask, forKey: "bannerClear") }
    }
    @ObservationIgnored
    private var documentLoadTask: Task<Void, Never>? {
        didSet { taskBag.store(documentLoadTask, forKey: "documentLoad") }
    }
    @ObservationIgnored
    private var typographyDebounceTask: Task<Void, Never>? {
        didSet { taskBag.store(typographyDebounceTask, forKey: "typographyDebounce") }
    }
    @ObservationIgnored
    private var bootstrapTask: Task<Void, Never>? {
        didSet { taskBag.store(bootstrapTask, forKey: "bootstrap") }
    }
    @ObservationIgnored
    private var prewarmTask: Task<Void, Never>? {
        didSet { taskBag.store(prewarmTask, forKey: "prewarm") }
    }
    @ObservationIgnored
    private nonisolated let taskBag = WorkspaceTaskBag()
    @ObservationIgnored
    private var documentLoadToken: Int = 0
    @ObservationIgnored
    private var typographyToken: Int = 0
    @ObservationIgnored
    private var lastPageTurnTimestamp: Date?
    @ObservationIgnored
    private var techTreeProgressByID: [String: TechTreeProgressState] = [:]
    private var techTreeUndoClearTask: Task<Void, Never>?
    private var techTreeToastClearTask: Task<Void, Never>?
    private var shouldPersistDefaults: Bool

    public static let availableInkColors: [(name: String, hex: String)] = [
        ("墨黑", "#1B232E"),
        ("海蓝", "#1E5494"),
        ("朱红", "#B83C2F"),
        ("黛绿", "#1F513F"),
        ("琥珀", "#D99B16")
    ]

    private static let keyEraserMode = "yuewen.eraser_mode.v1"
    private static let keyEraserRadius = "yuewen.eraser_radius.v1"

    public static let availableStrokeWeights: [(name: String, width: CGFloat)] = [
        ("细", 1.6),
        ("中", 2.4),
        ("粗", 3.6)
    ]

    public static let availableEraserSizes: [(name: String, radius: CGFloat)] = [
        ("小", 10.0),
        ("中", 18.0),
        ("大", 32.0)
    ]

    #if canImport(Translation)
    public let systemTranslationBridge: SystemTranslationBridge
    #endif

    public init(
        databaseStore: UserDatabaseStore = UserDatabaseStore(),
        assetsDirectory: URL? = nil,
        shouldLoadDefaults: Bool = true,
        techTreeStore: TechTreeStore = TechTreeStore()
    ) {
        self.databaseStore = databaseStore
        self.techTreeStore = techTreeStore
        self.assetsDirectory = assetsDirectory ?? LocalPDFImporter.defaultImportDirectory()
        self.shouldPersistDefaults = shouldLoadDefaults

        #if canImport(Translation)
        let bridge = SystemTranslationBridge()
        self.systemTranslationBridge = bridge
        let engineCache = TranslationCacheStore()
        self.translationEngine = ContextTranslationEngine(cacheStore: engineCache, directProvider: bridge, dictionaryStore: databaseStore)
        self.viewportTranslator = ViewportContextTranslator(cacheStore: engineCache, directProvider: bridge)
        #else
        let engineCache = TranslationCacheStore()
        self.translationEngine = ContextTranslationEngine(cacheStore: engineCache, dictionaryStore: databaseStore)
        self.viewportTranslator = ViewportContextTranslator(cacheStore: engineCache)
        #endif

        if shouldLoadDefaults {
            let storedPrefs = AppPreferencesStore.loadPreferences()
            self.engineKind = TranslationEngineKind(rawValue: storedPrefs.engineKindRaw) ?? .systemAppleTranslation
            self.activeDictionaryPack = DictionaryPackKind(rawValue: storedPrefs.activeDictionaryPackRaw) ?? .general
            self.openAIConfig = storedPrefs.openAIConfig
            self.targetLanguage = storedPrefs.targetLanguage
            self.sourceLanguageOverride = storedPrefs.sourceLanguageOverride
            self.ocrLanguages = storedPrefs.ocrLanguages
            self.gesturePreferences = storedPrefs.gesturePreferences
            self.backdropPreset = BackdropPreset(rawValue: storedPrefs.backdropPresetRaw) ?? .deepNordicGlass
            self.palettePreset = YuewenPalettePreset(rawValue: storedPrefs.palettePresetRaw) ?? .emeraldApricot
            self.carvedMotif = CarvedMotifKind(rawValue: storedPrefs.carvedMotifRaw) ?? .sunflower
            self.customBackdropFileName = storedPrefs.customBackdropFileName
            self.backdropFrostDensity = storedPrefs.backdropFrostDensity
            self.rainIntensity = storedPrefs.rainIntensity
            self.readerBackdropPreset = BackdropPreset(rawValue: storedPrefs.readerBackdropPresetRaw) ?? self.backdropPreset
            self.readerPalettePreset = YuewenPalettePreset(rawValue: storedPrefs.readerPalettePresetRaw) ?? self.palettePreset
            self.readerCustomBackdropFileName = storedPrefs.readerCustomBackdropFileName
            self.readerBackdropFrostDensity = storedPrefs.readerBackdropFrostDensity
            self.skillTreeBackdropPreset = storedPrefs.skillTreeBackdropPresetRaw.flatMap(BackdropPreset.init(rawValue:)) ?? self.backdropPreset
            self.skillTreePalettePreset = storedPrefs.skillTreePalettePresetRaw.flatMap(YuewenPalettePreset.init(rawValue:)) ?? self.palettePreset
            self.skillTreeCustomBackdropFileName = storedPrefs.skillTreeCustomBackdropFileName
            self.skillTreeBackdropFrostDensity = storedPrefs.skillTreeBackdropFrostDensity ?? self.backdropFrostDensity
            self.defaultExportFolderName = AppPreferencesStore.defaultExportFolderDisplayName()
            if let rawEraser = UserDefaults.standard.string(forKey: Self.keyEraserMode),
               let parsedEraser = EraserMode(rawValue: rawEraser) {
                self.eraserMode = parsedEraser
            }
            let savedR = UserDefaults.standard.double(forKey: Self.keyEraserRadius)
            if savedR >= 6.0 && savedR <= 64.0 {
                self.eraserScreenRadius = CGFloat(savedR)
            }
        }
        syncActiveThemePalette()

        arcController.currentInkHex = brushHexColor
        loadFixturePDF(named: "clean_single_column", title: "内置样本：单栏英文")

        prewarmTask = Task(priority: .utility) {
            await DictionaryDatabaseService.shared.prewarmAsync()
        }
        bootstrapTask = Task { @MainActor [weak self] in
            await self?.bootstrapPersistentState()
        }
    }

    deinit {
        taskBag.cancelAll()
    }

    public func shutdownForTeardown() async {
        documentLoadToken &+= 1
        typographyToken &+= 1
        hoverLookupToken &+= 1
        translationRequestToken &+= 1

        documentLoadTask?.cancel()
        documentLoadTask = nil
        typographyDebounceTask?.cancel()
        typographyDebounceTask = nil
        annotationSaveTask?.cancel()
        annotationSaveTask = nil
        readingStateSaveTask?.cancel()
        readingStateSaveTask = nil
        bannerClearTask?.cancel()
        bannerClearTask = nil
        bootstrapTask?.cancel()
        bootstrapTask = nil
        prewarmTask?.cancel()
        prewarmTask = nil
        taskBag.cancelAll()

        isLoadingDocument = false
        loadingStageDescription = nil
        loadingProgress = nil

        await databaseStore.close()
    }

    public func bootstrapPersistentState() async {
        if prewarmTask == nil {
            prewarmTask = Task(priority: .utility) {
                await DictionaryDatabaseService.shared.prewarmAsync()
            }
        }
        guard !Task.isCancelled else { return }
        await translationEngine.loadPersistedDictionary()
        guard !Task.isCancelled else { return }
        let assets = await databaseStore.listAssets()
        guard !Task.isCancelled else { return }
        libraryAssets = assets
        syncArcControllerUndoFlags()
        await loadTechTreeStateAsync()
    }

    // MARK: - 极简首页 -> 阅读流 & 自定义磨砂底图管理

    public func returnHome() {
        arcController.close()
        hoverLookupTarget = nil
        viewportTranslator.clearAll()
        isCapsuleExpanded = false
        isInkDrawerOpen = false
        isDetailTranslationWindowOpen = false
        isSelectionEditSheetOpen = false
        isTOCWindowOpen = false
        isEPUBTypographyOpen = false
        isReaderActive = false
    }

    public var customBackdropDirectory: URL {
        assetsDirectory.deletingLastPathComponent().appendingPathComponent("Backdrops", isDirectory: true)
    }

    public func syncActiveThemePalette() {
        YuewenTheme.activePalettePreset = activePalettePreset
    }

    public func backdropPreset(for scope: AppearanceCustomizationScope) -> BackdropPreset {
        switch scope {
        case .home: return backdropPreset
        case .reader: return readerBackdropPreset
        case .skillTree: return skillTreeBackdropPreset
        }
    }

    public func palettePreset(for scope: AppearanceCustomizationScope) -> YuewenPalettePreset {
        switch scope {
        case .home: return palettePreset
        case .reader: return readerPalettePreset
        case .skillTree: return skillTreePalettePreset
        }
    }

    public func frostDensity(for scope: AppearanceCustomizationScope) -> Double {
        switch scope {
        case .home: return backdropFrostDensity
        case .reader: return readerBackdropFrostDensity
        case .skillTree: return skillTreeBackdropFrostDensity
        }
    }

    public func customBackdropFileName(for scope: AppearanceCustomizationScope) -> String? {
        switch scope {
        case .home: return customBackdropFileName
        case .reader: return readerCustomBackdropFileName
        case .skillTree: return skillTreeCustomBackdropFileName
        }
    }

    public func customBackdropImageURL(for scope: AppearanceCustomizationScope) -> URL? {
        let name: String? = switch scope {
        case .home: customBackdropFileName
        case .reader: readerCustomBackdropFileName
        case .skillTree: skillTreeCustomBackdropFileName
        }
        guard let fileName = name, !fileName.isEmpty else { return nil }
        let url = customBackdropDirectory.appendingPathComponent(fileName)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    public var customBackdropImageURL: URL? {
        customBackdropImageURL(for: .home)
    }

    public func setBackdropPreset(_ preset: BackdropPreset) {
        setBackdropPreset(preset, scope: isReaderActive ? .reader : .home)
    }

    public func setBackdropPreset(_ preset: BackdropPreset, scope: AppearanceCustomizationScope) {
        switch scope {
        case .home:
            backdropPreset = preset
            if preset == .deepNordicGlass, !palettePreset.isDarkFirst {
                palettePreset = .emeraldApricot
            } else if preset != .deepNordicGlass, preset != .customPhoto, palettePreset.isDarkFirst {
                palettePreset = .daylightEmerald
            }
        case .reader:
            readerBackdropPreset = preset
            if preset == .deepNordicGlass, !readerPalettePreset.isDarkFirst {
                readerPalettePreset = .emeraldApricot
            } else if preset != .deepNordicGlass, preset != .customPhoto, readerPalettePreset.isDarkFirst {
                readerPalettePreset = .daylightEmerald
            }
        case .skillTree:
            skillTreeBackdropPreset = preset
            if preset == .deepNordicGlass, !skillTreePalettePreset.isDarkFirst {
                skillTreePalettePreset = .emeraldApricot
            } else if preset != .deepNordicGlass, preset != .customPhoto, skillTreePalettePreset.isDarkFirst {
                skillTreePalettePreset = .daylightEmerald
            }
        }
        syncActiveThemePalette()
        persistPreferences()
    }

    public func setPalettePreset(_ preset: YuewenPalettePreset) {
        setPalettePreset(preset, scope: isReaderActive ? .reader : .home)
    }

    public func setPalettePreset(_ preset: YuewenPalettePreset, scope: AppearanceCustomizationScope) {
        switch scope {
        case .home:
            palettePreset = preset
            if preset.isDarkFirst {
                if backdropPreset != .customPhoto {
                    backdropPreset = .deepNordicGlass
                }
            } else if backdropPreset == .deepNordicGlass {
                backdropPreset = .warmParchmentFrost
            }
        case .reader:
            readerPalettePreset = preset
            if preset.isDarkFirst {
                if readerBackdropPreset != .customPhoto {
                    readerBackdropPreset = .deepNordicGlass
                }
            } else if readerBackdropPreset == .deepNordicGlass {
                readerBackdropPreset = .warmParchmentFrost
            }
        case .skillTree:
            skillTreePalettePreset = preset
            if preset.isDarkFirst {
                if skillTreeBackdropPreset != .customPhoto {
                    skillTreeBackdropPreset = .deepNordicGlass
                }
            } else if skillTreeBackdropPreset == .deepNordicGlass {
                skillTreeBackdropPreset = .warmParchmentFrost
            }
        }
        syncActiveThemePalette()
        persistPreferences()
    }

    public func setFrostDensity(_ density: Double, scope: AppearanceCustomizationScope) {
        switch scope {
        case .home:
            backdropFrostDensity = density
        case .reader:
            readerBackdropFrostDensity = density
        case .skillTree:
            skillTreeBackdropFrostDensity = density
        }
        persistPreferences()
    }

    public func setCarvedMotif(_ motif: CarvedMotifKind) {
        carvedMotif = motif
        persistPreferences()
    }

    public func setCustomBackdropImage(data: Data, scope: AppearanceCustomizationScope = .home) {
        do {
            try FileManager.default.createDirectory(at: customBackdropDirectory, withIntermediateDirectories: true)
            let prefix: String = switch scope {
            case .home: "home_backdrop"
            case .reader: "reader_backdrop"
            case .skillTree: "skilltree_backdrop"
            }
            let fileName = "\(prefix)_\(Int(Date().timeIntervalSince1970)).jpg"
            let dest = customBackdropDirectory.appendingPathComponent(fileName)
            try data.write(to: dest, options: .atomic)
            switch scope {
            case .home:
                customBackdropFileName = fileName
                backdropPreset = .customPhoto
                customBackdropVersionToken += 1
            case .reader:
                readerCustomBackdropFileName = fileName
                readerBackdropPreset = .customPhoto
                readerCustomBackdropVersionToken += 1
            case .skillTree:
                skillTreeCustomBackdropFileName = fileName
                skillTreeBackdropPreset = .customPhoto
                skillTreeCustomBackdropVersionToken += 1
            }
            persistPreferences()
        } catch {
            importErrorMessage = "自定义底图保存失败：\(error.localizedDescription)"
        }
    }

    public func clearCustomBackdropImage(scope: AppearanceCustomizationScope = .home) {
        switch scope {
        case .home:
            if let fileName = customBackdropFileName {
                try? FileManager.default.removeItem(at: customBackdropDirectory.appendingPathComponent(fileName))
            }
            customBackdropFileName = nil
            if backdropPreset == .customPhoto {
                backdropPreset = palettePreset.isDarkFirst ? .deepNordicGlass : .warmParchmentFrost
            }
            customBackdropVersionToken += 1
        case .reader:
            if let fileName = readerCustomBackdropFileName {
                try? FileManager.default.removeItem(at: customBackdropDirectory.appendingPathComponent(fileName))
            }
            readerCustomBackdropFileName = nil
            if readerBackdropPreset == .customPhoto {
                readerBackdropPreset = readerPalettePreset.isDarkFirst ? .deepNordicGlass : .warmParchmentFrost
            }
            readerCustomBackdropVersionToken += 1
        case .skillTree:
            if let fileName = skillTreeCustomBackdropFileName {
                try? FileManager.default.removeItem(at: customBackdropDirectory.appendingPathComponent(fileName))
            }
            skillTreeCustomBackdropFileName = nil
            if skillTreeBackdropPreset == .customPhoto {
                skillTreeBackdropPreset = skillTreePalettePreset.isDarkFirst ? .deepNordicGlass : .warmParchmentFrost
            }
            skillTreeCustomBackdropVersionToken += 1
        }
        persistPreferences()
    }

    // MARK: - 资料库、导入（PDF/EPUB）、内置多页样章与阅读状态持久化

    public func loadFixturePDF(named name: String, title: String, activateReader: Bool = false) {
        let url = Bundle.main.url(forResource: name, withExtension: "pdf", subdirectory: "Fixtures")
            ?? Bundle.main.url(forResource: name, withExtension: "pdf")
        guard let url else { return }
        openLocalPDF(at: url, title: title)
        if activateReader {
            isReaderActive = true
        }
    }

    /// 现场合成 2 页学术样章 PDF（保证包含标准可选择英文段落与一词多义词组，方便测试跨页无压缩矢量标记与悬停释义）。
    public func loadBuiltInMultiPageSamplePDF(activateReader: Bool = true) {
        let outURL = FileManager.default.temporaryDirectory.appendingPathComponent("YuewenMultiPageAcademicSample.pdf")
        let pageRect = CGRect(x: 0, y: 0, width: 612, height: 792)
        let renderer = UIGraphicsPDFRenderer(bounds: pageRect)
        let data = renderer.pdfData { ctx in
            let titleAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 20, weight: .bold),
                .foregroundColor: UIColor(red: 0.10, green: 0.13, blue: 0.18, alpha: 1.0)
            ]
            let bodyAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont(name: "Georgia", size: 15) ?? UIFont.systemFont(ofSize: 15),
                .foregroundColor: UIColor(red: 0.14, green: 0.17, blue: 0.22, alpha: 1.0)
            ]
            let metaAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedSystemFont(ofSize: 11, weight: .medium),
                .foregroundColor: UIColor(red: 0.35, green: 0.42, blue: 0.50, alpha: 1.0)
            ]

            ctx.beginPage()
            "Yuewen Multi-Page Academic Reader · Page 1".draw(in: CGRect(x: 56, y: 54, width: 500, height: 34), withAttributes: titleAttrs)
            "1. Polysemy & Contextual Disambiguation".draw(in: CGRect(x: 56, y: 98, width: 500, height: 24), withAttributes: metaAttrs)
            let p1 = """
            The engineer walked along the river bank before dusk while observing spring currents. \
            By contrast, a central bank adjusts monetary reserves and credit stability across global markets.

            When electrical charge is conserved inside an isolated physical system, coil spring calibration ensures reliable experimental baselines.
            """
            p1.draw(in: CGRect(x: 56, y: 136, width: 500, height: 320), withAttributes: bodyAttrs)

            let footerP1 = "Cross-page ink annotations may start near this bottom margin and continue cleanly onto Page 2."
            footerP1.draw(in: CGRect(x: 56, y: 690, width: 500, height: 60), withAttributes: metaAttrs)

            ctx.beginPage()
            "2. Active Retrieval & Cognitive Load · Page 2".draw(in: CGRect(x: 56, y: 54, width: 500, height: 34), withAttributes: titleAttrs)
            let p2 = """
            Learners practicing active retrieval strengthen durable synaptic pathways over spaced intervals, \
            significantly outperforming passive re-reading under comparable cognitive load.

            Precise cross-language reading connects contextual inference directly with personal dictionary consolidation.
            """
            p2.draw(in: CGRect(x: 56, y: 110, width: 500, height: 320), withAttributes: bodyAttrs)
        }
        try? data.write(to: outURL, options: .atomic)
        openLocalPDF(at: outURL, title: "学术样章：跨页多义词典")
        if activateReader {
            isReaderActive = true
        }
    }

    public func loadBuiltInDemoEPUB(activateReader: Bool = true) {
        let epubData = EPUBDocumentService.buildSampleEPUBData(
            title: "On Retrieval Practice & Spacing (Yuewen EPUB Sample)",
            author: "Yuewen Editorial Press",
            chapters: [
                (
                    title: "Chapter 1 · Why Active Retrieval Strengthens Memory",
                    bodyHTML: """
                    <p>When learners engage in active retrieval practice rather than passive re-reading, durable synaptic pathways consolidate more reliably across spaced intervals.</p>
                    <p>In multilingual academic study, encountering polysemous words like bank or pitch demands immediate contextual inference rather than isolated dictionary glosses.</p>
                    """
                ),
                (
                    title: "Chapter 2 · Contextual Inference in Cross-Language Study",
                    bodyHTML: """
                    <p>Readable fluid glass annotations keep attention focused on primary texts while preserving vector precision and bilingual comprehension.</p>
                    """
                )
            ]
        )
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("YuewenSampleBook.epub")
        try? epubData.write(to: url, options: .atomic)
        openLocalEPUB(at: url, title: "On Retrieval Practice (EPUB 示例)")
        if activateReader {
            isReaderActive = true
        }
    }

    public func importExternalPDF(from externalURL: URL, folderName: String = "默认资料夹") {
        importExternalDocument(from: externalURL, folderName: folderName)
    }

    public func importExternalDocument(from externalURL: URL, folderName: String = "默认资料夹") {
        do {
            let record = try LocalPDFImporter.importDocument(from: externalURL, destinationDirectory: assetsDirectory)
            let asset = LocalPDFImporter.makeLibraryAsset(from: record, folderName: folderName)
            Task { @MainActor [weak self] in
                guard let self else { return }
                await self.databaseStore.upsertAsset(asset)
                self.libraryAssets = await self.databaseStore.listAssets()
            }
            if record.mediaFormat == .epub {
                openLocalEPUB(
                    at: record.localURL,
                    title: record.displayName,
                    precomputedFingerprint: record.fingerprint,
                    restoreChapter: 0,
                    bookmarks: []
                )
            } else {
                openLocalPDF(
                    at: record.localURL,
                    title: record.displayName,
                    precomputedFingerprint: record.fingerprint,
                    restorePage: nil,
                    restoreZoom: nil,
                    bookmarks: []
                )
            }
            isReaderActive = true
            importErrorMessage = nil
        } catch {
            importErrorMessage = error.localizedDescription
        }
    }

    private func beginNewDocumentLoadToken() -> Int {
        documentLoadTask?.cancel()
        typographyDebounceTask?.cancel()
        annotationSaveTask?.cancel()
        readingStateSaveTask?.cancel()
        documentLoadToken &+= 1
        return documentLoadToken
    }

    public func importExternalDocumentAsync(from externalURL: URL, folderName: String = "默认资料夹") async {
        let token = beginNewDocumentLoadToken()
        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            self.isLoadingDocument = true
            self.loadingStageDescription = "正在安全导入文卷…"
            self.loadingProgress = 0.08
            do {
                try Task.checkCancellation()
                guard token == self.documentLoadToken else { return }
                let record = try await LocalPDFImporter.importDocumentAsync(from: externalURL, destinationDirectory: self.assetsDirectory)
                try Task.checkCancellation()
                guard token == self.documentLoadToken else { return }
                let asset = LocalPDFImporter.makeLibraryAsset(from: record, folderName: folderName)
                await self.databaseStore.upsertAsset(asset)
                try Task.checkCancellation()
                guard token == self.documentLoadToken else { return }
                self.libraryAssets = await self.databaseStore.listAssets()
                self.importErrorMessage = nil
                self.isReaderActive = true
                if record.mediaFormat == .epub {
                    await self.performOpenLocalEPUBAsync(
                        at: record.localURL,
                        title: record.displayName,
                        precomputedFingerprint: record.fingerprint,
                        restoreChapter: 0,
                        restoreZoom: nil,
                        bookmarks: [],
                        token: token
                    )
                } else {
                    await self.performOpenLocalPDFAsync(
                        at: record.localURL,
                        title: record.displayName,
                        precomputedFingerprint: record.fingerprint,
                        restorePage: nil,
                        restoreZoom: nil,
                        bookmarks: [],
                        token: token
                    )
                }
            } catch is CancellationError {
                if token == self.documentLoadToken {
                    self.isLoadingDocument = false
                    self.loadingStageDescription = nil
                    self.loadingProgress = nil
                }
            } catch {
                if token == self.documentLoadToken {
                    self.isLoadingDocument = false
                    self.loadingStageDescription = nil
                    self.loadingProgress = nil
                    self.importErrorMessage = error.localizedDescription
                }
            }
        }
        documentLoadTask = task
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    public func openLibraryAsset(
        _ asset: LibraryAssetRecord,
        activateReader: Bool = true,
        overrideRestorePage: Int? = nil
    ) {
        let fileURL = assetsDirectory.appendingPathComponent(asset.localFileName)
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            importErrorMessage = "沙盒文件「\(asset.displayName)」缺失，请尝试从备份恢复或重新导入。"
            return
        }
        persistActiveTabReadingSnapshot()
        let isEPUB = asset.mediaFormat == .epub || fileURL.pathExtension.lowercased() == "epub"
        let zoom: Double? = asset.lastZoomScale > 0.1 ? asset.lastZoomScale : nil
        let marks = Set(asset.bookmarks)
        let targetPage = max(0, overrideRestorePage ?? asset.lastReadPage)
        let fingerprint = asset.sha256.isEmpty ? asset.assetID : asset.sha256
        if activateReader {
            isReaderActive = true
        }
        let token = beginNewDocumentLoadToken()
        documentLoadTask = Task { @MainActor [weak self] in
            guard let self else { return }
            if isEPUB {
                await self.performOpenLocalEPUBAsync(
                    at: fileURL,
                    title: asset.displayName,
                    precomputedFingerprint: fingerprint,
                    restoreChapter: targetPage,
                    restoreZoom: zoom,
                    bookmarks: marks,
                    token: token
                )
            } else {
                await self.performOpenLocalPDFAsync(
                    at: fileURL,
                    title: asset.displayName,
                    precomputedFingerprint: fingerprint,
                    restorePage: targetPage,
                    restoreZoom: zoom,
                    bookmarks: marks,
                    token: token
                )
            }
        }
    }

    public func openLocalEPUB(
        at url: URL,
        title: String,
        precomputedFingerprint: String? = nil,
        restoreChapter: Int = 0,
        restoreZoom: Double? = nil,
        bookmarks: Set<Int> = []
    ) {
        let token = beginNewDocumentLoadToken()
        do {
            let book = try EPUBDocumentService.parseBook(at: url)
            let fingerprint = precomputedFingerprint ?? LocalPDFImporter.sha256Hex(for: url)
            let rendered = try EPUBToPDFRenderer.renderPDF(
                for: book,
                fingerprint: fingerprint,
                fontSize: epubFontSize,
                useSerif: epubUseSerifFont,
                imageProvider: { archivePath in
                    book.loadResourceData(archivePath: archivePath)
                }
            )
            let pdfDoc = PDFDocument(url: rendered.pdfURL)
            commitOpenedEPUB(
                url: url,
                title: title,
                book: book,
                fingerprint: fingerprint,
                rendered: rendered,
                pdfDoc: pdfDoc,
                restorePage: restoreChapter,
                restoreZoom: restoreZoom,
                bookmarks: bookmarks
            )
            documentLoadTask = Task { @MainActor [weak self] in
                guard let self, !Task.isCancelled, self.documentLoadToken == token else { return }
                await self.loadAnnotationsAndCorrections(forDocumentID: fingerprint)
                guard !Task.isCancelled, self.documentLoadToken == token else { return }
                await self.loadPageLayer(pageIndex: self.activePageIndex)
            }
        } catch {
            importErrorMessage = error.localizedDescription
        }
    }

    public func openLocalEPUBAsync(
        url: URL,
        title: String,
        assetID: String? = nil,
        restorePage: Int = 0,
        restoreZoom: Double? = nil,
        bookmarks: Set<Int> = []
    ) async {
        await openLocalEPUBAsync(
            at: url,
            title: title,
            precomputedFingerprint: assetID,
            restoreChapter: restorePage,
            restoreZoom: restoreZoom,
            bookmarks: bookmarks
        )
    }

    public func openLocalEPUBAsync(
        at url: URL,
        title: String,
        precomputedFingerprint: String? = nil,
        restoreChapter: Int = 0,
        restoreZoom: Double? = nil,
        bookmarks: Set<Int> = []
    ) async {
        let token = beginNewDocumentLoadToken()
        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.performOpenLocalEPUBAsync(
                at: url,
                title: title,
                precomputedFingerprint: precomputedFingerprint,
                restoreChapter: restoreChapter,
                restoreZoom: restoreZoom,
                bookmarks: bookmarks,
                token: token
            )
        }
        documentLoadTask = task
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    private func performOpenLocalEPUBAsync(
        at url: URL,
        title: String,
        precomputedFingerprint: String?,
        restoreChapter: Int,
        restoreZoom: Double?,
        bookmarks: Set<Int>,
        token: Int
    ) async {
        let targetFontSize = epubFontSize
        let targetUseSerif = epubUseSerifFont

        guard !Task.isCancelled, token == documentLoadToken else { return }
        isLoadingDocument = true
        currentDocumentTitle = title
        currentMediaFormat = .epub
        pdfOutlineItems = []
        currentPageLayer = nil
        activeSelection = nil
        hoverLookupTarget = nil
        translationResult = nil
        translationErrorMessage = nil
        loadingStageDescription = "正在解析精装书卷与目录…"
        loadingProgress = 0.08

        do {
            try Task.checkCancellation()
            let book = try await EPUBDocumentService.parseBookAsync(at: url)
            try Task.checkCancellation()
            guard token == documentLoadToken else { return }
            if !book.chapters.isEmpty {
                pdfOutlineItems = book.chapters.enumerated().map { idx, ch in
                    PDFOutlineNode(id: "epub_\(idx)_\(ch.id)", title: ch.title, pageIndex: 0, level: ch.level)
                }
            }

            let fingerprint: String
            if let precomputedFingerprint, !precomputedFingerprint.isEmpty {
                fingerprint = precomputedFingerprint
            } else {
                loadingStageDescription = "正在校验书卷指纹…"
                loadingProgress = 0.20
                fingerprint = try await LocalPDFImporter.computeSHA256HexAsync(for: url)
            }
            try Task.checkCancellation()
            guard token == documentLoadToken else { return }

            loadingStageDescription = "正在排印矢量书页（\(book.chapters.count) 章）…"
            loadingProgress = 0.30

            let rendered = try await EPUBToPDFRenderer.renderPDFAsync(
                for: book,
                fingerprint: fingerprint,
                fontSize: targetFontSize,
                useSerif: targetUseSerif,
                imageProvider: { archivePath in
                    book.loadResourceData(archivePath: archivePath)
                },
                onProgress: { [weak self] frac in
                    Task { @MainActor [weak self] in
                        guard let self, self.documentLoadToken == token else { return }
                        self.loadingProgress = min(0.95, 0.30 + frac * 0.62)
                    }
                }
            )
            try Task.checkCancellation()
            guard token == documentLoadToken else { return }

            let pdfDoc = PDFDocument(url: rendered.pdfURL)
            commitOpenedEPUB(
                url: url,
                title: title,
                book: book,
                fingerprint: fingerprint,
                rendered: rendered,
                pdfDoc: pdfDoc,
                restorePage: restoreChapter,
                restoreZoom: restoreZoom,
                bookmarks: bookmarks
            )

            isLoadingDocument = false
            loadingStageDescription = nil
            loadingProgress = nil

            await loadAnnotationsAndCorrections(forDocumentID: fingerprint)
            guard !Task.isCancelled, token == documentLoadToken else { return }
            await loadPageLayer(pageIndex: activePageIndex)
        } catch is CancellationError {
            if token == documentLoadToken {
                isLoadingDocument = false
                loadingStageDescription = nil
                loadingProgress = nil
            }
        } catch {
            if token == documentLoadToken {
                isLoadingDocument = false
                loadingStageDescription = nil
                loadingProgress = nil
                importErrorMessage = error.localizedDescription
            }
        }
    }

    private func commitOpenedEPUB(
        url: URL,
        title: String,
        book: EPUBBookContent,
        fingerprint: String,
        rendered: EPUBRenderedPDFResult,
        pdfDoc: PDFDocument?,
        restorePage: Int,
        restoreZoom: Double?,
        bookmarks: Set<Int>
    ) {
        currentSourceEPUBURL = url
        currentPDFURL = rendered.pdfURL
        currentMediaFormat = .epub
        currentEPUBBook = book
        epubChapterStartPages = rendered.chapterStartPages
        cachedPDFDocument = pdfDoc
        currentDocumentTitle = book.title.isEmpty ? title : book.title
        currentDocumentFingerprint = fingerprint
        currentDocumentPageCount = max(1, pdfDoc?.pageCount ?? rendered.pageCount)
        pdfOutlineItems = book.chapters.enumerated().map { idx, ch in
            let startPage = rendered.chapterStartPages.indices.contains(idx) ? rendered.chapterStartPages[idx] : 0
            return PDFOutlineNode(id: "epub_\(idx)_\(ch.id)", title: ch.title, pageIndex: startPage, level: ch.level)
        }
        currentBookmarks = bookmarks
        let clampedPage = max(0, min(currentDocumentPageCount - 1, restorePage))
        activePageIndex = clampedPage
        restorePageIndex = clampedPage
        restoreZoomScale = restoreZoom
        ribbonPrimaryPageIndex = nil
        ribbonPeekPageIndex = nil
        lastPageTurnTimestamp = Date()
        currentPageLayer = nil
        activeSelection = nil
        hoverLookupTarget = nil
        translationResult = nil
        translationErrorMessage = nil
        savedHighlights = []
        ocrCorrectionsByPage = [:]
        isTOCWindowOpen = false
        isEPUBTypographyOpen = false
        strokeEditor.replaceAllStrokes([])
        diagnostics.updateStrokeStats(strokes: 0, samples: 0)
        syncArcControllerUndoFlags()
        canvasRevisionToken += 1
        registerOrActivateTab(
            url: url,
            title: currentDocumentTitle,
            format: .epub,
            fingerprint: fingerprint,
            pageIndex: activePageIndex,
            zoomScale: restoreZoom ?? 1.0,
            bookmarks: bookmarks
        )
    }

    public func updateEPUBChapterLayer(chapterIndex: Int) {
        guard let book = currentEPUBBook, book.chapters.indices.contains(chapterIndex) else { return }
        if epubChapterStartPages.indices.contains(chapterIndex), currentPDFURL != nil {
            jumpToPage(epubChapterStartPages[chapterIndex])
            return
        }
        activePageIndex = chapterIndex
        currentPageLayer = EPUBDocumentService.makePageTextLayer(
            for: book.chapters[chapterIndex],
            documentFingerprint: currentDocumentFingerprint
        )
        if let tabIdx = openTabs.firstIndex(where: { $0.fingerprint == currentDocumentFingerprint }) {
            openTabs[tabIdx].pageIndex = chapterIndex
        }
        updateReadingPosition(pageIndex: chapterIndex, zoomScale: 1.0)
    }

    public func updateEPUBTypography(fontSize: CGFloat? = nil, useSerif: Bool? = nil) {
        if let fontSize { epubFontSize = max(12.0, min(26.0, fontSize)) }
        if let useSerif { epubUseSerifFont = useSerif }
        guard currentMediaFormat == .epub, let book = currentEPUBBook else { return }
        let currentChapterIdx = epubChapterStartPages.lastIndex(where: { $0 <= activePageIndex }) ?? 0
        let chStart = epubChapterStartPages.indices.contains(currentChapterIdx) ? epubChapterStartPages[currentChapterIdx] : 0
        let chEnd = epubChapterStartPages.indices.contains(currentChapterIdx + 1) ? epubChapterStartPages[currentChapterIdx + 1] : currentDocumentPageCount
        let chSpan = max(1, chEnd - chStart)
        let relativeInChapter = max(0.0, min(0.999, Double(activePageIndex - chStart) / Double(chSpan)))
        let hadStrokes = !strokeEditor.strokes.isEmpty
        do {
            let rendered = try EPUBToPDFRenderer.renderPDF(
                for: book,
                fingerprint: currentDocumentFingerprint,
                fontSize: epubFontSize,
                useSerif: epubUseSerifFont,
                imageProvider: { archivePath in
                    book.loadResourceData(archivePath: archivePath)
                }
            )
            let pdfDoc = PDFDocument(url: rendered.pdfURL)
            applyTypographyRenderedResult(
                rendered,
                pdfDoc: pdfDoc,
                book: book,
                chapterIndex: currentChapterIdx,
                relativeInChapter: relativeInChapter,
                hadStrokes: hadStrokes
            )
        } catch {
            importErrorMessage = error.localizedDescription
        }
    }

    public func updateEPUBTypographyAsync(fontSize: CGFloat? = nil, useSerif: Bool? = nil) {
        if let fontSize { epubFontSize = max(12.0, min(26.0, fontSize)) }
        if let useSerif { epubUseSerifFont = useSerif }
        guard currentMediaFormat == .epub, let book = currentEPUBBook else { return }

        let targetFontSize = epubFontSize
        let targetUseSerif = epubUseSerifFont
        let docFingerprint = currentDocumentFingerprint
        let currentChapterIdx = epubChapterStartPages.lastIndex(where: { $0 <= activePageIndex }) ?? 0
        let chStart = epubChapterStartPages.indices.contains(currentChapterIdx) ? epubChapterStartPages[currentChapterIdx] : 0
        let chEnd = epubChapterStartPages.indices.contains(currentChapterIdx + 1) ? epubChapterStartPages[currentChapterIdx + 1] : currentDocumentPageCount
        let chSpan = max(1, chEnd - chStart)
        let relativeInChapter = max(0.0, min(0.999, Double(activePageIndex - chStart) / Double(chSpan)))
        let hadStrokes = !strokeEditor.strokes.isEmpty

        typographyDebounceTask?.cancel()
        typographyToken &+= 1
        let token = typographyToken

        typographyDebounceTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(nanoseconds: 180_000_000)
                guard !Task.isCancelled, let self,
                      token == self.typographyToken,
                      self.currentDocumentFingerprint == docFingerprint,
                      self.currentMediaFormat == .epub else {
                    return
                }

                self.isLoadingDocument = true
                self.loadingStageDescription = "正在重排精装版心…"
                self.loadingProgress = 0.25

                let rendered = try await EPUBToPDFRenderer.renderPDFAsync(
                    for: book,
                    fingerprint: docFingerprint,
                    fontSize: targetFontSize,
                    useSerif: targetUseSerif,
                    imageProvider: { archivePath in
                        book.loadResourceData(archivePath: archivePath)
                    },
                    onProgress: { [weak self] frac in
                        Task { @MainActor [weak self] in
                            guard let self, self.typographyToken == token else { return }
                            self.loadingProgress = min(0.96, 0.25 + frac * 0.70)
                        }
                    }
                )
                guard !Task.isCancelled,
                      token == self.typographyToken,
                      self.currentDocumentFingerprint == docFingerprint else {
                    return
                }

                let pdfDoc = PDFDocument(url: rendered.pdfURL)
                self.applyTypographyRenderedResult(
                    rendered,
                    pdfDoc: pdfDoc,
                    book: book,
                    chapterIndex: currentChapterIdx,
                    relativeInChapter: relativeInChapter,
                    hadStrokes: hadStrokes
                )
                self.isLoadingDocument = false
                self.loadingStageDescription = nil
                self.loadingProgress = nil
            } catch is CancellationError {
                if let self, self.typographyToken == token {
                    self.isLoadingDocument = false
                    self.loadingStageDescription = nil
                    self.loadingProgress = nil
                }
            } catch {
                if let self, self.typographyToken == token {
                    self.isLoadingDocument = false
                    self.loadingStageDescription = nil
                    self.loadingProgress = nil
                    self.importErrorMessage = error.localizedDescription
                }
            }
        }
    }

    private func applyTypographyRenderedResult(
        _ rendered: EPUBRenderedPDFResult,
        pdfDoc: PDFDocument?,
        book: EPUBBookContent,
        chapterIndex: Int,
        relativeInChapter: Double,
        hadStrokes: Bool
    ) {
        let totalPages = max(1, pdfDoc?.pageCount ?? rendered.pageCount)
        let newChStart = rendered.chapterStartPages.indices.contains(chapterIndex)
            ? rendered.chapterStartPages[chapterIndex]
            : 0
        let newChEnd = rendered.chapterStartPages.indices.contains(chapterIndex + 1)
            ? rendered.chapterStartPages[chapterIndex + 1]
            : totalPages
        let newChSpan = max(1, newChEnd - newChStart)
        let targetPage = max(0, min(totalPages - 1, newChStart + Int((Double(newChSpan) * relativeInChapter).rounded(.down))))

        currentPDFURL = rendered.pdfURL
        cachedPDFDocument = pdfDoc
        epubChapterStartPages = rendered.chapterStartPages
        currentDocumentPageCount = totalPages
        pdfOutlineItems = book.chapters.enumerated().map { idx, ch in
            let startPage = rendered.chapterStartPages.indices.contains(idx) ? rendered.chapterStartPages[idx] : 0
            return PDFOutlineNode(id: "epub_\(idx)_\(ch.id)", title: ch.title, pageIndex: startPage, level: ch.level)
        }
        activePageIndex = targetPage
        restorePageIndex = targetPage
        restoreZoomScale = Double(currentZoomScale > 0.15 ? currentZoomScale : 1.0)
        currentPageLayer = nil
        activeSelection = nil
        hoverLookupTarget = nil
        canvasRevisionToken += 1
        Task { @MainActor [weak self] in
            guard let self else { return }
            await self.loadPageLayer(pageIndex: targetPage)
        }
        if hadStrokes {
            showSelectionBanner("字号已调整（已有批注位置请核对）")
        }
    }

    public func selectWordInEPUB(word: String, contextSentence: String, chapterIndex: Int) {
        let trimmed = word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if currentPageLayer?.pageIndex != chapterIndex {
            updateEPUBChapterLayer(chapterIndex: chapterIndex)
        }
        let nextRev = (activeSelection?.selectionRevision ?? 0) + 1
        let range = UTF16Range(location: 0, length: (trimmed as NSString).length)
        activeSelection = PrototypeTextSelection(
            selectionRevision: nextRev,
            documentFingerprint: currentDocumentFingerprint,
            pageIndex: chapterIndex,
            granularity: .word,
            selectedNormalizedText: trimmed,
            selectedReadingText: trimmed,
            normalizedRange: range,
            readingRanges: [range],
            pageBounds: [],
            contextSentence: contextSentence,
            surroundingParagraph: contextSentence,
            sourceKind: .nativePDF
        )
        isFloatingTranslatorOpen = true
        Task { await translateCurrentSelection() }
    }

    public func selectCustomTextSnippet(
        _ rawText: String,
        context: String? = nil,
        pageIndex: Int? = nil
    ) {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let wordsCount = trimmed.split(whereSeparator: { $0.isWhitespace }).count
        let autoGranularity: SelectionGranularity = wordsCount <= 1 ? .word : (wordsCount <= 4 ? .phrase : .sentence)
        selectionGranularity = autoGranularity

        let targetPage = pageIndex ?? activePageIndex
        let nextRev = (activeSelection?.selectionRevision ?? 0) + 1
        let range = UTF16Range(location: 0, length: (trimmed as NSString).length)
        let ctx = (context?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? (context ?? trimmed)
            : trimmed
        activeSelection = PrototypeTextSelection(
            selectionRevision: nextRev,
            documentFingerprint: currentDocumentFingerprint,
            pageIndex: targetPage,
            granularity: autoGranularity,
            selectedNormalizedText: trimmed,
            selectedReadingText: trimmed,
            normalizedRange: range,
            readingRanges: [range],
            pageBounds: [],
            contextSentence: ctx,
            surroundingParagraph: ctx,
            sourceKind: .nativePDF
        )
        isFloatingTranslatorOpen = true
        Task { await translateCurrentSelection() }
    }

    public func openLocalPDF(
        at url: URL,
        title: String,
        precomputedFingerprint: String? = nil,
        restorePage: Int? = nil,
        restoreZoom: Double? = nil,
        bookmarks: Set<Int> = []
    ) {
        let token = beginNewDocumentLoadToken()

        let doc = PDFDocument(url: url)
        let fingerprint = precomputedFingerprint ?? DocumentTextExtractor.fingerprint(for: url)
        let outline = Self.extractPDFOutline(from: doc)
        commitOpenedPDF(
            url: url,
            title: title,
            fingerprint: fingerprint,
            pageCount: max(1, doc?.pageCount ?? 1),
            outline: outline,
            pdfDoc: doc,
            restorePage: restorePage,
            restoreZoom: restoreZoom,
            bookmarks: bookmarks
        )

        documentLoadTask = Task { @MainActor [weak self] in
            guard let self, !Task.isCancelled, self.documentLoadToken == token else { return }
            await self.loadAnnotationsAndCorrections(forDocumentID: fingerprint)
            guard !Task.isCancelled, self.documentLoadToken == token else { return }
            await self.loadPageLayer(pageIndex: self.activePageIndex)
        }
    }

    public func openLocalPDFAsync(
        url: URL,
        title: String,
        assetID: String? = nil,
        restorePage: Int? = nil,
        restoreZoom: Double? = nil,
        bookmarks: Set<Int> = []
    ) async {
        await openLocalPDFAsync(
            at: url,
            title: title,
            precomputedFingerprint: assetID,
            restorePage: restorePage,
            restoreZoom: restoreZoom,
            bookmarks: bookmarks
        )
    }

    public func openLocalPDFAsync(
        at url: URL,
        title: String,
        precomputedFingerprint: String? = nil,
        restorePage: Int? = nil,
        restoreZoom: Double? = nil,
        bookmarks: Set<Int> = []
    ) async {
        let token = beginNewDocumentLoadToken()
        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.performOpenLocalPDFAsync(
                at: url,
                title: title,
                precomputedFingerprint: precomputedFingerprint,
                restorePage: restorePage,
                restoreZoom: restoreZoom,
                bookmarks: bookmarks,
                token: token
            )
        }
        documentLoadTask = task
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    private func performOpenLocalPDFAsync(
        at url: URL,
        title: String,
        precomputedFingerprint: String?,
        restorePage: Int?,
        restoreZoom: Double?,
        bookmarks: Set<Int>,
        token: Int
    ) async {
        guard !Task.isCancelled, token == documentLoadToken else { return }
        isLoadingDocument = true
        currentDocumentTitle = title
        currentMediaFormat = .pdf
        pdfOutlineItems = []
        currentPageLayer = nil
        activeSelection = nil
        hoverLookupTarget = nil
        translationResult = nil
        translationErrorMessage = nil
        loadingStageDescription = "正在载入 PDF 文档与目录…"
        loadingProgress = 0.15

        do {
            try Task.checkCancellation()
            let fingerprint: String
            if let precomputedFingerprint, !precomputedFingerprint.isEmpty {
                fingerprint = precomputedFingerprint
            } else {
                fingerprint = try await LocalPDFImporter.computeSHA256HexAsync(for: url)
            }
            try Task.checkCancellation()
            guard token == documentLoadToken else { return }

            loadingProgress = 0.55
            let metadata = await Task.detached(priority: .userInitiated) { () -> (pageCount: Int, outline: [PDFOutlineNode]) in
                let doc = PDFDocument(url: url)
                let count = max(1, doc?.pageCount ?? 1)
                let outline = Self.extractPDFOutlineOffMainThread(from: doc)
                return (count, outline)
            }.value
            try Task.checkCancellation()
            guard token == documentLoadToken else { return }

            let doc = PDFDocument(url: url)
            commitOpenedPDF(
                url: url,
                title: title,
                fingerprint: fingerprint,
                pageCount: metadata.pageCount,
                outline: metadata.outline,
                pdfDoc: doc,
                restorePage: restorePage,
                restoreZoom: restoreZoom,
                bookmarks: bookmarks
            )

            isLoadingDocument = false
            loadingStageDescription = nil
            loadingProgress = nil

            await loadAnnotationsAndCorrections(forDocumentID: fingerprint)
            guard !Task.isCancelled, token == documentLoadToken else { return }
            await loadPageLayer(pageIndex: activePageIndex)
        } catch is CancellationError {
            if token == documentLoadToken {
                isLoadingDocument = false
                loadingStageDescription = nil
                loadingProgress = nil
            }
        } catch {
            if token == documentLoadToken {
                isLoadingDocument = false
                loadingStageDescription = nil
                loadingProgress = nil
                importErrorMessage = error.localizedDescription
            }
        }
    }

    private func commitOpenedPDF(
        url: URL,
        title: String,
        fingerprint: String,
        pageCount: Int,
        outline: [PDFOutlineNode],
        pdfDoc: PDFDocument?,
        restorePage: Int?,
        restoreZoom: Double?,
        bookmarks: Set<Int>
    ) {
        currentSourceEPUBURL = nil
        currentPDFURL = url
        currentMediaFormat = .pdf
        currentEPUBBook = nil
        epubChapterStartPages = []
        currentDocumentTitle = title
        currentDocumentFingerprint = fingerprint
        cachedPDFDocument = pdfDoc
        currentDocumentPageCount = max(1, pageCount)
        pdfOutlineItems = outline
        currentBookmarks = bookmarks
        let clampedRestore = restorePage.map { max(0, min(currentDocumentPageCount - 1, $0)) }
        restorePageIndex = clampedRestore
        restoreZoomScale = restoreZoom
        activePageIndex = clampedRestore ?? 0
        ribbonPrimaryPageIndex = nil
        ribbonPeekPageIndex = nil
        lastPageTurnTimestamp = Date()
        currentPageLayer = nil
        activeSelection = nil
        hoverLookupTarget = nil
        translationResult = nil
        translationErrorMessage = nil
        savedHighlights = []
        ocrCorrectionsByPage = [:]
        strokeEditor.replaceAllStrokes([])
        diagnostics.updateStrokeStats(strokes: 0, samples: 0)
        syncArcControllerUndoFlags()
        canvasRevisionToken += 1
        registerOrActivateTab(
            url: url,
            title: title,
            format: .pdf,
            fingerprint: fingerprint,
            pageIndex: activePageIndex,
            zoomScale: restoreZoom ?? 1.0,
            bookmarks: bookmarks
        )
    }

    public func switchTab(to tabID: String) {
        guard tabID != activeTabID else { return }
        persistActiveTabReadingSnapshot()
        guard let tab = openTabs.first(where: { $0.id == tabID }) else { return }
        activeTabID = tabID
        isReaderActive = true
        let zoom: Double? = tab.zoomScale > 0.1 ? tab.zoomScale : nil
        let token = beginNewDocumentLoadToken()
        documentLoadTask = Task { @MainActor [weak self] in
            guard let self else { return }
            if tab.mediaFormat == .epub {
                await self.performOpenLocalEPUBAsync(
                    at: tab.fileURL,
                    title: tab.title,
                    precomputedFingerprint: tab.fingerprint,
                    restoreChapter: tab.pageIndex,
                    restoreZoom: zoom,
                    bookmarks: tab.bookmarks,
                    token: token
                )
            } else {
                await self.performOpenLocalPDFAsync(
                    at: tab.fileURL,
                    title: tab.title,
                    precomputedFingerprint: tab.fingerprint,
                    restorePage: tab.pageIndex,
                    restoreZoom: zoom,
                    bookmarks: tab.bookmarks,
                    token: token
                )
            }
        }
    }

    public func closeTab(id tabID: String) {
        let closedIndex = openTabs.firstIndex(where: { $0.id == tabID })
        openTabs.removeAll { $0.id == tabID }
        guard activeTabID == tabID else { return }
        if !openTabs.isEmpty {
            let nextIndex = min(closedIndex ?? 0, openTabs.count - 1)
            activeTabID = nil
            switchTab(to: openTabs[nextIndex].id)
        } else {
            _ = beginNewDocumentLoadToken()
            activeTabID = nil
            currentPDFURL = nil
            currentSourceEPUBURL = nil
            currentEPUBBook = nil
            epubChapterStartPages = []
            cachedPDFDocument = nil
            currentDocumentTitle = ""
            currentDocumentFingerprint = ""
            currentDocumentPageCount = 1
            pdfOutlineItems = []
            currentBookmarks = []
            restorePageIndex = nil
            restoreZoomScale = nil
            activePageIndex = 0
            currentPageLayer = nil
            activeSelection = nil
            hoverLookupTarget = nil
            translationResult = nil
            translationErrorMessage = nil
            savedHighlights = []
            ocrCorrectionsByPage = [:]
            isLoadingDocument = false
            loadingStageDescription = nil
            loadingProgress = nil
            strokeEditor.replaceAllStrokes([])
            diagnostics.updateStrokeStats(strokes: 0, samples: 0)
            syncArcControllerUndoFlags()
            canvasRevisionToken += 1
            isReaderActive = false
        }
    }

    private func persistActiveTabReadingSnapshot() {
        guard let currentID = activeTabID,
              let idx = openTabs.firstIndex(where: { $0.id == currentID }) else {
            return
        }
        openTabs[idx].pageIndex = activePageIndex
        if currentZoomScale > 0.1 {
            openTabs[idx].zoomScale = Double(currentZoomScale)
        }
        openTabs[idx].bookmarks = currentBookmarks
    }

    private func registerOrActivateTab(
        url: URL,
        title: String,
        format: DocumentMediaFormat,
        fingerprint: String,
        pageIndex: Int,
        zoomScale: Double,
        bookmarks: Set<Int>
    ) {
        let tabID = fingerprint.isEmpty ? url.lastPathComponent : fingerprint
        let standardizedURL = url.standardizedFileURL
        if let idx = openTabs.firstIndex(where: {
            $0.id == tabID
            || (!fingerprint.isEmpty && $0.fingerprint == fingerprint)
            || $0.fileURL.standardizedFileURL == standardizedURL
        }) {
            openTabs[idx] = OpenDocumentTab(
                id: tabID,
                title: title,
                fileURL: url,
                mediaFormat: format,
                fingerprint: fingerprint,
                pageIndex: pageIndex,
                zoomScale: zoomScale,
                bookmarks: bookmarks
            )
            for dupIdx in openTabs.indices.reversed() where dupIdx != idx {
                let candidate = openTabs[dupIdx]
                if candidate.id == tabID
                    || (!fingerprint.isEmpty && candidate.fingerprint == fingerprint)
                    || candidate.fileURL.standardizedFileURL == standardizedURL {
                    openTabs.remove(at: dupIdx)
                }
            }
            activeTabID = tabID
        } else {
            let tab = OpenDocumentTab(
                id: tabID,
                title: title,
                fileURL: url,
                mediaFormat: format,
                fingerprint: fingerprint,
                pageIndex: pageIndex,
                zoomScale: zoomScale,
                bookmarks: bookmarks
            )
            openTabs.append(tab)
            activeTabID = tabID
        }
    }

    private func loadAnnotationsAndCorrections(forDocumentID docID: String) async {
        let loadedStrokes = await databaseStore.loadStrokes(forDocumentID: docID)
        let loadedHighlights = await databaseStore.loadHighlights(forDocumentID: docID)
        let loadedCorrections = await databaseStore.loadOCRCorrections(forDocumentID: docID)

        guard docID == currentDocumentFingerprint else { return }
        if strokeEditor.strokes.isEmpty {
            strokeEditor.replaceAllStrokes(loadedStrokes)
        } else if !loadedStrokes.isEmpty {
            let existingIDs = Set(strokeEditor.strokes.map(\.id))
            let missing = loadedStrokes.filter { !existingIDs.contains($0.id) }
            if !missing.isEmpty {
                strokeEditor.replaceAllStrokes(missing + strokeEditor.strokes)
            }
        }
        savedHighlights = loadedHighlights
        ocrCorrectionsByPage = loadedCorrections
        diagnostics.updateStrokeStats(strokes: strokeEditor.strokes.count, samples: strokeEditor.totalSampleCount)
        syncArcControllerUndoFlags()
        canvasRevisionToken += 1
    }

    public func deleteLibraryAsset(_ asset: LibraryAssetRecord) {
        let fileURL = assetsDirectory.appendingPathComponent(asset.localFileName)
        try? FileManager.default.removeItem(at: fileURL)
        Task { @MainActor [weak self] in
            guard let self else { return }
            await self.databaseStore.deleteAsset(assetID: asset.assetID)
            self.libraryAssets = await self.databaseStore.listAssets()
        }
        closeTab(id: asset.assetID)
    }

    public func updateAssetFolder(_ asset: LibraryAssetRecord, folderName: String) {
        var updated = asset
        updated.folderName = folderName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "默认资料夹" : folderName
        Task { @MainActor [weak self] in
            guard let self else { return }
            await self.databaseStore.upsertAsset(updated)
            self.libraryAssets = await self.databaseStore.listAssets()
        }
    }

    public func verifyAssetIntegrity(_ asset: LibraryAssetRecord) -> Bool {
        let url = assetsDirectory.appendingPathComponent(asset.localFileName)
        return LocalPDFImporter.verifyIntegrity(of: url, expectedSHA256: asset.sha256)
    }

    public func updateReadingPosition(pageIndex: Int, zoomScale: CGFloat) {
        let clampedPage = max(0, min(currentDocumentPageCount - 1, pageIndex))
        let pageChanged = clampedPage != activePageIndex
        if pageChanged {
            let now = Date()
            if let prevTs = lastPageTurnTimestamp {
                let delta = now.timeIntervalSince(prevTs)
                if delta >= 6.0 && delta <= 240.0 {
                    estimatedSecondsPerPage = estimatedSecondsPerPage * 0.7 + delta * 0.3
                }
            }
            lastPageTurnTimestamp = now
        }
        activePageIndex = clampedPage
        currentZoomScale = zoomScale
        if pageChanged, let pdfURL = currentPDFURL {
            Task { await loadPageLayer(pageIndex: clampedPage) }
            textExtractor.prefetchPages(
                around: clampedPage,
                totalPageCount: currentDocumentPageCount,
                source: .url(pdfURL),
                documentFingerprint: currentDocumentFingerprint,
                recognitionLanguages: ocrLanguages
            )
        }
        if let tabIdx = openTabs.firstIndex(where: { $0.id == activeTabID }) {
            openTabs[tabIdx].pageIndex = clampedPage
            openTabs[tabIdx].zoomScale = Double(zoomScale)
            openTabs[tabIdx].bookmarks = currentBookmarks
        }

        let docID = currentDocumentFingerprint
        let bookmarksSnapshot = currentBookmarks.sorted()
        readingStateSaveTask?.cancel()
        readingStateSaveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled, let self, !docID.isEmpty else { return }
            await self.databaseStore.updateReadingState(
                assetID: docID,
                page: clampedPage,
                zoomScale: Double(zoomScale),
                bookmarks: bookmarksSnapshot
            )
            if let idx = self.libraryAssets.firstIndex(where: { $0.assetID == docID }) {
                self.libraryAssets[idx].lastReadPage = clampedPage
                self.libraryAssets[idx].lastZoomScale = Double(zoomScale)
                self.libraryAssets[idx].bookmarks = bookmarksSnapshot
            }
        }
    }

    public func toggleCurrentPageBookmark() {
        if currentBookmarks.contains(activePageIndex) {
            currentBookmarks.remove(activePageIndex)
        } else {
            currentBookmarks.insert(activePageIndex)
        }
        updateReadingPosition(pageIndex: activePageIndex, zoomScale: currentZoomScale)
    }

    // MARK: - R5 实用小巧思：丝带双位书签 & 章节阅读节奏估算

    public func pinCurrentPageAsPrimaryRibbon() {
        ribbonPrimaryPageIndex = activePageIndex
        if ribbonPeekPageIndex == activePageIndex {
            ribbonPeekPageIndex = nil
        }
        showSelectionBanner("已将第 \(activePageIndex + 1) 页钉为主阅读丝带")
    }

    public func toggleRibbonPeekJump() {
        guard let primary = ribbonPrimaryPageIndex else {
            ribbonPrimaryPageIndex = activePageIndex
            ribbonPeekPageIndex = nil
            showSelectionBanner("已钉住主阅读丝带 P\(activePageIndex + 1)，翻阅他处后可一键回溯")
            return
        }
        if activePageIndex != primary {
            ribbonPeekPageIndex = activePageIndex
            jumpToPage(primary)
            showSelectionBanner("已回溯主阅读页 P\(primary + 1)（再点返回 P\(activePageIndex + 1)）")
        } else if let peek = ribbonPeekPageIndex, peek != primary {
            jumpToPage(peek)
            showSelectionBanner("已跳回参考页 P\(peek + 1)")
        } else {
            showSelectionBanner("当前位于主丝带页 P\(primary + 1)")
        }
    }

    public func clearRibbonBookmarks() {
        ribbonPrimaryPageIndex = nil
        ribbonPeekPageIndex = nil
    }

    public var currentOutlineSectionRange: (title: String, startPage: Int, endPage: Int)? {
        if !pdfOutlineItems.isEmpty {
            let sorted = pdfOutlineItems.sorted { $0.pageIndex < $1.pageIndex }
            if let idx = sorted.lastIndex(where: { $0.pageIndex <= activePageIndex }) {
                let current = sorted[idx]
                let nextStart = sorted.dropFirst(idx + 1).first(where: { $0.pageIndex > current.pageIndex })?.pageIndex
                let endPage = max(current.pageIndex, (nextStart ?? currentDocumentPageCount) - 1)
                return (current.title, current.pageIndex, endPage)
            }
        }
        if currentMediaFormat == .epub, !epubChapterStartPages.isEmpty {
            if let idx = epubChapterStartPages.lastIndex(where: { $0 <= activePageIndex }) {
                let start = epubChapterStartPages[idx]
                let nextStart = epubChapterStartPages.indices.contains(idx + 1) ? epubChapterStartPages[idx + 1] : currentDocumentPageCount
                let endPage = max(start, nextStart - 1)
                let title = currentEPUBBook?.chapters.indices.contains(idx) == true
                    ? currentEPUBBook!.chapters[idx].title
                    : "第 \(idx + 1) 章"
                return (title, start, endPage)
            }
        }
        return nil
    }

    public var remainingPagesInCurrentChapter: Int {
        guard let range = currentOutlineSectionRange else {
            return max(0, currentDocumentPageCount - 1 - activePageIndex)
        }
        return max(0, range.endPage - activePageIndex)
    }

    public var estimatedMinutesRemainingInCurrentChapter: Int {
        let rem = remainingPagesInCurrentChapter
        guard rem > 0 else { return 0 }
        return max(1, Int((Double(rem) * estimatedSecondsPerPage / 60.0).rounded(.up)))
    }

    public func jumpToPage(_ pageIndex: Int) {
        let clamped = max(0, min(currentDocumentPageCount - 1, pageIndex))
        // EPUB 现已统一渲染为原生矢量 PDF；仅在无 PDF 回退路径下调用旧章节切换，防止与 updateEPUBChapterLayer 相互递归
        if currentMediaFormat == .epub && currentPDFURL == nil {
            updateEPUBChapterLayer(chapterIndex: clamped)
            return
        }
        requestedPageIndex = clamped
        jumpToPageToken += 1
    }

    public func setPDFZoomPreset(_ scale: CGFloat?) {
        requestedZoomScale = scale
        if let scale {
            currentZoomScale = scale
        }
        zoomRequestToken += 1
    }

    public func rerunOCRForCurrentPage() async {
        guard currentMediaFormat == .pdf else {
            showSelectionBanner("EPUB 为原生矢量文字，无需 OCR")
            return
        }
        guard let doc = cachedPDFDocument ?? currentPDFURL.flatMap({ PDFDocument(url: $0) }) else {
            return
        }
        cachedPDFDocument = doc
        textExtractor.invalidateCache(documentFingerprint: currentDocumentFingerprint, pageIndex: activePageIndex)
        ocrCorrectionsByPage.removeValue(forKey: activePageIndex)
        let layer = await textExtractor.pageTextLayer(
            for: doc,
            documentFingerprint: currentDocumentFingerprint,
            pageIndex: activePageIndex,
            recognitionLanguages: ocrLanguages,
            forceOCR: true,
            diagnostics: diagnostics
        )
        currentPageLayer = layer
        showSelectionBanner("已使用高精度 OCR 重提取第 \(activePageIndex + 1) 页")
    }

    public func clearOCRCorrectionForCurrentPage() {
        ocrCorrectionsByPage.removeValue(forKey: activePageIndex)
    }

    @MainActor
    private static func extractPDFOutline(from document: PDFDocument?) -> [PDFOutlineNode] {
        extractPDFOutlineOffMainThread(from: document)
    }

    private nonisolated static func extractPDFOutlineOffMainThread(from document: PDFDocument?) -> [PDFOutlineNode] {
        guard let doc = document, let root = doc.outlineRoot else { return [] }
        let pageCount = doc.pageCount
        var nodes: [PDFOutlineNode] = []
        var stack: [(PDFOutline, Int)] = []
        for i in stride(from: root.numberOfChildren - 1, through: 0, by: -1) {
            if let child = root.child(at: i) {
                stack.append((child, 0))
            }
        }
        while let (item, level) = stack.popLast() {
            let label = item.label?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !label.isEmpty, let page = item.destination?.page {
                let pageIdx = doc.index(for: page)
                if pageIdx >= 0 && pageIdx < pageCount {
                    nodes.append(
                        PDFOutlineNode(
                            id: "\(nodes.count)_\(pageIdx)_\(label)",
                            title: label,
                            pageIndex: pageIdx,
                            level: level
                        )
                    )
                    if nodes.count >= 250 { break }
                }
            }
            let nextLevel = min(3, level + 1)
            for i in stride(from: item.numberOfChildren - 1, through: 0, by: -1) {
                if let child = item.child(at: i) {
                    stack.append((child, nextLevel))
                }
            }
        }
        return nodes
    }

    // MARK: - 文字提取、OCR 纠错、Pencil 悬停识别与手指选词工具条

    public func loadPageLayer(pageIndex: Int) async {
        let docFP = currentDocumentFingerprint
        let layer: PageTextLayer?
        if let pdfURL = currentPDFURL {
            layer = await textExtractor.pageTextLayer(
                for: .url(pdfURL),
                documentFingerprint: docFP,
                pageIndex: pageIndex,
                recognitionLanguages: ocrLanguages,
                diagnostics: diagnostics
            )
            textExtractor.prefetchPages(
                around: pageIndex,
                totalPageCount: currentDocumentPageCount,
                source: .url(pdfURL),
                documentFingerprint: docFP,
                recognitionLanguages: ocrLanguages
            )
        } else if let doc = cachedPDFDocument {
            layer = await textExtractor.pageTextLayer(
                for: doc,
                documentFingerprint: docFP,
                pageIndex: pageIndex,
                recognitionLanguages: ocrLanguages,
                diagnostics: diagnostics
            )
        } else {
            return
        }
        guard docFP == currentDocumentFingerprint else { return }
        if pageIndex == activePageIndex || currentPageLayer == nil {
            currentPageLayer = layer
        }
    }

    public func pageLayerIfCachedOrLoad(pageIndex: Int) async -> PageTextLayer? {
        if let cur = currentPageLayer, cur.pageIndex == pageIndex {
            return cur
        }
        let docFP = currentDocumentFingerprint
        let layer: PageTextLayer?
        if let pdfURL = currentPDFURL {
            layer = await textExtractor.pageTextLayer(
                for: .url(pdfURL),
                documentFingerprint: docFP,
                pageIndex: pageIndex,
                recognitionLanguages: ocrLanguages,
                diagnostics: diagnostics
            )
        } else if let doc = cachedPDFDocument {
            layer = await textExtractor.pageTextLayer(
                for: doc,
                documentFingerprint: docFP,
                pageIndex: pageIndex,
                recognitionLanguages: ocrLanguages,
                diagnostics: diagnostics
            )
        } else {
            return nil
        }
        guard docFP == currentDocumentFingerprint else { return nil }
        if pageIndex == activePageIndex {
            currentPageLayer = layer
        }
        return layer
    }

    public func saveManualOCRCorrection(text: String, forPageIndex pageIndex: Int) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !currentDocumentFingerprint.isEmpty else { return }
        let correction = OCRPageCorrection(documentFingerprint: currentDocumentFingerprint, pageIndex: pageIndex, correctedText: trimmed)
        ocrCorrectionsByPage[pageIndex] = correction
        Task { @MainActor [weak self] in
            await self?.databaseStore.saveOCRCorrection(correction)
        }
    }

    @ObservationIgnored
    private var hoverLookupToken: Int = 0
    @ObservationIgnored
    private var translationRequestToken: Int = 0

    public func setActiveDictionaryPack(_ pack: DictionaryPackKind) {
        activeDictionaryPack = pack
        dictionaryRevisionToken &+= 1
        hoverLookupTarget = nil
        persistPreferences()
    }

    public func notifyDictionaryLibraryMutated() {
        dictionaryRevisionToken &+= 1
        hoverLookupTarget = nil
    }

    public func updateVisibleViewport(clipsByPage: [Int: PDFPageRect]) {
        guard let pdfURL = currentPDFURL, !currentDocumentFingerprint.isEmpty, !clipsByPage.isEmpty else { return }
        let docID = currentDocumentFingerprint
        let targetLang = targetLanguage
        let pageIndices = Array(clipsByPage.keys).sorted()
        if let centerPage = pageIndices.first {
            textExtractor.prefetchPages(
                around: centerPage,
                totalPageCount: currentDocumentPageCount,
                source: .url(pdfURL),
                documentFingerprint: docID,
                recognitionLanguages: ocrLanguages
            )
        }
        Task { @MainActor [weak self] in
            guard let self, docID == self.currentDocumentFingerprint else { return }
            var layers: [Int: PageTextLayer] = [:]
            for idx in pageIndices {
                if let layer = await self.pageLayerIfCachedOrLoad(pageIndex: idx) {
                    layers[idx] = layer
                }
            }
            guard docID == self.currentDocumentFingerprint else { return }
            self.viewportTranslator.updateVisibleViewport(
                documentFingerprint: docID,
                visiblePageClips: clipsByPage,
                pageLayers: layers,
                targetLanguage: targetLang
            )
        }
    }

    public func updateVisibleEPUBChapterForTranslation(chapter: EPUBChapter) {
        guard currentMediaFormat == .epub, !currentDocumentFingerprint.isEmpty else { return }
        let layer = EPUBDocumentService.makePageTextLayer(for: chapter, documentFingerprint: currentDocumentFingerprint)
        let fullClip = PDFPageRect(x: 0, y: 0, width: 612, height: 1000)
        viewportTranslator.updateVisibleViewport(
            documentFingerprint: currentDocumentFingerprint,
            visiblePageClips: [chapter.index: fullClip],
            pageLayers: [chapter.index: layer],
            targetLanguage: targetLanguage
        )
    }

    /// Apple Pencil 悬停识别：优先读取屏幕整句系统神经翻译作语境词义对齐，结合用户选定专业/通用大词典返回纯净译文。
    public func updateHoverLookup(pageIndex: Int, pagePoint: PDFPagePoint) {
        hoverLookupToken &+= 1
        let token = hoverLookupToken
        let chosenPack = activeDictionaryPack
        let targetLang = targetLanguage
        let docID = currentDocumentFingerprint

        Task { @MainActor [weak self] in
            guard let self else { return }
            let layer = await self.pageLayerIfCachedOrLoad(pageIndex: pageIndex)
            guard token == self.hoverLookupToken else { return }
            guard let layer else {
                self.hoverLookupTarget = nil
                return
            }
            guard let initialHit = HoverLookupEngine.resolveHover(
                at: pagePoint,
                in: layer,
                documentFingerprint: docID,
                savedEntries: self.translationEngine.savedEntries,
                selectionEngine: self.selectionEngine,
                dictionaryPack: chosenPack,
                sentenceTranslation: nil,
                dictionaryService: self.dictionaryService
            ) else {
                self.hoverLookupTarget = nil
                return
            }

            let cachedSentenceTrans = self.viewportTranslator.cachedTranslation(
                forSentence: initialHit.contextSentence,
                targetLanguage: targetLang
            )
            let immediateHit: HoverLookupResult = if let cachedSentenceTrans {
                HoverLookupEngine.resolveHover(
                    at: pagePoint,
                    in: layer,
                    documentFingerprint: docID,
                    savedEntries: self.translationEngine.savedEntries,
                    selectionEngine: self.selectionEngine,
                    dictionaryPack: chosenPack,
                    sentenceTranslation: cachedSentenceTrans,
                    dictionaryService: self.dictionaryService
                ) ?? initialHit
            } else {
                initialHit
            }

            if self.hoverLookupTarget?.spokenText != immediateHit.spokenText
                || self.hoverLookupTarget?.pageIndex != immediateHit.pageIndex
                || self.hoverLookupTarget?.primaryPageRect != immediateHit.primaryPageRect
                || self.hoverLookupTarget?.contextualTranslation != immediateHit.contextualTranslation
                || self.hoverLookupTarget?.dictionaryTranslation != immediateHit.dictionaryTranslation {
                self.hoverLookupTarget = immediateHit
            }

            if cachedSentenceTrans == nil {
                let sentenceTrans = await self.viewportTranslator.resolveSentenceTranslationOnDemand(
                    sentence: immediateHit.contextSentence,
                    sourceLanguage: immediateHit.sourceLanguage,
                    targetLanguage: targetLang,
                    documentFingerprint: docID,
                    pageIndex: pageIndex
                )
                guard token == self.hoverLookupToken else { return }

                var directWord: String?
                if self.dictionaryService.lookup(wordOrPhrase: immediateHit.spokenText, pack: chosenPack) == nil {
                    #if canImport(Translation)
                    directWord = try? await self.systemTranslationBridge.translateDirectly(
                        text: immediateHit.spokenText,
                        sourceLanguage: immediateHit.sourceLanguage,
                        targetLanguage: targetLang
                    )
                    guard token == self.hoverLookupToken else { return }
                    #endif
                }

                if sentenceTrans != nil || directWord != nil,
                   let refined = HoverLookupEngine.resolveHover(
                    at: pagePoint,
                    in: layer,
                    documentFingerprint: docID,
                    savedEntries: self.translationEngine.savedEntries,
                    selectionEngine: self.selectionEngine,
                    dictionaryPack: chosenPack,
                    sentenceTranslation: sentenceTrans,
                    directWordTranslation: directWord,
                    dictionaryService: self.dictionaryService
                   ) {
                    if refined.contextualTranslation != self.hoverLookupTarget?.contextualTranslation
                        || refined.dictionaryTranslation != self.hoverLookupTarget?.dictionaryTranslation {
                        self.hoverLookupTarget = refined
                    }
                }
            }
        }
    }

    public func clearHoverLookup() {
        hoverLookupToken &+= 1
        hoverLookupTarget = nil
    }

    public func handleTapSelection(pageIndex: Int, pagePoint: PDFPagePoint) {
        Task {
            activePageIndex = pageIndex
            guard let layer = await pageLayerIfCachedOrLoad(pageIndex: pageIndex) else { return }
            guard let selection = selectionEngine.select(
                at: pagePoint,
                granularity: selectionGranularity,
                in: layer,
                documentFingerprint: currentDocumentFingerprint
            ) else {
                activeSelection = nil
                translationResult = nil
                isDetailTranslationWindowOpen = false
                canvasRevisionToken += 1
                return
            }
            activeSelection = selection
            hoverLookupTarget = nil
            canvasRevisionToken += 1
            await translateCurrentSelection()
        }
    }

    public func handleRangeSelection(pageIndex: Int, from startPoint: PDFPagePoint, to endPoint: PDFPagePoint, isFinal: Bool = true) {
        Task {
            activePageIndex = pageIndex
            guard let layer = await pageLayerIfCachedOrLoad(pageIndex: pageIndex) else { return }
            guard let selection = selectionEngine.selectRange(
                from: startPoint,
                to: endPoint,
                granularity: .customRange,
                in: layer,
                documentFingerprint: currentDocumentFingerprint
            ) else {
                return
            }
            activeSelection = selection
            hoverLookupTarget = nil
            canvasRevisionToken += 1
            if isFinal {
                await translateCurrentSelection()
            }
        }
    }

    public func adjustSelectionEdge(pageIndex: Int, isStartEdge: Bool, to point: PDFPagePoint, isFinal: Bool) {
        guard let current = activeSelection, current.pageIndex == pageIndex else { return }
        Task {
            guard let layer = await pageLayerIfCachedOrLoad(pageIndex: pageIndex),
                  let edgeSel = selectionEngine.select(
                    at: point,
                    granularity: .character,
                    in: layer,
                    documentFingerprint: currentDocumentFingerprint
                  ) else {
                return
            }
            let anchorLoc = isStartEdge ? current.normalizedRange.upperBound : current.normalizedRange.location
            let movingLoc = isStartEdge ? edgeSel.normalizedRange.location : edgeSel.normalizedRange.upperBound
            let low = min(anchorLoc, movingLoc)
            let high = max(anchorLoc, movingLoc)
            guard high > low,
                  let updated = selectionEngine.selectNormalizedRange(
                    UTF16Range(location: low, length: high - low),
                    granularity: .customRange,
                    in: layer,
                    documentFingerprint: currentDocumentFingerprint
                  ) else {
                return
            }
            activeSelection = updated
            canvasRevisionToken += 1
            if isFinal {
                await translateCurrentSelection()
            }
        }
    }

    public func updateGranularity(_ granularity: SelectionGranularity) {
        selectionGranularity = granularity
        guard let current = activeSelection, let layer = currentPageLayer else { return }
        if let updated = selectionEngine.selectNormalizedRange(
            current.normalizedRange,
            granularity: granularity,
            in: layer,
            documentFingerprint: currentDocumentFingerprint
        ) {
            activeSelection = updated
            canvasRevisionToken += 1
            Task { await translateCurrentSelection() }
        }
    }

    public func translateCurrentSelection() async {
        guard let selection = activeSelection else { return }
        translationRequestToken &+= 1
        let reqToken = translationRequestToken
        let detectedSource = sourceLanguageOverride == "auto"
            ? ContextTranslationEngine.detectLanguageCode(for: selection.selectedNormalizedText)
            : sourceLanguageOverride
        let context = ContextTranslationEngine.extractDeterministicContext(from: selection)
        let glossaryHints = translationEngine.matchingGlossaryHints(for: selection)

        // 0ms 即时兜底：统一走 ContextTranslationEngine 离线语境对齐，彻底杜绝截断拼接与假音译
        translationResult = ContextTranslationEngine.offlineContextResult(
            for: selection,
            targetLanguage: targetLanguage,
            savedEntries: translationEngine.savedEntries,
            pack: activeDictionaryPack,
            dictionaryService: dictionaryService
        )
        translationErrorMessage = nil
        isTranslating = true
        defer {
            if reqToken == translationRequestToken {
                isTranslating = false
            }
        }

        let request = ContextTranslationRequest(
            selectionRevision: selection.selectionRevision,
            targetText: selection.selectedNormalizedText,
            contextText: context,
            sourceLanguage: detectedSource,
            targetLanguage: targetLanguage,
            granularity: selection.granularity,
            glossaryHints: glossaryHints,
            domainHint: activeDictionaryPack.title
        )

        if engineKind == .openAICompatible {
            if let result = await translationEngine.translateWithOfflineFallback(
                request: request,
                engineKind: engineKind,
                openAIConfig: openAIConfig,
                dictionaryPack: activeDictionaryPack,
                dictionaryService: dictionaryService,
                diagnostics: diagnostics
            ), reqToken == translationRequestToken, selection.selectionRevision == activeSelection?.selectionRevision {
                translationResult = result
                translationErrorMessage = nil
            }
            return
        }

        let sentenceTrans = await viewportTranslator.resolveSentenceTranslationOnDemand(
            sentence: context,
            sourceLanguage: detectedSource,
            targetLanguage: targetLanguage,
            documentFingerprint: selection.documentFingerprint,
            pageIndex: selection.pageIndex
        )
        guard reqToken == translationRequestToken && selection.selectionRevision == activeSelection?.selectionRevision else { return }

        let directTranslation = try? await translationEngine.translate(
            request: request,
            engineKind: .systemAppleTranslation,
            openAIConfig: openAIConfig
        )
        guard reqToken == translationRequestToken && selection.selectionRevision == activeSelection?.selectionRevision else { return }

        let trimmedTarget = selection.selectedNormalizedText.trimmingCharacters(in: .whitespacesAndNewlines)
        let isWordOrPhrase = (selection.granularity == .word || selection.granularity == .phrase || !trimmedTarget.contains(" "))
        if isWordOrPhrase {
            let dual = HoverLookupEngine.dualMeanings(
                for: selection.selectedNormalizedText,
                contextSentence: context,
                savedEntries: translationEngine.savedEntries,
                dictionaryPack: activeDictionaryPack,
                sentenceTranslation: sentenceTrans,
                directWordTranslation: directTranslation?.primaryTranslation,
                dictionaryService: dictionaryService
            )
            let containsHan: (String) -> Bool = { text in
                text.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) || (0x3400...0x4DBF).contains($0.value) }
            }
            let lowerTarget = trimmedTarget.lowercased()
            let shouldUseDualResult: Bool = {
                if selection.granularity == .phrase {
                    let isKnownPhrase = dictionaryService.containsMultiWordPhrase(trimmedTarget)
                        || HoverLookupEngine.knownCollocations[lowerTarget] != nil
                    let dualHasValidHan = containsHan(dual.contextMeaning)
                        && dual.contextMeaning.caseInsensitiveCompare(trimmedTarget) != .orderedSame
                    return isKnownPhrase || dualHasValidHan
                }
                return true
            }()
            if shouldUseDualResult {
                let dbDetails = dictionaryService.lookup(wordOrPhrase: selection.selectedNormalizedText, pack: activeDictionaryPack)?.structuredDetails
                let summaryText = dual.dictionarySummary.isEmpty || dual.dictionarySummary == dual.contextMeaning ? nil : dual.dictionarySummary
                translationResult = ContextTranslationResult(
                    selectionRevision: selection.selectionRevision,
                    targetText: selection.selectedNormalizedText,
                    contextText: context,
                    sourceLanguage: detectedSource,
                    targetLanguage: targetLanguage,
                    primaryTranslation: dual.contextMeaning,
                    partOfSpeech: nil,
                    phonetic: dbDetails?.phonetic,
                    senseNote: summaryText,
                    otherMeanings: dbDetails?.secondarySenses ?? [],
                    relatedPhrases: dbDetails?.collocations ?? [],
                    mode: .contextAware,
                    engineName: sentenceTrans != nil ? "系统神经语境对齐 · \(activeDictionaryPack.shortBadge)" : activeDictionaryPack.title,
                    fromCache: directTranslation?.fromCache ?? false,
                    elapsedMs: directTranslation?.elapsedMs ?? 0.5
                )
            }
            translationErrorMessage = nil
        } else if let directTranslation, !directTranslation.primaryTranslation.isEmpty {
            translationResult = ContextTranslationResult(
                selectionRevision: selection.selectionRevision,
                targetText: selection.selectedNormalizedText,
                contextText: context,
                sourceLanguage: detectedSource,
                targetLanguage: targetLanguage,
                primaryTranslation: directTranslation.primaryTranslation,
                senseNote: nil,
                mode: .contextAware,
                engineName: "Apple 系统翻译",
                fromCache: directTranslation.fromCache,
                elapsedMs: directTranslation.elapsedMs
            )
            translationErrorMessage = nil
        } else if let sentenceTrans, !sentenceTrans.isEmpty {
            translationResult = ContextTranslationResult(
                selectionRevision: selection.selectionRevision,
                targetText: selection.selectedNormalizedText,
                contextText: context,
                sourceLanguage: detectedSource,
                targetLanguage: targetLanguage,
                primaryTranslation: sentenceTrans,
                senseNote: nil,
                mode: .contextAware,
                engineName: "Apple 系统整句翻译",
                fromCache: true,
                elapsedMs: 0.4
            )
            translationErrorMessage = nil
        }
    }

    // MARK: - 选区编辑浮条动作（复制 / 翻译 / 编辑 / 查询 / 共享）

    public func copyCurrentSelectionToPasteboard() {
        guard let sel = activeSelection else { return }
        UIPasteboard.general.string = sel.selectedNormalizedText
        showSelectionBanner("已复制「\(String(sel.selectedNormalizedText.prefix(24)))」")
    }

    public func openDetailTranslationForSelection() {
        guard activeSelection != nil else { return }
        isFloatingTranslatorOpen = true
        isDetailTranslationWindowOpen = true
        if translationResult == nil {
            Task { await translateCurrentSelection() }
        }
    }

    public func beginEditingCurrentSelection() {
        guard let sel = activeSelection else { return }
        selectionEditTranslationDraft = translationResult?.primaryTranslation ?? ""
        selectionEditNoteDraft = translationResult?.senseNote ?? ""
        if selectionEditTranslationDraft.isEmpty {
            let dual = HoverLookupEngine.dualMeanings(
                for: sel.selectedNormalizedText,
                contextSentence: sel.contextSentence,
                savedEntries: translationEngine.savedEntries,
                dictionaryPack: activeDictionaryPack,
                dictionaryService: dictionaryService
            )
            selectionEditTranslationDraft = dual.contextMeaning
            selectionEditNoteDraft = dual.dictionarySummary
        }
        isSelectionEditSheetOpen = true
    }

    public func saveEditedSelectionTranslation() {
        guard let sel = activeSelection else { return }
        let trans = selectionEditTranslationDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trans.isEmpty else { return }
        let note = selectionEditNoteDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        let entry = SavedDictionaryEntry(
            wordOrPhrase: sel.selectedNormalizedText,
            translation: trans,
            contextSentence: sel.contextSentence,
            sourceLanguage: ContextTranslationEngine.detectLanguageCode(for: sel.selectedNormalizedText),
            targetLanguage: targetLanguage,
            documentFingerprint: sel.documentFingerprint,
            pageIndex: sel.pageIndex,
            note: note
        )
        translationEngine.upsertEntry(entry)
        translationResult = ContextTranslationResult(
            selectionRevision: sel.selectionRevision,
            targetText: sel.selectedNormalizedText,
            contextText: sel.contextSentence,
            sourceLanguage: entry.sourceLanguage,
            targetLanguage: targetLanguage,
            primaryTranslation: trans,
            partOfSpeech: translationResult?.partOfSpeech ?? "自定义",
            phonetic: translationResult?.phonetic,
            senseNote: note.isEmpty ? nil : note,
            otherMeanings: translationResult?.otherMeanings ?? [],
            relatedPhrases: translationResult?.relatedPhrases ?? [],
            mode: .contextAware,
            engineName: "用户编辑注释",
            fromCache: true,
            elapsedMs: 0
        )
        isSelectionEditSheetOpen = false
        showSelectionBanner("已保存自定义释义与注释到个人词典")
    }

    public func queryCurrentSelection() {
        guard let sel = activeSelection else { return }
        let query = sel.selectedNormalizedText
        Task {
            await performGlobalSearch(query)
        }
        isSearchSheetOpen = true
    }

    public func shareCurrentSelection() {
        guard let sel = activeSelection else { return }
        let summary: String
        if let trans = translationResult?.primaryTranslation, !trans.isEmpty {
            summary = "《\(currentDocumentTitle)》第 \(sel.pageIndex + 1) 页摘录：\n「\(sel.selectedNormalizedText)」\n释义：\(trans)"
        } else {
            summary = "《\(currentDocumentTitle)》第 \(sel.pageIndex + 1) 页摘录：\n\(sel.selectedNormalizedText)"
        }
        shareSheetItems = [summary]
        isShareSheetOpen = true
    }

    private func showSelectionBanner(_ message: String) {
        selectionActionBanner = message
        bannerClearTask?.cancel()
        bannerClearTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            guard !Task.isCancelled else { return }
            self?.selectionActionBanner = nil
        }
    }

    public func speakSelectionText(_ text: String, languageCode: String? = nil) {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let audioSession = AVAudioSession.sharedInstance()
        try? audioSession.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? audioSession.setActive(true)
        if speechSynthesizer.isSpeaking {
            speechSynthesizer.stopSpeaking(at: .immediate)
        }
        let utterance = AVSpeechUtterance(string: text)
        let lang = languageCode ?? ContextTranslationEngine.detectLanguageCode(for: text)
        utterance.voice = AVSpeechSynthesisVoice(language: lang)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.92
        speechSynthesizer.speak(utterance)
    }

    public func addHighlightFromCurrentSelection() {
        guard let sel = activeSelection else { return }
        let exists = savedHighlights.contains {
            $0.documentFingerprint == sel.documentFingerprint
                && $0.pageIndex == sel.pageIndex
                && $0.normalizedRange == sel.normalizedRange
        }
        guard !exists else {
            showSelectionBanner("该处已有高亮")
            return
        }
        let annotation = TextHighlightAnnotation(
            documentFingerprint: sel.documentFingerprint,
            pageIndex: sel.pageIndex,
            normalizedRange: sel.normalizedRange,
            snapshotText: sel.selectedNormalizedText,
            pageBounds: sel.pageBounds
        )
        savedHighlights.append(annotation)
        canvasRevisionToken += 1
        scheduleAnnotationSave()
        showSelectionBanner("已高亮标黄原文")
    }

    public func saveCurrentTranslationToDictionary(note: String? = nil) {
        guard let sel = activeSelection, let res = translationResult else { return }
        let context = ContextTranslationEngine.extractDeterministicContext(from: sel)
        let entry = SavedDictionaryEntry(
            wordOrPhrase: sel.selectedNormalizedText,
            translation: res.primaryTranslation,
            contextSentence: context.isEmpty ? sel.contextSentence : context,
            sourceLanguage: res.sourceLanguage,
            targetLanguage: res.targetLanguage,
            documentFingerprint: sel.documentFingerprint,
            pageIndex: sel.pageIndex,
            note: note
        )
        translationEngine.upsertEntry(entry)
        showSelectionBanner("已附带语境例句收录到个人词典")
    }

    public func saveHoverLookupToDictionary(_ hover: HoverLookupResult, note: String? = nil) {
        let word = hover.spokenText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !word.isEmpty else { return }
        let preferredMeaning = hover.structuredDetails?.primarySense ?? hover.contextualTranslation
        let entry = SavedDictionaryEntry(
            wordOrPhrase: word,
            translation: preferredMeaning,
            contextSentence: hover.contextSentence,
            sourceLanguage: hover.sourceLanguage,
            targetLanguage: targetLanguage,
            documentFingerprint: currentDocumentFingerprint,
            pageIndex: hover.pageIndex,
            note: note ?? hover.structuredDetails?.inflectionRelation
        )
        translationEngine.upsertEntry(entry)
        showSelectionBanner("已收藏「\(word)」及语境例句")
    }

    public func dismissActiveTranslation() {
        isFloatingTranslatorOpen = false
        isDetailTranslationWindowOpen = false
        isSelectionEditSheetOpen = false
        translationResult = nil
        translationErrorMessage = nil
        activeSelection = nil
        isTranslating = false
        canvasRevisionToken += 1
    }

    // MARK: - 无压缩跨页矢量书写、物理直尺、弧形工具盘与 Pencil 手势动作

    public func commitCrossPageStrokeGroup(_ strokes: [StrokeRecord]) {
        guard !strokes.isEmpty else { return }
        strokeEditor.addStrokeGroup(strokes)
        onCanvasStrokeMutated()
        canvasRevisionToken += 1
    }

    public func onCanvasStrokeMutated() {
        diagnostics.updateStrokeStats(strokes: strokeEditor.strokes.count, samples: strokeEditor.totalSampleCount)
        syncArcControllerUndoFlags()
        scheduleAnnotationSave()
    }

    public func undoStroke() {
        strokeEditor.undo()
        onCanvasStrokeMutated()
        canvasRevisionToken += 1
    }

    public func redoStroke() {
        strokeEditor.redo()
        onCanvasStrokeMutated()
        canvasRevisionToken += 1
    }

    public func clearCurrentPageStrokes() {
        strokeEditor.clearStrokes(onPage: activePageIndex)
        onCanvasStrokeMutated()
        canvasRevisionToken += 1
        showSelectionBanner("已清空第 \(activePageIndex + 1) 页手写（可撤销）")
    }

    public func clearAllStrokes() {
        strokeEditor.clearAll()
        onCanvasStrokeMutated()
        canvasRevisionToken += 1
    }

    public func toggleRuler(in viewportSize: CGSize? = nil) {
        rulerState.isVisible.toggle()
        if rulerState.isVisible, let viewportSize, viewportSize.width > 120, viewportSize.height > 120 {
            rulerState.center = CGPoint(x: viewportSize.width * 0.5, y: viewportSize.height * 0.52)
        }
    }

    public func cycleInkColor() {
        let palette = Self.availableInkColors
        if let idx = palette.firstIndex(where: { $0.hex.caseInsensitiveCompare(brushHexColor) == .orderedSame }) {
            brushHexColor = palette[(idx + 1) % palette.count].hex
        } else {
            brushHexColor = palette[0].hex
        }
    }

    public func handleArcSlotSelection(_ slot: ArcPaletteSlotKind) {
        switch slot {
        case .fountainPen:
            workspaceTool = .fountainPen
            arcController.close()
        case .brushPen:
            workspaceTool = .brushPen
            arcController.close()
        case .neutralPen:
            workspaceTool = .neutralPen
            arcController.close()
        case .highlighter:
            workspaceTool = .highlighter
            arcController.close()
        case .inkColor:
            cycleInkColor()
        case .lasso:
            workspaceTool = .lasso
            arcController.close()
        case .geometryAssist:
            geometryAssistEnabled.toggle()
            arcController.close()
        case .precisionTarget:
            workspaceTool = .graphitePencil
            arcController.close()
        case .eraser:
            workspaceTool = .eraser
            arcController.close()
        }
    }

    public func handleOuterArcSlotSelection(_ slot: ArcPaletteOuterSlotKind) {
        switch slot {
        case .undo:
            undoStroke()
        case .redo:
            redoStroke()
        case .rulerToggle:
            toggleRuler()
            arcController.close()
        case .readSelect:
            workspaceTool = .readSelect
            arcController.close()
        case .paletteTune:
            isInkDrawerOpen.toggle()
            cycleInkColor()
        }
    }

    /// 遵循核心指令：
    /// 1. 当 Pencil 悬停在词/词组上方时按下轻捏（Squeeze）优先自动朗读；
    /// 2. 未悬停选词时轻捏召唤双层工具弧盘（外层通用、内层标记，边缘悬浮伸长、离开自动缩回）。
    public func executePencilShortcut(_ action: PencilShortcutAction, at location: CGPoint?, containerBounds: CGRect) {
        if let hover = hoverLookupTarget,
           (action == .followSystem || action == .toggleArcPalette) {
            speakSelectionText(hover.spokenText, languageCode: hover.sourceLanguage)
            lastSpokenHoverText = hover.spokenText
            arcController.triggerSelectionFeedback()
            return
        }

        switch action {
        case .followSystem, .toggleArcPalette:
            let center = location ?? CGPoint(x: containerBounds.midX, y: containerBounds.midY)
            arcController.toggle(at: center, within: containerBounds)
        case .switchEraser:
            if workspaceTool == .eraser {
                workspaceTool = previousNonEraserOrOtherTool == .eraser ? .neutralPen : previousNonEraserOrOtherTool
            } else {
                workspaceTool = .eraser
            }
        case .switchPrevious:
            workspaceTool = previousNonEraserOrOtherTool
        case .undo:
            undoStroke()
        case .ignore:
            break
        }
    }

    public func syncArcControllerUndoFlags() {
        arcController.canUndo = strokeEditor.canUndo
        arcController.canRedo = strokeEditor.canRedo
        arcController.currentInkHex = brushHexColor
        arcController.geometryAssistActive = geometryAssistEnabled
        if let slot = ArcPaletteSlotKind(rawValue: workspaceTool.rawValue) {
            arcController.selectedSlot = slot
        } else if workspaceTool == .graphitePencil {
            arcController.selectedSlot = .precisionTarget
        }
    }

    public func replayPencilFixture() {
        let url = Bundle.main.url(forResource: "sample_pencil_recording", withExtension: "json", subdirectory: "Fixtures")
            ?? Bundle.main.url(forResource: "sample_pencil_recording", withExtension: "json")
        guard let url,
              let data = try? Data(contentsOf: url),
              let fixture = try? JSONDecoder().decode(StrokeRecordingFixture.self, from: data) else {
            return
        }
        let stroke = StrokeRecord(
            pageIndex: activePageIndex,
            brush: fixture.brush,
            baseWidth: fixture.baseWidth,
            hexColor: fixture.hexColor,
            alpha: fixture.brush == .highlighter ? 0.34 : 1.0,
            samples: fixture.toConfirmedSamples()
        )
        strokeEditor.addStroke(stroke)
        onCanvasStrokeMutated()
        canvasRevisionToken += 1
    }

    // MARK: - 全文与词典检索（精简掉未启用的智库/记忆域）

    public func performGlobalSearch(_ query: String) async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            searchResults = []
            return
        }
        let rawHits = await databaseStore.searchGlobal(query: trimmed)
        var merged = rawHits.filter { $0.domain == .library || $0.domain == .dictionary || $0.domain == .ocrAnnotation }
        var seenIDs = Set(merged.map(\.id))

        for entry in translationEngine.savedEntries where entry.wordOrPhrase.localizedCaseInsensitiveContains(trimmed)
            || entry.translation.localizedCaseInsensitiveContains(trimmed)
            || entry.contextSentence.localizedCaseInsensitiveContains(trimmed) {
            let hitID = "dict_\(entry.id.uuidString)"
            if !seenIDs.contains(hitID) {
                seenIDs.insert(hitID)
                merged.append(GlobalSearchHit(
                    id: hitID,
                    domain: .dictionary,
                    title: "\(entry.wordOrPhrase) → \(entry.translation)",
                    snippet: entry.contextSentence,
                    documentFingerprint: entry.documentFingerprint,
                    pageIndex: entry.pageIndex
                ))
            }
        }
        searchResults = merged
    }

    public func navigateToSourceCitation(documentFingerprint: String?, pageIndex: Int?) {
        if let fp = documentFingerprint, !fp.isEmpty {
            if fp == currentDocumentFingerprint {
                if let p = pageIndex {
                    jumpToPage(p)
                }
                isReaderActive = true
                return
            }
            if let asset = libraryAssets.first(where: { $0.assetID == fp }) {
                openLibraryAsset(asset, activateReader: true, overrideRestorePage: pageIndex)
                return
            }
        }
        isReaderActive = true
    }

    public func openSearchHit(_ hit: GlobalSearchHit) {
        navigateToSourceCitation(documentFingerprint: hit.documentFingerprint, pageIndex: hit.pageIndex)
    }

    // MARK: - 导出、默认目录、备份与偏好持久化

    public func persistPreferences() {
        guard shouldPersistDefaults else { return }
        AppPreferencesStore.savePreferences(currentBackupPreferences())
    }

    public func currentBackupPreferences() -> StoredBackupPreferences {
        StoredBackupPreferences(
            engineKindRaw: engineKind.rawValue,
            openAIConfig: openAIConfig,
            targetLanguage: targetLanguage,
            sourceLanguageOverride: sourceLanguageOverride,
            ocrLanguages: ocrLanguages,
            gesturePreferences: gesturePreferences,
            backdropPresetRaw: backdropPreset.rawValue,
            customBackdropFileName: customBackdropFileName,
            backdropFrostDensity: backdropFrostDensity,
            rainIntensity: rainIntensity,
            palettePresetRaw: palettePreset.rawValue,
            carvedMotifRaw: carvedMotif.rawValue,
            readerBackdropPresetRaw: readerBackdropPreset.rawValue,
            readerCustomBackdropFileName: readerCustomBackdropFileName,
            readerBackdropFrostDensity: readerBackdropFrostDensity,
            readerPalettePresetRaw: readerPalettePreset.rawValue,
            skillTreeBackdropPresetRaw: skillTreeBackdropPreset.rawValue,
            skillTreeCustomBackdropFileName: skillTreeCustomBackdropFileName,
            skillTreeBackdropFrostDensity: skillTreeBackdropFrostDensity,
            skillTreePalettePresetRaw: skillTreePalettePreset.rawValue,
            activeDictionaryPackRaw: activeDictionaryPack.rawValue
        )
    }

    public func applyRestoredPreferences(_ prefs: StoredBackupPreferences) {
        engineKind = TranslationEngineKind(rawValue: prefs.engineKindRaw) ?? .systemAppleTranslation
        activeDictionaryPack = DictionaryPackKind(rawValue: prefs.activeDictionaryPackRaw) ?? .general
        openAIConfig = prefs.openAIConfig
        targetLanguage = prefs.targetLanguage
        sourceLanguageOverride = prefs.sourceLanguageOverride
        ocrLanguages = prefs.ocrLanguages
        gesturePreferences = prefs.gesturePreferences
        backdropPreset = BackdropPreset(rawValue: prefs.backdropPresetRaw) ?? .deepNordicGlass
        palettePreset = YuewenPalettePreset(rawValue: prefs.palettePresetRaw) ?? .emeraldApricot
        carvedMotif = CarvedMotifKind(rawValue: prefs.carvedMotifRaw) ?? .sunflower
        customBackdropFileName = prefs.customBackdropFileName
        backdropFrostDensity = prefs.backdropFrostDensity
        rainIntensity = prefs.rainIntensity
        readerBackdropPreset = BackdropPreset(rawValue: prefs.readerBackdropPresetRaw) ?? backdropPreset
        readerPalettePreset = YuewenPalettePreset(rawValue: prefs.readerPalettePresetRaw) ?? palettePreset
        readerCustomBackdropFileName = prefs.readerCustomBackdropFileName
        readerBackdropFrostDensity = prefs.readerBackdropFrostDensity
        skillTreeBackdropPreset = prefs.skillTreeBackdropPresetRaw.flatMap(BackdropPreset.init(rawValue:)) ?? backdropPreset
        skillTreePalettePreset = prefs.skillTreePalettePresetRaw.flatMap(YuewenPalettePreset.init(rawValue:)) ?? palettePreset
        skillTreeCustomBackdropFileName = prefs.skillTreeCustomBackdropFileName
        skillTreeBackdropFrostDensity = prefs.skillTreeBackdropFrostDensity ?? backdropFrostDensity
        syncActiveThemePalette()
        persistPreferences()
    }

    public func setDefaultExportFolder(_ folderURL: URL) {
        do {
            try AppPreferencesStore.saveDefaultExportFolder(folderURL)
            defaultExportFolderName = folderURL.lastPathComponent
            backupStatusMessage = "已设定默认导出目标目录：「\(folderURL.lastPathComponent)」"
        } catch {
            importErrorMessage = "无法保存默认导出文件夹权限：\(error.localizedDescription)"
        }
    }

    public func clearDefaultExportFolder() {
        AppPreferencesStore.clearDefaultExportFolder()
        defaultExportFolderName = nil
    }

    public func exportMergedAnnotatedPDF() -> URL? {
        guard let srcURL = currentPDFURL else { return nil }
        do {
            let destFolder = AppPreferencesStore.resolveDefaultExportFolder()
            let outURL = try DocumentExportService.exportMergedAnnotatedPDF(
                sourceURL: srcURL,
                displayName: currentDocumentTitle,
                strokes: strokeEditor.strokes,
                highlights: savedHighlights,
                destinationFolderURL: destFolder
            )
            lastExportedURL = outURL
            backupStatusMessage = "已非破坏式导出带批注 PDF：\(outURL.lastPathComponent)"
            return outURL
        } catch {
            importErrorMessage = error.localizedDescription
            return nil
        }
    }

    public func exportStandaloneAnnotationsJSON() -> URL? {
        do {
            let destFolder = AppPreferencesStore.resolveDefaultExportFolder()
            let outURL = try DocumentExportService.exportStandaloneAnnotationsJSON(
                documentFingerprint: currentDocumentFingerprint,
                displayName: currentDocumentTitle,
                strokes: strokeEditor.strokes,
                highlights: savedHighlights,
                ocrCorrections: Array(ocrCorrectionsByPage.values),
                destinationFolderURL: destFolder
            )
            lastExportedURL = outURL
            backupStatusMessage = "已导出独立批注 JSON：\(outURL.lastPathComponent)"
            return outURL
        } catch {
            importErrorMessage = error.localizedDescription
            return nil
        }
    }

    public func createFullBackup() async -> URL? {
        do {
            let destFolder = AppPreferencesStore.resolveDefaultExportFolder()
            let fileName = "YuewenBackup_\(Int(Date().timeIntervalSince1970)).yuewenbackup.zip"
            let destURL = destFolder?.appendingPathComponent(fileName)
            let result = try await BackupManager.createBackupArchive(
                database: databaseStore,
                assetsDirectory: assetsDirectory,
                preferences: currentBackupPreferences(),
                destinationURL: destURL
            )
            lastExportedURL = result.archiveURL
            backupStatusMessage = "完整备份成功（\(result.manifest.assets.count) 份资料，已剥离 API 密钥并完成 SHA-256 校验）。"
            return result.archiveURL
        } catch {
            importErrorMessage = error.localizedDescription
            return nil
        }
    }

    public func restoreFullBackup(from archiveURL: URL) async {
        do {
            let report = try await BackupManager.restoreBackupArchive(
                from: archiveURL,
                into: databaseStore,
                assetsDirectory: assetsDirectory,
                applyPreferences: { [weak self] prefs in
                    self?.applyRestoredPreferences(prefs)
                }
            )
            await translationEngine.loadPersistedDictionary()
            libraryAssets = await databaseStore.listAssets()
            await loadAnnotationsAndCorrections(forDocumentID: currentDocumentFingerprint)
            restoreReportNeedingCredentialAlert = report
            backupStatusMessage = "备份恢复成功：资料 \(report.restoredAssetCount) 份，笔迹 \(report.restoredStrokeCount) 条，高亮 \(report.restoredHighlightCount) 条，词典 \(report.restoredDictionaryCount) 条。"
        } catch {
            importErrorMessage = error.localizedDescription
        }
    }

    private func scheduleAnnotationSave() {
        let docID = currentDocumentFingerprint
        guard !docID.isEmpty else { return }
        let strokesCopy = strokeEditor.strokes
        let highlightsCopy = savedHighlights
        annotationSaveTask?.cancel()
        annotationSaveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 120_000_000)
            guard !Task.isCancelled, let self else { return }
            await self.databaseStore.saveAnnotations(documentID: docID, strokes: strokesCopy, highlights: highlightsCopy)
        }
    }

    // MARK: - R4 全行业知识科技树独立状态桥接（完全独立于阅读文档/生词/书签）

    public func loadTechTreeStateAsync() async {
        await BuiltInAllIndustryTechTree.preloadAsync()

        if ProcessInfo.processInfo.arguments.contains("-YUEWEN_RESET_TECHTREE") {
            techTreeGraphs = [BuiltInAllIndustryTechTree.graph]
            activeTechTreeID = BuiltInAllIndustryTechTree.graphID
            let fresh = TechTreeProgressState(graphID: BuiltInAllIndustryTechTree.graphID)
            techTreeProgressByID = [BuiltInAllIndustryTechTree.graphID: fresh]
            techTreeProgress = fresh
            isTechTreeLoaded = true
            refreshTechTreeMetrics(triggerCeremonyIfNewlyConquered: false)
            return
        }

        let snapshot = await techTreeStore.loadSnapshot()
        var mergedGraphs: [TechTreeGraph] = [BuiltInAllIndustryTechTree.graph]
        for custom in snapshot.customGraphs where custom.id != BuiltInAllIndustryTechTree.graphID {
            mergedGraphs.append(custom)
        }
        techTreeGraphs = mergedGraphs
        let resolvedActiveID = mergedGraphs.contains(where: { $0.id == snapshot.activeGraphID })
            ? snapshot.activeGraphID
            : BuiltInAllIndustryTechTree.graphID
        activeTechTreeID = resolvedActiveID
        var reconciledByGraph = snapshot.progressByGraphID
        if let activeG = mergedGraphs.first(where: { $0.id == resolvedActiveID }) {
            let raw = snapshot.progressByGraphID[resolvedActiveID] ?? TechTreeProgressState(graphID: resolvedActiveID)
            if let cleaned = try? await techTreeStore.reconcileProgress(raw, against: activeG) {
                reconciledByGraph[resolvedActiveID] = cleaned
            }
        }
        techTreeProgressByID = reconciledByGraph
        techTreeProgress = reconciledByGraph[resolvedActiveID] ?? TechTreeProgressState(graphID: resolvedActiveID)
        isTechTreeLoaded = true
        refreshTechTreeMetrics(triggerCeremonyIfNewlyConquered: false)
    }

    private func refreshTechTreeMetrics(
        triggerCeremonyIfNewlyConquered: Bool = true,
        anchorNodeID: String? = nil,
        previousMasteredIDs: Set<String>? = nil
    ) {
        if techTreeGraphs.isEmpty {
            techTreeGraphs = [BuiltInAllIndustryTechTree.graph]
            isTechTreeLoaded = true
        }
        let previousMetrics = techTreeMetrics
        let prevMastered = previousMasteredIDs ?? techTreeProgress.masteredNodeIDs
        let next = activeTechTree.computeQuantifiedMetrics(progress: techTreeProgress)
        techTreeMetrics = next
        techTreeVisibilityProjection = activeTechTree.projectVisibleSubgraph(
            profile: techTreeProgress.learnerProfile,
            progress: techTreeProgress,
            majorCatalog: BuiltInAllIndustryTechTree.majorCatalog
        )
        guard triggerCeremonyIfNewlyConquered else { return }

        if let event = activeTechTree.detectHighestBreakthrough(
            from: previousMetrics,
            to: next,
            previousMasteredIDs: prevMastered,
            nextMasteredIDs: techTreeProgress.masteredNodeIDs,
            anchorNodeID: anchorNodeID
        ) {
            latestBreakthroughFXEvent = event
            switch event.kind {
            case .stageTransition, .singularity:
                presentTechTreeBreakthroughRibbon(event)
            case .directionApex, .humanCanonComplete:
                techTreeRibbonClearTask?.cancel()
                activeBreakthroughRibbon = nil
                activeBreakthroughCeremony = event
            }
        }
    }

    public var techTreeMajorCatalog: TechTreeMajorCatalog {
        BuiltInAllIndustryTechTree.majorCatalog
    }

    /// 首次引导或重选完成：原子写入已勾选 K-12 已修课程、所选大学专业并开启迷雾技能树。
    public func completeTechTreeOnboarding(
        claimedK12NodeIDs: Set<String>,
        selectedMajorID: String?,
        additionalMajorIDs: [String] = []
    ) {
        let graphID = activeTechTreeID
        var updated = techTreeProgress
        let prevK12 = updated.learnerProfile.claimedK12NodeIDs
        let removedK12 = prevK12.subtracting(claimedK12NodeIDs)
        let now = Date()

        // 取消之前在引导中勾选但本次取消勾选的 K-12 节点
        for id in removedK12 {
            updated.masteredNodeIDs.remove(id)
            updated.inProgressNodeIDs.remove(id)
            updated.completedUnitIDsByNode.removeValue(forKey: id)
        }
        // 点亮本次勾选的 K-12 已修节点
        for id in claimedK12NodeIDs {
            if let node = activeTechTree.node(for: id) {
                updated.masteredNodeIDs.insert(id)
                updated.inProgressNodeIDs.remove(id)
                updated.lastReviewedAtByNode[id] = now
                updated.completedUnitIDsByNode[id] = Set(node.resolvedKnowledgeUnits(includingCustom: updated.customUnitsByNode).map(\.id))
            }
        }

        var majors: [String] = []
        if let primary = selectedMajorID, techTreeMajorCatalog.major(for: primary) != nil {
            majors.append(primary)
        }
        for extra in additionalMajorIDs where !majors.contains(extra) && techTreeMajorCatalog.major(for: extra) != nil {
            majors.append(extra)
        }

        updated.learnerProfile.hasCompletedOnboarding = true
        updated.learnerProfile.claimedK12NodeIDs = claimedK12NodeIDs
        updated.learnerProfile.selectedMajorIDs = majors
        updated.updatedAt = now
        techTreeProgress = updated
        techTreeProgressByID[graphID] = updated
        refreshTechTreeMetrics(triggerCeremonyIfNewlyConquered: false)
        persistTechTreeProgressStateAsync(updated, in: graphID)
    }

    public func updateTechTreeK12Selection(_ nodeIDs: Set<String>) {
        completeTechTreeOnboarding(
            claimedK12NodeIDs: nodeIDs,
            selectedMajorID: techTreeProgress.learnerProfile.selectedMajorIDs.first,
            additionalMajorIDs: Array(techTreeProgress.learnerProfile.selectedMajorIDs.dropFirst())
        )
    }

    public func selectPrimaryTechTreeMajor(_ majorID: String?) {
        let graphID = activeTechTreeID
        var updated = techTreeProgress
        if let majorID, techTreeMajorCatalog.major(for: majorID) != nil {
            var list = [majorID]
            for extra in updated.learnerProfile.selectedMajorIDs where extra != majorID {
                list.append(extra)
            }
            updated.learnerProfile.selectedMajorIDs = list
        } else {
            updated.learnerProfile.selectedMajorIDs = []
            updated.learnerProfile.selectedSpecializationIDs = []
        }
        updated.learnerProfile.hasCompletedOnboarding = true
        updated.updatedAt = Date()
        techTreeProgress = updated
        techTreeProgressByID[graphID] = updated
        refreshTechTreeMetrics(triggerCeremonyIfNewlyConquered: false)
        persistTechTreeProgressStateAsync(updated, in: graphID)
    }

    public func toggleTechTreeSpecialization(_ subfieldID: String) {
        let graphID = activeTechTreeID
        var updated = techTreeProgress
        var specs = updated.learnerProfile.selectedSpecializationIDs
        if let idx = specs.firstIndex(of: subfieldID) {
            specs.remove(at: idx)
        } else {
            specs.append(subfieldID)
        }
        updated.learnerProfile.selectedSpecializationIDs = specs
        updated.updatedAt = Date()
        techTreeProgress = updated
        techTreeProgressByID[graphID] = updated
        refreshTechTreeMetrics(triggerCeremonyIfNewlyConquered: false)
        persistTechTreeProgressStateAsync(updated, in: graphID)
    }

    public func setTechTreeSpecializationSelection(_ subfieldIDs: [String]) {
        let graphID = activeTechTreeID
        var updated = techTreeProgress
        var deduped: [String] = []
        for id in subfieldIDs where !deduped.contains(id) {
            deduped.append(id)
        }
        updated.learnerProfile.selectedSpecializationIDs = deduped
        updated.updatedAt = Date()
        techTreeProgress = updated
        techTreeProgressByID[graphID] = updated
        refreshTechTreeMetrics(triggerCeremonyIfNewlyConquered: false)
        persistTechTreeProgressStateAsync(updated, in: graphID)
    }

    public func setTechTreeDisplayMode(_ mode: TechTreeDisplayMode) {
        guard techTreeProgress.learnerProfile.preferredDisplayMode != mode else { return }
        let graphID = activeTechTreeID
        var updated = techTreeProgress
        updated.learnerProfile.preferredDisplayMode = mode
        updated.updatedAt = Date()
        techTreeProgress = updated
        techTreeProgressByID[graphID] = updated
        persistTechTreeProgressStateAsync(updated, in: graphID)
    }

    public func toggleCollapseMasteredFoundation() {
        let graphID = activeTechTreeID
        var updated = techTreeProgress
        updated.learnerProfile.collapseMasteredFoundation.toggle()
        updated.updatedAt = Date()
        techTreeProgress = updated
        techTreeProgressByID[graphID] = updated
        refreshTechTreeMetrics(triggerCeremonyIfNewlyConquered: false)
        persistTechTreeProgressStateAsync(updated, in: graphID)
    }

    private func persistTechTreeProgressStateAsync(_ state: TechTreeProgressState, in graphID: String) {
        let store = techTreeStore
        Task { @MainActor [weak self] in
            if let persisted = try? await store.restoreProgressState(state, in: graphID),
               let self, self.activeTechTreeID == graphID {
                self.techTreeProgressByID[graphID] = persisted
            }
        }
    }

    public func presentTechTreeBreakthroughRibbon(_ event: TechTreeBreakthroughEvent) {
        techTreeRibbonClearTask?.cancel()
        activeBreakthroughRibbon = event
        techTreeRibbonClearTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(4.8))
            guard let self, !Task.isCancelled else { return }
            self.activeBreakthroughRibbon = nil
        }
    }

    public func showHumanCanonCompendiumIfConquered() {
        guard techTreeMetrics.isAllKnowledgeConquered else { return }
        let anchor = activeTechTree.nodes.last(where: \.isDirectionApex) ?? activeTechTree.nodes.last
        let event = TechTreeBreakthroughEvent(
            id: "bt.canon.reopen.\(activeTechTree.id)",
            kind: .humanCanonComplete,
            domain: anchor?.domain ?? .mathematics,
            anchorNodeID: anchor?.id ?? "",
            relatedNodeIDs: Array(activeTechTree.nodes.map(\.id).prefix(48)),
            disciplineName: "全学科门类",
            directionName: "全部研究方向",
            title: "已修毕人类可授之学",
            subtitle: "All Teachable Human Knowledge Completed",
            epitaph: "从识字算数、中学分科，到各国大学与专著里能讲授给后人的全部定论，你都已经走完了。\n\n读过人类几千年整理好的书，才算真正看清书架的尽头在哪里。此刻身后再无待补的课本，身前也没有现成的标准答案——欢迎站在书页之外的真实世界里：你终于够格去问没有答案的问题了。\n\n巨人肩上，再往前一步。",
            openProblemHint: "人类知识边界之外的每一个未知课题",
            completedTextbooks: techTreeMetrics.directionBreakdowns.flatMap(\.featuredTextbooks).prefix(8).map { $0 },
            totalDirectionHours: techTreeMetrics.completedHours,
            accentHex: "#FACC15"
        )
        activeBreakthroughCeremony = event
    }

    public func selectTechTree(id: String) {
        guard techTreeGraphs.contains(where: { $0.id == id }) else { return }
        activeTechTreeID = id
        techTreeImportError = nil
        techTreeValidationWarnings = []
        activeBreakthroughCeremony = nil
        activeBreakthroughRibbon = nil
        if let cached = techTreeProgressByID[id] {
            techTreeProgress = cached
        } else {
            techTreeProgress = TechTreeProgressState(graphID: id)
        }
        refreshTechTreeMetrics(triggerCeremonyIfNewlyConquered: false)
        let store = techTreeStore
        let targetGraph = techTreeGraphs.first(where: { $0.id == id })
        Task { @MainActor [weak self] in
            try? await store.setActiveGraphID(id)
            let rawState = await store.progressState(for: id)
            let cleanedState: TechTreeProgressState
            if let targetGraph, let cleaned = try? await store.reconcileProgress(rawState, against: targetGraph) {
                cleanedState = cleaned
            } else {
                cleanedState = rawState
            }
            guard let self, self.activeTechTreeID == id else { return }
            self.techTreeProgressByID[id] = cleanedState
            self.techTreeProgress = cleanedState
            self.refreshTechTreeMetrics(triggerCeremonyIfNewlyConquered: false)
        }
    }

    @discardableResult
    public func importTechTreeOutline(
        data: Data,
        fileNameHint: String? = nil,
        graphTitle: String? = nil
    ) async -> Result<TechTreeGraph, Error> {
        techTreeImportError = nil
        techTreeValidationWarnings = []
        do {
            let result = try await Task.detached(priority: .userInitiated) {
                try TechTreeOutlineImporter.importOutline(
                    data: data,
                    fileNameHint: fileNameHint,
                    graphTitle: graphTitle
                )
            }.value

            try await techTreeStore.upsertCustomGraph(result.graph, activate: true)
            let freshProgress = await techTreeStore.progressState(for: result.graph.id)

            if let existingIdx = techTreeGraphs.firstIndex(where: { $0.id == result.graph.id }) {
                techTreeGraphs[existingIdx] = result.graph
            } else {
                techTreeGraphs.append(result.graph)
            }
            activeTechTreeID = result.graph.id
            techTreeProgressByID[result.graph.id] = freshProgress
            techTreeProgress = freshProgress
            refreshTechTreeMetrics(triggerCeremonyIfNewlyConquered: false)
            techTreeValidationWarnings = result.warnings
            techTreeImportError = nil
            return .success(result.graph)
        } catch {
            techTreeImportError = error.localizedDescription
            return .failure(error)
        }
    }

    public func deleteCustomTechTree(id: String) {
        guard id != BuiltInAllIndustryTechTree.graphID else { return }
        techTreeGraphs.removeAll { $0.id == id }
        techTreeProgressByID.removeValue(forKey: id)
        if activeTechTreeID == id {
            activeTechTreeID = BuiltInAllIndustryTechTree.graphID
            techTreeProgress = techTreeProgressByID[activeTechTreeID] ?? TechTreeProgressState(graphID: activeTechTreeID)
            refreshTechTreeMetrics(triggerCeremonyIfNewlyConquered: false)
        }
        let store = techTreeStore
        Task {
            try? await store.deleteCustomGraph(id: id)
        }
    }

    public func techTreeNodeStatus(for nodeID: String) -> TechTreeNodeStatus {
        activeTechTree.unlockState(
            for: nodeID,
            masteredIDs: techTreeProgress.masteredNodeIDs,
            inProgressIDs: techTreeProgress.inProgressNodeIDs
        )
    }

    public func setTechTreeNodeStatus(_ status: TechTreeNodeStatus, nodeID: String) {
        let graphID = activeTechTreeID
        var updated = techTreeProgress
        let prevMastered = updated.masteredNodeIDs
        let targetNode = activeTechTree.node(for: nodeID)
        let allUnitIDs = targetNode.map { Set($0.resolvedKnowledgeUnits(includingCustom: updated.customUnitsByNode).map(\.id)) }
        let now = Date()
        switch status {
        case .mastered:
            updated.masteredNodeIDs.insert(nodeID)
            updated.inProgressNodeIDs.remove(nodeID)
            updated.lastReviewedAtByNode[nodeID] = now
            if let allUnitIDs, !allUnitIDs.isEmpty {
                updated.completedUnitIDsByNode[nodeID] = allUnitIDs
            }
        case .inProgress:
            updated.masteredNodeIDs.remove(nodeID)
            updated.inProgressNodeIDs.insert(nodeID)
            updated.lastReviewedAtByNode[nodeID] = now
        case .available, .locked:
            updated.masteredNodeIDs.remove(nodeID)
            updated.inProgressNodeIDs.remove(nodeID)
            updated.completedUnitIDsByNode.removeValue(forKey: nodeID)
        }
        updated.updatedAt = now
        techTreeProgress = updated
        techTreeProgressByID[graphID] = updated
        refreshTechTreeMetrics(
            triggerCeremonyIfNewlyConquered: status == .mastered,
            anchorNodeID: nodeID,
            previousMasteredIDs: prevMastered
        )
        if status == .mastered {
            notifyUnlockCascadeIfNeeded(beforeMastered: prevMastered, afterMastered: updated.masteredNodeIDs)
        }

        let store = techTreeStore
        Task { @MainActor [weak self] in
            if let persisted = try? await store.setNodeStatus(status, nodeID: nodeID, allUnitIDs: allUnitIDs, in: graphID),
               let self, self.activeTechTreeID == graphID {
                self.techTreeProgressByID[graphID] = persisted
            }
        }
    }

    public func toggleTechTreeKnowledgeUnit(_ unitID: String, in node: TechTreeNode) {
        let graphID = activeTechTreeID
        var updated = techTreeProgress
        let prevMastered = updated.masteredNodeIDs
        let customList = updated.customUnitsByNode[node.id] ?? []
        let validIDs = Set(node.resolvedKnowledgeUnits(includingCustom: updated.customUnitsByNode).map(\.id))
        var completed = updated.masteredNodeIDs.contains(node.id)
            ? validIDs
            : (updated.completedUnitIDsByNode[node.id] ?? []).intersection(validIDs)

        let now = Date()
        if completed.contains(unitID) {
            completed.remove(unitID)
        } else {
            completed.insert(unitID)
            updated.lastReviewedAtByNode[node.id] = now
        }

        let prerequisitesMet = node.prerequisiteIDs.allSatisfy { updated.masteredNodeIDs.contains($0) }
        var didCompleteNode = false
        if completed.isEmpty {
            updated.completedUnitIDsByNode.removeValue(forKey: node.id)
            updated.masteredNodeIDs.remove(node.id)
            updated.inProgressNodeIDs.remove(node.id)
        } else if completed.count >= validIDs.count && prerequisitesMet {
            updated.completedUnitIDsByNode[node.id] = validIDs
            updated.masteredNodeIDs.insert(node.id)
            updated.inProgressNodeIDs.remove(node.id)
            updated.lastReviewedAtByNode[node.id] = now
            didCompleteNode = true
        } else {
            updated.completedUnitIDsByNode[node.id] = completed
            updated.masteredNodeIDs.remove(node.id)
            updated.inProgressNodeIDs.insert(node.id)
        }
        updated.updatedAt = now
        techTreeProgress = updated
        techTreeProgressByID[graphID] = updated
        refreshTechTreeMetrics(
            triggerCeremonyIfNewlyConquered: didCompleteNode,
            anchorNodeID: node.id,
            previousMasteredIDs: prevMastered
        )
        if didCompleteNode {
            notifyUnlockCascadeIfNeeded(beforeMastered: prevMastered, afterMastered: updated.masteredNodeIDs)
        }

        let store = techTreeStore
        Task { @MainActor [weak self] in
            if let persisted = try? await store.toggleKnowledgeUnit(
                unitID,
                for: node,
                prerequisitesMet: prerequisitesMet,
                customUnits: customList,
                in: graphID
            ),
               let self, self.activeTechTreeID == graphID {
                self.techTreeProgressByID[graphID] = persisted
            }
        }
    }

    /// 认领指定节点的全部前置知识类别为已掌握（适合已有前置学历的学习者直达高阶课程）。
    public func unlockTechTreeAncestors(for nodeID: String) {
        let graphID = activeTechTreeID
        let ancestorIDs = activeTechTree.ancestors(of: nodeID)
        guard !ancestorIDs.isEmpty else { return }

        let previousSnapshot = techTreeProgress
        var unitsMap: [String: Set<String>] = [:]
        var updated = techTreeProgress
        let now = Date()
        for aid in ancestorIDs {
            updated.masteredNodeIDs.insert(aid)
            updated.inProgressNodeIDs.remove(aid)
            updated.lastReviewedAtByNode[aid] = now
            if let n = activeTechTree.node(for: aid) {
                let ids = Set(n.resolvedKnowledgeUnits(includingCustom: updated.customUnitsByNode).map(\.id))
                updated.completedUnitIDsByNode[aid] = ids
                unitsMap[aid] = ids
            }
        }
        let prevMastered = techTreeProgress.masteredNodeIDs
        updated.updatedAt = now
        techTreeProgress = updated
        techTreeProgressByID[graphID] = updated
        refreshTechTreeMetrics(
            triggerCeremonyIfNewlyConquered: true,
            anchorNodeID: nodeID,
            previousMasteredIDs: prevMastered
        )
        presentTechTreeUndoBanner(
            previousState: previousSnapshot,
            message: "已点亮 \(ancestorIDs.count) 个前置星节点（4 秒内可撤回）"
        )

        let store = techTreeStore
        Task { @MainActor [weak self] in
            if let persisted = try? await store.claimStageOrAncestorsMastered(nodeIDs: ancestorIDs, allUnitIDsByNode: unitsMap, in: graphID),
               let self, self.activeTechTreeID == graphID {
                self.techTreeProgressByID[graphID] = persisted
            }
        }
    }

    /// 国内基础教育学段认领（严格按中国教育主科口径点亮，绝不误认领财经/信息编程/通用技术/农耕烹饪等拓展课程）。
    public func claimTextbookStageMastered(profile: TechTreeChinaStageClaimProfile) {
        let graphID = activeTechTreeID
        let eligibleIDs = activeTechTree.eligibleChinaMainSubjectNodeIDs(for: profile)
        guard !eligibleIDs.isEmpty else { return }

        var toMaster = Set(eligibleIDs)
        // 为保险起见，闭环补全非拓展课前置祖先（如高中生物所需的初中化学，绝不跨入 literacyExtension）
        for id in eligibleIDs {
            for aid in activeTechTree.ancestors(of: id) {
                if let anc = activeTechTree.node(for: aid),
                   anc.curriculumRole != .literacyExtension,
                   anc.curriculumRole != .higherEducation,
                   anc.stage <= profile.maxStage {
                    toMaster.insert(aid)
                }
            }
        }

        let previousSnapshot = techTreeProgress
        let newlyMasteredCount = toMaster.subtracting(previousSnapshot.masteredNodeIDs).count
        let excludedCount = activeTechTree.excludedNonCoreExtensionNodeIDs(for: profile.maxStage).count

        var unitsMap: [String: Set<String>] = [:]
        var updated = techTreeProgress
        let now = Date()
        for id in toMaster {
            updated.masteredNodeIDs.insert(id)
            updated.inProgressNodeIDs.remove(id)
            updated.lastReviewedAtByNode[id] = now
            if let n = activeTechTree.node(for: id) {
                let ids = Set(n.resolvedKnowledgeUnits(includingCustom: updated.customUnitsByNode).map(\.id))
                updated.completedUnitIDsByNode[id] = ids
                unitsMap[id] = ids
            }
        }
        updated.updatedAt = now
        techTreeProgress = updated
        techTreeProgressByID[graphID] = updated
        refreshTechTreeMetrics(
            triggerCeremonyIfNewlyConquered: true,
            anchorNodeID: toMaster.sorted().last,
            previousMasteredIDs: previousSnapshot.masteredNodeIDs
        )
        notifyUnlockCascadeIfNeeded(beforeMastered: previousSnapshot.masteredNodeIDs, afterMastered: updated.masteredNodeIDs)
        presentTechTreeUndoBanner(
            previousState: previousSnapshot,
            message: "已认领「\(profile.maxStage.shortTitle)主科」：点亮 \(max(newlyMasteredCount, toMaster.count)) 科，已排除 \(excludedCount) 项拓展课程"
        )

        let orderedIDs = Array(toMaster)
        let store = techTreeStore
        Task { @MainActor [weak self] in
            if let persisted = try? await store.claimStageOrAncestorsMastered(nodeIDs: orderedIDs, allUnitIDsByNode: unitsMap, in: graphID),
               let self, self.activeTechTreeID == graphID {
                self.techTreeProgressByID[graphID] = persisted
            }
        }
    }

    /// 便捷入口：使用推荐国内主科配置认领指定学段。
    public func claimTextbookStageMastered(_ maxStage: TechTreeTextbookStage) {
        claimTextbookStageMastered(profile: TechTreeChinaStageClaimProfile.recommendedDefault(for: maxStage))
    }

    /// 撤回最近一次学段/前置批量认领（4 秒后悔药）。
    public func undoLastTechTreeClaim() {
        guard let previous = techTreeUndoSnapshot else { return }
        let graphID = activeTechTreeID
        techTreeUndoClearTask?.cancel()
        techTreeUndoSnapshot = nil
        techTreeUndoBannerMessage = nil
        techTreeProgress = previous
        techTreeProgressByID[graphID] = previous
        techTreeRibbonClearTask?.cancel()
        activeBreakthroughCeremony = nil
        activeBreakthroughRibbon = nil
        refreshTechTreeMetrics(triggerCeremonyIfNewlyConquered: false)

        let store = techTreeStore
        Task { @MainActor [weak self] in
            if let persisted = try? await store.restoreProgressState(previous, in: graphID),
               let self, self.activeTechTreeID == graphID {
                self.techTreeProgressByID[graphID] = persisted
            }
        }
    }

    public func addCustomTechTreeUnit(
        title: String,
        textbookRef: String,
        xp: Int = 24,
        to node: TechTreeNode
    ) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let graphID = activeTechTreeID
        let ref = textbookRef.trimmingCharacters(in: .whitespacesAndNewlines)
        let unit = TechTreeKnowledgeUnit(
            id: "\(node.id).custom.\(UUID().uuidString.prefix(8))",
            title: trimmed,
            textbookRef: ref.isEmpty ? "个人补充笔记" : ref,
            xp: max(10, min(100, xp))
        )
        var updated = techTreeProgress
        var list = updated.customUnitsByNode[node.id] ?? []
        list.append(unit)
        updated.customUnitsByNode[node.id] = list
        if updated.masteredNodeIDs.contains(node.id) {
            let baseIDs = Set(node.resolvedKnowledgeUnits.map(\.id))
            updated.completedUnitIDsByNode[node.id] = (updated.completedUnitIDsByNode[node.id] ?? []).union(baseIDs)
            updated.masteredNodeIDs.remove(node.id)
            updated.inProgressNodeIDs.insert(node.id)
        }
        updated.updatedAt = Date()
        techTreeProgress = updated
        techTreeProgressByID[graphID] = updated
        refreshTechTreeMetrics(triggerCeremonyIfNewlyConquered: false)

        let store = techTreeStore
        Task { @MainActor [weak self] in
            if let persisted = try? await store.restoreProgressState(updated, in: graphID),
               let self, self.activeTechTreeID == graphID {
                self.techTreeProgressByID[graphID] = persisted
            }
        }
    }

    public func removeCustomTechTreeUnit(_ unitID: String, from node: TechTreeNode) {
        let graphID = activeTechTreeID
        var updated = techTreeProgress
        var list = updated.customUnitsByNode[node.id] ?? []
        list.removeAll { $0.id == unitID }
        if list.isEmpty {
            updated.customUnitsByNode.removeValue(forKey: node.id)
        } else {
            updated.customUnitsByNode[node.id] = list
        }
        updated.completedUnitIDsByNode[node.id]?.remove(unitID)
        updated.updatedAt = Date()
        techTreeProgress = updated
        techTreeProgressByID[graphID] = updated
        refreshTechTreeMetrics(triggerCeremonyIfNewlyConquered: false)

        let store = techTreeStore
        Task { @MainActor [weak self] in
            if let persisted = try? await store.removeCustomKnowledgeUnit(unitID: unitID, from: node, in: graphID),
               let self, self.activeTechTreeID == graphID {
                self.techTreeProgressByID[graphID] = persisted
            }
        }
    }

    public func markTechTreeNodeReviewed(_ nodeID: String) {
        let graphID = activeTechTreeID
        var updated = techTreeProgress
        let now = Date()
        updated.lastReviewedAtByNode[nodeID] = now
        updated.updatedAt = now
        techTreeProgress = updated
        techTreeProgressByID[graphID] = updated
        refreshTechTreeMetrics(triggerCeremonyIfNewlyConquered: false)
        showTechTreeUnlockToast("已完成温故巩固：记忆热力已回满 100%")

        let store = techTreeStore
        Task { @MainActor [weak self] in
            if let persisted = try? await store.markNodeReviewed(nodeID: nodeID, in: graphID),
               let self, self.activeTechTreeID == graphID {
                self.techTreeProgressByID[graphID] = persisted
            }
        }
    }

    public func logTechTreeStudyMinutes(_ minutes: Int, for nodeID: String) {
        guard minutes > 0 else { return }
        let graphID = activeTechTreeID
        var updated = techTreeProgress
        let now = Date()
        updated.loggedMinutesByNode[nodeID, default: 0] += minutes
        updated.lastReviewedAtByNode[nodeID] = now
        updated.updatedAt = now
        techTreeProgress = updated
        techTreeProgressByID[graphID] = updated
        refreshTechTreeMetrics(triggerCeremonyIfNewlyConquered: false)
        showTechTreeUnlockToast("心流专注 +\(minutes) 分钟已计入档案")

        let store = techTreeStore
        Task { @MainActor [weak self] in
            if let persisted = try? await store.logStudyMinutes(minutes, for: nodeID, in: graphID),
               let self, self.activeTechTreeID == graphID {
                self.techTreeProgressByID[graphID] = persisted
            }
        }
    }

    public func exportTechTreeProgressJSON() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(techTreeProgress)
    }

    @discardableResult
    public func importTechTreeProgressJSON(_ data: Data) async throws -> TechTreeProgressState {
        let graphID = activeTechTreeID
        let persisted = try await techTreeStore.importProgressData(data, into: graphID)
        techTreeProgress = persisted
        techTreeProgressByID[graphID] = persisted
        refreshTechTreeMetrics(triggerCeremonyIfNewlyConquered: false)
        showTechTreeUnlockToast("学习星图进度档案已导入并覆盖")
        return persisted
    }

    private func presentTechTreeUndoBanner(previousState: TechTreeProgressState, message: String) {
        techTreeUndoClearTask?.cancel()
        techTreeUndoSnapshot = previousState
        techTreeUndoBannerMessage = message
        techTreeUndoClearTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard let self, !Task.isCancelled else { return }
            self.techTreeUndoSnapshot = nil
            self.techTreeUndoBannerMessage = nil
        }
    }

    private func showTechTreeUnlockToast(_ message: String) {
        techTreeToastClearTask?.cancel()
        techTreeUnlockToastMessage = message
        techTreeToastClearTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(3.2))
            guard let self, !Task.isCancelled else { return }
            self.techTreeUnlockToastMessage = nil
        }
    }

    private func notifyUnlockCascadeIfNeeded(beforeMastered: Set<String>, afterMastered: Set<String>) {
        var newlyAvailableTitles: [String] = []
        for node in activeTechTree.nodes {
            guard !afterMastered.contains(node.id) else { continue }
            let wasLocked = !node.prerequisiteIDs.allSatisfy { beforeMastered.contains($0) }
            let nowUnlocked = node.prerequisiteIDs.allSatisfy { afterMastered.contains($0) }
            if wasLocked && nowUnlocked {
                newlyAvailableTitles.append(node.title)
            }
        }
        guard !newlyAvailableTitles.isEmpty else { return }
        let preview = newlyAvailableTitles.prefix(2).joined(separator: "、")
        let suffix = newlyAvailableTitles.count > 2 ? " 等 \(newlyAvailableTitles.count) 颗新星" : ""
        showTechTreeUnlockToast("星轨激活！新解锁：\(preview)\(suffix)")
    }

    public func toggleTechTreeNodeMastered(_ nodeID: String) {
        if techTreeProgress.masteredNodeIDs.contains(nodeID) {
            setTechTreeNodeStatus(.available, nodeID: nodeID)
        } else {
            setTechTreeNodeStatus(.mastered, nodeID: nodeID)
        }
    }

    public func toggleTechTreeNodeInProgress(_ nodeID: String) {
        if techTreeProgress.inProgressNodeIDs.contains(nodeID) {
            setTechTreeNodeStatus(.available, nodeID: nodeID)
        } else {
            setTechTreeNodeStatus(.inProgress, nodeID: nodeID)
        }
    }

    public func toggleTechTreeGoalBookmark(_ nodeID: String) {
        let graphID = activeTechTreeID
        var updated = techTreeProgress
        if updated.bookmarkedGoalNodeIDs.contains(nodeID) {
            updated.bookmarkedGoalNodeIDs.remove(nodeID)
        } else {
            updated.bookmarkedGoalNodeIDs.insert(nodeID)
        }
        updated.updatedAt = Date()
        techTreeProgress = updated
        techTreeProgressByID[graphID] = updated
        refreshTechTreeMetrics(triggerCeremonyIfNewlyConquered: false)

        let store = techTreeStore
        Task { @MainActor [weak self] in
            if let persisted = try? await store.toggleBookmarkedGoal(nodeID: nodeID, in: graphID),
               let self, self.activeTechTreeID == graphID {
                self.techTreeProgressByID[graphID] = persisted
            }
        }
    }

    public func updateTechTreeNodeNote(_ note: String, nodeID: String) {
        let graphID = activeTechTreeID
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        var updated = techTreeProgress
        if trimmed.isEmpty {
            updated.personalNotes.removeValue(forKey: nodeID)
        } else {
            updated.personalNotes[nodeID] = trimmed
        }
        updated.updatedAt = Date()
        techTreeProgress = updated
        techTreeProgressByID[graphID] = updated

        let store = techTreeStore
        Task { @MainActor [weak self] in
            if let persisted = try? await store.updatePersonalNote(note, nodeID: nodeID, in: graphID),
               let self, self.activeTechTreeID == graphID {
                self.techTreeProgressByID[graphID] = persisted
            }
        }
    }

    public func resetActiveTechTreeProgress() {
        let graphID = activeTechTreeID
        techTreeUndoClearTask?.cancel()
        techTreeUndoSnapshot = nil
        techTreeUndoBannerMessage = nil
        techTreeUnlockToastMessage = nil
        let fresh = TechTreeProgressState(graphID: graphID, updatedAt: Date())
        techTreeProgress = fresh
        techTreeProgressByID[graphID] = fresh
        techTreeRibbonClearTask?.cancel()
        activeBreakthroughCeremony = nil
        activeBreakthroughRibbon = nil
        refreshTechTreeMetrics(triggerCeremonyIfNewlyConquered: false)

        let store = techTreeStore
        Task { @MainActor [weak self] in
            if let persisted = try? await store.resetProgress(for: graphID),
               let self, self.activeTechTreeID == graphID {
                self.techTreeProgressByID[graphID] = persisted
            }
        }
    }

    /// 仅供 UI 自动化回归场景使用：将进度预置为「除最后一个高阶研究方向顶点教材外全部修毕」，
    /// 以便实测在完成最后 1 项顶点课程时触发「已修毕人类可授之学」全景手账。
    public func prepareVerificationTechTreeNearComplete() async {
        await bootstrapTask?.value
        activeTechTreeID = BuiltInAllIndustryTechTree.graphID
        let graph = activeTechTree
        techTreeGraphs = [graph]
        isTechTreeLoaded = true
        var updated = TechTreeProgressState(graphID: graph.id, updatedAt: Date())
        let unlockableSubfields = Set(techTreeMajorCatalog.majors.flatMap(\.unlockableDirectionIDs))
        let apexNodes = graph.nodes.filter(\.isDirectionApex)
        let lastApexNode = apexNodes.last(where: { unlockableSubfields.contains($0.subfieldID) })
            ?? apexNodes.last
            ?? graph.nodes.last
        let lastApexID = lastApexNode?.id
        for node in graph.nodes where node.id != lastApexID {
            updated.masteredNodeIDs.insert(node.id)
            updated.completedUnitIDsByNode[node.id] = Set(node.resolvedKnowledgeUnits.map(\.id))
        }
        updated.learnerProfile.hasCompletedOnboarding = true
        if let targetApex = lastApexNode {
            if let matchingMajor = techTreeMajorCatalog.majors.first(where: { $0.unlockableDirectionIDs.contains(targetApex.subfieldID) })
                ?? techTreeMajorCatalog.majors.first {
                updated.learnerProfile.selectedMajorIDs = [matchingMajor.id]
            }
            updated.learnerProfile.selectedSpecializationIDs = [targetApex.subfieldID]
        }
        techTreeProgress = updated
        techTreeProgressByID[graph.id] = updated
        activeBreakthroughCeremony = nil
        activeBreakthroughRibbon = nil
        refreshTechTreeMetrics(triggerCeremonyIfNewlyConquered: false)
    }

    /// 仅供 UI 与单测验证第三重「研究方向登顶（已修毕〔方向名〕可授之学）」：保留首个研究方向最后 1 颗顶点课程未修毕。
    public func prepareVerificationDirectionNearComplete() async {
        await bootstrapTask?.value
        activeTechTreeID = BuiltInAllIndustryTechTree.graphID
        let graph = activeTechTree
        guard let targetApex = graph.nodes.first(where: \.isDirectionApex) else { return }
        let dirNodes = graph.nodes.filter {
            $0.stage >= .undergraduate
                && $0.domain == targetApex.domain
                && ($0.subfieldID == targetApex.subfieldID || $0.researchDirection == targetApex.researchDirection)
                && $0.id != targetApex.id
        }
        var requiredIDs = Set(dirNodes.map(\.id))
        for n in dirNodes {
            requiredIDs.formUnion(graph.ancestors(of: n.id))
        }
        for aid in graph.ancestors(of: targetApex.id) where aid != targetApex.id {
            requiredIDs.insert(aid)
        }
        var updated = TechTreeProgressState(graphID: graph.id, updatedAt: Date())
        for id in requiredIDs {
            if let node = graph.node(for: id) {
                updated.masteredNodeIDs.insert(id)
                updated.completedUnitIDsByNode[id] = Set(node.resolvedKnowledgeUnits.map(\.id))
            }
        }
        techTreeProgress = updated
        techTreeProgressByID[graph.id] = updated
        activeBreakthroughCeremony = nil
        activeBreakthroughRibbon = nil
        refreshTechTreeMetrics(triggerCeremonyIfNewlyConquered: false)
    }
}
