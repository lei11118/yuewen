import Foundation

/// 全行业全知识科技树 9 大核心领域（对标 UNESCO ISCED-F 2013 与 OpenAlex 全学科脉络，完全独立于文档系统）。
public enum TechTreeDomain: String, CaseIterable, Codable, Identifiable, Hashable, Sendable {
    case foundations = "foundations"
    case computingAI = "computing_ai"
    case naturalSciences = "natural_sciences"
    case lifeMedicine = "life_medicine"
    case engineeringTech = "engineering_tech"
    case economicsBusiness = "economics_business"
    case societyLaw = "society_law"
    case humanitiesArts = "humanities_arts"
    case agricultureServices = "agriculture_services"

    public var id: String { rawValue }

    public var sortIndex: Int {
        switch self {
        case .foundations: return 0
        case .computingAI: return 1
        case .naturalSciences: return 2
        case .lifeMedicine: return 3
        case .engineeringTech: return 4
        case .economicsBusiness: return 5
        case .societyLaw: return 6
        case .humanitiesArts: return 7
        case .agricultureServices: return 8
        }
    }

    public var title: String {
        switch self {
        case .foundations: return "数理逻辑与通识基础"
        case .computingAI: return "信息计算与人工智能"
        case .naturalSciences: return "物理化学与地球宇宙"
        case .lifeMedicine: return "生命科学与现代医学"
        case .engineeringTech: return "工程制造与能源材料"
        case .economicsBusiness: return "经济金融与商业管理"
        case .societyLaw: return "社会心理与法学治理"
        case .humanitiesArts: return "哲学历史与人文艺术"
        case .agricultureServices: return "农林生态与现代服务"
        }
    }

    public var shortTitle: String {
        switch self {
        case .foundations: return "数理通识"
        case .computingAI: return "计算与 AI"
        case .naturalSciences: return "物质科学"
        case .lifeMedicine: return "生命医学"
        case .engineeringTech: return "工程制造"
        case .economicsBusiness: return "经管金融"
        case .societyLaw: return "社科法学"
        case .humanitiesArts: return "人文艺术"
        case .agricultureServices: return "农林服务"
        }
    }

    public var englishSubtitle: String {
        switch self {
        case .foundations: return "Mathematics, Logic & General Literacy"
        case .computingAI: return "Computing, Systems & Artificial Intelligence"
        case .naturalSciences: return "Physics, Chemistry, Earth & Cosmos"
        case .lifeMedicine: return "Biology, Genetics & Clinical Medicine"
        case .engineeringTech: return "Engineering, Energy & Advanced Materials"
        case .economicsBusiness: return "Economics, Finance & Management"
        case .societyLaw: return "Society, Psychology, Education & Law"
        case .humanitiesArts: return "Philosophy, History, Literature & Arts"
        case .agricultureServices: return "Agriculture, Ecology & Modern Services"
        }
    }

    public var symbolName: String {
        switch self {
        case .foundations: return "function"
        case .computingAI: return "cpu"
        case .naturalSciences: return "atom"
        case .lifeMedicine: return "cross.case"
        case .engineeringTech: return "gearshape.2"
        case .economicsBusiness: return "chart.line.uptrend.xyaxis"
        case .societyLaw: return "scale.3d"
        case .humanitiesArts: return "books.vertical"
        case .agricultureServices: return "leaf"
        }
    }

    /// 遵循天文星图分区星云色阶（9 大领域在深色宇宙底布与暖杏纸面上皆清晰可辨）。
    public var accentHex: String {
        switch self {
        case .foundations: return "#3ECF8E"       // 翠玉星辉
        case .computingAI: return "#2CD4D9"       // 青瓷星云
        case .naturalSciences: return "#5B9EFF"   // 天枢星蓝
        case .lifeMedicine: return "#FF786B"      // 朱砂丹辉
        case .engineeringTech: return "#F59E3F"   // 琥珀铜辉
        case .economicsBusiness: return "#E5C158" // 珀金天秤
        case .societyLaw: return "#A78BFA"        // 紫微星纬
        case .humanitiesArts: return "#E879A6"    // 茜红文脉
        case .agricultureServices: return "#84CC5C"// 竹青生息
        }
    }

    public var colorRoleDescription: String {
        switch self {
        case .foundations: return "翡翠主脉"
        case .computingAI: return "青瓷算力"
        case .naturalSciences: return "松翠格物"
        case .lifeMedicine: return "丹朱生命"
        case .engineeringTech: return "日晖造物"
        case .economicsBusiness: return "珀金经世"
        case .societyLaw: return "苍苔法度"
        case .humanitiesArts: return "朱砂文脉"
        case .agricultureServices: return "竹青生息"
        }
    }
}

/// 科技树 4 个纵深能力阶梯。
public enum TechTreeTier: Int, CaseIterable, Comparable, Codable, Identifiable, Hashable, Sendable {
    case literacy = 0
    case core = 1
    case specialization = 2
    case frontier = 3

    public var id: Int { rawValue }

    public static func < (lhs: TechTreeTier, rhs: TechTreeTier) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    public var title: String {
        switch self {
        case .literacy: return "通识启蒙"
        case .core: return "学科基石"
        case .specialization: return "专业精深"
        case .frontier: return "交叉前沿"
        }
    }

