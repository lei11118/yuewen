import Foundation

/// M4/M5 ARTS（Adaptive Response-Time-based Scheduling）响应时延融合 + 二键极简评级映射器：
/// - 消费前台活跃单调秒表记录的单卡净回忆耗时 `recallLatencyMs`（极端挂机上限 600,000ms，不再按 30s 一刀切丢弃长推导卡）；
/// - 按 `MemoryMaterialGroup` 材料组做 95 分位截尾（Winsorization），计算个人 RT 分位数 `rtQuantile ∈ [0, 1]`；
/// - 复习界面默认「忘了 / 记住」二键交互（可切换 4 档），由算法结合 `recallLatencyMs + hintLevelUsed + hadHandwrittenAttempt`
///   自动映射等效 FSRS-6 评级，大幅降低四键心理负担与复习疲劳。
public enum ARTSRatingMapper {
    public struct MappingDecision: Equatable, Sendable {
        public let remembered: Bool
        public let mappedRating: MemoryReviewRating
        public let sanitizedLatencyMs: Int?
        public let personalRTQuantile: Double?
        public let grantsHandwrittenActiveBonus: Bool
        public let rationale: String
    }

    /// 按材料组提取有效前台作答耗时并做 95 分位截尾（Winsorization，样本 >= 10 时将高于 P95 的值截到 P95，不丢弃合法长推导卡）。
    public static func winsorizedLatenciesMs(
        for group: MemoryMaterialGroup,
        in logs: [ReviewTrainingLogRecord],
        includeFailed: Bool = false
    ) -> (sortedWinsorized: [Int], p95CapMs: Int?) {
        var matching: [Int] = []
        for log in logs where !log.isImplicitReview {
            if !includeFailed && !log.recalledSuccessfully { continue }
            guard MemoryMaterialGroup.group(for: log.materialKind) == group,
                  let ms = ReviewTrainingLogRecord.sanitizeLatencyMs(log.recallLatencyMs) else {
                continue
            }
            matching.append(ms)
        }
        return winsorizeAscending(matching)
    }

    /// 对任意毫秒数组排序并在样本量 `>= 10` 时执行 95 分位截尾（Winsorization）。
    public static func winsorizeAscending(_ rawValues: [Int]) -> (sortedWinsorized: [Int], p95CapMs: Int?) {
        guard !rawValues.isEmpty else { return ([], nil) }
        var sorted = rawValues.sorted()
        guard sorted.count >= 10 else {
            return (sorted, nil)
        }
        let p95Index = min(sorted.count - 1, Int(floor(0.95 * Double(sorted.count - 1))))
        let cap = sorted[p95Index]
        for idx in sorted.indices where sorted[idx] > cap {
            sorted[idx] = cap
        }
        return (sorted, cap)
    }

    /// 统计用户在同材料组卡片上的有效净回忆耗时分布（按材料组 95 分位截尾；同组不足 6 条时回退全量有效日志）。
    public static func sortedPersonalLatenciesMs(
        for materialKind: MemoryMaterialKind,
        in logs: [ReviewTrainingLogRecord]
    ) -> [Int] {
        let group = MemoryMaterialGroup.group(for: materialKind)
        let groupResult = winsorizedLatenciesMs(for: group, in: logs, includeFailed: false)
        if groupResult.sortedWinsorized.count >= 6 {
            return groupResult.sortedWinsorized
        }
        var fallbackAll: [Int] = []
        for log in logs where !log.isImplicitReview && log.recalledSuccessfully {
            if let ms = ReviewTrainingLogRecord.sanitizeLatencyMs(log.recallLatencyMs) {
                fallbackAll.append(ms)
            }
        }
        return winsorizeAscending(fallbackAll).sortedWinsorized
    }

    /// 计算当前净回忆耗时在用户个人历史分布中的经验分位数（0.0 = 极快秒答，1.0 = 极慢费力）。
    public static func personalRTQuantile(
        latencyMs: Int,
        sortedHistoryMs: [Int],
        materialKind: MemoryMaterialKind
    ) -> Double {
        if sortedHistoryMs.count >= 6 {
            var lessOrEqual = 0
            for v in sortedHistoryMs {
                if v <= latencyMs {
                    lessOrEqual += 1
                } else {
                    break
                }
            }
            return Double(lessOrEqual) / Double(sortedHistoryMs.count)
        }

        // 冷启动先验中位数（覆盖全部 3 个材料组 / 8 种材料枚举）
        let priorMedianMs: Double
        switch MemoryMaterialGroup.group(for: materialKind) {
        case .vocabularyTerm:
            priorMedianMs = 3200.0
        case .conceptDefinition:
            priorMedianMs = 4800.0
        case .derivationOcclusion:
            priorMedianMs = 7500.0
        }
        let ratio = Double(latencyMs) / priorMedianMs
        // 使用平滑对数 S 曲线映射到 [0, 1]，ratio == 1.0 -> 0.50
        let z = log(max(0.05, ratio)) * 1.65
        return 1.0 / (1.0 + exp(-z))
    }

