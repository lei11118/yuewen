import CoreGraphics
import Foundation
import NaturalLanguage
import SwiftUI
import UIKit
import XCTest
@testable import YuewenPrototype

@MainActor
final class M2DictionaryAndPhraseTests: XCTestCase {

    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("yuewen_m2_dict_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func buildPageLayer(from sentences: [String], pageIndex: Int = 0) -> (layer: PageTextLayer, tokenRects: [(word: String, point: PDFPagePoint)]) {
        let fullText = sentences.joined(separator: " ")
        var runs: [OriginalTextRun] = []
        var mappings: [NormalizedMappingEntry] = []
        var tokenPoints: [(String, PDFPagePoint)] = []

        var cursorUTF16 = 0
        var cursorX: CGFloat = 48
        var cursorY: CGFloat = 680

        for sentence in sentences {
            let rawPieces = sentence.split(separator: " ").map(String.init)
            for piece in rawPieces {
                let nsLen = (piece as NSString).length
                let width = max(12.0, CGFloat(nsLen) * 8.5)
                if cursorX + width > 550 {
                    cursorX = 48
                    cursorY -= 24
                }
                let rect = CGRect(x: cursorX, y: cursorY, width: width, height: 16)
                let utfRange = UTF16Range(location: cursorUTF16, length: nsLen)
                runs.append(OriginalTextRun(
                    pageIndex: pageIndex,
                    text: piece,
                    bounds: PDFPageRect(rect),
                    readingRange: utfRange
                ))
                mappings.append(NormalizedMappingEntry(normalizedRange: utfRange, readingRange: utfRange))
                tokenPoints.append((piece, PDFPagePoint(x: rect.midX, y: rect.midY)))
                cursorUTF16 += nsLen + 1
                cursorX += width + 6
            }
        }

        let layer = PageTextLayer(
            pageIndex: pageIndex,
            sourceKind: .nativePDF,
            originalRuns: runs,
            readingText: fullText,
            normalizedText: fullText,
            mappingEntries: mappings
        )
        return (layer, tokenPoints)
    }

    // MARK: - 1. 500k+ 词条 & 150k+ 短语加载与 <12MB 内存自动机校验

    func testBundledUnifiedV2DictionaryCountsAndAutomatonMemoryBudget() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let dict = DictionaryDatabaseService(workingDirectory: dir)
        await dict.prewarmAsync()

        XCTAssertTrue(dict.isUsingUnifiedV2Database, "M2 必须直接挂载未整库套壳压缩的 Fixtures/yuewen_dicts_v2.sqlite")
        XCTAssertGreaterThanOrEqual(dict.totalEntryCount, 500_000, "统一离线词典词条数必须 >= 500,000，实测=\(dict.totalEntryCount)")
        XCTAssertGreaterThanOrEqual(dict.totalLemmaCount, 60_000, "词形还原映射 lemma_map 必须 >= 60,000，实测=\(dict.totalLemmaCount)")
        XCTAssertGreaterThanOrEqual(dict.totalPhraseCount, 150_000, "短语与非连续模板总数必须 >= 150,000，实测=\(dict.totalPhraseCount)")

