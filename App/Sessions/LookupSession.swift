import AVFoundation
import Foundation
import Observation
import os
import PDFKit
import UIKit

/// M1 独立查词与翻译会话状态机：隔离文档文本层提取、OCR 纠错、Pencil 悬停识别、
/// 选区翻译、TTS 朗读、生词本入库及全局检索。
@MainActor
@Observable
public final class LookupSession {
    public struct DocumentContextSnapshot {
        public let pdfURL: URL?
        public let cachedPDF: PDFDocument?
        public let fingerprint: String
        public let title: String
        public let mediaFormat: DocumentMediaFormat
        public let pageCount: Int
        public let activePageIndex: Int
    }

    public var currentPageLayer: PageTextLayer?
    public var activeSelection: PrototypeTextSelection?
    public var selectionGranularity: SelectionGranularity = .word
    public var savedHighlights: [TextHighlightAnnotation] = []
    public var ocrCorrectionsByPage: [Int: OCRPageCorrection] = [:]

    public var hoverLookupTarget: HoverLookupResult?
    public var lastSpokenHoverText: String?

    public var engineKind: TranslationEngineKind = .systemAppleTranslation
    public var activeDictionaryPack: DictionaryPackKind = .general
    public var dictionaryRevisionToken: Int = 0
    public var openAIConfig: OpenAIAPIConfiguration = OpenAIAPIConfiguration() {
        didSet {
            let latest = openAIConfig
            openAIConfigBox.withLock { $0 = latest }
        }
    }
    public var targetLanguage: String = "zh-Hans"
    public var sourceLanguageOverride: String = "auto"
    public var ocrLanguages: [String] = ["en-US", "zh-Hans"]
    public var translationResult: ContextTranslationResult?
    public var translationErrorMessage: String?
    public var isTranslating: Bool = false
    public var isFloatingTranslatorOpen: Bool = false
    public var isDetailTranslationWindowOpen: Bool = false
    public var isSelectionEditSheetOpen: Bool = false
    public var selectionEditTranslationDraft: String = ""
    public var selectionEditNoteDraft: String = ""
    public var selectionActionBanner: String?
    public var searchResults: [GlobalSearchHit] = []

    public let textExtractor = DocumentTextExtractor()
    public let selectionEngine = RangeSelectionEngine()
    public let databaseStore: UserDatabaseStore
    public let diagnostics: DiagnosticsTracker
    public var translationEngine: ContextTranslationEngine
    public let viewportTranslator: ViewportContextTranslator
    public var l2Disambiguator: L2ContextualDisambiguationService
    public let dictionaryService: DictionaryDatabaseService = .shared
    @ObservationIgnored private nonisolated let openAIConfigBox = OSAllocatedUnfairLock<OpenAIAPIConfiguration>(
        initialState: OpenAIAPIConfiguration()
    )

    #if canImport(Translation)
    public let systemTranslationBridge: SystemTranslationBridge
    #endif

    private let speechSynthesizer = AVSpeechSynthesizer()
    @ObservationIgnored private var hoverLookupToken: Int = 0
    @ObservationIgnored private var translationRequestToken: Int = 0
    @ObservationIgnored
    private var bannerClearTask: Task<Void, Never>? {
        didSet { taskBag.store(bannerClearTask, forKey: "bannerClear") }
    }
    @ObservationIgnored
    private var prewarmTask: Task<Void, Never>? {
        didSet { taskBag.store(prewarmTask, forKey: "prewarm") }
    }
    @ObservationIgnored
    private nonisolated let taskBag = WorkspaceTaskBag()

