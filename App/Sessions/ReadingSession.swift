import Foundation
import Observation
import PDFKit
import UIKit

/// M1 独立阅读与图书馆会话状态机：管理文档导入/打开、多标签、页码/书签/丝带定位、
/// EPUB 异步排版、以及首页/文内双域独立视觉主题配置。
@MainActor
@Observable
public final class ReadingSession {
    public var openTabs: [OpenDocumentTab] = []
    public var activeTabID: String?
    public var libraryAssets: [LibraryAssetRecord] = []

    // 首页（书斋）外观设置
    public var backdropPreset: BackdropPreset = .deepNordicGlass
    public var palettePreset: YuewenPalettePreset = .emeraldApricot
    public var carvedMotif: CarvedMotifKind = .sunflower
    public var customBackdropFileName: String?
    public var backdropFrostDensity: Double = 0.72
    public var rainIntensity: Double = 0.78
    public var customBackdropVersionToken: Int = 0

    // 文内（阅读器）独立外观设置
    public var readerBackdropPreset: BackdropPreset = .deepNordicGlass
    public var readerPalettePreset: YuewenPalettePreset = .emeraldApricot
    public var readerCustomBackdropFileName: String?
    public var readerBackdropFrostDensity: Double = 0.72
    public var readerCustomBackdropVersionToken: Int = 0

    // 当前活动文档状态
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
    public var activePageIndex: Int = 0
    public var currentZoomScale: CGFloat = 1.0
    public var importErrorMessage: String?

    // 加载与丝带书签/护眼温控
    public var isLoadingDocument: Bool = false
    public var loadingStageDescription: String?
    public var loadingProgress: Double?
    public var ribbonPrimaryPageIndex: Int?
    public var ribbonPeekPageIndex: Int?
    public var readingPaperWarmth: ReadingPaperWarmth = .dayApricot
    public var isLineSpotlightEnabled: Bool = false
    public var spotlightVerticalRatio: CGFloat = 0.48
    public var estimatedSecondsPerPage: Double = 75.0
    public var epubFontSize: CGFloat = 17.5
    public var epubUseSerifFont: Bool = true

    public let databaseStore: UserDatabaseStore
    public let assetsDirectory: URL

    @ObservationIgnored public var cachedPDFDocument: PDFDocument?
    @ObservationIgnored
    private var documentLoadTask: Task<Void, Never>? {
        didSet { taskBag.store(documentLoadTask, forKey: "documentLoad") }
    }
    @ObservationIgnored
    private var typographyDebounceTask: Task<Void, Never>? {
        didSet { taskBag.store(typographyDebounceTask, forKey: "typographyDebounce") }
    }
    @ObservationIgnored
    private var readingStateSaveTask: Task<Void, Never>? {
        didSet { taskBag.store(readingStateSaveTask, forKey: "readingStateSave") }
    }
    @ObservationIgnored private nonisolated let taskBag = WorkspaceTaskBag()
    @ObservationIgnored private var documentLoadToken: Int = 0
    @ObservationIgnored private var typographyToken: Int = 0
    @ObservationIgnored private var lastPageTurnTimestamp: Date?

    // 与其余独立会话解耦的协调回调
    @ObservationIgnored public var isReaderActiveProvider: () -> Bool = { false }
    @ObservationIgnored public var onSetReaderActive: ((Bool) -> Void)?
    @ObservationIgnored public var onWillCommitDocument: ((_ fingerprint: String) -> Void)?
    @ObservationIgnored public var onDidCommitDocumentAsync: ((_ fingerprint: String, _ activePage: Int) async -> Void)?
    @ObservationIgnored public var onPageChanged: ((_ pageIndex: Int, _ pdfURL: URL?) -> Void)?
    @ObservationIgnored public var onCompletedFluentPageDwell: ((_ previousPageIndex: Int, _ dwellSeconds: TimeInterval) -> Void)?
    @ObservationIgnored public var onResetReaderFloatingPanels: (() -> Void)?
    @ObservationIgnored public var onResetWritingToEmpty: (() -> Void)?
    @ObservationIgnored public var onBumpCanvasRevision: (() -> Void)?
    @ObservationIgnored public var onRelayoutEPUBPageReady: ((_ pageIndex: Int, _ hadStrokes: Bool) -> Void)?
    @ObservationIgnored public var onClearLookupTransientOnLoad: (() -> Void)?
    @ObservationIgnored public var onCheckHasStrokes: () -> Bool = { false }
    @ObservationIgnored public var onShowBanner: ((String) -> Void)?
    @ObservationIgnored public var onPersistPreferences: (() -> Void)?

