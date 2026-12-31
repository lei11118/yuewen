import Foundation
import XCTest
@testable import YuewenPrototype

@MainActor
final class M4MemoryEngineTests: XCTestCase {

    private struct DeterministicRNG {
        var state: UInt64

        mutating func nextUnit() -> Double {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            z = z ^ (z >> 31)
            return Double(z >> 11) * (1.0 / Double(UInt64(1) << 53))
        }
    }

    /// 模拟真实开源复习日志分布（生成 1,000 条带个性化遗忘曲线特征的复习轨迹，供端侧拟合对比固定 19 权重）。
    private func generateSyntheticPersonalLogs(count targetLogs: Int = 1000) -> [ReviewTrainingLogRecord] {
        // 设定一个与固定 FSRS-5 19 权重有明显个体差异的真实学习者参数（更强的初记稳定性、更缓遗忘幂指数 w20=0.22）
        let trueParams = FSRSParameters(
            requestRetention: 0.88,
            weights: [
                0.55, 2.40, 5.20, 14.50,
                5.40, 0.72, 2.40, 0.02,
                2.25, 0.14, 0.95, 1.85,
                0.08, 0.30, 1.55, 0.65,
                2.10, 0.55, 0.10, 0.05,
                0.22
            ],
            parameterVersion: "synthetic-ground-truth"
        )

        var rng = DeterministicRNG(state: 0x4D34_4653_5253_3601)
        let cardCount = max(1, targetLogs / 5)
        let baseDate = Date(timeIntervalSince1970: 1_750_000_000)
        var logs: [ReviewTrainingLogRecord] = []
        logs.reserveCapacity(targetLogs)

        for c in 0..<cardCount {
            let cardID = UUID()
            var state = FSRSCardState()
            var curDate = baseDate.addingTimeInterval(Double(c % 60) * 86400.0)

            for step in 0..<5 {
                let elapsedDays: Double
                let rating: MemoryReviewRating
                if step == 0 {
                    elapsedDays = 0.0
                    let u = rng.nextUnit()
                    rating = u < 0.12 ? .again : (u < 0.28 ? .hard : (u > 0.82 ? .easy : .good))
                } else {
                    // 模拟真实用户的间隔波动（提前/略逾期复习）
                    let jitter = 0.65 + rng.nextUnit() * 1.45
                    elapsedDays = max(1.0, (Double(max(1, state.scheduledDays)) * jitter).rounded())
                    curDate = curDate.addingTimeInterval(elapsedDays * 86400.0)
                    let trueR = FSRSScheduler.currentRetrievability(
                        stability: state.stability,
                        elapsedDays: elapsedDays,
                        parameters: trueParams
                    )
                    if rng.nextUnit() <= trueR {
                        let gDraw = rng.nextUnit()
                        rating = gDraw < 0.15 ? .hard : (gDraw > 0.82 ? .easy : .good)
                    } else {
                        rating = .again
                    }
                }

                let outcome = FSRSScheduler.schedule(
                    state: state,
                    rating: rating,
                    now: curDate,
                    parameters: trueParams
                )
                state = outcome.nextState

                let latencyMs = Int(1800 + rng.nextUnit() * 4800)
                logs.append(ReviewTrainingLogRecord(
                    cardID: cardID,
                    cardRevision: 1,
                    reviewedAt: curDate,
                    trainingMode: "activeRecall",
                    recalledSuccessfully: rating.isRecallSuccess,
                    hintLevelUsed: .none,
                    userRating: rating,
                    hadHandwrittenAttempt: (step % 2 == 0),
                    actualElapsedDays: elapsedDays,
                    scheduledNextDays: outcome.scheduledIntervalDays,
                    algorithmVersion: FSRSScheduler.algorithmVersion,
                    parameterVersion: trueParams.parameterVersion,
                    evaluatedDimension: .activeRecall,
                    recallLatencyMs: latencyMs,
                    isImplicitReview: false,
                    deckID: "default",
                    materialKind: .vocabulary
                ))
            }
        }
        return logs
    }

    // MARK: - 1. FSRS-6 21 参数恒等性、改进同日公式与手写主动提取加成

