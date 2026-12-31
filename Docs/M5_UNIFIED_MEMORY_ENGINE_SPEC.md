# M5 个性化 180+ 天统一记忆引擎实现规格书（v2.2 代码核对定稿）

> 适用仓库：`yuewen`（基于已完成 P0+P1 安全与持久化修复后的 `main` 工作区）  
> 工程约束：`SWIFT_VERSION: 6.0`、`SWIFT_STRICT_CONCURRENCY: complete`、零第三方依赖、全离线优先（Apple 系统框架 + `SQLite3` + `Accelerate` 可选）。  
> 面向执行者：可直接交付 Antigravity（反重力）按阶段开发与验收。  
> 本版已完成与仓库真实源码及现有单测的逐行核对，消除了 30s 截断测试冲突、双隐式账本与枚举映射等 5 处落地隐患（见文末附录）。

---

## 1. 核心目标与务实边界

### 1.1 唯一产品与算法目标
在**个性化适配用户个人大脑**的前提下，以**最少的总学习与复习耗时**将各类知识（英语词汇/短语、数学公式/推导、专业概念、原页遮挡）推进到**至少半年（$S \ge 180$ 天，可配 365 天）不遗忘稳态**，直接提升真实学习能力与迁移效果。

> 口径：$S \ge 180$ 天指“第 180 天时模型预测回忆概率为 90%”，不是保证不遗忘。

### 1.2 交互与工程边界（显式划定 Do / Don't）
- **坚持做（高 ROI、复用现有底座）**：
  - 保留**极速改良闪卡流**（默认极简二键「忘了 / 记住」+ ARTS 响应时延融合），保证单次 3–8 秒低阻力完成提取，维系每日坚持率。
  - **零手动制卡**：英语查词自动带原书语境句与原页锚点；数学/专业内容直接复用 `FreeOcclusionMask` 生成原页局部遮挡图卡；复杂卡按需拉开现有 `HandwritingRecallScratchpadView` 手写默写。
  - 将复杂数学（SSP-MMC 最短路径、个人参数拟合、工作记忆控流）全部隐藏在后台调度中，不增加前端操作负担。
- **明确砍掉（不做科幻与高风险过拟合）**：
  - 本期不做残差 ML 层（重启条件见第 2 层）。
  - 不做离线自动生成综合数学大题或变式新例句（无端侧大模型，模板题体验极差）。
  - 不做黑盒 NLP 自动从任意 PDF/EPUB 抽取知识依赖图（噪声大，乱连边会破坏调度）。
  - 不在单人端侧从零训练深度神经网络（单人前数月仅数千条日志，必然过拟合且丢失显式稳定性 $S$）。

---

## 2. 现有记忆系统整合审查结论

当前仓库已完成 FSRS-6（21 参数）调度核、ARTS 二键时延映射、365 天帕累托后台仿真、SQLite 生词状态表（`vocab_fsrs_states`）与 `memory_kv_settings` 表，但仍存在 **5 处阻碍“最短时间达标 180 天 + 真个性化”的核心缺口**：

