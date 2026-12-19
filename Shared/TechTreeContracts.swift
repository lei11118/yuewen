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

    /// 遵循精装书斋双色棱角规范的领域点缀色阶（十六进制与语义描述）。
    public var accentHex: String {
        switch self {
        case .foundations: return "#33A271"
        case .computingAI: return "#2B8A7E"
        case .naturalSciences: return "#4C8C6B"
        case .lifeMedicine: return "#D96B38"
        case .engineeringTech: return "#E67E37"
        case .economicsBusiness: return "#C5922C"
        case .societyLaw: return "#5C8A6D"
        case .humanitiesArts: return "#CF6631"
        case .agricultureServices: return "#3E8E58"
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

/// 学习科技树节点模型：每步均明确刻画前置依赖 (`prerequisiteIDs`) 与结构定位。
public struct TechTreeNode: Identifiable, Codable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let subtitle: String
    public let domain: TechTreeDomain
    public let tier: TechTreeTier
    public let summary: String
    public let keyConcepts: [String]
    public let estimatedHours: Int
    public let prerequisiteIDs: [String]
    public let isMilestone: Bool
    public let customOrder: Int

    public init(
        id: String,
        title: String,
        subtitle: String = "",
        domain: TechTreeDomain,
        tier: TechTreeTier,
        summary: String = "",
        keyConcepts: [String] = [],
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
        self.summary = summary
        self.keyConcepts = keyConcepts
        self.estimatedHours = max(1, estimatedHours)
        self.prerequisiteIDs = prerequisiteIDs
        self.isMilestone = isMilestone
        self.customOrder = customOrder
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

/// 单棵科技树独立学习进度状态（完全独立于文档/生词/书签，支持原子持久化）。
public struct TechTreeProgressState: Codable, Equatable, Hashable, Sendable {
    public let graphID: String
    public var masteredNodeIDs: Set<String>
    public var inProgressNodeIDs: Set<String>
    public var bookmarkedGoalNodeIDs: Set<String>
    public var personalNotes: [String: String]
    public var updatedAt: Date

    public init(
        graphID: String,
        masteredNodeIDs: Set<String> = [],
        inProgressNodeIDs: Set<String> = [],
        bookmarkedGoalNodeIDs: Set<String> = [],
        personalNotes: [String: String] = [:],
        updatedAt: Date = Date()
    ) {
        self.graphID = graphID
        self.masteredNodeIDs = masteredNodeIDs
        self.inProgressNodeIDs = inProgressNodeIDs
        self.bookmarkedGoalNodeIDs = bookmarkedGoalNodeIDs
        self.personalNotes = personalNotes
        self.updatedAt = updatedAt
    }
}