    public var englishLabel: String {
        switch self {
        case .literacy: return "Tier 0 · Literacy"
        case .core: return "Tier 1 · Core"
        case .specialization: return "Tier 2 · Specialization"
        case .frontier: return "Tier 3 · Frontier"
        }
    }
}

/// 真实教科书教育学段分阶（从义务教育一路直达人类已知学科最外层边界）。
public enum TechTreeTextbookStage: Int, CaseIterable, Comparable, Codable, Identifiable, Hashable, Sendable {
    case elementary = 0
    case middleSchool = 1
    case highSchool = 2
    case undergraduate = 3
    case graduateResearch = 4
    case frontierHorizon = 5

    public var id: Int { rawValue }

    public static func < (lhs: TechTreeTextbookStage, rhs: TechTreeTextbookStage) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    public var title: String {
        switch self {
        case .elementary: return "小学筑基 · K1–K6"
        case .middleSchool: return "初中通识 · 初一至初三"
        case .highSchool: return "高中分科 · 必修选修"
        case .undergraduate: return "本科核心 · 专业教材"
        case .graduateResearch: return "研博前沿 · 专著创新"
        case .frontierHorizon: return "已知边界 · 最外层合流"
        }
    }

    public var shortTitle: String {
        switch self {
        case .elementary: return "小学"
        case .middleSchool: return "初中"
        case .highSchool: return "高中"
        case .undergraduate: return "本科"
        case .graduateResearch: return "研博"
        case .frontierHorizon: return "最外层边界"
        }
    }

    public var englishLabel: String {
        switch self {
        case .elementary: return "Stage I · Primary"
        case .middleSchool: return "Stage II · Middle School"
        case .highSchool: return "Stage III · High School"
        case .undergraduate: return "Stage IV · Undergraduate"
        case .graduateResearch: return "Stage V · Graduate & Frontier"
        case .frontierHorizon: return "Horizon · Edge of Known"
        }
    }

    public var defaultTier: TechTreeTier {
        switch self {
        case .elementary: return .literacy
        case .middleSchool, .highSchool: return .core
        case .undergraduate: return .specialization
        case .graduateResearch, .frontierHorizon: return .frontier
        }
    }

    public static func fallbackStage(for tier: TechTreeTier) -> TechTreeTextbookStage {
        switch tier {
        case .literacy: return .elementary
        case .core: return .highSchool
        case .specialization: return .undergraduate
        case .frontier: return .graduateResearch
        }
    }
}

/// 单个具体教科书知识点/章回单元（挂在某知识类别节点下，支持逐条打勾积累 XP 与通关率）。
public struct TechTreeKnowledgeUnit: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let textbookRef: String
    public let xp: Int

    public init(
        id: String,
        title: String,
        textbookRef: String = "",
        xp: Int = 20
    ) {
        self.id = id
        self.title = title
        self.textbookRef = textbookRef
        self.xp = max(5, xp)
    }
}

/// 单个知识节点的当前解锁与掌握状态。
public enum TechTreeNodeStatus: String, CaseIterable, Codable, Hashable, Sendable {
    case locked = "locked"
    case available = "available"
    case inProgress = "in_progress"
    case mastered = "mastered"

    public var title: String {
        switch self {
        case .locked: return "未解锁"
        case .available: return "可开启"
        case .inProgress: return "研习中"
        case .mastered: return "已掌握"
        }
    }
}

