import CoreGraphics
import Foundation

// MARK: - 来源快照契约（第 6.6 / 12.8 节：源文档删除或移动后，知识引用与快照内容仍独立完整保留）

public struct KnowledgeSourceSnapshot: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    public let documentFingerprint: String
    public let documentTitle: String
    public let pageIndex: Int
    public let quotedText: String
    public let contextSentence: String
    public let capturedAt: Date

    public init(
        id: UUID = UUID(),
        documentFingerprint: String,
        documentTitle: String,
        pageIndex: Int,
        quotedText: String,
        contextSentence: String = "",
        capturedAt: Date = Date()
    ) {
        self.id = id
        self.documentFingerprint = documentFingerprint
        self.documentTitle = documentTitle
        self.pageIndex = pageIndex
        self.quotedText = quotedText
        self.contextSentence = contextSentence
        self.capturedAt = capturedAt
    }

    public var sourceCitationLabel: String {
        "\(documentTitle) · P\(pageIndex + 1)"
    }
}

// MARK: - 自主知识管理契约（第 12 章：用户完全自主创建与关联，严禁 AI 自动改写知识节点与图谱）

public enum KnowledgeBlockPayload: Hashable, Codable, Sendable {
    case heading(text: String, level: Int)
    case paragraph(text: String)
    case sourceQuote(snapshot: KnowledgeSourceSnapshot)
    case formulaText(expression: String)
    case handwritingSketch(strokesJSONData: Data, strokeCount: Int)
    case webLink(title: String, urlString: String)
}

public struct KnowledgeContentBlock: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    public var payload: KnowledgeBlockPayload

    public init(id: UUID = UUID(), payload: KnowledgeBlockPayload) {
        self.id = id
        self.payload = payload
    }

    public var searchableText: String {
        switch payload {
        case .heading(let text, _):
            return text
        case .paragraph(let text):
            return text
        case .sourceQuote(let snapshot):
            return "\(snapshot.quotedText) \(snapshot.contextSentence) \(snapshot.documentTitle)"
        case .formulaText(let expression):
            return expression
        case .handwritingSketch:
            return "[手写笔记草图]"
        case .webLink(let title, let urlString):
            return "\(title) \(urlString)"
        }
    }
}

public struct KnowledgeNodeRecord: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    public var title: String
    public var folderName: String
    public var tags: [String]
    public var blocks: [KnowledgeContentBlock]
    public var revision: Int
    public let createdAt: Date
    public var updatedAt: Date
    public let authoredByUser: Bool

    public init(
        id: UUID = UUID(),
        title: String,
        folderName: String = "知识根目录",
        tags: [String] = [],
        blocks: [KnowledgeContentBlock] = [],
        revision: Int = 1,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        authoredByUser: Bool = true
    ) {
        self.id = id
        self.title = title
        self.folderName = folderName
        self.tags = tags
        self.blocks = blocks
        self.revision = revision
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.authoredByUser = authoredByUser
    }

    public var plainTextSummary: String {
        let joined = blocks.map(\.searchableText).joined(separator: "\n")
        return joined.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var linkedSnapshots: [KnowledgeSourceSnapshot] {
        blocks.compactMap { block in
            if case .sourceQuote(let snap) = block.payload { return snap }
            return nil
        }
    }
}

public struct KnowledgeRelationRecord: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    public let fromNodeID: UUID
    public let toNodeID: UUID
    public var predicateLabel: String
    public var isDirected: Bool
    public let createdAt: Date
    public let authoredByUser: Bool

    public init(
        id: UUID = UUID(),
        fromNodeID: UUID,
        toNodeID: UUID,
        predicateLabel: String = "关联",
        isDirected: Bool = true,
        createdAt: Date = Date(),
        authoredByUser: Bool = true
    ) {
        self.id = id
        self.fromNodeID = fromNodeID
        self.toNodeID = toNodeID
        self.predicateLabel = predicateLabel
        self.isDirected = isDirected
        self.createdAt = createdAt
        self.authoredByUser = authoredByUser
    }
}

// MARK: - 科学记忆系统契约（第 13 章：正式 FSRS、渐进提示、自由遮挡、手写回答、证据驱动能力评价）

public enum MemoryMaterialKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case vocabulary = "vocabulary"
    case term = "term"
    case definition = "definition"
    case theorem = "theorem"
    case concept = "concept"
    case formulaDerivation = "formulaDerivation"
    case visualOcclusion = "visualOcclusion"
    case custom = "custom"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .vocabulary: return "外文词汇"
        case .term: return "专业术语"
        case .definition: return "概念定义"
        case .theorem: return "核心定理"
        case .concept: return "知识原理"
        case .formulaDerivation: return "公式推导"
        case .visualOcclusion: return "自由遮挡"
        case .custom: return "自定义材料"
        }
    }
}