        let memBytes = dict.automatonMemoryBytes
        XCTAssertGreaterThan(memBytes, 0, "短语自动机必须已构建完成")
        XCTAssertLessThan(memBytes, 12 * 1024 * 1024, "15万+ 短语自动机常驻内存必须严格 < 12MB，实测=\(Double(memBytes) / 1048576.0) MB")
    }

    // MARK: - 2. 非连续短语动词模板探测 (`take ... into account`) 与 <1ms 自动机探测性能

    func testDiscontinuousPhrasalVerbProbeAndSimultaneousCardPayload() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let dict = DictionaryDatabaseService(workingDirectory: dir)
        await dict.prewarmAsync()

        // 1) 原型与屈折动词形式 (`take` / `took`) 均应精确命中 `take * into account`
        let directSummary = try XCTUnwrap(
            dict.probePhrase(inSentence: "We must take this important factor into account before deciding."),
            "必须探测到非连续搭配 take * into account"
        )
        XCTAssertEqual(directSummary.pattern, "take * into account")
        XCTAssertTrue(directSummary.isDiscontinuous)
        XCTAssertFalse(directSummary.meaning.isEmpty)

        // 2) 悬停命中测试：悬停 take / into / account 同步呈现搭配释义 + 单词融合义项；悬停中间插入词 factor 不误绑短语
        let (layer, tokenPoints) = buildPageLayer(from: [
            "She took every single detail into account during the experiment."
        ])

        for anchorWord in ["took", "into", "account"] {
            let pt = try XCTUnwrap(tokenPoints.first(where: { $0.word.lowercased().trimmingCharacters(in: .punctuationCharacters) == anchorWord })).point
            let hover = try XCTUnwrap(
                HoverLookupEngine.resolveHover(
                    at: pt,
                    in: layer,
                    documentFingerprint: "m2-phrasal-probe",
                    dictionaryPack: .general,
                    dictionaryService: dict
                ),
                "悬停 \(anchorWord) 必须命中共现结果"
            )
            let details = try XCTUnwrap(hover.structuredDetails)
            XCTAssertEqual(details.matchedPhrase?.pattern, "take * into account", "悬停 \(anchorWord) 应识别屈折跨词搭配 take * into account")
            XCTAssertTrue(details.matchedPhrase?.isDiscontinuous ?? false)
            XCTAssertFalse(details.effectiveIntegratedSenses.isEmpty, "单卡片必须同时呈现全部融合义项")
        }

        let fillerPt = try XCTUnwrap(tokenPoints.first(where: { $0.word.lowercased() == "detail" })).point
        let fillerHover = try XCTUnwrap(
            HoverLookupEngine.resolveHover(
                at: fillerPt,
                in: layer,
                documentFingerprint: "m2-phrasal-probe",
                dictionaryPack: .general,
                dictionaryService: dict
            )
        )
        XCTAssertEqual(fillerHover.spokenText.lowercased(), "detail")
        XCTAssertNil(fillerHover.structuredDetails?.matchedPhrase, "通配符内部普通词 detail 不得误触发外围短语模板")

        // 3) 自动机探测延迟红线：< 1ms
        let tokenized = DictionaryDatabaseService.tokenizeSentenceForAutomaton("We must take this important factor into account before deciding.")
        var probeLatenciesMs: [Double] = []
        probeLatenciesMs.reserveCapacity(200)
        for _ in 0..<200 {
            let t0 = CFAbsoluteTimeGetCurrent()
            let hit = dict.probePhrase(
                in: tokenized.tokens,
                lemmas: [],
                canBridgeToNext: tokenized.canBridgeToNext,
                hoverTokenIndex: 2
            )
            let dt = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
            XCTAssertNotNil(hit)
            probeLatenciesMs.append(dt)
        }
        probeLatenciesMs.sort()
        let p95Probe = probeLatenciesMs[Int(Double(probeLatenciesMs.count) * 0.95)]
        XCTAssertLessThan(p95Probe, 1.0, "短语自动机 P95 探测耗时必须 < 1ms，实测=\(p95Probe) ms")
    }

    // MARK: - 3. NLTagger 词性消歧 + 文档主题领域自动加权 (<10ms L1)

    func testNLTaggerPOSAndDocumentTopicDomainWeighting() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let dict = DictionaryDatabaseService(workingDirectory: dir)
        await dict.prewarmAsync()

        // 1) POS 加权：动词语境 `book` -> 预订；名词语境 `book` -> 书
        let verbBook = HoverLookupEngine.dualMeanings(
            for: "book",
            contextSentence: "We need to book a flight ticket before Friday.",
            dictionaryPack: .general,
            dictionaryService: dict
        )
        let nounBook = HoverLookupEngine.dualMeanings(
            for: "book",
            contextSentence: "She wrote a long book about history.",
            dictionaryPack: .general,
            dictionaryService: dict
        )
        XCTAssertTrue(
            verbBook.contextMeaning.contains("登记") || verbBook.contextMeaning.contains("预订") || verbBook.contextMeaning.contains("预定"),
            "动词语境下 book 应优先置顶动词义项（登记/预订），实际=\(verbBook.contextMeaning)"
        )
        XCTAssertTrue(verbBook.dictionarySummary.contains("预订"), "动词义项摘要应含「预订」，实际=\(verbBook.dictionarySummary)")
        XCTAssertFalse(verbBook.contextMeaning.contains("书"), "动词语境下 book 首义不得停留在名词「书」，实际=\(verbBook.contextMeaning)")
        XCTAssertTrue(
            nounBook.contextMeaning.contains("书") || nounBook.contextMeaning.contains("籍"),
            "名词语境下 book 应优先置顶「书/书籍」，实际=\(nounBook.contextMeaning)"
        )

        // 2) 全领域模式下依据文档/句子主题自动置顶数学/医学/金融释义（<10ms 零网络）
        let (mathLayer, mathPoints) = buildPageLayer(from: [
            "The continuous derivative of the function satisfies the integral theorem and equation."
        ])
        let fnPt = try XCTUnwrap(mathPoints.first(where: { $0.word.lowercased() == "function" })).point
        let hoverStart = CFAbsoluteTimeGetCurrent()
        let mathHover = try XCTUnwrap(
            HoverLookupEngine.resolveHover(
                at: fnPt,
                in: mathLayer,
                documentFingerprint: "m2-topic-math",
                dictionaryPack: .general,
                dictionaryService: dict
            )
        )
        let hoverMs = (CFAbsoluteTimeGetCurrent() - hoverStart) * 1000.0
        XCTAssertLessThan(hoverMs, 10.0, "L1 同步悬停解析耗时必须 < 10ms，实测=\(hoverMs) ms")
        XCTAssertTrue(
            mathHover.contextualTranslation.contains("函数"),
            "数学主题下即使处于通用模式也应将「函数」推至首位，实际=\(mathHover.contextualTranslation)"
        )

        let (medLayer, medPoints) = buildPageLayer(from: [
            "The patient was diagnosed with a painful kidney calculus at the clinic."
        ])
        let calcPt = try XCTUnwrap(medPoints.first(where: { $0.word.lowercased() == "calculus" })).point
        let medHover = try XCTUnwrap(
            HoverLookupEngine.resolveHover(
                at: calcPt,
                in: medLayer,
                documentFingerprint: "m2-topic-med",
                dictionaryPack: .general,
                dictionaryService: dict
            )
        )
        XCTAssertTrue(
            medHover.contextualTranslation.contains("结石"),
            "医学主题下 calculus 应自动将「结石」推至首位，实际=\(medHover.contextualTranslation)"
        )
    }

    // MARK: - 4. 真实词库 P95 <= 5ms 查词性能基准

    func testUncachedBundledDictionaryLookupP95Within5Milliseconds() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let dict = DictionaryDatabaseService(workingDirectory: dir)
        await dict.prewarmAsync()

        let baseProbeWords = [
            "algorithm", "analysis", "antibody", "arbitration", "asset", "axiom", "balance", "bank",
            "baseline", "benchmark", "biology", "bond", "book", "booking", "buffer", "calculus",
            "calibration", "capital", "catalyst", "cell", "central", "charge", "chemistry", "circuit",
            "clause", "clinic", "coefficient", "cognitive", "coil", "compiler", "complex", "compute",
            "conclusion", "condition", "conserved", "constant", "continuity", "contract", "contribute",
            "converge", "corollary", "cosine", "court", "credit", "currency", "curve", "data",
            "database", "decrease", "defendant", "define", "derivative", "determine", "diagnosis",
            "difference", "differential", "displacement", "distributed", "diverge", "dividend",
            "domain", "durable", "dynamic", "economy", "ecosystem", "edge", "edition", "education",
            "elastic", "electron", "empirical", "energy", "engineer", "entropy", "enzyme", "equation",
            "equilibrium", "equity", "estimate", "evaluate", "evidence", "evolution", "exercise",
            "experiment", "exponential", "expression", "factor", "faculty", "finance", "finite",
            "fiscal", "fluid", "force", "formula", "fraction", "frequency", "function", "fundamental",
            "galaxy", "gene", "geometry", "global", "gradient", "grammar", "graph", "gravity",
            "growth", "harmonic", "hedge", "hypothesis", "income", "increase", "index", "indictment",
            "induction", "inequality", "inference", "infinite", "inflation", "information", "integral",
            "integration", "interest", "interval", "isotope", "journal", "judicial", "kernel", "kidney",
            "kinetic", "language", "lattice", "law", "learning", "lemma", "liability", "limit",
            "linear", "liquidity", "literature", "litigation", "load", "logarithm", "logic", "machine",
            "magnetic", "market", "mass", "matrix", "maximum", "mean", "measure", "mechanism",
            "medical", "membrane", "memory", "metabolism", "method", "minimum", "model", "molecular",
            "momentum", "monetary", "network", "neural", "neuron", "notation", "number", "object",
            "observation", "optics", "optimization", "order", "organism", "oxidation", "parameter",
            "particle", "pathway", "patient", "pattern", "peptide", "photon", "physics", "plaintiff",
            "plane", "polymer", "polynomial", "portfolio", "position", "positive", "potential",
            "power", "practice", "precision", "pressure", "principle", "probability", "process",
            "product", "professor", "proof", "property", "protein", "protocol", "proton", "quadratic",
            "quantum", "quotient", "radius", "random", "range", "rate", "ratio", "rational",
            "reaction", "reasoning", "recursion", "refraction", "register", "regression", "reserve",
            "reserves", "resistance", "resonance", "retrieval", "revenue", "river", "root", "routing",
            "sample", "scalar", "scale", "scholar", "science", "secant", "section", "sequence",
            "series", "server", "signal", "significant", "sine", "slope", "software", "solution",
            "solvent", "space", "spectrum", "spring", "stability", "statute", "step", "stock",
            "storage", "structure", "study", "subject", "sufficient", "sum", "supply", "surface",
            "surgery", "symbol", "symmetry", "synaptic", "syndrome", "synthesis", "system", "table",
            "tangent", "tariff", "tax", "teacher", "tensor", "term", "theorem", "theory",
            "therapy", "thermodynamics", "threshold", "torque", "trajectory", "transaction", "transform",
            "transition", "translation", "triangle", "turbine", "uncertainty", "unit", "university",
            "value", "variable", "variance", "vector", "velocity", "verdict", "voltage", "volume", "wave"
        ]
        XCTAssertGreaterThanOrEqual(baseProbeWords.count, 200)

        var latenciesMs: [Double] = []
        latenciesMs.reserveCapacity(baseProbeWords.count)
        var hitCount = 0

        for w in baseProbeWords {
            let t0 = CFAbsoluteTimeGetCurrent()
            let match = dict.lookup(
                wordOrPhrase: w,
                pack: .general,
                preferredPOS: .noun,
                topicDomainWeights: ["数": 0.6, "金": 0.4]
            )
            let dt = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
            latenciesMs.append(dt)
            if match != nil { hitCount += 1 }
        }

        XCTAssertGreaterThanOrEqual(hitCount, 195, "核心测试词汇应几乎全量命中")
        latenciesMs.sort()
        let p95Index = min(latenciesMs.count - 1, Int(Double(latenciesMs.count) * 0.95))
        let p95Ms = latenciesMs[p95Index]
        XCTAssertLessThanOrEqual(p95Ms, 5.0, "真实内置 SQLite 查词 P95 必须 <= 5ms，实测=\(p95Ms) ms")
    }

    // MARK: - 5. 零词典品牌泄漏与去词典化统一词卡结构验证

    func testZeroDictionaryBrandSourceLeaksAndDeDictionariedCardHygiene() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let dict = DictionaryDatabaseService(workingDirectory: dir)
        await dict.prewarmAsync()

        let sampleWords = [
            "function", "book", "booking", "equity", "calculus", "reserves",
            "bank", "table", "routing", "take", "river bank", "a lot of",
            "take * into account", "produces", "higher", "user", "teacher"
        ]
        let (layer, points) = buildPageLayer(from: [
            "The central bank reserves equity while the function takes a lot of table routing into account."
        ])

        for word in sampleWords {
            for pack in DictionaryPackKind.allCases {
                let dual = HoverLookupEngine.dualMeanings(
                    for: word,
                    contextSentence: "The central bank reserves equity for the function.",
                    dictionaryPack: pack,
                    dictionaryService: dict
                )
                XCTAssertFalse(TranslationSanitizer.containsBannedDictionaryBrand(dual.contextMeaning), "语境释义泄漏词典品牌：\(dual.contextMeaning)")
                XCTAssertFalse(TranslationSanitizer.containsBannedDictionaryBrand(dual.dictionarySummary), "词典摘要泄漏词典品牌：\(dual.dictionarySummary)")

                if let match = dict.lookup(wordOrPhrase: word, pack: pack), let details = match.structuredDetails {
                    if let badge = details.domainBadge {
                        XCTAssertEqual(badge.count, 1, "领域徽标必须严格为单字微标，实际=\(badge)")
                        XCTAssertTrue(TranslationSanitizer.allowedDomainTags.contains(badge), "非法领域徽标=\(badge)")
                    }
                    for item in details.effectiveIntegratedSenses {
                        XCTAssertFalse(TranslationSanitizer.containsBannedDictionaryBrand(item.text), "融合义项泄漏品牌：\(item.text)")
                        if let dTag = item.domainTag {
                            XCTAssertEqual(dTag.count, 1, "义项微标必须严格为单字，实际=\(dTag)")
                            XCTAssertTrue(TranslationSanitizer.allowedDomainTags.contains(dTag), "非法义项微标=\(dTag)")
                        }
                    }
                    for col in details.collocations {
                        XCTAssertFalse(TranslationSanitizer.containsBannedDictionaryBrand(col), "搭配泄漏品牌：\(col)")
                    }
                }
            }
        }

        // 挂载 HoverTranslationPopupsView 验证单张统一词卡可零异常渲染
        let pt = try XCTUnwrap(points.first(where: { $0.word.lowercased() == "function" })).point
        let hoverHit = try XCTUnwrap(
            HoverLookupEngine.resolveHover(
                at: pt,
                in: layer,
                documentFingerprint: "m2-ui-check",
                dictionaryPack: .general,
                dictionaryService: dict
            )
        )
        XCTAssertFalse(TranslationSanitizer.containsBannedDictionaryBrand(hoverHit.dictionaryPackBadge ?? ""))
        let popupView = HoverTranslationPopupsView(
            lookup: hoverHit,
            primaryScreenRect: CGRect(x: 320, y: 420, width: 80, height: 22),
            wordScreenRects: [:],
            lastSpokenText: nil,
            onTapSpeak: {},
            onOpenSelectionDetail: {},
            onSaveToDictionary: { _ in }
        )
        let host = UIHostingController(rootView: popupView)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 1024, height: 1366))
        window.rootViewController = host
        window.makeKeyAndVisible()
        host.view.layoutIfNeeded()
        XCTAssertGreaterThan(host.view.bounds.width, 0)
        window.isHidden = true
        window.rootViewController = nil
    }
}
