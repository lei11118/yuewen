import Dispatch
import Foundation
import os

/// M5 第 2 层：FSRS-6（21 参数）端侧个人参数拟合器（含扩展窗口时序验证 + 按自然日 Block Bootstrap 防过拟合门控）：
/// - 拟合目标向官方默认 21 参数 `w^0` 做 L2 先验收缩（绝不向 0 收缩）：
///   `L(w) = sum_i LogLoss_i(w) + (lambda / 2) * sum_k ((w_k - w^0_k) / sigma_k)^2`；
/// - 采用按卡片精确反向传播（Reverse-Mode Backprop Through Time）、24 字节纯标量 `HotEvent` 紧凑热路径
///   与 `DispatchQueue.concurrentPerform` 4 折并行验证，保证 1,000 条日志即使在 Debug 模拟器也稳定远低于 200ms CI 红线；
/// - 严格执行四重防过拟合门控：
///   1. 有效间隔转移数 `< 400` 或验证区（后 4 块）覆盖独立自然日数 `< 10` 天时，不拟合，沿用 `w^0`；
///   2. 剔除区间 `(prevReviewDate, curReviewDate)` 内存在 `stabilityAfter > stabilityBefore` 隐式传导的转移
///      （纯推迟展示的 `.siblingBurying` 不剔除）；
///   3. 5 折扩展窗口时序验证 + 按自然日 Block Bootstrap 95% 置信区间上界 `< 0` 方可采纳，采纳后以全量数据重拟合；
///   4. 惩罚强度 `lambda` 仅在训练前缀内部通过 75%/25% 时序留出选取，严禁窥探任何验证块。
public enum FSRS6Optimizer {
    public static let minimumEvaluatedTransitions: Int = 400
    public static let minimumValidationDistinctDays: Int = 10
    public static let refitGrowthRatioThreshold: Double = 1.20
    public static let expandingWindowBlockCount: Int = 5
    public static let bootstrapResampleCount: Int = 2000

    public struct OptimizationReport: Equatable, Sendable {
        public let fittedParameters: FSRSParameters
        public let sampleCount: Int
        public let evaluatedTransitions: Int
        public let excludedImplicitTransitions: Int
        public let validationDistinctDays: Int
        public let baselineFSRS5LogLoss: Double
        public let priorFSRS6LogLoss: Double
        public let fittedLogLoss: Double
        public let cvMeanDeltaLogLoss: Double?
        public let bootstrapCIUpperBound: Double?
        public let selectedLambda: Double?
        public let elapsedMs: Double
        public let adoptedPersonalWeights: Bool
        /// 实际参与训练集与验证集的有效转移原始日志 ID 集合（便于自动化测试审计隐式样本剔除边界）。
        public let evaluatedTransitionLogIDs: Set<UUID>

        public init(
            fittedParameters: FSRSParameters,
            sampleCount: Int,
            evaluatedTransitions: Int,
            excludedImplicitTransitions: Int = 0,
            validationDistinctDays: Int = 0,
            baselineFSRS5LogLoss: Double,
            priorFSRS6LogLoss: Double,
            fittedLogLoss: Double,
            cvMeanDeltaLogLoss: Double? = nil,
            bootstrapCIUpperBound: Double? = nil,
            selectedLambda: Double? = nil,
            elapsedMs: Double,
            adoptedPersonalWeights: Bool,
            evaluatedTransitionLogIDs: Set<UUID> = []
        ) {
            self.fittedParameters = fittedParameters
            self.sampleCount = sampleCount
            self.evaluatedTransitions = evaluatedTransitions
            self.excludedImplicitTransitions = excludedImplicitTransitions
            self.validationDistinctDays = validationDistinctDays
            self.baselineFSRS5LogLoss = baselineFSRS5LogLoss
            self.priorFSRS6LogLoss = priorFSRS6LogLoss
            self.fittedLogLoss = fittedLogLoss
            self.cvMeanDeltaLogLoss = cvMeanDeltaLogLoss
            self.bootstrapCIUpperBound = bootstrapCIUpperBound
            self.selectedLambda = selectedLambda
            self.elapsedMs = elapsedMs
            self.adoptedPersonalWeights = adoptedPersonalWeights
            self.evaluatedTransitionLogIDs = evaluatedTransitionLogIDs
        }
    }

    /// 紧凑复习事件元数据（含日志 ID、时间戳、近因权重、二键合成标记与隐式剔除状态）。
    public struct CompactReviewEvent: Sendable {
        public let logID: UUID
        public let cardIndex: Int
        public let elapsedDays: Double
        public let ratingRaw: Int
        public let recalled: Double
        public let recencyWeight: Double
        public let isFirstForCard: Bool
        public let reviewedAt: Date
        public let calendarDayKey: Int
        public let isExcludedByImplicitConsolidation: Bool
        public let isBinarySynthesized: Bool

        public var isValidEvaluatedTransition: Bool {
            !isFirstForCard && elapsedDays > 0.001 && !isExcludedByImplicitConsolidation
        }
    }

    /// 32 字节纯标量热路径事件（消除 Debug `-Onone` 下每步拷贝 `UUID`/`Date` 的开销，内嵌近因权重）。
    private struct HotEvent: Sendable {
        let elapsedDays: Double
        let recalled: Double
        let recencyWeight: Double
        let ratingRaw: Int32
        let calendarDayKey: Int32
        let isValid: Bool
    }

    public struct CompactDataset: Sendable {
        public let events: [CompactReviewEvent]
        public let cardCount: Int
        /// 每张卡片在 `events` 中的连续半开区间 `[cardRanges[c].lowerBound, cardRanges[c].upperBound)`。
        public let cardRanges: [Range<Int>]
        public let maxCardLength: Int
        public let excludedImplicitTransitions: Int
    }

    /// 参数物理合法边界（FSRS-6 21 参数安全盒约束，参考官方 `fsrs-rs` 边界定义）。
    private static let lowerBounds: [Double] = [
        0.05, 0.10, 0.25, 0.50,
        1.00, 0.05, 0.05, 0.00,
        0.00, 0.00, 0.05,
        0.05, 0.01, 0.01, 0.00,
        0.10, 1.00,
        0.00, 0.00, 0.00,
        0.06
    ]

    private static let upperBounds: [Double] = [
        20.0, 35.0, 60.0, 120.0,
        10.0, 4.00, 6.00, 0.75,
        4.50, 0.80, 3.50,
        5.00, 0.80, 0.80, 4.00,
        1.00, 6.00,
        2.00, 2.00, 0.80,
        0.75
    ]

    /// 各参数的先验标准差尺度 `sigma_k`：
    /// - 取值参考官方 `fsrs-rs` / `fsrs-optimizer` 公开 FSRS-6 跨用户参数后验分散量级：
    ///   - `w[0..3]`（初始稳定性 Again/Hard/Good/Easy）：随量级递增 `[0.60, 1.40, 2.80, 8.00]`；
    ///   - `w[4..7]`（初始难度与均值回归）：`[1.40, 0.55, 1.10, 0.15]`；
    ///   - `w[8..10]`（成功复习稳定性增长指数）：`[0.70, 0.18, 0.50]`；
    ///   - `w[11..14]`（遗忘后稳定性重算）：`[0.80, 0.16, 0.16, 0.80]`；
    ///   - `w[15..16]`（Hard/Easy 乘子）：`[0.25, 0.90]`；
    ///   - `w[17..19]`（同日短时复习公式）：`[0.35, 0.35, 0.18]`；
    ///   - `w[20]`（独立遗忘曲线幂指数）：`0.12`。
    private static let priorScales: [Double] = [
        0.60, 1.40, 2.80, 8.00,
        1.40, 0.55, 1.10, 0.15,
        0.70, 0.18, 0.50,
        0.80, 0.16, 0.16, 0.80,
        0.25, 0.90,
        0.35, 0.35, 0.18,
        0.12
    ]

    /// 供训练折内部选择的候选 L2 强度网格（永不触碰验证折）。
    private static let candidateLambdas: [Double] = [8.0, 16.0]
    private static let fallbackLambda: Double = 12.0