    func testFSRS621ParameterRetrievabilityIdentitySameDayFormulaAndHandwritingBonus() {
        XCTAssertEqual(FSRSParameters.default.weights.count, 21)

        // 对任意用户个性化遗忘曲线幂指数 w20，均严格满足 R(S, S) == 0.90
        for w20 in [0.10, 0.1542, 0.28, 0.50] {
            var weights = FSRSParameters.defaultFSRS6Weights
            weights[20] = w20
            let params = FSRSParameters(requestRetention: 0.88, weights: weights)
            let r = FSRSScheduler.currentRetrievability(stability: 14.0, elapsedDays: 14.0, parameters: params)
            XCTAssertEqual(r, 0.90, accuracy: 0.0001, "FSRS-6 在 t == S 处对任意 w20 均应满足 R == 0.90")
        }

        // 旧版 19 权重平滑迁移至 21 权重
        let migrated = FSRSParameters(requestRetention: 0.90, weights: FSRSParameters.legacyFSRS5Weights)
        XCTAssertEqual(migrated.weights.count, 21)

        // 同日复习改进公式：Good 复习不应倒退稳定性
        let t0 = Date(timeIntervalSince1970: 1_760_000_000)
        let first = FSRSScheduler.schedule(state: FSRSCardState(), rating: .good, now: t0)
        let sameDay = FSRSScheduler.schedule(state: first.nextState, rating: .good, now: t0.addingTimeInterval(3600 * 3))
        XCTAssertGreaterThanOrEqual(sameDay.nextState.stability, first.nextState.stability)

        // 独立无提示手写主动提取成功给予更高初始稳定性修正
        let plainOutcome = FSRSScheduler.schedule(state: FSRSCardState(), rating: .good, now: t0, handwrittenActiveBonus: false)
        let handwrittenOutcome = FSRSScheduler.schedule(state: FSRSCardState(), rating: .good, now: t0, handwrittenActiveBonus: true)
        XCTAssertGreaterThan(handwrittenOutcome.nextState.stability, plainOutcome.nextState.stability * 1.10)
    }

    // MARK: - 2. CI 红线：1,000 条日志端侧 FSRS-6 拟合 <= 200ms 且 LogLoss 严格优于固定 19 权重

    func testFSRS6PersonalAdamFit1000LogsUnder200msAndBeatsFixed19Weights() {
        let logs = generateSyntheticPersonalLogs(count: 1000)
        XCTAssertEqual(logs.count, 1000)

        let report = FSRS6Optimizer.fitPersonalParameters(logs: logs)

        print(String(
            format: "[M4-FSRS6-BENCH] logs=%d transitions=%d elapsed=%.2fms legacy19LogLoss=%.5f prior21LogLoss=%.5f fittedLogLoss=%.5f adopted=%@",
            report.sampleCount,
            report.evaluatedTransitions,
            report.elapsedMs,
            report.baselineFSRS5LogLoss,
            report.priorFSRS6LogLoss,
            report.fittedLogLoss,
            report.adoptedPersonalWeights ? "true" : "false"
        ))

        XCTAssertEqual(report.sampleCount, 1000)
        XCTAssertEqual(report.fittedParameters.weights.count, 21)
        XCTAssertLessThanOrEqual(
            report.elapsedMs,
            200.0,
            String(format: "CI 红线失败：1000 条日志 FSRS-6 端侧拟合耗时 %.2fms 超过 200ms 上限", report.elapsedMs)
        )
        XCTAssertLessThan(
            report.fittedLogLoss,
            report.baselineFSRS5LogLoss,
            "CI 红线失败：拟合后的 FSRS-6 21 参数 LogLoss 必须严格优于固定 19 权重基线"
        )
        XCTAssertTrue(report.adoptedPersonalWeights)

        // 校验初始稳定性单调与幂指数物理合法边界
        let w = report.fittedParameters.weights
        XCTAssertLessThanOrEqual(w[0], w[1] + 1e-9)
        XCTAssertLessThanOrEqual(w[1], w[2] + 1e-9)
        XCTAssertLessThanOrEqual(w[2], w[3] + 1e-9)
        XCTAssertGreaterThanOrEqual(w[20], 0.06)
        XCTAssertLessThanOrEqual(w[20], 0.75)
    }

    // MARK: - 3. 365 天轻量 Monte Carlo 帕累托耗时仿真（< 80ms，省时档明显省时，牌组/考期独立）

