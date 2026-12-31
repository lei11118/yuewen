import Foundation

/// M5 第 4 层：微观工作记忆负荷控制器 + 前摄干扰打散 + 三档积压急救 + 在线疲劳熔断与冷却：
/// - 纯 Swift 值类型与确定性算法，零 UIKit 依赖，直接收入 `YuewenCore` 跨端共享；
/// - 同时驱动全知识卡片队列（`MemoryManager`）与个人生词队列（`MemorySession`）。
public enum WorkingMemoryLoadController {
    public static let defaultSlotCap: Double = 4.5
    public static let minSlotCap: Double = 3.5
    public static let maxSlotCap: Double = 6.0
    public static let backlogRescueThreshold: Int = 40
    public static let backlogRescueTierCPeriod: Int = 5
    public static let fatigueWindowSize: Int = 10
    public static let minSessionReviewsForFatigue: Int = 12
    public static let lapseTailThreshold: Double = 0.005
    public static let logRTZThresholdMultiplier: Double = 1.2
    public static let minGroupHistoryForRTFatigue: Int = 30
    public static let minParticipatingRTCards: Int = 8
    public static let sessionRestResetIntervalSeconds: TimeInterval = 600.0
    public static let manualContinueCooldownCards: Int = 10
    public static let fatigueMatureDeferStabilityDays: Double = 30.0
    public static let interferenceWindowSize: Int = 3

    /// 统一待排程队列候选项（屏蔽 `MemoryCardRecord` 与 `SavedDictionaryEntry` 异构差异）。
    public struct QueueItem: Identifiable, Hashable, Sendable {
        public let id: UUID
        public let title: String
        public let materialKind: MemoryMaterialKind
        public let fsrsState: FSRSCardState
        public let siblingGroupKey: String?
        public let buriedUntil: Date?
        public let priorityBoost: Int
        public let tieBreakerDate: Date

        public init(
            id: UUID,
            title: String,
            materialKind: MemoryMaterialKind,
            fsrsState: FSRSCardState,
            siblingGroupKey: String? = nil,
            buriedUntil: Date? = nil,
            priorityBoost: Int = 0,
            tieBreakerDate: Date = Date()
        ) {
            self.id = id
            self.title = title
            self.materialKind = materialKind
            self.fsrsState = fsrsState
            self.siblingGroupKey = siblingGroupKey
            self.buriedUntil = buriedUntil
            self.priorityBoost = priorityBoost
            self.tieBreakerDate = tieBreakerDate
        }
    }

    /// 单条滑动窗口显式复习采样（供疲劳检测使用）。
    public struct FatigueReviewSample: Hashable, Codable, Sendable {
        public let reviewedAt: Date
        public let materialGroup: MemoryMaterialGroup
        public let recalledSuccessfully: Bool
        public let predictedRetrievability: Double
        public let recallLatencyMs: Int?

        public init(
            reviewedAt: Date,
            materialGroup: MemoryMaterialGroup,
            recalledSuccessfully: Bool,
            predictedRetrievability: Double,
            recallLatencyMs: Int?
        ) {
            self.reviewedAt = reviewedAt
            self.materialGroup = materialGroup
            self.recalledSuccessfully = recalledSuccessfully
            self.predictedRetrievability = predictedRetrievability
            self.recallLatencyMs = recallLatencyMs
        }
    }

    /// 单材料组个人历史反应时稳健基线（中位数与 `1.4826 × MAD(ln(RT/median))`）。
    public struct GroupRTBaseline: Hashable, Sendable {
        public let group: MemoryMaterialGroup
        public let sampleCount: Int
        public let medianMs: Double
        public let robustSigmaLogRT: Double

        public var isQualified: Bool {
            sampleCount >= WorkingMemoryLoadController.minGroupHistoryForRTFatigue
        }

