import Foundation

/// M4 升级版 FSRS-6（Free Spaced Repetition Scheduler v6，21 参数）算法核心：
/// - 引入用户独立遗忘曲线幂指数 `w[20]`（`decay = -w[20]`，`factor = 0.9^(1/decay) - 1`），
///   保证对任意 `w[20] > 0` 在 `t == S` 处严格满足提取概率恒等式 `R(S, S) == 0.90`；
/// - 引入改进同日复习公式 `S' = S * exp(w[17] * (G - 3 + w[18])) * S^(-w[19])`；
/// - 完整向后兼容旧版 19 参数权重（解码或构造 19 权重时自动平滑补全 `w[19], w[20]`）。
public struct FSRSParameters: Hashable, Codable, Sendable {
    /// 保留旧版 FSRS-5 静态常量供外部历史兼容与基准对比使用。
    public static let legacyFSRS5Weights: [Double] = [
        0.40255, 1.18385, 3.17300, 15.69105,
        7.19490, 0.53450, 1.46040, 0.00460,
        1.54575, 0.11920, 1.01925, 1.93950,
        0.11000, 0.29605, 2.26980, 0.23150,
        2.98980, 0.51655, 0.66210
    ]

    /// 官方 FSRS-6 默认 21 参数权重（含 `w[19]` 同日阻尼与 `w[20]` 独立遗忘曲线幂指数）。
    public static let defaultFSRS6Weights: [Double] = [
        0.21200, 1.29310, 2.30650, 8.29560,
        6.41330, 0.83340, 3.01940, 0.00100,
        1.87220, 0.16660, 0.79600, 1.48350,
        0.06140, 0.26290, 1.64830, 0.60140,
        1.87290, 0.54250, 0.09120, 0.06580,
        0.15420
    ]

    public static let defaultDecay: Double = -0.15420
    public static var decay: Double { defaultDecay }
    public static var factor: Double { pow(0.9, 1.0 / defaultDecay) - 1.0 }

    public var requestRetention: Double
    public var maximumIntervalDays: Int
    public var weights: [Double]
    public var parameterVersion: String

    public static let `default` = FSRSParameters(
        requestRetention: 0.87,
        maximumIntervalDays: 36500,
        weights: defaultFSRS6Weights,
        parameterVersion: "fsrs6-default-21w"
    )

    /// 兼容旧版 19 参数对照基线（用于拟合前后 LogLoss 对比验证）。
    public static let legacyFSRS5Baseline = FSRSParameters(
        requestRetention: 0.90,
        maximumIntervalDays: 36500,
        weights: legacyFSRS5Weights + [0.0, 0.5],
        parameterVersion: "legacy-fsrs5-19w"
    )

    enum CodingKeys: String, CodingKey {
        case requestRetention, maximumIntervalDays, weights, parameterVersion
    }

    public init(
        requestRetention: Double,
        maximumIntervalDays: Int = 36500,
        weights: [Double] = FSRSParameters.defaultFSRS6Weights,
        parameterVersion: String = "fsrs6-default-21w"
    ) {
        self.requestRetention = max(0.70, min(0.99, requestRetention))
        self.maximumIntervalDays = max(1, maximumIntervalDays)
        self.weights = Self.normalizeWeights(weights)
        self.parameterVersion = parameterVersion
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let retention = try c.decodeIfPresent(Double.self, forKey: .requestRetention) ?? 0.87
        let maxInterval = try c.decodeIfPresent(Int.self, forKey: .maximumIntervalDays) ?? 36500
        let rawWeights = try c.decodeIfPresent([Double].self, forKey: .weights) ?? Self.defaultFSRS6Weights
        let version = try c.decodeIfPresent(String.self, forKey: .parameterVersion) ?? "fsrs6-default-21w"
        self.init(
            requestRetention: retention,
            maximumIntervalDays: maxInterval,
            weights: rawWeights,
            parameterVersion: version
        )
    }

    /// 遗忘曲线幂指数 `decay = -w[20]`。
    public var curveDecay: Double {
        let w20 = weights.count >= 21 ? weights[20] : 0.15420
        return -max(0.05, min(0.85, w20))
    }

