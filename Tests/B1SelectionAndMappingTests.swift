import PDFKit
import XCTest
@testable import YuewenPrototype

private actor SpyOCRService: OCRRecognizing {
    private(set) var callCount: Int = 0
    private let stubText: String

    init(stubText: String = "SCANNED PDF PAGE VISION OCR TEST") {
        self.stubText = stubText
    }

    func recognizeImage(
        _ cgImage: CGImage,
        pageBounds: CGRect,
        pageIndex: Int,
        languages: [String]
    ) async throws -> [RawTextFragment] {
        callCount += 1
        return [
            RawTextFragment(
                pageIndex: pageIndex,
                text: stubText,
                bounds: PDFPageRect(x: 48, y: 650, width: 320, height: 24)
            )
        ]
    }
}

@MainActor
final class B1SelectionAndMappingTests: XCTestCase {

    private func fixtureURL(named name: String, ext: String = "pdf") throws -> URL {
        let url = Bundle.main.url(forResource: name, withExtension: ext, subdirectory: "Fixtures")
            ?? Bundle.main.url(forResource: name, withExtension: ext)
        return try XCTUnwrap(url, "Missing fixture \(name).\(ext)")
    }

    func testUTF16ToSwiftIndexWithCombiningAndEmoji() {
        let sample = "Cafe\u{0301} 🚀 bank"
        // "🚀" 在 UTF-16 中占 2 个代码单元（偏移 6..8）
        let rocketRange = UTF16Range(location: 6, length: 2)
        XCTAssertEqual(rocketRange.substring(in: sample), "🚀")

        // 无论落在基础字符 'e'（偏移 3）还是组合重音符 '\u{0301}'（偏移 4），都必须完整对齐到组合字符 "e\u{0301}"
        let baseOnly = UTF16Range(location: 3, length: 1)
        let alignedBase = baseOnly.toSwiftRange(in: sample)
        XCTAssertNotNil(alignedBase)
        if let alignedBase {
            XCTAssertEqual(String(sample[alignedBase]), "e\u{0301}")
        }

        let midCombining = UTF16Range(location: 4, length: 1)
        let aligned = midCombining.toSwiftRange(in: sample)
        XCTAssertNotNil(aligned)
        if let aligned {
            XCTAssertEqual(String(sample[aligned]), "e\u{0301}")
        }
    }

    func testTwoColumnReadingOrderRestoration() async throws {
        let url = try fixtureURL(named: "two_column_academic")
        let doc = try XCTUnwrap(PDFDocument(url: url))
        let extractor = DocumentTextExtractor()
        let diag = DiagnosticsTracker()

        let rawLayer = await extractor.pageTextLayer(for: doc, documentFingerprint: "two-col", pageIndex: 0, diagnostics: diag)
        let layer = try XCTUnwrap(rawLayer)

        XCTAssertEqual(layer.sourceKind, .nativePDF)
        XCTAssertEqual(diag.ocrInvocationCount, 0)

        let leftIdx = try XCTUnwrap(layer.normalizedText.range(of: "multi-column academic papers")?.lowerBound, "normalized=[\(layer.normalizedText)]")
        let rightHeaderIdx = try XCTUnwrap(layer.normalizedText.range(of: "2. Experimental Setup")?.lowerBound, "normalized=[\(layer.normalizedText)]")
        XCTAssertLessThan(leftIdx, rightHeaderIdx, "左栏内容必须整体排在右栏标题之前")
    }