    /// 将极简二键选择（「记住 / 忘了」）结合 ARTS 响应时延、渐进提示级与手写默写尝试映射为等效 FSRS-6 评级。
    public static func mapBinaryOutcome(
        remembered: Bool,
        rawLatencyMs: Int?,
        hintLevelUsed: HintDisclosureLevel,
        hadHandwrittenAttempt: Bool,
        materialKind: MemoryMaterialKind,
        historyLogs: [ReviewTrainingLogRecord]
    ) -> MappingDecision {
        let sanitized = ReviewTrainingLogRecord.sanitizeLatencyMs(rawLatencyMs)

        guard remembered else {
            return MappingDecision(
                remembered: false,
                mappedRating: .again,
                sanitizedLatencyMs: sanitized,
                personalRTQuantile: nil,
                grantsHandwrittenActiveBonus: false,
                rationale: "未回忆出 → 重来（10 分钟后再练）"
            )
        }

        let sortedHistory = sortedPersonalLatenciesMs(for: materialKind, in: historyLogs)
        let quantile: Double? = sanitized.map {
            personalRTQuantile(latencyMs: $0, sortedHistoryMs: sortedHistory, materialKind: materialKind)
        }

        let independentHandwriting = hadHandwrittenAttempt && hintLevelUsed == .none

        // 1. 查看了答案或结构提示 -> 强制收敛为 .hard（防止提示辅助造成稳定性虚高）
        if hintLevelUsed >= .partialStructure {
            return MappingDecision(
                remembered: true,
                mappedRating: .hard,
                sanitizedLatencyMs: sanitized,
                personalRTQuantile: quantile,
                grantsHandwrittenActiveBonus: false,
                rationale: "借助深度提示回忆 → 困难"
            )
        }

        // 2. 查看了关键词提示：结合时延，较慢记 .hard，流畅记 .good（永不记 .easy）
        if hintLevelUsed == .keywords {
            if let q = quantile, q >= 0.65 {
                return MappingDecision(
                    remembered: true,
                    mappedRating: .hard,
                    sanitizedLatencyMs: sanitized,
                    personalRTQuantile: q,
                    grantsHandwrittenActiveBonus: false,
                    rationale: "关键词提示且检索偏慢 → 困难"
                )
            }
            return MappingDecision(
                remembered: true,
                mappedRating: .good,
                sanitizedLatencyMs: sanitized,
                personalRTQuantile: quantile,
                grantsHandwrittenActiveBonus: false,
                rationale: "关键词提示后想起 → 良好"
            )
        }

        // 3. 无提示独立回忆：结合个人 RT 分位数与手写默写主动提取
        if let q = quantile {
            if q <= 0.25 || (independentHandwriting && q <= 0.45) {
                return MappingDecision(
                    remembered: true,
                    mappedRating: .easy,
                    sanitizedLatencyMs: sanitized,
                    personalRTQuantile: q,
                    grantsHandwrittenActiveBonus: independentHandwriting,
                    rationale: independentHandwriting ? "无提示手写秒答 → 轻松" : "极快独立提取 → 轻松"
                )
            }
            if q >= 0.82 && !independentHandwriting {
                return MappingDecision(
                    remembered: true,
                    mappedRating: .hard,
                    sanitizedLatencyMs: sanitized,
                    personalRTQuantile: q,
                    grantsHandwrittenActiveBonus: false,
                    rationale: "无提示但检索耗时偏长 → 困难"
                )
            }
            return MappingDecision(
                remembered: true,
                mappedRating: .good,
                sanitizedLatencyMs: sanitized,
                personalRTQuantile: q,
                grantsHandwrittenActiveBonus: independentHandwriting,
                rationale: independentHandwriting ? "无提示手写默写成功 → 良好+" : "稳定独立提取 → 良好"
            )
        }

        // 4. 挂机超 30s 被剔除或未计时时回退稳健 .good（避免误判）
        return MappingDecision(
            remembered: true,
            mappedRating: .good,
            sanitizedLatencyMs: nil,
            personalRTQuantile: nil,
            grantsHandwrittenActiveBonus: independentHandwriting,
            rationale: independentHandwriting ? "无提示手写默写成功 → 良好+" : "记住 → 良好"
        )
    }
}
