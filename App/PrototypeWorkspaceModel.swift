import Foundation
import Observation
import PDFKit

/// M1 轻量工作区协调器：组合四个相互隔离的 `@Observable` 会话状态机（`reading`, `writing`, `lookup`, `memory`），
/// 托管顶层双态切换、导出与全库安全备份，彻底消除 145KB 上帝对象的全视图级联失效。
@MainActor
@Observable
public final class PrototypeWorkspaceModel {
    // 四个独立会话状态机 + 自主知识图谱管理器
    public let reading: ReadingSession
    public let writing: WritingSession
    public let lookup: LookupSession
    public let memory: MemorySession
    public let knowledgeManager = KnowledgeManager()

    public let diagnostics: DiagnosticsTracker
    public let databaseStore: UserDatabaseStore
    public let assetsDirectory: URL

    // 双态外壳状态与 Zero-UI 右边缘控制抽屉状态
    public var isReaderActive: Bool = false {
        didSet {
            if oldValue != isReaderActive {
                reading.syncActiveThemePalette()
                if isReaderActive {
                    isBackdropSettingsOpen = false
                    isSearchSheetOpen = false
                    isDictionarySheetOpen = false
                    isMemorySpaceOpen = false
                    isBackupSettingsOpen = false
                    isEdgeDrawerOpen = false
                    isCapsuleExpanded = false
                }
            }
        }
    }
    public var isEdgeDrawerOpen: Bool = false
    public var isCapsuleExpanded: Bool = false
    public var isBackdropSettingsOpen: Bool = false
    public var isSearchSheetOpen: Bool = false
    public var isDictionarySheetOpen: Bool = false
    public var isMemorySpaceOpen: Bool = false
    public var isBackupSettingsOpen: Bool = false
    public var isShareSheetOpen: Bool = false
    public var isTOCWindowOpen: Bool = false
    public var isEPUBTypographyOpen: Bool = false
    public var shareSheetItems: [String] = []

    // 导出与备份状态
    public var defaultExportFolderName: String?
    public var lastExportedURL: URL?
    public var backupStatusMessage: String?
    public var restoreReportNeedingCredentialAlert: BackupRestoreReport?

    @ObservationIgnored private var bootstrapTask: Task<Void, Never>? {
        didSet { taskBag.store(bootstrapTask, forKey: "bootstrap") }
    }
    @ObservationIgnored private nonisolated let taskBag = WorkspaceTaskBag()
    private let shouldPersistDefaults: Bool

    public static var availableInkColors: [(name: String, hex: String)] { WritingSession.availableInkColors }
    public static var availableStrokeWeights: [(name: String, width: CGFloat)] { WritingSession.availableStrokeWeights }
    public static var availableEraserSizes: [(name: String, radius: CGFloat)] { WritingSession.availableEraserSizes }

    public init(
        databaseStore: UserDatabaseStore = UserDatabaseStore(),
        assetsDirectory: URL? = nil,
        shouldLoadDefaults: Bool = true
    ) {
        let resolvedAssets = assetsDirectory ?? LocalPDFImporter.defaultImportDirectory()
        let diagnostics = DiagnosticsTracker()
        let reading = ReadingSession(databaseStore: databaseStore, assetsDirectory: resolvedAssets)
        let writing = WritingSession(databaseStore: databaseStore, diagnostics: diagnostics, shouldPersistDefaults: shouldLoadDefaults)
        let lookup = LookupSession(databaseStore: databaseStore, diagnostics: diagnostics)
        let memory = MemorySession(databaseStore: databaseStore, shouldPersistDefaults: shouldLoadDefaults)

        self.databaseStore = databaseStore
        self.assetsDirectory = resolvedAssets
        self.diagnostics = diagnostics
        self.reading = reading
        self.writing = writing
        self.lookup = lookup
        self.memory = memory
        self.shouldPersistDefaults = shouldLoadDefaults

        wireSessions()

        if shouldLoadDefaults {
            let storedPrefs = AppPreferencesStore.loadPreferences()
            lookup.engineKind = TranslationEngineKind(rawValue: storedPrefs.engineKindRaw) ?? .systemAppleTranslation
            lookup.activeDictionaryPack = DictionaryPackKind(rawValue: storedPrefs.activeDictionaryPackRaw) ?? .general
            lookup.openAIConfig = storedPrefs.openAIConfig
            lookup.targetLanguage = storedPrefs.targetLanguage
            lookup.sourceLanguageOverride = storedPrefs.sourceLanguageOverride
            lookup.ocrLanguages = storedPrefs.ocrLanguages
            writing.gesturePreferences = storedPrefs.gesturePreferences
            reading.backdropPreset = BackdropPreset(rawValue: storedPrefs.backdropPresetRaw) ?? .deepNordicGlass
            reading.palettePreset = YuewenPalettePreset(rawValue: storedPrefs.palettePresetRaw) ?? .emeraldApricot
            reading.carvedMotif = CarvedMotifKind(rawValue: storedPrefs.carvedMotifRaw) ?? .sunflower
            reading.customBackdropFileName = storedPrefs.customBackdropFileName
            reading.backdropFrostDensity = storedPrefs.backdropFrostDensity
            reading.rainIntensity = storedPrefs.rainIntensity
            reading.readerBackdropPreset = BackdropPreset(rawValue: storedPrefs.readerBackdropPresetRaw) ?? reading.backdropPreset
            reading.readerPalettePreset = YuewenPalettePreset(rawValue: storedPrefs.readerPalettePresetRaw) ?? reading.palettePreset
            reading.readerCustomBackdropFileName = storedPrefs.readerCustomBackdropFileName
            reading.readerBackdropFrostDensity = storedPrefs.readerBackdropFrostDensity
            defaultExportFolderName = AppPreferencesStore.defaultExportFolderDisplayName()
        }
        reading.syncActiveThemePalette()
        reading.loadFixturePDF(named: "clean_single_column", title: "内置样本：单栏英文")

        lookup.startDictionaryPrewarmIfNeeded()
        bootstrapTask = Task { @MainActor [weak self] in
            await self?.bootstrapPersistentState()
        }
    }

    deinit {
        taskBag.cancelAll()
    }