/// 学习科技树节点模型：代表一个包含多个具体教科书知识点的课程类别，明确刻画学段 (`stage`) 与前置依赖 (`prerequisiteIDs`)。
public struct TechTreeNode: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let subtitle: String
    public let domain: TechTreeDomain
    public let tier: TechTreeTier
    public let stage: TechTreeTextbookStage
    public let summary: String
    public let keyConcepts: [String]
    public let knowledgeUnits: [TechTreeKnowledgeUnit]
    public let estimatedHours: Int
    public let prerequisiteIDs: [String]
    public let isMilestone: Bool
    public let customOrder: Int

    private enum CodingKeys: String, CodingKey {
        case id, title, subtitle, domain, tier, stage, summary, keyConcepts, knowledgeUnits, estimatedHours, prerequisiteIDs, isMilestone, customOrder
    }

    public init(
        id: String,
        title: String,
        subtitle: String = "",
        domain: TechTreeDomain,
        tier: TechTreeTier,
        stage: TechTreeTextbookStage? = nil,
        summary: String = "",
        keyConcepts: [String] = [],
        knowledgeUnits: [TechTreeKnowledgeUnit] = [],
        estimatedHours: Int = 12,
        prerequisiteIDs: [String] = [],
        isMilestone: Bool = false,
        customOrder: Int = 0
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.domain = domain
        self.tier = tier
        self.stage = stage ?? TechTreeTextbookStage.fallbackStage(for: tier)
        self.summary = summary
        self.keyConcepts = keyConcepts
        self.knowledgeUnits = knowledgeUnits
        self.estimatedHours = max(1, estimatedHours)
        self.prerequisiteIDs = prerequisiteIDs
        self.isMilestone = isMilestone
        self.customOrder = customOrder
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        subtitle = try c.decodeIfPresent(String.self, forKey: .subtitle) ?? ""
        domain = try c.decode(TechTreeDomain.self, forKey: .domain)
        tier = try c.decode(TechTreeTier.self, forKey: .tier)
        stage = try c.decodeIfPresent(TechTreeTextbookStage.self, forKey: .stage)
            ?? TechTreeTextbookStage.fallbackStage(for: tier)
        summary = try c.decodeIfPresent(String.self, forKey: .summary) ?? ""
        keyConcepts = try c.decodeIfPresent([String].self, forKey: .keyConcepts) ?? []
        knowledgeUnits = try c.decodeIfPresent([TechTreeKnowledgeUnit].self, forKey: .knowledgeUnits) ?? []
        estimatedHours = max(1, try c.decodeIfPresent(Int.self, forKey: .estimatedHours) ?? 12)
        prerequisiteIDs = try c.decodeIfPresent([String].self, forKey: .prerequisiteIDs) ?? []
        isMilestone = try c.decodeIfPresent(Bool.self, forKey: .isMilestone) ?? false
        customOrder = try c.decodeIfPresent(Int.self, forKey: .customOrder) ?? 0
    }

    /// 实际参与量化统计的具体教科书知识点条目（优先使用显式 `knowledgeUnits`，导入图谱自动按核心概念生成可勾选单元）。
    public var resolvedKnowledgeUnits: [TechTreeKnowledgeUnit] {
        if !knowledgeUnits.isEmpty {
            return knowledgeUnits
        }
        if !keyConcepts.isEmpty {
            let eachXP = max(12, (estimatedHours * 10) / max(1, keyConcepts.count))
            return keyConcepts.enumerated().map { idx, concept in
                TechTreeKnowledgeUnit(
                    id: "\(id)::u\(idx)",
                    title: concept,
                    textbookRef: subtitle.isEmpty ? stage.shortTitle : subtitle,
                    xp: eachXP
                )
            }
        }
        return [
            TechTreeKnowledgeUnit(
                id: "\(id)::u0",
                title: title,
                textbookRef: stage.shortTitle,
                xp: max(20, estimatedHours * 10)
            )
        ]
    }

    public var totalXP: Int {
        resolvedKnowledgeUnits.reduce(0) { $0 + $1.xp } + (isMilestone ? 60 : 0)
    }
}

/// DAG 校验模式：内置图谱执行全链路严格连通校验，用户导入图谱允许分支叶子与多起点并对孤立点给警告。
public enum TechTreeValidationMode: String, Codable, Hashable, Sendable {
    case builtInStrict = "built_in_strict"
    case userImported = "user_imported"
}

public struct TechTreeDanglingPrerequisite: Codable, Equatable, Hashable, Sendable {
    public let nodeID: String
    public let missingPrerequisiteID: String

    public init(nodeID: String, missingPrerequisiteID: String) {
        self.nodeID = nodeID
        self.missingPrerequisiteID = missingPrerequisiteID
    }
}

public enum TechTreeValidationError: LocalizedError, Equatable, Hashable, Sendable {
    case emptyGraph
    case duplicateNodeIDs([String])
    case danglingPrerequisites([TechTreeDanglingPrerequisite])
    case cycleDetected(cyclePath: [String])
    case isolatedNodesInStrictMode([String])
    case missingPrerequisitesInStrictMode([String])
    case missingNextStepsInStrictMode([String])

    public var errorDescription: String? {
        switch self {
        case .emptyGraph:
            return "科技树节点列表为空，至少需要包含 1 个有效知识节点。"
        case .duplicateNodeIDs(let ids):
            return "存在重复的节点标识符：\(ids.joined(separator: "、"))。"
        case .danglingPrerequisites(let refs):
            let desc = refs.prefix(5).map { "\($0.nodeID) -> 缺失前置「\($0.missingPrerequisiteID)」" }.joined(separator: "；")
            return "存在悬空前置依赖（引用的前置节点不存在）：\(desc)。"
        case .cycleDetected(let cyclePath):
            return "科技树必须是无环有向图（DAG），检测到依赖环路：\(cyclePath.joined(separator: " -> "))。"
        case .isolatedNodesInStrictMode(let ids):
            return "严格模式校验失败：发现孤立节点（无前置也无下一步路线）：\(ids.joined(separator: "、"))。"
        case .missingPrerequisitesInStrictMode(let ids):
            return "严格模式校验失败：非通识启蒙层级节点缺少前置依赖：\(ids.joined(separator: "、"))。"
        case .missingNextStepsInStrictMode(let ids):
            return "严格模式校验失败：非交叉前沿层级节点缺少下一步推进路线：\(ids.joined(separator: "、"))。"
        }
    }
}

public struct TechTreeValidationReport: Codable, Equatable, Hashable, Sendable {
    public let isValid: Bool
    public let isolatedNodeIDs: [String]
    public let warnings: [String]
    public let rootNodeIDs: [String]
    public let frontierNodeIDs: [String]
    public let edgeCount: Int

    public init(
        isValid: Bool,
        isolatedNodeIDs: [String] = [],
        warnings: [String] = [],
        rootNodeIDs: [String] = [],
        frontierNodeIDs: [String] = [],
        edgeCount: Int = 0
    ) {
        self.isValid = isValid
        self.isolatedNodeIDs = isolatedNodeIDs
        self.warnings = warnings
        self.rootNodeIDs = rootNodeIDs
        self.frontierNodeIDs = frontierNodeIDs
        self.edgeCount = edgeCount
    }
}