| 编号 | 现有文件 | 现状问题 | M5 修复策略 |
| :--- | :--- | :--- | :--- |
| G1 | `App/Sessions/MemorySession.swift`、`Infrastructure/UserDatabaseStore.swift` | `vocabReviewLogs` 仅存内存数组，`MemoryManager.deckPolicies` 与双隐式账本（`implicitLedger` / `vocabImplicitLedger`）未持久化；重启后生词日志清零，ARTS 与个人拟合断层 | 统一写入 SQLite `memory_review_logs`、`memory_kv_settings` 与 `implicit_review_ledger` 表，纳入 `DatabaseBackupPayload` 原子备份恢复 |
| G2 | `Features/Memory/FSRS6Optimizer.swift` | 有效转移数 `>= 20` 即用**同一批训练集**判胜负，21 参数在小样本存在过拟合隐患；手写加成 `*1.14 / *1.08` 写死为魔法数 | 门槛提至 `>= 400` 且验证区覆盖 `>= 10` 个自然日，改为**扩展窗口时序验证 + 按日 Block Bootstrap 95% CI 门控**；手写加成暂保留为具名常量；残差模型延后 |
| G3 | `Features/Memory/FSRSScheduler.swift` | 固定 `requestRetention` 非时间最优；无 Interval Fuzz 与负荷均衡，批量导新卡易扎堆爆仓 | 新增 `SSPMMCController` 求解 $S_{\text{target}} = 180$ 天分材料组二维最优策略表 $\pi^*(D, S)$ + 负荷均衡 Fuzz + 基于 $V^*(D, S)$ 的水蛭卡判据 |
| G4 | `Features/Memory/MemoryManager.swift`、`MemorySession.swift` | 出题仅按 `dueAt` 排序，缺少工作记忆容量保护、易混词干扰打散与会话疲劳熔断 | 新增 `WorkingMemoryLoadController`：槽位控流、前摄干扰打散、三档积压急救、10 卡窗口疲劳熔断与冷却重置 |
| G5 | `Features/Memory/MemoryManager.swift`、`MemorySession.swift` | 生词与全知识卡双轨重复逻辑；已有 `KnowledgeRelationRecord` 图谱未接入确定性 FIRe 压缩 | 队列层优先选择覆盖多到期生词的已存短语/例句，并对用户手建 `KnowledgeRelationRecord` 有向边做 0.20–0.32 保守传导 |

---

## 3. M5 统一记忆引擎四层架构与数学规格

### 第 1 层：数据闭环与统一持久化契约

1. **生词复习日志落盘**：
   - `MemorySession.reviewVocabularyEntry(...)` 产生 `ReviewTrainingLogRecord`（`deckID == "vocab"`）后，异步调用 `databaseStore.appendReviewLog(log)` 写入既有 `memory_review_logs` 表。
   - `MemorySession.bootstrapPersistentRecords(from:)` 启动加载 `logs` 时，按 `log.deckID == "vocab"` 分流还原 `vocabReviewLogs`，其余交给 `memoryManager.replaceAll(...)`，彻底打通跨重启日志累积。
2. **牌组策略与目标天数落盘**：
   - 复用已有 `memory_kv_settings` 表，新增 2 个设置键：
     - `deck_policies_v1`：`[String: DeckMemoryPolicy]` JSON
     - `sspmmc_target_days_v1`：`Double`（默认 `180.0`，支持 `180.0` / `365.0`）
   - 在 `DatabaseBackupPayload` 中以 `decodeIfPresent` 默认值方式扩展 `deckPolicies`、`sspMMCTargetDays` 与 `implicitLedger`，保证对历史 `.yuewenbackup.zip` 100% 向下兼容。
3. **日志字段、时延上限调整与前台活跃计时要求**：
   - 经代码核对，现有 `ReviewTrainingLogRecord` **已完整具备** `materialKind`、`recallLatencyMs`、`hintLevelUsed`、`hadHandwrittenAttempt`、`reviewedAt`、`deckID`、`isImplicitReview`，无需重复新增字段。
   - **解除 30s 构造层硬丢弃（关键）**：现有 `ReviewTrainingLogRecord.maxValidRecallLatencyMs` 为 `30_000`，且在 `init` / `init(from:)` 中调用 `sanitizeLatencyMs` 将 `> 30s` 直接置为 `nil`。须将 `maxValidRecallLatencyMs` 放宽至 `600_000`（10 分钟极端挂机保护），由 `ARTSRatingMapper` 与 `SSPMMCController` 各自按材料组 95 分位截尾；**同步更新 `Tests/M4MemoryEngineTests.swift`（第 212–215 行）**的离群挂机测试输入（改为 `900_000ms`），避免 M4/M5 测试冲突。
   - **前端计时实现要求**：不得仅用 `Date().timeIntervalSince(cardShownAt)`，须在复习视图中结合 SwiftUI `scenePhase`（仅在 `.active` 态累加单调时钟 `ContinuousClock` / `CACurrentMediaTime()`），进 `.inactive`/`.background` 自动暂停，返回 `.active` 恢复。
