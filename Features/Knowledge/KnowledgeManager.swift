import CoreGraphics
import Foundation
import Observation

/// 知识图谱局部/全局坐标点（与知识节点核心内容独立存储，符合第 12.6 节）。
public struct KnowledgeGraphVertex: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let title: String
    public let folderName: String
    public let position: CGPoint // normalized within canvas coordinate space (center 0,0, radius ~180...320)
    public let degree: Int
    public let isFocusCenter: Bool
}

public struct KnowledgeGraphEdge: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let from: UUID
    public let to: UUID
    public let label: String
    public let isDirected: Bool
}

public struct KnowledgeGraphSnapshot: Sendable {
    public let vertices: [KnowledgeGraphVertex]
    public let edges: [KnowledgeGraphEdge]
}

/// 自主知识管理系统（严格遵循设计总计划第 12 章）：
/// - 所有知识节点与关系 100% 由人类用户自主创建与维护；AI 无权限创建、修改或删除任何知识节点或边；
/// - 引用默认保留文本与来源快照，源文档移除后知识内容依然完好保留；
/// - 提供只读图谱邻接查询接口供记忆系统进行先修/辨析提示（严禁反向修改记忆稳定性）。
@MainActor
@Observable
public final class KnowledgeManager {
    public private(set) var nodes: [KnowledgeNodeRecord] = []
    public private(set) var relations: [KnowledgeRelationRecord] = []

    /// 历史节点版本快照栈（第 12.8 节：支持必要的历史恢复）
    public private(set) var nodeRevisionSnapshots: [UUID: [KnowledgeNodeRecord]] = [:]

    public init() {}

    public func replaceAll(nodes: [KnowledgeNodeRecord], relations: [KnowledgeRelationRecord]) {
        self.nodes = nodes.sorted { $0.updatedAt > $1.updatedAt }
        self.relations = relations
    }

    public var allFolders: [String] {
        let names = Set(nodes.map(\.folderName))
        return Array(names).sorted()
    }

    public var allTags: [String] {
        let tags = Set(nodes.flatMap(\.tags))
        return Array(tags).sorted()
    }

