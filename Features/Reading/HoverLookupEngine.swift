import CoreGraphics
import Foundation

/// 悬停识别到的词语类型：单个词 vs 多词短语搭配。
public enum HoverLookupKind: String, Equatable, Sendable {
    case singleWord
    case phrase
}

/// 词组悬停时，每个组成词上方独立弹出的轻量词义锚点数据。
public struct HoverWordGlossItem: Identifiable, Equatable, Sendable {
    public let id: String
    public let word: String
    public let pageRect: CGRect
    public let shortGloss: String
    public let phonetic: String?
    public let partOfSpeech: String?

    public init(
        id: String,
        word: String,
        pageRect: CGRect,
        shortGloss: String,
        phonetic: String? = nil,
        partOfSpeech: String? = nil
    ) {
        self.id = id
        self.word = word
        self.pageRect = pageRect
        self.shortGloss = shortGloss
        self.phonetic = phonetic
        self.partOfSpeech = partOfSpeech
    }
}

/// Pencil 悬停识别结果（完整描述单词上下双窗或词组逐词小窗 + 统领大窗及结构化词典卡片所需全部数据）。
public struct HoverLookupResult: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let kind: HoverLookupKind
    public let pageIndex: Int
    public let spokenText: String
    public let sourceLanguage: String
    public let primaryPageRect: CGRect
    public let contextSentence: String
    public let contextualTranslation: String
    public let dictionaryTranslation: String
    public let phonetic: String?
    public let partOfSpeech: String?
    public let dictionaryPackBadge: String?
    public let wordItems: [HoverWordGlossItem]
    public let structuredDetails: StructuredDictionaryDetails?

    public init(
        id: UUID = UUID(),
        kind: HoverLookupKind,
        pageIndex: Int,
        spokenText: String,
        sourceLanguage: String,
        primaryPageRect: CGRect,
        contextSentence: String,
        contextualTranslation: String,
        dictionaryTranslation: String,
        phonetic: String? = nil,
        partOfSpeech: String? = nil,
        dictionaryPackBadge: String? = nil,
        wordItems: [HoverWordGlossItem] = [],
        structuredDetails: StructuredDictionaryDetails? = nil
    ) {
        self.id = id
        self.kind = kind
        self.pageIndex = pageIndex
        self.spokenText = spokenText
        self.sourceLanguage = sourceLanguage
        self.primaryPageRect = primaryPageRect
        self.contextSentence = contextSentence
        self.contextualTranslation = contextualTranslation
        self.dictionaryTranslation = dictionaryTranslation
        self.phonetic = phonetic
        self.partOfSpeech = partOfSpeech
        self.dictionaryPackBadge = dictionaryPackBadge
        self.wordItems = wordItems
        self.structuredDetails = structuredDetails
    }
}

/// Apple Pencil 悬停智能词/词组切分与双轨释义（语境翻译 + 词典翻译）引擎。
public enum HoverLookupEngine {
    public struct GlossProfile: Equatable, Sendable {
        public let contextMeaning: String
        public let dictionarySummary: String
        public let shortWordGloss: String
        public let pos: String
        public let phonetic: String

        public init(
            contextMeaning: String,
            dictionarySummary: String,
            shortWordGloss: String,
            pos: String,
            phonetic: String
        ) {
            self.contextMeaning = contextMeaning
            self.dictionarySummary = dictionarySummary
            self.shortWordGloss = shortWordGloss
            self.pos = pos
            self.phonetic = phonetic
        }
    }