    private func wireSessions() {
        reading.isReaderActiveProvider = { [weak self] in self?.isReaderActive ?? false }
        reading.onSetReaderActive = { [weak self] active in
            self?.isReaderActive = active
        }
        reading.onWillCommitDocument = { [weak self] fingerprint in
            guard let self else { return }
            self.lookup.resetForNewDocument()
            self.writing.resetForNewDocument(fingerprint: fingerprint)
        }
        reading.onDidCommitDocumentAsync = { [weak self] fingerprint, activePage in
            guard let self else { return }
            await self.loadAnnotationsAndCorrections(forDocumentID: fingerprint)
            guard fingerprint == self.reading.currentDocumentFingerprint else { return }
            await self.lookup.loadPageLayer(pageIndex: activePage)
        }
        reading.onCompletedFluentPageDwell = { [weak self] previousPage, dwellSeconds in
            self?.handleCompletedFluentPageDwell(pageIndex: previousPage, dwellSeconds: dwellSeconds)
        }
        reading.onPageChanged = { [weak self] clampedPage, pdfURL in
            guard let self else { return }
            Task { await self.lookup.loadPageLayer(pageIndex: clampedPage) }
            if let pdfURL {
                self.lookup.textExtractor.prefetchPages(
                    around: clampedPage,
                    totalPageCount: self.reading.currentDocumentPageCount,
                    source: .url(pdfURL),
                    documentFingerprint: self.reading.currentDocumentFingerprint,
                    recognitionLanguages: self.lookup.ocrLanguages
                )
            }
        }
        reading.onResetReaderFloatingPanels = { [weak self] in
            self?.isTOCWindowOpen = false
            self?.isEPUBTypographyOpen = false
        }
        reading.onResetWritingToEmpty = { [weak self] in
            guard let self else { return }
            self.lookup.resetForNewDocument()
            self.writing.resetForNewDocument(fingerprint: "")
        }
        reading.onBumpCanvasRevision = { [weak self] in
            self?.writing.canvasRevisionToken += 1
        }
        reading.onRelayoutEPUBPageReady = { [weak self] targetPage, hadStrokes in
            guard let self else { return }
            self.lookup.currentPageLayer = nil
            self.lookup.activeSelection = nil
            self.lookup.hoverLookupTarget = nil
            Task { @MainActor [weak self] in
                await self?.lookup.loadPageLayer(pageIndex: targetPage)
            }
            if hadStrokes {
                self.lookup.showSelectionBanner("字号已调整（已有批注位置请核对）")
            }
        }
        reading.onClearLookupTransientOnLoad = { [weak self] in
            self?.lookup.currentPageLayer = nil
            self?.lookup.activeSelection = nil
            self?.lookup.hoverLookupTarget = nil
            self?.lookup.translationResult = nil
            self?.lookup.translationErrorMessage = nil
        }
        reading.onCheckHasStrokes = { [weak self] in
            !(self?.writing.strokeEditor.strokes.isEmpty ?? true)
        }
        reading.onShowBanner = { [weak self] msg in
            self?.lookup.showSelectionBanner(msg)
        }
        reading.onPersistPreferences = { [weak self] in
            self?.persistPreferences()
        }

        writing.activePageIndexProvider = { [weak self] in self?.reading.activePageIndex ?? 0 }
        writing.highlightsSnapshotProvider = { [weak self] in self?.lookup.savedHighlights ?? [] }
        writing.speakActiveHoverIfAvailable = { [weak self] in
            guard let self, let hover = self.lookup.hoverLookupTarget else { return false }
            self.lookup.speakSelectionText(hover.spokenText, languageCode: hover.sourceLanguage)
            self.lookup.lastSpokenHoverText = hover.spokenText
            return true
        }
        writing.onShowBanner = { [weak self] msg in
            self?.lookup.showSelectionBanner(msg)
        }

        lookup.documentContextProvider = { [weak self] in
            guard let self else {
                return LookupSession.DocumentContextSnapshot(
                    pdfURL: nil, cachedPDF: nil, fingerprint: "", title: "", mediaFormat: .pdf, pageCount: 1, activePageIndex: 0
                )
            }
            return LookupSession.DocumentContextSnapshot(
                pdfURL: self.reading.currentPDFURL,
                cachedPDF: self.reading.cachedPDFDocument,
                fingerprint: self.reading.currentDocumentFingerprint,
                title: self.reading.currentDocumentTitle,
                mediaFormat: self.reading.currentMediaFormat,
                pageCount: self.reading.currentDocumentPageCount,
                activePageIndex: self.reading.activePageIndex
            )
        }
        lookup.onSetActivePageIndex = { [weak self] pageIdx in
            self?.reading.activePageIndex = pageIdx
        }
        lookup.onSelectEPUBChapter = { [weak self] chIdx in
            self?.reading.updateEPUBChapterLayer(chapterIndex: chIdx)
        }
        lookup.onRequestAnnotationSave = { [weak self] in
            self?.writing.scheduleAnnotationSave()
        }
        lookup.onRequestCanvasRevisionBump = { [weak self] in
            self?.writing.canvasRevisionToken += 1
        }
        lookup.onRequestPersistPreferences = { [weak self] in
            self?.persistPreferences()
        }
        lookup.onRequestOpenSearchSheet = { [weak self] in
            self?.isSearchSheetOpen = true
        }
        lookup.onRequestOpenShareSheet = { [weak self] items in
            self?.shareSheetItems = items
            self?.isShareSheetOpen = true
        }
        lookup.onNavigateToCitation = { [weak self] fp, page in
            self?.navigateToSourceCitation(documentFingerprint: fp, pageIndex: page)
        }

        memory.memoryManager.knowledgeRelationsProvider = { [weak self] in
            self?.knowledgeManager.relations ?? []
        }
    }

    public func shutdownForTeardown() async {
        reading.cancelPendingTasks()
        writing.cancelPendingTasks()
        lookup.cancelPendingTasks()
        memory.cancelPendingTasks()
        bootstrapTask?.cancel()
        bootstrapTask = nil
        taskBag.cancelAll()
        await memory.flushPendingPersistence()
        await databaseStore.close()
    }

    public func bootstrapPersistentState() async {
        lookup.startDictionaryPrewarmIfNeeded()
        guard !Task.isCancelled else { return }
        await lookup.translationEngine.loadPersistedDictionary()
        guard !Task.isCancelled else { return }
        let assets = await databaseStore.listAssets()
        guard !Task.isCancelled else { return }
        reading.libraryAssets = assets
        let nodes = await databaseStore.loadKnowledgeNodes()
        guard !Task.isCancelled else { return }
        let relations = await databaseStore.loadKnowledgeRelations()
        guard !Task.isCancelled else { return }
        knowledgeManager.replaceAll(nodes: nodes, relations: relations)
        await memory.bootstrapPersistentRecords(from: databaseStore)
        writing.syncArcControllerUndoFlags()
    }

    private func loadAnnotationsAndCorrections(forDocumentID docID: String) async {
        let loadedStrokes = await databaseStore.loadStrokes(forDocumentID: docID)
        let loadedHighlights = await databaseStore.loadHighlights(forDocumentID: docID)
        let loadedCorrections = await databaseStore.loadOCRCorrections(forDocumentID: docID)

        guard docID == reading.currentDocumentFingerprint else { return }
        if writing.strokeEditor.strokes.isEmpty {
            writing.strokeEditor.replaceAllStrokes(loadedStrokes)
        } else if !loadedStrokes.isEmpty {
            let existingIDs = Set(writing.strokeEditor.strokes.map(\.id))
            let missing = loadedStrokes.filter { !existingIDs.contains($0.id) }
            if !missing.isEmpty {
                writing.strokeEditor.replaceAllStrokes(missing + writing.strokeEditor.strokes)
            }
        }
        lookup.savedHighlights = loadedHighlights
        lookup.ocrCorrectionsByPage = loadedCorrections
        diagnostics.updateStrokeStats(strokes: writing.strokeEditor.strokes.count, samples: writing.strokeEditor.totalSampleCount)
        writing.syncArcControllerUndoFlags()
        writing.canvasRevisionToken += 1
    }

