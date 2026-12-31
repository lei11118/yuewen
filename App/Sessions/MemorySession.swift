import Foundation
import Observation
import os

/// M4/M5 升级版独立记忆会话状态机：
/// - 统一 SQLite 数据闭环：生词日志（`memory_review_logs`）、牌组策略与目标天数（`memory_kv_settings`）、
///   双隐式账本（`implicit_review_ledger`）全量持久化并纳入 `.yuewenbackup.zip`；
/// - FSRS-6（21 参数）+ 5 折扩展窗口时序验证与按日 Block Bootstrap 防过拟合门控个人拟合；
/// - SSP-MMC（180/365 天）最短时间最优策略表后台求解 + 负荷均衡 Fuzz + 水蛭卡判定；
/// - 工作记忆槽位控流 + 前摄干扰打散 + 三档积压急救 + 在线疲劳熔断与冷却 + 英语短语多词打包优先出题。
@MainActor
@Observable
public final class MemorySession {
    public let memoryManager: MemoryManager
    public private(set) var vocabFSRSStates: [UUID: FSRSCardState] = [:]
    public private(set) var vocabReviewLogs: [ReviewTrainingLogRecord] = []
    public private(set) var vocabImplicitLedger: [ImplicitReviewLedgerEntry] = []
    public private(set) var vocabReviewedTodayCount: Int = 0
    public var activeParetoPreset: RetentionParetoPreset = .balanced {
        didSet {
            memoryManager.setParetoPreset(activeParetoPreset)
            if !isBootstrapping {
                persistFSRSParametersAndPreset()
                scheduleParetoProjectionRefresh()
            }
        }
    }
    public var sspMMCTargetDays: Double = SSPMMCController.defaultTargetStabilityDays {
        didSet {
            let clamped = max(30.0, min(3650.0, sspMMCTargetDays))
            if abs(clamped - sspMMCTargetDays) > 1e-6 {
                sspMMCTargetDays = clamped
                return
            }
            memoryManager.sspMMCTargetDays = clamped
            if !isBootstrapping {
                enqueueDBWrite { store in
                    await store.saveSSPMMCTargetDays(clamped)
                }
                scheduleSSPMMCPolicyTableRefresh()
            }
        }
    }
    public var useSSPMMCScheduling: Bool = true {
        didSet {
            memoryManager.useSSPMMCScheduling = useSSPMMCScheduling
        }
    }
    public var preferBinaryReviewMode: Bool = true
    public var autoPersonalFitEnabled: Bool = true
    public private(set) var paretoProjection: ParetoRetentionSimulator.SimulationReport?
    public private(set) var sspMMCPolicyTable: SSPMMCController.PolicyTable?
    public private(set) var vocabFatigueTracker = WorkingMemoryLoadController.SessionFatigueTracker()
    public private(set) var lastVocabARTSDecision: ARTSRatingMapper.MappingDecision?

    public var vocabFatigueState: MemorySessionFatigueState {
        vocabFatigueTracker.effectiveSnapshot(asOf: Date()).state
    }

    private let shouldPersistDefaults: Bool
    private weak var databaseStore: UserDatabaseStore?
    private var isBootstrapping: Bool = false
    private var paretoProjectionRevision: UInt64 = 0
    private var policyTableRevision: UInt64 = 0
    private var lastVocabImplicitAt: [UUID: Date] = [:]
    private var lastCombinedFittedExplicitCount: Int = 0
    private var lastCombinedFitAttemptTransitions: Int = 0
    @ObservationIgnored private var pendingPersistenceTask: Task<Void, Never>?
    @ObservationIgnored private nonisolated let vocabFitTaskLock = OSAllocatedUnfairLock<Task<Void, Never>?>(initialState: nil)
    @ObservationIgnored private nonisolated let paretoTaskLock = OSAllocatedUnfairLock<Task<Void, Never>?>(initialState: nil)
    @ObservationIgnored private nonisolated let policyTaskLock = OSAllocatedUnfairLock<Task<Void, Never>?>(initialState: nil)
    private static let keyFSRSVocabStates = "yuewen.fsrs_vocab_states.v1"
    private static let keyFSRS6Parameters = "yuewen.fsrs6_parameters.v1"
    private static let keyParetoPreset = "yuewen.pareto_preset.v1"

    public init(
        memoryManager: MemoryManager = MemoryManager(),
        shouldPersistDefaults: Bool = true
    ) {
        self.memoryManager = memoryManager
        self.shouldPersistDefaults = shouldPersistDefaults
        wireMemoryManagerPersistenceCallbacks()
        if shouldPersistDefaults {
            isBootstrapping = true
            bootstrapFromDefaults()
            isBootstrapping = false
            scheduleParetoProjectionRefresh()
            scheduleSSPMMCPolicyTableRefresh()
        }
    }

    public func cancelPendingTasks() {
        vocabFitTaskLock.withLock { task in
            task?.cancel()
            task = nil
        }
        paretoTaskLock.withLock { task in
            task?.cancel()
            task = nil
        }
        policyTaskLock.withLock { task in
            task?.cancel()
            task = nil
        }
    }