4. **双隐式传导账本统一落盘与通道扩展**：
   - 仓库当前并存两份内存账本：`memoryManager.implicitLedger` 与 `memorySession.vocabImplicitLedger`。须统一持久化至 SQLite（新增 `implicit_review_ledger` 表，启动时按来源或目标卡归属还原）并纳入 `DatabaseBackupPayload`。
   - 在 `ImplicitReviewLedgerEntry.Channel` 新增 `case knowledgeGraphDependency = "knowledgeGraphDependency"`，用于记录用户手建知识图谱有向边的 FIRe 传导。

### 第 2 层：FSRS-6 个人参数拟合（带防过拟合门控）

拟合目标向**官方默认参数** $w^0$ 收缩（不是向 0）：

$$\mathcal{L}(w) = \sum_i \text{LogLoss}_i(w) + \frac{\lambda}{2}\sum_k \Big(\frac{w_k - w^0_k}{\sigma_k}\Big)^2$$

$\sigma_k$ 为各参数的先验尺度（参考官方 FSRS 优化器；取值来源写进代码注释）；$\lambda$ 只允许在训练数据内部选取。

1. **样本门槛**：有效间隔转移数 `< 400`（工程取值），或验证区（后 4 块合计）覆盖的独立自然日数 `< 10` 天时，不拟合，沿用 $w^0$（避免短期集中刷题导致自然日 Block Bootstrap 组合过少）。
2. **扩展窗口时序验证**：按 `reviewedAt` 升序切成 5 个等量时间块；对 $k = 2 \dots 5$，用前 $k-1$ 块拟合，在第 $k$ 块上记录逐条 $\Delta_i = \text{LogLoss}_i(\text{拟合}) - \text{LogLoss}_i(w^0)$。
3. **采纳条件**：合并 4 块的 $\Delta_i$，按自然日做 Block Bootstrap，95% 置信区间上界 `< 0` 才采纳；采纳后用全部可用数据重拟合。
4. **重拟合频率**：有效转移数较上次尝试增长 `>= 20%` 才再跑。
5. **样本剔除**：区间 `(prevReviewDate, curReviewDate)` 内该 `cardID` 在隐式账本中存在**实际改变了稳定性（`stabilityAfter > stabilityBefore`）**的传导记录（排除仅推迟展示的 `.siblingBurying`），该转移不进训练集和验证集。
6. 手写加成 `*1.14 / *1.08` 保留为具名常量（经验值，未验证），不参与拟合。

#### 延后项：残差模型（本期不实现）
重启须同时满足：
- 有效转移数 `>= 1000`；
- 只有排程时已知的特征（材料类型、有无语境句）可以影响间隔，且必须接入价值迭代与间隔计算；时段、会话时长、RT 漂移只可用于会话内排序；
- 不用作答过程中才确定的特征（如“手写且未用提示”，与结果相关，有标签泄漏风险）；
- 通过与上面相同的采纳门控。

### 第 3 层：SSP-MMC(180 天) 最短时间最优控制器

新增 `Features/Memory/SSPMMCController.swift`，用动态规划替代“固定目标留存率”。

1. **状态空间与终止条件**：
   - 难度离散网格：$D \in [1.0, 10.0]$ 均匀分 $N_D = 20$ 档；
   - 对数稳定性离散网格：$\ln S \in [\ln 0.1, \ln S_{\text{target}}]$ 均匀分 $N_S = 64$ 档（默认 $S_{\text{target}} = 180.0$ 天，总状态数 $1280$）；
   - 终止边界：所有 $S \ge S_{\text{target}}$ 的状态满足 $V(D, S) = 0$（半年稳态毕业）。