    /// 阅读态流畅停留未查词闭环（传导 ③）：
    /// 离开已停留 `>= 6s` 的页面时，比对当前页词元与已查词集合，为页内出现且未查词的到期词记入 0.15 保守隐式巩固。
    @discardableResult
    public func handleCompletedFluentPageDwell(
        pageIndex: Int,
        dwellSeconds: TimeInterval,
        now: Date = Date()
    ) -> [ImplicitReviewLedgerEntry] {
        guard dwellSeconds >= 6.0,
              let layer = lookup.currentPageLayer,
              layer.pageIndex == pageIndex else {
            return []
        }
        let tokens = Set(
            layer.normalizedText.lowercased()
                .split(whereSeparator: { !($0.isLetter || $0 == "-" || $0 == "'") })
                .map(String.init)
                .filter { $0.count >= 2 }
        )
        guard !tokens.isEmpty else { return [] }
        let lookedUp = lookup.lookedUpWordsOnCurrentPage
        let cardEntries = memory.memoryManager.recordFluentReadingExposure(
            documentFingerprint: reading.currentDocumentFingerprint,
            pageIndex: pageIndex,
            visibleTokens: tokens,
            lookedUpWords: lookedUp,
            dwellSeconds: dwellSeconds,
            now: now
        )
        let vocabEntries = memory.recordFluentVocabReadingExposure(
            allEntries: lookup.translationEngine.savedEntries,
            visibleTokens: tokens,
            lookedUpWords: lookedUp,
            dwellSeconds: dwellSeconds,
            now: now
        )
        return cardEntries + vocabEntries
    }

    public func returnHome() {
        reading.flushCurrentPageFluentDwellIfNeeded()
        writing.arcController.close()
        lookup.clearTransientOverlaysOnHomeReturn()
        isEdgeDrawerOpen = false
        isCapsuleExpanded = false
        writing.isInkDrawerOpen = false
        isTOCWindowOpen = false
        isEPUBTypographyOpen = false
        isReaderActive = false
    }

    /// 切入 `ArchivalReaderView` 后清理非阅读态装饰缩略图与背景内存缓存，确保非阅读态占用归零。
    public func purgeNonReadingVisualCaches() {
        BookCoverService.shared.purgeInMemoryCache()
        diagnostics.markNonReadingCachesPurged()
    }

    public func navigateToSourceCitation(documentFingerprint: String?, pageIndex: Int?) {
        if let fp = documentFingerprint, !fp.isEmpty {
            if fp == reading.currentDocumentFingerprint {
                if let p = pageIndex { reading.jumpToPage(p) }
                isReaderActive = true
                return
            }
            if let asset = reading.libraryAssets.first(where: { $0.assetID == fp }) {
                reading.openLibraryAsset(asset, activateReader: true, overrideRestorePage: pageIndex)
                return
            }
        }
        isReaderActive = true
    }

    // MARK: - 导出、默认目录与全库安全备份

    public func persistPreferences() {
        guard shouldPersistDefaults else { return }
        AppPreferencesStore.savePreferences(currentBackupPreferences())
    }

    public func currentBackupPreferences() -> StoredBackupPreferences {
        StoredBackupPreferences(
            engineKindRaw: lookup.engineKind.rawValue,
            openAIConfig: lookup.openAIConfig,
            targetLanguage: lookup.targetLanguage,
            sourceLanguageOverride: lookup.sourceLanguageOverride,
            ocrLanguages: lookup.ocrLanguages,
            gesturePreferences: writing.gesturePreferences,
            backdropPresetRaw: reading.backdropPreset.rawValue,
            customBackdropFileName: reading.customBackdropFileName,
            backdropFrostDensity: reading.backdropFrostDensity,
            rainIntensity: reading.rainIntensity,
            palettePresetRaw: reading.palettePreset.rawValue,
            carvedMotifRaw: reading.carvedMotif.rawValue,
            readerBackdropPresetRaw: reading.readerBackdropPreset.rawValue,
            readerCustomBackdropFileName: reading.readerCustomBackdropFileName,
            readerBackdropFrostDensity: reading.readerBackdropFrostDensity,
            readerPalettePresetRaw: reading.readerPalettePreset.rawValue,
            activeDictionaryPackRaw: lookup.activeDictionaryPack.rawValue
        )
    }

    public func applyRestoredPreferences(_ prefs: StoredBackupPreferences) {
        lookup.engineKind = TranslationEngineKind(rawValue: prefs.engineKindRaw) ?? .systemAppleTranslation
        lookup.activeDictionaryPack = DictionaryPackKind(rawValue: prefs.activeDictionaryPackRaw) ?? .general
        lookup.openAIConfig = prefs.openAIConfig
        lookup.targetLanguage = prefs.targetLanguage
        lookup.sourceLanguageOverride = prefs.sourceLanguageOverride
        lookup.ocrLanguages = prefs.ocrLanguages
        writing.gesturePreferences = prefs.gesturePreferences
        reading.backdropPreset = BackdropPreset(rawValue: prefs.backdropPresetRaw) ?? .deepNordicGlass
        reading.palettePreset = YuewenPalettePreset(rawValue: prefs.palettePresetRaw) ?? .emeraldApricot
        reading.carvedMotif = CarvedMotifKind(rawValue: prefs.carvedMotifRaw) ?? .sunflower
        reading.customBackdropFileName = prefs.customBackdropFileName
        reading.backdropFrostDensity = prefs.backdropFrostDensity
        reading.rainIntensity = prefs.rainIntensity
        reading.readerBackdropPreset = BackdropPreset(rawValue: prefs.readerBackdropPresetRaw) ?? reading.backdropPreset
        reading.readerPalettePreset = YuewenPalettePreset(rawValue: prefs.readerPalettePresetRaw) ?? reading.palettePreset
        reading.readerCustomBackdropFileName = prefs.readerCustomBackdropFileName
        reading.readerBackdropFrostDensity = prefs.readerBackdropFrostDensity
        reading.syncActiveThemePalette()
        persistPreferences()
    }

    public func setDefaultExportFolder(_ folderURL: URL) {
        do {
            try AppPreferencesStore.saveDefaultExportFolder(folderURL)
            defaultExportFolderName = folderURL.lastPathComponent
            backupStatusMessage = "已设定默认导出目标目录：「\(folderURL.lastPathComponent)」"
        } catch {
            reading.importErrorMessage = "无法保存默认导出文件夹权限：\(error.localizedDescription)"
        }
    }

    public func clearDefaultExportFolder() {
        AppPreferencesStore.clearDefaultExportFolder()
        defaultExportFolderName = nil
    }

    public func exportMergedAnnotatedPDF() -> URL? {
        guard let srcURL = reading.currentPDFURL else { return nil }
        do {
            let destFolder = AppPreferencesStore.resolveDefaultExportFolder()
            let outURL = try DocumentExportService.exportMergedAnnotatedPDF(
                sourceURL: srcURL,
                displayName: reading.currentDocumentTitle,
                strokes: writing.strokeEditor.strokes,
                highlights: lookup.savedHighlights,
                destinationFolderURL: destFolder
            )
            lastExportedURL = outURL
            backupStatusMessage = "已非破坏式导出带批注 PDF：\(outURL.lastPathComponent)"
            return outURL
        } catch {
            reading.importErrorMessage = error.localizedDescription
            return nil
        }
    }

