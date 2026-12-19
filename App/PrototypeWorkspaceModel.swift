import AVFoundation
import Foundation
import Observation
import PDFKit
import UIKit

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
    public let assetsDirectory: URL
    public var translationEngine: ContextTranslationEngine
    public let viewportTranslator: ViewportContextTranslator
    public let dictionaryService: DictionaryDatabaseService = .shared

    // 搜索结果
    public var searchResults: [GlobalSearchHit] = []

    private var cachedPDFDocument: PDFDocument?
    private let speechSynthesizer = AVSpeechSynthesizer()
    private var annotationSaveTask: Task<Void, Never>?
    private var readingStateSaveTask: Task<Void, Never>?
    private var bannerClearTask: Task<Void, Never>?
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
        shouldLoadDefaults: Bool = true
    ) {
        self.databaseStore = databaseStore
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

        Task { @MainActor [weak self] in
            await self?.bootstrapPersistentState()
        }
    }

    public func bootstrapPersistentState() async {
        await translationEngine.loadPersistedDictionary()
        let assets = await databaseStore.listAssets()
        libraryAssets = assets
        syncArcControllerUndoFlags()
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
        scope == .reader ? readerBackdropPreset : backdropPreset
    }

    public func palettePreset(for scope: AppearanceCustomizationScope) -> YuewenPalettePreset {
        scope == .reader ? readerPalettePreset : palettePreset
    }

    public func frostDensity(for scope: AppearanceCustomizationScope) -> Double {
        scope == .reader ? readerBackdropFrostDensity : backdropFrostDensity
    }

    public func customBackdropFileName(for scope: AppearanceCustomizationScope) -> String? {
        scope == .reader ? readerCustomBackdropFileName : customBackdropFileName
    }

    public func customBackdropImageURL(for scope: AppearanceCustomizationScope) -> URL? {
        let name = scope == .reader ? readerCustomBackdropFileName : customBackdropFileName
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
        }
        syncActiveThemePalette()
        persistPreferences()
    }

    public func setFrostDensity(_ density: Double, scope: AppearanceCustomizationScope) {
        if scope == .reader {
            readerBackdropFrostDensity = density
        } else {
            backdropFrostDensity = density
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
            let prefix = scope == .reader ? "reader_backdrop" : "home_backdrop"
            let fileName = "\(prefix)_\(Int(Date().timeIntervalSince1970)).jpg"
            let dest = customBackdropDirectory.appendingPathComponent(fileName)
            try data.write(to: dest, options: .atomic)
            if scope == .reader {
                readerCustomBackdropFileName = fileName
                readerBackdropPreset = .customPhoto
                readerCustomBackdropVersionToken += 1
            } else {
                customBackdropFileName = fileName
                backdropPreset = .customPhoto
                customBackdropVersionToken += 1
            }
            persistPreferences()
        } catch {
            importErrorMessage = "自定义底图保存失败：\(error.localizedDescription)"
        }
    }

    public func clearCustomBackdropImage(scope: AppearanceCustomizationScope = .home) {
        if scope == .reader {
            if let fileName = readerCustomBackdropFileName {
                try? FileManager.default.removeItem(at: customBackdropDirectory.appendingPathComponent(fileName))
            }
            readerCustomBackdropFileName = nil
            if readerBackdropPreset == .customPhoto {
                readerBackdropPreset = readerPalettePreset.isDarkFirst ? .deepNordicGlass : .warmParchmentFrost
            }
            readerCustomBackdropVersionToken += 1
        } else {
            if let fileName = customBackdropFileName {
                try? FileManager.default.removeItem(at: customBackdropDirectory.appendingPathComponent(fileName))
            }
            customBackdropFileName = nil
            if backdropPreset == .customPhoto {
                backdropPreset = palettePreset.isDarkFirst ? .deepNordicGlass : .warmParchmentFrost
            }
            customBackdropVersionToken += 1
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

    public func openLibraryAsset(_ asset: LibraryAssetRecord, activateReader: Bool = true) {
        let fileURL = assetsDirectory.appendingPathComponent(asset.localFileName)
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            importErrorMessage = "沙盒文件「\(asset.displayName)」缺失，请尝试从备份恢复或重新导入。"
            return
        }
        if asset.mediaFormat == .epub || fileURL.pathExtension.lowercased() == "epub" {
            openLocalEPUB(
                at: fileURL,
                title: asset.displayName,
                precomputedFingerprint: asset.sha256,
                restoreChapter: asset.lastReadPage,
                restoreZoom: asset.lastZoomScale > 0.1 ? asset.lastZoomScale : nil,
                bookmarks: Set(asset.bookmarks)
            )
        } else {
            openLocalPDF(
                at: fileURL,
                title: asset.displayName,
                precomputedFingerprint: asset.sha256,
                restorePage: asset.lastReadPage,
                restoreZoom: asset.lastZoomScale > 0.1 ? asset.lastZoomScale : nil,
                bookmarks: Set(asset.bookmarks)
            )
        }
        if activateReader {
            isReaderActive = true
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
        annotationSaveTask?.cancel()
        readingStateSaveTask?.cancel()
        do {
            let book = try EPUBDocumentService.parseBook(at: url)
            let fingerprint = precomputedFingerprint ?? LocalPDFImporter.sha256Hex(for: url)
            let rendered = try EPUBToPDFRenderer.renderPDF(
                for: book,
                fingerprint: fingerprint,
                fontSize: epubFontSize,
                useSerif: epubUseSerifFont
            )
            let pdfDoc = PDFDocument(url: rendered.pdfURL)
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
                return PDFOutlineNode(id: "epub_\(idx)_\(ch.id)", title: ch.title, pageIndex: startPage, level: 0)
            }
            currentBookmarks = bookmarks
            let clampedPage = max(0, min(currentDocumentPageCount - 1, restoreChapter))
            activePageIndex = clampedPage
            restorePageIndex = clampedPage
            restoreZoomScale = restoreZoom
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
            Task { @MainActor [weak self] in
                guard let self else { return }
                await self.loadAnnotationsAndCorrections(forDocumentID: fingerprint)
                await self.loadPageLayer(pageIndex: self.activePageIndex)
            }
        } catch {
            importErrorMessage = error.localizedDescription
        }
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
        let hadStrokes = !strokeEditor.strokes.isEmpty
        do {
            let rendered = try EPUBToPDFRenderer.renderPDF(
                for: book,
                fingerprint: currentDocumentFingerprint,
                fontSize: epubFontSize,
                useSerif: epubUseSerifFont
            )
            let pdfDoc = PDFDocument(url: rendered.pdfURL)
            currentPDFURL = rendered.pdfURL
            cachedPDFDocument = pdfDoc
            epubChapterStartPages = rendered.chapterStartPages
            currentDocumentPageCount = max(1, pdfDoc?.pageCount ?? rendered.pageCount)
            pdfOutlineItems = book.chapters.enumerated().map { idx, ch in
                let startPage = rendered.chapterStartPages.indices.contains(idx) ? rendered.chapterStartPages[idx] : 0
                return PDFOutlineNode(id: "epub_\(idx)_\(ch.id)", title: ch.title, pageIndex: startPage, level: 0)
            }
            let targetPage = rendered.chapterStartPages.indices.contains(currentChapterIdx)
                ? rendered.chapterStartPages[currentChapterIdx]
                : 0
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
        } catch {
            importErrorMessage = error.localizedDescription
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
        annotationSaveTask?.cancel()
        readingStateSaveTask?.cancel()

        let doc = PDFDocument(url: url)
        let fingerprint = precomputedFingerprint ?? DocumentTextExtractor.fingerprint(for: url)
        currentSourceEPUBURL = nil
        currentPDFURL = url
        currentMediaFormat = .pdf
        currentEPUBBook = nil
        epubChapterStartPages = []
        currentDocumentTitle = title
        currentDocumentFingerprint = fingerprint
        cachedPDFDocument = doc
        currentDocumentPageCount = max(1, doc?.pageCount ?? 1)
        pdfOutlineItems = Self.extractPDFOutline(from: doc)
        currentBookmarks = bookmarks
        restorePageIndex = restorePage
        restoreZoomScale = restoreZoom
        activePageIndex = restorePage ?? 0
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

        Task { @MainActor [weak self] in
            guard let self else { return }
            await self.loadAnnotationsAndCorrections(forDocumentID: fingerprint)
            await self.loadPageLayer(pageIndex: self.activePageIndex)
        }
    }

    public func switchTab(to tabID: String) {
        guard let tab = openTabs.first(where: { $0.id == tabID }), tabID != activeTabID else { return }
        if tab.mediaFormat == .epub {
            openLocalEPUB(
                at: tab.fileURL,
                title: tab.title,
                precomputedFingerprint: tab.fingerprint,
                restoreChapter: tab.pageIndex,
                restoreZoom: tab.zoomScale > 0.1 ? tab.zoomScale : nil,
                bookmarks: tab.bookmarks
            )
        } else {
            openLocalPDF(
                at: tab.fileURL,
                title: tab.title,
                precomputedFingerprint: tab.fingerprint,
                restorePage: tab.pageIndex,
                restoreZoom: tab.zoomScale > 0.1 ? tab.zoomScale : nil,
                bookmarks: tab.bookmarks
            )
        }
        isReaderActive = true
    }

    public func closeTab(id tabID: String) {
        openTabs.removeAll { $0.id == tabID }
        if activeTabID == tabID, let next = openTabs.first {
            switchTab(to: next.id)
        }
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
        if let idx = openTabs.firstIndex(where: { $0.id == tabID }) {
            openTabs[idx].pageIndex = pageIndex
            openTabs[idx].zoomScale = zoomScale
            openTabs[idx].bookmarks = bookmarks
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
        activePageIndex = clampedPage
        currentZoomScale = zoomScale
        if pageChanged && currentPDFURL != nil {
            Task { await loadPageLayer(pageIndex: clampedPage) }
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
        guard let doc = cachedPDFDocument ?? currentPDFURL.flatMap({ PDFDocument(url: $0) }) else { return }
        cachedPDFDocument = doc
        let layer = await textExtractor.pageTextLayer(
            for: doc,
            documentFingerprint: currentDocumentFingerprint,
            pageIndex: pageIndex,
            recognitionLanguages: ocrLanguages,
            diagnostics: diagnostics
        )
        if pageIndex == activePageIndex || currentPageLayer == nil {
            currentPageLayer = layer
        }
    }

    public func pageLayerIfCachedOrLoad(pageIndex: Int) async -> PageTextLayer? {
        if let cur = currentPageLayer, cur.pageIndex == pageIndex {
            return cur
        }
        guard let doc = cachedPDFDocument ?? currentPDFURL.flatMap({ PDFDocument(url: $0) }) else { return nil }
        cachedPDFDocument = doc
        let layer = await textExtractor.pageTextLayer(
            for: doc,
            documentFingerprint: currentDocumentFingerprint,
            pageIndex: pageIndex,
            recognitionLanguages: ocrLanguages,
            diagnostics: diagnostics
        )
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
        guard currentPDFURL != nil, !currentDocumentFingerprint.isEmpty, !clipsByPage.isEmpty else { return }
        let docID = currentDocumentFingerprint
        let targetLang = targetLanguage
        let pageIndices = Array(clipsByPage.keys)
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

        // 0ms 即时兜底：立刻展示离线多领域词典/逐词对照结果，彻底杜绝「解析语境释义中…」无限转圈
        translationResult = Self.cleanOfflineSelectionTranslation(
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
            glossaryHints: glossaryHints
        )

        do {
            if engineKind == .openAICompatible {
                let result = try await translationEngine.translate(
                    request: request,
                    engineKind: engineKind,
                    openAIConfig: openAIConfig
                )
                if reqToken == translationRequestToken && selection.selectionRevision == activeSelection?.selectionRevision {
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

            let isWordOrPhrase = (selection.granularity == .word || selection.granularity == .phrase || !selection.selectedNormalizedText.contains(" "))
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
                translationResult = ContextTranslationResult(
                    selectionRevision: selection.selectionRevision,
                    targetText: selection.selectedNormalizedText,
                    contextText: context,
                    sourceLanguage: detectedSource,
                    targetLanguage: targetLanguage,
                    primaryTranslation: dual.contextMeaning,
                    partOfSpeech: nil,
                    phonetic: nil,
                    senseNote: dual.dictionarySummary,
                    otherMeanings: [dual.dictionarySummary],
                    relatedPhrases: [],
                    mode: .contextAware,
                    engineName: sentenceTrans != nil ? "系统神经语境对齐 · \(activeDictionaryPack.shortBadge)" : activeDictionaryPack.title,
                    fromCache: directTranslation?.fromCache ?? false,
                    elapsedMs: directTranslation?.elapsedMs ?? 0.5
                )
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
            } else if let sentenceTrans {
                translationResult = ContextTranslationResult(
                    selectionRevision: selection.selectionRevision,
                    targetText: selection.selectedNormalizedText,
                    contextText: context,
                    sourceLanguage: detectedSource,
                    targetLanguage: targetLanguage,
                    primaryTranslation: sentenceTrans,
                    mode: .contextAware,
                    engineName: "Apple 系统整句翻译",
                    fromCache: true,
                    elapsedMs: 0.4
                )
                translationErrorMessage = nil
            }
        } catch {
            // 保留已即时显示的离线释义，不覆盖成空白错误
        }
    }

    private static func cleanOfflineSelectionTranslation(
        for selection: PrototypeTextSelection,
        targetLanguage: String,
        savedEntries: [SavedDictionaryEntry],
        pack: DictionaryPackKind,
        dictionaryService: DictionaryDatabaseService
    ) -> ContextTranslationResult {
        let trimmed = selection.selectedNormalizedText.trimmingCharacters(in: .whitespacesAndNewlines)
        let dual = HoverLookupEngine.dualMeanings(
            for: trimmed,
            contextSentence: selection.contextSentence,
            savedEntries: savedEntries,
            dictionaryPack: pack,
            dictionaryService: dictionaryService
        )
        var primary = dual.contextMeaning
        var sense: String? = dual.dictionarySummary

        let words = trimmed.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        if words.count >= 2 && dictionaryService.lookup(wordOrPhrase: trimmed, pack: pack) == nil {
            let glossParts: [String] = words.compactMap { rawWord in
                let clean = rawWord.trimmingCharacters(in: .punctuationCharacters)
                guard !clean.isEmpty else { return nil }
                if let entry = dictionaryService.lookup(wordOrPhrase: clean, pack: pack)
                    ?? dictionaryService.lookup(wordOrPhrase: clean, pack: .general) {
                    let g = TranslationSanitizer.pureTranslation(entry.packPrimaryMeaning, maxSegments: 1)
                    return g.isEmpty ? nil : "\(clean): \(g)"
                }
                return nil
            }
            if !glossParts.isEmpty {
                let joined = glossParts.prefix(8).joined(separator: " · ")
                sense = joined
                if primary.isEmpty || primary.caseInsensitiveCompare(trimmed) == .orderedSame {
                    primary = glossParts.prefix(6).map { part in
                        part.split(separator: ":", maxSplits: 1).last.map { $0.trimmingCharacters(in: .whitespaces) } ?? part
                    }.joined(separator: " ")
                }
            }
        }

        return ContextTranslationResult(
            selectionRevision: selection.selectionRevision,
            targetText: selection.selectedNormalizedText,
            contextText: selection.contextSentence,
            sourceLanguage: "en",
            targetLanguage: targetLanguage,
            primaryTranslation: primary,
            partOfSpeech: nil,
            phonetic: nil,
            senseNote: sense,
            otherMeanings: sense.map { [$0] } ?? [],
            relatedPhrases: [],
            mode: .contextAware,
            engineName: pack.title,
            fromCache: false,
            elapsedMs: 0.4
        )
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
        translationEngine.saveUserTranslation(from: sel, result: res, note: note)
        showSelectionBanner("已收录到个人词典")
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
                openLibraryAsset(asset)
                if let p = pageIndex {
                    Task { @MainActor [weak self] in
                        try? await Task.sleep(nanoseconds: 120_000_000)
                        self?.jumpToPage(p)
                    }
                }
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
}