    @ObservationIgnored public var documentContextProvider: (() -> DocumentContextSnapshot)?
    @ObservationIgnored public var onSetActivePageIndex: ((Int) -> Void)?
    @ObservationIgnored public var onSelectEPUBChapter: ((Int) -> Void)?
    @ObservationIgnored public var onRequestAnnotationSave: (() -> Void)?
    @ObservationIgnored public var onRequestCanvasRevisionBump: (() -> Void)?
    @ObservationIgnored public var onRequestPersistPreferences: (() -> Void)?
    @ObservationIgnored public var onRequestOpenSearchSheet: (() -> Void)?
    @ObservationIgnored public var onRequestOpenShareSheet: (([String]) -> Void)?
    @ObservationIgnored public var onNavigateToCitation: ((String?, Int?) -> Void)?

    public init(databaseStore: UserDatabaseStore, diagnostics: DiagnosticsTracker) {
        self.databaseStore = databaseStore
        self.diagnostics = diagnostics

        let engineCache = TranslationCacheStore()
        #if canImport(Translation)
        let bridge = SystemTranslationBridge()
        self.systemTranslationBridge = bridge
        self.translationEngine = ContextTranslationEngine(
            cacheStore: engineCache,
            directProvider: bridge,
            dictionaryStore: databaseStore
        )
        self.viewportTranslator = ViewportContextTranslator(cacheStore: engineCache, directProvider: bridge)
        #else
        self.translationEngine = ContextTranslationEngine(cacheStore: engineCache, dictionaryStore: databaseStore)
        self.viewportTranslator = ViewportContextTranslator(cacheStore: engineCache)
        #endif
        let configLock = self.openAIConfigBox
        let openAIDisambiguator = OpenAIJointDisambiguator(
            configProvider: { configLock.withLock { $0 } }
        )
        self.l2Disambiguator = L2ContextualDisambiguationService(
            cacheStore: engineCache,
            onDeviceProvider: AppleFoundationModelsDisambiguator(),
            remoteProvider: openAIDisambiguator
        )
    }

    deinit {
        taskBag.cancelAll()
    }

    public func startDictionaryPrewarmIfNeeded() {
        guard prewarmTask == nil else { return }
        prewarmTask = Task(priority: .utility) {
            await DictionaryDatabaseService.shared.prewarmAsync()
            await Task.detached(priority: .utility) {
                SentenceMorphAnalyzer.prewarmIfNeeded()
            }.value
        }
    }

    public func cancelPendingTasks() {
        hoverLookupToken &+= 1
        translationRequestToken &+= 1
        bannerClearTask?.cancel()
        bannerClearTask = nil
        prewarmTask?.cancel()
        prewarmTask = nil
        taskBag.cancelAll()
    }

    public private(set) var lookedUpWordsOnCurrentPage: Set<String> = []

    public func resetForNewDocument() {
        hoverLookupToken &+= 1
        translationRequestToken &+= 1
        currentPageLayer = nil
        activeSelection = nil
        hoverLookupTarget = nil
        translationResult = nil
        translationErrorMessage = nil
        isTranslating = false
        isFloatingTranslatorOpen = false
        isDetailTranslationWindowOpen = false
        isSelectionEditSheetOpen = false
        savedHighlights = []
        ocrCorrectionsByPage = [:]
        lookedUpWordsOnCurrentPage.removeAll()
    }

    public func recordLookedUpTerm(_ rawText: String) {
        let tokens = rawText.lowercased()
            .split(whereSeparator: { !($0.isLetter || $0 == "-" || $0 == "'") })
            .map(String.init)
            .filter { $0.count >= 2 }
        for tok in tokens {
            lookedUpWordsOnCurrentPage.insert(tok)
        }
    }

    public func clearTransientOverlaysOnHomeReturn() {
        hoverLookupToken &+= 1
        hoverLookupTarget = nil
        viewportTranslator.clearAll()
        isDetailTranslationWindowOpen = false
        isSelectionEditSheetOpen = false
        isFloatingTranslatorOpen = false
    }

