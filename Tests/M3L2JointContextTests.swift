import Foundation
import os
import XCTest
@testable import YuewenPrototype

private final class MockL2Provider: L2JointDisambiguationProviding, @unchecked Sendable {
    private struct State {
        var available: Bool
        var callCount: Int = 0
        var result: JointContextualDisambiguation?
    }

    let providerKind: L2DisambiguationProviderKind
    private let stateLock: OSAllocatedUnfairLock<State>

    init(
        providerKind: L2DisambiguationProviderKind,
        available: Bool,
        result: JointContextualDisambiguation?
    ) {
        self.providerKind = providerKind
        self.stateLock = OSAllocatedUnfairLock(initialState: State(available: available, result: result))
    }

    var callCount: Int {
        stateLock.withLock { $0.callCount }
    }

    var isAvailable: Bool {
        get async {
            stateLock.withLock { $0.available }
        }
    }

    func disambiguate(_ request: L2JointDisambiguationRequest) async throws -> JointContextualDisambiguation? {
        _ = request
        return stateLock.withLock { state in
            state.callCount += 1
            return state.result
        }
    }
}

private final class StubJointHTTPTransport: HTTPTransport, @unchecked Sendable {
    private struct State {
        var requests: [URLRequest] = []
        let responseBody: String
        let statusCode: Int
    }

    private let lock: OSAllocatedUnfairLock<State>

    init(responseBody: String, statusCode: Int = 200) {
        self.lock = OSAllocatedUnfairLock(initialState: State(responseBody: responseBody, statusCode: statusCode))
    }

    var capturedRequestCount: Int {
        lock.withLock { $0.requests.count }
    }

    var lastAuthorizationHeader: String? {
        lock.withLock { $0.requests.last?.value(forHTTPHeaderField: "Authorization") }
    }

    func perform(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (body, code) = lock.withLock { state -> (String, Int) in
            state.requests.append(request)
            return (state.responseBody, state.statusCode)
        }
        let url = request.url ?? URL(string: "https://api.example.com/v1/chat/completions")!
        let http = HTTPURLResponse(url: url, statusCode: code, httpVersion: nil, headerFields: nil)!
        return (Data(body.utf8), http)
    }
}

@MainActor
final class M3L2JointContextTests: XCTestCase {

    private func makeTempCachePath() -> String {
        let dir = FileManager.default.temporaryDirectory
        return dir.appendingPathComponent("yuewen_m3_l2_cache_\(UUID().uuidString).sqlite").path
    }

    // MARK: - 1. TranslationCacheStore 联合消歧缓存命中 < 5ms（热内存 + SQLite 磁盘往返）

    func testJointDisambiguationCacheRoundTripUnder5ms() async throws {
        let dbPath = makeTempCachePath()
        defer { try? FileManager.default.removeItem(atPath: dbPath) }

        let store = TranslationCacheStore(databasePath: dbPath)
        let key = JointDisambiguationCacheKeyInput(
            targetWord: "account",
            candidatePhrase: "take * into account",
            contextSentence: "We must take experimental noise into account before fitting the model.",
            sourceLanguage: "en",
            targetLanguage: "zh-Hans",
            domainHint: "通用"
        )
        let payload = JointContextualDisambiguation(
            isValidPhrase: true,
            phraseText: "take … into account",
            phraseContextualMeaning: "将……纳入考量",
            wordContextualMeaning: "考量，计入",
            recommendedSenseTag: nil,
            confidence: 0.94,
            provider: .appleFoundationModels,
            fromCache: false
        )

        await store.writeJointDisambiguation(payload, for: key)

        // 热内存命中 < 5ms
        let hotStart = CFAbsoluteTimeGetCurrent()
        let hotResult = await store.readJointDisambiguation(keyInput: key)
        let hotMs = (CFAbsoluteTimeGetCurrent() - hotStart) * 1000.0
        let unwrappedHot = try XCTUnwrap(hotResult)
        XCTAssertTrue(unwrappedHot.fromCache)
        XCTAssertTrue(unwrappedHot.isValidPhrase)
        XCTAssertEqual(unwrappedHot.phraseContextualMeaning, "将……纳入考量")
        XCTAssertEqual(unwrappedHot.wordContextualMeaning, "考量，计入")
        XCTAssertLessThan(hotMs, 5.0, "热内存 L2 缓存读取必须 < 5ms")

        // 冷重启实例（直读 SQLite 磁盘）< 5ms
        let reopenedStore = TranslationCacheStore(databasePath: dbPath)
        let diskStart = CFAbsoluteTimeGetCurrent()
        let diskResult = await reopenedStore.readJointDisambiguation(keyInput: key)
        let diskMs = (CFAbsoluteTimeGetCurrent() - diskStart) * 1000.0
        let unwrappedDisk = try XCTUnwrap(diskResult)
        XCTAssertTrue(unwrappedDisk.fromCache)
        XCTAssertEqual(unwrappedDisk.phraseContextualMeaning, "将……纳入考量")
        XCTAssertEqual(unwrappedDisk.wordContextualMeaning, "考量，计入")
        XCTAssertLessThan(diskMs, 5.0, "SQLite L2 缓存读取必须 < 5ms")
    }