    /// 判定是否满足重拟合触发频率规则：有效转移数 `>= 400` 且较上次尝试增长 `>= 20%`。
    public static func shouldAttemptRefit(
        currentValidTransitions: Int,
        lastAttemptValidTransitions: Int
    ) -> Bool {
        guard currentValidTransitions >= minimumEvaluatedTransitions else { return false }
        if lastAttemptValidTransitions <= 0 { return true }
        return Double(currentValidTransitions) >= Double(lastAttemptValidTransitions) * refitGrowthRatioThreshold
    }

    /// 统计有效转移数（剔除隐式日志与被真实隐式稳定性传导污染的区间）。
    public static func countValidTransitions(
        from logs: [ReviewTrainingLogRecord],
        implicitLedger: [ImplicitReviewLedgerEntry] = [],
        calendar: Calendar = .current
    ) -> Int {
        let dataset = buildDataset(from: logs, implicitLedger: implicitLedger, calendar: calendar)
        var count = 0
        for ev in dataset.events where ev.isValidEvaluatedTransition {
            count += 1
        }
        return count
    }

    /// 兼容旧版调用签名的紧凑数据集构建器。
    public static func buildCompactDataset(
        from logs: [ReviewTrainingLogRecord],
        implicitLedger: [ImplicitReviewLedgerEntry] = [],
        referenceDate: Date? = nil,
        calendar: Calendar = .current
    ) -> (events: [CompactReviewEvent], cardCount: Int) {
        let ds = buildDataset(from: logs, implicitLedger: implicitLedger, referenceDate: referenceDate, calendar: calendar)
        return (ds.events, ds.cardCount)
    }

    /// 按本地时区自然日计算稳定整数键 `YYYYMMDD`（修复旧版按 UTC 硬除 86400 导致东八区早 07:55/08:05 被拆日的问题）。
    @inline(__always)
    public static func localCalendarDayKey(for date: Date, calendar: Calendar = .current) -> Int {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        return (comps.year ?? 1970) * 10_000 + (comps.month ?? 1) * 100 + (comps.day ?? 1)
    }

    /// 构建按卡片时序分组的紧凑复习数据集，并依据隐式账本精确标记受稳定性传导污染的转移区间。
    public static func buildDataset(
        from logs: [ReviewTrainingLogRecord],
        implicitLedger: [ImplicitReviewLedgerEntry] = [],
        referenceDate: Date? = nil,
        calendar: Calendar = .current
    ) -> CompactDataset {
        let explicit = logs.filter { !$0.isImplicitReview }
        guard !explicit.isEmpty else {
            return CompactDataset(events: [], cardCount: 0, cardRanges: [], maxCardLength: 0, excludedImplicitTransitions: 0)
        }

        // 仅收录实际改变了稳定性（stabilityAfter > stabilityBefore）的隐式传导时间戳；
        // 纯推迟展示的 `.siblingBurying`（stabilityAfter == stabilityBefore）绝不触发剔除。
        var implicitTimestampsByCard: [UUID: [TimeInterval]] = [:]
        for entry in implicitLedger where entry.stabilityAfter > entry.stabilityBefore + 1e-9 {
            implicitTimestampsByCard[entry.targetCardID, default: []].append(entry.timestamp.timeIntervalSince1970)
        }
        for cardID in implicitTimestampsByCard.keys {
            implicitTimestampsByCard[cardID]?.sort()
        }

        let latestDate = referenceDate ?? explicit.map(\.reviewedAt).max() ?? Date()
        var grouped: [UUID: [ReviewTrainingLogRecord]] = [:]
        grouped.reserveCapacity(max(16, explicit.count / 4))
        for log in explicit {
            grouped[log.cardID, default: []].append(log)
        }

        let sortedCardEntries = grouped.sorted { lhs, rhs in
            let lFirst = lhs.value.map(\.reviewedAt).min() ?? .distantPast
            let rFirst = rhs.value.map(\.reviewedAt).min() ?? .distantPast
            if lFirst != rFirst { return lFirst < rFirst }
            return lhs.key.uuidString < rhs.key.uuidString
        }

        var events: [CompactReviewEvent] = []
        events.reserveCapacity(explicit.count)
        var cardRanges: [Range<Int>] = []
        cardRanges.reserveCapacity(sortedCardEntries.count)
        var maxCardLen = 0
        var excludedCount = 0

        for (cardIdx, pair) in sortedCardEntries.enumerated() {
            let cardID = pair.key
            let sorted = pair.value.sorted { lhs, rhs in
                if lhs.reviewedAt != rhs.reviewedAt { return lhs.reviewedAt < rhs.reviewedAt }
                return lhs.id.uuidString < rhs.id.uuidString
            }
            let implicitTimes = implicitTimestampsByCard[cardID]
            let rangeStart = events.count
            var prevDate: Date?

            for (idx, item) in sorted.enumerated() {
                let elapsed: Double
                let isExcludedByImplicit: Bool
                if idx == 0 {
                    elapsed = 0.0
                    isExcludedByImplicit = false
                } else {
                    if item.actualElapsedDays > 0.0 {
                        elapsed = item.actualElapsedDays
                    } else if let prev = prevDate {
                        elapsed = max(0.0, item.reviewedAt.timeIntervalSince(prev) / 86400.0)
                    } else {
                        elapsed = 1.0
                    }

                    if let prev = prevDate, let impTimes = implicitTimes, !impTimes.isEmpty {
                        let lo = prev.timeIntervalSince1970
                        let hi = item.reviewedAt.timeIntervalSince1970
                        isExcludedByImplicit = hasTimestampStrictlyBetween(impTimes, lower: lo, upper: hi)
                    } else {
                        isExcludedByImplicit = false
                    }
                    if isExcludedByImplicit && elapsed > 0.001 {
                        excludedCount += 1
                    }
                }
                prevDate = item.reviewedAt

                let ageDays = max(0.0, latestDate.timeIntervalSince(item.reviewedAt) / 86400.0)
                let recency = 0.55 + 0.45 * exp(-ageDays / 180.0)
                let dayKey = localCalendarDayKey(for: item.reviewedAt, calendar: calendar)

                events.append(CompactReviewEvent(
                    logID: item.id,
                    cardIndex: cardIdx,
                    elapsedDays: elapsed,
                    ratingRaw: item.userRating.rawValue,
                    recalled: item.recalledSuccessfully ? 1.0 : 0.0,
                    recencyWeight: recency,
                    isFirstForCard: idx == 0,
                    reviewedAt: item.reviewedAt,
                    calendarDayKey: dayKey,
                    isExcludedByImplicitConsolidation: isExcludedByImplicit,
                    isBinarySynthesized: item.isBinarySynthesizedRating
                ))
            }
            let len = events.count - rangeStart
            if len > maxCardLen { maxCardLen = len }
            cardRanges.append(rangeStart..<events.count)
        }

        return CompactDataset(
            events: events,
            cardCount: sortedCardEntries.count,
            cardRanges: cardRanges,
            maxCardLength: max(1, maxCardLen),
            excludedImplicitTransitions: excludedCount
        )
    }

