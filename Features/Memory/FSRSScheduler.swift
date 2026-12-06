import Foundation

/// 正式验证版 FSRS-5（Free Spaced Repetition Scheduler v5）算法核心（第 13.4 / 13.5 节）：
/// 采用开源 FSRS-5 标准 19 参数权重与时间衰减忘却曲线：
/// `R(t, S) = (1 + FACTOR * t / S)^DECAY`，其中在 `t == S` 时可提取概率 `R == 0.90`。
public struct FSRSParameters: Hashable, Codable, Sendable {
    public static let decay: Double = -0.5
    public static let factor: Double = 19.0 / 81.0

    public var requestRetention: Double
    public var maximumIntervalDays: Int
    public var weights: [Double]

    public static let `default` = FSRSParameters(
        requestRetention: 0.90,
        maximumIntervalDays: 36500,
        weights: [
            0.40255, 1.18385, 3.17300, 15.69105,
            7.19490, 0.53450, 1.46040, 0.00460,
            1.54575, 0.11920, 1.01925, 1.93950,
            0.11000, 0.29605, 2.26980, 0.23150,
            2.98980, 0.51655, 0.66210
        ]
    )

    public init(requestRetention: Double, maximumIntervalDays: Int, weights: [Double]) {
        self.requestRetention = max(0.70, min(0.99, requestRetention))
        self.maximumIntervalDays = max(1, maximumIntervalDays)
        self.weights = weights.count == 19 ? weights : Self.default.weights
    }
}

public struct FSRSScheduleOutcome: Hashable, Sendable {
    public let nextState: FSRSCardState
    public let predictedRetrievabilityNow: Double
    public let actualElapsedDays: Double
    public let scheduledIntervalDays: Double
}

public enum FSRSScheduler {
    public static let algorithmVersion = "FSRS-5.0"
    public static let parameterVersion = "default-19w"

    public static func currentRetrievability(
        stability: Double,
        elapsedDays: Double
    ) -> Double {
        guard stability > 0.0 else { return 0.0 }
        let safeElapsed = max(0.0, elapsedDays)
        return pow(1.0 + FSRSParameters.factor * safeElapsed / stability, FSRSParameters.decay)
    }

    public static func schedule(
        state: FSRSCardState,
        rating: MemoryReviewRating,
        now: Date = Date(),
        parameters: FSRSParameters = .default
    ) -> FSRSScheduleOutcome {
        let w = parameters.weights
        let elapsedDays: Double
        if let lastReviewed = state.lastReviewedAt {
            elapsedDays = max(0.0, now.timeIntervalSince(lastReviewed) / 86400.0)
        } else {
            elapsedDays = 0.0
        }

        let g = Double(rating.rawValue)

        // 首次学习或尚未建立记忆状态的新卡片
        if state.phase == .new || state.stability <= 0.0 {
            let s0 = max(0.05, initialStability(rating: rating, weights: w))
            let d0 = clampDifficulty(w[4] - exp(w[5] * (g - 1.0)) + 1.0)
            let nextDays: Double
            let nextPhase: FSRSCardPhase
            let dueDate: Date
            if rating == .again {
                // 连续再学习：失败后在 10 分钟后再次提取练习，不欺骗性拉长间隔
                nextDays = 0
                nextPhase = .learning
                dueDate = now.addingTimeInterval(600)
            } else {
                nextDays = Double(nextIntervalDays(stability: s0, parameters: parameters))
                nextPhase = .review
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
                lastReviewedAt: now
            )
            return FSRSScheduleOutcome(
                nextState: updated,
                predictedRetrievabilityNow: rating == .again ? 0.0 : 1.0,
                actualElapsedDays: 0,
                scheduledIntervalDays: nextDays
            )
        }

        let retrievability = currentRetrievability(stability: state.stability, elapsedDays: elapsedDays)
        let d0Easy = clampDifficulty(w[4] - exp(w[5] * (4.0 - 1.0)) + 1.0)
        let nextD = nextDifficulty(current: state.difficulty, rating: rating, d0Easy: d0Easy, weights: w)

        let nextS: Double
        if elapsedDays < 1.0 && state.phase != .review {
            // 同日短时再学习更新公式 S * exp(w17 * (G - 3 + w18))
            nextS = max(0.05, state.stability * exp(w[17] * (g - 3.0 + w[18])))
        } else if rating == .again {
            // 遗忘衰落更新（FSRS-5 forgetting curve）
            let forgetS = w[11]
                * pow(nextD, -w[12])
                * max(0.01, pow(state.stability + 1.0, w[13]) - 1.0)
                * exp(w[14] * (1.0 - retrievability))
            nextS = max(0.05, min(state.stability, forgetS))
        } else {
            // 间隔回忆成功增强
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

        let nextDays: Double
        let nextPhase: FSRSCardPhase
        let dueDate: Date
        if rating == .again {
            nextDays = 0
            nextPhase = .relearning
            dueDate = now.addingTimeInterval(600)
        } else {
            nextDays = Double(nextIntervalDays(stability: nextS, parameters: parameters))
            nextPhase = .review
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
            lastReviewedAt: now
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

    private static func nextIntervalDays(stability: Double, parameters: FSRSParameters) -> Int {
        let raw = (stability / FSRSParameters.factor) * (pow(parameters.requestRetention, 1.0 / FSRSParameters.decay) - 1.0)
        return max(1, min(parameters.maximumIntervalDays, Int(raw.rounded())))
    }
}
