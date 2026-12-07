import XCTest
@testable import YuewenPrototype

private actor MockTransportRouter: HTTPTransport {
    typealias Handler = @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)
    private let handler: Handler

    init(handler: @escaping Handler) {
        self.handler = handler
    }

    func perform(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        try await handler(request)
    }
}

@MainActor
final class B2TranslationEngineTests: XCTestCase {

    private func makeTempDBPath() -> String {
        URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("yuewen_test_\(UUID().uuidString).sqlite")
            .path
    }

    func testDeterministicContextExtractionRespectsGranularityAndBudget() {
        let longPara = String(repeating: "Context sentence for memory retrieval practice. ", count: 30)
        let wordSel = PrototypeTextSelection(
            selectionRevision: 1,
            documentFingerprint: "doc",
            pageIndex: 0,
            granularity: .word,
            selectedNormalizedText: "bank",
            selectedReadingText: "bank",
            normalizedRange: UTF16Range(location: 0, length: 4),
            readingRanges: [],
            pageBounds: [],
            contextSentence: "The river bank was muddy.",
            surroundingParagraph: longPara,
            sourceKind: .nativePDF
        )
        XCTAssertEqual(ContextTranslationEngine.extractDeterministicContext(from: wordSel), "The river bank was muddy.")

        let paraSel = PrototypeTextSelection(
            selectionRevision: 2,
            documentFingerprint: "doc",
            pageIndex: 0,
            granularity: .paragraph,
            selectedNormalizedText: longPara,
            selectedReadingText: longPara,
            normalizedRange: UTF16Range(location: 0, length: 20),
            readingRanges: [],
            pageBounds: [],
            contextSentence: "Context sentence.",
            surroundingParagraph: longPara,
            sourceKind: .nativePDF
        )
        XCTAssertLessThanOrEqual(ContextTranslationEngine.extractDeterministicContext(from: paraSel).count, 800)
    }

    func testCacheIsolationAndReadLatencyUnder20ms() async {
        let dbPath = makeTempDBPath()
        defer { try? FileManager.default.removeItem(atPath: dbPath) }

        let store = TranslationCacheStore(databasePath: dbPath)

        let riverKey = TranslationCacheKeyInput(
            selectedText: "bank",
            contextText: "The engineer walked along the river bank.",
            sourceLanguage: "en",
            targetLanguage: "zh-Hans",
            engineID: "openai_compatible",
            modelID: "gpt-4o-mini",
            translationType: "word",
            glossarySignature: ""
        )
        let financeKey = TranslationCacheKeyInput(
            selectedText: "bank",
            contextText: "The central bank adjusted interest rates.",
            sourceLanguage: "en",
            targetLanguage: "zh-Hans",
            engineID: "openai_compatible",
            modelID: "gpt-4o-mini",
            translationType: "word",
            glossarySignature: ""
        )

        await store.write(
            CachedTranslationRecord(primaryTranslation: "河岸", modeRaw: "context_aware", engineDisplayName: "Mock"),
            for: riverKey
        )
        await store.write(
            CachedTranslationRecord(primaryTranslation: "银行", modeRaw: "context_aware", engineDisplayName: "Mock"),
            for: financeKey
        )

        let hitRiver = await store.read(keyInput: riverKey)
        let hitFinance = await store.read(keyInput: financeKey)
        XCTAssertEqual(hitRiver?.primaryTranslation, "河岸")
        XCTAssertEqual(hitFinance?.primaryTranslation, "银行")

        // 测量 60 次持久 SQLite 缓存读取 P95，必须 <= 20ms
        var samplesMs: [Double] = []
        for i in 0..<60 {
            let key = (i % 2 == 0) ? riverKey : financeKey
            let start = CFAbsoluteTimeGetCurrent()
            _ = await store.read(keyInput: key)
            samplesMs.append((CFAbsoluteTimeGetCurrent() - start) * 1000.0)
        }
        let sorted = samplesMs.sorted()
        let p95 = sorted[Int(Double(sorted.count - 1) * 0.95)]
        XCTAssertLessThanOrEqual(p95, 20.0, "持久翻译缓存读取 P95 应 <= 20ms，实测 \(p95)ms")
    }