    /// 保证 `R(S, S) == 0.90` 的归一化因子 `factor = 0.9^(1/decay) - 1`。
    public var curveFactor: Double {
        pow(0.9, 1.0 / curveDecay) - 1.0
    }

    public func withRequestRetention(_ targetRetention: Double) -> FSRSParameters {
        FSRSParameters(
            requestRetention: targetRetention,
            maximumIntervalDays: maximumIntervalDays,
            weights: weights,
            parameterVersion: parameterVersion
        )
    }

    public static func normalizeWeights(_ raw: [Double]) -> [Double] {
        if raw.count == 21 {
            return raw
        }
        if raw.count == 19 {
            // 平滑升级旧 19 权重至 21 参数（保留 w19=0.0658, w20=0.5 兼容旧 FSRS-5 曲线特性）
            return raw + [0.06580, 0.50000]
        }
        return defaultFSRS6Weights
    }
}

public struct FSRSScheduleOutcome: Hashable, Sendable {
    public let nextState: FSRSCardState
    public let predictedRetrievabilityNow: Double
    public let actualElapsedDays: Double
    public let scheduledIntervalDays: Double
}

public enum FSRSScheduler {
    public static let algorithmVersion = "FSRS-6.0"
    public static let parameterVersion = "fsrs6-default-21w"

    /// 独立无提示手写主动提取编码加成（经验值，未验证，不参与 FSRS-6 参数拟合）。
    public static let handwrittenInitialStabilityBonusMultiplier: Double = 1.14
    /// 早期阶段（`reps <= 3` 且跨日复习）独立无提示手写巩固加成（经验值，未验证，不参与拟合）。
    public static let handwrittenEarlyReviewBonusMultiplier: Double = 1.08

    /// M5 负荷均衡 Fuzz 最小触发间隔天数（`< 4` 天不做 Fuzz，保持短间隔精度）。
    public static let minimumFuzzIntervalDays: Int = 4
    /// M5 负荷均衡 Fuzz 窗口比例（`±5%`，至少 `±1` 天）。
    public static let fuzzWindowRatio: Double = 0.05
    /// P2 双时间尺度短时稳定性边界（分钟）：新卡首次遗忘保底 10 分钟，连续遗忘收缩至 2 分钟，短时困难平滑伸展至 180 分钟后毕业。
    public static let initialShortTermMinutes: Double = 10.0
    public static let minShortTermMinutes: Double = 2.0
    public static let maxIntraDayShortTermMinutes: Double = 180.0

    /// 计算双时间尺度短时提取概率（轻量 Lomax 短时衰减，用于 `.learning`/`.relearning` 阶段连续更新 `S_short`）。
    @inline(__always)
    public static func shortTermRetrievability(
        shortTermStabilityMinutes: Double,
        elapsedMinutes: Double
    ) -> Double {
        guard shortTermStabilityMinutes > 0.0 else { return 0.0 }
        let safeElapsed = max(0.0, elapsedMinutes)
        return 1.0 / (1.0 + 0.25 * safeElapsed / shortTermStabilityMinutes)
    }

    /// 格式化调度结果的友好间隔文本（支持自适应短时分钟/小时与跨日天数）。
    public static func formatIntervalText(outcome: FSRSScheduleOutcome, now: Date) -> String {
        if outcome.scheduledIntervalDays <= 0.0 {
            let mins = max(1, Int((outcome.nextState.dueAt.timeIntervalSince(now) / 60.0).rounded()))
            if mins < 60 {
                return "\(mins) 分钟"
            }
            let hrs = max(1, Int((Double(mins) / 60.0).rounded()))
            return "\(hrs) 小时"
        }
        let rounded = max(1, Int(outcome.scheduledIntervalDays.rounded()))
        return "\(rounded) 天"
    }

    /// 计算 FSRS-6 提取概率 `R(t, S) = (1 + factor * t / S)^(-w[20])`，恒满足 `R(S, S) == 0.90`。
    public static func currentRetrievability(
        stability: Double,
        elapsedDays: Double,
        parameters: FSRSParameters = .default
    ) -> Double {
        guard stability > 0.0 else { return 0.0 }
        let safeElapsed = max(0.0, elapsedDays)
        let decay = parameters.curveDecay
        let factor = parameters.curveFactor
        return pow(1.0 + factor * safeElapsed / stability, decay)
    }