    /// 常见学术/阅读固定搭配词组库（优先命中 2~3 词短语；亦会叠加用户已保存的多词个人词典词条）。
    public static let knownCollocations: [String: GlossProfile] = [
        "river bank": GlossProfile(
            contextMeaning: "河岸，河堤（此处指河流边缘陆地）",
            dictionarySummary: "固定搭配 · ① 河岸，堤岸 ② 沿河漫步常用表达",
            shortWordGloss: "河岸",
            pos: "n.",
            phonetic: "/ˈrɪvər bæŋk/"
        ),
        "central bank": GlossProfile(
            contextMeaning: "中央银行（宏观金融监管与货币发行机构）",
            dictionarySummary: "金融术语 · ① 中央银行 ② 国家央行货币政策核心主体",
            shortWordGloss: "央行",
            pos: "n.",
            phonetic: "/ˈsentrəl bæŋk/"
        ),
        "monetary reserves": GlossProfile(
            contextMeaning: "货币储备，外汇与央银行储备资产",
            dictionarySummary: "金融短语 · ① 货币储备 ② 外汇储备头寸",
            shortWordGloss: "货币储备",
            pos: "n.",
            phonetic: "/ˈmʌnɪteri rɪˈzɜːrvz/"
        ),
        "cognitive load": GlossProfile(
            contextMeaning: "认知负荷（工作记忆在当下承受的心智总量）",
            dictionarySummary: "认知心理学 · ① 认知负荷 ② 信息加工负载",
            shortWordGloss: "认知负荷",
            pos: "n.",
            phonetic: "/ˈkɒɡnətɪv loʊd/"
        ),
        "coil spring": GlossProfile(
            contextMeaning: "螺旋弹簧（通过弹性形变储存机械势能）",
            dictionarySummary: "工程力学 · ① 螺旋弹簧 ② 盘簧",
            shortWordGloss: "螺旋弹簧",
            pos: "n.",
            phonetic: "/kɔɪl sprɪŋ/"
        ),
        "electrical charge": GlossProfile(
            contextMeaning: "电荷（孤立物理系统中守恒的基本电学量）",
            dictionarySummary: "物理学 · ① 电荷 ② 带电量",
            shortWordGloss: "电荷",
            pos: "n.",
            phonetic: "/ɪˈlektrɪkl tʃɑːrdʒ/"
        ),
        "active retrieval": GlossProfile(
            contextMeaning: "主动提取（学习者不看原文主动回想巩固记忆）",
            dictionarySummary: "学习科学 · ① 主动提取 ② 检索练习（retrieval practice）",
            shortWordGloss: "主动提取",
            pos: "n.",
            phonetic: "/ˈæktɪv rɪˈtriːvl/"
        ),
        "synaptic pathways": GlossProfile(
            contextMeaning: "突触通路（经过重复提取后强化的神经连接）",
            dictionarySummary: "神经科学 · ① 突触通路 ② 神经传导路径",
            shortWordGloss: "突触通路",
            pos: "n.",
            phonetic: "/sɪˈnæptɪk ˈpæθweɪz/"
        ),
        "cross-language reading": GlossProfile(
            contextMeaning: "跨语言深度阅读（多语文献并行对照理解）",
            dictionarySummary: "学术阅读 · ① 跨语言阅读 ② 多语理解迁移",
            shortWordGloss: "跨语阅读",
            pos: "n.",
            phonetic: "/krɒs ˈlæŋɡwɪdʒ ˈriːdɪŋ/"
        ),
        "spaced intervals": GlossProfile(
            contextMeaning: "间隔周期（遗忘曲线驱动的分散复习时间跨度）",
            dictionarySummary: "记忆科学 · ① 分散间隔 ② 间隔重复周期",
            shortWordGloss: "分散间隔",
            pos: "n.",
            phonetic: "/speɪst ˈɪntərvlz/"
        ),
        "a lot of": GlossProfile(
            contextMeaning: "许多，大量（修饰可数或不可数名词的高频数量搭配）",
            dictionarySummary: "高频搭配 · 许多，大量（= lots of / numerous）",
            shortWordGloss: "大量",
            pos: "phr.",
            phonetic: "/ə lɒt ʌv/"
        ),
        "lots of": GlossProfile(
            contextMeaning: "大量，很多",
            dictionarySummary: "高频搭配 · 许多，大量",
            shortWordGloss: "大量",
            pos: "phr.",
            phonetic: "/lɒts ʌv/"
        ),
        "in order to": GlossProfile(
            contextMeaning: "为了，以便（引出行为目的状语）",
            dictionarySummary: "目的搭配 · ① 为了，以便（后接动词原形）",
            shortWordGloss: "以便",
            pos: "phr.",
            phonetic: "/ɪn ˈɔːrdər tuː/"
        ),
        "with respect to": GlossProfile(
            contextMeaning: "关于，就……而言；[数]关于（某变量求导或积分）",
            dictionarySummary: "学术/数学 · ① 关于，就……而言 ② [数]对某变量（如 differentiate with respect to x）",
            shortWordGloss: "关于/对…",
            pos: "phr.",
            phonetic: "/wɪð rɪˈspekt tuː/"
        ),
        "in terms of": GlossProfile(
            contextMeaning: "就……而言，用……来表达；从……角度",
            dictionarySummary: "学术搭配 · ① 依据，按照 ② [数]用某变量表示为",
            shortWordGloss: "以…计",
            pos: "phr.",
            phonetic: "/ɪn tɜːrmz ʌv/"
        ),
        "rate of change": GlossProfile(
            contextMeaning: "变化率（微积分中函数值随自变量变化的比值，核心概念）",
            dictionarySummary: "微积分核心 · ① 平均变化率（Δy/Δx） ② 瞬时变化率（导数 dy/dx）",
            shortWordGloss: "变化率",
            pos: "n.phr.",
            phonetic: "/reɪt ʌv tʃeɪndʒ/"
        ),
        "mean value": GlossProfile(
            contextMeaning: "中值，平均值（如微积分中值定理 Mean Value Theorem）",
            dictionarySummary: "数学术语 · ① 平均值 ② 中值（Mean Value）",
            shortWordGloss: "中值",
            pos: "n.phr.",
            phonetic: "/miːn ˈvæljuː/"
        ),
        "chain rule": GlossProfile(
            contextMeaning: "链式法则（复合函数求导的基本微积分法则）",
            dictionarySummary: "微积分法则 · 复合函数求导链式法则 dy/dx = (dy/du)·(du/dx)",
            shortWordGloss: "链式法则",
            pos: "n.phr.",
            phonetic: "/tʃeɪn ruːl/"
        ),
        "such as": GlossProfile(
            contextMeaning: "例如，诸如……之类",
            dictionarySummary: "举例搭配 · 例如，诸如（列举具体实例）",
            shortWordGloss: "例如",
            pos: "phr.",
            phonetic: "/sʌtʃ æz/"
        ),
        "as well as": GlossProfile(
            contextMeaning: "以及，和……一样；不仅……而且",
            dictionarySummary: "并列搭配 · 以及，除……之外还有",
            shortWordGloss: "以及",
            pos: "phr.",
            phonetic: "/æz wel æz/"
        ),
        "on the other hand": GlossProfile(
            contextMeaning: "另一方面（引出对照或转折观点）",
            dictionarySummary: "转折搭配 · 另一方面，相反地",
            shortWordGloss: "另一方面",
            pos: "phr.",
            phonetic: ""
        ),
        "according to": GlossProfile(
            contextMeaning: "根据，依据（某准则、定理或文献记载）",
            dictionarySummary: "介词搭配 · ① 根据，按照 ② 据……所说",
            shortWordGloss: "根据",
            pos: "phr.",
            phonetic: "/əˈkɔːrdɪŋ tuː/"
        ),
        "due to": GlossProfile(
            contextMeaning: "由于，归因于",
            dictionarySummary: "因果搭配 · ① 由于，因为 ② 应归功于",
            shortWordGloss: "由于",
            pos: "phr.",
            phonetic: "/djuː tuː/"
        )
    ]

