import Foundation
import NaturalLanguage
import Observation

public enum TranslationMode: String, Codable, Sendable {
    case basicDirect = "basic_direct"
    case contextAware = "context_aware"

    public var badgeTitle: String {
        switch self {
        case .basicDirect:
            return "离线语境直译"
        case .contextAware:
            return "语境释义"
        }
    }
}

public enum TranslationEngineKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case systemAppleTranslation = "apple_system_translation"
    case openAICompatible = "openai_compatible"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .systemAppleTranslation:
            return "设备端系统翻译（支持整句语境对齐）"
        case .openAICompatible:
            return "兼容 API（云端语境翻译）"
        }
    }

    public var supportsContextAware: Bool {
        switch self {
        case .systemAppleTranslation: return false
        case .openAICompatible: return true
        }
    }
}

public struct ContextTranslationRequest: Sendable {
    public let requestID: UUID
    public let selectionRevision: Int
    public let targetText: String
    public let contextText: String
    public let sourceLanguage: String
    public let targetLanguage: String
    public let granularity: SelectionGranularity
    public let glossaryHints: [String]
    public let domainHint: String?
    public let previousSentence: String?
    public let nextSentence: String?

    public init(
        requestID: UUID = UUID(),
        selectionRevision: Int,
        targetText: String,
        contextText: String,
        sourceLanguage: String,
        targetLanguage: String,
        granularity: SelectionGranularity,
        glossaryHints: [String] = [],
        domainHint: String? = nil,
        previousSentence: String? = nil,
        nextSentence: String? = nil
    ) {
        self.requestID = requestID
        self.selectionRevision = selectionRevision
        self.targetText = targetText
        self.contextText = contextText
        self.sourceLanguage = sourceLanguage
        self.targetLanguage = targetLanguage
        self.granularity = granularity
        self.glossaryHints = glossaryHints
        self.domainHint = domainHint
        self.previousSentence = previousSentence
        self.nextSentence = nextSentence
    }
}

public struct ContextTranslationResult: Hashable, Sendable {
    public let selectionRevision: Int
    public let targetText: String
    public let contextText: String
    public let sourceLanguage: String
    public let targetLanguage: String
    public let primaryTranslation: String
    public let partOfSpeech: String?
    public let phonetic: String?
    public let senseNote: String?
    public let otherMeanings: [String]
    public let relatedPhrases: [String]
    public let mode: TranslationMode
    public let engineName: String
    public let fromCache: Bool
    public let elapsedMs: Double

    public init(
        selectionRevision: Int,
        targetText: String,
        contextText: String,
        sourceLanguage: String,
        targetLanguage: String,
        primaryTranslation: String,
        partOfSpeech: String? = nil,
        phonetic: String? = nil,
        senseNote: String? = nil,
        otherMeanings: [String] = [],
        relatedPhrases: [String] = [],
        mode: TranslationMode,
        engineName: String,
        fromCache: Bool,
        elapsedMs: Double
    ) {
        self.selectionRevision = selectionRevision
        self.targetText = targetText
        self.contextText = contextText
        self.sourceLanguage = sourceLanguage
        self.targetLanguage = targetLanguage
        self.primaryTranslation = primaryTranslation
        self.partOfSpeech = partOfSpeech
        self.phonetic = phonetic
        self.senseNote = senseNote
        self.otherMeanings = otherMeanings
        self.relatedPhrases = relatedPhrases
        self.mode = mode
        self.engineName = engineName
        self.fromCache = fromCache
        self.elapsedMs = elapsedMs
    }
}