    /// 按 21 参数数组直接计算提取概率（供端侧拟合器零分配高频热路径调用）。
    @inline(__always)
    public static func retrievability(
        stability: Double,
        elapsedDays: Double,
        w20: Double
    ) -> Double {
        guard stability > 0.0 else { return 0.0 }
        let safeElapsed = max(0.0, elapsedDays)
        let decay = -max(0.05, min(0.85, w20))
        let factor = pow(0.9, 1.0 / decay) - 1.0
        return pow(1.0 + factor * safeElapsed / stability, decay)
    }

    public static func schedule(
        state: FSRSCardState,
        rating: MemoryReviewRating,
        now: Date = Date(),
        parameters: FSRSParameters = .default,
        handwrittenActiveBonus: Bool = false,
        continuousDifficultyAdjustment: Double = 0.0
    ) -> FSRSScheduleOutcome {
        let w = FSRSParameters.normalizeWeights(parameters.weights)
        let elapsedSeconds: Double
        if let lastReviewed = state.lastReviewedAt {
            elapsedSeconds = max(0.0, now.timeIntervalSince(lastReviewed))
        } else {
            elapsedSeconds = 0.0
        }
        let elapsedDays = elapsedSeconds / 86400.0
        let elapsedMinutes = elapsedSeconds / 60.0

        let g = Double(rating.rawValue)
        let clampedDiffAdj = min(0.55, max(-0.45, continuousDifficultyAdjustment))

        // 1. 首次学习或尚未建立记忆状态的新卡片
        if state.phase == .new || state.stability <= 0.0 {
            var s0 = max(0.05, initialStability(rating: rating, weights: w))
            // 手写主动提取编码加成：独立无提示手写回忆成功时给予具名经验常量修正
            if handwrittenActiveBonus && rating.isRecallSuccess {
                s0 *= handwrittenInitialStabilityBonusMultiplier
            }
            let baseD0 = w[4] - exp(w[5] * (g - 1.0)) + 1.0
            // 仅在 .good 时叠加连续反应时难度微调；.easy/.hard 已由 rating 自身按 w[5] 调整，避免 RT 双重计入 D
            let d0 = clampDifficulty(baseD0 + (rating == .good ? clampedDiffAdj : 0.0))
            let nextDays: Double
            let nextPhase: FSRSCardPhase
            let dueDate: Date
            let nextShortMinutes: Double?
            if rating == .again {
                let shortMin = initialShortTermMinutes
                nextDays = 0
                nextPhase = .learning
                nextShortMinutes = shortMin
                dueDate = now.addingTimeInterval(shortMin * 60.0)
            } else {
                nextDays = Double(nextIntervalDays(stability: s0, parameters: parameters))
                nextPhase = .review
                nextShortMinutes = nil
                dueDate = now.addingTimeInterval(nextDays * 86400.0)
            }

            let updated = FSRSCardState(
                stability: s0,
                difficulty: d0,
                elapsedDays: 0,
                scheduledDays: Int(nextDays),
                reps: state.reps + 1,
                lapses: rating == .again ? state.lapses + 1 : state.lapses,
                phase: nextPhase,
                dueAt: dueDate,
                lastReviewedAt: now,
                shortTermStabilityMinutes: nextShortMinutes
            )
            return FSRSScheduleOutcome(
                nextState: updated,
                predictedRetrievabilityNow: rating == .again ? 0.0 : 1.0,
                actualElapsedDays: 0,
                scheduledIntervalDays: nextDays
            )
        }

        let retrievability = currentRetrievability(
            stability: state.stability,
            elapsedDays: elapsedDays,
            parameters: parameters
        )
        let d0Easy = clampDifficulty(w[4] - exp(w[5] * (4.0 - 1.0)) + 1.0)
        let baseNextD = nextDifficulty(current: state.difficulty, rating: rating, d0Easy: d0Easy, weights: w)
        // 仅在 .good 时叠加连续反应时难度微调；.easy/.hard 已通过 w[6] 完成难度偏移，避免二键 ARTS 双重计入 D
        let nextD = clampDifficulty(baseNextD + (rating == .good ? clampedDiffAdj : 0.0))

        var nextS: Double
        if elapsedDays < 1.0 {
            // FSRS-6 改进同日短时复习公式：S' = S * exp(w17 * (G - 3 + w18)) * S^(-w19)
            let sameDayFactor = exp(w[17] * (g - 3.0 + w[18])) * pow(max(0.05, state.stability), -w[19])
            if rating == .good || rating == .easy {
                nextS = max(state.stability, state.stability * max(1.0, sameDayFactor))
            } else {
                nextS = max(0.05, state.stability * sameDayFactor)
            }
        } else if rating == .again {
            // FSRS-6 遗忘后稳定性重算
            let forgetS = w[11]
                * pow(nextD, -w[12])
                * max(0.01, pow(state.stability + 1.0, w[13]) - 1.0)
                * exp(w[14] * (1.0 - retrievability))
            nextS = max(0.05, min(state.stability, forgetS))
        } else {
            // FSRS-6 间隔回忆成功增强
            let hardPenalty = (rating == .hard) ? w[15] : 1.0
            let easyBonus = (rating == .easy) ? w[16] : 1.0
            let growth = 1.0
                + exp(w[8])
                * (11.0 - nextD)
                * pow(max(0.05, state.stability), -w[9])
                * (exp(w[10] * (1.0 - retrievability)) - 1.0)
                * hardPenalty
                * easyBonus
            nextS = max(0.05, state.stability * max(1.0, growth))
        }

        // 早期阶段独立手写提取成功额外巩固（具名经验常量，不参与拟合）
        if handwrittenActiveBonus && rating.isRecallSuccess && state.reps <= 3 && elapsedDays >= 1.0 {
            nextS *= handwrittenEarlyReviewBonusMultiplier
        }

        let nextDays: Double
        let nextPhase: FSRSCardPhase
        let dueDate: Date
        let nextShortMinutes: Double?

        if rating == .again {
            // P2 双时间尺度短时稳定性 S_short 连续调度，彻底消除硬编码 10 分钟
            let adaptiveShortMin: Double
            if state.phase == .learning || state.phase == .relearning {
                let prevShort = state.shortTermStabilityMinutes ?? initialShortTermMinutes
                let shrinkFactor = max(0.38, min(0.68, 0.60 - 0.025 * (nextD - 5.0)))
                adaptiveShortMin = max(minShortTermMinutes, min(15.0, prevShort * shrinkFactor))
            } else {
                // 成熟卡遗忘转入再学习：难卡急回（约 5–8 分钟），简单大稳态卡舒缓回练（约 12–20 分钟）
                let rawMin = 14.0 - 0.95 * (nextD - 1.0) + 1.4 * log(1.0 + min(state.stability, 60.0))
                adaptiveShortMin = max(3.0, min(20.0, rawMin))
            }
            nextDays = 0
            nextPhase = state.phase == .learning ? .learning : .relearning
            nextShortMinutes = adaptiveShortMin
            dueDate = now.addingTimeInterval(adaptiveShortMin * 60.0)
        } else if (state.phase == .learning || state.phase == .relearning) && rating == .hard {
            // 同日学习/再学习阶段选 .hard：沿 S_short 连续伸展（如 6m → 16m → 48m → 140m → 跨日毕业）
            let prevShort = state.shortTermStabilityMinutes ?? initialShortTermMinutes
            let rShort = shortTermRetrievability(shortTermStabilityMinutes: prevShort, elapsedMinutes: elapsedMinutes)
            let grownShort = max(minShortTermMinutes * 2.0, prevShort * (1.85 + 1.35 * (1.0 - rShort)))
            if grownShort < maxIntraDayShortTermMinutes {
                nextDays = 0
                nextPhase = state.phase
                nextShortMinutes = grownShort
                dueDate = now.addingTimeInterval(grownShort * 60.0)
            } else {
                nextDays = Double(nextIntervalDays(stability: nextS, parameters: parameters))
                nextPhase = .review
                nextShortMinutes = nil
                dueDate = now.addingTimeInterval(nextDays * 86400.0)
            }
        } else if (state.phase == .learning || state.phase == .relearning),
                  rating == .good,
                  let prevShort = state.shortTermStabilityMinutes,
                  prevShort < initialShortTermMinutes - 0.5 {
            // 连续多次遗忘导致 S_short 收缩至 < 9.5m 时，单次 .good 先推进一档同日短时巩固阶梯，避免直接跨日跳出短时循环
            let rShort = shortTermRetrievability(shortTermStabilityMinutes: prevShort, elapsedMinutes: elapsedMinutes)
            let grownShort = min(maxIntraDayShortTermMinutes * 0.5, max(initialShortTermMinutes, prevShort * (2.6 + 1.4 * (1.0 - rShort))))
            nextDays = 0
            nextPhase = state.phase
            nextShortMinutes = grownShort
            dueDate = now.addingTimeInterval(grownShort * 60.0)
        } else {
            nextDays = Double(nextIntervalDays(stability: nextS, parameters: parameters))
            nextPhase = .review
            nextShortMinutes = nil
            dueDate = now.addingTimeInterval(nextDays * 86400.0)
        }

        let updated = FSRSCardState(
            stability: nextS,
            difficulty: nextD,
            elapsedDays: Int(elapsedDays.rounded(.down)),
            scheduledDays: Int(nextDays),
            reps: state.reps + 1,
            lapses: rating == .again ? state.lapses + 1 : state.lapses,
            phase: nextPhase,
            dueAt: dueDate,
            lastReviewedAt: now,
            shortTermStabilityMinutes: nextShortMinutes
        )
        return FSRSScheduleOutcome(
            nextState: updated,
            predictedRetrievabilityNow: retrievability,
            actualElapsedDays: elapsedDays,
            scheduledIntervalDays: nextDays
        )
    }