public enum MemoryReviewRating: Int, CaseIterable, Codable, Identifiable, Sendable {
    case again = 1
    case hard = 2
    case good = 3
    case easy = 4

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .again: return "遗忘 (Again)"
        case .hard: return "困难 (Hard)"
        case .good: return "记得 (Good)"
        case .easy: return "轻松 (Easy)"
        }
    }

    public var shortLabel: String {
        switch self {
        case .again: return "重来"
        case .hard: return "困难"
        case .good: return "良好"
        case .easy: return "轻松"
        }
    }

    public var isRecallSuccess: Bool {
        self != .again
    }
}

public enum HintDisclosureLevel: Int, Comparable, CaseIterable, Codable, Sendable {
    case none = 0
    case keywords = 1
    case partialStructure = 2
    case fullAnswer = 3

    public static func < (lhs: HintDisclosureLevel, rhs: HintDisclosureLevel) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    public var title: String {
        switch self {
        case .none: return "无提示独立回忆"
        case .keywords: return "关键词提示"
        case .partialStructure: return "结构与局部提示"
        case .fullAnswer: return "完整答案对照"
        }
    }
}

public enum MemoryAbilityDimension: String, CaseIterable, Codable, Identifiable, Sendable {
    case retention = "retention"
    case activeRecall = "activeRecall"
    case conceptUnderstanding = "conceptUnderstanding"
    case independentDerivation = "independentDerivation"
    case application = "application"
    case transfer = "transfer"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .retention: return "记忆保持"
        case .activeRecall: return "主动提取"
        case .conceptUnderstanding: return "概念理解"
        case .independentDerivation: return "独立推导"
        case .application: return "知识应用"
        case .transfer: return "迁移运用"
        }
    }
}

public enum FSRSCardPhase: String, Codable, Hashable, Sendable {
    case new = "new"
    case learning = "learning"
    case review = "review"
    case relearning = "relearning"
}

public struct FSRSCardState: Hashable, Codable, Sendable {
    public var stability: Double
    public var difficulty: Double
    public var elapsedDays: Int
    public var scheduledDays: Int
    public var reps: Int
    public var lapses: Int
    public var phase: FSRSCardPhase
    public var dueAt: Date
    public var lastReviewedAt: Date?
    /// P2 双时间尺度短时稳定性（分钟）：驱动同日 learning/relearning 连续自适应步长，消灭硬编码 10 分钟。
    public var shortTermStabilityMinutes: Double?

    enum CodingKeys: String, CodingKey {
        case stability, difficulty, elapsedDays, scheduledDays
        case reps, lapses, phase, dueAt, lastReviewedAt, shortTermStabilityMinutes
    }

    public init(
        stability: Double = 0,
        difficulty: Double = 0,
        elapsedDays: Int = 0,
        scheduledDays: Int = 0,
        reps: Int = 0,
        lapses: Int = 0,
        phase: FSRSCardPhase = .new,
        dueAt: Date = Date(),
        lastReviewedAt: Date? = nil,
        shortTermStabilityMinutes: Double? = nil
    ) {
        self.stability = stability
        self.difficulty = difficulty
        self.elapsedDays = elapsedDays
        self.scheduledDays = scheduledDays
        self.reps = reps
        self.lapses = lapses
        self.phase = phase
        self.dueAt = dueAt
        self.lastReviewedAt = lastReviewedAt
        self.shortTermStabilityMinutes = shortTermStabilityMinutes
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        stability = try c.decodeIfPresent(Double.self, forKey: .stability) ?? 0
        difficulty = try c.decodeIfPresent(Double.self, forKey: .difficulty) ?? 0
        elapsedDays = try c.decodeIfPresent(Int.self, forKey: .elapsedDays) ?? 0
        scheduledDays = try c.decodeIfPresent(Int.self, forKey: .scheduledDays) ?? 0
        reps = try c.decodeIfPresent(Int.self, forKey: .reps) ?? 0
        lapses = try c.decodeIfPresent(Int.self, forKey: .lapses) ?? 0
        phase = try c.decodeIfPresent(FSRSCardPhase.self, forKey: .phase) ?? .new
        dueAt = try c.decodeIfPresent(Date.self, forKey: .dueAt) ?? Date()
        lastReviewedAt = try c.decodeIfPresent(Date.self, forKey: .lastReviewedAt)
        shortTermStabilityMinutes = try c.decodeIfPresent(Double.self, forKey: .shortTermStabilityMinutes)
    }
}