public struct SavedDictionaryEntry: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    public var wordOrPhrase: String
    public var translation: String
    public var contextSentence: String
    public let sourceLanguage: String
    public let targetLanguage: String
    public let documentFingerprint: String
    public let pageIndex: Int
    public var note: String?
    public let savedAt: Date

    public init(
        id: UUID = UUID(),
        wordOrPhrase: String,
        translation: String,
        contextSentence: String,
        sourceLanguage: String,
        targetLanguage: String,
        documentFingerprint: String,
        pageIndex: Int,
        note: String? = nil,
        savedAt: Date = Date()
    ) {
        self.id = id
        self.wordOrPhrase = wordOrPhrase
        self.translation = translation
        self.contextSentence = contextSentence
        self.sourceLanguage = sourceLanguage
        self.targetLanguage = targetLanguage
        self.documentFingerprint = documentFingerprint
        self.pageIndex = pageIndex
        self.note = note
        self.savedAt = savedAt
    }

    private enum CodingKeys: String, CodingKey {
        case id, wordOrPhrase, translation, contextSentence, sourceLanguage, targetLanguage, documentFingerprint, pageIndex, note, savedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        self.wordOrPhrase = try c.decode(String.self, forKey: .wordOrPhrase)
        self.translation = try c.decode(String.self, forKey: .translation)
        self.contextSentence = try c.decodeIfPresent(String.self, forKey: .contextSentence) ?? ""
        self.sourceLanguage = try c.decodeIfPresent(String.self, forKey: .sourceLanguage) ?? "en"
        self.targetLanguage = try c.decodeIfPresent(String.self, forKey: .targetLanguage) ?? "zh-Hans"
        self.documentFingerprint = try c.decodeIfPresent(String.self, forKey: .documentFingerprint) ?? ""
        self.pageIndex = try c.decodeIfPresent(Int.self, forKey: .pageIndex) ?? 0
        self.note = try c.decodeIfPresent(String.self, forKey: .note)
        self.savedAt = try c.decodeIfPresent(Date.self, forKey: .savedAt) ?? Date()
    }
}

public protocol DictionaryPersisting: Sendable {
    func loadDictionaryEntries() async -> [SavedDictionaryEntry]
    func upsertDictionaryEntry(_ entry: SavedDictionaryEntry) async
    func deleteDictionaryEntry(id: UUID) async
}

@MainActor
public protocol DirectTranslationProvider: Sendable {
    func translateDirectly(text: String, sourceLanguage: String, targetLanguage: String) async throws -> String
}

public enum DirectTranslationFallbackError: LocalizedError, Sendable {
    case requiresPhysicalDeviceTranslationSession

    public var errorDescription: String? {
        switch self {
        case .requiresPhysicalDeviceTranslationSession:
            return "系统本地翻译会话仅在真机 iPadOS 上受支持（模拟器不可用）；可直接在真机测试，或在设置中配置兼容 API 测试语境翻译。"
        }
    }
}

public struct UnavailableDirectTranslationProvider: DirectTranslationProvider {
    public init() {}

    public func translateDirectly(text: String, sourceLanguage: String, targetLanguage: String) async throws -> String {
        throw DirectTranslationFallbackError.requiresPhysicalDeviceTranslationSession
    }
}

/// 语境翻译调度中心：管理确定性上下文截取、缓存键隔离、请求取消、防串台版本校验与个人词典保存。
@MainActor
@Observable
public final class ContextTranslationEngine {
    public static let apiKeyAccount = "default_openai_compatible_key"

    public private(set) var activeSelectionRevision: Int = 0
    public private(set) var savedEntries: [SavedDictionaryEntry] = []

    private let cacheStore: TranslationCacheStore
    private let openAIClient: OpenAICompatibleClient
    private let directProvider: DirectTranslationProvider
    private let dictionaryStore: (any DictionaryPersisting)?
    private var inFlightTask: Task<Result<ContextTranslationResult, Error>, Never>?

    public init(
        cacheStore: TranslationCacheStore = TranslationCacheStore(),
        openAIClient: OpenAICompatibleClient = OpenAICompatibleClient(),
        directProvider: DirectTranslationProvider = UnavailableDirectTranslationProvider(),
        dictionaryStore: (any DictionaryPersisting)? = nil
    ) {
        self.cacheStore = cacheStore
        self.openAIClient = openAIClient
        self.directProvider = directProvider
        self.dictionaryStore = dictionaryStore
    }

    public func loadPersistedDictionary() async {
        guard let dictionaryStore else { return }
        savedEntries = await dictionaryStore.loadDictionaryEntries()
    }

