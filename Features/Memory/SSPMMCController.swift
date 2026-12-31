import Foundation
import os

/// M5 第 3 层：SSP-MMC（Stochastic Shortest Path – Minimize Memorization Cost）180+ 天最短时间最优控制器：
/// - 以「推至 `S >= S_target`（默认 180 天，可配 365 天）不遗忘稳态所需总期望耗时最少」为唯一优化目标，
///   在二维离散网格 `D ∈ [1, 10] (N_D = 20) × ln S ∈ [ln 0.1, ln S_target] (N_S = 64)` 上求解贝尔曼最优性方程；
/// - 覆盖全部 3 个材料组（完整囊括 `MemoryMaterialKind` 全部 8 枚举与历史 `nil`），三组共享一次状态转移预计算，
///   每组独立按 95 分位截尾（Winsorization）统计个人作答成本并求解 `V*(D, S)` 与最优目标留存率策略表 `π*(D, S)`；
/// - 提供基于 `V*(D, S)` 与同组未毕业显式卡中位数的水蛭卡（Leech）判据与半年稳态毕业判定。
public enum SSPMMCController {
    public static let defaultTargetStabilityDays: Double = 180.0
    public static let supportedTargetDaysOptions: [Double] = [180.0, 365.0]
    public static let difficultyGridSize: Int = 20
    public static let stabilityGridSize: Int = 64
    public static let minGridStability: Double = 0.1
    public static let candidateRetentions: [Double] = (0..<27).map { 0.70 + 0.01 * Double($0) }
    public static let convergenceToleranceSeconds: Double = 0.001
    public static let maxValueIterationRounds: Int = 1000
    public static let minGroupLogsForPersonalCost: Int = 50
    public static let minLapseCostRatio: Double = 2.2
    public static let minCohortSizeForLeech: Int = 20
    public static let leechCostMultiplier: Double = 3.0
    public static let leechMinimumLapses: Int = 3
    public static let defaultACTRExponent: Double = 0.65
    public static let defaultACTRBaseRatio: Double = 0.711
    public static let defaultACTRSlopeRatio: Double = 1.00
    public static let minExplicitLogsForRatingDistribution: Int = 30
    public static let maxExamSprintHorizonDays: Int = 45

    /// 成功的回忆条件下 `(Hard, Good, Easy)` 经验条件转移分布（消除贝尔曼方程与 ARTS / 4 档调度的模型失配）。
    public struct RatingDistribution: Hashable, Codable, Sendable {
        public let hardWeight: Double
        public let goodWeight: Double
        public let easyWeight: Double
        public let sampleCount: Int

        public static let singleGood = RatingDistribution(hardWeight: 0.0, goodWeight: 1.0, easyWeight: 0.0, sampleCount: 0)
        public static let empiricalPrior = RatingDistribution(hardWeight: 0.10, goodWeight: 0.80, easyWeight: 0.10, sampleCount: 0)

        public var isMultiRating: Bool {
            hardWeight > 1e-6 || easyWeight > 1e-6
        }

        public init(hardWeight: Double, goodWeight: Double, easyWeight: Double, sampleCount: Int = 0) {
            let h = max(0.0, hardWeight)
            let g = max(0.0, goodWeight)
            let e = max(0.0, easyWeight)
            let sum = h + g + e
            if sum > 1e-9 {
                self.hardWeight = h / sum
                self.goodWeight = g / sum
                self.easyWeight = e / sum
            } else {
                self.hardWeight = 0.0
                self.goodWeight = 1.0
                self.easyWeight = 0.0
            }
            self.sampleCount = sampleCount
        }

        /// 从全部显式成功复习日志（含二键 ARTS 实际输出与 4 档显式评分）估计条件转移分布，
        /// 保证默认二键模式下贝尔曼期望转移与运行时调度器分布一致（满 30 条启用 Dirichlet 平滑估计）。
        public static func estimate(from logs: [ReviewTrainingLogRecord]) -> RatingDistribution {
            var h = 0
            var g = 0
            var e = 0
            for log in logs where !log.isImplicitReview && log.recalledSuccessfully {
                switch log.userRating {
                case .hard: h += 1
                case .good: g += 1
                case .easy: e += 1
                case .again: break
                }
            }
            let total = h + g + e
            guard total >= SSPMMCController.minExplicitLogsForRatingDistribution else {
                return .singleGood
            }
            // Dirichlet 温和先验（伪计数 10），防小样本极端概率坍缩
            let priorN = 10.0
            let wH = Double(h) + priorN * empiricalPrior.hardWeight
            let wG = Double(g) + priorN * empiricalPrior.goodWeight
            let wE = Double(e) + priorN * empiricalPrior.easyWeight
            return RatingDistribution(hardWeight: wH, goodWeight: wG, easyWeight: wE, sampleCount: total)
        }
    }

    /// 单材料组个人/冷启动时间成本画像（秒），耦合 ACT-R 检索时延曲线：
    /// `c_recall(R) = actrBaseSeconds + actrSlopeSeconds * ((1 - R) / R)^actrExponent`。
    public struct MaterialCostProfile: Hashable, Codable, Sendable {
        public let group: MemoryMaterialGroup
        public let recallSeconds: Double
        public let lapseSeconds: Double
        public let actrBaseSeconds: Double
        public let actrSlopeSeconds: Double
        public let actrExponent: Double
        public let sampleCount: Int
        public let usesPersonalStatistics: Bool
        public let usesPersonalACTRFit: Bool

        public init(
            group: MemoryMaterialGroup,
            recallSeconds: Double,
            lapseSeconds: Double,
            actrBaseSeconds: Double? = nil,
            actrSlopeSeconds: Double? = nil,
            actrExponent: Double = SSPMMCController.defaultACTRExponent,
            sampleCount: Int = 0,
            usesPersonalStatistics: Bool = false,
            usesPersonalACTRFit: Bool = false
        ) {
            let safeRecall = max(0.5, recallSeconds)
            let safeLapse = max(safeRecall * SSPMMCController.minLapseCostRatio, lapseSeconds)
            let safeExp = max(0.25, min(1.5, actrExponent))
            let resolvedBase = max(0.4, actrBaseSeconds ?? (safeRecall * SSPMMCController.defaultACTRBaseRatio))
            let resolvedSlope = max(0.0, actrSlopeSeconds ?? (safeRecall * SSPMMCController.defaultACTRSlopeRatio))
            self.group = group
            self.recallSeconds = safeRecall
            self.lapseSeconds = safeLapse
            self.actrBaseSeconds = resolvedBase
            self.actrSlopeSeconds = resolvedSlope
            self.actrExponent = safeExp
            self.sampleCount = sampleCount
            self.usesPersonalStatistics = usesPersonalStatistics
            self.usesPersonalACTRFit = usesPersonalACTRFit
        }

        /// 常成本构造函数（用于对照实验与回归基准）。
        public static func constantCost(
            group: MemoryMaterialGroup,
            recallSeconds: Double,
            lapseSeconds: Double
        ) -> MaterialCostProfile {
            MaterialCostProfile(
                group: group,
                recallSeconds: recallSeconds,
                lapseSeconds: lapseSeconds,
                actrBaseSeconds: recallSeconds,
                actrSlopeSeconds: 0.0,
                actrExponent: SSPMMCController.defaultACTRExponent
            )
        }

        /// 计算给定提取概率 `R` 下的 ACT-R 期望检索耗时（秒）。
        @inline(__always)
        public func recallCostSeconds(atRetrievability r: Double) -> Double {
            guard actrSlopeSeconds > 1e-9 else { return recallSeconds }
            let clampedR = min(0.99, max(0.05, r))
            let difficultyFactor = pow((1.0 - clampedR) / clampedR, actrExponent)
            return max(0.5, actrBaseSeconds + actrSlopeSeconds * difficultyFactor)
        }
    }

    /// 单个材料组的二维贝尔曼价值函数 `V*(D, S)` 与最优提取概率策略表 `π*(D, S)`。
    public struct GroupPolicySurface: Hashable, Sendable {
        public let group: MemoryMaterialGroup
        public let costProfile: MaterialCostProfile
        public let valueGrid: [Double]
        public let policyRetentionGrid: [Double]
        public let converged: Bool
        public let iterations: Int
        public let maxResidualSeconds: Double
        public let valueCapSeconds: Double
        /// 相对固定 R=0.90 策略的真实贝尔曼期望成本节省比例（基于同网格策略评估计算，零硬编码）。
        public let estimatedSavingRatioVsFixed90: Double
    }