/// M4 帕累托目标留存率—每日耗时三档预设（省时长期 / 均衡 / 冲刺核心）。
public enum RetentionParetoPreset: String, CaseIterable, Codable, Identifiable, Sendable {
    case timeSaverLongTerm = "timeSaverLongTerm"
    case balanced = "balanced"
    case examSprintCore = "examSprintCore"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .timeSaverLongTerm: return "省时长期档"
        case .balanced: return "均衡档"
        case .examSprintCore: return "冲刺核心档"
        }
    }

    public var shortLabel: String {
        switch self {
        case .timeSaverLongTerm: return "省时 83%"
        case .balanced: return "均衡 87%"
        case .examSprintCore: return "冲刺 91%"
        }
    }

    public var targetRetention: Double {
        switch self {
        case .timeSaverLongTerm: return 0.83
        case .balanced: return 0.87
        case .examSprintCore: return 0.91
        }
    }

    public var retentionRangeDescription: String {
        switch self {
        case .timeSaverLongTerm: return "82%–84%"
        case .balanced: return "86%–88%"
        case .examSprintCore: return "90%–92%"
        }
    }

    /// 统一帕累托三档与 SSP-MMC 的遗忘惩罚权重 β：
    /// 省时档适度放宽遗忘惩罚让 SSP-MMC 降低 R* 换取更长间隔；冲刺档提高遗忘惩罚拉升 R*。
    public var lapsePenaltyWeight: Double {
        switch self {
        case .timeSaverLongTerm: return 0.40
        case .balanced: return 1.00
        case .examSprintCore: return 2.40
        }
    }

    /// 统一帕累托三档与 SSP-MMC 的单次回忆负担权重 α（均衡档严格 1.00 保持纯最短时间最优解）。
    public var reviewEffortWeight: Double {
        switch self {
        case .timeSaverLongTerm: return 1.45
        case .balanced: return 1.00
        case .examSprintCore: return 0.70
        }
    }
}

/// P1 统一记忆舱筛选范围（生词、公式推导、原页遮挡共享同一工作记忆槽位与疲劳熔断器）。
public enum UnifiedMemoryFilterScope: String, CaseIterable, Codable, Identifiable, Sendable {
    case all = "all"
    case vocabularyOnly = "vocabularyOnly"
    case knowledgeAndOcclusion = "knowledgeAndOcclusion"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: return "全部"
        case .vocabularyOnly: return "仅生词"
        case .knowledgeAndOcclusion: return "公式与遮挡"
        }
    }
}

/// 个人记忆校准分桶（模型预测留存率 vs 用户真实回忆正确率）。
public struct MemoryCalibrationBin: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public let label: String
    public let lowerBound: Double
    public let upperBound: Double
    public let sampleCount: Int
    public let meanPredictedRetention: Double
    public let observedRetention: Double

    public init(
        id: String,
        label: String,
        lowerBound: Double,
        upperBound: Double,
        sampleCount: Int,
        meanPredictedRetention: Double,
        observedRetention: Double
    ) {
        self.id = id
        self.label = label
        self.lowerBound = lowerBound
        self.upperBound = upperBound
        self.sampleCount = sampleCount
        self.meanPredictedRetention = meanPredictedRetention
        self.observedRetention = observedRetention
    }
}

/// 个人记忆校准与节能统计面板快照（纯值类型，跨端共享）。
public struct PersonalMemoryCalibrationSummary: Hashable, Codable, Sendable {
    public let bins: [MemoryCalibrationBin]
    public let totalExplicitEvaluated: Int
    public let personalDecayW20: Double
    public let globalDefaultDecayW20: Double
    public let isUsingPersonalWeights: Bool
    public let fireSavedReviewCount: Int
    public let estimatedSavedMinutes: Double
    public let actrLatencySlopeSeconds: Double
    public let activeExamSprintDaysLeft: Int?

    public init(
        bins: [MemoryCalibrationBin] = [],
        totalExplicitEvaluated: Int = 0,
        personalDecayW20: Double = 0.1542,
        globalDefaultDecayW20: Double = 0.1542,
        isUsingPersonalWeights: Bool = false,
        fireSavedReviewCount: Int = 0,
        estimatedSavedMinutes: Double = 0.0,
        actrLatencySlopeSeconds: Double = 0.0,
        activeExamSprintDaysLeft: Int? = nil
    ) {
        self.bins = bins
        self.totalExplicitEvaluated = totalExplicitEvaluated
        self.personalDecayW20 = personalDecayW20
        self.globalDefaultDecayW20 = globalDefaultDecayW20
        self.isUsingPersonalWeights = isUsingPersonalWeights
        self.fireSavedReviewCount = fireSavedReviewCount
        self.estimatedSavedMinutes = estimatedSavedMinutes
        self.actrLatencySlopeSeconds = actrLatencySlopeSeconds
        self.activeExamSprintDaysLeft = activeExamSprintDaysLeft
    }
}

