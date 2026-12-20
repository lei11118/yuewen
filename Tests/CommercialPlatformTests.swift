import Compression
import Foundation
import PDFKit
import XCTest
@testable import YuewenPrototype

@MainActor
final class CommercialPlatformTests: XCTestCase {

    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("yuewen_commercial_test_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func testFountainPenGraphitePencilAndGeometryShapeSnapping() {
        // 1. 钢笔方向笔锋宽度变化（撇捺斜角显著宽于平行笔尖方向）
        let parallelNib = StrokeGeometryBuilder.effectiveWidth(
            brush: .fountainPen,
            baseWidth: 2.4,
            force: 0.7,
            speed: 120,
            altitude: 1.0,
            roll: 0,
            directionAngle: .pi / 4.0
        )
        let perpendicularNib = StrokeGeometryBuilder.effectiveWidth(
            brush: .fountainPen,
            baseWidth: 2.4,
            force: 0.7,
            speed: 120,
            altitude: 1.0,
            roll: 0,
            directionAngle: -.pi / 4.0
        )
        XCTAssertGreaterThan(perpendicularNib, parallelNib * 1.35)

        // 2. 铅笔侧锋倾斜粗细调节
        let uprightPencil = StrokeGeometryBuilder.effectiveWidth(
            brush: .graphitePencil,
            baseWidth: 2.4,
            force: 0.6,
            speed: 100,
            altitude: .pi / 2.0
        )
        let tiltedPencil = StrokeGeometryBuilder.effectiveWidth(
            brush: .graphitePencil,
            baseWidth: 2.4,
            force: 0.6,
            speed: 100,
            altitude: 0.35
        )
        XCTAssertGreaterThan(tiltedPencil, uprightPencil * 1.5)

        // 3. 基础几何图形规整器：识别抖动直线与手绘圆/椭圆
        var lineSamples: [RawTouchSample] = []
        for i in 0...16 {
            let x = 20.0 + CGFloat(i) * 10.0
            let jitterY = 100.0 + sin(CGFloat(i)) * 1.2
            lineSamples.append(RawTouchSample(point: PDFPagePoint(x: x, y: jitterY), timestamp: Double(i) * 0.01, force: 0.5))
        }
        let snappedLine = StrokeGeometrySnapper.snapIfRecognizable(samples: lineSamples)
        XCTAssertEqual(snappedLine?.kind, .line)
        XCTAssertNotNil(snappedLine?.samples.first)

        var circleSamples: [RawTouchSample] = []
        for i in 0...32 {
            let theta = CGFloat(i) * (.pi * 2.0) / 32.0
            let pt = PDFPagePoint(x: 200.0 + cos(theta) * 60.0 + sin(theta * 3) * 1.8, y: 200.0 + sin(theta) * 60.0)
            circleSamples.append(RawTouchSample(point: pt, timestamp: Double(i) * 0.01, force: 0.6))
        }
        let snappedEllipse = StrokeGeometrySnapper.snapIfRecognizable(samples: circleSamples)
        XCTAssertEqual(snappedEllipse?.kind, .ellipse)
    }

