import Foundation
import PDFKit
import UIKit
import XCTest
@testable import YuewenPrototype

/// M6（P0 缺陷清零 + P1 统一记忆舱闭环 + P2 前沿算法超越）全量回归测试套件（SWIFT_STRICT_CONCURRENCY: complete）。
@MainActor
final class M6MemoryFrontierUpgradesTests: XCTestCase {

    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("yuewen_m6_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    // MARK: - Test 1: P0 词组 FIRe 顺延 dueAt 真正移出当日队列 + P2 R < 0.93 隐式信用节流阀

    func test01VocabPhraseFIReAdvancesDueAtAndRespects093Throttle() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = UserDatabaseStore(databaseURL: dir.appendingPathComponent("m6_fire_due.sqlite"))
        let session = MemorySession(shouldPersistDefaults: false)
        session.autoPersonalFitEnabled = false
        session.memoryManager.autoPersonalFitEnabled = false
        await session.bootstrapPersistentRecords(from: store)

        let t0 = Date(timeIntervalSince1970: 1_760_000_000)
        let word = SavedDictionaryEntry(
            wordOrPhrase: "account",
            translation: "考量；账户",
            contextSentence: "Take cost into account.",
            sourceLanguage: "en",
            targetLanguage: "zh-Hans",
            documentFingerprint: "doc1",
            pageIndex: 0,
            savedAt: t0
        )
        let freshWord = SavedDictionaryEntry(
            wordOrPhrase: "factor",
            translation: "因素",
            contextSentence: "Factor it in.",
            sourceLanguage: "en",
            targetLanguage: "zh-Hans",
            documentFingerprint: "doc1",
            pageIndex: 0,
            savedAt: t0
        )
        let phrase = SavedDictionaryEntry(
            wordOrPhrase: "factor into account",
            translation: "将因素纳入考量",
            contextSentence: "Factor cost into account.",
            sourceLanguage: "en",
            targetLanguage: "zh-Hans",
            documentFingerprint: "doc1",
            pageIndex: 0,
            savedAt: t0
        )
        let entries = [word, freshWord, phrase]

        // 1) word 在 t0 复习过，到 tDue = t0 + 8 天时已到期且 R < 0.93
        _ = session.reviewVocabularyEntry(word.id, rating: .good, allSavedEntries: entries, now: t0)
        _ = session.reviewVocabularyEntry(phrase.id, rating: .good, allSavedEntries: entries, now: t0)
        let tDue = t0.addingTimeInterval(8 * 86400.0)
        // freshWord 仅在 1 小时前刚复习完（R > 0.97 >= 0.93），必须被节流阀拦下
        _ = session.reviewVocabularyEntry(freshWord.id, rating: .good, allSavedEntries: entries, now: tDue.addingTimeInterval(-3600))

        let dueBefore = session.dueVocabularyEntries(from: entries, now: tDue)
        XCTAssertTrue(dueBefore.contains { $0.id == word.id }, "复习短语前，已到期的单词应在今日队列中")
        let wordDueBefore = session.fsrsState(for: word.id).dueAt
        let freshSBefore = session.fsrsState(for: freshWord.id).stability

        // 2) 复习短语成功 -> 到期的 word 必须提升稳定性且顺延 dueAt 离开今日队列；刚复习的 freshWord 不得吃信用
        _ = session.reviewVocabularyEntry(phrase.id, rating: .good, allSavedEntries: entries, now: tDue)

        let wordAfter = session.fsrsState(for: word.id)
        let freshAfter = session.fsrsState(for: freshWord.id)
        XCTAssertGreaterThan(wordAfter.dueAt, wordDueBefore, "P0 修复：词组 FIRe 传导必须同步推迟组成单词的 dueAt")
        XCTAssertGreaterThan(wordAfter.dueAt, tDue, "被短语覆盖的到期单词 dueAt 必须顺延至今日之后")
        let dueAfter = session.dueVocabularyEntries(from: entries, now: tDue)
        XCTAssertFalse(dueAfter.contains { $0.id == word.id }, "短语复习成功后，被覆盖的组成单词不应再留在当日队列重复考一遍")
        XCTAssertEqual(freshAfter.stability, freshSBefore, accuracy: 1e-9, "P2 节流阀：刚复习完 R >= 0.93 的单词不得被短语刷爆稳定性")

        await session.flushPendingPersistence()
        await store.close()
    }

    // MARK: - Test 2: P0 帕累托三档与 SSP-MMC 语义统一（切换档位真实改变 R* 与间隔）

    func test02ParetoPresetsGenuinelyShiftSSPMMCOptimalRetentionAndIntervals() throws {
        let saverTable = SSPMMCController.solvePolicyTable(
            parameters: .default,
            targetStabilityDays: 180.0,
            paretoPreset: .timeSaverLongTerm,
            bypassCache: true
        )
        let balancedTable = SSPMMCController.solvePolicyTable(
            parameters: .default,
            targetStabilityDays: 180.0,
            paretoPreset: .balanced,
            bypassCache: true
        )
        let sprintTable = SSPMMCController.solvePolicyTable(
            parameters: .default,
            targetStabilityDays: 180.0,
            paretoPreset: .examSprintCore,
            bypassCache: true
        )

        XCTAssertTrue(saverTable.allConverged)
        XCTAssertTrue(balancedTable.allConverged)
        XCTAssertTrue(sprintTable.allConverged)

        func meanGridRetention(_ table: SSPMMCController.PolicyTable) throws -> Double {
            let surf = try XCTUnwrap(table.surfaces[.vocabularyTerm])
            let nd = table.difficultyGridSize
            let ns = table.stabilityGridSize
            var sum = 0.0
            for i in 0..<nd {
                for j in 0..<(ns - 1) {
                    sum += surf.policyRetentionGrid[i * ns + j]
                }
            }
            return sum / Double(nd * (ns - 1))
        }

        let rSaver = try meanGridRetention(saverTable)
        let rBalanced = try meanGridRetention(balancedTable)
        let rSprint = try meanGridRetention(sprintTable)
        XCTAssertLessThan(rSaver, rBalanced, "省时长期档的 SSP-MMC 平均最优 R* 必须低于均衡档")
        XCTAssertLessThan(rBalanced, rSprint, "均衡档的 SSP-MMC 平均最优 R* 必须低于冲刺核心档")

        // 校验同一张成熟卡片在三档下的真实排期间隔递减（省时间隔最长、冲刺间隔最密）
        let now = Date(timeIntervalSince1970: 1_765_000_000)
        let cardState = FSRSCardState(
            stability: 16.0,
            difficulty: 7.5,
            elapsedDays: 12,
            scheduledDays: 16,
            reps: 4,
            phase: .review,
            dueAt: now,
            lastReviewedAt: now.addingTimeInterval(-12 * 86400.0)
        )
        let saverDays = FSRSScheduler.schedule(
            state: cardState, rating: .good, now: now,
            parameters: FSRSParameters.default.withRequestRetention(RetentionParetoPreset.timeSaverLongTerm.targetRetention),
            materialKind: .vocabulary, policyTable: saverTable
        ).scheduledIntervalDays
        let balancedDays = FSRSScheduler.schedule(
            state: cardState, rating: .good, now: now,
            parameters: FSRSParameters.default.withRequestRetention(RetentionParetoPreset.balanced.targetRetention),
            materialKind: .vocabulary, policyTable: balancedTable
        ).scheduledIntervalDays
        let sprintDays = FSRSScheduler.schedule(
            state: cardState, rating: .good, now: now,
            parameters: FSRSParameters.default.withRequestRetention(RetentionParetoPreset.examSprintCore.targetRetention),
            materialKind: .vocabulary, policyTable: sprintTable
        ).scheduledIntervalDays
        XCTAssertGreaterThan(saverDays, balancedDays, "省时长期档间隔必须严格长于均衡档")
        XCTAssertGreaterThan(balancedDays, sprintDays, "均衡档间隔必须严格长于冲刺核心档")
    }

