import Foundation
import Observation
import os

/// M4 升级版全知识科学记忆系统业务管理器：
/// - FSRS-6（21 参数）+ 每新增 50 条真实复习日志后台静默正则化 Adam 拟合个人权重；
/// - 「目标留存率—每日耗时」365 天帕累托仿真控制器，支持按牌组/考期独立设置留存率策略；
/// - ARTS 响应时延融合 + 二键极简复习交互（自动剔除 > 30s 挂机离群时间）与手写主动提取编码加成；
/// - 确定性隐式复习双账本（仅 3 条零误差传导：词组→单词 0.25–0.40 折扣、同文档遮挡兄弟卡同日分散、阅读流畅未查词 0.15 保守巩固），
///   独立留痕审计且绝不污染显式回忆日志与能力评估。
@MainActor
@Observable
public final class MemoryManager {
    public private(set) var cards: [MemoryCardRecord] = []
    public private(set) var reviewLogs: [ReviewTrainingLogRecord] = []
    public private(set) var occlusions: [FreeOcclusionMask] = []
    public private(set) var implicitLedger: [ImplicitReviewLedgerEntry] = []
    public var parameters: FSRSParameters = .default
    public var deckPolicies: [String: DeckMemoryPolicy] = ["default": DeckMemoryPolicy()]
    public private(set) var lastOptimizationReport: FSRS6Optimizer.OptimizationReport?
    public private(set) var lastParetoReport: ParetoRetentionSimulator.SimulationReport?
    public private(set) var lastARTSDecision: ARTSRatingMapper.MappingDecision?

    /// 是否允许每新增 50 条真实日志自动在后台静默拟合 FSRS-6 个人权重。
    public var autoPersonalFitEnabled: Bool = true
    public static let autoFitLogStride: Int = 50
    private var lastFittedExplicitLogCount: Int = 0
    @ObservationIgnored private nonisolated let fitTaskLock = OSAllocatedUnfairLock<Task<Void, Never>?>(initialState: nil)

    private static let stopWords: Set<String> = [
        "a", "an", "the", "of", "to", "in", "on", "at", "by", "for", "from", "with", "into",
        "onto", "out", "up", "down", "off", "over", "under", "about", "as", "is", "are", "was",
        "were", "be", "been", "being", "it", "its", "this", "that", "these", "those", "and",
        "or", "but", "not", "no", "so", "if", "than", "then", "too", "very", "one", "your",
        "my", "his", "her", "their", "our", "someone", "something", "oneself"
    ]

    public init() {}

    deinit {
        fitTaskLock.withLock { task in
            task?.cancel()
            task = nil
        }
    }

    public func replaceAll(
        cards: [MemoryCardRecord],
        reviewLogs: [ReviewTrainingLogRecord],
        occlusions: [FreeOcclusionMask]
    ) {
        self.cards = cards.sorted { $0.fsrsState.dueAt < $1.fsrsState.dueAt }
        self.reviewLogs = reviewLogs.sorted { $0.reviewedAt > $1.reviewedAt }
        self.occlusions = occlusions.sorted { $0.createdAt > $1.createdAt }
        self.lastFittedExplicitLogCount = reviewLogs.filter { !$0.isImplicitReview }.count
    }

    // MARK: - 牌组与帕累托目标留存率策略

    public func policy(for deckID: String) -> DeckMemoryPolicy {
        if let existing = deckPolicies[deckID] {
            return existing
        }
        let base = deckPolicies["default"] ?? DeckMemoryPolicy(id: "default")
        return DeckMemoryPolicy(
            id: deckID,
            title: deckID == "default" ? base.title : deckID,
            preset: base.preset,
            customTargetRetention: base.customTargetRetention,
            examDate: deckID == "default" ? base.examDate : nil,
            dailyNewCardLimit: base.dailyNewCardLimit
        )
    }

