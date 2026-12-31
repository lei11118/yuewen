import Foundation
import Observation
import os

/// M4/M5 升级版全知识科学记忆系统业务管理器：
/// - FSRS-6（21 参数）+ 5 折扩展窗口时序验证与自然日 Block Bootstrap 防过拟合门控个人拟合；
/// - SSP-MMC（180/365 天）最短时间最优控制器 + 负荷均衡 Fuzz + 基于 `V*(D, S)` 的水蛭卡判据；
/// - 工作记忆槽位控流 + 前摄干扰打散 + 三档积压急救 + 在线疲劳熔断与冷却；
/// - 确定性隐式复习双账本（词组→单词 0.25–0.40、同文档遮挡兄弟卡分散、流畅阅读 0.15 保守巩固、
///   用户手建有向知识图谱边 0.20–0.32 FIRe 保守传导），统一落盘且绝不污染显式回忆日志与能力评估。
@MainActor
@Observable
public final class MemoryManager {
    public private(set) var cards: [MemoryCardRecord] = []
    public private(set) var reviewLogs: [ReviewTrainingLogRecord] = []
    public private(set) var occlusions: [FreeOcclusionMask] = []
    public private(set) var implicitLedger: [ImplicitReviewLedgerEntry] = []
    public var parameters: FSRSParameters = .default
    public var deckPolicies: [String: DeckMemoryPolicy] = ["default": DeckMemoryPolicy()]
    public var sspMMCTargetDays: Double = SSPMMCController.defaultTargetStabilityDays
    public var useSSPMMCScheduling: Bool = true
    public private(set) var policyTable: SSPMMCController.PolicyTable?
    public private(set) var fatigueTracker = WorkingMemoryLoadController.SessionFatigueTracker()
    public private(set) var lastOptimizationReport: FSRS6Optimizer.OptimizationReport?
    public private(set) var lastParetoReport: ParetoRetentionSimulator.SimulationReport?
    public private(set) var lastARTSDecision: ARTSRatingMapper.MappingDecision?

    public var fatigueState: MemorySessionFatigueState {
        fatigueTracker.effectiveSnapshot(asOf: Date()).state
    }

    /// 是否允许在有效转移数达到门槛（>= 400 且较上次尝试增长 >= 20%）时后台静默拟合个人权重。
    public var autoPersonalFitEnabled: Bool = true
    public static let autoFitLogStride: Int = 50
    private var lastFittedExplicitLogCount: Int = 0
    private var lastFitAttemptValidTransitions: Int = 0
    private var policyTableRevision: UInt64 = 0