/// 按牌组/考期独立配置的记忆目标留存率策略。
public struct DeckMemoryPolicy: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public var title: String
    public var preset: RetentionParetoPreset
    public var customTargetRetention: Double?
    public var examDate: Date?
    public var dailyNewCardLimit: Int

    public init(
        id: String = "default",
        title: String = "默认牌组",
        preset: RetentionParetoPreset = .balanced,
        customTargetRetention: Double? = nil,
        examDate: Date? = nil,
        dailyNewCardLimit: Int = 20
    ) {
        self.id = id
        self.title = title
        self.preset = preset
        self.customTargetRetention = customTargetRetention
        self.examDate = examDate
        self.dailyNewCardLimit = max(1, dailyNewCardLimit)
    }

    /// 结合显式预设与考期倒计时解析当前生效的目标留存率（考前 <= 21 天自动平滑提升至冲刺核心档）。
    public func effectiveTargetRetention(asOf now: Date = Date()) -> Double {
        if let custom = customTargetRetention {
            return min(0.96, max(0.75, custom))
        }
        if let examDate {
            let daysLeft = examDate.timeIntervalSince(now) / 86400.0
            if daysLeft > 0 && daysLeft <= 21.0 {
                return max(preset.targetRetention, RetentionParetoPreset.examSprintCore.targetRetention)
            }
        }
        return preset.targetRetention
    }
}

/// M5 统一材料成本与工作记忆槽位分组（穷尽覆盖 `MemoryMaterialKind` 全部 8 个枚举值及历史 `nil` 回退）。
public enum MemoryMaterialGroup: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    /// 词汇与专业术语（1.0 槽；冷启动 4.5s / 16s）
    case vocabularyTerm = "vocabularyTerm"
    /// 概念定义与自定义材料（1.5 槽；冷启动 10s / 30s）
    case conceptDefinition = "conceptDefinition"
    /// 公式推导、核心定理与原页自由遮挡（2.0 槽；冷启动 30s / 80s）
    case derivationOcclusion = "derivationOcclusion"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .vocabularyTerm: return "词汇术语"
        case .conceptDefinition: return "概念定义"
        case .derivationOcclusion: return "推导与遮挡"
        }
    }

    public var workingMemorySlotWeight: Double {
        switch self {
        case .vocabularyTerm: return 1.0
        case .conceptDefinition: return 1.5
        case .derivationOcclusion: return 2.0
        }
    }

    public var coldStartRecallSeconds: Double {
        switch self {
        case .vocabularyTerm: return 4.5
        case .conceptDefinition: return 10.0
        case .derivationOcclusion: return 30.0
        }
    }

    public var coldStartLapseSeconds: Double {
        switch self {
        case .vocabularyTerm: return 16.0
        case .conceptDefinition: return 30.0
        case .derivationOcclusion: return 80.0
        }
    }

    /// 穷尽映射 `MemoryMaterialKind?` 至三组材料分类（`nil` 历史日志统一回退至 `.conceptDefinition`）。
    public static func group(for kind: MemoryMaterialKind?) -> MemoryMaterialGroup {
        guard let kind else { return .conceptDefinition }
        switch kind {
        case .vocabulary, .term:
            return .vocabularyTerm
        case .definition, .concept, .custom:
            return .conceptDefinition
        case .formulaDerivation, .theorem, .visualOcclusion:
            return .derivationOcclusion
        }
    }
}

/// M5 会话疲劳熔断与冷却状态（纯值类型，跨端共享）。
public struct MemorySessionFatigueState: Hashable, Codable, Sendable {
    public enum Level: String, Codable, Hashable, Sendable {
        case normal = "normal"
        case elevated = "elevated"
    }

    public enum TriggerReason: String, Codable, Hashable, Sendable {
        case none = "none"
        case lapseBurst = "lapseBurst"
        case responseTimeSlowdown = "responseTimeSlowdown"
        case both = "both"
    }

    public var level: Level
    public var reason: TriggerReason
    public var windowSize: Int
    public var windowLapses: Int
    public var lapseTailProbability: Double?
    public var medianLogRTZ: Double?
    public var sessionReviewedCount: Int
    public var cooldownRemainingCards: Int
    public var lastReviewedAt: Date?

    public static let normal = MemorySessionFatigueState()

    public var isElevated: Bool { level == .elevated }

    public var bannerMessage: String {
        "专注度下降，建议休息或切轻量巩固"
    }

    public init(
        level: Level = .normal,
        reason: TriggerReason = .none,
        windowSize: Int = 0,
        windowLapses: Int = 0,
        lapseTailProbability: Double? = nil,
        medianLogRTZ: Double? = nil,
        sessionReviewedCount: Int = 0,
        cooldownRemainingCards: Int = 0,
        lastReviewedAt: Date? = nil
    ) {
        self.level = level
        self.reason = reason
        self.windowSize = windowSize
        self.windowLapses = windowLapses
        self.lapseTailProbability = lapseTailProbability
        self.medianLogRTZ = medianLogRTZ
        self.sessionReviewedCount = sessionReviewedCount
        self.cooldownRemainingCards = cooldownRemainingCards
        self.lastReviewedAt = lastReviewedAt
    }
}