/// 完整学习科技树有向无环图（DAG）。
public struct TechTreeGraph: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let subtitle: String
    public let sourceFormat: String
    public let revision: Int
    public let nodes: [TechTreeNode]
    public let createdAt: Date

    public init(
        id: String,
        title: String,
        subtitle: String = "",
        sourceFormat: String = "built-in",
        revision: Int = 1,
        nodes: [TechTreeNode],
        createdAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.sourceFormat = sourceFormat
        self.revision = max(1, revision)
        self.nodes = nodes
        self.createdAt = createdAt
    }

    public func node(for id: String) -> TechTreeNode? {
        nodes.first { $0.id == id }
    }

    /// 校验科技树图结构（重复 ID、悬空前置、Kahn 环路检测 + 模式专属连通性检查）。
    @discardableResult
    public func validateDAG(mode: TechTreeValidationMode = .userImported) throws -> TechTreeValidationReport {
        guard !nodes.isEmpty else {
            throw TechTreeValidationError.emptyGraph
        }

        // 1. 重复 ID 检测
        var seenIDs = Set<String>()
        var duplicateIDs: [String] = []
        for node in nodes {
            if !seenIDs.insert(node.id).inserted, !duplicateIDs.contains(node.id) {
                duplicateIDs.append(node.id)
            }
        }
        if !duplicateIDs.isEmpty {
            throw TechTreeValidationError.duplicateNodeIDs(duplicateIDs)
        }

        // 2. 悬空前置依赖检测
        var dangling: [TechTreeDanglingPrerequisite] = []
        for node in nodes {
            for prereqID in node.prerequisiteIDs where !seenIDs.contains(prereqID) {
                dangling.append(TechTreeDanglingPrerequisite(nodeID: node.id, missingPrerequisiteID: prereqID))
            }
        }
        if !dangling.isEmpty {
            throw TechTreeValidationError.danglingPrerequisites(dangling)
        }

        // 3. 构建规范邻接表与入度表（去重边）
        var adjacency: [String: [String]] = [:]
        var uniquePrereqs: [String: [String]] = [:]
        var inDegree: [String: Int] = [:]
        var edgeCount = 0

        for node in nodes {
            adjacency[node.id] = []
            inDegree[node.id] = 0
        }

        for node in nodes {
            var deduped: [String] = []
            var seenPrereq = Set<String>()
            for prereq in node.prerequisiteIDs where seenPrereq.insert(prereq).inserted {
                deduped.append(prereq)
                adjacency[prereq, default: []].append(node.id)
                inDegree[node.id, default: 0] += 1
                edgeCount += 1
            }
            uniquePrereqs[node.id] = deduped
        }

        // 4. Kahn 拓扑排序与环路检测
        var queue: [String] = nodes.compactMap { (inDegree[$0.id] ?? 0) == 0 ? $0.id : nil }
        var queueCursor = 0
        var visitedCount = 0
        var remainingInDegree = inDegree

        while queueCursor < queue.count {
            let current = queue[queueCursor]
            queueCursor += 1
            visitedCount += 1

            for next in adjacency[current] ?? [] {
                let updated = (remainingInDegree[next] ?? 0) - 1
                remainingInDegree[next] = updated
                if updated == 0 {
                    queue.append(next)
                }
            }
        }

        if visitedCount < nodes.count {
            let cycleNodes = nodes.map(\.id).filter { (remainingInDegree[$0] ?? 0) > 0 }
            let cyclePath = findRepresentativeCycle(among: Set(cycleNodes), prerequisites: uniquePrereqs)
            throw TechTreeValidationError.cycleDetected(cyclePath: cyclePath)
        }

        // 5. 拓扑统计：起点、终点与真正孤立节点
        let rootNodeIDs = nodes.compactMap { (uniquePrereqs[$0.id]?.isEmpty ?? true) ? $0.id : nil }
        let frontierNodeIDs = nodes.compactMap { (adjacency[$0.id]?.isEmpty ?? true) ? $0.id : nil }
        let isolatedNodeIDs = nodes.compactMap { node -> String? in
            let hasIn = !(uniquePrereqs[node.id]?.isEmpty ?? true)
            let hasOut = !(adjacency[node.id]?.isEmpty ?? true)
            return (!hasIn && !hasOut) ? node.id : nil
        }

        var warnings: [String] = []

        switch mode {
        case .builtInStrict:
            if nodes.count > 1 && !isolatedNodeIDs.isEmpty {
                throw TechTreeValidationError.isolatedNodesInStrictMode(isolatedNodeIDs)
            }
            let nonRootMissingPrereq = nodes.compactMap { node -> String? in
                guard node.tier != .literacy else { return nil }
                return (uniquePrereqs[node.id]?.isEmpty ?? true) ? node.id : nil
            }
            if !nonRootMissingPrereq.isEmpty {
                throw TechTreeValidationError.missingPrerequisitesInStrictMode(nonRootMissingPrereq)
            }
            let nonFrontierMissingNext = nodes.compactMap { node -> String? in
                guard node.tier != .frontier else { return nil }
                return (adjacency[node.id]?.isEmpty ?? true) ? node.id : nil
            }
            if !nonFrontierMissingNext.isEmpty {
                throw TechTreeValidationError.missingNextStepsInStrictMode(nonFrontierMissingNext)
            }

        case .userImported:
            if nodes.count > 1 && !isolatedNodeIDs.isEmpty {
                let preview = isolatedNodeIDs.prefix(6).joined(separator: "、")
                warnings.append("检测到 \(isolatedNodeIDs.count) 个孤立节点（既无前置依赖也无下一步路线）：\(preview)")
            }
            if rootNodeIDs.isEmpty {
                warnings.append("图谱未检测到无前置依赖的起点节点。")
            }
        }

        return TechTreeValidationReport(
            isValid: true,
            isolatedNodeIDs: isolatedNodeIDs,
            warnings: warnings,
            rootNodeIDs: rootNodeIDs,
            frontierNodeIDs: frontierNodeIDs,
            edgeCount: edgeCount
        )
    }

    /// 获取指定节点的直接下一步节点 ID 列表（稳定排序）。
    public func nextStepIDs(for nodeID: String) -> [String] {
        nextStepNodes(for: nodeID).map(\.id)
    }

    /// 获取指定节点的直接下一步节点列表（按层级、领域、自定义顺序与标题稳定排序）。
    public func nextStepNodes(for nodeID: String) -> [TechTreeNode] {
        nodes
            .filter { $0.prerequisiteIDs.contains(nodeID) }
            .sorted { lhs, rhs in
                if lhs.tier != rhs.tier { return lhs.tier < rhs.tier }
                if lhs.customOrder != rhs.customOrder { return lhs.customOrder < rhs.customOrder }
                return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
            }
    }

    /// 计算节点在给定掌握集合与学习中集合下的解锁状态。
    public func unlockState(
        for nodeID: String,
        masteredIDs: Set<String>,
        inProgressIDs: Set<String>
    ) -> TechTreeNodeStatus {
        guard let target = node(for: nodeID) else {
            return .locked
        }
        if masteredIDs.contains(nodeID) {
            return .mastered
        }
        let allPrerequisitesMastered = target.prerequisiteIDs.allSatisfy { masteredIDs.contains($0) }
        guard allPrerequisitesMastered else {
            return .locked
        }
        if inProgressIDs.contains(nodeID) {
            return .inProgress
        }
        return .available
    }

    /// 追溯指定节点的全部上游前置祖先 ID（不含自身，带防环保护）。
    public func ancestors(of nodeID: String) -> [String] {
        let nodeByID = Dictionary(uniqueKeysWithValues: nodes.map { ($0.id, $0) })
        guard let start = nodeByID[nodeID] else { return [] }

        var visited = Set<String>([nodeID])
        var queue = start.prerequisiteIDs
        var result: [String] = []
        var cursor = 0

        while cursor < queue.count {
            let current = queue[cursor]
            cursor += 1
            guard visited.insert(current).inserted else { continue }
            result.append(current)
            if let prereqNode = nodeByID[current] {
                queue.append(contentsOf: prereqNode.prerequisiteIDs)
            }
        }
        return result
    }

    /// 追溯指定节点的全部下游后继节点 ID（不含自身，带防环保护）。
    public func descendants(of nodeID: String) -> [String] {
        var outgoing: [String: [String]] = [:]
        for node in nodes {
            for prereq in node.prerequisiteIDs {
                outgoing[prereq, default: []].append(node.id)
            }
        }
        guard nodes.contains(where: { $0.id == nodeID }) else { return [] }

        var visited = Set<String>([nodeID])
        var queue = outgoing[nodeID] ?? []
        var result: [String] = []
        var cursor = 0

        while cursor < queue.count {
            let current = queue[cursor]
            cursor += 1
            guard visited.insert(current).inserted else { continue }
            result.append(current)
            queue.append(contentsOf: outgoing[current] ?? [])
        }
        return result
    }

    /// 返回 Kahn 拓扑有序的节点序列（若存在环则附加剩余节点）。
    public func topologicalOrder() -> [TechTreeNode] {
        let nodeByID = Dictionary(uniqueKeysWithValues: nodes.map { ($0.id, $0) })
        var adjacency: [String: [String]] = [:]
        var inDegree: [String: Int] = [:]

        for node in nodes {
            adjacency[node.id] = []
            inDegree[node.id] = 0
        }
        for node in nodes {
            var seen = Set<String>()
            for prereq in node.prerequisiteIDs where nodeByID[prereq] != nil && seen.insert(prereq).inserted {
                adjacency[prereq, default: []].append(node.id)
                inDegree[node.id, default: 0] += 1
            }
        }

        var queue = nodes
            .filter { (inDegree[$0.id] ?? 0) == 0 }
            .sorted { lhs, rhs in
                if lhs.tier != rhs.tier { return lhs.tier < rhs.tier }
                if lhs.customOrder != rhs.customOrder { return lhs.customOrder < rhs.customOrder }
                return lhs.id < rhs.id
            }
            .map(\.id)

        var ordered: [TechTreeNode] = []
        var seenOut = Set<String>()
        var cursor = 0
        while cursor < queue.count {
            let id = queue[cursor]
            cursor += 1
            if let n = nodeByID[id], seenOut.insert(id).inserted {
                ordered.append(n)
            }
            for next in adjacency[id] ?? [] {
                let d = (inDegree[next] ?? 0) - 1
                inDegree[next] = d
                if d == 0 {
                    queue.append(next)
                }
            }
        }

        if ordered.count < nodes.count {
            for node in nodes where !seenOut.contains(node.id) {
                ordered.append(node)
            }
        }
        return ordered
    }

    private func findRepresentativeCycle(
        among candidates: Set<String>,
        prerequisites: [String: [String]]
    ) -> [String] {
        // 沿着前置边逆向/正向在环子图中 DFS 提取闭合环路 [A -> B -> ... -> A]
        var forward: [String: [String]] = [:]
        for nodeID in candidates {
            for prereq in prerequisites[nodeID] ?? [] where candidates.contains(prereq) {
                forward[prereq, default: []].append(nodeID)
            }
        }

        var state: [String: Int] = [:] // 0/nil: unvisited, 1: visiting, 2: done
        var stack: [String] = []

        func dfs(_ u: String) -> [String]? {
            state[u] = 1
            stack.append(u)
            for v in forward[u] ?? [] {
                if state[v] == 1 {
                    if let idx = stack.firstIndex(of: v) {
                        return Array(stack[idx...]) + [v]
                    }
                    return [u, v, u]
                }
                if state[v] == nil, let found = dfs(v) {
                    return found
                }
            }
            stack.removeLast()
            state[u] = 2
            return nil
        }

        for id in candidates.sorted() {
            if state[id] == nil, let cycle = dfs(id) {
                return cycle
            }
        }
        return candidates.sorted()
    }
}

