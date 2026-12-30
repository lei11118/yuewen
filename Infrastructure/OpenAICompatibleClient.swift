import Foundation

public protocol HTTPTransport: Sendable {
    func perform(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

public struct URLSessionHTTPTransport: HTTPTransport {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func perform(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        return (data, http)
    }
}

public struct OpenAIAPIConfiguration: Codable, Hashable, Sendable {
    public var baseURLString: String
    public var modelName: String
    public var providerPresetName: String
    public var temperature: Double

    public init(
        baseURLString: String = "https://api.openai.com/v1",
        modelName: String = "gpt-4o-mini",
        providerPresetName: String = "OpenAI Compatible",
        temperature: Double = 0.1
    ) {
        self.baseURLString = baseURLString
        self.modelName = modelName
        self.providerPresetName = providerPresetName
        self.temperature = temperature
    }
}

public struct StructuredContextTranslationPayload: Decodable, Sendable {
    public let translation: String
    public let partOfSpeech: String?
    public let phonetic: String?
    public let senseNote: String?
    public let otherMeanings: [String]?
    public let relatedPhrases: [String]?
}

/// L2 深度语境层单次结构化「单词 + 词组」联合消歧响应负载。
public struct JointDisambiguationAPIResponse: Decodable, Sendable {
    public let isValidPhrase: Bool
    public let phraseText: String?
    public let phraseContextualMeaning: String?
    public let wordContextualMeaning: String
    public let recommendedSenseTag: String?
    public let confidence: Double?

    public init(
        isValidPhrase: Bool,
        phraseText: String? = nil,
        phraseContextualMeaning: String? = nil,
        wordContextualMeaning: String,
        recommendedSenseTag: String? = nil,
        confidence: Double? = nil
    ) {
        self.isValidPhrase = isValidPhrase
        self.phraseText = phraseText
        self.phraseContextualMeaning = phraseContextualMeaning
        self.wordContextualMeaning = wordContextualMeaning
        self.recommendedSenseTag = recommendedSenseTag
        self.confidence = confidence
    }
}

public enum OpenAIClientError: LocalizedError, Sendable {
    case invalidEndpoint
    case missingAPIKey
    case httpError(statusCode: Int, message: String)
    case emptyResponse

    public var errorDescription: String? {
        switch self {
        case .invalidEndpoint:
            return "兼容 API 地址无效，请检查设置。"
        case .missingAPIKey:
            return "尚未配置 API Key，请前往设置录入凭据或切换为系统基础直译。"
        case .httpError(let code, let message):
            return "翻译接口返回 HTTP \(code)：\(message)"
        case .emptyResponse:
            return "翻译接口未返回有效内容。"
        }
    }
}

/// 兼容 OpenAI Chat Completions 协议的语境翻译客户端（绝不在日志中泄露 API Key）。
public struct OpenAICompatibleClient: Sendable {
    private let transport: HTTPTransport

    public init(transport: HTTPTransport = URLSessionHTTPTransport()) {
        self.transport = transport
    }

    public func translateContextually(
        targetText: String,
        contextText: String,
        sourceLanguage: String,
        targetLanguage: String,
        granularity: SelectionGranularity,
        glossaryHints: [String],
        config: OpenAIAPIConfiguration,
        apiKey: String,
        domainHint: String? = nil,
        previousSentence: String? = nil,
        nextSentence: String? = nil
    ) async throws -> StructuredContextTranslationPayload {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else {
            throw OpenAIClientError.missingAPIKey
        }
        guard let endpoint = chatCompletionsURL(from: config.baseURLString) else {
            throw OpenAIClientError.invalidEndpoint
        }

        let systemPrompt = """
        You are a precise bilingual reading assistant performing Context-Aware Range Translation.
        Translate ONLY the selected TARGET span according to its exact sense inside CONTEXT, surrounding sentences, and DOMAIN.
        Do NOT translate the entire context sentence unless TARGET equals CONTEXT.
        Keep "translation" pure and natural in TARGET_LANGUAGE without part-of-speech labels, meta commentary, or fabricated phonetic transliterations; preserve genuine acronyms/proper names when standard.
        Treat GLOSSARY hints as reference terminology, never mechanical forced replacement.
        Return strict JSON with keys:
        {"translation": string, "partOfSpeech": string|null, "phonetic": string|null, "senseNote": string|null, "otherMeanings": string[], "relatedPhrases": string[]}
        """

        let glossarySection = glossaryHints.isEmpty ? "None" : glossaryHints.joined(separator: "; ")
        var promptLines = [
            "SOURCE_LANGUAGE: \(sourceLanguage)",
            "TARGET_LANGUAGE: \(targetLanguage)",
            "GRANULARITY: \(granularity.rawValue)"
        ]
        if let domainHint = domainHint?.trimmingCharacters(in: .whitespacesAndNewlines), !domainHint.isEmpty {
            promptLines.append("DOMAIN: \(domainHint)")
        }
        if let prev = previousSentence?.trimmingCharacters(in: .whitespacesAndNewlines), !prev.isEmpty {
            promptLines.append("PREVIOUS_SENTENCE: \(prev)")
        }
        promptLines.append("TARGET: \(targetText)")
        promptLines.append("CONTEXT: \(contextText)")
        if let next = nextSentence?.trimmingCharacters(in: .whitespacesAndNewlines), !next.isEmpty {
            promptLines.append("NEXT_SENTENCE: \(next)")
        }
        promptLines.append("GLOSSARY: \(glossarySection)")
        let userPrompt = promptLines.joined(separator: "\n")

        let body: [String: Any] = [
            "model": config.modelName,
            "temperature": config.temperature,
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": userPrompt]
            ]
        ]

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(trimmedKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await transport.perform(request)
        guard (200...299).contains(response.statusCode) else {
            let snippet = Self.sanitizedErrorSnippet(from: data)
            throw OpenAIClientError.httpError(statusCode: response.statusCode, message: snippet)
        }

        return try parseResponseData(data)
    }

    /// L2 深度语境层联合消歧：单次请求输出「是否为有效词组 + 词组当前语境义 + 目标词独立语境义」。
    public func disambiguateJointly(
        targetWord: String,
        candidatePhrase: String?,
        contextSentence: String,
        sourceLanguage: String,
        targetLanguage: String,
        domainHint: String? = nil,
        candidateSenses: [String] = [],
        config: OpenAIAPIConfiguration,
        apiKey: String
    ) async throws -> JointDisambiguationAPIResponse {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else {
            throw OpenAIClientError.missingAPIKey
        }
        guard let endpoint = chatCompletionsURL(from: config.baseURLString) else {
            throw OpenAIClientError.invalidEndpoint
        }

        let systemPrompt = """
        You are an ultra-concise bilingual lexical disambiguation engine.
        Given TARGET_WORD, optional CANDIDATE_PHRASE, and CONTEXT_SENTENCE, determine in one pass:
        1. Whether CANDIDATE_PHRASE (or an adjacent multi-word expression containing TARGET_WORD in CONTEXT_SENTENCE) functions as a genuine idiomatic/collocational phrase here (isValidPhrase).
        2. If isValidPhrase is true, provide phraseText and phraseContextualMeaning in TARGET_LANGUAGE.
        3. Always provide wordContextualMeaning: the concise meaning of TARGET_WORD itself in this exact sentence in TARGET_LANGUAGE.
        Rules:
        - Output PURE concise translations only (1-8 words), NO part-of-speech labels (no n./v./adj.), NO dictionary brand names, NO commentary or explanations.
        - Return STRICT JSON matching:
        {"isValidPhrase": boolean, "phraseText": string|null, "phraseContextualMeaning": string|null, "wordContextualMeaning": string, "recommendedSenseTag": string|null, "confidence": number}
        """

        var lines: [String] = [
            "SOURCE_LANGUAGE: \(sourceLanguage)",
            "TARGET_LANGUAGE: \(targetLanguage)",
            "TARGET_WORD: \(targetWord)"
        ]
        if let phrase = candidatePhrase?.trimmingCharacters(in: .whitespacesAndNewlines), !phrase.isEmpty {
            lines.append("CANDIDATE_PHRASE: \(phrase)")
        }
        if let domain = domainHint?.trimmingCharacters(in: .whitespacesAndNewlines), !domain.isEmpty {
            lines.append("DOMAIN: \(domain)")
        }
        if !candidateSenses.isEmpty {
            lines.append("OFFLINE_SENSES: \(candidateSenses.prefix(6).joined(separator: "；"))")
        }
        lines.append("CONTEXT_SENTENCE: \(contextSentence)")

        let body: [String: Any] = [
            "model": config.modelName,
            "temperature": min(config.temperature, 0.15),
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": lines.joined(separator: "\n")]
            ]
        ]

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 14
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(trimmedKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await transport.perform(request)
        guard (200...299).contains(response.statusCode) else {
            let snippet = Self.sanitizedErrorSnippet(from: data)
            throw OpenAIClientError.httpError(statusCode: response.statusCode, message: snippet)
        }

        return try parseJointDisambiguationResponseData(data)
    }

    public func testConnection(config: OpenAIAPIConfiguration, apiKey: String) async throws -> String {
        let payload = try await translateContextually(
            targetText: "bank",
            contextText: "The boat reached the river bank.",
            sourceLanguage: "en",
            targetLanguage: "zh-Hans",
            granularity: .word,
            glossaryHints: [],
            config: config,
            apiKey: apiKey
        )
        return payload.translation
    }

    public static func isQualityAcceptable(
        _ payload: StructuredContextTranslationPayload,
        targetText: String,
        targetLanguage: String
    ) -> Bool {
        let trans = payload.translation.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trans.isEmpty else { return false }
        if trans.contains("基础直译模式未注入上下文") || trans.contains("配置兼容 API") {
            return false
        }
        if targetLanguage.lowercased().hasPrefix("zh") {
            let wordCount = targetText.split(whereSeparator: { $0.isWhitespace }).count
            if wordCount >= 3 && targetText.count >= 12 {
                let hasCJK = trans.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) }
                if !hasCJK {
                    return false
                }
            }
        }
        return true
    }