    /// 基于页坐标查找当前 Pencil 悬停命中的单词或识别到的多词搭配，优先对齐屏幕整句语境译文并按选定词典分库返回纯翻译。
    @MainActor
    public static func resolveHover(
        at pagePoint: PDFPagePoint,
        in layer: PageTextLayer,
        documentFingerprint: String,
        savedEntries: [SavedDictionaryEntry] = [],
        selectionEngine: RangeSelectionEngine = RangeSelectionEngine(),
        dictionaryPack: DictionaryPackKind = .general,
        sentenceTranslation: String? = nil,
        directWordTranslation: String? = nil,
        dictionaryService: DictionaryDatabaseService = .shared
    ) -> HoverLookupResult? {
        guard let wordSel = selectionEngine.select(
            at: pagePoint,
            granularity: .word,
            in: layer,
            documentFingerprint: documentFingerprint
        ) else {
            return nil
        }

        // 严格边界校验：只有笔尖真正落在词盒附近（±4.5pt 水平 / ±5.0pt 垂直）才弹出；移出词面至空白处立即返回 nil 关闭悬窗。
        let strictHitRects = wordSel.pageBounds.map(\.cgRect)
        guard strictHitRects.contains(where: { $0.insetBy(dx: -4.5, dy: -5.0).contains(pagePoint.cgPoint) }) else {
            return nil
        }

        let hoveredToken = wordSel.selectedNormalizedText.trimmingCharacters(in: .whitespacesAndNewlines)
        let lowerSingle = hoveredToken.lowercased()
        guard hoveredToken.count >= 2 || lowerSingle == "a" || lowerSingle == "i" else { return nil }

        // 检查悬停点前后窗口是否命中多词搭配（先匹配已知短语、开源多词词库及个人词典多词条目）
        let phraseCandidate = detectPhraseAtWordSelection(
            wordSel,
            in: layer,
            savedEntries: savedEntries,
            selectionEngine: selectionEngine,
            documentFingerprint: documentFingerprint,
            dictionaryService: dictionaryService
        )

        if let phrase = phraseCandidate {
            let wordItems = buildWordItems(
                for: phrase.selection,
                in: layer,
                savedEntries: savedEntries,
                dictionaryPack: dictionaryPack,
                sentenceTranslation: sentenceTranslation,
                dictionaryService: dictionaryService
            )
            let dual = dualMeanings(
                for: phrase.selection.selectedNormalizedText,
                contextSentence: phrase.selection.contextSentence,
                savedEntries: savedEntries,
                dictionaryPack: dictionaryPack,
                sentenceTranslation: sentenceTranslation,
                directWordTranslation: directWordTranslation,
                dictionaryService: dictionaryService
            )
            let unionRect = wordItems.map(\.pageRect).reduce(CGRect.null) { $0.union($1) }
            let fallbackRect = phrase.selection.pageBounds.first?.cgRect ?? .zero
            let primaryRect = unionRect.isNull ? fallbackRect : unionRect
            let details = buildStructuredDetails(
                headword: phrase.selection.selectedNormalizedText,
                dual: dual,
                contextSentence: phrase.selection.contextSentence,
                sentenceTranslation: sentenceTranslation,
                dictionaryPack: dictionaryPack,
                dictionaryService: dictionaryService
            )
            return HoverLookupResult(
                kind: .phrase,
                pageIndex: layer.pageIndex,
                spokenText: phrase.selection.selectedNormalizedText,
                sourceLanguage: ContextTranslationEngine.detectLanguageCode(for: phrase.selection.selectedNormalizedText),
                primaryPageRect: primaryRect,
                contextSentence: phrase.selection.contextSentence,
                contextualTranslation: dual.contextMeaning,
                dictionaryTranslation: dual.dictionarySummary,
                phonetic: nil,
                partOfSpeech: nil,
                dictionaryPackBadge: dictionaryPack.shortBadge,
                wordItems: wordItems,
                structuredDetails: details
            )
        }

        let rect = wordSel.pageBounds.map(\.cgRect).reduce(CGRect.null) { $0.union($1) }
        guard !rect.isNull else { return nil }
        let dual = dualMeanings(
            for: hoveredToken,
            contextSentence: wordSel.contextSentence,
            savedEntries: savedEntries,
            dictionaryPack: dictionaryPack,
            sentenceTranslation: sentenceTranslation,
            directWordTranslation: directWordTranslation,
            dictionaryService: dictionaryService
        )
        let details = buildStructuredDetails(
            headword: hoveredToken,
            dual: dual,
            contextSentence: wordSel.contextSentence,
            sentenceTranslation: sentenceTranslation,
            dictionaryPack: dictionaryPack,
            dictionaryService: dictionaryService
        )
        return HoverLookupResult(
            kind: .singleWord,
            pageIndex: layer.pageIndex,
            spokenText: hoveredToken,
            sourceLanguage: ContextTranslationEngine.detectLanguageCode(for: hoveredToken),
            primaryPageRect: rect,
            contextSentence: wordSel.contextSentence,
            contextualTranslation: dual.contextMeaning,
            dictionaryTranslation: dual.dictionarySummary,
            phonetic: nil,
            partOfSpeech: nil,
            dictionaryPackBadge: dictionaryPack.shortBadge,
            wordItems: [
                HoverWordGlossItem(
                    id: "\(wordSel.normalizedRange.location)_\(hoveredToken)",
                    word: hoveredToken,
                    pageRect: rect,
                    shortGloss: dual.shortWordGloss,
                    phonetic: nil,
                    partOfSpeech: nil
                )
            ],
            structuredDetails: details
        )
    }