    deinit {
        vocabFitTaskLock.withLock { task in
            task?.cancel()
            task = nil
        }
        paretoTaskLock.withLock { task in
            task?.cancel()
            task = nil
        }
        policyTaskLock.withLock { task in
            task?.cancel()
            task = nil
        }
    }

    private func wireMemoryManagerPersistenceCallbacks() {
        memoryManager.onDidRecordReview = { [weak self] card, log in
            guard let self else { return }
            self.enqueueDBWrite { store in
                await store.upsertMemoryCard(card)
                await store.appendReviewLog(log)
            }
        }
        memoryManager.onDidUpsertCards = { [weak self] updatedCards in
            guard let self, !updatedCards.isEmpty else { return }
            let cardsCopy = updatedCards
            self.enqueueDBWrite { store in
                for card in cardsCopy {
                    await store.upsertMemoryCard(card)
                }
            }
        }
        memoryManager.onDidAppendImplicitEntries = { [weak self] entries in
            guard let self, !entries.isEmpty else { return }
            self.enqueueDBWrite { store in
                await store.appendImplicitReviewEntries(entries)
            }
        }
        memoryManager.onDidUpdateDeckPolicies = { [weak self] policies in
            guard let self, !self.isBootstrapping else { return }
            self.enqueueDBWrite { store in
                await store.saveDeckPolicies(policies)
            }
        }
        memoryManager.onDidUpdateSSPMMCTargetDays = { [weak self] days in
            guard let self, !self.isBootstrapping else { return }
            self.enqueueDBWrite { store in
                await store.saveSSPMMCTargetDays(days)
            }
        }
    }

    private func enqueueDBWrite(_ operation: @escaping @Sendable (UserDatabaseStore) async -> Void) {
        guard let store = databaseStore else { return }
        let previous = pendingPersistenceTask
        pendingPersistenceTask = Task {
            _ = await previous?.value
            await operation(store)
        }
    }

    /// 等待所有排队中的异步 SQLite 写入落盘完成（用于安全关闭与应用重启恢复测试）。
    public func flushPendingPersistence() async {
        await pendingPersistenceTask?.value
    }

    public var currentFSRSParameters: FSRSParameters {
        memoryManager.parameters.withRequestRetention(activeParetoPreset.targetRetention)
    }

    public var combinedImplicitLedger: [ImplicitReviewLedgerEntry] {
        var seen = Set<UUID>()
        var merged: [ImplicitReviewLedgerEntry] = []
        merged.reserveCapacity(memoryManager.implicitLedger.count + vocabImplicitLedger.count)
        for entry in memoryManager.implicitLedger + vocabImplicitLedger where seen.insert(entry.id).inserted {
            merged.append(entry)
        }
        return merged.sorted { $0.timestamp > $1.timestamp }
    }

    public func bootstrapFromDefaults() {
        if let fsrsData = UserDefaults.standard.data(forKey: Self.keyFSRSVocabStates),
           let decoded = try? JSONDecoder().decode([String: FSRSCardState].self, from: fsrsData) {
            var map: [UUID: FSRSCardState] = [:]
            for (k, v) in decoded {
                if let uid = UUID(uuidString: k) {
                    map[uid] = v
                }
            }
            vocabFSRSStates = map
        }
        if let paramData = UserDefaults.standard.data(forKey: Self.keyFSRS6Parameters),
           let decodedParams = try? JSONDecoder().decode(FSRSParameters.self, from: paramData) {
            memoryManager.parameters = decodedParams
        }
        if let rawPreset = UserDefaults.standard.string(forKey: Self.keyParetoPreset),
           let preset = RetentionParetoPreset(rawValue: rawPreset) {
            activeParetoPreset = preset
        }
    }

