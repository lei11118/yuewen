import Foundation
import XCTest
@testable import YuewenPrototype

@MainActor
final class R4TechTreeAndImporterTests: XCTestCase {

    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("yuewen_r4_test_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    // MARK: - 1. 内置 135 节点全行业科技树严格连通性与 DAG 校验

    func testBuiltInAllIndustryTechTreeStrictDAGAndSingleConnectedComponent() throws {
        let graph = BuiltInAllIndustryTechTree.graph
        XCTAssertEqual(graph.nodes.count, 135)
        XCTAssertGreaterThanOrEqual(graph.nodes.count, 126)

        let coveredDomains = Set(graph.nodes.map(\.domain))
        XCTAssertEqual(coveredDomains, Set(TechTreeDomain.allCases), "必须覆盖全部 9 大全行业领域")

        let stats = BuiltInAllIndustryTechTree.summaryStatistics()
        for domain in TechTreeDomain.allCases {
            XCTAssertGreaterThanOrEqual(stats.domainCounts[domain] ?? 0, 12, "领域 \(domain.title) 至少包含 12 个节点")
        }
        XCTAssertGreaterThan(stats.totalEdges, 180)
        XCTAssertGreaterThan(stats.crossDomainEdges, 0, "必须包含跨学科桥梁依赖边")

        // 严格模式校验：零环路、零悬空、除 Tier 0 外均有前置、除 Tier 3 外均有下一步路线
        let report = try graph.validateDAG(mode: .builtInStrict)
        XCTAssertTrue(report.isValid)
        XCTAssertTrue(report.isolatedNodeIDs.isEmpty)

        // 校验弱连通分量 == 1
        var undirected: [String: Set<String>] = [:]
        for node in graph.nodes {
            undirected[node.id] = undirected[node.id] ?? []
            for p in node.prerequisiteIDs {
                undirected[node.id, default: []].insert(p)
                undirected[p, default: []].insert(node.id)
            }
        }
        let startID = try XCTUnwrap(graph.nodes.first?.id)
        var visited = Set<String>([startID])
        var queue = [startID]
        var cursor = 0
        while cursor < queue.count {
            let cur = queue[cursor]
            cursor += 1
            for nb in undirected[cur] ?? [] where visited.insert(nb).inserted {
                queue.append(nb)
            }
        }
        XCTAssertEqual(visited.count, graph.nodes.count, "内置全行业科技树必须是单一弱连通分量")
    }

    // MARK: - 2. JSON / CSV / OPML / Markdown 导入、前向引用、错误报告与孤立警告

    func testMultiFormatOutlineImporterForwardReferencesAndErrorDiagnostics() throws {
        // 1) JSON
        let jsonText = """
        {
          "title": "量化金融学习树",
          "nodes": [
            { "id": "deriv", "title": "衍生品定价", "domain": "economics_business", "tier": 2, "prerequisites": ["prob_core"] },
            { "id": "prob_core", "title": "概率论与随机过程", "domain": "foundations", "tier": 0, "prerequisites": [] }
          ]
        }
        """
        let jsonRes = try TechTreeOutlineImporter.importOutline(data: Data(jsonText.utf8), fileNameHint: "quant.json")
        XCTAssertEqual(jsonRes.detectedFormat, .json)
        XCTAssertEqual(jsonRes.graph.title, "量化金融学习树")
        XCTAssertEqual(jsonRes.graph.node(for: "deriv")?.prerequisiteIDs, ["prob_core"])

        // 2) CSV
        let csvText = """
        id,title,domain,tier,prerequisites,hours,concepts
        ml_app,机器学习实战,computing_ai,1,math_base,24,监督学习;梯度下降
        math_base,线性代数与微积分,foundations,0,,20,矩阵;偏导数
        """
        let csvRes = try TechTreeOutlineImporter.importOutline(data: Data(csvText.utf8), fileNameHint: "ai.csv")
        XCTAssertEqual(csvRes.detectedFormat, .csv)
        XCTAssertEqual(csvRes.graph.node(for: "ml_app")?.prerequisiteIDs, ["math_base"])

        // 3) OPML
        let opmlText = """
        <?xml version="1.0" encoding="UTF-8"?>
        <opml version="2.0">
          <head><title>建筑工程大纲</title></head>
          <body>
            <outline id="arch_0" text="建筑空间基础" domain="humanities_arts" tier="0">
              <outline id="arch_1" text="结构力学核心" domain="engineering_tech" tier="1" />
            </outline>
          </body>
        </opml>
        """
        let opmlRes = try TechTreeOutlineImporter.importOutline(data: Data(opmlText.utf8), fileNameHint: "arch.opml")
        XCTAssertEqual(opmlRes.detectedFormat, .opml)
        XCTAssertEqual(opmlRes.graph.title, "建筑工程大纲")
        XCTAssertEqual(opmlRes.graph.node(for: "arch_1")?.prerequisiteIDs, ["arch_0"])

        // 4) Markdown（含前向引用 [prereq: future_root] 引用后文定义的 [id: future_root]）
        let mdText = """
        # 系统架构路线
        - 分布式共识算法 [id: consensus] [domain: computing_ai] [tier: 2] [prereq: future_root]
        - 计算机网络与并发基础 [id: future_root] [domain: computing_ai] [tier: 0] [hours: 18]
        """
        let mdRes = try TechTreeOutlineImporter.importOutline(data: Data(mdText.utf8), fileNameHint: "systems.md")
        XCTAssertEqual(mdRes.detectedFormat, .markdown)
        XCTAssertEqual(mdRes.graph.node(for: "consensus")?.prerequisiteIDs, ["future_root"])

        // 5) 孤立节点在 .userImported 模式下返回警告而非直接阻断
        let isolatedMD = """
        - 节点甲 [id: a]
          - 节点乙 [id: b]
        - 孤立节点丙 [id: lonely_c]
        """
        let isoRes = try TechTreeOutlineImporter.importOutline(data: Data(isolatedMD.utf8))
        XCTAssertEqual(isoRes.report.isolatedNodeIDs, ["lonely_c"])
        XCTAssertFalse(isoRes.warnings.isEmpty)

        // 6) 异常输入报错精确校验
        XCTAssertThrowsError(try TechTreeOutlineImporter.importOutline(data: Data("   \n".utf8))) { err in
            XCTAssertEqual(err as? TechTreeImportError, .emptyInput)
        }

        let noHeaderCSV = "name_col,domain\nNode1,foundations\n"
        XCTAssertThrowsError(try TechTreeOutlineImporter.importOutline(data: Data(noHeaderCSV.utf8), fileNameHint: "bad.csv")) { err in
            if case .missingRequiredHeader(.csv, _) = err as? TechTreeImportError {
                XCTAssertTrue(err.localizedDescription.contains("表头"))
            } else {
                XCTFail("应抛出 missingRequiredHeader，实际=\(err)")
            }
        }

        let dupMD = "- First [id: dup_1]\n- Second [id: dup_1]\n"
        XCTAssertThrowsError(try TechTreeOutlineImporter.importOutline(data: Data(dupMD.utf8))) { err in
            if case .duplicateNodeID(let id, _, _) = err as? TechTreeImportError {
                XCTAssertEqual(id, "dup_1")
            } else {
                XCTFail("应抛出 duplicateNodeID，实际=\(err)")
            }
        }

        let danglingMD = "- Child [id: c1] [prereq: missing_parent]\n"
        XCTAssertThrowsError(try TechTreeOutlineImporter.importOutline(data: Data(danglingMD.utf8))) { err in
            if case .danglingPrerequisite(_, _, let missing, let line) = err as? TechTreeImportError {
                XCTAssertEqual(missing, "missing_parent")
                XCTAssertEqual(line, 1)
            } else {
                XCTFail("应抛出 danglingPrerequisite，实际=\(err)")
            }
        }

        let cycleJSON = """
        {
          "nodes": [
            { "id": "n1", "title": "Node 1", "prerequisites": ["n2"] },
            { "id": "n2", "title": "Node 2", "prerequisites": ["n1"] }
          ]
        }
        """
        XCTAssertThrowsError(try TechTreeOutlineImporter.importOutline(data: Data(cycleJSON.utf8))) { err in
            if case .cycleDetected(let path) = err as? TechTreeImportError {
                XCTAssertGreaterThanOrEqual(path.count, 3)
                XCTAssertTrue(err.localizedDescription.contains("->"))
            } else {
                XCTFail("应抛出 cycleDetected，实际=\(err)")
            }
        }
    }

    // MARK: - 3. TechTreeStore 独立原子持久化与 UserDatabaseStore 完全隔离

    func testTechTreeStoreIndependenceUnlockProgressionAndPersistence() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let userDB = UserDatabaseStore(databaseURL: dir.appendingPathComponent("user_v3.sqlite"))
        let treeFileURL = dir.appendingPathComponent("tech_tree.json")
        let treeStore = TechTreeStore(storageURL: treeFileURL)

        let schemaBefore = await userDB.readSchemaVersion()
        XCTAssertEqual(schemaBefore, 3)
        let assetsBefore = await userDB.listAssets()
        let dictBefore = await userDB.loadDictionaryEntries()

        let graph = BuiltInAllIndustryTechTree.graph
        let rootNode = try XCTUnwrap(graph.node(for: "fnd.critical_logic"))
        let nextID = try XCTUnwrap(graph.nextStepIDs(for: rootNode.id).first)
        let nextNode = try XCTUnwrap(graph.node(for: nextID))

        // 验证前置未掌握时，全前置未满足的后继节点处于 locked；根处于 available
        let initialState = await treeStore.progressState(for: graph.id)
        XCTAssertEqual(
            graph.unlockState(for: rootNode.id, masteredIDs: initialState.masteredNodeIDs, inProgressIDs: initialState.inProgressNodeIDs),
            .available
        )
        if !nextNode.prerequisiteIDs.isEmpty {
            XCTAssertEqual(
                graph.unlockState(for: nextNode.id, masteredIDs: initialState.masteredNodeIDs, inProgressIDs: initialState.inProgressNodeIDs),
                .locked
            )
        }

        // 标记全部前置掌握、目标收藏与学习笔记
        for pID in nextNode.prerequisiteIDs {
            try await treeStore.setNodeStatus(.mastered, nodeID: pID, in: graph.id)
        }
        try await treeStore.toggleInProgress(nodeID: nextNode.id, in: graph.id)
        try await treeStore.toggleBookmarkedGoal(nodeID: nextNode.id, in: graph.id)
        try await treeStore.updatePersonalNote("重点掌握核心推导", nodeID: nextNode.id, in: graph.id)

        // 导入自定义科技树并保存
        let customRes = try TechTreeOutlineImporter.importOutline(
            data: Data("# 自定义树\n- 起步 [id: s0]\n  - 进阶 [id: s1]\n".utf8)
        )
        try await treeStore.upsertCustomGraph(customRes.graph, activate: true)

        // 重新从磁盘实例化 TechTreeStore 验证原子持久恢复
        let reloadedStore = TechTreeStore(storageURL: treeFileURL)
        let reloadedSnap = await reloadedStore.loadSnapshot()
        XCTAssertEqual(reloadedSnap.activeGraphID, customRes.graph.id)
        XCTAssertEqual(reloadedSnap.customGraphs.count, 1)

        let builtInProgress = await reloadedStore.progressState(for: graph.id)
        XCTAssertTrue(builtInProgress.inProgressNodeIDs.contains(nextNode.id))
        XCTAssertTrue(builtInProgress.bookmarkedGoalNodeIDs.contains(nextNode.id))
        XCTAssertEqual(builtInProgress.personalNotes[nextNode.id], "重点掌握核心推导")
        XCTAssertEqual(
            graph.unlockState(for: nextNode.id, masteredIDs: builtInProgress.masteredNodeIDs, inProgressIDs: builtInProgress.inProgressNodeIDs),
            .inProgress
        )

        // 严格确认 UserDatabaseStore 零变化
        let schemaAfter = await userDB.readSchemaVersion()
        let assetsAfter = await userDB.listAssets()
        let dictAfter = await userDB.loadDictionaryEntries()
        XCTAssertEqual(schemaAfter, 3)
        XCTAssertEqual(assetsAfter, assetsBefore)
        XCTAssertEqual(dictAfter, dictBefore)
    }
}