    func testStaleAsyncRequestIsDiscardedAndNeverOverwritesNewerSelection() async throws {
        let dbPath = makeTempDBPath()
        defer { try? FileManager.default.removeItem(atPath: dbPath) }

        let transport = MockTransportRouter { request in
            let bodyData = request.httpBody ?? Data()
            let bodyStr = String(data: bodyData, encoding: .utf8) ?? ""
            let isFirstSlow = bodyStr.contains("TARGET: slow_word")
            if isFirstSlow {
                try await Task.sleep(nanoseconds: 180_000_000)
            } else {
                try await Task.sleep(nanoseconds: 10_000_000)
            }
            let replyText = isFirstSlow ? "旧词译义" : "新词译义"
            let json = """
            {"choices":[{"message":{"content":"{\\"translation\\":\\"\(replyText)\\"}"}}]}
            """
            let resp = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (Data(json.utf8), resp)
        }

        let engine = ContextTranslationEngine(
            cacheStore: TranslationCacheStore(databasePath: dbPath),
            openAIClient: OpenAICompatibleClient(transport: transport)
        )
        let config = OpenAIAPIConfiguration()

        let req1 = ContextTranslationRequest(
            selectionRevision: 1,
            targetText: "slow_word",
            contextText: "Sentence one.",
            sourceLanguage: "en",
            targetLanguage: "zh-Hans",
            granularity: .word
        )
        let req2 = ContextTranslationRequest(
            selectionRevision: 2,
            targetText: "fast_word",
            contextText: "Sentence two.",
            sourceLanguage: "en",
            targetLanguage: "zh-Hans",
            granularity: .word
        )

        async let firstOutcome = engine.translate(request: req1, engineKind: .openAICompatible, openAIConfig: config, apiKeyOverride: "sk-test")
        try await Task.sleep(nanoseconds: 25_000_000)
        async let secondOutcome = engine.translate(request: req2, engineKind: .openAICompatible, openAIConfig: config, apiKeyOverride: "sk-test")

        let res1 = try? await firstOutcome
        let res2 = try await secondOutcome

        XCTAssertNil(res1, "被新选区取代的旧异步请求必须被取消或丢弃")
        XCTAssertEqual(res2?.primaryTranslation, "新词译义")
        XCTAssertEqual(engine.activeSelectionRevision, 2)
    }

    func testNoSilentEngineSwitchAndSavedVocabSurvivesCachePurge() async throws {
        let dbPath = makeTempDBPath()
        defer { try? FileManager.default.removeItem(atPath: dbPath) }

        let transport = MockTransportRouter { request in
            let json = #"{"choices":[{"message":{"content":"{\"translation\":\"河岸\",\"partOfSpeech\":\"n.\"}"}}]}"#
            let resp = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (Data(json.utf8), resp)
        }

        let engine = ContextTranslationEngine(
            cacheStore: TranslationCacheStore(databasePath: dbPath),
            openAIClient: OpenAICompatibleClient(transport: transport)
        )
        let req = ContextTranslationRequest(
            selectionRevision: 10,
            targetText: "bank",
            contextText: "Along the river bank.",
            sourceLanguage: "en",
            targetLanguage: "zh-Hans",
            granularity: .word
        )

        // 缺少 API Key 时必须明确报错，不得静默切换引擎
        do {
            _ = try await engine.translate(request: req, engineKind: .openAICompatible, openAIConfig: OpenAIAPIConfiguration(), apiKeyOverride: "")
            XCTFail("缺少 API Key 时必须抛出错误")
        } catch OpenAIClientError.missingAPIKey {
            // Expected
        }

        let translated = try await engine.translate(request: req, engineKind: .openAICompatible, openAIConfig: OpenAIAPIConfiguration(), apiKeyOverride: "sk-valid")
        let res = try XCTUnwrap(translated)
        let sel = PrototypeTextSelection(
            selectionRevision: 10,
            documentFingerprint: "doc",
            pageIndex: 0,
            granularity: .word,
            selectedNormalizedText: "bank",
            selectedReadingText: "bank",
            normalizedRange: UTF16Range(location: 0, length: 4),
            readingRanges: [],
            pageBounds: [],
            contextSentence: "Along the river bank.",
            surroundingParagraph: "Along the river bank.",
            sourceKind: .nativePDF
        )
        engine.saveUserTranslation(from: sel, result: res)
        await engine.purgeTemporaryCacheOnly()
        XCTAssertEqual(engine.savedEntries.count, 1, "清理缓存不得删除用户主动保存的词典译文")
    }