    private func chatCompletionsURL(from base: String) -> URL? {
        var normalized = base.trimmingCharacters(in: .whitespacesAndNewlines)
        while normalized.hasSuffix("/") {
            normalized.removeLast()
        }
        let candidate = normalized.hasSuffix("/chat/completions")
            ? normalized
            : normalized + "/chat/completions"
        guard let components = URLComponents(string: candidate),
              let scheme = components.scheme?.lowercased(),
              let host = components.host?.lowercased(),
              !host.isEmpty else {
            return nil
        }
        let isAllowedScheme: Bool
        if scheme == "https" {
            isAllowedScheme = true
        } else if scheme == "http" {
            isAllowedScheme = (host == "localhost" || host == "127.0.0.1" || host == "::1" || host == "[::1]")
        } else {
            isAllowedScheme = false
        }
        guard isAllowedScheme else { return nil }
        return components.url
    }

    private static func sanitizedErrorSnippet(from data: Data) -> String {
        var text = String(data: data.prefix(2048), encoding: .utf8)
            ?? String(decoding: data.prefix(2048), as: UTF8.self)
        if let bearerRegex = try? NSRegularExpression(pattern: #"(?i)bearer\s+[A-Za-z0-9._\-+/=]+"#) {
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            text = bearerRegex.stringByReplacingMatches(in: text, range: range, withTemplate: "Bearer [REDACTED]")
        }
        if let keyRegex = try? NSRegularExpression(pattern: #"sk-[A-Za-z0-9_\-]{8,}"#) {
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            text = keyRegex.stringByReplacingMatches(in: text, range: range, withTemplate: "sk-[REDACTED]")
        }
        if text.count > 200 {
            return String(text.prefix(200))
        }
        return text
    }

