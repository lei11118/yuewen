import Foundation
import Observation
import os

/// P1 统一记忆舱条目：将个人生词本与全知识卡片（定理/推导/概念/原页自由遮挡）收口至同一复习流。
public enum UnifiedReviewItem: Identifiable, Hashable, Sendable {
    case vocabulary(SavedDictionaryEntry)
    case knowledgeCard(MemoryCardRecord, occlusion: FreeOcclusionMask?)

    public var id: UUID {
        switch self {
        case .vocabulary(let entry): return entry.id
        case .knowledgeCard(let card, _): return card.id
        }
    }

    public var title: String {
        switch self {
        case .vocabulary(let entry): return entry.wordOrPhrase
        case .knowledgeCard(let card, _): return card.title
        }
    }

    public var materialKind: MemoryMaterialKind {
        switch self {
        case .vocabulary: return .vocabulary
        case .knowledgeCard(let card, _): return card.materialKind
        }
    }

    public var isVocabulary: Bool {
        if case .vocabulary = self { return true }
        return false
    }

    public var isOcclusion: Bool {
        if case .knowledgeCard(let card, let mask) = self {
            return card.materialKind == .visualOcclusion || mask != nil
        }
        return false
    }

    public var documentFingerprint: String? {
        switch self {
        case .vocabulary(let entry):
            return entry.documentFingerprint.isEmpty ? nil : entry.documentFingerprint
        case .knowledgeCard(let card, let mask):
            if let fp = mask?.documentFingerprint, !fp.isEmpty { return fp }
            if let fp = card.sourceSnapshot?.documentFingerprint, !fp.isEmpty { return fp }
            return nil
        }
    }

    public var pageIndex: Int? {
        switch self {
        case .vocabulary(let entry):
            return entry.documentFingerprint.isEmpty ? nil : entry.pageIndex
        case .knowledgeCard(let card, let mask):
            return mask?.pageIndex ?? card.sourceSnapshot?.pageIndex
        }
    }
}

/// M4/M5/M6 统一记忆会话状态机：
/// - 统一 SQLite 数据闭环：生词与全知识卡共用同一工作记忆槽位池、同一疲劳熔断器与单步无损撤销（Undo）；
/// - 帕累托三档（省时/均衡/冲刺）通过遗忘惩罚权重 β 与 SSP-MMC 策略表实时联动，消除 UI 语义冲突；
/// - 词组 FIRe 传导正确推迟 `dueAt` 并施加 `R < 0.93` 节流阀；
/// - 双时钟分离纯检索耗时 `recallLatencyMs` 与完整交互耗时 `totalInteractionMs`。
@MainActor
@Observable
public final class MemorySession {
    private enum SingleStepUndoPayload {
        case vocabulary(
            primaryEntryID: UUID,
            previousPrimaryState: FSRSCardState?,
            previousPropagatedStates: [UUID: FSRSCardState],
            createdLogID: UUID,
            createdImplicitIDs: [UUID],
            previousVocabReviewedToday: Int,
            previousFatigueTracker: WorkingMemoryLoadController.SessionFatigueTracker
        )
        case knowledgeCard(
            artifacts: MemoryManager.ReviewCommitArtifacts,
            previousKnowledgeReviewedToday: Int
        )
    }