    // MARK: - 2. L2 严格优先级链：缓存 -> 端侧 FoundationModels -> OpenAI API -> 垃圾过滤静默回退

    func testL2PriorityChainCacheThenFoundationModelsThenOpenAIFallback() async throws {
        let dbPath = makeTempCachePath()
        defer { try? FileManager.default.removeItem(atPath: dbPath) }
        let cache = TranslationCacheStore(databasePath: dbPath)

        // 场景 A：端侧 FoundationModels 可用时优先零流量调用端侧，绝不访问远程；第二次同请求直接命中缓存
        let onDeviceMock = MockL2Provider(
            providerKind: .appleFoundationModels,
            available: true,
            result: JointContextualDisambiguation(
                isValidPhrase: true,
                phraseText: "river bank",
                phraseContextualMeaning: "河岸",
                wordContextualMeaning: "岸边，堤岸",
                recommendedSenseTag: nil,
                confidence: 0.96,
                provider: .appleFoundationModels
            )
        )
        let remoteUnusedMock = MockL2Provider(
            providerKind: .openAICompatible,
            available: true,
            result: JointContextualDisambiguation(
                isValidPhrase: false,
                wordContextualMeaning: "银行",
                provider: .openAICompatible
            )
        )
        let serviceA = L2ContextualDisambiguationService(
            cacheStore: cache,
            onDeviceProvider: onDeviceMock,
            remoteProvider: remoteUnusedMock
        )

        let reqA = L2JointDisambiguationRequest(
            targetWord: "bank",
            candidatePhrase: "river bank",
            contextSentence: "We camped along the quiet river bank before dusk.",
            sourceLanguage: "en",
            targetLanguage: "zh-Hans"
        )
        let firstA = await serviceA.resolve(reqA)
        let unwrappedFirstA = try XCTUnwrap(firstA)
        XCTAssertEqual(unwrappedFirstA.provider, .appleFoundationModels)
        XCTAssertFalse(unwrappedFirstA.fromCache)
        XCTAssertEqual(unwrappedFirstA.phraseContextualMeaning, "河岸")
        XCTAssertEqual(unwrappedFirstA.wordContextualMeaning, "岸边；堤岸")
        XCTAssertEqual(onDeviceMock.callCount, 1)
        XCTAssertEqual(remoteUnusedMock.callCount, 0)

        let secondA = await serviceA.resolve(reqA)
        let unwrappedSecondA = try XCTUnwrap(secondA)
        XCTAssertTrue(unwrappedSecondA.fromCache)
        XCTAssertEqual(onDeviceMock.callCount, 1, "二次同请求必须直出缓存，不再重复推理")

        // 场景 B：端侧不可用时优雅回退到 OpenAI 兼容 API（含真实 JSON 解码）
        let jsonBody = """
        {
          "choices": [
            {
              "message": {
                "content": "```json\\n{\\"isValidPhrase\\": true, \\"phraseText\\": \\"take into account\\", \\"phraseContextualMeaning\\": \\"考虑进去\\", \\"wordContextualMeaning\\": \\"考量\\", \\"recommendedSenseTag\\": \\"数\\", \\"confidence\\": 0.91}\\n```"
              }
            }
          ]
        }
        """
        let stubTransport = StubJointHTTPTransport(responseBody: jsonBody)
        let openAIClient = OpenAICompatibleClient(transport: stubTransport)
        let openAIProvider = OpenAIJointDisambiguator(
            client: openAIClient,
            configProvider: { OpenAIAPIConfiguration() },
            apiKeyProvider: { "sk-test-m3-joint" }
        )
        let unavailableOnDevice = MockL2Provider(providerKind: .appleFoundationModels, available: false, result: nil)
        let serviceB = L2ContextualDisambiguationService(
            cacheStore: cache,
            onDeviceProvider: unavailableOnDevice,
            remoteProvider: openAIProvider
        )
        let reqB = L2JointDisambiguationRequest(
            targetWord: "account",
            candidatePhrase: "take * into account",
            contextSentence: "Please take boundary conditions into account when integrating.",
            sourceLanguage: "en",
            targetLanguage: "zh-Hans"
        )
        let resB = await serviceB.resolve(reqB)
        let unwrappedB = try XCTUnwrap(resB)
        XCTAssertEqual(unwrappedB.provider, .openAICompatible)
        XCTAssertTrue(unwrappedB.isValidPhrase)
        XCTAssertEqual(unwrappedB.phraseContextualMeaning, "考虑进去")
        XCTAssertEqual(unwrappedB.wordContextualMeaning, "考量")
        XCTAssertEqual(unwrappedB.recommendedSenseTag, "数")
        XCTAssertEqual(stubTransport.capturedRequestCount, 1)
        XCTAssertEqual(stubTransport.lastAuthorizationHeader, "Bearer sk-test-m3-joint")

        // 场景 C：模型输出垃圾报错或非译文时被净化拦截，返回 nil 保护 L1 离线词卡
        let pollutedProvider = MockL2Provider(
            providerKind: .appleFoundationModels,
            available: true,
            result: JointContextualDisambiguation(
                isValidPhrase: false,
                wordContextualMeaning: "Sorry, as an AI I cannot translate this.",
                provider: .appleFoundationModels
            )
        )
        let serviceC = L2ContextualDisambiguationService(
            cacheStore: cache,
            onDeviceProvider: pollutedProvider,
            remoteProvider: nil
        )
        let reqC = L2JointDisambiguationRequest(
            targetWord: "entropy",
            contextSentence: "Entropy increases in an isolated system.",
            sourceLanguage: "en",
            targetLanguage: "zh-Hans"
        )
        let resC = await serviceC.resolve(reqC)
        XCTAssertNil(resC, "非译文报错或 AI 元话术必须被严格过滤，不得污染词卡")
    }