    public func setDeckPolicy(_ policy: DeckMemoryPolicy) {
        deckPolicies[policy.id] = policy
        if policy.id == "default" {
            parameters = parameters.withRequestRetention(policy.effectiveTargetRetention())
        }
    }

    public func setParetoPreset(_ preset: RetentionParetoPreset, forDeck deckID: String = "default", examDate: Date? = nil) {
        let base = policy(for: deckID)
        let updated = DeckMemoryPolicy(
            id: deckID,
            title: base.title,
            preset: preset,
            customTargetRetention: nil,
            examDate: examDate ?? base.examDate,
            dailyNewCardLimit: base.dailyNewCardLimit
        )
        setDeckPolicy(updated)
    }

    public func effectiveParameters(forDeck deckID: String, asOf now: Date = Date()) -> FSRSParameters {
        let deckPolicy = policy(for: deckID)
        return parameters.withRequestRetention(deckPolicy.effectiveTargetRetention(asOf: now))
    }

    @discardableResult
    public func refreshParetoSimulation(
        deckID: String = "default",
        dailyNewCards: Int? = nil,
        now: Date = Date()
    ) -> ParetoRetentionSimulator.SimulationReport {
        let deckPolicy = policy(for: deckID)
        let report = ParetoRetentionSimulator.simulate365Days(
            parameters: parameters,
            dailyNewCards: dailyNewCards ?? deckPolicy.dailyNewCardLimit,
            existingCardCount: cards.count,
            reviewLogs: reviewLogs,
            examDate: deckPolicy.examDate,
            now: now
        )
        lastParetoReport = report
        return report
    }

    // MARK: - 待复习队列（自动遵循同日兄弟卡分散 Sibling Burying）

    public func dueCards(asOf now: Date = Date(), deckID: String? = nil) -> [MemoryCardRecord] {
        cards
            .filter { card in
                if let deckID, card.deckID != deckID { return false }
                if let buriedUntil = card.buriedUntil, buriedUntil > now { return false }
                return card.fsrsState.dueAt <= now || card.fsrsState.phase == .new
            }
            .sorted { lhs, rhs in
                if lhs.fsrsState.phase == .relearning && rhs.fsrsState.phase != .relearning { return true }
                if rhs.fsrsState.phase == .relearning && lhs.fsrsState.phase != .relearning { return false }
                return lhs.fsrsState.dueAt < rhs.fsrsState.dueAt
            }
    }