    public func bootstrapPersistentRecords(from databaseStore: UserDatabaseStore) async {
        self.databaseStore = databaseStore
        let cards = await databaseStore.loadMemoryCards()
        guard !Task.isCancelled else { return }
        let allLogs = await databaseStore.loadReviewLogs()
        guard !Task.isCancelled else { return }
        let occlusions = await databaseStore.loadOcclusions()
        guard !Task.isCancelled else { return }
        let dbVocabStates = await databaseStore.loadVocabFSRSStates()
        guard !Task.isCancelled else { return }
        let dbParams = await databaseStore.loadFSRSParameters()
        guard !Task.isCancelled else { return }
        let dbPresetRaw = await databaseStore.loadParetoPresetRaw()
        guard !Task.isCancelled else { return }
        let dbDeckPolicies = await databaseStore.loadDeckPolicies()
        guard !Task.isCancelled else { return }
        let dbTargetDays = await databaseStore.loadSSPMMCTargetDays()
        guard !Task.isCancelled else { return }
        let dbImplicitLedger = await databaseStore.loadImplicitReviewLedger()
        guard !Task.isCancelled else { return }

        // 按 deckID == "vocab" 分流还原生词复习日志与全知识卡片日志
        let vocabLogs = allLogs
            .filter { $0.deckID == "vocab" }
            .sorted { $0.reviewedAt > $1.reviewedAt }
        let cardLogs = allLogs
            .filter { $0.deckID != "vocab" }
            .sorted { $0.reviewedAt > $1.reviewedAt }

        vocabReviewLogs = vocabLogs
        vocabReviewedTodayCount = vocabLogs.filter {
            !$0.isImplicitReview && Calendar.current.isDateInToday($0.reviewedAt)
        }.count

        // 按目标卡/来源卡归属拆分还原双隐式账本
        let memoryCardIDs = Set(cards.map(\.id))
        var restoredCardImplicit: [ImplicitReviewLedgerEntry] = []
        var restoredVocabImplicit: [ImplicitReviewLedgerEntry] = []
        for entry in dbImplicitLedger {
            let belongsToMemoryCards = memoryCardIDs.contains(entry.targetCardID)
                || (entry.sourceCardID.map { memoryCardIDs.contains($0) } ?? false)
                || entry.channel == .siblingBurying
                || entry.channel == .knowledgeGraphDependency
            if belongsToMemoryCards {
                restoredCardImplicit.append(entry)
            } else {
                restoredVocabImplicit.append(entry)
            }
        }
        vocabImplicitLedger = restoredVocabImplicit.sorted { $0.timestamp > $1.timestamp }
        lastVocabImplicitAt = [:]
        for entry in vocabImplicitLedger where entry.channel == .fluentReadingExposure {
            if let existing = lastVocabImplicitAt[entry.targetCardID] {
                if entry.timestamp > existing {
                    lastVocabImplicitAt[entry.targetCardID] = entry.timestamp
                }
            } else {
                lastVocabImplicitAt[entry.targetCardID] = entry.timestamp
            }
        }

        memoryManager.replaceAll(
            cards: cards,
            reviewLogs: cardLogs,
            occlusions: occlusions,
            implicitLedger: restoredCardImplicit,
            deckPolicies: dbDeckPolicies.isEmpty ? ["default": DeckMemoryPolicy()] : dbDeckPolicies,
            sspMMCTargetDays: dbTargetDays ?? SSPMMCController.defaultTargetStabilityDays
        )

        // SQLite 优先；仅在 SQLite 为空且存在旧版 UserDefaults 键时执行一次性迁移并清理旧键；
        // 若为备份恢复且新库无生词状态，则清空内存旧状态，避免将恢复前状态反向污染新库。
        let hasLegacyVocabDefaults = shouldPersistDefaults && UserDefaults.standard.data(forKey: Self.keyFSRSVocabStates) != nil
        if !dbVocabStates.isEmpty {
            vocabFSRSStates = dbVocabStates
            if hasLegacyVocabDefaults {
                UserDefaults.standard.removeObject(forKey: Self.keyFSRSVocabStates)
            }
        } else if hasLegacyVocabDefaults, !vocabFSRSStates.isEmpty {
            await databaseStore.upsertVocabFSRSStates(vocabFSRSStates)
            UserDefaults.standard.removeObject(forKey: Self.keyFSRSVocabStates)
        } else {
            vocabFSRSStates = [:]
            if hasLegacyVocabDefaults {
                UserDefaults.standard.removeObject(forKey: Self.keyFSRSVocabStates)
            }
        }

        let hasLegacyParamsDefaults = shouldPersistDefaults && UserDefaults.standard.data(forKey: Self.keyFSRS6Parameters) != nil
        if let dbParams {
            memoryManager.parameters = dbParams
            if hasLegacyParamsDefaults {
                UserDefaults.standard.removeObject(forKey: Self.keyFSRS6Parameters)
            }
        } else if hasLegacyParamsDefaults {
            await databaseStore.saveFSRSParameters(memoryManager.parameters)
            UserDefaults.standard.removeObject(forKey: Self.keyFSRS6Parameters)
        } else {
            memoryManager.parameters = .default
        }

        let hasLegacyPresetDefaults = shouldPersistDefaults && UserDefaults.standard.string(forKey: Self.keyParetoPreset) != nil
        isBootstrapping = true
        sspMMCTargetDays = dbTargetDays ?? SSPMMCController.defaultTargetStabilityDays
        if let dbPresetRaw, let preset = RetentionParetoPreset(rawValue: dbPresetRaw) {
            activeParetoPreset = preset
            if dbDeckPolicies["default"] == nil {
                memoryManager.setParetoPreset(preset)
            }
            if hasLegacyPresetDefaults {
                UserDefaults.standard.removeObject(forKey: Self.keyParetoPreset)
            }
        } else if hasLegacyPresetDefaults {
            await databaseStore.saveParetoPresetRaw(activeParetoPreset.rawValue)
            UserDefaults.standard.removeObject(forKey: Self.keyParetoPreset)
        } else {
            activeParetoPreset = dbDeckPolicies["default"]?.preset ?? .balanced
            if dbDeckPolicies["default"] == nil {
                memoryManager.setParetoPreset(.balanced)
            }
        }
        isBootstrapping = false

        let combinedExplicit = (vocabReviewLogs + memoryManager.reviewLogs).filter { !$0.isImplicitReview }
        lastCombinedFittedExplicitCount = combinedExplicit.count
        lastCombinedFitAttemptTransitions = memoryManager.parameters.parameterVersion == FSRSParameters.default.parameterVersion
            ? 0
            : FSRS6Optimizer.countValidTransitions(from: combinedExplicit, implicitLedger: combinedImplicitLedger)

        let hasMemoryPayload = !cards.isEmpty || !allLogs.isEmpty || !vocabFSRSStates.isEmpty || dbTargetDays != nil
        if shouldPersistDefaults || hasMemoryPayload {
            scheduleParetoProjectionRefresh()
            scheduleSSPMMCPolicyTableRefresh()
        }
    }