    public static func previewIntervalDays(
        state: FSRSCardState,
        now: Date = Date(),
        parameters: FSRSParameters = .default
    ) -> [MemoryReviewRating: Double] {
        var result: [MemoryReviewRating: Double] = [:]
        for rating in MemoryReviewRating.allCases {
            result[rating] = schedule(state: state, rating: rating, now: now, parameters: parameters).scheduledIntervalDays
        }
        return result
    }

    public static func nextIntervalDays(stability: Double, parameters: FSRSParameters) -> Int {
        let decay = parameters.curveDecay
        let factor = parameters.curveFactor
        guard factor > 1e-9 else { return 1 }
        let raw = (stability / factor) * (pow(parameters.requestRetention, 1.0 / decay) - 1.0)
        return max(1, min(parameters.maximumIntervalDays, Int(raw.rounded())))
    }

    /// M5 负荷均衡 Fuzz（Load-Balanced Fuzz）：
    /// - 当基础间隔 `< 4` 天时原样返回；
    /// - 当基础间隔 `>= 4` 天时，在 `±5%`（至少 `±1` 天）窗口内选择未来每日到期负载 `dailyDueCounts[dayOffset]` 最轻的一天，
    ///   同负载下优先贴近原始基础间隔，彻底消除同日批量建卡导致的周期性复习爆仓。
    public static func loadBalancedIntervalDays(
        baseDays: Int,
        maximumIntervalDays: Int = 36500,
        dailyDueCounts: [Int: Int]
    ) -> Int {
        let clampedBase = max(1, min(maximumIntervalDays, baseDays))
        guard clampedBase >= minimumFuzzIntervalDays else { return clampedBase }

        let halfWidth = max(1, Int((Double(clampedBase) * fuzzWindowRatio).rounded()))
        let lo = max(1, clampedBase - halfWidth)
        let hi = min(maximumIntervalDays, clampedBase + halfWidth)
        guard lo < hi else { return clampedBase }

        var bestDay = clampedBase
        var bestLoad = dailyDueCounts[clampedBase, default: 0]
        var bestDist = 0

        for candidate in lo...hi {
            let load = dailyDueCounts[candidate, default: 0]
            let dist = abs(candidate - clampedBase)
            if load < bestLoad || (load == bestLoad && dist < bestDist) {
                bestLoad = load
                bestDist = dist
                bestDay = candidate
            }
        }
        return bestDay
    }