    public func exportStandaloneAnnotationsJSON() -> URL? {
        do {
            let destFolder = AppPreferencesStore.resolveDefaultExportFolder()
            let outURL = try DocumentExportService.exportStandaloneAnnotationsJSON(
                documentFingerprint: reading.currentDocumentFingerprint,
                displayName: reading.currentDocumentTitle,
                strokes: writing.strokeEditor.strokes,
                highlights: lookup.savedHighlights,
                ocrCorrections: Array(lookup.ocrCorrectionsByPage.values),
                destinationFolderURL: destFolder
            )
            lastExportedURL = outURL
            backupStatusMessage = "已导出独立批注 JSON：\(outURL.lastPathComponent)"
            return outURL
        } catch {
            reading.importErrorMessage = error.localizedDescription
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
            reading.importErrorMessage = error.localizedDescription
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
            await lookup.translationEngine.loadPersistedDictionary()
            reading.libraryAssets = await databaseStore.listAssets()
            await loadAnnotationsAndCorrections(forDocumentID: reading.currentDocumentFingerprint)
            let restoredNodes = await databaseStore.loadKnowledgeNodes()
            let restoredRelations = await databaseStore.loadKnowledgeRelations()
            knowledgeManager.replaceAll(nodes: restoredNodes, relations: restoredRelations)
            await memory.bootstrapPersistentRecords(from: databaseStore)
            restoreReportNeedingCredentialAlert = report
            backupStatusMessage = "备份恢复成功：资料 \(report.restoredAssetCount) 份，笔迹 \(report.restoredStrokeCount) 条，高亮 \(report.restoredHighlightCount) 条，词典 \(report.restoredDictionaryCount) 条。"
        } catch {
            reading.importErrorMessage = error.localizedDescription
        }
    }
}

// MARK: - 兼容转发接口（保持现有子视图与全量测试套件 100% 兼容，内部零状态冗余）

public extension PrototypeWorkspaceModel {
    var openTabs: [OpenDocumentTab] { get { reading.openTabs } set { reading.openTabs = newValue } }
    var activeTabID: String? { get { reading.activeTabID } set { reading.activeTabID = newValue } }
    var libraryAssets: [LibraryAssetRecord] { get { reading.libraryAssets } set { reading.libraryAssets = newValue } }

    var backdropPreset: BackdropPreset { get { reading.backdropPreset } set { reading.backdropPreset = newValue } }
    var palettePreset: YuewenPalettePreset { get { reading.palettePreset } set { reading.palettePreset = newValue } }
    var carvedMotif: CarvedMotifKind { get { reading.carvedMotif } set { reading.carvedMotif = newValue } }
    var customBackdropFileName: String? { get { reading.customBackdropFileName } set { reading.customBackdropFileName = newValue } }
    var backdropFrostDensity: Double { get { reading.backdropFrostDensity } set { reading.backdropFrostDensity = newValue } }
    var rainIntensity: Double { get { reading.rainIntensity } set { reading.rainIntensity = newValue } }
    var customBackdropVersionToken: Int { get { reading.customBackdropVersionToken } set { reading.customBackdropVersionToken = newValue } }

    var readerBackdropPreset: BackdropPreset { get { reading.readerBackdropPreset } set { reading.readerBackdropPreset = newValue } }
    var readerPalettePreset: YuewenPalettePreset { get { reading.readerPalettePreset } set { reading.readerPalettePreset = newValue } }
    var readerCustomBackdropFileName: String? { get { reading.readerCustomBackdropFileName } set { reading.readerCustomBackdropFileName = newValue } }
    var readerBackdropFrostDensity: Double { get { reading.readerBackdropFrostDensity } set { reading.readerBackdropFrostDensity = newValue } }
    var readerCustomBackdropVersionToken: Int { get { reading.readerCustomBackdropVersionToken } set { reading.readerCustomBackdropVersionToken = newValue } }

    var activeBackdropPreset: BackdropPreset { reading.activeBackdropPreset(isReaderActive: isReaderActive) }
    var activePalettePreset: YuewenPalettePreset { reading.activePalettePreset(isReaderActive: isReaderActive) }
    var activeCustomBackdropImageURL: URL? { reading.activeCustomBackdropImageURL(isReaderActive: isReaderActive) }
    var activeCustomBackdropVersionToken: Int { reading.activeCustomBackdropVersionToken(isReaderActive: isReaderActive) }
    var activeBackdropFrostDensity: Double { reading.activeBackdropFrostDensity(isReaderActive: isReaderActive) }
    var customBackdropImageURL: URL? { reading.customBackdropImageURL }

    var isInkDrawerOpen: Bool { get { writing.isInkDrawerOpen } set { writing.isInkDrawerOpen = newValue } }
    var isDetailTranslationWindowOpen: Bool { get { lookup.isDetailTranslationWindowOpen } set { lookup.isDetailTranslationWindowOpen = newValue } }
    var isSelectionEditSheetOpen: Bool { get { lookup.isSelectionEditSheetOpen } set { lookup.isSelectionEditSheetOpen = newValue } }
    var selectionEditTranslationDraft: String { get { lookup.selectionEditTranslationDraft } set { lookup.selectionEditTranslationDraft = newValue } }
    var selectionEditNoteDraft: String { get { lookup.selectionEditNoteDraft } set { lookup.selectionEditNoteDraft = newValue } }
    var selectionActionBanner: String? { get { lookup.selectionActionBanner } set { lookup.selectionActionBanner = newValue } }

    var currentPDFURL: URL? { get { reading.currentPDFURL } set { reading.currentPDFURL = newValue } }
    var currentSourceEPUBURL: URL? { get { reading.currentSourceEPUBURL } set { reading.currentSourceEPUBURL = newValue } }
    var currentMediaFormat: DocumentMediaFormat { get { reading.currentMediaFormat } set { reading.currentMediaFormat = newValue } }
    var currentEPUBBook: EPUBBookContent? { get { reading.currentEPUBBook } set { reading.currentEPUBBook = newValue } }
    var epubChapterStartPages: [Int] { get { reading.epubChapterStartPages } set { reading.epubChapterStartPages = newValue } }
    var currentDocumentTitle: String { get { reading.currentDocumentTitle } set { reading.currentDocumentTitle = newValue } }
    var currentDocumentFingerprint: String { get { reading.currentDocumentFingerprint } set { reading.currentDocumentFingerprint = newValue } }
    var currentDocumentPageCount: Int { get { reading.currentDocumentPageCount } set { reading.currentDocumentPageCount = newValue } }
    var currentBookmarks: Set<Int> { get { reading.currentBookmarks } set { reading.currentBookmarks = newValue } }
    var pdfOutlineItems: [PDFOutlineNode] { get { reading.pdfOutlineItems } set { reading.pdfOutlineItems = newValue } }
    var restorePageIndex: Int? { get { reading.restorePageIndex } set { reading.restorePageIndex = newValue } }
    var restoreZoomScale: Double? { get { reading.restoreZoomScale } set { reading.restoreZoomScale = newValue } }
    var jumpToPageToken: Int { get { reading.jumpToPageToken } set { reading.jumpToPageToken = newValue } }
    var requestedPageIndex: Int { get { reading.requestedPageIndex } set { reading.requestedPageIndex = newValue } }
    var zoomRequestToken: Int { get { reading.zoomRequestToken } set { reading.zoomRequestToken = newValue } }
    var requestedZoomScale: CGFloat? { get { reading.requestedZoomScale } set { reading.requestedZoomScale = newValue } }
    var importErrorMessage: String? { get { reading.importErrorMessage } set { reading.importErrorMessage = newValue } }
    var isLoadingDocument: Bool { get { reading.isLoadingDocument } set { reading.isLoadingDocument = newValue } }
    var loadingStageDescription: String? { get { reading.loadingStageDescription } set { reading.loadingStageDescription = newValue } }
    var loadingProgress: Double? { get { reading.loadingProgress } set { reading.loadingProgress = newValue } }
    var ribbonPrimaryPageIndex: Int? { get { reading.ribbonPrimaryPageIndex } set { reading.ribbonPrimaryPageIndex = newValue } }
    var ribbonPeekPageIndex: Int? { get { reading.ribbonPeekPageIndex } set { reading.ribbonPeekPageIndex = newValue } }
    var readingPaperWarmth: ReadingPaperWarmth { get { reading.readingPaperWarmth } set { reading.readingPaperWarmth = newValue } }
    var activePageIndex: Int { get { reading.activePageIndex } set { reading.activePageIndex = newValue } }
    var currentZoomScale: CGFloat { get { reading.currentZoomScale } set { reading.currentZoomScale = newValue } }
    var epubFontSize: CGFloat { get { reading.epubFontSize } set { reading.epubFontSize = newValue } }
    var epubUseSerifFont: Bool { get { reading.epubUseSerifFont } set { reading.epubUseSerifFont = newValue } }
    var currentOutlineSectionRange: (title: String, startPage: Int, endPage: Int)? { reading.currentOutlineSectionRange }
    var remainingPagesInCurrentChapter: Int { reading.remainingPagesInCurrentChapter }
    var estimatedMinutesRemainingInCurrentChapter: Int { reading.estimatedMinutesRemainingInCurrentChapter }