        public init(
            group: MemoryMaterialGroup,
            sampleCount: Int,
            medianMs: Double,
            robustSigmaLogRT: Double
        ) {
            self.group = group
            self.sampleCount = sampleCount
            self.medianMs = max(150.0, medianMs)
            self.robustSigmaLogRT = max(0.05, robustSigmaLogRT)
        }
    }

    /// 在线会话疲劳状态追踪器（支持 10 分钟休息自动重置与手动继续 10 卡冷却）。
    public struct SessionFatigueTracker: Hashable, Codable, Sendable {
        public private(set) var state: MemorySessionFatigueState = .normal
        public private(set) var recentWindow: [FatigueReviewSample] = []
        public private(set) var recentReviewedTitles: [String] = []
        public private(set) var consecutiveCorrectByCard: [UUID: Int] = [:]

        public init() {}

        public mutating func resetSession() {
            state = .normal
            recentWindow = []
            recentReviewedTitles = []
            consecutiveCorrectByCard = [:]
        }

        /// 纯只读有效会话快照（不触发 `@Observable` 写通知，可安全在 SwiftUI `body` 渲染期读取）。
        public func effectiveSnapshot(asOf now: Date) -> (
            state: MemorySessionFatigueState,
            recentReviewedTitles: [String],
            consecutiveCorrectByCard: [UUID: Int]
        ) {
            if let last = state.lastReviewedAt,
               now.timeIntervalSince(last) >= WorkingMemoryLoadController.sessionRestResetIntervalSeconds {
                return (.normal, [], [:])
            }
            return (state, recentReviewedTitles, consecutiveCorrectByCard)
        }

        /// 若距上次显式复习已超过 10 分钟，视为休息后的新会话，重置窗口并恢复 `.normal`。
        @discardableResult
        public mutating func checkRestResetIfNeeded(now: Date) -> Bool {
            guard let last = state.lastReviewedAt,
                  now.timeIntervalSince(last) >= WorkingMemoryLoadController.sessionRestResetIntervalSeconds else {
                return false
            }
            resetSession()
            return true
        }

        /// 用户点击“继续正常复习”：立即恢复 `.normal` 并赋予 10 张卡冷却期，冷却期内不再重复触发。
        public mutating func acknowledgeFatigueAndContinue() {
            state.level = .normal
            state.reason = .none
            state.cooldownRemainingCards = WorkingMemoryLoadController.manualContinueCooldownCards
            recentWindow.removeAll(keepingCapacity: true)
        }

        @discardableResult
        public mutating func recordExplicitReview(
            cardID: UUID,
            title: String,
            materialGroup: MemoryMaterialGroup,
            recalledSuccessfully: Bool,
            predictedRetrievability: Double,
            recallLatencyMs: Int?,
            baselines: [MemoryMaterialGroup: GroupRTBaseline],
            now: Date
        ) -> MemorySessionFatigueState {
            _ = checkRestResetIfNeeded(now: now)

            if !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                recentReviewedTitles.append(title)
                if recentReviewedTitles.count > 6 {
                    recentReviewedTitles.removeFirst(recentReviewedTitles.count - 6)
                }
            }

            if recalledSuccessfully {
                consecutiveCorrectByCard[cardID, default: 0] += 1
            } else {
                consecutiveCorrectByCard[cardID] = 0
            }

            let sanitizedMs = ReviewTrainingLogRecord.sanitizeLatencyMs(recallLatencyMs)
            recentWindow.append(FatigueReviewSample(
                reviewedAt: now,
                materialGroup: materialGroup,
                recalledSuccessfully: recalledSuccessfully,
                predictedRetrievability: min(0.999, max(0.001, predictedRetrievability)),
                recallLatencyMs: sanitizedMs
            ))
            if recentWindow.count > WorkingMemoryLoadController.fatigueWindowSize {
                recentWindow.removeFirst(recentWindow.count - WorkingMemoryLoadController.fatigueWindowSize)
            }

            state.sessionReviewedCount += 1
            state.lastReviewedAt = now
            state.windowSize = recentWindow.count
            state.windowLapses = recentWindow.reduce(0) { $0 + ($1.recalledSuccessfully ? 0 : 1) }