    /// 异步后台计算三材料组 SSP-MMC 策略表（低优先级 `.background`，绝不抢占阅读页预取 `.utility` 线程池）。
    public func scheduleSSPMMCPolicyTableRefresh() {
        policyTableRevision &+= 1
        let revision = policyTableRevision
        let parameters = memoryManager.parameters
        let targetDays = sspMMCTargetDays
        let combinedLogs = vocabReviewLogs + memoryManager.reviewLogs

        let task = Task.detached(priority: .background) { [weak self] in
            let table = SSPMMCController.solvePolicyTable(
                parameters: parameters,
                targetStabilityDays: targetDays,
                reviewLogs: combinedLogs
            )
            guard !Task.isCancelled else { return }
            await MainActor.run { [weak self] in
                guard let self, self.policyTableRevision == revision else { return }
                self.sspMMCPolicyTable = table
            }
        }
        policyTaskLock.withLock { existing in
            existing?.cancel()
            existing = task
        }
    }

    @discardableResult
    public func refreshSSPMMCPolicyTableNow() -> SSPMMCController.PolicyTable {
        policyTableRevision &+= 1
        policyTaskLock.withLock { existing in
            existing?.cancel()
            existing = nil
        }
        let table = SSPMMCController.solvePolicyTable(
            parameters: memoryManager.parameters,
            targetStabilityDays: sspMMCTargetDays,
            reviewLogs: vocabReviewLogs + memoryManager.reviewLogs
        )
        sspMMCPolicyTable = table
        return table
    }

    /// 异步后台计算 365 天帕累托留存预测，避免阻塞 @MainActor 启动与档位切换。
    public func scheduleParetoProjectionRefresh(dailyNewCards: Int = 15, now: Date = Date()) {
        paretoProjectionRevision &+= 1
        let revision = paretoProjectionRevision
        let parameters = currentFSRSParameters
        let existingCardCount = vocabFSRSStates.count + memoryManager.cards.count
        let combinedLogs = vocabReviewLogs + memoryManager.reviewLogs

        let task = Task.detached(priority: .utility) { [weak self] in
            let report = ParetoRetentionSimulator.simulate365Days(
                parameters: parameters,
                dailyNewCards: dailyNewCards,
                existingCardCount: existingCardCount,
                reviewLogs: combinedLogs,
                now: now
            )
            guard !Task.isCancelled else { return }
            await MainActor.run { [weak self] in
                guard let self, self.paretoProjectionRevision == revision else { return }
                self.paretoProjection = report
            }
        }
        paretoTaskLock.withLock { existing in
            existing?.cancel()
            existing = task
        }
    }

    @discardableResult
    public func refreshParetoProjection(dailyNewCards: Int = 15, now: Date = Date()) -> ParetoRetentionSimulator.SimulationReport {
        paretoProjectionRevision &+= 1
        paretoTaskLock.withLock { existing in
            existing?.cancel()
            existing = nil
        }
        let combinedLogs = vocabReviewLogs + memoryManager.reviewLogs
        let report = ParetoRetentionSimulator.simulate365Days(
            parameters: currentFSRSParameters,
            dailyNewCards: dailyNewCards,
            existingCardCount: vocabFSRSStates.count + memoryManager.cards.count,
            reviewLogs: combinedLogs,
            now: now
        )
        paretoProjection = report
        return report
    }

    public func acknowledgeVocabFatigueAndContinue() {
        vocabFatigueTracker.acknowledgeFatigueAndContinue()
    }

    public func fsrsState(for entryID: UUID) -> FSRSCardState {
        vocabFSRSStates[entryID] ?? FSRSCardState()
    }

    public func isGraduated(entryID: UUID) -> Bool {
        fsrsState(for: entryID).stability >= sspMMCTargetDays
    }

    public func graduationProgress(for entryID: UUID) -> Double {
        let s = fsrsState(for: entryID).stability
        if let table = sspMMCPolicyTable {
            return table.graduationProgress(stability: s)
        }
        guard s > 0 else { return 0.0 }
        if s >= sspMMCTargetDays { return 1.0 }
        let lo = log(SSPMMCController.minGridStability)
        let hi = log(max(1.0, sspMMCTargetDays))
        return min(0.99, max(0.0, (log(max(SSPMMCController.minGridStability, s)) - lo) / (hi - lo)))
    }