/// M5 高成本水蛭卡（Leech）轻提示契约（基于 SSP-MMC `V*(D, S)` 与同组未毕业中位数）。
public struct LeechInterventionHint: Hashable, Codable, Sendable {
    public let cardID: UUID
    public let isHighCostLeech: Bool
    public let expectedRemainingSeconds: Double
    public let groupMedianRemainingSeconds: Double
    public let lapses: Int
    public let suggestedActionTitle: String
    public let sourceDocumentFingerprint: String?
    public let sourcePageIndex: Int?

    public init(
        cardID: UUID,
        isHighCostLeech: Bool,
        expectedRemainingSeconds: Double,
        groupMedianRemainingSeconds: Double,
        lapses: Int,
        suggestedActionTitle: String = "建议回看原页 / 手写拆解",
        sourceDocumentFingerprint: String? = nil,
        sourcePageIndex: Int? = nil
    ) {
        self.cardID = cardID
        self.isHighCostLeech = isHighCostLeech
        self.expectedRemainingSeconds = expectedRemainingSeconds
        self.groupMedianRemainingSeconds = groupMedianRemainingSeconds
        self.lapses = lapses
        self.suggestedActionTitle = suggestedActionTitle
        self.sourceDocumentFingerprint = sourceDocumentFingerprint
        self.sourcePageIndex = sourcePageIndex
    }
}

/// M5 前台活跃单调秒表：仅在 `.active` 态累加 `ContinuousClock` 耗时，退后台或锁屏自动暂停。
public struct ForegroundActiveStopwatch: Hashable, Sendable {
    public private(set) var accumulatedNanoseconds: UInt64 = 0
    private var activeSegmentStart: ContinuousClock.Instant?

    public init(startsActive: Bool = true, now: ContinuousClock.Instant = ContinuousClock.now) {
        self.accumulatedNanoseconds = 0
        self.activeSegmentStart = startsActive ? now : nil
    }

    public mutating func reset(isActive: Bool, now: ContinuousClock.Instant = ContinuousClock.now) {
        accumulatedNanoseconds = 0
        activeSegmentStart = isActive ? now : nil
    }

    public mutating func setSceneActive(_ isActive: Bool, now: ContinuousClock.Instant = ContinuousClock.now) {
        if isActive {
            if activeSegmentStart == nil {
                activeSegmentStart = now
            }
        } else if let start = activeSegmentStart {
            accumulatedNanoseconds &+= Self.durationNanoseconds(from: start, to: now)
            activeSegmentStart = nil
        }
    }

    public func elapsedMilliseconds(now: ContinuousClock.Instant = ContinuousClock.now) -> Int {
        var totalNs = accumulatedNanoseconds
        if let start = activeSegmentStart {
            totalNs &+= Self.durationNanoseconds(from: start, to: now)
        }
        return Int((Double(totalNs) / 1_000_000.0).rounded())
    }

    private static func durationNanoseconds(from start: ContinuousClock.Instant, to end: ContinuousClock.Instant) -> UInt64 {
        let dur = start.duration(to: end)
        guard dur > .zero else { return 0 }
        let components = dur.components
        let sec = max(Int64(0), components.seconds)
        let atto = max(Int64(0), components.attoseconds)
        let secNs = UInt64(sec) &* 1_000_000_000
        let subNs = UInt64(atto) / 1_000_000_000
        return secNs &+ subNs
    }
}

/// 确定性隐式复习双账本流水（独立审计，绝不与显式主动提取日志混淆）。
public struct ImplicitReviewLedgerEntry: Identifiable, Hashable, Codable, Sendable {
    public enum Channel: String, Codable, Hashable, Sendable {
        case phraseToWord = "phraseToWord"
        case siblingBurying = "siblingBurying"
        case fluentReadingExposure = "fluentReadingExposure"
        case knowledgeGraphDependency = "knowledgeGraphDependency"
    }

    public let id: UUID
    public let timestamp: Date
    public let channel: Channel
    public let sourceCardID: UUID?
    public let targetCardID: UUID
    public let targetTitle: String
    public let discountFactor: Double
    public let stabilityBefore: Double
    public let stabilityAfter: Double
    public let note: String

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        channel: Channel,
        sourceCardID: UUID? = nil,
        targetCardID: UUID,
        targetTitle: String,
        discountFactor: Double,
        stabilityBefore: Double,
        stabilityAfter: Double,
        note: String = ""
    ) {
        self.id = id
        self.timestamp = timestamp
        self.channel = channel
        self.sourceCardID = sourceCardID
        self.targetCardID = targetCardID
        self.targetTitle = targetTitle
        self.discountFactor = discountFactor
        self.stabilityBefore = stabilityBefore
        self.stabilityAfter = stabilityAfter
        self.note = note
    }
}