    var currentPageLayer: PageTextLayer? { get { lookup.currentPageLayer } set { lookup.currentPageLayer = newValue } }
    var activeSelection: PrototypeTextSelection? { get { lookup.activeSelection } set { lookup.activeSelection = newValue } }
    var selectionGranularity: SelectionGranularity { get { lookup.selectionGranularity } set { lookup.selectionGranularity = newValue } }
    var savedHighlights: [TextHighlightAnnotation] { get { lookup.savedHighlights } set { lookup.savedHighlights = newValue } }
    var ocrCorrectionsByPage: [Int: OCRPageCorrection] { get { lookup.ocrCorrectionsByPage } set { lookup.ocrCorrectionsByPage = newValue } }
    var hoverLookupTarget: HoverLookupResult? { get { lookup.hoverLookupTarget } set { lookup.hoverLookupTarget = newValue } }
    var lastSpokenHoverText: String? { get { lookup.lastSpokenHoverText } set { lookup.lastSpokenHoverText = newValue } }
    var engineKind: TranslationEngineKind { get { lookup.engineKind } set { lookup.engineKind = newValue } }
    var activeDictionaryPack: DictionaryPackKind { get { lookup.activeDictionaryPack } set { lookup.activeDictionaryPack = newValue } }
    var dictionaryRevisionToken: Int { get { lookup.dictionaryRevisionToken } set { lookup.dictionaryRevisionToken = newValue } }
    var openAIConfig: OpenAIAPIConfiguration { get { lookup.openAIConfig } set { lookup.openAIConfig = newValue } }
    var targetLanguage: String { get { lookup.targetLanguage } set { lookup.targetLanguage = newValue } }
    var sourceLanguageOverride: String { get { lookup.sourceLanguageOverride } set { lookup.sourceLanguageOverride = newValue } }
    var ocrLanguages: [String] { get { lookup.ocrLanguages } set { lookup.ocrLanguages = newValue } }
    var translationResult: ContextTranslationResult? { get { lookup.translationResult } set { lookup.translationResult = newValue } }
    var translationErrorMessage: String? { get { lookup.translationErrorMessage } set { lookup.translationErrorMessage = newValue } }
    var isTranslating: Bool { get { lookup.isTranslating } set { lookup.isTranslating = newValue } }
    var isFloatingTranslatorOpen: Bool { get { lookup.isFloatingTranslatorOpen } set { lookup.isFloatingTranslatorOpen = newValue } }
    var searchResults: [GlobalSearchHit] { get { lookup.searchResults } set { lookup.searchResults = newValue } }
    var textExtractor: DocumentTextExtractor { lookup.textExtractor }
    var selectionEngine: RangeSelectionEngine { lookup.selectionEngine }
    var translationEngine: ContextTranslationEngine { get { lookup.translationEngine } set { lookup.translationEngine = newValue } }
    var viewportTranslator: ViewportContextTranslator { lookup.viewportTranslator }
    var dictionaryService: DictionaryDatabaseService { lookup.dictionaryService }
    #if canImport(Translation)
    var systemTranslationBridge: SystemTranslationBridge { lookup.systemTranslationBridge }
    #endif

    var activePenSubBrush: WorkspaceTool { get { writing.activePenSubBrush } set { writing.activePenSubBrush = newValue } }
    var workspaceTool: WorkspaceTool { get { writing.workspaceTool } set { writing.workspaceTool = newValue } }
    var previousNonEraserOrOtherTool: WorkspaceTool { get { writing.previousNonEraserOrOtherTool } set { writing.previousNonEraserOrOtherTool = newValue } }
    var allowFingerWriting: Bool { get { writing.allowFingerWriting } set { writing.allowFingerWriting = newValue } }
    var geometryAssistEnabled: Bool { get { writing.geometryAssistEnabled } set { writing.geometryAssistEnabled = newValue } }
    var brushHexColor: String { get { writing.brushHexColor } set { writing.brushHexColor = newValue } }
    var baseStrokeWidth: CGFloat { get { writing.baseStrokeWidth } set { writing.baseStrokeWidth = newValue } }
    var eraserMode: EraserMode { get { writing.eraserMode } set { writing.eraserMode = newValue } }
    var eraserScreenRadius: CGFloat { get { writing.eraserScreenRadius } set { writing.eraserScreenRadius = newValue } }
    var gesturePreferences: PencilGesturePreferences { get { writing.gesturePreferences } set { writing.gesturePreferences = newValue } }
    var canvasRevisionToken: Int { get { writing.canvasRevisionToken } set { writing.canvasRevisionToken = newValue } }
    var rulerState: PhysicalRulerState { get { writing.rulerState } set { writing.rulerState = newValue } }
    var effectiveToolMode: WritingToolMode { writing.effectiveToolMode }
    var effectiveInputPolicy: TouchInputPolicy { writing.effectiveInputPolicy }
    var strokeEditor: StrokeEditor { writing.strokeEditor }
    var arcController: ArcPaletteController { writing.arcController }

    var vocabFSRSStates: [UUID: FSRSCardState] { memory.vocabFSRSStates }
    var vocabReviewedTodayCount: Int { memory.vocabReviewedTodayCount }

    func syncActiveThemePalette() { reading.syncActiveThemePalette() }
    func backdropPreset(for scope: AppearanceCustomizationScope) -> BackdropPreset { reading.backdropPreset(for: scope) }
    func palettePreset(for scope: AppearanceCustomizationScope) -> YuewenPalettePreset { reading.palettePreset(for: scope) }
    func frostDensity(for scope: AppearanceCustomizationScope) -> Double { reading.frostDensity(for: scope) }
    func customBackdropFileName(for scope: AppearanceCustomizationScope) -> String? { reading.customBackdropFileName(for: scope) }
    func customBackdropImageURL(for scope: AppearanceCustomizationScope) -> URL? { reading.customBackdropImageURL(for: scope) }
    func setBackdropPreset(_ preset: BackdropPreset) { reading.setBackdropPreset(preset) }
    func setBackdropPreset(_ preset: BackdropPreset, scope: AppearanceCustomizationScope) { reading.setBackdropPreset(preset, scope: scope) }
    func setPalettePreset(_ preset: YuewenPalettePreset) { reading.setPalettePreset(preset) }
    func setPalettePreset(_ preset: YuewenPalettePreset, scope: AppearanceCustomizationScope) { reading.setPalettePreset(preset, scope: scope) }
    func setFrostDensity(_ density: Double, scope: AppearanceCustomizationScope) { reading.setFrostDensity(density, scope: scope) }
    func setCarvedMotif(_ motif: CarvedMotifKind) { reading.setCarvedMotif(motif) }
    func setCustomBackdropImage(data: Data, scope: AppearanceCustomizationScope = .home) { reading.setCustomBackdropImage(data: data, scope: scope) }
    func clearCustomBackdropImage(scope: AppearanceCustomizationScope = .home) { reading.clearCustomBackdropImage(scope: scope) }

