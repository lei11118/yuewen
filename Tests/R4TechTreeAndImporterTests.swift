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

    // MARK: - 1. v6 去国界去政策全人类知识图谱（3,500+ 节点 / 760+ 研究方向 / 800+ 去重核心专业）严格校验

    func testBuiltInAllIndustryTechTreeStrictDAGAndSingleConnectedComponent() throws {
        let graph = BuiltInAllIndustryTechTree.graph
        let majorCatalog = BuiltInAllIndustryTechTree.majorCatalog
        XCTAssertGreaterThanOrEqual(graph.nodes.count, 3500, "v6 全人类共享教材图谱应包含 3,500+ 个去重专题模块节点")
        let higherEdSubfields = Set(graph.nodes.filter { $0.stage >= .undergraduate }.map(\.subfieldID))
        XCTAssertGreaterThanOrEqual(higherEdSubfields.count, 650, "v6 知识图谱应包含 650+ 个去国界研究方向")

        // 校验去重去行政化人类核心专业目录规模：800–920 个专业 / >= 15 学术门类 / >= 80 专业组
        XCTAssertGreaterThanOrEqual(majorCatalog.majors.count, 800, "v6 全人类核心专业目录应收敛去重至 800+ 个专业")
        XCTAssertLessThanOrEqual(majorCatalog.majors.count, 920, "v6 专业目录应完成去重收敛且不超过 920 个")
        XCTAssertGreaterThanOrEqual(majorCatalog.gates().count, 15, "应涵盖 >= 15 个纯学术学科门类")
        XCTAssertGreaterThanOrEqual(majorCatalog.groups(inGate: nil).count, 80, "应涵盖 >= 80 个专业类")
        XCTAssertTrue(majorCatalog.majors.contains { $0.title == "低空技术与工程" }, "必须包含「低空技术与工程」")
        XCTAssertTrue(majorCatalog.majors.contains { $0.title == "计算机科学与技术" }, "必须包含「计算机科学与技术」")
        XCTAssertTrue(majorCatalog.majors.contains { $0.title == "认知科学（Cognitive Science）" }, "必须包含「认知科学（Cognitive Science）」")

        let coveredDomains = Set(graph.nodes.map(\.domain))
        XCTAssertEqual(TechTreeDomain.allCases.count, 24, "应完整涵盖全部 24 个宏观一级学科板块")
        XCTAssertEqual(coveredDomains, Set(TechTreeDomain.allCases), "必须覆盖全部 24 大学科板块")

        let physSubfields = graph.subfields.filter { $0.discipline == .physics }
        XCTAssertTrue(physSubfields.contains { $0.id == "phys.condensed_matter" }, "物理学必须显式包含凝聚态物理研究方向")
        XCTAssertGreaterThanOrEqual(
            graph.nodes.filter { $0.subfieldID == "phys.condensed_matter" }.count,
            10,
            "凝聚态物理分支应包含足够颗粒度的教科书专题节点"
        )

        let coveredStages = Set(graph.nodes.map(\.stage))
        XCTAssertEqual(coveredStages, Set(TechTreeTextbookStage.allCases), "必须完整覆盖小学至硕博经典专著全部 5 大真实教育学段")
        XCTAssertEqual(TechTreeTextbookStage.allCases.count, 5, "教育学段应为真实可教的 5 阶（0..4）")

        let stats = BuiltInAllIndustryTechTree.summaryStatistics()
        XCTAssertGreaterThanOrEqual(stats.totalSubfields, 650)
        for domain in TechTreeDomain.allCases {
            XCTAssertGreaterThanOrEqual(stats.domainCounts[domain] ?? 0, 50, "学科 \(domain.title) 至少包含 50 个教科书专题节点")
        }
        XCTAssertGreaterThanOrEqual(stats.totalKnowledgeUnits, 6000, "全库真实教材知识点条目应大于 6,000 条")
        let slopTerms = ["混沌深海", "认知觉醒者", "人类未至区域触碰者", "奇点觉醒", "代码原为", "原名为", "具体应用入"]
        var nodeViolation: String?
        nodeCheck: for node in graph.nodes {
            if node.resolvedKnowledgeUnits.count < 1 {
                nodeViolation = "节点 \(node.id) 应至少含 1 条具体教科书单元"
                break
            }
            if node.canonicalTextbooks.isEmpty || node.primaryTextbook.isEmpty {
                nodeViolation = "节点 \(node.id) 缺少经典代表著作（canonicalTextbooks）"
                break
            }
            if node.firstLevelDiscipline.isEmpty {
                nodeViolation = "节点 \(node.id) 缺少一级学科归属"
                break
            }
            if node.researchDirection.isEmpty {
                nodeViolation = "节点 \(node.id) 缺少研究方向"
                break
            }
            if node.subfieldID.isEmpty {
                nodeViolation = "节点 \(node.id) 缺少 subfieldID"
                break
            }
            for u in node.knowledgeUnits {
                if u.id.hasSuffix(".u7") || u.id.hasSuffix(".u8") {
                    nodeViolation = "发现模板凑数单元 \(u.id)"
                    break nodeCheck
                }
            }
            let blob = "\(node.title) \(node.summary) \(node.milestoneEpitaph)"
            for slop in slopTerms {
                if blob.contains(slop) {
                    nodeViolation = "节点 \(node.id) 含淘汰陈词或脏备注：\(slop)"
                    break nodeCheck
                }
            }
        }
        XCTAssertNil(nodeViolation, nodeViolation ?? "")
        XCTAssertGreaterThanOrEqual(stats.totalEdges, 4000)
        XCTAssertGreaterThan(stats.crossDomainEdges, 500, "必须包含大量跨学科枢纽桥梁边")

        // 严格验证 650+ 研究方向全部抵达硕博专著顶点
        let groupedDirections = Dictionary(grouping: graph.nodes.filter { $0.stage >= .undergraduate }) {
            $0.subfieldID
        }
        XCTAssertGreaterThanOrEqual(groupedDirections.count, 650)
        var missingApexDir: String?
        for (dirKey, dirNodes) in groupedDirections {
            if !dirNodes.contains(where: { $0.stage == .graduateResearch && $0.isDirectionApex }) {
                missingApexDir = "研究方向 \(dirKey) 必须抵达硕博专著顶点"
                break
            }
        }
        XCTAssertNil(missingApexDir, missingApexDir ?? "")

        // 验证每个专业关联节点与可晋升方向 100% 合法有效
        let nodeIDSet = Set(graph.nodes.map(\.id))
        var majorViolation: String?
        majorCheck: for major in majorCatalog.majors {
            if major.undergraduateNodeIDs.count < 8 {
                majorViolation = "专业 \(major.id) (\(major.title)) 本科节点数不足 8"
                break
            }
            if major.unlockableDirectionIDs.count < 1 {
                majorViolation = "专业 \(major.id) (\(major.title)) 可选专精方向不足 1"
                break
            }
            for nid in major.undergraduateNodeIDs where !nodeIDSet.contains(nid) {
                majorViolation = "专业 \(major.id) 引用了不存在的节点 \(nid)"
                break majorCheck
            }
            for did in major.unlockableDirectionIDs where !higherEdSubfields.contains(did) {
                majorViolation = "专业 \(major.id) 引用了不存在的研究方向 \(did)"
                break majorCheck
            }
        }
        XCTAssertNil(majorViolation, majorViolation ?? "")

        // 验证严格拓扑序与零学段倒挂
        let nodeMap = Dictionary(uniqueKeysWithValues: graph.nodes.map { ($0.id, $0) })
        var stageInversion: String?
        stageCheck: for node in graph.nodes {
            for pid in node.prerequisiteIDs {
                if let pNode = nodeMap[pid], pNode.stage.rawValue > node.stage.rawValue {
                    stageInversion = "学段倒挂：\(pid) -> \(node.id)"
                    break stageCheck
                }
            }
        }
        XCTAssertNil(stageInversion, stageInversion ?? "")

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

        // 知识点级逐条打卡 + 自动晋升 mastered + 全域通关 Lv.100 验收检查
        // 先将 rootNode 重置为 available（因为上文曾将其作为 nextNode 前置设为 mastered）
        try await treeStore.setNodeStatus(.available, nodeID: rootNode.id, in: graph.id)
        let rootUnits = rootNode.resolvedKnowledgeUnits
        XCTAssertGreaterThanOrEqual(rootUnits.count, 5)
        for u in rootUnits.dropLast() {
            try await treeStore.toggleKnowledgeUnit(u.id, for: rootNode, prerequisitesMet: true, in: graph.id)
        }
        let partialState = await treeStore.progressState(for: graph.id)
        XCTAssertEqual(partialState.completedUnitIDs(for: rootNode).count, rootUnits.count - 1)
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

        // 模拟全部课程类别节点与 2,600+ 知识点全部通关
        var fullProgress = TechTreeProgressState(graphID: graph.id)
        for n in graph.nodes {
            fullProgress.masteredNodeIDs.insert(n.id)
        }
        let fullMetrics = graph.computeQuantifiedMetrics(progress: fullProgress)
        XCTAssertTrue(fullMetrics.isAllKnowledgeConquered)
        XCTAssertEqual(fullMetrics.level, 100)
        XCTAssertEqual(fullMetrics.completedKnowledgeUnits, statsTotalUnits(graph))
        XCTAssertEqual(fullMetrics.rankTitle, "已修毕人类可授之学")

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
        XCTAssertEqual(nextNode.domain, .computerScience)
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
        XCTAssertEqual(t1.domain, .computerScience)
        XCTAssertEqual(t1.tier, .core)
        XCTAssertEqual(t1.prerequisiteIDs, ["t0"])
        XCTAssertEqual(t1.estimatedHours, 22)
        XCTAssertEqual(t1.keyConcepts, ["ODE", "数值解"])
    }

    func testTechTreeLayoutEngineZeroOverlapAnd1000NodeDeepChainPerformance() async throws {
        // 1) 多层多域密集图零重叠验证（横向与纵向布局）
        var denseNodes: [TechTreeNode] = []
        let domains: [TechTreeDomain] = [.mathematics, .computerScience, .mechanicalAerospace]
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

        for dir in [TechTreeLayoutDirection.leftToRight, .topToBottom] {
            let snap = await engine.layout(for: denseGraph, direction: dir)
            XCTAssertEqual(snap.nodeLayouts.count, denseNodes.count)
            let frames = snap.nodeLayouts.map(\.frame)
            var overlapMsg: String?
            denseOuter: for i in 0..<frames.count {
                let fi = frames[i]
                for j in (i + 1)..<frames.count {
                    if fi.intersects(frames[j]) {
                        overlapMsg = "密集布局(\(dir.rawValue)) 节点 \(i) 与 \(j) 发生重叠"
                        break denseOuter
                    }
                }
            }
            XCTAssertNil(overlapMsg, overlapMsg ?? "")
        }

        // 1b) 量化教学「纵向攀登」技能树排版验证（零重叠、自底向上单调性、< 0.25s 极速渲染）
        let physicsMajor = try XCTUnwrap(BuiltInAllIndustryTechTree.majorCatalog.majors.first { $0.title == "物理学" })
        var sampleProgress = TechTreeProgressState(graphID: BuiltInAllIndustryTechTree.graph.id)
        for k12 in BuiltInAllIndustryTechTree.graph.nodes where k12.stage <= .highSchool {
            sampleProgress.masteredNodeIDs.insert(k12.id)
        }
        for uid in physicsMajor.undergraduateNodeIDs {
            sampleProgress.masteredNodeIDs.insert(uid)
        }
        sampleProgress.learnerProfile = TechTreeLearnerProfile(
            hasCompletedOnboarding: true,
            claimedK12NodeIDs: Set(BuiltInAllIndustryTechTree.graph.nodes.filter { $0.stage <= .highSchool }.map(\.id)),
            selectedMajorIDs: [physicsMajor.id],
            selectedSpecializationIDs: [physicsMajor.unlockableDirectionIDs.first ?? "phys.condensed_matter"],
            collapseMasteredFoundation: true,
            prereqPolicy: .coreOneHop
        )
        let proj = BuiltInAllIndustryTechTree.graph.projectVisibleSubgraph(
            profile: sampleProgress.learnerProfile,
            progress: sampleProgress,
            majorCatalog: BuiltInAllIndustryTechTree.majorCatalog
        )
        let tClimb0 = CFAbsoluteTimeGetCurrent()
        let climbSnap = TechTreeLayoutEngine.computeSkillTreeLayout(projection: proj, progress: sampleProgress)
        let climbElapsed = CFAbsoluteTimeGetCurrent() - tClimb0
        XCTAssertLessThan(climbElapsed, 0.25, "纵向攀登技能树排版耗时过长（实测 \(climbElapsed)s）")
        XCTAssertEqual(climbSnap.nodePlacements.count, proj.displayedCanvasNodes.count)
        let climbFrames = climbSnap.nodePlacements.map(\.frame)
        var climbOverlapMsg: String?
        climbOuter: for i in 0..<climbFrames.count {
            let fi = climbFrames[i]
            for j in (i + 1)..<climbFrames.count {
                if fi.intersects(climbFrames[j]) {
                    climbOverlapMsg = "纵向攀登技能树卡片 \(i) 与 \(j) 发生重叠"
                    break climbOuter
                }
            }
        }
        XCTAssertNil(climbOverlapMsg, climbOverlapMsg ?? "")
        // 验证依赖边严格从下方先修指向更上方的后继（fromPoint.y > toPoint.y）
        var edgeDirViolation: String?
        for edge in climbSnap.edgePlacements where edge.fromPoint.y <= edge.toPoint.y {
            edgeDirViolation = "纵向攀登树边方向必须自底向上：\(edge.id)"
            break
        }
        XCTAssertNil(edgeDirViolation, edgeDirViolation ?? "")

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

    // MARK: - 5. 国内中小学主科精准认领与撤回 / 最短缺口路线 / 局部图 / 搜索穿透 / 个人星粒与纯星图备份

    func testChinaK12MainSubjectClaimExcludesLiteracyAndSupportsUndo() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let treeStore = TechTreeStore(storageURL: dir.appendingPathComponent("tech_tree.json"))
        let userDB = UserDatabaseStore(databaseURL: dir.appendingPathComponent("user_v3.sqlite"))
        let model = PrototypeWorkspaceModel(
            databaseStore: userDB,
            assetsDirectory: dir,
            shouldLoadDefaults: false,
            techTreeStore: treeStore
        )
        let graph = BuiltInAllIndustryTechTree.graph

        // 小学仅认领语文、数学、英语，绝不误认领财经素养/信息编程/劳动手工艺/科学拓展
        model.claimTextbookStageMastered(profile: TechTreeChinaStageClaimProfile(maxStage: .elementary, onlyBigThreeSubjects: true))
        let elemMastered = model.techTreeProgress.masteredNodeIDs
        XCTAssertFalse(elemMastered.isEmpty)
        for id in elemMastered {
            let node = try XCTUnwrap(graph.node(for: id))
            XCTAssertTrue(["语文", "数学", "英语"].contains(node.subjectTag), "小学主科认领意外包含非三大主科：\(node.title) (\(node.subjectTag))")
            XCTAssertTrue(node.curriculumRole != .literacyExtension)
        }
        XCTAssertFalse(elemMastered.contains("eco.k6_money_trade"))
        XCTAssertFalse(elemMastered.contains("cmp.k6_digital_spark"))
        XCTAssertFalse(elemMastered.contains("eng.k6_handcraft_tool"))
        XCTAssertNotNil(model.techTreeUndoBannerMessage)

        // 验证 4 秒撤回药完整恢复认领前空进度
        model.undoLastTechTreeClaim()
        XCTAssertTrue(model.techTreeProgress.masteredNodeIDs.isEmpty)
        XCTAssertNil(model.techTreeUndoSnapshot)

        // 高中物理核心分科（物理 + 化学 + 生物）：严格排除通用技术、信息编程、政治、地理、历史等未选/拓展课
        let hsProfile = TechTreeChinaStageClaimProfile(
            maxStage: .highSchool,
            onlyBigThreeSubjects: false,
            includeMiddleMinorExamSubjects: false,
            highSchoolPrimaryChoice: .physics,
            highSchoolSecondaryChoices: ["化学", "生物"]
        )
        model.claimTextbookStageMastered(profile: hsProfile)
        let hsMastered = model.techTreeProgress.masteredNodeIDs
        XCTAssertFalse(hsMastered.contains("eng.hs_design_structure"))
        XCTAssertFalse(hsMastered.contains("cmp.hs_algo_prog"))
        XCTAssertFalse(hsMastered.contains("eco.hs_political_econ"))
        XCTAssertFalse(hsMastered.contains("soc.hs_philosophy_logic"))
        XCTAssertTrue(hsMastered.contains("fnd.hs_functions_calc"))
        XCTAssertTrue(hsMastered.contains("nat.hs_physics_mech"))
        await userDB.close()
    }

    func testPathPlannerLocalGraphUnitSearchCustomUnitAndProgressJSONRoundtrip() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let treeStore = TechTreeStore(storageURL: dir.appendingPathComponent("tech_tree.json"))
        let graph = BuiltInAllIndustryTechTree.graph
        let node = try XCTUnwrap(graph.node(for: "fnd.linear_algebra"))

        // 1. 最短缺失前置路径规划
        let gap = graph.missingPrerequisiteChain(to: node.id, masteredIDs: [])
        XCTAssertGreaterThan(gap.orderedMissingNodes.count, 0)
        XCTAssertGreaterThan(gap.totalMissingUnits, 0)
        XCTAssertGreaterThan(gap.totalMissingHours, 0)

        // 2. Obsidian 局部图 2 跳子图与星点出入度统计
        let sub = graph.subgraphNeighborhood(around: node.id, depth: 2)
        XCTAssertTrue(sub.contains(node.id))
        XCTAssertGreaterThan(sub.count, 3)
        let degStats = graph.nodeDegreeStats()
        XCTAssertGreaterThan(degStats[node.id]?.outDeg ?? 0, 0)

        // 3. 穿透搜索微知识点标题与教材出处
        let hits = graph.matchingKnowledgeNodes(query: "勒贝格")
        XCTAssertTrue(hits.contains(where: { $0.node.id == "fnd.real_analysis" && !$0.matchedUnitIDs.isEmpty }))

        // 4. 追加个人自建知识点星粒、专注时长计入与纯 JSON 进度导入导出
        let s1 = try await treeStore.addCustomKnowledgeUnit(
            title: "奇异值分解 SVD 与低秩图像压缩",
            textbookRef: "Gilbert Strang 补充讲义",
            xp: 30,
            to: node,
            in: graph.id
        )
        XCTAssertEqual(s1.customUnitsByNode[node.id]?.count, 1)
        let s2 = try await treeStore.logStudyMinutes(25, for: node.id, in: graph.id)
        XCTAssertEqual(s2.loggedMinutesByNode[node.id], 25)
        XCTAssertGreaterThanOrEqual(s2.retentionScore(for: node.id), 0.99)

        let exportedData = try await treeStore.exportProgressData(for: graph.id)
        let targetStore = TechTreeStore(storageURL: dir.appendingPathComponent("tech_tree_restored.json"))
        let restored = try await targetStore.importProgressData(exportedData, into: graph.id)
        XCTAssertEqual(restored.loggedMinutesByNode[node.id], 25)
        XCTAssertEqual(restored.customUnitsByNode[node.id]?.first?.title, "奇异值分解 SVD 与低秩图像压缩")
    }

    func testFourTierBreakthroughDetectionAndLegacyProgressReconciliation() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let treeStore = TechTreeStore(storageURL: dir.appendingPathComponent("tech_tree_reconcile.json"))
        let graph = BuiltInAllIndustryTechTree.graph

        // 1. 验证旧版已移除节点与 .u7/.u8 单元清洗兼容
        var dirtyProgress = TechTreeProgressState(
            graphID: graph.id,
            masteredNodeIDs: ["fnd.linear_algebra", "obsolete.frontier_horizon_node"],
            inProgressNodeIDs: ["fnd.real_analysis", "obsolete.deleted_node"],
            completedUnitIDsByNode: [
                "fnd.real_analysis": ["fnd.real_analysis.u1", "fnd.real_analysis.u7", "fnd.real_analysis.u8"],
                "obsolete.deleted_node": ["x"]
            ]
        )
        dirtyProgress = try await treeStore.reconcileProgress(dirtyProgress, against: graph)
        XCTAssertTrue(dirtyProgress.masteredNodeIDs.contains("fnd.linear_algebra"))
        XCTAssertFalse(dirtyProgress.masteredNodeIDs.contains("obsolete.frontier_horizon_node"))
        XCTAssertFalse(dirtyProgress.inProgressNodeIDs.contains("obsolete.deleted_node"))
        XCTAssertEqual(dirtyProgress.completedUnitIDsByNode["fnd.real_analysis"], ["fnd.real_analysis.u1"])

        // 2. 验证第三重突破：完成任一研究方向至顶点（已修毕〔方向名〕可授之学）
        let apexNode = try XCTUnwrap(graph.nodes.first(where: \.isDirectionApex))
        let dirNodes = graph.nodes.filter {
            $0.stage >= .undergraduate
                && $0.domain == apexNode.domain
                && ($0.subfieldID == apexNode.subfieldID || $0.researchDirection == apexNode.researchDirection)
                && $0.id != apexNode.id
        }
        var preDirState = TechTreeProgressState(graphID: graph.id)
        for n in dirNodes {
            preDirState.masteredNodeIDs.insert(n.id)
            preDirState.completedUnitIDsByNode[n.id] = Set(n.resolvedKnowledgeUnits.map(\.id))
        }
        let preMetrics = graph.computeQuantifiedMetrics(progress: preDirState)
        var postDirState = preDirState
        postDirState.masteredNodeIDs.insert(apexNode.id)
        postDirState.completedUnitIDsByNode[apexNode.id] = Set(apexNode.resolvedKnowledgeUnits.map(\.id))
        let postMetrics = graph.computeQuantifiedMetrics(progress: postDirState)

        let dirEvent = graph.detectHighestBreakthrough(
            from: preMetrics,
            to: postMetrics,
            previousMasteredIDs: preDirState.masteredNodeIDs,
            nextMasteredIDs: postDirState.masteredNodeIDs,
            anchorNodeID: apexNode.id
        )
        XCTAssertEqual(dirEvent?.kind, .directionApex)
        XCTAssertTrue(dirEvent?.title.contains("已修毕「\(apexNode.researchDirection)」可授之学") == true)

        // 3. 验证第四重最巅峰突破（已修毕人类可授之学）
        var nearFull = TechTreeProgressState(graphID: graph.id)
        let lastApex = try XCTUnwrap(graph.nodes.last(where: \.isDirectionApex))
        for n in graph.nodes where n.id != lastApex.id {
            nearFull.masteredNodeIDs.insert(n.id)
            nearFull.completedUnitIDsByNode[n.id] = Set(n.resolvedKnowledgeUnits.map(\.id))
        }
        let nearMetrics = graph.computeQuantifiedMetrics(progress: nearFull)
        var fullState = nearFull
        fullState.masteredNodeIDs.insert(lastApex.id)
        fullState.completedUnitIDsByNode[lastApex.id] = Set(lastApex.resolvedKnowledgeUnits.map(\.id))
        let fullMetrics = graph.computeQuantifiedMetrics(progress: fullState)

        let canonEvent = graph.detectHighestBreakthrough(
            from: nearMetrics,
            to: fullMetrics,
            previousMasteredIDs: nearFull.masteredNodeIDs,
            nextMasteredIDs: fullState.masteredNodeIDs,
            anchorNodeID: lastApex.id
        )
        XCTAssertEqual(canonEvent?.kind, .humanCanonComplete)
        XCTAssertEqual(canonEvent?.title, "已修毕人类可授之学")
        XCTAssertTrue(canonEvent?.epitaph.contains("你终于够格去问没有答案的问题了") == true)
        XCTAssertTrue(canonEvent?.epitaph.contains("巨人肩上，再往前一步。") == true)
    }

    // MARK: - 6. 迷雾显影投影与 80% 专精解锁门槛严格校验

    func testFogOfWarProjectionZeroLeakageCoreOneHopAndMajorPromotion() throws {
        let graph = BuiltInAllIndustryTechTree.graph
        let catalog = BuiltInAllIndustryTechTree.majorCatalog

        // 1) 未选专业时，绝对不泄露任何未掌握知识（即使只掌握 2 门小学课，可见数严格等于 2）
        let k12OnlyProgress = TechTreeProgressState(
            graphID: graph.id,
            masteredNodeIDs: ["fnd.k6_arithmetic", "hum.k6_chinese_literacy"],
            learnerProfile: TechTreeLearnerProfile(
                hasCompletedOnboarding: true,
                claimedK12NodeIDs: ["fnd.k6_arithmetic", "hum.k6_chinese_literacy"],
                selectedMajorIDs: [],
                selectedSpecializationIDs: []
            )
        )
        let zeroLeakProj = graph.projectVisibleSubgraph(
            profile: k12OnlyProgress.learnerProfile,
            progress: k12OnlyProgress,
            majorCatalog: catalog
        )
        XCTAssertEqual(zeroLeakProj.visibleNodeIDs, ["fnd.k6_arithmetic", "hum.k6_chinese_literacy"])
        XCTAssertFalse(zeroLeakProj.canUnlockAnySpecialization)
        XCTAssertEqual(zeroLeakProj.visibleMetrics.totalNodes, 2)

        // 2) 选中物理学专业：显影物理本科 + 直接先修跨学科前置，不暴露法律/医学或未解锁的 Stage 4 专精
        let physMajor = try XCTUnwrap(catalog.majors.first { $0.title == "物理学" })
        var ugProgress = TechTreeProgressState(
            graphID: graph.id,
            masteredNodeIDs: ["fnd.k6_arithmetic", "fnd.hs_functions_calc"],
            learnerProfile: TechTreeLearnerProfile(
                hasCompletedOnboarding: true,
                claimedK12NodeIDs: ["fnd.k6_arithmetic", "fnd.hs_functions_calc"],
                selectedMajorIDs: [physMajor.id],
                selectedSpecializationIDs: [physMajor.unlockableDirectionIDs.first ?? "phys.condensed_matter"], // 未达标前应保持未解锁屏蔽状态
                collapseMasteredFoundation: true,
                prereqPolicy: .coreOneHop
            )
        )
        let preUnlockProj = graph.projectVisibleSubgraph(
            profile: ugProgress.learnerProfile,
            progress: ugProgress,
            majorCatalog: catalog
        )
        XCTAssertTrue(preUnlockProj.visibleNodeIDs.isSuperset(of: physMajor.undergraduateNodeIDs))
        XCTAssertFalse(preUnlockProj.visibleNodes.contains(where: { $0.stage == .graduateResearch }), "本科未达标时不应提前显现 Stage 4 专精节点")
        XCTAssertFalse(preUnlockProj.visibleNodes.contains(where: { $0.domain == .law }), "选物理学不应泄露无关法学节点")
        XCTAssertTrue(preUnlockProj.collapsedFoundationNodeIDs.contains("fnd.k6_arithmetic"), "非直接前置的已修 K12 应折叠进底部基石条")
        XCTAssertTrue(preUnlockProj.roleByNodeID.values.contains(.prereqBridge), "未掌握的数学先修课应自动作为先修桥梁显影")

        // 3) 完成 80% 以上本科核心课 -> 晋升专精解锁，再展开对应研究方向 Stage 4 直到 100% 本科满贯
        let required80 = Int((Double(physMajor.undergraduateNodeIDs.count) * 0.80).rounded(.up))
        for nid in physMajor.undergraduateNodeIDs.prefix(required80) {
            ugProgress.masteredNodeIDs.insert(nid)
        }
        let targetSpec = try XCTUnwrap(physMajor.unlockableDirectionIDs.first)
        ugProgress.learnerProfile.selectedSpecializationIDs = [targetSpec]
        let unlockedProj = graph.projectVisibleSubgraph(
            profile: ugProgress.learnerProfile,
            progress: ugProgress,
            majorCatalog: catalog
        )
        XCTAssertTrue(unlockedProj.canUnlockAnySpecialization)
        XCTAssertFalse(unlockedProj.primaryMajorProgression?.isUndergraduateComplete ?? true)
        XCTAssertTrue(unlockedProj.visibleNodes.contains(where: { $0.stage == .graduateResearch && $0.subfieldID == targetSpec }), "达标并选择专精后应展开 Stage 4 研究方向节点")

        // 完成 100% 本科节点
        for nid in physMajor.undergraduateNodeIDs {
            ugProgress.masteredNodeIDs.insert(nid)
        }
        let fullUGProj = graph.projectVisibleSubgraph(
            profile: ugProgress.learnerProfile,
            progress: ugProgress,
            majorCatalog: catalog
        )
        XCTAssertTrue(fullUGProj.primaryMajorProgression?.isUndergraduateComplete ?? false)
    }

    // MARK: - 7. v6 去行政化零政策关键词 & 旗舰专业跨界污染零容忍校验

    func testZeroPolicyKeywordsAndCrossDomainMajorPurity() throws {
        let graph = BuiltInAllIndustryTechTree.graph
        let catalog = BuiltInAllIndustryTechTree.majorCatalog

        let forbiddenTerms = [
            "教育部", "MOE-", "NCES", "CIP-2020", "CIP 2020",
            "GB/T", "新高考", "国内教材", "国际教材",
            "习近平", "思想政治教育", "公安", "边防", "武警"
        ]

        for node in graph.nodes {
            let textBlob = "\(node.title) \(node.summary) \(node.primaryTextbook) \(node.firstLevelDiscipline) \(node.researchDirection)"
            for term in forbiddenTerms {
                XCTAssertFalse(textBlob.contains(term), "节点 \(node.id) 泄露政策/行政词条「\(term)」")
            }
        }
        for sf in graph.subfields {
            let sfBlob = "\(sf.title) \(sf.parentDisciplineTitle) \(sf.classificationCode)"
            for term in forbiddenTerms {
                XCTAssertFalse(sfBlob.contains(term), "研究方向 \(sf.id) 泄露政策/行政词条「\(term)」")
            }
        }
        for major in catalog.majors {
            let majorBlob = "\(major.title) \(major.englishTitle) \(major.gateTitle) \(major.groupTitle) \(major.code) \(major.source)"
            for term in forbiddenTerms {
                XCTAssertFalse(majorBlob.contains(term), "专业 \(major.id) (\(major.title)) 泄露政策/行政词条「\(term)」")
            }
        }

        func courseTitles(forMajorTitle title: String) throws -> [String] {
            let major = try XCTUnwrap(catalog.majors.first { $0.title == title }, "缺少旗舰专业「\(title)」")
            return try major.undergraduateNodeIDs.map { try XCTUnwrap(graph.node(for: $0)).title }
        }

        let aiCourses = try courseTitles(forMajorTitle: "人工智能")
        XCTAssertTrue(aiCourses.contains { $0.contains("深度学习") || $0.contains("多层感知机") || $0.contains("注意力") })
        for bad in ["电机", "电力系统", "高电压", "发电厂"] {
            XCTAssertFalse(aiCourses.contains { $0.contains(bad) }, "人工智能专业不应混入强电课程「\(bad)」")
        }

        let icCourses = try courseTitles(forMajorTitle: "微电子科学与工程")
        for bad in ["电力系统", "高压输电", "电机拖动"] {
            XCTAssertFalse(icCourses.contains { $0.contains(bad) }, "微电子专业不应混入强电课程「\(bad)」")
        }

        let nursingCourses = try courseTitles(forMajorTitle: "护理学")
        for bad in ["口腔", "牙体", "正畸"] {
            XCTAssertFalse(nursingCourses.contains { $0.contains(bad) }, "护理学不应混入口腔课程「\(bad)」")
        }

        let chemEngCourses = try courseTitles(forMajorTitle: "化学工程与工艺")
        for bad in ["炼铁", "高炉", "炼钢"] {
            XCTAssertFalse(chemEngCourses.contains { $0.contains(bad) }, "化学工程与工艺不应混入冶金课程「\(bad)」")
        }

        let archCourses = try courseTitles(forMajorTitle: "建筑学")
        for bad in ["桥梁", "水力学", "隧道"] {
            XCTAssertFalse(archCourses.contains { $0.contains(bad) }, "建筑学不应混入土木桥隧水利课程「\(bad)」")
        }

        let engCourses = try courseTitles(forMajorTitle: "英语")
        for bad in ["古代汉语", "说文解字", "甲骨文"] {
            XCTAssertFalse(engCourses.contains { $0.contains(bad) }, "英语专业不应混入汉语言文字学课程「\(bad)」")
        }

        let acctCourses = try courseTitles(forMajorTitle: "会计学")
        for bad in ["布莱克", "期权", "随机微积分"] {
            XCTAssertFalse(acctCourses.contains { $0.contains(bad) }, "会计学不应混入金融衍生品课程「\(bad)」")
        }
    }

    // MARK: - 8. 多技能树左右翼投影 + 纵梯/同心圆双视图无重叠排版验证

    func testMultiTreeWingProjectionConcentricLayoutAndZeroOverlap() throws {
        let graph = BuiltInAllIndustryTechTree.graph
        let catalog = BuiltInAllIndustryTechTree.majorCatalog
        let physMajor = try XCTUnwrap(catalog.majors.first { $0.title == "物理学" })

        // 主修物理学 + 掌握数学先修（触发左翼先修伴随树）+ 掌握微观经济学（触发右翼已修伴随树）
        let mastered: Set<String> = [
            "fnd.k6_arithmetic",
            "fnd.hs_functions_calc",
            "fnd.calculus",
            "fnd.linear_algebra",
            "eco.microeconomics"
        ]
        let progress = TechTreeProgressState(
            graphID: graph.id,
            masteredNodeIDs: mastered,
            learnerProfile: TechTreeLearnerProfile(
                hasCompletedOnboarding: true,
                claimedK12NodeIDs: ["fnd.k6_arithmetic", "fnd.hs_functions_calc"],
                selectedMajorIDs: [physMajor.id],
                selectedSpecializationIDs: [],
                collapseMasteredFoundation: true,
                prereqPolicy: .coreOneHop,
                preferredDisplayMode: .concentricRing
            )
        )
        let proj = graph.projectVisibleSubgraph(
            profile: progress.learnerProfile,
            progress: progress,
            majorCatalog: catalog
        )
        XCTAssertEqual(proj.primaryTreeColumn?.domain, .physics)
        XCTAssertTrue(proj.companionTreeColumns.contains { $0.wingSide == .left && $0.domain == .mathematics }, "物理学应自动显影数学左翼先修伴随树")
        XCTAssertTrue(proj.companionTreeColumns.contains { $0.wingSide == .right && $0.domain == .economics }, "已修跨学科课程应显影右翼已修伴随树")

        for mode in [TechTreeDisplayMode.verticalLadder, .concentricRing] {
            let t0 = CFAbsoluteTimeGetCurrent()
            let snap = TechTreeLayoutEngine.computeSkillTreeLayout(
                projection: proj,
                progress: progress,
                mode: mode
            )
            let elapsed = CFAbsoluteTimeGetCurrent() - t0
            XCTAssertLessThan(elapsed, 0.25, "\(mode.rawValue) 排版耗时过长：\(elapsed)s")
            XCTAssertEqual(snap.displayMode, mode)
            XCTAssertEqual(snap.nodePlacements.count, proj.displayedCanvasNodes.count)
            XCTAssertGreaterThanOrEqual(snap.treeHeaders.count, 3, "\(mode.rawValue) 应包含主树与左右伴随树标头")
            XCTAssertTrue(snap.treeHeaders.contains(where: { $0.role == .primaryMajor }), "\(mode.rawValue) 必须存在主技能树标头")
            if mode == .concentricRing {
                XCTAssertFalse(snap.concentricRings.isEmpty, "同心圆视图必须生成教育阶梯引导环")
            }

            let frames = snap.nodePlacements.map(\.frame)
            var overlapMsg: String?
            outer: for i in 0..<frames.count {
                for j in (i + 1)..<frames.count {
                    if frames[i].intersects(frames[j]) {
                        overlapMsg = "\(mode.rawValue) 节点卡片 \(i) 与 \(j) 发生重叠"
                        break outer
                    }
                }
            }
            XCTAssertNil(overlapMsg, overlapMsg ?? "")
        }
    }

    // MARK: - 9. 首页 / 阅读 / 技能树三域独立换肤与底图隔离验证

    func testAppearanceCustomizationScopeThreeWayIndependence() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let treeStore = TechTreeStore(storageURL: dir.appendingPathComponent("tech_tree.json"))
        let userDB = UserDatabaseStore(databaseURL: dir.appendingPathComponent("user_v3.sqlite"))
        let model = PrototypeWorkspaceModel(
            databaseStore: userDB,
            assetsDirectory: dir,
            shouldLoadDefaults: false,
            techTreeStore: treeStore
        )

        XCTAssertEqual(AppearanceCustomizationScope.allCases.count, 3)
        XCTAssertEqual(AppearanceCustomizationScope.allCases, [.home, .reader, .skillTree])

        let homePaletteBefore = model.palettePreset(for: .home)
        let homeBackdropBefore = model.backdropPreset(for: .home)
        let readerPaletteBefore = model.palettePreset(for: .reader)
        let readerBackdropBefore = model.backdropPreset(for: .reader)

        model.setPalettePreset(.indigoCeladon, scope: .skillTree)
        XCTAssertEqual(model.palettePreset(for: .skillTree), .indigoCeladon)
        XCTAssertEqual(model.backdropPreset(for: .skillTree), .deepNordicGlass)
        XCTAssertEqual(model.palettePreset(for: .home), homePaletteBefore, "更改技能树配色不应污染首页")
        XCTAssertEqual(model.backdropPreset(for: .home), homeBackdropBefore, "更改技能树底色不应污染首页")
        XCTAssertEqual(model.palettePreset(for: .reader), readerPaletteBefore, "更改技能树配色不应污染阅读页")
        XCTAssertEqual(model.backdropPreset(for: .reader), readerBackdropBefore, "更改技能树底色不应污染阅读页")

        model.setBackdropPreset(.warmParchmentFrost, scope: .reader)
        XCTAssertEqual(model.backdropPreset(for: .reader), .warmParchmentFrost)
        XCTAssertEqual(model.palettePreset(for: .reader), .daylightEmerald)
        XCTAssertEqual(model.palettePreset(for: .skillTree), .indigoCeladon, "更改阅读页外观不应影响技能树")
        XCTAssertEqual(model.palettePreset(for: .home), homePaletteBefore, "更改阅读页外观不应影响首页")

        await userDB.close()
    }
}