2. **个人时间成本估计（分材料组）**：完整覆盖 `MemoryMaterialKind` 全部 8 个枚举值（与第 4 层槽位严格一致）：
   - **词汇术语组**：`.vocabulary`、`.term`；
   - **概念定义组**：`.definition`、`.concept`、`.custom`（及历史 `nil` 回退）；
   - **推导定理与遮挡组**：`.formulaDerivation`、`.theorem`、`.visualOcclusion`。
   - 使用有效前台作答耗时；**不按 30s 一刀切剔除**，改为把高于本组 95 分位的值截到 95 分位（Winsorization）。
   - 冷启动 $(c_{\text{recall}}, c_{\text{lapse}})$：词汇 `4.5s / 16s`；概念 `10s / 30s`；推导与遮挡 `30s / 80s`（后两组为占位初值）。本组记录 `>= 50` 条后改用个人统计。
   - $c_{\text{lapse}}$ 仍为“遗忘当次 + 一次重练”，强制 $c_{\text{lapse}} \ge 2.2 \cdot c_{\text{recall}}$。
3. **贝尔曼最优性方程（Value Iteration）**：
   对每个格点 $(D_i, S_j)$，在候选触发提取概率集合 $R \in \{0.70, 0.72, \dots, 0.96\}$（14 个离散动作）上最小化期望总剩余秒数：

   $$V_{k+1}(D_i, S_j) = \min_{R} \Big\{ R \cdot \big(c_{\text{recall}} + V_k(D_{\text{ok}}, S_{\text{ok}})\big) + (1 - R) \cdot \big(c_{\text{lapse}} + V_k(D_{\text{fail}}, S_{\text{fail}})\big) \Big\}$$

   其中 $(D_{\text{ok}}, S_{\text{ok}})$ 按 FSRS-6 `good` 转移计算，$(D_{\text{fail}}, S_{\text{fail}})$ 按 FSRS-6 `again` 转移计算，并用双线性插值读取网格值。
   - **极端格点保护**：每个材料组各解一张 $V^*$ / $\pi^*$ 表，状态转移预计算一次、三组共用；为防止极高难度极低稳定性角落格点（如 $D=10, S=0.1$）拉长收敛，对单状态期望成本设置安全上界 `V_cap = 3600.0s`（或 `100 * c_lapse` 取大者）。
   - 迭代至 $\max |V_{k+1} - V_k| < 0.001\text{s}$，上限 1000 轮；返回 `converged` 标志，未收敛时弃用该表并回退固定目标留存率。
4. **策略输出与三大工程能力**：
   - **动态最优间隔**：查表 $\pi^*(D, S) \to R^*$，代入 FSRS-6 反函数求基础间隔 $\Delta t_{\text{base}}$；
   - **负荷均衡 Fuzz（Load-Balanced Fuzz）**：对 $\Delta t_{\text{base}} \ge 4$ 天的卡片，在 $\pm 5\%$（至少 $\pm 1$ 天）窗口内选择**未来每日到期负载最少的那一天**，消除批量导入导致的周期性爆仓；
   - **水蛭卡（Leech）判据**：`lapses >= 3` 且 $V^*(D, S) > 3.0 \times \text{median}(V^*)$ 时标记 `isHighCostLeech = true`。中位数**只在同材料组、未毕业（$S < S_{\text{target}}$）且有显式复习的卡**上计算；样本不足 20 张时不判定。
   - **毕业态管理**：$S \ge S_{\text{target}}$ 时标记“已达标（预测第 $S_{\text{target}}$ 天回忆概率 90%）”，默认降入低频维护，把每日配额留给未达标卡片。
   - **上线开关**：第 5 节第 4 项对照未通过时，保持固定目标留存率。

### 第 4 层：微观工作记忆控制 + 务实版 FIRe + 改良闪卡流

新增 `Features/Memory/WorkingMemoryLoadController.swift`，接管单次会话的出题排序与放行：

