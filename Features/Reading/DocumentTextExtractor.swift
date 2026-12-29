import CoreGraphics
import CryptoKit
import Foundation
import os
import PDFKit

/// 评估原生 PDF 文字层可靠性（ADR-002），避免盲目提取乱码或重复识别干净文档。
public struct PageTextReliabilityReport: Hashable, Sendable {
    public let totalCharacters: Int
    public let corruptedOrControlCount: Int
    public let degenerateBoundsCount: Int
    public let hasRasterContentHint: Bool

    public var corruptedRatio: Double {
        guard totalCharacters > 0 else { return 0 }
        return Double(corruptedOrControlCount) / Double(totalCharacters)
    }

    public var degenerateBoundsRatio: Double {
        guard totalCharacters > 0 else { return 0 }
        return Double(degenerateBoundsCount) / Double(totalCharacters)
    }

    public var shouldFallbackToOCR: Bool {
        if totalCharacters == 0 {
            return true
        }
        // 只要 PDF 自带文字层存在 >= 12 个真实字符且绝大多数不是 0xFFFD/非法控制符，就严禁误触发 OCR
        if totalCharacters < 12 && hasRasterContentHint {
            return true
        }
        if corruptedRatio > 0.15 {
            return true
        }
        if degenerateBoundsRatio > 0.45 && totalCharacters < 60 {
            return true
        }
        return false
    }

    public init(
        totalCharacters: Int,
        corruptedOrControlCount: Int,
        degenerateBoundsCount: Int,
        hasRasterContentHint: Bool
    ) {
        self.totalCharacters = totalCharacters
        self.corruptedOrControlCount = corruptedOrControlCount
        self.degenerateBoundsCount = degenerateBoundsCount
        self.hasRasterContentHint = hasRasterContentHint
    }
}

public enum PageTextReliabilityEvaluator {
    public static func evaluate(text: String, characterBounds: [CGRect], hasRasterContentHint: Bool) -> PageTextReliabilityReport {
        let scalars = Array(text.unicodeScalars)
        var corruptedCount = 0
        var nonWhitespaceCount = 0
        var degenerateBoundsCount = 0

        for (index, scalar) in scalars.enumerated() {
            if CharacterSet.whitespacesAndNewlines.contains(scalar) {
                continue
            }
            nonWhitespaceCount += 1

            if isSuspiciousScalar(scalar) {
                corruptedCount += 1
            }

            if index < characterBounds.count {
                let rect = characterBounds[index]
                if rect.isNull || rect.isEmpty || rect.width <= 0.05 || rect.height <= 0.05 {
                    degenerateBoundsCount += 1
                }
            }
        }

        return PageTextReliabilityReport(
            totalCharacters: nonWhitespaceCount,
            corruptedOrControlCount: corruptedCount,
            degenerateBoundsCount: degenerateBoundsCount,
            hasRasterContentHint: hasRasterContentHint
        )
    }

    /// 常见 Word/InDesign/LaTeX Symbol 字体落在 BMP Private Use Area 的项目符号与装饰符（非乱码！）
    private static let benignPUABullets: Set<UInt32> = [
        0xF020, 0xF06C, 0xF06E, 0xF071, 0xF075, 0xF076, 0xF0A7, 0xF0A8,
        0xF0B7, 0xF0D8, 0xF0E0, 0xF0FC, 0xF072, 0xF02D, 0xF0B0
    ]

    private static func isSuspiciousScalar(_ scalar: UnicodeScalar) -> Bool {
        let v = scalar.value
        if v == 0xFFFD { return true } // Replacement character
        if (0xE000...0xF8FF).contains(v) {
            return !benignPUABullets.contains(v)
        }
        if (0x0000...0x001F).contains(v) && v != 0x0009 && v != 0x000A && v != 0x000D { return true }
        if (0x007F...0x009F).contains(v) { return true }
        return false
    }
}

// MARK: - Background Extraction Pipeline Actor (Swift 6 Strict Concurrency)