    @discardableResult
    public func createCard(
        title: String,
        promptText: String,
        hints: [String] = [],
        answerText: String,
        materialKind: MemoryMaterialKind = .concept,
        targetDimension: MemoryAbilityDimension = .activeRecall,
        sourceSnapshot: KnowledgeSourceSnapshot? = nil,
        linkedNodeID: UUID? = nil,
        deckID: String = "default",
        siblingGroupKey: String? = nil
    ) -> MemoryCardRecord {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let card = MemoryCardRecord(
            title: cleanTitle.isEmpty ? "记忆卡片" : cleanTitle,
            promptText: promptText,
            hints: hints.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty },
            answerText: answerText,
            materialKind: materialKind,
            targetDimension: targetDimension,
            sourceSnapshot: sourceSnapshot,
            linkedNodeID: linkedNodeID,
            deckID: deckID,
            siblingGroupKey: siblingGroupKey
        )
        cards.insert(card, at: 0)
        return card
    }

    @discardableResult
    public func createCardFromDictionaryEntry(_ entry: SavedDictionaryEntry) -> MemoryCardRecord {
        let hint1 = entry.contextSentence.isEmpty ? "" : "语境句：\(entry.contextSentence)"
        let hint2 = entry.note.map { "个人备注：\($0)" } ?? ""
        return createCard(
            title: entry.wordOrPhrase,
            promptText: "请回忆「\(entry.wordOrPhrase)」在当前语境中的准确释义与用法",
            hints: [hint1, hint2].filter { !$0.isEmpty },
            answerText: entry.translation + (entry.note.map { "\n笔记：\($0)" } ?? ""),
            materialKind: .vocabulary,
            targetDimension: .activeRecall,
            sourceSnapshot: KnowledgeSourceSnapshot(
                documentFingerprint: entry.documentFingerprint,
                documentTitle: entry.wordOrPhrase,
                pageIndex: entry.pageIndex,
                quotedText: entry.wordOrPhrase,
                contextSentence: entry.contextSentence
            ),
            deckID: entry.documentFingerprint.isEmpty ? "default" : entry.documentFingerprint
        )
    }

    public func updateCard(_ updated: MemoryCardRecord) {
        guard let idx = cards.firstIndex(where: { $0.id == updated.id }) else { return }
        var copy = updated
        copy.revision += 1
        copy.updatedAt = Date()
        cards[idx] = copy
    }

    public func deleteCard(id: UUID) {
        cards.removeAll { $0.id == id }
        occlusions.removeAll { $0.linkedCardID == id }
    }

    // MARK: - 主动回忆复习记录（FSRS-6 + ARTS 二键 + 隐式复习传导 + 自动个人拟合）

    /// 二键极简模式复习入口（「记住 / 忘了」经 ARTS 响应时延融合自动映射等效 FSRS-6 评级）。
    @discardableResult
    public func recordBinaryReview(
        cardID: UUID,
        remembered: Bool,
        recallLatencyMs: Int?,
        hintLevelUsed: HintDisclosureLevel,
        hadHandwrittenAttempt: Bool,
        trainingMode: String = "binaryActiveRecall",
        now: Date = Date()
    ) -> (log: ReviewTrainingLogRecord, decision: ARTSRatingMapper.MappingDecision)? {
        guard let card = cards.first(where: { $0.id == cardID }) else { return nil }
        let decision = ARTSRatingMapper.mapBinaryOutcome(
            remembered: remembered,
            rawLatencyMs: recallLatencyMs,
            hintLevelUsed: hintLevelUsed,
            hadHandwrittenAttempt: hadHandwrittenAttempt,
            materialKind: card.materialKind,
            historyLogs: reviewLogs
        )
        lastARTSDecision = decision
        guard let log = recordReview(
            cardID: cardID,
            rating: decision.mappedRating,
            hintLevelUsed: hintLevelUsed,
            hadHandwrittenAttempt: hadHandwrittenAttempt,
            recallLatencyMs: decision.sanitizedLatencyMs,
            trainingMode: trainingMode,
            now: now
        ) else {
            return nil
        }
        return (log, decision)
    }

    /// 记录一次真实主动回忆训练结果并执行 FSRS-6 调度、确定性隐式传导与自动后台拟合检查。
    @discardableResult
    public func recordReview(
        cardID: UUID,
        rating: MemoryReviewRating,
        hintLevelUsed: HintDisclosureLevel,
        hadHandwrittenAttempt: Bool,
        recallLatencyMs: Int? = nil,
        trainingMode: String = "activeRecall",
        now: Date = Date()
    ) -> ReviewTrainingLogRecord? {
        guard let idx = cards.firstIndex(where: { $0.id == cardID }) else { return nil }
        var card = cards[idx]
        let effectiveParams = effectiveParameters(forDeck: card.deckID, asOf: now)
        let handwrittenBonus = hadHandwrittenAttempt && hintLevelUsed == .none && rating.isRecallSuccess

        let outcome = FSRSScheduler.schedule(
            state: card.fsrsState,
            rating: rating,
            now: now,
            parameters: effectiveParams,
            handwrittenActiveBonus: handwrittenBonus
        )

        card.fsrsState = outcome.nextState
        card.buriedUntil = nil
        card.updatedAt = now
        cards[idx] = card

        let log = ReviewTrainingLogRecord(
            cardID: card.id,
            cardRevision: card.revision,
            reviewedAt: now,
            trainingMode: trainingMode,
            recalledSuccessfully: rating.isRecallSuccess,
            hintLevelUsed: hintLevelUsed,
            userRating: rating,
            hadHandwrittenAttempt: hadHandwrittenAttempt,
            actualElapsedDays: outcome.actualElapsedDays,
            scheduledNextDays: outcome.scheduledIntervalDays,
            algorithmVersion: FSRSScheduler.algorithmVersion,
            parameterVersion: effectiveParams.parameterVersion,
            evaluatedDimension: card.targetDimension,
            recallLatencyMs: recallLatencyMs,
            isImplicitReview: false,
            deckID: card.deckID,
            materialKind: card.materialKind
        )
        reviewLogs.insert(log, at: 0)

        // 确定性隐式传导 ①：词组/例句卡复习成功 -> 向库中已存在组成单词卡注入 0.25–0.40 折扣稳定性
        if rating.isRecallSuccess {
            propagatePhraseReviewToComponentWords(
                sourceCard: card,
                hintLevelUsed: hintLevelUsed,
                hadHandwrittenAttempt: hadHandwrittenAttempt,
                now: now
            )
        }

        // 确定性隐式传导 ②：同文档自由遮挡兄弟卡同日自动分散（Sibling Burying）
        burySiblingCardsIfNeeded(reviewedCard: card, now: now)

        // 每新增 50 条真实显式日志，在后台任务静默执行一次 FSRS-6 个人权重正则化拟合
        scheduleBackgroundPersonalFitIfNeeded()

        return log
    }

    // MARK: - 确定性隐式复习双账本（3 条零误差传导）

    /// 传导 ①：词组/例句卡回忆成功 -> 自动向库中已存在的组成单词卡注入 0.25–0.40 折扣稳定性。
    private func propagatePhraseReviewToComponentWords(
        sourceCard: MemoryCardRecord,
        hintLevelUsed: HintDisclosureLevel,
        hadHandwrittenAttempt: Bool,
        now: Date
    ) {
        let tokens = extractContentEnglishTokens(from: sourceCard.title)
        guard tokens.count >= 2 else { return }

        let discount: Double
        if hadHandwrittenAttempt && hintLevelUsed == .none {
            discount = 0.40
        } else if hintLevelUsed == .none {
            discount = 0.32
        } else {
            discount = 0.25
        }

        let tokenSet = Set(tokens)
        for i in cards.indices {
            let candidate = cards[i]
            guard candidate.id != sourceCard.id,
                  candidate.fsrsState.stability > 0.0,
                  candidate.fsrsState.phase == .review else {
                continue
            }
            let candWords = extractContentEnglishTokens(from: candidate.title)
            guard candWords.count == 1, tokenSet.contains(candWords[0]) else { continue }

            let oldS = candidate.fsrsState.stability
            let params = effectiveParameters(forDeck: candidate.deckID, asOf: now)
            let hypotheticalGood = FSRSScheduler.schedule(
                state: candidate.fsrsState,
                rating: .good,
                now: now,
                parameters: params
            )
            let rawDelta = max(0.0, hypotheticalGood.nextState.stability - oldS)
            let conservativeDelta = min(oldS * 0.35, max(oldS * 0.06, rawDelta * discount))
            guard conservativeDelta > 0.01 else { continue }

            let newS = oldS + conservativeDelta
            var updated = candidate
            updated.fsrsState.stability = newS
            let newDays = FSRSScheduler.nextIntervalDays(stability: newS, parameters: params)
            if let last = updated.fsrsState.lastReviewedAt {
                let candidateDue = last.addingTimeInterval(Double(newDays) * 86400.0)
                if candidateDue > updated.fsrsState.dueAt {
                    updated.fsrsState.dueAt = candidateDue
                    updated.fsrsState.scheduledDays = newDays
                }
            }
            updated.implicitConsolidationCount += 1
            updated.lastImplicitConsolidationAt = now
            cards[i] = updated

            implicitLedger.insert(
                ImplicitReviewLedgerEntry(
                    timestamp: now,
                    channel: .phraseToWord,
                    sourceCardID: sourceCard.id,
                    targetCardID: updated.id,
                    targetTitle: updated.title,
                    discountFactor: discount,
                    stabilityBefore: oldS,
                    stabilityAfter: newS,
                    note: "词组「\(sourceCard.title)」复习成功传导"
                ),
                at: 0
            )
        }
    }

    /// 传导 ②：同文档自由遮挡兄弟卡同日自动分散（Sibling Burying），绝不修改其 FSRS 稳定性。
    private func burySiblingCardsIfNeeded(reviewedCard: MemoryCardRecord, now: Date) {
        guard let groupKey = reviewedCard.siblingGroupKey, !groupKey.isEmpty else { return }
        let calendar = Calendar.current
        let nextDayStart = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))
            ?? now.addingTimeInterval(86400.0)

        for i in cards.indices {
            let sibling = cards[i]
            guard sibling.id != reviewedCard.id,
                  sibling.siblingGroupKey == groupKey,
                  (sibling.fsrsState.phase == .new || sibling.fsrsState.dueAt <= nextDayStart) else {
                continue
            }
            if let existingBuried = sibling.buriedUntil, existingBuried >= nextDayStart {
                continue
            }
            var updated = sibling
            updated.buriedUntil = nextDayStart
            cards[i] = updated

            implicitLedger.insert(
                ImplicitReviewLedgerEntry(
                    timestamp: now,
                    channel: .siblingBurying,
                    sourceCardID: reviewedCard.id,
                    targetCardID: updated.id,
                    targetTitle: updated.title,
                    discountFactor: 0.0,
                    stabilityBefore: updated.fsrsState.stability,
                    stabilityAfter: updated.fsrsState.stability,
                    note: "同文档遮挡兄弟卡同日自动分散至次日"
                ),
                at: 0
            )
        }
    }

    /// 传导 ③：阅读态检测到页内出现到期词且用户流畅停留未查词 -> 记入 0.15 保守隐式巩固：
    /// - 严禁直接跳过到期（若卡片已到期，仍保留待复习态不推迟到远期，仅轻微提升底层稳定性以拉长下一次复习后的间隔）；
    /// - 单卡 24 小时内最多记录一次，防停留刷分。
    @discardableResult
    public func recordFluentReadingExposure(
        documentFingerprint: String,
        pageIndex: Int,
        visibleTokens: Set<String>,
        lookedUpWords: Set<String>,
        dwellSeconds: TimeInterval,
        now: Date = Date()
    ) -> [ImplicitReviewLedgerEntry] {
        guard dwellSeconds >= 6.0, !visibleTokens.isEmpty else { return [] }
        let lowerVisible = Set(visibleTokens.map { $0.lowercased() })
        let lowerLookedUp = Set(lookedUpWords.map { $0.lowercased() })
        let discount = 0.15
        var entries: [ImplicitReviewLedgerEntry] = []

        for i in cards.indices {
            let card = cards[i]
            guard card.materialKind == .vocabulary || card.materialKind == .term,
                  card.fsrsState.stability > 0.0,
                  card.fsrsState.phase == .review else {
                continue
            }
            // 仅针对已到期或 24 小时内即将到期的词卡
            guard card.fsrsState.dueAt <= now.addingTimeInterval(86400.0) else { continue }
            // 24 小时内单卡不重复隐式巩固
            if let lastImp = card.lastImplicitConsolidationAt, now.timeIntervalSince(lastImp) < 86400.0 {
                continue
            }

            let words = extractContentEnglishTokens(from: card.title)
            guard words.count == 1 else { continue }
            let word = words[0]
            guard lowerVisible.contains(word), !lowerLookedUp.contains(word) else { continue }

            let oldS = card.fsrsState.stability
            let newS = oldS * (1.0 + discount)
            var updated = card
            updated.fsrsState.stability = newS
            // 绝不直接跳过已到期卡片：仅对未到期卡略微顺延下次日期，已到期卡保持到期状态等待显式确认
            if card.fsrsState.dueAt > now {
                let extraDays = max(0.25, (newS - oldS) * 0.5)
                updated.fsrsState.dueAt = card.fsrsState.dueAt.addingTimeInterval(extraDays * 86400.0)
            }
            updated.implicitConsolidationCount += 1
            updated.lastImplicitConsolidationAt = now
            cards[i] = updated

            let entry = ImplicitReviewLedgerEntry(
                timestamp: now,
                channel: .fluentReadingExposure,
                sourceCardID: nil,
                targetCardID: updated.id,
                targetTitle: updated.title,
                discountFactor: discount,
                stabilityBefore: oldS,
                stabilityAfter: newS,
                note: "文档 \(documentFingerprint.prefix(8)) P\(pageIndex + 1) 流畅阅读 \(Int(dwellSeconds))s 未查词"
            )
            implicitLedger.insert(entry, at: 0)
            entries.append(entry)
        }
        return entries
    }

    // MARK: - 端侧 FSRS-6 自动个人拟合（每新增 50 条日志后台静默运行）

    public func scheduleBackgroundPersonalFitIfNeeded() {
        guard autoPersonalFitEnabled else { return }
        let explicitLogs = reviewLogs.filter { !$0.isImplicitReview }
        guard explicitLogs.count >= Self.autoFitLogStride,
              explicitLogs.count - lastFittedExplicitLogCount >= Self.autoFitLogStride else {
            return
        }
        lastFittedExplicitLogCount = explicitLogs.count
        let snapshotLogs = explicitLogs
        let currentParams = parameters

        let newTask = Task.detached(priority: .utility) { [weak self] in
            let report = FSRS6Optimizer.fitPersonalParameters(
                logs: snapshotLogs,
                initialParameters: currentParams
            )
            guard !Task.isCancelled else { return }
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.lastOptimizationReport = report
                if report.adoptedPersonalWeights {
                    self.parameters = report.fittedParameters
                }
            }
        }
        fitTaskLock.withLock { existing in
            existing?.cancel()
            existing = newTask
        }
    }

    /// 同步手动触发端侧 FSRS-6 个人拟合（用于设置页按钮与单元测试断言）。
    @discardableResult
    public func runPersonalFitNow() -> FSRS6Optimizer.OptimizationReport {
        let explicitLogs = reviewLogs.filter { !$0.isImplicitReview }
        let report = FSRS6Optimizer.fitPersonalParameters(
            logs: explicitLogs,
            initialParameters: parameters
        )
        applyOptimizationReport(report, explicitLogCount: explicitLogs.count)
        return report
    }

    public func applyOptimizationReport(
        _ report: FSRS6Optimizer.OptimizationReport,
        explicitLogCount: Int? = nil
    ) {
        lastOptimizationReport = report
        if let explicitLogCount {
            lastFittedExplicitLogCount = explicitLogCount
        }
        if report.adoptedPersonalWeights {
            parameters = report.fittedParameters
        }
    }

    // MARK: - 自由遮挡管理（自动归入同文档同页兄弟组，启用 Sibling Burying）

    @discardableResult
    public func createOcclusionMask(
        documentFingerprint: String,
        pageIndex: Int,
        normalizedRect: (x: Double, y: Double, width: Double, height: Double),
        label: String,
        answerNote: String,
        alsoCreateReviewCard: Bool = true
    ) -> FreeOcclusionMask {
        var linkedCardID: UUID?
        if alsoCreateReviewCard {
            let groupKey = "occlusion:\(documentFingerprint):p\(pageIndex)"
            let card = createCard(
                title: label.isEmpty ? "区域遮挡回忆 (P\(pageIndex + 1))" : label,
                promptText: "遮挡区域位于第 \(pageIndex + 1) 页：\(label)\n请先独立回想被遮挡核心内容，再揭开原文校对。",
                hints: ["第 \(pageIndex + 1) 页自由遮挡区域", answerNote.isEmpty ? "" : "提示：\(String(answerNote.prefix(18)))..."].filter { !$0.isEmpty },
                answerText: answerNote.isEmpty ? "请翻回第 \(pageIndex + 1) 页揭开遮挡核对原区域。" : answerNote,
                materialKind: .visualOcclusion,
                targetDimension: .activeRecall,
                sourceSnapshot: KnowledgeSourceSnapshot(
                    documentFingerprint: documentFingerprint,
                    documentTitle: label.isEmpty ? "遮挡区域" : label,
                    pageIndex: pageIndex,
                    quotedText: answerNote.isEmpty ? label : answerNote
                ),
                deckID: documentFingerprint.isEmpty ? "default" : documentFingerprint,
                siblingGroupKey: groupKey
            )
            linkedCardID = card.id
        }

        let mask = FreeOcclusionMask(
            documentFingerprint: documentFingerprint,
            pageIndex: pageIndex,
            normalizedX: normalizedRect.x,
            normalizedY: normalizedRect.y,
            normalizedWidth: normalizedRect.width,
            normalizedHeight: normalizedRect.height,
            label: label.isEmpty ? "遮挡块" : label,
            answerNote: answerNote,
            linkedCardID: linkedCardID
        )
        occlusions.insert(mask, at: 0)
        return mask
    }

    public func occlusionsForPage(documentFingerprint: String, pageIndex: Int) -> [FreeOcclusionMask] {
        occlusions.filter { $0.documentFingerprint == documentFingerprint && $0.pageIndex == pageIndex }
    }

    public func deleteOcclusion(id: UUID) {
        occlusions.removeAll { $0.id == id }
    }

    // MARK: - 多维度循证能力评价（严格排除隐式巩固日志，无训练证据返回“尚未评估”）

    public func evaluateAbilityDimensions() -> [MemoryAbilityDimension: DimensionEvaluationStatus] {
        let explicitLogs = reviewLogs.filter { !$0.isImplicitReview }
        var report: [MemoryAbilityDimension: DimensionEvaluationStatus] = [:]
        for dim in MemoryAbilityDimension.allCases {
            let matching = explicitLogs.filter { $0.evaluatedDimension == dim }
            guard !matching.isEmpty else {
                report[dim] = .unassessed
                continue
            }
            let independentSuccesses = matching.filter { $0.recalledSuccessfully && $0.hintLevelUsed == .none }.count
            let assistedSuccesses = matching.filter { $0.recalledSuccessfully && $0.hintLevelUsed > .none }.count
            report[dim] = .assessed(
                sampleCount: matching.count,
                independentSuccessRate: Double(independentSuccesses) / Double(matching.count),
                assistedSuccessRate: Double(assistedSuccesses) / Double(matching.count)
            )
        }
        return report
    }

    /// 图谱只读协同：仅提供先修或关联参考卡片列表，绝不改动卡片 FSRS 稳定性数值。
    public func relatedPrerequisiteContext(
        for card: MemoryCardRecord,
        knowledge: KnowledgeManager
    ) -> [(relationLabel: String, nodeTitle: String)] {
        guard let nodeID = card.linkedNodeID else { return [] }
        return knowledge.relatedNodes(for: nodeID).map { pair in
            (pair.relation.predicateLabel, pair.other.title)
        }
    }

    private func extractContentEnglishTokens(from text: String) -> [String] {
        text.lowercased()
            .split(whereSeparator: { !($0.isLetter || $0 == "-" || $0 == "'") })
            .map(String.init)
            .filter { $0.count >= 2 && !Self.stopWords.contains($0) }
    }
}