    /// M5 SSP-MMC + 负荷均衡 Fuzz 联合调度重载（完整保留旧 `schedule(...)` 签名确保历史测试 100% 兼容）。
    /// - 若 `policyTable` 存在且对应材料组已收敛，查表 `π*(D_next, S_next)` 动态决定目标留存率；
    ///   未收敛或未传入时平滑回退 `parameters.requestRetention`；
    /// - 若传入 `dailyDueCounts`（按相对 `now` 的整数天偏移聚合的待复习计数），对 `>= 4` 天间隔执行负荷均衡 Fuzz。
    public static func schedule(
        state: FSRSCardState,
        rating: MemoryReviewRating,
        now: Date = Date(),
        parameters: FSRSParameters = .default,
        materialKind: MemoryMaterialKind,
        policyTable: SSPMMCController.PolicyTable?,
        dailyDueCounts: [Int: Int]? = nil,
        handwrittenActiveBonus: Bool = false,
        continuousDifficultyAdjustment: Double = 0.0
    ) -> FSRSScheduleOutcome {
        let baseOutcome = schedule(
            state: state,
            rating: rating,
            now: now,
            parameters: parameters,
            handwrittenActiveBonus: handwrittenActiveBonus,
            continuousDifficultyAdjustment: continuousDifficultyAdjustment
        )
        guard rating != .again && baseOutcome.scheduledIntervalDays > 0.0 else {
            return baseOutcome
        }

        let group = MemoryMaterialGroup.group(for: materialKind)
        let targetRetention: Double
        if let policyTable, policyTable.isConverged(for: group) {
            targetRetention = policyTable.optimalRetention(
                group: group,
                difficulty: baseOutcome.nextState.difficulty,
                stability: baseOutcome.nextState.stability,
                fallbackRetention: parameters.requestRetention
            )
        } else {
            targetRetention = parameters.requestRetention
        }

        let effectiveParams = parameters.withRequestRetention(targetRetention)
        let rawInterval = nextIntervalDays(stability: baseOutcome.nextState.stability, parameters: effectiveParams)
        let finalInterval: Int
        if let dailyDueCounts {
            finalInterval = loadBalancedIntervalDays(
                baseDays: rawInterval,
                maximumIntervalDays: effectiveParams.maximumIntervalDays,
                dailyDueCounts: dailyDueCounts
            )
        } else {
            finalInterval = rawInterval
        }

        var adjustedState = baseOutcome.nextState
        adjustedState.scheduledDays = finalInterval
        adjustedState.dueAt = now.addingTimeInterval(Double(finalInterval) * 86400.0)
        return FSRSScheduleOutcome(
            nextState: adjustedState,
            predictedRetrievabilityNow: baseOutcome.predictedRetrievabilityNow,
            actualElapsedDays: baseOutcome.actualElapsedDays,
            scheduledIntervalDays: Double(finalInterval)
        )
    }