            if state.cooldownRemainingCards > 0 {
                state.cooldownRemainingCards -= 1
                state.level = .normal
                state.reason = .none
                return state
            }

            // 已经处于疲劳熔断态时保持，直至休息 >= 10 分钟或用户点击“继续正常复习”
            if state.level == .elevated {
                return state
            }

            guard state.sessionReviewedCount >= WorkingMemoryLoadController.minSessionReviewsForFatigue,
                  recentWindow.count == WorkingMemoryLoadController.fatigueWindowSize else {
                return state
            }

            // 条件 ①：失误突增（精确 Poisson-binomial 右尾概率 P(K >= k) < 0.005）
            let failProbs = recentWindow.map { min(0.999, max(0.001, 1.0 - $0.predictedRetrievability)) }
            let observedLapses = state.windowLapses
            let lapseTail = WorkingMemoryLoadController.poissonBinomialTail(
                failureProbabilities: failProbs,
                observedLapses: observedLapses
            )
            state.lapseTailProbability = lapseTail
            let lapseTriggered = observedLapses > 0 && lapseTail < WorkingMemoryLoadController.lapseTailThreshold

            // 条件 ②：反应时变慢（z_i = ln(RT_i / 本组中位 RT) 经本组 sigma_hat 标准化后中位数 >= 1.2）
            var standardizedZs: [Double] = []
            standardizedZs.reserveCapacity(recentWindow.count)
            for sample in recentWindow {
                guard let ms = sample.recallLatencyMs,
                      let base = baselines[sample.materialGroup],
                      base.isQualified else {
                    continue
                }
                let z = log(Double(ms) / base.medianMs)
                standardizedZs.append(z / base.robustSigmaLogRT)
            }

            let rtTriggered: Bool
            if standardizedZs.count >= WorkingMemoryLoadController.minParticipatingRTCards {
                let medStdZ = WorkingMemoryLoadController.median(standardizedZs)
                state.medianLogRTZ = medStdZ
                rtTriggered = medStdZ >= WorkingMemoryLoadController.logRTZThresholdMultiplier
            } else {
                state.medianLogRTZ = nil
                rtTriggered = false
            }

            if lapseTriggered && rtTriggered {
                state.level = .elevated
                state.reason = .both
            } else if lapseTriggered {
                state.level = .elevated
                state.reason = .lapseBurst
            } else if rtTriggered {
                state.level = .elevated
                state.reason = .responseTimeSlowdown
            }