    /// 评估指定 21 参数权重在数据集所有有效转移上的平均二元交叉熵 LogLoss。
    public static func evaluateWeightedLogLoss(
        weights w: [Double],
        events: [CompactReviewEvent],
        cardCount: Int
    ) -> (logLoss: Double, evaluatedCount: Int) {
        guard cardCount > 0, !events.isEmpty else { return (0.0, 0) }
        var stabilities = [Double](repeating: 0.0, count: cardCount)
        var difficulties = [Double](repeating: 5.0, count: cardCount)
        var lossSum = 0.0
        var evaluated = 0

        let w0 = w[0], w1 = w[1], w2 = w[2], w3 = w[3]
        let w4 = w[4], w5 = w[5], w6 = w[6], w7 = w[7]
        let w8 = w[8], w9 = w[9], w10 = w[10]
        let w11 = w[11], w12 = w[12], w13 = w[13], w14 = w[14]
        let w15 = w[15], w16 = w[16]
        let w17 = w[17], w18 = w[18], w19 = w[19], w20 = w[20]

        let decay = -max(0.05, min(0.85, w20))
        let factor = pow(0.9, 1.0 / decay) - 1.0
        let d0Easy = min(10.0, max(1.0, w4 - exp(w5 * 3.0) + 1.0))
        let expW8 = exp(w8)

        events.withUnsafeBufferPointer { evBuf in
            stabilities.withUnsafeMutableBufferPointer { sBuf in
                difficulties.withUnsafeMutableBufferPointer { dBuf in
                    guard let evPtr = evBuf.baseAddress,
                          let sPtr = sBuf.baseAddress,
                          let dPtr = dBuf.baseAddress else { return }
                    let n = evBuf.count
                    for idx in 0..<n {
                        let ev = evPtr[idx]
                        let cid = ev.cardIndex
                        let g = Double(ev.ratingRaw)

                        if ev.isFirstForCard || sPtr[cid] <= 0.0 {
                            let s0: Double
                            switch ev.ratingRaw {
                            case 1: s0 = w0
                            case 2: s0 = w1
                            case 3: s0 = w2
                            default: s0 = w3
                            }
                            sPtr[cid] = max(0.05, s0)
                            dPtr[cid] = min(10.0, max(1.0, w4 - exp(w5 * (g - 1.0)) + 1.0))
                            continue
                        }

                        let curS = sPtr[cid]
                        let curD = dPtr[cid]
                        let t = max(0.0, ev.elapsedDays)
                        let r = pow(1.0 + factor * t / curS, decay)

                        if ev.isValidEvaluatedTransition {
                            let p = min(1.0 - 1e-6, max(1e-6, r))
                            lossSum += -(ev.recalled * log(p) + (1.0 - ev.recalled) * log(1.0 - p))
                            evaluated += 1
                        }

                        let delta = -w6 * (g - 3.0)
                        let damped = curD + delta * ((10.0 - curD) / 9.0)
                        let nextD = min(10.0, max(1.0, w7 * d0Easy + (1.0 - w7) * damped))

                        let nextS: Double
                        if t < 1.0 {
                            let sameDay = exp(w17 * (g - 3.0 + w18)) * pow(max(0.05, curS), -w19)
                            nextS = ev.ratingRaw >= 3 ? max(curS, curS * max(1.0, sameDay)) : max(0.05, curS * sameDay)
                        } else if ev.ratingRaw == 1 {
                            let forgetS = w11
                                * pow(nextD, -w12)
                                * max(0.01, pow(curS + 1.0, w13) - 1.0)
                                * exp(w14 * (1.0 - r))
                            nextS = max(0.05, min(curS, forgetS))
                        } else {
                            let hardP = ev.ratingRaw == 2 ? w15 : 1.0
                            let easyB = ev.ratingRaw == 4 ? w16 : 1.0
                            let growth = 1.0
                                + expW8
                                * (11.0 - nextD)
                                * pow(max(0.05, curS), -w9)
                                * (exp(w10 * (1.0 - r)) - 1.0)
                                * hardP
                                * easyB
                            nextS = max(0.05, curS * max(1.0, growth))
                        }

                        sPtr[cid] = nextS
                        dPtr[cid] = nextD
                    }
                }
            }
        }

        return (evaluated > 0 ? lossSum / Double(evaluated) : 0.0, evaluated)
    }

    // MARK: - 主入口：M5 防过拟合门控 FSRS-6 个人参数拟合

    private struct FoldResult: Sendable {
        var dayDeltas: [(day: Int, delta: Double)] = []
        var selectedLambda: Double = FSRS6Optimizer.fallbackLambda
        var weights: [Double] = FSRSParameters.defaultFSRS6Weights
    }