    // MARK: - Test 3: P0 FSRS6Optimizer 本地时区自然日切分 + 二键 ARTS 解耦（w15/w16 零自激偏移）

    func test03FSRS6OptimizerLocalTimezoneCalendarDayAndBinaryDecoupling() throws {
        // 3a. 东八区（Asia/Shanghai）早 07:55 与 08:05 跨 UTC 00:00，但本地自然日必须归为同一天
        var shanghaiCal = Calendar(identifier: .gregorian)
        shanghaiCal.timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Shanghai"))
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = TimeZone(secondsFromGMT: 0)!

        var comps1 = DateComponents(year: 2026, month: 5, day: 10, hour: 7, minute: 55)
        comps1.timeZone = shanghaiCal.timeZone
        var comps2 = DateComponents(year: 2026, month: 5, day: 10, hour: 8, minute: 5)
        comps2.timeZone = shanghaiCal.timeZone
        let d1 = try XCTUnwrap(shanghaiCal.date(from: comps1))
        let d2 = try XCTUnwrap(shanghaiCal.date(from: comps2))

        XCTAssertNotEqual(
            FSRS6Optimizer.localCalendarDayKey(for: d1, calendar: utcCal),
            FSRS6Optimizer.localCalendarDayKey(for: d2, calendar: utcCal),
            "UTC 时区下 07:55 与 08:05 确实跨日"
        )
        XCTAssertEqual(
            FSRS6Optimizer.localCalendarDayKey(for: d1, calendar: shanghaiCal),
            FSRS6Optimizer.localCalendarDayKey(for: d2, calendar: shanghaiCal),
            "东八区本地时区下 07:55 与 08:05 必须属于同一个自然日"
        )

        // 3b. 二键 ARTS 合成评级解耦：即使日志里全部记住都被标成 .easy 或 .hard，只要 isBinarySynthesizedRating == true，
        // 拟合器就不应让 w[15]/w[16] 产生偏移（梯度为 0 -> 严格锚定官方先验值）
        let baseDate = Date(timeIntervalSince1970: 1_750_000_000)
        var binaryLogs: [ReviewTrainingLogRecord] = []
        for c in 0..<140 {
            let cid = UUID()
            var cur = baseDate.addingTimeInterval(Double(c % 45) * 86400.0)
            for step in 0..<5 {
                let elapsed = step == 0 ? 0.0 : Double(step * 4 + 2)
                if step > 0 { cur = cur.addingTimeInterval(elapsed * 86400.0) }
                // 故意制造高遗忘率迫使模型采纳个人参数，同时把所有成功都标成合成 .easy/.hard
                let recalled = (step % 2 == 0)
                let synthRating: MemoryReviewRating = recalled ? ((c % 2 == 0) ? .easy : .hard) : .again
                binaryLogs.append(ReviewTrainingLogRecord(
                    cardID: cid,
                    cardRevision: 1,
                    reviewedAt: cur,
                    trainingMode: "binaryVocabRecall",
                    recalledSuccessfully: recalled,
                    hintLevelUsed: .none,
                    userRating: synthRating,
                    hadHandwrittenAttempt: false,
                    actualElapsedDays: elapsed,
                    scheduledNextDays: 4,
                    evaluatedDimension: .activeRecall,
                    recallLatencyMs: 2800,
                    isBinarySynthesizedRating: true,
                    isImplicitReview: false,
                    deckID: "vocab",
                    materialKind: .vocabulary
                ))
            }
        }

        let report = FSRS6Optimizer.fitPersonalParameters(logs: binaryLogs, calendar: shanghaiCal)
        let w = report.fittedParameters.weights
        let w0 = FSRSParameters.defaultFSRS6Weights
        XCTAssertEqual(w[15], w0[15], accuracy: 1e-6, "纯二键合成日志不得产生 w[15] 漂移")
        XCTAssertEqual(w[16], w0[16], accuracy: 1e-6, "纯二键合成日志不得产生 w[16] 漂移")
    }

    // MARK: - Test 4: P2 双时间尺度短时稳定性 S_short 消除硬编码 10 分钟

    func test04DualTimescaleShortTermStabilityAdaptsContinuously() throws {
        let t0 = Date(timeIntervalSince1970: 1_765_000_000)

        // 1) 全新卡片首次遗忘保持 10 分钟（兼容 R4 合同）
        let firstAgain = FSRSScheduler.schedule(state: FSRSCardState(), rating: .again, now: t0)
        XCTAssertEqual(firstAgain.nextState.shortTermStabilityMinutes ?? 0, 10.0, accuracy: 0.01)
        XCTAssertEqual(FSRSScheduler.formatIntervalText(outcome: firstAgain, now: t0), "10 分钟")

        // 2) 学习中连续再次遗忘：短时间隔平滑收缩（10m -> ~5-6m -> ~3m -> 2m），不再死锁 10 分钟
        let secondAgain = FSRSScheduler.schedule(
            state: firstAgain.nextState,
            rating: .again,
            now: t0.addingTimeInterval(600)
        )
        let s2 = try XCTUnwrap(secondAgain.nextState.shortTermStabilityMinutes)
        XCTAssertLessThan(s2, 9.0, "连续遗忘应收缩短时复现间隔以加速提取强化")
        XCTAssertGreaterThanOrEqual(s2, FSRSScheduler.minShortTermMinutes)

        // 3) 学习中选 .hard：沿 S_short 连续拉长（如 ~5.5m -> ~14-18m），仍处于同日学习态而非硬编码 10 分钟
        let hardStep = FSRSScheduler.schedule(
            state: secondAgain.nextState,
            rating: .hard,
            now: t0.addingTimeInterval(600 + s2 * 60.0)
        )
        let s3 = try XCTUnwrap(hardStep.nextState.shortTermStabilityMinutes)
        XCTAssertGreaterThan(s3, s2 * 1.6, "同日学习阶段选 .hard 应沿 S_short 连续增长")
        XCTAssertEqual(hardStep.nextState.phase, .learning)

        // 4) 成熟卡遗忘：简单大稳态卡的再学习间隔应明显长于极难卡
        let easyMature = FSRSCardState(
            stability: 30.0, difficulty: 2.5, reps: 6, lapses: 0, phase: .review,
            dueAt: t0, lastReviewedAt: t0.addingTimeInterval(-30 * 86400.0)
        )
        let hardMature = FSRSCardState(
            stability: 1.5, difficulty: 9.5, reps: 6, lapses: 3, phase: .review,
            dueAt: t0, lastReviewedAt: t0.addingTimeInterval(-2 * 86400.0)
        )
        let easyLapseMin = try XCTUnwrap(FSRSScheduler.schedule(state: easyMature, rating: .again, now: t0).nextState.shortTermStabilityMinutes)
        let hardLapseMin = try XCTUnwrap(FSRSScheduler.schedule(state: hardMature, rating: .again, now: t0).nextState.shortTermStabilityMinutes)
        XCTAssertGreaterThan(easyLapseMin, hardLapseMin + 4.0, "高难卡遗忘应更快回练，简单大稳态卡则给予更舒缓的再学习间隔")
    }