    func testPareto365DaySimulationUnder80msAndTimeSaverReduction() throws {
        // 混合正常净耗时与 > 30s 挂机离群样本，验证自动剔除离群挂机时间
        let cardID = UUID()
        let baseDate = Date(timeIntervalSince1970: 1_760_000_000)
        var logs: [ReviewTrainingLogRecord] = (0..<12).map { idx in
            ReviewTrainingLogRecord(
                cardID: cardID,
                cardRevision: 1,
                reviewedAt: baseDate.addingTimeInterval(Double(idx) * 3600),
                recalledSuccessfully: true,
                hintLevelUsed: .none,
                userRating: .good,
                hadHandwrittenAttempt: false,
                actualElapsedDays: 1,
                scheduledNextDays: 3,
                evaluatedDimension: .activeRecall,
                recallLatencyMs: 3600,
                materialKind: .vocabulary
            )
        }
        // 注入极端挂机 900s 离群样本（构造器自动清洗为 nil，不得拉高平均耗时；90s 级长推导卡则由 M5 按材料组 95 分位截尾保留）
        let outlierLog = ReviewTrainingLogRecord(
            cardID: cardID,
            cardRevision: 1,
            reviewedAt: baseDate.addingTimeInterval(50_000),
            recalledSuccessfully: true,
            hintLevelUsed: .none,
            userRating: .good,
            hadHandwrittenAttempt: false,
            actualElapsedDays: 1,
            scheduledNextDays: 3,
            evaluatedDimension: .activeRecall,
            recallLatencyMs: 900_000,
            materialKind: .vocabulary
        )
        XCTAssertNil(outlierLog.recallLatencyMs, "> 600s 极端挂机耗时必须自动剔除")
        logs.append(outlierLog)

        let meanSec = ParetoRetentionSimulator.estimateMeanSecondsPerReview(from: logs)
        XCTAssertEqual(meanSec, 3.6, accuracy: 0.15)

        let report = ParetoRetentionSimulator.simulate365Days(
            parameters: .default,
            dailyNewCards: 15,
            existingCardCount: 40,
            reviewLogs: logs,
            now: baseDate
        )
        let saver = try XCTUnwrap(report.point(for: .timeSaverLongTerm))
        let balanced = try XCTUnwrap(report.point(for: .balanced))
        let sprint = try XCTUnwrap(report.point(for: .examSprintCore))

        print(String(
            format: "[M4-PARETO-BENCH] elapsed=%.2fms saver83=%.2fmin(saving=%.1f%%) balanced87=%.2fmin sprint91=%.2fmin ref90=%.2fmin",
            report.elapsedMs,
            saver.estimatedDailyMinutes,
            saver.timeSavingRatioVs90Percent * 100.0,
            balanced.estimatedDailyMinutes,
            sprint.estimatedDailyMinutes,
            report.reference90DailyMinutes
        ))

        XCTAssertLessThanOrEqual(report.elapsedMs, 80.0, "365 天三档帕累托仿真耗时必须 <= 80ms")
        XCTAssertLessThan(saver.estimatedDailyMinutes, balanced.estimatedDailyMinutes)
        XCTAssertLessThan(balanced.estimatedDailyMinutes, sprint.estimatedDailyMinutes)
        XCTAssertGreaterThan(saver.timeSavingRatioVs90Percent, 0.18, "省时长期档（83%）较 90% 应显著压缩每日耗时")

        // 按牌组/考期独立留存率策略验证
        let manager = MemoryManager()
        let examIn14Days = baseDate.addingTimeInterval(14 * 86400.0)
        manager.setParetoPreset(.timeSaverLongTerm, forDeck: "longTermReading")
        manager.setParetoPreset(.balanced, forDeck: "ieltsSprint", examDate: examIn14Days)

        let longTermRet = manager.policy(for: "longTermReading").effectiveTargetRetention(asOf: baseDate)
        let sprintRet = manager.policy(for: "ieltsSprint").effectiveTargetRetention(asOf: baseDate)
        XCTAssertEqual(longTermRet, 0.83, accuracy: 0.001)
        XCTAssertGreaterThanOrEqual(sprintRet, 0.91, "考前 21 天内牌组应自动切换至冲刺核心留存率")
    }