/// 纯后台隔离的页面文本提取流水线：
/// - 对外仅接收纯 `Sendable` 源标识符 `PDFExtractionSource`（`URL` / `Data`）与值类型参数；
/// - 内部持有并复用至多 2 部活跃 `PDFDocument`/`CGPDFDocument` 与 48 页 LRU `PageTextLayer` 缓存；
/// - 三层门控提取：Primary (`PDFContentStreamExtractor`) -> Secondary (`PDFKit`, 探测预算上限 64) -> Tertiary (`VisionOCRService`)；
/// - 支持视口优先级调度与离屏任务取消保护。
public actor PageExtractionPipeline {
    public struct ExtractionOutput: Sendable {
        public let layer: PageTextLayer?
        public let didInvokeOCR: Bool

        public init(layer: PageTextLayer?, didInvokeOCR: Bool) {
            self.layer = layer
            self.didInvokeOCR = didInvokeOCR
        }
    }

    private struct CachedDocumentEntry {
        let cacheKey: String
        let pdfDocument: PDFDocument
        let cgDocument: CGPDFDocument?
        var accessTick: UInt64
    }

    private struct CachedLayerEntry {
        let layer: PageTextLayer
        var accessTick: UInt64
    }

    private final class InFlightCancelGate: Sendable {
        private let lock = OSAllocatedUnfairLock(initialState: Set<UUID>())
        let task: Task<ExtractionOutput, Never>

        init(task: Task<ExtractionOutput, Never>, initialWaiter: UUID) {
            self.task = task
            lock.withLock { _ = $0.insert(initialWaiter) }
        }

        func addWaiter(_ waiterID: UUID) {
            lock.withLock { _ = $0.insert(waiterID) }
        }

        /// 取消事件触发时移除当前等待者；仅当活跃等待者计数归零时同步立即取消底层 Task，避免共享等待者被连带取消或异步排队延迟。
        func cancelWaiter(_ waiterID: UUID) -> Bool {
            let shouldCancel = lock.withLock { waiters -> Bool in
                waiters.remove(waiterID)
                return waiters.isEmpty
            }
            if shouldCancel {
                task.cancel()
            }
            return shouldCancel
        }

        /// 正常返回时移除当前等待者（不触发取消），返回是否已无活跃等待者。
        func finishWaiter(_ waiterID: UUID) -> Bool {
            lock.withLock { waiters -> Bool in
                waiters.remove(waiterID)
                return waiters.isEmpty
            }
        }
    }

    private struct InFlightEntry {
        let token: UUID
        let fingerprint: String
        let pageIndex: Int
        let prefetchWaiterID: UUID?
        let gate: InFlightCancelGate
    }

    private let maxCachedDocuments = 2
    private let maxCachedPages = 48
    private let secondaryProbeBudget = 64

    private var documentCache: [String: CachedDocumentEntry] = [:]
    private var layerCache: [String: CachedLayerEntry] = [:]
    private var inFlightTasks: [String: InFlightEntry] = [:]
    private var accessCounter: UInt64 = 0

    public init() {}

    public func extractPage(
        source: PDFExtractionSource,
        documentFingerprint: String,
        logicalPageIndex: Int,
        sourcePageIndex: Int? = nil,
        isSinglePageSlice: Bool = false,
        recognitionLanguages: [String] = ["en-US", "zh-Hans"],
        forceOCR: Bool = false,
        ocrService: any OCRRecognizing,
        priority: TaskPriority = .userInitiated
    ) async -> ExtractionOutput {
        if Task.isCancelled {
            return ExtractionOutput(layer: nil, didInvokeOCR: false)
        }

        let key = Self.pageCacheKey(fingerprint: documentFingerprint, pageIndex: logicalPageIndex)
        let targetPageIndex = sourcePageIndex ?? logicalPageIndex

        if !forceOCR, let cached = layerCache[key] {
            accessCounter &+= 1
            layerCache[key] = CachedLayerEntry(layer: cached.layer, accessTick: accessCounter)
            return ExtractionOutput(layer: cached.layer, didInvokeOCR: false)
        }

        let taskToken: UUID
        let waiterID = UUID()
        let gate: InFlightCancelGate

        if !forceOCR, let existing = inFlightTasks[key] {
            taskToken = existing.token
            gate = existing.gate
            gate.addWaiter(waiterID)
        } else {
            if forceOCR, let existing = inFlightTasks[key] {
                existing.gate.task.cancel()
                inFlightTasks.removeValue(forKey: key)
            }

            let newToken = UUID()
            let task = Task(priority: priority) { [self] () -> ExtractionOutput in
                await self.performExtraction(
                    source: source,
                    documentFingerprint: documentFingerprint,
                    logicalPageIndex: logicalPageIndex,
                    sourcePageIndex: targetPageIndex,
                    isSinglePageSlice: isSinglePageSlice,
                    recognitionLanguages: recognitionLanguages,
                    forceOCR: forceOCR,
                    ocrService: ocrService
                )
            }
            let newGate = InFlightCancelGate(task: task, initialWaiter: waiterID)
            inFlightTasks[key] = InFlightEntry(
                token: newToken,
                fingerprint: documentFingerprint,
                pageIndex: logicalPageIndex,
                prefetchWaiterID: nil,
                gate: newGate
            )
            taskToken = newToken
            gate = newGate
        }

        let output = await withTaskCancellationHandler {
            await gate.task.value
        } onCancel: {
            if gate.cancelWaiter(waiterID) {
                Task(priority: .userInitiated) { [self] in
                    await self.removeInFlightIfMatching(key: key, token: taskToken)
                }
            }
        }

        if gate.finishWaiter(waiterID) {
            removeInFlightIfMatching(key: key, token: taskToken)
        }

        if let layer = output.layer, !Task.isCancelled {
            storeLayerInLRU(layer, key: key)
        }
        return output
    }

    public func prefetchPages(
        around centerPage: Int,
        totalPageCount: Int,
        source: PDFExtractionSource,
        documentFingerprint: String,
        recognitionLanguages: [String] = ["en-US", "zh-Hans"],
        ocrService: any OCRRecognizing
    ) {
        cancelPendingOutsideViewport(centerPage: centerPage, radius: 2, documentFingerprint: documentFingerprint)
        guard totalPageCount > 0 else { return }

        let candidates = [centerPage - 1, centerPage + 1].filter { $0 >= 0 && $0 < totalPageCount }
        for pageIdx in candidates {
            let key = Self.pageCacheKey(fingerprint: documentFingerprint, pageIndex: pageIdx)
            if layerCache[key] != nil || inFlightTasks[key] != nil {
                continue
            }
            let taskToken = UUID()
            let prefetchWaiter = UUID()
            let task = Task(priority: .utility) { [self] () -> ExtractionOutput in
                let out = await self.performExtraction(
                    source: source,
                    documentFingerprint: documentFingerprint,
                    logicalPageIndex: pageIdx,
                    sourcePageIndex: pageIdx,
                    isSinglePageSlice: false,
                    recognitionLanguages: recognitionLanguages,
                    forceOCR: false,
                    ocrService: ocrService
                )
                self.finishPrefetch(key: key, token: taskToken, waiterID: prefetchWaiter, output: out)
                return out
            }
            let gate = InFlightCancelGate(task: task, initialWaiter: prefetchWaiter)
            inFlightTasks[key] = InFlightEntry(
                token: taskToken,
                fingerprint: documentFingerprint,
                pageIndex: pageIdx,
                prefetchWaiterID: prefetchWaiter,
                gate: gate
            )
        }
    }

    public func cancelPendingOutsideViewport(centerPage: Int, radius: Int = 2, documentFingerprint: String) {
        let keysToCancel = inFlightTasks.compactMap { (key, entry) -> String? in
            guard entry.fingerprint == documentFingerprint else { return nil }
            return abs(entry.pageIndex - centerPage) > radius ? key : nil
        }
        for key in keysToCancel {
            guard let entry = inFlightTasks[key] else { continue }
            if let pfWaiter = entry.prefetchWaiterID {
                if entry.gate.cancelWaiter(pfWaiter) {
                    inFlightTasks.removeValue(forKey: key)
                }
            }
        }
    }

    public func invalidate(documentFingerprint: String, pageIndex: Int) {
        let key = Self.pageCacheKey(fingerprint: documentFingerprint, pageIndex: pageIndex)
        layerCache.removeValue(forKey: key)
        inFlightTasks[key]?.gate.task.cancel()
        inFlightTasks.removeValue(forKey: key)
    }

    public func clearCache() {
        for entry in inFlightTasks.values {
            entry.gate.task.cancel()
        }
        inFlightTasks.removeAll()
        layerCache.removeAll()
        documentCache.removeAll()
    }

    private func finishPrefetch(key: String, token: UUID, waiterID: UUID, output: ExtractionOutput) {
        if let entry = inFlightTasks[key], entry.token == token {
            if entry.gate.finishWaiter(waiterID) {
                inFlightTasks.removeValue(forKey: key)
            }
        }
        if let layer = output.layer, !Task.isCancelled {
            storeLayerInLRU(layer, key: key)
        }
    }

    private func removeInFlightIfMatching(key: String, token: UUID) {
        if inFlightTasks[key]?.token == token {
            inFlightTasks.removeValue(forKey: key)
        }
    }

    private func storeLayerInLRU(_ layer: PageTextLayer, key: String) {
        accessCounter &+= 1
        layerCache[key] = CachedLayerEntry(layer: layer, accessTick: accessCounter)
        while layerCache.count > maxCachedPages {
            if let oldest = layerCache.min(by: { $0.value.accessTick < $1.value.accessTick })?.key {
                layerCache.removeValue(forKey: oldest)
            } else {
                break
            }
        }
    }

    private static func pageCacheKey(fingerprint: String, pageIndex: Int) -> String {
        "\(fingerprint)#\(pageIndex)"
    }

    private func resolveDocument(
        source: PDFExtractionSource,
        fingerprint: String,
        logicalPageIndex: Int,
        isSinglePageSlice: Bool
    ) -> (PDFDocument, CGPDFDocument?)? {
        let docKey: String
        switch source {
        case .url(let url):
            docKey = "url:\(url.standardizedFileURL.path)"
        case .data(let data):
            if isSinglePageSlice {
                docKey = "data:\(fingerprint)#slice:\(logicalPageIndex):\(data.count)"
            } else {
                docKey = "data:\(fingerprint):\(data.count)"
            }
        }

        if var cached = documentCache[docKey] {
            accessCounter &+= 1
            cached.accessTick = accessCounter
            documentCache[docKey] = cached
            return (cached.pdfDocument, cached.cgDocument)
        }

        let pdfDoc: PDFDocument?
        let cgDoc: CGPDFDocument?
        switch source {
        case .url(let url):
            pdfDoc = PDFDocument(url: url)
            cgDoc = CGPDFDocument(url as CFURL)
        case .data(let data):
            pdfDoc = PDFDocument(data: data)
            if let provider = CGDataProvider(data: data as CFData) {
                cgDoc = CGPDFDocument(provider)
            } else {
                cgDoc = nil
            }
        }

        guard let pdfDoc else { return nil }
        accessCounter &+= 1
        documentCache[docKey] = CachedDocumentEntry(
            cacheKey: docKey,
            pdfDocument: pdfDoc,
            cgDocument: cgDoc,
            accessTick: accessCounter
        )
        while documentCache.count > maxCachedDocuments {
            if let oldest = documentCache.min(by: { $0.value.accessTick < $1.value.accessTick })?.key {
                documentCache.removeValue(forKey: oldest)
            } else {
                break
            }
        }
        return (pdfDoc, cgDoc)
    }

    private func performExtraction(
        source: PDFExtractionSource,
        documentFingerprint: String,
        logicalPageIndex: Int,
        sourcePageIndex: Int,
        isSinglePageSlice: Bool,
        recognitionLanguages: [String],
        forceOCR: Bool,
        ocrService: any OCRRecognizing
    ) async -> ExtractionOutput {
        if Task.isCancelled { return ExtractionOutput(layer: nil, didInvokeOCR: false) }

        guard let (pdfDoc, cgDoc) = resolveDocument(
            source: source,
            fingerprint: documentFingerprint,
            logicalPageIndex: logicalPageIndex,
            isSinglePageSlice: isSinglePageSlice
        ),
              let pdfPage = pdfDoc.page(at: sourcePageIndex) else {
            return ExtractionOutput(layer: nil, didInvokeOCR: false)
        }

        let pageBounds = pdfPage.bounds(for: .mediaBox)
        let cgPage = cgDoc?.page(at: sourcePageIndex + 1) ?? pdfPage.pageRef
        let hasImageXObject = Self.pageContainsImageXObject(cgPage)

        if !forceOCR {
            // Tier 1: Primary (`PDFContentStreamExtractor`)
            var primaryFragments: [RawTextFragment] = []
            var primaryVisualSplitCount = 0
            var primaryGraphicBarriers: [LayoutGraphicBarrier] = []
            if let cgPage {
                let streamResult = PDFContentStreamExtractor.extract(
                    cgPage: cgPage,
                    pageBounds: pageBounds,
                    pageIndex: logicalPageIndex
                )
                primaryVisualSplitCount = streamResult.visualGapSplitCount
                primaryGraphicBarriers = streamResult.graphicBarriers
                primaryFragments = DocumentTextExtractor.postProcessExtractedFragments(
                    streamResult.fragments,
                    allowShortDictionarySplitting: false
                )
            }

            let primaryEval = Self.evaluateFragments(primaryFragments, hasImageXObject: hasImageXObject)
            if !primaryFragments.isEmpty
                && primaryEval.readableAlnumCount >= 12
                && !primaryEval.report.shouldFallbackToOCR
                && !primaryEval.hasExcessiveGluedWords {
                let meta = PageExtractionMetadata(
                    engineUsed: "content_stream",
                    columnCount: 1,
                    usedSecondaryFallback: false,
                    visualGapSplitCount: primaryVisualSplitCount,
                    graphicBarrierCount: primaryGraphicBarriers.count
                )
                let layer = TextNormalizer.buildPageTextLayer(
                    pageIndex: logicalPageIndex,
                    sourceKind: .nativePDF,
                    fragments: primaryFragments,
                    pageWidth: pageBounds.width,
                    extractionMetadata: meta,
                    graphicBarriers: primaryGraphicBarriers,
                    pageHeight: pageBounds.height
                )
                return ExtractionOutput(layer: layer, didInvokeOCR: false)
            }

            if Task.isCancelled { return ExtractionOutput(layer: nil, didInvokeOCR: false) }

            // Tier 2: Secondary (`PDFKit` 坐标提取，探测预算严格封顶 64 次且超预算后保底估算其余文字框)
            let secondaryRaw = Self.extractWordFragmentsViaPDFKitSecondary(
                page: pdfPage,
                pageBounds: pageBounds,
                pageIndex: logicalPageIndex,
                probeBudget: secondaryProbeBudget
            )
            let secondaryFragments = DocumentTextExtractor.postProcessExtractedFragments(
                secondaryRaw,
                allowShortDictionarySplitting: false
            )
            let secondaryEval = Self.evaluateFragments(
                secondaryFragments,
                rawPDFKitString: pdfPage.string,
                hasImageXObject: hasImageXObject
            )

            // 比较 Primary 与 Secondary 可读性评分并择优
            let primaryScore = Self.readabilityScore(eval: primaryEval, fragmentCount: primaryFragments.count)
            let secondaryScore = Self.readabilityScore(eval: secondaryEval, fragmentCount: secondaryFragments.count)

            let useSecondary = secondaryScore > primaryScore
            let chosenFrags = useSecondary ? secondaryFragments : primaryFragments
            let chosenEval = useSecondary ? secondaryEval : primaryEval

            let hasTrustworthyChosenNative = !chosenFrags.isEmpty
                && !chosenEval.report.shouldFallbackToOCR
                && (chosenEval.readableAlnumCount >= 12 || !chosenEval.report.hasRasterContentHint)

            if hasTrustworthyChosenNative {
                let meta = PageExtractionMetadata(
                    engineUsed: useSecondary ? "pdfkit_fallback" : "content_stream",
                    columnCount: 1,
                    usedSecondaryFallback: useSecondary,
                    visualGapSplitCount: useSecondary ? 0 : primaryVisualSplitCount,
                    graphicBarrierCount: primaryGraphicBarriers.count
                )
                let layer = TextNormalizer.buildPageTextLayer(
                    pageIndex: logicalPageIndex,
                    sourceKind: .nativePDF,
                    fragments: chosenFrags,
                    pageWidth: pageBounds.width,
                    extractionMetadata: meta,
                    graphicBarriers: primaryGraphicBarriers,
                    pageHeight: pageBounds.height
                )
                return ExtractionOutput(layer: layer, didInvokeOCR: false)
            }
        }

        if Task.isCancelled { return ExtractionOutput(layer: nil, didInvokeOCR: false) }

        // Tier 3: Tertiary (`VisionOCRService`)
        let ocrFragments: [RawTextFragment]
        let ocrGraphicBarriers: [LayoutGraphicBarrier]
        if let cgImage = DocumentTextExtractor.renderPageImage(page: pdfPage, pageBounds: pageBounds) {
            if let layoutOCR = ocrService as? any OCRLayoutRecognizing {
                let ocrOut = (try? await layoutOCR.recognizeLayout(
                    cgImage,
                    pageBounds: pageBounds,
                    pageIndex: logicalPageIndex,
                    languages: recognitionLanguages
                )) ?? OCRRecognitionResult(fragments: [], graphicBarriers: [])
                ocrFragments = DocumentTextExtractor.postProcessExtractedFragments(
                    ocrOut.fragments,
                    allowShortDictionarySplitting: true
                )
                ocrGraphicBarriers = ocrOut.graphicBarriers
            } else {
                let rawOCR = (try? await ocrService.recognizeImage(
                    cgImage,
                    pageBounds: pageBounds,
                    pageIndex: logicalPageIndex,
                    languages: recognitionLanguages
                )) ?? []
                ocrFragments = DocumentTextExtractor.postProcessExtractedFragments(
                    rawOCR,
                    allowShortDictionarySplitting: true
                )
                ocrGraphicBarriers = []
            }
        } else {
            ocrFragments = []
            ocrGraphicBarriers = []
        }

        if Task.isCancelled { return ExtractionOutput(layer: nil, didInvokeOCR: false) }

        let meta = PageExtractionMetadata(
            engineUsed: "vision_ocr",
            columnCount: 1,
            usedSecondaryFallback: false,
            visualGapSplitCount: 0,
            graphicBarrierCount: ocrGraphicBarriers.count
        )
        let layer = TextNormalizer.buildPageTextLayer(
            pageIndex: logicalPageIndex,
            sourceKind: .visionOCR,
            fragments: ocrFragments,
            pageWidth: pageBounds.width,
            extractionMetadata: meta,
            graphicBarriers: ocrGraphicBarriers,
            pageHeight: pageBounds.height
        )
        return ExtractionOutput(layer: layer, didInvokeOCR: true)
    }

    // MARK: - Gate & Secondary Helpers

    private struct FragmentEvaluation {
        let report: PageTextReliabilityReport
        let readableAlnumCount: Int
        let hasExcessiveGluedWords: Bool
    }

    private struct XObjectImageScanState {
        var foundImage: Bool = false
        let depth: Int
    }

    private static let xobjectImageScanCallback: CGPDFDictionaryApplierFunction = { _, object, info in
        guard let info else { return }
        let statePtr = info.assumingMemoryBound(to: XObjectImageScanState.self)
        if statePtr.pointee.foundImage { return }

        var stream: CGPDFStreamRef?
        guard CGPDFObjectGetValue(object, .stream, &stream), let stream,
              let streamDict = CGPDFStreamGetDictionary(stream) else {
            return
        }
        var subtypePtr: UnsafePointer<CChar>?
        guard CGPDFDictionaryGetName(streamDict, "Subtype", &subtypePtr), let subtypePtr else {
            return
        }
        let subtype = String(cString: subtypePtr)
        if subtype == "Image" {
            statePtr.pointee.foundImage = true
        } else if subtype == "Form", statePtr.pointee.depth < 2 {
            var subResources: CGPDFDictionaryRef?
            if CGPDFDictionaryGetDictionary(streamDict, "Resources", &subResources), let subResources {
                if PageExtractionPipeline.dictionaryContainsImageXObject(subResources, depth: statePtr.pointee.depth + 1) {
                    statePtr.pointee.foundImage = true
                }
            }
        }
    }

    private static func pageContainsImageXObject(_ cgPage: CGPDFPage?) -> Bool {
        guard let cgPage, let pageDict = cgPage.dictionary else { return false }
        var resources: CGPDFDictionaryRef?
        guard CGPDFDictionaryGetDictionary(pageDict, "Resources", &resources), let resources else {
            return false
        }
        return dictionaryContainsImageXObject(resources, depth: 0)
    }

    private static func dictionaryContainsImageXObject(_ resourcesDict: CGPDFDictionaryRef, depth: Int) -> Bool {
        var xobjects: CGPDFDictionaryRef?
        guard CGPDFDictionaryGetDictionary(resourcesDict, "XObject", &xobjects), let xobjects else {
            return false
        }
        var state = XObjectImageScanState(foundImage: false, depth: depth)
        withUnsafeMutablePointer(to: &state) { ptr in
            CGPDFDictionaryApplyFunction(xobjects, xobjectImageScanCallback, ptr)
        }
        return state.foundImage
    }

    private static func evaluateFragments(
        _ fragments: [RawTextFragment],
        rawPDFKitString: String? = nil,
        hasImageXObject: Bool = false
    ) -> FragmentEvaluation {
        let joinedText = fragments.isEmpty ? (rawPDFKitString ?? "") : fragments.map(\.text).joined()
        let evalBounds: [CGRect] = fragments.isEmpty
            ? []
            : fragments.flatMap { frag in
                Array(repeating: frag.bounds.cgRect, count: max(1, frag.text.unicodeScalars.count))
            }
        let hasRasterHint = hasImageXObject || joinedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let report = PageTextReliabilityEvaluator.evaluate(
            text: joinedText,
            characterBounds: evalBounds,
            hasRasterContentHint: hasRasterHint
        )
        let alnumCount = joinedText.unicodeScalars.reduce(into: 0) { count, scalar in
            if CharacterSet.alphanumerics.contains(scalar) {
                count += 1
            }
        }

        // 检查英文粘连词比例：平均词长 > 16 且超长粘连词比例 > 20%
        let asciiWords = fragments.map(\.text).filter { word in
            word.count >= 3 && word.unicodeScalars.allSatisfy {
                (0x0041...0x005A).contains($0.value) || (0x0061...0x007A).contains($0.value)
            }
        }
        var excessiveGlued = false
        if asciiWords.count >= 4 {
            let totalLen = asciiWords.reduce(0) { $0 + $1.count }
            let avgLen = Double(totalLen) / Double(asciiWords.count)
            let longCount = asciiWords.filter { $0.count > 16 }.count
            let longRatio = Double(longCount) / Double(asciiWords.count)
            if avgLen > 16.0 && longRatio > 0.20 {
                excessiveGlued = true
            }
        }

        return FragmentEvaluation(
            report: report,
            readableAlnumCount: alnumCount,
            hasExcessiveGluedWords: excessiveGlued
        )
    }

    private static func readabilityScore(eval: FragmentEvaluation, fragmentCount: Int) -> Double {
        guard fragmentCount > 0, eval.report.totalCharacters > 0 else { return -1000.0 }
        var score = Double(eval.readableAlnumCount)
        score -= eval.report.corruptedRatio * 500.0
        score -= eval.report.degenerateBoundsRatio * 120.0
        if eval.hasExcessiveGluedWords {
            score -= 200.0
        }
        if eval.report.shouldFallbackToOCR {
            score -= 300.0
        }
        return score
    }

    /// Secondary 回退层（单页探测预算上限严格封顶 `64` 次，超预算后使用行矩形顺延/换行估算为其余词继续发射片段，绝不截断页面）。
    private static func extractWordFragmentsViaPDFKitSecondary(
        page: PDFPage,
        pageBounds: CGRect,
        pageIndex: Int,
        probeBudget: Int
    ) -> [RawTextFragment] {
        guard let rawText = page.string, !rawText.isEmpty else { return [] }
        let nsText = rawText as NSString
        let total = nsText.length
        var fragments: [RawTextFragment] = []
        var remainingBudget = probeBudget
        var tokenStart: Int?

        let defaultLeftX = pageBounds.minX + 36.0
        var lastLineAnchorX = defaultLeftX
        var cursorX = defaultLeftX
        var cursorY = max(pageBounds.minY + 24.0, pageBounds.maxY - 48.0)
        var estLineHeight: CGFloat = 12.0
        var pendingLineBreak = false

        func flushToken(endIndex: Int, followedBySpace: Bool, endedByNewline: Bool) {
            guard let start = tokenStart, endIndex > start else {
                tokenStart = nil
                if endedByNewline { pendingLineBreak = true }
                return
            }
            tokenStart = nil

            let range = NSRange(location: start, length: endIndex - start)
            let tokenText = nsText.substring(with: range)
            if remainingBudget > 0 {
                remainingBudget -= 1
                if let selection = page.selection(for: range) {
                    let lineSelections = selection.selectionsByLine()
                    let effectiveSelections = lineSelections.isEmpty ? [selection] : lineSelections
                    var emittedAny = false
                    for (idx, lineSel) in effectiveSelections.enumerated() {
                        let rect = lineSel.bounds(for: page)
                        let rawPiece = (lineSel.string ?? tokenText).trimmingCharacters(in: .newlines)
                        let piece = DocumentTextExtractor.normalizeLigaturesPreservingSymbols(rawPiece)
                        guard !piece.isEmpty, !rect.isNull, !rect.isEmpty else { continue }
                        let trailingSpace = (idx == effectiveSelections.count - 1) ? followedBySpace : false
                        fragments.append(
                            RawTextFragment(
                                pageIndex: pageIndex,
                                text: piece,
                                bounds: PDFPageRect(rect),
                                followedByWhitespaceInSource: trailingSpace
                            )
                        )
                        emittedAny = true
                        if pendingLineBreak || abs(rect.minY - cursorY) > estLineHeight * 0.5 {
                            lastLineAnchorX = min(lastLineAnchorX, rect.minX)
                        }
                        cursorX = rect.maxX + (trailingSpace ? 3.5 : 0.0)
                        cursorY = rect.minY
                        estLineHeight = max(8.0, min(28.0, rect.height))
                    }
                    if emittedAny {
                        pendingLineBreak = endedByNewline
                        return
                    }
                }
            }

            // 预算耗尽或 selection 返回空时，基于最近有效行框顺延/换行估算矩形，保证后半页全文完整提取
            let cleanPiece = DocumentTextExtractor.normalizeLigaturesPreservingSymbols(tokenText).trimmingCharacters(in: .newlines)
            guard !cleanPiece.isEmpty else {
                if endedByNewline { pendingLineBreak = true }
                return
            }
            let estWidth = max(4.0, CGFloat(cleanPiece.count) * max(4.5, estLineHeight * 0.46))
            if pendingLineBreak || (cursorX + estWidth > pageBounds.maxX - 18.0) {
                cursorX = lastLineAnchorX
                cursorY = max(pageBounds.minY + 8.0, cursorY - estLineHeight * 1.32)
            }
            let estRect = CGRect(
                x: min(cursorX, max(pageBounds.minX, pageBounds.maxX - estWidth)),
                y: cursorY,
                width: estWidth,
                height: estLineHeight
            )
            fragments.append(
                RawTextFragment(
                    pageIndex: pageIndex,
                    text: cleanPiece,
                    bounds: PDFPageRect(estRect),
                    followedByWhitespaceInSource: followedBySpace
                )
            )
            cursorX = estRect.maxX + (followedBySpace ? 3.5 : 0.0)
            pendingLineBreak = endedByNewline
        }

        var idx = 0
        while idx < total {
            let clusterRange = nsText.rangeOfComposedCharacterSequence(at: idx)
            let clusterStr = nsText.substring(with: clusterRange)
            let allSpace = !clusterStr.unicodeScalars.isEmpty && clusterStr.unicodeScalars.allSatisfy(DocumentTextExtractor.isExtendedWhitespace)
            let hasNewline = clusterStr.unicodeScalars.contains { CharacterSet.newlines.contains($0) }

            if allSpace {
                flushToken(endIndex: idx, followedBySpace: !hasNewline, endedByNewline: hasNewline)
            } else if tokenStart == nil {
                tokenStart = idx
            }
            idx = max(idx + 1, clusterRange.location + clusterRange.length)
        }
        flushToken(endIndex: total, followedBySpace: false, endedByNewline: false)
        return fragments
    }
}