    func testKnowledgeManagerManualRelationsSnapshotsAndGraphLayout() {
        let manager = KnowledgeManager()
        let snap = KnowledgeSourceSnapshot(
            documentFingerprint: "deleted_doc_sha256",
            documentTitle: "Real Analysis Textbook",
            pageIndex: 41,
            quotedText: "Every bounded sequence in R has a convergent subsequence.",
            contextSentence: "The Bolzano-Weierstrass theorem characterizes sequential compactness."
        )
        let n1 = manager.createNodeFromSourceSnapshot(
            title: "Bolzano-Weierstrass Theorem",
            snapshot: snap,
            userCommentary: "核心前提：有界数列必有收敛子列",
            folderName: "数学分析",
            tags: ["紧致性", "定理"]
        )
        let n2 = manager.createNode(
            title: "Heine-Borel Theorem",
            folderName: "数学分析",
            tags: ["紧致性"],
            initialBlocks: [KnowledgeContentBlock(payload: .paragraph(text: "闭区间上的有界闭集即紧集"))]
        )

        XCTAssertTrue(n1.authoredByUser)
        XCTAssertEqual(n1.linkedSnapshots.first?.pageIndex, 41)

        // 版本编辑与历史快照回滚（第 12.8 节）：防抖无快照更新不污染历史栈
        var draftN2 = n2
        draftN2.title = "Heine-Borel (Draft)"
        manager.updateNode(draftN2, recordSnapshot: false)
        XCTAssertTrue((manager.nodeRevisionSnapshots[n2.id] ?? []).isEmpty)

        var editedN2 = draftN2
        editedN2.title = "Heine-Borel (Edited)"
        manager.updateNode(editedN2, recordSnapshot: true)
        XCTAssertEqual(manager.nodes.first(where: { $0.id == n2.id })?.title, "Heine-Borel (Edited)")
        XCTAssertTrue(manager.restorePreviousRevision(for: n2.id))
        XCTAssertEqual(manager.nodes.first(where: { $0.id == n2.id })?.title, "Heine-Borel (Draft)")

        // 人工关系：防自环、支持有向与图谱布局
        XCTAssertNil(manager.createManualRelation(from: n1.id, to: n1.id, label: "自环"))
        let rel = manager.createManualRelation(from: n1.id, to: n2.id, label: "等价于", isDirected: false)
        XCTAssertNotNil(rel)
        XCTAssertEqual(manager.relatedNodes(for: n1.id).count, 1)

        let graph = manager.buildGraphLayout(focusNodeID: n1.id, canvasSize: CGSize(width: 400, height: 400))
        XCTAssertEqual(graph.vertices.count, 2)
        XCTAssertEqual(graph.edges.count, 1)
        XCTAssertTrue(graph.vertices.first(where: { $0.id == n1.id })?.isFocusCenter == true)
    }

    func testFSRS5SchedulingActiveRecallHintsAndEvidenceBasedAbilityAssessment() {
        // 1. 验证 FSRS-5 忘却曲线锚点恒等性：t == S 时提取概率 R(S, S) == 0.90
        let rAtS = FSRSScheduler.currentRetrievability(stability: 12.5, elapsedDays: 12.5)
        XCTAssertEqual(rAtS, 0.90, accuracy: 0.0001)

        let manager = MemoryManager()
        let knowledge = KnowledgeManager()
        let knA = knowledge.createNode(title: "Lagrange Mean Value")
        let knB = knowledge.createNode(title: "Rolle's Theorem")
        _ = knowledge.createManualRelation(from: knB.id, to: knA.id, label: "前置基础")

        let card = manager.createCard(
            title: "拉格朗日中值定理",
            promptText: "写出连续可微函数在闭区间 [a, b] 上的中值结论",
            hints: ["先利用两端点线性辅助函数构造新函数", "套用罗尔定理得导数为零点"],
            answerText: "f'(ξ) = (f(b) - f(a)) / (b - a)",
            materialKind: .theorem,
            targetDimension: .independentDerivation,
            linkedNodeID: knA.id
        )

        // 只读图谱协同（第 13.17 节）：可读取前置概念但绝不修改稳定性
        let prereqs = manager.relatedPrerequisiteContext(for: card, knowledge: knowledge)
        XCTAssertEqual(prereqs.count, 1)
        XCTAssertEqual(card.fsrsState.stability, 0.0)

        // 无训练记录的维度必须真实返回「尚未评估」
        let initialAbilities = manager.evaluateAbilityDimensions()
        if case .unassessed = initialAbilities[.transfer] {} else {
            XCTFail("未练习维度绝不能虚构分数")
        }

        // 第 1 次复习：使用提示后选择 Good -> 记录提示等级并排期正间隔
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        let log1 = manager.recordReview(
            cardID: card.id,
            rating: .good,
            hintLevelUsed: .keywords,
            hadHandwrittenAttempt: true,
            now: t0
        )
        XCTAssertEqual(log1?.recalledSuccessfully, true)
        XCTAssertEqual(log1?.hintLevelUsed, .keywords)
        XCTAssertGreaterThan(manager.cards[0].fsrsState.scheduledDays, 0)

        // 达到稳定性天数后无提示独立顺利通过 -> 稳定性继续显著增长
        let t1 = t0.addingTimeInterval(Double(manager.cards[0].fsrsState.scheduledDays) * 86400.0)
        let prevS = manager.cards[0].fsrsState.stability
        let log2 = manager.recordReview(
            cardID: card.id,
            rating: .good,
            hintLevelUsed: .none,
            hadHandwrittenAttempt: true,
            now: t1
        )
        XCTAssertGreaterThan(manager.cards[0].fsrsState.stability, prevS)
        XCTAssertEqual(log2?.hintLevelUsed, HintDisclosureLevel.none)

        // 失败重练 (.again)：recalledSuccessfully 必须为 false，且立即进入重学队列（scheduledNextDays == 0）
        let t2 = t1.addingTimeInterval(10 * 86400.0)
        let log3 = manager.recordReview(
            cardID: card.id,
            rating: .again,
            hintLevelUsed: .none,
            hadHandwrittenAttempt: false,
            now: t2
        )
        XCTAssertEqual(log3?.recalledSuccessfully, false)
        XCTAssertEqual(log3?.scheduledNextDays, 0)
        XCTAssertEqual(manager.cards[0].fsrsState.phase, .relearning)

        // 检验循证能力评价严格区分独立提取 vs 提示辅助
        let updatedEval = manager.evaluateAbilityDimensions()
        if case let .assessed(samples, indepRate, assistedRate) = updatedEval[.independentDerivation] {
            XCTAssertEqual(samples, 3)
            XCTAssertEqual(indepRate, 1.0 / 3.0, accuracy: 0.01)
            XCTAssertEqual(assistedRate, 1.0 / 3.0, accuracy: 0.01)
        } else {
            XCTFail("应统计出 independentDerivation 维度真实样本")
        }
    }