/// 单棵科技树独立学习进度状态（完全独立于文档/生词/书签，支持原子持久化与知识点级量化进度）。
public struct TechTreeProgressState: Codable, Equatable, Hashable, Sendable {
    public let graphID: String
    public var masteredNodeIDs: Set<String>
    public var inProgressNodeIDs: Set<String>
    public var bookmarkedGoalNodeIDs: Set<String>
    public var personalNotes: [String: String]
    public var completedUnitIDsByNode: [String: Set<String>]
    public var updatedAt: Date

    private enum CodingKeys: String, CodingKey {
        case graphID, masteredNodeIDs, inProgressNodeIDs, bookmarkedGoalNodeIDs, personalNotes, completedUnitIDsByNode, updatedAt
    }

    public init(
        graphID: String,
        masteredNodeIDs: Set<String> = [],
        inProgressNodeIDs: Set<String> = [],
        bookmarkedGoalNodeIDs: Set<String> = [],
        personalNotes: [String: String] = [:],
        completedUnitIDsByNode: [String: Set<String>] = [:],
        updatedAt: Date = Date()
    ) {
        self.graphID = graphID
        self.masteredNodeIDs = masteredNodeIDs
        self.inProgressNodeIDs = inProgressNodeIDs
        self.bookmarkedGoalNodeIDs = bookmarkedGoalNodeIDs
        self.personalNotes = personalNotes
        self.completedUnitIDsByNode = completedUnitIDsByNode
        self.updatedAt = updatedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        graphID = try c.decode(String.self, forKey: .graphID)
        masteredNodeIDs = try c.decodeIfPresent(Set<String>.self, forKey: .masteredNodeIDs) ?? []
        inProgressNodeIDs = try c.decodeIfPresent(Set<String>.self, forKey: .inProgressNodeIDs) ?? []
        bookmarkedGoalNodeIDs = try c.decodeIfPresent(Set<String>.self, forKey: .bookmarkedGoalNodeIDs) ?? []
        personalNotes = try c.decodeIfPresent([String: String].self, forKey: .personalNotes) ?? [:]
        completedUnitIDsByNode = try c.decodeIfPresent([String: Set<String>].self, forKey: .completedUnitIDsByNode) ?? [:]
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date()
    }