    // MARK: - 3. HoverLookupEngine 无感融合：词组 + 目标词双义同出 & 伪短语抑制

    func testHoverLookupApplyingL2JointDisambiguationUpdatesCardAndSuppressesFalsePhrase() throws {
        let baselineDetails = StructuredDictionaryDetails(
            headword: "account",
            lemma: "account",
            phonetic: nil,
            domainBadge: nil,
            primarySense: "账户",
            secondarySenses: ["说明", "考量"],
            ipa: "/əˈkaʊnt/",
            integratedSenses: [
                UnifiedSenseItem(text: "账户", domainTag: "金"),
                UnifiedSenseItem(text: "说明"),
                UnifiedSenseItem(text: "考量")
            ],
            matchedPhrase: MatchedPhraseSummary(
                pattern: "take * into account",
                surfaceText: "take … into account",
                meaning: "考虑",
                isDiscontinuous: true
            )
        )
        let baseline = HoverLookupResult(
            kind: .singleWord,
            pageIndex: 0,
            spokenText: "account",
            sourceLanguage: "en",
            primaryPageRect: CGRect(x: 100, y: 200, width: 42, height: 14),
            contextSentence: "We must take friction into account in this calculation.",
            contextualTranslation: "账户",
            dictionaryTranslation: "账户；说明；考量",
            structuredDetails: baselineDetails
        )

        // 1. L2 联合消歧确认有效词组，同时刷新词组语境义与目标词独立语境义
        let validL2 = JointContextualDisambiguation(
            isValidPhrase: true,
            phraseText: "take friction into account",
            phraseContextualMeaning: "将摩擦纳入考量",
            wordContextualMeaning: "计入，考量",
            recommendedSenseTag: "物",
            confidence: 0.95,
            provider: .appleFoundationModels
        )
        let updated = HoverLookupEngine.applyingL2Disambiguation(validL2, to: baseline)
        let updatedDetails = try XCTUnwrap(updated.structuredDetails)
        XCTAssertEqual(updated.contextualTranslation, "计入；考量")
        XCTAssertEqual(updatedDetails.primarySense, "计入；考量")
        XCTAssertEqual(updatedDetails.matchedPhrase?.meaning, "将摩擦纳入考量")
        XCTAssertEqual(updatedDetails.ipa, "/əˈkaʊnt/", "L2 刷新必须保留原有音标")
        XCTAssertNil(updatedDetails.phonetic, "严守 R2 音标唯一槽位，phonetic 保持为 nil")
        XCTAssertEqual(updatedDetails.domainBadge, "物")
        XCTAssertEqual(updatedDetails.l2Disambiguation?.provider, .appleFoundationModels)
        XCTAssertTrue(updatedDetails.integratedSenses.contains { $0.text == "账户" }, "L1 融合全量义项不得丢失")

        // 2. 高置信度否认伪短语：自动撤除 L1 误判横幅
        let falsePhraseL2 = JointContextualDisambiguation(
            isValidPhrase: false,
            phraseText: nil,
            phraseContextualMeaning: nil,
            wordContextualMeaning: "银行账户",
            recommendedSenseTag: "金",
            confidence: 0.92,
            provider: .appleFoundationModels
        )
        let suppressed = HoverLookupEngine.applyingL2Disambiguation(falsePhraseL2, to: baseline)
        XCTAssertEqual(suppressed.contextualTranslation, "银行账户")
        XCTAssertNil(suppressed.structuredDetails?.matchedPhrase, "高置信度确认非词组时必须移除伪短语横幅")
    }