    public static func fitPersonalParameters(
        logs: [ReviewTrainingLogRecord],
        implicitLedger: [ImplicitReviewLedgerEntry] = [],
        initialParameters: FSRSParameters = .default,
        maxIterations: Int = 18,
        learningRate: Double = 0.14,
        referenceDate: Date? = nil,
        calendar: Calendar = .current
    ) -> OptimizationReport {
        let tStart = CFAbsoluteTimeGetCurrent()
        let prior = FSRSParameters.defaultFSRS6Weights
        let dataset = buildDataset(
            from: logs,
            implicitLedger: implicitLedger,
            referenceDate: referenceDate,
            calendar: calendar
        )

        let defaultFallbackParams = FSRSParameters(
            requestRetention: initialParameters.requestRetention,
            maximumIntervalDays: initialParameters.maximumIntervalDays,
            weights: prior,
            parameterVersion: FSRSParameters.default.parameterVersion
        )

        // 构建 32 字节纯标量 HotEvent 数组：
        // - 真实接入近因权重 recencyWeight；
        // - 对二键 ARTS 合成评级（isBinarySynthesized && recalled == 1.0）统一视作等效 .good(3)，
        //   解耦人工分位阈值与 w[15]/w[16] 拟合，彻底消除自激偏移。
        let hotEvents: [HotEvent] = dataset.events.map { ev in
            let effectiveRating: Int32 = (ev.isBinarySynthesized && ev.recalled >= 0.5) ? 3 : Int32(ev.ratingRaw)
            return HotEvent(
                elapsedDays: ev.elapsedDays,
                recalled: ev.recalled,
                recencyWeight: ev.recencyWeight,
                ratingRaw: effectiveRating,
                calendarDayKey: Int32(ev.calendarDayKey),
                isValid: ev.isValidEvaluatedTransition
            )
        }
        let cardRanges = dataset.cardRanges
        let maxCardLength = dataset.maxCardLength

        var priorPerEvent = [Double](repeating: 0.0, count: hotEvents.count)
        evaluatePerEventLogLosses(weights: prior, hotEvents: hotEvents, cardRanges: cardRanges, into: &priorPerEvent)

        var baselinePerEvent = [Double](repeating: 0.0, count: hotEvents.count)
        evaluatePerEventLogLosses(
            weights: FSRSParameters.legacyFSRS5Baseline.weights,
            hotEvents: hotEvents,
            cardRanges: cardRanges,
            into: &baselinePerEvent
        )

        var validIndices: [Int] = []
        validIndices.reserveCapacity(hotEvents.count)
        var priorLossSum = 0.0
        var baselineLossSum = 0.0
        for idx in hotEvents.indices where hotEvents[idx].isValid {
            validIndices.append(idx)
            priorLossSum += priorPerEvent[idx]
            baselineLossSum += baselinePerEvent[idx]
        }
        let validCount = validIndices.count
        let priorMeanLoss = validCount > 0 ? (priorLossSum / Double(validCount)) : 0.0
        let baselineMeanLoss = validCount > 0 ? (baselineLossSum / Double(validCount)) : 0.0

        // 门控 1：有效间隔转移数 < 400 -> 不拟合，沿用 w^0
        guard validCount >= minimumEvaluatedTransitions else {
            let elapsedMs = (CFAbsoluteTimeGetCurrent() - tStart) * 1000.0
            return OptimizationReport(
                fittedParameters: defaultFallbackParams,
                sampleCount: dataset.events.count,
                evaluatedTransitions: validCount,
                excludedImplicitTransitions: dataset.excludedImplicitTransitions,
                validationDistinctDays: 0,
                baselineFSRS5LogLoss: baselineMeanLoss,
                priorFSRS6LogLoss: priorMeanLoss,
                fittedLogLoss: priorMeanLoss,
                elapsedMs: elapsedMs,
                adoptedPersonalWeights: false,
                evaluatedTransitionLogIDs: Set(validIndices.map { dataset.events[$0].logID })
            )
        }

        validIndices.sort { lhs, rhs in
            let lEv = dataset.events[lhs]
            let rEv = dataset.events[rhs]
            if lEv.reviewedAt != rEv.reviewedAt { return lEv.reviewedAt < rEv.reviewedAt }
            if lEv.cardIndex != rEv.cardIndex { return lEv.cardIndex < rEv.cardIndex }
            return lhs < rhs
        }

        // 按 reviewedAt 升序切成 5 个等量时间块（blocks[0...4]）
        var blocks = [[Int]](repeating: [], count: expandingWindowBlockCount)
        for (pos, evIdx) in validIndices.enumerated() {
            let blockIdx = min(expandingWindowBlockCount - 1, (pos * expandingWindowBlockCount) / validCount)
            blocks[blockIdx].append(evIdx)
        }

        // 门控 2：验证区（后 4 块 blocks[1...4]）覆盖独立自然日数 < 10 天 -> 不拟合，沿用 w^0
        var validationDaySet = Set<Int>()
        for b in 1..<expandingWindowBlockCount {
            for evIdx in blocks[b] {
                validationDaySet.insert(Int(hotEvents[evIdx].calendarDayKey))
            }
        }
        let distinctValidationDays = validationDaySet.count
        guard distinctValidationDays >= minimumValidationDistinctDays else {
            let elapsedMs = (CFAbsoluteTimeGetCurrent() - tStart) * 1000.0
            return OptimizationReport(
                fittedParameters: defaultFallbackParams,
                sampleCount: dataset.events.count,
                evaluatedTransitions: validCount,
                excludedImplicitTransitions: dataset.excludedImplicitTransitions,
                validationDistinctDays: distinctValidationDays,
                baselineFSRS5LogLoss: baselineMeanLoss,
                priorFSRS6LogLoss: priorMeanLoss,
                fittedLogLoss: priorMeanLoss,
                elapsedMs: elapsedMs,
                adoptedPersonalWeights: false,
                evaluatedTransitionLogIDs: Set(validIndices.map { dataset.events[$0].logID })
            )
        }

        // 3. 4 折扩展窗口时序验证并发执行（k = 1...4 相互完全独立，结果按折序确定性归并）
        let clampedIters = max(10, min(32, maxIterations))
        let immutableBlocks = blocks
        let immutablePrior = priorPerEvent
        let foldResultsLock = OSAllocatedUnfairLock<[FoldResult]>(
            initialState: [FoldResult](repeating: FoldResult(), count: expandingWindowBlockCount - 1)
        )

        DispatchQueue.concurrentPerform(iterations: expandingWindowBlockCount - 1) { foldOffset in
            let k = foldOffset + 1
            var trainPrefix: [Int] = []
            var totalTrain = 0
            for b in 0..<k { totalTrain += immutableBlocks[b].count }
            trainPrefix.reserveCapacity(totalTrain)
            for b in 0..<k { trainPrefix.append(contentsOf: immutableBlocks[b]) }

            var localMask = [Bool](repeating: false, count: hotEvents.count)
            var localSpans: [CardActiveSpan] = []
            localSpans.reserveCapacity(cardRanges.count)
            var localTrace = [BackwardStepTrace](repeating: .zero, count: maxCardLength + 1)
            var localLosses = [Double](repeating: 0.0, count: hotEvents.count)

            // 仅在各折训练前缀内部做 75%/25% 时序留出选取 lambda（绝对零验证块泄漏）
            let chosenLam: Double
            if (k == 2 || k == 4) && trainPrefix.count >= 160 {
                chosenLam = selectLambdaInsideTrainPrefix(
                    hotEvents: hotEvents,
                    cardRanges: cardRanges,
                    orderedTrainIndices: trainPrefix,
                    activeMask: &localMask,
                    cardSpans: &localSpans,
                    traceScratch: &localTrace,
                    lossScratch: &localLosses,
                    learningRate: learningRate
                )
            } else {
                chosenLam = fallbackLambda
            }

            buildActiveMaskAndSpans(
                cardRanges: cardRanges,
                indices: trainPrefix,
                activeMask: &localMask,
                cardSpans: &localSpans
            )
            // 分阶段预估初始稳定性 w[0..3]（严格仅用当前折训练前缀，零验证集泄漏）
            let stagedInitW = preEstimateInitialStabilities(
                hotEvents: hotEvents,
                activeMask: localMask,
                cardSpans: localSpans,
                l2Lambda: chosenLam
            )
            let foldWeights = runAnalyticAdam(
                hotEvents: hotEvents,
                activeMask: localMask,
                cardSpans: localSpans,
                l2Lambda: chosenLam,
                maxIterations: clampedIters,
                learningRate: learningRate,
                initialWeights: stagedInitW,
                traceScratch: &localTrace
            )

            evaluatePerEventLogLosses(weights: foldWeights, hotEvents: hotEvents, cardRanges: cardRanges, into: &localLosses)
            var deltas: [(day: Int, delta: Double)] = []
            deltas.reserveCapacity(immutableBlocks[k].count)
            for evIdx in immutableBlocks[k] {
                deltas.append((Int(hotEvents[evIdx].calendarDayKey), localLosses[evIdx] - immutablePrior[evIdx]))
            }

            let foldResult = FoldResult(dayDeltas: deltas, selectedLambda: chosenLam, weights: foldWeights)
            foldResultsLock.withLock { box in
                box[foldOffset] = foldResult
            }
        }

        let foldResults = foldResultsLock.withLock { $0 }
        var dayDeltaSums: [Int: Double] = [:]
        var dayDeltaCounts: [Int: Int] = [:]
        var totalDeltaSum = 0.0
        var totalDeltaCount = 0
        for result in foldResults {
            for (dayKey, delta) in result.dayDeltas {
                dayDeltaSums[dayKey, default: 0.0] += delta
                dayDeltaCounts[dayKey, default: 0] += 1
                totalDeltaSum += delta
                totalDeltaCount += 1
            }
        }
        let finalLambda = foldResults.last?.selectedLambda ?? fallbackLambda
        let warmStartWeights = foldResults.last?.weights ?? prior
        let cvMeanDelta = totalDeltaCount > 0 ? (totalDeltaSum / Double(totalDeltaCount)) : 0.0

        // 4. 合并后 4 块的 Delta_i，按自然日做 Block Bootstrap，仅当 95% CI 上界 < 0 才采纳
        let sortedDays = dayDeltaSums.keys.sorted()
        let dayBuckets: [(sum: Double, count: Int)] = sortedDays.map { day in
            (dayDeltaSums[day] ?? 0.0, dayDeltaCounts[day] ?? 0)
        }
        let upperBound95 = calendarDayBlockBootstrapUpper95(dayBuckets: dayBuckets)
        let evaluatedLogIDs = Set(validIndices.map { dataset.events[$0].logID })

        guard upperBound95 < 0.0 else {
            let elapsedMs = (CFAbsoluteTimeGetCurrent() - tStart) * 1000.0
            return OptimizationReport(
                fittedParameters: defaultFallbackParams,
                sampleCount: dataset.events.count,
                evaluatedTransitions: validCount,
                excludedImplicitTransitions: dataset.excludedImplicitTransitions,
                validationDistinctDays: distinctValidationDays,
                baselineFSRS5LogLoss: baselineMeanLoss,
                priorFSRS6LogLoss: priorMeanLoss,
                fittedLogLoss: priorMeanLoss,
                cvMeanDeltaLogLoss: cvMeanDelta,
                bootstrapCIUpperBound: upperBound95,
                elapsedMs: elapsedMs,
                adoptedPersonalWeights: false,
                evaluatedTransitionLogIDs: evaluatedLogIDs
            )
        }

        // 5. 通过门控：沿用严格在训练区内选定的 lambda，使用全部可用有效转移重拟合
        var fullMask = [Bool](repeating: false, count: hotEvents.count)
        var fullSpans: [CardActiveSpan] = []
        fullSpans.reserveCapacity(cardRanges.count)
        var fullTrace = [BackwardStepTrace](repeating: .zero, count: maxCardLength + 1)
        var finalLosses = [Double](repeating: 0.0, count: hotEvents.count)

        buildActiveMaskAndSpans(
            cardRanges: cardRanges,
            indices: validIndices,
            activeMask: &fullMask,
            cardSpans: &fullSpans
        )
        let finalWeights = runAnalyticAdam(
            hotEvents: hotEvents,
            activeMask: fullMask,
            cardSpans: fullSpans,
            l2Lambda: finalLambda,
            maxIterations: max(10, clampedIters / 2 + 3),
            learningRate: learningRate * 0.72,
            initialWeights: warmStartWeights,
            traceScratch: &fullTrace
        )
        evaluatePerEventLogLosses(weights: finalWeights, hotEvents: hotEvents, cardRanges: cardRanges, into: &finalLosses)
        var finalSum = 0.0
        for evIdx in validIndices { finalSum += finalLosses[evIdx] }
        let finalMeanLoss = validCount > 0 ? (finalSum / Double(validCount)) : priorMeanLoss

        let adoptFinal = finalMeanLoss < priorMeanLoss - 1e-5
        let elapsedMs = (CFAbsoluteTimeGetCurrent() - tStart) * 1000.0
        if adoptFinal {
            let fittedParams = FSRSParameters(
                requestRetention: initialParameters.requestRetention,
                maximumIntervalDays: initialParameters.maximumIntervalDays,
                weights: finalWeights,
                parameterVersion: "fsrs6-personal-n\(validCount)"
            )
            return OptimizationReport(
                fittedParameters: fittedParams,
                sampleCount: dataset.events.count,
                evaluatedTransitions: validCount,
                excludedImplicitTransitions: dataset.excludedImplicitTransitions,
                validationDistinctDays: distinctValidationDays,
                baselineFSRS5LogLoss: baselineMeanLoss,
                priorFSRS6LogLoss: priorMeanLoss,
                fittedLogLoss: finalMeanLoss,
                cvMeanDeltaLogLoss: cvMeanDelta,
                bootstrapCIUpperBound: upperBound95,
                selectedLambda: finalLambda,
                elapsedMs: elapsedMs,
                adoptedPersonalWeights: true,
                evaluatedTransitionLogIDs: evaluatedLogIDs
            )
        } else {
            return OptimizationReport(
                fittedParameters: defaultFallbackParams,
                sampleCount: dataset.events.count,
                evaluatedTransitions: validCount,
                excludedImplicitTransitions: dataset.excludedImplicitTransitions,
                validationDistinctDays: distinctValidationDays,
                baselineFSRS5LogLoss: baselineMeanLoss,
                priorFSRS6LogLoss: priorMeanLoss,
                fittedLogLoss: priorMeanLoss,
                cvMeanDeltaLogLoss: cvMeanDelta,
                bootstrapCIUpperBound: upperBound95,
                selectedLambda: finalLambda,
                elapsedMs: elapsedMs,
                adoptedPersonalWeights: false,
                evaluatedTransitionLogIDs: evaluatedLogIDs
            )
        }
    }