    func loadFixturePDF(named name: String, title: String, activateReader: Bool = false) {
        reading.loadFixturePDF(named: name, title: title, activateReader: activateReader)
    }
    func loadBuiltInMultiPageSamplePDF(activateReader: Bool = true) {
        reading.loadBuiltInMultiPageSamplePDF(activateReader: activateReader)
    }
    func loadBuiltInDemoEPUB(activateReader: Bool = true) {
        reading.loadBuiltInDemoEPUB(activateReader: activateReader)
    }
    func importExternalPDF(from externalURL: URL, folderName: String = "默认资料夹") {
        reading.importExternalPDF(from: externalURL, folderName: folderName)
    }
    func importExternalDocument(from externalURL: URL, folderName: String = "默认资料夹") {
        reading.importExternalDocument(from: externalURL, folderName: folderName)
    }
    func importExternalDocumentAsync(from externalURL: URL, folderName: String = "默认资料夹") async {
        await reading.importExternalDocumentAsync(from: externalURL, folderName: folderName)
    }
    func openLibraryAsset(_ asset: LibraryAssetRecord, activateReader: Bool = true, overrideRestorePage: Int? = nil) {
        reading.openLibraryAsset(asset, activateReader: activateReader, overrideRestorePage: overrideRestorePage)
    }
    func openLocalEPUB(at url: URL, title: String, precomputedFingerprint: String? = nil, restoreChapter: Int = 0, restoreZoom: Double? = nil, bookmarks: Set<Int> = []) {
        reading.openLocalEPUB(at: url, title: title, precomputedFingerprint: precomputedFingerprint, restoreChapter: restoreChapter, restoreZoom: restoreZoom, bookmarks: bookmarks)
    }
    func openLocalEPUBAsync(url: URL, title: String, assetID: String? = nil, restorePage: Int = 0, restoreZoom: Double? = nil, bookmarks: Set<Int> = []) async {
        await reading.openLocalEPUBAsync(url: url, title: title, assetID: assetID, restorePage: restorePage, restoreZoom: restoreZoom, bookmarks: bookmarks)
    }
    func openLocalEPUBAsync(at url: URL, title: String, precomputedFingerprint: String? = nil, restoreChapter: Int = 0, restoreZoom: Double? = nil, bookmarks: Set<Int> = []) async {
        await reading.openLocalEPUBAsync(at: url, title: title, precomputedFingerprint: precomputedFingerprint, restoreChapter: restoreChapter, restoreZoom: restoreZoom, bookmarks: bookmarks)
    }
    func updateEPUBChapterLayer(chapterIndex: Int) { reading.updateEPUBChapterLayer(chapterIndex: chapterIndex) }
    func updateEPUBTypography(fontSize: CGFloat? = nil, useSerif: Bool? = nil) { reading.updateEPUBTypography(fontSize: fontSize, useSerif: useSerif) }
    func updateEPUBTypographyAsync(fontSize: CGFloat? = nil, useSerif: Bool? = nil) { reading.updateEPUBTypographyAsync(fontSize: fontSize, useSerif: useSerif) }
    func openLocalPDF(at url: URL, title: String, precomputedFingerprint: String? = nil, restorePage: Int? = nil, restoreZoom: Double? = nil, bookmarks: Set<Int> = []) {
        reading.openLocalPDF(at: url, title: title, precomputedFingerprint: precomputedFingerprint, restorePage: restorePage, restoreZoom: restoreZoom, bookmarks: bookmarks)
    }
    func openLocalPDFAsync(url: URL, title: String, assetID: String? = nil, restorePage: Int? = nil, restoreZoom: Double? = nil, bookmarks: Set<Int> = []) async {
        await reading.openLocalPDFAsync(url: url, title: title, assetID: assetID, restorePage: restorePage, restoreZoom: restoreZoom, bookmarks: bookmarks)
    }
    func openLocalPDFAsync(at url: URL, title: String, precomputedFingerprint: String? = nil, restorePage: Int? = nil, restoreZoom: Double? = nil, bookmarks: Set<Int> = []) async {
        await reading.openLocalPDFAsync(at: url, title: title, precomputedFingerprint: precomputedFingerprint, restorePage: restorePage, restoreZoom: restoreZoom, bookmarks: bookmarks)
    }
    func switchTab(to tabID: String) { reading.switchTab(to: tabID) }
    func closeTab(id tabID: String) { reading.closeTab(id: tabID) }
    func deleteLibraryAsset(_ asset: LibraryAssetRecord) { reading.deleteLibraryAsset(asset) }
    func updateAssetFolder(_ asset: LibraryAssetRecord, folderName: String) { reading.updateAssetFolder(asset, folderName: folderName) }
    func verifyAssetIntegrity(_ asset: LibraryAssetRecord) -> Bool { reading.verifyAssetIntegrity(asset) }
    func updateReadingPosition(pageIndex: Int, zoomScale: CGFloat) { reading.updateReadingPosition(pageIndex: pageIndex, zoomScale: zoomScale) }
    func toggleCurrentPageBookmark() { reading.toggleCurrentPageBookmark() }
    func pinCurrentPageAsPrimaryRibbon() { reading.pinCurrentPageAsPrimaryRibbon() }
    func toggleRibbonPeekJump() { reading.toggleRibbonPeekJump() }
    func clearRibbonBookmarks() { reading.clearRibbonBookmarks() }
    func jumpToPage(_ pageIndex: Int) { reading.jumpToPage(pageIndex) }
    func setPDFZoomPreset(_ scale: CGFloat?) { reading.setPDFZoomPreset(scale) }