    // MARK: - 4. LookupSession 异步无感刷新 & 移开取消竞态保护

    func testLookupSessionAsyncL2RefreshAndStaleHoverCancellation() async throws {
        let dbPath = makeTempCachePath()
        let userDBURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("yuewen_m3_user_\(UUID().uuidString).sqlite")
        defer {
            try? FileManager.default.removeItem(atPath: dbPath)
            try? FileManager.default.removeItem(at: userDBURL)
        }

        let userDB = UserDatabaseStore(databaseURL: userDBURL)
        let diagnostics = DiagnosticsTracker()
        let session = LookupSession(databaseStore: userDB, diagnostics: diagnostics)

        let l2Cache = TranslationCacheStore(databasePath: dbPath)
        let mockL2 = MockL2Provider(
            providerKind: .appleFoundationModels,
            available: true,
            result: JointContextualDisambiguation(
                isValidPhrase: true,
                phraseText: "spring up",
                phraseContextualMeaning: "涌现，突然出现",
                wordContextualMeaning: "涌出，跃起",
                confidence: 0.93,
                provider: .appleFoundationModels
            )
        )
        session.l2Disambiguator = L2ContextualDisambiguationService(
            cacheStore: l2Cache,
            onDeviceProvider: mockL2,
            remoteProvider: nil
        )

        let baseline = HoverLookupResult(
            kind: .singleWord,
            pageIndex: 0,
            spokenText: "spring",
            sourceLanguage: "en",
            primaryPageRect: CGRect(x: 60, y: 120, width: 38, height: 14),
            contextSentence: "New bookstores spring up across the old district every autumn.",
            contextualTranslation: "春天",
            dictionaryTranslation: "春天；弹簧；涌现",
            structuredDetails: StructuredDictionaryDetails(
                headword: "spring",
                primarySense: "春天",
                secondarySenses: ["弹簧", "涌现"],
                ipa: "/sprɪŋ/"
            )
        )
        session.hoverLookupTarget = baseline

        let applied = await session.refineCurrentHoverWithL2(debounceNanoseconds: 0)
        XCTAssertTrue(applied)
        XCTAssertEqual(session.hoverLookupTarget?.contextualTranslation, "涌出；跃起")
        XCTAssertEqual(session.hoverLookupTarget?.structuredDetails?.matchedPhrase?.meaning, "涌现；突然出现")

        // 模拟笔尖悬停到未缓存新词后快速移开：clearHoverLookup 递增 token，防抖中的旧 L2 任务必须取消且绝不回写污染 UI
        let uncachedHover = HoverLookupResult(
            kind: .singleWord,
            pageIndex: 0,
            spokenText: "current",
            sourceLanguage: "en",
            primaryPageRect: CGRect(x: 120, y: 120, width: 42, height: 14),
            contextSentence: "The electric current flows through the superconductor without resistance.",
            contextualTranslation: "当前的",
            dictionaryTranslation: "当前的；电流；水流",
            structuredDetails: StructuredDictionaryDetails(
                headword: "current",
                primarySense: "当前的",
                secondarySenses: ["电流", "水流"],
                ipa: "/ˈkʌrənt/"
            )
        )
        session.hoverLookupTarget = uncachedHover
        let staleTask = Task { @MainActor in
            await session.refineCurrentHoverWithL2(debounceNanoseconds: 140_000_000)
        }
        try? await Task.sleep(nanoseconds: 15_000_000)
        session.clearHoverLookup()
        let staleResult = await staleTask.value
        XCTAssertFalse(staleResult)
        XCTAssertNil(session.hoverLookupTarget, "笔尖移开后悬停态必须保持清空，绝不被迟到 L2 结果覆盖")
    }
}