    // MARK: - 4. ARTS 响应时延分位数融合 + 二键极简评级映射

    func testARTSLatencyQuantileOutlierFilteringAndBinaryReviewMapping() {
        let cardID = UUID()
        let t0 = Date(timeIntervalSince1970: 1_760_000_000)
        // 构造个人历史 20 条词汇净回忆分布：1500ms .. 5300ms
        let history: [ReviewTrainingLogRecord] = (0..<20).map { i in
            ReviewTrainingLogRecord(
                cardID: cardID,
                cardRevision: 1,
                reviewedAt: t0.addingTimeInterval(Double(i) * 60),
                recalledSuccessfully: true,
                hintLevelUsed: .none,
                userRating: .good,
                hadHandwrittenAttempt: false,
                actualElapsedDays: 2,
                scheduledNextDays: 5,
                evaluatedDimension: .activeRecall,
                recallLatencyMs: 1500 + i * 200,
                materialKind: .vocabulary
            )
        }

        // 1. 点「忘了」恒映射 .again
        let forgot = ARTSRatingMapper.mapBinaryOutcome(
            remembered: false,
            rawLatencyMs: 2200,
            hintLevelUsed: .none,
            hadHandwrittenAttempt: false,
            materialKind: .vocabulary,
            historyLogs: history
        )
        XCTAssertEqual(forgot.mappedRating, .again)

        // 2. 无提示秒答（低分位）-> .easy
        let fastEasy = ARTSRatingMapper.mapBinaryOutcome(
            remembered: true,
            rawLatencyMs: 1600,
            hintLevelUsed: .none,
            hadHandwrittenAttempt: false,
            materialKind: .vocabulary,
            historyLogs: history
        )
        XCTAssertEqual(fastEasy.mappedRating, .easy)

        // 3. 无提示正常提取（中位）-> .good
        let normalGood = ARTSRatingMapper.mapBinaryOutcome(
            remembered: true,
            rawLatencyMs: 3400,
            hintLevelUsed: .none,
            hadHandwrittenAttempt: false,
            materialKind: .vocabulary,
            historyLogs: history
        )
        XCTAssertEqual(normalGood.mappedRating, .good)

        // 4. 无提示但检索耗时极慢（高分位 >= 0.82）-> .hard
        let slowHard = ARTSRatingMapper.mapBinaryOutcome(
            remembered: true,
            rawLatencyMs: 7800,
            hintLevelUsed: .none,
            hadHandwrittenAttempt: false,
            materialKind: .vocabulary,
            historyLogs: history
        )
        XCTAssertEqual(slowHard.mappedRating, .hard)

        // 5. 借助深度提示即使很快也强制降为 .hard
        let hintedHard = ARTSRatingMapper.mapBinaryOutcome(
            remembered: true,
            rawLatencyMs: 1400,
            hintLevelUsed: .partialStructure,
            hadHandwrittenAttempt: false,
            materialKind: .vocabulary,
            historyLogs: history
        )
        XCTAssertEqual(hintedHard.mappedRating, .hard)

        // 6. 独立无提示手写默写中快完成 -> 授予手写主动提取加成并映射 .easy
        let handwrittenEasy = ARTSRatingMapper.mapBinaryOutcome(
            remembered: true,
            rawLatencyMs: 2800,
            hintLevelUsed: .none,
            hadHandwrittenAttempt: true,
            materialKind: .vocabulary,
            historyLogs: history
        )
        XCTAssertEqual(handwrittenEasy.mappedRating, .easy)
        XCTAssertTrue(handwrittenEasy.grantsHandwrittenActiveBonus)
    }

    // MARK: - 5. 确定性隐式复习双账本（词组→单词、兄弟卡分散、流畅阅读 0.15 保守巩固）