    public func completedUnitIDs(for node: TechTreeNode) -> Set<String> {
        let validIDs = Set(node.resolvedKnowledgeUnits.map(\.id))
        if masteredNodeIDs.contains(node.id) {
            return validIDs
        }
        return (completedUnitIDsByNode[node.id] ?? []).intersection(validIDs)
    }
}

/// 分学段进度汇总。
public struct TechTreeStageBreakdown: Identifiable, Equatable, Hashable, Sendable {
    public var id: TechTreeTextbookStage { stage }
    public let stage: TechTreeTextbookStage
    public let totalNodes: Int
    public let masteredNodes: Int
    public let totalUnits: Int
    public let completedUnits: Int

    public var ratio: Double {
        guard totalUnits > 0 else { return 0 }
        return Double(completedUnits) / Double(totalUnits)
    }
}

/// 分领域进度汇总。
public struct TechTreeDomainBreakdown: Identifiable, Equatable, Hashable, Sendable {
    public var id: TechTreeDomain { domain }
    public let domain: TechTreeDomain
    public let totalNodes: Int
    public let masteredNodes: Int
    public let totalUnits: Int
    public let completedUnits: Int

    public var ratio: Double {
        guard totalUnits > 0 else { return 0 }
        return Double(completedUnits) / Double(totalUnits)
    }
}

/// 推荐下一战学习任务（"该向哪里努力"）。
public struct TechTreeQuestRecommendation: Identifiable, Equatable, Hashable, Sendable {
    public var id: String { node.id }
    public let node: TechTreeNode
    public let status: TechTreeNodeStatus
    public let completedUnits: Int
    public let totalUnits: Int
    public let remainingXP: Int
    public let isBookmarked: Bool
    public let reason: String
}