    func testEPUBParsingChapterSelectionFullPersistenceAndFTS5GlobalSearch() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        // 1. 生成标准 EPUB 电子书并走真实导入管线（沙盒复制 + SHA-256 指纹 + 文档格式标注）
        let epubData = EPUBDocumentService.buildSampleEPUBData(
            title: "Cognitive Psychology & Retrieval",
            author: "H. L. Roediger",
            chapters: [
                (title: "Testing Effect Overview", bodyHTML: "<p>Repeated testing stabilizes long-term recall in scientific domains.</p>"),
                (title: "Transfer Phenomena", bodyHTML: "<p>Desirable difficulties promote schema transfer across domains.</p>")
            ]
        )
        let sourceEPUB = dir.appendingPathComponent("cognitive.epub")
        try epubData.write(to: sourceEPUB)

        let assetsDir = dir.appendingPathComponent("Assets", isDirectory: true)
        let imported = try LocalPDFImporter.importDocument(from: sourceEPUB, destinationDirectory: assetsDir)
        XCTAssertEqual(imported.mediaFormat, .epub)
        XCTAssertEqual(imported.pageCount, 2)

        let parsed = try EPUBDocumentService.parseBook(at: imported.localURL)
        XCTAssertEqual(parsed.title, "Cognitive Psychology & Retrieval")
        XCTAssertEqual(parsed.chapters.count, 2)
        let layer1 = EPUBDocumentService.makePageTextLayer(for: parsed.chapters[0], documentFingerprint: imported.fingerprint)
        XCTAssertTrue(layer1.normalizedText.contains("Repeated testing stabilizes"))

        // 2. 将 EPUB 资产、知识节点、人工关联、记忆卡片、训练日志及自由遮挡写入 SQLite v3 并验证全文搜索
        let db = UserDatabaseStore(databaseURL: dir.appendingPathComponent("yuewen_v3.sqlite"))
        let ver = await db.readSchemaVersion()
        XCTAssertEqual(ver, 3)

        let asset = LocalPDFImporter.makeLibraryAsset(from: imported, folderName: "认知科学")
        await db.upsertAsset(asset)

        let node = KnowledgeNodeRecord(
            title: "Testing Effect",
            folderName: "认知科学",
            tags: ["检索练习"],
            blocks: [
                KnowledgeContentBlock(payload: .paragraph(text: "Testing stabilizes memory far better than passive restudy."))
            ]
        )
        await db.upsertKnowledgeNode(node)

        let card = MemoryCardRecord(
            title: "Testing Effect Mechanism",
            promptText: "Why does testing beat passive re-reading?",
            answerText: "Active retrieval strengthens retrieval routes.",
            linkedNodeID: node.id
        )
        await db.upsertMemoryCard(card)

