import AVFoundation
import Foundation
import Observation
import PDFKit
import UIKit

public enum YuewenAppSpace: String, CaseIterable, Identifiable, Sendable {
    case reader = "reader"
    case library = "library"
    case knowledge = "knowledge"
    case memory = "memory"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .reader: return "阅览"
        case .library: return "文库"
        case .knowledge: return "智库"
        case .memory: return "记忆"
        }
    }

    public var iconName: String {
        switch self {
        case .reader: return "book.pages"
        case .library: return "books.vertical"
        case .knowledge: return "point.3.connected.trianglepath.dotted"
        case .memory: return "brain.head.profile"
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
    // 顶层工作空间与多文档标签页（第 4.2 / 17.4 节）
    public var activeSpace: YuewenAppSpace = .reader
    public var isZenImmersionMode: Bool = false
    public var showingInspectorDrawer: Bool = false
    public var selectedKnowledgeNodeID: UUID?
    public var openTabs: [OpenDocumentTab] = []
    public var activeTabID: String?

    // 文档与资料库状态
    public var libraryAssets: [LibraryAssetRecord] = []
    public var currentPDFURL: URL?
    public var currentMediaFormat: DocumentMediaFormat = .pdf
    public var currentEPUBBook: EPUBBookContent?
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

    // 阅读与选区状态
    public var activePageIndex: Int = 0
    public var currentZoomScale: CGFloat = 1.0
    public var currentPageLayer: PageTextLayer?
    public var activeSelection: PrototypeTextSelection?
    public var selectionGranularity: SelectionGranularity = .word
    public var savedHighlights: [TextHighlightAnnotation] = []
    public var ocrCorrectionsByPage: [Int: OCRPageCorrection] = [:]

    // 翻译与引擎设置
    public var engineKind: TranslationEngineKind = .systemAppleTranslation
    public var openAIConfig: OpenAIAPIConfiguration = OpenAIAPIConfiguration()
    public var targetLanguage: String = "zh-Hans"
    public var sourceLanguageOverride: String = "auto"
    public var ocrLanguages: [String] = ["en-US", "zh-Hans"]
    public var translationResult: ContextTranslationResult?
    public var translationErrorMessage: String?
    public var isTranslating: Bool = false
    public var isFloatingTranslatorOpen: Bool = false
    public var isQuickInkPaletteOpen: Bool = false

    // 书写、手势与弧形工具盘状态
    public var activePenSubBrush: WorkspaceTool = .neutralPen
    public var workspaceTool: WorkspaceTool = .neutralPen {
        didSet {
            if workspaceTool != oldValue {
                previousNonEraserOrOtherTool = oldValue
                if workspaceTool == .neutralPen || workspaceTool == .fountainPen || workspaceTool == .graphitePencil {
                    activePenSubBrush = workspaceTool
                }
                if let slot = ArcPaletteSlotKind(rawValue: workspaceTool.rawValue) {
                    arcController.selectedSlot = slot
                } else if workspaceTool == .graphitePencil {
                    arcController.selectedSlot = .brushPen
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
    public var gesturePreferences: PencilGesturePreferences = PencilGesturePreferences()
    public var canvasRevisionToken: Int = 0
    public var isAddingOcclusionMask: Bool = false
    public var epubFontSize: CGFloat = 17.5
    public var epubUseSerifFont: Bool = true

    // 导出与备份反馈状态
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

    public let diagnostics = DiagnosticsTracker()
    public let textExtractor = DocumentTextExtractor()
    public let selectionEngine = RangeSelectionEngine()
    public let strokeEditor = StrokeEditor()
    public let arcController = ArcPaletteController()
    public let knowledgeManager = KnowledgeManager()
    public let memoryManager = MemoryManager()
    public let databaseStore: UserDatabaseStore
    public let assetsDirectory: URL
    public var translationEngine: ContextTranslationEngine

    // 全文检索状态
    public var searchResults: [GlobalSearchHit] = []

    private var cachedPDFDocument: PDFDocument?
    private let speechSynthesizer = AVSpeechSynthesizer()
    private var annotationSaveTask: Task<Void, Never>?
    private var readingStateSaveTask: Task<Void, Never>?
    private var shouldPersistDefaults: Bool

    public static let availableInkColors: [(name: String, hex: String)] = [
        ("墨黑", "#1B232E"),
        ("海蓝", "#1E5494"),
        ("朱红", "#B83C2F"),
        ("黛绿", "#1F513F"),
        ("琥珀", "#D99B16")
    ]

    public static let availableStrokeWeights: [(name: String, width: CGFloat)] = [
        ("细", 1.6),
        ("中", 2.4),
        ("粗", 3.6)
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
        self.translationEngine = ContextTranslationEngine(directProvider: bridge, dictionaryStore: databaseStore)
        #else
        self.translationEngine = ContextTranslationEngine(dictionaryStore: databaseStore)
        #endif

        if shouldLoadDefaults {
            let storedPrefs = AppPreferencesStore.loadPreferences()
            self.engineKind = TranslationEngineKind(rawValue: storedPrefs.engineKindRaw) ?? .systemAppleTranslation
            self.openAIConfig = storedPrefs.openAIConfig
            self.targetLanguage = storedPrefs.targetLanguage
            self.sourceLanguageOverride = storedPrefs.sourceLanguageOverride
            self.ocrLanguages = storedPrefs.ocrLanguages
            self.gesturePreferences = storedPrefs.gesturePreferences
            self.defaultExportFolderName = AppPreferencesStore.defaultExportFolderDisplayName()
        }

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
        let nodes = await databaseStore.loadKnowledgeNodes()
        let relations = await databaseStore.loadKnowledgeRelations()
        knowledgeManager.replaceAll(nodes: nodes, relations: relations)
        let cards = await databaseStore.loadMemoryCards()
        let logs = await databaseStore.loadReviewLogs()
        let masks = await databaseStore.loadOcclusions()
        memoryManager.replaceAll(cards: cards, reviewLogs: logs, occlusions: masks)
        syncArcControllerUndoFlags()
    }

    // MARK: - 资料库、导入（PDF/EPUB）、多文档标签与阅读状态持久化

    public func loadFixturePDF(named name: String, title: String) {
        let url = Bundle.main.url(forResource: name, withExtension: "pdf", subdirectory: "Fixtures")
            ?? Bundle.main.url(forResource: name, withExtension: "pdf")
        guard let url else { return }
        openLocalPDF(at: url, title: title)
    }

    public func loadBuiltInDemoEPUB() {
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
                    title: "Chapter 2 · Autonomous Knowledge Synthesis",
                    bodyHTML: """
                    <p>Human-authored knowledge nodes preserve nuanced causal assumptions and cross-disciplinary analogies alongside immutable source citations.</p>
                    """
                )
            ]
        )
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("YuewenSampleBook.epub")
        try? epubData.write(to: url, options: .atomic)
        openLocalEPUB(at: url, title: "On Retrieval Practice (EPUB 示例)")
        activeSpace = .reader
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
            activeSpace = .reader
            importErrorMessage = nil
        } catch {
            importErrorMessage = error.localizedDescription
        }
    }

    public func openLibraryAsset(_ asset: LibraryAssetRecord) {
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
        activeSpace = .reader
    }

    public func openLocalEPUB(
        at url: URL,
        title: String,
        precomputedFingerprint: String? = nil,
        restoreChapter: Int = 0,
        bookmarks: Set<Int> = []
    ) {
        annotationSaveTask?.cancel()
        readingStateSaveTask?.cancel()
        do {
            let book = try EPUBDocumentService.parseBook(at: url)
            let fingerprint = precomputedFingerprint ?? LocalPDFImporter.sha256Hex(for: url)
            currentPDFURL = url
            currentMediaFormat = .epub
            currentEPUBBook = book
            cachedPDFDocument = nil
            currentDocumentTitle = book.title.isEmpty ? title : book.title
            currentDocumentFingerprint = fingerprint
            currentDocumentPageCount = max(1, book.chapters.count)
            currentBookmarks = bookmarks
            activePageIndex = max(0, min(book.chapters.count - 1, restoreChapter))
            restorePageIndex = activePageIndex
            restoreZoomScale = nil
            activeSelection = nil
            translationResult = nil
            translationErrorMessage = nil
            savedHighlights = []
            ocrCorrectionsByPage = [:]
            strokeEditor.replaceAllStrokes([])
            diagnostics.updateStrokeStats(strokes: 0, samples: 0)
            syncArcControllerUndoFlags()
            registerOrActivateTab(
                url: url,
                title: currentDocumentTitle,
                format: .epub,
                fingerprint: fingerprint,
                pageIndex: activePageIndex,
                zoomScale: 1.0,
                bookmarks: bookmarks
            )
            updateEPUBChapterLayer(chapterIndex: activePageIndex)
        } catch {
            importErrorMessage = error.localizedDescription
        }
    }

    public func updateEPUBChapterLayer(chapterIndex: Int) {
        guard let book = currentEPUBBook, book.chapters.indices.contains(chapterIndex) else { return }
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

    /// 跨文档与跨面板通用文本选择翻译（适用于 EPUB 原生选字、译卡例句、OCR 文本、智库笔记与记忆卡片）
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
            documentFingerprint: currentDocumentFingerprint.isEmpty ? "snippet://manual" : currentDocumentFingerprint,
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
        currentPDFURL = url
        currentMediaFormat = .pdf
        currentEPUBBook = nil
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
    }

    public func closeTab(id tabID: String) {
        guard openTabs.count > 1 else { return }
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
            openTabs[idx].title = title
            openTabs[idx].fileURL = url
            openTabs[idx].mediaFormat = format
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
            if openTabs.count > 8 {
                openTabs.removeFirst()
            }
        }
        activeTabID = tabID
    }

    private func loadAnnotationsAndCorrections(forDocumentID docID: String) async {
        let loadedStrokes = await databaseStore.loadStrokes(forDocumentID: docID)
        let loadedHighlights = await databaseStore.loadHighlights(forDocumentID: docID)
        let loadedCorrections = await databaseStore.loadOCRCorrections(forDocumentID: docID)
        guard docID == currentDocumentFingerprint else { return }

        if !loadedStrokes.isEmpty {
            strokeEditor.replaceAllStrokes(loadedStrokes)
            diagnostics.updateStrokeStats(strokes: strokeEditor.strokes.count, samples: strokeEditor.totalSampleCount)
        }
        savedHighlights = loadedHighlights
        ocrCorrectionsByPage = loadedCorrections
        syncArcControllerUndoFlags()
        if !loadedStrokes.isEmpty || !loadedHighlights.isEmpty {
            canvasRevisionToken += 1
        }
    }

    public func deleteLibraryAsset(_ asset: LibraryAssetRecord) {
        let fileURL = assetsDirectory.appendingPathComponent(asset.localFileName)
        try? FileManager.default.removeItem(at: fileURL)
        Task { @MainActor [weak self] in
            guard let self else { return }
            await self.databaseStore.deleteAsset(assetID: asset.assetID)
            self.libraryAssets = await self.databaseStore.listAssets()
        }
        if currentDocumentFingerprint == asset.assetID {
            loadFixturePDF(named: "clean_single_column", title: "内置样本：单栏英文")
        }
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
        if activePageIndex != clampedPage {
            activePageIndex = clampedPage
            if currentMediaFormat == .pdf {
                Task { @MainActor [weak self] in
                    await self?.loadPageLayer(pageIndex: clampedPage)
                }
            }
        }
        currentZoomScale = zoomScale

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
        if currentMediaFormat == .epub {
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
        guard currentMediaFormat == .pdf,
              let doc = cachedPDFDocument ?? currentPDFURL.flatMap({ PDFDocument(url: $0) }) else {
            return
        }
        cachedPDFDocument = doc
        textExtractor.invalidateCache(documentFingerprint: currentDocumentFingerprint, pageIndex: activePageIndex)
        ocrCorrectionsByPage.removeValue(forKey: activePageIndex)
        await loadPageLayer(pageIndex: activePageIndex)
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

    // MARK: - 文字提取、OCR 纠错与选词翻译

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

    public func saveManualOCRCorrection(text: String, forPageIndex pageIndex: Int) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !currentDocumentFingerprint.isEmpty else { return }
        let correction = OCRPageCorrection(documentFingerprint: currentDocumentFingerprint, pageIndex: pageIndex, correctedText: trimmed)
        ocrCorrectionsByPage[pageIndex] = correction
        Task { @MainActor [weak self] in
            await self?.databaseStore.saveOCRCorrection(correction)
        }
    }

    public func handleTapSelection(pageIndex: Int, pagePoint: PDFPagePoint) {
        Task {
            activePageIndex = pageIndex
            if currentPageLayer?.pageIndex != pageIndex {
                await loadPageLayer(pageIndex: pageIndex)
            }
            guard let layer = currentPageLayer else { return }
            guard let selection = selectionEngine.select(
                at: pagePoint,
                granularity: selectionGranularity,
                in: layer,
                documentFingerprint: currentDocumentFingerprint
            ) else {
                activeSelection = nil
                translationResult = nil
                canvasRevisionToken += 1
                return
            }
            activeSelection = selection
            isFloatingTranslatorOpen = true
            canvasRevisionToken += 1
            await translateCurrentSelection()
        }
    }

    public func handleRangeSelection(pageIndex: Int, from startPoint: PDFPagePoint, to endPoint: PDFPagePoint, isFinal: Bool = true) {
        Task {
            activePageIndex = pageIndex
            if currentPageLayer?.pageIndex != pageIndex {
                await loadPageLayer(pageIndex: pageIndex)
            }
            guard let layer = currentPageLayer else { return }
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
            canvasRevisionToken += 1
            if isFinal {
                isFloatingTranslatorOpen = true
                await translateCurrentSelection()
            }
        }
    }

    public func adjustSelectionEdge(pageIndex: Int, isStartEdge: Bool, to point: PDFPagePoint, isFinal: Bool) {
        guard let current = activeSelection, current.pageIndex == pageIndex, let layer = currentPageLayer else { return }
        guard let edgeSel = selectionEngine.select(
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
            isFloatingTranslatorOpen = true
            Task { await translateCurrentSelection() }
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
        isTranslating = true
        translationErrorMessage = nil
        defer { isTranslating = false }

        let detectedSource = sourceLanguageOverride == "auto"
            ? ContextTranslationEngine.detectLanguageCode(for: selection.contextSentence)
            : sourceLanguageOverride
        let context = ContextTranslationEngine.extractDeterministicContext(from: selection)
        let glossaryHints = translationEngine.matchingGlossaryHints(for: selection)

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
            let result = try await translationEngine.translate(
                request: request,
                engineKind: engineKind,
                openAIConfig: openAIConfig,
                diagnostics: diagnostics
            )
            if let result {
                translationResult = result
            }
        } catch is CancellationError {
            // 被更新选区取消，静默丢弃
        } catch {
            #if targetEnvironment(simulator)
            if engineKind == .systemAppleTranslation,
               let simFallback = Self.simulatorSampleTranslationFallback(for: selection, targetLanguage: targetLanguage) {
                translationResult = simFallback
                translationErrorMessage = nil
                return
            }
            #endif
            translationErrorMessage = error.localizedDescription
        }
    }

    #if targetEnvironment(simulator)
    private static func simulatorSampleTranslationFallback(
        for selection: PrototypeTextSelection,
        targetLanguage: String
    ) -> ContextTranslationResult? {
        let key = selection.selectedNormalizedText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let isBankRiver = selection.contextSentence.lowercased().contains("river")
        let glossary: [String: (zh: String, pos: String, ipa: String, note: String)] = [
            "engineer": ("工程师；工程设计师", "n.", "/ˌendʒɪˈnɪr/", "真机将由系统本地翻译或自定义 API 提供完整释义"),
            "river": ("河流，江河", "n.", "/ˈrɪvər/", "内置学术样本词条"),
            "bank": isBankRiver
                ? ("河岸，堤岸", "n.", "/bæŋk/", "语境线索：river bank 指河堤而非金融机构")
                : ("银行；金融机构", "n.", "/bæŋk/", "语境线索：monetary reserves / central bank"),
            "monetary": ("货币的，金融的", "adj.", "/ˈmʌnɪteri/", "搭配：monetary policy 货币政策"),
            "reserves": ("储备金，储量", "n.", "/rɪˈzɜːrvz/", "金融语境常用复数"),
            "credit": ("信贷，信用", "n.", "/ˈkredɪt/", "金融/学术常见多义词"),
            "distributed": ("分布式的", "adj.", "/dɪˈstrɪbjuːtɪd/", "计算机系统术语：distributed systems"),
            "cognitive": ("认知的", "adj.", "/ˈkɒɡnətɪv/", "搭配：cognitive load 认知负荷"),
            "spring": ("弹簧；春季", "n.", "/sprɪŋ/", "依上下文区分机械“弹簧”与季节"),
            "electrical": ("电的，电气的", "adj.", "/ɪˈlektrɪkl/", "物理学常见定语"),
            "charge": ("电荷；充电；费用", "n.", "/tʃɑːrdʒ/", "物理语境 electrical charge 指电荷"),
            "calibration": ("校准，标定", "n.", "/ˌkælɪˈbreɪʃn/", "测量与工程实验常用词"),
            "retrieval": ("提取，检索", "n.", "/rɪˈtriːvl/", "学习科学：active retrieval 主动提取"),
            "synaptic": ("突触的", "adj.", "/sɪˈnæptɪk/", "神经科学：synaptic pathways 突触通路"),
            "polysemous": ("多义的", "adj.", "/pəˈlɪsɪməs/", "语言学：一词多义现象"),
            "inference": ("推断，推理", "n.", "/ˈɪnfərəns/", "结合上下文语境语义推理"),
            "passive": ("被动的，消极的", "adj.", "/ˈpæsɪv/", "对比：active retrieval 主动提取"),
            "isolated": ("孤立的，单一的", "adj.", "/ˈaɪsəleɪtɪd/", "孤立词典释义往往忽略具体语境"),
            "learners": ("学习者", "n.", "/ˈlɜːrnərz/", "复数名词"),
            "consolidation": ("巩固，固化", "n.", "/kənˌsɒlɪˈdeɪʃn/", "记忆心理学：长时记忆巩固"),
            "river bank": ("河岸，河堤", "n.", "/ˈrɪvər bæŋk/", "固定搭配：沿着河岸步行"),
            "central bank": ("中央银行，央行", "n.", "/ˈsentrəl bæŋk/", "宏观经济：central bank policy 央行政策"),
            "monetary reserves": ("货币储备，外汇储备", "n.", "/ˈmʌnɪteri rɪˈzɜːrvz/", "金融学术短语"),
            "cognitive load": ("认知负荷", "n.", "/ˈkɒɡnətɪv loʊd/", "认知科学核心术语"),
            "coil spring": ("螺旋弹簧", "n.", "/kɔɪl sprɪŋ/", "工程力学：储存机械能"),
            "electrical charge": ("电荷", "n.", "/ɪˈlektrɪkl tʃɑːrdʒ/", "物理学短语"),
            "active retrieval": ("主动提取", "n.", "/ˈæktɪv rɪˈtriːvl/", "学习科学：与被动重读相对的高效提取"),
            "synaptic pathways": ("突触通路", "n.", "/sɪˈnæptɪk ˈpæθweɪz/", "神经科学：重复提取强化神经连接")
        ]
        guard let hit = glossary[key] else { return nil }
        return ContextTranslationResult(
            selectionRevision: selection.selectionRevision,
            targetText: selection.selectedNormalizedText,
            contextText: selection.contextSentence,
            sourceLanguage: "en",
            targetLanguage: targetLanguage,
            primaryTranslation: hit.zh,
            partOfSpeech: hit.pos,
            phonetic: hit.ipa,
            senseNote: hit.note,
            otherMeanings: [],
            relatedPhrases: [],
            mode: .basicDirect,
            engineName: "内置离线示例词典（模拟器演示）",
            fromCache: false,
            elapsedMs: 0.4
        )
    }
    #endif

    public func speakSelectionText(_ text: String, languageCode: String? = nil) {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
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
    }

    public func saveCurrentTranslationToDictionary(note: String? = nil) {
        guard let sel = activeSelection, let res = translationResult else { return }
        translationEngine.saveUserTranslation(from: sel, result: res, note: note)
    }

    // MARK: - 书写、编辑、弧形工具盘与 Pencil 手势动作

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

    public func clearAllStrokes() {
        strokeEditor.clearAll()
        onCanvasStrokeMutated()
        canvasRevisionToken += 1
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
            workspaceTool = .graphitePencil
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
            let zoomIn = abs(currentZoomScale - 1.25) > 0.1
            setPDFZoomPreset(zoomIn ? 1.25 : nil)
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
        case .regionCapture:
            isAddingOcclusionMask.toggle()
            arcController.close()
        case .readSelect:
            workspaceTool = .readSelect
            arcController.close()
        case .paletteTune:
            isQuickInkPaletteOpen.toggle()
            cycleInkColor()
        }
    }

    // MARK: - 自主知识管理、科学记忆系统与全文检索协作（第 12 / 13 / 16 章）

    @discardableResult
    public func captureSelectionAsKnowledgeNode(
        title: String? = nil,
        commentary: String = "",
        folderName: String = "文献摘录"
    ) -> KnowledgeNodeRecord? {
        guard let sel = activeSelection else { return nil }
        let snap = KnowledgeSourceSnapshot(
            documentFingerprint: sel.documentFingerprint,
            documentTitle: currentDocumentTitle,
            pageIndex: sel.pageIndex,
            quotedText: sel.selectedNormalizedText,
            contextSentence: sel.contextSentence
        )
        let nodeTitle = (title?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? (title ?? "")
            : String(sel.selectedNormalizedText.prefix(36))
        let noteParts = [
            translationResult.map { "译注：\($0.primaryTranslation)" } ?? "",
            commentary.trimmingCharacters(in: .whitespacesAndNewlines)
        ].filter { !$0.isEmpty }.joined(separator: "\n")

        let node = knowledgeManager.createNodeFromSourceSnapshot(
            title: nodeTitle,
            snapshot: snap,
            userCommentary: noteParts,
            folderName: folderName,
            tags: ["文献摘录"]
        )
        selectedKnowledgeNodeID = node.id
        Task { await databaseStore.upsertKnowledgeNode(node) }
        return node
    }

    public func dismissActiveTranslation() {
        isFloatingTranslatorOpen = false
        translationResult = nil
        translationErrorMessage = nil
        activeSelection = nil
        isTranslating = false
        canvasRevisionToken += 1
    }

    public func persistKnowledgeNode(_ node: KnowledgeNodeRecord, createSnapshot: Bool = true) {
        knowledgeManager.updateNode(node, recordSnapshot: createSnapshot)
        if let updated = knowledgeManager.nodes.first(where: { $0.id == node.id }) {
            Task { await databaseStore.upsertKnowledgeNode(updated) }
        }
    }

    public func createNewBlankKnowledgeNode(title: String = "新知识笔记", folderName: String = "研究随笔") -> KnowledgeNodeRecord {
        let node = knowledgeManager.createNode(title: title, folderName: folderName)
        selectedKnowledgeNodeID = node.id
        Task { await databaseStore.upsertKnowledgeNode(node) }
        return node
    }

    public func deleteKnowledgeNode(id: UUID) {
        knowledgeManager.deleteNode(id: id)
        if selectedKnowledgeNodeID == id {
            selectedKnowledgeNodeID = knowledgeManager.nodes.first?.id
        }
        Task { await databaseStore.deleteKnowledgeNode(id: id) }
    }

    public func createManualKnowledgeRelation(from: UUID, to: UUID, label: String, isDirected: Bool = true) {
        if let rel = knowledgeManager.createManualRelation(from: from, to: to, label: label, isDirected: isDirected) {
            Task { await databaseStore.upsertKnowledgeRelation(rel) }
        }
    }

    public func deleteKnowledgeRelation(id: UUID) {
        knowledgeManager.deleteRelation(id: id)
        Task { await databaseStore.deleteKnowledgeRelation(id: id) }
    }

    @discardableResult
    public func createMemoryCardFromSelection(
        materialKind: MemoryMaterialKind = .concept,
        dimension: MemoryAbilityDimension = .activeRecall
    ) -> MemoryCardRecord? {
        guard let sel = activeSelection else { return nil }
        let snap = KnowledgeSourceSnapshot(
            documentFingerprint: sel.documentFingerprint,
            documentTitle: currentDocumentTitle,
            pageIndex: sel.pageIndex,
            quotedText: sel.selectedNormalizedText,
            contextSentence: sel.contextSentence
        )
        let answer = translationResult?.primaryTranslation ?? sel.selectedNormalizedText
        let card = memoryManager.createCard(
            title: String(sel.selectedNormalizedText.prefix(40)),
            promptText: "请独立回忆「\(sel.selectedNormalizedText)」的释义或核心要点",
            hints: [sel.contextSentence].filter { !$0.isEmpty },
            answerText: answer,
            materialKind: materialKind,
            targetDimension: dimension,
            sourceSnapshot: snap,
            linkedNodeID: nil
        )
        Task { await databaseStore.upsertMemoryCard(card) }
        return card
    }

    public func saveMemoryCard(_ card: MemoryCardRecord) {
        if memoryManager.cards.contains(where: { $0.id == card.id }) {
            memoryManager.updateCard(card)
        }
        Task { await databaseStore.upsertMemoryCard(card) }
    }

    @discardableResult
    public func addCustomMemoryCard(
        title: String,
        promptText: String,
        hints: [String],
        answerText: String,
        materialKind: MemoryMaterialKind,
        dimension: MemoryAbilityDimension,
        linkedNodeID: UUID? = nil
    ) -> MemoryCardRecord {
        let card = memoryManager.createCard(
            title: title,
            promptText: promptText,
            hints: hints,
            answerText: answerText,
            materialKind: materialKind,
            targetDimension: dimension,
            linkedNodeID: linkedNodeID
        )
        Task { await databaseStore.upsertMemoryCard(card) }
        return card
    }

    public func deleteMemoryCard(id: UUID) {
        memoryManager.deleteCard(id: id)
        Task { await databaseStore.deleteMemoryCard(id: id) }
    }

    @discardableResult
    public func submitMemoryReview(
        cardID: UUID,
        rating: MemoryReviewRating,
        hintLevelUsed: HintDisclosureLevel,
        hadHandwrittenAttempt: Bool,
        trainingMode: String = "activeRecall"
    ) -> ReviewTrainingLogRecord? {
        guard let log = memoryManager.recordReview(
            cardID: cardID,
            rating: rating,
            hintLevelUsed: hintLevelUsed,
            hadHandwrittenAttempt: hadHandwrittenAttempt,
            trainingMode: trainingMode
        ) else {
            return nil
        }
        if let updatedCard = memoryManager.cards.first(where: { $0.id == cardID }) {
            Task { @MainActor [weak self] in
                guard let self else { return }
                await self.databaseStore.upsertMemoryCard(updatedCard)
                await self.databaseStore.appendReviewLog(log)
            }
        }
        return log
    }

    @discardableResult
    public func addOcclusionOnCurrentPage(
        normalizedRect: (x: Double, y: Double, width: Double, height: Double),
        label: String,
        answerNote: String,
        pageIndex explicitPageIndex: Int? = nil,
        alsoCreateReviewCard: Bool = true
    ) -> FreeOcclusionMask {
        let mask = memoryManager.createOcclusionMask(
            documentFingerprint: currentDocumentFingerprint,
            pageIndex: explicitPageIndex ?? activePageIndex,
            normalizedRect: normalizedRect,
            label: label,
            answerNote: answerNote,
            alsoCreateReviewCard: alsoCreateReviewCard
        )
        let createdCard = mask.linkedCardID.flatMap { cid in memoryManager.cards.first { $0.id == cid } }
        Task { @MainActor [weak self] in
            guard let self else { return }
            await self.databaseStore.upsertOcclusion(mask)
            if let createdCard {
                await self.databaseStore.upsertMemoryCard(createdCard)
            }
        }
        return mask
    }

    public func openOrCreateMemoryCardForOcclusion(_ mask: FreeOcclusionMask) {
        if let existingID = mask.linkedCardID,
           memoryManager.cards.contains(where: { $0.id == existingID }) {
            activeSpace = .memory
            return
        }
        let card = memoryManager.createCard(
            title: mask.label,
            promptText: "第 \(mask.pageIndex + 1) 页自由遮挡区域（\(mask.label)）",
            hints: ["回想该遮挡框下方对应的关键定义或结论。"],
            answerText: mask.answerNote.isEmpty ? mask.label : mask.answerNote,
            materialKind: .visualOcclusion,
            targetDimension: .activeRecall,
            sourceSnapshot: KnowledgeSourceSnapshot(
                documentFingerprint: mask.documentFingerprint,
                documentTitle: currentDocumentTitle,
                pageIndex: mask.pageIndex,
                quotedText: mask.label,
                contextSentence: mask.answerNote
            ),
            linkedNodeID: selectedKnowledgeNodeID
        )
        Task { @MainActor [weak self] in
            await self?.databaseStore.upsertMemoryCard(card)
        }
        activeSpace = .memory
    }

    public func removeOcclusionMask(id: UUID) {
        memoryManager.deleteOcclusion(id: id)
        Task { await databaseStore.deleteOcclusion(id: id) }
    }

    public func performGlobalSearch(_ query: String) async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            searchResults = []
            return
        }
        var merged = await databaseStore.searchGlobal(query: trimmed)
        var seenIDs = Set(merged.map(\.id))
        var seenNodeIDs = Set(merged.compactMap(\.knowledgeNodeID))
        var seenCardIDs = Set(merged.compactMap(\.memoryCardID))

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

        for node in knowledgeManager.nodes where node.title.localizedCaseInsensitiveContains(trimmed)
            || node.plainTextSummary.localizedCaseInsensitiveContains(trimmed) {
            let hitID = "node_\(node.id.uuidString)"
            if !seenIDs.contains(hitID) && !seenNodeIDs.contains(node.id) {
                seenIDs.insert(hitID)
                seenNodeIDs.insert(node.id)
                let snap = node.linkedSnapshots.first
                merged.append(GlobalSearchHit(
                    id: hitID,
                    domain: .knowledge,
                    title: node.title,
                    snippet: String(node.plainTextSummary.prefix(120)),
                    documentFingerprint: snap?.documentFingerprint,
                    pageIndex: snap?.pageIndex,
                    knowledgeNodeID: node.id
                ))
            }
        }

        for card in memoryManager.cards where card.title.localizedCaseInsensitiveContains(trimmed)
            || card.promptText.localizedCaseInsensitiveContains(trimmed)
            || card.answerText.localizedCaseInsensitiveContains(trimmed) {
            let hitID = "mem_\(card.id.uuidString)"
            if !seenIDs.contains(hitID) && !seenCardIDs.contains(card.id) {
                seenIDs.insert(hitID)
                seenCardIDs.insert(card.id)
                merged.append(GlobalSearchHit(
                    id: hitID,
                    domain: .memory,
                    title: card.title,
                    snippet: "\(card.materialKind.title) · \(card.promptText)",
                    documentFingerprint: card.sourceSnapshot?.documentFingerprint,
                    pageIndex: card.sourceSnapshot?.pageIndex,
                    memoryCardID: card.id
                ))
            }
        }

        searchResults = merged
    }

    public func navigateToSourceCitation(documentFingerprint: String?, pageIndex: Int?) {
        if let fp = documentFingerprint, !fp.isEmpty {
            if fp == currentDocumentFingerprint {
                activeSpace = .reader
                if let p = pageIndex {
                    jumpToPage(p)
                }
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
        activeSpace = .reader
    }

    public func openSearchHit(_ hit: GlobalSearchHit) {
        switch hit.domain {
        case .knowledge:
            selectedKnowledgeNodeID = hit.knowledgeNodeID
            activeSpace = .knowledge
        case .memory:
            activeSpace = .memory
        case .library, .dictionary, .ocrAnnotation:
            navigateToSourceCitation(documentFingerprint: hit.documentFingerprint, pageIndex: hit.pageIndex)
        }
    }

    public func executePencilShortcut(_ action: PencilShortcutAction, at location: CGPoint?, containerBounds: CGRect) {
        switch action {
        case .followSystem:
            let center = location ?? CGPoint(x: containerBounds.midX, y: containerBounds.midY)
            arcController.toggle(at: center, within: containerBounds)
        case .toggleArcPalette:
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
            arcController.selectedSlot = .brushPen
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
            gesturePreferences: gesturePreferences
        )
    }

    public func applyRestoredPreferences(_ prefs: StoredBackupPreferences) {
        engineKind = TranslationEngineKind(rawValue: prefs.engineKindRaw) ?? .systemAppleTranslation
        openAIConfig = prefs.openAIConfig
        targetLanguage = prefs.targetLanguage
        sourceLanguageOverride = prefs.sourceLanguageOverride
        ocrLanguages = prefs.ocrLanguages
        gesturePreferences = prefs.gesturePreferences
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
            let nodes = await databaseStore.loadKnowledgeNodes()
            let relations = await databaseStore.loadKnowledgeRelations()
            knowledgeManager.replaceAll(nodes: nodes, relations: relations)
            let cards = await databaseStore.loadMemoryCards()
            let logs = await databaseStore.loadReviewLogs()
            let masks = await databaseStore.loadOcclusions()
            memoryManager.replaceAll(cards: cards, reviewLogs: logs, occlusions: masks)
            restoreReportNeedingCredentialAlert = report
            backupStatusMessage = "备份恢复成功：资料 \(report.restoredAssetCount) 份，笔迹 \(report.restoredStrokeCount) 条，高亮 \(report.restoredHighlightCount) 条，词典 \(report.restoredDictionaryCount) 条，知识节点 \(report.restoredKnowledgeNodeCount) 个，记忆卡片 \(report.restoredMemoryCardCount) 张。"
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