    private func contextSnapshot() -> DocumentContextSnapshot {
        documentContextProvider?() ?? DocumentContextSnapshot(
            pdfURL: nil,
            cachedPDF: nil,
            fingerprint: "",
            title: "",
            mediaFormat: .pdf,
            pageCount: 1,
            activePageIndex: 0
        )
    }

    // MARK: - OCR & Text Layer

    public func loadPageLayer(pageIndex: Int) async {
        let ctx = contextSnapshot()
        let docFP = ctx.fingerprint
        let layer: PageTextLayer?
        if let pdfURL = ctx.pdfURL {
            layer = await textExtractor.pageTextLayer(
                for: .url(pdfURL),
                documentFingerprint: docFP,
                pageIndex: pageIndex,
                recognitionLanguages: ocrLanguages,
                diagnostics: diagnostics
            )
            textExtractor.prefetchPages(
                around: pageIndex,
                totalPageCount: ctx.pageCount,
                source: .url(pdfURL),
                documentFingerprint: docFP,
                recognitionLanguages: ocrLanguages
            )
        } else if let doc = ctx.cachedPDF {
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
        guard docFP == contextSnapshot().fingerprint else { return }
        if pageIndex == contextSnapshot().activePageIndex || currentPageLayer == nil {
            if currentPageLayer?.pageIndex != layer?.pageIndex {
                lookedUpWordsOnCurrentPage.removeAll()
            }
            currentPageLayer = layer
        }
    }

    public func pageLayerIfCachedOrLoad(pageIndex: Int) async -> PageTextLayer? {
        if let cur = currentPageLayer, cur.pageIndex == pageIndex {
            return cur
        }
        let ctx = contextSnapshot()
        let docFP = ctx.fingerprint
        let layer: PageTextLayer?
        if let pdfURL = ctx.pdfURL {
            layer = await textExtractor.pageTextLayer(
                for: .url(pdfURL),
                documentFingerprint: docFP,
                pageIndex: pageIndex,
                recognitionLanguages: ocrLanguages,
                diagnostics: diagnostics
            )
        } else if let doc = ctx.cachedPDF {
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
        guard docFP == contextSnapshot().fingerprint else { return nil }
        if pageIndex == contextSnapshot().activePageIndex {
            currentPageLayer = layer
        }
        return layer
    }

    public func rerunOCRForCurrentPage() async {
        let ctx = contextSnapshot()
        guard ctx.mediaFormat == .pdf else {
            showSelectionBanner("EPUB 为原生矢量文字，无需 OCR")
            return
        }
        guard let doc = ctx.cachedPDF ?? ctx.pdfURL.flatMap({ PDFDocument(url: $0) }) else {
            return
        }
        textExtractor.invalidateCache(documentFingerprint: ctx.fingerprint, pageIndex: ctx.activePageIndex)
        ocrCorrectionsByPage.removeValue(forKey: ctx.activePageIndex)
        let layer = await textExtractor.pageTextLayer(
            for: doc,
            documentFingerprint: ctx.fingerprint,
            pageIndex: ctx.activePageIndex,
            recognitionLanguages: ocrLanguages,
            forceOCR: true,
            diagnostics: diagnostics
        )
        currentPageLayer = layer
        showSelectionBanner("已使用高精度 OCR 重提取第 \(ctx.activePageIndex + 1) 页")
    }

    public func clearOCRCorrectionForCurrentPage() {
        let ctx = contextSnapshot()
        ocrCorrectionsByPage.removeValue(forKey: ctx.activePageIndex)
    }

    public func saveManualOCRCorrection(text: String, forPageIndex pageIndex: Int) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let docFP = contextSnapshot().fingerprint
        guard !trimmed.isEmpty, !docFP.isEmpty else { return }
        let correction = OCRPageCorrection(documentFingerprint: docFP, pageIndex: pageIndex, correctedText: trimmed)
        ocrCorrectionsByPage[pageIndex] = correction
        Task { @MainActor [weak self] in
            await self?.databaseStore.saveOCRCorrection(correction)
        }
    }

    // MARK: - Dictionary Pack & Hover Lookup

    public func setActiveDictionaryPack(_ pack: DictionaryPackKind) {
        activeDictionaryPack = pack
        dictionaryRevisionToken &+= 1
        hoverLookupTarget = nil
        onRequestPersistPreferences?()
    }

    public func notifyDictionaryLibraryMutated() {
        dictionaryRevisionToken &+= 1
        hoverLookupTarget = nil
    }

    public func updateVisibleViewport(clipsByPage: [Int: PDFPageRect]) {
        let ctx = contextSnapshot()
        guard let pdfURL = ctx.pdfURL, !ctx.fingerprint.isEmpty, !clipsByPage.isEmpty else { return }
        let docID = ctx.fingerprint
        let targetLang = targetLanguage
        let pageIndices = Array(clipsByPage.keys).sorted()
        if let centerPage = pageIndices.first {
            textExtractor.prefetchPages(
                around: centerPage,
                totalPageCount: ctx.pageCount,
                source: .url(pdfURL),
                documentFingerprint: docID,
                recognitionLanguages: ocrLanguages
            )
        }
        Task { @MainActor [weak self] in
            guard let self, docID == self.contextSnapshot().fingerprint else { return }
            var layers: [Int: PageTextLayer] = [:]
            for idx in pageIndices {
                if let layer = await self.pageLayerIfCachedOrLoad(pageIndex: idx) {
                    layers[idx] = layer
                }
            }
            guard docID == self.contextSnapshot().fingerprint else { return }
            self.viewportTranslator.updateVisibleViewport(
                documentFingerprint: docID,
                visiblePageClips: clipsByPage,
                pageLayers: layers,
                targetLanguage: targetLang
            )
        }
    }

    public func updateVisibleEPUBChapterForTranslation(chapter: EPUBChapter) {
        let ctx = contextSnapshot()
        guard ctx.mediaFormat == .epub, !ctx.fingerprint.isEmpty else { return }
        let layer = EPUBDocumentService.makePageTextLayer(for: chapter, documentFingerprint: ctx.fingerprint)
        let fullClip = PDFPageRect(x: 0, y: 0, width: 612, height: 1000)
        viewportTranslator.updateVisibleViewport(
            documentFingerprint: ctx.fingerprint,
            visiblePageClips: [chapter.index: fullClip],
            pageLayers: [chapter.index: layer],
            targetLanguage: targetLanguage
        )
    }

    public func updateHoverLookup(pageIndex: Int, pagePoint: PDFPagePoint) {
        hoverLookupToken &+= 1
        let token = hoverLookupToken
        let chosenPack = activeDictionaryPack
        let targetLang = targetLanguage
        let docID = contextSnapshot().fingerprint

        // L1 同步直查快路径：当前页文本层已在内存时零 Task 调度延迟，首帧 <= 16ms 即刻渲染
        if let cachedLayer = currentPageLayer, cachedLayer.pageIndex == pageIndex {
            resolveAndApplyImmediateHover(
                token: token,
                pageIndex: pageIndex,
                pagePoint: pagePoint,
                layer: cachedLayer,
                docID: docID,
                chosenPack: chosenPack,
                targetLang: targetLang
            )
            return
        }

        Task { @MainActor [weak self] in
            guard let self else { return }
            let layer = await self.pageLayerIfCachedOrLoad(pageIndex: pageIndex)
            guard token == self.hoverLookupToken else { return }
            guard let layer else {
                self.hoverLookupTarget = nil
                return
            }
            self.resolveAndApplyImmediateHover(
                token: token,
                pageIndex: pageIndex,
                pagePoint: pagePoint,
                layer: layer,
                docID: docID,
                chosenPack: chosenPack,
                targetLang: targetLang
            )
        }
    }

    private func resolveAndApplyImmediateHover(
        token: Int,
        pageIndex: Int,
        pagePoint: PDFPagePoint,
        layer: PageTextLayer,
        docID: String,
        chosenPack: DictionaryPackKind,
        targetLang: String
    ) {
        guard let initialHit = HoverLookupEngine.resolveHover(
            at: pagePoint,
            in: layer,
            documentFingerprint: docID,
            savedEntries: translationEngine.savedEntries,
            selectionEngine: selectionEngine,
            dictionaryPack: chosenPack,
            sentenceTranslation: nil,
            dictionaryService: dictionaryService
        ) else {
            hoverLookupTarget = nil
            return
        }

        let cachedSentenceTrans = viewportTranslator.cachedTranslation(
            forSentence: initialHit.contextSentence,
            targetLanguage: targetLang
        )
        let immediateHit: HoverLookupResult = if let cachedSentenceTrans {
            HoverLookupEngine.resolveHover(
                at: pagePoint,
                in: layer,
                documentFingerprint: docID,
                savedEntries: translationEngine.savedEntries,
                selectionEngine: selectionEngine,
                dictionaryPack: chosenPack,
                sentenceTranslation: cachedSentenceTrans,
                dictionaryService: dictionaryService
            ) ?? initialHit
        } else {
            initialHit
        }

        applyHoverLookupResultIfChanged(immediateHit)
        scheduleAsyncHoverRefinement(
            token: token,
            pageIndex: pageIndex,
            pagePoint: pagePoint,
            layer: layer,
            docID: docID,
            chosenPack: chosenPack,
            targetLang: targetLang,
            baselineHit: immediateHit,
            needsSentenceTranslation: cachedSentenceTrans == nil
        )
    }

    private func applyHoverLookupResultIfChanged(_ candidate: HoverLookupResult) {
        recordLookedUpTerm(candidate.spokenText)
        if hoverLookupTarget?.spokenText != candidate.spokenText
            || hoverLookupTarget?.pageIndex != candidate.pageIndex
            || hoverLookupTarget?.primaryPageRect != candidate.primaryPageRect
            || hoverLookupTarget?.contextualTranslation != candidate.contextualTranslation
            || hoverLookupTarget?.dictionaryTranslation != candidate.dictionaryTranslation
            || hoverLookupTarget?.structuredDetails != candidate.structuredDetails {
            hoverLookupTarget = candidate
        }
    }

    private func buildL2Request(
        for hit: HoverLookupResult,
        pack: DictionaryPackKind,
        targetLang: String
    ) -> L2JointDisambiguationRequest {
        let details = hit.structuredDetails
        let candidatePhrase: String? = {
            if let matched = details?.matchedPhrase {
                return matched.surfaceText.isEmpty ? matched.pattern : matched.surfaceText
            }
            if hit.kind == .phrase {
                return hit.spokenText
            }
            return nil
        }()
        let targetWord: String = {
            if hit.kind == .phrase, let firstWord = hit.wordItems.first?.word, !firstWord.isEmpty {
                return firstWord
            }
            return details?.headword ?? hit.spokenText
        }()
        let candidateSenses = details?.effectiveIntegratedSenses.map(\.text) ?? []
        return L2JointDisambiguationRequest(
            targetWord: targetWord,
            candidatePhrase: candidatePhrase,
            contextSentence: hit.contextSentence,
            sourceLanguage: hit.sourceLanguage,
            targetLanguage: targetLang,
            domainHint: pack.unifiedDomainWeightLabel,
            candidateSenses: candidateSenses
        )
    }

    /// 供自动化测试及运行时调用的 L2 联合消歧刷新入口（先查 `< 5ms` 缓存，未命中则经防抖后执行端侧 Foundation Models / OpenAI API 联合推理并平滑刷新当前悬停词卡）。
    public func refineCurrentHoverWithL2(
        expectedToken: Int? = nil,
        debounceNanoseconds: UInt64 = 85_000_000
    ) async -> Bool {
        let activeToken = expectedToken ?? hoverLookupToken
        guard activeToken == hoverLookupToken, let baseline = hoverLookupTarget else { return false }

        let l2Request = buildL2Request(for: baseline, pack: activeDictionaryPack, targetLang: targetLanguage)

        // 1. 快路径：命中 TranslationCacheStore（< 5ms）时零防抖即刻刷新
        if let cached = await l2Disambiguator.cachedDisambiguation(for: l2Request) {
            guard activeToken == hoverLookupToken, let latest = hoverLookupTarget else { return false }
            let merged = HoverLookupEngine.applyingL2Disambiguation(cached, to: latest)
            applyHoverLookupResultIfChanged(merged)
            return true
        }

        // 2. 悬停驻留防抖：滑过文字时立即被新 token 取消，零无效推理开销
        if debounceNanoseconds > 0 {
            try? await Task.sleep(nanoseconds: debounceNanoseconds)
            guard activeToken == hoverLookupToken, !Task.isCancelled else { return false }
        }

        guard let disambiguation = await l2Disambiguator.resolve(l2Request) else { return false }
        guard activeToken == hoverLookupToken, let latest = hoverLookupTarget else { return false }
        let merged = HoverLookupEngine.applyingL2Disambiguation(disambiguation, to: latest)
        applyHoverLookupResultIfChanged(merged)
        return true
    }

    private func scheduleAsyncHoverRefinement(
        token: Int,
        pageIndex: Int,
        pagePoint: PDFPagePoint,
        layer: PageTextLayer,
        docID: String,
        chosenPack: DictionaryPackKind,
        targetLang: String,
        baselineHit: HoverLookupResult,
        needsSentenceTranslation: Bool
    ) {
        let task = Task { @MainActor [weak self] in
            guard let self else { return }

            // 先检查 L2 联合消歧（缓存命中 < 5ms 立即平滑刷新；未命中走端侧 Foundation Models -> OpenAI API）
            let l2Applied = await self.refineCurrentHoverWithL2(expectedToken: token)
            guard token == self.hoverLookupToken else { return }

            if needsSentenceTranslation {
                let sentenceTrans = await self.viewportTranslator.resolveSentenceTranslationOnDemand(
                    sentence: baselineHit.contextSentence,
                    sourceLanguage: baselineHit.sourceLanguage,
                    targetLanguage: targetLang,
                    documentFingerprint: docID,
                    pageIndex: pageIndex
                )
                guard token == self.hoverLookupToken else { return }

                var directWord: String?
                if self.dictionaryService.lookup(wordOrPhrase: baselineHit.spokenText, pack: chosenPack) == nil {
                    #if canImport(Translation)
                    directWord = try? await self.systemTranslationBridge.translateDirectly(
                        text: baselineHit.spokenText,
                        sourceLanguage: baselineHit.sourceLanguage,
                        targetLanguage: targetLang
                    )
                    guard token == self.hoverLookupToken else { return }
                    #endif
                }

                if !l2Applied, (sentenceTrans != nil || directWord != nil),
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
                    self.applyHoverLookupResultIfChanged(refined)
                }
            }
        }
        taskBag.store(task, forKey: "hoverRefinement")
    }