        let mask = FreeOcclusionMask(
            documentFingerprint: imported.fingerprint,
            pageIndex: 1,
            normalizedX: 0.1,
            normalizedY: 0.2,
            normalizedWidth: 0.6,
            normalizedHeight: 0.15,
            label: "Desirable Difficulty",
            answerNote: "Desirable difficulties promote transfer.",
            linkedCardID: card.id
        )
        await db.upsertOcclusion(mask)

        let hits = await db.searchGlobal(query: "Testing")
        XCTAssertTrue(hits.contains { $0.domain == .knowledge && $0.knowledgeNodeID == node.id })
        XCTAssertTrue(hits.contains { $0.domain == .memory && $0.memoryCardID == card.id })

        let libHits = await db.searchGlobal(query: "Cognitive")
        XCTAssertTrue(libHits.contains { $0.domain == .library && $0.documentFingerprint == imported.fingerprint })

        // 3. 验证全量 .yuewenbackup.zip 备份与全新目标库恢复（完整还原 PDF/EPUB + 智库 + 记忆 + 遮挡）
        let backupOut = dir.appendingPathComponent("full_v3.yuewenbackup.zip")
        let (archiveURL, manifest) = try await BackupManager.createBackupArchive(
            database: db,
            assetsDirectory: assetsDir,
            preferences: StoredBackupPreferences(),
            destinationURL: backupOut
        )
        XCTAssertFalse(manifest.containsCredentials)
        XCTAssertEqual(manifest.assets.count, 1)

        let cleanDir = dir.appendingPathComponent("RestoredContainer", isDirectory: true)
        let restoredDB = UserDatabaseStore(databaseURL: cleanDir.appendingPathComponent("restored.sqlite"))
        let restoredAssetsDir = cleanDir.appendingPathComponent("Assets", isDirectory: true)
        let report = try await BackupManager.restoreBackupArchive(
            from: archiveURL,
            into: restoredDB,
            assetsDirectory: restoredAssetsDir,
            applyPreferences: { _ in }
        )

        XCTAssertEqual(report.restoredAssetCount, 1)
        XCTAssertEqual(report.restoredKnowledgeNodeCount, 1)
        XCTAssertEqual(report.restoredMemoryCardCount, 1)

        let reloadedAssets = await restoredDB.listAssets()
        XCTAssertEqual(reloadedAssets.first?.mediaFormat, .epub)
        let reloadedNodes = await restoredDB.loadKnowledgeNodes()
        XCTAssertEqual(reloadedNodes.first?.title, "Testing Effect")
        let reloadedOcclusions = await restoredDB.loadOcclusions()
        XCTAssertEqual(reloadedOcclusions.first?.label, "Desirable Difficulty")

