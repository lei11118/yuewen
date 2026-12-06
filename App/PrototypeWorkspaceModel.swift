import AVFoundation
import Foundation
import Observation
import PDFKit
import UIKit

@MainActor
@Observable
public final class PrototypeWorkspaceModel {
    // 文档与资料库状态
    public var libraryAssets: [LibraryAssetRecord] = []
    public var currentPDFURL: URL?
    public var currentDocumentTitle: String = "内置样本：单栏英文"
    public var currentDocumentFingerprint: String = ""
    public var currentDocumentPageCount: Int = 1
    public var currentBookmarks: Set<Int> = []
    public var restorePageIndex: Int?
    public var restoreZoomScale: Double?
    public var jumpToPageToken: Int = 0
    public var requestedPageIndex: Int = 0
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

    // 书写、手势与弧形工具盘状态
    public var workspaceTool: WorkspaceTool = .neutralPen {
        didSet {
            if workspaceTool != oldValue {
                previousNonEraserOrOtherTool = oldValue
                if let slot = ArcPaletteSlotKind(rawValue: workspaceTool.rawValue) {
                    arcController.selectedSlot = slot
                }
            }
        }
    }
    public var previousNonEraserOrOtherTool: WorkspaceTool = .neutralPen
    public var allowFingerWriting: Bool = false
    public var brushHexColor: String = "#1E293B" {
        didSet { arcController.currentInkHex = brushHexColor }
    }
    public var baseStrokeWidth: CGFloat = 2.4
    public var gesturePreferences: PencilGesturePreferences = PencilGesturePreferences()
    public var canvasRevisionToken: Int = 0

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
    public let databaseStore: UserDatabaseStore
    public let assetsDirectory: URL
    public var translationEngine: ContextTranslationEngine

    private var cachedPDFDocument: PDFDocument?
    private let speechSynthesizer = AVSpeechSynthesizer()
    private var annotationSaveTask: Task<Void, Never>?
    private var readingStateSaveTask: Task<Void, Never>?
    private var shouldPersistDefaults: Bool

    public static let availableInkColors: [(name: String, hex: String)] = [
        ("墨黑", "#1E293B"),
        ("海蓝", "#2563EB"),
        ("朱红", "#DC2626"),
        ("森绿", "#16A34A")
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
        syncArcControllerUndoFlags()
    }

    // MARK: - 资料库、导入与阅读状态持久化

    public func loadFixturePDF(named name: String, title: String) {
        let url = Bundle.main.url(forResource: name, withExtension: "pdf", subdirectory: "Fixtures")
            ?? Bundle.main.url(forResource: name, withExtension: "pdf")
        guard let url else { return }
        openLocalPDF(at: url, title: title)
    }

    public func importExternalPDF(from externalURL: URL, folderName: String = "默认资料夹") {
        do {
            let record = try LocalPDFImporter.importPDF(from: externalURL, destinationDirectory: assetsDirectory)
            let asset = LocalPDFImporter.makeLibraryAsset(from: record, folderName: folderName)
            Task { @MainActor [weak self] in
                guard let self else { return }
                await self.databaseStore.upsertAsset(asset)
                self.libraryAssets = await self.databaseStore.listAssets()
            }
            openLocalPDF(
                at: record.localURL,
                title: "\(record.displayName) (\(record.pageCount) 页)",
                precomputedFingerprint: record.fingerprint,
                restorePage: nil,
                restoreZoom: nil,
                bookmarks: []
            )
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
        openLocalPDF(
            at: fileURL,
            title: "\(asset.displayName) (\(asset.pageCount) 页)",
            precomputedFingerprint: asset.sha256,
            restorePage: asset.lastReadPage,
            restoreZoom: asset.lastZoomScale > 0.1 ? asset.lastZoomScale : nil,
            bookmarks: Set(asset.bookmarks)
        )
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
        currentDocumentTitle = title
        currentDocumentFingerprint = fingerprint
        cachedPDFDocument = doc
        currentDocumentPageCount = max(1, doc?.pageCount ?? 1)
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

        Task { @MainActor [weak self] in
            guard let self else { return }
            await self.loadAnnotationsAndCorrections(forDocumentID: fingerprint)
            await self.loadPageLayer(pageIndex: self.activePageIndex)
        }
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
            Task { @MainActor [weak self] in
                await self?.loadPageLayer(pageIndex: clampedPage)
            }
        }
        currentZoomScale = zoomScale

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
        requestedPageIndex = clamped
        jumpToPageToken += 1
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
                return
            }
            activeSelection = selection
            canvasRevisionToken += 1
            await translateCurrentSelection()
        }
    }

    public func handleRangeSelection(pageIndex: Int, from startPoint: PDFPagePoint, to endPoint: PDFPagePoint) {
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
            await translateCurrentSelection()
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
            translationErrorMessage = error.localizedDescription
        }
    }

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
        case .neutralPen:
            workspaceTool = .neutralPen
            arcController.close()
        case .highlighter:
            workspaceTool = .highlighter
            arcController.close()
        case .eraser:
            workspaceTool = .eraser
            arcController.close()
        case .lasso:
            workspaceTool = .lasso
            arcController.close()
        case .readSelect:
            workspaceTool = .readSelect
            arcController.close()
        case .cycleInkColor:
            cycleInkColor()
        case .undo:
            undoStroke()
        case .redo:
            redoStroke()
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
        if let slot = ArcPaletteSlotKind(rawValue: workspaceTool.rawValue) {
            arcController.selectedSlot = slot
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