    func rerunOCRForCurrentPage() async { await lookup.rerunOCRForCurrentPage() }
    func clearOCRCorrectionForCurrentPage() { lookup.clearOCRCorrectionForCurrentPage() }
    func loadPageLayer(pageIndex: Int) async { await lookup.loadPageLayer(pageIndex: pageIndex) }
    func pageLayerIfCachedOrLoad(pageIndex: Int) async -> PageTextLayer? { await lookup.pageLayerIfCachedOrLoad(pageIndex: pageIndex) }
    func saveManualOCRCorrection(text: String, forPageIndex pageIndex: Int) { lookup.saveManualOCRCorrection(text: text, forPageIndex: pageIndex) }
    func setActiveDictionaryPack(_ pack: DictionaryPackKind) { lookup.setActiveDictionaryPack(pack) }
    func notifyDictionaryLibraryMutated() { lookup.notifyDictionaryLibraryMutated() }
    func updateVisibleViewport(clipsByPage: [Int: PDFPageRect]) { lookup.updateVisibleViewport(clipsByPage: clipsByPage) }
    func updateVisibleEPUBChapterForTranslation(chapter: EPUBChapter) { lookup.updateVisibleEPUBChapterForTranslation(chapter: chapter) }
    func updateHoverLookup(pageIndex: Int, pagePoint: PDFPagePoint) { lookup.updateHoverLookup(pageIndex: pageIndex, pagePoint: pagePoint) }
    func clearHoverLookup() { lookup.clearHoverLookup() }
    func handleTapSelection(pageIndex: Int, pagePoint: PDFPagePoint) { lookup.handleTapSelection(pageIndex: pageIndex, pagePoint: pagePoint) }
    func handleRangeSelection(pageIndex: Int, from startPoint: PDFPagePoint, to endPoint: PDFPagePoint, isFinal: Bool = true) {
        lookup.handleRangeSelection(pageIndex: pageIndex, from: startPoint, to: endPoint, isFinal: isFinal)
    }
    func adjustSelectionEdge(pageIndex: Int, isStartEdge: Bool, to point: PDFPagePoint, isFinal: Bool) {
        lookup.adjustSelectionEdge(pageIndex: pageIndex, isStartEdge: isStartEdge, to: point, isFinal: isFinal)
    }
    func updateGranularity(_ granularity: SelectionGranularity) { lookup.updateGranularity(granularity) }
    func selectWordInEPUB(word: String, contextSentence: String, chapterIndex: Int) {
        lookup.selectWordInEPUB(word: word, contextSentence: contextSentence, chapterIndex: chapterIndex)
    }
    func selectCustomTextSnippet(_ rawText: String, context: String? = nil, pageIndex: Int? = nil) {
        lookup.selectCustomTextSnippet(rawText, context: context, pageIndex: pageIndex)
    }
    func translateCurrentSelection() async { await lookup.translateCurrentSelection() }
    func copyCurrentSelectionToPasteboard() { lookup.copyCurrentSelectionToPasteboard() }
    func openDetailTranslationForSelection() { lookup.openDetailTranslationForSelection() }
    func beginEditingCurrentSelection() { lookup.beginEditingCurrentSelection() }
    func saveEditedSelectionTranslation() { lookup.saveEditedSelectionTranslation() }
    func queryCurrentSelection() { lookup.queryCurrentSelection() }
    func shareCurrentSelection() { lookup.shareCurrentSelection() }
    func speakSelectionText(_ text: String, languageCode: String? = nil) { lookup.speakSelectionText(text, languageCode: languageCode) }
    func addHighlightFromCurrentSelection() { lookup.addHighlightFromCurrentSelection() }
    func saveCurrentTranslationToDictionary(note: String? = nil) { lookup.saveCurrentTranslationToDictionary(note: note) }
    func saveHoverLookupToDictionary(_ hover: HoverLookupResult, note: String? = nil) { lookup.saveHoverLookupToDictionary(hover, note: note) }
    func dismissActiveTranslation() { lookup.dismissActiveTranslation() }
    func performGlobalSearch(_ query: String) async { await lookup.performGlobalSearch(query) }
    func openSearchHit(_ hit: GlobalSearchHit) { lookup.openSearchHit(hit) }

    func commitCrossPageStrokeGroup(_ strokes: [StrokeRecord]) { writing.commitCrossPageStrokeGroup(strokes) }
    func onCanvasStrokeMutated() { writing.onCanvasStrokeMutated() }
    func undoStroke() { writing.undoStroke() }
    func redoStroke() { writing.redoStroke() }
    func clearCurrentPageStrokes() { writing.clearCurrentPageStrokes() }
    func clearAllStrokes() { writing.clearAllStrokes() }
    func toggleRuler(in viewportSize: CGSize? = nil) { writing.toggleRuler(in: viewportSize) }
    func cycleInkColor() { writing.cycleInkColor() }
    func handleArcSlotSelection(_ slot: ArcPaletteSlotKind) { writing.handleArcSlotSelection(slot) }
    func handleOuterArcSlotSelection(_ slot: ArcPaletteOuterSlotKind) { writing.handleOuterArcSlotSelection(slot) }
    func executePencilShortcut(_ action: PencilShortcutAction, at location: CGPoint?, containerBounds: CGRect) {
        writing.executePencilShortcut(action, at: location, containerBounds: containerBounds)
    }
    func syncArcControllerUndoFlags() { writing.syncArcControllerUndoFlags() }
    func replayPencilFixture() { writing.replayPencilFixture() }

    func fsrsState(for entryID: UUID) -> FSRSCardState { memory.fsrsState(for: entryID) }
    func dueVocabularyEntries(now: Date = Date()) -> [SavedDictionaryEntry] {
        memory.dueVocabularyEntries(from: lookup.translationEngine.savedEntries, now: now)
    }
    func previewFSRSIntervalText(for entryID: UUID, rating: MemoryReviewRating, now: Date = Date()) -> String {
        memory.previewFSRSIntervalText(for: entryID, rating: rating, now: now)
    }
    @discardableResult
    func reviewVocabularyEntry(_ entryID: UUID, rating: MemoryReviewRating, now: Date = Date()) -> FSRSScheduleOutcome {
        memory.reviewVocabularyEntry(
            entryID,
            rating: rating,
            allSavedEntries: lookup.translationEngine.savedEntries,
            now: now
        )
    }

    @discardableResult
    func reviewVocabularyEntryBinary(
        _ entryID: UUID,
        remembered: Bool,
        recallLatencyMs: Int?,
        totalInteractionMs: Int? = nil,
        hintLevelUsed: HintDisclosureLevel = .none,
        hadHandwrittenAttempt: Bool = false,
        now: Date = Date()
    ) -> (outcome: FSRSScheduleOutcome, decision: ARTSRatingMapper.MappingDecision) {
        memory.reviewVocabularyEntryBinary(
            entryID,
            remembered: remembered,
            recallLatencyMs: recallLatencyMs,
            totalInteractionMs: totalInteractionMs,
            hintLevelUsed: hintLevelUsed,
            hadHandwrittenAttempt: hadHandwrittenAttempt,
            allSavedEntries: lookup.translationEngine.savedEntries,
            now: now
        )
    }