    nonisolated public static func detectLanguageCode(for text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "en" }

        var hanCount = 0
        var kanaCount = 0
        var hangulCount = 0
        var asciiLatinCount = 0
        var accentedLatinCount = 0
        var cyrillicCount = 0
        var arabicCount = 0

        for scalar in trimmed.unicodeScalars {
            let v = scalar.value
            if (0x4E00...0x9FFF).contains(v) || (0x3400...0x4DBF).contains(v) {
                hanCount += 1
            } else if (0x3040...0x30FF).contains(v) {
                kanaCount += 1
            } else if (0xAC00...0xD7AF).contains(v) {
                hangulCount += 1
            } else if (0x0400...0x04FF).contains(v) {
                cyrillicCount += 1
            } else if (0x0600...0x06FF).contains(v) {
                arabicCount += 1
            } else if (0x0041...0x005A).contains(v) || (0x0061...0x007A).contains(v) {
                asciiLatinCount += 1
            } else if (0x00C0...0x024F).contains(v) {
                accentedLatinCount += 1
            }
        }

        if kanaCount >= 1 { return "ja" }
        if hangulCount >= 2 { return "ko" }
        if hanCount > 0 && hanCount >= asciiLatinCount { return "zh-Hans" }

        let totalLetters = asciiLatinCount + accentedLatinCount + cyrillicCount + arabicCount
        let isMostlyASCIIEnglish = (totalLetters > 0)
            && (cyrillicCount == 0 && arabicCount == 0 && accentedLatinCount == 0)
            && (Double(asciiLatinCount) / Double(totalLetters) >= 0.85)

        // 纯 ASCII 英文/公式短句禁止被 NLLanguageRecognizer 误判为波兰语 (pl) 等小语种
        if isMostlyASCIIEnglish && asciiLatinCount < 24 {
            return "en"
        }

        let recognizer = NLLanguageRecognizer()
        recognizer.processString(trimmed)
        let hypotheses = recognizer.languageHypotheses(withMaximum: 4)
        if isMostlyASCIIEnglish {
            let enScore = hypotheses[.english] ?? 0
            if let best = hypotheses.max(by: { $0.value < $1.value }),
               best.key != .undetermined,
               best.key != .english,
               best.value >= 0.92,
               enScore < 0.08,
               asciiLatinCount >= 28 {
                return best.key.rawValue
            }
            return "en"
        }