    public let memoryManager: MemoryManager
    public private(set) var vocabFSRSStates: [UUID: FSRSCardState] = [:]
    public private(set) var vocabReviewLogs: [ReviewTrainingLogRecord] = []
    public private(set) var vocabImplicitLedger: [ImplicitReviewLedgerEntry] = []
    public private(set) var vocabReviewedTodayCount: Int = 0
    public private(set) var knowledgeReviewedTodayCount: Int = 0
    public var totalReviewedTodayCount: Int {
        vocabReviewedTodayCount + knowledgeReviewedTodayCount
    }
    public var activeParetoPreset: RetentionParetoPreset = .balanced {
        didSet {
            memoryManager.setParetoPreset(activeParetoPreset)
            if !isBootstrapping {
                persistFSRSParametersAndPreset()
                scheduleParetoProjectionRefresh()
                scheduleSSPMMCPolicyTableRefresh()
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
    public private(set) var lastVocabARTSDecision: ARTSRatingMapper.MappingDecision?
    public private(set) var canUndoLastReview: Bool = false
    public private(set) var lastMicroFeedbackMessage: String?

    /// 生词与全知识卡片共享同一套 `memoryManager.fatigueTracker`，切卡种绝不归零疲劳窗口与槽位。
    public var vocabFatigueTracker: WorkingMemoryLoadController.SessionFatigueTracker {
        memoryManager.fatigueTracker
    }

    public var vocabFatigueState: MemorySessionFatigueState {
        memoryManager.fatigueState
    }

    public var unifiedFatigueState: MemorySessionFatigueState {
        memoryManager.fatigueState
    }

    public func unifiedFatigueState(asOf now: Date) -> MemorySessionFatigueState {
        memoryManager.fatigueTracker.effectiveSnapshot(asOf: now).state
    }

    private var lastUndoPayload: SingleStepUndoPayload? {
        didSet {
            canUndoLastReview = (lastUndoPayload != nil)
        }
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
        databaseStore: UserDatabaseStore? = nil,
        shouldPersistDefaults: Bool = true
    ) {
        self.memoryManager = memoryManager
        self.databaseStore = databaseStore
        self.shouldPersistDefaults = shouldPersistDefaults
        // 由 MemorySession 统一托管全量合并日志（生词 + 全知识卡）的门控拟合与 SQLite 落盘，
        // 关闭底层 MemoryManager 局部自动拟合，彻底消除双拟合并发竞争与未持久化覆盖。
        self.memoryManager.autoPersonalFitEnabled = false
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

    /// 经由同一串行 SQLite 队列持久化新创建的知识卡与原页遮挡掩膜，消除“建卡后立即复习”的并发写盘乱序竞态。
    public func persistCreatedCard(_ card: MemoryCardRecord, occlusion: FreeOcclusionMask? = nil) {
        enqueueDBWrite { store in
            if let occlusion {
                await store.upsertOcclusion(occlusion)
            }
            await store.upsertMemoryCard(card)
        }
    }

    /// 删除个人生词条目时同步清理孤儿 FSRS 状态并安全失效指向该词条的待撤销快照，防止 Undo 复活孤儿数据。
    public func handleDeletedVocabularyEntry(id: UUID) {
        let hadState = (vocabFSRSStates.removeValue(forKey: id) != nil)
        lastVocabImplicitAt.removeValue(forKey: id)
        if case .vocabulary(let primaryID, _, let prevPropagated, _, _, _, _) = lastUndoPayload,
           primaryID == id || prevPropagated[id] != nil {
            lastUndoPayload = nil
            lastVocabARTSDecision = nil
        }
        if hadState || databaseStore != nil {
            enqueueDBWrite { store in
                await store.deleteVocabFSRSState(for: id)
            }
        }
    }

    /// 删除全知识卡片时同步清理 SQLite 与关联遮挡，并安全失效引用该卡片的待撤销快照，防止 Undo 僵尸复活。
    public func handleDeletedKnowledgeCard(id: UUID) {
        let linkedOcclusionIDs = memoryManager.occlusions
            .filter { $0.linkedCardID == id }
            .map(\.id)
        memoryManager.deleteCard(id: id)
        if case .knowledgeCard(let artifacts, _) = lastUndoPayload {
            let referencesCard = artifacts.previousCard.id == id
                || artifacts.previousAffectedOtherCards.contains(where: { $0.id == id })
            if referencesCard {
                lastUndoPayload = nil
                lastVocabARTSDecision = nil
            }
        }
        enqueueDBWrite { store in
            await store.deleteMemoryCard(id: id)
            for maskID in linkedOcclusionIDs {
                await store.deleteOcclusion(id: maskID)
            }
        }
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
        knowledgeReviewedTodayCount = cardLogs.filter {
            !$0.isImplicitReview && Calendar.current.isDateInToday($0.reviewedAt)
        }.count
        lastUndoPayload = nil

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

    /// 异步后台计算三材料组 ACT-R SSP-MMC 策略表（携带当前帕累托三档 β，低优先级 `.background`，绝不抢占阅读预取）。
    public func scheduleSSPMMCPolicyTableRefresh() {
        policyTableRevision &+= 1
        let revision = policyTableRevision
        let parameters = memoryManager.parameters
        let targetDays = sspMMCTargetDays
        let preset = activeParetoPreset
        let combinedLogs = vocabReviewLogs + memoryManager.reviewLogs

        let task = Task.detached(priority: .background) { [weak self] in
            let table = SSPMMCController.solvePolicyTable(
                parameters: parameters,
                targetStabilityDays: targetDays,
                reviewLogs: combinedLogs,
                paretoPreset: preset
            )
            guard !Task.isCancelled else { return }
            await MainActor.run { [weak self] in
                guard let self, self.policyTableRevision == revision else { return }
                self.sspMMCPolicyTable = table
                self.memoryManager.setResolvedPolicyTable(table)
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
            reviewLogs: vocabReviewLogs + memoryManager.reviewLogs,
            paretoPreset: activeParetoPreset
        )
        sspMMCPolicyTable = table
        memoryManager.setResolvedPolicyTable(table)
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
        memoryManager.acknowledgeFatigueAndContinue()
    }

    public func fsrsState(for entryID: UUID) -> FSRSCardState {
        vocabFSRSStates[entryID] ?? FSRSCardState()
    }

    public func fsrsState(for item: UnifiedReviewItem) -> FSRSCardState {
        switch item {
        case .vocabulary(let entry):
            return fsrsState(for: entry.id)
        case .knowledgeCard(let card, _):
            return memoryManager.cards.first(where: { $0.id == card.id })?.fsrsState ?? card.fsrsState
        }
    }

    public func isGraduated(entryID: UUID) -> Bool {
        fsrsState(for: entryID).stability >= sspMMCTargetDays
    }

    public func isGraduated(item: UnifiedReviewItem) -> Bool {
        fsrsState(for: item).stability >= sspMMCTargetDays
    }

    public func graduationProgress(forStability stability: Double) -> Double {
        if let table = sspMMCPolicyTable {
            return table.graduationProgress(stability: stability)
        }
        guard stability > 0 else { return 0.0 }
        if stability >= sspMMCTargetDays { return 1.0 }
        let lo = log(SSPMMCController.minGridStability)
        let hi = log(max(1.0, sspMMCTargetDays))
        return min(0.99, max(0.0, (log(max(SSPMMCController.minGridStability, stability)) - lo) / (hi - lo)))
    }

    public func graduationProgress(for entryID: UUID) -> Double {
        graduationProgress(forStability: fsrsState(for: entryID).stability)
    }

    public func graduationProgress(for item: UnifiedReviewItem) -> Double {
        graduationProgress(forStability: fsrsState(for: item).stability)
    }

    public func leechHint(for entry: SavedDictionaryEntry) -> LeechInterventionHint? {
        guard let table = sspMMCPolicyTable, table.isConverged(for: .vocabularyTerm) else {
            return nil
        }
        return table.evaluateVocabularyLeech(for: entry, vocabStates: vocabFSRSStates)
    }

    public func leechHint(for item: UnifiedReviewItem) -> LeechInterventionHint? {
        switch item {
        case .vocabulary(let entry):
            return leechHint(for: entry)
        case .knowledgeCard(let card, _):
            return memoryManager.leechHint(for: card)
        }
    }

    /// 统一记忆舱校准与节能统计（预测 vs 真实留存率曲线、个人 w20 对比全局均值、FIRe + SSP-MMC 累计节省时间）。
    public func calibrationSummary(now: Date = Date()) -> PersonalMemoryCalibrationSummary {
        let combinedLogs = vocabReviewLogs + memoryManager.reviewLogs
        let examDays = memoryManager.activeExamSprintPlan(asOf: now)?.daysUntilExam
        return SSPMMCController.computeCalibrationSummary(
            logs: combinedLogs,
            implicitLedger: combinedImplicitLedger,
            parameters: currentFSRSParameters,
            policyTable: sspMMCPolicyTable ?? memoryManager.policyTable,
            activeExamSprintDaysLeft: examDays
        )
    }

    /// 轻量 O(N) 待复习角标计数（零 Levenshtein 打散与考前仿真开销，供首页/抽屉徽章 120Hz 渲染无负担读取）。
    public func quickDueCount(
        from entries: [SavedDictionaryEntry],
        now: Date = Date()
    ) -> Int {
        var count = 0
        for entry in entries {
            let st = vocabFSRSStates[entry.id]
            if st == nil || st?.phase == .new || (st?.dueAt ?? now) <= now {
                count += 1
            }
        }
        for card in memoryManager.cards {
            if let buried = card.buriedUntil, buried > now { continue }
            if card.fsrsState.phase == .new || card.fsrsState.dueAt <= now {
                count += 1
            }
        }
        return count
    }

    /// P1 统一记忆舱出题队列：将个人生词本与全知识卡片（定理/推导/概念/原页遮挡）合并送入同一套
    /// `WorkingMemoryLoadController`（共享活跃槽位上限、前摄干扰打散、积压急救与疲劳熔断），再按顶部筛选范围过滤。
    public func unifiedDueQueue(
        from entries: [SavedDictionaryEntry],
        filter: UnifiedMemoryFilterScope = .all,
        includeAheadWhenEmpty: Bool = false,
        now: Date = Date()
    ) -> [UnifiedReviewItem] {
        let sessionSnap = memoryManager.fatigueTracker.effectiveSnapshot(asOf: now)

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
        for card in memoryManager.cards {
            guard card.materialKind == .vocabulary || card.materialKind == .term else { continue }
            guard card.fsrsState.phase == .new || card.fsrsState.dueAt <= dueHorizon else { continue }
            let tokens = Self.extractVocabContentTokens(from: card.title)
            if tokens.count == 1 {
                dueSoonWords.insert(tokens[0])
            }
        }

        var itemMap: [UUID: UnifiedReviewItem] = [:]
        var queueItems: [WorkingMemoryLoadController.QueueItem] = []
        queueItems.reserveCapacity(entries.count + memoryManager.cards.count)

        for entry in entries {
            let st = vocabFSRSStates[entry.id] ?? FSRSCardState(dueAt: entry.savedAt)
            let tokens = Self.extractVocabContentTokens(from: entry.wordOrPhrase)
            var boost = 0
            if tokens.count >= 2 && !dueSoonWords.isEmpty {
                let covered = Set(tokens).intersection(dueSoonWords).count
                if covered >= 2 {
                    boost = covered
                }
            }
            itemMap[entry.id] = .vocabulary(entry)
            queueItems.append(WorkingMemoryLoadController.QueueItem(
                id: entry.id,
                title: entry.wordOrPhrase,
                materialKind: .vocabulary,
                fsrsState: st,
                priorityBoost: boost,
                tieBreakerDate: entry.savedAt
            ))
        }

        let examPlan = memoryManager.activeExamSprintPlan(asOf: now)
        let examUrgencyRank: [UUID: Int] = {
            guard let plan = examPlan else { return [:] }
            var map: [UUID: Int] = [:]
            let topN = min(plan.todayPriorityOrder.count, plan.dailyReviewBudget)
            for (rank, cid) in plan.todayPriorityOrder.prefix(topN).enumerated() {
                if (plan.urgencyScoreByCard[cid] ?? 0.0) > 1e-4 {
                    map[cid] = max(1, 10 - (rank * 9 / max(1, topN)))
                }
            }
            return map
        }()

        for card in memoryManager.cards {
            let mask = memoryManager.occlusionMask(forCardID: card.id)
            itemMap[card.id] = .knowledgeCard(card, occlusion: mask)
            let tokens = Self.extractVocabContentTokens(from: card.title)
            var boost = memoryManager.diagnosticPriorityBoosts[card.id] ?? 0
            if tokens.count >= 2 && !dueSoonWords.isEmpty {
                let covered = Set(tokens).intersection(dueSoonWords).count
                if covered >= 2 {
                    boost = max(boost, covered)
                }
            }
            if let examBoost = examUrgencyRank[card.id] {
                boost += examBoost
            }
            queueItems.append(WorkingMemoryLoadController.QueueItem(
                id: card.id,
                title: card.title,
                materialKind: card.materialKind,
                fsrsState: card.fsrsState,
                siblingGroupKey: card.siblingGroupKey,
                buriedUntil: card.buriedUntil,
                priorityBoost: boost,
                tieBreakerDate: card.createdAt
            ))
        }

        let slotCap = WorkingMemoryLoadController.adaptiveSlotCap(from: vocabReviewLogs + memoryManager.reviewLogs)
        let ordered = WorkingMemoryLoadController.orderSessionQueue(
            allItems: queueItems,
            parameters: currentFSRSParameters,
            targetStabilityDays: sspMMCTargetDays,
            fatigueState: sessionSnap.state,
            slotCap: slotCap,
            recentReviewedTitles: sessionSnap.recentReviewedTitles,
            consecutiveCorrectByCard: sessionSnap.consecutiveCorrectByCard,
            now: now
        )

        func matchesFilter(_ item: UnifiedReviewItem) -> Bool {
            switch filter {
            case .all: return true
            case .vocabularyOnly: return item.isVocabulary
            case .knowledgeAndOcclusion: return !item.isVocabulary
            }
        }

        let filteredDue = ordered.compactMap { itemMap[$0.id] }.filter(matchesFilter)
        if !filteredDue.isEmpty || !includeAheadWhenEmpty {
            return filteredDue
        }

        var ahead: [UnifiedReviewItem] = []
        for entry in entries {
            let item = UnifiedReviewItem.vocabulary(entry)
            if matchesFilter(item) { ahead.append(item) }
        }
        for card in memoryManager.cards {
            let item = UnifiedReviewItem.knowledgeCard(card, occlusion: memoryManager.occlusionMask(forCardID: card.id))
            if matchesFilter(item) { ahead.append(item) }
        }
        return ahead.sorted { fsrsState(for: $0).dueAt < fsrsState(for: $1).dueAt }
    }

    /// 经由工作记忆控流 + 干扰打散 + 积压急救 + 疲劳熔断 + 英语短语多词打包提权生成生词复习队列。
    public func dueVocabularyEntries(
        from entries: [SavedDictionaryEntry],
        now: Date = Date()
    ) -> [SavedDictionaryEntry] {
        let sessionSnap = memoryManager.fatigueTracker.effectiveSnapshot(asOf: now)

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
        return FSRSScheduler.formatIntervalText(outcome: outcome, now: now)
    }

    public func previewFSRSIntervalText(
        for item: UnifiedReviewItem,
        rating: MemoryReviewRating,
        now: Date = Date()
    ) -> String {
        switch item {
        case .vocabulary(let entry):
            return previewFSRSIntervalText(for: entry.id, rating: rating, now: now)
        case .knowledgeCard(let card, _):
            let params = memoryManager.effectiveParameters(forDeck: card.deckID, asOf: now)
            let outcome = FSRSScheduler.schedule(
                state: fsrsState(for: item),
                rating: rating,
                now: now,
                parameters: params,
                materialKind: card.materialKind,
                policyTable: useSSPMMCScheduling ? (sspMMCPolicyTable ?? memoryManager.policyTable) : nil,
                dailyDueCounts: nil
            )
            return FSRSScheduler.formatIntervalText(outcome: outcome, now: now)
        }
    }

    /// 极简二键生词复习入口（「忘了 / 记住」+ ARTS 响应时延融合 + 连续难度微调 + 双时钟分离 + 词组→单词隐式传导）。
    @discardableResult
    public func reviewVocabularyEntryBinary(
        _ entryID: UUID,
        remembered: Bool,
        recallLatencyMs: Int?,
        totalInteractionMs: Int? = nil,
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
            totalInteractionMs: totalInteractionMs,
            hintLevelUsed: hintLevelUsed,
            hadHandwrittenAttempt: hadHandwrittenAttempt,
            isBinarySynthesizedRating: true,
            continuousDifficultyAdjustment: decision.continuousDifficultyDelta,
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
        totalInteractionMs: Int? = nil,
        hintLevelUsed: HintDisclosureLevel = .none,
        hadHandwrittenAttempt: Bool = false,
        isBinarySynthesizedRating: Bool = false,
        continuousDifficultyAdjustment: Double = 0.0,
        allSavedEntries: [SavedDictionaryEntry] = [],
        now: Date = Date()
    ) -> FSRSScheduleOutcome {
        let previousPrimaryState = vocabFSRSStates[entryID]
        let previousReviewedCount = vocabReviewedTodayCount
        let previousFatigue = memoryManager.fatigueTracker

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
            handwrittenActiveBonus: handwrittenBonus,
            continuousDifficultyAdjustment: continuousDifficultyAdjustment
        )
        vocabFSRSStates[entryID] = outcome.nextState
        vocabReviewedTodayCount += 1

        let log = ReviewTrainingLogRecord(
            cardID: entryID,
            cardRevision: 1,
            reviewedAt: now,
            trainingMode: isBinarySynthesizedRating ? "binaryVocabRecall" : "vocabRecall",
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
            totalInteractionMs: totalInteractionMs ?? recallLatencyMs,
            predictedRetrievability: outcome.actualElapsedDays > 0.001 ? outcome.predictedRetrievabilityNow : nil,
            isBinarySynthesizedRating: isBinarySynthesizedRating,
            isImplicitReview: false,
            deckID: "vocab",
            materialKind: .vocabulary
        )
        vocabReviewLogs.insert(log, at: 0)

        let reviewedEntry = allSavedEntries.first(where: { $0.id == entryID })
        _ = memoryManager.recordExternalFatigueReview(
            cardID: entryID,
            title: reviewedEntry?.wordOrPhrase ?? "",
            materialGroup: .vocabularyTerm,
            recalledSuccessfully: rating.isRecallSuccess,
            predictedRetrievability: outcome.predictedRetrievabilityNow,
            recallLatencyMs: log.recallLatencyMs,
            baselines: rtBaselines,
            now: now
        )

        enqueueDBWrite { store in
            await store.appendReviewLog(log)
        }

        // 词组生词复习成功 -> 向生词本中已存在的组成单词注入 0.25–0.40 折扣稳定性（含 R < 0.93 节流与 dueAt 顺延）
        var dirtyIDs: [UUID] = [entryID]
        var previousPropagated: [UUID: FSRSCardState] = [:]
        var createdImplicitIDs: [UUID] = []
        if rating.isRecallSuccess, let reviewedEntry {
            let prop = propagateVocabPhraseToWords(
                reviewedEntry: reviewedEntry,
                allEntries: allSavedEntries,
                hintLevelUsed: hintLevelUsed,
                hadHandwrittenAttempt: hadHandwrittenAttempt,
                now: now
            )
            dirtyIDs.append(contentsOf: prop.updatedIDs)
            previousPropagated = prop.previousStates
            createdImplicitIDs = prop.ledgerEntries.map(\.id)
            if !prop.ledgerEntries.isEmpty {
                let entriesToPersist = prop.ledgerEntries
                enqueueDBWrite { store in
                    await store.appendImplicitReviewEntries(entriesToPersist)
                }
            }
        }

        lastUndoPayload = .vocabulary(
            primaryEntryID: entryID,
            previousPrimaryState: previousPrimaryState,
            previousPropagatedStates: previousPropagated,
            createdLogID: log.id,
            createdImplicitIDs: createdImplicitIDs,
            previousVocabReviewedToday: previousReviewedCount,
            previousFatigueTracker: previousFatigue
        )
        lastMicroFeedbackMessage = buildMicroFeedbackText(outcome: outcome, now: now)

        persistVocabStatesBatch(dirtyIDs)
        scheduleVocabBackgroundPersonalFitIfNeeded()
        return outcome
    }

    /// 统一记忆舱：全知识卡片（概念/定理/公式推导/原页遮挡）二键极简复习入口（支持单步 Undo 与双时钟）。
    @discardableResult
    public func reviewKnowledgeCardBinary(
        _ cardID: UUID,
        remembered: Bool,
        recallLatencyMs: Int?,
        totalInteractionMs: Int? = nil,
        hintLevelUsed: HintDisclosureLevel = .none,
        hadHandwrittenAttempt: Bool = false,
        now: Date = Date()
    ) -> (outcome: FSRSScheduleOutcome, decision: ARTSRatingMapper.MappingDecision)? {
        guard let card = memoryManager.cards.first(where: { $0.id == cardID }) else { return nil }
        let decision = ARTSRatingMapper.mapBinaryOutcome(
            remembered: remembered,
            rawLatencyMs: recallLatencyMs,
            hintLevelUsed: hintLevelUsed,
            hadHandwrittenAttempt: hadHandwrittenAttempt,
            materialKind: card.materialKind,
            historyLogs: vocabReviewLogs + memoryManager.reviewLogs
        )
        lastVocabARTSDecision = decision
        guard let outcome = reviewKnowledgeCard(
            cardID,
            rating: decision.mappedRating,
            recallLatencyMs: decision.sanitizedLatencyMs,
            totalInteractionMs: totalInteractionMs,
            hintLevelUsed: hintLevelUsed,
            hadHandwrittenAttempt: hadHandwrittenAttempt,
            isBinarySynthesizedRating: true,
            continuousDifficultyAdjustment: decision.continuousDifficultyDelta,
            now: now
        ) else {
            return nil
        }
        return (outcome, decision)
    }

    /// 统一记忆舱：全知识卡片 4 档 / 底层复习入口（支持单步 Undo 与双时钟）。
    @discardableResult
    public func reviewKnowledgeCard(
        _ cardID: UUID,
        rating: MemoryReviewRating,
        recallLatencyMs: Int? = nil,
        totalInteractionMs: Int? = nil,
        hintLevelUsed: HintDisclosureLevel = .none,
        hadHandwrittenAttempt: Bool = false,
        isBinarySynthesizedRating: Bool = false,
        continuousDifficultyAdjustment: Double = 0.0,
        now: Date = Date()
    ) -> FSRSScheduleOutcome? {
        let prevKnowledgeCount = knowledgeReviewedTodayCount
        guard let artifacts = memoryManager.recordReviewWithArtifacts(
            cardID: cardID,
            rating: rating,
            hintLevelUsed: hintLevelUsed,
            hadHandwrittenAttempt: hadHandwrittenAttempt,
            recallLatencyMs: recallLatencyMs,
            totalInteractionMs: totalInteractionMs,
            isBinarySynthesizedRating: isBinarySynthesizedRating,
            continuousDifficultyAdjustment: continuousDifficultyAdjustment,
            trainingMode: isBinarySynthesizedRating ? "binaryActiveRecall" : "activeRecall",
            now: now
        ) else {
            return nil
        }
        knowledgeReviewedTodayCount += 1
        lastUndoPayload = .knowledgeCard(
            artifacts: artifacts,
            previousKnowledgeReviewedToday: prevKnowledgeCount
        )
        lastMicroFeedbackMessage = buildMicroFeedbackText(outcome: artifacts.outcome, now: now)
        scheduleVocabBackgroundPersonalFitIfNeeded()
        return artifacts.outcome
    }

    /// 1 步极速无损撤销（Undo）：原子回滚内存态与 SQLite（恢复原 FSRS 状态/卡片、删除该次训练日志与 FIRe 隐式传导记录、恢复疲劳追踪器）。
    @discardableResult
    public func undoLastReview() -> Bool {
        guard let payload = lastUndoPayload else { return false }
        lastUndoPayload = nil
        lastVocabARTSDecision = nil
        lastMicroFeedbackMessage = "已撤销上一次复习"

        switch payload {
        case .vocabulary(
            let primaryID,
            let prevPrimary,
            let prevPropagated,
            let createdLogID,
            let createdImplicitIDs,
            let prevCount,
            let prevFatigue
        ):
            if let prevPrimary {
                vocabFSRSStates[primaryID] = prevPrimary
            } else {
                vocabFSRSStates.removeValue(forKey: primaryID)
            }
            for (uid, prevState) in prevPropagated {
                vocabFSRSStates[uid] = prevState
            }
            vocabReviewLogs.removeAll { $0.id == createdLogID }
            if !createdImplicitIDs.isEmpty {
                let idSet = Set(createdImplicitIDs)
                vocabImplicitLedger.removeAll { idSet.contains($0.id) }
            }
            vocabReviewedTodayCount = prevCount
            memoryManager.replaceFatigueTracker(prevFatigue)

            let statesToRestore: [UUID: FSRSCardState] = {
                var map = prevPropagated
                if let prevPrimary { map[primaryID] = prevPrimary }
                return map
            }()
            let shouldDeletePrimary = (prevPrimary == nil)
            enqueueDBWrite { store in
                await store.deleteReviewLog(id: createdLogID)
                if !createdImplicitIDs.isEmpty {
                    await store.deleteImplicitReviewEntries(ids: createdImplicitIDs)
                }
                if shouldDeletePrimary {
                    await store.deleteVocabFSRSState(for: primaryID)
                }
                if !statesToRestore.isEmpty {
                    await store.upsertVocabFSRSStates(statesToRestore)
                }
            }
            return true

        case .knowledgeCard(let artifacts, let prevCount):
            memoryManager.restoreCardSnapshot(artifacts.previousCard)
            for other in artifacts.previousAffectedOtherCards {
                memoryManager.restoreCardSnapshot(other)
            }
            memoryManager.removeReviewLog(id: artifacts.log.id)
            if !artifacts.addedImplicitEntryIDs.isEmpty {
                memoryManager.removeImplicitLedgerEntries(ids: Set(artifacts.addedImplicitEntryIDs))
            }
            memoryManager.replaceFatigueTracker(artifacts.previousFatigueTracker)
            memoryManager.restoreDiagnosticBoosts(artifacts.previousDiagnosticBoosts)
            knowledgeReviewedTodayCount = prevCount

            let cardsToRestore = [artifacts.previousCard] + artifacts.previousAffectedOtherCards
            let logID = artifacts.log.id
            let implicitIDs = artifacts.addedImplicitEntryIDs
            enqueueDBWrite { store in
                await store.deleteReviewLog(id: logID)
                if !implicitIDs.isEmpty {
                    await store.deleteImplicitReviewEntries(ids: implicitIDs)
                }
                for card in cardsToRestore {
                    await store.upsertMemoryCard(card)
                }
            }
            return true
        }
    }

    private func buildMicroFeedbackText(outcome: FSRSScheduleOutcome, now: Date) -> String {
        let interval = FSRSScheduler.formatIntervalText(outcome: outcome, now: now)
        let targetDays = Int(sspMMCTargetDays.rounded())
        let pct = Int((graduationProgress(forStability: outcome.nextState.stability) * 100.0).rounded())
        if outcome.scheduledIntervalDays <= 0.0 {
            return "短时再练：+\(interval)"
        }
        return "下次：+\(interval) · 距 \(targetDays) 天稳态 \(pct)%"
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
    ) -> (updatedIDs: [UUID], previousStates: [UUID: FSRSCardState], ledgerEntries: [ImplicitReviewLedgerEntry]) {
        let tokens = Self.extractVocabContentTokens(from: reviewedEntry.wordOrPhrase)
        guard tokens.count >= 2 else { return ([], [:], []) }

        let discount = (hadHandwrittenAttempt && hintLevelUsed == .none) ? 0.40 : (hintLevelUsed == .none ? 0.32 : 0.25)
        let tokenSet = Set(tokens)
        let params = currentFSRSParameters
        var updatedIDs: [UUID] = []
        var previousStates: [UUID: FSRSCardState] = [:]
        var addedLedger: [ImplicitReviewLedgerEntry] = []

        for entry in allEntries where entry.id != reviewedEntry.id {
            let clean = entry.wordOrPhrase.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !clean.contains(" "), tokenSet.contains(clean),
                  var st = vocabFSRSStates[entry.id],
                  st.stability > 0.0,
                  st.phase == .review else {
                continue
            }
            // P2 隐式信用节流阀：刚学完 R >= 0.93 的单词不重复叠加 FIRe 信用
            let currentR = WorkingMemoryLoadController.estimatedRetrievability(for: st, parameters: params, now: now)
            guard currentR < MemoryManager.fireMaxRetrievabilityThrottle else { continue }

            let beforeState = st
            let oldS = st.stability
            let hypothetical = FSRSScheduler.schedule(state: st, rating: .good, now: now, parameters: params)
            let delta = min(oldS * 0.35, max(oldS * 0.06, max(0.0, hypothetical.nextState.stability - oldS) * discount))
            guard delta > 0.01 else { continue }

            let newS = oldS + delta
            st.stability = newS
            // P0 修复：同步重算并顺延 dueAt 与 scheduledDays，让被短语覆盖的到期单词真正移出当日队列
            let newDays = FSRSScheduler.nextIntervalDays(stability: newS, parameters: params)
            let baseDueFromLast = (st.lastReviewedAt ?? now).addingTimeInterval(Double(newDays) * 86400.0)
            let minDeferFromNow = now.addingTimeInterval(max(1.0, delta) * 86400.0)
            let candidateDue = max(baseDueFromLast, minDeferFromNow)
            if candidateDue > st.dueAt {
                st.dueAt = candidateDue
                st.scheduledDays = max(newDays, Int(ceil(candidateDue.timeIntervalSince(st.lastReviewedAt ?? now) / 86400.0)))
            }
            previousStates[entry.id] = beforeState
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
                note: "短语「\(reviewedEntry.wordOrPhrase)」回忆成功传导并顺延到期"
            )
            vocabImplicitLedger.insert(ledgerEntry, at: 0)
            addedLedger.append(ledgerEntry)
        }
        return (updatedIDs, previousStates, addedLedger)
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