    func testCleanPDFHyphenJoinAndMultiLineBoundsSelection() async throws {
        let url = try fixtureURL(named: "clean_single_column")
        let doc = try XCTUnwrap(PDFDocument(url: url))
        let extractor = DocumentTextExtractor()
        let diag = DiagnosticsTracker()
        let selector = RangeSelectionEngine()

        let rawLayer = await extractor.pageTextLayer(for: doc, documentFingerprint: "clean", pageIndex: 0, diagnostics: diag)
        let layer = try XCTUnwrap(rawLayer)

        XCTAssertEqual(layer.sourceKind, .nativePDF)
        XCTAssertEqual(diag.ocrInvocationCount, 0)
        XCTAssertTrue(layer.normalizedText.contains("representation"), "跨行连字符 repre- + sentation 应规范化为 representation，实际 normalized=[\(layer.normalizedText)] reading=[\(layer.readingText)]")

        let nsNorm = layer.normalizedText as NSString
        let wordRange = nsNorm.range(of: "representation")
        XCTAssertNotEqual(wordRange.location, NSNotFound)

        let selection = try XCTUnwrap(
            selector.selectNormalizedRange(UTF16Range(wordRange), granularity: .word, in: layer, documentFingerprint: "clean")
        )
        XCTAssertEqual(selection.selectedNormalizedText, "representation")
        XCTAssertGreaterThanOrEqual(selection.pageBounds.count, 2, "跨行合并词必须反向映射并高亮上下两行对应的 PDF 矩形")
    }

    func testCleanPDFWordTapSelectionAccuracyExceeds98Percent() async throws {
        let url = try fixtureURL(named: "clean_single_column")
        let doc = try XCTUnwrap(PDFDocument(url: url))
        let extractor = DocumentTextExtractor()
        let selector = RangeSelectionEngine()

        let rawLayer = await extractor.pageTextLayer(for: doc, documentFingerprint: "clean-acc", pageIndex: 0)
        let layer = try XCTUnwrap(rawLayer)

        let letterRuns = layer.originalRuns.filter { run in
            let trimmed = run.text.trimmingCharacters(in: .punctuationCharacters)
            return trimmed.count >= 3 && trimmed.allSatisfy(\.isLetter) && !run.text.hasSuffix("-")
        }
        XCTAssertGreaterThan(letterRuns.count, 20)

        var hits = 0
        for run in letterRuns {
            let center = PDFPagePoint(x: run.bounds.cgRect.midX, y: run.bounds.cgRect.midY)
            if let sel = selector.select(at: center, granularity: .word, in: layer, documentFingerprint: "clean-acc") {
                let expected = run.text.trimmingCharacters(in: .punctuationCharacters)
                if sel.selectedNormalizedText.localizedCaseInsensitiveContains(expected) {
                    hits += 1
                }
            }
        }
        let accuracy = Double(hits) / Double(letterRuns.count)
        XCTAssertGreaterThanOrEqual(accuracy, 0.98, "干净 PDF 单词点选准确率未达到 98%（实测 \(accuracy)）")
    }

    func testScannedPDFTriggersOCRAndCachesWithoutRepeat() async throws {
        let url = try fixtureURL(named: "scanned_image_only")
        let doc = try XCTUnwrap(PDFDocument(url: url))
        let spyOCR = SpyOCRService()
        let extractor = DocumentTextExtractor(ocrService: spyOCR)
        let diag = DiagnosticsTracker()

        let rawLayer1 = await extractor.pageTextLayer(for: doc, documentFingerprint: "scanned", pageIndex: 0, diagnostics: diag)
        let layer1 = try XCTUnwrap(rawLayer1)
        XCTAssertEqual(layer1.sourceKind, .visionOCR)
        XCTAssertEqual(diag.ocrInvocationCount, 1)
        let callsAfterFirst = await spyOCR.callCount
        XCTAssertEqual(callsAfterFirst, 1)
        XCTAssertTrue(layer1.normalizedText.contains("SCANNED"))

        // 第二次读取同一页必须直接命中提取缓存，不重复执行 OCR
        _ = await extractor.pageTextLayer(for: doc, documentFingerprint: "scanned", pageIndex: 0, diagnostics: diag)
        XCTAssertEqual(diag.ocrInvocationCount, 1)
        let callsAfterSecond = await spyOCR.callCount
        XCTAssertEqual(callsAfterSecond, 1)
    }