// MARK: - Public Facade & Post-Processing

/// 混合文字提取服务：通过后台 `PageExtractionPipeline` 执行纯 `Sendable` 提取、48 页 LRU 缓存与视口调度，
/// 并向既有同步/异步调用方保持完全向后兼容的 `@MainActor` 门面接口。
@MainActor
public final class DocumentTextExtractor {
    private let ocrService: any OCRRecognizing
    private let pipeline = PageExtractionPipeline()

    public init(ocrService: any OCRRecognizing = VisionOCRService()) {
        self.ocrService = ocrService
    }

    /// 兼容现有签名：为给定 `PDFDocument` 提取单页文本层（内存创建无 URL 的测试文档会转成轻量化 `Data` 送入后台隔离流水线）。
    public func pageTextLayer(
        for document: PDFDocument,
        documentFingerprint: String,
        pageIndex: Int,
        recognitionLanguages: [String] = ["en-US", "zh-Hans"],
        forceOCR: Bool = false,
        diagnostics: DiagnosticsTracker? = nil
    ) async -> PageTextLayer? {
        guard pageIndex >= 0, pageIndex < document.pageCount else { return nil }

        let source: PDFExtractionSource
        let sourcePageIndex: Int
        let isSinglePageSlice: Bool
        if let docURL = document.documentURL, FileManager.default.isReadableFile(atPath: docURL.path) {
            source = .url(docURL)
            sourcePageIndex = pageIndex
            isSinglePageSlice = false
        } else if document.pageCount <= 4, let docData = document.dataRepresentation() {
            source = .data(docData)
            sourcePageIndex = pageIndex
            isSinglePageSlice = false
        } else if let page = document.page(at: pageIndex), let pageData = page.dataRepresentation {
            source = .data(pageData)
            sourcePageIndex = 0
            isSinglePageSlice = true
        } else if let docData = document.dataRepresentation() {
            source = .data(docData)
            sourcePageIndex = pageIndex
            isSinglePageSlice = false
        } else {
            return nil
        }

        let output = await pipeline.extractPage(
            source: source,
            documentFingerprint: documentFingerprint,
            logicalPageIndex: pageIndex,
            sourcePageIndex: sourcePageIndex,
            isSinglePageSlice: isSinglePageSlice,
            recognitionLanguages: recognitionLanguages,
            forceOCR: forceOCR,
            ocrService: ocrService,
            priority: .userInitiated
        )
        if let layer = output.layer {
            diagnostics?.recordExtraction(source: layer.sourceKind, didInvokeOCR: output.didInvokeOCR)
        }
        return output.layer
    }