/// 可量化全系统打怪升级总览模型。
public struct TechTreeQuantifiedMetrics: Equatable, Hashable, Sendable {
    public let totalNodes: Int
    public let masteredNodes: Int
    public let inProgressNodes: Int
    public let availableNodes: Int
    public let lockedNodes: Int
    public let totalKnowledgeUnits: Int
    public let completedKnowledgeUnits: Int
    public let totalHours: Int
    public let completedHours: Int
    public let earnedXP: Int
    public let totalXP: Int
    public let level: Int
    public let xpIntoCurrentLevel: Int
    public let xpNeededForNextLevel: Int
    public let rankTitle: String
    public let rankEnglishTitle: String
    public let frontierHorizonNodesTotal: Int
    public let frontierHorizonNodesMastered: Int
    public let stageBreakdowns: [TechTreeStageBreakdown]
    public let domainBreakdowns: [TechTreeDomainBreakdown]
    public let recommendedQuests: [TechTreeQuestRecommendation]

    public var masteryRatio: Double {
        guard totalKnowledgeUnits > 0 else { return 0 }
        return Double(completedKnowledgeUnits) / Double(totalKnowledgeUnits)
    }

    public var levelProgressRatio: Double {
        guard xpNeededForNextLevel > 0 else { return 1.0 }
        return min(1.0, max(0.0, Double(xpIntoCurrentLevel) / Double(xpNeededForNextLevel)))
    }

    /// 当全部已知教科书类别与最外层知识单元均被征服时，宣告踏入「真正人类未至区域」。
    public var isAllKnowledgeConquered: Bool {
        totalNodes > 0 && masteredNodes == totalNodes && completedKnowledgeUnits == totalKnowledgeUnits
    }
}

