import Foundation
import XCTest
@testable import YuewenPrototype

/// M5 个性化 180+ 天统一记忆引擎全量 12 项 CI 验收红线测试套件（SWIFT_STRICT_CONCURRENCY: complete）。
@MainActor
final class M5UnifiedMemoryEngineTests: XCTestCase {

    private struct SplitMix64 {
        var state: UInt64

        init(seed: UInt64) {
            self.state = seed == 0 ? 0x9E37_79B9_7F4A_7C15 : seed
        }

        mutating func nextUnit() -> Double {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            z = z ^ (z >> 31)
            return Double(z >> 11) * (1.0 / Double(UInt64(1) << 53))
        }

        mutating func nextNormal() -> Double {
            let u1 = max(1e-12, nextUnit())
            let u2 = nextUnit()
            return sqrt(-2.0 * log(u1)) * cos(2.0 * .pi * u2)
        }
    }

    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("yuewen_m5_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// 构造受控合成复习日志（支持 null w^0、任意真实稳定性倍率、以及自定义自然日跨度）。
    private func generateControlledLogs(
        seed: UInt64,
        totalLogs: Int,
        stabilityScale: Double = 1.0,
        spanDays: Int = 50,
        collapseAllDaysInto maxDaysCap: Int? = nil
    ) -> [ReviewTrainingLogRecord] {
        var rng = SplitMix64(seed: seed)
        let w = FSRSParameters.defaultFSRS6Weights
        let decay = -w[20]
        let factor = pow(0.9, 1.0 / decay) - 1.0
        let d0Easy = min(10.0, max(1.0, w[4] - exp(w[5] * 3.0) + 1.0))
        let expW8 = exp(w[8])

        let cardCount = max(1, totalLogs / 5)
        let baseDate = Date(timeIntervalSince1970: 1_750_000_000)
        var logs: [ReviewTrainingLogRecord] = []
        logs.reserveCapacity(totalLogs)

        for c in 0..<cardCount {
            let cardID = UUID()
            var s = 0.0
            var d = 5.0
            var schedDays = 1.0
            var dayOffset = Double(c % max(1, spanDays))

            for step in 0..<5 {
                let elapsed: Double
                let rating: MemoryReviewRating

                if step == 0 {
                    elapsed = 0.0
                    let u = rng.nextUnit()
                    rating = u < 0.12 ? .again : (u < 0.28 ? .hard : (u > 0.82 ? .easy : .good))
                    s = max(0.05, w[rating.rawValue - 1] * stabilityScale)
                    d = min(10.0, max(1.0, w[4] - exp(w[5] * Double(rating.rawValue - 1)) + 1.0))
                    schedDays = max(1.0, s.rounded())
                } else {
                    let jitter = 0.65 + rng.nextUnit() * 1.45
                    elapsed = max(1.0, (schedDays * jitter).rounded())
                    dayOffset += elapsed
                    let rTrue = pow(1.0 + factor * elapsed / max(0.05, s), decay)
                    if rng.nextUnit() <= rTrue {
                        let gDraw = rng.nextUnit()
                        rating = gDraw < 0.15 ? .hard : (gDraw > 0.82 ? .easy : .good)
                    } else {
                        rating = .again
                    }

                    let g = Double(rating.rawValue)
                    let damped = d + (-w[6] * (g - 3.0)) * ((10.0 - d) / 9.0)
                    d = min(10.0, max(1.0, w[7] * d0Easy + (1.0 - w[7]) * damped))
                    if rating == .again {
                        let forgetS = w[11]
                            * pow(d, -w[12])
                            * max(0.01, pow(s + 1.0, w[13]) - 1.0)
                            * exp(w[14] * (1.0 - rTrue))
                        s = max(0.05, min(s, forgetS * stabilityScale))
                    } else {
                        let hp = rating == .hard ? w[15] : 1.0
                        let eb = rating == .easy ? w[16] : 1.0
                        let growth = 1.0
                            + expW8
                            * (11.0 - d)
                            * pow(max(0.05, s), -w[9])
                            * (exp(w[10] * (1.0 - rTrue)) - 1.0)
                            * hp
                            * eb
                        s = max(0.05, s * max(1.0, growth))
                        if abs(stabilityScale - 1.0) > 1e-6 {
                            s = max(0.05, s * pow(stabilityScale, 0.25))
                        }
                    }
                    schedDays = max(1.0, s.rounded())
                }

                let reviewedAt: Date
                if let cap = maxDaysCap {
                    let cappedDay = Double(Int(dayOffset) % max(1, cap))
                    reviewedAt = baseDate.addingTimeInterval(cappedDay * 86400.0 + Double(step) * 3600.0 + Double(c % 60) * 10.0)
                } else {
                    reviewedAt = baseDate.addingTimeInterval(dayOffset * 86400.0 + Double(step) * 60.0)
                }

                logs.append(ReviewTrainingLogRecord(
                    cardID: cardID,
                    cardRevision: 1,
                    reviewedAt: reviewedAt,
                    trainingMode: "activeRecall",
                    recalledSuccessfully: rating.isRecallSuccess,
                    hintLevelUsed: .none,
                    userRating: rating,
                    hadHandwrittenAttempt: false,
                    actualElapsedDays: elapsed,
                    scheduledNextDays: schedDays,
                    evaluatedDimension: .activeRecall,
                    recallLatencyMs: Int(2200 + rng.nextUnit() * 3200),
                    isImplicitReview: false,
                    deckID: "vocab",
                    materialKind: .vocabulary
                ))
            }
        }
        return logs
    }

    // MARK: - Test 1: 数据闭环与重启恢复 + .yuewenbackup.zip 无损往返

    func test01DataPersistenceLoopRestartAndBackupRoundTrip() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let dbURL = dir.appendingPathComponent("m5_src.sqlite")
        let assetsDir = dir.appendingPathComponent("Assets", isDirectory: true)
        try FileManager.default.createDirectory(at: assetsDir, withIntermediateDirectories: true)

        let store1 = UserDatabaseStore(databaseURL: dbURL)
        let session1 = MemorySession(shouldPersistDefaults: false)
        session1.autoPersonalFitEnabled = false
        session1.memoryManager.autoPersonalFitEnabled = false
        await session1.bootstrapPersistentRecords(from: store1)

        let now = Date()
        let examDate = now.addingTimeInterval(15 * 86400.0)
        session1.memoryManager.setParetoPreset(.timeSaverLongTerm, forDeck: "longTerm")
        session1.memoryManager.setParetoPreset(.examSprintCore, forDeck: "ieltsSprint", examDate: examDate)
        session1.sspMMCTargetDays = 365.0

        // 写入生词复习 + 词组传导隐式账本
        let wordEntry = SavedDictionaryEntry(
            wordOrPhrase: "account",
            translation: "考量；说明",
            contextSentence: "We take cost into account.",
            sourceLanguage: "en",
            targetLanguage: "zh-Hans",
            documentFingerprint: "doc_m5",
            pageIndex: 0
        )
        let phraseEntry = SavedDictionaryEntry(
            wordOrPhrase: "take into account",
            translation: "将……纳入考量",
            contextSentence: "We take cost into account.",
            sourceLanguage: "en",
            targetLanguage: "zh-Hans",
            documentFingerprint: "doc_m5",
            pageIndex: 0
        )
        let allEntries = [wordEntry, phraseEntry]

        _ = session1.reviewVocabularyEntry(
            wordEntry.id,
            rating: .good,
            recallLatencyMs: 3400,
            allSavedEntries: allEntries,
            now: now.addingTimeInterval(-3 * 86400.0)
        )
        _ = session1.reviewVocabularyEntry(
            phraseEntry.id,
            rating: .good,
            recallLatencyMs: 4900,
            hadHandwrittenAttempt: true,
            allSavedEntries: allEntries,
            now: now
        )

        // 写入全知识卡片 + 用户手建知识图谱有向边隐式账本
        let nodeHigh = UUID()
        let nodeLow = UUID()
        let cardLow = session1.memoryManager.createCard(
            title: "Rolle Theorem",
            promptText: "陈述罗尔定理",
            answerText: "f'(c)=0",
            materialKind: .theorem,
            linkedNodeID: nodeLow
        )
        let cardHigh = session1.memoryManager.createCard(
            title: "Lagrange MVT",
            promptText: "由罗尔定理推导拉格朗日中值定理",
            answerText: "f'(c)=(f(b)-f(a))/(b-a)",
            materialKind: .formulaDerivation,
            linkedNodeID: nodeHigh
        )
        let userRel = KnowledgeRelationRecord(
            fromNodeID: nodeHigh,
            toNodeID: nodeLow,
            predicateLabel: "依赖",
            isDirected: true,
            authoredByUser: true
        )
        _ = session1.memoryManager.recordReview(
            cardID: cardLow.id,
            rating: .good,
            hintLevelUsed: .none,
            hadHandwrittenAttempt: false,
            recallLatencyMs: 14_000,
            now: now.addingTimeInterval(-4 * 86400.0)
        )
        _ = session1.memoryManager.recordReview(
            cardID: cardHigh.id,
            rating: .good,
            hintLevelUsed: .none,
            hadHandwrittenAttempt: true,
            recallLatencyMs: 85_000,
            knowledgeRelations: [userRel],
            now: now
        )

        await session1.flushPendingPersistence()
        let expectedVocabLogs = session1.vocabReviewLogs.count
        let expectedCardLogs = session1.memoryManager.reviewLogs.count
        let expectedVocabImplicit = session1.vocabImplicitLedger.count
        let expectedCardImplicit = session1.memoryManager.implicitLedger.count
        XCTAssertEqual(expectedVocabLogs, 2)
        XCTAssertEqual(expectedCardLogs, 2)
        XCTAssertGreaterThanOrEqual(expectedVocabImplicit, 1)
        XCTAssertGreaterThanOrEqual(expectedCardImplicit, 1)

        // 1) 重建全新 UserDatabaseStore & MemorySession，验证 100% 重启恢复
        await store1.close()
        let store2 = UserDatabaseStore(databaseURL: dbURL)
        let session2 = MemorySession(shouldPersistDefaults: false)
        await session2.bootstrapPersistentRecords(from: store2)

        XCTAssertEqual(session2.vocabReviewLogs.count, expectedVocabLogs, "生词复习日志重启后必须 100% 恢复")
        XCTAssertEqual(session2.memoryManager.reviewLogs.count, expectedCardLogs, "全知识卡复习日志重启后必须 100% 恢复")
        XCTAssertEqual(session2.vocabImplicitLedger.count, expectedVocabImplicit, "生词隐式账本重启后必须 100% 恢复")
        XCTAssertEqual(session2.memoryManager.implicitLedger.count, expectedCardImplicit, "全知识卡隐式账本重启后必须 100% 恢复")
        XCTAssertEqual(session2.sspMMCTargetDays, 365.0, accuracy: 0.001)
        XCTAssertEqual(session2.memoryManager.deckPolicies["longTerm"]?.preset, .timeSaverLongTerm)
        XCTAssertEqual(session2.memoryManager.deckPolicies["ieltsSprint"]?.preset, .examSprintCore)
        XCTAssertTrue(session2.vocabReviewLogs.contains { $0.recallLatencyMs == 4900 })
        XCTAssertTrue(session2.memoryManager.reviewLogs.contains { $0.recallLatencyMs == 85_000 })

        // 2) .yuewenbackup.zip 导出并恢复到全新数据库，验证无损往返
        let backupURL = dir.appendingPathComponent("m5_full.yuewenbackup.zip")
        _ = try await BackupManager.createBackupArchive(
            database: store2,
            assetsDirectory: assetsDir,
            preferences: StoredBackupPreferences(),
            destinationURL: backupURL
        )

        let restoredDB = UserDatabaseStore(databaseURL: dir.appendingPathComponent("m5_restored.sqlite"))
        let restoredAssets = dir.appendingPathComponent("RestoredAssets", isDirectory: true)
        _ = try await BackupManager.restoreBackupArchive(
            from: backupURL,
            into: restoredDB,
            assetsDirectory: restoredAssets,
            applyPreferences: { _ in }
        )

        let session3 = MemorySession(shouldPersistDefaults: false)
        await session3.bootstrapPersistentRecords(from: restoredDB)

        XCTAssertEqual(session3.vocabReviewLogs.count, expectedVocabLogs)
        XCTAssertEqual(session3.memoryManager.reviewLogs.count, expectedCardLogs)
        XCTAssertEqual(session3.vocabImplicitLedger.count, expectedVocabImplicit)
        XCTAssertEqual(session3.memoryManager.implicitLedger.count, expectedCardImplicit)
        XCTAssertEqual(session3.sspMMCTargetDays, 365.0, accuracy: 0.001)
        XCTAssertEqual(session3.memoryManager.deckPolicies["longTerm"]?.preset, .timeSaverLongTerm)
        XCTAssertEqual(session3.memoryManager.deckPolicies["ieltsSprint"]?.preset, .examSprintCore)

        await store2.close()
        await restoredDB.close()
    }