1. **工作记忆槽位控流（Working Memory Slot Cap）**：
   - 定义材料内在负荷权重（覆盖全部 8 个 `MemoryMaterialKind`）：`.vocabulary / .term` = `1.0` 槽；`.definition / .concept / .custom`（含 `nil`）= `1.5` 槽；`.formulaDerivation / .theorem / .visualOcclusion` = `2.0` 槽。
   - 统计当前会话中处于 `learning / relearning` 且尚未连续答对的活跃槽位总和 `activeSlots`。
   - 当 `activeSlots >= personalSlotCap`（默认 `4.5`，随个人近期短时正确率在 `3.5...6.0` 自适应）时，暂停从新卡池注入新卡，优先完成当前活跃卡的短时提取巩固。
2. **前摄干扰打散（Anti-Interference Interleaving）**：
   - 选下一张待复习卡时，检查候选卡与最近 3 张已复习卡的冲突：
     - 同文档遮挡兄弟卡（`siblingGroupKey` 相同）已在日级别分散；
     - 英文生词若词长 $\ge 4$ 且 Damerau-Levenshtein 编辑距离 $\le 2$（或共享长度 $\ge 4$ 的前缀），施加短期排序惩罚，自动延后 3–5 位出题。
3. **积压防雪崩排序（Backlog Rescue）**：到期积压 `> 40` 时分三档：
   - A 档 $R \in [0.55, 0.85]$：按 $R$ 升序（最危险的先救）；
   - B 档 $R > 0.85$：按 $R$ 升序；
   - C 档 $R < 0.55$：按 $R$ 降序。
   - 出题顺序 A → B → C，但只要 C 档非空，每 5 张固定插 1 张 C 档卡，避免其永远排不上。
4. **在线疲劳熔断与冷却重置（Session Fatigue Guard）**：
   - 窗口为最近 10 张显式复习卡，本轮已复习 `>= 12` 张后开始判定，任一成立即 `fatigueLevel = .elevated`：
     - **失误**：窗口内实际失误数 $k$，按各卡预测失误概率 $1 - R_i$ 的 Poisson-binomial 分布有 $P(K \ge k) < 0.005$。
     - **反应时**：$z_i = \ln(\text{RT}_i / \text{本组个人中位 RT})$，窗口内 $\text{median}(z) \ge 1.2\,\hat\sigma$，其中 $\hat\sigma = 1.4826 \times \text{MAD}(z)$（个人历史）。本组记录不足 30 条的卡不参与；参与卡少于 8 张时不判反应时。
   - **触发后行为**：顶部非阻塞提示“专注度下降，建议休息或切轻量巩固”；暂停注入新卡，暂缓 $S \ge 30$ 天的老卡。
   - **解除与冷却规则**：满足以下任一条件即重置会话窗口并恢复 `.normal`：(a) 距离上次复习间隔 `>= 10` 分钟（视为休息后的新会话）；(b) 用户主动点击提示条中的“继续正常复习”（赋予 10 张卡冷却期，冷却期内不再重复弹窗）。
5. **务实版 FIRe 确定性打包压缩**：
   - **英文短语优先打包**：当队列中存在已收藏的短语/例句卡，且其包含 $\ge 2$ 个当前已到期或 24 小时内即将到期的单词卡时，自动提升该短语卡出题优先级；回忆成功后直接沿用既有 `MemorySession.propagateVocabPhraseToWords`（现有实现已采用 `0.25–0.40` 折扣并限制单次增幅在 `[0.06·S, 0.35·S]`，保持语义不变）。
   - **用户手建图谱边传导**：仅遍历 `KnowledgeRelationRecord` 中 `authoredByUser == true && isDirected == true` 的边（`fromNodeID` 依赖/包含 `toNodeID`），当高层节点关联卡回忆成功时，对已处于 `.review` 态的底层节点关联卡做保守更新 $S' = S + \kappa\,(S_{\text{good}} - S)$，$\kappa \in [0.20, 0.32]$，$S_{\text{good}}$ 为按当前 $R$ 计算的 FSRS-6 `good` 结果，并记入通道 `.knowledgeGraphDependency`。
   - **账本与拟合**：短语与图谱传导均落盘至隐式账本；拟合时按第 2 层第 5 条剔除 `stabilityAfter > stabilityBefore` 覆盖到的转移区间。

