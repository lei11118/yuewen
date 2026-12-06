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

    public init(
        stability: Double = 0,
        difficulty: Double = 0,
        elapsedDays: Int = 0,
        scheduledDays: Int = 0,
        reps: Int = 0,
        lapses: Int = 0,
        phase: FSRSCardPhase = .new,
        dueAt: Date = Date(),
        lastReviewedAt: Date? = nil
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
        updatedAt: Date = Date()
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

/// 第 13.14 节：独立不可变的原始记忆训练日志记录。
public struct ReviewTrainingLogRecord: Identifiable, Hashable, Codable, Sendable {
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
        algorithmVersion: String = "FSRS-5.0",
        parameterVersion: String = "default-19w",
        evaluatedDimension: MemoryAbilityDimension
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
