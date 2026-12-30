import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// L2 深度语境层联合推理请求（「单词 + 词组」单次同出）。
public struct L2JointDisambiguationRequest: Sendable {
    public let targetWord: String
    public let candidatePhrase: String?
    public let contextSentence: String
    public let sourceLanguage: String
    public let targetLanguage: String
    public let domainHint: String?
    public let candidateSenses: [String]

    public init(
        targetWord: String,
        candidatePhrase: String? = nil,
        contextSentence: String,
        sourceLanguage: String,
        targetLanguage: String,
        domainHint: String? = nil,
        candidateSenses: [String] = []
    ) {
        self.targetWord = targetWord.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedPhrase = candidatePhrase?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.candidatePhrase = (trimmedPhrase?.isEmpty == false) ? trimmedPhrase : nil
        self.contextSentence = contextSentence.trimmingCharacters(in: .whitespacesAndNewlines)
        self.sourceLanguage = sourceLanguage
        self.targetLanguage = targetLanguage
        self.domainHint = domainHint
        self.candidateSenses = candidateSenses
    }

    public var cacheKeyInput: JointDisambiguationCacheKeyInput {
        JointDisambiguationCacheKeyInput(
            targetWord: targetWord,
            candidatePhrase: candidatePhrase,
            contextSentence: contextSentence,
            sourceLanguage: sourceLanguage,
            targetLanguage: targetLanguage,
            domainHint: domainHint
        )
    }
}

/// L2 深度语境消歧提供方协议（支持 Apple iOS 26 端侧 Foundation Models、OpenAI 兼容 API 及单元测试桩）。
public protocol L2JointDisambiguationProviding: Sendable {
    var providerKind: L2DisambiguationProviderKind { get }
    var isAvailable: Bool { get async }
    func disambiguate(_ request: L2JointDisambiguationRequest) async throws -> JointContextualDisambiguation?
}

// MARK: - iOS 26 端侧 Apple Foundation Models 提供方（零流量免费语境消歧）

#if canImport(FoundationModels)
@available(iOS 26.0, *)
@Generable
struct FMJointDisambiguationSchema {
    @Guide(description: "True only if candidate phrase or an idiomatic multi-word expression containing the target word is actively used as a phrase in this sentence.")
    var isValidPhrase: Bool

    @Guide(description: "The matched phrase text in the source language, or empty string if isValidPhrase is false.")
    var phraseText: String

    @Guide(description: "Concise pure translation of the phrase in the target language with no POS tags or commentary, or empty string if isValidPhrase is false.")
    var phraseContextualMeaning: String

    @Guide(description: "Concise pure translation of the target word itself in this exact sentence context, with no POS labels, dictionary names, or explanations.")
    var wordContextualMeaning: String

    @Guide(description: "Optional single-character domain tag such as 医/法/数/金/计/生/物/化/俚/口, or empty string.")
    var recommendedSenseTag: String

    @Guide(description: "Confidence score between 0.0 and 1.0.")
    var confidence: Double
}
#endif

/// iOS 26 原生端侧 Foundation Models 联合消歧适配器：
/// 仅在支持且已就绪的 Apple Intelligence 设备上零流量运行；模拟器或不支持设备上 `isAvailable` 直接返回 `false`，绝不触发系统弹窗或报错。
public struct AppleFoundationModelsDisambiguator: L2JointDisambiguationProviding {
    public let providerKind: L2DisambiguationProviderKind = .appleFoundationModels

    public init() {}