    public init(databaseStore: UserDatabaseStore, assetsDirectory: URL) {
        self.databaseStore = databaseStore
        self.assetsDirectory = assetsDirectory
    }

    deinit {
        taskBag.cancelAll()
    }

    public func cancelPendingTasks() {
        documentLoadToken &+= 1
        typographyToken &+= 1
        documentLoadTask?.cancel()
        documentLoadTask = nil
        typographyDebounceTask?.cancel()
        typographyDebounceTask = nil
        readingStateSaveTask?.cancel()
        readingStateSaveTask = nil
        taskBag.cancelAll()
        isLoadingDocument = false
        loadingStageDescription = nil
        loadingProgress = nil
    }

    // MARK: - 双域独立外观配置（首页书斋 vs 文内阅读）

    public var customBackdropDirectory: URL {
        assetsDirectory.deletingLastPathComponent().appendingPathComponent("Backdrops", isDirectory: true)
    }

    public var customBackdropImageURL: URL? {
        customBackdropImageURL(for: .home)
    }

    public func activeBackdropPreset(isReaderActive: Bool) -> BackdropPreset {
        isReaderActive ? readerBackdropPreset : backdropPreset
    }

    public func activePalettePreset(isReaderActive: Bool) -> YuewenPalettePreset {
        isReaderActive ? readerPalettePreset : palettePreset
    }

    public func activeCustomBackdropImageURL(isReaderActive: Bool) -> URL? {
        customBackdropImageURL(for: isReaderActive ? .reader : .home)
    }

    public func activeCustomBackdropVersionToken(isReaderActive: Bool) -> Int {
        isReaderActive ? readerCustomBackdropVersionToken : customBackdropVersionToken
    }

    public func activeBackdropFrostDensity(isReaderActive: Bool) -> Double {
        isReaderActive ? readerBackdropFrostDensity : backdropFrostDensity
    }

    public func syncActiveThemePalette() {
        YuewenTheme.activePalettePreset = activePalettePreset(isReaderActive: isReaderActiveProvider())
    }

    public func backdropPreset(for scope: AppearanceCustomizationScope) -> BackdropPreset {
        switch scope {
        case .home: return backdropPreset
        case .reader: return readerBackdropPreset
        }
    }

    public func palettePreset(for scope: AppearanceCustomizationScope) -> YuewenPalettePreset {
        switch scope {
        case .home: return palettePreset
        case .reader: return readerPalettePreset
        }
    }

    public func frostDensity(for scope: AppearanceCustomizationScope) -> Double {
        switch scope {
        case .home: return backdropFrostDensity
        case .reader: return readerBackdropFrostDensity
        }
    }

    public func customBackdropFileName(for scope: AppearanceCustomizationScope) -> String? {
        switch scope {
        case .home: return customBackdropFileName
        case .reader: return readerCustomBackdropFileName
        }
    }