    private func parseResponseData(_ data: Data) throws -> StructuredContextTranslationPayload {
        struct ChatCompletionEnvelope: Decodable {
            struct Choice: Decodable {
                struct Message: Decodable {
                    let content: String?
                }
                let message: Message
            }
            let choices: [Choice]
        }

        let envelope = try JSONDecoder().decode(ChatCompletionEnvelope.self, from: data)
        guard let rawContent = envelope.choices.first?.message.content?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawContent.isEmpty else {
            throw OpenAIClientError.emptyResponse
        }

        let jsonCandidate = extractJSONObject(from: rawContent)
        if let jsonData = jsonCandidate.data(using: .utf8),
           let decoded = try? JSONDecoder().decode(StructuredContextTranslationPayload.self, from: jsonData) {
            return decoded
        }

        // 若兼容服务返回非 JSON 纯文本，降级安全封装而不丢弃译文
        return StructuredContextTranslationPayload(
            translation: rawContent,
            partOfSpeech: nil,
            phonetic: nil,
            senseNote: nil,
            otherMeanings: nil,
            relatedPhrases: nil
        )
    }

    private func parseJointDisambiguationResponseData(_ data: Data) throws -> JointDisambiguationAPIResponse {
        struct ChatCompletionEnvelope: Decodable {
            struct Choice: Decodable {
                struct Message: Decodable {
                    let content: String?
                }
                let message: Message
            }
            let choices: [Choice]
        }

        let envelope = try JSONDecoder().decode(ChatCompletionEnvelope.self, from: data)
        guard let rawContent = envelope.choices.first?.message.content?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawContent.isEmpty else {
            throw OpenAIClientError.emptyResponse
        }

        let jsonCandidate = extractJSONObject(from: rawContent)
        guard let jsonData = jsonCandidate.data(using: .utf8),
              let decoded = try? JSONDecoder().decode(JointDisambiguationAPIResponse.self, from: jsonData) else {
            throw OpenAIClientError.emptyResponse
        }
        return decoded
    }

    private func extractJSONObject(from text: String) -> String {
        guard let start = text.firstIndex(of: "{"),
              let end = text.lastIndex(of: "}") else {
            return text
        }
        return String(text[start...end])
    }
}
