import Foundation
import Observation
import os

/// M4 升级版独立记忆会话状态机：
/// - 托管 FSRS-6（21 参数）生词调度队列、个人正则化拟合与帕累托三档目标留存率；
/// - 支持极简二键（「忘了 / 记住」+ ARTS 响应时延融合 + 手写主动提取加成）与传统 4 档自由切换；
/// - 支持词组→组成单词确定性隐式稳定性传导与阅读页内到期词流畅未查词 0.15 保守巩固。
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
    public var preferBinaryReviewMode: Bool = true
    public var autoPersonalFitEnabled: Bool = true
    public private(set) var paretoProjection: ParetoRetentionSimulator.SimulationReport?
    public private(set) var lastVocabARTSDecision: ARTSRatingMapper.MappingDecision?

    private let shouldPersistDefaults: Bool
    private weak var databaseStore: UserDatabaseStore?
    private var isBootstrapping: Bool = false
    private var paretoProjectionRevision: UInt64 = 0
    private var lastVocabImplicitAt: [UUID: Date] = [:]
    private var lastCombinedFittedExplicitCount: Int = 0
    @ObservationIgnored private nonisolated let vocabFitTaskLock = OSAllocatedUnfairLock<Task<Void, Never>?>(initialState: nil)
    @ObservationIgnored private nonisolated let paretoTaskLock = OSAllocatedUnfairLock<Task<Void, Never>?>(initialState: nil)
    private static let keyFSRSVocabStates = "yuewen.fsrs_vocab_states.v1"
    private static let keyFSRS6Parameters = "yuewen.fsrs6_parameters.v1"
    private static let keyParetoPreset = "yuewen.pareto_preset.v1"

    public init(
        memoryManager: MemoryManager = MemoryManager(),
        shouldPersistDefaults: Bool = true
    ) {
        self.memoryManager = memoryManager
        self.shouldPersistDefaults = shouldPersistDefaults
        if shouldPersistDefaults {
            isBootstrapping = true
            bootstrapFromDefaults()
            isBootstrapping = false
        }
        scheduleParetoProjectionRefresh()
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
    }

    public var currentFSRSParameters: FSRSParameters {
        memoryManager.parameters.withRequestRetention(activeParetoPreset.targetRetention)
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
        let logs = await databaseStore.loadReviewLogs()
        guard !Task.isCancelled else { return }
        let occlusions = await databaseStore.loadOcclusions()
        guard !Task.isCancelled else { return }
        let dbVocabStates = await databaseStore.loadVocabFSRSStates()
        guard !Task.isCancelled else { return }
        let dbParams = await databaseStore.loadFSRSParameters()
        guard !Task.isCancelled else { return }
        let dbPresetRaw = await databaseStore.loadParetoPresetRaw()
        guard !Task.isCancelled else { return }

        memoryManager.replaceAll(cards: cards, reviewLogs: logs, occlusions: occlusions)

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
        if let dbPresetRaw, let preset = RetentionParetoPreset(rawValue: dbPresetRaw) {
            activeParetoPreset = preset
            memoryManager.setParetoPreset(preset)
            if hasLegacyPresetDefaults {
                UserDefaults.standard.removeObject(forKey: Self.keyParetoPreset)
            }
        } else if hasLegacyPresetDefaults {
            await databaseStore.saveParetoPresetRaw(activeParetoPreset.rawValue)
            UserDefaults.standard.removeObject(forKey: Self.keyParetoPreset)
        } else {
            activeParetoPreset = .balanced
            memoryManager.setParetoPreset(.balanced)
        }
        isBootstrapping = false

        scheduleParetoProjectionRefresh()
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

    public func fsrsState(for entryID: UUID) -> FSRSCardState {
        vocabFSRSStates[entryID] ?? FSRSCardState()
    }

    public func dueVocabularyEntries(
        from entries: [SavedDictionaryEntry],
        now: Date = Date()
    ) -> [SavedDictionaryEntry] {
        let due = entries.filter { entry in
            let st = vocabFSRSStates[entry.id]
            return st == nil || st?.phase == .new || (st?.dueAt ?? now) <= now
        }
        return due.sorted { lhs, rhs in
            let ls = vocabFSRSStates[lhs.id]
            let rs = vocabFSRSStates[rhs.id]
            let lIsNew = ls == nil || ls?.phase == .new
            let rIsNew = rs == nil || rs?.phase == .new
            if lIsNew != rIsNew { return !lIsNew }
            let ld = ls?.dueAt ?? lhs.savedAt
            let rd = rs?.dueAt ?? rhs.savedAt
            if ld != rd { return ld < rd }
            return lhs.savedAt < rhs.savedAt
        }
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
            parameters: currentFSRSParameters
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
        let outcome = FSRSScheduler.schedule(
            state: fsrsState(for: entryID),
            rating: rating,
            now: now,
            parameters: params,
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

        // 词组生词复习成功 -> 向生词本中已存在的组成单词注入 0.25–0.40 折扣稳定性
        var dirtyIDs: [UUID] = [entryID]
        if rating.isRecallSuccess,
           let reviewedEntry = allSavedEntries.first(where: { $0.id == entryID }) {
            let propagatedIDs = propagateVocabPhraseToWords(
                reviewedEntry: reviewedEntry,
                allEntries: allSavedEntries,
                hintLevelUsed: hintLevelUsed,
                hadHandwrittenAttempt: hadHandwrittenAttempt,
                now: now
            )
            dirtyIDs.append(contentsOf: propagatedIDs)
        }

        persistVocabStatesBatch(dirtyIDs)
        scheduleVocabBackgroundPersonalFitIfNeeded()
        return outcome
    }

    /// 每新增 50 条显式复习日志（含生词与全知识卡）后台静默拟合 FSRS-6 个人权重并落盘。
    public func scheduleVocabBackgroundPersonalFitIfNeeded() {
        guard autoPersonalFitEnabled else { return }
        let combinedExplicit = (vocabReviewLogs + memoryManager.reviewLogs).filter { !$0.isImplicitReview }
        guard combinedExplicit.count >= MemoryManager.autoFitLogStride,
              combinedExplicit.count - lastCombinedFittedExplicitCount >= MemoryManager.autoFitLogStride else {
            return
        }
        lastCombinedFittedExplicitCount = combinedExplicit.count
        let snapshotLogs = combinedExplicit
        let initialParams = memoryManager.parameters

        let newTask = Task.detached(priority: .utility) { [weak self] in
            let report = FSRS6Optimizer.fitPersonalParameters(
                logs: snapshotLogs,
                initialParameters: initialParams
            )
            guard !Task.isCancelled else { return }
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.memoryManager.applyOptimizationReport(report, explicitLogCount: snapshotLogs.count)
                if report.adoptedPersonalWeights {
                    self.persistFSRSParametersAndPreset()
                    self.scheduleParetoProjectionRefresh()
                }
            }
        }
        vocabFitTaskLock.withLock { existing in
            existing?.cancel()
            existing = newTask
        }
    }

    /// 手动立即执行端侧 FSRS-6 个人权重拟合（汇总生词复习与全知识卡片日志）。
    @discardableResult
    public func runPersonalFitNow() -> FSRS6Optimizer.OptimizationReport {
        let combinedExplicit = (vocabReviewLogs + memoryManager.reviewLogs).filter { !$0.isImplicitReview }
        let report = FSRS6Optimizer.fitPersonalParameters(
            logs: combinedExplicit,
            initialParameters: memoryManager.parameters
        )
        lastCombinedFittedExplicitCount = combinedExplicit.count
        memoryManager.applyOptimizationReport(report, explicitLogCount: combinedExplicit.count)
        if report.adoptedPersonalWeights {
            persistFSRSParametersAndPreset()
            scheduleParetoProjectionRefresh()
        }
        return report
    }

    /// 阅读态检测到页内出现到期生词且用户流畅停留未查词 -> 注入 0.15 保守隐式巩固（不跳过到期）。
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
            persistVocabStatesBatch(added.map(\.targetCardID))
        }
        return added
    }

    private func propagateVocabPhraseToWords(
        reviewedEntry: SavedDictionaryEntry,
        allEntries: [SavedDictionaryEntry],
        hintLevelUsed: HintDisclosureLevel,
        hadHandwrittenAttempt: Bool,
        now: Date
    ) -> [UUID] {
        let stopWords: Set<String> = ["a", "an", "the", "of", "to", "in", "on", "at", "by", "for", "with", "into", "up", "out", "and", "or"]
        let tokens = reviewedEntry.wordOrPhrase
            .lowercased()
            .split(whereSeparator: { !($0.isLetter || $0 == "-" || $0 == "'") })
            .map(String.init)
            .filter { $0.count >= 2 && !stopWords.contains($0) }
        guard tokens.count >= 2 else { return [] }

        let discount = (hadHandwrittenAttempt && hintLevelUsed == .none) ? 0.40 : (hintLevelUsed == .none ? 0.32 : 0.25)
        let tokenSet = Set(tokens)
        let params = currentFSRSParameters
        var updatedIDs: [UUID] = []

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
            vocabImplicitLedger.insert(
                ImplicitReviewLedgerEntry(
                    timestamp: now,
                    channel: .phraseToWord,
                    sourceCardID: reviewedEntry.id,
                    targetCardID: entry.id,
                    targetTitle: entry.wordOrPhrase,
                    discountFactor: discount,
                    stabilityBefore: oldS,
                    stabilityAfter: st.stability,
                    note: "短语「\(reviewedEntry.wordOrPhrase)」回忆成功传导"
                ),
                at: 0
            )
        }
        return updatedIDs
    }

    private func persistVocabStatesBatch(_ entryIDs: [UUID]) {
        guard !entryIDs.isEmpty else { return }
        if let store = databaseStore {
            var batch: [UUID: FSRSCardState] = [:]
            batch.reserveCapacity(entryIDs.count)
            for id in entryIDs {
                if let state = vocabFSRSStates[id] {
                    batch[id] = state
                }
            }
            guard !batch.isEmpty else { return }
            Task {
                await store.upsertVocabFSRSStates(batch)
            }
            return
        }
        persistVocabFSRSStates()
    }

    private func persistFSRSParametersAndPreset() {
        if let store = databaseStore {
            let params = memoryManager.parameters
            let presetRaw = activeParetoPreset.rawValue
            Task {
                await store.saveFSRSParameters(params)
                await store.saveParetoPresetRaw(presetRaw)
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
        if let store = databaseStore {
            let snapshotStates = vocabFSRSStates
            let params = memoryManager.parameters
            let presetRaw = activeParetoPreset.rawValue
            Task {
                await store.upsertVocabFSRSStates(snapshotStates)
                await store.saveFSRSParameters(params)
                await store.saveParetoPresetRaw(presetRaw)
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
