import Foundation

/// 内置人类全学段教科书知识星云统计摘要。
public struct BuiltInTechTreeStatistics: Equatable, Hashable, Sendable {
    public let totalNodes: Int
    public let totalKnowledgeUnits: Int
    public let totalXP: Int
    public let totalHours: Int
    public let totalEdges: Int
    public let crossDomainEdges: Int
    public let domainCounts: [TechTreeDomain: Int]
    public let tierCounts: [TechTreeTier: Int]
    public let stageCounts: [TechTreeTextbookStage: Int]

    public init(
        totalNodes: Int,
        totalKnowledgeUnits: Int = 0,
        totalXP: Int = 0,
        totalHours: Int = 0,
        totalEdges: Int,
        crossDomainEdges: Int,
        domainCounts: [TechTreeDomain: Int],
        tierCounts: [TechTreeTier: Int],
        stageCounts: [TechTreeTextbookStage: Int] = [:]
    ) {
        self.totalNodes = totalNodes
        self.totalKnowledgeUnits = totalKnowledgeUnits
        self.totalXP = totalXP
        self.totalHours = totalHours
        self.totalEdges = totalEdges
        self.crossDomainEdges = crossDomainEdges
        self.domainCounts = domainCounts
        self.tierCounts = tierCounts
        self.stageCounts = stageCounts
    }
}

/// 人类全学段教科书知识星云 v2（从 `Fixtures/yuewen_textbook_cloud_v2.json` 极速解码加载，内置应急兜底）。
/// - 覆盖 9 大跨学科领域、6 阶真实教育学段（小学筑基至人类已知最外层边界）、362 个细粒度课程分类节点、2,600+ 教科书知识点星粒；
/// - 严格保留全部 199 个 v1 经典节点 ID，兼容既有进度存档；
/// - 显式标注国内 K-12 统考主科、选考文化科与素养拓展，保证国内学段主科认领零误点亮；
/// - 100% 通过 `TechTreeGraph.validateDAG(mode: .builtInStrict)` 与单一弱连通分量校验。
public enum BuiltInAllIndustryTechTree: Sendable {
    public static let graphID = "yuewen.builtin.all_industry.v1"

    private final class BundleToken: @unchecked Sendable {}

    private struct CloudCatalogPayload: Decodable {
        let title: String?
        let subtitle: String?
        let revision: Int?
        let nodes: [TechTreeNode]
    }

    public static let graph: TechTreeGraph = buildGraph()

    public static func buildGraph() -> TechTreeGraph {
        if let payload = loadBundledCatalogPayload(), !payload.nodes.isEmpty {
            let totalUnits = payload.nodes.reduce(0) { $0 + $1.resolvedKnowledgeUnits.count }
            return TechTreeGraph(
                id: graphID,
                title: payload.title ?? "人类全教科书知识星云 · 升级图谱",
                subtitle: "9 大领域 · 6 阶学段 · \(payload.nodes.count) 分类 / \(totalUnits) 知识点",
                sourceFormat: "built-in",
                revision: max(2, payload.revision ?? 2),
                nodes: payload.nodes,
                createdAt: Date(timeIntervalSince1970: 1_735_689_600)
            )
        }
        return TechTreeGraph(
            id: graphID,
            title: "人类全教科书知识星云（最小应急回退）",
            subtitle: "未能定位 yuewen_textbook_cloud_v2.json 时启用应急锚点图谱",
            sourceFormat: "built-in-fallback",
            revision: 1,
            nodes: emergencyFallbackNodes(),
            createdAt: Date(timeIntervalSince1970: 1_735_689_600)
        )
    }

