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
        let rawResult = try await engine.translate(
            request: req,
            engineKind: .systemAppleTranslation,
            openAIConfig: OpenAIAPIConfiguration()
        )
        let result = try XCTUnwrap(rawResult)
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

    // MARK: - 4. R2 回归补充：高频屈折消歧、清洗规则、错误 Lemma 防护与公式保留

    func testRealDictionaryInflectionDisambiguationAndFunctionsPositiveProtection() async throws {
        let tempDir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let dict = DictionaryDatabaseService(workingDirectory: tempDir)
        await dict.prewarmAsync()

        let expectedCoreSenses: [(word: String, expectedTokens: [String])] = [
            ("runs", ["跑", "赛跑", "奔跑"]),
            ("adds", ["增加", "添加"]),
            ("staying", ["停留", "逗留"]),
            ("scaling", ["刻度", "衡量", "比例"]),
            ("tabling", ["桌", "表"]),
            ("draws", ["拉", "拖", "图画"]),
            ("lights", ["光", "灯"]),
            ("touched", ["触", "碰", "感动"]),
            ("books", ["书", "书籍"])
        ]
        for (word, expectedTokens) in expectedCoreSenses {
            let match = try XCTUnwrap(dict.lookup(wordOrPhrase: word, pack: .general), "词典必须查到 \(word)")
            XCTAssertTrue(
                expectedTokens.contains { match.packPrimaryMeaning.contains($0) },
                "\(word) 应产出常用核心义项之一 \(expectedTokens)，实际=\(match.packPrimaryMeaning)"
            )
        }

        // 正面保护：functions 首义必须保留「功能」/「函数」
        let functions = try XCTUnwrap(dict.lookup(wordOrPhrase: "functions", pack: .general))
        let firstFunctionSense = TranslationSanitizer.firstPrimarySense(from: functions.packPrimaryMeaning)
        XCTAssertTrue(
            firstFunctionSense == "功能" || firstFunctionSense == "函数",
            "functions 首义必须保留「功能」或「函数」，实际首义=\(firstFunctionSense)，全义=\(functions.packPrimaryMeaning)"
        )
    }

    func testDictionarySanitizerStripsGrammarPrefixesAndInflectionLabels() async throws {
        let tempDir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let dict = DictionaryDatabaseService(workingDirectory: tempDir)
        await dict.prewarmAsync()

        let bannedNoise = ["vbl.", "& ", "pl ", "的现在分词", "的过去式"]
        for word in ["urged", "blaming", "endorsed", "yaws", "bivouacking", "tying", "wot"] {
            let match = try XCTUnwrap(dict.lookup(wordOrPhrase: word, pack: .general), "词典必须能解析 \(word)")
            XCTAssertFalse(match.packPrimaryMeaning.isEmpty, "\(word) 清洗后释义不得为空")
            let textsToCheck = [
                match.packPrimaryMeaning,
                match.generalMeaning,
                match.structuredDetails?.primarySense ?? ""
            ] + match.candidateSenses + (match.structuredDetails?.secondarySenses ?? [])
            for text in textsToCheck {
                for noise in bannedNoise {
                    XCTAssertFalse(text.contains(noise), "\(word) 清洗结果残留语法噪音 '\(noise)': \(text)")
                }
            }
        }
    }

    func testInvalidLemmaGuardsPuttingDiesAndLess() async throws {
        let tempDir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let dict = DictionaryDatabaseService(workingDirectory: tempDir)
        await dict.prewarmAsync()

        let putting = try XCTUnwrap(dict.lookup(wordOrPhrase: "putting", pack: .general))
        XCTAssertFalse(putting.packPrimaryMeaning.contains("投掷"), "putting 不得误取高尔夫/投掷义：\(putting.packPrimaryMeaning)")
        XCTAssertTrue(
            putting.packPrimaryMeaning.contains("放") || putting.packPrimaryMeaning.contains("摆"),
            "putting 应还原至 put 核心义（放/摆），实际=\(putting.packPrimaryMeaning)"
        )

        let dies = try XCTUnwrap(dict.lookup(wordOrPhrase: "dies", pack: .general))
        XCTAssertFalse(dies.packPrimaryMeaning.contains("镝"), "dies 不得误映射到元素镝：\(dies.packPrimaryMeaning)")
        XCTAssertTrue(dies.packPrimaryMeaning.contains("死亡"), "dies 应保留核心义「死亡」，实际=\(dies.packPrimaryMeaning)")

        let less = try XCTUnwrap(dict.lookup(wordOrPhrase: "less", pack: .general))
        XCTAssertNotEqual(less.resolvedLemma?.lowercased(), "les", "less 不得误映射为 les")
        XCTAssertFalse(less.packPrimaryMeaning.contains("发射脱离系统"), "less 不得被 les 缩写投毒：\(less.packPrimaryMeaning)")
        XCTAssertTrue(less.packPrimaryMeaning.contains("较少"), "less 应保留「较少」，实际=\(less.packPrimaryMeaning)")
    }

    func testContextAlignmentWordBoundaryAndMathFormulaPreservation() async throws {
        let tempDir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let dict = DictionaryDatabaseService(workingDirectory: tempDir)
        await dict.prewarmAsync()

        // 1) "narrow" 不得子串误触发 "row" 计算机表格聚类
        let tableMatch = try XCTUnwrap(dict.lookup(wordOrPhrase: "table", pack: .general))
        let narrowAligned = ContextualWordAligner.alignWord(
            rawWord: "table",
            inSentence: "A narrow wooden table stood near the quiet wall.",
            sentenceTranslation: nil,
            dictionaryMatch: tableMatch,
            pack: .general
        )
        XCTAssertFalse(narrowAligned.contains("表格"), "narrow 不得按子串触发 'row' 导致 table 误对齐为「表格」：\(narrowAligned)")

        // 2) "The data stream is stored in a memory bank." 中 bank 必须对齐存储/金融而非河岸
        let bankMatch = try XCTUnwrap(dict.lookup(wordOrPhrase: "bank", pack: .general))
        let memoryBankAligned = ContextualWordAligner.alignWord(
            rawWord: "bank",
            inSentence: "The data stream is stored in a memory bank.",
            sentenceTranslation: nil,
            dictionaryMatch: bankMatch,
            pack: .general
        )
        XCTAssertFalse(memoryBankAligned.contains("河岸") || memoryBankAligned.contains("堤"), "memory bank 不得被 stream 误导为河岸：\(memoryBankAligned)")
        XCTAssertTrue(
            memoryBankAligned.contains("存储") || memoryBankAligned.contains("银行"),
            "memory bank 应对齐存储或金融义项，实际=\(memoryBankAligned)"
        )

        // 3) 数学公式运算符完整保留
        let mathSentence = "Let f(x) = x^2 + 1 for x > 0."
        let mathOffline = ContextualWordAligner.translateOfflineContextually(
            text: mathSentence,
            contextText: mathSentence,
            pack: .stem,
            dictionaryService: dict
        )
        for op in ["=", "^", "+", ">"] {
            XCTAssertTrue(mathOffline.translation.contains(op), "数学公式译文必须完整保留 '\(op)'，实际=\(mathOffline.translation)")
        }
    }

    func testUnrecordedPhraseSelectionPreservesOfflineContextualTranslation() async throws {
        let tempDir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let db = UserDatabaseStore(databaseURL: tempDir.appendingPathComponent("r2_phrase_guard.sqlite"))
        let model = PrototypeWorkspaceModel(
            databaseStore: db,
            assetsDirectory: tempDir.appendingPathComponent("Assets", isDirectory: true),
            shouldLoadDefaults: false
        )
        await model.dictionaryService.prewarmAsync()

        let sentence = "The afternoon sun slanted across the wooden desk."
        let range = UTF16Range(location: 0, length: ("wooden desk" as NSString).length)
        model.activeSelection = PrototypeTextSelection(
            selectionRevision: 7,
            documentFingerprint: "r2-unrecorded-phrase",
            pageIndex: 0,
            granularity: .phrase,
            selectedNormalizedText: "wooden desk",
            selectedReadingText: "wooden desk",
            normalizedRange: range,
            readingRanges: [range],
            pageBounds: [],
            contextSentence: sentence,
            surroundingParagraph: sentence,
            sourceKind: .nativePDF
        )

        await model.translateCurrentSelection()
        let result = try XCTUnwrap(model.translationResult)
        XCTAssertNotEqual(result.primaryTranslation.lowercased(), "wooden desk", "未收录短语选区不得被英文原文覆盖")
        XCTAssertTrue(
            result.primaryTranslation.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) },
            "未收录短语应保留离线语境中文译文，实际=\(result.primaryTranslation)"
        )
        XCTAssertTrue(
            result.primaryTranslation.contains("木") || result.primaryTranslation.contains("书桌"),
            "未收录短语 'wooden desk' 应产出有效中文拼接译文，实际=\(result.primaryTranslation)"
        )

        await model.shutdownForTeardown()
    }

    func testDictionaryMultiHopSanitizerAndDomainStemGuards() async throws {
        let tempDir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let dict = DictionaryDatabaseService(workingDirectory: tempDir)
        await dict.prewarmAsync()

        // 1) 二跳空释义穿透：tyings -> tie、bivouackings -> bivouac、wots -> wit、greyers -> grey
        let multiHopCases: [(word: String, expectedLemma: String)] = [
            ("tyings", "tie"),
            ("bivouackings", "bivouac"),
            ("wots", "wit"),
            ("greyers", "grey")
        ]
        for (word, expectedLemma) in multiHopCases {
            let match = try XCTUnwrap(dict.lookup(wordOrPhrase: word, pack: .general), "\(word) 必须通过二跳还原成功命中")
            XCTAssertEqual(match.resolvedLemma?.lowercased(), expectedLemma, "\(word) 应穿透还原至 \(expectedLemma)")
            XCTAssertFalse(match.packPrimaryMeaning.isEmpty, "\(word) 穿透后释义不得为空")
        }

        // 2) "的变形" / "的变体" 与残缺括号 []<> 清除
        let blearier = try XCTUnwrap(dict.lookup(wordOrPhrase: "blearier", pack: .general))
        XCTAssertEqual(blearier.resolvedLemma?.lowercased(), "bleary")
        XCTAssertFalse(blearier.packPrimaryMeaning.contains("的变形"))
        XCTAssertTrue(
            blearier.packPrimaryMeaning.contains("模糊") || blearier.packPrimaryMeaning.contains("朦胧"),
            "blearier 应还原至 bleary 核心义项，实际=\(blearier.packPrimaryMeaning)"
        )

        XCTAssertEqual(TranslationSanitizer.pureTranslation("Africanize的变形"), "")
        XCTAssertEqual(TranslationSanitizer.pureTranslation("sample的变体"), "")
        if let africanizedMatch = dict.lookup(wordOrPhrase: "africanized", pack: .general) {
            XCTAssertFalse(africanizedMatch.packPrimaryMeaning.contains("的变形"))
            XCTAssertFalse(africanizedMatch.packPrimaryMeaning.contains("的变体"))
        }
        let africanizedDual = HoverLookupEngine.dualMeanings(
            for: "africanized",
            contextSentence: "Africanized bees spread rapidly.",
            dictionaryPack: .general,
            dictionaryService: dict
        )
        XCTAssertFalse(africanizedDual.contextMeaning.contains("的变形"))
        XCTAssertFalse(africanizedDual.dictionarySummary.contains("的变形"))

        for bracketedWord in ["aaas", "aahe", "amos"] {
            let match = try XCTUnwrap(dict.lookup(wordOrPhrase: bracketedWord, pack: .general), "词典必须查到 \(bracketedWord)")
            XCTAssertFalse(match.packPrimaryMeaning.isEmpty, "\(bracketedWord) 清洗后不得为空")
            for text in [match.packPrimaryMeaning, match.generalMeaning] + match.candidateSenses {
                for ch in ["[", "]", "<", ">"] {
                    XCTAssertFalse(text.contains(ch), "\(bracketedWord) 不得残留括号 '\(ch)': \(text)")
                }
            }
        }

        // 3) 专业词形保护与丢 e 修正：routing / accessing / arguments / assembling
        let routing = try XCTUnwrap(dict.lookup(wordOrPhrase: "routing", pack: .general))
        XCTAssertTrue(routing.packPrimaryMeaning.contains("路由"), "routing 应保留「路由」，实际=\(routing.packPrimaryMeaning)")
        XCTAssertFalse(routing.packPrimaryMeaning.contains("溃败"), "routing 不得被 rout（溃败）污染：\(routing.packPrimaryMeaning)")

        let accessing = try XCTUnwrap(dict.lookup(wordOrPhrase: "accessing", pack: .general))
        XCTAssertTrue(accessing.packPrimaryMeaning.contains("访问"), "accessing 应包含「访问」，实际=\(accessing.packPrimaryMeaning)")

        let arguments = try XCTUnwrap(dict.lookup(wordOrPhrase: "arguments", pack: .general))
        XCTAssertTrue(arguments.packPrimaryMeaning.contains("参数"), "arguments 应包含「参数」，实际=\(arguments.packPrimaryMeaning)")

        let assembling = try XCTUnwrap(dict.lookup(wordOrPhrase: "assembling", pack: .general))
        XCTAssertTrue(assembling.packPrimaryMeaning.contains("汇编"), "assembling 应包含「汇编」，实际=\(assembling.packPrimaryMeaning)")

        // 4) -er 窄义消歧：higher 含 "高"，user / teacher 保留原义
        let higher = try XCTUnwrap(dict.lookup(wordOrPhrase: "higher", pack: .general))
        XCTAssertTrue(higher.packPrimaryMeaning.contains("高"), "higher 应合并 high 核心义含「高」，实际=\(higher.packPrimaryMeaning)")

        let user = try XCTUnwrap(dict.lookup(wordOrPhrase: "user", pack: .general))
        XCTAssertTrue(user.packPrimaryMeaning.contains("使用者"), "user 必须保留原义「使用者」，实际=\(user.packPrimaryMeaning)")

        let teacher = try XCTUnwrap(dict.lookup(wordOrPhrase: "teacher", pack: .general))
        XCTAssertTrue(
            teacher.packPrimaryMeaning.contains("教师") || teacher.packPrimaryMeaning.contains("老师"),
            "teacher 必须保留原义「教师/老师」，实际=\(teacher.packPrimaryMeaning)"
        )
    }
}
