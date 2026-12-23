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

    // MARK: - 1. 内置 199 节点全教科书知识云严格连通性与 DAG 校验

    func testBuiltInAllIndustryTechTreeStrictDAGAndSingleConnectedComponent() throws {
        let graph = BuiltInAllIndustryTechTree.graph
        XCTAssertEqual(graph.nodes.count, 199)
        XCTAssertGreaterThanOrEqual(graph.nodes.count, 180)

        let coveredDomains = Set(graph.nodes.map(\.domain))
        XCTAssertEqual(coveredDomains, Set(TechTreeDomain.allCases), "必须覆盖全部 9 大全行业领域")

        let coveredStages = Set(graph.nodes.map(\.stage))
        XCTAssertEqual(coveredStages, Set(TechTreeTextbookStage.allCases), "必须完整覆盖小学至最外层边界全部 6 大教育学段")

        let stats = BuiltInAllIndustryTechTree.summaryStatistics()
        for domain in TechTreeDomain.allCases {
            XCTAssertGreaterThanOrEqual(stats.domainCounts[domain] ?? 0, 22, "领域 \(domain.title) 至少包含 22 个课程类别节点")
        }
        XCTAssertGreaterThanOrEqual(stats.totalKnowledgeUnits, 1100, "全库具体可量化教科书知识点应大于 1,100 条")
        for node in graph.nodes {
            XCTAssertGreaterThanOrEqual(node.resolvedKnowledgeUnits.count, 6, "节点 \(node.id) 应至少含 6 条具体教科书知识点")
        }
        XCTAssertGreaterThan(stats.totalEdges, 350)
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

        // 知识点级逐条打卡 + 自动晋升 mastered + 全域通关 Lv.100 未至境检查
        // 先将 rootNode 重置为 available（因为上文 218 行曾将其作为 nextNode 前置设为 mastered）
        try await treeStore.setNodeStatus(.available, nodeID: rootNode.id, in: graph.id)
        let rootUnits = rootNode.resolvedKnowledgeUnits
        XCTAssertEqual(rootUnits.count, 6)
        for u in rootUnits.dropLast() {
            try await treeStore.toggleKnowledgeUnit(u.id, for: rootNode, prerequisitesMet: true, in: graph.id)
        }
        let partialState = await treeStore.progressState(for: graph.id)
        XCTAssertEqual(partialState.completedUnitIDs(for: rootNode).count, 5)
        XCTAssertEqual(
            graph.unlockState(for: rootNode.id, masteredIDs: partialState.masteredNodeIDs, inProgressIDs: partialState.inProgressNodeIDs),
            .inProgress
        )
        let lastUnit = try XCTUnwrap(rootUnits.last)
        try await treeStore.toggleKnowledgeUnit(lastUnit.id, for: rootNode, prerequisitesMet: true, in: graph.id)
        let completedState = await treeStore.progressState(for: graph.id)
        XCTAssertTrue(completedState.masteredNodeIDs.contains(rootNode.id))

        let metricsPartial = graph.computeQuantifiedMetrics(progress: completedState)
        XCTAssertGreaterThan(metricsPartial.earnedXP, 0)
        XCTAssertFalse(metricsPartial.isAllKnowledgeConquered)

        // 模拟全部 199 个节点与 1,194 个知识点全部通关
        var fullProgress = TechTreeProgressState(graphID: graph.id)
        for n in graph.nodes {
            fullProgress.masteredNodeIDs.insert(n.id)
        }
        let fullMetrics = graph.computeQuantifiedMetrics(progress: fullProgress)
        XCTAssertTrue(fullMetrics.isAllKnowledgeConquered)
        XCTAssertEqual(fullMetrics.level, 100)
        XCTAssertEqual(fullMetrics.completedKnowledgeUnits, statsTotalUnits(graph))
        XCTAssertTrue(fullMetrics.rankTitle.contains("人类未至区域触碰者"))

        await userDB.close()
    }

    private func statsTotalUnits(_ graph: TechTreeGraph) -> Int {
        graph.nodes.reduce(0) { $0 + $1.resolvedKnowledgeUnits.count }
    }

    // MARK: - 4. R4 回归补充：OPML 缺字段、Markdown CRLF 精确行号、无扩展名有序列表/别名 CSV/TSV 导入与千节点深链布局性能

    func testImporterErrorDiagnosticsOPMLMissingTextAndMarkdownCRLFExactLineNumbers() throws {
        // 1) OPML 缺失 text 属性精确抛出 .missingRequiredField(.opml, line: 5, field: "text", nodeContext: "missing_text_node")
        let badOPML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <opml version="2.0">
          <head><title>Bad OPML</title></head>
          <body>
            <outline id="missing_text_node" domain="foundations" tier="0" />
          </body>
        </opml>
        """
        XCTAssertThrowsError(try TechTreeOutlineImporter.importOutline(data: Data(badOPML.utf8), fileNameHint: "bad.opml")) { err in
            if case .missingRequiredField(let format, let line, let field, let nodeContext) = err as? TechTreeImportError {
                XCTAssertEqual(format, .opml)
                XCTAssertEqual(line, 5)
                XCTAssertEqual(field, "text")
                XCTAssertEqual(nodeContext, "missing_text_node")
            } else {
                XCTFail("应抛出 .missingRequiredField(.opml, ...)，实际=\(err)")
            }
        }

        // 2) Markdown CRLF 换行下空标题精确报错行号
        let crlfEmptyTitleMD = "# CRLF 树\r\n- 有效节点 [id: valid_node]\r\n- [id: empty_title_node]\r\n"
        XCTAssertThrowsError(try TechTreeOutlineImporter.importOutline(data: Data(crlfEmptyTitleMD.utf8), fileNameHint: "crlf.md")) { err in
            if case .missingRequiredField(let format, let line, let field, let nodeContext) = err as? TechTreeImportError {
                XCTAssertEqual(format, .markdown)
                XCTAssertEqual(line, 3, "CRLF 换行下第 3 行空标题必须精确报第 3 行")
                XCTAssertEqual(field, "title")
                XCTAssertEqual(nodeContext, "empty_title_node")
            } else {
                XCTFail("应抛出 .missingRequiredField(.markdown, line: 3, ...)，实际=\(err)")
            }
        }

        // 3) Markdown CRLF 换行下悬空前置依赖精确报错行号
        let crlfDanglingMD = "# CRLF 依赖\r\n- 节点一 [id: n1]\r\n- 节点二 [id: n2] [prereq: missing_x]\r\n"
        XCTAssertThrowsError(try TechTreeOutlineImporter.importOutline(data: Data(crlfDanglingMD.utf8))) { err in
            if case .danglingPrerequisite(let nodeID, let title, let missing, let line) = err as? TechTreeImportError {
                XCTAssertEqual(nodeID, "n2")
                XCTAssertEqual(title, "节点二")
                XCTAssertEqual(missing, "missing_x")
                XCTAssertEqual(line, 3, "CRLF 换行下第 3 行悬空依赖必须精确报第 3 行")
            } else {
                XCTFail("应抛出 .danglingPrerequisite(..., line: 3)，实际=\(err)")
            }
        }
    }

    func testImporterExtensionlessOrderedMarkdownAliasCSVAndTSV() throws {
        // 1) 无扩展名有序列表 Markdown（fileNameHint == nil）
        let orderedMD = """
        1. 线性代数基础 [id: lin_alg] [domain: foundations]
          1. 特征值与奇异值分解 [id: svd] [domain: computing_ai]
        2. 概率统计基础 [id: prob] [prereq: lin_alg]
        """
        let mdRes = try TechTreeOutlineImporter.importOutline(data: Data(orderedMD.utf8), fileNameHint: nil)
        XCTAssertEqual(mdRes.detectedFormat, .markdown)
        XCTAssertEqual(mdRes.graph.nodes.count, 3)
        XCTAssertEqual(mdRes.graph.node(for: "svd")?.prerequisiteIDs, ["lin_alg"])
        XCTAssertEqual(mdRes.graph.node(for: "prob")?.prerequisiteIDs, ["lin_alg"])

        // 2) 中英文别名表头 CSV（无扩展名自动识别 + 别名列映射）
        let aliasCSV = """
        编号,节点名称,领域,层级,前置依赖,学时,核心概念
        n_root,集合与逻辑,数理通识,启蒙,,12,集合;命题
        n_next,离散数学,计算机,核心,n_root,24,图论;组合
        """
        let aliasRes = try TechTreeOutlineImporter.importOutline(data: Data(aliasCSV.utf8), fileNameHint: nil)
        XCTAssertEqual(aliasRes.detectedFormat, .csv)
        XCTAssertEqual(aliasRes.graph.nodes.count, 2)
        let nextNode = try XCTUnwrap(aliasRes.graph.node(for: "n_next"))
        XCTAssertEqual(nextNode.title, "离散数学")
        XCTAssertEqual(nextNode.domain, .computingAI)
        XCTAssertEqual(nextNode.tier, .core)
        XCTAssertEqual(nextNode.prerequisiteIDs, ["n_root"])
        XCTAssertEqual(nextNode.estimatedHours, 24)
        XCTAssertEqual(nextNode.keyConcepts, ["图论", "组合"])

        // 3) .tsv 制表符分隔导入
        let tsvText = "node_id\tnode_title\tcategory\tstage\tdepends_on\tduration\ttags\n"
            + "t0\t微积分基础\tfoundations\t0\t\t16\t极限;导数\n"
            + "t1\t微分方程\tcomputing_ai\t1\tt0\t22\tODE;数值解\n"
        let tsvRes = try TechTreeOutlineImporter.importOutline(data: Data(tsvText.utf8), fileNameHint: "curriculum.tsv")
        XCTAssertEqual(tsvRes.detectedFormat, .csv)
        XCTAssertEqual(tsvRes.graph.nodes.count, 2)
        let t1 = try XCTUnwrap(tsvRes.graph.node(for: "t1"))
        XCTAssertEqual(t1.title, "微分方程")
        XCTAssertEqual(t1.domain, .computingAI)
        XCTAssertEqual(t1.tier, .core)
        XCTAssertEqual(t1.prerequisiteIDs, ["t0"])
        XCTAssertEqual(t1.estimatedHours, 22)
        XCTAssertEqual(t1.keyConcepts, ["ODE", "数值解"])
    }

    func testTechTreeLayoutEngineZeroOverlapAnd1000NodeDeepChainPerformance() async throws {
        // 1) 多层多域密集图零重叠验证（横向与纵向布局）
        var denseNodes: [TechTreeNode] = []
        let domains: [TechTreeDomain] = [.foundations, .computingAI, .engineeringTech]
        for layerIdx in 0..<4 {
            for dIdx in 0..<domains.count {
                for itemIdx in 0..<5 {
                    let id = "dense_\(layerIdx)_\(dIdx)_\(itemIdx)"
                    let prereqs: [String] = layerIdx == 0 ? [] : ["dense_\(layerIdx - 1)_\(dIdx)_\(itemIdx)"]
                    denseNodes.append(
                        TechTreeNode(
                            id: id,
                            title: "节点 \(layerIdx)-\(dIdx)-\(itemIdx)",
                            domain: domains[dIdx],
                            tier: TechTreeTier(rawValue: layerIdx) ?? .frontier,
                            prerequisiteIDs: prereqs,
                            isMilestone: itemIdx == 0
                        )
                    )
                }
            }
        }
        let denseGraph = TechTreeGraph(id: "dense-60", title: "Dense 60", nodes: denseNodes)
        let engine = TechTreeLayoutEngine()

        for dir in [TechTreeLayoutDirection.concentricCloud, .leftToRight, .topToBottom] {
            let snap = await engine.layout(for: denseGraph, direction: dir)
            XCTAssertEqual(snap.nodeLayouts.count, denseNodes.count)
            let frames = snap.nodeLayouts.map(\.frame)
            for i in 0..<frames.count {
                for j in (i + 1)..<frames.count {
                    XCTAssertFalse(frames[i].intersects(frames[j]), "密集布局(\(dir.rawValue)) 节点 \(i) 与 \(j) 发生重叠")
                }
            }
        }

        // 1b) 内置 199 节点全教科书知识云 .concentricCloud 零重叠及最外层边界验证
        let builtInCloudSnap = await engine.layout(for: BuiltInAllIndustryTechTree.graph, direction: .concentricCloud)
        XCTAssertEqual(builtInCloudSnap.nodeLayouts.count, BuiltInAllIndustryTechTree.graph.nodes.count)
        XCTAssertEqual(builtInCloudSnap.cloudSectors.count, 9)
        XCTAssertGreaterThan(builtInCloudSnap.outerHorizonRadius, 400)
        let builtInFrames = builtInCloudSnap.nodeLayouts.map(\.frame)
        for i in 0..<builtInFrames.count {
            for j in (i + 1)..<builtInFrames.count {
                XCTAssertFalse(builtInFrames[i].intersects(builtInFrames[j]), "内置知识云星点 \(i) 与 \(j) 发生重叠")
            }
        }

        // 2) 1000 节点深链布局性能（< 0.5s）及零重叠验证
        let chainCount = 1000
        var chainNodes: [TechTreeNode] = []
        chainNodes.reserveCapacity(chainCount)
        for i in 0..<chainCount {
            let domain = TechTreeDomain.allCases[i % TechTreeDomain.allCases.count]
            let tier = TechTreeTier(rawValue: min(3, i % 4)) ?? .frontier
            chainNodes.append(
                TechTreeNode(
                    id: "deep_\(i)",
                    title: "Deep Chain \(i)",
                    domain: domain,
                    tier: tier,
                    prerequisiteIDs: i == 0 ? [] : ["deep_\(i - 1)"]
                )
            )
        }
        let deepGraph = TechTreeGraph(id: "deep-1000", title: "Deep 1000 Chain", nodes: chainNodes)

        let t0 = CFAbsoluteTimeGetCurrent()
        let deepSnap = await engine.layout(for: deepGraph, direction: .leftToRight)
        let elapsed = CFAbsoluteTimeGetCurrent() - t0

        XCTAssertEqual(deepSnap.nodeLayouts.count, chainCount)
        XCTAssertEqual(deepSnap.edgeLayouts.count, chainCount - 1)
        XCTAssertLessThan(elapsed, 0.5, "1000 节点深链布局耗时过长（实测 \(elapsed)s，要求 < 0.5s）")

        let sortedByLayer = deepSnap.nodeLayouts.sorted { $0.layer < $1.layer }
        for i in 1..<sortedByLayer.count {
            XCTAssertGreaterThan(sortedByLayer[i].layer, sortedByLayer[i - 1].layer)
            XCTAssertFalse(sortedByLayer[i].frame.intersects(sortedByLayer[i - 1].frame))
        }
    }
}