extension TechTreeGraph {
    /// 计算整棵科技树的精确可量化升级数据、分学段/分学科分布与下一步推进推荐。
    public func computeQuantifiedMetrics(progress: TechTreeProgressState) -> TechTreeQuantifiedMetrics {
        let totalNodes = nodes.count
        var masteredNodes = 0
        var inProgressNodes = 0
        var availableNodes = 0
        var lockedNodes = 0

        var totalUnits = 0
        var completedUnits = 0
        var totalHours = 0
        var completedHours = 0
        var earnedXP = 0
        var totalXP = 0

        var horizonTotal = 0
        var horizonMastered = 0

        var stageAgg: [TechTreeTextbookStage: (tn: Int, mn: Int, tu: Int, cu: Int)] = [:]
        var domainAgg: [TechTreeDomain: (tn: Int, mn: Int, tu: Int, cu: Int)] = [:]
        var quests: [(score: Int, rec: TechTreeQuestRecommendation)] = []

        var outgoingCounts: [String: Int] = [:]
        for n in nodes {
            for p in Set(n.prerequisiteIDs) {
                outgoingCounts[p, default: 0] += 1
            }
        }

        for node in nodes {
            let status = unlockState(
                for: node.id,
                masteredIDs: progress.masteredNodeIDs,
                inProgressIDs: progress.inProgressNodeIDs
            )
            switch status {
            case .mastered: masteredNodes += 1
            case .inProgress: inProgressNodes += 1
            case .available: availableNodes += 1
            case .locked: lockedNodes += 1
            }

            let units = node.resolvedKnowledgeUnits
            let completedSet = progress.completedUnitIDs(for: node)
            let nodeTotalUnits = units.count
            let nodeDoneUnits = (status == .mastered) ? nodeTotalUnits : completedSet.count

            totalUnits += nodeTotalUnits
            completedUnits += nodeDoneUnits
            totalHours += node.estimatedHours

            let nodeUnitTotalXP = units.reduce(0) { $0 + $1.xp }
            let milestoneBonus = node.isMilestone ? 60 : 0
            let nodeTotalXP = nodeUnitTotalXP + milestoneBonus
            totalXP += nodeTotalXP

            let nodeEarnedXP: Int
            if status == .mastered {
                nodeEarnedXP = nodeTotalXP
                completedHours += node.estimatedHours
            } else {
                nodeEarnedXP = units.reduce(0) { partial, unit in
                    completedSet.contains(unit.id) ? (partial + unit.xp) : partial
                }
                if nodeTotalUnits > 0 {
                    completedHours += Int((Double(node.estimatedHours) * Double(nodeDoneUnits) / Double(nodeTotalUnits)).rounded(.down))
                }
            }
            earnedXP += nodeEarnedXP

            if node.stage == .frontierHorizon {
                horizonTotal += 1
                if status == .mastered { horizonMastered += 1 }
            }

            var sCur = stageAgg[node.stage] ?? (0, 0, 0, 0)
            sCur.tn += 1
            if status == .mastered { sCur.mn += 1 }
            sCur.tu += nodeTotalUnits
            sCur.cu += nodeDoneUnits
            stageAgg[node.stage] = sCur

            var dCur = domainAgg[node.domain] ?? (0, 0, 0, 0)
            dCur.tn += 1
            if status == .mastered { dCur.mn += 1 }
            dCur.tu += nodeTotalUnits
            dCur.cu += nodeDoneUnits
            domainAgg[node.domain] = dCur

            if status == .inProgress || status == .available {
                let isBookmarked = progress.bookmarkedGoalNodeIDs.contains(node.id)
                let impact = outgoingCounts[node.id] ?? 0
                let score =
                    (isBookmarked ? 10_000 : 0)
                    + (status == .inProgress ? 2_500 : 0)
                    + (5 - node.stage.rawValue) * 300
                    + min(6, impact) * 60
                    + (nodeDoneUnits * 40)
                let reason: String
                if isBookmarked {
                    reason = "关注目标 · 已解锁待攻克"
                } else if status == .inProgress {
                    reason = "研习推进中（\(nodeDoneUnits)/\(nodeTotalUnits) 知识点）"
                } else if node.stage == .frontierHorizon {
                    reason = "最外层人类边界总攻关"
                } else if impact >= 2 {
                    reason = "枢纽节点 · 解锁 \(impact) 项后续学科"
                } else {
                    reason = "前置已齐 · \(node.stage.shortTitle)推荐"
                }
                quests.append((
                    score,
                    TechTreeQuestRecommendation(
                        node: node,
                        status: status,
                        completedUnits: nodeDoneUnits,
                        totalUnits: nodeTotalUnits,
                        remainingXP: max(0, nodeTotalXP - nodeEarnedXP),
                        isBookmarked: isBookmarked,
                        reason: reason
                    )
                ))
            }
        }

        let ratio = totalUnits > 0 ? min(1.0, max(0.0, Double(completedUnits) / Double(totalUnits))) : 0.0
        let isAllConquered = totalNodes > 0 && masteredNodes == totalNodes && completedUnits == totalUnits

        let level: Int
        let xpInto: Int
        let xpNeeded: Int
        if isAllConquered {
            level = 100
            xpInto = 0
            xpNeeded = 0
        } else {
            let scaledLevel = min(99, max(1, 1 + Int((pow(ratio, 0.78) * 98.0).rounded(.down))))
            let prevRatio = scaledLevel <= 1 ? 0.0 : pow(Double(scaledLevel - 1) / 98.0, 1.0 / 0.78)
            let nextRatio = scaledLevel >= 99 ? 1.0 : pow(Double(scaledLevel) / 98.0, 1.0 / 0.78)
            let floorXP = Int((prevRatio * Double(max(1, totalXP))).rounded(.down))
            let ceilXP = max(floorXP + 50, Int((nextRatio * Double(max(1, totalXP))).rounded(.up)))
            level = scaledLevel
            xpInto = max(0, earnedXP - floorXP)
            xpNeeded = max(1, ceilXP - floorXP)
        }

        let (rankTitle, rankEnglishTitle): (String, String) = {
            if isAllConquered {
                return ("人类未至区域触碰者 · Frontier Pioneer", "Uncharted Frontier Pioneer")
            }
            if ratio >= 0.85 {
                return ("已知边界守望者", "Known Horizon Pathfinder")
            }
            if ratio >= 0.62 {
                return ("跨学科大宗师", "Interdisciplinary Master")
            }
            if ratio >= 0.38 {
                return ("大学博识学者", "Polymath Scholar")
            }
            if ratio >= 0.18 {
                return ("高中破壁行者", "Curriculum Voyager")
            }
            if ratio >= 0.05 {
                return ("义务筑基学徒", "Foundation Apprentice")
            }
            return ("启蒙执灯人", "Knowledge Seeker")
        }()

        let stageBreakdowns = TechTreeTextbookStage.allCases.compactMap { st -> TechTreeStageBreakdown? in
            guard let agg = stageAgg[st], agg.tn > 0 else { return nil }
            return TechTreeStageBreakdown(stage: st, totalNodes: agg.tn, masteredNodes: agg.mn, totalUnits: agg.tu, completedUnits: agg.cu)
        }

        let domainBreakdowns = TechTreeDomain.allCases.compactMap { dom -> TechTreeDomainBreakdown? in
            guard let agg = domainAgg[dom], agg.tn > 0 else { return nil }
            return TechTreeDomainBreakdown(domain: dom, totalNodes: agg.tn, masteredNodes: agg.mn, totalUnits: agg.tu, completedUnits: agg.cu)
        }

        let topQuests = quests.sorted {
            if $0.score != $1.score { return $0.score > $1.score }
            return $0.rec.node.customOrder < $1.rec.node.customOrder
        }.prefix(5).map(\.rec)

        return TechTreeQuantifiedMetrics(
            totalNodes: totalNodes,
            masteredNodes: masteredNodes,
            inProgressNodes: inProgressNodes,
            availableNodes: availableNodes,
            lockedNodes: lockedNodes,
            totalKnowledgeUnits: totalUnits,
            completedKnowledgeUnits: completedUnits,
            totalHours: totalHours,
            completedHours: completedHours,
            earnedXP: earnedXP,
            totalXP: totalXP,
            level: level,
            xpIntoCurrentLevel: xpInto,
            xpNeededForNextLevel: xpNeeded,
            rankTitle: rankTitle,
            rankEnglishTitle: rankEnglishTitle,
            frontierHorizonNodesTotal: horizonTotal,
            frontierHorizonNodesMastered: horizonMastered,
            stageBreakdowns: stageBreakdowns,
            domainBreakdowns: domainBreakdowns,
            recommendedQuests: topQuests
        )
    }
}