    public func clearHoverLookup() {
        hoverLookupToken &+= 1
        hoverLookupTarget = nil
    }

    // MARK: - Selection & Translation

    public func handleTapSelection(pageIndex: Int, pagePoint: PDFPagePoint) {
        Task {
            onSetActivePageIndex?(pageIndex)
            let docFP = contextSnapshot().fingerprint
            guard let layer = await pageLayerIfCachedOrLoad(pageIndex: pageIndex) else { return }
            guard let selection = selectionEngine.select(
                at: pagePoint,
                granularity: selectionGranularity,
                in: layer,
                documentFingerprint: docFP
            ) else {
                activeSelection = nil
                translationResult = nil
                isDetailTranslationWindowOpen = false
                onRequestCanvasRevisionBump?()
                return
            }
            activeSelection = selection
            recordLookedUpTerm(selection.selectedNormalizedText)
            hoverLookupTarget = nil
            onRequestCanvasRevisionBump?()
            await translateCurrentSelection()
        }
    }

    public func handleRangeSelection(
        pageIndex: Int,
        from startPoint: PDFPagePoint,
        to endPoint: PDFPagePoint,
        isFinal: Bool = true
    ) {
        Task {
            onSetActivePageIndex?(pageIndex)
            let docFP = contextSnapshot().fingerprint
            guard let layer = await pageLayerIfCachedOrLoad(pageIndex: pageIndex) else { return }
            guard let selection = selectionEngine.selectRange(
                from: startPoint,
                to: endPoint,
                granularity: .customRange,
                in: layer,
                documentFingerprint: docFP
            ) else {
                return
            }
            activeSelection = selection
            recordLookedUpTerm(selection.selectedNormalizedText)
            hoverLookupTarget = nil
            onRequestCanvasRevisionBump?()
            if isFinal {
                await translateCurrentSelection()
            }
        }
    }