    public func customBackdropImageURL(for scope: AppearanceCustomizationScope) -> URL? {
        let name: String? = switch scope {
        case .home: customBackdropFileName
        case .reader: readerCustomBackdropFileName
        }
        guard let fileName = name, !fileName.isEmpty else { return nil }
        let url = customBackdropDirectory.appendingPathComponent(fileName)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    public func setBackdropPreset(_ preset: BackdropPreset) {
        setBackdropPreset(preset, scope: isReaderActiveProvider() ? .reader : .home)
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
        onPersistPreferences?()
    }

    public func setPalettePreset(_ preset: YuewenPalettePreset) {
        setPalettePreset(preset, scope: isReaderActiveProvider() ? .reader : .home)
    }

    public func setPalettePreset(_ preset: YuewenPalettePreset, scope: AppearanceCustomizationScope) {
        switch scope {
        case .home:
            palettePreset = preset
            if preset.isDarkFirst {
                if backdropPreset != .customPhoto { backdropPreset = .deepNordicGlass }
            } else if backdropPreset == .deepNordicGlass {
                backdropPreset = .warmParchmentFrost
            }
        case .reader:
            readerPalettePreset = preset
            if preset.isDarkFirst {
                if readerBackdropPreset != .customPhoto { readerBackdropPreset = .deepNordicGlass }
            } else if readerBackdropPreset == .deepNordicGlass {
                readerBackdropPreset = .warmParchmentFrost
            }
        }
        syncActiveThemePalette()
        onPersistPreferences?()
    }

    public func setFrostDensity(_ density: Double, scope: AppearanceCustomizationScope) {
        switch scope {
        case .home: backdropFrostDensity = density
        case .reader: readerBackdropFrostDensity = density
        }
        onPersistPreferences?()
    }

    public func setCarvedMotif(_ motif: CarvedMotifKind) {
        carvedMotif = motif
        onPersistPreferences?()
    }

    public func setCustomBackdropImage(data: Data, scope: AppearanceCustomizationScope = .home) {
        do {
            try FileManager.default.createDirectory(at: customBackdropDirectory, withIntermediateDirectories: true)
            let prefix = scope == .home ? "home_backdrop" : "reader_backdrop"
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
            }
            onPersistPreferences?()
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
        }
        onPersistPreferences?()
    }

    // MARK: - 资料加载、导入与标签生命周期

    public func loadFixturePDF(named name: String, title: String, activateReader: Bool = false) {
        let url = Bundle.main.url(forResource: name, withExtension: "pdf", subdirectory: "Fixtures")
            ?? Bundle.main.url(forResource: name, withExtension: "pdf")
        guard let url else { return }
        openLocalPDF(at: url, title: title)
        if activateReader {
            onSetReaderActive?(true)
        }
    }

    public nonisolated static func writeBuiltInMultiPageSamplePDFSync() -> URL {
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
        return outURL
    }

    public nonisolated static func prepareBuiltInMultiPageSamplePDFURL() async -> URL {
        await Task.detached(priority: .userInitiated) {
            writeBuiltInMultiPageSamplePDFSync()
        }.value
    }

    public nonisolated static func writeBuiltInDemoEPUBSync() -> URL {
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
        return url
    }

    public nonisolated static func prepareBuiltInDemoEPUBURL() async -> URL {
        await Task.detached(priority: .userInitiated) {
            writeBuiltInDemoEPUBSync()
        }.value
    }

    public func loadBuiltInMultiPageSamplePDF(activateReader: Bool = true) {
        let outURL = Self.writeBuiltInMultiPageSamplePDFSync()
        openLocalPDF(at: outURL, title: "学术样章：跨页多义词典")
        if activateReader {
            onSetReaderActive?(true)
        }
    }

    public func loadBuiltInDemoEPUB(activateReader: Bool = true) {
        let url = Self.writeBuiltInDemoEPUBSync()
        openLocalEPUB(at: url, title: "On Retrieval Practice (EPUB 示例)")
        if activateReader {
            onSetReaderActive?(true)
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
            onSetReaderActive?(true)
            importErrorMessage = nil
        } catch {
            importErrorMessage = error.localizedDescription
        }
    }