    /// 纯 `Sendable` 源入口（推荐给后台视口与异步阅读管线直接调用，完全零主线程 `PDFDocument` 访问）。
    public func pageTextLayer(
        for source: PDFExtractionSource,
        documentFingerprint: String,
        pageIndex: Int,
        recognitionLanguages: [String] = ["en-US", "zh-Hans"],
        forceOCR: Bool = false,
        priority: TaskPriority = .userInitiated,
        diagnostics: DiagnosticsTracker? = nil
    ) async -> PageTextLayer? {
        let output = await pipeline.extractPage(
            source: source,
            documentFingerprint: documentFingerprint,
            logicalPageIndex: pageIndex,
            sourcePageIndex: pageIndex,
            recognitionLanguages: recognitionLanguages,
            forceOCR: forceOCR,
            ocrService: ocrService,
            priority: priority
        )
        if let layer = output.layer {
            diagnostics?.recordExtraction(source: layer.sourceKind, didInvokeOCR: output.didInvokeOCR)
        }
        return output.layer
    }

    /// 预取当前页相邻视口 `[centerPage - 1, centerPage + 1]`，并取消超出视口半径 `2` 页的过期请求。
    public func prefetchPages(
        around centerPage: Int,
        totalPageCount: Int,
        source: PDFExtractionSource,
        documentFingerprint: String,
        recognitionLanguages: [String] = ["en-US", "zh-Hans"]
    ) {
        let pipelineRef = pipeline
        let ocrRef = ocrService
        Task(priority: .utility) {
            await pipelineRef.prefetchPages(
                around: centerPage,
                totalPageCount: totalPageCount,
                source: source,
                documentFingerprint: documentFingerprint,
                recognitionLanguages: recognitionLanguages,
                ocrService: ocrRef
            )
        }
    }

