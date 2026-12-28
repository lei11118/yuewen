import Foundation
import Observation

/// M1 独立记忆会话状态机：托管生词 FSRS 调度队列、`MemoryManager` 卡片/训练日志及复习进度，
/// 与阅读翻页、Metal 书写及查词状态彻底解耦。
@MainActor
@Observable
public final class MemorySession {
    public let memoryManager: MemoryManager
    public private(set) var vocabFSRSStates: [UUID: FSRSCardState] = [:]
    public private(set) var vocabReviewedTodayCount: Int = 0

    private let shouldPersistDefaults: Bool
    private static let keyFSRSVocabStates = "yuewen.fsrs_vocab_states.v1"

    public init(
        memoryManager: MemoryManager = MemoryManager(),
        shouldPersistDefaults: Bool = true
    ) {
        self.memoryManager = memoryManager
        self.shouldPersistDefaults = shouldPersistDefaults
        if shouldPersistDefaults {
            bootstrapFromDefaults()
        }
    }

    public func bootstrapFromDefaults() {
        guard let fsrsData = UserDefaults.standard.data(forKey: Self.keyFSRSVocabStates),
              let decoded = try? JSONDecoder().decode([String: FSRSCardState].self, from: fsrsData) else {
            return
        }
        var map: [UUID: FSRSCardState] = [:]
        for (k, v) in decoded {
            if let uid = UUID(uuidString: k) {
                map[uid] = v
            }
        }
        vocabFSRSStates = map
    }

    public func bootstrapPersistentRecords(from databaseStore: UserDatabaseStore) async {
        let cards = await databaseStore.loadMemoryCards()
        guard !Task.isCancelled else { return }
        let logs = await databaseStore.loadReviewLogs()
        guard !Task.isCancelled else { return }
        let occlusions = await databaseStore.loadOcclusions()
        guard !Task.isCancelled else { return }
        memoryManager.replaceAll(cards: cards, reviewLogs: logs, occlusions: occlusions)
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
            now: now
        )
        let days = outcome.scheduledIntervalDays
        if days <= 0.0 || rating == .again {
            return "10 分钟"
        }
        let rounded = max(1, Int(days.rounded()))
        return "\(rounded) 天"
    }

    @discardableResult
    public func reviewVocabularyEntry(
        _ entryID: UUID,
        rating: MemoryReviewRating,
        now: Date = Date()
    ) -> FSRSScheduleOutcome {
        let outcome = FSRSScheduler.schedule(
            state: fsrsState(for: entryID),
            rating: rating,
            now: now
        )
        vocabFSRSStates[entryID] = outcome.nextState
        vocabReviewedTodayCount += 1
        persistVocabFSRSStates()
        return outcome
    }

    public func persistVocabFSRSStates() {
        guard shouldPersistDefaults else { return }
        let rawMap = Dictionary(uniqueKeysWithValues: vocabFSRSStates.map { ($0.key.uuidString, $0.value) })
        if let data = try? JSONEncoder().encode(rawMap) {
            UserDefaults.standard.set(data, forKey: Self.keyFSRSVocabStates)
        }
    }
}
