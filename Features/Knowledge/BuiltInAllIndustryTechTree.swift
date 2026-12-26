import Foundation

/// 内置人类全学段教科书知识星云统计摘要。
public struct BuiltInTechTreeStatistics: Equatable, Hashable, Sendable {
    public let totalNodes: Int
    public let totalSubfields: Int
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
        totalSubfields: Int = 0,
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
        self.totalSubfields = totalSubfields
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

/// 人类可授全学科知识图谱 v6（从 `Fixtures/yuewen_knowledge_universe_v6.json` 异步/懒加载解码，去政策化全学科覆盖）。
/// - 100% 通过 `TechTreeGraph.validateDAG(mode: .builtInStrict)` 与单一弱连通分量校验。
public enum BuiltInAllIndustryTechTree: Sendable {
    public static let graphID = "yuewen.builtin.all_industry.v1"

    private final class BundleToken: @unchecked Sendable {}

    private struct CloudCatalogPayload: Decodable {
        let title: String?
        let subtitle: String?
        let revision: Int?
        let subfields: [TechTreeSubfieldSpec]?
        let nodes: [TechTreeNode]
    }

    public static let graph: TechTreeGraph = buildGraph()
    public static let majorCatalog: TechTreeMajorCatalog = loadMajorCatalog()

    /// 异步在后台线程预热全量图谱与专业目录（利用 Swift 线程安全 static 一次性初始化，避免阻塞主线程 7MB JSON 解码）。
    public static func preloadAsync() async {
        await Task.detached(priority: .userInitiated) {
            _ = graph
            _ = majorCatalog
        }.value
    }

    public static func buildGraph() -> TechTreeGraph {
        if let payload = loadBundledCatalogPayload(), !payload.nodes.isEmpty {
            let totalUnits = payload.nodes.reduce(0) { $0 + $1.resolvedKnowledgeUnits.count }
            let subfields = payload.subfields ?? []
            let activeSubfields = max(
                subfields.count,
                Set(payload.nodes.compactMap { $0.subfieldID }).count
            )
            let activeDisciplines = Set(payload.nodes.map(\.domain)).count
            return TechTreeGraph(
                id: graphID,
                title: payload.title ?? "人类知识与学科演进技能树图谱",
                subtitle: payload.subtitle ?? "\(activeDisciplines) 学科领域 · \(max(1, activeSubfields)) 研究分支 · \(payload.nodes.count) 专题模块 / \(totalUnits) 教材单元",
                sourceFormat: "builtin_catalog_v6",
                revision: max(6, payload.revision ?? 6),
                nodes: payload.nodes,
                subfields: subfields,
                createdAt: Date(timeIntervalSince1970: 1_735_689_600)
            )
        }
        return TechTreeGraph(
            id: graphID,
            title: "人类全学科教科书与专业技能树（最小应急回退）",
            subtitle: "未能定位 yuewen_knowledge_universe_v6.json 时启用应急锚点图谱",
            sourceFormat: "built-in-fallback",
            revision: 1,
            nodes: emergencyFallbackNodes(),
            createdAt: Date(timeIntervalSince1970: 1_735_689_600)
        )
    }

    public static func loadMajorCatalog() -> TechTreeMajorCatalog {
        for url in candidateResourceURLs(name: "yuewen_major_catalog_v6", ext: "json") {
            guard FileManager.default.fileExists(atPath: url.path),
                  let data = try? Data(contentsOf: url) else {
                continue
            }
            if let decoded = try? JSONDecoder().decode(TechTreeMajorCatalog.self, from: data),
               !decoded.majors.isEmpty {
                return decoded
            }
        }
        return .empty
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
            totalSubfields: max(current.subfields.count, Set(current.nodes.compactMap(\.subfieldID)).count),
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
        for url in candidateResourceURLs(name: "yuewen_knowledge_universe_v6", ext: "json") {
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

    private static func candidateResourceURLs(name: String, ext: String) -> [URL] {
        var candidates: [URL] = []
        let bundles: [Bundle] = [
            .main,
            Bundle(for: BundleToken.self)
        ] + Bundle.allBundles

        var seenPaths = Set<String>()
        for bundle in bundles {
            if let u1 = bundle.url(forResource: name, withExtension: ext, subdirectory: "Fixtures"),
               seenPaths.insert(u1.path).inserted {
                candidates.append(u1)
            }
            if let u2 = bundle.url(forResource: name, withExtension: ext),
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
            .appendingPathComponent("\(name).\(ext)")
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
                domain: .mathematics,
                subfieldID: "math.k12_foundations",
                tier: .literacy,
                stage: .elementary,
                subjectTag: "数学",
                disciplineCode: "",
                firstLevelDiscipline: "数学",
                researchDirection: "基础数理与运算几何启蒙",
                primaryTextbookCN: "Singapore Primary Math 1–4 / 《小学数学思维与算理图谱》",
                primaryTextbookGlobal: "",
                curriculumRole: .nationalExamCore,
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "fnd.k6_arithmetic.u1", title: "整数加减乘除竖式与四则混合运算律", textbookRef: "人教版小学数学 · 数与代数", xp: 15),
                    TechTreeKnowledgeUnit(id: "fnd.k6_arithmetic.u2", title: "小数分数百分数互化与比和比例意义", textbookRef: "人教版小学数学 · 比与比例", xp: 15)
                ],
                estimatedHours: 16,
                prerequisiteIDs: []
            ),
            TechTreeNode(
                id: "fnd.functional_analysis",
                title: "泛函分析与算子谱理论",
                subtitle: "Functional Analysis & Operator Theory",
                domain: .mathematics,
                subfieldID: "math.functional_harmonic",
                tier: .frontier,
                stage: .graduateResearch,
                subjectTag: "数学",
                disciplineCode: "0701",
                firstLevelDiscipline: "数学",
                researchDirection: "分析与偏微分方程",
                primaryTextbookCN: "张恭庆《泛函分析讲义》",
                primaryTextbookGlobal: "Rudin《Functional Analysis》",
                curriculumRole: .higherEducation,
                knowledgeUnits: [
                    TechTreeKnowledgeUnit(id: "fnd.functional_analysis.u1", title: "Banach 空间与 Hahn-Banach 延拓定理", textbookRef: "张恭庆《泛函分析讲义》Ch.2", xp: 30)
                ],
                estimatedHours: 48,
                prerequisiteIDs: ["fnd.k6_arithmetic"],
                isMilestone: true,
                isDirectionApex: true,
                apexOpenProblemHint: "非线性无界算子动力学系统整体正则估计"
            )
        ]
    }
}