    // MARK: - Test 5: P2 ACT-R 检索时延耦合 SSP-MMC（个人 OLS 拟合 + 胜过常成本 SSP-MMC + 多档期望转移）

    func test05ACTRLatencyCoupledSSPMMCPersonalFitAndBeatsConstantCost() throws {
        let baseDate = Date(timeIntervalSince1970: 1_760_000_000)
        let cardID = UUID()

        // 构造 80 条带真实 ACT-R 时延关系与双时钟分离的日志（纯检索 2–9s，含手写完整耗时 ~2.5 + 11*((1-R)/R)^0.65）
        var logs: [ReviewTrainingLogRecord] = []
        for i in 0..<80 {
            let r = 0.62 + 0.34 * Double(i % 20) / 19.0
            let actrX = pow((1.0 - r) / r, SSPMMCController.defaultACTRExponent)
            let totalSec = 2.4 + 10.5 * actrX
            let rating: MemoryReviewRating = (i % 10 == 0) ? .hard : ((i % 10 == 9) ? .easy : .good)
            logs.append(ReviewTrainingLogRecord(
                cardID: cardID,
                cardRevision: 1,
                reviewedAt: baseDate.addingTimeInterval(Double(i) * 300),
                recalledSuccessfully: true,
                hintLevelUsed: .none,
                userRating: rating,
                hadHandwrittenAttempt: false,
                actualElapsedDays: 3,
                scheduledNextDays: 6,
                evaluatedDimension: .activeRecall,
                recallLatencyMs: 2200,
                totalInteractionMs: Int((totalSec * 1000.0).rounded()),
                predictedRetrievability: r,
                isBinarySynthesizedRating: false,
                materialKind: .vocabulary
            ))
        }

        let profiles = SSPMMCController.estimateCostProfiles(from: logs)
        let vocabProfile = try XCTUnwrap(profiles[.vocabularyTerm])
        XCTAssertTrue(vocabProfile.usesPersonalStatistics)
        XCTAssertTrue(vocabProfile.usesPersonalACTRFit, "满 50 条含预测 R 的日志后应启用个人 ACT-R 时延曲线 OLS 拟合")
        XCTAssertGreaterThan(vocabProfile.actrSlopeSeconds, 5.0, "个人拟合斜率应准确捕获低 R 处检索耗时陡增特征")
        XCTAssertGreaterThan(
            vocabProfile.recallCostSeconds(atRetrievability: 0.72),
            vocabProfile.recallCostSeconds(atRetrievability: 0.92) + 1.5
        )

        // 满 30 条非二键显式日志应启用 (Hard, Good, Easy) 多档经验条件转移分布
        let dist = SSPMMCController.RatingDistribution.estimate(from: logs)
        XCTAssertTrue(dist.isMultiRating)
        XCTAssertGreaterThan(dist.hardWeight, 0.05)
        XCTAssertGreaterThan(dist.easyWeight, 0.05)

        // 对比 ACT-R SSP-MMC 与常成本 SSP-MMC 在真实 ACT-R 耗时模型下的总期望成本
        let actrTable = SSPMMCController.solvePolicyTable(
            parameters: .default,
            targetStabilityDays: 180.0,
            customCostProfiles: [.vocabularyTerm: vocabProfile],
            bypassCache: true
        )
        let constProfile = SSPMMCController.MaterialCostProfile.constantCost(
            group: .vocabularyTerm,
            recallSeconds: vocabProfile.recallSeconds,
            lapseSeconds: vocabProfile.lapseSeconds
        )
        let constTable = SSPMMCController.solvePolicyTable(
            parameters: .default,
            targetStabilityDays: 180.0,
            customCostProfiles: [.vocabularyTerm: constProfile],
            bypassCache: true
        )
        XCTAssertTrue(actrTable.allConverged)
        XCTAssertTrue(constTable.allConverged)

        let costACTR = SSPMMCController.simulateMeanCostToGraduation(
            policyTable: actrTable,
            fixedRetention: nil,
            group: .vocabularyTerm,
            costProfile: vocabProfile,
            cardCount: 2500,
            seed: 0x4D36_4143_5452
        )
        let costConstUnderACTR = SSPMMCController.simulateMeanCostToGraduation(
            policyTable: constTable,
            fixedRetention: nil,
            group: .vocabularyTerm,
            costProfile: vocabProfile,
            cardCount: 2500,
            seed: 0x4D36_4143_5452
        )
        XCTAssertLessThan(costACTR, costConstUnderACTR, "ACT-R 时延耦合 SSP-MMC 在真实时延模型下必须比常成本 SSP-MMC 更省总耗时")
    }

    // MARK: - Test 6: P2 有限时域考前冲刺 DP（优先脆弱高增益卡 + 绝不越过考期日）