    public static func summaryStatistics() -> BuiltInTechTreeStatistics {
        let current = graph
        let nodeByID = Dictionary(uniqueKeysWithValues: current.nodes.map { ($0.id, $0) })
        var domainCounts: [TechTreeDomain: Int] = [:]
        var tierCounts: [TechTreeTier: Int] = [:]
        var stageCounts: [TechTreeTextbookStage: Int] = [:]
        var totalEdges = 0
        var crossDomainEdges = 0
        var totalUnits = 0
        var totalXP = 0
        var totalHours = 0

        for node in current.nodes {
            domainCounts[node.domain, default: 0] += 1
            tierCounts[node.tier, default: 0] += 1
            stageCounts[node.stage, default: 0] += 1
            totalUnits += node.resolvedKnowledgeUnits.count
            totalXP += node.totalXP
            totalHours += node.estimatedHours
            let uniquePrereqs = Set(node.prerequisiteIDs)
            for prereqID in uniquePrereqs {
                totalEdges += 1
                if let prereqNode = nodeByID[prereqID], prereqNode.domain != node.domain {
                    crossDomainEdges += 1
                }
            }
        }

        return BuiltInTechTreeStatistics(
            totalNodes: current.nodes.count,
            totalKnowledgeUnits: totalUnits,
            totalXP: totalXP,
            totalHours: totalHours,
            totalEdges: totalEdges,
            crossDomainEdges: crossDomainEdges,
            domainCounts: domainCounts,
            tierCounts: tierCounts,
            stageCounts: stageCounts
        )
    }

    private static func loadBundledCatalogPayload() -> CloudCatalogPayload? {
        for url in candidateCatalogURLs() {
            guard FileManager.default.fileExists(atPath: url.path),
                  let data = try? Data(contentsOf: url) else {
                continue
            }
            if let decoded = try? JSONDecoder().decode(CloudCatalogPayload.self, from: data),
               !decoded.nodes.isEmpty {
                return decoded
            }
        }
        return nil
    }

    private static func candidateCatalogURLs() -> [URL] {
        var candidates: [URL] = []
        let bundles: [Bundle] = [
            .main,
            Bundle(for: BundleToken.self)
        ] + Bundle.allBundles

        var seenPaths = Set<String>()
        for bundle in bundles {
            if let u1 = bundle.url(forResource: "yuewen_textbook_cloud_v2", withExtension: "json", subdirectory: "Fixtures"),
               seenPaths.insert(u1.path).inserted {
                candidates.append(u1)
            }
            if let u2 = bundle.url(forResource: "yuewen_textbook_cloud_v2", withExtension: "json"),
               seenPaths.insert(u2.path).inserted {
                candidates.append(u2)
            }
        }

        // 开发与 XCTest 源码检出环境兜底路径
        let sourceURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures", isDirectory: true)
            .appendingPathComponent("yuewen_textbook_cloud_v2.json")
        if seenPaths.insert(sourceURL.path).inserted {
            candidates.append(sourceURL)
        }
        return candidates
    }

    private static func emergencyFallbackNodes() -> [TechTreeNode] {
        [
            TechTreeNode(
                id: "fnd.k6_arithmetic",
                title: "小学数学：四则运算、分数几何与直观应用",
                subtitle: "Elementary Arithmetic & Visual Geometry",
                domain: .foundations,
                tier: .literacy,
                stage: .elementary,
                subjectTag: "数学",
                curriculumRole: .nationalExamCore,
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "fnd.k6_arithmetic.u1", title: "整数加减乘除竖式与四则混合运算律", textbookRef: "人教版小学数学 · 数与代数", xp: 15),
                    TechTreeKnowledgeUnit(id: "fnd.k6_arithmetic.u2", title: "小数分数百分数互化与比和比例意义", textbookRef: "人教版小学数学 · 比与比例", xp: 15)
                ],
                estimatedHours: 16,
                prerequisiteIDs: []
            ),
            TechTreeNode(
                id: "fnd.horizon_unity",
                title: "数学物理哲学统一理论边界",
                subtitle: "Horizon: Foundations of Formal Reality",
                domain: .foundations,
                tier: .frontier,
                stage: .frontierHorizon,
                subjectTag: "基础学科",
                curriculumRole: .higherEducation,
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "fnd.horizon_unity.u1", title: "朗兰兹纲领、同伦类型论与形式化数学验证前沿", textbookRef: "当代数学哲学前沿", xp: 44)
                ],
                estimatedHours: 48,
                prerequisiteIDs: ["fnd.k6_arithmetic"],
                isMilestone: true
            )
        ]
    }
}
