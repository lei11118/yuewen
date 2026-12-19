import Foundation
import XCTest
@testable import YuewenPrototype

@MainActor
final class R2TranslationAndDictionaryTests: XCTestCase {

    private struct StubDirectProvider: DirectTranslationProvider {
        let reply: String
        func translateDirectly(text: String, sourceLanguage: String, targetLanguage: String) async throws -> String {
            reply
        }
    }

    private func makeTempDir() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("yuewen_r2_test_\(UUID().uuidString)", isDirectory: true)
    }

    // MARK: - 1. 屈折词形投毒修复（direct + lemmas 合并消歧 + 金融专业保真）

    func testInflectedWordsMergeLemmaCoreSensesAndPreserveFinanceDomainTop() async throws {
        let tempDir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let dict = DictionaryDatabaseService(workingDirectory: tempDir)
        await dict.prewarmAsync()

        // 1) booking -> 不得被偏僻词形（"预约演出合同"/"书型模法"）占领首位，应合并原形 book 核心义项
        let booking = try XCTUnwrap(dict.lookup(wordOrPhrase: "booking", pack: .general))
        XCTAssertEqual(booking.resolvedLemma?.lowercased(), "book")
        XCTAssertFalse(booking.packPrimaryMeaning.hasPrefix("预约演出合同"), "booking 首位不得再被冷门义项投毒：\(booking.packPrimaryMeaning)")
        XCTAssertFalse(booking.packPrimaryMeaning.hasPrefix("书型模法"), "booking 首位不得再被冷门义项投毒：\(booking.packPrimaryMeaning)")
        XCTAssertTrue(
            booking.packPrimaryMeaning.contains("预订")
                || booking.packPrimaryMeaning.contains("预定")
                || booking.packPrimaryMeaning.contains("书"),
            "booking 应合并原形 book 常用核心义项，实际=\(booking.packPrimaryMeaning)"
        )

        // 2) produces -> 应合并原形 produce（生产/产生/制作），不被 "过程管理" 覆写
        let produces = try XCTUnwrap(dict.lookup(wordOrPhrase: "produces", pack: .general))
        XCTAssertEqual(produces.resolvedLemma?.lowercased(), "produce")
        XCTAssertFalse(produces.packPrimaryMeaning.hasPrefix("过程管理"), "produces 首位不得被冷门词条覆写：\(produces.packPrimaryMeaning)")
        XCTAssertTrue(
            produces.packPrimaryMeaning.contains("生产")
                || produces.packPrimaryMeaning.contains("产生")
                || produces.packPrimaryMeaning.contains("制造"),
            "produces 应包含原形 produce 核心义项，实际=\(produces.packPrimaryMeaning)"
        )

        // 3) orders / lines / points 均成功合并 lemma 核心义项
        let orders = try XCTUnwrap(dict.lookup(wordOrPhrase: "orders", pack: .general))
        XCTAssertEqual(orders.resolvedLemma?.lowercased(), "order")
        XCTAssertTrue(
            orders.packPrimaryMeaning.contains("命令")
                || orders.packPrimaryMeaning.contains("订单")
                || orders.packPrimaryMeaning.contains("秩序")
                || orders.packPrimaryMeaning.contains("顺序"),
            "orders 实际=\(orders.packPrimaryMeaning)"
        )

        let lines = try XCTUnwrap(dict.lookup(wordOrPhrase: "lines", pack: .general))
        XCTAssertEqual(lines.resolvedLemma?.lowercased(), "line")
        XCTAssertTrue(
            lines.packPrimaryMeaning.contains("线")
                || lines.packPrimaryMeaning.contains("行")
                || lines.packPrimaryMeaning.contains("路线"),
            "lines 实际=\(lines.packPrimaryMeaning)"
        )

        let points = try XCTUnwrap(dict.lookup(wordOrPhrase: "points", pack: .general))
        XCTAssertEqual(points.resolvedLemma?.lowercased(), "point")
        XCTAssertTrue(
            points.packPrimaryMeaning.contains("点")
                || points.packPrimaryMeaning.contains("要点")
                || points.packPrimaryMeaning.contains("分数")
                || points.packPrimaryMeaning.contains("指"),
            "points 实际=\(points.packPrimaryMeaning)"
        )

        // 4) 专业词包精确命中保护：.finance 查 reserves 必须保持金融专有义项置顶
        let reservesFin = try XCTUnwrap(dict.lookup(wordOrPhrase: "reserves", pack: .finance))
        XCTAssertTrue(
            reservesFin.packPrimaryMeaning.contains("准备金")
                || reservesFin.packPrimaryMeaning.contains("储备"),
            ".finance 下 reserves 必须保持金融义项置顶，实际=\(reservesFin.packPrimaryMeaning)"
        )
    }

    // MARK: - 2. 零假音译与零系统占位提示红线

    func testZeroPseudoTransliterationAndZeroPlaceholderPromptLeakage() async throws {
        let tempDir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let dict = DictionaryDatabaseService(workingDirectory: tempDir)
        await dict.prewarmAsync()

        // 1) 禁用机械字母拼读假音译
        XCTAssertEqual(TranslationSanitizer.transliterateEnglishToken("sfuenc"), "sfuenc")
        XCTAssertEqual(TranslationSanitizer.transliterateEnglishToken("xyzqw"), "xyzqw")

        for unknown in ["sfuenc", "xyzqw"] {
            let dual = HoverLookupEngine.dualMeanings(
                for: unknown,
                contextSentence: "The token \(unknown) appears here.",
                dictionaryPack: .general,
                dictionaryService: dict
            )
            XCTAssertEqual(dual.contextMeaning, unknown, "未知词 \(unknown) 不得编造假汉字音译")
            XCTAssertEqual(dual.dictionarySummary, unknown, "未知词 \(unknown) 词典摘要不得编造假汉字音译")
            XCTAssertFalse(dual.contextMeaning.contains("斯埃"), "严禁出现机械音译汉字")

            let offline = ContextualWordAligner.translateOfflineContextually(
                text: unknown,
                contextText: unknown,
                pack: .general,
                dictionaryService: dict
            )
            XCTAssertEqual(offline.translation, unknown)
        }

        // 2) ContextTranslationEngine 在 .systemAppleTranslation 路径严禁泄漏占位废话
        let cachePath = tempDir.appendingPathComponent("cache.sqlite").path
        let engine = ContextTranslationEngine(
            cacheStore: TranslationCacheStore(databasePath: cachePath),
            directProvider: StubDirectProvider(reply: "测试语境直译结果")
        )
        let req = ContextTranslationRequest(
            selectionRevision: 1,
            targetText: "function",
            contextText: "The derivative of the function f(x) is shown.",
            sourceLanguage: "en",
            targetLanguage: "zh-Hans",
            granularity: .word
        )
        let result = try XCTUnwrap(
            await engine.translate(
                request: req,
                engineKind: .systemAppleTranslation,
                openAIConfig: OpenAIAPIConfiguration()
            )
        )
        XCTAssertNil(result.senseNote, "systemAppleTranslation 路径 senseNote 必须为 nil")
        XCTAssertFalse(result.primaryTranslation.contains("基础直译模式未注入上下文"))
        XCTAssertFalse(result.primaryTranslation.contains("DirectTranslation"))
        XCTAssertFalse(result.engineName.contains("DirectTranslation"))
    }

    // MARK: - 3. 语境消歧与 StructuredDictionaryDetails 卫生约束

    func testContextualDisambiguationAndStructuredDictionaryDetailsHygiene() async throws {
        let tempDir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let dict = DictionaryDatabaseService(workingDirectory: tempDir)
        await dict.prewarmAsync()

        // 1) 数学语境下 function -> 函数；图表语境下 table -> 表格
        let funcMatch = dict.lookup(wordOrPhrase: "function", pack: .general)
        let mathAligned = ContextualWordAligner.alignWord(
            rawWord: "function",
            inSentence: "The derivative of the function is plotted on the graph equation.",
            sentenceTranslation: nil,
            dictionaryMatch: funcMatch,
            pack: .general
        )
        XCTAssertTrue(mathAligned.contains("函数"), "数学语境下 function 应优先对齐「函数」，实际=\(mathAligned)")

        let tableMatch = dict.lookup(wordOrPhrase: "table", pack: .general)
        let chartAligned = ContextualWordAligner.alignWord(
            rawWord: "table",
            inSentence: "Summarize the figures in the table and chart below.",
            sentenceTranslation: nil,
            dictionaryMatch: tableMatch,
            pack: .general
        )
        XCTAssertTrue(chartAligned.contains("表"), "图表语境下 table 应优先对齐「表格/表」，实际=\(chartAligned)")

        // 2) HoverLookupEngine.resolveHover 填充 structuredDetails 且严守 partOfSpeech == nil 与无噪音红线
        let sentence = "The derivative of the function produces a straight line."
        let tokens = ["The", "derivative", "of", "the", "function", "produces", "a", "straight", "line"]
        var runs: [OriginalTextRun] = []
        var mappings: [NormalizedMappingEntry] = []
        var cursor = 0
        var x: CGFloat = 40
        for tok in tokens {
            let len = (tok as NSString).length
            let range = UTF16Range(location: cursor, length: len)
            runs.append(OriginalTextRun(pageIndex: 0, text: tok, bounds: PDFPageRect(x: x, y: 500, width: CGFloat(len) * 8.5, height: 16), readingRange: range))
            mappings.append(NormalizedMappingEntry(normalizedRange: range, readingRange: range))
            cursor += len + 1
            x += CGFloat(len) * 8.5 + 6
        }
        let layer = PageTextLayer(
            pageIndex: 0,
            sourceKind: .nativePDF,
            originalRuns: runs,
            readingText: sentence,
            normalizedText: sentence,
            mappingEntries: mappings
        )

        let functionMid = PDFPagePoint(x: runs[4].bounds.cgRect.midX, y: runs[4].bounds.cgRect.midY)
        let hoverHit = try XCTUnwrap(
            HoverLookupEngine.resolveHover(
                at: functionMid,
                in: layer,
                documentFingerprint: "r2-hover",
                dictionaryPack: .stem,
                sentenceTranslation: "该函数的导数产生一条直线。",
                dictionaryService: dict
            )
        )
        XCTAssertNil(hoverHit.partOfSpeech)
        XCTAssertTrue(hoverHit.wordItems.allSatisfy { $0.partOfSpeech == nil })

        let details = try XCTUnwrap(hoverHit.structuredDetails, "HoverLookupResult 必须填充 structuredDetails")
        XCTAssertEqual(details.headword.lowercased(), "function")
        XCTAssertFalse(details.primarySense.isEmpty)
        XCTAssertNil(details.phonetic, "离线 SQLite 无音标列，不得伪造音标")
        XCTAssertFalse(details.examplePairs.isEmpty, "存在当前页整句语境译文时应抽取双语例句")

        let bannedFragments = ["n.", "v.", "adj.", "adv.", "prep.", "conj.", "abbr.", "prop.", "名词", "形容词", "介词", "动词", "副词", "不定冠词", "定冠词", "固定搭配", "可点", "支持点按", "语义指向", "英文基础", "词项"]
        for word in ["function", "produces", "table", "booking", "reserves", "sfuenc"] {
            let res = HoverLookupEngine.dualMeanings(
                for: word,
                contextSentence: sentence,
                dictionaryPack: .general,
                dictionaryService: dict
            )
            for bad in bannedFragments {
                XCTAssertFalse(res.contextMeaning.contains(bad), "\(word) 语境译文包含噪音 '\(bad)': \(res.contextMeaning)")
                XCTAssertFalse(res.dictionarySummary.contains(bad), "\(word) 词典摘要包含噪音 '\(bad)': \(res.dictionarySummary)")
            }
        }
    }
}
