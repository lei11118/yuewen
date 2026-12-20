import CoreGraphics
import Foundation
import NaturalLanguage

/// 屏幕可见句子上下文单元：仅保留视口矩形内正在阅读的句子集合，严格控制内存与算力开销。
public struct VisibleSentenceItem: Hashable, Sendable {
    public let documentFingerprint: String
    public let pageIndex: Int
    public let sentence: String
    public let bounds: PDFPageRect

    public init(documentFingerprint: String, pageIndex: Int, sentence: String, bounds: PDFPageRect) {
        self.documentFingerprint = documentFingerprint
        self.pageIndex = pageIndex
        self.sentence = sentence
        self.bounds = bounds
    }
}

/// 基于「屏幕整句预译 T(S) + 本地词形词性 + 候选义项对齐」的语境词义对齐器与离线增强语境翻译器。
public enum ContextualWordAligner {
    private static let genericStopCJK: Set<Character> = [
        "的", "了", "在", "是", "和", "与", "地", "得", "着", "被", "把", "将", "向", "对", "于", "从", "为", "之", "而", "一", "个", "这", "那"
    ]

    /// 利用整句机翻结果 `T(S)`、上下文词共现及当前所选词典分库，从候选义项列表中精准选出贴合当前语境的唯一纯中文译文。
    public static func alignWord(
        rawWord: String,
        inSentence sentence: String,
        sentenceTranslation: String?,
        dictionaryMatch: DictionaryEntryMatch?,
        pack: DictionaryPackKind
    ) -> String {
        let lowerWord = rawWord.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let lowerSentence = sentence.lowercased()

        guard let match = dictionaryMatch else {
            return rawWord.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        let candidates = match.candidateSenses
        guard !candidates.isEmpty else {
            return TranslationSanitizer.firstPrimarySense(from: match.packPrimaryMeaning)
        }

        // 1. 最强证据：利用苹果原生整句模型或大模型产出的整句译文 T(S) 进行字词对齐打分
        if let st = sentenceTranslation?.trimmingCharacters(in: .whitespacesAndNewlines), !st.isEmpty {
            let nlTag = detectGrammaticalClass(word: rawWord, inSentence: sentence)
            var bestSense: String?
            var bestScore: Double = 0

            for (idx, sense) in candidates.enumerated() {
                var score = alignmentScore(candidate: sense, inSentenceTranslation: st)
                if score > 0 {
                    score += posAffinityBonus(candidate: sense, tag: nlTag)
                    score += max(0.0, 0.5 - Double(idx) * 0.04)
                }
                if score > bestScore {
                    bestScore = score
                    bestSense = sense
                }
            }
            if let bestSense, bestScore >= 4.0 {
                return TranslationSanitizer.pureTranslation(bestSense, maxSegments: 1)
            }
        }

        // 2. 语境共现线索消歧（支撑无网络或模拟器尚未下装离线系统语言包时的本地高准确率消歧）
        if let contextualHint = cooccurrenceAlignedSense(
            lowerWord: lowerWord,
            lowerSentence: lowerSentence,
            candidates: candidates,
            pack: pack
        ) {
            return contextualHint
        }

        // 3. 结合 NLTagger 句法词类对多义候选做轻度倾向校正，并回落至当前选定词典分库主译义
        let nlTag = detectGrammaticalClass(word: rawWord, inSentence: sentence)
        if nlTag == .adjective, let adjHit = candidates.first(where: { $0.hasSuffix("的") }) {
            return TranslationSanitizer.pureTranslation(adjHit, maxSegments: 1)
        }
        return TranslationSanitizer.firstPrimarySense(from: match.packPrimaryMeaning)
    }

    /// 离线增强语境翻译：短语/搭配最长匹配 -> 句内共现重排多义词 -> 短语结构语序平滑（绝不生成机械假音译或截断拼接）。
    public static func translateOfflineContextually(
        text rawText: String,
        contextText: String = "",
        pack: DictionaryPackKind = .general,
        dictionaryService: DictionaryDatabaseService = .shared
    ) -> (translation: String, coverage: Double) {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ("", 0) }

        let hanCount = trimmed.unicodeScalars.filter { (0x4E00...0x9FFF).contains($0.value) }.count
        let asciiCount = trimmed.unicodeScalars.filter { (0x0041...0x005A).contains($0.value) || (0x0061...0x007A).contains($0.value) }.count
        if hanCount > 0 && hanCount >= asciiCount {
            return (trimmed, 1.0)
        }

        let effectiveCtx = contextText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? trimmed : contextText
        let lowerTrimmed = trimmed.lowercased()

        // 单词或整段直接命中固定搭配 / 词库短语时，确保整句与词卡首选义一致
        if !trimmed.contains(" ") {
            if let match = dictionaryService.lookup(wordOrPhrase: trimmed, pack: pack)
                ?? dictionaryService.lookup(wordOrPhrase: trimmed, pack: .general) {
                let aligned = alignWord(rawWord: trimmed, inSentence: effectiveCtx, sentenceTranslation: nil, dictionaryMatch: match, pack: pack)
                if !aligned.isEmpty {
                    return (aligned, 1.0)
                }
            }
            if let cat = BuiltInDictionaryCatalog.lookup(word: trimmed, contextSentence: effectiveCtx) {
                let sense = TranslationSanitizer.firstPrimarySense(from: cat.contextMeaning)
                if !sense.isEmpty {
                    return (sense, 1.0)
                }
            }
            return (trimmed, 0.0)
        }

        if let collocation = HoverLookupEngine.knownCollocations[lowerTrimmed] {
            let clean = TranslationSanitizer.firstPrimarySense(from: collocation.contextMeaning)
            if !clean.isEmpty {
                return (clean, 1.0)
            }
        }
        if let directPhrase = dictionaryService.lookup(wordOrPhrase: trimmed, pack: pack) {
            let clean = TranslationSanitizer.firstPrimarySense(from: directPhrase.packPrimaryMeaning)
            if !clean.isEmpty {
                return (clean, 1.0)
            }
        }

        let pieces = tokenizeForOfflineTranslation(trimmed)
        guard !pieces.isEmpty else { return (trimmed, 0.0) }

        enum RenderedUnit {
            case text(zh: String, enLower: String, isResolved: Bool, isLiteralMath: Bool)
            case punct(String)
        }

        var units: [RenderedUnit] = []
        var totalWords = 0
        var resolvedWords = 0
        var idx = 0

        while idx < pieces.count {
            let piece = pieces[idx]
            if piece.isPunct {
                units.append(.punct(piece.text))
                idx += 1
                continue
            }

            if isMathSymbolToken(at: idx, in: pieces) {
                let sym = piece.text
                totalWords += 1
                resolvedWords += 1
                units.append(.text(zh: sym, enLower: sym.lowercased(), isResolved: true, isLiteralMath: true))
                idx += 1
                continue
            }

            // 4 -> 2 词最长短语/搭配匹配（不跨越标点与数学符号）
            var matchedPhraseLen = 0
            var matchedPhraseZh: String?
            for windowLen in stride(from: 4, through: 2, by: -1) {
                let endIdx = idx + windowLen - 1
                guard endIdx < pieces.count else { continue }
                let windowSlice = pieces[idx...endIdx]
                if windowSlice.contains(where: { $0.isPunct }) { continue }
                if (idx...endIdx).contains(where: { isMathSymbolToken(at: $0, in: pieces) }) { continue }
                let candidate = windowSlice.map { $0.text.lowercased() }.joined(separator: " ")
                if let col = HoverLookupEngine.knownCollocations[candidate] {
                    let s = TranslationSanitizer.firstPrimarySense(from: col.contextMeaning)
                    if !s.isEmpty {
                        matchedPhraseLen = windowLen
                        matchedPhraseZh = s
                        break
                    }
                }
                if windowLen <= 3 && dictionaryService.containsMultiWordPhrase(candidate),
                   let hit = dictionaryService.lookup(wordOrPhrase: candidate, pack: pack)
                    ?? dictionaryService.lookup(wordOrPhrase: candidate, pack: .general) {
                    let s = TranslationSanitizer.firstPrimarySense(from: hit.packPrimaryMeaning)
                    if !s.isEmpty {
                        matchedPhraseLen = windowLen
                        matchedPhraseZh = s
                        break
                    }
                }
            }

            if matchedPhraseLen >= 2, let phraseZh = matchedPhraseZh {
                let enJoined = pieces[idx..<(idx + matchedPhraseLen)].map { $0.text.lowercased() }.joined(separator: " ")
                units.append(.text(zh: phraseZh, enLower: enJoined, isResolved: true, isLiteralMath: false))
                totalWords += matchedPhraseLen
                resolvedWords += matchedPhraseLen
                idx += matchedPhraseLen
                continue
            }

            let word = piece.text
            let lowerWord = word.lowercased()
            totalWords += 1

            if word.allSatisfy({ $0.isNumber || $0 == "." || $0 == "," || $0 == "-" }) {
                units.append(.text(zh: word, enLower: lowerWord, isResolved: true, isLiteralMath: true))
                resolvedWords += 1
                idx += 1
                continue
            }

            if let match = dictionaryService.lookup(wordOrPhrase: word, pack: pack)
                ?? dictionaryService.lookup(wordOrPhrase: word, pack: .general) {
                let aligned = alignWord(
                    rawWord: word,
                    inSentence: effectiveCtx,
                    sentenceTranslation: nil,
                    dictionaryMatch: match,
                    pack: pack
                )
                if !aligned.isEmpty {
                    units.append(.text(zh: aligned, enLower: lowerWord, isResolved: true, isLiteralMath: false))
                    resolvedWords += 1
                    idx += 1
                    continue
                }
            }

            if let cat = BuiltInDictionaryCatalog.lookup(word: word, contextSentence: effectiveCtx) {
                let sense = TranslationSanitizer.firstPrimarySense(from: cat.contextMeaning)
                if !sense.isEmpty {
                    units.append(.text(zh: sense, enLower: lowerWord, isResolved: true, isLiteralMath: false))
                    resolvedWords += 1
                    idx += 1
                    continue
                }
            }

            // 未知英文词安全保留原词，绝不编造假汉字音译
            units.append(.text(zh: word, enLower: lowerWord, isResolved: false, isLiteralMath: false))
            idx += 1
        }

        // 结构平滑：处理 there is/are、省略冗余冠词、of 属格倒装、from...to...
        var smoothed: [RenderedUnit] = []
        var uIdx = 0
        while uIdx < units.count {
            if case .text(_, let e0, _, false) = units[uIdx],
               e0 == "there",
               uIdx + 1 < units.count,
               case .text(_, let e1, _, false) = units[uIdx + 1],
               (e1 == "is" || e1 == "are" || e1 == "was" || e1 == "were") {
                let zh = (e1 == "was" || e1 == "were") ? "曾有" : "有"
                smoothed.append(.text(zh: zh, enLower: "there \(e1)", isResolved: true, isLiteralMath: false))
                uIdx += 2
                continue
            }

            if case .text(_, let e0, _, false) = units[uIdx],
               (e0 == "the" || e0 == "a" || e0 == "an"),
               uIdx + 1 < units.count,
               case .text(_, _, let nextResolved, false) = units[uIdx + 1],
               nextResolved {
                uIdx += 1
                continue
            }

            smoothed.append(units[uIdx])
            uIdx += 1
        }

        // 二遍平滑：处理简单 "X of Y" 属格倒装 ("area of triangle" -> "三角形的面积") 与 "from X to Y"
        var reordered: [RenderedUnit] = []
        var rIdx = 0
        while rIdx < smoothed.count {
            if rIdx + 2 < smoothed.count,
               case .text(let xZh, let xEn, true, false) = smoothed[rIdx],
               case .text(_, "of", true, false) = smoothed[rIdx + 1],
               case .text(let yZh, let yEn, true, false) = smoothed[rIdx + 2],
               !["is", "are", "was", "were", "produce", "produces", "have", "has"].contains(xEn) {
                reordered.append(.text(zh: "\(yZh)的\(xZh)", enLower: "\(xEn) of \(yEn)", isResolved: true, isLiteralMath: false))
                rIdx += 3
                continue
            }
            if rIdx + 3 < smoothed.count,
               case .text(_, "from", true, false) = smoothed[rIdx],
               case .text(let xZh, let xEn, _, false) = smoothed[rIdx + 1],
               case .text(_, "to", true, false) = smoothed[rIdx + 2],
               case .text(let yZh, let yEn, _, false) = smoothed[rIdx + 3] {
                reordered.append(.text(zh: "从\(xZh)到\(yZh)", enLower: "from \(xEn) to \(yEn)", isResolved: true, isLiteralMath: false))
                rIdx += 4
                continue
            }
            reordered.append(smoothed[rIdx])
            rIdx += 1
        }

        let containsAnyCJK = reordered.contains {
            if case .text(let zh, _, true, _) = $0 {
                return zh.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) }
            }
            return false
        }

        let spacedOperators: Set<String> = ["=", "+", "<", ">", "<=", ">=", "!=", "==", "<>", "≤", "≥", "≠", "≈", "±", "×", "÷"]
        let tightOperators: Set<String> = ["^", "/", "*", "%", "$"]
        let openingBrackets: Set<String> = ["(", "[", "{", "“", "‘"]
        let closingBrackets: Set<String> = [")", "]", "}", "”", "’"]

        var output = ""
        var prevEndsASCIILetterOrDigit = false
        var prevEndsASCIILetter = false
        var prevEndsCJK = false
        var prevWasValueOrCloseBracket = false
        var prevEndedByNoSpacePunct = false
        var prevWasLiteralMath = false

        for unit in reordered {
            switch unit {
            case .punct(let p):
                let isBinaryMinus: Bool = (p == "-") && prevWasValueOrCloseBracket
                if spacedOperators.contains(p) || isBinaryMinus {
                    while output.hasSuffix(" ") {
                        output.removeLast()
                    }
                    if !output.isEmpty {
                        output += " "
                    }
                    output += p
                    output += " "
                    prevEndedByNoSpacePunct = true
                    prevWasValueOrCloseBracket = false
                } else if p == "-" {
                    // 一元负号：紧接后续数字或变量（如 = -3, (-x), ^-2）
                    output += p
                    prevEndedByNoSpacePunct = true
                    prevWasValueOrCloseBracket = false
                } else if tightOperators.contains(p) {
                    if p == "$", prevEndsCJK || prevEndsASCIILetterOrDigit, !output.hasSuffix(" ") {
                        // 保留前导紧凑或空格，避免吞掉符号
                    }
                    output += p
                    prevEndedByNoSpacePunct = true
                    prevWasValueOrCloseBracket = (p == "%")
                } else if openingBrackets.contains(p) {
                    output += p
                    prevEndedByNoSpacePunct = true
                    prevWasValueOrCloseBracket = false
                } else if closingBrackets.contains(p) {
                    while output.hasSuffix(" ") {
                        output.removeLast()
                    }
                    output += p
                    prevEndedByNoSpacePunct = false
                    prevWasValueOrCloseBracket = true
                } else {
                    while output.hasSuffix(" ") {
                        output.removeLast()
                    }
                    let mapped: String
                    if containsAnyCJK {
                        switch p {
                        case ".": mapped = "。"
                        case ",": mapped = "，"
                        case ":": mapped = "："
                        case ";": mapped = "；"
                        case "?": mapped = "？"
                        case "!": mapped = "！"
                        default: mapped = p
                        }
                    } else {
                        mapped = p
                    }
                    output += mapped
                    prevEndedByNoSpacePunct = false
                    prevWasValueOrCloseBracket = false
                }
                prevEndsASCIILetterOrDigit = false
                prevEndsASCIILetter = false
                prevEndsCJK = false
                prevWasLiteralMath = false

            case .text(let zh, _, _, let isLiteralMath):
                let firstScalar = zh.unicodeScalars.first
                let lastScalar = zh.unicodeScalars.last
                let startsASCIILetter = firstScalar.map { $0.isASCII && $0.properties.isAlphabetic } ?? false
                let startsASCIILetterOrDigit = firstScalar.map { $0.isASCII && ($0.properties.isAlphabetic || CharacterSet.decimalDigits.contains($0)) } ?? false
                let startsCJK = firstScalar.map { (0x4E00...0x9FFF).contains($0.value) } ?? false

                let endsASCIILetter = lastScalar.map { $0.isASCII && $0.properties.isAlphabetic } ?? false
                let endsASCIILetterOrDigit = lastScalar.map { $0.isASCII && ($0.properties.isAlphabetic || CharacterSet.decimalDigits.contains($0)) } ?? false
                let endsCJK = lastScalar.map { (0x4E00...0x9FFF).contains($0.value) } ?? false

                if !output.isEmpty && !output.hasSuffix(" ") && !prevEndedByNoSpacePunct {
                    let needSpace = (prevEndsASCIILetterOrDigit && startsASCIILetterOrDigit)
                        || (prevEndsCJK && startsASCIILetter)
                        || (prevEndsASCIILetter && startsCJK)
                        || (prevWasLiteralMath && prevEndsASCIILetterOrDigit && startsCJK)
                    if needSpace {
                        output += " "
                    }
                }
                output += zh
                prevEndsASCIILetterOrDigit = endsASCIILetterOrDigit
                prevEndsASCIILetter = endsASCIILetter
                prevEndsCJK = endsCJK
                prevWasValueOrCloseBracket = true
                prevEndedByNoSpacePunct = false
                prevWasLiteralMath = isLiteralMath
            }
        }

        let coverage = Double(resolvedWords) / Double(max(1, totalWords))
        return (output.trimmingCharacters(in: .whitespacesAndNewlines), coverage)
    }

    private struct TokenPiece {
        let text: String
        let isPunct: Bool
    }

    private static let offlinePieceRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: "[A-Za-z0-9]+(?:['\\-][A-Za-z0-9]+|\\.[0-9]+)*|<=|>=|!=|==|<>|[=+*/<>^%$≤≥≠≈±×÷\\-]|[()\\[\\]{}\"“”‘’]|[.,:;?!—]+"
    )

    private static let mathAdjacentPuncts: Set<String> = [
        "=", "+", "-", "*", "/", "<", ">", "<=", ">=", "!=", "==", "<>",
        "^", "%", "$", "(", ")", "[", "]", "{", "}", "≤", "≥", "≠", "≈", "±", "×", "÷"
    ]

    private static func isMathSymbolToken(at index: Int, in pieces: [TokenPiece]) -> Bool {
        let text = pieces[index].text
        let lower = text.lowercased()
        let prevAdj = index > 0 && pieces[index - 1].isPunct && mathAdjacentPuncts.contains(pieces[index - 1].text)
        let nextAdj = index + 1 < pieces.count && pieces[index + 1].isPunct && mathAdjacentPuncts.contains(pieces[index + 1].text)

        if text.count == 2,
           lower.hasPrefix("d"),
           lower != "do",
           text.unicodeScalars.allSatisfy({ $0.isASCII && $0.properties.isAlphabetic }),
           (prevAdj || nextAdj) {
            return true
        }

        guard text.count == 1,
              let scalar = text.unicodeScalars.first,
              (0x0041...0x005A).contains(scalar.value) || (0x0061...0x007A).contains(scalar.value) else {
            return false
        }
        if lower != "a" && lower != "i" {
            return true
        }
        return prevAdj || nextAdj
    }

    private static func tokenizeForOfflineTranslation(_ text: String) -> [TokenPiece] {
        guard let regex = offlinePieceRegex else { return [] }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { m in
            let sub = ns.substring(with: m.range)
            let isP = sub.unicodeScalars.allSatisfy { !($0.properties.isAlphabetic || CharacterSet.decimalDigits.contains($0)) }
            return TokenPiece(text: sub, isPunct: isP)
        }
    }

    public static func detectGrammaticalClass(word: String, inSentence sentence: String) -> NLTag? {
        guard !sentence.isEmpty else { return nil }
        let tagger = NLTagger(tagSchemes: [.lexicalClass])
        tagger.string = sentence
        let nsSentence = sentence as NSString
        let searchRange = nsSentence.range(of: word, options: [.caseInsensitive])
        guard searchRange.location != NSNotFound,
              let swiftRange = Range(searchRange, in: sentence) else {
            return nil
        }
        let (tag, _) = tagger.tag(at: swiftRange.lowerBound, unit: .word, scheme: .lexicalClass)
        return tag
    }

    private static func alignmentScore(candidate: String, inSentenceTranslation st: String) -> Double {
        let cleanCand = TranslationSanitizer.pureTranslation(candidate, maxSegments: 1)
        guard !cleanCand.isEmpty else { return 0 }

        let core = cleanCand.hasSuffix("的") && cleanCand.count > 1 ? String(cleanCand.dropLast()) : cleanCand
        if st.contains(cleanCand) {
            return 100.0 + Double(cleanCand.count) * 6.0
        }
        if core.count >= 2 && st.contains(core) {
            return 90.0 + Double(core.count) * 5.0
        }

        let coreChars = Array(core).filter { !genericStopCJK.contains($0) }
        guard !coreChars.isEmpty else { return 0 }

        var bigramHits = 0
        if coreChars.count >= 2 {
            for i in 0..<(coreChars.count - 1) {
                let bg = String([coreChars[i], coreChars[i + 1]])
                if st.contains(bg) {
                    bigramHits += 1
                }
            }
        }
        let stSet = Set(st)
        let charHits = coreChars.filter { stSet.contains($0) }.count
        return Double(bigramHits) * 22.0 + Double(charHits) * 5.0
    }

    private static func posAffinityBonus(candidate: String, tag: NLTag?) -> Double {
        guard let tag else { return 0 }
        switch tag {
        case .adjective:
            return candidate.hasSuffix("的") ? 6.0 : 0.0
        case .adverb:
            return candidate.hasSuffix("地") ? 6.0 : 0.0
        case .noun:
            return candidate.hasSuffix("的") ? -2.0 : 2.0
        default:
            return 0.0
        }
    }

    private static let wordBoundaryTokenRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: "[a-z0-9]+"
    )

    private static func extractLowerWordTokens(from lowerText: String) -> Set<String> {
        guard let regex = wordBoundaryTokenRegex else { return [] }
        let ns = lowerText as NSString
        var tokens = Set<String>()
        for match in regex.matches(in: lowerText, range: NSRange(location: 0, length: ns.length)) {
            tokens.insert(ns.substring(with: match.range))
        }
        return tokens
    }

    private static func matchesTriggerKeyword(_ keyword: String, in sentenceTokens: Set<String>) -> Bool {
        if sentenceTokens.contains(keyword) {
            return true
        }
        if !keyword.hasSuffix("s"), sentenceTokens.contains(keyword + "s") {
            return true
        }
        return false
    }

    private static func cooccurrenceAlignedSense(
        lowerWord: String,
        lowerSentence: String,
        candidates: [String],
        pack: DictionaryPackKind
    ) -> String? {
        let sentenceTokens = extractLowerWordTokens(from: lowerSentence)
        let domainClusters: [(preferredPacks: [DictionaryPackKind], triggerKeywords: [String], targetKeywords: [String])] = [
            ([], ["river", "stream", "lake", "shore", "water", "boat", "dusk", "coast"], ["河岸", "岸", "堤", "溪"]),
            ([.finance], ["central", "monetary", "reserve", "credit", "loan", "fund", "market", "interest", "currency"], ["银行", "准备金", "储备", "金融", "股权", "权益", "央行"]),
            ([.stem], ["coil", "elastic", "compress", "mechanical", "tension", "steel", "force", "calibration"], ["弹簧", "弹性"]),
            ([], ["flower", "season", "bloom", "summer", "winter", "autumn", "april"], ["春天", "春季"]),
            ([.stem], ["electrical", "charge", "electron", "proton", "voltage", "conserved", "physics", "circuit"], ["电荷", "电流"]),
            ([.stem], ["calculus", "derivative", "integral", "theorem", "equation", "matrix", "slope", "graph", "variable", "domain", "limit", "polynomial", "continuous", "quadratic", "linear", "tangent", "triangle", "area", "interval", "straight", "vector", "series", "sequence"], ["微积分", "导数", "积分", "函数", "图像", "直线", "区间", "斜率", "变量", "产生"]),
            ([.computerScience], ["row", "column", "chart", "figure", "diagram", "completion", "appendix", "below", "summary", "schedule", "list", "database", "sql", "spreadsheet"], ["表格", "目录", "一览表", "附表", "工作簿"]),
            ([.medical], ["patient", "clinic", "kidney", "gallbladder", "diagnose", "diagnosed", "diagnoses", "diagnosis", "diagnostic", "blood", "cell"], ["结石", "生物库", "血库", "诊断"]),
            ([.law], ["court", "plaintiff", "defendant", "statute", "contract", "liable", "crime"], ["原告", "股权", "衡平法", "控告"]),
            ([.computerScience], ["algorithm", "memory", "cache", "token", "neural", "database", "compiler", "software", "data", "stored", "store", "storage", "register", "buffer", "byte", "ram", "server", "code"], ["算法", "存储", "函数", "表格", "澄清"])
        ]

        var bestHitSense: String?
        var bestScore: Double = 0
        var bestHitCount: Int = 0

        for cluster in domainClusters {
            let hitCount = cluster.triggerKeywords.reduce(0) { count, kw in
                count + (matchesTriggerKeyword(kw, in: sentenceTokens) ? 1 : 0)
            }
            guard hitCount > 0 else { continue }
            guard let hit = candidates.first(where: { cand in
                cluster.targetKeywords.contains(where: { cand.contains($0) })
            }) else {
                continue
            }

            let packBonus: Double = cluster.preferredPacks.contains(pack) ? 15.0 : 0.0
            let score = Double(hitCount) * 10.0 + packBonus
            if score > bestScore || (score == bestScore && hitCount > bestHitCount) {
                bestScore = score
                bestHitCount = hitCount
                bestHitSense = TranslationSanitizer.pureTranslation(hit, maxSegments: 1)
            }
        }

        if let bestHitSense, !bestHitSense.isEmpty {
            return bestHitSense
        }

        if pack == .finance && lowerWord == "bank" { return "银行" }
        if pack == .stem && lowerWord == "calculus" { return "微积分学" }
        if (pack == .stem || pack == .computerScience) && (lowerWord == "function" || lowerWord == "functions") { return "函数" }
        if pack == .computerScience && (lowerWord == "table" || lowerWord == "tables") { return "表格" }
        if pack == .medical && lowerWord == "calculus" { return "结石" }
        if pack == .law && lowerWord == "equity" { return "衡平法" }
        return nil
    }
}