    public var isAvailable: Bool {
        get async {
            #if canImport(FoundationModels)
            if #available(iOS 26.0, *) {
                if case .available = SystemLanguageModel.default.availability {
                    return true
                }
            }
            #endif
            return false
        }
    }

    public func disambiguate(_ request: L2JointDisambiguationRequest) async throws -> JointContextualDisambiguation? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            guard case .available = SystemLanguageModel.default.availability else {
                return nil
            }
            let instructions = """
            You are a precise bilingual reading assistant performing lexical disambiguation.
            Return ONLY concise pure translations in the target language without part-of-speech labels, dictionary names, or meta explanations.
            """
            var lines: [String] = [
                "Source language: \(request.sourceLanguage)",
                "Target language: \(request.targetLanguage)",
                "Target word: \(request.targetWord)"
            ]
            if let phrase = request.candidatePhrase {
                lines.append("Candidate phrase: \(phrase)")
            }
            if let domain = request.domainHint, !domain.isEmpty {
                lines.append("Domain hint: \(domain)")
            }
            if !request.candidateSenses.isEmpty {
                lines.append("Offline candidate senses: \(request.candidateSenses.prefix(5).joined(separator: "；"))")
            }
            lines.append("Context sentence: \(request.contextSentence)")

            let session = LanguageModelSession(instructions: instructions)
            let response = try await session.respond(
                to: lines.joined(separator: "\n"),
                generating: FMJointDisambiguationSchema.self
            )
            let content = response.content
            let trimmedPhrase = content.phraseText.trimmingCharacters(in: .whitespacesAndNewlines)
            let trimmedPhraseMeaning = content.phraseContextualMeaning.trimmingCharacters(in: .whitespacesAndNewlines)
            let trimmedWordMeaning = content.wordContextualMeaning.trimmingCharacters(in: .whitespacesAndNewlines)
            let trimmedTag = content.recommendedSenseTag.trimmingCharacters(in: .whitespacesAndNewlines)

            return JointContextualDisambiguation(
                isValidPhrase: content.isValidPhrase && !trimmedPhraseMeaning.isEmpty,
                phraseText: trimmedPhrase.isEmpty ? request.candidatePhrase : trimmedPhrase,
                phraseContextualMeaning: trimmedPhraseMeaning.isEmpty ? nil : trimmedPhraseMeaning,
                wordContextualMeaning: trimmedWordMeaning,
                recommendedSenseTag: trimmedTag.isEmpty ? nil : trimmedTag,
                confidence: min(1.0, max(0.0, content.confidence)),
                provider: .appleFoundationModels,
                fromCache: false
            )
        }
        #endif
        return nil
    }
}

// MARK: - OpenAI 兼容 API 联合消歧回退提供方

public struct OpenAIJointDisambiguator: L2JointDisambiguationProviding {
    public static let defaultAPIKeyAccount = "default_openai_compatible_key"
    public let providerKind: L2DisambiguationProviderKind = .openAICompatible
    private let client: OpenAICompatibleClient
    private let configProvider: @Sendable () -> OpenAIAPIConfiguration
    private let apiKeyProvider: @Sendable () -> String?

    public init(
        client: OpenAICompatibleClient = OpenAICompatibleClient(),
        configProvider: @escaping @Sendable () -> OpenAIAPIConfiguration,
        apiKeyProvider: @escaping @Sendable () -> String? = {
            KeychainStore.readSecret(account: OpenAIJointDisambiguator.defaultAPIKeyAccount)
        }
    ) {
        self.client = client
        self.configProvider = configProvider
        self.apiKeyProvider = apiKeyProvider
    }

    public var isAvailable: Bool {
        get async {
            let key = apiKeyProvider()?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return !key.isEmpty
        }
    }

    public func disambiguate(_ request: L2JointDisambiguationRequest) async throws -> JointContextualDisambiguation? {
        guard let rawKey = apiKeyProvider()?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawKey.isEmpty else {
            return nil
        }
        let config = configProvider()
        let resp = try await client.disambiguateJointly(
            targetWord: request.targetWord,
            candidatePhrase: request.candidatePhrase,
            contextSentence: request.contextSentence,
            sourceLanguage: request.sourceLanguage,
            targetLanguage: request.targetLanguage,
            domainHint: request.domainHint,
            candidateSenses: request.candidateSenses,
            config: config,
            apiKey: rawKey
        )
        return JointContextualDisambiguation(
            isValidPhrase: resp.isValidPhrase,
            phraseText: resp.phraseText ?? request.candidatePhrase,
            phraseContextualMeaning: resp.phraseContextualMeaning,
            wordContextualMeaning: resp.wordContextualMeaning,
            recommendedSenseTag: resp.recommendedSenseTag,
            confidence: min(1.0, max(0.0, resp.confidence ?? 0.86)),
            provider: .openAICompatible,
            fromCache: false
        )
    }
}

// MARK: - L2 联合消歧编排服务（缓存 < 5ms -> 端侧 Foundation Models -> OpenAI API -> 静默回退）

public final class L2ContextualDisambiguationService: Sendable {
    private let cacheStore: TranslationCacheStore
    private let onDeviceProvider: L2JointDisambiguationProviding?
    private let remoteProvider: L2JointDisambiguationProviding?

    public init(
        cacheStore: TranslationCacheStore,
        onDeviceProvider: L2JointDisambiguationProviding? = AppleFoundationModelsDisambiguator(),
        remoteProvider: L2JointDisambiguationProviding? = nil
    ) {
        self.cacheStore = cacheStore
        self.onDeviceProvider = onDeviceProvider
        self.remoteProvider = remoteProvider
    }

    /// 极速查询 `TranslationCacheStore`（内存热缓存 `< 0.1ms`，SQLite `< 2ms`，稳守 `< 5ms` 红线）。
    public func cachedDisambiguation(for request: L2JointDisambiguationRequest) async -> JointContextualDisambiguation? {
        guard !request.targetWord.isEmpty, !request.contextSentence.isEmpty else { return nil }
        return await cacheStore.readJointDisambiguation(keyInput: request.cacheKeyInput)
    }