    func test06FiniteHorizonExamSprintDPPrioritizesVulnerableCardsAndCapsIntervals() throws {
        let now = Date(timeIntervalSince1970: 1_765_000_000)
        let examDate = now.addingTimeInterval(12 * 86400.0)

        let fragileID = UUID()
        let strongID = UUID()
        let inputs: [SSPMMCController.ExamSprintCardInput] = [
            .init(
                id: strongID,
                materialKind: .vocabulary,
                fsrsState: FSRSCardState(
                    stability: 140.0, difficulty: 3.5, reps: 7, phase: .review,
                    dueAt: now.addingTimeInterval(40 * 86400.0),
                    lastReviewedAt: now.addingTimeInterval(-5 * 86400.0)
                )
            ),
            .init(
                id: fragileID,
                materialKind: .vocabulary,
                fsrsState: FSRSCardState(
                    stability: 4.0, difficulty: 6.0, reps: 2, phase: .review,
                    dueAt: now.addingTimeInterval(-2 * 86400.0),
                    lastReviewedAt: now.addingTimeInterval(-6 * 86400.0)
                )
            )
        ]

        let plan = try XCTUnwrap(SSPMMCController.solveExamSprintSchedule(
            cards: inputs,
            examDate: examDate,
            dailyReviewBudget: 20,
            parameters: .default,
            now: now
        ))
        XCTAssertEqual(plan.daysUntilExam, 12)
        XCTAssertGreaterThan(plan.projectedMeanExamRecall, plan.baselineMeanExamRecall)
        XCTAssertEqual(plan.todayPriorityOrder.first, fragileID, "考前冲刺 DP 必须优先复习考场留存率边际增益更高的脆弱卡片")
        let strongNextDays = try XCTUnwrap(plan.recommendedNextIntervalDays[strongID])
        XCTAssertLessThan(strongNextDays, 12, "有限时域考前冲刺 DP 推荐间隔绝不得越过考试日")

        // 超过 45 天的远期考试不触发考前冲刺模式
        XCTAssertNil(SSPMMCController.solveExamSprintSchedule(
            cards: inputs,
            examDate: now.addingTimeInterval(60 * 86400.0),
            now: now
        ))
    }

    // MARK: - Test 7: P2 FIRe 反向先修诊断（高层连续失误 >= 2 次自动将 R < 0.85 先修卡提至队首）

    func test07FIReKnockOnPrerequisiteDiagnosisPromotesWeakFoundationCard() {
        let manager = MemoryManager()
        manager.autoPersonalFitEnabled = false
        let t0 = Date(timeIntervalSince1970: 1_760_000_000)

        let nodeHigh = UUID()
        let nodePrereq = UUID()
        let prereqCard = manager.createCard(
            title: "Rolle Theorem",
            promptText: "陈述罗尔定理",
            answerText: "f'(c)=0",
            materialKind: .theorem,
            linkedNodeID: nodePrereq
        )
        let highCard = manager.createCard(
            title: "Lagrange MVT",
            promptText: "推导拉格朗日中值定理",
            answerText: "f'(c)=(f(b)-f(a))/(b-a)",
            materialKind: .formulaDerivation,
            linkedNodeID: nodeHigh
        )
        let unrelatedCard = manager.createCard(
            title: "Taylor Series",
            promptText: "泰勒展开",
            answerText: "Σ f^(n)/n!",
            materialKind: .formulaDerivation
        )

        // 先让先修卡在 t0 复习一次进入 .review，随后手动设定其到期日稍晚于 now 但当前 R 已低于 0.85
        _ = manager.recordReview(cardID: prereqCard.id, rating: .good, hintLevelUsed: .none, hadHandwrittenAttempt: false, now: t0)
        _ = manager.recordReview(cardID: highCard.id, rating: .good, hintLevelUsed: .none, hadHandwrittenAttempt: false, now: t0)
        _ = manager.recordReview(cardID: unrelatedCard.id, rating: .good, hintLevelUsed: .none, hadHandwrittenAttempt: false, now: t0)

        let tTest = t0.addingTimeInterval(6 * 86400.0)
        // 把先修卡的 dueAt 推到 tTest + 2 天（正常不会出现在今日队列），但其经过 6 天后 R < 0.85
        if var p = manager.cards.first(where: { $0.id == prereqCard.id }) {
            p.fsrsState.dueAt = tTest.addingTimeInterval(2 * 86400.0)
            manager.updateCard(p)
        }
        XCTAssertFalse(manager.dueCards(asOf: tTest).contains { $0.id == prereqCard.id })

        let directedRel = KnowledgeRelationRecord(
            fromNodeID: nodeHigh,
            toNodeID: nodePrereq,
            predicateLabel: "先修依赖",
            isDirected: true,
            authoredByUser: true
        )
        manager.knowledgeRelationsProvider = { [directedRel] }

        // 高层定理连续失误 2 次 -> 触发反向诊断，先修卡被拉回今日队列首位
        _ = manager.recordReview(cardID: highCard.id, rating: .again, hintLevelUsed: .none, hadHandwrittenAttempt: false, now: tTest)
        _ = manager.recordReview(cardID: highCard.id, rating: .again, hintLevelUsed: .none, hadHandwrittenAttempt: false, now: tTest.addingTimeInterval(700))

        XCTAssertGreaterThanOrEqual(manager.diagnosticPriorityBoosts[prereqCard.id] ?? 0, 20)
        let queueAfterDiagnosis = manager.dueCards(asOf: tTest.addingTimeInterval(701))
        XCTAssertTrue(queueAfterDiagnosis.contains { $0.id == prereqCard.id }, "反向诊断应将脆弱先修卡提前拉入本次会话")
        XCTAssertEqual(queueAfterDiagnosis.first?.id, prereqCard.id, "被诊断出的脆弱先修卡应优先排在复习队首")
    }

    // MARK: - Test 8: P0/P1 统一记忆舱、共享疲劳追踪器与 1 步无损撤销（含 SQLite 原子回滚）

    func test08UnifiedQueueSharedFatigueAndOneStepUndoSQLiteRollback() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let dbURL = dir.appendingPathComponent("m6_undo.sqlite")
        let store = UserDatabaseStore(databaseURL: dbURL)
        let session = MemorySession(shouldPersistDefaults: false)
        session.autoPersonalFitEnabled = false
        session.memoryManager.autoPersonalFitEnabled = false
        await session.bootstrapPersistentRecords(from: store)

        let t0 = Date(timeIntervalSince1970: 1_765_000_000)
        let w1 = SavedDictionaryEntry(
            wordOrPhrase: "account",
            translation: "考量",
            contextSentence: "Take it into account.",
            sourceLanguage: "en",
            targetLanguage: "zh-Hans",
            documentFingerprint: "doc1",
            pageIndex: 0,
            savedAt: t0
        )
        let phrase = SavedDictionaryEntry(
            wordOrPhrase: "take into account",
            translation: "纳入考量",
            contextSentence: "Take cost into account.",
            sourceLanguage: "en",
            targetLanguage: "zh-Hans",
            documentFingerprint: "doc1",
            pageIndex: 0,
            savedAt: t0
        )
        let entries = [w1, phrase]
        let formulaCard = session.memoryManager.createCard(
            title: "Euler Formula",
            promptText: "写出欧拉公式",
            answerText: "e^(iπ)+1=0",
            materialKind: .formulaDerivation
        )