    /// 三材料组完整 SSP-MMC 策略快照（纯值类型 `Sendable`，可在后台计算后零锁发布至主线程）。
    public struct PolicyTable: Hashable, Sendable {
        public let targetStabilityDays: Double
        public let parametersVersion: String
        public let paretoPreset: RetentionParetoPreset
        public let ratingDistribution: RatingDistribution
        public let difficultyGridSize: Int
        public let stabilityGridSize: Int
        public let minStability: Double
        public let surfaces: [MemoryMaterialGroup: GroupPolicySurface]
        public let solveElapsedMs: Double

        public var allConverged: Bool {
            MemoryMaterialGroup.allCases.allSatisfy { surfaces[$0]?.converged == true }
        }

        public func isConverged(for group: MemoryMaterialGroup) -> Bool {
            surfaces[group]?.converged == true
        }

        public func isGraduated(stability: Double) -> Bool {
            stability >= targetStabilityDays
        }

        /// 返回距离 `S_target` 稳态的对数进度 `[0, 1]`（用于极简进度条展示）。
        public func graduationProgress(stability: Double) -> Double {
            guard stability > 0.0 else { return 0.0 }
            if stability >= targetStabilityDays { return 1.0 }
            let lo = log(minStability)
            let hi = log(max(minStability * 2.0, targetStabilityDays))
            let cur = log(max(minStability, stability))
            return min(0.99, max(0.0, (cur - lo) / (hi - lo)))
        }

        /// 双线性插值查询从状态 `(D, S)` 到达 `S >= targetStabilityDays` 的最优剩余期望总耗时（秒）。
        public func expectedRemainingSeconds(
            group: MemoryMaterialGroup,
            difficulty: Double,
            stability: Double
        ) -> Double {
            if stability >= targetStabilityDays { return 0.0 }
            guard let surface = surfaces[group], surface.converged else { return 0.0 }
            return bilinearLookup(
                grid: surface.valueGrid,
                difficulty: difficulty,
                stability: stability
            )
        }

        /// 双线性插值查询状态 `(D, S)` 下的最优触发提取概率 `π*(D, S)`；未收敛时安全回退固定留存率。
        public func optimalRetention(
            group: MemoryMaterialGroup,
            difficulty: Double,
            stability: Double,
            fallbackRetention: Double = 0.87
        ) -> Double {
            guard let surface = surfaces[group], surface.converged else {
                return fallbackRetention
            }
            if stability >= targetStabilityDays {
                // 已达半年/一年稳态：按帕累托档位降入低频维护档，把每日复习配额让渡给未毕业卡片
                switch paretoPreset {
                case .timeSaverLongTerm:
                    return min(fallbackRetention, 0.76)
                case .balanced:
                    return min(fallbackRetention, 0.80)
                case .examSprintCore:
                    return max(0.86, min(fallbackRetention, 0.89))
                }
            }
            let raw = bilinearLookup(
                grid: surface.policyRetentionGrid,
                difficulty: difficulty,
                stability: stability
            )
            return min(0.96, max(0.70, raw))
        }

        /// 水蛭卡判据：`lapses >= 3` 且 `V*(D, S) > 3.0 * median(V*)`；
        /// 中位数仅在同材料组、未毕业（`S < S_target`）且已有显式复习（`reps > 0`）的卡片上计算，样本不足 20 张时不判定。
        public func evaluateLeech(
            cardID: UUID,
            difficulty: Double,
            stability: Double,
            lapses: Int,
            group: MemoryMaterialGroup,
            cohortStates: [(difficulty: Double, stability: Double, reps: Int)],
            sourceDocumentFingerprint: String? = nil,
            sourcePageIndex: Int? = nil
        ) -> LeechInterventionHint {
            let cardV = expectedRemainingSeconds(group: group, difficulty: difficulty, stability: stability)
            guard let surface = surfaces[group], surface.converged else {
                return LeechInterventionHint(
                    cardID: cardID,
                    isHighCostLeech: false,
                    expectedRemainingSeconds: cardV,
                    groupMedianRemainingSeconds: 0.0,
                    lapses: lapses,
                    sourceDocumentFingerprint: sourceDocumentFingerprint,
                    sourcePageIndex: sourcePageIndex
                )
            }

            var cohortCosts: [Double] = []
            cohortCosts.reserveCapacity(cohortStates.count)
            for item in cohortStates {
                guard item.reps > 0,
                      item.stability > 0.0,
                      item.stability < targetStabilityDays else {
                    continue
                }
                let v = bilinearLookup(
                    grid: surface.valueGrid,
                    difficulty: item.difficulty,
                    stability: item.stability
                )
                cohortCosts.append(v)
            }

            guard cohortCosts.count >= SSPMMCController.minCohortSizeForLeech else {
                return LeechInterventionHint(
                    cardID: cardID,
                    isHighCostLeech: false,
                    expectedRemainingSeconds: cardV,
                    groupMedianRemainingSeconds: 0.0,
                    lapses: lapses,
                    sourceDocumentFingerprint: sourceDocumentFingerprint,
                    sourcePageIndex: sourcePageIndex
                )
            }

            cohortCosts.sort()
            let mid = cohortCosts.count / 2
            let medianV: Double = (cohortCosts.count % 2 == 1)
                ? cohortCosts[mid]
                : 0.5 * (cohortCosts[mid - 1] + cohortCosts[mid])

            let isLeech = lapses >= SSPMMCController.leechMinimumLapses
                && stability < targetStabilityDays
                && stability > 0.0
                && medianV > 1e-6
                && cardV > SSPMMCController.leechCostMultiplier * medianV

            return LeechInterventionHint(
                cardID: cardID,
                isHighCostLeech: isLeech,
                expectedRemainingSeconds: cardV,
                groupMedianRemainingSeconds: medianV,
                lapses: lapses,
                sourceDocumentFingerprint: sourceDocumentFingerprint,
                sourcePageIndex: sourcePageIndex
            )
        }

        /// 针对 `MemoryCardRecord` 集合的便捷水蛭卡评估接口。
        public func evaluateLeech(
            for card: MemoryCardRecord,
            allCards: [MemoryCardRecord]
        ) -> LeechInterventionHint {
            let group = MemoryMaterialGroup.group(for: card.materialKind)
            let cohort = allCards
                .filter { MemoryMaterialGroup.group(for: $0.materialKind) == group }
                .map { ($0.fsrsState.difficulty, $0.fsrsState.stability, $0.fsrsState.reps) }
            return evaluateLeech(
                cardID: card.id,
                difficulty: card.fsrsState.difficulty,
                stability: card.fsrsState.stability,
                lapses: card.fsrsState.lapses,
                group: group,
                cohortStates: cohort,
                sourceDocumentFingerprint: card.sourceSnapshot?.documentFingerprint,
                sourcePageIndex: card.sourceSnapshot?.pageIndex
            )
        }

        /// 针对生词本 `SavedDictionaryEntry` 集合的便捷水蛭卡评估接口。
        public func evaluateVocabularyLeech(
            for entry: SavedDictionaryEntry,
            vocabStates: [UUID: FSRSCardState]
        ) -> LeechInterventionHint {
            let st = vocabStates[entry.id] ?? FSRSCardState()
            let cohort = vocabStates.values.map { ($0.difficulty, $0.stability, $0.reps) }
            return evaluateLeech(
                cardID: entry.id,
                difficulty: st.difficulty,
                stability: st.stability,
                lapses: st.lapses,
                group: .vocabularyTerm,
                cohortStates: cohort,
                sourceDocumentFingerprint: entry.documentFingerprint.isEmpty ? nil : entry.documentFingerprint,
                sourcePageIndex: entry.pageIndex
            )
        }

