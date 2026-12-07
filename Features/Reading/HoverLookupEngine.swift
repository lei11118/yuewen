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

    public init(id: String, word: String, pageRect: CGRect, shortGloss: String, phonetic: String? = nil) {
        self.id = id
        self.word = word
        self.pageRect = pageRect
        self.shortGloss = shortGloss
        self.phonetic = phonetic
    }
}

/// Pencil 悬停识别结果（完整描述单词上下双窗或词组逐词小窗 + 统领大窗所需全部数据）。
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
    public let wordItems: [HoverWordGlossItem]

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
        wordItems: [HoverWordGlossItem] = []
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
        self.wordItems = wordItems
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
        )
    ]

    /// 基于页坐标查找当前 Pencil 悬停命中的单词或识别到的多词搭配，生成双窗 / 词组多窗模型。
    @MainActor
    public static func resolveHover(
        at pagePoint: PDFPagePoint,
        in layer: PageTextLayer,
        documentFingerprint: String,
        savedEntries: [SavedDictionaryEntry] = [],
        selectionEngine: RangeSelectionEngine = RangeSelectionEngine()
    ) -> HoverLookupResult? {
        guard let wordSel = selectionEngine.select(
            at: pagePoint,
            granularity: .word,
            in: layer,
            documentFingerprint: documentFingerprint
        ) else {
            return nil
        }

        let hoveredToken = wordSel.selectedNormalizedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard hoveredToken.count >= 2 else { return nil }

        // 检查悬停点前后窗口是否命中多词搭配（先匹配含 2~3 词的已知短语或个人词典多词条目）
        let phraseCandidate = detectPhraseAtWordSelection(
            wordSel,
            in: layer,
            savedEntries: savedEntries,
            selectionEngine: selectionEngine,
            documentFingerprint: documentFingerprint
        )

        if let phrase = phraseCandidate {
            let wordItems = buildWordItems(
                for: phrase.selection,
                in: layer,
                savedEntries: savedEntries
            )
            let dual = dualMeanings(
                for: phrase.selection.selectedNormalizedText,
                contextSentence: phrase.selection.contextSentence,
                savedEntries: savedEntries
            )
            let unionRect = wordItems.map(\.pageRect).reduce(CGRect.null) { $0.union($1) }
            let fallbackRect = phrase.selection.pageBounds.first?.cgRect ?? .zero
            let primaryRect = unionRect.isNull ? fallbackRect : unionRect
            return HoverLookupResult(
                kind: .phrase,
                pageIndex: layer.pageIndex,
                spokenText: phrase.selection.selectedNormalizedText,
                sourceLanguage: ContextTranslationEngine.detectLanguageCode(for: phrase.selection.selectedNormalizedText),
                primaryPageRect: primaryRect,
                contextSentence: phrase.selection.contextSentence,
                contextualTranslation: dual.contextMeaning,
                dictionaryTranslation: dual.dictionarySummary,
                phonetic: dual.phonetic,
                partOfSpeech: dual.pos,
                wordItems: wordItems
            )
        }

        let rect = wordSel.pageBounds.map(\.cgRect).reduce(CGRect.null) { $0.union($1) }
        guard !rect.isNull else { return nil }
        let dual = dualMeanings(
            for: hoveredToken,
            contextSentence: wordSel.contextSentence,
            savedEntries: savedEntries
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
            phonetic: dual.phonetic,
            partOfSpeech: dual.pos,
            wordItems: [
                HoverWordGlossItem(
                    id: "\(wordSel.normalizedRange.location)_\(hoveredToken)",
                    word: hoveredToken,
                    pageRect: rect,
                    shortGloss: dual.shortWordGloss,
                    phonetic: dual.phonetic
                )
            ]
        )
    }

    /// 将当前单词向左右相邻词滑动窗口匹配多词固定搭配。
    @MainActor
    private static func detectPhraseAtWordSelection(
        _ wordSelection: PrototypeTextSelection,
        in layer: PageTextLayer,
        savedEntries: [SavedDictionaryEntry],
        selectionEngine: RangeSelectionEngine,
        documentFingerprint: String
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

        // 先检测 3 词窗口，再检测 2 词窗口（优先包含左侧或右侧最近构成搭配）
        for windowLen in stride(from: 3, through: 2, by: -1) {
            let minStart = max(0, idx - windowLen + 1)
            let maxStart = min(wordRanges.count - windowLen, idx)
            guard minStart <= maxStart else { continue }
            for startIdx in minStart...maxStart {
                let endIdx = startIdx + windowLen - 1
                let startToken = wordRanges[startIdx]
                let endToken = wordRanges[endIdx]
                // 跳过跨换行/跨句号长距隔断
                let gapLocation = startToken.nsRange.location
                let fullLen = NSMaxRange(endToken.nsRange) - gapLocation
                guard fullLen > 0,
                      let range = Range(NSRange(location: gapLocation, length: fullLen), in: layer.normalizedText) else {
                    continue
                }
                let rawSpan = String(layer.normalizedText[range])
                if rawSpan.contains("\n\n") || rawSpan.contains(".") || rawSpan.contains(";") {
                    continue
                }
                let candidate = wordRanges[startIdx...endIdx]
                    .map { $0.token.lowercased() }
                    .joined(separator: " ")
                if phraseSet.contains(candidate),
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
        savedEntries: [SavedDictionaryEntry]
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
            let gloss = dualMeanings(for: tok.token, contextSentence: selection.contextSentence, savedEntries: savedEntries)
            return HoverWordGlossItem(
                id: "\(tok.nsRange.location)_\(tok.token)",
                word: tok.token,
                pageRect: union,
                shortGloss: gloss.shortWordGloss,
                phonetic: gloss.phonetic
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
                    width: max(8.0, box.width * (endRatio - startRatio)),
                    height: box.height
                )
                rects.append(subRect)
            }
        }
        return rects
    }

    /// 严格区分“语境翻译（上下文自适应消歧）”与“词典翻译（多义基本释义/词性/音标）”。
    public static func dualMeanings(
        for rawWordOrPhrase: String,
        contextSentence: String,
        savedEntries: [SavedDictionaryEntry] = []
    ) -> GlossProfile {
        let key = rawWordOrPhrase.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let lowerCtx = contextSentence.lowercased()

        if let saved = savedEntries.first(where: { $0.wordOrPhrase.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == key }) {
            let trimmedNote = (saved.note ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let dict = trimmedNote.isEmpty ? "已收藏词典释义：\(saved.translation)" : "\(saved.translation) · \(trimmedNote)"
            return GlossProfile(
                contextMeaning: saved.translation,
                dictionarySummary: dict,
                shortWordGloss: String(saved.translation.prefix(8)),
                pos: "saved",
                phonetic: ""
            )
        }

        if let collocation = knownCollocations[key] {
            return collocation
        }

        switch key {
        case "bank":
            let isRiver = lowerCtx.contains("river") || lowerCtx.contains("stream") || lowerCtx.contains("water") || lowerCtx.contains("dusk")
            return GlossProfile(
                contextMeaning: isRiver ? "河岸，河堤（文中指河流两侧的堤岸）" : "中央银行 / 金融机构（语境指金融体系）",
                dictionarySummary: "n. ① 银行；金融机构 ② 河岸，堤岸 ③ 存储库  v. 存入；倾斜转弯",
                shortWordGloss: isRiver ? "河岸" : "银行",
                pos: "n.",
                phonetic: "/bæŋk/"
            )
        case "spring":
            let isMechanics = lowerCtx.contains("coil") || lowerCtx.contains("compress") || lowerCtx.contains("energy") || lowerCtx.contains("elastic")
            let isSeason = lowerCtx.contains("flower") || lowerCtx.contains("bloom") || lowerCtx.contains("climate")
            let ctx = isMechanics
                ? "机械弹簧（文中指发生弹性形变储存势能的器件）"
                : (isSeason ? "春季，春天（植物生长季节）" : "弹簧；泉水；春季（需结合邻近名词确认）")
            return GlossProfile(
                contextMeaning: ctx,
                dictionarySummary: "n. ① 弹簧，发条 ② 春季 ③ 泉水  v. 弹起，涌现",
                shortWordGloss: isMechanics ? "弹簧" : "春季/弹簧",
                pos: "n.",
                phonetic: "/sprɪŋ/"
            )
        case "charge":
            let isPhysics = lowerCtx.contains("electrical") || lowerCtx.contains("conserved") || lowerCtx.contains("physical")
            return GlossProfile(
                contextMeaning: isPhysics ? "电荷（物理学守恒量）" : "负责，主管；充电；收费",
                dictionarySummary: "n. ① 电荷 ② 费用 ③ 掌管  v. 充电；控告；冲锋",
                shortWordGloss: isPhysics ? "电荷" : "电荷/负责",
                pos: "n./v.",
                phonetic: "/tʃɑːrdʒ/"
            )
        case "river":
            return GlossProfile(
                contextMeaning: "河流，江河（自然水系通道）",
                dictionarySummary: "n. ① 河，江 ② 奔流的水流",
                shortWordGloss: "河流",
                pos: "n.",
                phonetic: "/ˈrɪvər/"
            )
        case "engineer":
            return GlossProfile(
                contextMeaning: "工程师，工程技术人员（文中动作主语）",
                dictionarySummary: "n. ① 工程师 ② 技师  v. 策划，设计制造",
                shortWordGloss: "工程师",
                pos: "n.",
                phonetic: "/ˌendʒɪˈnɪr/"
            )
        case "central":
            return GlossProfile(
                contextMeaning: "中央的，核心调控的",
                dictionarySummary: "adj. ① 中心的，中央的 ② 核心的，关键的",
                shortWordGloss: "中央的",
                pos: "adj.",
                phonetic: "/ˈsentrəl/"
            )
        case "monetary":
            return GlossProfile(
                contextMeaning: "货币的，金融体系相关的",
                dictionarySummary: "adj. ① 货币的，通货的 ② 金融的，财政的",
                shortWordGloss: "货币的",
                pos: "adj.",
                phonetic: "/ˈmʌnɪteri/"
            )
        case "reserves":
            return GlossProfile(
                contextMeaning: "储备金，外汇或银行储备资产",
                dictionarySummary: "n. ① 储备（复数） ② 保护区  v. 保留，预订",
                shortWordGloss: "储备",
                pos: "n.",
                phonetic: "/rɪˈzɜːrvz/"
            )
        case "credit":
            return GlossProfile(
                contextMeaning: "信贷，信用额度（金融/学术信用衡量）",
                dictionarySummary: "n. ① 信贷，赊账 ② 声誉，功劳 ③ 学分",
                shortWordGloss: "信贷",
                pos: "n.",
                phonetic: "/ˈkredɪt/"
            )
        case "cognitive":
            return GlossProfile(
                contextMeaning: "认知的，思维信息加工层面的",
                dictionarySummary: "adj. ① 认知的，认识能力的",
                shortWordGloss: "认知的",
                pos: "adj.",
                phonetic: "/ˈkɒɡnətɪv/"
            )
        case "load":
            return GlossProfile(
                contextMeaning: "负荷量，承载工作负载",
                dictionarySummary: "n. ① 负荷，负载 ② 装载量  v. 装载，加载",
                shortWordGloss: "负荷",
                pos: "n.",
                phonetic: "/loʊd/"
            )
        case "active":
            return GlossProfile(
                contextMeaning: "主动的，积极参与提取的",
                dictionarySummary: "adj. ① 积极的，主动的 ② 活跃的 ③ 有效的",
                shortWordGloss: "主动的",
                pos: "adj.",
                phonetic: "/ˈæktɪv/"
            )
        case "retrieval":
            return GlossProfile(
                contextMeaning: "记忆提取，主动回溯检索",
                dictionarySummary: "n. ① 提取，检索 ② 找回，修复",
                shortWordGloss: "提取",
                pos: "n.",
                phonetic: "/rɪˈtriːvl/"
            )
        case "synaptic":
            return GlossProfile(
                contextMeaning: "突触的，神经元连接相关的",
                dictionarySummary: "adj. ① [解][生理] 突触的",
                shortWordGloss: "突触的",
                pos: "adj.",
                phonetic: "/sɪˈnæptɪk/"
            )
        case "pathways":
            return GlossProfile(
                contextMeaning: "通路，神经信号传导路径",
                dictionarySummary: "n. ① 小径，通道 ② 生物/神经通路（复数）",
                shortWordGloss: "通路",
                pos: "n.",
                phonetic: "/ˈpæθweɪz/"
            )
        case "polysemous":
            return GlossProfile(
                contextMeaning: "一词多义的（依赖语境消歧）",
                dictionarySummary: "adj. ① 多义的，有多种解释的",
                shortWordGloss: "多义的",
                pos: "adj.",
                phonetic: "/pəˈlɪsɪməs/"
            )
        case "reading":
            return GlossProfile(
                contextMeaning: "深度阅读与文献研读过程",
                dictionarySummary: "n. ① 阅读，读物 ② 读数，解读  v. read 的现在分词",
                shortWordGloss: "阅读",
                pos: "n.",
                phonetic: "/ˈriːdɪŋ/"
            )
        case "distributed":
            return GlossProfile(
                contextMeaning: "分布式的，多节点协同分配的",
                dictionarySummary: "adj. ① 分布式的 ② 分配的  v. 分发",
                shortWordGloss: "分布式的",
                pos: "adj.",
                phonetic: "/dɪˈstrɪbjuːtɪd/"
            )
        case "calibration":
            return GlossProfile(
                contextMeaning: "校准，精密参数标定",
                dictionarySummary: "n. ① 校准，标定 ② 刻度检验",
                shortWordGloss: "校准",
                pos: "n.",
                phonetic: "/ˌkælɪˈbreɪʃn/"
            )
        default:
            let clean = rawWordOrPhrase.trimmingCharacters(in: .whitespacesAndNewlines)
            let isCJK = clean.unicodeScalars.contains { $0.value >= 0x4E00 && $0.value <= 0x9FFF }
            if isCJK {
                return GlossProfile(
                    contextMeaning: "结合当前句意语义：「\(clean)」",
                    dictionarySummary: "中文词条 · 点击「查询」查看例句或切换系统联网翻译",
                    shortWordGloss: String(clean.prefix(4)),
                    pos: "词条",
                    phonetic: ""
                )
            }
            return GlossProfile(
                contextMeaning: "语境释义：在当前句「\(String(contextSentence.prefix(38)))…」中语义指向 \(clean)",
                dictionarySummary: "词典释义：\(clean)（支持点按选词「查询」接入系统翻译或 API 语境详释）",
                shortWordGloss: String(clean.prefix(10)),
                pos: "word",
                phonetic: ""
            )
        }
    }
}