/// 屏幕可见视口整句上下文翻译缓存与按需调度器：
/// - 仅扫描屏幕当前可见区域内的句子，滚出视野的旧页在超过 LRU 预算时自动释放，节省 iPad 内存与神经引擎能耗；
/// - 优先从 SQLite 磁盘缓存读取，缺失时自动批量调度系统本地神经翻译 `SystemTranslationBridge`。
@MainActor
public final class ViewportContextTranslator {
    private struct CacheEntry {
        let documentFingerprint: String
        let pageIndex: Int
        let sentence: String
        let targetLanguage: String
        var translation: String
        var lastAccessTick: Int
    }

    private let cacheStore: TranslationCacheStore
    private let directProvider: DirectTranslationProvider
    private let maxMemoryEntries = 96

    private var entriesByKey: [String: CacheEntry] = [:]
    private var accessTick: Int = 0
    private var viewportTask: Task<Void, Never>?
    private var viewportGeneration: Int = 0
    private var lastViewportSignature: String = ""

    public init(
        cacheStore: TranslationCacheStore = TranslationCacheStore(),
        directProvider: DirectTranslationProvider = UnavailableDirectTranslationProvider()
    ) {
        self.cacheStore = cacheStore
        self.directProvider = directProvider
    }

    public var cachedSentenceCount: Int {
        entriesByKey.count
    }