        private func bilinearLookup(grid: [Double], difficulty: Double, stability: Double) -> Double {
            let nd = difficultyGridSize
            let ns = stabilityGridSize
            let logMin = log(minStability)
            let logMax = log(max(minStability * 2.0, targetStabilityDays))

            let clampedD = min(10.0, max(1.0, difficulty))
            let dPos = min(Double(nd - 1) - 1e-9, max(0.0, (clampedD - 1.0) / 9.0 * Double(nd - 1)))
            let i0 = Int(dPos)
            let i1 = min(nd - 1, i0 + 1)
            let fd = dPos - Double(i0)

            let clampedLogS = min(logMax, max(logMin, log(max(minStability, stability))))
            let sPos = min(Double(ns - 1) - 1e-9, max(0.0, (clampedLogS - logMin) / (logMax - logMin) * Double(ns - 1)))
            let j0 = Int(sPos)
            let j1 = min(ns - 1, j0 + 1)
            let fs = sPos - Double(j0)

            let v00 = grid[i0 * ns + j0]
            let v01 = grid[i0 * ns + j1]
            let v10 = grid[i1 * ns + j0]
            let v11 = grid[i1 * ns + j1]

            let top = v00 * (1.0 - fs) + v01 * fs
            let bot = v10 * (1.0 - fs) + v11 * fs
            return top * (1.0 - fd) + bot * fd
        }
    }

    // MARK: - 个人时间成本估计（按材料组 95 分位截尾 + ACT-R 检索时延曲线 OLS 个人拟合）

    public static func estimateCostProfiles(
        from logs: [ReviewTrainingLogRecord]
    ) -> [MemoryMaterialGroup: MaterialCostProfile] {
        var result: [MemoryMaterialGroup: MaterialCostProfile] = [:]

        for group in MemoryMaterialGroup.allCases {
            var allMs: [Int] = []
            var recalledMs: [Int] = []
            var lapsedMs: [Int] = []
            var actrPairs: [(r: Double, ms: Int)] = []
            var motorOverheadPairs: [(totalMs: Int, pureMs: Int)] = []

            for log in logs where !log.isImplicitReview {
                // 优先采用完整交互耗时 totalInteractionMs（含手写与核对）反映 SSP-MMC 真实总成本
                guard MemoryMaterialGroup.group(for: log.materialKind) == group,
                      let ms = ReviewTrainingLogRecord.sanitizeLatencyMs(log.totalInteractionMs ?? log.recallLatencyMs) else {
                    continue
                }
                allMs.append(ms)
                if log.recalledSuccessfully {
                    recalledMs.append(ms)
                    if let r = log.predictedRetrievability, r >= 0.15, r <= 0.985 {
                        // 手写默写卡仅用纯检索耗时 recallLatencyMs 拟合 ACT-R 斜率，防止按需手写动作耗时污染低 R 斜率
                        let retrievalOnlyMs: Int
                        if log.hadHandwrittenAttempt,
                           let pureMs = ReviewTrainingLogRecord.sanitizeLatencyMs(log.recallLatencyMs) {
                            retrievalOnlyMs = pureMs
                            motorOverheadPairs.append((totalMs: ms, pureMs: pureMs))
                        } else {
                            retrievalOnlyMs = ms
                            motorOverheadPairs.append((totalMs: ms, pureMs: ms))
                        }
                        actrPairs.append((r, retrievalOnlyMs))
                    }
                } else {
                    lapsedMs.append(ms)
                }
            }

            guard allMs.count >= minGroupLogsForPersonalCost else {
                result[group] = MaterialCostProfile(
                    group: group,
                    recallSeconds: group.coldStartRecallSeconds,
                    lapseSeconds: group.coldStartLapseSeconds,
                    sampleCount: allMs.count,
                    usesPersonalStatistics: false,
                    usesPersonalACTRFit: false
                )
                continue
            }

            let winsorizedAll = ARTSRatingMapper.winsorizeAscending(allMs)
            let capMs = winsorizedAll.p95CapMs ?? Int.max

            func winsorizedMeanSec(_ samples: [Int]) -> Double? {
                guard !samples.isEmpty else { return nil }
                var sum = 0.0
                for v in samples {
                    sum += Double(min(v, capMs))
                }
                return (sum / Double(samples.count)) / 1000.0
            }

            let recallSec = max(
                0.5,
                winsorizedMeanSec(recalledMs)
                    ?? winsorizedMeanSec(allMs)
                    ?? group.coldStartRecallSeconds
            )
            let coldRatio = group.coldStartLapseSeconds / max(0.5, group.coldStartRecallSeconds)
            let rawLapseSec: Double
            if lapsedMs.count >= 5, let meanLapse = winsorizedMeanSec(lapsedMs) {
                // c_lapse = 遗忘当次耗时 + 一次重练耗时
                rawLapseSec = meanLapse + recallSec
            } else {
                rawLapseSec = recallSec * coldRatio
            }
            let lapseSec = max(rawLapseSec, recallSec * minLapseCostRatio)

            // 当存在 >= 50 条含 predictedRetrievability 的成功日志时，闭式 OLS 拟合个人 ACT-R 检索时延曲线
            var fitBase: Double? = nil
            var fitSlope: Double? = nil
            var usedPersonalACTR = false
            if actrPairs.count >= minGroupLogsForPersonalCost {
                var sumX = 0.0
                var sumY = 0.0
                let n = Double(actrPairs.count)
                var xs: [Double] = []
                var ys: [Double] = []
                xs.reserveCapacity(actrPairs.count)
                ys.reserveCapacity(actrPairs.count)
                for pair in actrPairs {
                    let x = pow((1.0 - pair.r) / pair.r, defaultACTRExponent)
                    let y = Double(min(pair.ms, capMs)) / 1000.0
                    xs.append(x)
                    ys.append(y)
                    sumX += x
                    sumY += y
                }
                let meanX = sumX / n
                let meanY = sumY / n
                var varX = 0.0
                var covXY = 0.0
                for idx in xs.indices {
                    let dx = xs[idx] - meanX
                    varX += dx * dx
                    covXY += dx * (ys[idx] - meanY)
                }
                if varX > 1e-4 {
                    let rawSlope = covXY / varX
                    let clampedSlope = max(0.0, min(recallSec * 3.0, rawSlope))
                    // 与 recallSec / y 同口径应用 95 分位截尾 capMs，防止单条超长手写挂机拉偏基础耗时
                    var winsorizedMotorSumMs = 0.0
                    for pair in motorOverheadPairs {
                        let cappedTotal = min(pair.totalMs, capMs)
                        let cappedPure = min(pair.pureMs, capMs)
                        winsorizedMotorSumMs += Double(max(0, cappedTotal - cappedPure))
                    }
                    let meanMotorOverheadSec = motorOverheadPairs.isEmpty
                        ? 0.0
                        : (winsorizedMotorSumMs / Double(motorOverheadPairs.count)) / 1000.0
                    let clampedBase = max(0.5, meanY - clampedSlope * meanX + meanMotorOverheadSec)
                    fitBase = clampedBase
                    fitSlope = clampedSlope
                    usedPersonalACTR = true
                }
            }

            result[group] = MaterialCostProfile(
                group: group,
                recallSeconds: recallSec,
                lapseSeconds: lapseSec,
                actrBaseSeconds: fitBase,
                actrSlopeSeconds: fitSlope,
                actrExponent: defaultACTRExponent,
                sampleCount: allMs.count,
                usesPersonalStatistics: true,
                usesPersonalACTRFit: usedPersonalACTR
            )
        }

        return result
    }

    // MARK: - 贝尔曼值迭代求解器（三材料组共享一次状态转移预计算）

    private struct BilinearTarget {
        let isTerminal: Bool
        let idx00: Int
        let idx01: Int
        let idx10: Int
        let idx11: Int
        let w00: Double
        let w01: Double
        let w10: Double
        let w11: Double

        static let terminal = BilinearTarget(
            isTerminal: true,
            idx00: 0, idx01: 0, idx10: 0, idx11: 0,
            w00: 0, w01: 0, w10: 0, w11: 0
        )

        @inline(__always)
        func evaluate(_ grid: [Double]) -> Double {
            if isTerminal { return 0.0 }
            return w00 * grid[idx00]
                + w01 * grid[idx01]
                + w10 * grid[idx10]
                + w11 * grid[idx11]
        }
    }