            return state
        }
    }

    // MARK: - 1. 工作记忆槽位控流

    public static func slotWeight(for materialKind: MemoryMaterialKind?) -> Double {
        MemoryMaterialGroup.group(for: materialKind).workingMemorySlotWeight
    }

    /// 根据用户近期短时复习正确率在 `[3.5, 6.0]` 区间自适应调节个人工作记忆槽位上限（默认 `4.5`）。
    public static func adaptiveSlotCap(from logs: [ReviewTrainingLogRecord]) -> Double {
        let shortTerm = logs
            .filter { !$0.isImplicitReview && $0.actualElapsedDays < 1.0 }
            .prefix(40)
        guard shortTerm.count >= 12 else { return defaultSlotCap }
        let hits = shortTerm.filter(\.recalledSuccessfully).count
        let acc = Double(hits) / Double(shortTerm.count)
        let t = min(1.0, max(0.0, (acc - 0.65) / (0.92 - 0.65)))
        return minSlotCap + t * (maxSlotCap - minSlotCap)
    }

    /// 计算当前处于 `learning / relearning` 且尚未连续答对 2 次的活跃工作记忆槽位总和。
    public static func activeLearningSlots(
        in items: [QueueItem],
        consecutiveCorrectByCard: [UUID: Int] = [:]
    ) -> Double {
        var total = 0.0
        for item in items {
            guard item.fsrsState.phase == .learning || item.fsrsState.phase == .relearning else {
                continue
            }
            if (consecutiveCorrectByCard[item.id] ?? 0) >= 2 {
                continue
            }
            total += slotWeight(for: item.materialKind)
        }
        return total
    }

    public static func shouldPauseNewCards(
        activeSlots: Double,
        slotCap: Double = defaultSlotCap
    ) -> Bool {
        activeSlots >= slotCap
    }

    // MARK: - 2. 前摄干扰打散（Damerau-Levenshtein <= 2 或共享前缀 >= 4）

    /// 计算两字符串的 Optimal String Alignment / Damerau-Levenshtein 编辑距离（支持相邻换位）。
    public static func damerauLevenshteinDistance(_ lhs: String, _ rhs: String) -> Int {
        let a = Array(lhs.lowercased())
        let b = Array(rhs.lowercased())
        let m = a.count
        let n = b.count
        if m == 0 { return n }
        if n == 0 { return m }

        var dp = Array(repeating: Array(repeating: 0, count: n + 1), count: m + 1)
        for i in 0...m { dp[i][0] = i }
        for j in 0...n { dp[0][j] = j }

        for i in 1...m {
            for j in 1...n {
                let cost = (a[i - 1] == b[j - 1]) ? 0 : 1
                var best = min(
                    dp[i - 1][j] + 1,
                    min(dp[i][j - 1] + 1, dp[i - 1][j - 1] + cost)
                )
                if i > 1 && j > 1 && a[i - 1] == b[j - 2] && a[i - 2] == b[j - 1] {
                    best = min(best, dp[i - 2][j - 2] + cost)
                }
                dp[i][j] = best
            }
        }
        return dp[m][n]
    }

    public static func sharedPrefixLength(_ lhs: String, _ rhs: String) -> Int {
        var count = 0
        for (c1, c2) in zip(lhs.lowercased(), rhs.lowercased()) {
            if c1 == c2 { count += 1 } else { break }
        }
        return count
    }

    /// 判定两张英文词汇/短语卡片是否存在前摄干扰（词长 >= 4 且编辑距离 <= 2 或共享长度 >= 4 的前缀）。
    public static func hasProactiveInterference(between lhsTitle: String, and rhsTitle: String) -> Bool {
        let w1 = primaryEnglishComparisonToken(from: lhsTitle)
        let w2 = primaryEnglishComparisonToken(from: rhsTitle)
        guard w1.count >= 4, w2.count >= 4 else { return false }
        if w1 == w2 { return true }
        if sharedPrefixLength(w1, w2) >= 4 { return true }
        if abs(w1.count - w2.count) <= 2 && damerauLevenshteinDistance(w1, w2) <= 2 {
            return true
        }
        return false
    }

    /// 贪心前摄干扰打散：确保易混英文词在相邻 `windowSize`（默认 3）位内尽量不同窗出现。
    public static func interleaveAntiInterference(
        _ ordered: [QueueItem],
        recentTitles: [String] = [],
        windowSize: Int = interferenceWindowSize
    ) -> [QueueItem] {
        guard ordered.count > 1, windowSize > 0 else { return ordered }
        var remaining = ordered
        var result: [QueueItem] = []
        result.reserveCapacity(ordered.count)
        var recentWindow = Array(recentTitles.suffix(windowSize))

        while !remaining.isEmpty {
            var chosenIndex: Int?
            for idx in remaining.indices {
                let candidateTitle = remaining[idx].title
                let conflicts = recentWindow.contains { prev in
                    hasProactiveInterference(between: candidateTitle, and: prev)
                }
                if !conflicts {
                    chosenIndex = idx
                    break
                }
            }

            let pickIdx: Int
            if let found = chosenIndex {
                pickIdx = found
            } else {
                // 所有剩余项均与窗口存在冲突时，选择冲突距离最远的一项，绝不丢弃卡片
                var bestIdx = 0
                var bestScore = Int.max
                for idx in remaining.indices {
                    let title = remaining[idx].title
                    var latestPos = -1
                    for (wPos, prev) in recentWindow.enumerated() where hasProactiveInterference(between: title, and: prev) {
                        latestPos = wPos
                    }
                    if latestPos < bestScore {
                        bestScore = latestPos
                        bestIdx = idx
                    }
                }
                pickIdx = bestIdx
            }

            let picked = remaining.remove(at: pickIdx)
            result.append(picked)
            recentWindow.append(picked.title)
            if recentWindow.count > windowSize {
                recentWindow.removeFirst(recentWindow.count - windowSize)
            }
        }
        return result
    }

    // MARK: - 3. 三档积压急救排序（到期积压 > 40）

    /// 对积压到期复习卡执行三档防雪崩排序：
    /// - A 档 `R ∈ [0.55, 0.85]`：按 `R` 升序；
    /// - B 档 `R > 0.85`：按 `R` 升序；
    /// - C 档 `R < 0.55`：按 `R` 降序；
    /// - 主序 A → B → C，且只要 C 档非空，每 5 张固定插入 1 张 C 档卡。
    public static func orderBacklogRescue(
        _ dueReviewItems: [QueueItem],
        parameters: FSRSParameters,
        now: Date
    ) -> [QueueItem] {
        var tierA: [(item: QueueItem, r: Double)] = []
        var tierB: [(item: QueueItem, r: Double)] = []
        var tierC: [(item: QueueItem, r: Double)] = []

        for item in dueReviewItems {
            let r = estimatedRetrievability(for: item.fsrsState, parameters: parameters, now: now)
            if r >= 0.55 && r <= 0.85 {
                tierA.append((item, r))
            } else if r > 0.85 {
                tierB.append((item, r))
            } else {
                tierC.append((item, r))
            }
        }

        tierA.sort { lhs, rhs in
            if abs(lhs.r - rhs.r) > 1e-9 { return lhs.r < rhs.r }
            return lhs.item.fsrsState.dueAt < rhs.item.fsrsState.dueAt
        }
        tierB.sort { lhs, rhs in
            if abs(lhs.r - rhs.r) > 1e-9 { return lhs.r < rhs.r }
            return lhs.item.fsrsState.dueAt < rhs.item.fsrsState.dueAt
        }
        tierC.sort { lhs, rhs in
            if abs(lhs.r - rhs.r) > 1e-9 { return lhs.r > rhs.r }
            return lhs.item.fsrsState.dueAt < rhs.item.fsrsState.dueAt
        }

        let abQueue = tierA.map(\.item) + tierB.map(\.item)
        let cQueue = tierC.map(\.item)
        var abIdx = 0
        var cIdx = 0

        var result: [QueueItem] = []
        result.reserveCapacity(dueReviewItems.count)

        while abIdx < abQueue.count || cIdx < cQueue.count {
            let isCSlot = ((result.count + 1) % backlogRescueTierCPeriod == 0)
            if isCSlot && cIdx < cQueue.count {
                result.append(cQueue[cIdx])
                cIdx += 1
            } else if abIdx < abQueue.count {
                result.append(abQueue[abIdx])
                abIdx += 1
            } else if cIdx < cQueue.count {
                result.append(cQueue[cIdx])
                cIdx += 1
            }
        }
        return result
    }

    // MARK: - 4. 统一会话出题编排入口

    public static func orderSessionQueue(
        allItems: [QueueItem],
        parameters: FSRSParameters,
        targetStabilityDays: Double = SSPMMCController.defaultTargetStabilityDays,
        fatigueState: MemorySessionFatigueState = .normal,
        slotCap: Double = defaultSlotCap,
        recentReviewedTitles: [String] = [],
        consecutiveCorrectByCard: [UUID: Int] = [:],
        now: Date = Date()
    ) -> [QueueItem] {
        // 1. 过滤同日被分散隐藏的兄弟卡
        let unburied = allItems.filter { item in
            if let buriedUntil = item.buriedUntil, buriedUntil > now {
                return false
            }
            return true
        }

        // 2. 统计活跃工作记忆槽位，决定是否暂停新卡注入
        let activeSlots = activeLearningSlots(in: unburied, consecutiveCorrectByCard: consecutiveCorrectByCard)
        let pauseNewCards = fatigueState.isElevated || shouldPauseNewCards(activeSlots: activeSlots, slotCap: slotCap)

        // 3. 过滤出到期卡，并在疲劳熔断态下暂缓新卡与 S >= 30 天的老卡
        let eligibleDue = unburied.filter { item in
            let isNew = (item.fsrsState.phase == .new)
            if isNew {
                return !pauseNewCards
            }
            guard item.fsrsState.dueAt <= now else { return false }
            if fatigueState.isElevated && item.fsrsState.stability >= fatigueMatureDeferStabilityDays {
                return false
            }
            return true
        }

        var activeLearning: [QueueItem] = []
        var priorityPacked: [QueueItem] = []
        var regularUngraduatedReviews: [QueueItem] = []
        var newItems: [QueueItem] = []
        var graduatedMaintenance: [QueueItem] = []

        for item in eligibleDue {
            switch item.fsrsState.phase {
            case .learning, .relearning:
                activeLearning.append(item)
            case .new:
                newItems.append(item)
            case .review:
                if item.fsrsState.stability >= targetStabilityDays {
                    graduatedMaintenance.append(item)
                } else if item.priorityBoost > 0 {
                    priorityPacked.append(item)
                } else {
                    regularUngraduatedReviews.append(item)
                }
            }
        }

        activeLearning.sort { $0.fsrsState.dueAt < $1.fsrsState.dueAt }
        priorityPacked.sort { lhs, rhs in
            if lhs.priorityBoost != rhs.priorityBoost { return lhs.priorityBoost > rhs.priorityBoost }
            return lhs.fsrsState.dueAt < rhs.fsrsState.dueAt
        }
        newItems.sort { lhs, rhs in
            if lhs.priorityBoost != rhs.priorityBoost { return lhs.priorityBoost > rhs.priorityBoost }
            return lhs.tieBreakerDate < rhs.tieBreakerDate
        }
        graduatedMaintenance.sort { $0.fsrsState.dueAt < $1.fsrsState.dueAt }

        let totalDueReviews = priorityPacked.count + regularUngraduatedReviews.count + graduatedMaintenance.count
        let orderedReviews: [QueueItem]
        if totalDueReviews > backlogRescueThreshold {
            let rescued = orderBacklogRescue(
                regularUngraduatedReviews + graduatedMaintenance,
                parameters: parameters,
                now: now
            )
            orderedReviews = priorityPacked + rescued
            // 积压急救模式下保持每 5 张插入 1 张 C 档卡的节拍，仅对前端学习与尾部新卡做干扰打散
            let orderedLearning = interleaveAntiInterference(activeLearning, recentTitles: recentReviewedTitles)
            let tailRecent = (orderedLearning + orderedReviews).suffix(interferenceWindowSize).map(\.title)
            let orderedNew = interleaveAntiInterference(newItems, recentTitles: tailRecent)
            return orderedLearning + orderedReviews + orderedNew
        } else {
            regularUngraduatedReviews.sort { $0.fsrsState.dueAt < $1.fsrsState.dueAt }
            let orderedLearning = interleaveAntiInterference(activeLearning, recentTitles: recentReviewedTitles)
            let learningRecent = (recentReviewedTitles + orderedLearning.map(\.title)).suffix(interferenceWindowSize)
            let orderedMain = interleaveAntiInterference(
                priorityPacked + regularUngraduatedReviews,
                recentTitles: Array(learningRecent)
            )
            let mainRecent = (Array(learningRecent) + orderedMain.map(\.title)).suffix(interferenceWindowSize)
            let orderedNew = interleaveAntiInterference(newItems, recentTitles: Array(mainRecent))
            let newRecent = (Array(mainRecent) + orderedNew.map(\.title)).suffix(interferenceWindowSize)
            let orderedGrad = interleaveAntiInterference(graduatedMaintenance, recentTitles: Array(newRecent))
            return orderedLearning + orderedMain + orderedNew + orderedGrad
        }
    }

    // MARK: - 5. 疲劳统计辅助（精确 Poisson-binomial 尾概率 & 材料组稳健对数 RT 基线）

    /// 精确计算异质独立伯努利试验和的右尾概率 `P(K >= observedLapses)`。
    public static func poissonBinomialTail(
        failureProbabilities: [Double],
        observedLapses: Int
    ) -> Double {
        let n = failureProbabilities.count
        if observedLapses <= 0 { return 1.0 }
        if observedLapses > n { return 0.0 }

        var dp = [Double](repeating: 0.0, count: n + 1)
        dp[0] = 1.0
        for rawP in failureProbabilities {
            let p = min(0.999999, max(0.0, rawP))
            let q = 1.0 - p
            var j = n
            while j >= 1 {
                dp[j] = dp[j] * q + dp[j - 1] * p
                j -= 1
            }
            dp[0] *= q
        }
        var tail = 0.0
        for k in observedLapses...n {
            tail += dp[k]
        }
        return min(1.0, max(0.0, tail))
    }

    /// 从用户历史显式复习日志构建各材料组的个人反应时稳健基线（中位数与 `1.4826 × MAD(ln(RT/med))`）。
    public static func buildGroupRTBaselines(
        from historyLogs: [ReviewTrainingLogRecord]
    ) -> [MemoryMaterialGroup: GroupRTBaseline] {
        var buckets: [MemoryMaterialGroup: [Double]] = [:]
        for log in historyLogs where !log.isImplicitReview {
            guard let ms = ReviewTrainingLogRecord.sanitizeLatencyMs(log.recallLatencyMs) else {
                continue
            }
            let group = MemoryMaterialGroup.group(for: log.materialKind)
            buckets[group, default: []].append(Double(ms))
        }

        var result: [MemoryMaterialGroup: GroupRTBaseline] = [:]
        for group in MemoryMaterialGroup.allCases {
            let samples = buckets[group] ?? []
            guard !samples.isEmpty else { continue }
            let med = median(samples)
            let absLogDevs = samples.map { abs(log(max(1.0, $0) / max(1.0, med))) }
            let mad = median(absLogDevs)
            let sigmaHat = max(0.05, 1.4826 * mad)
            result[group] = GroupRTBaseline(
                group: group,
                sampleCount: samples.count,
                medianMs: med,
                robustSigmaLogRT: sigmaHat
            )
        }
        return result
    }

    public static func estimatedRetrievability(
        for state: FSRSCardState,
        parameters: FSRSParameters,
        now: Date
    ) -> Double {
        guard state.stability > 0.0 else { return 0.9 }
        let elapsedDays: Double
        if let last = state.lastReviewedAt {
            elapsedDays = max(0.0, now.timeIntervalSince(last) / 86400.0)
        } else {
            let overdueDays = max(0.0, now.timeIntervalSince(state.dueAt) / 86400.0)
            elapsedDays = Double(max(1, state.scheduledDays)) + overdueDays
        }
        return FSRSScheduler.currentRetrievability(
            stability: state.stability,
            elapsedDays: elapsedDays,
            parameters: parameters
        )
    }

    public static func median(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0.0 }
        let sorted = values.sorted()
        let mid = sorted.count / 2
        if sorted.count % 2 == 1 {
            return sorted[mid]
        }
        return 0.5 * (sorted[mid - 1] + sorted[mid])
    }

    private static func primaryEnglishComparisonToken(from title: String) -> String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let tokens = trimmed
            .split(whereSeparator: { !($0.isASCII && ($0.isLetter || $0 == "-")) })
            .map(String.init)
            .filter { !$0.isEmpty }
        if tokens.count == 1 {
            return tokens[0]
        }
        return tokens.max(by: { $0.count < $1.count }) ?? ""
    }
}