    func testDeterministicImplicitReviewDualLedgerAndSiblingBurying() throws {
        let manager = MemoryManager()
        manager.autoPersonalFitEnabled = false
        let t0 = Date(timeIntervalSince1970: 1_760_000_000)

        // 准备词组卡与已存在的组成单词卡
        let wordCard = manager.createCard(
            title: "account",
            promptText: "account",
            answerText: "考量；账户",
            materialKind: .vocabulary,
            targetDimension: .activeRecall
        )
        let phraseCard = manager.createCard(
            title: "take into account",
            promptText: "take into account",
            answerText: "将……纳入考量",
            materialKind: .vocabulary,
            targetDimension: .activeRecall
        )

        // 先让单词卡进入 .review 状态
        _ = manager.recordReview(cardID: wordCard.id, rating: .good, hintLevelUsed: .none, hadHandwrittenAttempt: false, now: t0)
        let wordSBefore = try XCTUnwrap(manager.cards.first(where: { $0.id == wordCard.id })?.fsrsState.stability)
        let explicitCountBefore = manager.reviewLogs.count

        // ① 复习词组卡成功 -> 自动向组成单词卡注入 0.25–0.40 折扣稳定性并记入独立隐式账本
        let t1 = t0.addingTimeInterval(2 * 86400.0)
        _ = manager.recordReview(cardID: phraseCard.id, rating: .good, hintLevelUsed: .none, hadHandwrittenAttempt: true, now: t1)

        let wordAfterPhrase = try XCTUnwrap(manager.cards.first(where: { $0.id == wordCard.id }))
        XCTAssertGreaterThan(wordAfterPhrase.fsrsState.stability, wordSBefore, "词组卡复习成功必须向已存在组成单词卡传导稳定性")
        XCTAssertEqual(wordAfterPhrase.implicitConsolidationCount, 1)
        XCTAssertEqual(manager.reviewLogs.count, explicitCountBefore + 1, "隐式传导绝不能向显式复习日志注水")
        XCTAssertTrue(manager.implicitLedger.contains { $0.channel == .phraseToWord && $0.targetCardID == wordCard.id && $0.discountFactor >= 0.25 && $0.discountFactor <= 0.40 })

        // ② 同文档自由遮挡兄弟卡同日自动分散（Sibling Burying）
        let mask1 = manager.createOcclusionMask(documentFingerprint: "doc_calc", pageIndex: 3, normalizedRect: (0.1, 0.2, 0.3, 0.1), label: "微积分基本定理左式", answerNote: "F(b)-F(a)")
        let mask2 = manager.createOcclusionMask(documentFingerprint: "doc_calc", pageIndex: 3, normalizedRect: (0.5, 0.2, 0.3, 0.1), label: "微积分基本定理右式", answerNote: "∫ f(x)dx")
        let card1ID = try XCTUnwrap(mask1.linkedCardID)
        let card2ID = try XCTUnwrap(mask2.linkedCardID)

        XCTAssertTrue(manager.dueCards(asOf: t1).contains { $0.id == card2ID })
        _ = manager.recordReview(cardID: card1ID, rating: .good, hintLevelUsed: .none, hadHandwrittenAttempt: false, now: t1)
        XCTAssertFalse(manager.dueCards(asOf: t1).contains { $0.id == card2ID }, "同文档遮挡兄弟卡今日必须自动分散隐藏")
        let card2NextDay = t1.addingTimeInterval(26 * 3600.0)
        XCTAssertTrue(manager.dueCards(asOf: card2NextDay).contains { $0.id == card2ID }, "兄弟卡次日应重新进入待复习队列")
        XCTAssertTrue(manager.implicitLedger.contains { $0.channel == .siblingBurying && $0.targetCardID == card2ID })

        // ③ 阅读态流畅停留未查词 -> 0.15 保守隐式巩固（不跳过已到期词，已查词不触发，24h 防重复）
        let fluentWord = manager.createCard(title: "entropy", promptText: "entropy", answerText: "熵", materialKind: .vocabulary)
        let lookedUpWord = manager.createCard(title: "enthalpy", promptText: "enthalpy", answerText: "焓", materialKind: .vocabulary)
        _ = manager.recordReview(cardID: fluentWord.id, rating: .good, hintLevelUsed: .none, hadHandwrittenAttempt: false, now: t0)
        _ = manager.recordReview(cardID: lookedUpWord.id, rating: .good, hintLevelUsed: .none, hadHandwrittenAttempt: false, now: t0)

        let dueDay = t0.addingTimeInterval(10 * 86400.0)
        let entropyBefore = try XCTUnwrap(manager.cards.first(where: { $0.id == fluentWord.id }))
        let enthalpyBefore = try XCTUnwrap(manager.cards.first(where: { $0.id == lookedUpWord.id }))
        XCTAssertLessThanOrEqual(entropyBefore.fsrsState.dueAt, dueDay)

        let exposed = manager.recordFluentReadingExposure(
            documentFingerprint: "doc_thermo",
            pageIndex: 1,
            visibleTokens: ["entropy", "enthalpy", "system"],
            lookedUpWords: ["enthalpy"],
            dwellSeconds: 12.0,
            now: dueDay
        )
        XCTAssertEqual(exposed.count, 1)
        XCTAssertEqual(exposed[0].targetCardID, fluentWord.id)
        XCTAssertEqual(exposed[0].discountFactor, 0.15, accuracy: 0.001)

        let entropyAfter = try XCTUnwrap(manager.cards.first(where: { $0.id == fluentWord.id }))
        let enthalpyAfter = try XCTUnwrap(manager.cards.first(where: { $0.id == lookedUpWord.id }))
        XCTAssertEqual(entropyAfter.fsrsState.stability, entropyBefore.fsrsState.stability * 1.15, accuracy: 0.001)
        XCTAssertEqual(enthalpyAfter.fsrsState.stability, enthalpyBefore.fsrsState.stability, accuracy: 0.001, "已查词不得触发流畅阅读隐式巩固")
        XCTAssertTrue(manager.dueCards(asOf: dueDay).contains { $0.id == fluentWord.id }, "隐式阅读巩固绝不直接跳过已到期卡片")

        // 24 小时内重复停留不得二次刷分
        let repeatExposure = manager.recordFluentReadingExposure(
            documentFingerprint: "doc_thermo",
            pageIndex: 1,
            visibleTokens: ["entropy"],
            lookedUpWords: [],
            dwellSeconds: 15.0,
            now: dueDay.addingTimeInterval(3600)
        )
        XCTAssertTrue(repeatExposure.isEmpty)

        // 能力评估严格忽略未显式练习的维度
        let dims = manager.evaluateAbilityDimensions()
        if case .unassessed = dims[.transfer] {} else {
            XCTFail("未显式训练的迁移维度必须保持未评估")
        }
    }