    // MARK: - 精确反向传播（Reverse-Mode AD）与指针热路径

    private enum StepMode: UInt8 {
        case initial = 0
        case sameDayPass = 1
        case sameDayFail = 2
        case forget = 3
        case recall = 4
    }

    private struct CardActiveSpan {
        let start: Int
        let lastActive: Int
    }

    private struct BackwardStepTrace {
        var mode: StepMode
        var ratingRaw: Int32
        var elapsedDays: Double
        var curS: Double
        var curD: Double
        var base: Double
        var r: Double
        var dLdr: Double
        var damped: Double
        var nextDRaw: Double
        var nextD: Double
        var aux1: Double
        var aux2: Double
        var aux3: Double
        var aux4: Double
        var aux5: Double
        var aux6: Double

        static let zero = BackwardStepTrace(
            mode: .initial, ratingRaw: 3, elapsedDays: 0,
            curS: 0, curD: 0, base: 1, r: 1, dLdr: 0,
            damped: 0, nextDRaw: 0, nextD: 0,
            aux1: 0, aux2: 0, aux3: 0, aux4: 0, aux5: 0, aux6: 0
        )
    }

    private static func buildActiveMaskAndSpans(
        cardRanges: [Range<Int>],
        indices: [Int],
        activeMask: inout [Bool],
        cardSpans: inout [CardActiveSpan]
    ) {
        activeMask.withUnsafeMutableBufferPointer { mBuf in
            guard let mPtr = mBuf.baseAddress else { return }
            let n = mBuf.count
            for i in 0..<n { mPtr[i] = false }
            for idx in indices { mPtr[idx] = true }

            cardSpans.removeAll(keepingCapacity: true)
            for range in cardRanges {
                var lastActive = -1
                var i = range.upperBound - 1
                while i > range.lowerBound {
                    if mPtr[i] {
                        lastActive = i
                        break
                    }
                    i -= 1
                }
                if lastActive > range.lowerBound {
                    cardSpans.append(CardActiveSpan(start: range.lowerBound, lastActive: lastActive))
                }
            }
        }
    }

    /// 严格在 `orderedTrainIndices` 内部划分 75%/25% 时序留出选取 `lambda`（零验证集泄漏）。
    private static func selectLambdaInsideTrainPrefix(
        hotEvents: [HotEvent],
        cardRanges: [Range<Int>],
        orderedTrainIndices: [Int],
        activeMask: inout [Bool],
        cardSpans: inout [CardActiveSpan],
        traceScratch: inout [BackwardStepTrace],
        lossScratch: inout [Double],
        learningRate: Double
    ) -> Double {
        let n = orderedTrainIndices.count
        let split = (n * 3) / 4
        let subTrain = Array(orderedTrainIndices[0..<split])
        buildActiveMaskAndSpans(cardRanges: cardRanges, indices: subTrain, activeMask: &activeMask, cardSpans: &cardSpans)

        var bestLam = fallbackLambda
        var bestValLoss = Double.infinity
        for lam in candidateLambdas {
            let stagedW = preEstimateInitialStabilities(
                hotEvents: hotEvents,
                activeMask: activeMask,
                cardSpans: cardSpans,
                l2Lambda: lam
            )
            let candidateW = runAnalyticAdam(
                hotEvents: hotEvents,
                activeMask: activeMask,
                cardSpans: cardSpans,
                l2Lambda: lam,
                maxIterations: 8,
                learningRate: learningRate,
                initialWeights: stagedW,
                traceScratch: &traceScratch
            )
            evaluatePerEventLogLosses(weights: candidateW, hotEvents: hotEvents, cardRanges: cardRanges, into: &lossScratch)
            var valLoss = 0.0
            for i in split..<n {
                valLoss += lossScratch[orderedTrainIndices[i]]
            }
            if valLoss < bestValLoss {
                bestValLoss = valLoss
                bestLam = lam
            }
        }
        return bestLam
    }

    /// 分阶段一维 MAP 预估初始稳定性 `w[0..3]`（参考官方 `fsrs-rs` 两阶段策略）：
    /// 仅基于各卡片首条有效间隔转移做 6 步正则化 Gauss-Newton，先解耦 `w[0..3]` 与 `w[8..10]`，耗时 < 0.1ms。
    private static func preEstimateInitialStabilities(
        hotEvents: [HotEvent],
        activeMask: [Bool],
        cardSpans: [CardActiveSpan],
        l2Lambda: Double
    ) -> [Double] {
        var w = FSRSParameters.defaultFSRS6Weights
        let prior = w
        let w20 = prior[20]
        let decay = -w20
        let factor = pow(0.9, 1.0 / decay) - 1.0

        var b0: [(t: Double, y: Double, rw: Double)] = []
        var b1: [(t: Double, y: Double, rw: Double)] = []
        var b2: [(t: Double, y: Double, rw: Double)] = []
        var b3: [(t: Double, y: Double, rw: Double)] = []

        for span in cardSpans {
            let secondIdx = span.start + 1
            guard secondIdx <= span.lastActive, activeMask[secondIdx] else { continue }
            let ev1 = hotEvents[secondIdx]
            guard ev1.elapsedDays > 0.001 else { continue }
            let initRating = hotEvents[span.start].ratingRaw
            let sample = (ev1.elapsedDays, ev1.recalled, ev1.recencyWeight)
            switch initRating {
            case 1: b0.append(sample)
            case 2: b1.append(sample)
            case 3: b2.append(sample)
            default: b3.append(sample)
            }
        }

        let buckets = [b0, b1, b2, b3]
        for k in 0..<4 {
            let samples = buckets[k]
            guard samples.count >= 8 else { continue }
            let sig = priorScales[k]
            let invSig2 = 1.0 / (sig * sig)
            var s = prior[k]
            for _ in 0..<6 {
                var grad = l2Lambda * (s - prior[k]) * invSig2
                var hess = l2Lambda * invSig2
                for item in samples {
                    let base = 1.0 + factor * item.t / s
                    let r = min(1.0 - 1e-6, max(1e-6, pow(base, decay)))
                    let drDs = w20 * (r / base) * (factor * item.t / (s * s))
                    let varR = max(1e-6, r * (1.0 - r))
                    grad += item.rw * ((r - item.y) / varR) * drDs
                    hess += item.rw * (drDs * drDs) / varR
                }
                guard hess > 1e-9 else { break }
                let step = max(-sig, min(sig, 0.75 * grad / hess))
                s = min(upperBounds[k], max(lowerBounds[k], s - step))
            }
            w[k] = s
        }

        if w[1] < w[0] { w[1] = w[0] }
        if w[2] < w[1] { w[2] = w[1] }
        if w[3] < w[2] { w[3] = w[2] }
        return w
    }