    public func cancelPendingOutsideViewport(centerPage: Int, radius: Int = 2, documentFingerprint: String) {
        let pipelineRef = pipeline
        Task(priority: .utility) {
            await pipelineRef.cancelPendingOutsideViewport(
                centerPage: centerPage,
                radius: radius,
                documentFingerprint: documentFingerprint
            )
        }
    }

    public func clearCache() {
        let pipelineRef = pipeline
        Task(priority: .utility) {
            await pipelineRef.clearCache()
        }
    }

    public func invalidateCache(documentFingerprint: String, pageIndex: Int) {
        let pipelineRef = pipeline
        Task(priority: .utility) {
            await pipelineRef.invalidate(documentFingerprint: documentFingerprint, pageIndex: pageIndex)
        }
    }

    nonisolated public static func renderPageImage(page: PDFPage, pageBounds: CGRect) -> CGImage? {
        guard pageBounds.width > 1, pageBounds.height > 1 else { return nil }
        let maxDimension: CGFloat = 3600.0
        let baseScale: CGFloat = 3.5
        let scale = min(baseScale, maxDimension / max(pageBounds.width, pageBounds.height))
        let pixelWidth = max(1, Int(pageBounds.width * scale))
        let pixelHeight = max(1, Int(pageBounds.height * scale))

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: pixelWidth,
            height: pixelHeight,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight))
        ctx.scaleBy(x: scale, y: scale)
        ctx.translateBy(x: -pageBounds.minX, y: -pageBounds.minY)
        page.draw(with: .mediaBox, to: ctx)
        return ctx.makeImage()
    }

    /// 1MB 分块流式计算文件完整 SHA256，防止大文件 OOM。
    nonisolated public static func fingerprint(for url: URL) -> String {
        guard let handle = try? FileHandle(forReadingFrom: url) else {
            return url.lastPathComponent
        }
        defer { try? handle.close() }
        var hasher = SHA256()
        let chunkSize = 1_048_576
        while true {
            let chunk: Data
            if #available(iOS 13.4, *) {
                chunk = (try? handle.read(upToCount: chunkSize)) ?? Data()
            } else {
                chunk = handle.readData(ofLength: chunkSize)
            }
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    nonisolated public static func isExtendedWhitespace(_ scalar: UnicodeScalar) -> Bool {
        if CharacterSet.whitespacesAndNewlines.contains(scalar) {
            return true
        }
        switch scalar.value {
        case 0x00A0, 0x1680, 0x2000...0x200B, 0x202F, 0x205F, 0x3000, 0xFEFF:
            return true
        default:
            return false
        }
    }

    /// 仅展开常见印刷连字（ﬁ/ﬂ/ﬀ/ﬃ/ﬄ 等），把 PUA 项目符号标准化为 `•`，并完整保留全部数学符号、引号、括号、标点与数字细节。
    nonisolated public static func normalizeLigaturesPreservingSymbols(_ text: String) -> String {
        text
            .replacingOccurrences(of: "\u{FB00}", with: "ff")
            .replacingOccurrences(of: "\u{FB01}", with: "fi")
            .replacingOccurrences(of: "\u{FB02}", with: "fl")
            .replacingOccurrences(of: "\u{FB03}", with: "ffi")
            .replacingOccurrences(of: "\u{FB04}", with: "ffl")
            .replacingOccurrences(of: "\u{FB05}", with: "st")
            .replacingOccurrences(of: "\u{FB06}", with: "st")
            .replacingOccurrences(of: "\u{F0B7}", with: "•")
            .replacingOccurrences(of: "\u{F0A7}", with: "▪")
            .replacingOccurrences(of: "\u{F0A8}", with: "◦")
            .replacingOccurrences(of: "\u{F020}", with: " ")
            .replacingOccurrences(of: "\u{F0D8}", with: "➢")
            .replacingOccurrences(of: "\u{F0FC}", with: "✓")
            .replacingOccurrences(of: "\u{200B}", with: "")
            .replacingOccurrences(of: "\u{FEFF}", with: "")
    }

    /// 统一后处理管道（原生文字层与 OCR 共用）：展开连字、切分项目符号与数字粘连、并按词典 DP 拆分破损无空格长串及单行连字符右半粘连。
    /// - Parameter allowShortDictionarySplitting: OCR 传 `true` 以拆分 6–16 字符粘连词（如 `Bookinga`、`theworld`）；
    ///   原生文字层（Tier 1/2）传 `false`，仅拆分 `> 16` 字符的真正无空格长串，保护未收录数学/专业长词（如 `Trigonometric`、`extrema`、`antiderivative`）。
    nonisolated public static func postProcessExtractedFragments(
        _ fragments: [RawTextFragment],
        dictionaryService: DictionaryDatabaseService = .shared,
        allowShortDictionarySplitting: Bool = true
    ) -> [RawTextFragment] {
        var out: [RawTextFragment] = []
        out.reserveCapacity(fragments.count)
        for frag in fragments {
            let normalized = normalizeLigaturesPreservingSymbols(frag.text).trimmingCharacters(in: .newlines)
            guard !normalized.isEmpty else { continue }
            let base = RawTextFragment(
                pageIndex: frag.pageIndex,
                text: normalized,
                bounds: frag.bounds,
                followedByWhitespaceInSource: frag.followedByWhitespaceInSource,
                style: frag.style
            )
            let prevFrag = out.last
            let prevEndedHyphen = prevFrag?.text.hasSuffix("-") == true
                || prevFrag?.text.hasSuffix("\u{00AD}") == true
            if prevEndedHyphen, let prevFrag {
                // 仅当上一以连字符结尾的片段与当前片段处于同一视觉行且左右相邻（如 "Short-" + "answerquestions"）
                // 时才考虑拆分右半未知超长粘连串；跨行断词（如行尾 "repre-" + 下行 "sentation"）绝不拆分，完整留给 TextNormalizer 合并。
                let pr = prevFrag.bounds.cgRect
                let cr = base.bounds.cgRect
                let yTol = max(6.0, min(pr.height, cr.height) * 0.70)
                let isSameLineAdjacent = abs(pr.midY - cr.midY) <= yTol && cr.minX >= pr.minX
                if isSameLineAdjacent && shouldSplitAfterHyphenFragment(
                    normalized,
                    dictionaryService: dictionaryService,
                    allowShortDictionarySplitting: allowShortDictionarySplitting
                ) {
                    for piece in splitMixedBoundaryTokens(base) {
                        out.append(contentsOf: splitGluedASCIITokenIfNeeded(
                            piece,
                            dictionaryService: dictionaryService,
                            allowShortDictionarySplitting: allowShortDictionarySplitting
                        ))
                    }
                } else {
                    out.append(base)
                }
            } else {
                for piece in splitMixedBoundaryTokens(base) {
                    out.append(contentsOf: splitGluedASCIITokenIfNeeded(
                        piece,
                        dictionaryService: dictionaryService,
                        allowShortDictionarySplitting: allowShortDictionarySplitting
                    ))
                }
            }
        }
        return out
    }

    nonisolated private static func shouldSplitAfterHyphenFragment(
        _ text: String,
        dictionaryService: DictionaryDatabaseService,
        allowShortDictionarySplitting: Bool = true
    ) -> Bool {
        let punctSet = CharacterSet(charactersIn: "()[]{},.;:!?'\"“”‘’")
        let core = text.trimmingCharacters(in: punctSet)
        guard core.count >= 10 else { return false }
        let scalars = Array(core.unicodeScalars)
        // 若右半段含内部大写或数字边界（如 `answerQuestions` / `Unit1and2`），允许交由边界/DP 拆分
        let isPureASCIIAlpha = scalars.allSatisfy { (0x0041...0x005A).contains($0.value) || (0x0061...0x007A).contains($0.value) }
        if !isPureASCIIAlpha {
            return splitBoundaryGroups(in: core, trailingSpaceAtEnd: false).count > 1
        }
        guard allowShortDictionarySplitting || core.count > 16 else { return false }
        guard !dictionaryService.exactWordSegmentationMeta(core).exists else { return false }
        guard let ranges = splitASCIIWordRangesIfGlued(
            core,
            dictionaryService: dictionaryService,
            allowShortDictionarySplitting: allowShortDictionarySplitting
        ), ranges.count >= 2 else {
            return false
        }
        let chars = Array(core.lowercased())
        let segments = ranges.map { String(chars[$0]) }
        // 高置信拆分校验：避免误切带罕见后缀的单个长词，要求切分词段无非法单字母碎片且至少 2 段为常见/学术词
        guard segments.allSatisfy({ $0.count >= 2 || $0 == "a" || $0 == "i" }) else { return false }
        let confidentCount = segments.filter { seg in
            coreHighFrequencyWords.contains(seg) || dictionaryService.exactWordSegmentationMeta(seg).hasAcademic
        }.count
        return confidentCount >= 2
    }

    /// 供 `VisionOCRService` 等协同引擎直接复用词典 DP 拆词范围判定。
    nonisolated public static func splitGluedASCIIWordRanges(
        _ text: String,
        dictionaryService: DictionaryDatabaseService = .shared
    ) -> [Range<Int>]? {
        splitASCIIWordRangesIfGlued(text, dictionaryService: dictionaryService)
    }

    /// 切分常见 OCR / 表格 PDF / TeX 无空格文字层粘连边界，保留合法小数、缩写、撇号缩写与连字符复合词。
    nonisolated public static func splitMixedBoundaryTokens(_ fragment: RawTextFragment) -> [RawTextFragment] {
        let text = fragment.text
        let groups = splitBoundaryGroups(in: text, trailingSpaceAtEnd: fragment.followedByWhitespaceInSource)
        guard groups.count > 1 else { return [fragment] }

        let totalRect = fragment.bounds.cgRect
        let totalCount = max(1, text.count)
        var consumed = 0
        var out: [RawTextFragment] = []
        out.reserveCapacity(groups.count)
        for (idx, g) in groups.enumerated() {
            let len = g.text.count
            let fStart = CGFloat(consumed) / CGFloat(totalCount)
            let fEnd = CGFloat(consumed + len) / CGFloat(totalCount)
            consumed += len
            let subRect = CGRect(
                x: totalRect.minX + totalRect.width * fStart,
                y: totalRect.minY,
                width: max(1.0, totalRect.width * (fEnd - fStart)),
                height: totalRect.height
            )
            let isLast = (idx == groups.count - 1)
            out.append(RawTextFragment(
                pageIndex: fragment.pageIndex,
                text: g.text,
                bounds: PDFPageRect(subRect),
                followedByWhitespaceInSource: isLast ? fragment.followedByWhitespaceInSource : g.trailedBySpace,
                style: fragment.style
            ))
        }
        return out
    }

    nonisolated private static let boundaryBullets: Set<Character> = ["•", "▪", "◦", "●", "‣", "➢", "✓"]
    nonisolated private static let boundarySplitPunct: Set<Character> = [":", ";", ",", "!", "?", "(", ")", "[", "]", "{", "}", "|", "/", "=", "+", "—", "–", "“", "”", "‘", "\"", "<", ">"]
    nonisolated private static let boundaryClosingTrailSpacePunct: Set<Character> = [":", ";", ",", "!", "?", ")", "]", "}"]
    nonisolated private static let boundaryKeywordsBeforeDigit: Set<String> = [
        "part", "unit", "chapter", "section", "page", "fig", "figure",
        "table", "reading", "listening", "speaking", "task", "test"
    ]

    nonisolated private static let connectorWordsBetweenDigits: Set<String> = [
        "and", "or", "to", "of", "in", "on", "at", "for", "by", "from", "with"
    ]

    nonisolated private static func splitBoundaryGroups(in text: String, trailingSpaceAtEnd: Bool) -> [(text: String, trailedBySpace: Bool)] {
        guard text.count >= 2 else { return [(text, trailingSpaceAtEnd)] }
        let chars = Array(text)
        let n = chars.count
        var groups: [(text: String, trailedBySpace: Bool)] = []
        var cur = ""

        for i in 0..<n {
            let ch = chars[i]
            let prev: Character? = i > 0 ? chars[i - 1] : nil
            let next: Character? = (i + 1 < n) ? chars[i + 1] : nil

            if boundaryBullets.contains(ch) {
                if !cur.isEmpty {
                    groups.append((cur, true))
                    cur = ""
                }
                groups.append((String(ch), true))
                continue
            }

            if boundarySplitPunct.contains(ch) {
                if !cur.isEmpty {
                    groups.append((cur, false))
                    cur = ""
                }
                let trail = boundaryClosingTrailSpacePunct.contains(ch)
                    && (next.map { !boundarySplitPunct.contains($0) && $0 != "." } ?? false)
                groups.append((String(ch), trail))
                continue
            }

            if ch == "." {
                if prev?.isNumber == true && next?.isNumber == true {
                    cur.append(ch)
                    continue
                }
                if cur.count == 1, cur.first?.isLetter == true, next?.isLetter == true, i + 2 < n, chars[i + 2] == "." {
                    cur.append(ch)
                    continue
                }
                if !cur.isEmpty {
                    groups.append((cur, false))
                    cur = ""
                }
                let trail = (next.map { $0.isLetter || $0.isNumber } ?? false)
                groups.append((".", trail))
                continue
            }

            if let prev, !cur.isEmpty {
                let digitToUpperWord: Bool = {
                    guard prev.isNumber, ch.isUppercase else { return false }
                    let rem = chars[i...].prefix(while: \.isLetter)
                    return rem.count >= 2
                }()
                let digitToBridgedLowerWord: Bool = {
                    guard prev.isNumber, ch.isLowercase else { return false }
                    let rem = chars[i...].prefix(while: \.isLetter)
                    guard rem.count >= 2 else { return false }
                    let word = String(rem).lowercased()
                    let afterLettersIdx = i + rem.count
                    let followedByDigit = afterLettersIdx < n && chars[afterLettersIdx].isNumber
                    return followedByDigit && connectorWordsBetweenDigits.contains(word)
                }()
                let wordToDigit: Bool = {
                    guard prev.isLetter, ch.isNumber else { return false }
                    let leadLetters = cur.reversed().prefix(while: \.isLetter)
                    let lowerLead = String(leadLetters.reversed()).lowercased()
                    return boundaryKeywordsBeforeDigit.contains(lowerLead)
                        || connectorWordsBetweenDigits.contains(lowerLead)
                }()
                if digitToUpperWord || digitToBridgedLowerWord || wordToDigit {
                    groups.append((cur, true))
                    cur = String(ch)
                    continue
                }
            }
            cur.append(ch)
        }
        if !cur.isEmpty {
            groups.append((cur, trailingSpaceAtEnd))
        }
        return groups
    }

    nonisolated private static let nonWordAffixes: Set<String> = [
        "tion", "sion", "ment", "ness", "able", "ible", "ing", "ed", "er", "est",
        "ity", "ous", "ive", "ful", "less", "pre", "sub", "non", "trans", "dis", "mis", "un", "re"
    ]

    nonisolated private static let validTwoLetterEnglishWords: Set<String> = [
        "am", "an", "as", "at", "be", "by", "do", "go", "he", "hi", "if", "in", "is", "it",
        "me", "my", "no", "of", "on", "or", "ox", "pi", "so", "to", "up", "us", "we", "vs", "id"
    ]

    nonisolated private static let coreHighFrequencyWords: Set<String> = [
        "the", "and", "for", "that", "this", "with", "you", "not", "are", "from", "have", "one",
        "all", "were", "when", "can", "there", "use", "using", "your", "how", "said", "each",
        "she", "which", "their", "time", "will", "way", "about", "many", "then", "them", "write",
        "would", "like", "these", "her", "long", "make", "thing", "see", "him", "two", "has",
        "look", "more", "day", "could", "come", "did", "number", "most", "people", "over", "know",
        "water", "than", "call", "first", "who", "may", "down", "side", "been", "now", "find",
        "any", "new", "work", "part", "take", "get", "place", "places", "made", "live", "where",
        "after", "back", "little", "only", "round", "man", "year", "came", "show", "every", "good",
        "give", "our", "under", "name", "very", "through", "just", "form", "forms", "great",
        "think", "say", "help", "low", "line", "much", "mean", "before", "move", "right", "old",
        "too", "same", "tell", "does", "set", "three", "want", "air", "well", "also", "play",
        "small", "end", "put", "home", "read", "hand", "large", "add", "even", "land", "here",
        "must", "big", "high", "such", "follow", "act", "why", "ask", "change", "light", "kind",
        "off", "need", "house", "try", "again", "point", "world", "near", "build", "self", "into",
        "between", "above", "below", "area", "net", "axis", "list", "pick", "book", "booking",
        "table", "city", "straight", "function", "produces", "triangle", "triangles", "geometric",
        "formula", "interval", "signed", "vector", "integral", "value", "values", "limit", "limits",
        "rate", "graph", "slope", "curve", "base", "height", "thus", "equal", "sum", "both", "let",
        "since", "given", "found", "shown", "total", "real", "left", "next", "last", "page", "unit",
        "note", "notes", "task", "test", "step", "data", "case", "type", "true", "false", "open",
        "free", "less", "still", "while", "during", "until", "without", "within", "across", "along",
        "around", "against", "toward", "towards", "among", "upon", "per", "via", "onto", "because",
        "although", "though", "answer", "questions", "short", "flow", "chart", "completion"
    ]

    nonisolated private static let camelBoundaryRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: "[A-Z]+(?=[A-Z][a-z]|$)|[A-Z]?[a-z]+"
    )

    /// 对纯 ASCII 字母串做词典学术频次加权 DP 拆分（或超长驼峰标题切分），返回各词在 `text` 内的字符索引区间。
    nonisolated private static func splitASCIIWordRangesIfGlued(
        _ text: String,
        dictionaryService: DictionaryDatabaseService,
        allowShortDictionarySplitting: Bool = true
    ) -> [Range<Int>]? {
        let minLen = allowShortDictionarySplitting ? 6 : 17
        guard text.count >= minLen, text.count <= 400 else { return nil }
        let scalars = Array(text.unicodeScalars)
        guard scalars.allSatisfy({ (0x0041...0x005A).contains($0.value) || (0x0061...0x007A).contains($0.value) }) else {
            return nil
        }
        let chars = Array(text)
        if chars.allSatisfy(\.isUppercase) { return nil }
        let hasInternalUpper = chars.dropFirst().contains(where: \.isUppercase)
        if hasInternalUpper {
            guard let regex = camelBoundaryRegex else { return nil }
            let ns = text as NSString
            let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
            guard matches.count >= 2 else { return nil }

            // 短驼峰品牌/专名（<= 16，如 OpenStax / PDFKit / YouTube / GitHub）若不含“可再拆的粘连子段”，保持原样；
            // 但对于如 BookingaRoom（12 字符，其中 "Bookinga" 不在词典且可被 DP 拆为 "Booking"+"a"，"Room" 在词典）允许拆分！
            if text.count <= 16 {
                guard allowShortDictionarySplitting else { return nil }
                if dictionaryService.exactWordSegmentationMeta(text).exists {
                    return nil
                }
                var subExpanded: [Range<Int>] = []
                var totalLen = 0
                var hasGluedSubchunk = false
                var allPartsValid = true
                for m in matches {
                    totalLen += m.range.length
                    let chunkStart = m.range.location
                    let chunk = ns.substring(with: m.range)
                    if let subRanges = splitLowerOrTitleCaseASCII(
                        chunk,
                        dictionaryService: dictionaryService,
                        allowShortDictionarySplitting: allowShortDictionarySplitting
                    ) {
                        hasGluedSubchunk = true
                        for sr in subRanges {
                            subExpanded.append((chunkStart + sr.lowerBound)..<(chunkStart + sr.upperBound))
                        }
                    } else {
                        let lowerChunk = chunk.lowercased()
                        let isValidKnown = dictionaryService.exactWordSegmentationMeta(lowerChunk).exists
                            || coreHighFrequencyWords.contains(lowerChunk)
                        if !isValidKnown {
                            allPartsValid = false
                            break
                        }
                        subExpanded.append(chunkStart..<(chunkStart + m.range.length))
                    }
                }
                if totalLen == text.count && hasGluedSubchunk && allPartsValid && subExpanded.count >= 2,
                   isHighQualitySegmentSplit(subExpanded, in: text) {
                    return subExpanded
                }
                return nil
            }

            var totalLen = 0
            var expanded: [Range<Int>] = []
            for m in matches {
                totalLen += m.range.length
                let chunkStart = m.range.location
                let chunk = ns.substring(with: m.range)
                if let subRanges = splitLowerOrTitleCaseASCII(
                    chunk,
                    dictionaryService: dictionaryService,
                    allowShortDictionarySplitting: allowShortDictionarySplitting
                ) {
                    for sr in subRanges {
                        expanded.append((chunkStart + sr.lowerBound)..<(chunkStart + sr.upperBound))
                    }
                } else {
                    expanded.append(chunkStart..<(chunkStart + m.range.length))
                }
            }
            if totalLen == text.count && expanded.count >= 2 && isHighQualitySegmentSplit(expanded, in: text) {
                return expanded
            }
            return nil
        }
        guard let ranges = splitLowerOrTitleCaseASCII(
            text,
            dictionaryService: dictionaryService,
            allowShortDictionarySplitting: allowShortDictionarySplitting
        ), isHighQualitySegmentSplit(ranges, in: text) else {
            return nil
        }
        return ranges
    }

    nonisolated private static let commonCorePrepositionsAndGlue: Set<String> = [
        "of", "to", "in", "on", "at", "by", "as", "is", "it", "be", "an", "or", "if", "us", "we"
    ]

    nonisolated private static let protectedDerivativePrefixes: Set<String> = [
        "anti", "extra", "tri", "semi", "multi", "inter", "super", "under", "over", "counter", "sub", "pre"
    ]

    /// 质量保护：防止未收录长词（如 `Trigonometric` / `extrema` / `antiderivative`）被 DP 误切成连续短碎片（`Tri go no metric` / `ext rem a` / `ant i derivative`）。
    nonisolated private static func isHighQualitySegmentSplit(_ ranges: [Range<Int>], in text: String) -> Bool {
        guard ranges.count >= 2 else { return false }
        let rawChars = Array(text)
        let lowerChars = Array(text.lowercased())
        let segments = ranges.map { String(lowerChars[$0]) }

        // 单字母碎片仅允许 "a" 或原串为大写的 "I"
        for (idx, r) in ranges.enumerated() where r.count == 1 {
            let seg = segments[idx]
            if seg == "a" { continue }
            if seg == "i" && r.lowerBound < rawChars.count && rawChars[r.lowerBound] == "I" { continue }
            return false
        }

        if segments.count >= 3 {
            func isTrustedShortGlue(_ seg: String) -> Bool {
                coreHighFrequencyWords.contains(seg) || commonCorePrepositionsAndGlue.contains(seg) || seg == "a"
            }

            let shortSegments = segments.filter { $0.count <= 3 }
            let nonGlueShortCount = shortSegments.filter { !isTrustedShortGlue($0) }.count

            // 禁止出现 >= 2 个非高频/非虚词短碎片，或同时存在多个 <=3 碎片且含不可信短碎片
            if nonGlueShortCount >= 2 { return false }
            if nonGlueShortCount >= 1 && shortSegments.count >= 2 { return false }

            // 禁止连续 <= 3 字符碎片把词根/派生前缀拆散（如 tri+go+no、ext+rem+a、ant+i）
            for k in 0..<(segments.count - 1) {
                let s1 = segments[k]
                let s2 = segments[k + 1]
                if s1.count <= 3 && s2.count <= 3 {
                    if protectedDerivativePrefixes.contains(s1 + s2) {
                        return false
                    }
                    if !isTrustedShortGlue(s1) || !isTrustedShortGlue(s2) {
                        return false
                    }
                }
            }
            if segments.count >= 4 {
                for k in 0..<(segments.count - 2) {
                    if segments[k].count <= 3 && segments[k + 1].count <= 3 && segments[k + 2].count <= 3 {
                        let allCore = [segments[k], segments[k + 1], segments[k + 2]].allSatisfy { isTrustedShortGlue($0) }
                        if !allCore { return false }
                    }
                }
            }

            let longCount = segments.filter { $0.count >= 4 }.count
            if longCount * 2 < segments.count && nonGlueShortCount >= 1 {
                return false
            }
        }
        return true
    }

    nonisolated private static func splitLowerOrTitleCaseASCII(
        _ text: String,
        dictionaryService: DictionaryDatabaseService,
        allowShortDictionarySplitting: Bool = true
    ) -> [Range<Int>]? {
        let minLen = allowShortDictionarySplitting ? 6 : 17
        guard text.count >= minLen, text.count <= 400 else { return nil }
        if dictionaryService.exactWordSegmentationMeta(text).exists {
            return nil
        }
        let rawChars = Array(text)
        let lowerChars = Array(text.lowercased())
        let n = lowerChars.count
        let inf = -1_000_000_000.0
        var dp = [Double](repeating: inf, count: n + 1)
        var back = [Int](repeating: -1, count: n + 1)
        dp[0] = 0.0

        for i in 1...n {
            let maxLen = min(i, 22)
            for len in 1...maxLen {
                let start = i - len
                guard dp[start] > inf * 0.5 else { continue }
                let piece = String(lowerChars[start..<i])
                if nonWordAffixes.contains(piece) { continue }

                let score: Double
                if len == 1 {
                    guard piece == "a" || (piece == "i" && rawChars[start] == "I") else { continue }
                    score = 2.0
                } else if len == 2 {
                    guard validTwoLetterEnglishWords.contains(piece) else { continue }
                    guard dictionaryService.exactWordSegmentationMeta(piece).exists else { continue }
                    score = 12.0
                } else {
                    let meta = dictionaryService.exactWordSegmentationMeta(piece)
                    guard meta.exists else { continue }
                    let acadBonus = meta.hasAcademic ? 18.0 : -6.0
                    if coreHighFrequencyWords.contains(piece) {
                        score = Double(len * len) + 14.0 + acadBonus
                    } else {
                        var s = Double(len * len) - 2.0 + acadBonus + Double(meta.domainCount) * 3.0
                        if len == 3 && !meta.hasAcademic && meta.glossLength < 12 {
                            s -= 8.0
                        }
                        score = s
                    }
                }

                let cand = dp[start] + score
                if cand > dp[i] {
                    dp[i] = cand
                    back[i] = start
                }
            }
        }

        guard dp[n] > inf * 0.5 else { return nil }
        var ranges: [Range<Int>] = []
        var cur = n
        while cur > 0 {
            let prev = back[cur]
            guard prev >= 0 else { return nil }
            ranges.append(prev..<cur)
            cur = prev
        }
        ranges.reverse()
        guard ranges.count >= 2 else { return nil }

        let singleCount = ranges.filter { $0.count == 1 }.count
        if singleCount > max(1, ranges.count / 2) { return nil }
        if singleCount > 0 {
            let maxOtherWordLen = ranges.filter { $0.count > 1 }.map(\.count).max() ?? 0
            if maxOtherWordLen < 3 { return nil }
        }
        return ranges
    }

    /// 兜底防粘连拆分：
    /// 1. 处理单行/单 Token 内连字符右半部分粘连（如 `Short-answerquestions` -> `Short-answer` + `questions`，同时完整保留 `x-axis` / `well-known`）；
    /// 2. 结合词典学术频次加权 DP 拆分破损无空格长串，保留首尾标点细节与驼峰专名。
    nonisolated public static func splitGluedASCIITokenIfNeeded(
        _ fragment: RawTextFragment,
        dictionaryService: DictionaryDatabaseService = .shared,
        allowShortDictionarySplitting: Bool = true
    ) -> [RawTextFragment] {
        let raw = fragment.text
        let minRawLen = allowShortDictionarySplitting ? 6 : 10
        guard raw.count >= minRawLen, raw.count <= 420 else { return [fragment] }
        let punctSet = CharacterSet(charactersIn: "()[]{},.;:!?'\"“”‘’")
        let scalars = Array(raw.unicodeScalars)
        var leadCount = 0
        while leadCount < scalars.count && punctSet.contains(scalars[leadCount]) { leadCount += 1 }
        var trailCount = 0
        while trailCount < (scalars.count - leadCount) && punctSet.contains(scalars[scalars.count - 1 - trailCount]) { trailCount += 1 }
        let coreScalars = Array(scalars[leadCount..<(scalars.count - trailCount)])
        let leadText = String(String.UnicodeScalarView(scalars[0..<leadCount]))
        let trailText = String(String.UnicodeScalarView(scalars[(scalars.count - trailCount)..<scalars.count]))
        let text = String(String.UnicodeScalarView(coreScalars))

        // 检查同一 Token 内部连字符复合词的右半部分粘连（绝不干扰跨行 `repre-` + `sentation` 断词合并）
        if let hyphenResult = splitHyphenatedTokenIfRightGlued(
            coreText: text,
            leadText: leadText,
            trailText: trailText,
            leadCount: leadCount,
            trailCount: trailCount,
            totalScalarCount: scalars.count,
            fragment: fragment,
            dictionaryService: dictionaryService,
            allowShortDictionarySplitting: allowShortDictionarySplitting
        ) {
            return hyphenResult
        }

        guard let ranges = splitASCIIWordRangesIfGlued(
            text,
            dictionaryService: dictionaryService,
            allowShortDictionarySplitting: allowShortDictionarySplitting
        ) else {
            return [fragment]
        }

        let chars = Array(text)
        let totalRect = fragment.bounds.cgRect
        let totalLen = max(1, scalars.count)
        var result: [RawTextFragment] = []
        result.reserveCapacity(ranges.count + 2)
        if !leadText.isEmpty {
            let w = totalRect.width * (CGFloat(leadCount) / CGFloat(totalLen))
            result.append(RawTextFragment(
                pageIndex: fragment.pageIndex,
                text: leadText,
                bounds: PDFPageRect(x: totalRect.minX, y: totalRect.minY, width: max(1.0, w), height: totalRect.height),
                followedByWhitespaceInSource: false,
                style: fragment.style
            ))
        }
        for (idx, r) in ranges.enumerated() {
            let word = String(chars[r])
            let fStart = CGFloat(leadCount + r.lowerBound) / CGFloat(totalLen)
            let fEnd = CGFloat(leadCount + r.upperBound) / CGFloat(totalLen)
            let subRect = CGRect(
                x: totalRect.minX + totalRect.width * fStart,
                y: totalRect.minY,
                width: max(1.0, totalRect.width * (fEnd - fStart)),
                height: totalRect.height
            )
            let isLast = (idx == ranges.count - 1)
            result.append(RawTextFragment(
                pageIndex: fragment.pageIndex,
                text: word,
                bounds: PDFPageRect(subRect),
                followedByWhitespaceInSource: isLast ? (trailText.isEmpty ? fragment.followedByWhitespaceInSource : false) : true,
                style: fragment.style
            ))
        }
        if !trailText.isEmpty {
            let fStart = CGFloat(scalars.count - trailCount) / CGFloat(totalLen)
            let subRect = CGRect(
                x: totalRect.minX + totalRect.width * fStart,
                y: totalRect.minY,
                width: max(1.0, totalRect.width * (1.0 - fStart)),
                height: totalRect.height
            )
            result.append(RawTextFragment(
                pageIndex: fragment.pageIndex,
                text: trailText,
                bounds: PDFPageRect(subRect),
                followedByWhitespaceInSource: fragment.followedByWhitespaceInSource,
                style: fragment.style
            ))
        }
        return result
    }

    /// 针对同一行内包含 `-` 的独立合并 token（如 `Short-answerquestions`），保留合法 `x-axis` / `well-known`，
    /// 仅当右段长度 `>= 10` 且不在词库中但可被词典 DP 拆为多词时，拆出 `Short-answer` + `questions`。
    nonisolated private static func splitHyphenatedTokenIfRightGlued(
        coreText: String,
        leadText: String,
        trailText: String,
        leadCount: Int,
        trailCount: Int,
        totalScalarCount: Int,
        fragment: RawTextFragment,
        dictionaryService: DictionaryDatabaseService,
        allowShortDictionarySplitting: Bool = true
    ) -> [RawTextFragment]? {
        guard let lastHyphenIdx = coreText.lastIndex(of: "-"),
              lastHyphenIdx > coreText.startIndex,
              coreText.index(after: lastHyphenIdx) < coreText.endIndex else {
            return nil
        }

        let leftPrefix = String(coreText[...lastHyphenIdx]) // 含 '-'，例如 "Short-"
        let rightPart = String(coreText[coreText.index(after: lastHyphenIdx)...])
        let minRightLen = allowShortDictionarySplitting ? 10 : 17
        guard rightPart.count >= minRightLen,
              rightPart.unicodeScalars.allSatisfy({ (0x0041...0x005A).contains($0.value) || (0x0061...0x007A).contains($0.value) }),
              !dictionaryService.exactWordSegmentationMeta(rightPart).exists,
              let rightRanges = splitASCIIWordRangesIfGlued(
                  rightPart,
                  dictionaryService: dictionaryService,
                  allowShortDictionarySplitting: allowShortDictionarySplitting
              ),
              rightRanges.count >= 2 else {
            return nil
        }

        let rightChars = Array(rightPart)
        let firstRightWord = String(rightChars[rightRanges[0]])
        let combinedFirst = leftPrefix + firstRightWord

        let totalRect = fragment.bounds.cgRect
        let totalLen = max(1, totalScalarCount)
        var out: [RawTextFragment] = []

        if !leadText.isEmpty {
            let w = totalRect.width * (CGFloat(leadCount) / CGFloat(totalLen))
            out.append(RawTextFragment(
                pageIndex: fragment.pageIndex,
                text: leadText,
                bounds: PDFPageRect(x: totalRect.minX, y: totalRect.minY, width: max(1.0, w), height: totalRect.height),
                followedByWhitespaceInSource: false,
                style: fragment.style
            ))
        }

        let firstLen = combinedFirst.count
        let f0Start = CGFloat(leadCount) / CGFloat(totalLen)
        let f0End = CGFloat(leadCount + firstLen) / CGFloat(totalLen)
        out.append(RawTextFragment(
            pageIndex: fragment.pageIndex,
            text: combinedFirst,
            bounds: PDFPageRect(
                x: totalRect.minX + totalRect.width * f0Start,
                y: totalRect.minY,
                width: max(1.0, totalRect.width * (f0End - f0Start)),
                height: totalRect.height
            ),
            followedByWhitespaceInSource: true,
            style: fragment.style
        ))

        let leftPrefixLen = leftPrefix.count
        for idx in 1..<rightRanges.count {
            let r = rightRanges[idx]
            let word = String(rightChars[r])
            let fStart = CGFloat(leadCount + leftPrefixLen + r.lowerBound) / CGFloat(totalLen)
            let fEnd = CGFloat(leadCount + leftPrefixLen + r.upperBound) / CGFloat(totalLen)
            let isLast = (idx == rightRanges.count - 1)
            out.append(RawTextFragment(
                pageIndex: fragment.pageIndex,
                text: word,
                bounds: PDFPageRect(
                    x: totalRect.minX + totalRect.width * fStart,
                    y: totalRect.minY,
                    width: max(1.0, totalRect.width * (fEnd - fStart)),
                    height: totalRect.height
                ),
                followedByWhitespaceInSource: isLast ? (trailText.isEmpty ? fragment.followedByWhitespaceInSource : false) : true,
                style: fragment.style
            ))
        }

        if !trailText.isEmpty {
            let fStart = CGFloat(totalScalarCount - trailCount) / CGFloat(totalLen)
            out.append(RawTextFragment(
                pageIndex: fragment.pageIndex,
                text: trailText,
                bounds: PDFPageRect(
                    x: totalRect.minX + totalRect.width * fStart,
                    y: totalRect.minY,
                    width: max(1.0, totalRect.width * (1.0 - fStart)),
                    height: totalRect.height
                ),
                followedByWhitespaceInSource: fragment.followedByWhitespaceInSource,
                style: fragment.style
            ))
        }

        return out
    }
}