    // MARK: - 6. 开放格式导出（CSV / Anki TSV / 完整 FSRS-6 JSON 无损往返）

    func testOpenFormatExportersCSVAnkiTSVAndJSONRoundTrip() throws {
        let manager = MemoryManager()
        let card = manager.createCard(
            title: "stochastic, \"process\"",
            promptText: "定义随机过程",
            hints: ["概率空间族", "时间指标集"],
            answerText: "由指标集索引的一族随机变量\n常用于马尔可夫链",
            materialKind: .definition,
            deckID: "prob_theory"
        )
        _ = manager.recordBinaryReview(
            cardID: card.id,
            remembered: true,
            recallLatencyMs: 2400,
            hintLevelUsed: .none,
            hadHandwrittenAttempt: true
        )

        // 1. RFC 4180 CSV（含逗号与双引号转义）
        let csvData = try MemoryOpenExporter.exportData(cards: manager.cards, format: .csv)
        let csvText = try XCTUnwrap(String(data: csvData, encoding: .utf8))
        XCTAssertTrue(csvText.hasPrefix("id,deck_id,material_kind,title,"))
        XCTAssertTrue(csvText.contains("\"stochastic, \"\"process\"\"\""))

        // 2. Anki 兼容 TSV
        let tsvData = try MemoryOpenExporter.exportData(cards: manager.cards, format: .ankiTSV)
        let tsvText = try XCTUnwrap(String(data: tsvData, encoding: .utf8))
        XCTAssertTrue(tsvText.contains("#separator:tab"))
        XCTAssertTrue(tsvText.contains("\t"))
        XCTAssertTrue(tsvText.contains("deck::prob_theory"))

        // 3. 完整 JSON 快照无损解码往返
        let jsonData = try MemoryOpenExporter.exportData(
            cards: manager.cards,
            reviewLogs: manager.reviewLogs,
            implicitLedger: manager.implicitLedger,
            parameters: manager.parameters,
            format: .json
        )
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(MemoryOpenExportBundle.self, from: jsonData)
        XCTAssertEqual(decoded.algorithmVersion, "FSRS-6.0")
        XCTAssertEqual(decoded.parameters.weights.count, 21)
        XCTAssertEqual(decoded.cards.count, 1)
        XCTAssertEqual(decoded.reviewLogs.count, 1)
        XCTAssertEqual(decoded.reviewLogs[0].recallLatencyMs, 2400)
    }