    /// P1 阅读态一键从当前选区创建原页自由遮挡记忆卡（归一化坐标 + 兄弟卡同日分散 + SQLite 持久化）。
    @discardableResult
    func createOcclusionCardFromCurrentSelection(customLabel: String? = nil) -> FreeOcclusionMask? {
        guard let sel = lookup.activeSelection else { return nil }
        let pageIdx = sel.pageIndex
        let fp = reading.currentDocumentFingerprint
        guard !fp.isEmpty else { return nil }

        // 计算选区在 PDF 页面空间（左下角原点）的合并边界框
        let unionRect: PDFPageRect
        if let first = sel.pageBounds.first {
            var minX = first.x
            var minY = first.y
            var maxX = first.x + first.width
            var maxY = first.y + first.height
            for r in sel.pageBounds.dropFirst() {
                minX = min(minX, r.x)
                minY = min(minY, r.y)
                maxX = max(maxX, r.x + r.width)
                maxY = max(maxY, r.y + r.height)
            }
            unionRect = PDFPageRect(x: minX, y: minY, width: max(8, maxX - minX), height: max(8, maxY - minY))
        } else {
            unionRect = PDFPageRect(x: 72, y: 540, width: 220, height: 32)
        }

        // 读取该页 CropBox 与旋转矩阵，将 PDF 页空间坐标精确归一化为正向视觉左上原点 [0, 1] 坐标
        let normRect: CGRect = {
            if let doc = reading.cachedPDFDocument ?? reading.currentPDFURL.flatMap({ PDFDocument(url: $0) }),
               let page = doc.page(at: pageIdx) {
                return OcclusionPDFCoordinateHelper.normalizedTopLeftRect(fromPageRect: unionRect.cgRect, on: page)
            }
            let pageW: Double = 612.0
            let pageH: Double = 792.0
            let nx = max(0.0, min(0.95, Double(unionRect.x) / pageW))
            let pdfTop = Double(unionRect.y) + Double(unionRect.height)
            let ny = max(0.0, min(0.95, 1.0 - (pdfTop / pageH)))
            let nw = max(0.04, min(1.0 - nx, Double(unionRect.width) / pageW))
            let nh = max(0.025, min(1.0 - ny, Double(unionRect.height) / pageH))
            return CGRect(x: nx, y: ny, width: nw, height: nh)
        }()
        let normX = Double(normRect.minX)
        let normY = Double(normRect.minY)
        let normW = Double(normRect.width)
        let normH = Double(normRect.height)

        let cleanText = sel.selectedNormalizedText.trimmingCharacters(in: .whitespacesAndNewlines)
        let titleLabel = (customLabel?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
            ?? "\(reading.currentDocumentTitle) · P\(pageIdx + 1) 遮挡"

        let mask = memory.memoryManager.createOcclusionMask(
            documentFingerprint: fp,
            pageIndex: pageIdx,
            normalizedRect: (x: normX, y: normY, width: normW, height: normH),
            label: titleLabel,
            answerNote: cleanText,
            alsoCreateReviewCard: true
        )
        let linkedCard = mask.linkedCardID.flatMap { cid in
            memory.memoryManager.cards.first(where: { $0.id == cid })
        }
        if let linkedCard {
            memory.persistCreatedCard(linkedCard, occlusion: mask)
        } else {
            let store = databaseStore
            Task { await store.upsertOcclusion(mask) }
        }
        lookup.dismissActiveTranslation()
        lookup.showSelectionBanner("已创建原页遮挡卡（可在「记忆空间」复习揭幕）")
        return mask
    }

    /// 用户通过工具盘 / 工具栏「遮盖制卡」自由框选 PDF 任意区域后快捷制卡并落盘 SQLite 卡库。
    @discardableResult
    func createCustomRegionOcclusionCard(
        pageIndex: Int,
        normalizedRect: (x: Double, y: Double, width: Double, height: Double),
        title: String,
        promptHint: String,
        answerNote: String,
        materialKind: MemoryMaterialKind = .visualOcclusion,
        deckID: String = "default"
    ) -> FreeOcclusionMask? {
        let fp = reading.currentDocumentFingerprint
        guard !fp.isEmpty else { return nil }
        let clampedX = max(0.0, min(0.96, normalizedRect.x))
        let clampedY = max(0.0, min(0.96, normalizedRect.y))
        let clampedW = max(0.03, min(1.0 - clampedX, normalizedRect.width))
        let clampedH = max(0.02, min(1.0 - clampedY, normalizedRect.height))
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedTitle = cleanTitle.isEmpty ? "\(reading.currentDocumentTitle) · P\(pageIndex + 1) 遮盖卡" : cleanTitle
        let cleanAnswer = answerNote.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanHint = promptHint.trimmingCharacters(in: .whitespacesAndNewlines)

        let mask = memory.memoryManager.createOcclusionMask(
            documentFingerprint: fp,
            pageIndex: pageIndex,
            normalizedRect: (x: clampedX, y: clampedY, width: clampedW, height: clampedH),
            label: resolvedTitle,
            answerNote: cleanAnswer,
            alsoCreateReviewCard: true
        )
        if let cardID = mask.linkedCardID,
           var updatedCard = memory.memoryManager.cards.first(where: { $0.id == cardID }) {
            updatedCard.materialKind = materialKind
            updatedCard.deckID = deckID
            if !cleanHint.isEmpty {
                updatedCard.promptText = cleanHint
                updatedCard.hints = [cleanHint]
            }
            if !cleanAnswer.isEmpty {
                updatedCard.answerText = cleanAnswer
            }
            memory.memoryManager.updateCard(updatedCard)
            let savedCard = memory.memoryManager.cards.first(where: { $0.id == cardID }) ?? updatedCard
            memory.persistCreatedCard(savedCard, occlusion: mask)
        } else {
            let store = databaseStore
            Task { await store.upsertOcclusion(mask) }
        }
        lookup.showSelectionBanner("已保存遮盖闪卡至记忆卡库")
        return mask
    }

    /// P1 手动创建全知识记忆卡（公式推导 / 定理 / 概念定义）并立即落盘 SQLite。
    @discardableResult
    func createManualKnowledgeCard(
        title: String,
        promptText: String,
        answerText: String,
        hints: [String] = [],
        materialKind: MemoryMaterialKind = .formulaDerivation,
        linkedNodeID: UUID? = nil,
        deckID: String = "default"
    ) -> MemoryCardRecord {
        let targetDim: MemoryAbilityDimension = switch materialKind {
        case .formulaDerivation, .theorem: .independentDerivation
        case .definition, .concept: .conceptUnderstanding
        default: .activeRecall
        }
        let snapshot: KnowledgeSourceSnapshot? = reading.currentDocumentFingerprint.isEmpty
            ? nil
            : KnowledgeSourceSnapshot(
                documentFingerprint: reading.currentDocumentFingerprint,
                documentTitle: reading.currentDocumentTitle,
                pageIndex: reading.activePageIndex,
                quotedText: title
            )
        let card = memory.memoryManager.createCard(
            title: title,
            promptText: promptText,
            hints: hints,
            answerText: answerText,
            materialKind: materialKind,
            targetDimension: targetDim,
            sourceSnapshot: snapshot,
            linkedNodeID: linkedNodeID,
            deckID: deckID
        )
        memory.persistCreatedCard(card)
        return card
    }

    /// 根据文档指纹解析本地 PDF 文件 URL（供原页自由遮挡局部高清渲染使用）。
    public func resolvePDFURL(forDocumentFingerprint fingerprint: String) -> URL? {
        guard !fingerprint.isEmpty else { return nil }
        if fingerprint == reading.currentDocumentFingerprint, let cur = reading.currentPDFURL {
            return cur
        }
        if let asset = reading.libraryAssets.first(where: { $0.assetID == fingerprint }) {
            let candidate = assetsDirectory.appendingPathComponent(asset.localFileName)
            if FileManager.default.fileExists(atPath: candidate.path) {
                return candidate
            }
        }
        return nil
    }

    func exportOpenMemoryFile(format: MemoryOpenExportFormat) -> URL? {
        let vocabCards: [MemoryCardRecord] = lookup.translationEngine.savedEntries.map { entry in
            MemoryCardRecord(
                id: entry.id,
                title: entry.wordOrPhrase,
                promptText: entry.contextSentence.isEmpty ? entry.wordOrPhrase : entry.contextSentence,
                hints: entry.note.map { [$0] } ?? [],
                answerText: entry.translation,
                materialKind: .vocabulary,
                targetDimension: .activeRecall,
                fsrsState: memory.fsrsState(for: entry.id),
                deckID: entry.documentFingerprint.isEmpty ? "vocab" : entry.documentFingerprint
            )
        }
        let allCards = memory.memoryManager.cards + vocabCards
        let allLogs = memory.memoryManager.reviewLogs + memory.vocabReviewLogs
        let allImplicit = memory.memoryManager.implicitLedger + memory.vocabImplicitLedger
        guard let data = try? MemoryOpenExporter.exportData(
            cards: allCards,
            reviewLogs: allLogs,
            implicitLedger: allImplicit,
            parameters: memory.currentFSRSParameters,
            format: format
        ) else {
            return nil
        }
        let dir = FileManager.default.temporaryDirectory
        let url = dir.appendingPathComponent("yuewen_memory_export.\(format.fileExtension)")
        do {
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }
}