    func testTranslationBenchmarkFixtureCoverage() async throws {
        struct BenchmarkCase: Decodable {
            let id: Int
            let target: String
            let context: String
            let expectedSense: String
            let category: String
        }

        let url = Bundle.main.url(forResource: "translation_benchmark", withExtension: "json", subdirectory: "Fixtures")
            ?? Bundle.main.url(forResource: "translation_benchmark", withExtension: "json")
        let resolved = try XCTUnwrap(url, "Missing translation_benchmark.json")
        let cases = try JSONDecoder().decode([BenchmarkCase].self, from: Data(contentsOf: resolved))
        XCTAssertEqual(cases.count, 10)

        let dbPath = makeTempDBPath()
        defer { try? FileManager.default.removeItem(atPath: dbPath) }

        let transport = MockTransportRouter { request in
            let body = String(data: request.httpBody ?? Data(), encoding: .utf8) ?? ""
            XCTAssertTrue(body.contains("TARGET:") && body.contains("CONTEXT:"))
            let json = #"{"choices":[{"message":{"content":"{\"translation\":\"已结合语境译义\",\"senseNote\":\"benchmark-ok\"}"}}]}"#
            let resp = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (Data(json.utf8), resp)
        }

        let engine = ContextTranslationEngine(
            cacheStore: TranslationCacheStore(databasePath: dbPath),
            openAIClient: OpenAICompatibleClient(transport: transport)
        )
        for item in cases {
            let req = ContextTranslationRequest(
                selectionRevision: item.id,
                targetText: item.target,
                contextText: item.context,
                sourceLanguage: "en",
                targetLanguage: "zh-Hans",
                granularity: .word
            )
            let result = try await engine.translate(
                request: req,
                engineKind: .openAICompatible,
                openAIConfig: OpenAIAPIConfiguration(),
                apiKeyOverride: "sk-benchmark"
            )
            XCTAssertEqual(result?.mode, .contextAware)
            XCTAssertEqual(result?.contextText, item.context)
        }
    }

    func testHoverLookupEngineSingleWordDualMeaningsAndPhraseDetection() {
        let sentence = "The engineer walked along the river bank before dusk while observing central bank reserves."
        let tokens = ["The", "engineer", "walked", "along", "the", "river", "bank", "before", "dusk", "while", "observing", "central", "bank", "reserves"]
        var runs: [TextRun] = []
        var cursorUTF16 = 0
        var cursorX: CGFloat = 60

        for tok in tokens {
            let nsLen = (tok as NSString).length
            let box = CGRect(x: cursorX, y: 500, width: CGFloat(nsLen) * 9.0, height: 18)
            runs.append(
                TextRun(
                    id: "\(cursorUTF16)",
                    text: tok,
                    boundingBox: box,
                    readingOrderIndex: runs.count,
                    normalizedRange: UTF16Range(location: cursorUTF16, length: nsLen),
                    readingRange: UTF16Range(location: cursorUTF16, length: nsLen),
                    characterBounds: (0..<nsLen).map { i in
                        CGRect(x: box.minX + CGFloat(i) * 9.0, y: box.minY, width: 9.0, height: 18.0)
                    }
                )
            )
            cursorUTF16 += nsLen + 1
            cursorX += CGFloat(nsLen) * 9.0 + 6.0
        }

        let layer = PageTextLayer(
            documentFingerprint: "hover-test",
            pageIndex: 0,
            sourceKind: .nativePDF,
            normalizedText: sentence,
            readingText: sentence,
            runs: runs,
            normalizedToReadingRuns: runs.map(\.normalizedRange),
            extractionMs: 1.0,
            ocrUsed: false
        )

        // 1. 悬停识别 "river bank" -> 自动识别为词组搭配，返回 2 个组成词各自的小窗定位 + 整体双轨释义
        let riverMid = PDFPagePoint(x: runs[5].boundingBox.midX, y: runs[5].boundingBox.midY)
        let phraseHit = HoverLookupEngine.resolveHover(at: riverMid, in: layer, documentFingerprint: "hover-test")
        XCTAssertNotNil(phraseHit)
        XCTAssertEqual(phraseHit?.kind, .phrase)
        XCTAssertEqual(phraseHit?.spokenText.lowercased(), "river bank")
        XCTAssertEqual(phraseHit?.wordItems.count, 2)
        XCTAssertNotEqual(phraseHit?.wordItems[0].pageRect, phraseHit?.wordItems[1].pageRect)
        XCTAssertNotEqual(phraseHit?.contextualTranslation, phraseHit?.dictionaryTranslation)

        // 2. 悬停独立名词 "engineer" -> 返回单词双窗（上语境翻译、下词典翻译）
        let engMid = PDFPagePoint(x: runs[1].boundingBox.midX, y: runs[1].boundingBox.midY)
        let wordHit = HoverLookupEngine.resolveHover(at: engMid, in: layer, documentFingerprint: "hover-test")
        XCTAssertNotNil(wordHit)
        XCTAssertEqual(wordHit?.kind, .singleWord)
        XCTAssertEqual(wordHit?.spokenText, "engineer")
        XCTAssertEqual(wordHit?.wordItems.count, 1)
        XCTAssertFalse(wordHit?.contextualTranslation.isEmpty ?? true)
        XCTAssertFalse(wordHit?.dictionaryTranslation.isEmpty ?? true)
    }
}
