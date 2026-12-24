import Foundation

/// R4 科技树独立持久化快照（完全独立于 UserDatabaseStore 与阅读文档/生词/书签库）。
public struct TechTreeStoreSnapshot: Codable, Equatable, Sendable {
    public static let defaultBuiltInGraphID = "yuewen.builtin.all_industry.v1"

    public var schemaVersion: Int
    public var activeGraphID: String
    public var customGraphs: [TechTreeGraph]
    public var progressByGraphID: [String: TechTreeProgressState]

    public init(
        schemaVersion: Int = 1,
        activeGraphID: String = TechTreeStoreSnapshot.defaultBuiltInGraphID,
        customGraphs: [TechTreeGraph] = [],
        progressByGraphID: [String: TechTreeProgressState] = [:]
    ) {
        self.schemaVersion = schemaVersion
        self.activeGraphID = activeGraphID
        self.customGraphs = customGraphs
        self.progressByGraphID = progressByGraphID
    }
}

/// 独立原子 JSON 存储 actor：负责持久化用户自定义科技树、当前激活树 ID 及各树独立学习进度。
public actor TechTreeStore {
    private let storageURL: URL
    private var cachedSnapshot: TechTreeStoreSnapshot?

    public init(storageURL: URL? = nil) {
        self.storageURL = storageURL ?? Self.defaultStorageURL()
    }

    public static func defaultStorageURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        return base
            .appendingPathComponent("YuewenTechTree", isDirectory: true)
            .appendingPathComponent("tech_tree_state.json", isDirectory: false)
    }

    public func loadSnapshot() -> TechTreeStoreSnapshot {
        if let cachedSnapshot {
            return cachedSnapshot
        }
        let loaded = Self.readSnapshotFromDisk(at: storageURL) ?? TechTreeStoreSnapshot()
        cachedSnapshot = loaded
        return loaded
    }

    public func activeGraphID() -> String {
        loadSnapshot().activeGraphID
    }

    public func setActiveGraphID(_ graphID: String) throws {
        var snapshot = loadSnapshot()
        snapshot.activeGraphID = graphID
        try persist(snapshot)
    }

    public func loadCustomGraphs() -> [TechTreeGraph] {
        loadSnapshot().customGraphs
    }

    public func saveCustomGraphs(_ graphs: [TechTreeGraph]) throws {
        var snapshot = loadSnapshot()
        snapshot.customGraphs = graphs
        try persist(snapshot)
    }

    public func upsertCustomGraph(_ graph: TechTreeGraph, activate: Bool = false) throws {
        var snapshot = loadSnapshot()
        if let index = snapshot.customGraphs.firstIndex(where: { $0.id == graph.id }) {
            snapshot.customGraphs[index] = graph
        } else {
            snapshot.customGraphs.append(graph)
        }
        if activate {
            snapshot.activeGraphID = graph.id
        }
        try persist(snapshot)
    }

    public func deleteCustomGraph(id graphID: String) throws {
        var snapshot = loadSnapshot()
        snapshot.customGraphs.removeAll { $0.id == graphID }
        snapshot.progressByGraphID.removeValue(forKey: graphID)
        if snapshot.activeGraphID == graphID {
            snapshot.activeGraphID = TechTreeStoreSnapshot.defaultBuiltInGraphID
        }
        try persist(snapshot)
    }

    public func progressState(for graphID: String) -> TechTreeProgressState {
        let snapshot = loadSnapshot()
        return snapshot.progressByGraphID[graphID] ?? TechTreeProgressState(graphID: graphID)
    }

    public func saveProgressState(_ state: TechTreeProgressState) throws {
        var snapshot = loadSnapshot()
        var updated = state
        updated.updatedAt = Date()
        snapshot.progressByGraphID[state.graphID] = updated
        try persist(snapshot)
    }

    @discardableResult
    public func resetProgress(for graphID: String) throws -> TechTreeProgressState {
        var snapshot = loadSnapshot()
        let fresh = TechTreeProgressState(graphID: graphID, updatedAt: Date())
        snapshot.progressByGraphID[graphID] = fresh
        try persist(snapshot)
        return fresh
    }

    @discardableResult
    public func setNodeStatus(
        _ status: TechTreeNodeStatus,
        nodeID: String,
        allUnitIDs: Set<String>? = nil,
        in graphID: String
    ) throws -> TechTreeProgressState {
        var snapshot = loadSnapshot()
        var state = snapshot.progressByGraphID[graphID] ?? TechTreeProgressState(graphID: graphID)
        switch status {
        case .mastered:
            state.masteredNodeIDs.insert(nodeID)
            state.inProgressNodeIDs.remove(nodeID)
            if let allUnitIDs, !allUnitIDs.isEmpty {
                state.completedUnitIDsByNode[nodeID] = allUnitIDs
            }
        case .inProgress:
            state.masteredNodeIDs.remove(nodeID)
            state.inProgressNodeIDs.insert(nodeID)
        case .available, .locked:
            state.masteredNodeIDs.remove(nodeID)
            state.inProgressNodeIDs.remove(nodeID)
            state.completedUnitIDsByNode.removeValue(forKey: nodeID)
        }
        state.updatedAt = Date()
        snapshot.progressByGraphID[graphID] = state
        try persist(snapshot)
        return state
    }

    @discardableResult
    public func toggleKnowledgeUnit(
        _ unitID: String,
        for node: TechTreeNode,
        prerequisitesMet: Bool = true,
        customUnits: [TechTreeKnowledgeUnit] = [],
        in graphID: String
    ) throws -> TechTreeProgressState {
        var snapshot = loadSnapshot()
        var state = snapshot.progressByGraphID[graphID] ?? TechTreeProgressState(graphID: graphID)
        let customMap = customUnits.isEmpty ? [:] : [node.id: customUnits]
        let validIDs = Set(node.resolvedKnowledgeUnits(includingCustom: customMap).map(\.id))
        var completed = state.masteredNodeIDs.contains(node.id)
            ? validIDs
            : (state.completedUnitIDsByNode[node.id] ?? []).intersection(validIDs)

        let now = Date()
        if completed.contains(unitID) {
            completed.remove(unitID)
        } else {
            completed.insert(unitID)
            state.lastReviewedAtByNode[node.id] = now
        }

        if completed.isEmpty {
            state.completedUnitIDsByNode.removeValue(forKey: node.id)
            state.masteredNodeIDs.remove(node.id)
            state.inProgressNodeIDs.remove(node.id)
        } else if completed.count >= validIDs.count && prerequisitesMet {
            state.completedUnitIDsByNode[node.id] = validIDs
            state.masteredNodeIDs.insert(node.id)
            state.inProgressNodeIDs.remove(node.id)
            state.lastReviewedAtByNode[node.id] = now
        } else {
            state.completedUnitIDsByNode[node.id] = completed
            state.masteredNodeIDs.remove(node.id)
            state.inProgressNodeIDs.insert(node.id)
        }
        state.updatedAt = now
        snapshot.progressByGraphID[graphID] = state
        try persist(snapshot)
        return state
    }

    @discardableResult
    public func claimStageOrAncestorsMastered(
        nodeIDs: [String],
        allUnitIDsByNode: [String: Set<String>],
        in graphID: String
    ) throws -> TechTreeProgressState {
        var snapshot = loadSnapshot()
        var state = snapshot.progressByGraphID[graphID] ?? TechTreeProgressState(graphID: graphID)
        let now = Date()
        for id in nodeIDs {
            state.masteredNodeIDs.insert(id)
            state.inProgressNodeIDs.remove(id)
            if let units = allUnitIDsByNode[id], !units.isEmpty {
                state.completedUnitIDsByNode[id] = units
            }
            state.lastReviewedAtByNode[id] = now
        }
        state.updatedAt = now
        snapshot.progressByGraphID[graphID] = state
        try persist(snapshot)
        return state
    }

    @discardableResult
    public func restoreProgressState(
        _ previousState: TechTreeProgressState,
        in graphID: String
    ) throws -> TechTreeProgressState {
        var snapshot = loadSnapshot()
        var restored = previousState
        restored.updatedAt = Date()
        snapshot.progressByGraphID[graphID] = restored
        try persist(snapshot)
        return restored
    }

    @discardableResult
    public func addCustomKnowledgeUnit(
        title: String,
        textbookRef: String,
        xp: Int = 24,
        to node: TechTreeNode,
        in graphID: String
    ) throws -> TechTreeProgressState {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return progressState(for: graphID)
        }
        var snapshot = loadSnapshot()
        var state = snapshot.progressByGraphID[graphID] ?? TechTreeProgressState(graphID: graphID)
        let ref = textbookRef.trimmingCharacters(in: .whitespacesAndNewlines)
        let newUnit = TechTreeKnowledgeUnit(
            id: "\(node.id).custom.\(UUID().uuidString.prefix(8))",
            title: trimmed,
            textbookRef: ref.isEmpty ? "个人补充笔记" : ref,
            xp: max(10, min(100, xp))
        )
        var list = state.customUnitsByNode[node.id] ?? []
        list.append(newUnit)
        state.customUnitsByNode[node.id] = list
        if state.masteredNodeIDs.contains(node.id) {
            // 新增微知识点后自动从已完成转为研习中，保证进度真实可继续推进
            let existingIDs = Set(node.resolvedKnowledgeUnits.map(\.id))
            state.completedUnitIDsByNode[node.id] = (state.completedUnitIDsByNode[node.id] ?? []).union(existingIDs)
            state.masteredNodeIDs.remove(node.id)
            state.inProgressNodeIDs.insert(node.id)
        }
        state.updatedAt = Date()
        snapshot.progressByGraphID[graphID] = state
        try persist(snapshot)
        return state
    }

    @discardableResult
    public func removeCustomKnowledgeUnit(
        unitID: String,
        from node: TechTreeNode,
        in graphID: String
    ) throws -> TechTreeProgressState {
        var snapshot = loadSnapshot()
        var state = snapshot.progressByGraphID[graphID] ?? TechTreeProgressState(graphID: graphID)
        var list = state.customUnitsByNode[node.id] ?? []
        list.removeAll { $0.id == unitID }
        if list.isEmpty {
            state.customUnitsByNode.removeValue(forKey: node.id)
        } else {
            state.customUnitsByNode[node.id] = list
        }
        state.completedUnitIDsByNode[node.id]?.remove(unitID)
        state.updatedAt = Date()
        snapshot.progressByGraphID[graphID] = state
        try persist(snapshot)
        return state
    }

    @discardableResult
    public func markNodeReviewed(nodeID: String, in graphID: String) throws -> TechTreeProgressState {
        var snapshot = loadSnapshot()
        var state = snapshot.progressByGraphID[graphID] ?? TechTreeProgressState(graphID: graphID)
        let now = Date()
        state.lastReviewedAtByNode[nodeID] = now
        state.updatedAt = now
        snapshot.progressByGraphID[graphID] = state
        try persist(snapshot)
        return state
    }

    @discardableResult
    public func logStudyMinutes(
        _ minutes: Int,
        for nodeID: String,
        in graphID: String
    ) throws -> TechTreeProgressState {
        guard minutes > 0 else { return progressState(for: graphID) }
        var snapshot = loadSnapshot()
        var state = snapshot.progressByGraphID[graphID] ?? TechTreeProgressState(graphID: graphID)
        let now = Date()
        state.loggedMinutesByNode[nodeID, default: 0] += minutes
        state.lastReviewedAtByNode[nodeID] = now
        state.updatedAt = now
        snapshot.progressByGraphID[graphID] = state
        try persist(snapshot)
        return state
    }

    public func exportProgressData(for graphID: String) throws -> Data {
        let state = progressState(for: graphID)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(state)
    }

    @discardableResult
    public func importProgressData(
        _ data: Data,
        into graphID: String
    ) throws -> TechTreeProgressState {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var decoded = try decoder.decode(TechTreeProgressState.self, from: data)
        decoded.graphID = graphID
        decoded.updatedAt = Date()
        var snapshot = loadSnapshot()
        snapshot.progressByGraphID[graphID] = decoded
        try persist(snapshot)
        return decoded
    }

    @discardableResult
    public func toggleMastered(nodeID: String, in graphID: String) throws -> TechTreeProgressState {
        let current = progressState(for: graphID)
        if current.masteredNodeIDs.contains(nodeID) {
            return try setNodeStatus(.available, nodeID: nodeID, in: graphID)
        } else {
            return try setNodeStatus(.mastered, nodeID: nodeID, in: graphID)
        }
    }

    @discardableResult
    public func toggleInProgress(nodeID: String, in graphID: String) throws -> TechTreeProgressState {
        let current = progressState(for: graphID)
        if current.inProgressNodeIDs.contains(nodeID) {
            return try setNodeStatus(.available, nodeID: nodeID, in: graphID)
        } else {
            return try setNodeStatus(.inProgress, nodeID: nodeID, in: graphID)
        }
    }

    @discardableResult
    public func toggleBookmarkedGoal(nodeID: String, in graphID: String) throws -> TechTreeProgressState {
        var snapshot = loadSnapshot()
        var state = snapshot.progressByGraphID[graphID] ?? TechTreeProgressState(graphID: graphID)
        if state.bookmarkedGoalNodeIDs.contains(nodeID) {
            state.bookmarkedGoalNodeIDs.remove(nodeID)
        } else {
            state.bookmarkedGoalNodeIDs.insert(nodeID)
        }
        state.updatedAt = Date()
        snapshot.progressByGraphID[graphID] = state
        try persist(snapshot)
        return state
    }

    @discardableResult
    public func updatePersonalNote(
        _ note: String,
        nodeID: String,
        in graphID: String
    ) throws -> TechTreeProgressState {
        var snapshot = loadSnapshot()
        var state = snapshot.progressByGraphID[graphID] ?? TechTreeProgressState(graphID: graphID)
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            state.personalNotes.removeValue(forKey: nodeID)
        } else {
            state.personalNotes[nodeID] = trimmed
        }
        state.updatedAt = Date()
        snapshot.progressByGraphID[graphID] = state
        try persist(snapshot)
        return state
    }

    /// 清洗并对齐旧版存档（例如下线 v2 `frontierHorizon` 节点或旧版自动生成的 `.u7/.u8` 单元 ID 时保留有效进度、避免幽灵统计）。
    public func reconcileProgress(
        _ state: TechTreeProgressState,
        against graph: TechTreeGraph
    ) throws -> TechTreeProgressState {
        let validNodeIDs = Set(graph.nodes.map(\.id))
        let unitMap = Dictionary(uniqueKeysWithValues: graph.nodes.map { ($0.id, Set($0.knowledgeUnits.map(\.id))) })

        var cleaned = state
        let origMastered = cleaned.masteredNodeIDs
        let origInProg = cleaned.inProgressNodeIDs

        cleaned.masteredNodeIDs = cleaned.masteredNodeIDs.intersection(validNodeIDs)
        cleaned.inProgressNodeIDs = cleaned.inProgressNodeIDs.intersection(validNodeIDs).subtracting(cleaned.masteredNodeIDs)
        cleaned.bookmarkedGoalNodeIDs = cleaned.bookmarkedGoalNodeIDs.intersection(validNodeIDs)

        var newCompletedByNode: [String: Set<String>] = [:]
        var changed = (cleaned.masteredNodeIDs != origMastered) || (cleaned.inProgressNodeIDs != origInProg)
        for (nid, uids) in cleaned.completedUnitIDsByNode {
            guard validNodeIDs.contains(nid), let validUids = unitMap[nid] else {
                changed = true
                continue
            }
            let customIds = Set((cleaned.customUnitsByNode[nid] ?? []).map(\.id))
            let filtered = uids.intersection(validUids.union(customIds))
            if filtered != uids { changed = true }
            if !filtered.isEmpty {
                newCompletedByNode[nid] = filtered
            }
        }
        cleaned.completedUnitIDsByNode = newCompletedByNode
        if changed {
            var snapshot = loadSnapshot()
            cleaned.updatedAt = Date()
            snapshot.progressByGraphID[graph.id] = cleaned
            try persist(snapshot)
        }
        return cleaned
    }

    // MARK: - 原子文件读写

    private func persist(_ snapshot: TechTreeStoreSnapshot) throws {
        let dir = storageURL.deletingLastPathComponent()
        if !FileManager.default.fileExists(atPath: dir.path) {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(snapshot)
        try data.write(to: storageURL, options: .atomic)
        cachedSnapshot = snapshot
    }

    private static func readSnapshotFromDisk(at url: URL) -> TechTreeStoreSnapshot? {
        guard FileManager.default.fileExists(atPath: url.path),
              let data = try? Data(contentsOf: url) else {
            return nil
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(TechTreeStoreSnapshot.self, from: data)
    }
}