    /// 执行完整 L2 联合语境消歧链：
    /// 1. 优先查 `TranslationCacheStore`（命中 `< 5ms` 直接返回）；
    /// 2. 未命中优先尝试 iOS 26 端侧 `FoundationModels`（零流量免费）；
    /// 3. 端侧不可用/失败时回退至用户已配置的 OpenAI 兼容 API；
    /// 4. 输出经 `TranslationSanitizer` 严格净化，任何非译文/垃圾/异常均静默回退返回 `nil` 保护 L1 词卡。
    public func resolve(
        _ request: L2JointDisambiguationRequest,
        allowRemoteFallback: Bool = true
    ) async -> JointContextualDisambiguation? {
        guard !request.targetWord.isEmpty, !request.contextSentence.isEmpty else { return nil }

        let keyInput = request.cacheKeyInput
        if let cached = await cacheStore.readJointDisambiguation(keyInput: keyInput) {
            return cached
        }

        if Task.isCancelled { return nil }

        // 优先级 1：iOS 26 端侧 Foundation Models（免费、离线、零流量）
        if let onDevice = onDeviceProvider, await onDevice.isAvailable {
            if let raw = try? await onDevice.disambiguate(request),
               let clean = Self.sanitize(raw, request: request) {
                await cacheStore.writeJointDisambiguation(clean, for: keyInput)
                return clean
            }
        }

        if Task.isCancelled { return nil }

        // 优先级 2：用户配置的 OpenAI 兼容 API
        if allowRemoteFallback, let remote = remoteProvider, await remote.isAvailable {
            if let raw = try? await remote.disambiguate(request),
               let clean = Self.sanitize(raw, request: request) {
                await cacheStore.writeJointDisambiguation(clean, for: keyInput)
                return clean
            }
        }

        return nil
    }

    /// 严格净化 L2 输出，确保词卡中绝不混入词性标签、词典品牌或报错/说明废话。
    public static func sanitize(
        _ raw: JointContextualDisambiguation,
        request: L2JointDisambiguationRequest
    ) -> JointContextualDisambiguation? {
        let cleanWord = TranslationSanitizer.pureTranslation(raw.wordContextualMeaning, maxSegments: 2)
        let cleanPhraseMeaningRaw = raw.phraseContextualMeaning.map {
            TranslationSanitizer.pureTranslation($0, maxSegments: 2)
        }
        let cleanPhraseMeaning = (cleanPhraseMeaningRaw?.isEmpty == false) ? cleanPhraseMeaningRaw : nil

        guard isAcceptableMeaning(cleanWord, sourceText: request.targetWord, targetLanguage: request.targetLanguage)
            || (raw.isValidPhrase && cleanPhraseMeaning != nil) else {
            return nil
        }

        let validPhrase = raw.isValidPhrase && cleanPhraseMeaning != nil
        let resolvedPhraseText: String? = {
            guard validPhrase else { return nil }
            let rawText = raw.phraseText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !rawText.isEmpty { return rawText }
            return request.candidatePhrase
        }()

        let resolvedWordMeaning: String
        if isAcceptableMeaning(cleanWord, sourceText: request.targetWord, targetLanguage: request.targetLanguage) {
            resolvedWordMeaning = cleanWord
        } else if let pm = cleanPhraseMeaning {
            resolvedWordMeaning = pm
        } else {
            return nil
        }

        let cleanDomainTag = TranslationSanitizer.sanitizeSingleDomainTag(raw.recommendedSenseTag)

        return JointContextualDisambiguation(
            isValidPhrase: validPhrase,
            phraseText: resolvedPhraseText,
            phraseContextualMeaning: validPhrase ? cleanPhraseMeaning : nil,
            wordContextualMeaning: resolvedWordMeaning,
            recommendedSenseTag: cleanDomainTag,
            confidence: min(1.0, max(0.0, raw.confidence)),
            provider: raw.provider,
            fromCache: raw.fromCache
        )
    }

    private static func isAcceptableMeaning(_ meaning: String, sourceText: String, targetLanguage: String) -> Bool {
        let trimmed = meaning.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 48 else { return false }
        let blockedSubstrings = [
            "基础直译模式", "配置兼容 API", "无法翻译", "翻译失败", "sorry", "cannot translate", "as an ai"
        ]
        let lower = trimmed.lowercased()
        for bad in blockedSubstrings where lower.contains(bad) {
            return false
        }
        if targetLanguage.lowercased().hasPrefix("zh") {
            // 若中文目标语下只原样回显了英文词且无中文字符，视为未有效消歧
            let hasCJK = trimmed.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) }
            if !hasCJK && lower == sourceText.lowercased() {
                return false
            }
        }
        return true
    }
}