---

## 4. 精确文件变更矩阵与实施排期

### Phase 1a：数据持久化（最先做，单独合入）
> 生词日志目前重启即丢，晚一天就少一天数据。

1. `Shared/KnowledgeAndMemoryContracts.swift`
   - 将 `ReviewTrainingLogRecord.maxValidRecallLatencyMs` 放宽至 `600_000`（同步更新 `Tests/M4MemoryEngineTests.swift` 第 212–215 行离群挂机测试输入至 `900_000`）。
   - 在 `ImplicitReviewLedgerEntry.Channel` 新增 `.knowledgeGraphDependency`。
2. `Infrastructure/UserDatabaseStore.swift`
   - `DatabaseBackupPayload` 向下兼容新增 `deckPolicies`、`sspMMCTargetDays` 与 `implicitLedger`。
   - 新增 `saveDeckPolicies` / `loadDeckPolicies`、`saveSSPMMCTargetDays` / `loadSSPMMCTargetDays`（复用 `memory_kv_settings` 表）及 `implicit_review_ledger` 表读写。
3. `App/Sessions/MemorySession.swift` & `Features/Memory/MemoryManager.swift`
   - `MemorySession.reviewVocabularyEntry` 异步落盘 `vocabReviewLogs` 至 `databaseStore.appendReviewLog(log)`；同步落盘 `memoryManager.implicitLedger` 与 `vocabImplicitLedger`；启动 `bootstrapPersistentRecords` 时从 SQLite 完整还原。
4. 复习前端计时器（`App/PersonalDictionarySheet.swift`、`App/Companion/CompactFragmentReviewView.swift`）
   - 接入 `scenePhase` 活跃秒表，记录扣除后台/锁屏后的有效作答耗时。

### Phase 1b：拟合门控
5. `Features/Memory/FSRS6Optimizer.swift`
   - 按第 2 层改造 `fitPersonalParameters`（`>= 400` 转移 + `>= 10` 个自然日 + 5 折扩展窗口 + 自然日 Block Bootstrap 95% CI 上界 `< 0` + 隐式传导区间剔除）。不新增 `BrainResidualModel.swift`。

### Phase 2：SSP-MMC(180 天) 最短时间求解器与负荷均衡 Fuzz
1. 新增 `Features/Memory/SSPMMCController.swift`
   - 新增 `MemorySessionFatigueState`、`LeechInterventionHint`（`Hashable, Codable, Sendable`，放入契约文件）。
   - 实现分材料组的 `20 × 64` 网格 Value Iteration（含 `V_cap` 保护与 `converged` 标志）、`PolicyTable`（`Sendable` 值类型）、双线性插值查表 `optimalRetention(group:difficulty:stability:)`、剩余期望耗时 `expectedRemainingSeconds(group:difficulty:stability:)`、以及 `isHighCostLeech(...)`。
2. `Features/Memory/FSRSScheduler.swift`
   - 新增支持 `SSPMMCController.PolicyTable` + `dailyDueCounts: [Int: Int]`（负荷均衡 Fuzz）的重载接口，保留旧签名确保既有测试 100% 兼容。
3. `App/Sessions/MemorySession.swift` & `Features/Memory/MemoryManager.swift`
   - 在后台 `Task.detached(priority: .utility)` 中计算并缓存 `SSPMMCController.PolicyTable`（参数变更或目标天数切换时重算），接管下一次间隔排布。

### Phase 3：工作记忆会话控制、务实版 FIRe 与改良闪卡轻提示
1. 新增 `Features/Memory/WorkingMemoryLoadController.swift`
   - 实现工作记忆槽位控流、近邻编辑距离干扰打散、三档积压急救排序、以及近 10 卡滑动窗口疲劳检测与冷却重置。