        await db.close()
        await restoredDB.close()
    }

    func testZIPDeflateMethod8AndWorkspaceModelEndToEndWorkflow() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        // 1. 验证 Method 8 (DEFLATE) 标准商业 EPUB/ZIP 压缩包解压完整性
        let rawPayload = Data(repeating: 0x41, count: 2048) + Data("Commercial EPUB Deflate Content".utf8)
        let deflatedZIP = encodeDeflateSingleEntryZIP(name: "chapter.txt", payload: rawPayload)
        let decodedEntries = try PureZIPArchive.decode(deflatedZIP)
        XCTAssertEqual(decodedEntries["chapter.txt"], rawPayload)

        // 2. 端到端 PrototypeWorkspaceModel V5.0 完整商业工作流：多文档导入切换 -> 跨页笔迹持久化 -> 选词编辑词典 -> 检索 -> 背景偏好冷启动恢复
        let dbURL = dir.appendingPathComponent("e2e_workspace.sqlite")
        let assetsDir = dir.appendingPathComponent("Assets", isDirectory: true)
        let model = PrototypeWorkspaceModel(
            databaseStore: UserDatabaseStore(databaseURL: dbURL),
            assetsDirectory: assetsDir,
            shouldLoadDefaults: false
        )
        XCTAssertFalse(model.isReaderActive, "冷启动默认进入极简打开资料首页")
        XCTAssertEqual(model.openTabs.count, 1)

        // 切换到第 2 篇 PDF 标签并验证切换与关闭
        model.loadFixturePDF(named: "two_column_academic", title: "双栏论文测试")
        XCTAssertEqual(model.openTabs.count, 2)
        if let firstTabID = model.openTabs.first?.id {
            model.switchTab(to: firstTabID)
            XCTAssertEqual(model.activeTabID, firstTabID)
        }

        // 加载内置 EPUB、选词编辑并保存到个人词典
        let epubData = EPUBDocumentService.buildSampleEPUBData(
            title: "Commercial E2E & Notes",
            author: "Yuewen",
            chapters: [
                (title: "Ch1", bodyHTML: "<p>Synergistic retrieval cements durable abstractions.</p>")
            ]
        )
        let epubURL = dir.appendingPathComponent("e2e.epub")
        try epubData.write(to: epubURL)
        model.importExternalDocument(from: epubURL, folderName: "商业闭环")
        XCTAssertEqual(model.currentMediaFormat, .epub)
        XCTAssertTrue(model.isReaderActive, "打开资料或导入后应直接进入纯净阅读界面")

        model.selectWordInEPUB(
            word: "Synergistic",
            contextSentence: "Synergistic retrieval cements durable abstractions.",
            chapterIndex: 0
        )
        model.selectionEditTranslationDraft = "协同增效的"
        model.selectionEditNoteDraft = "认知检索复合语境注释"
        model.saveEditedSelectionTranslation()
        XCTAssertEqual(model.translationResult?.primaryTranslation, "协同增效的")

        // 验证磨砂背景偏好往返编码
        model.backdropPreset = .deepNordicGlass
        model.backdropFrostDensity = 0.85
        let encodedPrefs = try JSONEncoder().encode(model.currentBackupPreferences())
        let decodedPrefs = try JSONDecoder().decode(StoredBackupPreferences.self, from: encodedPrefs)
        XCTAssertEqual(decodedPrefs.backdropPresetRaw, BackdropPreset.deepNordicGlass.rawValue)
        XCTAssertEqual(decodedPrefs.backdropFrostDensity, 0.85, accuracy: 0.001)

        // 等待异步持久化落库后，使用全新 PrototypeWorkspaceModel 实例冷启动恢复并搜索词典
        try? await Task.sleep(nanoseconds: 250_000_000)
        let reloadedModel = PrototypeWorkspaceModel(
            databaseStore: UserDatabaseStore(databaseURL: dbURL),
            assetsDirectory: assetsDir,
            shouldLoadDefaults: false
        )
        await reloadedModel.bootstrapPersistentState()
        XCTAssertTrue(reloadedModel.translationEngine.savedEntries.contains { $0.wordOrPhrase == "Synergistic" })

        await reloadedModel.performGlobalSearch("Synergistic")
        XCTAssertTrue(reloadedModel.searchResults.contains { $0.domain == .dictionary })

        await model.shutdownForTeardown()
        await reloadedModel.shutdownForTeardown()
    }

    private func encodeDeflateSingleEntryZIP(name: String, payload: Data) -> Data {
        var compressed = Data(count: payload.count + 256)
        let compSize: Int = compressed.withUnsafeMutableBytes { outPtr in
            guard let dst = outPtr.bindMemory(to: UInt8.self).baseAddress else { return 0 }
            return payload.withUnsafeBytes { inPtr in
                guard let src = inPtr.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return compression_encode_buffer(dst, payload.count + 256, src, payload.count, nil, COMPRESSION_ZLIB)
            }
        }
        compressed.count = compSize

        let nameData = Data(name.utf8)
        let crc = PureZIPArchive.crc32(payload)
        var archive = Data()
        func append16(_ v: UInt16) { var le = v.littleEndian; withUnsafeBytes(of: &le) { archive.append(contentsOf: $0) } }
        func append32(_ v: UInt32) { var le = v.littleEndian; withUnsafeBytes(of: &le) { archive.append(contentsOf: $0) } }

        let localOffset = UInt32(archive.count)
        append32(0x04034B50)
        append16(20); append16(0x0800); append16(8); append16(0); append16(0)
        append32(crc); append32(UInt32(compressed.count)); append32(UInt32(payload.count))
        append16(UInt16(nameData.count)); append16(0)
        archive.append(nameData)
        archive.append(compressed)

        let cdOffset = UInt32(archive.count)
        append32(0x02014B50)
        append16(20); append16(20); append16(0x0800); append16(8); append16(0); append16(0)
        append32(crc); append32(UInt32(compressed.count)); append32(UInt32(payload.count))
        append16(UInt16(nameData.count)); append16(0); append16(0); append16(0); append16(0)
        append32(0); append32(localOffset)
        archive.append(nameData)

        let cdSize = UInt32(archive.count) - cdOffset
        append32(0x06054B50)
        append16(0); append16(0); append16(1); append16(1)
        append32(cdSize); append32(cdOffset); append16(0)
        return archive
    }

    @MainActor
    func testDuotonePalettesMathProportionsAndCarvedMotifsRoundTrip() throws {
        // 1. 黄金比例与纸张 √2 比例验证
        let golden = YuewenMath.goldenWindowSize(width: 580)
        XCTAssertEqual(golden.width / max(1, golden.height), YuewenMath.phi, accuracy: 0.02)
        let din = YuewenMath.dinPageSize(width: 448)
        XCTAssertEqual(din.height / max(1, din.width), YuewenMath.paperRatio, accuracy: 0.02)

        // 2. 五大双色配色默认深色优先与完整分辨率验证
        XCTAssertTrue(YuewenPalettePreset.emeraldApricot.isDarkFirst)
        XCTAssertFalse(YuewenPalettePreset.daylightEmerald.isDarkFirst)
        XCTAssertEqual(YuewenPalettePreset.allCases.count, 5)
        XCTAssertEqual(CarvedMotifKind.allCases.count, 6)

        // 3. 偏好兼容迁移解码（移除新增字段后模拟旧版 JSON，验证自动回落深墨绿暖杏双色与金葵默认值）
        let baseData = try JSONEncoder().encode(StoredBackupPreferences())
        var dict = try XCTUnwrap(JSONSerialization.jsonObject(with: baseData) as? [String: Any])
        dict.removeValue(forKey: "palettePresetRaw")
        dict.removeValue(forKey: "carvedMotifRaw")
        let legacyData = try JSONSerialization.data(withJSONObject: dict)
        let decoded = try JSONDecoder().decode(StoredBackupPreferences.self, from: legacyData)
        XCTAssertEqual(decoded.palettePresetRaw, YuewenPalettePreset.emeraldApricot.rawValue)
        XCTAssertEqual(decoded.carvedMotifRaw, CarvedMotifKind.sunflower.rawValue)
        XCTAssertEqual(decoded.readerPalettePresetRaw, YuewenPalettePreset.emeraldApricot.rawValue)

        // 4. 首页外观与文内研读背景完全独立验证
        let dir = try makeTempDir()
        let dbURL = dir.appendingPathComponent("scope-isolation.sqlite")
        let model = PrototypeWorkspaceModel(
            databaseStore: UserDatabaseStore(databaseURL: dbURL),
            assetsDirectory: dir,
            shouldLoadDefaults: false
        )
        model.setPalettePreset(.obsidianVermilion, scope: .reader)
        model.setBackdropPreset(.rainMistSlate, scope: .reader)
        XCTAssertEqual(model.palettePreset(for: .home), .emeraldApricot, "调整文内背景不得联动改动首页")
        XCTAssertEqual(model.backdropPreset(for: .home), .deepNordicGlass)
        XCTAssertEqual(model.backdropPreset(for: .reader), .rainMistSlate)
    }

    @MainActor
    func testEPUBVectorPDFParityOutlineEntitiesHoverAndTypography() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let epubData = EPUBDocumentService.buildSampleEPUBData(
            title: "River Bank & Memory",
            author: "Yuewen Press",
            chapters: [
                (
                    title: "Chapter 1: Foundations",
                    bodyHTML: "<p>The engineer walked along the river bank&mdash;we&rsquo;re testing active retrieval&hellip;</p>"
                ),
                (
                    title: "Chapter 2: Consolidation",
                    bodyHTML: "<p>Long-term recall consolidates over spaced intervals across cognitive domains.</p>"
                )
            ]
        )
        let epubURL = dir.appendingPathComponent("parity_sample.epub")
        try epubData.write(to: epubURL)

        let parsed = try EPUBDocumentService.parseBook(at: epubURL)
        XCTAssertTrue(parsed.chapters[0].fullText.contains("—"), "HTML entity &mdash; must decode cleanly")
        XCTAssertTrue(parsed.chapters[0].fullText.contains("’"), "HTML entity &rsquo; must decode cleanly")
        XCTAssertTrue(parsed.chapters[0].fullText.contains("…"), "HTML entity &hellip; must decode cleanly")

        let cacheDir = dir.appendingPathComponent("EPUBPDFCache", isDirectory: true)
        let firstRender = try EPUBToPDFRenderer.renderPDF(
            for: parsed,
            fingerprint: "parity-fp-001",
            fontSize: 16.0,
            useSerif: true,
            cacheDirectory: cacheDir
        )
        XCTAssertGreaterThanOrEqual(firstRender.pageCount, 2)
        XCTAssertEqual(firstRender.chapterStartPages.count, 2)
        XCTAssertEqual(firstRender.chapterStartPages[0], 0)
        XCTAssertGreaterThanOrEqual(firstRender.chapterStartPages[1], 1)

        // 验证磁盘缓存 sidecar 命中
        let cachedRender = try EPUBToPDFRenderer.renderPDF(
            for: parsed,
            fingerprint: "parity-fp-001",
            fontSize: 16.0,
            useSerif: true,
            cacheDirectory: cacheDir
        )
        XCTAssertEqual(cachedRender.pageCount, firstRender.pageCount)
        XCTAssertEqual(cachedRender.chapterStartPages, firstRender.chapterStartPages)

        // 验证渲染后的 EPUB PDF 为纯原生矢量文字层（零 OCR 调用），且支持词组悬停识别
        let pdfDoc = try XCTUnwrap(PDFDocument(url: firstRender.pdfURL))
        let extractor = DocumentTextExtractor()
        let diag = DiagnosticsTracker()
        let rawLayer = await extractor.pageTextLayer(for: pdfDoc, documentFingerprint: "parity-fp-001", pageIndex: 0, diagnostics: diag)
        let layer = try XCTUnwrap(rawLayer)
        XCTAssertEqual(layer.sourceKind, .nativePDF)
        XCTAssertEqual(diag.ocrInvocationCount, 0)
        XCTAssertTrue(layer.normalizedText.contains("river bank"), "Actual EPUB PDF text: \(layer.normalizedText)")
        XCTAssertTrue(layer.normalizedText.contains("active retrieval"))

        if let riverRun = layer.originalRuns.first(where: { $0.text.lowercased().contains("river") }) {
            let hover = HoverLookupEngine.resolveHover(
                at: PDFPagePoint(x: riverRun.bounds.cgRect.midX, y: riverRun.bounds.cgRect.midY),
                in: layer,
                documentFingerprint: "parity-fp-001"
            )
            XCTAssertNotNil(hover)
            XCTAssertEqual(hover?.kind, .phrase)
            XCTAssertEqual(hover?.spokenText.lowercased(), "river bank")
        }

        // 验证 WorkspaceModel 打开 EPUB 与 PDF 同构（目录、持久化路径、字号重排）
        let model = PrototypeWorkspaceModel(
            databaseStore: UserDatabaseStore(databaseURL: dir.appendingPathComponent("epub-parity.sqlite")),
            assetsDirectory: dir,
            shouldLoadDefaults: false
        )
        model.openLocalEPUB(at: epubURL, title: "River Bank & Memory", precomputedFingerprint: "parity-fp-001")
        XCTAssertEqual(model.currentMediaFormat, .epub)
        XCTAssertNotNil(model.currentPDFURL)
        XCTAssertEqual(model.pdfOutlineItems.count, 2)
        XCTAssertEqual(model.epubChapterStartPages.count, 2)

        // 回归护栏：验证 EPUB 跳转页面与章节切换绝不发生相互递归栈溢出
        let ch2Page = model.epubChapterStartPages[1]
        model.jumpToPage(ch2Page)
        XCTAssertEqual(model.requestedPageIndex, ch2Page)
        model.updateEPUBChapterLayer(chapterIndex: 0)
        XCTAssertEqual(model.requestedPageIndex, 0)

        model.updateEPUBTypography(fontSize: 20.0, useSerif: false)
        XCTAssertEqual(model.epubFontSize, 20.0)
        XCTAssertFalse(model.epubUseSerifFont)
        XCTAssertNotNil(model.currentPDFURL)

        await model.shutdownForTeardown()
    }
}