    // MARK: - Test 2: 旧备份向下兼容（缺少 deckPolicies / sspMMCTargetDays / implicitLedger 字段）

    func test02LegacyBackupPayloadBackwardCompatibility() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601

        let full = DatabaseBackupPayload(
            schemaVersion: UserDatabaseStore.currentSchemaVersion,
            strokeFormatVersion: UserDatabaseStore.currentStrokeFormatVersion,
            assets: [],
            strokes: [],
            highlights: [],
            ocrCorrections: [],
            dictionaryEntries: [],
            preferences: StoredBackupPreferences()
        )
        let rawData = try enc.encode(full)
        var obj = try XCTUnwrap(JSONSerialization.jsonObject(with: rawData) as? [String: Any])
        obj.removeValue(forKey: "deckPolicies")
        obj.removeValue(forKey: "sspMMCTargetDays")
        obj.removeValue(forKey: "implicitLedger")
        let legacyData = try JSONSerialization.data(withJSONObject: obj)

        let decoded = try dec.decode(DatabaseBackupPayload.self, from: legacyData)
        XCTAssertTrue(decoded.deckPolicies.isEmpty)
        XCTAssertNil(decoded.sspMMCTargetDays)
        XCTAssertTrue(decoded.implicitLedger.isEmpty)

        // 验证导入旧备份后 MemorySession 回退安全默认值
        let db = UserDatabaseStore(databaseURL: dir.appendingPathComponent("legacy_compat.sqlite"))
        let ok = await db.replaceAllFromBackup(decoded)
        XCTAssertTrue(ok)
        let session = MemorySession(shouldPersistDefaults: false)
        await session.bootstrapPersistentRecords(from: db)
        XCTAssertEqual(session.sspMMCTargetDays, SSPMMCController.defaultTargetStabilityDays, accuracy: 0.001)
        XCTAssertNotNil(session.memoryManager.deckPolicies["default"])
        await db.close()
    }

    // MARK: - Test 3: FSRS-6 拟合门控（<400、<10天、无信号 100 种子 <=5%、1/4 稳定性 3000 条采纳、隐式剔除边界）

    func test03FSRS6FittingGateThresholdsNull100SeedsQuarterStabilityAndImplicitExclusion() throws {
        // 3a. 转移数 < 400 -> 不采纳
        let smallLogs = generateControlledLogs(seed: 11, totalLogs: 350, stabilityScale: 0.25, spanDays: 45)
        let smallReport = FSRS6Optimizer.fitPersonalParameters(logs: smallLogs)
        XCTAssertLessThan(smallReport.evaluatedTransitions, 400)
        XCTAssertFalse(smallReport.adoptedPersonalWeights, "有效转移数 < 400 时不得采纳个人参数")
        XCTAssertEqual(smallReport.fittedParameters.weights, FSRSParameters.defaultFSRS6Weights)

        // 3b. 转移数 >= 400 但验证区覆盖独立自然日数 < 10 天 -> 不采纳
        let narrowDaysLogs = generateControlledLogs(
            seed: 22,
            totalLogs: 600,
            stabilityScale: 0.25,
            spanDays: 6,
            collapseAllDaysInto: 6
        )
        let narrowReport = FSRS6Optimizer.fitPersonalParameters(logs: narrowDaysLogs)
        XCTAssertGreaterThanOrEqual(narrowReport.evaluatedTransitions, 400)
        XCTAssertLessThan(narrowReport.validationDistinctDays, 10)
        XCTAssertFalse(narrowReport.adoptedPersonalWeights, "验证区自然日 < 10 天时不得采纳个人参数")

        // 3c. 重拟合增长率门控（>= 20%）
        XCTAssertFalse(FSRS6Optimizer.shouldAttemptRefit(currentValidTransitions: 399, lastAttemptValidTransitions: 0))
        XCTAssertTrue(FSRS6Optimizer.shouldAttemptRefit(currentValidTransitions: 400, lastAttemptValidTransitions: 0))
        XCTAssertFalse(FSRS6Optimizer.shouldAttemptRefit(currentValidTransitions: 470, lastAttemptValidTransitions: 400))
        XCTAssertTrue(FSRS6Optimizer.shouldAttemptRefit(currentValidTransitions: 480, lastAttemptValidTransitions: 400))

        // 3d. 真实稳定性为默认预测 1/4 的合成数据（>= 3000 条）必须被采纳
        let quarterLogs = generateControlledLogs(seed: 99, totalLogs: 3000, stabilityScale: 0.25, spanDays: 90)
        let quarterReport = FSRS6Optimizer.fitPersonalParameters(logs: quarterLogs)
        print(String(
            format: "[M5-FIT-QUARTER] transitions=%d days=%d elapsed=%.1fms prior=%.5f fitted=%.5f upper95=%.5f adopted=%@",
            quarterReport.evaluatedTransitions,
            quarterReport.validationDistinctDays,
            quarterReport.elapsedMs,
            quarterReport.priorFSRS6LogLoss,
            quarterReport.fittedLogLoss,
            quarterReport.bootstrapCIUpperBound ?? 0.0,
            quarterReport.adoptedPersonalWeights ? "true" : "false"
        ))
        XCTAssertTrue(quarterReport.adoptedPersonalWeights, "真实稳定性为默认 1/4 的 3000 条数据必须通过门控并采纳")
        XCTAssertLessThan(quarterReport.fittedLogLoss, quarterReport.priorFSRS6LogLoss)

        // 3e. 隐式传导样本剔除边界：stabilityAfter > stabilityBefore 剔除；纯 .siblingBurying 不误剔除
        var testLogs = generateControlledLogs(seed: 77, totalLogs: 550, stabilityScale: 1.0, spanDays: 45)
        let cardA = UUID()
        let cardB = UUID()
        let t0 = Date(timeIntervalSince1970: 1_755_000_000)
        let t1 = t0.addingTimeInterval(4 * 86400.0)
        let logA0 = ReviewTrainingLogRecord(
            cardID: cardA, cardRevision: 1, reviewedAt: t0,
            recalledSuccessfully: true, hintLevelUsed: .none, userRating: .good,
            hadHandwrittenAttempt: false, actualElapsedDays: 0, scheduledNextDays: 2,
            evaluatedDimension: .activeRecall, materialKind: .vocabulary
        )
        let logA1 = ReviewTrainingLogRecord(
            cardID: cardA, cardRevision: 1, reviewedAt: t1,
            recalledSuccessfully: true, hintLevelUsed: .none, userRating: .good,
            hadHandwrittenAttempt: false, actualElapsedDays: 4, scheduledNextDays: 8,
            evaluatedDimension: .activeRecall, materialKind: .vocabulary
        )
        let logB0 = ReviewTrainingLogRecord(
            cardID: cardB, cardRevision: 1, reviewedAt: t0,
            recalledSuccessfully: true, hintLevelUsed: .none, userRating: .good,
            hadHandwrittenAttempt: false, actualElapsedDays: 0, scheduledNextDays: 2,
            evaluatedDimension: .activeRecall, materialKind: .visualOcclusion
        )
        let logB1 = ReviewTrainingLogRecord(
            cardID: cardB, cardRevision: 1, reviewedAt: t1,
            recalledSuccessfully: true, hintLevelUsed: .none, userRating: .good,
            hadHandwrittenAttempt: false, actualElapsedDays: 4, scheduledNextDays: 8,
            evaluatedDimension: .activeRecall, materialKind: .visualOcclusion
        )
        testLogs.append(contentsOf: [logA0, logA1, logB0, logB1])

        let ledger = [
            ImplicitReviewLedgerEntry(
                timestamp: t0.addingTimeInterval(2 * 86400.0),
                channel: .phraseToWord,
                targetCardID: cardA,
                targetTitle: "wordA",
                discountFactor: 0.32,
                stabilityBefore: 2.3,
                stabilityAfter: 3.1
            ),
            ImplicitReviewLedgerEntry(
                timestamp: t0.addingTimeInterval(2 * 86400.0),
                channel: .siblingBurying,
                targetCardID: cardB,
                targetTitle: "occlusionB",
                discountFactor: 0.0,
                stabilityBefore: 2.3,
                stabilityAfter: 2.3
            )
        ]

        let impReport = FSRS6Optimizer.fitPersonalParameters(logs: testLogs, implicitLedger: ledger)
        XCTAssertEqual(impReport.excludedImplicitTransitions, 1)
        XCTAssertFalse(
            impReport.evaluatedTransitionLogIDs.contains(logA1.id),
            "区间内存在 stabilityAfter > stabilityBefore 隐式传导的转移不得进入训练或验证集"
        )
        XCTAssertTrue(
            impReport.evaluatedTransitionLogIDs.contains(logB1.id),
            "仅推迟展示的 .siblingBurying 不得触发误剔除"
        )

        // 3f. 无个性化信号（w^0 生成）100 个固定种子采纳率 <= 5%
        let seedCount = 100
        var falseAdoptions = 0
        for s in 0..<seedCount {
            let nullLogs = generateControlledLogs(
                seed: 50_000 + UInt64(s),
                totalLogs: 550,
                stabilityScale: 1.0,
                spanDays: 45
            )
            let rep = FSRS6Optimizer.fitPersonalParameters(logs: nullLogs)
            if rep.adoptedPersonalWeights {
                falseAdoptions += 1
            }
        }
        let fpRate = Double(falseAdoptions) / Double(seedCount)
        print(String(format: "[M5-FIT-NULL] seeds=%d falseAdoptions=%d (%.1f%%)", seedCount, falseAdoptions, fpRate * 100.0))
        XCTAssertLessThanOrEqual(fpRate, 0.05, "无个性化信号场景下 100 种子采纳率必须 <= 5%，实际为 \(falseAdoptions)/\(seedCount)")
    }

    // MARK: - Test 4: SSP-MMC 收敛性、终止边界、单调性及 <= 0.95x 最优固定留存率对照

    func test04SSPMMCConvergenceMonotonicityAndBeatsBestFixedRetention() throws {
        let table = SSPMMCController.solvePolicyTable(
            parameters: .default,
            targetStabilityDays: 180.0,
            bypassCache: true
        )

        print(String(
            format: "[M5-SSPMMC] allConverged=%@ elapsed=%.2fms vocabIters=%d conceptIters=%d derivIters=%d",
            table.allConverged ? "true" : "false",
            table.solveElapsedMs,
            table.surfaces[.vocabularyTerm]?.iterations ?? -1,
            table.surfaces[.conceptDefinition]?.iterations ?? -1,
            table.surfaces[.derivationOcclusion]?.iterations ?? -1
        ))

        XCTAssertTrue(table.allConverged, "默认参数下三材料组 SSP-MMC 必须全部收敛")

        // 终止边界：所有 S >= 180 处 V(D, S) == 0
        for group in MemoryMaterialGroup.allCases {
            for d in [1.0, 3.5, 6.0, 10.0] {
                XCTAssertEqual(table.expectedRemainingSeconds(group: group, difficulty: d, stability: 180.0), 0.0, accuracy: 1e-9)
                XCTAssertEqual(table.expectedRemainingSeconds(group: group, difficulty: d, stability: 300.0), 0.0, accuracy: 1e-9)
            }

            // 固定 D 时 V 随 S 单调非增
            let surface = try XCTUnwrap(table.surfaces[group])
            let nd = table.difficultyGridSize
            let ns = table.stabilityGridSize
            for i in 0..<nd {
                for j in 0..<(ns - 1) {
                    let vCur = surface.valueGrid[i * ns + j]
                    let vNext = surface.valueGrid[i * ns + j + 1]
                    XCTAssertGreaterThanOrEqual(
                        vCur + 1e-6,
                        vNext,
                        "材料组 \(group.rawValue) 在 D 格点 \(i) 处 V(D, S) 必须随 S 单调非增"
                    )
                }
            }
        }

        // 与固定目标留存率 0.70...0.96（步长 0.01）扫描取最优对照（同一转移分布、同一词汇冷启动成本、同一固定种子）
        let simSeed: UInt64 = 0x4D35_4245_4E43_4801
        let simCards = 3000
        let sspMeanCost = SSPMMCController.simulateMeanCostToGraduation(
            policyTable: table,
            fixedRetention: nil,
            group: .vocabularyTerm,
            parameters: .default,
            targetStabilityDays: 180.0,
            cardCount: simCards,
            seed: simSeed
        )

        var bestFixedR = 0.90
        var bestFixedCost = Double.infinity
        for step in 70...96 {
            let r = Double(step) / 100.0
            let fixedCost = SSPMMCController.simulateMeanCostToGraduation(
                policyTable: nil,
                fixedRetention: r,
                group: .vocabularyTerm,
                parameters: .default,
                targetStabilityDays: 180.0,
                cardCount: simCards,
                seed: simSeed
            )
            if fixedCost < bestFixedCost {
                bestFixedCost = fixedCost
                bestFixedR = r
            }
        }

        let ratio = sspMeanCost / bestFixedCost
        print(String(
            format: "[M5-SSPMMC-COMPARE] SSP=%.2fs bestFixed(R=%.2f)=%.2fs ratio=%.4f",
            sspMeanCost, bestFixedR, bestFixedCost, ratio
        ))
        XCTAssertLessThanOrEqual(
            ratio,
            0.95,
            String(format: "SSP-MMC 平均每卡总耗时 (%.2fs) 必须 <= 最优固定值 (%.2fs @ R=%.2f) 的 0.95 倍，当前比例 %.4f", sspMeanCost, bestFixedCost, bestFixedR, ratio)
        )
    }

    // MARK: - Test 5: 负荷均衡 Fuzz（60 张同日建卡 14 天后峰值 <= 无 Fuzz 时的 65%）

    func test05LoadBalancedFuzzSpreads60CardsAndCapsDailyPeakBelow65Percent() {
        let now = Date(timeIntervalSince1970: 1_760_000_000)
        // 构造 60 张同参数复习卡，使基础间隔落在 >= 14 天
        let baseState = FSRSCardState(
            stability: 12.0,
            difficulty: 5.0,
            elapsedDays: 10,
            scheduledDays: 12,
            reps: 3,
            lapses: 0,
            phase: .review,
            dueAt: now,
            lastReviewedAt: now.addingTimeInterval(-10 * 86400.0)
        )

        var noFuzzCounts: [Int: Int] = [:]
        for _ in 0..<60 {
            let outcome = FSRSScheduler.schedule(
                state: baseState,
                rating: .good,
                now: now,
                parameters: .default,
                materialKind: .vocabulary,
                policyTable: nil,
                dailyDueCounts: nil
            )
            let days = Int(outcome.scheduledIntervalDays.rounded())
            noFuzzCounts[days, default: 0] += 1
        }
        let peakNoFuzz = noFuzzCounts.values.max() ?? 0
        XCTAssertEqual(peakNoFuzz, 60)
        XCTAssertGreaterThanOrEqual(noFuzzCounts.keys.first ?? 0, 14)

        var fuzzCounts: [Int: Int] = [:]
        for _ in 0..<60 {
            let outcome = FSRSScheduler.schedule(
                state: baseState,
                rating: .good,
                now: now,
                parameters: .default,
                materialKind: .vocabulary,
                policyTable: nil,
                dailyDueCounts: fuzzCounts
            )
            let days = Int(outcome.scheduledIntervalDays.rounded())
            fuzzCounts[days, default: 0] += 1
        }

        let peakWithFuzz = fuzzCounts.values.max() ?? 60
        XCTAssertGreaterThanOrEqual(fuzzCounts.keys.count, 3, "60 张同参数卡经负荷均衡 Fuzz 后应分散到多个相邻日期")
        XCTAssertLessThanOrEqual(
            Double(peakWithFuzz),
            Double(peakNoFuzz) * 0.65,
            "负荷均衡后单日峰值 (\(peakWithFuzz)) 不得超过无 Fuzz (\(peakNoFuzz)) 的 65%"
        )

        // < 4 天基础间隔不做 Fuzz
        XCTAssertEqual(FSRSScheduler.loadBalancedIntervalDays(baseDays: 3, dailyDueCounts: [3: 99, 2: 0, 4: 0]), 3)
    }

    // MARK: - Test 6: 工作记忆槽位控流（2 张推导卡 + 1 张词卡 = 5.0 槽暂停发新卡）

    func test06WorkingMemorySlotCapPausesNewCards() {
        let now = Date(timeIntervalSince1970: 1_760_000_000)

        // 验证全部 8 种材料枚举与 nil 的槽位映射完整无遗漏
        XCTAssertEqual(WorkingMemoryLoadController.slotWeight(for: .vocabulary), 1.0)
        XCTAssertEqual(WorkingMemoryLoadController.slotWeight(for: .term), 1.0)
        XCTAssertEqual(WorkingMemoryLoadController.slotWeight(for: .definition), 1.5)
        XCTAssertEqual(WorkingMemoryLoadController.slotWeight(for: .concept), 1.5)
        XCTAssertEqual(WorkingMemoryLoadController.slotWeight(for: .custom), 1.5)
        XCTAssertEqual(WorkingMemoryLoadController.slotWeight(for: nil), 1.5)
        XCTAssertEqual(WorkingMemoryLoadController.slotWeight(for: .formulaDerivation), 2.0)
        XCTAssertEqual(WorkingMemoryLoadController.slotWeight(for: .theorem), 2.0)
        XCTAssertEqual(WorkingMemoryLoadController.slotWeight(for: .visualOcclusion), 2.0)

        let learningState = FSRSCardState(stability: 0.3, difficulty: 6.5, reps: 1, lapses: 1, phase: .learning, dueAt: now.addingTimeInterval(-60))
        let newState = FSRSCardState(phase: .new, dueAt: now)

        let items: [WorkingMemoryLoadController.QueueItem] = [
            WorkingMemoryLoadController.QueueItem(id: UUID(), title: "Stokes Derivation", materialKind: .formulaDerivation, fsrsState: learningState),
            WorkingMemoryLoadController.QueueItem(id: UUID(), title: "Cauchy Theorem", materialKind: .theorem, fsrsState: learningState),
            WorkingMemoryLoadController.QueueItem(id: UUID(), title: "gradient", materialKind: .vocabulary, fsrsState: learningState),
            WorkingMemoryLoadController.QueueItem(id: UUID(), title: "new_word_1", materialKind: .vocabulary, fsrsState: newState),
            WorkingMemoryLoadController.QueueItem(id: UUID(), title: "new_word_2", materialKind: .vocabulary, fsrsState: newState)
        ]

        let activeSlots = WorkingMemoryLoadController.activeLearningSlots(in: items)
        XCTAssertEqual(activeSlots, 5.0, accuracy: 1e-6)
        XCTAssertTrue(WorkingMemoryLoadController.shouldPauseNewCards(activeSlots: activeSlots))

        let queue = WorkingMemoryLoadController.orderSessionQueue(
            allItems: items,
            parameters: .default,
            now: now
        )
        XCTAssertEqual(queue.count, 3)
        XCTAssertFalse(queue.contains { $0.fsrsState.phase == .new }, "活跃学习槽位达到 5.0 >= 4.5 上限时必须停止注入新卡")
    }

    // MARK: - Test 7: 前摄干扰打散（affect 与 effect 出题索引间距 >= 3）

    func test07ProactiveInterferenceSpacingSeparatesAffectAndEffect() throws {
        let now = Date(timeIntervalSince1970: 1_760_000_000)
        XCTAssertEqual(WorkingMemoryLoadController.damerauLevenshteinDistance("affect", "effect"), 1)
        XCTAssertTrue(WorkingMemoryLoadController.hasProactiveInterference(between: "affect", and: "effect"))
        XCTAssertTrue(WorkingMemoryLoadController.hasProactiveInterference(between: "precipitate", and: "precipitation"))

        let words = ["affect", "effect", "quantum", "entropy", "matrix", "horizon", "theorem"]
        let items: [WorkingMemoryLoadController.QueueItem] = words.enumerated().map { idx, word in
            WorkingMemoryLoadController.QueueItem(
                id: UUID(),
                title: word,
                materialKind: .vocabulary,
                fsrsState: FSRSCardState(
                    stability: 5.0,
                    difficulty: 5.0,
                    reps: 2,
                    phase: .review,
                    dueAt: now.addingTimeInterval(-Double(words.count - idx) * 60.0),
                    lastReviewedAt: now.addingTimeInterval(-5 * 86400.0)
                )
            )
        }

        let ordered = WorkingMemoryLoadController.orderSessionQueue(
            allItems: items,
            parameters: .default,
            now: now
        )
        let idxAffect = try XCTUnwrap(ordered.firstIndex { $0.title == "affect" })
        let idxEffect = try XCTUnwrap(ordered.firstIndex { $0.title == "effect" })
        XCTAssertGreaterThanOrEqual(
            abs(idxAffect - idxEffect),
            3,
            "前摄干扰打散失败：affect (\(idxAffect)) 与 effect (\(idxEffect)) 索引间距必须 >= 3"
        )
    }

    // MARK: - Test 8: 疲劳熔断与冷却（9 组无疲劳 5000 场 FP <= 5%、疲劳检出 >= 90%、暂缓策略与重置冷却）

    func test08FatigueGuardNullFalsePositives5000SessionsDetectionAndCooldownReset() {
        let sessionsPerCombo = 5000
        let cardsPerSession = 50
        let baseDate = Date(timeIntervalSince1970: 1_765_000_000)

        // 8a. 无疲劳 9 组 (p, sigma) 各 5000 场 × 50 张，误报率均 <= 5%
        var seedCounter: UInt64 = 0x4D35_4641_5400
        for p in [0.05, 0.10, 0.20] {
            for sigma in [0.4, 0.6, 0.8] {
                seedCounter += 1
                var rng = SplitMix64(seed: seedCounter)
                let baselines: [MemoryMaterialGroup: WorkingMemoryLoadController.GroupRTBaseline] = [
                    .vocabularyTerm: WorkingMemoryLoadController.GroupRTBaseline(
                        group: .vocabularyTerm,
                        sampleCount: 120,
                        medianMs: 4000.0,
                        robustSigmaLogRT: sigma
                    )
                ]

                var falsePositives = 0
                let cardID = UUID()
                for _ in 0..<sessionsPerCombo {
                    var tracker = WorkingMemoryLoadController.SessionFatigueTracker()
                    var triggered = false
                    for step in 0..<cardsPerSession {
                        let recalled = rng.nextUnit() >= p
                        let rtMs = Int((4000.0 * exp(sigma * rng.nextNormal())).rounded())
                        let state = tracker.recordExplicitReview(
                            cardID: cardID,
                            title: "",
                            materialGroup: .vocabularyTerm,
                            recalledSuccessfully: recalled,
                            predictedRetrievability: 1.0 - p,
                            recallLatencyMs: max(200, min(500_000, rtMs)),
                            baselines: baselines,
                            now: baseDate.addingTimeInterval(Double(step) * 8.0)
                        )
                        if state.isElevated {
                            triggered = true
                            break
                        }
                    }
                    if triggered { falsePositives += 1 }
                }

                let fpRate = Double(falsePositives) / Double(sessionsPerCombo)
                print(String(format: "[M5-FATIGUE-NULL] p=%.2f sigma=%.1f FP=%.2f%%", p, sigma, fpRate * 100.0))
                XCTAssertLessThanOrEqual(
                    fpRate,
                    0.05,
                    String(format: "无疲劳组合 (p=%.2f, sigma=%.1f) 误报率 %.2f%% 超过 5%% 红线", p, sigma, fpRate * 100.0)
                )
            }
        }

        // 8b. 疲劳场景：p=0.10, sigma=0.6，第 26 张起失误率升至 0.45 且 RT 翻倍 -> 检出率 >= 90%
        var detRNG = SplitMix64(seed: 0x4D35_4445_5445)
        let detBaselines: [MemoryMaterialGroup: WorkingMemoryLoadController.GroupRTBaseline] = [
            .vocabularyTerm: WorkingMemoryLoadController.GroupRTBaseline(
                group: .vocabularyTerm,
                sampleCount: 120,
                medianMs: 4000.0,
                robustSigmaLogRT: 0.6
            )
        ]
        var detectedCount = 0
        let detCardID = UUID()
        for _ in 0..<sessionsPerCombo {
            var tracker = WorkingMemoryLoadController.SessionFatigueTracker()
            var detected = false
            for step in 0..<cardsPerSession {
                let isFatiguedPhase = step >= 25
                let curFailProb = isFatiguedPhase ? 0.45 : 0.10
                let rtShift = isFatiguedPhase ? log(2.0) : 0.0
                let recalled = detRNG.nextUnit() >= curFailProb
                let rtMs = Int((4000.0 * exp(rtShift + 0.6 * detRNG.nextNormal())).rounded())
                let state = tracker.recordExplicitReview(
                    cardID: detCardID,
                    title: "",
                    materialGroup: .vocabularyTerm,
                    recalledSuccessfully: recalled,
                    predictedRetrievability: 0.90,
                    recallLatencyMs: max(200, min(500_000, rtMs)),
                    baselines: detBaselines,
                    now: baseDate.addingTimeInterval(Double(step) * 8.0)
                )
                if state.isElevated {
                    detected = true
                    break
                }
            }
            if detected { detectedCount += 1 }
        }
        let detectionRate = Double(detectedCount) / Double(sessionsPerCombo)
        print(String(format: "[M5-FATIGUE-DETECT] detection=%.2f%%", detectionRate * 100.0))
        XCTAssertGreaterThanOrEqual(detectionRate, 0.90, "疲劳场景检出率必须 >= 90%")

        // 8c. 触发后队列暂缓新卡与 S >= 30 天老卡；休息 >= 10 分钟或手动继续 10 卡冷却恢复正常
        var tracker = WorkingMemoryLoadController.SessionFatigueTracker()
        for step in 0..<14 {
            // 后 10 张高预测 R=0.92 下连错 6 次触发疲劳熔断
            let recalled = step < 6
            _ = tracker.recordExplicitReview(
                cardID: UUID(),
                title: "w\(step)",
                materialGroup: .vocabularyTerm,
                recalledSuccessfully: recalled,
                predictedRetrievability: 0.92,
                recallLatencyMs: 3500,
                baselines: [:],
                now: baseDate.addingTimeInterval(Double(step) * 6.0)
            )
        }
        XCTAssertTrue(tracker.state.isElevated)

        let youngReview = WorkingMemoryLoadController.QueueItem(
            id: UUID(), title: "young", materialKind: .vocabulary,
            fsrsState: FSRSCardState(stability: 8.0, difficulty: 5.0, reps: 2, phase: .review, dueAt: baseDate)
        )
        let matureReview = WorkingMemoryLoadController.QueueItem(
            id: UUID(), title: "mature", materialKind: .vocabulary,
            fsrsState: FSRSCardState(stability: 45.0, difficulty: 5.0, reps: 6, phase: .review, dueAt: baseDate)
        )
        let newCard = WorkingMemoryLoadController.QueueItem(
            id: UUID(), title: "brand_new", materialKind: .vocabulary,
            fsrsState: FSRSCardState(phase: .new, dueAt: baseDate)
        )

        let fatiguedQueue = WorkingMemoryLoadController.orderSessionQueue(
            allItems: [youngReview, matureReview, newCard],
            parameters: .default,
            fatigueState: tracker.state,
            now: baseDate.addingTimeInterval(100)
        )
        XCTAssertEqual(fatiguedQueue.map(\.title), ["young"], "疲劳熔断态下必须暂缓新卡与 S >= 30 天老卡")

        // 手动点击“继续正常复习”获得 10 卡冷却
        var manualTracker = tracker
        manualTracker.acknowledgeFatigueAndContinue()
        XCTAssertFalse(manualTracker.state.isElevated)
        XCTAssertEqual(manualTracker.state.cooldownRemainingCards, 10)
        for i in 0..<10 {
            let st = manualTracker.recordExplicitReview(
                cardID: UUID(), title: "cool\(i)", materialGroup: .vocabularyTerm,
                recalledSuccessfully: false, predictedRetrievability: 0.95,
                recallLatencyMs: 9000, baselines: [:],
                now: baseDate.addingTimeInterval(120 + Double(i) * 5.0)
            )
            XCTAssertFalse(st.isElevated, "10 张卡冷却期内不得重复触发疲劳熔断")
        }

        // 间隔 >= 10 分钟休息自动重置
        let rested = tracker.checkRestResetIfNeeded(now: baseDate.addingTimeInterval(14 * 6.0 + 605.0))
        XCTAssertTrue(rested)
        XCTAssertFalse(tracker.state.isElevated)
    }

    // MARK: - Test 9: 水蛭卡判据（高成本触发 + 过半已毕业不误伤普通 lapses >= 3 卡）

    func test09LeechDetectionTriggersOnHighCostCardAndResistsMajorityGraduatedCohort() {
        let table = SSPMMCController.solvePolicyTable(parameters: .default, targetStabilityDays: 180.0)
        XCTAssertTrue(table.allConverged)

        // 构造 24 张未毕业常规显式卡（S = 25~50, D = 4.2）+ 60 张已毕业卡（S = 240 >= 180，占比超 70%）
        var cohort: [(difficulty: Double, stability: Double, reps: Int)] = []
        for i in 0..<24 {
            cohort.append((difficulty: 4.2, stability: 25.0 + Double(i), reps: 4))
        }
        for _ in 0..<60 {
            cohort.append((difficulty: 4.0, stability: 240.0, reps: 9))
        }

        // 高难度反复遗忘低稳定性卡 -> 必须触发水蛭卡
        let extremeLeech = table.evaluateLeech(
            cardID: UUID(),
            difficulty: 9.8,
            stability: 0.2,
            lapses: 5,
            group: .vocabularyTerm,
            cohortStates: cohort
        )
        XCTAssertTrue(extremeLeech.isHighCostLeech, "高难度反复遗忘高成本卡应触发水蛭卡判定")
        XCTAssertGreaterThan(extremeLeech.groupMedianRemainingSeconds, 0.0)

        // 普通中等状态（即使 lapses == 3 且过半卡片已毕业）不得因中位数坍缩到 0 而被误判为水蛭
        let moderateCard = table.evaluateLeech(
            cardID: UUID(),
            difficulty: 4.5,
            stability: 35.0,
            lapses: 3,
            group: .vocabularyTerm,
            cohortStates: cohort
        )
        XCTAssertFalse(moderateCard.isHighCostLeech, "过半卡片已毕业时，不得把普通 lapses >= 3 的卡全部误判为水蛭")

        // 未毕业显式样本不足 20 张时不判定
        let tinyCohort = Array(cohort.prefix(15))
        let underSampled = table.evaluateLeech(
            cardID: UUID(),
            difficulty: 9.8,
            stability: 0.2,
            lapses: 6,
            group: .vocabularyTerm,
            cohortStates: tinyCohort
        )
        XCTAssertFalse(underSampled.isHighCostLeech, "同组未毕业显式卡不足 20 张时不得判定水蛭卡")
    }

    // MARK: - Test 10: FIRe 边界（仅用户手建有向边 + 英文短语多词打包优先出题并落盘）

    func test10FIReBoundariesUserAuthoredDirectedEdgesAndPhrasePackingPersisted() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = UserDatabaseStore(databaseURL: dir.appendingPathComponent("m5_fire.sqlite"))
        let session = MemorySession(shouldPersistDefaults: false)
        session.autoPersonalFitEnabled = false
        session.memoryManager.autoPersonalFitEnabled = false
        await session.bootstrapPersistentRecords(from: store)

        let manager = session.memoryManager
        let t0 = Date(timeIntervalSince1970: 1_760_000_000)
        let t1 = t0.addingTimeInterval(5 * 86400.0)

        let highNode = UUID()
        let lowUserDirectedNode = UUID()
        let lowUndirectedNode = UUID()
        let lowNonUserNode = UUID()

        let cardHigh = manager.createCard(title: "Stokes Theorem", promptText: "Stokes", answerText: "∫dω=∫ω", materialKind: .theorem, linkedNodeID: highNode)
        let cardUserDirected = manager.createCard(title: "Green Theorem", promptText: "Green", answerText: "2D Stokes", materialKind: .theorem, linkedNodeID: lowUserDirectedNode)
        let cardUndirected = manager.createCard(title: "Divergence Note", promptText: "Div", answerText: "Flux", materialKind: .concept, linkedNodeID: lowUndirectedNode)
        let cardNonUser = manager.createCard(title: "Auto Edge Target", promptText: "Auto", answerText: "Ignored", materialKind: .concept, linkedNodeID: lowNonUserNode)

        for cid in [cardUserDirected.id, cardUndirected.id, cardNonUser.id] {
            _ = manager.recordReview(cardID: cid, rating: .good, hintLevelUsed: .none, hadHandwrittenAttempt: false, now: t0)
        }

        let sDirBefore = try XCTUnwrap(manager.cards.first(where: { $0.id == cardUserDirected.id })?.fsrsState.stability)
        let sUndirBefore = try XCTUnwrap(manager.cards.first(where: { $0.id == cardUndirected.id })?.fsrsState.stability)
        let sNonUserBefore = try XCTUnwrap(manager.cards.first(where: { $0.id == cardNonUser.id })?.fsrsState.stability)

        let relations = [
            KnowledgeRelationRecord(fromNodeID: highNode, toNodeID: lowUserDirectedNode, predicateLabel: "特例", isDirected: true, authoredByUser: true),
            KnowledgeRelationRecord(fromNodeID: highNode, toNodeID: lowUndirectedNode, predicateLabel: "关联", isDirected: false, authoredByUser: true),
            KnowledgeRelationRecord(fromNodeID: highNode, toNodeID: lowNonUserNode, predicateLabel: "自动猜测", isDirected: true, authoredByUser: false)
        ]

        _ = manager.recordReview(
            cardID: cardHigh.id,
            rating: .good,
            hintLevelUsed: .none,
            hadHandwrittenAttempt: false,
            knowledgeRelations: relations,
            now: t1
        )

        let sDirAfter = try XCTUnwrap(manager.cards.first(where: { $0.id == cardUserDirected.id })?.fsrsState.stability)
        let sUndirAfter = try XCTUnwrap(manager.cards.first(where: { $0.id == cardUndirected.id })?.fsrsState.stability)
        let sNonUserAfter = try XCTUnwrap(manager.cards.first(where: { $0.id == cardNonUser.id })?.fsrsState.stability)

        XCTAssertGreaterThan(sDirAfter, sDirBefore, "用户手建有向边必须触发保守 FIRe 传导")
        XCTAssertEqual(sUndirAfter, sUndirBefore, accuracy: 1e-9, "无向边不得触发 FIRe 传导")
        XCTAssertEqual(sNonUserAfter, sNonUserBefore, accuracy: 1e-9, "非用户手建边不得触发 FIRe 传导")
        XCTAssertTrue(manager.implicitLedger.contains {
            $0.channel == .knowledgeGraphDependency
                && $0.targetCardID == cardUserDirected.id
                && $0.discountFactor >= 0.20
                && $0.discountFactor <= 0.32
        })

        // 短语优先打包出题 + 词组→单词隐式传导落盘
        let w1 = SavedDictionaryEntry(wordOrPhrase: "factor", translation: "因素", contextSentence: "", sourceLanguage: "en", targetLanguage: "zh-Hans", documentFingerprint: "d", pageIndex: 0, savedAt: t0)
        let w2 = SavedDictionaryEntry(wordOrPhrase: "account", translation: "考量", contextSentence: "", sourceLanguage: "en", targetLanguage: "zh-Hans", documentFingerprint: "d", pageIndex: 0, savedAt: t0.addingTimeInterval(1))
        let phrase = SavedDictionaryEntry(wordOrPhrase: "factor into account", translation: "将因素纳入考量", contextSentence: "", sourceLanguage: "en", targetLanguage: "zh-Hans", documentFingerprint: "d", pageIndex: 0, savedAt: t0.addingTimeInterval(2))
        let entries = [w1, w2, phrase]

        // 先让三张都进入已到期 .review 态（短语到期稍晚于单词，检验打包提权将其置顶）
        _ = session.reviewVocabularyEntry(w1.id, rating: .good, allSavedEntries: entries, now: t0)
        _ = session.reviewVocabularyEntry(w2.id, rating: .good, allSavedEntries: entries, now: t0)
        _ = session.reviewVocabularyEntry(phrase.id, rating: .good, allSavedEntries: entries, now: t0.addingTimeInterval(3600))

        let dueDay = t0.addingTimeInterval(10 * 86400.0)
        let prioritized = session.dueVocabularyEntries(from: entries, now: dueDay)
        XCTAssertEqual(prioritized.first?.id, phrase.id, "覆盖 >= 2 个到期单词的已存短语必须自动提升至队列首位")

        _ = session.reviewVocabularyEntry(phrase.id, rating: .good, allSavedEntries: entries, now: dueDay)
        await session.flushPendingPersistence()

        let persistedImplicit = await store.loadImplicitReviewLedger()
        XCTAssertTrue(persistedImplicit.contains { $0.channel == .knowledgeGraphDependency && $0.targetCardID == cardUserDirected.id })
        XCTAssertTrue(persistedImplicit.contains { $0.channel == .phraseToWord && $0.targetCardID == w1.id })
        XCTAssertTrue(persistedImplicit.contains { $0.channel == .phraseToWord && $0.targetCardID == w2.id })

        await store.close()
    }

    // MARK: - Test 11: 积压防雪崩三档排序（A 档先出，每 5 张固定含 1 张 C 档）

    func test11BacklogRescueOrderingTierAFirstAndOneTierCEvery5Cards() {
        let now = Date(timeIntervalSince1970: 1_765_000_000)
        let params = FSRSParameters.default

        func makeCard(label: String, targetR: Double) -> WorkingMemoryLoadController.QueueItem {
            let s = 10.0
            let decay = params.curveDecay
            let factor = params.curveFactor
            let elapsed = (s / factor) * (pow(targetR, 1.0 / decay) - 1.0)
            let state = FSRSCardState(
                stability: s,
                difficulty: 5.0,
                elapsedDays: Int(elapsed),
                scheduledDays: 10,
                reps: 3,
                lapses: 0,
                phase: .review,
                dueAt: now.addingTimeInterval(-3600),
                lastReviewedAt: now.addingTimeInterval(-elapsed * 86400.0)
            )
            return WorkingMemoryLoadController.QueueItem(
                id: UUID(),
                title: label,
                materialKind: .concept,
                fsrsState: state
            )
        }

        // 共 54 张积压卡（> 40 门槛）：18 张 A 档 [0.55, 0.85]、18 张 B 档 (>0.85)、18 张 C 档 (<0.55)
        var items: [WorkingMemoryLoadController.QueueItem] = []
        for i in 0..<18 {
            items.append(makeCard(label: "A_\(i)", targetR: 0.58 + Double(i) * 0.014))
            items.append(makeCard(label: "B_\(i)", targetR: 0.87 + Double(i) * 0.005))
            items.append(makeCard(label: "C_\(i)", targetR: 0.20 + Double(i) * 0.018))
        }

        let ordered = WorkingMemoryLoadController.orderSessionQueue(
            allItems: items,
            parameters: params,
            now: now
        )
        XCTAssertEqual(ordered.count, 54)

        // 前 4 张必须全部来自 A 档（最先救危险可挽回卡）
        for idx in 0..<4 {
            XCTAssertTrue(ordered[idx].title.hasPrefix("A_"), "积压队列前 4 张应来自 A 档，第 \(idx) 张实际为 \(ordered[idx].title)")
        }
        // 在 C 档非空的前 9 个 5 卡窗口内，每 5 张中第 5 张（index 4, 9, 14, ...）均为 C 档卡
        for block in 0..<9 {
            let slot = block * 5 + 4
            XCTAssertTrue(
                ordered[slot].title.hasPrefix("C_"),
                "积压急救排序每 5 张必须插入 1 张 C 档卡，槽位 \(slot) 实际为 \(ordered[slot].title)"
            )
        }
        // A 档卡片整体排在 B 档卡片之前
        let lastA = ordered.lastIndex { $0.title.hasPrefix("A_") } ?? -1
        let firstB = ordered.firstIndex { $0.title.hasPrefix("B_") } ?? Int.max
        XCTAssertLessThan(lastA, firstB, "A 档必须全部先于 B 档出题")
    }

    // MARK: - Test 12: 耗时统计（90s 推导卡不丢弃）与前台活跃单调秒表暂停/恢复

    func test12Long90sDerivationLatencyPreservedAndForegroundStopwatchPausesInBackground() {
        let cardID = UUID()
        let now = Date(timeIntervalSince1970: 1_765_000_000)

        let derivation90s = ReviewTrainingLogRecord(
            cardID: cardID,
            cardRevision: 1,
            reviewedAt: now,
            recalledSuccessfully: true,
            hintLevelUsed: .none,
            userRating: .good,
            hadHandwrittenAttempt: true,
            actualElapsedDays: 3,
            scheduledNextDays: 7,
            evaluatedDimension: .independentDerivation,
            recallLatencyMs: 90_000,
            materialKind: .formulaDerivation
        )
        XCTAssertEqual(derivation90s.recallLatencyMs, 90_000, "90s 推导卡合法作答耗时绝不能被 ReviewTrainingLogRecord 丢弃")

        let extremeIdle = ReviewTrainingLogRecord(
            cardID: cardID,
            cardRevision: 1,
            reviewedAt: now,
            recalledSuccessfully: true,
            hintLevelUsed: .none,
            userRating: .good,
            hadHandwrittenAttempt: false,
            actualElapsedDays: 3,
            scheduledNextDays: 7,
            evaluatedDimension: .independentDerivation,
            recallLatencyMs: 720_000,
            materialKind: .formulaDerivation
        )
        XCTAssertNil(extremeIdle.recallLatencyMs, "> 600s 极端挂机耗时应自动剔除")

        // 验证推导组 95 分位截尾保留合法 90s 记录且截尾极端离群值
        var derivLogs: [ReviewTrainingLogRecord] = (0..<52).map { idx in
            let ms = idx < 49 ? 35_000 : (idx < 51 ? 90_000 : 500_000)
            return ReviewTrainingLogRecord(
                cardID: cardID,
                cardRevision: 1,
                reviewedAt: now.addingTimeInterval(Double(idx) * 120),
                recalledSuccessfully: true,
                hintLevelUsed: .none,
                userRating: .good,
                hadHandwrittenAttempt: true,
                actualElapsedDays: 2,
                scheduledNextDays: 5,
                evaluatedDimension: .independentDerivation,
                recallLatencyMs: ms,
                materialKind: .formulaDerivation
            )
        }
        derivLogs.append(derivation90s)
        let profiles = SSPMMCController.estimateCostProfiles(from: derivLogs)
        let derivProfile = profiles[.derivationOcclusion]
        XCTAssertEqual(derivProfile?.usesPersonalStatistics, true)
        XCTAssertGreaterThan(derivProfile?.recallSeconds ?? 0, 30.0)
        XCTAssertLessThan(derivProfile?.recallSeconds ?? 999, 65.0, "95 分位 Winsorization 应压制单条 500s 离群拖尾")
        XCTAssertGreaterThanOrEqual(derivProfile?.lapseSeconds ?? 0, (derivProfile?.recallSeconds ?? 0) * 2.2 - 1e-6)

        // 验证 ForegroundActiveStopwatch 在退后台期间严格停止计时，切回前台后精确接续累加
        let t0 = ContinuousClock.now
        var stopwatch = ForegroundActiveStopwatch(startsActive: true, now: t0)
        let t1 = t0.advanced(by: .milliseconds(2400))
        stopwatch.setSceneActive(false, now: t1)
        // 模拟退后台锁屏 45 秒
        let t2 = t1.advanced(by: .seconds(45))
        XCTAssertEqual(stopwatch.elapsedMilliseconds(now: t2), 2400, "退后台期间秒表绝不能继续累计耗时")
        stopwatch.setSceneActive(true, now: t2)
        let t3 = t2.advanced(by: .milliseconds(1600))
        XCTAssertEqual(stopwatch.elapsedMilliseconds(now: t3), 4000, "返回前台后应仅累计有效前台作答耗时（2400 + 1600 = 4000ms）")
    }
}