    /// 将当前单词向左右相邻词滑动窗口匹配多词固定搭配（涵盖高频学术短语及 29.8 万词库多词条）。
    @MainActor
    private static func detectPhraseAtWordSelection(
        _ wordSelection: PrototypeTextSelection,
        in layer: PageTextLayer,
        savedEntries: [SavedDictionaryEntry],
        selectionEngine: RangeSelectionEngine,
        documentFingerprint: String,
        dictionaryService: DictionaryDatabaseService
    ) -> (phraseKey: String, selection: PrototypeTextSelection)? {
        let wordRanges = tokenizeWordRanges(in: layer.normalizedText)
        guard let idx = wordRanges.firstIndex(where: {
            NSIntersectionRange($0.nsRange, NSRange(location: wordSelection.normalizedRange.location, length: wordSelection.normalizedRange.length)).length > 0
        }) else {
            return nil
        }

        var phraseSet = Set(knownCollocations.keys)
        for entry in savedEntries {
            let lower = entry.wordOrPhrase.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if lower.contains(" ") {
                phraseSet.insert(lower)
            }
        }

        // 先检测 4~2 词窗口（优先包含左侧或右侧最近构成搭配）
        for windowLen in stride(from: 4, through: 2, by: -1) {
            let minStart = max(0, idx - windowLen + 1)
            let maxStart = min(wordRanges.count - windowLen, idx)
            guard minStart <= maxStart else { continue }
            for startIdx in minStart...maxStart {
                let endIdx = startIdx + windowLen - 1
                let startToken = wordRanges[startIdx]
                let endToken = wordRanges[endIdx]
                let gapLocation = startToken.nsRange.location
                let fullLen = NSMaxRange(endToken.nsRange) - gapLocation
                guard fullLen > 0,
                      let range = Range(NSRange(location: gapLocation, length: fullLen), in: layer.normalizedText) else {
                    continue
                }
                let rawSpan = String(layer.normalizedText[range])
                if rawSpan.contains("\n\n") || rawSpan.contains(".") || rawSpan.contains(";") || rawSpan.contains(":") || rawSpan.contains(",") || rawSpan.contains("?") || rawSpan.contains("!") || rawSpan.contains("•") || rawSpan.contains("|") || rawSpan.contains("▪") {
                    continue
                }
                let candidate = wordRanges[startIdx...endIdx]
                    .map { $0.token.lowercased() }
                    .joined(separator: " ")
                let isKnownPhrase = phraseSet.contains(candidate)
                    || (windowLen <= 3 && dictionaryService.containsMultiWordPhrase(candidate))
                if isKnownPhrase,
                   let combinedSel = selectionEngine.selectNormalizedRange(
                    UTF16Range(location: gapLocation, length: fullLen),
                    granularity: .customRange,
                    in: layer,
                    documentFingerprint: documentFingerprint
                   ) {
                    return (candidate, combinedSel)
                }
            }
        }
        return nil
    }