public struct MemoryCardRecord: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    public var title: String
    public var promptText: String
    public var hints: [String]
    public var answerText: String
    public var materialKind: MemoryMaterialKind
    public var targetDimension: MemoryAbilityDimension
    public var sourceSnapshot: KnowledgeSourceSnapshot?
    public var linkedNodeID: UUID?
    public var fsrsState: FSRSCardState
    public var revision: Int
    public let createdAt: Date
    public var updatedAt: Date
    public var deckID: String
    public var siblingGroupKey: String?
    public var buriedUntil: Date?
    public var implicitConsolidationCount: Int
    public var lastImplicitConsolidationAt: Date?

    enum CodingKeys: String, CodingKey {
        case id, title, promptText, hints, answerText, materialKind, targetDimension
        case sourceSnapshot, linkedNodeID, fsrsState, revision, createdAt, updatedAt
        case deckID, siblingGroupKey, buriedUntil, implicitConsolidationCount, lastImplicitConsolidationAt
    }

    public init(
        id: UUID = UUID(),
        title: String,
        promptText: String,
        hints: [String] = [],
        answerText: String,
        materialKind: MemoryMaterialKind = .concept,
        targetDimension: MemoryAbilityDimension = .activeRecall,
        sourceSnapshot: KnowledgeSourceSnapshot? = nil,
        linkedNodeID: UUID? = nil,
        fsrsState: FSRSCardState = FSRSCardState(),
        revision: Int = 1,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        deckID: String = "default",
        siblingGroupKey: String? = nil,
        buriedUntil: Date? = nil,
        implicitConsolidationCount: Int = 0,
        lastImplicitConsolidationAt: Date? = nil
    ) {
        self.id = id
        self.title = title
        self.promptText = promptText
        self.hints = hints
        self.answerText = answerText
        self.materialKind = materialKind
        self.targetDimension = targetDimension
        self.sourceSnapshot = sourceSnapshot
        self.linkedNodeID = linkedNodeID
        self.fsrsState = fsrsState
        self.revision = revision
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.deckID = deckID
        self.siblingGroupKey = siblingGroupKey
        self.buriedUntil = buriedUntil
        self.implicitConsolidationCount = implicitConsolidationCount
        self.lastImplicitConsolidationAt = lastImplicitConsolidationAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        promptText = try c.decode(String.self, forKey: .promptText)
        hints = try c.decodeIfPresent([String].self, forKey: .hints) ?? []
        answerText = try c.decode(String.self, forKey: .answerText)
        materialKind = try c.decodeIfPresent(MemoryMaterialKind.self, forKey: .materialKind) ?? .concept
        targetDimension = try c.decodeIfPresent(MemoryAbilityDimension.self, forKey: .targetDimension) ?? .activeRecall
        sourceSnapshot = try c.decodeIfPresent(KnowledgeSourceSnapshot.self, forKey: .sourceSnapshot)
        linkedNodeID = try c.decodeIfPresent(UUID.self, forKey: .linkedNodeID)
        fsrsState = try c.decodeIfPresent(FSRSCardState.self, forKey: .fsrsState) ?? FSRSCardState()
        revision = try c.decodeIfPresent(Int.self, forKey: .revision) ?? 1
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date()
        deckID = try c.decodeIfPresent(String.self, forKey: .deckID) ?? "default"
        siblingGroupKey = try c.decodeIfPresent(String.self, forKey: .siblingGroupKey)
        buriedUntil = try c.decodeIfPresent(Date.self, forKey: .buriedUntil)
        implicitConsolidationCount = try c.decodeIfPresent(Int.self, forKey: .implicitConsolidationCount) ?? 0
        lastImplicitConsolidationAt = try c.decodeIfPresent(Date.self, forKey: .lastImplicitConsolidationAt)
    }
}

/// 第 13.11 节：文档/知识区域自由遮挡掩膜（使用页面归一化坐标 `[0, 1]`，不依赖公式识别）。
public struct FreeOcclusionMask: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    public let documentFingerprint: String
    public let pageIndex: Int
    public var normalizedX: Double
    public var normalizedY: Double
    public var normalizedWidth: Double
    public var normalizedHeight: Double
    public var label: String
    public var answerNote: String
    public var linkedCardID: UUID?
    public let createdAt: Date

    public init(
        id: UUID = UUID(),
        documentFingerprint: String,
        pageIndex: Int,
        normalizedX: Double,
        normalizedY: Double,
        normalizedWidth: Double,
        normalizedHeight: Double,
        label: String,
        answerNote: String = "",
        linkedCardID: UUID? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.documentFingerprint = documentFingerprint
        self.pageIndex = pageIndex
        self.normalizedX = normalizedX
        self.normalizedY = normalizedY
        self.normalizedWidth = normalizedWidth
        self.normalizedHeight = normalizedHeight
        self.label = label
        self.answerNote = answerNote
        self.linkedCardID = linkedCardID
        self.createdAt = createdAt
    }
}

