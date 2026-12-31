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
    public static let candidateRetentions: [Double] = (0..<14).map { 0.70 + 0.02 * Double($0) }
    public static let convergenceToleranceSeconds: Double = 0.001
    public static let maxValueIterationRounds: Int = 1000
    public static let minGroupLogsForPersonalCost: Int = 50
    public static let minLapseCostRatio: Double = 2.2
    public static let minCohortSizeForLeech: Int = 20
    public static let leechCostMultiplier: Double = 3.0
    public static let leechMinimumLapses: Int = 3

    /// 单材料组个人/冷启动时间成本画像（秒）。
    public struct MaterialCostProfile: Hashable, Codable, Sendable {
        public let group: MemoryMaterialGroup
        public let recallSeconds: Double
        public let lapseSeconds: Double
        public let sampleCount: Int
        public let usesPersonalStatistics: Bool

        public init(
            group: MemoryMaterialGroup,
            recallSeconds: Double,
            lapseSeconds: Double,
            sampleCount: Int = 0,
            usesPersonalStatistics: Bool = false
        ) {
            let safeRecall = max(0.5, recallSeconds)
            let safeLapse = max(safeRecall * SSPMMCController.minLapseCostRatio, lapseSeconds)
            self.group = group
            self.recallSeconds = safeRecall
            self.lapseSeconds = safeLapse
            self.sampleCount = sampleCount
            self.usesPersonalStatistics = usesPersonalStatistics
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
    }

    /// 三材料组完整 SSP-MMC 策略快照（纯值类型 `Sendable`，可在后台计算后零锁发布至主线程）。
    public struct PolicyTable: Hashable, Sendable {
        public let targetStabilityDays: Double
        public let parametersVersion: String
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
                // 已达半年/一年稳态：降入低频维护档，把每日复习配额让渡给未毕业卡片
                return min(fallbackRetention, 0.80)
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

    // MARK: - 个人时间成本估计（按材料组 95 分位截尾）

    public static func estimateCostProfiles(
        from logs: [ReviewTrainingLogRecord]
    ) -> [MemoryMaterialGroup: MaterialCostProfile] {
        var result: [MemoryMaterialGroup: MaterialCostProfile] = [:]

        for group in MemoryMaterialGroup.allCases {
            var allMs: [Int] = []
            var recalledMs: [Int] = []
            var lapsedMs: [Int] = []

            for log in logs where !log.isImplicitReview {
                guard MemoryMaterialGroup.group(for: log.materialKind) == group,
                      let ms = ReviewTrainingLogRecord.sanitizeLatencyMs(log.recallLatencyMs) else {
                    continue
                }
                allMs.append(ms)
                if log.recalledSuccessfully {
                    recalledMs.append(ms)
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
                    usesPersonalStatistics: false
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

            result[group] = MaterialCostProfile(
                group: group,
                recallSeconds: recallSec,
                lapseSeconds: lapseSec,
                sampleCount: allMs.count,
                usesPersonalStatistics: true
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
        let okTarget: BilinearTarget
        let failTarget: BilinearTarget
    }

    private struct PolicyCacheKey: Hashable, Sendable {
        let weights: [Double]
        let targetStabilityDays: Double
        let vocabRecall: Double
        let vocabLapse: Double
        let conceptRecall: Double
        let conceptLapse: Double
        let derivRecall: Double
        let derivLapse: Double
    }

    private static let policyCacheLock = OSAllocatedUnfairLock<[PolicyCacheKey: PolicyTable]>(initialState: [:])

    public static func solvePolicyTable(
        parameters: FSRSParameters = .default,
        targetStabilityDays: Double = defaultTargetStabilityDays,
        reviewLogs: [ReviewTrainingLogRecord] = [],
        customCostProfiles: [MemoryMaterialGroup: MaterialCostProfile]? = nil,
        bypassCache: Bool = false
    ) -> PolicyTable {
        let tStart = CFAbsoluteTimeGetCurrent()
        let clampedTarget = max(30.0, min(3650.0, targetStabilityDays))
        let w = FSRSParameters.normalizeWeights(parameters.weights)
        let profiles = customCostProfiles ?? estimateCostProfiles(from: reviewLogs)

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
            vocabRecall: vocabP.recallSeconds,
            vocabLapse: vocabP.lapseSeconds,
            conceptRecall: conceptP.recallSeconds,
            conceptLapse: conceptP.lapseSeconds,
            derivRecall: derivP.recallSeconds,
            derivLapse: derivP.lapseSeconds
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

        // 1. 一次预计算全部 (D_i, S_j, R_a) 状态转移与双线性插值坐标（三材料组共享）
        let actionCount = candidateRetentions.count
        let nonTerminalSCount = ns - 1
        var transitions: [PrecomputedActionTransition] = []
        transitions.reserveCapacity(nd * nonTerminalSCount * actionCount)

        for i in 0..<nd {
            let d = dGrid[i]
            let dOk = nextDifficulty(current: d, ratingRaw: 3.0, d0Easy: d0Easy, w: w)
            let dFail = nextDifficulty(current: d, ratingRaw: 1.0, d0Easy: d0Easy, w: w)

            for j in 0..<nonTerminalSCount {
                let s = sGrid[j]
                let sPowNegW9 = pow(max(0.05, s), -w[9])
                let sPlus1Term = max(0.01, pow(s + 1.0, w[13]) - 1.0)
                let forgetBase = w[11] * pow(dFail, -w[12]) * sPlus1Term
                let recallBase = expW8 * (11.0 - dOk) * sPowNegW9

                for a in 0..<actionCount {
                    let r = candidateRetentions[a]
                    let oneMinusR = 1.0 - r
                    let growth = 1.0 + recallBase * (exp(w[10] * oneMinusR) - 1.0)
                    let sOk = max(0.05, s * max(1.0, growth))
                    let forgetS = forgetBase * exp(w[14] * oneMinusR)
                    let sFail = max(0.05, min(s, forgetS))

                    transitions.append(PrecomputedActionTransition(
                        retention: r,
                        okTarget: makeTarget(d: dOk, s: sOk),
                        failTarget: makeTarget(d: dFail, s: sFail)
                    ))
                }
            }
        }

        // 2. 分材料组执行 Gauss-Seidel 值迭代
        var surfaces: [MemoryMaterialGroup: GroupPolicySurface] = [:]
        surfaces.reserveCapacity(MemoryMaterialGroup.allCases.count)

        for group in MemoryMaterialGroup.allCases {
            let profile = profiles[group] ?? MaterialCostProfile(
                group: group,
                recallSeconds: group.coldStartRecallSeconds,
                lapseSeconds: group.coldStartLapseSeconds
            )
            let cRecall = profile.recallSeconds
            let cLapse = profile.lapseSeconds
            let vCap = max(3600.0, 100.0 * cLapse)

            var valueGrid = [Double](repeating: 0.0, count: nd * ns)
            var policyGrid = [Double](repeating: 0.88, count: nd * ns)

            var converged = false
            var rounds = 0
            var lastResidual = Double.infinity

            transitions.withUnsafeBufferPointer { trBuf in
                valueGrid.withUnsafeMutableBufferPointer { vBuf in
                    policyGrid.withUnsafeMutableBufferPointer { pBuf in
                        guard let trPtr = trBuf.baseAddress,
                              let vPtr = vBuf.baseAddress,
                              let pPtr = pBuf.baseAddress else { return }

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

                                    for a in 0..<actionCount {
                                        let tr = trPtr[tStartIdx + a]
                                        let r = tr.retention
                                        let ok = tr.okTarget
                                        let vOk = ok.isTerminal
                                            ? 0.0
                                            : (ok.w00 * vPtr[ok.idx00] + ok.w01 * vPtr[ok.idx01] + ok.w10 * vPtr[ok.idx10] + ok.w11 * vPtr[ok.idx11])
                                        let fail = tr.failTarget
                                        let vFail = fail.isTerminal
                                            ? 0.0
                                            : (fail.w00 * vPtr[fail.idx00] + fail.w01 * vPtr[fail.idx01] + fail.w10 * vPtr[fail.idx10] + fail.w11 * vPtr[fail.idx11])
                                        let candidateVal = r * (cRecall + vOk) + (1.0 - r) * (cLapse + vFail)
                                        if candidateVal < bestVal {
                                            bestVal = candidateVal
                                            bestR = r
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

            surfaces[group] = GroupPolicySurface(
                group: group,
                costProfile: profile,
                valueGrid: valueGrid,
                policyRetentionGrid: policyGrid,
                converged: converged,
                iterations: rounds,
                maxResidualSeconds: lastResidual,
                valueCapSeconds: vCap
            )
        }

        let elapsedMs = (CFAbsoluteTimeGetCurrent() - tStart) * 1000.0
        let table = PolicyTable(
            targetStabilityDays: clampedTarget,
            parametersVersion: parameters.parameterVersion,
            difficultyGridSize: nd,
            stabilityGridSize: ns,
            minStability: minGridStability,
            surfaces: surfaces,
            solveElapsedMs: elapsedMs
        )
        policyCacheLock.withLock { cache in
            if cache.count >= 8 {
                cache.removeAll(keepingCapacity: true)
            }
            cache[cacheKey] = table
        }
        return table
    }

    // MARK: - 确定性对照仿真（与贝尔曼方程一致的 good/again 二项转移，供基准测试与自检）

    public static func simulateMeanCostToGraduation(
        policyTable: PolicyTable?,
        fixedRetention: Double?,
        group: MemoryMaterialGroup = .vocabularyTerm,
        parameters: FSRSParameters = .default,
        costProfile: MaterialCostProfile? = nil,
        targetStabilityDays: Double = defaultTargetStabilityDays,
        cardCount: Int = 2000,
        seed: UInt64 = 0x4D35_5353_504D_4D43
    ) -> Double {
        let w = FSRSParameters.normalizeWeights(parameters.weights)
        let d0Easy = min(10.0, max(1.0, w[4] - exp(w[5] * 3.0) + 1.0))
        let expW8 = exp(w[8])
        let cost = costProfile ?? MaterialCostProfile(
            group: group,
            recallSeconds: group.coldStartRecallSeconds,
            lapseSeconds: group.coldStartLapseSeconds
        )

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
                    totalSeconds += cost.recallSeconds
                    d = nextDifficulty(current: d, ratingRaw: 3.0, d0Easy: d0Easy, w: w)
                    let growth = 1.0 + expW8 * (11.0 - d) * pow(max(0.05, s), -w[9]) * (exp(w[10] * (1.0 - r)) - 1.0)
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