    public func cachedTranslation(forSentence sentence: String, targetLanguage: String = "zh-Hans") -> String? {
        let norm = normalizeSentence(sentence)
        guard !norm.isEmpty else { return nil }
        let key = cacheKey(sentence: norm, targetLanguage: targetLanguage)
        guard var entry = entriesByKey[key] else { return nil }
        accessTick &+= 1
        entry.lastAccessTick = accessTick
        entriesByKey[key] = entry
        return entry.translation
    }

    /// 供测试及外部批量注入整句机翻结果验证对齐链路与 LRU 逐出策略。
    public func storeTranslationForTesting(
        sentence: String,
        translation: String,
        documentFingerprint: String = "test",
        pageIndex: Int = 0,
        targetLanguage: String = "zh-Hans"
    ) {
        let norm = normalizeSentence(sentence)
        guard !norm.isEmpty else { return }
        storeCached(
            sentence: norm,
            translation: translation,
            documentFingerprint: documentFingerprint,
            pageIndex: pageIndex,
            targetLanguage: targetLanguage
        )
    }

    /// 根据当前屏幕可见裁切区域提取可见句子并异步触发系统整句预译，自动清理离屏旧页释放内存。
    public func updateVisibleViewport(
        documentFingerprint: String,
        visiblePageClips: [Int: PDFPageRect],
        pageLayers: [Int: PageTextLayer],
        targetLanguage: String = "zh-Hans"
    ) {
        guard !documentFingerprint.isEmpty, !visiblePageClips.isEmpty else { return }

        let activePages = Set(visiblePageClips.keys)
        pruneOffscreenEntries(documentFingerprint: documentFingerprint, keepPageIndices: activePages)

        var visibleSentences: [VisibleSentenceItem] = []
        for pageIndex in visiblePageClips.keys.sorted() {
            guard let clip = visiblePageClips[pageIndex], let layer = pageLayers[pageIndex] else { continue }
            let items = Self.extractVisibleSentences(
                documentFingerprint: documentFingerprint,
                pageIndex: pageIndex,
                layer: layer,
                clipRect: clip
            )
            visibleSentences.append(contentsOf: items)
        }

        let signature = "\(documentFingerprint)|\(targetLanguage)|\(visibleSentences.map(\.sentence).joined(separator: "\u{1F}"))"
        guard signature != lastViewportSignature else { return }
        lastViewportSignature = signature

        let uncached = visibleSentences
            .map { normalizeSentence($0.sentence) }
            .filter { !$0.isEmpty && cachedTranslation(forSentence: $0, targetLanguage: targetLanguage) == nil }
        guard !uncached.isEmpty else { return }

        let pageIndicesBySentence = Dictionary(
            visibleSentences.map { (normalizeSentence($0.sentence), $0.pageIndex) },
            uniquingKeysWith: { first, _ in first }
        )
        viewportGeneration &+= 1
        let gen = viewportGeneration
        viewportTask?.cancel()
        viewportTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 90_000_000)
            guard !Task.isCancelled, let self, gen == self.viewportGeneration else { return }
            await self.translateVisibleSentencesBatch(
                uncached,
                documentFingerprint: documentFingerprint,
                pageIndicesBySentence: pageIndicesBySentence,
                targetLanguage: targetLanguage
            )
        }
    }

    /// 当用户悬停或选词且其所在句子尚未在内存中完成翻译时，立即读取磁盘缓存或唤起系统整句翻译。
    public func resolveSentenceTranslationOnDemand(
        sentence: String,
        sourceLanguage: String = "en",
        targetLanguage: String = "zh-Hans",
        documentFingerprint: String = "",
        pageIndex: Int = 0
    ) async -> String? {
        let norm = normalizeSentence(sentence)
        guard !norm.isEmpty else { return nil }
        if let hit = cachedTranslation(forSentence: norm, targetLanguage: targetLanguage) {
            return hit
        }

        let keyInput = sentenceCacheKeyInput(sentence: norm, sourceLanguage: sourceLanguage, targetLanguage: targetLanguage)
        if let disk = await cacheStore.read(keyInput: keyInput) {
            let clean = TranslationSanitizer.pureTranslation(disk.primaryTranslation, maxSegments: 8)
            if !clean.isEmpty {
                storeCached(sentence: norm, translation: clean, documentFingerprint: documentFingerprint, pageIndex: pageIndex, targetLanguage: targetLanguage)
                return clean
            }
        }

        guard isTranslatableForeignSentence(norm, targetLanguage: targetLanguage) else { return nil }
        do {
            let translated = try await directProvider.translateDirectly(
                text: norm,
                sourceLanguage: sourceLanguage,
                targetLanguage: targetLanguage
            )
            let clean = translated.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty else { return nil }
            storeCached(sentence: norm, translation: clean, documentFingerprint: documentFingerprint, pageIndex: pageIndex, targetLanguage: targetLanguage)
            await cacheStore.write(
                CachedTranslationRecord(primaryTranslation: clean, modeRaw: TranslationMode.basicDirect.rawValue, engineDisplayName: "系统本地翻译"),
                for: keyInput
            )
            return clean
        } catch {
            return nil
        }
    }

    public func clearAll() {
        viewportGeneration &+= 1
        viewportTask?.cancel()
        entriesByKey.removeAll()
        lastViewportSignature = ""
    }

    // MARK: - Sentence Extraction & LRU Pruning

    public static func extractVisibleSentences(
        documentFingerprint: String,
        pageIndex: Int,
        layer: PageTextLayer,
        clipRect: PDFPageRect
    ) -> [VisibleSentenceItem] {
        let text = layer.normalizedText
        guard !text.isEmpty else { return [] }
        let expandedClip = clipRect.cgRect.insetBy(dx: -18, dy: -18)

        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = text

        var out: [VisibleSentenceItem] = []
        tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { range, _ in
            let sub = String(text[range]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard sub.count >= 4 else { return true }
            let nsRange = NSRange(range, in: text)
            let utf16 = UTF16Range(location: nsRange.location, length: nsRange.length)
            let (readingRanges, _) = layer.resolveSource(forNormalizedRange: utf16)

            var union = CGRect.null
            for run in layer.originalRuns {
                if readingRanges.contains(where: { $0.intersects(run.readingRange) }) {
                    union = union.union(run.bounds.cgRect)
                }
            }
            if union.isNull || expandedClip.intersects(union) {
                out.append(VisibleSentenceItem(
                    documentFingerprint: documentFingerprint,
                    pageIndex: pageIndex,
                    sentence: sub,
                    bounds: PDFPageRect(union.isNull ? clipRect.cgRect : union)
                ))
            }
            return out.count < 24
        }
        return out
    }

    private func translateVisibleSentencesBatch(
        _ sentences: [String],
        documentFingerprint: String,
        pageIndicesBySentence: [String: Int],
        targetLanguage: String
    ) async {
        var pendingByLanguage: [String: [String]] = [:]
        var languageOrder: [String] = []

        for sent in sentences.prefix(12) {
            guard isTranslatableForeignSentence(sent, targetLanguage: targetLanguage) else { continue }
            let src = ContextTranslationEngine.detectLanguageCode(for: sent)
            if src.lowercased().split(separator: "-").first == targetLanguage.lowercased().split(separator: "-").first {
                continue
            }
            let keyInput = sentenceCacheKeyInput(sentence: sent, sourceLanguage: src, targetLanguage: targetLanguage)
            if let disk = await cacheStore.read(keyInput: keyInput) {
                let clean = disk.primaryTranslation.trimmingCharacters(in: .whitespacesAndNewlines)
                if !clean.isEmpty {
                    storeCached(
                        sentence: sent,
                        translation: clean,
                        documentFingerprint: documentFingerprint,
                        pageIndex: pageIndicesBySentence[sent] ?? 0,
                        targetLanguage: targetLanguage
                    )
                    continue
                }
            }
            if pendingByLanguage[src] == nil {
                languageOrder.append(src)
                pendingByLanguage[src] = []
            }
            pendingByLanguage[src]?.append(sent)
        }

        guard !languageOrder.isEmpty else { return }

        #if canImport(Translation)
        if let bridge = directProvider as? SystemTranslationBridge {
            for srcLang in languageOrder {
                guard !Task.isCancelled,
                      let groupTexts = pendingByLanguage[srcLang],
                      !groupTexts.isEmpty else { continue }
                guard await SystemTranslationBridge.isPairInstalled(sourceLanguage: srcLang, targetLanguage: targetLanguage) else {
                    continue
                }
                if let translatedList = try? await bridge.translateBatch(
                    texts: groupTexts,
                    sourceLanguage: srcLang,
                    targetLanguage: targetLanguage
                ) {
                    for (orig, trans) in zip(groupTexts, translatedList) {
                        let clean = trans.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !clean.isEmpty else { continue }
                        storeCached(
                            sentence: orig,
                            translation: clean,
                            documentFingerprint: documentFingerprint,
                            pageIndex: pageIndicesBySentence[orig] ?? 0,
                            targetLanguage: targetLanguage
                        )
                        let k = sentenceCacheKeyInput(sentence: orig, sourceLanguage: srcLang, targetLanguage: targetLanguage)
                        await cacheStore.write(
                            CachedTranslationRecord(primaryTranslation: clean, modeRaw: TranslationMode.basicDirect.rawValue, engineDisplayName: "系统本地翻译"),
                            for: k
                        )
                    }
                }
            }
            return
        }
        #endif

        for srcLang in languageOrder {
            guard let groupTexts = pendingByLanguage[srcLang] else { continue }
            for orig in groupTexts {
                guard !Task.isCancelled else { break }
                _ = await resolveSentenceTranslationOnDemand(
                    sentence: orig,
                    sourceLanguage: srcLang,
                    targetLanguage: targetLanguage,
                    documentFingerprint: documentFingerprint,
                    pageIndex: pageIndicesBySentence[orig] ?? 0
                )
            }
        }
    }

    private func pruneOffscreenEntries(documentFingerprint: String, keepPageIndices: Set<Int>) {
        entriesByKey = entriesByKey.filter { _, entry in
            guard entry.documentFingerprint == documentFingerprint else { return false }
            return keepPageIndices.contains(entry.pageIndex)
                || keepPageIndices.contains(entry.pageIndex - 1)
                || keepPageIndices.contains(entry.pageIndex + 1)
        }
    }

    private func storeCached(
        sentence: String,
        translation: String,
        documentFingerprint: String,
        pageIndex: Int,
        targetLanguage: String
    ) {
        let key = cacheKey(sentence: sentence, targetLanguage: targetLanguage)
        accessTick &+= 1
        entriesByKey[key] = CacheEntry(
            documentFingerprint: documentFingerprint,
            pageIndex: pageIndex,
            sentence: sentence,
            targetLanguage: targetLanguage,
            translation: translation,
            lastAccessTick: accessTick
        )
        while entriesByKey.count > maxMemoryEntries {
            if let oldestKey = entriesByKey.min(by: { $0.value.lastAccessTick < $1.value.lastAccessTick })?.key {
                entriesByKey.removeValue(forKey: oldestKey)
            } else {
                break
            }
        }
    }

    private func cacheKey(sentence: String, targetLanguage: String) -> String {
        "\(targetLanguage)|\(sentence)"
    }

    private func normalizeSentence(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func isTranslatableForeignSentence(_ sentence: String, targetLanguage: String) -> Bool {
        let clean = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.count >= 4 else { return false }
        if targetLanguage.hasPrefix("zh") {
            return clean.unicodeScalars.contains { ($0.value >= 65 && $0.value <= 90) || ($0.value >= 97 && $0.value <= 122) }
        }
        return true
    }

    private func sentenceCacheKeyInput(sentence: String, sourceLanguage: String, targetLanguage: String) -> TranslationCacheKeyInput {
        TranslationCacheKeyInput(
            selectedText: sentence,
            contextText: "",
            sourceLanguage: sourceLanguage,
            targetLanguage: targetLanguage,
            engineID: "viewport_sentence",
            modelID: "apple_system",
            translationType: "sentence",
            glossarySignature: ""
        )
    }
}