/// 第 13.14 节 + M4/M5：独立不可变的原始记忆训练日志记录（含单卡净回忆耗时 `recallLatencyMs` 与隐式账本标记）。
public struct ReviewTrainingLogRecord: Identifiable, Hashable, Codable, Sendable {
    /// M5 极端挂机离群截断上限（10 分钟 = 600,000ms）；不再按 30s 一刀切丢弃长推导卡，
    /// 具体统计与时延融合由 `ARTSRatingMapper` 与 `SSPMMCController` 按材料组 95 分位截尾（Winsorization）。
    public static let maxValidRecallLatencyMs: Int = 600_000

    public let id: UUID
    public let cardID: UUID
    public let cardRevision: Int
    public let reviewedAt: Date
    public let trainingMode: String
    public let recalledSuccessfully: Bool
    public let hintLevelUsed: HintDisclosureLevel
    public let userRating: MemoryReviewRating
    public let hadHandwrittenAttempt: Bool
    public let actualElapsedDays: Double
    public let scheduledNextDays: Double
    public let algorithmVersion: String
    public let parameterVersion: String
    public let evaluatedDimension: MemoryAbilityDimension
    /// 单卡纯检索耗时（毫秒，基于前台活跃单调秒表，在首次落笔或点揭晓即锁定，不被手写运动耗时污染）；
    /// 自动剔除 > 600,000ms 极端挂机与 < 150ms 误触。
    public let recallLatencyMs: Int?
    /// 单卡完整交互总耗时（毫秒，含手写推导与核对，供 SSP-MMC 真实时间成本估计）。
    public let totalInteractionMs: Int?
    /// 复习时刻模型预测提取概率 R ∈ (0, 1)（供 ACT-R 检索时延曲线拟合与个人校准面板分桶）。
    public let predictedRetrievability: Double?
    /// 本条日志的 `userRating` 是否由二键 ARTS 规则合成（拟合器据此解耦，避免人工分位规则污染 w[15]/w[16]）。
    public let isBinarySynthesizedRating: Bool
    /// 是否由隐式巩固账本写入（与显式主动提取严格分离，不参与 FSRS 拟合与独立提取率虚增）。
    public let isImplicitReview: Bool
    public let deckID: String?
    public let materialKind: MemoryMaterialKind?

    enum CodingKeys: String, CodingKey {
        case id, cardID, cardRevision, reviewedAt, trainingMode, recalledSuccessfully
        case hintLevelUsed, userRating, hadHandwrittenAttempt, actualElapsedDays
        case scheduledNextDays, algorithmVersion, parameterVersion, evaluatedDimension
        case recallLatencyMs, totalInteractionMs, predictedRetrievability, isBinarySynthesizedRating
        case isImplicitReview, deckID, materialKind
    }

    public static func sanitizeLatencyMs(_ rawMs: Int?) -> Int? {
        guard let rawMs, rawMs >= 150, rawMs <= maxValidRecallLatencyMs else {
            return nil
        }
        return rawMs
    }

