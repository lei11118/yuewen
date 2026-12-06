import Foundation
import Observation

/// 科学记忆系统业务管理器（严格遵循设计总计划第 13 章）：
/// - 独立保存记忆材料、FSRS 预测状态、不可变训练日志及自由遮挡区域；
/// - 显式区分独立无提示回忆成功（hintLevel == .none）与提示辅助回忆（hintLevel > .none）；
/// - 严禁凭空推算未评估维度（无训练日志的维度返回 `.unassessed`）；
/// - 仅以只读方式读取知识图谱关系以推荐先修或辨析材料，绝不因存在图谱连线而虚构修改 FSRS 稳定性。
@MainActor
@Observable
public final class MemoryManager {
    public private(set) var cards: [MemoryCardRecord] = []
    public private(set) var reviewLogs: [ReviewTrainingLogRecord] = []
    public private(set) var occlusions: [FreeOcclusionMask] = []
    public var parameters: FSRSParameters = .default

    public init() {}

    public func replaceAll(
        cards: [MemoryCardRecord],
        reviewLogs: [ReviewTrainingLogRecord],
        occlusions: [FreeOcclusionMask]
    ) {
        self.cards = cards.sorted { $0.fsrsState.dueAt < $1.fsrsState.dueAt }
        self.reviewLogs = reviewLogs.sorted { $0.reviewedAt > $1.reviewedAt }
        self.occlusions = occlusions.sorted { $0.createdAt > $1.createdAt }
    }

    public func dueCards(asOf now: Date = Date()) -> [MemoryCardRecord] {
        cards
            .filter { $0.fsrsState.dueAt <= now || $0.fsrsState.phase == .new }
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
        linkedNodeID: UUID? = nil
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
            linkedNodeID: linkedNodeID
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
            )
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

    /// 记录一次真实主动回忆训练结果并执行 FSRS-5 调度。
    /// - 强制遵循第 13.13 / 13.14 节：
    ///   - 评分 `.again` 记为回忆失败（`recalledSuccessfully == false`）；
    ///   - 提示级别大于 `.none` 的成功会被清晰标注并分离统计，防止虚假高估独立提取率。
    @discardableResult
    public func recordReview(
        cardID: UUID,
        rating: MemoryReviewRating,
        hintLevelUsed: HintDisclosureLevel,
        hadHandwrittenAttempt: Bool,
        trainingMode: String = "activeRecall",
        now: Date = Date()
    ) -> ReviewTrainingLogRecord? {
        guard let idx = cards.firstIndex(where: { $0.id == cardID }) else { return nil }
        var card = cards[idx]

        let outcome = FSRSScheduler.schedule(
            state: card.fsrsState,
            rating: rating,
            now: now,
            parameters: parameters
        )

        card.fsrsState = outcome.nextState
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
            parameterVersion: FSRSScheduler.parameterVersion,
            evaluatedDimension: card.targetDimension
        )
        reviewLogs.insert(log, at: 0)
        return log
    }

    // MARK: - 自由遮挡管理（第 13.11 节）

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
                )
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

    // MARK: - 多维度循证能力评价（第 13.16 节：无训练证据显示“尚未评估”）

    public func evaluateAbilityDimensions() -> [MemoryAbilityDimension: DimensionEvaluationStatus] {
        var report: [MemoryAbilityDimension: DimensionEvaluationStatus] = [:]
        for dim in MemoryAbilityDimension.allCases {
            let matching = reviewLogs.filter { $0.evaluatedDimension == dim }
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

    /// 第 13.17 节图谱只读协同：仅提供先修或关联参考卡片列表，绝不改动卡片 FSRS 稳定性数值。
    public func relatedPrerequisiteContext(
        for card: MemoryCardRecord,
        knowledge: KnowledgeManager
    ) -> [(relationLabel: String, nodeTitle: String)] {
        guard let nodeID = card.linkedNodeID else { return [] }
        return knowledge.relatedNodes(for: nodeID).map { pair in
            (pair.relation.predicateLabel, pair.other.title)
        }
    }
}