        if let best = hypotheses.max(by: { $0.value < $1.value }),
           best.key != .undetermined,
           best.value >= 0.55 {
            return best.key.rawValue
        }
        return "en"
    }

    public static func extractDeterministicContext(from selection: PrototypeTextSelection) -> String {
        switch selection.granularity {
        case .character, .word, .phrase, .customRange:
            return selection.contextSentence
        case .sentence, .paragraph:
            let full = selection.surroundingParagraph
            if full.count <= 800 {
                return full
            }
            return String(full.prefix(800))
        }
    }

    public func cancelPendingTranslation() {
        inFlightTask?.cancel()
        inFlightTask = nil
    }

    /// 执行翻译，内置请求去重取消与选区版本号验证（过期请求结果一律丢弃，绝不污染当前界面）。
    public func translate(
        request: ContextTranslationRequest,
        engineKind: TranslationEngineKind,
        openAIConfig: OpenAIAPIConfiguration,
        apiKeyOverride: String? = nil,
        diagnostics: DiagnosticsTracker? = nil
    ) async throws -> ContextTranslationResult? {
        activeSelectionRevision = request.selectionRevision
        inFlightTask?.cancel()

        let effectiveContext: String = engineKind.supportsContextAware ? request.contextText : ""
        let modelIdentifier = engineKind == .openAICompatible ? openAIConfig.modelName : "apple_system"
        let mode: TranslationMode = engineKind.supportsContextAware ? .contextAware : .basicDirect
        let glossarySig = request.glossaryHints.sorted().joined(separator: "|")

        let cacheKeyInput = TranslationCacheKeyInput(
            selectedText: request.targetText,
            contextText: effectiveContext,
            sourceLanguage: request.sourceLanguage,
            targetLanguage: request.targetLanguage,
            engineID: engineKind.rawValue,
            modelID: modelIdentifier,
            translationType: request.granularity.rawValue,
            glossarySignature: glossarySig
        )

        let cacheStart = CFAbsoluteTimeGetCurrent()
        if let cached = await cacheStore.read(keyInput: cacheKeyInput) {
            let cacheMs = (CFAbsoluteTimeGetCurrent() - cacheStart) * 1000.0
            diagnostics?.recordCacheReadMs(cacheMs)
            diagnostics?.recordTranslationLatencyMs(cacheMs)
            guard request.selectionRevision == activeSelectionRevision else { return nil }
            return ContextTranslationResult(
                selectionRevision: request.selectionRevision,
                targetText: request.targetText,
                contextText: effectiveContext,
                sourceLanguage: request.sourceLanguage,
                targetLanguage: request.targetLanguage,
                primaryTranslation: cached.primaryTranslation,
                partOfSpeech: cached.partOfSpeech,
                phonetic: cached.phonetic,
                senseNote: cached.senseNote,
                otherMeanings: cached.otherMeanings,
                relatedPhrases: cached.relatedPhrases,
                mode: TranslationMode(rawValue: cached.modeRaw) ?? mode,
                engineName: cached.engineDisplayName,
                fromCache: true,
                elapsedMs: cacheMs
            )
        }

        let start = CFAbsoluteTimeGetCurrent()
        let task = Task<Result<ContextTranslationResult, Error>, Never> {
            do {
                try Task.checkCancellation()
                let result: ContextTranslationResult
                switch engineKind {
                case .systemAppleTranslation:
                    // 绝不自动降级/偷换为外部网络引擎
                    let translated = try await directProvider.translateDirectly(
                        text: request.targetText,
                        sourceLanguage: request.sourceLanguage,
                        targetLanguage: request.targetLanguage
                    )
                    let elapsed = (CFAbsoluteTimeGetCurrent() - start) * 1000.0
                    result = ContextTranslationResult(
                        selectionRevision: request.selectionRevision,
                        targetText: request.targetText,
                        contextText: "",
                        sourceLanguage: request.sourceLanguage,
                        targetLanguage: request.targetLanguage,
                        primaryTranslation: translated,
                        senseNote: nil,
                        mode: .basicDirect,
                        engineName: engineKind.displayName,
                        fromCache: false,
                        elapsedMs: elapsed
                    )
                case .openAICompatible:
                    let key = apiKeyOverride ?? KeychainStore.readSecret(account: Self.apiKeyAccount) ?? ""
                    let payload = try await openAIClient.translateContextually(
                        targetText: request.targetText,
                        contextText: effectiveContext,
                        sourceLanguage: request.sourceLanguage,
                        targetLanguage: request.targetLanguage,
                        granularity: request.granularity,
                        glossaryHints: request.glossaryHints,
                        config: openAIConfig,
                        apiKey: key,
                        domainHint: request.domainHint,
                        previousSentence: request.previousSentence,
                        nextSentence: request.nextSentence
                    )
                    guard OpenAICompatibleClient.isQualityAcceptable(
                        payload,
                        targetText: request.targetText,
                        targetLanguage: request.targetLanguage
                    ) else {
                        throw OpenAIClientError.emptyResponse
                    }
                    let cleanNote: String? = {
                        guard let note = payload.senseNote?.trimmingCharacters(in: .whitespacesAndNewlines),
                              !note.isEmpty,
                              !note.contains("基础直译模式未注入上下文") else {
                            return nil
                        }
                        return note
                    }()
                    let elapsed = (CFAbsoluteTimeGetCurrent() - start) * 1000.0
                    result = ContextTranslationResult(
                        selectionRevision: request.selectionRevision,
                        targetText: request.targetText,
                        contextText: effectiveContext,
                        sourceLanguage: request.sourceLanguage,
                        targetLanguage: request.targetLanguage,
                        primaryTranslation: payload.translation.trimmingCharacters(in: .whitespacesAndNewlines),
                        partOfSpeech: payload.partOfSpeech,
                        phonetic: payload.phonetic,
                        senseNote: cleanNote,
                        otherMeanings: payload.otherMeanings ?? [],
                        relatedPhrases: payload.relatedPhrases ?? [],
                        mode: .contextAware,
                        engineName: "\(openAIConfig.providerPresetName) (\(openAIConfig.modelName))",
                        fromCache: false,
                        elapsedMs: elapsed
                    )
                }
                return .success(result)
            } catch {
                return .failure(error)
            }
        }

        inFlightTask = task

        let outcome = await task.value
        if Task.isCancelled || request.selectionRevision != activeSelectionRevision {
            return nil
        }

        let result = try outcome.get()
        diagnostics?.recordTranslationLatencyMs(result.elapsedMs)

        let cacheRecord = CachedTranslationRecord(
            primaryTranslation: result.primaryTranslation,
            partOfSpeech: result.partOfSpeech,
            phonetic: result.phonetic,
            senseNote: result.senseNote,
            otherMeanings: result.otherMeanings,
            relatedPhrases: result.relatedPhrases,
            modeRaw: result.mode.rawValue,
            engineDisplayName: result.engineName
        )
        await cacheStore.write(cacheRecord, for: cacheKeyInput)

        // 二次检查，防止写缓存期间选区再次更新
        guard request.selectionRevision == activeSelectionRevision else {
            return nil
        }
        return result
    }

    public func matchingGlossaryHints(for selection: PrototypeTextSelection, limit: Int = 5) -> [String] {
        let haystack = (selection.selectedNormalizedText + " " + selection.contextSentence).lowercased()
        var hints: [String] = []
        for entry in savedEntries {
            let term = entry.wordOrPhrase.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !term.isEmpty else { continue }
            let lowerTerm = term.lowercased()
            let matched: Bool = {
                let isASCII = lowerTerm.unicodeScalars.allSatisfy { $0.isASCII }
                guard isASCII else {
                    return haystack.contains(lowerTerm)
                }
                let escaped = NSRegularExpression.escapedPattern(for: lowerTerm)
                let pattern = "(?<![a-z0-9])\(escaped)(?![a-z0-9])"
                return haystack.range(of: pattern, options: .regularExpression) != nil
            }()
            if matched {
                hints.append("\(term) => \(entry.translation)")
                if hints.count >= limit { break }
            }
        }
        return hints
    }

    public func saveUserTranslation(from selection: PrototypeTextSelection, result: ContextTranslationResult, note: String? = nil) {
        let entry = SavedDictionaryEntry(
            wordOrPhrase: selection.selectedNormalizedText,
            translation: result.primaryTranslation,
            contextSentence: selection.contextSentence,
            sourceLanguage: result.sourceLanguage,
            targetLanguage: result.targetLanguage,
            documentFingerprint: selection.documentFingerprint,
            pageIndex: selection.pageIndex,
            note: note
        )
        upsertEntry(entry)
    }

    public func upsertEntry(_ entry: SavedDictionaryEntry) {
        if let idx = savedEntries.firstIndex(where: { $0.id == entry.id }) {
            savedEntries[idx] = entry
        } else if !savedEntries.contains(where: {
            $0.wordOrPhrase == entry.wordOrPhrase && $0.contextSentence == entry.contextSentence
        }) {
            savedEntries.insert(entry, at: 0)
        }
        if let dictionaryStore {
            Task {
                await dictionaryStore.upsertDictionaryEntry(entry)
            }
        }
    }

    public func deleteEntry(id: UUID) {
        savedEntries.removeAll { $0.id == id }
        if let dictionaryStore {
            Task {
                await dictionaryStore.deleteDictionaryEntry(id: id)
            }
        }
    }

    public func replaceAllSavedEntries(_ entries: [SavedDictionaryEntry]) {
        savedEntries = entries
    }

    /// 离线增强语境翻译快捷入口（短语最长匹配 + 上下文词义重排 + 结构平滑，零假音译/零提示废话）。
    public static func offlineContextTranslate(
        text: String,
        contextText: String = "",
        pack: DictionaryPackKind = .general,
        dictionaryService: DictionaryDatabaseService = .shared
    ) -> String {
        ContextualWordAligner.translateOfflineContextually(
            text: text,
            contextText: contextText,
            pack: pack,
            dictionaryService: dictionaryService
        ).translation
    }

    /// 离线选区语境翻译结果构造器（与词卡首选义严格对齐，无截断与占位提示）。
    public static func offlineContextResult(
        for selection: PrototypeTextSelection,
        targetLanguage: String = "zh-Hans",
        savedEntries: [SavedDictionaryEntry] = [],
        pack: DictionaryPackKind = .general,
        dictionaryService: DictionaryDatabaseService = .shared
    ) -> ContextTranslationResult {
        let trimmed = selection.selectedNormalizedText.trimmingCharacters(in: .whitespacesAndNewlines)
        let context = extractDeterministicContext(from: selection)
        let isWordOrSinglePhrase = selection.granularity == .word
            || !trimmed.contains(" ")
            || HoverLookupEngine.knownCollocations[trimmed.lowercased()] != nil
            || dictionaryService.containsMultiWordPhrase(trimmed)

        let primary: String
        let senseNote: String?
        let otherMeanings: [String]
        let relatedPhrases: [String]

        let preferredPOS = SentenceMorphAnalyzer.preferredPOS(for: trimmed, inSentence: context)
        let topicWeights = DocumentTopicProfiler.domainWeights(forSentence: context, pack: pack)
        let matchedPhrase = trimmed.contains(" ") ? dictionaryService.probePhrase(inSentence: trimmed, pack: pack) : nil

        if isWordOrSinglePhrase {
            let dual = HoverLookupEngine.dualMeanings(
                for: trimmed,
                contextSentence: context,
                savedEntries: savedEntries,
                dictionaryPack: pack,
                preferredPOS: preferredPOS,
                topicDomainWeights: topicWeights,
                matchedPhrase: matchedPhrase,
                dictionaryService: dictionaryService
            )
            primary = dual.contextMeaning
            let cleanSummary = TranslationSanitizer.pureTranslation(dual.dictionarySummary, maxSegments: 5)
            senseNote = cleanSummary.isEmpty || cleanSummary == dual.contextMeaning ? nil : cleanSummary
            let dbDetails = dictionaryService.lookup(
                wordOrPhrase: trimmed,
                pack: pack,
                preferredPOS: preferredPOS,
                topicDomainWeights: topicWeights,
                matchedPhrase: matchedPhrase
            )?.structuredDetails
            otherMeanings = dbDetails?.secondarySenses ?? []
            relatedPhrases = dbDetails?.collocations ?? []
        } else {
            let offline = ContextualWordAligner.translateOfflineContextually(
                text: trimmed,
                contextText: context,
                pack: pack,
                dictionaryService: dictionaryService
            )
            primary = offline.translation.isEmpty ? trimmed : offline.translation
            senseNote = nil
            otherMeanings = []
            relatedPhrases = []
        }

        let domainSuffix = pack.singleCharDomainTag.map { " · \($0)" } ?? ""
        return ContextTranslationResult(
            selectionRevision: selection.selectionRevision,
            targetText: selection.selectedNormalizedText,
            contextText: context,
            sourceLanguage: detectLanguageCode(for: trimmed),
            targetLanguage: targetLanguage,
            primaryTranslation: primary,
            partOfSpeech: nil,
            phonetic: nil,
            senseNote: senseNote,
            otherMeanings: otherMeanings,
            relatedPhrases: relatedPhrases,
            mode: .contextAware,
            engineName: "离线语境对齐\(domainSuffix)",
            fromCache: false,
            elapsedMs: 0.4
        )
    }

    /// 优先调用指定引擎；在网络超时、接口错误或输出质量校验未通过时安全降级至离线语境增强引擎。
    public func translateWithOfflineFallback(
        request: ContextTranslationRequest,
        engineKind: TranslationEngineKind,
        openAIConfig: OpenAIAPIConfiguration,
        dictionaryPack: DictionaryPackKind = .general,
        dictionaryService: DictionaryDatabaseService = .shared,
        apiKeyOverride: String? = nil,
        diagnostics: DiagnosticsTracker? = nil
    ) async -> ContextTranslationResult? {
        do {
            if let online = try await translate(
                request: request,
                engineKind: engineKind,
                openAIConfig: openAIConfig,
                apiKeyOverride: apiKeyOverride,
                diagnostics: diagnostics
            ) {
                return online
            }
            if Task.isCancelled || request.selectionRevision != activeSelectionRevision {
                return nil
            }
        } catch is CancellationError {
            return nil
        } catch {
            if Task.isCancelled || request.selectionRevision != activeSelectionRevision {
                return nil
            }
        }

        let start = CFAbsoluteTimeGetCurrent()
        let trimmed = request.targetText.trimmingCharacters(in: .whitespacesAndNewlines)
        let isWordOrKnownPhrase = request.granularity == .word
            || !trimmed.contains(" ")
            || HoverLookupEngine.knownCollocations[trimmed.lowercased()] != nil
            || dictionaryService.containsMultiWordPhrase(trimmed)

        let primary: String
        let senseNote: String?
        let otherMeanings: [String]
        let relatedPhrases: [String]

        let preferredPOS = SentenceMorphAnalyzer.preferredPOS(for: trimmed, inSentence: request.contextText)
        let topicWeights = DocumentTopicProfiler.domainWeights(forSentence: request.contextText, pack: dictionaryPack)
        let matchedPhrase = trimmed.contains(" ") ? dictionaryService.probePhrase(inSentence: trimmed, pack: dictionaryPack) : nil

        if isWordOrKnownPhrase {
            let dual = HoverLookupEngine.dualMeanings(
                for: trimmed,
                contextSentence: request.contextText,
                savedEntries: savedEntries,
                dictionaryPack: dictionaryPack,
                preferredPOS: preferredPOS,
                topicDomainWeights: topicWeights,
                matchedPhrase: matchedPhrase,
                dictionaryService: dictionaryService
            )
            primary = dual.contextMeaning
            let cleanSummary = TranslationSanitizer.pureTranslation(dual.dictionarySummary, maxSegments: 5)
            senseNote = cleanSummary.isEmpty || cleanSummary == dual.contextMeaning ? nil : cleanSummary
            let dbDetails = dictionaryService.lookup(
                wordOrPhrase: trimmed,
                pack: dictionaryPack,
                preferredPOS: preferredPOS,
                topicDomainWeights: topicWeights,
                matchedPhrase: matchedPhrase
            )?.structuredDetails
            otherMeanings = dbDetails?.secondarySenses ?? []
            relatedPhrases = dbDetails?.collocations ?? []
        } else {
            let offline = ContextualWordAligner.translateOfflineContextually(
                text: trimmed,
                contextText: request.contextText,
                pack: dictionaryPack,
                dictionaryService: dictionaryService
            )
            primary = offline.translation.isEmpty ? trimmed : offline.translation
            senseNote = nil
            otherMeanings = []
            relatedPhrases = []
        }

        let elapsed = (CFAbsoluteTimeGetCurrent() - start) * 1000.0
        let domainSuffix = dictionaryPack.singleCharDomainTag.map { " · \($0)" } ?? ""
        return ContextTranslationResult(
            selectionRevision: request.selectionRevision,
            targetText: request.targetText,
            contextText: request.contextText,
            sourceLanguage: request.sourceLanguage,
            targetLanguage: request.targetLanguage,
            primaryTranslation: primary,
            partOfSpeech: nil,
            phonetic: nil,
            senseNote: senseNote,
            otherMeanings: otherMeanings,
            relatedPhrases: relatedPhrases,
            mode: .contextAware,
            engineName: "离线语境对齐\(domainSuffix)",
            fromCache: false,
            elapsedMs: elapsed
        )
    }

    public func purgeTemporaryCacheOnly() async {
        await cacheStore.purgeAllCache()
    }
}