    public init(
        id: UUID = UUID(),
        cardID: UUID,
        cardRevision: Int,
        reviewedAt: Date = Date(),
        trainingMode: String = "activeRecall",
        recalledSuccessfully: Bool,
        hintLevelUsed: HintDisclosureLevel,
        userRating: MemoryReviewRating,
        hadHandwrittenAttempt: Bool,
        actualElapsedDays: Double,
        scheduledNextDays: Double,
        algorithmVersion: String = "FSRS-6.0",
        parameterVersion: String = "fsrs6-default-21w",
        evaluatedDimension: MemoryAbilityDimension,
        recallLatencyMs: Int? = nil,
        totalInteractionMs: Int? = nil,
        predictedRetrievability: Double? = nil,
        isBinarySynthesizedRating: Bool = false,
        isImplicitReview: Bool = false,
        deckID: String? = nil,
        materialKind: MemoryMaterialKind? = nil
    ) {
        self.id = id
        self.cardID = cardID
        self.cardRevision = cardRevision
        self.reviewedAt = reviewedAt
        self.trainingMode = trainingMode
        self.recalledSuccessfully = recalledSuccessfully
        self.hintLevelUsed = hintLevelUsed
        self.userRating = userRating
        self.hadHandwrittenAttempt = hadHandwrittenAttempt
        self.actualElapsedDays = actualElapsedDays
        self.scheduledNextDays = scheduledNextDays
        self.algorithmVersion = algorithmVersion
        self.parameterVersion = parameterVersion
        self.evaluatedDimension = evaluatedDimension
        self.recallLatencyMs = Self.sanitizeLatencyMs(recallLatencyMs)
        self.totalInteractionMs = Self.sanitizeLatencyMs(totalInteractionMs)
        if let r = predictedRetrievability, r.isFinite {
            self.predictedRetrievability = min(0.999, max(0.001, r))
        } else {
            self.predictedRetrievability = nil
        }
        self.isBinarySynthesizedRating = isBinarySynthesizedRating
        self.isImplicitReview = isImplicitReview
        self.deckID = deckID
        self.materialKind = materialKind
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        cardID = try c.decode(UUID.self, forKey: .cardID)
        cardRevision = try c.decode(Int.self, forKey: .cardRevision)
        reviewedAt = try c.decode(Date.self, forKey: .reviewedAt)
        trainingMode = try c.decode(String.self, forKey: .trainingMode)
        recalledSuccessfully = try c.decode(Bool.self, forKey: .recalledSuccessfully)
        hintLevelUsed = try c.decode(HintDisclosureLevel.self, forKey: .hintLevelUsed)
        userRating = try c.decode(MemoryReviewRating.self, forKey: .userRating)
        hadHandwrittenAttempt = try c.decode(Bool.self, forKey: .hadHandwrittenAttempt)
        actualElapsedDays = try c.decode(Double.self, forKey: .actualElapsedDays)
        scheduledNextDays = try c.decode(Double.self, forKey: .scheduledNextDays)
        algorithmVersion = try c.decodeIfPresent(String.self, forKey: .algorithmVersion) ?? "FSRS-5.0"
        parameterVersion = try c.decodeIfPresent(String.self, forKey: .parameterVersion) ?? "default-19w"
        evaluatedDimension = try c.decode(MemoryAbilityDimension.self, forKey: .evaluatedDimension)
        let rawLatency = try c.decodeIfPresent(Int.self, forKey: .recallLatencyMs)
        recallLatencyMs = Self.sanitizeLatencyMs(rawLatency)
        let rawTotalMs = try c.decodeIfPresent(Int.self, forKey: .totalInteractionMs)
        totalInteractionMs = Self.sanitizeLatencyMs(rawTotalMs)
        if let rawR = try c.decodeIfPresent(Double.self, forKey: .predictedRetrievability), rawR.isFinite {
            predictedRetrievability = min(0.999, max(0.001, rawR))
        } else {
            predictedRetrievability = nil
        }
        isBinarySynthesizedRating = try c.decodeIfPresent(Bool.self, forKey: .isBinarySynthesizedRating) ?? false
        isImplicitReview = try c.decodeIfPresent(Bool.self, forKey: .isImplicitReview) ?? false
        deckID = try c.decodeIfPresent(String.self, forKey: .deckID)
        materialKind = try c.decodeIfPresent(MemoryMaterialKind.self, forKey: .materialKind)
    }
}

public enum DimensionEvaluationStatus: Hashable, Sendable {
    case unassessed
    case assessed(sampleCount: Int, independentSuccessRate: Double, assistedSuccessRate: Double)

    public var displaySummary: String {
        switch self {
        case .unassessed:
            return "尚未评估"
        case .assessed(let count, let indepRate, _):
            return String(format: "%.0f%% 独立提取 (%d 次)", indepRate * 100.0, count)
        }
    }
}

// MARK: - 全局全文搜索与跨文档入口契约（第 16 章）

public enum GlobalSearchDomain: String, CaseIterable, Codable, Identifiable, Sendable {
    case library = "library"
    case dictionary = "dictionary"
    case knowledge = "knowledge"
    case memory = "memory"
    case ocrAnnotation = "ocrAnnotation"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .library: return "资料库"
        case .dictionary: return "词典术语"
        case .knowledge: return "知识节点"
        case .memory: return "记忆材料"
        case .ocrAnnotation: return "OCR与批注"
        }
    }
}

public struct GlobalSearchHit: Identifiable, Hashable, Sendable {
    public let id: String
    public let domain: GlobalSearchDomain
    public let title: String
    public let snippet: String
    public let documentFingerprint: String?
    public let pageIndex: Int?
    public let knowledgeNodeID: UUID?
    public let memoryCardID: UUID?

    public init(
        id: String,
        domain: GlobalSearchDomain,
        title: String,
        snippet: String,
        documentFingerprint: String? = nil,
        pageIndex: Int? = nil,
        knowledgeNodeID: UUID? = nil,
        memoryCardID: UUID? = nil
    ) {
        self.id = id
        self.domain = domain
        self.title = title
        self.snippet = snippet
        self.documentFingerprint = documentFingerprint
        self.pageIndex = pageIndex
        self.knowledgeNodeID = knowledgeNodeID
        self.memoryCardID = memoryCardID
    }
}