        // 1) 统一队列筛选验证
        let allQueue = session.unifiedDueQueue(from: entries, filter: .all, now: t0)
        let vocabOnly = session.unifiedDueQueue(from: entries, filter: .vocabularyOnly, now: t0)
        let knowledgeOnly = session.unifiedDueQueue(from: entries, filter: .knowledgeAndOcclusion, now: t0)
        XCTAssertEqual(allQueue.count, 3)
        XCTAssertEqual(vocabOnly.count, 2)
        XCTAssertEqual(knowledgeOnly.count, 1)
        XCTAssertEqual(knowledgeOnly.first?.id, formulaCard.id)

        // 2) 生词复习与全知识卡共享同一疲劳追踪器（计数连续累加不归零）
        _ = session.reviewVocabularyEntry(w1.id, rating: .good, recallLatencyMs: 2500, allSavedEntries: entries, now: t0)
        XCTAssertEqual(session.unifiedFatigueState(asOf: t0).sessionReviewedCount, 1)
        let t1 = t0.addingTimeInterval(30)
        _ = session.reviewKnowledgeCard(formulaCard.id, rating: .good, recallLatencyMs: 8000, now: t1)
        XCTAssertEqual(session.unifiedFatigueState(asOf: t1).sessionReviewedCount, 2, "生词与全知识卡必须共享同一套疲劳追踪器")

        // 3) 对全知识卡执行 1 步撤销 -> 卡片状态、日志数、今日计数与 SQLite 全部无损回滚
        XCTAssertTrue(session.canUndoLastReview)
        XCTAssertTrue(session.undoLastReview())
        XCTAssertFalse(session.canUndoLastReview)
        XCTAssertEqual(session.knowledgeReviewedTodayCount, 0)
        XCTAssertEqual(session.unifiedFatigueState(asOf: t1).sessionReviewedCount, 1)
        XCTAssertEqual(session.memoryManager.reviewLogs.count, 0)
        XCTAssertEqual(session.memoryManager.cards.first(where: { $0.id == formulaCard.id })?.fsrsState.reps, 0)

        // 4) 对带 FIRe 短语传导的生词复习执行 1 步撤销 -> 连同被传导单词的稳定性/到期日与隐式账本一并回滚并同步删库
        let tDue = t0.addingTimeInterval(8 * 86400.0)
        let w1BeforePhrase = session.fsrsState(for: w1.id)
        _ = session.reviewVocabularyEntry(phrase.id, rating: .good, recallLatencyMs: 3100, allSavedEntries: entries, now: tDue)
        XCTAssertGreaterThan(session.fsrsState(for: w1.id).stability, w1BeforePhrase.stability)
        XCTAssertEqual(session.vocabImplicitLedger.count, 1)

        XCTAssertTrue(session.undoLastReview())
        XCTAssertEqual(session.fsrsState(for: w1.id), w1BeforePhrase, "1 步撤销必须回滚短语 FIRe 传导带来的副作用")
        XCTAssertEqual(session.vocabImplicitLedger.count, 0)
        XCTAssertEqual(session.vocabReviewLogs.count, 1)

