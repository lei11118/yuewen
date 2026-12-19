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
        var runs: [OriginalTextRun] = []
        var mappings: [NormalizedMappingEntry] = []
        var cursorUTF16 = 0
        var cursorX: CGFloat = 60

        for tok in tokens {
            let nsLen = (tok as NSString).length
            let box = CGRect(x: cursorX, y: 500, width: CGFloat(nsLen) * 9.0, height: 18)
            let utfRange = UTF16Range(location: cursorUTF16, length: nsLen)
            runs.append(
                OriginalTextRun(
                    pageIndex: 0,
                    text: tok,
                    bounds: PDFPageRect(box),
                    readingRange: utfRange
                )
            )
            mappings.append(
                NormalizedMappingEntry(normalizedRange: utfRange, readingRange: utfRange, isHyphenJoin: false)
            )
            cursorUTF16 += nsLen + 1
            cursorX += CGFloat(nsLen) * 9.0 + 6.0
        }

        let layer = PageTextLayer(
            pageIndex: 0,
            sourceKind: .nativePDF,
            originalRuns: runs,
            readingText: sentence,
            normalizedText: sentence,
            mappingEntries: mappings
        )

        // 1. 悬停识别 "river bank" -> 自动识别为词组搭配，返回 2 个组成词各自的小窗定位 + 整体双轨释义
        let riverMid = PDFPagePoint(x: runs[5].bounds.cgRect.midX, y: runs[5].bounds.cgRect.midY)
        let phraseHit = HoverLookupEngine.resolveHover(at: riverMid, in: layer, documentFingerprint: "hover-test")
        XCTAssertNotNil(phraseHit)
        XCTAssertEqual(phraseHit?.kind, .phrase)
        XCTAssertEqual(phraseHit?.spokenText.lowercased(), "river bank")
        XCTAssertEqual(phraseHit?.wordItems.count, 2)
        if let items = phraseHit?.wordItems, items.count >= 2 {
            XCTAssertNotEqual(items[0].pageRect, items[1].pageRect)
        }
        XCTAssertNotEqual(phraseHit?.contextualTranslation, phraseHit?.dictionaryTranslation)

        // 2. 悬停独立名词 "engineer" -> 返回单词双窗（上语境翻译、下词典翻译）
        let engMid = PDFPagePoint(x: runs[1].bounds.cgRect.midX, y: runs[1].bounds.cgRect.midY)
        let wordHit = HoverLookupEngine.resolveHover(at: engMid, in: layer, documentFingerprint: "hover-test")
        XCTAssertNotNil(wordHit)
        XCTAssertEqual(wordHit?.kind, .singleWord)
        XCTAssertEqual(wordHit?.spokenText, "engineer")
        XCTAssertEqual(wordHit?.wordItems.count, 1)
        XCTAssertFalse(wordHit?.contextualTranslation.isEmpty ?? true)
        XCTAssertFalse(wordHit?.dictionaryTranslation.isEmpty ?? true)

        // 3. 预设多学科离线词典与形态还原：UNIVERSITY / CONTRIBUTING / calculus 不得落回占位符
        let uniGloss = HoverLookupEngine.dualMeanings(for: "UNIVERSITY", contextSentence: "UNIVERSITY OF WISCONSIN")
        XCTAssertTrue(uniGloss.dictionarySummary.contains("大学"), "UNIVERSITY 必须命中内置词典大学释义")
        XCTAssertFalse(uniGloss.contextMeaning.contains("语义指向"))

        let contribGloss = HoverLookupEngine.dualMeanings(for: "CONTRIBUTING", contextSentence: "SENIOR CONTRIBUTING AUTHOR")
        XCTAssertTrue(contribGloss.dictionarySummary.contains("参编") || contribGloss.dictionarySummary.contains("贡献"))

        let calcGloss = HoverLookupEngine.dualMeanings(for: "calculus", contextSentence: "Calculus Volume 1")
        XCTAssertTrue(calcGloss.dictionarySummary.contains("微积分"))

        // 4. 词组 "a lot of"（含单字母词 "a"）：逐词各有独立词典释义且整体返回语境搭配
        let phraseText = "There is a lot of calculus evidence here."
        let pTokens = ["There", "is", "a", "lot", "of", "calculus", "evidence", "here"]
        var pRuns: [OriginalTextRun] = []
        var pMaps: [NormalizedMappingEntry] = []
        var pLoc = 0
        var px: CGFloat = 40
        for t in pTokens {
            let len = (t as NSString).length
            let u = UTF16Range(location: pLoc, length: len)
            pRuns.append(OriginalTextRun(pageIndex: 0, text: t, bounds: PDFPageRect(CGRect(x: px, y: 200, width: CGFloat(len) * 9, height: 18)), readingRange: u))
            pMaps.append(NormalizedMappingEntry(normalizedRange: u, readingRange: u, isHyphenJoin: false))
            pLoc += len + 1
            px += CGFloat(len) * 9 + 6
        }
        let pLayer = PageTextLayer(pageIndex: 0, sourceKind: .nativePDF, originalRuns: pRuns, readingText: phraseText, normalizedText: phraseText, mappingEntries: pMaps)
        let aMid = PDFPagePoint(x: pRuns[2].bounds.cgRect.midX, y: pRuns[2].bounds.cgRect.midY)
        let aLotOfHit = HoverLookupEngine.resolveHover(at: aMid, in: pLayer, documentFingerprint: "a-lot-of")
        XCTAssertEqual(aLotOfHit?.kind, .phrase)
        XCTAssertEqual(aLotOfHit?.spokenText.lowercased(), "a lot of")
        XCTAssertEqual(aLotOfHit?.wordItems.count, 3)
        XCTAssertEqual(aLotOfHit?.wordItems.map(\.word), ["a", "lot", "of"])
        XCTAssertTrue(aLotOfHit?.wordItems.allSatisfy { !$0.shortGloss.isEmpty } ?? false)
        XCTAssertNil(aLotOfHit?.partOfSpeech)
        XCTAssertTrue(aLotOfHit?.wordItems.allSatisfy { $0.partOfSpeech == nil } ?? false)

        // 5. 严格退出校验：笔尖移出词面至空白边距（>5pt）必须立即返回 nil 以隐藏悬窗和外框
        let farWhitespace = PDFPagePoint(x: pRuns.last!.bounds.cgRect.maxX + 16.0, y: pRuns.last!.bounds.cgRect.midY)
        XCTAssertNil(HoverLookupEngine.resolveHover(at: farWhitespace, in: pLayer, documentFingerprint: "a-lot-of"))
    }

    func testMultiDomainSQLiteDictionaryPackSwitchingAndStrictNoiseHygiene() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("yuewen_dict_test_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let dict = DictionaryDatabaseService(workingDirectory: tempDir)
        XCTAssertGreaterThan(dict.totalEntryCount, 200_000, "内置开源英汉多领域词典应已解压挂载（实测 \(dict.totalEntryCount) 词条）")
        XCTAssertGreaterThan(dict.totalLemmaCount, 50_000, "词形还原映射表应正常加载")

        // 验证多专业分库切换对同一词返回各自领域准确释义
        let equityFin = dict.lookup(wordOrPhrase: "equity", pack: .finance)?.packPrimaryMeaning ?? ""
        let equityLaw = dict.lookup(wordOrPhrase: "equity", pack: .law)?.packPrimaryMeaning ?? ""
        XCTAssertTrue(equityFin.contains("权益") || equityFin.contains("股权"))
        XCTAssertTrue(equityLaw.contains("衡平法") || equityLaw.contains("股权"))

        let reservesFin = dict.lookup(wordOrPhrase: "reserves", pack: .finance)?.packPrimaryMeaning ?? ""
        XCTAssertTrue(reservesFin.contains("准备金") || reservesFin.contains("储备"))

        let calculusMed = dict.lookup(wordOrPhrase: "calculus", pack: .medical)?.packPrimaryMeaning ?? ""
        let calculusStem = dict.lookup(wordOrPhrase: "calculus", pack: .stem)?.packPrimaryMeaning ?? ""
        XCTAssertTrue(calculusMed.contains("结石"))
        XCTAssertTrue(calculusStem.contains("微积分"))

        let bankMed = dict.lookup(wordOrPhrase: "bank", pack: .medical)?.packPrimaryMeaning ?? ""
        let bankFin = dict.lookup(wordOrPhrase: "bank", pack: .finance)?.packPrimaryMeaning ?? ""
        XCTAssertTrue(bankMed.contains("库"))
        XCTAssertTrue(bankFin.contains("银行") || bankFin.contains("金融机构"))

        // 验证零非翻译噪音（不得出现 n./v./adj./prep./名词/形容词/介词/固定搭配/可点）
        let testWords = ["bank", "engineer", "contributing", "walked", "reserves", "Wisconsin", "Herman", "a", "the", "of", "ejectments", "pseudosciences", "synchondroses", "disambiguation", "Zorgon"]
        let bannedFragments = ["n.", "v.", "adj.", "adv.", "prep.", "conj.", "abbr.", "prop.", "名词", "形容词", "介词", "动词", "副词", "不定冠词", "定冠词", "固定搭配", "可点", "支持点按", "语义指向", "英文基础", "词项"]

        for w in testWords {
            for pack in [DictionaryPackKind.general, .finance, .computerScience] {
                let res = HoverLookupEngine.dualMeanings(
                    for: w,
                    contextSentence: "The engineer walked near Wisconsin.",
                    dictionaryPack: pack,
                    dictionaryService: dict
                )
                XCTAssertFalse(res.contextMeaning.isEmpty, "\(w) 语境译文不得为空")
                XCTAssertFalse(res.dictionarySummary.isEmpty, "\(w) 词典译文不得为空")
                for bad in bannedFragments {
                    XCTAssertFalse(res.contextMeaning.contains(bad), "\(w) 语境译文包含非翻译杂质 '\(bad)': \(res.contextMeaning)")
                    XCTAssertFalse(res.dictionarySummary.contains(bad), "\(w) 词典译文包含非翻译杂质 '\(bad)': \(res.dictionarySummary)")
                }
            }
        }

        // 验证用户自定义 CSV 词表导入优先覆盖与清空
        let customCSV = "quantum,量子力学专有词条\nequity,自定义股权激励方案\n"
        let importedCount = try dict.importCustomGlossary(data: Data(customCSV.utf8))
        XCTAssertEqual(importedCount, 2)
        XCTAssertEqual(dict.customEntryCount, 2)
        XCTAssertEqual(dict.lookup(wordOrPhrase: "quantum", pack: .general)?.packPrimaryMeaning, "量子力学专有词条")
        XCTAssertEqual(dict.lookup(wordOrPhrase: "equity", pack: .general)?.packPrimaryMeaning, "自定义股权激励方案")
        dict.clearCustomGlossary()
        XCTAssertEqual(dict.customEntryCount, 0)
    }

    func testViewportSentencePreTranslationLRUEvictionAndContextualWordAlignment() {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("yuewen_align_test_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let dict = DictionaryDatabaseService(workingDirectory: tempDir)

        let bankMatch = dict.lookup(wordOrPhrase: "bank", pack: .general)
        XCTAssertNotNil(bankMatch)

        // 1. 同一词 "bank" 依据机器整句译文 T(S) 自动精准对齐不同语境义项
        let riverTrans = ContextualWordAligner.alignWord(
            rawWord: "bank",
            inSentence: "The engineer walked along the river bank at dusk.",
            sentenceTranslation: "那位工程师黄昏时沿着河岸散步。",
            dictionaryMatch: bankMatch,
            pack: .general
        )
        XCTAssertEqual(riverTrans, "河岸")

        let financeTrans = ContextualWordAligner.alignWord(
            rawWord: "bank",
            inSentence: "The central bank stabilizes global credit.",
            sentenceTranslation: "中央银行稳定全球信贷。",
            dictionaryMatch: bankMatch,
            pack: .general
        )
        XCTAssertEqual(financeTrans, "银行")

        // 2. 验证可见视口预译缓存的 LRU 预算上限与离屏页面自动回收
        let dbPath = makeTempDBPath()
        defer { try? FileManager.default.removeItem(atPath: dbPath) }
        let vt = ViewportContextTranslator(cacheStore: TranslationCacheStore(databasePath: dbPath))
        for i in 0..<130 {
            vt.storeTranslationForTesting(
                sentence: "Visible academic sentence number \(i) on page \(i / 10).",
                translation: "第\(i)条可见学术句子译文。",
                documentFingerprint: "doc-lru",
                pageIndex: i / 10
            )
        }
        XCTAssertLessThanOrEqual(vt.cachedSentenceCount, 96, "视口缓存必须遵守 LRU 最大条目上限以控制内存占用")

        let pLayer = PageTextLayer(
            pageIndex: 0,
            sourceKind: .nativePDF,
            originalRuns: [
                OriginalTextRun(pageIndex: 0, text: "Sentence one visible.", bounds: PDFPageRect(x: 40, y: 120, width: 160, height: 20), readingRange: UTF16Range(location: 0, length: 21)),
                OriginalTextRun(pageIndex: 0, text: "Sentence two offscreen.", bounds: PDFPageRect(x: 40, y: 920, width: 180, height: 20), readingRange: UTF16Range(location: 22, length: 23))
            ],
            readingText: "Sentence one visible. Sentence two offscreen.",
            normalizedText: "Sentence one visible. Sentence two offscreen.",
            mappingEntries: [
                NormalizedMappingEntry(normalizedRange: UTF16Range(location: 0, length: 45), readingRange: UTF16Range(location: 0, length: 45))
            ]
        )
        let clipTop = PDFPageRect(x: 0, y: 0, width: 600, height: 300)
        let extracted = ViewportContextTranslator.extractVisibleSentences(
            documentFingerprint: "doc-clip",
            pageIndex: 0,
            layer: pLayer,
            clipRect: clipTop
        )
        XCTAssertEqual(extracted.count, 1)
        XCTAssertTrue(extracted[0].sentence.contains("Sentence one"))
    }

    func testLanguageDetectionAvoidsPolishMisclassificationAndSuppressesUninstalledPairs() async {
        let englishSamples = [
            "Chapter 5 | Integration",
            "velocity of an object",
            "OpenStax Calculus Volume 1",
            "75dt = 150.",
            "Using integral notation, we have"
        ]
        for sample in englishSamples {
            XCTAssertEqual(
                ContextTranslationEngine.detectLanguageCode(for: sample),
                "en",
                "纯 ASCII 英文/公式短句不得误判为波兰语或其他小语种: \(sample)"
            )
        }
        XCTAssertEqual(ContextTranslationEngine.detectLanguageCode(for: "微积分与定积分应用"), "zh-Hans")
        #if canImport(Translation)
        XCTAssertTrue(SystemTranslationBridge.isSamePrimaryLanguage("zh-Hans", "zh"))
        XCTAssertFalse(SystemTranslationBridge.isSamePrimaryLanguage("en", "zh-Hans"))
        let installed = await SystemTranslationBridge.isPairInstalled(sourceLanguage: "en", targetLanguage: "zh-Hans")
        #if targetEnvironment(simulator)
        XCTAssertFalse(installed, "模拟器环境无本地模型权重时必须返回 false，严禁弹出下载提示窗")
        #else
        _ = installed
        #endif
        #endif
    }
}