2. `Features/Memory/MemoryManager.swift` & `App/Sessions/MemorySession.swift`
   - 接入 `WorkingMemoryLoadController` 驱动复习队列；
   - 接入 `KnowledgeRelationRecord`（仅 `authoredByUser && isDirected`）确定性 FIRe 传导与英文短语多词打包优先出题。
3. `App/PersonalDictionarySheet.swift` & `App/Companion/CompactFragmentReviewView.swift`
   - 在现有极简二键闪卡流中增加 3 处极轻 UI 反馈（不破坏沉浸极简美学）：
     - 顶部非阻塞疲劳轻提示条（仅在 `.elevated` 时出现，支持“继续正常复习”冷却解锁）；
     - 高成本水蛭卡（`isHighCostLeech`）展示“建议回看原页 / 手写拆解”轻胶囊按钮，一键展开现有 `HandwritingRecallScratchpadView` 或跳转原书页锚点；
     - 展示卡片“距离 180 天稳态进度条 / 已达半年稳态”极简标识。

---

## 5. CI 与单元测试验收红线

新增 `Tests/M5UnifiedMemoryEngineTests.swift`，须在 `SWIFT_STRICT_CONCURRENCY: complete` 下全绿通过：

1. **数据闭环与重启恢复**：生词复习写入后重建 `UserDatabaseStore` 与 `MemorySession`，日志、个人耗时统计、牌组策略、双隐式账本 100% 恢复，`.yuewenbackup.zip` 往返无损。
2. **旧备份向下兼容**：解码不含 `deckPolicies / sspMMCTargetDays / implicitLedger` 字段的旧版 JSON 不报错且回退安全默认值。
3. **拟合门控**（多种子部分可列为慢测试）：
   - 转移数 `< 400` 或验证区覆盖自然日 `< 10` 天时 `adoptedPersonalWeights == false`；
   - 用 $w^0$ 生成的无个性化数据，`>= 100` 个固定种子，采纳比例 `<= 5%`；
   - 真实稳定性为默认预测 1/4 的合成数据（`>= 3000` 条）应被采纳；
   - 含 `stabilityAfter > stabilityBefore` 隐式传导的区间不出现在训练集和验证集，而纯 `.siblingBurying` 不触发误剔除。
   - 注：阈值依据单参数简化模拟，21 参数实现需实测；不通过时先查原因，不要放宽无信号场景的 5%。
4. **SSP-MMC**：
   - 默认参数下 `converged == true`；Release 下三组合计目标 `< 200ms`（以实测为准），Debug CI 只断言收敛；
   - $V(D, S \ge 180) == 0$，固定 $D$ 时 $V$ 随 $S$ 单调非增；
   - 对照：固定目标留存率在 `0.70...0.96`（步长 0.01）扫描取最优；使用与求解器一致的 `good/again` 二项转移分布、同一成本、固定种子、模拟至全部毕业，SSP-MMC 平均每卡总耗时 `<=` 最优固定值的 `0.95` 倍（词汇组冷启动成本）。
5. **负荷均衡 Fuzz**：同日批量创建的 60 张同参数卡片在 14 天后分布到多个相邻日期，单日峰值不超过无 Fuzz 时的 65%。
6. **工作记忆槽位控流**：活跃 `learning` 槽位达到上限（如 2 张推导卡 + 1 张词卡 = 5.0 槽）时停止发新卡。
7. **前摄干扰打散**：待复习词中同时有 `affect` 与 `effect` 时，出题索引间距 $\ge 3$。
8. **疲劳熔断与冷却**（每组 `>= 5000` 场、50 张的固定种子模拟）：
   - 无疲劳：独立失误率 $p \in \{0.05, 0.1, 0.2\}$、$\ln \text{RT}$ 标准差 $\in \{0.4, 0.6, 0.8\}$，各组合误报率 `<= 5%`；
   - 疲劳：$p = 0.1$、标准差 0.6，第 26 张起失误率升至 0.45 且 RT 翻倍，检出率 `>= 90%`；
   - 触发后队列暂缓新卡与 $S \ge 30$ 天老卡；间隔 `>= 10` 分钟或用户点击继续后恢复正常。