        await session.flushPendingPersistence()
        let persistedLogs = await store.loadReviewLogs()
        let persistedImplicit = await store.loadImplicitReviewLedger()
        XCTAssertEqual(persistedLogs.count, 1, "撤销后 SQLite memory_review_logs 必须同步删除已撤销日志")
        XCTAssertEqual(persistedImplicit.count, 0, "撤销后 SQLite implicit_review_ledger 必须同步删除已撤销传导记录")
        await store.close()
    }

    // MARK: - Test 9: P1/P2 双时钟分离、平滑难度微调、原页遮挡建卡与个人校准摘要

    func test09DualClockSmoothARTSOcclusionCreationAndCalibrationSummary() async throws {
        // 9a. ARTS 连续难度微调平滑单调无跳变
        let dFast = ARTSRatingMapper.continuousDifficultyDelta(rtQuantile: 0.10, hintLevelUsed: .none, hadHandwrittenAttempt: false)
        let dMid = ARTSRatingMapper.continuousDifficultyDelta(rtQuantile: 0.50, hintLevelUsed: .none, hadHandwrittenAttempt: false)
        let dSlow = ARTSRatingMapper.continuousDifficultyDelta(rtQuantile: 0.90, hintLevelUsed: .none, hadHandwrittenAttempt: false)
        let dHinted = ARTSRatingMapper.continuousDifficultyDelta(rtQuantile: 0.50, hintLevelUsed: .keywords, hadHandwrittenAttempt: false)
        XCTAssertLessThan(dFast, dMid)
        XCTAssertLessThan(dMid, dSlow)
        XCTAssertGreaterThan(dHinted, dMid)

        // 9b. 阅读选区一键创建原页遮挡卡 -> 自动进入统一记忆舱「公式与遮挡」队列并持久化
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = UserDatabaseStore(databaseURL: dir.appendingPathComponent("m6_occ.sqlite"))
        let model = PrototypeWorkspaceModel(
            databaseStore: store,
            assetsDirectory: dir,
            shouldLoadDefaults: false
        )
        await model.bootstrapPersistentState()
        model.memory.autoPersonalFitEnabled = false
        model.memory.memoryManager.autoPersonalFitEnabled = false

        let sampleText = "∫_a^b f(x) dx = F(b) - F(a)"
        let range = UTF16Range(location: 0, length: (sampleText as NSString).length)
        let sel = PrototypeTextSelection(
            selectionRevision: 1,
            documentFingerprint: model.currentDocumentFingerprint,
            pageIndex: 0,
            granularity: .sentence,
            selectedNormalizedText: sampleText,
            selectedReadingText: sampleText,
            normalizedRange: range,
            readingRanges: [range],
            pageBounds: [PDFPageRect(x: 90, y: 420, width: 220, height: 28)],
            contextSentence: "Fundamental Theorem of Calculus",
            surroundingParagraph: "Fundamental Theorem of Calculus",
            sourceKind: .nativePDF
        )
        model.lookup.activeSelection = sel
        let mask = try XCTUnwrap(model.createOcclusionCardFromCurrentSelection(customLabel: "微积分基本定理"))
        XCTAssertNotNil(mask.linkedCardID)
        XCTAssertNil(model.lookup.activeSelection, "创建遮挡卡后应自动收起选区操作条")

        let occQueue = model.memory.unifiedDueQueue(from: [], filter: .knowledgeAndOcclusion)
        XCTAssertTrue(occQueue.contains { $0.id == mask.linkedCardID && $0.isOcclusion })

        // 9c. 双时钟记录 + 校准摘要计算
        let cardID = try XCTUnwrap(mask.linkedCardID)
        let t0 = Date(timeIntervalSince1970: 1_765_000_000)
        _ = model.memory.reviewKnowledgeCardBinary(
            cardID,
            remembered: true,
            recallLatencyMs: 2400,
            totalInteractionMs: 28_000,
            hintLevelUsed: .none,
            hadHandwrittenAttempt: true,
            now: t0
        )
        _ = model.memory.reviewKnowledgeCardBinary(
            cardID,
            remembered: true,
            recallLatencyMs: 2100,
            totalInteractionMs: 24_000,
            hintLevelUsed: .none,
            hadHandwrittenAttempt: true,
            now: t0.addingTimeInterval(3 * 86400.0)
        )
        let latestLog = try XCTUnwrap(model.memory.memoryManager.reviewLogs.first)
        XCTAssertEqual(latestLog.recallLatencyMs, 2100, "纯检索耗时不得被 24s 手写过程污染")
        XCTAssertEqual(latestLog.totalInteractionMs, 24_000, "完整交互耗时应独立保留供 SSP-MMC 成本估计")
        XCTAssertTrue(latestLog.isBinarySynthesizedRating)
        XCTAssertNotNil(latestLog.predictedRetrievability)

        let summary = model.memory.calibrationSummary(now: t0.addingTimeInterval(3 * 86400.0))
        XCTAssertEqual(summary.bins.count, 4)
        XCTAssertEqual(summary.totalExplicitEvaluated, 1)
        XCTAssertEqual(summary.globalDefaultDecayW20, 0.1542, accuracy: 1e-4)

        await model.shutdownForTeardown()
    }

    // MARK: - Test 10: 终审加固（防双拟合竞争、串行建卡落盘、删除失效防 Undo 僵尸复活）

    func test10AuditHardeningNoDoubleFitSerialPersistenceAndDeleteInvalidatesUndo() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let dbURL = dir.appendingPathComponent("m6_audit_hardening.sqlite")
        let store = UserDatabaseStore(databaseURL: dbURL)
        let model = PrototypeWorkspaceModel(
            databaseStore: store,
            assetsDirectory: dir,
            shouldLoadDefaults: false
        )
        await model.bootstrapPersistentState()

        // 10a. MemorySession 默认接管全量拟合，底层 MemoryManager 局部自动拟合必须默认关闭，杜绝双拟合竞争
        XCTAssertFalse(model.memory.memoryManager.autoPersonalFitEnabled, "MemorySession 必须关闭底层局部自动拟合以消除并发竞争")
        model.memory.autoPersonalFitEnabled = false

        let t0 = Date(timeIntervalSince1970: 1_766_000_000)

        // 10b. 新建知识卡后立即复习 -> 走同一串行 SQLite 队列，重启重载后严格保留复习后状态（reps == 1），不会被建卡旧状态覆盖
        let card = model.createManualKnowledgeCard(
            title: "拉格朗日中值定理",
            promptText: "陈述条件与结论",
            answerText: "存在 ξ ∈ (a, b) 使得 f'(ξ) = (f(b)-f(a))/(b-a)",
            materialKind: .theorem
        )
        _ = model.memory.reviewKnowledgeCardBinary(
            card.id,
            remembered: true,
            recallLatencyMs: 2600,
            totalInteractionMs: 8500,
            hintLevelUsed: .none,
            hadHandwrittenAttempt: true,
            now: t0
        )
        XCTAssertTrue(model.memory.canUndoLastReview)
        XCTAssertNotNil(model.memory.lastVocabARTSDecision)
        await model.memory.flushPendingPersistence()

        let persistedCards = await store.loadMemoryCards()
        let persistedCard = try XCTUnwrap(persistedCards.first(where: { $0.id == card.id }))
        XCTAssertEqual(persistedCard.fsrsState.reps, 1, "串行写盘必须保证复习后状态最终生效，绝不被建卡旧快照覆盖")

        // 10c. 删除已复习知识卡 -> 必须立即失效 Undo 快照并清理 SQLite，防止 Undo 复活已删卡片
        model.memory.handleDeletedKnowledgeCard(id: card.id)
        XCTAssertFalse(model.memory.canUndoLastReview, "删除刚复习的卡片后必须失效待撤销快照")
        XCTAssertFalse(model.memory.undoLastReview())
        await model.memory.flushPendingPersistence()
        let cardsAfterDelete = await store.loadMemoryCards()
        XCTAssertFalse(cardsAfterDelete.contains(where: { $0.id == card.id }))

        // 10d. 生词复习 -> 正常撤销清空 lastVocabARTSDecision；再次复习后删除生词 -> 清理孤儿状态并失效 Undo
        let vocab = SavedDictionaryEntry(
            wordOrPhrase: "eigenvalue",
            translation: "特征值",
            contextSentence: "Compute the eigenvalue of matrix A.",
            sourceLanguage: "en",
            targetLanguage: "zh-Hans",
            documentFingerprint: "doc_audit",
            pageIndex: 0,
            savedAt: t0
        )
        _ = model.memory.reviewVocabularyEntryBinary(
            vocab.id,
            remembered: true,
            recallLatencyMs: 1800,
            totalInteractionMs: 2100,
            allSavedEntries: [vocab],
            now: t0
        )
        XCTAssertNotNil(model.memory.lastVocabARTSDecision)
        XCTAssertTrue(model.memory.undoLastReview())
        XCTAssertNil(model.memory.lastVocabARTSDecision, "撤销复习后应同步清空 ARTS 判定提示")

        _ = model.memory.reviewVocabularyEntryBinary(
            vocab.id,
            remembered: true,
            recallLatencyMs: 1900,
            totalInteractionMs: 2200,
            allSavedEntries: [vocab],
            now: t0
        )
        XCTAssertNotNil(model.memory.vocabFSRSStates[vocab.id])
        model.memory.handleDeletedVocabularyEntry(id: vocab.id)
        XCTAssertNil(model.memory.vocabFSRSStates[vocab.id], "删除生词后必须清理内存中的 FSRS 状态")
        XCTAssertFalse(model.memory.canUndoLastReview, "删除刚复习的生词后必须失效 Undo 防止复活孤儿状态")
        await model.memory.flushPendingPersistence()
        let persistedVocabStates = await store.loadVocabFSRSStates()
        XCTAssertNil(persistedVocabStates[vocab.id], "删除生词后必须清理 SQLite 中的孤儿 FSRS 状态")

        await model.shutdownForTeardown()
    }

    // MARK: - Test 11: P0/P1 复审修复（遮罩几何对齐、二键 D 去双计、S_short 阶梯、二键评分分布、手写去混淆与真实节能率）

    func test11PostAuditFixesGeometryNoDoubleDAndRealSSPSavings() throws {
        // 11a. OcclusionPageSnippetView aspect-fit letterbox 几何换算
        let wideFit = OcclusionPageSnippetView.fittedImageRect(
            imageSize: CGSize(width: 400, height: 100),
            containerSize: CGSize(width: 300, height: 156)
        )
        XCTAssertEqual(wideFit.minX, 0.0, accuracy: 0.5)
        XCTAssertEqual(wideFit.width, 300.0, accuracy: 0.5)
        XCTAssertEqual(wideFit.height, 75.0, accuracy: 0.5)
        XCTAssertEqual(wideFit.minY, (156.0 - 75.0) * 0.5, accuracy: 0.5)

        let tallFit = OcclusionPageSnippetView.fittedImageRect(
            imageSize: CGSize(width: 100, height: 200),
            containerSize: CGSize(width: 300, height: 156)
        )
        XCTAssertEqual(tallFit.minY, 0.0, accuracy: 0.5)
        XCTAssertEqual(tallFit.height, 156.0, accuracy: 0.5)
        XCTAssertEqual(tallFit.width, 78.0, accuracy: 0.5)
        XCTAssertEqual(tallFit.minX, (300.0 - 78.0) * 0.5, accuracy: 0.5)

        // 11b. 二键 ARTS 不对 .easy/.hard 双重计入难度 D，仅在 .good 生效
        let t0 = Date(timeIntervalSince1970: 1_767_000_000)
        let baseCard = FSRSCardState(
            stability: 8.0, difficulty: 5.5, reps: 3, lapses: 0, phase: .review,
            dueAt: t0, lastReviewedAt: t0.addingTimeInterval(-8 * 86400.0)
        )
        let easyNoAdj = FSRSScheduler.schedule(state: baseCard, rating: .easy, now: t0, continuousDifficultyAdjustment: 0.0)
        let easyWithAdj = FSRSScheduler.schedule(state: baseCard, rating: .easy, now: t0, continuousDifficultyAdjustment: -0.30)
        XCTAssertEqual(easyNoAdj.nextState.difficulty, easyWithAdj.nextState.difficulty, accuracy: 1e-9, ".easy 不得叠加 continuousDifficultyAdjustment 造成双计")

        let goodNoAdj = FSRSScheduler.schedule(state: baseCard, rating: .good, now: t0, continuousDifficultyAdjustment: 0.0)
        let goodSlowAdj = FSRSScheduler.schedule(state: baseCard, rating: .good, now: t0, continuousDifficultyAdjustment: 0.25)
        XCTAssertGreaterThan(goodSlowAdj.nextState.difficulty, goodNoAdj.nextState.difficulty + 0.20, ".good 应平滑吸收连续反应时难度微调")

        // 11c. 连续遗忘收缩至 < 9.5m 后点 .good 先走同日短时巩固阶梯；首次 10m 遗忘点 .good 仍正常毕业
        let firstAgain = FSRSScheduler.schedule(state: FSRSCardState(), rating: .again, now: t0)
        let gradAfterFirst = FSRSScheduler.schedule(state: firstAgain.nextState, rating: .good, now: t0.addingTimeInterval(600))
        XCTAssertEqual(gradAfterFirst.nextState.phase, .review, "首次 10m 遗忘后点 .good 保持正常毕业兼容")

        let secondAgain = FSRSScheduler.schedule(state: firstAgain.nextState, rating: .again, now: t0.addingTimeInterval(600))
        let stepAfterRepeatLapse = FSRSScheduler.schedule(
            state: secondAgain.nextState,
            rating: .good,
            now: t0.addingTimeInterval(900)
        )
        XCTAssertEqual(stepAfterRepeatLapse.nextState.phase, .learning, "连续遗忘 S_short < 9.5m 后点 .good 应先推进同日短时阶梯")
        XCTAssertNotNil(stepAfterRepeatLapse.nextState.shortTermStabilityMinutes)

        // 11d. 默认二键模式下 RatingDistribution 不再退化为 .singleGood；手写耗时不污染 ACT-R 斜率
        let cid = UUID()
        var binaryHandLogs: [ReviewTrainingLogRecord] = []
        for i in 0..<60 {
            let r = 0.65 + 0.30 * Double(i % 15) / 14.0
            let rating: MemoryReviewRating = (i % 6 == 0) ? .hard : ((i % 6 == 5) ? .easy : .good)
            // 纯检索耗时恒定 2.5s，刻意在低 R 上叠加 25s 手写动作耗时：去混淆后斜率应接近 0
            let isLowR = r < 0.80
            binaryHandLogs.append(ReviewTrainingLogRecord(
                cardID: cid,
                cardRevision: 1,
                reviewedAt: t0.addingTimeInterval(Double(i) * 180),
                recalledSuccessfully: true,
                hintLevelUsed: .none,
                userRating: rating,
                hadHandwrittenAttempt: isLowR,
                actualElapsedDays: 3,
                scheduledNextDays: 6,
                evaluatedDimension: .activeRecall,
                recallLatencyMs: 2500,
                totalInteractionMs: isLowR ? 27_500 : 2500,
                predictedRetrievability: r,
                isBinarySynthesizedRating: true,
                materialKind: .vocabulary
            ))
        }
        let dist = SSPMMCController.RatingDistribution.estimate(from: binaryHandLogs)
        XCTAssertTrue(dist.isMultiRating, "二键 ARTS 日志满 30 条应启用多档条件转移分布")
        let profiles = SSPMMCController.estimateCostProfiles(from: binaryHandLogs)
        let vocabProf = try XCTUnwrap(profiles[.vocabularyTerm])
        XCTAssertTrue(vocabProf.usesPersonalACTRFit)
        XCTAssertLessThan(vocabProf.actrSlopeSeconds, 1.0, "低 R 手写动作耗时不应虚高纯检索 ACT-R 斜率")

        // 11e. 考前冲刺截断严格基于复习后真实稳定性，且策略表缓存真实相对 R=0.90 节能率
        let examDate = t0.addingTimeInterval(15 * 86400.0)
        let capLowS = try XCTUnwrap(SSPMMCController.cappedExamSprintIntervalDays(
            postReviewStability: 12.0, scheduledIntervalDays: 20.0, examDate: examDate, now: t0
        ))
        let capHighS = try XCTUnwrap(SSPMMCController.cappedExamSprintIntervalDays(
            postReviewStability: 200.0, scheduledIntervalDays: 200.0, examDate: examDate, now: t0
        ))
        XCTAssertLessThan(capLowS, capHighS, "复习后低稳定性卡片应更早回练，高稳定性卡片截断到考前 1 天")
        XCTAssertEqual(capHighS, 14)

        let table = SSPMMCController.solvePolicyTable(parameters: .default, targetStabilityDays: 180.0, bypassCache: true)
        let vocabSurface = try XCTUnwrap(table.surfaces[.vocabularyTerm])
        XCTAssertGreaterThan(vocabSurface.estimatedSavingRatioVsFixed90, 0.0)
        XCTAssertLessThan(vocabSurface.estimatedSavingRatioVsFixed90, 0.50)

        // 冲刺核心档（β=2.40）下按未加权真实物理耗时评估，不得因代理权重放大虚报高于均衡档的假节能率
        let sprintTable = SSPMMCController.solvePolicyTable(
            parameters: .default,
            targetStabilityDays: 180.0,
            paretoPreset: .examSprintCore,
            bypassCache: true
        )
        let sprintSurface = try XCTUnwrap(sprintTable.surfaces[.vocabularyTerm])
        XCTAssertLessThanOrEqual(
            sprintSurface.estimatedSavingRatioVsFixed90,
            vocabSurface.estimatedSavingRatioVsFixed90 + 0.01,
            "冲刺核心档的真实物理节能率不得高于均衡最短时间最优解"
        )
    }

    // MARK: - Test 12: 自定义框选遮盖卡（含 /Rotate 90/180/270 与非零 CropBox 对齐）及独立记忆空间全闭环

    func test12CustomRegionOcclusionPDFRotationAndMemorySpaceLifecycle() async throws {
        // 12a. 构造真实内存 PDF 并依次检验 0°/90°/180°/270° 旋转与非零 CropBox 下的归一化坐标及高清局部裁剪
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 612, height: 792))
        let pdfData = renderer.pdfData { ctx in
            ctx.beginPage()
            UIColor.white.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 612, height: 792))
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 22, weight: .bold),
                .foregroundColor: UIColor.black
            ]
            NSString(string: "Gauss Divergence Theorem").draw(at: CGPoint(x: 80, y: 120), withAttributes: attrs)
        }
        let doc = try XCTUnwrap(PDFDocument(data: pdfData))
        let page = try XCTUnwrap(doc.page(at: 0))

        // 施加非零原点 CropBox，检验不会出现双倍原点偏移
        let croppedBox = CGRect(x: 36, y: 54, width: 540, height: 684)
        page.setBounds(croppedBox, for: .cropBox)

        for rotation in [0, 90, 180, 270] {
            page.rotation = rotation
            let boxTransform = page.transform(for: .cropBox)
            let visualBounds = croppedBox.applying(boxTransform).standardized
            // 在正向视觉空间的左上 1/4 区域取一个框，反投影回未旋转页空间模拟 pdfView.convert(_:to: page)
            let targetVisual = CGRect(
                x: visualBounds.minX + visualBounds.width * 0.10,
                y: visualBounds.minY + visualBounds.height * 0.65,
                width: visualBounds.width * 0.40,
                height: visualBounds.height * 0.20
            )
            let unrotatedPageRect = targetVisual.applying(boxTransform.inverted()).standardized
            let norm = OcclusionPDFCoordinateHelper.normalizedTopLeftRect(fromPageRect: unrotatedPageRect, on: page)

            XCTAssertEqual(norm.minX, 0.10, accuracy: 0.015, "rotation=\(rotation) normX 错位")
            XCTAssertEqual(norm.minY, 0.15, accuracy: 0.015, "rotation=\(rotation) normY 错位")
            XCTAssertEqual(norm.width, 0.40, accuracy: 0.015, "rotation=\(rotation) normW 错位")
            XCTAssertEqual(norm.height, 0.20, accuracy: 0.015, "rotation=\(rotation) normH 错位")

            let snippet = try XCTUnwrap(
                OcclusionPDFCoordinateHelper.renderContextSnippet(page: page, normalizedMaskRect: norm),
                "rotation=\(rotation) 必须产出有效局部裁剪图"
            )
            XCTAssertGreaterThanOrEqual(snippet.image.size.width, 80.0)
            XCTAssertGreaterThanOrEqual(snippet.image.size.height, 56.0)
            XCTAssertGreaterThanOrEqual(snippet.maskRelativeRect.minX, 0.0)
            XCTAssertLessThanOrEqual(snippet.maskRelativeRect.maxX, 1.0 + 1e-4)
            XCTAssertGreaterThanOrEqual(snippet.maskRelativeRect.minY, 0.0)
            XCTAssertLessThanOrEqual(snippet.maskRelativeRect.maxY, 1.0 + 1e-4)
        }

        // 12b. 验证 createCustomRegionOcclusionCard 落库、quickDueCount 轻量角标、双时钟复习与 1 步撤销闭环
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = UserDatabaseStore(databaseURL: dir.appendingPathComponent("m6_custom_occ.sqlite"))
        let model = PrototypeWorkspaceModel(
            databaseStore: store,
            assetsDirectory: dir,
            shouldLoadDefaults: false
        )
        await model.bootstrapPersistentState()
        model.memory.autoPersonalFitEnabled = false
        model.memory.memoryManager.autoPersonalFitEnabled = false

        let beforeDue = model.memory.quickDueCount(from: [])
        let customMask = try XCTUnwrap(model.createCustomRegionOcclusionCard(
            pageIndex: 0,
            normalizedRect: (x: 0.15, y: 0.20, width: 0.50, height: 0.18),
            title: "高斯散度定理",
            promptHint: "体积分转曲面积分",
            answerNote: "∭(∇·F)dV = ∬(F·n)dS",
            materialKind: .theorem
        ))
        let linkedID = try XCTUnwrap(customMask.linkedCardID)
        XCTAssertEqual(model.memory.quickDueCount(from: []), beforeDue + 1)

        let createdCard = try XCTUnwrap(model.memory.memoryManager.cards.first(where: { $0.id == linkedID }))
        XCTAssertEqual(createdCard.materialKind, .theorem)
        XCTAssertEqual(createdCard.promptText, "体积分转曲面积分")
        XCTAssertEqual(createdCard.answerText, "∭(∇·F)dV = ∬(F·n)dS")

        let t0 = Date(timeIntervalSince1970: 1_766_000_000)
        let rev = try XCTUnwrap(model.memory.reviewKnowledgeCardBinary(
            linkedID,
            remembered: true,
            recallLatencyMs: 2600,
            totalInteractionMs: 14_200,
            hintLevelUsed: .keywords,
            hadHandwrittenAttempt: true,
            now: t0
        ))
        XCTAssertTrue(rev.outcome.nextState.reps == 1)
        XCTAssertEqual(model.memory.memoryManager.reviewLogs.first?.totalInteractionMs, 14_200)
        XCTAssertEqual(model.memory.memoryManager.reviewLogs.first?.hintLevelUsed, .keywords)

        XCTAssertTrue(model.memory.undoLastReview())
        XCTAssertEqual(model.memory.memoryManager.cards.first(where: { $0.id == linkedID })?.fsrsState.reps, 0)

        await model.memory.flushPendingPersistence()
        let persistedCards = await store.loadMemoryCards()
        let persistedMasks = await store.loadOcclusions()
        XCTAssertTrue(persistedCards.contains(where: { $0.id == linkedID }))
        XCTAssertTrue(persistedMasks.contains(where: { $0.id == customMask.id }))
        await model.shutdownForTeardown()
    }
}