    /// 在指定 `activeMask` / `cardSpans` 上最小化 `sum_{active} rw_i * LogLoss_i(w) + (lambda / 2) * sum_k ((w_k - w^0_k) / sigma_k)^2`。
    private static func runAnalyticAdam(
        hotEvents: [HotEvent],
        activeMask: [Bool],
        cardSpans: [CardActiveSpan],
        l2Lambda: Double,
        maxIterations: Int,
        learningRate: Double,
        initialWeights: [Double] = FSRSParameters.defaultFSRS6Weights,
        traceScratch: inout [BackwardStepTrace]
    ) -> [Double] {
        var w = initialWeights
        var bestW = w
        var grad = [Double](repeating: 0.0, count: 21)
        var m = [Double](repeating: 0.0, count: 21)
        var v = [Double](repeating: 0.0, count: 21)
        let beta1 = 0.9
        let beta2 = 0.999
        let eps = 1e-8
        var bestTotal = Double.infinity
        var plateau = 0

        for step in 1...maxIterations {
            let eval = forwardAndAnalyticGrad(
                weights: w,
                hotEvents: hotEvents,
                activeMask: activeMask,
                cardSpans: cardSpans,
                l2Lambda: l2Lambda,
                grad: &grad,
                traceScratch: &traceScratch
            )

            if eval.totalObjective < bestTotal - 1e-5 {
                bestTotal = eval.totalObjective
                bestW = w
                plateau = 0
            } else if step > 1 {
                plateau += 1
                if plateau >= 5 && step >= 10 {
                    break
                }
            }

            if step == maxIterations {
                break
            }

            let invN = 1.0 / max(1.0, eval.activeWeightSum)
            let progress = Double(step - 1) / Double(max(1, maxIterations - 1))
            let curLR = learningRate * (0.15 + 0.85 * 0.5 * (1.0 + cos(.pi * progress)))
            let b1Pow = 1.0 - pow(beta1, Double(step))
            let b2Pow = 1.0 - pow(beta2, Double(step))

            for k in 0..<21 {
                let gk = max(-10.0, min(10.0, grad[k] * invN))
                m[k] = beta1 * m[k] + (1.0 - beta1) * gk
                v[k] = beta2 * v[k] + (1.0 - beta2) * gk * gk
                let stepDelta = curLR * priorScales[k] * (m[k] / b1Pow) / (sqrt(v[k] / b2Pow) + eps)
                w[k] = min(upperBounds[k], max(lowerBounds[k], w[k] - stepDelta))
            }

            if w[1] < w[0] { w[1] = w[0] }
            if w[2] < w[1] { w[2] = w[1] }
            if w[3] < w[2] { w[3] = w[2] }
        }

        return bestW
    }