    func testRealVisionOCRServiceExecutesOnBitmapPage() async throws {
        let url = try fixtureURL(named: "scanned_image_only")
        let doc = try XCTUnwrap(PDFDocument(url: url))
        let page = try XCTUnwrap(doc.page(at: 0))
        let pageBounds = page.bounds(for: .mediaBox)
        let cgImage = try XCTUnwrap(DocumentTextExtractor.renderPageImage(page: page, pageBounds: pageBounds))

        let realService = VisionOCRService()
        let fragments = try await realService.recognizeImage(cgImage, pageBounds: pageBounds, pageIndex: 0)
        XCTAssertFalse(fragments.isEmpty, "真实 VisionOCRService 在苹果芯片环境下应识别出位图文字")
    }

    func testReliabilityEvaluatorThresholdsAndGarbledFallback() async throws {
        let cleanReport = PageTextReliabilityEvaluator.evaluate(
            text: "Normal English academic text with sufficient length.",
            characterBounds: Array(repeating: CGRect(x: 10, y: 10, width: 8, height: 12), count: 52),
            hasRasterContentHint: false
        )
        XCTAssertFalse(cleanReport.shouldFallbackToOCR)

        let corruptedReport = PageTextReliabilityEvaluator.evaluate(
            text: "Valid \u{FFFD}\u{FFFD}\u{FFFD}\u{E001}\u{FFFD} text",
            characterBounds: Array(repeating: CGRect(x: 10, y: 10, width: 8, height: 12), count: 16),
            hasRasterContentHint: false
        )
        XCTAssertTrue(corruptedReport.shouldFallbackToOCR)

        let url = try fixtureURL(named: "garbled_cmap")
        let doc = try XCTUnwrap(PDFDocument(url: url))
        let spyOCR = SpyOCRService(stubText: "RECOVERED GARBLED TEXT")
        let extractor = DocumentTextExtractor(ocrService: spyOCR)
        let diag = DiagnosticsTracker()
        let rawLayer = await extractor.pageTextLayer(for: doc, documentFingerprint: "garbled", pageIndex: 0, diagnostics: diag)
        let layer = try XCTUnwrap(rawLayer)
        XCTAssertEqual(layer.sourceKind, .visionOCR)
        XCTAssertEqual(diag.ocrInvocationCount, 1)
    }

    func testLocalPDFImporterCopiesToSandboxAndSurvivesSourceDeletion() async throws {
        let sourceBundleURL = try fixtureURL(named: "clean_single_column")
        let tempRoot = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("yuewen_import_test_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let externalCopy = tempRoot.appendingPathComponent("external_sample.pdf")
        try FileManager.default.copyItem(at: sourceBundleURL, to: externalCopy)

        let sandboxDir = tempRoot.appendingPathComponent("ImportedPDFs", isDirectory: true)
        let record = try LocalPDFImporter.importPDF(from: externalCopy, destinationDirectory: sandboxDir)

        // 模拟外部临时文件或安全作用域失效：立刻删除源文件
        try FileManager.default.removeItem(at: externalCopy)

        XCTAssertEqual(record.displayName, "external_sample.pdf")
        XCTAssertEqual(record.pageCount, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: record.localURL.path))

        let reopened = try XCTUnwrap(PDFDocument(url: record.localURL))
        let extractor = DocumentTextExtractor()
        let rawLayer = await extractor.pageTextLayer(for: reopened, documentFingerprint: record.fingerprint, pageIndex: 0)
        let layer = try XCTUnwrap(rawLayer)
        XCTAssertTrue(layer.normalizedText.contains("Cross-Language Reading"))
    }