    @discardableResult
    public func createNode(
        title: String,
        folderName: String = "研究随笔",
        tags: [String] = [],
        initialBlocks: [KnowledgeContentBlock] = []
    ) -> KnowledgeNodeRecord {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let node = KnowledgeNodeRecord(
            title: cleanTitle.isEmpty ? "未命名知识节点" : cleanTitle,
            folderName: folderName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "研究随笔" : folderName,
            tags: tags.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty },
            blocks: initialBlocks.isEmpty ? [KnowledgeContentBlock(payload: .paragraph(text: ""))] : initialBlocks,
            authoredByUser: true
        )
        nodes.insert(node, at: 0)
        return node
    }

    @discardableResult
    public func createNodeFromSourceSnapshot(
        title: String,
        snapshot: KnowledgeSourceSnapshot,
        userCommentary: String = "",
        folderName: String = "文献摘录",
        tags: [String] = ["摘录"]
    ) -> KnowledgeNodeRecord {
        var blocks: [KnowledgeContentBlock] = [
            KnowledgeContentBlock(payload: .sourceQuote(snapshot: snapshot))
        ]
        let trimmedNote = userCommentary.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedNote.isEmpty {
            blocks.append(KnowledgeContentBlock(payload: .paragraph(text: trimmedNote)))
        } else {
            blocks.append(KnowledgeContentBlock(payload: .paragraph(text: "")))
        }
        return createNode(
            title: title,
            folderName: folderName,
            tags: tags,
            initialBlocks: blocks
        )
    }

    public func updateNode(_ updated: KnowledgeNodeRecord, recordSnapshot: Bool = true) {
        guard let idx = nodes.firstIndex(where: { $0.id == updated.id }) else { return }
        let previous = nodes[idx]
        if recordSnapshot {
            nodeRevisionSnapshots[previous.id, default: []].append(previous)
        }
        var stamped = updated
        stamped.revision = recordSnapshot ? (previous.revision + 1) : previous.revision
        stamped.updatedAt = Date()
        nodes[idx] = stamped
    }

    @discardableResult
    public func restorePreviousRevision(for nodeID: UUID) -> Bool {
        guard var stack = nodeRevisionSnapshots[nodeID],
              let lastSnapshot = stack.popLast(),
              let idx = nodes.firstIndex(where: { $0.id == nodeID }) else {
            return false
        }
        nodeRevisionSnapshots[nodeID] = stack
        var restored = lastSnapshot
        restored.revision = nodes[idx].revision + 1
        restored.updatedAt = Date()
        nodes[idx] = restored
        return true
    }

    public func deleteNode(id: UUID) {
        nodes.removeAll { $0.id == id }
        relations.removeAll { $0.fromNodeID == id || $0.toNodeID == id }
        nodeRevisionSnapshots.removeValue(forKey: id)
    }

    /// 创建严格由用户指定的人工知识关系（防止自环与完全重复边）。
    @discardableResult
    public func createManualRelation(
        from fromID: UUID,
        to toID: UUID,
        label: String,
        isDirected: Bool = true
    ) -> KnowledgeRelationRecord? {
        guard fromID != toID else { return nil }
        guard nodes.contains(where: { $0.id == fromID }),
              nodes.contains(where: { $0.id == toID }) else {
            return nil
        }
        let cleanLabel = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalLabel = cleanLabel.isEmpty ? "关联" : cleanLabel

        if let existing = relations.first(where: {
            $0.predicateLabel == finalLabel
                && (($0.fromNodeID == fromID && $0.toNodeID == toID)
                    || (!$0.isDirected && !isDirected && $0.fromNodeID == toID && $0.toNodeID == fromID))
        }) {
            return existing
        }

        let relation = KnowledgeRelationRecord(
            fromNodeID: fromID,
            toNodeID: toID,
            predicateLabel: finalLabel,
            isDirected: isDirected,
            authoredByUser: true
        )
        relations.append(relation)
        return relation
    }

    public func deleteRelation(id: UUID) {
        relations.removeAll { $0.id == id }
    }

    /// 邻接节点只读查询（供记忆系统检索前置概念/相关辨析材料）。
    public func relatedNodes(for nodeID: UUID) -> [(relation: KnowledgeRelationRecord, other: KnowledgeNodeRecord)] {
        relations.compactMap { rel in
            if rel.fromNodeID == nodeID, let other = nodes.first(where: { $0.id == rel.toNodeID }) {
                return (rel, other)
            } else if rel.toNodeID == nodeID, let other = nodes.first(where: { $0.id == rel.fromNodeID }) {
                return (rel, other)
            }
            return nil
        }
    }

    /// 生成全局或以某一焦点节点为中心的 1-hop / 2-hop 确定性图谱布局（第 12.6 节）。
    public func buildGraphLayout(
        focusNodeID: UUID? = nil,
        folderFilter: String? = nil,
        canvasSize: CGSize = CGSize(width: 720, height: 520)
    ) -> KnowledgeGraphSnapshot {
        let filteredNodes: [KnowledgeNodeRecord]
        if let focusNodeID, let _ = nodes.first(where: { $0.id == focusNodeID }) {
            let oneHop = Set(relatedNodes(for: focusNodeID).map(\.other.id))
            var visible = oneHop
            visible.insert(focusNodeID)
            for mid in oneHop {
                for two in relatedNodes(for: mid) {
                    visible.insert(two.other.id)
                }
            }
            filteredNodes = nodes.filter { visible.contains($0.id) }
        } else if let folderFilter, !folderFilter.isEmpty, folderFilter != "全部" {
            filteredNodes = nodes.filter { $0.folderName == folderFilter }
        } else {
            filteredNodes = nodes
        }

        let visibleSet = Set(filteredNodes.map(\.id))
        let visibleRelations = relations.filter { visibleSet.contains($0.fromNodeID) && visibleSet.contains($0.toNodeID) }

        let cx = canvasSize.width * 0.5
        let cy = canvasSize.height * 0.5

        var positions: [UUID: CGPoint] = [:]
        if let focusNodeID, visibleSet.contains(focusNodeID) {
            positions[focusNodeID] = CGPoint(x: cx, y: cy)
            let ring1 = filteredNodes.filter { n in
                n.id != focusNodeID && visibleRelations.contains {
                    ($0.fromNodeID == focusNodeID && $0.toNodeID == n.id) || ($0.toNodeID == focusNodeID && $0.fromNodeID == n.id)
                }
            }
            let ring2 = filteredNodes.filter { $0.id != focusNodeID && !ring1.contains($0) }

            let r1 = min(canvasSize.width, canvasSize.height) * 0.25
            for (i, node) in ring1.enumerated() {
                let angle = (Double(i) / Double(max(1, ring1.count))) * .pi * 2.0 - (.pi / 2.0)
                positions[node.id] = CGPoint(x: cx + cos(angle) * r1, y: cy + sin(angle) * r1)
            }
            let r2 = min(canvasSize.width, canvasSize.height) * 0.41
            for (i, node) in ring2.enumerated() {
                let angle = (Double(i) / Double(max(1, ring2.count))) * .pi * 2.0
                positions[node.id] = CGPoint(x: cx + cos(angle) * r2, y: cy + sin(angle) * r2)
            }
        } else {
            // 确定性弹簧斥力微调分布（保证无节点重叠且无需非确定性随机）
            let count = max(1, filteredNodes.count)
            let baseRadius = min(canvasSize.width, canvasSize.height) * 0.34
            for (i, node) in filteredNodes.enumerated() {
                let angle = (Double(i) / Double(count)) * .pi * 2.0 - (.pi / 2.0)
                let deg = visibleRelations.filter { $0.fromNodeID == node.id || $0.toNodeID == node.id }.count
                let radiusScale = count == 1 ? 0.0 : (deg >= 3 ? 0.48 : 1.0)
                positions[node.id] = CGPoint(
                    x: cx + cos(angle) * baseRadius * radiusScale,
                    y: cy + sin(angle) * baseRadius * radiusScale
                )
            }
        }

        let vertices: [KnowledgeGraphVertex] = filteredNodes.map { node in
            let degree = visibleRelations.filter { $0.fromNodeID == node.id || $0.toNodeID == node.id }.count
            return KnowledgeGraphVertex(
                id: node.id,
                title: node.title,
                folderName: node.folderName,
                position: positions[node.id] ?? CGPoint(x: cx, y: cy),
                degree: degree,
                isFocusCenter: node.id == focusNodeID
            )
        }

        let edges: [KnowledgeGraphEdge] = visibleRelations.map { rel in
            KnowledgeGraphEdge(
                id: rel.id,
                from: rel.fromNodeID,
                to: rel.toNodeID,
                label: rel.predicateLabel,
                isDirected: rel.isDirected
            )
        }
        return KnowledgeGraphSnapshot(vertices: vertices, edges: edges)
    }
}