    public func leechHint(for entry: SavedDictionaryEntry) -> LeechInterventionHint? {
        guard let table = sspMMCPolicyTable, table.isConverged(for: .vocabularyTerm) else {
            return nil
        }
        return table.evaluateVocabularyLeech(for: entry, vocabStates: vocabFSRSStates)
    }

    /// 经由工作记忆控流 + 干扰打散 + 积压急救 + 疲劳熔断 + 英语短语多词打包提权生成生词复习队列。
    public func dueVocabularyEntries(
        from entries: [SavedDictionaryEntry],
        now: Date = Date()
    ) -> [SavedDictionaryEntry] {
        let sessionSnap = vocabFatigueTracker.effectiveSnapshot(asOf: now)

        let dueHorizon = now.addingTimeInterval(86400.0)
        var dueSoonWords = Set<String>()
        for entry in entries {
            let st = vocabFSRSStates[entry.id]
            let isDueSoon = (st == nil || st?.phase == .new || (st?.dueAt ?? now) <= dueHorizon)
            guard isDueSoon else { continue }
            let tokens = Self.extractVocabContentTokens(from: entry.wordOrPhrase)
            if tokens.count == 1 {
                dueSoonWords.insert(tokens[0])
            }
        }

        let entryByID = Dictionary(uniqueKeysWithValues: entries.map { ($0.id, $0) })
        let items: [WorkingMemoryLoadController.QueueItem] = entries.map { entry in
            let st = vocabFSRSStates[entry.id] ?? FSRSCardState(dueAt: entry.savedAt)
            let tokens = Self.extractVocabContentTokens(from: entry.wordOrPhrase)
            var boost = 0
            if tokens.count >= 2 && !dueSoonWords.isEmpty {
                let covered = Set(tokens).intersection(dueSoonWords).count
                if covered >= 2 {
                    boost = covered
                }
            }
            return WorkingMemoryLoadController.QueueItem(
                id: entry.id,
                title: entry.wordOrPhrase,
                materialKind: .vocabulary,
                fsrsState: st,
                priorityBoost: boost,
                tieBreakerDate: entry.savedAt
            )
        }

        let slotCap = WorkingMemoryLoadController.adaptiveSlotCap(from: vocabReviewLogs + memoryManager.reviewLogs)
        let ordered = WorkingMemoryLoadController.orderSessionQueue(
            allItems: items,
            parameters: currentFSRSParameters,
            targetStabilityDays: sspMMCTargetDays,
            fatigueState: sessionSnap.state,
            slotCap: slotCap,
            recentReviewedTitles: sessionSnap.recentReviewedTitles,
            consecutiveCorrectByCard: sessionSnap.consecutiveCorrectByCard,
            now: now
        )
        return ordered.compactMap { entryByID[$0.id] }
    }

    public func previewFSRSIntervalText(
        for entryID: UUID,
        rating: MemoryReviewRating,
        now: Date = Date()
    ) -> String {
        let outcome = FSRSScheduler.schedule(
            state: fsrsState(for: entryID),
            rating: rating,
            now: now,
            parameters: currentFSRSParameters,
            materialKind: .vocabulary,
            policyTable: useSSPMMCScheduling ? sspMMCPolicyTable : nil,
            dailyDueCounts: nil
        )
        let days = outcome.scheduledIntervalDays
        if days <= 0.0 || rating == .again {
            return "10 分钟"
        }
        let rounded = max(1, Int(days.rounded()))
        return "\(rounded) 天"
    }

    /// 极简二键生词复习入口（「忘了 / 记住」+ ARTS 响应时延融合 + 手写主动提取编码加成 + 词组→单词隐式传导）。
    @discardableResult
    public func reviewVocabularyEntryBinary(
        _ entryID: UUID,
        remembered: Bool,
        recallLatencyMs: Int?,
        hintLevelUsed: HintDisclosureLevel = .none,
        hadHandwrittenAttempt: Bool = false,
        allSavedEntries: [SavedDictionaryEntry] = [],
        now: Date = Date()
    ) -> (outcome: FSRSScheduleOutcome, decision: ARTSRatingMapper.MappingDecision) {
        let decision = ARTSRatingMapper.mapBinaryOutcome(
            remembered: remembered,
            rawLatencyMs: recallLatencyMs,
            hintLevelUsed: hintLevelUsed,
            hadHandwrittenAttempt: hadHandwrittenAttempt,
            materialKind: .vocabulary,
            historyLogs: vocabReviewLogs
        )
        lastVocabARTSDecision = decision
        let outcome = reviewVocabularyEntry(
            entryID,
            rating: decision.mappedRating,
            recallLatencyMs: decision.sanitizedLatencyMs,
            hintLevelUsed: hintLevelUsed,
            hadHandwrittenAttempt: hadHandwrittenAttempt,
            allSavedEntries: allSavedEntries,
            now: now
        )
        return (outcome, decision)
    }