    @ObservationIgnored public var onDidRecordReview: ((MemoryCardRecord, ReviewTrainingLogRecord) -> Void)?
    @ObservationIgnored public var onDidUpsertCards: (([MemoryCardRecord]) -> Void)?
    @ObservationIgnored public var onDidAppendImplicitEntries: (([ImplicitReviewLedgerEntry]) -> Void)?
    @ObservationIgnored public var onDidUpdateDeckPolicies: (([String: DeckMemoryPolicy]) -> Void)?
    @ObservationIgnored public var onDidUpdateSSPMMCTargetDays: ((Double) -> Void)?
    @ObservationIgnored public var knowledgeRelationsProvider: (() -> [KnowledgeRelationRecord])?
    @ObservationIgnored private nonisolated let fitTaskLock = OSAllocatedUnfairLock<Task<Void, Never>?>(initialState: nil)
    @ObservationIgnored private nonisolated let policyTaskLock = OSAllocatedUnfairLock<Task<Void, Never>?>(initialState: nil)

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
        policyTaskLock.withLock { task in
            task?.cancel()
            task = nil
        }
    }

    public func replaceAll(
        cards: [MemoryCardRecord],
        reviewLogs: [ReviewTrainingLogRecord],
        occlusions: [FreeOcclusionMask],
        implicitLedger: [ImplicitReviewLedgerEntry]? = nil,
        deckPolicies: [String: DeckMemoryPolicy]? = nil,
        sspMMCTargetDays: Double? = nil
    ) {
        self.cards = cards.sorted { $0.fsrsState.dueAt < $1.fsrsState.dueAt }
        self.reviewLogs = reviewLogs.sorted { $0.reviewedAt > $1.reviewedAt }
        self.occlusions = occlusions.sorted { $0.createdAt > $1.createdAt }
        if let implicitLedger {
            self.implicitLedger = implicitLedger.sorted { $0.timestamp > $1.timestamp }
        }
        if let deckPolicies, !deckPolicies.isEmpty {
            self.deckPolicies = deckPolicies
            if self.deckPolicies["default"] == nil {
                self.deckPolicies["default"] = DeckMemoryPolicy()
            }
        }
        if let sspMMCTargetDays {
            self.sspMMCTargetDays = max(30.0, min(3650.0, sspMMCTargetDays))
        }
        self.lastFittedExplicitLogCount = reviewLogs.filter { !$0.isImplicitReview }.count
        self.lastFitAttemptValidTransitions = parameters.parameterVersion == FSRSParameters.default.parameterVersion
            ? 0
            : FSRS6Optimizer.countValidTransitions(from: self.reviewLogs, implicitLedger: self.implicitLedger)
    }

    public func replaceImplicitLedger(_ entries: [ImplicitReviewLedgerEntry]) {
        self.implicitLedger = entries.sorted { $0.timestamp > $1.timestamp }
    }

    public func replaceDeckPolicies(_ policies: [String: DeckMemoryPolicy]) {
        if policies.isEmpty {
            self.deckPolicies = ["default": DeckMemoryPolicy()]
        } else {
            self.deckPolicies = policies
            if self.deckPolicies["default"] == nil {
                self.deckPolicies["default"] = DeckMemoryPolicy()
            }
        }
    }

    public func setSSPMMCTargetDays(_ targetDays: Double, persist: Bool = true) {
        let clamped = max(30.0, min(3650.0, targetDays))
        sspMMCTargetDays = clamped
        if persist {
            onDidUpdateSSPMMCTargetDays?(clamped)
        }
        scheduleSSPMMCPolicyTableRefresh()
    }

    /// 在后台 `.utility` 线程求解三材料组 SSP-MMC 策略表并无锁回填至主线程。
    public func scheduleSSPMMCPolicyTableRefresh(extraLogs: [ReviewTrainingLogRecord] = []) {
        policyTableRevision &+= 1
        let revision = policyTableRevision
        let paramsSnapshot = parameters
        let targetDaysSnapshot = sspMMCTargetDays
        let combinedLogs = reviewLogs + extraLogs

        let task = Task.detached(priority: .background) { [weak self] in
            let table = SSPMMCController.solvePolicyTable(
                parameters: paramsSnapshot,
                targetStabilityDays: targetDaysSnapshot,
                reviewLogs: combinedLogs
            )
            guard !Task.isCancelled else { return }
            await MainActor.run { [weak self] in
                guard let self, self.policyTableRevision == revision else { return }
                self.policyTable = table
            }
        }
        policyTaskLock.withLock { existing in
            existing?.cancel()
            existing = task
        }
    }

    @discardableResult
    public func refreshSSPMMCPolicyTableNow(extraLogs: [ReviewTrainingLogRecord] = []) -> SSPMMCController.PolicyTable {
        policyTableRevision &+= 1
        policyTaskLock.withLock { existing in
            existing?.cancel()
            existing = nil
        }
        let table = SSPMMCController.solvePolicyTable(
            parameters: parameters,
            targetStabilityDays: sspMMCTargetDays,
            reviewLogs: reviewLogs + extraLogs
        )
        policyTable = table
        return table
    }

    public func acknowledgeFatigueAndContinue() {
        fatigueTracker.acknowledgeFatigueAndContinue()
    }

    public func leechHint(for card: MemoryCardRecord) -> LeechInterventionHint? {
        guard let table = policyTable, table.isConverged(for: MemoryMaterialGroup.group(for: card.materialKind)) else {
            return nil
        }
        return table.evaluateLeech(for: card, allCards: cards)
    }

    public func isGraduated(_ card: MemoryCardRecord) -> Bool {
        card.fsrsState.stability >= sspMMCTargetDays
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
        onDidUpdateDeckPolicies?(deckPolicies)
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

    // MARK: - 待复习队列（M5 工作记忆槽位控流 + 前摄干扰打散 + 积压急救 + 疲劳熔断 + 短语打包优先）

    public func dueCards(asOf now: Date = Date(), deckID: String? = nil) -> [MemoryCardRecord] {
        let sessionSnap = fatigueTracker.effectiveSnapshot(asOf: now)

        let scopedCards = cards.filter { card in
            if let deckID, card.deckID != deckID { return false }
            return true
        }

        // 统计当前已到期或 24h 内即将到期的单英语词卡，供短语打包 FIRe 提权
        let dueHorizon = now.addingTimeInterval(86400.0)
        var dueSoonSingleWords = Set<String>()
        for card in scopedCards {
            guard card.materialKind == .vocabulary || card.materialKind == .term else { continue }
            guard card.fsrsState.phase == .new || card.fsrsState.dueAt <= dueHorizon else { continue }
            let tokens = extractContentEnglishTokens(from: card.title)
            if tokens.count == 1 {
                dueSoonSingleWords.insert(tokens[0])
            }
        }

        let cardByID = Dictionary(uniqueKeysWithValues: scopedCards.map { ($0.id, $0) })
        let items: [WorkingMemoryLoadController.QueueItem] = scopedCards.map { card in
            let tokens = extractContentEnglishTokens(from: card.title)
            var boost = 0
            if tokens.count >= 2 && !dueSoonSingleWords.isEmpty {
                let covered = Set(tokens).intersection(dueSoonSingleWords).count
                if covered >= 2 {
                    boost = covered
                }
            }
            return WorkingMemoryLoadController.QueueItem(
                id: card.id,
                title: card.title,
                materialKind: card.materialKind,
                fsrsState: card.fsrsState,
                siblingGroupKey: card.siblingGroupKey,
                buriedUntil: card.buriedUntil,
                priorityBoost: boost,
                tieBreakerDate: card.createdAt
            )
        }

        let slotCap = WorkingMemoryLoadController.adaptiveSlotCap(from: reviewLogs)
        let ordered = WorkingMemoryLoadController.orderSessionQueue(
            allItems: items,
            parameters: parameters,
            targetStabilityDays: sspMMCTargetDays,
            fatigueState: sessionSnap.state,
            slotCap: slotCap,
            recentReviewedTitles: sessionSnap.recentReviewedTitles,
            consecutiveCorrectByCard: sessionSnap.consecutiveCorrectByCard,
            now: now
        )
        return ordered.compactMap { cardByID[$0.id] }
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

    /// 记录一次真实主动回忆训练结果并执行 FSRS-6 / SSP-MMC 负荷均衡调度、确定性隐式传导（含用户手建图谱 FIRe）、
    /// 在线疲劳追踪与门控后台拟合检查。
    @discardableResult
    public func recordReview(
        cardID: UUID,
        rating: MemoryReviewRating,
        hintLevelUsed: HintDisclosureLevel,
        hadHandwrittenAttempt: Bool,
        recallLatencyMs: Int? = nil,
        trainingMode: String = "activeRecall",
        knowledgeRelations: [KnowledgeRelationRecord]? = nil,
        now: Date = Date()
    ) -> ReviewTrainingLogRecord? {
        guard let idx = cards.firstIndex(where: { $0.id == cardID }) else { return nil }
        var card = cards[idx]
        let effectiveParams = effectiveParameters(forDeck: card.deckID, asOf: now)
        let handwrittenBonus = hadHandwrittenAttempt && hintLevelUsed == .none && rating.isRecallSuccess

        // 构建未来每日到期负荷分布用于负荷均衡 Fuzz（>= 4 天生效）
        let otherDueDates = cards.compactMap { candidate -> Date? in
            guard candidate.id != card.id, candidate.fsrsState.phase == .review else { return nil }
            return candidate.fsrsState.dueAt
        }
        let dailyDueCounts = FSRSScheduler.buildDailyDueCounts(dueDates: otherDueDates, now: now)
        let activePolicy = useSSPMMCScheduling ? policyTable : nil

        let outcome = FSRSScheduler.schedule(
            state: card.fsrsState,
            rating: rating,
            now: now,
            parameters: effectiveParams,
            materialKind: card.materialKind,
            policyTable: activePolicy,
            dailyDueCounts: dailyDueCounts,
            handwrittenActiveBonus: handwrittenBonus
        )

        let rtBaselines = WorkingMemoryLoadController.buildGroupRTBaselines(from: reviewLogs)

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
        onDidRecordReview?(card, log)

        _ = fatigueTracker.recordExplicitReview(
            cardID: card.id,
            title: card.title,
            materialGroup: MemoryMaterialGroup.group(for: card.materialKind),
            recalledSuccessfully: rating.isRecallSuccess,
            predictedRetrievability: outcome.predictedRetrievabilityNow,
            recallLatencyMs: log.recallLatencyMs,
            baselines: rtBaselines,
            now: now
        )

        var newlyAddedImplicit: [ImplicitReviewLedgerEntry] = []

        // 确定性隐式传导 ①：词组/例句卡复习成功 -> 向库中已存在组成单词卡注入 0.25–0.40 折扣稳定性
        if rating.isRecallSuccess {
            newlyAddedImplicit.append(contentsOf: propagatePhraseReviewToComponentWords(
                sourceCard: card,
                hintLevelUsed: hintLevelUsed,
                hadHandwrittenAttempt: hadHandwrittenAttempt,
                now: now
            ))
        }

        // 确定性隐式传导 ②：同文档自由遮挡兄弟卡同日自动分散（Sibling Burying）
        newlyAddedImplicit.append(contentsOf: burySiblingCardsIfNeeded(reviewedCard: card, now: now))

        // 确定性隐式传导 ④：用户手建有向知识图谱依赖边（authoredByUser && isDirected）保守 FIRe 传导 0.20–0.32
        let activeRelations = knowledgeRelations ?? knowledgeRelationsProvider?() ?? []
        if rating.isRecallSuccess && !activeRelations.isEmpty {
            newlyAddedImplicit.append(contentsOf: propagateKnowledgeGraphDependency(
                sourceCard: card,
                relations: activeRelations,
                hintLevelUsed: hintLevelUsed,
                hadHandwrittenAttempt: hadHandwrittenAttempt,
                now: now
            ))
        }

        if !newlyAddedImplicit.isEmpty {
            let affectedIDs = Set(newlyAddedImplicit.map(\.targetCardID))
            let affectedCards = cards.filter { affectedIDs.contains($0.id) }
            if !affectedCards.isEmpty {
                onDidUpsertCards?(affectedCards)
            }
            onDidAppendImplicitEntries?(newlyAddedImplicit)
        }

        // 达到样本门槛（>= 400 且较上次尝试增长 >= 20%）后后台静默执行门控个人拟合
        scheduleBackgroundPersonalFitIfNeeded()

        return log
    }

    // MARK: - 确定性隐式复习双账本（4 条零误差传导）

    /// 传导 ①：词组/例句卡回忆成功 -> 自动向库中已存在的组成单词卡注入 0.25–0.40 折扣稳定性。
    @discardableResult
    private func propagatePhraseReviewToComponentWords(
        sourceCard: MemoryCardRecord,
        hintLevelUsed: HintDisclosureLevel,
        hadHandwrittenAttempt: Bool,
        now: Date
    ) -> [ImplicitReviewLedgerEntry] {
        let tokens = extractContentEnglishTokens(from: sourceCard.title)
        guard tokens.count >= 2 else { return [] }

        let discount: Double
        if hadHandwrittenAttempt && hintLevelUsed == .none {
            discount = 0.40
        } else if hintLevelUsed == .none {
            discount = 0.32
        } else {
            discount = 0.25
        }

        let tokenSet = Set(tokens)
        var added: [ImplicitReviewLedgerEntry] = []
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

            let entry = ImplicitReviewLedgerEntry(
                timestamp: now,
                channel: .phraseToWord,
                sourceCardID: sourceCard.id,
                targetCardID: updated.id,
                targetTitle: updated.title,
                discountFactor: discount,
                stabilityBefore: oldS,
                stabilityAfter: newS,
                note: "词组「\(sourceCard.title)」复习成功传导"
            )
            implicitLedger.insert(entry, at: 0)
            added.append(entry)
        }
        return added
    }

    /// 传导 ②：同文档自由遮挡兄弟卡同日自动分散（Sibling Burying），绝不修改其 FSRS 稳定性。
    @discardableResult
    private func burySiblingCardsIfNeeded(reviewedCard: MemoryCardRecord, now: Date) -> [ImplicitReviewLedgerEntry] {
        guard let groupKey = reviewedCard.siblingGroupKey, !groupKey.isEmpty else { return [] }
        let calendar = Calendar.current
        let nextDayStart = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))
            ?? now.addingTimeInterval(86400.0)

        var added: [ImplicitReviewLedgerEntry] = []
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

            let entry = ImplicitReviewLedgerEntry(
                timestamp: now,
                channel: .siblingBurying,
                sourceCardID: reviewedCard.id,
                targetCardID: updated.id,
                targetTitle: updated.title,
                discountFactor: 0.0,
                stabilityBefore: updated.fsrsState.stability,
                stabilityAfter: updated.fsrsState.stability,
                note: "同文档遮挡兄弟卡同日自动分散至次日"
            )
            implicitLedger.insert(entry, at: 0)
            added.append(entry)
        }
        return added
    }

    /// 传导 ④（M5 务实版 FIRe）：仅遍历用户手建有向边（`authoredByUser == true && isDirected == true`），
    /// 高层节点（`fromNodeID`）关联卡回忆成功时，对已处于 `.review` 态的底层节点（`toNodeID`）关联卡做保守更新：
    /// `S' = S + kappa * max(0, S_good - S)`，`kappa ∈ [0.20, 0.32]`，记入 `.knowledgeGraphDependency` 通道。
    @discardableResult
    private func propagateKnowledgeGraphDependency(
        sourceCard: MemoryCardRecord,
        relations: [KnowledgeRelationRecord],
        hintLevelUsed: HintDisclosureLevel,
        hadHandwrittenAttempt: Bool,
        now: Date
    ) -> [ImplicitReviewLedgerEntry] {
        guard let sourceNodeID = sourceCard.linkedNodeID else { return [] }
        let targetNodeIDs = Set(
            relations
                .filter { $0.authoredByUser && $0.isDirected && $0.fromNodeID == sourceNodeID && $0.toNodeID != sourceNodeID }
                .map(\.toNodeID)
        )
        guard !targetNodeIDs.isEmpty else { return [] }

        let kappa: Double
        if hadHandwrittenAttempt && hintLevelUsed == .none {
            kappa = 0.32
        } else if hintLevelUsed == .none {
            kappa = 0.26
        } else {
            kappa = 0.20
        }

        var added: [ImplicitReviewLedgerEntry] = []
        for i in cards.indices {
            let candidate = cards[i]
            guard candidate.id != sourceCard.id,
                  let targetNodeID = candidate.linkedNodeID,
                  targetNodeIDs.contains(targetNodeID),
                  candidate.fsrsState.phase == .review,
                  candidate.fsrsState.stability > 0.0 else {
                continue
            }

            let oldS = candidate.fsrsState.stability
            let params = effectiveParameters(forDeck: candidate.deckID, asOf: now)
            let hypotheticalGood = FSRSScheduler.schedule(
                state: candidate.fsrsState,
                rating: .good,
                now: now,
                parameters: params
            )
            let delta = max(0.0, hypotheticalGood.nextState.stability - oldS) * kappa
            guard delta > 0.01 else { continue }

            let newS = oldS + delta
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

            let entry = ImplicitReviewLedgerEntry(
                timestamp: now,
                channel: .knowledgeGraphDependency,
                sourceCardID: sourceCard.id,
                targetCardID: updated.id,
                targetTitle: updated.title,
                discountFactor: kappa,
                stabilityBefore: oldS,
                stabilityAfter: newS,
                note: "用户知识图谱有向依赖「\(sourceCard.title)」FIRe 保守传导"
            )
            implicitLedger.insert(entry, at: 0)
            added.append(entry)
        }
        return added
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
        if !entries.isEmpty {
            let affectedIDs = Set(entries.map(\.targetCardID))
            let affectedCards = cards.filter { affectedIDs.contains($0.id) }
            if !affectedCards.isEmpty {
                onDidUpsertCards?(affectedCards)
            }
            onDidAppendImplicitEntries?(entries)
        }
        return entries
    }

    // MARK: - 端侧 FSRS-6 门控自动个人拟合（有效转移数 >= 400 且增长 >= 20%）

    public func scheduleBackgroundPersonalFitIfNeeded() {
        guard autoPersonalFitEnabled else { return }
        let explicitLogs = reviewLogs.filter { !$0.isImplicitReview }
        guard explicitLogs.count >= FSRS6Optimizer.minimumEvaluatedTransitions else { return }
        let ledgerSnapshot = implicitLedger
        let validTransitions = FSRS6Optimizer.countValidTransitions(from: explicitLogs, implicitLedger: ledgerSnapshot)
        guard FSRS6Optimizer.shouldAttemptRefit(
            currentValidTransitions: validTransitions,
            lastAttemptValidTransitions: lastFitAttemptValidTransitions
        ) else {
            return
        }
        lastFittedExplicitLogCount = explicitLogs.count
        lastFitAttemptValidTransitions = validTransitions
        let snapshotLogs = explicitLogs
        let currentParams = parameters

        let newTask = Task.detached(priority: .utility) { [weak self] in
            let report = FSRS6Optimizer.fitPersonalParameters(
                logs: snapshotLogs,
                implicitLedger: ledgerSnapshot,
                initialParameters: currentParams
            )
            guard !Task.isCancelled else { return }
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.lastOptimizationReport = report
                if report.adoptedPersonalWeights {
                    self.parameters = report.fittedParameters
                    self.scheduleSSPMMCPolicyTableRefresh()
                }
            }
        }
        fitTaskLock.withLock { existing in
            existing?.cancel()
            existing = newTask
        }
    }

    /// 同步手动触发端侧 FSRS-6 门控个人拟合（用于设置页按钮与单元测试断言）。
    @discardableResult
    public func runPersonalFitNow() -> FSRS6Optimizer.OptimizationReport {
        let explicitLogs = reviewLogs.filter { !$0.isImplicitReview }
        let report = FSRS6Optimizer.fitPersonalParameters(
            logs: explicitLogs,
            implicitLedger: implicitLedger,
            initialParameters: parameters
        )
        lastFitAttemptValidTransitions = report.evaluatedTransitions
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
            scheduleSSPMMCPolicyTableRefresh()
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