    private struct TokenRange {
        let token: String
        let nsRange: NSRange
    }

    private static let wordTokenRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: "[A-Za-z][A-Za-z\\-']*|[\\p{Han}]+"
    )

    private static func tokenizeWordRanges(in text: String) -> [TokenRange] {
        guard let regex = wordTokenRegex else { return [] }
        let nsText = text as NSString
        var result: [TokenRange] = []
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: nsText.length))
        result.reserveCapacity(matches.count)
        for match in matches {
            let word = nsText.substring(with: match.range)
            result.append(TokenRange(token: word, nsRange: match.range))
        }
        return result
    }

    private static func buildWordItems(
        for selection: PrototypeTextSelection,
        in layer: PageTextLayer,
        savedEntries: [SavedDictionaryEntry],
        dictionaryPack: DictionaryPackKind,
        sentenceTranslation: String?,
        dictionaryService: DictionaryDatabaseService
    ) -> [HoverWordGlossItem] {
        let nsText = layer.normalizedText as NSString
        let targetRange = NSRange(location: selection.normalizedRange.location, length: selection.normalizedRange.length)
        let tokens = tokenizeWordRanges(in: layer.normalizedText).filter {
            NSIntersectionRange($0.nsRange, targetRange).length > 0
        }
        return tokens.compactMap { tok in
            let utf16 = UTF16Range(location: tok.nsRange.location, length: tok.nsRange.length)
            let rects = rectsForNormalizedRange(utf16, in: layer)
            let union = rects.reduce(CGRect.null) { $0.union($1) }
            guard !union.isNull else {
                _ = nsText
                return nil
            }
            let gloss = dualMeanings(
                for: tok.token,
                contextSentence: selection.contextSentence,
                savedEntries: savedEntries,
                dictionaryPack: dictionaryPack,
                sentenceTranslation: sentenceTranslation,
                dictionaryService: dictionaryService
            )
            return HoverWordGlossItem(
                id: "\(tok.nsRange.location)_\(tok.token)",
                word: tok.token,
                pageRect: union,
                shortGloss: gloss.shortWordGloss,
                phonetic: nil,
                partOfSpeech: nil
            )
        }
    }

    private static func rectsForNormalizedRange(_ range: UTF16Range, in layer: PageTextLayer) -> [CGRect] {
        let (readingRanges, _) = layer.resolveSource(forNormalizedRange: range)
        var rects: [CGRect] = []
        for run in layer.originalRuns {
            for rRange in readingRanges where rRange.intersects(run.readingRange) {
                let overlapStart = max(rRange.location, run.readingRange.location)
                let overlapEnd = min(rRange.upperBound, run.readingRange.upperBound)
                let totalLen = max(1, run.readingRange.length)
                let startRatio = CGFloat(overlapStart - run.readingRange.location) / CGFloat(totalLen)
                let endRatio = CGFloat(overlapEnd - run.readingRange.location) / CGFloat(totalLen)
                let box = run.bounds.cgRect
                let subRect = CGRect(
                    x: box.minX + box.width * startRatio,
                    y: box.minY,
                    width: max(4.0, box.width * (endRatio - startRatio)),
                    height: box.height
                )
                rects.append(subRect)
            }
        }
        return rects
    }

    /// 严格区分「语境翻译（整句神经机翻对齐 + 上下文消歧）」与「词典翻译（所选专业/通用大词典纯释义）」，绝不包含任何词性说明或非翻译提示语。
    public static func dualMeanings(
        for rawWordOrPhrase: String,
        contextSentence: String,
        savedEntries: [SavedDictionaryEntry] = [],
        dictionaryPack: DictionaryPackKind = .general,
        sentenceTranslation: String? = nil,
        directWordTranslation: String? = nil,
        dictionaryService: DictionaryDatabaseService = .shared
    ) -> GlossProfile {
        let clean = rawWordOrPhrase.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = clean.lowercased()

        // 1. 用户主动收藏或手动订正的个人词典最高优先级（净化噪音）
        if let saved = savedEntries.first(where: { $0.wordOrPhrase.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == key }) {
            let pureSaved = TranslationSanitizer.pureTranslation(saved.translation, maxSegments: 3)
            let noteClean = saved.note.map { TranslationSanitizer.pureTranslation($0, maxSegments: 2) } ?? ""
            let dict = noteClean.isEmpty ? pureSaved : "\(pureSaved)；\(noteClean)"
            return GlossProfile(
                contextMeaning: pureSaved.isEmpty ? clean : pureSaved,
                dictionarySummary: dict.isEmpty ? clean : dict,
                shortWordGloss: TranslationSanitizer.firstPrimarySense(from: pureSaved),
                pos: "",
                phonetic: ""
            )
        }

        // 2. 从已下载的 29.8 万+ 多领域开源 SQLite 词典及用户导入词库检索
        if let dbMatch = dictionaryService.lookup(wordOrPhrase: clean, pack: dictionaryPack) {
            let cleanDict = TranslationSanitizer.pureTranslation(dbMatch.packPrimaryMeaning, maxSegments: 5)
            let ctxAligned = ContextualWordAligner.alignWord(
                rawWord: clean,
                inSentence: contextSentence,
                sentenceTranslation: sentenceTranslation,
                dictionaryMatch: dbMatch,
                pack: dictionaryPack
            )
            let finalCtx = !ctxAligned.isEmpty ? ctxAligned : TranslationSanitizer.firstPrimarySense(from: cleanDict)
            return GlossProfile(
                contextMeaning: finalCtx,
                dictionarySummary: cleanDict.isEmpty ? finalCtx : cleanDict,
                shortWordGloss: TranslationSanitizer.firstPrimarySense(from: finalCtx),
                pos: "",
                phonetic: ""
            )
        }

        // 3. 高频固定搭配短语表（均已净化为纯翻译）
        if let collocation = knownCollocations[key] {
            let ctxClean = TranslationSanitizer.pureTranslation(collocation.contextMeaning, maxSegments: 2)
            let dictClean = TranslationSanitizer.pureTranslation(collocation.dictionarySummary, maxSegments: 4)
            return GlossProfile(
                contextMeaning: ctxClean,
                dictionarySummary: dictClean,
                shortWordGloss: TranslationSanitizer.pureTranslation(collocation.shortWordGloss, maxSegments: 1),
                pos: "",
                phonetic: ""
            )
        }

        // 4. 静态高教/理工精选词库补全 + 整句上下文对齐
        if let catalogHit = BuiltInDictionaryCatalog.lookup(word: key, contextSentence: contextSentence) {
            let ctxClean = TranslationSanitizer.pureTranslation(catalogHit.contextMeaning, maxSegments: 2)
            let dictClean = TranslationSanitizer.pureTranslation(catalogHit.dictionarySummary, maxSegments: 4)
            return GlossProfile(
                contextMeaning: ctxClean,
                dictionarySummary: dictClean,
                shortWordGloss: TranslationSanitizer.firstPrimarySense(from: ctxClean),
                pos: "",
                phonetic: ""
            )
        }

        // 5. 若真机系统本地神经翻译给出了直译，直接采纳纯译文
        if let direct = directWordTranslation.map({ TranslationSanitizer.pureTranslation($0, maxSegments: 3) }),
           !direct.isEmpty {
            return GlossProfile(
                contextMeaning: direct,
                dictionarySummary: direct,
                shortWordGloss: TranslationSanitizer.firstPrimarySense(from: direct),
                pos: "",
                phonetic: ""
            )
        }

        // 6. 连字符复合词自动拆分组合译文
        if key.contains("-") {
            let parts = key.split(separator: "-").map(String.init)
            let translatedParts = parts.compactMap { part -> String? in
                guard let hit = dictionaryService.lookup(wordOrPhrase: part, pack: dictionaryPack) else {
                    return nil
                }
                return TranslationSanitizer.firstPrimarySense(from: hit.packPrimaryMeaning)
            }
            if !translatedParts.isEmpty {
                let joined = translatedParts.joined()
                return GlossProfile(
                    contextMeaning: joined,
                    dictionarySummary: translatedParts.joined(separator: "；"),
                    shortWordGloss: String(joined.prefix(6)),
                    pos: "",
                    phonetic: ""
                )
            }
        }

        // 7. 若意外遇到未拆开的粘连英文串，尝试二次 DP 拆分并汇总真实词义（彻底杜绝「斯埃弗尤恩克」式伪音译！）
        let dummyFrag = RawTextFragment(pageIndex: 0, text: clean, bounds: PDFPageRect(x: 0, y: 0, width: 100, height: 12))
        let resplit = DocumentTextExtractor.postProcessExtractedFragments([dummyFrag], dictionaryService: dictionaryService)
        if resplit.count >= 2 {
            let glosses = resplit.compactMap { part -> String? in
                let w = part.text.trimmingCharacters(in: .punctuationCharacters)
                guard !w.isEmpty else { return nil }
                guard let hit = dictionaryService.lookup(wordOrPhrase: w, pack: dictionaryPack)
                    ?? dictionaryService.lookup(wordOrPhrase: w, pack: .general) else {
                    return nil
                }
                let g = TranslationSanitizer.firstPrimarySense(from: hit.packPrimaryMeaning)
                return g.isEmpty ? nil : g
            }
            if !glosses.isEmpty {
                let joined = glosses.prefix(8).joined(separator: " ")
                let summary = glosses.prefix(8).joined(separator: "；")
                return GlossProfile(
                    contextMeaning: joined,
                    dictionarySummary: summary,
                    shortWordGloss: glosses.first ?? clean,
                    pos: "",
                    phonetic: ""
                )
            }
        }

        // 8. 未知词安全保留原词，彻底禁止任何机械字母拼读假音译
        return GlossProfile(
            contextMeaning: clean,
            dictionarySummary: clean,
            shortWordGloss: String(clean.prefix(12)),
            pos: "",
            phonetic: ""
        )
    }

    public static func buildStructuredDetails(
        headword: String,
        dual: GlossProfile,
        contextSentence: String,
        sentenceTranslation: String?,
        dictionaryPack: DictionaryPackKind,
        dictionaryService: DictionaryDatabaseService
    ) -> StructuredDictionaryDetails {
        let cleanHead = headword.trimmingCharacters(in: .whitespacesAndNewlines)
        let dbMatch = dictionaryService.lookup(wordOrPhrase: cleanHead, pack: dictionaryPack)
            ?? dictionaryService.lookup(wordOrPhrase: cleanHead, pack: .general)
        let dbDetails = dbMatch?.structuredDetails

        let primary = dual.contextMeaning.isEmpty
            ? (dbDetails?.primarySense ?? cleanHead)
            : dual.contextMeaning

        var secondary: [String] = []
        var seenSenses = Set<String>([primary])
        let mergedSenses = TranslationSanitizer.senseList(from: dual.dictionarySummary)
            + (dbDetails?.secondarySenses ?? [])
            + (dbMatch?.candidateSenses ?? [])
        for s in mergedSenses where !s.isEmpty && seenSenses.insert(s).inserted {
            secondary.append(s)
            if secondary.count >= 5 { break }
        }

        var collocations: [String] = []
        var seenCol = Set<String>()
        for item in dbDetails?.collocations ?? [] {
            let low = item.lowercased()
            if seenCol.insert(low).inserted {
                collocations.append(item)
            }
        }
        let lowerHead = cleanHead.lowercased()
        let lemmaLower = dbMatch?.resolvedLemma?.lowercased()
        if collocations.count < 3 {
            for (phrase, profile) in knownCollocations where phrase != lowerHead {
                let words = phrase.split(separator: " ").map(String.init)
                if words.contains(lowerHead) || (lemmaLower.map { words.contains($0) } ?? false) {
                    let gloss = TranslationSanitizer.firstPrimarySense(from: profile.contextMeaning)
                    let formatted = gloss.isEmpty ? phrase : "\(phrase) · \(gloss)"
                    if seenCol.insert(formatted.lowercased()).inserted {
                        collocations.append(formatted)
                        if collocations.count >= 3 { break }
                    }
                }
            }
        }

        var examplePairs: [DictionaryExamplePair] = []
        let cleanContext = contextSentence.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanContext.isEmpty && cleanContext.caseInsensitiveCompare(cleanHead) != .orderedSame {
            if let st = sentenceTranslation?.trimmingCharacters(in: .whitespacesAndNewlines), !st.isEmpty {
                examplePairs.append(DictionaryExamplePair(source: cleanContext, translation: st))
            } else if cleanContext.count <= 160 {
                let offline = ContextualWordAligner.translateOfflineContextually(
                    text: cleanContext,
                    contextText: cleanContext,
                    pack: dictionaryPack,
                    dictionaryService: dictionaryService
                )
                let hasCJK = offline.translation.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) }
                if offline.coverage >= 0.72 && hasCJK && offline.translation.caseInsensitiveCompare(cleanContext) != .orderedSame {
                    examplePairs.append(DictionaryExamplePair(source: cleanContext, translation: offline.translation))
                }
            }
        }

        let resolvedBadge = dbDetails?.domainBadge ?? (dictionaryPack == .general ? nil : dictionaryPack.shortBadge)

        return StructuredDictionaryDetails(
            headword: cleanHead,
            lemma: dbDetails?.lemma ?? dbMatch?.resolvedLemma,
            inflectionRelation: dbDetails?.inflectionRelation,
            phonetic: nil,
            domainBadge: resolvedBadge,
            frequencyOrLevel: dbDetails?.frequencyOrLevel,
            primarySense: primary,
            secondarySenses: secondary,
            collocations: Array(collocations.prefix(3)),
            examplePairs: examplePairs
        )
    }
}