    // MARK: - 7. 生产接线闭环：阅读态流畅停留自动触发隐式巩固（已查词排除）

    func testLiveWorkspaceFluentReadingDwellConsolidationExcludesLookedUpWords() async throws {
        let tmpDB = FileManager.default.temporaryDirectory
            .appendingPathComponent("yuewen_m4_live_dwell_\(UUID().uuidString).sqlite")
        let tmpAssets = FileManager.default.temporaryDirectory
            .appendingPathComponent("yuewen_m4_assets_\(UUID().uuidString)", isDirectory: true)
        let store = UserDatabaseStore(databaseURL: tmpDB)
        let model = PrototypeWorkspaceModel(
            databaseStore: store,
            assetsDirectory: tmpAssets,
            shouldLoadDefaults: false
        )
        model.memory.autoPersonalFitEnabled = false
        model.memory.memoryManager.autoPersonalFitEnabled = false

        let t0 = Date(timeIntervalSince1970: 1_760_000_000)
        let cardFluent = model.memory.memoryManager.createCard(
            title: "gradient",
            promptText: "gradient",
            answerText: "梯度",
            materialKind: .vocabulary
        )
        let cardLookedUp = model.memory.memoryManager.createCard(
            title: "manifold",
            promptText: "manifold",
            answerText: "流形",
            materialKind: .vocabulary
        )
        _ = model.memory.memoryManager.recordReview(cardID: cardFluent.id, rating: .good, hintLevelUsed: .none, hadHandwrittenAttempt: false, now: t0)
        _ = model.memory.memoryManager.recordReview(cardID: cardLookedUp.id, rating: .good, hintLevelUsed: .none, hadHandwrittenAttempt: false, now: t0)

        let fluentBefore = try XCTUnwrap(model.memory.memoryManager.cards.first(where: { $0.id == cardFluent.id })?.fsrsState.stability)
        let lookedUpBefore = try XCTUnwrap(model.memory.memoryManager.cards.first(where: { $0.id == cardLookedUp.id })?.fsrsState.stability)

        // 注入当前阅读页文本层，并模拟用户仅查了 "manifold" 未查 "gradient"
        let pageText = "The gradient vector field flows smoothly over the Riemannian manifold."
        let fullRange = UTF16Range(location: 0, length: (pageText as NSString).length)
        model.lookup.currentPageLayer = PageTextLayer(
            pageIndex: 0,
            sourceKind: .nativePDF,
            originalRuns: [
                OriginalTextRun(
                    pageIndex: 0,
                    text: pageText,
                    bounds: PDFPageRect(x: 40, y: 600, width: 420, height: 18),
                    readingRange: fullRange
                )
            ],
            readingText: pageText,
            normalizedText: pageText,
            mappingEntries: [NormalizedMappingEntry(normalizedRange: fullRange, readingRange: fullRange, isHyphenJoin: false)]
        )
        model.lookup.recordLookedUpTerm("manifold")

        let dueDay = t0.addingTimeInterval(10 * 86400.0)
        let entries = model.handleCompletedFluentPageDwell(pageIndex: 0, dwellSeconds: 14.0, now: dueDay)
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries[0].targetCardID, cardFluent.id)
        XCTAssertEqual(entries[0].discountFactor, 0.15, accuracy: 0.001)

        let fluentAfter = try XCTUnwrap(model.memory.memoryManager.cards.first(where: { $0.id == cardFluent.id })?.fsrsState.stability)
        let lookedUpAfter = try XCTUnwrap(model.memory.memoryManager.cards.first(where: { $0.id == cardLookedUp.id })?.fsrsState.stability)
        XCTAssertEqual(fluentAfter, fluentBefore * 1.15, accuracy: 0.001)
        XCTAssertEqual(lookedUpAfter, lookedUpBefore, accuracy: 0.001)

        await model.shutdownForTeardown()
        try? FileManager.default.removeItem(at: tmpDB)
        try? FileManager.default.removeItem(at: tmpAssets)
    }
}