    public func adjustSelectionEdge(pageIndex: Int, isStartEdge: Bool, to point: PDFPagePoint, isFinal: Bool) {
        guard let current = activeSelection, current.pageIndex == pageIndex else { return }
        let docFP = contextSnapshot().fingerprint
        Task {
            guard let layer = await pageLayerIfCachedOrLoad(pageIndex: pageIndex),
                  let edgeSel = selectionEngine.select(
                    at: point,
                    granularity: .character,
                    in: layer,
                    documentFingerprint: docFP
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
                    documentFingerprint: docFP
                  ) else {
                return
            }
            activeSelection = updated
            onRequestCanvasRevisionBump?()
            if isFinal {
                await translateCurrentSelection()
            }
        }
    }

    public func updateGranularity(_ granularity: SelectionGranularity) {
        selectionGranularity = granularity
        let docFP = contextSnapshot().fingerprint
        guard let current = activeSelection, let layer = currentPageLayer else { return }
        if let updated = selectionEngine.selectNormalizedRange(
            current.normalizedRange,
            granularity: granularity,
            in: layer,
            documentFingerprint: docFP
        ) {
            activeSelection = updated
            onRequestCanvasRevisionBump?()
            Task { await translateCurrentSelection() }
        }
    }

    public func selectWordInEPUB(word: String, contextSentence: String, chapterIndex: Int) {
        let trimmed = word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if currentPageLayer?.pageIndex != chapterIndex {
            onSelectEPUBChapter?(chapterIndex)
        }
        let docFP = contextSnapshot().fingerprint
        let nextRev = (activeSelection?.selectionRevision ?? 0) + 1
        let range = UTF16Range(location: 0, length: (trimmed as NSString).length)
        activeSelection = PrototypeTextSelection(
            selectionRevision: nextRev,
            documentFingerprint: docFP,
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
        recordLookedUpTerm(trimmed)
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

        let ctx = contextSnapshot()
        let targetPage = pageIndex ?? ctx.activePageIndex
        let nextRev = (activeSelection?.selectionRevision ?? 0) + 1
        let range = UTF16Range(location: 0, length: (trimmed as NSString).length)
        let contextStr = (context?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? (context ?? trimmed)
            : trimmed
        activeSelection = PrototypeTextSelection(
            selectionRevision: nextRev,
            documentFingerprint: ctx.fingerprint,
            pageIndex: targetPage,
            granularity: autoGranularity,
            selectedNormalizedText: trimmed,
            selectedReadingText: trimmed,
            normalizedRange: range,
            readingRanges: [range],
            pageBounds: [],
            contextSentence: contextStr,
            surroundingParagraph: contextStr,
            sourceKind: .nativePDF
        )
        isFloatingTranslatorOpen = true
        Task { await translateCurrentSelection() }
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

        let domainSuffix = activeDictionaryPack.singleCharDomainTag.map { " · \($0)" } ?? ""
        let request = ContextTranslationRequest(
            selectionRevision: selection.selectionRevision,
            targetText: selection.selectedNormalizedText,
            contextText: context,
            sourceLanguage: detectedSource,
            targetLanguage: targetLanguage,
            granularity: selection.granularity,
            glossaryHints: glossaryHints,
            domainHint: activeDictionaryPack.unifiedDomainWeightLabel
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
            let preferredPOS = SentenceMorphAnalyzer.preferredPOS(for: trimmedTarget, inSentence: context)
            let topicWeights = DocumentTopicProfiler.domainWeights(forSentence: context, pack: activeDictionaryPack)
            let matchedPhrase = trimmedTarget.contains(" ") ? dictionaryService.probePhrase(inSentence: trimmedTarget, pack: activeDictionaryPack) : nil
            let dual = HoverLookupEngine.dualMeanings(
                for: selection.selectedNormalizedText,
                contextSentence: context,
                savedEntries: translationEngine.savedEntries,
                dictionaryPack: activeDictionaryPack,
                sentenceTranslation: sentenceTrans,
                directWordTranslation: directTranslation?.primaryTranslation,
                preferredPOS: preferredPOS,
                topicDomainWeights: topicWeights,
                matchedPhrase: matchedPhrase,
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
                let dbDetails = dictionaryService.lookup(
                    wordOrPhrase: selection.selectedNormalizedText,
                    pack: activeDictionaryPack,
                    preferredPOS: preferredPOS,
                    topicDomainWeights: topicWeights,
                    matchedPhrase: matchedPhrase
                )?.structuredDetails
                let cleanSummary = TranslationSanitizer.pureTranslation(dual.dictionarySummary, maxSegments: 5)
                let summaryText = cleanSummary.isEmpty || cleanSummary == dual.contextMeaning ? nil : cleanSummary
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
                    engineName: sentenceTrans != nil ? "系统神经语境对齐\(domainSuffix)" : "离线语境对齐\(domainSuffix)",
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

    // MARK: - Selection Actions, TTS & Personal Glossary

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
        onRequestOpenSearchSheet?()
    }

    public func shareCurrentSelection() {
        guard let sel = activeSelection else { return }
        let title = contextSnapshot().title
        let summary: String
        if let trans = translationResult?.primaryTranslation, !trans.isEmpty {
            summary = "《\(title)》第 \(sel.pageIndex + 1) 页摘录：\n「\(sel.selectedNormalizedText)」\n释义：\(trans)"
        } else {
            summary = "《\(title)》第 \(sel.pageIndex + 1) 页摘录：\n\(sel.selectedNormalizedText)"
        }
        onRequestOpenShareSheet?([summary])
    }

    public func showSelectionBanner(_ message: String) {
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
        onRequestCanvasRevisionBump?()
        onRequestAnnotationSave?()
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
        let phraseNote = hover.structuredDetails?.matchedPhrase.map {
            "\($0.pattern.replacingOccurrences(of: "*", with: "…")) · \($0.meaning)"
        }
        let entry = SavedDictionaryEntry(
            wordOrPhrase: word,
            translation: preferredMeaning,
            contextSentence: hover.contextSentence,
            sourceLanguage: hover.sourceLanguage,
            targetLanguage: targetLanguage,
            documentFingerprint: contextSnapshot().fingerprint,
            pageIndex: hover.pageIndex,
            note: note ?? phraseNote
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
        onRequestCanvasRevisionBump?()
    }

    // MARK: - Search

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

    public func openSearchHit(_ hit: GlobalSearchHit) {
        onNavigateToCitation?(hit.documentFingerprint, hit.pageIndex)
    }
}