9. **水蛭卡**：高难度反复遗忘卡能触发；过半卡片已毕业时，不得把所有 `lapses >= 3` 的卡都判为水蛭。
10. **FIRe 边界**：仅用户手建有向边（`.knowledgeGraphDependency`）与“英文短语→已存单词”（`.phraseToWord`）触发传导，全部记入隐式账本并落盘。
11. **积压排序**：三档齐全时 A 档先出，且每 5 张含 1 张 C 档。
12. **耗时统计**：一条 90s 的推导卡成功记录不会被 `ReviewTrainingLogRecord` 丢弃，且 `M4MemoryEngineTests` 同步通过。

---

## 附录：相对 v1 的改动、模拟依据与审查补丁

数值来自独立的 Python 模拟（FSRS-6 默认参数、假设模型完全正确、失误独立、RT 对数正态），**未运行仓库代码**。

| 改动 | 依据 |
| :--- | :--- |
| 残差层延后 | v1 中它进不了排程；12 维、无任何信号时，80/20 门控仍有约 37–41% 采纳率 |
| 新采纳门控 | 单参数模拟：无信号采纳率 0.25%（v1 规则为 4–23%）；真实稳定性减半时，400 / 1000 / 3000 条的检出率约 24% / 68% / 98%。小样本下多半保持默认值，这是有意的 |
| 值迭代收敛条件 | 80 轮后残差 0.33s；阈值 0.001s 约需 200 轮，误差约 0.02s |
| 对照最优固定值 | 每卡耗时：SSP-MMC 约 42.6s，固定 0.90 约 55.9s，最优固定值 (0.93) 约 48.1s |
| 新疲劳规则 | v1 无疲劳时误报 57–95%（反应时）、约 67%（失误）；v2 合计约 2.5–3.6%。个人 RT 离散度大（0.8）时，单靠反应时的检出率降到约 60% |

**v2.1 审查补齐的 4 处算法/工程边界**：
1. 拟合门控补充“验证区覆盖独立自然日数 `>= 10` 天”，防止短期集中刷满 400 条导致自然日 Block Bootstrap 失真；
2. SSP-MMC 值迭代补充极端角落格点成本上界 `V_cap`，防止单个极难格点拉垮整张表的 `converged` 判定，并在测试 4 明确要求对照模拟采用与求解器一致的 `good/again` 二项转移；
3. 疲劳熔断补充解除与冷却规则（间隔 `>= 10` 分钟自动重置，或手动点击继续获得 10 卡冷却）；
4. 明确前台有效计时必须基于 `scenePhase` 活跃秒表累加，不得简单用 `Date()` 相减。

**v2.2 源码逐行核对补齐的 5 处仓库对齐修正**：
1. 实测 `ReviewTrainingLogRecord.maxValidRecallLatencyMs` 当前为 `30_000` 且在 `init/init(from:)` 直接置 `nil`，明确放宽至 `600_000` 并同步更新 `Tests/M4MemoryEngineTests.swift:212-215`，消除与 Test 12（90s 推导卡不丢弃）的直接冲突；
2. 核对确认 `ReviewTrainingLogRecord` 已包含全部 7 个所需字段，避免重复加字段；
3. 核对确认仓库存在 `memoryManager.implicitLedger` 与 `vocabImplicitLedger` 双内存账本，明确统一落盘还原，并为 `ImplicitReviewLedgerEntry.Channel` 新增 `.knowledgeGraphDependency`；
4. 拟合样本剔除明确限定为 `stabilityAfter > stabilityBefore` 的传导条目，避免误把仅推迟展示的 `.siblingBurying` 当作隐式复习剔除；
5. 补全 `MemoryMaterialKind.custom`（及历史 `nil`）到概念定义组（1.5 槽）的映射，确保 Swift 6 穷尽 `switch` 无歧义。

**尚未验证的取值**：概念与推导组的冷启动耗时、$\sigma_k$、400 / 1000 条门槛、$\kappa$。