    @discardableResult
    public func reviewVocabularyEntry(
        _ entryID: UUID,
        rating: MemoryReviewRating,
        recallLatencyMs: Int? = nil,
        hintLevelUsed: HintDisclosureLevel = .none,
        hadHandwrittenAttempt: Bool = false,
        allSavedEntries: [SavedDictionaryEntry] = [],
        now: Date = Date()
    ) -> FSRSScheduleOutcome {
        let params = currentFSRSParameters
        let handwrittenBonus = hadHandwrittenAttempt && hintLevelUsed == .none && rating.isRecallSuccess
        let otherDueDates = vocabFSRSStates.compactMap { pair -> Date? in
            guard pair.key != entryID, pair.value.phase == .review else { return nil }
            return pair.value.dueAt
        }
        let dailyDueCounts = FSRSScheduler.buildDailyDueCounts(dueDates: otherDueDates, now: now)
        let rtBaselines = WorkingMemoryLoadController.buildGroupRTBaselines(from: vocabReviewLogs + memoryManager.reviewLogs)

        let outcome = FSRSScheduler.schedule(
            state: fsrsState(for: entryID),
            rating: rating,
            now: now,
            parameters: params,
            materialKind: .vocabulary,
            policyTable: useSSPMMCScheduling ? sspMMCPolicyTable : nil,
            dailyDueCounts: dailyDueCounts,
            handwrittenActiveBonus: handwrittenBonus
        )
        vocabFSRSStates[entryID] = outcome.nextState
        vocabReviewedTodayCount += 1

        let log = ReviewTrainingLogRecord(
            cardID: entryID,
            cardRevision: 1,
            reviewedAt: now,
            trainingMode: preferBinaryReviewMode ? "binaryVocabRecall" : "vocabRecall",
            recalledSuccessfully: rating.isRecallSuccess,
            hintLevelUsed: hintLevelUsed,
            userRating: rating,
            hadHandwrittenAttempt: hadHandwrittenAttempt,
            actualElapsedDays: outcome.actualElapsedDays,
            scheduledNextDays: outcome.scheduledIntervalDays,
            algorithmVersion: FSRSScheduler.algorithmVersion,
            parameterVersion: params.parameterVersion,
            evaluatedDimension: .activeRecall,
            recallLatencyMs: recallLatencyMs,
            isImplicitReview: false,
            deckID: "vocab",
            materialKind: .vocabulary
        )
        vocabReviewLogs.insert(log, at: 0)

        let reviewedEntry = allSavedEntries.first(where: { $0.id == entryID })
        _ = vocabFatigueTracker.recordExplicitReview(
            cardID: entryID,
            title: reviewedEntry?.wordOrPhrase ?? "",
            materialGroup: .vocabularyTerm,
            recalledSuccessfully: rating.isRecallSuccess,
            predictedRetrievability: outcome.predictedRetrievabilityNow,
            recallLatencyMs: log.recallLatencyMs,
            baselines: rtBaselines,
            now: now
        )

        // M5 Phase 1a：生词复习日志异步持久化写入 SQLite memory_review_logs 表
        enqueueDBWrite { store in
            await store.appendReviewLog(log)
        }

        // 词组生词复习成功 -> 向生词本中已存在的组成单词注入 0.25–0.40 折扣稳定性并落盘隐式账本
        var dirtyIDs: [UUID] = [entryID]
        if rating.isRecallSuccess, let reviewedEntry {
            let (propagatedIDs, newImplicitEntries) = propagateVocabPhraseToWords(
                reviewedEntry: reviewedEntry,
                allEntries: allSavedEntries,
                hintLevelUsed: hintLevelUsed,
                hadHandwrittenAttempt: hadHandwrittenAttempt,
                now: now
            )
            dirtyIDs.append(contentsOf: propagatedIDs)
            if !newImplicitEntries.isEmpty {
                enqueueDBWrite { store in
                    await store.appendImplicitReviewEntries(newImplicitEntries)
                }
            }
        }

        persistVocabStatesBatch(dirtyIDs)
        scheduleVocabBackgroundPersonalFitIfNeeded()
        return outcome
    }