    /// 按相对 `now` 的自然日偏移统计未来到期负荷分布，供 `loadBalancedIntervalDays` 使用。
    public static func buildDailyDueCounts(
        dueDates: [Date],
        now: Date,
        calendar: Calendar = .current
    ) -> [Int: Int] {
        let todayStart = calendar.startOfDay(for: now)
        var counts: [Int: Int] = [:]
        counts.reserveCapacity(min(dueDates.count, 128))
        for due in dueDates {
            let dueStart = calendar.startOfDay(for: due)
            let dayOffset = calendar.dateComponents([.day], from: todayStart, to: dueStart).day ?? 0
            if dayOffset >= 1 {
                counts[dayOffset, default: 0] += 1
            }
        }
        return counts
    }

    private static func initialStability(rating: MemoryReviewRating, weights w: [Double]) -> Double {
        let idx = max(0, min(3, rating.rawValue - 1))
        return w[idx]
    }

    private static func nextDifficulty(current d: Double, rating: MemoryReviewRating, d0Easy: Double, weights w: [Double]) -> Double {
        let delta = -w[6] * (Double(rating.rawValue) - 3.0)
        let damped = d + delta * ((10.0 - d) / 9.0)
        let meanReverted = w[7] * d0Easy + (1.0 - w[7]) * damped
        return clampDifficulty(meanReverted)
    }

    private static func clampDifficulty(_ d: Double) -> Double {
        min(10.0, max(1.0, d))
    }
}
