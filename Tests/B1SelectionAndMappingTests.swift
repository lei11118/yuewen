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

    func testNativePDFWithPUABulletsStaysNativeAndForceOCRWorks() async throws {
        // 1. PUA 项目符号（\u{F0B7} / \u{F0A7}）绝不得被误判为乱码
        let bulleted = "\u{F0B7} Flow-chart completion \u{F0B7} Short-answer questions \u{F0A7} Note completion"
        let bulletReport = PageTextReliabilityEvaluator.evaluate(
            text: bulleted,
            characterBounds: Array(repeating: CGRect(x: 40, y: 100, width: 8, height: 12), count: bulleted.unicodeScalars.count),
            hasRasterContentHint: false
        )
        XCTAssertFalse(bulletReport.shouldFallbackToOCR, "含 Word/Symbol PUA 项目符号的原生 PDF 不得误触发 OCR")

        // 2. 构造原生 PDF（含大量项目符号），验证默认直读原生层（OCR 调用 0 次），且 forceOCR = true 才会触发 OCR
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 612, height: 792))
        let pdfData = renderer.pdfData { ctx in
            ctx.beginPage()
            let attrs: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 14)]
            "\u{F0B7} Pick from a list\n\u{F0B7} Table completion\n\u{F0B7} Labelling a diagram".draw(
                in: CGRect(x: 50, y: 80, width: 450, height: 200),
                withAttributes: attrs
            )
        }
        let doc = try XCTUnwrap(PDFDocument(data: pdfData))
        let spyOCR = SpyOCRService(stubText: "FORCED HIGH PRECISION OCR")
        let extractor = DocumentTextExtractor(ocrService: spyOCR)
        let diag = DiagnosticsTracker()

        let rawNativeLayer = await extractor.pageTextLayer(for: doc, documentFingerprint: "pua-native", pageIndex: 0, diagnostics: diag)
        let nativeLayer = try XCTUnwrap(rawNativeLayer)
        XCTAssertEqual(nativeLayer.sourceKind, .nativePDF)
        XCTAssertEqual(diag.ocrInvocationCount, 0)
        let callsBeforeForce = await spyOCR.callCount
        XCTAssertEqual(callsBeforeForce, 0)

        let rawForcedLayer = await extractor.pageTextLayer(for: doc, documentFingerprint: "pua-native", pageIndex: 0, forceOCR: true, diagnostics: diag)
        let forcedLayer = try XCTUnwrap(rawForcedLayer)
        XCTAssertEqual(forcedLayer.sourceKind, .visionOCR)
        let callsAfterForce = await spyOCR.callCount
        XCTAssertEqual(callsAfterForce, 1)
    }

    func testOCRMixedBoundariesAndGluedTablePhrasesSplitCleanly() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("yuewen_v86_glue_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let dict = DictionaryDatabaseService(workingDirectory: tempDir)

        func process(_ s: String) -> String {
            let frag = RawTextFragment(pageIndex: 0, text: s, bounds: PDFPageRect(x: 50, y: 500, width: 160, height: 12))
            return DocumentTextExtractor.postProcessExtractedFragments([frag], dictionaryService: dict)
                .map(\.text)
                .joined(separator: " ")
        }

        XCTAssertEqual(process("Pickfromalist"), "Pick from a list")
        XCTAssertEqual(process("1Greatplacestobe"), "1 Great places to be")
        XCTAssertEqual(process("Bookinga"), "Booking a")
        XCTAssertEqual(process("Tablecompletion"), "Table completion")
        XCTAssertEqual(process("Part1"), "Part 1")
        XCTAssertEqual(process("theworld"), "the world")
        XCTAssertEqual(process("•Tablecompletion"), "• Table completion")
        XCTAssertEqual(process("\u{F0B7}Formcompletion"), "• Form completion")
        // 合法数字缩写与专名不得误拆
        XCTAssertEqual(process("75dt"), "75dt")
        XCTAssertEqual(process("2nd"), "2nd")
        XCTAssertEqual(process("OpenStax"), "OpenStax")
    }

    func testThreeColumnTableReadingOrderAndLongContextClipping() throws {
        let frags = [
            // Row 1 across 3 columns
            RawTextFragment(pageIndex: 0, text: "Reading1", bounds: PDFPageRect(x: 30, y: 700, width: 90, height: 12)),
            RawTextFragment(pageIndex: 0, text: "Listening1", bounds: PDFPageRect(x: 230, y: 700, width: 90, height: 12)),
            RawTextFragment(pageIndex: 0, text: "Speaking1", bounds: PDFPageRect(x: 430, y: 700, width: 90, height: 12)),
            // Row 2 across 3 columns
            RawTextFragment(pageIndex: 0, text: "Reading2", bounds: PDFPageRect(x: 30, y: 675, width: 90, height: 12)),
            RawTextFragment(pageIndex: 0, text: "Listening2", bounds: PDFPageRect(x: 230, y: 675, width: 90, height: 12)),
            RawTextFragment(pageIndex: 0, text: "Speaking2", bounds: PDFPageRect(x: 430, y: 675, width: 90, height: 12))
        ]
        let layer = TextNormalizer.buildPageTextLayer(pageIndex: 0, sourceKind: .nativePDF, fragments: frags, pageWidth: 612)
        let r2 = try XCTUnwrap(layer.normalizedText.range(of: "Reading2")?.lowerBound)
        let l1 = try XCTUnwrap(layer.normalizedText.range(of: "Listening1")?.lowerBound)
        let l2 = try XCTUnwrap(layer.normalizedText.range(of: "Listening2")?.lowerBound)
        let s1 = try XCTUnwrap(layer.normalizedText.range(of: "Speaking1")?.lowerBound)
        XCTAssertLessThan(r2, l1, "三栏表格必须按列完整读取：第 1 列全部行在第 2 列之前")
        XCTAssertLessThan(l2, s1, "三栏表格必须按列完整读取：第 2 列全部行在第 3 列之前")

        // 无句号密集目录页：上下文必须截断至合理长度且不腰斩单词
        let denseTOC = Array(repeating: "Table completion Listening practice Speaking skills Vocabulary notes", count: 8).joined(separator: " ")
        let tocFrag = [RawTextFragment(pageIndex: 0, text: denseTOC, bounds: PDFPageRect(x: 40, y: 500, width: 500, height: 120))]
        let tocLayer = TextNormalizer.buildPageTextLayer(pageIndex: 0, sourceKind: .nativePDF, fragments: tocFrag, pageWidth: 612)
        let targetNS = (tocLayer.normalizedText as NSString).range(of: "Vocabulary")
        XCTAssertNotEqual(targetNS.location, NSNotFound)
        let sel = try XCTUnwrap(RangeSelectionEngine().selectNormalizedRange(UTF16Range(targetNS), granularity: .word, in: tocLayer, documentFingerprint: "toc"))
        XCTAssertLessThanOrEqual(sel.contextSentence.count, 240, "无句号长表格页不得把半页文本全部灌入上下文")
        XCTAssertTrue(sel.contextSentence.contains("Vocabulary"))
    }

    func testOpenStaxGluedNativeClauseWithPunctuationAndHoverNoGibberish() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("yuewen_v87_glue_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let dict = DictionaryDatabaseService(workingDirectory: tempDir)

        func process(_ s: String) -> String {
            let frag = RawTextFragment(pageIndex: 0, text: s, bounds: PDFPageRect(x: 50, y: 500, width: 320, height: 12))
            return DocumentTextExtractor.postProcessExtractedFragments([frag], dictionaryService: dict)
                .map(\.text)
                .joined(separator: " ")
        }

        // OpenStax Calculus Vol 1 p.534 实测故障样本：冒号与超长粘连词句
        XCTAssertEqual(
            process("Thefunctionproducesastraightlinethatformstwotriangles:onefrom"),
            "The function produces a straight line that forms two triangles : one from"
        )
        XCTAssertEqual(process("Usingthegeometricformula"), "Using the geometric formula")
        XCTAssertEqual(process("fortheareaofatriangle,"), "for the area of a triangle ,")
        XCTAssertEqual(process("(Figure5.19)."), "( Figure 5.19 ) .")
        XCTAssertEqual(process("Findthenetsignedareabetweenthefunction"), "Find the net signed area between the function")
        XCTAssertEqual(process("overtheinterval"), "over the interval")
        XCTAssertEqual(process("holidayapartment"), "holiday apartment")
        XCTAssertEqual(process("TableOfContentsListeningPractice"), "Table Of Contents Listening Practice")
        XCTAssertEqual(process("line.Using"), "line . Using")
        XCTAssertEqual(process("OpenStax"), "OpenStax")
        XCTAssertEqual(process("PDFKit"), "PDFKit")
        XCTAssertEqual(process("we're"), "we're")
        XCTAssertEqual(process("x-axis"), "x-axis")
        XCTAssertEqual(process("5.19"), "5.19")

        // 验证 TextNormalizer 重建后的标准空格排版与原 PDF 印刷一致
        let frags = DocumentTextExtractor.postProcessExtractedFragments(
            [RawTextFragment(pageIndex: 0, text: "Thefunctionproducesastraightlinethatformstwotriangles:onefrom", bounds: PDFPageRect(x: 50, y: 500, width: 360, height: 12))],
            dictionaryService: dict
        )
        let layer = TextNormalizer.buildPageTextLayer(pageIndex: 0, sourceKind: .nativePDF, fragments: frags, pageWidth: 612)
        XCTAssertTrue(layer.normalizedText.contains("The function produces a straight line that forms two triangles: one from"), "Actual: \(layer.normalizedText)")

        // 验证 HoverLookupEngine 绝不把未拆粘连长串音译成「斯埃弗尤恩克」垃圾字符
        let hoverGloss = HoverLookupEngine.dualMeanings(
            for: "Thefunctionproducesastraightlinethatformstwotriangles",
            contextSentence: "",
            dictionaryPack: .general,
            dictionaryService: dict
        )
        XCTAssertFalse(hoverGloss.contextMeaning.contains("斯埃弗"), "不得输出伪音译乱码：\(hoverGloss.contextMeaning)")
        XCTAssertFalse(hoverGloss.dictionarySummary.contains("斯埃弗"), "不得输出伪音译乱码：\(hoverGloss.dictionarySummary)")
    }
}