    private struct PrecomputedActionTransition {
        let retention: Double
        let hardTarget: BilinearTarget
        let goodTarget: BilinearTarget
        let easyTarget: BilinearTarget
        let failTarget: BilinearTarget
    }

    private struct PolicyCacheKey: Hashable, Sendable {
        let weights: [Double]
        let targetStabilityDays: Double
        let paretoPreset: RetentionParetoPreset
        let ratingDistribution: RatingDistribution
        let vocabProfile: MaterialCostProfile
        let conceptProfile: MaterialCostProfile
        let derivProfile: MaterialCostProfile
    }

    private static let policyCacheLock = OSAllocatedUnfairLock<[PolicyCacheKey: PolicyTable]>(initialState: [:])

    public static func solvePolicyTable(
        parameters: FSRSParameters = .default,
        targetStabilityDays: Double = defaultTargetStabilityDays,
        reviewLogs: [ReviewTrainingLogRecord] = [],
        customCostProfiles: [MemoryMaterialGroup: MaterialCostProfile]? = nil,
        paretoPreset: RetentionParetoPreset = .balanced,
        ratingDistribution: RatingDistribution? = nil,
        bypassCache: Bool = false
    ) -> PolicyTable {
        let tStart = CFAbsoluteTimeGetCurrent()
        let clampedTarget = max(30.0, min(3650.0, targetStabilityDays))
        let w = FSRSParameters.normalizeWeights(parameters.weights)
        let profiles = customCostProfiles ?? estimateCostProfiles(from: reviewLogs)
        let resolvedRatingDist = ratingDistribution ?? RatingDistribution.estimate(from: reviewLogs)

        let vocabP = profiles[.vocabularyTerm] ?? MaterialCostProfile(
            group: .vocabularyTerm,
            recallSeconds: MemoryMaterialGroup.vocabularyTerm.coldStartRecallSeconds,
            lapseSeconds: MemoryMaterialGroup.vocabularyTerm.coldStartLapseSeconds
        )
        let conceptP = profiles[.conceptDefinition] ?? MaterialCostProfile(
            group: .conceptDefinition,
            recallSeconds: MemoryMaterialGroup.conceptDefinition.coldStartRecallSeconds,
            lapseSeconds: MemoryMaterialGroup.conceptDefinition.coldStartLapseSeconds
        )
        let derivP = profiles[.derivationOcclusion] ?? MaterialCostProfile(
            group: .derivationOcclusion,
            recallSeconds: MemoryMaterialGroup.derivationOcclusion.coldStartRecallSeconds,
            lapseSeconds: MemoryMaterialGroup.derivationOcclusion.coldStartLapseSeconds
        )

        let cacheKey = PolicyCacheKey(
            weights: w,
            targetStabilityDays: clampedTarget,
            paretoPreset: paretoPreset,
            ratingDistribution: resolvedRatingDist,
            vocabProfile: vocabP,
            conceptProfile: conceptP,
            derivProfile: derivP
        )
        if !bypassCache, let cached = policyCacheLock.withLock({ $0[cacheKey] }) {
            return cached
        }

        let nd = difficultyGridSize
        let ns = stabilityGridSize
        let logMin = log(minGridStability)
        let logMax = log(clampedTarget)
        let invLogSpan = 1.0 / max(1e-9, logMax - logMin)
        let dStepScale = Double(nd - 1) / 9.0
        let sStepScale = Double(ns - 1) * invLogSpan

        let d0Easy = min(10.0, max(1.0, w[4] - exp(w[5] * 3.0) + 1.0))
        let expW8 = exp(w[8])

        var dGrid = [Double](repeating: 1.0, count: nd)
        for i in 0..<nd {
            dGrid[i] = 1.0 + 9.0 * Double(i) / Double(nd - 1)
        }
        var sGrid = [Double](repeating: minGridStability, count: ns)
        for j in 0..<ns {
            sGrid[j] = exp(logMin + (logMax - logMin) * Double(j) / Double(ns - 1))
        }
        sGrid[ns - 1] = clampedTarget

        @inline(__always)
        func makeTarget(d: Double, s: Double) -> BilinearTarget {
            if s >= clampedTarget { return .terminal }
            let dPos = min(Double(nd - 1) - 1e-9, max(0.0, (d - 1.0) * dStepScale))
            let i0 = Int(dPos)
            let i1 = min(nd - 1, i0 + 1)
            let fd = dPos - Double(i0)

            let ls = log(max(minGridStability, s))
            let sPos = min(Double(ns - 1) - 1e-9, max(0.0, (ls - logMin) * sStepScale))
            let j0 = Int(sPos)
            let j1 = min(ns - 1, j0 + 1)
            let fs = sPos - Double(j0)

            let row0 = i0 * ns
            let row1 = i1 * ns
            let omfd = 1.0 - fd
            let omfs = 1.0 - fs
            return BilinearTarget(
                isTerminal: false,
                idx00: row0 + j0,
                idx01: row0 + j1,
                idx10: row1 + j0,
                idx11: row1 + j1,
                w00: omfd * omfs,
                w01: omfd * fs,
                w10: fd * omfs,
                w11: fd * fs
            )
        }

        // 1. 一次预计算全部 (D_i, S_j, R_a) 状态转移与双线性插值坐标（三材料组共享，支持 Hard/Good/Easy 期望转移）
        let actionCount = candidateRetentions.count
        let nonTerminalSCount = ns - 1
        let useMultiRating = resolvedRatingDist.isMultiRating
        let pHard = resolvedRatingDist.hardWeight
        let pGood = resolvedRatingDist.goodWeight
        let pEasy = resolvedRatingDist.easyWeight

        var transitions: [PrecomputedActionTransition] = []
        transitions.reserveCapacity(nd * nonTerminalSCount * actionCount)

        for i in 0..<nd {
            let d = dGrid[i]
            let dHard = nextDifficulty(current: d, ratingRaw: 2.0, d0Easy: d0Easy, w: w)
            let dGood = nextDifficulty(current: d, ratingRaw: 3.0, d0Easy: d0Easy, w: w)
            let dEasy = nextDifficulty(current: d, ratingRaw: 4.0, d0Easy: d0Easy, w: w)
            let dFail = nextDifficulty(current: d, ratingRaw: 1.0, d0Easy: d0Easy, w: w)

            for j in 0..<nonTerminalSCount {
                let s = sGrid[j]
                let sPowNegW9 = pow(max(0.05, s), -w[9])
                let sPlus1Term = max(0.01, pow(s + 1.0, w[13]) - 1.0)
                let forgetBase = w[11] * pow(dFail, -w[12]) * sPlus1Term
                let recallBaseGood = expW8 * (11.0 - dGood) * sPowNegW9
                let recallBaseHard = expW8 * (11.0 - dHard) * sPowNegW9 * w[15]
                let recallBaseEasy = expW8 * (11.0 - dEasy) * sPowNegW9 * w[16]

                for a in 0..<actionCount {
                    let r = candidateRetentions[a]
                    let oneMinusR = 1.0 - r
                    let expTerm = exp(w[10] * oneMinusR) - 1.0
                    let sGood = max(0.05, s * max(1.0, 1.0 + recallBaseGood * expTerm))
                    let goodT = makeTarget(d: dGood, s: sGood)

                    let hardT: BilinearTarget
                    let easyT: BilinearTarget
                    if useMultiRating {
                        let sHard = max(0.05, s * max(1.0, 1.0 + recallBaseHard * expTerm))
                        let sEasy = max(0.05, s * max(1.0, 1.0 + recallBaseEasy * expTerm))
                        hardT = makeTarget(d: dHard, s: sHard)
                        easyT = makeTarget(d: dEasy, s: sEasy)
                    } else {
                        hardT = goodT
                        easyT = goodT
                    }

                    let forgetS = forgetBase * exp(w[14] * oneMinusR)
                    let sFail = max(0.05, min(s, forgetS))

                    transitions.append(PrecomputedActionTransition(
                        retention: r,
                        hardTarget: hardT,
                        goodTarget: goodT,
                        easyTarget: easyT,
                        failTarget: makeTarget(d: dFail, s: sFail)
                    ))
                }
            }
        }

        // 2. 分材料组执行 ACT-R 时延耦合 + 帕累托 (α, β) 的 Gauss-Seidel 值迭代
        let reviewAlpha = paretoPreset.reviewEffortWeight
        let lapseBeta = paretoPreset.lapsePenaltyWeight
        var surfaces: [MemoryMaterialGroup: GroupPolicySurface] = [:]
        surfaces.reserveCapacity(MemoryMaterialGroup.allCases.count)

        for group in MemoryMaterialGroup.allCases {
            let profile = profiles[group] ?? MaterialCostProfile(
                group: group,
                recallSeconds: group.coldStartRecallSeconds,
                lapseSeconds: group.coldStartLapseSeconds
            )
            let trueRecallCostsByAction = candidateRetentions.map { profile.recallCostSeconds(atRetrievability: $0) }
            let recallCostsByAction = trueRecallCostsByAction.map { reviewAlpha * $0 }
            let effectiveLapse = max(profile.recallSeconds * 0.5, profile.lapseSeconds * lapseBeta)
            let vCap = max(3600.0, 100.0 * max(profile.lapseSeconds, effectiveLapse))

            var valueGrid = [Double](repeating: 0.0, count: nd * ns)
            var policyGrid = [Double](repeating: 0.88, count: nd * ns)
            var policyActionIdxGrid = [Int](repeating: min(actionCount - 1, 18), count: nd * ns)

            var converged = false
            var rounds = 0
            var lastResidual = Double.infinity

            transitions.withUnsafeBufferPointer { trBuf in
                recallCostsByAction.withUnsafeBufferPointer { rcBuf in
                    valueGrid.withUnsafeMutableBufferPointer { vBuf in
                        policyGrid.withUnsafeMutableBufferPointer { pBuf in
                            policyActionIdxGrid.withUnsafeMutableBufferPointer { aBuf in
                                guard let trPtr = trBuf.baseAddress,
                                      let rcPtr = rcBuf.baseAddress,
                                      let vPtr = vBuf.baseAddress,
                                      let pPtr = pBuf.baseAddress,
                                      let aPtr = aBuf.baseAddress else { return }

                                for round in 1...maxValueIterationRounds {
                                    var maxDiff = 0.0
                                    for i in 0..<nd {
                                        let rowBase = i * ns
                                        let transRowBase = i * nonTerminalSCount
                                        var j = nonTerminalSCount - 1
                                        while j >= 0 {
                                            let gridIdx = rowBase + j
                                            let tStartIdx = (transRowBase + j) * actionCount
                                            var bestVal = vCap
                                            var bestR = 0.88
                                            var bestAct = min(actionCount - 1, 18)

                                            for a in 0..<actionCount {
                                                let tr = trPtr[tStartIdx + a]
                                                let r = tr.retention
                                                let cRecall = rcPtr[a]

                                                let gT = tr.goodTarget
                                                let vGood = gT.isTerminal
                                                    ? 0.0
                                                    : (gT.w00 * vPtr[gT.idx00] + gT.w01 * vPtr[gT.idx01] + gT.w10 * vPtr[gT.idx10] + gT.w11 * vPtr[gT.idx11])

                                                let vOk: Double
                                                if useMultiRating {
                                                    let hT = tr.hardTarget
                                                    let vHard = hT.isTerminal
                                                        ? 0.0
                                                        : (hT.w00 * vPtr[hT.idx00] + hT.w01 * vPtr[hT.idx01] + hT.w10 * vPtr[hT.idx10] + hT.w11 * vPtr[hT.idx11])
                                                    let eT = tr.easyTarget
                                                    let vEasy = eT.isTerminal
                                                        ? 0.0
                                                        : (eT.w00 * vPtr[eT.idx00] + eT.w01 * vPtr[eT.idx01] + eT.w10 * vPtr[eT.idx10] + eT.w11 * vPtr[eT.idx11])
                                                    vOk = pHard * vHard + pGood * vGood + pEasy * vEasy
                                                } else {
                                                    vOk = vGood
                                                }

                                                let fail = tr.failTarget
                                                let vFail = fail.isTerminal
                                                    ? 0.0
                                                    : (fail.w00 * vPtr[fail.idx00] + fail.w01 * vPtr[fail.idx01] + fail.w10 * vPtr[fail.idx10] + fail.w11 * vPtr[fail.idx11])
                                                let candidateVal = r * (cRecall + vOk) + (1.0 - r) * (effectiveLapse + vFail)
                                                if candidateVal < bestVal {
                                                    bestVal = candidateVal
                                                    bestR = r
                                                    bestAct = a
                                                }
                                            }

                                            if bestVal > vCap {
                                                bestVal = vCap
                                            }
                                            let diff = abs(bestVal - vPtr[gridIdx])
                                            if diff > maxDiff {
                                                maxDiff = diff
                                            }
                                            vPtr[gridIdx] = bestVal
                                            pPtr[gridIdx] = bestR
                                            aPtr[gridIdx] = bestAct
                                            j -= 1
                                        }
                                    }

                                    rounds = round
                                    lastResidual = maxDiff
                                    if maxDiff < convergenceToleranceSeconds {
                                        converged = true
                                        break
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // 以未加权的真实物理秒数（α=1, β=1）在同一转移矩阵上对比「当前策略 π*」与「固定 R=0.90」的真实期望耗时：
            // 均衡档直接复用已收敛的 valueGrid；省时/冲刺档额外以真实物理秒数评估 π*，杜绝 β=2.40 代理权重造成冲刺档虚报假节能。
            let fixed90ActionIdx = candidateRetentions.enumerated().min(by: { abs($0.element - 0.90) < abs($1.element - 0.90) })?.offset ?? 20
            let trueLapse = profile.lapseSeconds
            let trueVCap = max(3600.0, 100.0 * trueLapse)
            let isUnweightedPhysicalObjective = (abs(reviewAlpha - 1.0) < 1e-6 && abs(lapseBeta - 1.0) < 1e-6)
            var fixed90TrueGrid = [Double](repeating: 0.0, count: nd * ns)
            var policyTrueGrid = isUnweightedPhysicalObjective ? valueGrid : [Double](repeating: 0.0, count: nd * ns)
            if converged {
                transitions.withUnsafeBufferPointer { trBuf in
                    trueRecallCostsByAction.withUnsafeBufferPointer { trcBuf in
                        policyActionIdxGrid.withUnsafeBufferPointer { actBuf in
                            fixed90TrueGrid.withUnsafeMutableBufferPointer { fvBuf in
                                policyTrueGrid.withUnsafeMutableBufferPointer { pvBuf in
                                    guard let trPtr = trBuf.baseAddress,
                                          let trcPtr = trcBuf.baseAddress,
                                          let actPtr = actBuf.baseAddress,
                                          let fvPtr = fvBuf.baseAddress,
                                          let pvPtr = pvBuf.baseAddress else { return }
                                    let trueRecall90 = trcPtr[fixed90ActionIdx]

                                    for _ in 0..<180 {
                                        var maxDiffFixed = 0.0
                                        var maxDiffPol = 0.0
                                        for i in 0..<nd {
                                            let rowBase = i * ns
                                            let transRowBase = i * nonTerminalSCount
                                            var j = nonTerminalSCount - 1
                                            while j >= 0 {
                                                let gridIdx = rowBase + j
                                                let tStart = (transRowBase + j) * actionCount

                                                // 1) 固定 R=0.90 真实物理耗时评估
                                                let tr90 = trPtr[tStart + fixed90ActionIdx]
                                                let r90 = tr90.retention
                                                let g90 = tr90.goodTarget
                                                let vGood90 = g90.isTerminal
                                                    ? 0.0
                                                    : (g90.w00 * fvPtr[g90.idx00] + g90.w01 * fvPtr[g90.idx01] + g90.w10 * fvPtr[g90.idx10] + g90.w11 * fvPtr[g90.idx11])
                                                let vOk90: Double
                                                if useMultiRating {
                                                    let h90 = tr90.hardTarget
                                                    let vHard90 = h90.isTerminal
                                                        ? 0.0
                                                        : (h90.w00 * fvPtr[h90.idx00] + h90.w01 * fvPtr[h90.idx01] + h90.w10 * fvPtr[h90.idx10] + h90.w11 * fvPtr[h90.idx11])
                                                    let e90 = tr90.easyTarget
                                                    let vEasy90 = e90.isTerminal
                                                        ? 0.0
                                                        : (e90.w00 * fvPtr[e90.idx00] + e90.w01 * fvPtr[e90.idx01] + e90.w10 * fvPtr[e90.idx10] + e90.w11 * fvPtr[e90.idx11])
                                                    vOk90 = pHard * vHard90 + pGood * vGood90 + pEasy * vEasy90
                                                } else {
                                                    vOk90 = vGood90
                                                }
                                                let f90 = tr90.failTarget
                                                let vFail90 = f90.isTerminal
                                                    ? 0.0
                                                    : (f90.w00 * fvPtr[f90.idx00] + f90.w01 * fvPtr[f90.idx01] + f90.w10 * fvPtr[f90.idx10] + f90.w11 * fvPtr[f90.idx11])
                                                let nextF = min(trueVCap, r90 * (trueRecall90 + vOk90) + (1.0 - r90) * (trueLapse + vFail90))
                                                let dF = abs(nextF - fvPtr[gridIdx])
                                                if dF > maxDiffFixed { maxDiffFixed = dF }
                                                fvPtr[gridIdx] = nextF

                                                // 2) 非均衡档时同步以真实物理秒数评估当前策略 π*
                                                if !isUnweightedPhysicalObjective {
                                                    let actIdx = actPtr[gridIdx]
                                                    let trP = trPtr[tStart + actIdx]
                                                    let rP = trP.retention
                                                    let cRecP = trcPtr[actIdx]
                                                    let gP = trP.goodTarget
                                                    let vGoodP = gP.isTerminal
                                                        ? 0.0
                                                        : (gP.w00 * pvPtr[gP.idx00] + gP.w01 * pvPtr[gP.idx01] + gP.w10 * pvPtr[gP.idx10] + gP.w11 * pvPtr[gP.idx11])
                                                    let vOkP: Double
                                                    if useMultiRating {
                                                        let hP = trP.hardTarget
                                                        let vHardP = hP.isTerminal
                                                            ? 0.0
                                                            : (hP.w00 * pvPtr[hP.idx00] + hP.w01 * pvPtr[hP.idx01] + hP.w10 * pvPtr[hP.idx10] + hP.w11 * pvPtr[hP.idx11])
                                                        let eP = trP.easyTarget
                                                        let vEasyP = eP.isTerminal
                                                            ? 0.0
                                                            : (eP.w00 * pvPtr[eP.idx00] + eP.w01 * pvPtr[eP.idx01] + eP.w10 * pvPtr[eP.idx10] + eP.w11 * pvPtr[eP.idx11])
                                                        vOkP = pHard * vHardP + pGood * vGoodP + pEasy * vEasyP
                                                    } else {
                                                        vOkP = vGoodP
                                                    }
                                                    let fP = trP.failTarget
                                                    let vFailP = fP.isTerminal
                                                        ? 0.0
                                                        : (fP.w00 * pvPtr[fP.idx00] + fP.w01 * pvPtr[fP.idx01] + fP.w10 * pvPtr[fP.idx10] + fP.w11 * pvPtr[fP.idx11])
                                                    let nextP = min(trueVCap, rP * (cRecP + vOkP) + (1.0 - rP) * (trueLapse + vFailP))
                                                    let dP = abs(nextP - pvPtr[gridIdx])
                                                    if dP > maxDiffPol { maxDiffPol = dP }
                                                    pvPtr[gridIdx] = nextP
                                                }

                                                j -= 1
                                            }
                                        }
                                        if maxDiffFixed < 0.01 && maxDiffPol < 0.01 { break }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            var sumPolicyTrue = 0.0
            var sumFixed90True = 0.0
            if converged {
                let capCutoff = trueVCap * 0.98
                for i in 0..<nd {
                    let rowBase = i * ns
                    for j in 0..<nonTerminalSCount {
                        let vF = fixed90TrueGrid[rowBase + j]
                        let vP = policyTrueGrid[rowBase + j]
                        if vF < capCutoff && vP < capCutoff {
                            sumPolicyTrue += vP
                            sumFixed90True += vF
                        }
                    }
                }
            }
            let savingRatio = (converged && sumFixed90True > 1e-6)
                ? max(0.0, min(0.50, (sumFixed90True - sumPolicyTrue) / sumFixed90True))
                : 0.0

            surfaces[group] = GroupPolicySurface(
                group: group,
                costProfile: profile,
                valueGrid: valueGrid,
                policyRetentionGrid: policyGrid,
                converged: converged,
                iterations: rounds,
                maxResidualSeconds: lastResidual,
                valueCapSeconds: vCap,
                estimatedSavingRatioVsFixed90: savingRatio
            )
        }

        let elapsedMs = (CFAbsoluteTimeGetCurrent() - tStart) * 1000.0
        let table = PolicyTable(
            targetStabilityDays: clampedTarget,
            parametersVersion: parameters.parameterVersion,
            paretoPreset: paretoPreset,
            ratingDistribution: resolvedRatingDist,
            difficultyGridSize: nd,
            stabilityGridSize: ns,
            minStability: minGridStability,
            surfaces: surfaces,
            solveElapsedMs: elapsedMs
        )
        policyCacheLock.withLock { cache in
            if cache.count >= 12 {
                cache.removeAll(keepingCapacity: true)
            }
            cache[cacheKey] = table
        }
        return table
    }

    // MARK: - 有限时域考前冲刺 DP（距考期 1–45 天：在每日预算内最大化考试日 Σ R_i(T_exam)）

    public struct ExamSprintCardInput: Identifiable, Hashable, Sendable {
        public let id: UUID
        public let materialKind: MemoryMaterialKind
        public let fsrsState: FSRSCardState

        public init(id: UUID, materialKind: MemoryMaterialKind, fsrsState: FSRSCardState) {
            self.id = id
            self.materialKind = materialKind
            self.fsrsState = fsrsState
        }
    }

    public struct ExamSprintPlan: Hashable, Sendable {
        public let examDate: Date
        public let daysUntilExam: Int
        public let dailyReviewBudget: Int
        public let baselineMeanExamRecall: Double
        public let projectedMeanExamRecall: Double
        public let todayPriorityOrder: [UUID]
        public let recommendedNextIntervalDays: [UUID: Int]
        public let urgencyScoreByCard: [UUID: Double]
    }

    /// 基于复习后真实稳定性 `postReviewStability` 的有限时域考期区间截断：
    /// 当牌组存在距今 `1...45` 天内考期且常规排期越过考期日时，结合考场预测留存率截断到考前最后巩固点。
    public static func cappedExamSprintIntervalDays(
        postReviewStability: Double,
        scheduledIntervalDays: Double,
        examDate: Date,
        parameters: FSRSParameters = .default,
        now: Date = Date()
    ) -> Int? {
        let rawDays = examDate.timeIntervalSince(now) / 86400.0
        guard rawDays >= 0.5 && rawDays <= Double(maxExamSprintHorizonDays) else {
            return nil
        }
        let horizonDays = max(1, min(maxExamSprintHorizonDays, Int(ceil(rawDays))))
        let baseInterval = max(1, Int(scheduledIntervalDays.rounded()))
        if horizonDays <= 2 {
            return 1
        }
        guard baseInterval >= horizonDays else {
            return baseInterval
        }
        let rExam = FSRSScheduler.currentRetrievability(
            stability: max(0.05, postReviewStability),
            elapsedDays: Double(horizonDays),
            parameters: parameters
        )
        if rExam < 0.92 {
            return max(1, min(horizonDays - 1, Int(floor(Double(horizonDays) * 0.55))))
        }
        return max(1, horizonDays - 1)
    }

    /// 当牌组存在距今 `1...45` 天内的考期时，执行考前边际收益优先级排序与考期区间截断：
    /// 评估每张卡今日复习相对“不复习”对考试当天留存率 `R_i(T_exam)` 的单位耗时边际增益（优先读取个人耗时画像），
    /// 同时保证复习后的下一次排期绝不越过考期日。
    public static func solveExamSprintSchedule(
        cards: [ExamSprintCardInput],
        examDate: Date,
        dailyReviewBudget: Int = 40,
        parameters: FSRSParameters = .default,
        costProfiles: [MemoryMaterialGroup: MaterialCostProfile]? = nil,
        now: Date = Date()
    ) -> ExamSprintPlan? {
        let rawDays = examDate.timeIntervalSince(now) / 86400.0
        guard rawDays >= 0.5 && rawDays <= Double(maxExamSprintHorizonDays) else {
            return nil
        }
        let horizonDays = max(1, min(maxExamSprintHorizonDays, Int(ceil(rawDays))))
        let clampedBudget = max(1, dailyReviewBudget)
        guard !cards.isEmpty else {
            return ExamSprintPlan(
                examDate: examDate,
                daysUntilExam: horizonDays,
                dailyReviewBudget: clampedBudget,
                baselineMeanExamRecall: 1.0,
                projectedMeanExamRecall: 1.0,
                todayPriorityOrder: [],
                recommendedNextIntervalDays: [:],
                urgencyScoreByCard: [:]
            )
        }

        var scored: [(id: UUID, score: Double, baselineR: Double, postReviewR: Double, nextDays: Int)] = []
        scored.reserveCapacity(cards.count)

        for card in cards {
            let st = card.fsrsState
            let group = MemoryMaterialGroup.group(for: card.materialKind)
            let costSec = max(1.0, costProfiles?[group]?.recallSeconds ?? group.coldStartRecallSeconds)

            let elapsedNow: Double
            if let last = st.lastReviewedAt {
                elapsedNow = max(0.0, now.timeIntervalSince(last) / 86400.0)
            } else {
                elapsedNow = 0.0
            }

            let baselineExamR: Double
            if st.phase == .new || st.stability <= 0.0 {
                baselineExamR = 0.0
            } else {
                baselineExamR = FSRSScheduler.currentRetrievability(
                    stability: st.stability,
                    elapsedDays: elapsedNow + Double(horizonDays),
                    parameters: parameters
                )
            }

            let rNow = (st.phase == .new || st.stability <= 0.0)
                ? 0.55
                : FSRSScheduler.currentRetrievability(stability: st.stability, elapsedDays: elapsedNow, parameters: parameters)

            let okOutcome = FSRSScheduler.schedule(state: st, rating: .good, now: now, parameters: parameters)
            let failOutcome = FSRSScheduler.schedule(state: st, rating: .again, now: now, parameters: parameters)
            let rExamIfOk = FSRSScheduler.currentRetrievability(
                stability: okOutcome.nextState.stability,
                elapsedDays: Double(horizonDays),
                parameters: parameters
            )
            // 遗忘后同日重练重新建立短时记忆再进入后续巩固
            let rExamIfFail = FSRSScheduler.currentRetrievability(
                stability: max(failOutcome.nextState.stability, parameters.weights[0]),
                elapsedDays: Double(horizonDays),
                parameters: parameters
            )
            let expectedExamR = rNow * rExamIfOk + (1.0 - rNow) * rExamIfFail
            let marginalGain = max(0.0, expectedExamR - baselineExamR)
            // 单位耗时边际考场留存率增益（优先给单位时间提分最高的卡片分配考前复习预算）
            let score = marginalGain / costSec

            // 有限时域后向区间约束：若常规排期越过考期且考场预测留存率 < 0.92，则截断到考前最后巩固点
            let baseInterval = max(1, Int(okOutcome.scheduledIntervalDays.rounded()))
            let optimalInterval: Int
            if horizonDays <= 2 {
                optimalInterval = 1
            } else if baseInterval >= horizonDays {
                if rExamIfOk < 0.92 {
                    optimalInterval = max(1, min(horizonDays - 1, Int(floor(Double(horizonDays) * 0.55))))
                } else {
                    optimalInterval = max(1, horizonDays - 1)
                }
            } else {
                optimalInterval = baseInterval
            }

            scored.append((card.id, score, baselineExamR, max(baselineExamR, expectedExamR), optimalInterval))
        }

        scored.sort { lhs, rhs in
            if abs(lhs.score - rhs.score) > 1e-9 { return lhs.score > rhs.score }
            return lhs.baselineR < rhs.baselineR
        }

        let baselineMean = scored.reduce(0.0) { $0 + $1.baselineR } / Double(scored.count)
        var projectedSum = 0.0
        for (idx, item) in scored.enumerated() {
            projectedSum += (idx < clampedBudget) ? item.postReviewR : item.baselineR
        }
        let projectedMean = projectedSum / Double(scored.count)

        let priorityOrder = scored.map(\.id)
        let intervalMap = Dictionary(uniqueKeysWithValues: scored.map { ($0.id, $0.nextDays) })
        let urgencyMap = Dictionary(uniqueKeysWithValues: scored.map { ($0.id, $0.score) })

        return ExamSprintPlan(
            examDate: examDate,
            daysUntilExam: horizonDays,
            dailyReviewBudget: clampedBudget,
            baselineMeanExamRecall: baselineMean,
            projectedMeanExamRecall: projectedMean,
            todayPriorityOrder: priorityOrder,
            recommendedNextIntervalDays: intervalMap,
            urgencyScoreByCard: urgencyMap
        )
    }

    // MARK: - 个人记忆校准曲线与累计节能统计（供设置/统计二级页展示）

    public static func computeCalibrationSummary(
        logs: [ReviewTrainingLogRecord],
        implicitLedger: [ImplicitReviewLedgerEntry],
        parameters: FSRSParameters,
        policyTable: PolicyTable?,
        activeExamSprintDaysLeft: Int? = nil
    ) -> PersonalMemoryCalibrationSummary {
        let explicit = logs.filter { !$0.isImplicitReview && $0.actualElapsedDays > 0.001 }

        struct BinSpec {
            let id: String
            let label: String
            let lo: Double
            let hi: Double
        }
        let specs: [BinSpec] = [
            BinSpec(id: "lt75", label: "< 75%", lo: 0.0, hi: 0.75),
            BinSpec(id: "75_85", label: "75–85%", lo: 0.75, hi: 0.85),
            BinSpec(id: "85_92", label: "85–92%", lo: 0.85, hi: 0.92),
            BinSpec(id: "ge92", label: "≥ 92%", lo: 0.92, hi: 1.01)
        ]

        var binPredSum = [Double](repeating: 0.0, count: specs.count)
        var binHitSum = [Double](repeating: 0.0, count: specs.count)
        var binCount = [Int](repeating: 0, count: specs.count)

        // 若旧日志未持久化 predictedRetrievability，则以当前模型回放单卡轨迹补齐预测概率
        var fallbackPredByLogID: [UUID: Double] = [:]
        let needsReplay = explicit.contains { $0.predictedRetrievability == nil }
        if needsReplay {
            let grouped = Dictionary(grouping: logs.filter { !$0.isImplicitReview }, by: \.cardID)
            for (_, cardLogs) in grouped {
                let ordered = cardLogs.sorted { $0.reviewedAt < $1.reviewedAt }
                var st = FSRSCardState()
                for (i, item) in ordered.enumerated() {
                    if i == 0 {
                        st = FSRSScheduler.schedule(state: st, rating: item.userRating, now: item.reviewedAt, parameters: parameters).nextState
                    } else {
                        let out = FSRSScheduler.schedule(state: st, rating: item.userRating, now: item.reviewedAt, parameters: parameters)
                        fallbackPredByLogID[item.id] = out.predictedRetrievabilityNow
                        st = out.nextState
                    }
                }
            }
        }

        var totalEvaluated = 0
        for log in explicit {
            let pred = log.predictedRetrievability ?? fallbackPredByLogID[log.id]
            guard let r = pred, r.isFinite else { continue }
            for (idx, spec) in specs.enumerated() {
                if r >= spec.lo && r < spec.hi {
                    binPredSum[idx] += r
                    binHitSum[idx] += log.recalledSuccessfully ? 1.0 : 0.0
                    binCount[idx] += 1
                    totalEvaluated += 1
                    break
                }
            }
        }

        let bins: [MemoryCalibrationBin] = specs.enumerated().map { idx, spec in
            let c = binCount[idx]
            return MemoryCalibrationBin(
                id: spec.id,
                label: spec.label,
                lowerBound: spec.lo,
                upperBound: spec.hi,
                sampleCount: c,
                meanPredictedRetention: c > 0 ? binPredSum[idx] / Double(c) : 0.0,
                observedRetention: c > 0 ? binHitSum[idx] / Double(c) : 0.0
            )
        }

        // FIRe 隐式传导节省统计（优先使用用户个人材料组耗时画像，未收敛时回退冷启动耗时）
        let vocabCostSec = policyTable?.surfaces[.vocabularyTerm]?.costProfile.recallSeconds
            ?? MemoryMaterialGroup.vocabularyTerm.coldStartRecallSeconds
        let derivationCostSec = policyTable?.surfaces[.derivationOcclusion]?.costProfile.recallSeconds
            ?? MemoryMaterialGroup.derivationOcclusion.coldStartRecallSeconds
        var fireFractionalReviews = 0.0
        var fireSavedSeconds = 0.0
        for entry in implicitLedger where entry.stabilityAfter > entry.stabilityBefore + 1e-6 {
            switch entry.channel {
            case .phraseToWord:
                fireFractionalReviews += entry.discountFactor
                fireSavedSeconds += entry.discountFactor * vocabCostSec
            case .knowledgeGraphDependency:
                fireFractionalReviews += entry.discountFactor
                fireSavedSeconds += entry.discountFactor * derivationCostSec
            case .fluentReadingExposure:
                fireFractionalReviews += entry.discountFactor * 0.5
                fireSavedSeconds += entry.discountFactor * 0.5 * vocabCostSec
            case .siblingBurying:
                break
            }
        }
        let fireSavedReviews = fireFractionalReviews >= 0.25 ? max(1, Int(fireFractionalReviews.rounded())) : 0

        // SSP-MMC 相对固定 R=0.90 的真实贝尔曼节能累计（按材料组实际收敛的 estimatedSavingRatioVsFixed90 加权，零硬编码）
        var sspSavedSeconds = 0.0
        for log in logs where !log.isImplicitReview {
            let group = MemoryMaterialGroup.group(for: log.materialKind)
            let sec: Double
            if let ms = ReviewTrainingLogRecord.sanitizeLatencyMs(log.totalInteractionMs ?? log.recallLatencyMs) {
                sec = Double(ms) / 1000.0
            } else {
                sec = policyTable?.surfaces[group]?.costProfile.recallSeconds ?? group.coldStartRecallSeconds
            }
            if let surface = policyTable?.surfaces[group], surface.converged, surface.estimatedSavingRatioVsFixed90 > 0.0 {
                sspSavedSeconds += sec * surface.estimatedSavingRatioVsFixed90
            }
        }
        let totalSavedMinutes = (fireSavedSeconds + sspSavedSeconds) / 60.0

        let w = FSRSParameters.normalizeWeights(parameters.weights)
        let personalW20 = w[20]
        let defaultW20 = FSRSParameters.defaultFSRS6Weights[20]
        let isPersonal = parameters.parameterVersion != FSRSParameters.default.parameterVersion
        let vocabSlope = policyTable?.surfaces[.vocabularyTerm]?.costProfile.actrSlopeSeconds
            ?? (MemoryMaterialGroup.vocabularyTerm.coldStartRecallSeconds * defaultACTRSlopeRatio)

        return PersonalMemoryCalibrationSummary(
            bins: bins,
            totalExplicitEvaluated: totalEvaluated,
            personalDecayW20: personalW20,
            globalDefaultDecayW20: defaultW20,
            isUsingPersonalWeights: isPersonal,
            fireSavedReviewCount: fireSavedReviews,
            estimatedSavedMinutes: totalSavedMinutes,
            actrLatencySlopeSeconds: vocabSlope,
            activeExamSprintDaysLeft: activeExamSprintDaysLeft
        )
    }

    // MARK: - 确定性对照仿真（与贝尔曼方程一致的 ACT-R 成本与单/多档转移，供基准测试与自检）

    public static func simulateMeanCostToGraduation(
        policyTable: PolicyTable?,
        fixedRetention: Double?,
        group: MemoryMaterialGroup = .vocabularyTerm,
        parameters: FSRSParameters = .default,
        costProfile: MaterialCostProfile? = nil,
        ratingDistribution: RatingDistribution? = nil,
        targetStabilityDays: Double = defaultTargetStabilityDays,
        cardCount: Int = 2000,
        seed: UInt64 = 0x4D35_5353_504D_4D43
    ) -> Double {
        let w = FSRSParameters.normalizeWeights(parameters.weights)
        let d0Easy = min(10.0, max(1.0, w[4] - exp(w[5] * 3.0) + 1.0))
        let expW8 = exp(w[8])
        let cost = costProfile
            ?? policyTable?.surfaces[group]?.costProfile
            ?? MaterialCostProfile(
                group: group,
                recallSeconds: group.coldStartRecallSeconds,
                lapseSeconds: group.coldStartLapseSeconds
            )
        let dist = ratingDistribution ?? policyTable?.ratingDistribution ?? .singleGood

        var rngState: UInt64 = seed == 0 ? 0x9E37_79B9_7F4A_7C15 : seed
        @inline(__always)
        func nextUnit() -> Double {
            rngState &+= 0x9E37_79B9_7F4A_7C15
            var z = rngState
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            z = z ^ (z >> 31)
            return Double(z >> 11) * (1.0 / Double(UInt64(1) << 53))
        }

        var totalSeconds = 0.0
        let clampedCount = max(1, cardCount)

        for _ in 0..<clampedCount {
            // 与真实新卡首次学习一致的初始难度与稳定性分布
            let u0 = nextUnit()
            let g0: Int = u0 < 0.15 ? 1 : (u0 < 0.30 ? 2 : 3)
            var s = max(0.05, w[g0 - 1])
            var d = min(10.0, max(1.0, w[4] - exp(w[5] * Double(g0 - 1)) + 1.0))

            var steps = 0
            while s < targetStabilityDays && steps < 500 {
                steps += 1
                let r: Double
                if let policyTable, fixedRetention == nil {
                    r = policyTable.optimalRetention(group: group, difficulty: d, stability: s)
                } else {
                    r = fixedRetention ?? 0.90
                }

                if nextUnit() < r {
                    totalSeconds += cost.recallCostSeconds(atRetrievability: r)
                    let ratingRaw: Double
                    if dist.isMultiRating {
                        let gu = nextUnit()
                        if gu < dist.hardWeight {
                            ratingRaw = 2.0
                        } else if gu > dist.hardWeight + dist.goodWeight {
                            ratingRaw = 4.0
                        } else {
                            ratingRaw = 3.0
                        }
                    } else {
                        ratingRaw = 3.0
                    }
                    d = nextDifficulty(current: d, ratingRaw: ratingRaw, d0Easy: d0Easy, w: w)
                    let hardP = ratingRaw == 2.0 ? w[15] : 1.0
                    let easyB = ratingRaw == 4.0 ? w[16] : 1.0
                    let growth = 1.0 + expW8 * (11.0 - d) * pow(max(0.05, s), -w[9]) * (exp(w[10] * (1.0 - r)) - 1.0) * hardP * easyB
                    s = max(0.05, s * max(1.0, growth))
                } else {
                    totalSeconds += cost.lapseSeconds
                    d = nextDifficulty(current: d, ratingRaw: 1.0, d0Easy: d0Easy, w: w)
                    let forgetS = w[11]
                        * pow(d, -w[12])
                        * max(0.01, pow(s + 1.0, w[13]) - 1.0)
                        * exp(w[14] * (1.0 - r))
                    s = max(0.05, min(s, forgetS))
                }
            }
        }
        return totalSeconds / Double(clampedCount)
    }

    @inline(__always)
    private static func nextDifficulty(current d: Double, ratingRaw: Double, d0Easy: Double, w: [Double]) -> Double {
        let delta = -w[6] * (ratingRaw - 3.0)
        let damped = d + delta * ((10.0 - d) / 9.0)
        let meanReverted = w[7] * d0Easy + (1.0 - w[7]) * damped
        return min(10.0, max(1.0, meanReverted))
    }
}