    /// 有效转移数达到门槛（>= 400 且较上次尝试增长 >= 20%）后在后台静默执行门控 FSRS-6 个人权重拟合。
    public func scheduleVocabBackgroundPersonalFitIfNeeded() {
        guard autoPersonalFitEnabled else { return }
        let combinedExplicit = (vocabReviewLogs + memoryManager.reviewLogs).filter { !$0.isImplicitReview }
        guard combinedExplicit.count >= FSRS6Optimizer.minimumEvaluatedTransitions else { return }
        let implicitSnapshot = combinedImplicitLedger
        let validTransitions = FSRS6Optimizer.countValidTransitions(from: combinedExplicit, implicitLedger: implicitSnapshot)
        guard FSRS6Optimizer.shouldAttemptRefit(
            currentValidTransitions: validTransitions,
            lastAttemptValidTransitions: lastCombinedFitAttemptTransitions
        ) else {
            return
        }
        lastCombinedFittedExplicitCount = combinedExplicit.count
        lastCombinedFitAttemptTransitions = validTransitions
        let snapshotLogs = combinedExplicit
        let initialParams = memoryManager.parameters

        let newTask = Task.detached(priority: .utility) { [weak self] in
            let report = FSRS6Optimizer.fitPersonalParameters(
                logs: snapshotLogs,
                implicitLedger: implicitSnapshot,
                initialParameters: initialParams
            )
            guard !Task.isCancelled else { return }
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.memoryManager.applyOptimizationReport(report, explicitLogCount: snapshotLogs.count)
                if report.adoptedPersonalWeights {
                    self.persistFSRSParametersAndPreset()
                    self.scheduleParetoProjectionRefresh()
                    self.scheduleSSPMMCPolicyTableRefresh()
                }
            }
        }
        vocabFitTaskLock.withLock { existing in
            existing?.cancel()
            existing = newTask
        }
    }

    /// 手动立即执行端侧 FSRS-6 门控个人权重拟合（汇总生词复习与全知识卡片日志及双隐式账本）。
    @discardableResult
    public func runPersonalFitNow() -> FSRS6Optimizer.OptimizationReport {
        let combinedExplicit = (vocabReviewLogs + memoryManager.reviewLogs).filter { !$0.isImplicitReview }
        let report = FSRS6Optimizer.fitPersonalParameters(
            logs: combinedExplicit,
            implicitLedger: combinedImplicitLedger,
            initialParameters: memoryManager.parameters
        )
        lastCombinedFittedExplicitCount = combinedExplicit.count
        lastCombinedFitAttemptTransitions = report.evaluatedTransitions
        memoryManager.applyOptimizationReport(report, explicitLogCount: combinedExplicit.count)
        if report.adoptedPersonalWeights {
            persistFSRSParametersAndPreset()
            scheduleParetoProjectionRefresh()
            scheduleSSPMMCPolicyTableRefresh()
        }
        return report
    }

    /// 阅读态检测到页内出现到期生词且用户流畅停留未查词 -> 注入 0.15 保守隐式巩固（不跳过到期）并落盘隐式账本。
    @discardableResult
    public func recordFluentVocabReadingExposure(
        allEntries: [SavedDictionaryEntry],
        visibleTokens: Set<String>,
        lookedUpWords: Set<String>,
        dwellSeconds: TimeInterval,
        now: Date = Date()
    ) -> [ImplicitReviewLedgerEntry] {
        guard dwellSeconds >= 6.0, !visibleTokens.isEmpty else { return [] }
        let lowerVis = Set(visibleTokens.map { $0.lowercased() })
        let lowerLook = Set(lookedUpWords.map { $0.lowercased() })
        var added: [ImplicitReviewLedgerEntry] = []

        for entry in allEntries {
            let word = entry.wordOrPhrase.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !word.contains(" "), word.count >= 2,
                  lowerVis.contains(word), !lowerLook.contains(word),
                  var st = vocabFSRSStates[entry.id],
                  st.stability > 0.0,
                  st.phase == .review,
                  st.dueAt <= now.addingTimeInterval(86400.0) else {
                continue
            }
            if let prev = lastVocabImplicitAt[entry.id], now.timeIntervalSince(prev) < 86400.0 {
                continue
            }
            let oldS = st.stability
            let newS = oldS * 1.15
            st.stability = newS
            if st.dueAt > now {
                st.dueAt = st.dueAt.addingTimeInterval(max(0.25, (newS - oldS) * 0.5) * 86400.0)
            }
            vocabFSRSStates[entry.id] = st
            lastVocabImplicitAt[entry.id] = now

            let ledgerEntry = ImplicitReviewLedgerEntry(
                timestamp: now,
                channel: .fluentReadingExposure,
                targetCardID: entry.id,
                targetTitle: entry.wordOrPhrase,
                discountFactor: 0.15,
                stabilityBefore: oldS,
                stabilityAfter: newS,
                note: "阅读态流畅停留 \(Int(dwellSeconds))s 未查词隐式巩固"
            )
            vocabImplicitLedger.insert(ledgerEntry, at: 0)
            added.append(ledgerEntry)
        }
        if !added.isEmpty {
            let entriesToPersist = added
            persistVocabStatesBatch(entriesToPersist.map(\.targetCardID))
            enqueueDBWrite { store in
                await store.appendImplicitReviewEntries(entriesToPersist)
            }
        }
        return added
    }

    private func propagateVocabPhraseToWords(
        reviewedEntry: SavedDictionaryEntry,
        allEntries: [SavedDictionaryEntry],
        hintLevelUsed: HintDisclosureLevel,
        hadHandwrittenAttempt: Bool,
        now: Date
    ) -> (updatedIDs: [UUID], ledgerEntries: [ImplicitReviewLedgerEntry]) {
        let tokens = Self.extractVocabContentTokens(from: reviewedEntry.wordOrPhrase)
        guard tokens.count >= 2 else { return ([], []) }

        let discount = (hadHandwrittenAttempt && hintLevelUsed == .none) ? 0.40 : (hintLevelUsed == .none ? 0.32 : 0.25)
        let tokenSet = Set(tokens)
        let params = currentFSRSParameters
        var updatedIDs: [UUID] = []
        var addedLedger: [ImplicitReviewLedgerEntry] = []

        for entry in allEntries where entry.id != reviewedEntry.id {
            let clean = entry.wordOrPhrase.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !clean.contains(" "), tokenSet.contains(clean),
                  var st = vocabFSRSStates[entry.id],
                  st.stability > 0.0,
                  st.phase == .review else {
                continue
            }
            let oldS = st.stability
            let hypothetical = FSRSScheduler.schedule(state: st, rating: .good, now: now, parameters: params)
            let delta = min(oldS * 0.35, max(oldS * 0.06, max(0.0, hypothetical.nextState.stability - oldS) * discount))
            guard delta > 0.01 else { continue }
            st.stability = oldS + delta
            vocabFSRSStates[entry.id] = st
            updatedIDs.append(entry.id)

            let ledgerEntry = ImplicitReviewLedgerEntry(
                timestamp: now,
                channel: .phraseToWord,
                sourceCardID: reviewedEntry.id,
                targetCardID: entry.id,
                targetTitle: entry.wordOrPhrase,
                discountFactor: discount,
                stabilityBefore: oldS,
                stabilityAfter: st.stability,
                note: "短语「\(reviewedEntry.wordOrPhrase)」回忆成功传导"
            )
            vocabImplicitLedger.insert(ledgerEntry, at: 0)
            addedLedger.append(ledgerEntry)
        }
        return (updatedIDs, addedLedger)
    }

    private static let vocabStopWords: Set<String> = [
        "a", "an", "the", "of", "to", "in", "on", "at", "by", "for", "with", "into", "up", "out", "and", "or"
    ]

    private static func extractVocabContentTokens(from text: String) -> [String] {
        text.lowercased()
            .split(whereSeparator: { !($0.isLetter || $0 == "-" || $0 == "'") })
            .map(String.init)
            .filter { $0.count >= 2 && !vocabStopWords.contains($0) }
    }

    private func persistVocabStatesBatch(_ entryIDs: [UUID]) {
        guard !entryIDs.isEmpty else { return }
        if databaseStore != nil {
            var batch: [UUID: FSRSCardState] = [:]
            batch.reserveCapacity(entryIDs.count)
            for id in entryIDs {
                if let state = vocabFSRSStates[id] {
                    batch[id] = state
                }
            }
            guard !batch.isEmpty else { return }
            let immutableBatch = batch
            enqueueDBWrite { store in
                await store.upsertVocabFSRSStates(immutableBatch)
            }
            return
        }
        persistVocabFSRSStates()
    }

    private func persistFSRSParametersAndPreset() {
        if databaseStore != nil {
            let params = memoryManager.parameters
            let presetRaw = activeParetoPreset.rawValue
            let policies = memoryManager.deckPolicies
            let targetDays = sspMMCTargetDays
            enqueueDBWrite { store in
                await store.saveFSRSParameters(params)
                await store.saveParetoPresetRaw(presetRaw)
                await store.saveDeckPolicies(policies)
                await store.saveSSPMMCTargetDays(targetDays)
            }
            return
        }
        guard shouldPersistDefaults else { return }
        if let pData = try? JSONEncoder().encode(memoryManager.parameters) {
            UserDefaults.standard.set(pData, forKey: Self.keyFSRS6Parameters)
        }
        UserDefaults.standard.set(activeParetoPreset.rawValue, forKey: Self.keyParetoPreset)
    }

    public func persistVocabFSRSStates() {
        if databaseStore != nil {
            let snapshotStates = vocabFSRSStates
            let params = memoryManager.parameters
            let presetRaw = activeParetoPreset.rawValue
            let policies = memoryManager.deckPolicies
            let targetDays = sspMMCTargetDays
            enqueueDBWrite { store in
                await store.upsertVocabFSRSStates(snapshotStates)
                await store.saveFSRSParameters(params)
                await store.saveParetoPresetRaw(presetRaw)
                await store.saveDeckPolicies(policies)
                await store.saveSSPMMCTargetDays(targetDays)
            }
            return
        }
        guard shouldPersistDefaults else { return }
        let rawMap = Dictionary(uniqueKeysWithValues: vocabFSRSStates.map { ($0.key.uuidString, $0.value) })
        if let data = try? JSONEncoder().encode(rawMap) {
            UserDefaults.standard.set(data, forKey: Self.keyFSRSVocabStates)
        }
        if let pData = try? JSONEncoder().encode(memoryManager.parameters) {
            UserDefaults.standard.set(pData, forKey: Self.keyFSRS6Parameters)
        }
        UserDefaults.standard.set(activeParetoPreset.rawValue, forKey: Self.keyParetoPreset)
    }
}