    /// 零边界检查指针热路径：精确反向传播求近因加权总目标函数与 21 维解析梯度。
    private static func forwardAndAnalyticGrad(
        weights w: [Double],
        hotEvents: [HotEvent],
        activeMask: [Bool],
        cardSpans: [CardActiveSpan],
        l2Lambda: Double,
        grad: inout [Double],
        traceScratch: inout [BackwardStepTrace]
    ) -> (totalObjective: Double, dataLossSum: Double, activeWeightSum: Double) {
        let w0 = w[0], w1 = w[1], w2 = w[2], w3 = w[3]
        let w4 = w[4], w5 = w[5], w6 = w[6], w7 = w[7]
        let w8 = w[8], w9 = w[9], w10 = w[10]
        let w11 = w[11], w12 = w[12], w13 = w[13], w14 = w[14]
        let w15 = w[15], w16 = w[16]
        let w17 = w[17], w18 = w[18], w19 = w[19], w20 = w[20]

        let w20Clamped = max(0.05, min(0.85, w20))
        let w20InRange = (w20 > 0.05 && w20 < 0.85)
        let decay = -w20Clamped
        let ln09 = log(0.9)
        let pow09 = pow(0.9, 1.0 / decay)
        let factor = pow09 - 1.0
        let dFactorDw20 = w20InRange ? (pow09 * ln09 / (w20Clamped * w20Clamped)) : 0.0

        let expW5_3 = exp(w5 * 3.0)
        let d0EasyRaw = w4 - expW5_3 + 1.0
        let d0Easy = min(10.0, max(1.0, d0EasyRaw))
        let d0EasyInRange = (d0EasyRaw > 1.0 && d0EasyRaw < 10.0)
        let expW8 = exp(w8)

        var lossSum = 0.0
        var activeWeightSum = 0.0

        hotEvents.withUnsafeBufferPointer { evBuf in
            activeMask.withUnsafeBufferPointer { mBuf in
                cardSpans.withUnsafeBufferPointer { spanBuf in
                    traceScratch.withUnsafeMutableBufferPointer { trBuf in
                        grad.withUnsafeMutableBufferPointer { gBuf in
                            guard let evPtr = evBuf.baseAddress,
                                  let mPtr = mBuf.baseAddress,
                                  let spanPtr = spanBuf.baseAddress,
                                  let trPtr = trBuf.baseAddress,
                                  let gPtr = gBuf.baseAddress else { return }

                            for k in 0..<21 { gPtr[k] = 0.0 }
                            let spanCount = spanBuf.count

                            for sc in 0..<spanCount {
                                let span = spanPtr[sc]
                                let startIdx = span.start
                                let lastActivePos = span.lastActive
                                var traceCount = 0
                                var s = 0.0
                                var d = 5.0

                                var idx = startIdx
                                while idx <= lastActivePos {
                                    let ev = evPtr[idx]
                                    let gInt = ev.ratingRaw
                                    let g = Double(gInt)

                                    if idx == startIdx {
                                        let sRaw: Double
                                        switch gInt {
                                        case 1: sRaw = w0
                                        case 2: sRaw = w1
                                        case 3: sRaw = w2
                                        default: sRaw = w3
                                        }
                                        let sClamped = max(0.05, sRaw)
                                        let dRaw = w4 - exp(w5 * (g - 1.0)) + 1.0
                                        let dClamped = min(10.0, max(1.0, dRaw))
                                        trPtr[traceCount] = BackwardStepTrace(
                                            mode: .initial, ratingRaw: gInt, elapsedDays: 0,
                                            curS: sRaw, curD: dRaw, base: 1, r: 1, dLdr: 0,
                                            damped: 0, nextDRaw: dRaw, nextD: dClamped,
                                            aux1: 0, aux2: 0, aux3: 0, aux4: 0, aux5: 0, aux6: 0
                                        )
                                        traceCount += 1
                                        s = sClamped
                                        d = dClamped
                                        idx += 1
                                        continue
                                    }

                                    let t = max(0.0, ev.elapsedDays)
                                    let base = 1.0 + factor * t / s
                                    let r = pow(base, decay)

                                    var dLdr = 0.0
                                    if mPtr[idx] && t > 0.001 {
                                        let p = min(1.0 - 1e-6, max(1e-6, r))
                                        let rw = ev.recencyWeight
                                        lossSum += rw * (-(ev.recalled * log(p) + (1.0 - ev.recalled) * log(1.0 - p)))
                                        activeWeightSum += rw
                                        if r > 1e-6 && r < 1.0 - 1e-6 {
                                            dLdr = rw * (-(ev.recalled / p - (1.0 - ev.recalled) / (1.0 - p)))
                                        }
                                    }

                                    if idx == lastActivePos {
                                        trPtr[traceCount] = BackwardStepTrace(
                                            mode: .recall, ratingRaw: gInt, elapsedDays: t,
                                            curS: s, curD: d, base: base, r: r, dLdr: dLdr,
                                            damped: d, nextDRaw: d, nextD: d,
                                            aux1: 0, aux2: 0, aux3: 0, aux4: 0, aux5: 0, aux6: 0
                                        )
                                        traceCount += 1
                                        break
                                    }

                                    let delta = -w6 * (g - 3.0)
                                    let damped = d + delta * ((10.0 - d) / 9.0)
                                    let nextDRaw = w7 * d0Easy + (1.0 - w7) * damped
                                    let nextD = min(10.0, max(1.0, nextDRaw))

                                    let curSC = max(0.05, s)
                                    let nextS: Double
                                    if t < 1.0 {
                                        let expSD = exp(w17 * (g - 3.0 + w18))
                                        let powSD = pow(curSC, -w19)
                                        let sdFac = expSD * powSD
                                        if gInt >= 3 {
                                            let nsRaw = s * max(1.0, sdFac)
                                            nextS = max(s, nsRaw)
                                            trPtr[traceCount] = BackwardStepTrace(
                                                mode: .sameDayPass, ratingRaw: gInt, elapsedDays: t, curS: s, curD: d,
                                                base: base, r: r, dLdr: dLdr, damped: damped,
                                                nextDRaw: nextDRaw, nextD: nextD,
                                                aux1: sdFac, aux2: nsRaw, aux3: nextS, aux4: 0, aux5: 0, aux6: 0
                                            )
                                        } else {
                                            let nsRaw = s * sdFac
                                            nextS = max(0.05, nsRaw)
                                            trPtr[traceCount] = BackwardStepTrace(
                                                mode: .sameDayFail, ratingRaw: gInt, elapsedDays: t, curS: s, curD: d,
                                                base: base, r: r, dLdr: dLdr, damped: damped,
                                                nextDRaw: nextDRaw, nextD: nextD,
                                                aux1: sdFac, aux2: nsRaw, aux3: nextS, aux4: 0, aux5: 0, aux6: 0
                                            )
                                        }
                                    } else if gInt == 1 {
                                        let powD = pow(nextD, -w12)
                                        let s1 = s + 1.0
                                        let powS1 = pow(s1, w13)
                                        let s1TermRaw = powS1 - 1.0
                                        let s1Term = max(0.01, s1TermRaw)
                                        let expR = exp(w14 * (1.0 - r))
                                        let forgetS = w11 * powD * s1Term * expR
                                        nextS = max(0.05, min(s, forgetS))
                                        trPtr[traceCount] = BackwardStepTrace(
                                            mode: .forget, ratingRaw: gInt, elapsedDays: t, curS: s, curD: d,
                                            base: base, r: r, dLdr: dLdr, damped: damped,
                                            nextDRaw: nextDRaw, nextD: nextD,
                                            aux1: powD, aux2: powS1, aux3: s1TermRaw, aux4: s1Term, aux5: expR, aux6: forgetS
                                        )
                                    } else {
                                        let hp = gInt == 2 ? w15 : 1.0
                                        let eb = gInt == 4 ? w16 : 1.0
                                        let powS = pow(curSC, -w9)
                                        let expR = exp(w10 * (1.0 - r))
                                        let erM1 = expR - 1.0
                                        let inc = expW8 * (11.0 - nextD) * powS * erM1 * hp * eb
                                        let growth = 1.0 + inc
                                        let nsRaw = s * max(1.0, growth)
                                        nextS = max(0.05, nsRaw)
                                        trPtr[traceCount] = BackwardStepTrace(
                                            mode: .recall, ratingRaw: gInt, elapsedDays: t, curS: s, curD: d,
                                            base: base, r: r, dLdr: dLdr, damped: damped,
                                            nextDRaw: nextDRaw, nextD: nextD,
                                            aux1: powS, aux2: expR, aux3: erM1, aux4: inc, aux5: growth, aux6: nsRaw
                                        )
                                    }

                                    traceCount += 1
                                    s = nextS
                                    d = nextD
                                    idx += 1
                                }

                                // 沿当前卡片反向传播伴随量 (adjS, adjD)
                                var adjS = 0.0
                                var adjD = 0.0
                                var stepIdx = traceCount - 1
                                while stepIdx >= 0 {
                                    let st = trPtr[stepIdx]
                                    let g = Double(st.ratingRaw)

                                    if st.mode == .initial {
                                        if st.curS > 0.05 {
                                            let initIdx = max(0, min(3, Int(st.ratingRaw) - 1))
                                            gPtr[initIdx] += adjS
                                        }
                                        if st.curD > 1.0 && st.curD < 10.0 {
                                            gPtr[4] += adjD
                                            gPtr[5] += adjD * (-exp(w5 * (g - 1.0)) * (g - 1.0))
                                        }
                                        break
                                    }

                                    var prevAdjS = 0.0
                                    var adjNextD = adjD
                                    var adjR = st.dLdr

                                    if adjS != 0.0 || adjD != 0.0 {
                                        switch st.mode {
                                        case .sameDayPass:
                                            let sdFac = st.aux1
                                            let nsRaw = st.aux2
                                            let ns = st.aux3
                                            if sdFac > 1.0 && nsRaw > st.curS {
                                                prevAdjS += adjS * sdFac
                                                if st.curS > 0.05 {
                                                    prevAdjS += adjS * ns * (-w19 / st.curS)
                                                }
                                                gPtr[17] += adjS * ns * (g - 3.0 + w18)
                                                gPtr[18] += adjS * ns * w17
                                                gPtr[19] += adjS * ns * (-log(max(0.05, st.curS)))
                                            } else {
                                                prevAdjS += adjS
                                            }

                                        case .sameDayFail:
                                            let sdFac = st.aux1
                                            let nsRaw = st.aux2
                                            let ns = st.aux3
                                            if nsRaw > 0.05 {
                                                prevAdjS += adjS * sdFac
                                                if st.curS > 0.05 {
                                                    prevAdjS += adjS * ns * (-w19 / st.curS)
                                                }
                                                gPtr[17] += adjS * ns * (g - 3.0 + w18)
                                                gPtr[18] += adjS * ns * w17
                                                gPtr[19] += adjS * ns * (-log(max(0.05, st.curS)))
                                            }

                                        case .forget:
                                            let powD = st.aux1
                                            let powS1 = st.aux2
                                            let s1TermRaw = st.aux3
                                            let s1Term = st.aux4
                                            let expR = st.aux5
                                            let forgetS = st.aux6
                                            if forgetS > 0.05 && forgetS < st.curS {
                                                gPtr[11] += adjS * (w11 > 0.0 ? (forgetS / w11) : (powD * s1Term * expR))
                                                gPtr[12] += adjS * forgetS * (-log(st.nextD))
                                                adjNextD += adjS * forgetS * (-w12 / st.nextD)
                                                if s1TermRaw > 0.01 {
                                                    let s1 = st.curS + 1.0
                                                    gPtr[13] += adjS * forgetS * (powS1 * log(s1) / s1Term)
                                                    prevAdjS += adjS * forgetS * (w13 * pow(s1, w13 - 1.0) / s1Term)
                                                }
                                                gPtr[14] += adjS * forgetS * (1.0 - st.r)
                                                adjR += adjS * forgetS * (-w14)
                                            } else if forgetS >= st.curS && st.curS > 0.05 {
                                                prevAdjS += adjS
                                            }

                                        case .recall:
                                            let powS = st.aux1
                                            let expR = st.aux2
                                            let erM1 = st.aux3
                                            let inc = st.aux4
                                            let growth = st.aux5
                                            let nsRaw = st.aux6
                                            if nsRaw > 0.05 {
                                                if growth > 1.0 {
                                                    let hp = st.ratingRaw == 2 ? w15 : 1.0
                                                    let eb = st.ratingRaw == 4 ? w16 : 1.0
                                                    prevAdjS += adjS * growth
                                                    let dInc = adjS * st.curS
                                                    gPtr[8] += dInc * inc
                                                    adjNextD += dInc * (-expW8 * powS * erM1 * hp * eb)
                                                    gPtr[9] += dInc * inc * (-log(max(0.05, st.curS)))
                                                    if st.curS > 0.05 {
                                                        prevAdjS += dInc * inc * (-w9 / st.curS)
                                                    }
                                                    let dErM1 = dInc * (expW8 * (11.0 - st.nextD) * powS * hp * eb)
                                                    gPtr[10] += dErM1 * expR * (1.0 - st.r)
                                                    adjR += dErM1 * expR * (-w10)
                                                    if st.ratingRaw == 2 {
                                                        gPtr[15] += dInc * (expW8 * (11.0 - st.nextD) * powS * erM1 * eb)
                                                    } else if st.ratingRaw == 4 {
                                                        gPtr[16] += dInc * (expW8 * (11.0 - st.nextD) * powS * erM1 * hp)
                                                    }
                                                } else {
                                                    prevAdjS += adjS
                                                }
                                            }

                                        case .initial:
                                            break
                                        }
                                    }

                                    if adjR != 0.0 && st.elapsedDays > 0.0 {
                                        let drDBase = decay * (st.r / st.base)
                                        let adjBase = adjR * drDBase
                                        prevAdjS += adjBase * (-factor * st.elapsedDays / (st.curS * st.curS))
                                        if w20InRange {
                                            gPtr[20] += adjR * (-st.r * log(st.base)) + adjBase * (dFactorDw20 * st.elapsedDays / st.curS)
                                        }
                                    }

                                    var prevAdjD = 0.0
                                    if adjNextD != 0.0 && st.nextDRaw > 1.0 && st.nextDRaw < 10.0 {
                                        gPtr[7] += adjNextD * (d0Easy - st.damped)
                                        if d0EasyInRange {
                                            let adjD0Easy = adjNextD * w7
                                            gPtr[4] += adjD0Easy
                                            gPtr[5] += adjD0Easy * (-3.0 * expW5_3)
                                        }
                                        let adjDamped = adjNextD * (1.0 - w7)
                                        gPtr[6] += adjDamped * (-(g - 3.0) * (10.0 - st.curD) / 9.0)
                                        prevAdjD = adjDamped * (1.0 + w6 * (g - 3.0) / 9.0)
                                    }

                                    adjS = prevAdjS
                                    adjD = prevAdjD
                                    stepIdx -= 1
                                }
                            }
                        }
                    }
                }
            }
        }

        // L2 向官方默认参数 w^0 收缩的先验惩罚与解析梯度
        let prior = FSRSParameters.defaultFSRS6Weights
        var penalty = 0.0
        for k in 0..<21 {
            let diff = (w[k] - prior[k]) / priorScales[k]
            penalty += 0.5 * l2Lambda * diff * diff
            grad[k] += l2Lambda * diff / priorScales[k]
        }

        return (lossSum + penalty, lossSum, activeWeightSum)
    }