    func testPDFGluedTextWithoutSpacesPreservesWordsPunctuationAndSymbols() throws {
        // 1. 连字展开且保留符号
        XCTAssertEqual(
            DocumentTextExtractor.normalizeLigaturesPreservingSymbols("\u{FB01}rst \u{FB02}ow (Figure 5.20). 75dt = 150 | we\u{2019}re"),
            "first flow (Figure 5.20). 75dt = 150 | we\u{2019}re"
        )

        // 2. 兜底词典 DP 拆分：无间隙粘连长串准确拆开并保留末尾标点，驼峰专名与真实长词保持原样
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("yuewen_glue_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let dict = DictionaryDatabaseService(workingDirectory: tempDir)

        let glued = RawTextFragment(
            pageIndex: 0,
            text: "velocityofanobject.",
            bounds: PDFPageRect(x: 50, y: 500, width: 140, height: 12),
            followedByWhitespaceInSource: false
        )
        let split = DocumentTextExtractor.splitGluedASCIITokenIfNeeded(glued, dictionaryService: dict)
        XCTAssertEqual(split.map(\.text), ["velocity", "of", "an", "object", "."])

        let proper = RawTextFragment(pageIndex: 0, text: "OpenStax", bounds: PDFPageRect(x: 50, y: 520, width: 60, height: 12))
        XCTAssertEqual(DocumentTextExtractor.splitGluedASCIITokenIfNeeded(proper, dictionaryService: dict).map(\.text), ["OpenStax"])

        let realWord = RawTextFragment(pageIndex: 0, text: "disambiguation", bounds: PDFPageRect(x: 50, y: 540, width: 90, height: 12))
        XCTAssertEqual(DocumentTextExtractor.splitGluedASCIITokenIfNeeded(realWord, dictionaryService: dict).map(\.text), ["disambiguation"])

        // 3. TextNormalizer：宽字母/标点边界按字高双基准准确插入空格，不给紧贴标点插多余空格
        let frags = [
            RawTextFragment(pageIndex: 0, text: "Chapter", bounds: PDFPageRect(x: 40, y: 700, width: 42, height: 12), followedByWhitespaceInSource: false),
            RawTextFragment(pageIndex: 0, text: "5", bounds: PDFPageRect(x: 85.2, y: 700, width: 7, height: 12), followedByWhitespaceInSource: false),
            RawTextFragment(pageIndex: 0, text: "|", bounds: PDFPageRect(x: 95.5, y: 700, width: 3, height: 12), followedByWhitespaceInSource: false),
            RawTextFragment(pageIndex: 0, text: "Integration", bounds: PDFPageRect(x: 102, y: 700, width: 58, height: 12), followedByWhitespaceInSource: false),
            RawTextFragment(pageIndex: 0, text: "(", bounds: PDFPageRect(x: 40, y: 675, width: 4, height: 12), followedByWhitespaceInSource: false),
            RawTextFragment(pageIndex: 0, text: "Figure", bounds: PDFPageRect(x: 44.2, y: 675, width: 34, height: 12), followedByWhitespaceInSource: false),
            RawTextFragment(pageIndex: 0, text: "5.20", bounds: PDFPageRect(x: 81.5, y: 675, width: 22, height: 12), followedByWhitespaceInSource: false),
            RawTextFragment(pageIndex: 0, text: ")", bounds: PDFPageRect(x: 103.8, y: 675, width: 4, height: 12), followedByWhitespaceInSource: false),
            RawTextFragment(pageIndex: 0, text: ".", bounds: PDFPageRect(x: 108.0, y: 675, width: 3, height: 12), followedByWhitespaceInSource: false),
            RawTextFragment(pageIndex: 0, text: "75dt", bounds: PDFPageRect(x: 120, y: 650, width: 24, height: 12), followedByWhitespaceInSource: false),
            RawTextFragment(pageIndex: 0, text: "=", bounds: PDFPageRect(x: 147.2, y: 650, width: 8, height: 12), followedByWhitespaceInSource: false),
            RawTextFragment(pageIndex: 0, text: "150.", bounds: PDFPageRect(x: 158.5, y: 650, width: 22, height: 12), followedByWhitespaceInSource: false)
        ]
        let layer = TextNormalizer.buildPageTextLayer(pageIndex: 0, sourceKind: .nativePDF, fragments: frags, pageWidth: 612)
        XCTAssertTrue(layer.normalizedText.contains("Chapter 5 | Integration"), "Actual: \(layer.normalizedText)")
        XCTAssertTrue(layer.normalizedText.contains("(Figure 5.20)."), "Actual: \(layer.normalizedText)")
        XCTAssertTrue(layer.normalizedText.contains("75dt = 150."), "Actual: \(layer.normalizedText)")
    }
}