    private func beginNewDocumentLoadToken() -> Int {
        documentLoadTask?.cancel()
        typographyDebounceTask?.cancel()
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
                self.onSetReaderActive?(true)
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
            onSetReaderActive?(true)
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
                await self.onDidCommitDocumentAsync?(fingerprint, self.activePageIndex)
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
        onClearLookupTransientOnLoad?()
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

            await onDidCommitDocumentAsync?(fingerprint, activePageIndex)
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
        onResetReaderFloatingPanels?()
        onWillCommitDocument?(fingerprint)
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
        let hadStrokes = onCheckHasStrokes()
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
        let hadStrokes = onCheckHasStrokes()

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
        let newChStart = rendered.chapterStartPages.indices.contains(chapterIndex) ? rendered.chapterStartPages[chapterIndex] : 0
        let newChEnd = rendered.chapterStartPages.indices.contains(chapterIndex + 1) ? rendered.chapterStartPages[chapterIndex + 1] : totalPages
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
        onRelayoutEPUBPageReady?(targetPage, hadStrokes)
        onBumpCanvasRevision?()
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
        let outline = Self.extractPDFOutlineOffMainThread(from: doc)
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
            await self.onDidCommitDocumentAsync?(fingerprint, self.activePageIndex)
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
        onClearLookupTransientOnLoad?()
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

            await onDidCommitDocumentAsync?(fingerprint, activePageIndex)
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
        onWillCommitDocument?(fingerprint)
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
        onSetReaderActive?(true)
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
            isLoadingDocument = false
            loadingStageDescription = nil
            loadingProgress = nil
            onResetWritingToEmpty?()
            onSetReaderActive?(false)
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

    public func flushCurrentPageFluentDwellIfNeeded(now: Date = Date()) {
        guard let prevTs = lastPageTurnTimestamp else { return }
        let delta = now.timeIntervalSince(prevTs)
        if delta >= 6.0 && delta <= 240.0 {
            estimatedSecondsPerPage = estimatedSecondsPerPage * 0.7 + delta * 0.3
            onCompletedFluentPageDwell?(activePageIndex, delta)
        }
        lastPageTurnTimestamp = now
    }

    public func updateReadingPosition(pageIndex: Int, zoomScale: CGFloat) {
        let clampedPage = max(0, min(currentDocumentPageCount - 1, pageIndex))
        let previousPage = activePageIndex
        let pageChanged = clampedPage != previousPage
        var completedFluentDwell: (pageIndex: Int, seconds: TimeInterval)?
        if pageChanged {
            let now = Date()
            if let prevTs = lastPageTurnTimestamp {
                let delta = now.timeIntervalSince(prevTs)
                if delta >= 6.0 && delta <= 240.0 {
                    estimatedSecondsPerPage = estimatedSecondsPerPage * 0.7 + delta * 0.3
                    completedFluentDwell = (previousPage, delta)
                }
            }
            lastPageTurnTimestamp = now
        }
        if let dwell = completedFluentDwell {
            onCompletedFluentPageDwell?(dwell.pageIndex, dwell.seconds)
        }
        activePageIndex = clampedPage
        currentZoomScale = zoomScale
        if pageChanged {
            onPageChanged?(clampedPage, currentPDFURL)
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

    public func pinCurrentPageAsPrimaryRibbon() {
        ribbonPrimaryPageIndex = activePageIndex
        if ribbonPeekPageIndex == activePageIndex {
            ribbonPeekPageIndex = nil
        }
        onShowBanner?("已将第 \(activePageIndex + 1) 页钉为主阅读丝带")
    }

    public func toggleRibbonPeekJump() {
        guard let primary = ribbonPrimaryPageIndex else {
            ribbonPrimaryPageIndex = activePageIndex
            ribbonPeekPageIndex = nil
            onShowBanner?("已钉住主阅读丝带 P\(activePageIndex + 1)，翻阅他处后可一键回溯")
            return
        }
        if activePageIndex != primary {
            ribbonPeekPageIndex = activePageIndex
            jumpToPage(primary)
            onShowBanner?("已回溯主阅读页 P\(primary + 1)（再点返回 P\(activePageIndex + 1)）")
        } else if let peek = ribbonPeekPageIndex, peek != primary {
            jumpToPage(peek)
            onShowBanner?("已跳回参考页 P\(peek + 1)")
        } else {
            onShowBanner?("当前位于主丝带页 P\(primary + 1)")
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
}