    private static func evaluatePerEventLogLosses(
        weights w: [Double],
        hotEvents: [HotEvent],
        cardRanges: [Range<Int>],
        into losses: inout [Double]
    ) {
        guard !hotEvents.isEmpty else { return }

        let w0 = w[0], w1 = w[1], w2 = w[2], w3 = w[3]
        let w4 = w[4], w5 = w[5], w6 = w[6], w7 = w[7]
        let w8 = w[8], w9 = w[9], w10 = w[10]
        let w11 = w[11], w12 = w[12], w13 = w[13], w14 = w[14]
        let w15 = w[15], w16 = w[16]
        let w17 = w[17], w18 = w[18], w19 = w[19], w20 = w[20]

        let decay = -max(0.05, min(0.85, w20))
        let factor = pow(0.9, 1.0 / decay) - 1.0
        let d0Easy = min(10.0, max(1.0, w4 - exp(w5 * 3.0) + 1.0))
        let expW8 = exp(w8)

        hotEvents.withUnsafeBufferPointer { evBuf in
            losses.withUnsafeMutableBufferPointer { lBuf in
                guard let evPtr = evBuf.baseAddress, let lPtr = lBuf.baseAddress else { return }
                for range in cardRanges {
                    var s = 0.0
                    var d = 5.0
                    var idx = range.lowerBound
                    let end = range.upperBound
                    while idx < end {
                        let ev = evPtr[idx]
                        let g = Double(ev.ratingRaw)
                        if idx == range.lowerBound {
                            switch ev.ratingRaw {
                            case 1: s = max(0.05, w0)
                            case 2: s = max(0.05, w1)
                            case 3: s = max(0.05, w2)
                            default: s = max(0.05, w3)
                            }
                            d = min(10.0, max(1.0, w4 - exp(w5 * (g - 1.0)) + 1.0))
                            lPtr[idx] = 0.0
                            idx += 1
                            continue
                        }

                        let t = max(0.0, ev.elapsedDays)
                        let r = pow(1.0 + factor * t / s, decay)
                        if ev.isValid {
                            let p = min(1.0 - 1e-6, max(1e-6, r))
                            lPtr[idx] = -(ev.recalled * log(p) + (1.0 - ev.recalled) * log(1.0 - p))
                        } else {
                            lPtr[idx] = 0.0
                        }

                        if idx + 1 >= end {
                            break
                        }

                        let delta = -w6 * (g - 3.0)
                        let damped = d + delta * ((10.0 - d) / 9.0)
                        let nextD = min(10.0, max(1.0, w7 * d0Easy + (1.0 - w7) * damped))

                        let nextS: Double
                        if t < 1.0 {
                            let sameDay = exp(w17 * (g - 3.0 + w18)) * pow(max(0.05, s), -w19)
                            nextS = ev.ratingRaw >= 3 ? max(s, s * max(1.0, sameDay)) : max(0.05, s * sameDay)
                        } else if ev.ratingRaw == 1 {
                            let forgetS = w11
                                * pow(nextD, -w12)
                                * max(0.01, pow(s + 1.0, w13) - 1.0)
                                * exp(w14 * (1.0 - r))
                            nextS = max(0.05, min(s, forgetS))
                        } else {
                            let hardP = ev.ratingRaw == 2 ? w15 : 1.0
                            let easyB = ev.ratingRaw == 4 ? w16 : 1.0
                            let growth = 1.0
                                + expW8
                                * (11.0 - nextD)
                                * pow(max(0.05, s), -w9)
                                * (exp(w10 * (1.0 - r)) - 1.0)
                                * hardP
                                * easyB
                            nextS = max(0.05, s * max(1.0, growth))
                        }
                        s = nextS
                        d = nextD
                        idx += 1
                    }
                }
            }
        }
    }

    /// 按自然日执行确定性 Block Bootstrap，返回双侧 95% 置信区间上界（97.5% 分位）。
    private static func calendarDayBlockBootstrapUpper95(
        dayBuckets: [(sum: Double, count: Int)]
    ) -> Double {
        let dayCount = dayBuckets.count
        guard dayCount > 0 else { return 0.0 }

        var rngState: UInt64 = 0x4D35_424F_4F54_5354
        let uDayCount = UInt64(dayCount)
        var bootMeans = [Double](repeating: 0.0, count: bootstrapResampleCount)

        dayBuckets.withUnsafeBufferPointer { dBuf in
            bootMeans.withUnsafeMutableBufferPointer { bBuf in
                guard let dPtr = dBuf.baseAddress, let bPtr = bBuf.baseAddress else { return }
                for b in 0..<bootstrapResampleCount {
                    var sumDelta = 0.0
                    var sumCount = 0
                    for _ in 0..<dayCount {
                        rngState &+= 0x9E37_79B9_7F4A_7C15
                        var z = rngState
                        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
                        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
                        z = z ^ (z >> 31)
                        let bucket = dPtr[Int(z % uDayCount)]
                        sumDelta += bucket.sum
                        sumCount += bucket.count
                    }
                    bPtr[b] = sumCount > 0 ? (sumDelta / Double(sumCount)) : 0.0
                }
            }
        }

        bootMeans.sort()
        let idx975 = min(bootstrapResampleCount - 1, Int(ceil(0.975 * Double(bootstrapResampleCount))) - 1)
        return bootMeans[idx975]
    }

    private static func hasTimestampStrictlyBetween(
        _ sortedTimes: [TimeInterval],
        lower: TimeInterval,
        upper: TimeInterval
    ) -> Bool {
        guard upper > lower else { return false }
        var lo = 0
        var hi = sortedTimes.count
        while lo < hi {
            let mid = (lo + hi) >> 1
            if sortedTimes[mid] <= lower {
                lo = mid + 1
            } else {
                hi = mid
            }
        }
        return lo < sortedTimes.count && sortedTimes[lo] < upper
    }
}
