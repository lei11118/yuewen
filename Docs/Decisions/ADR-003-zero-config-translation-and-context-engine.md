# ADR-003：零配置默认翻译策略与 Context-Aware Range Translation 边界

- **状态**：已采纳（Phase 1 / B2 原型验证中）
- **日期**：2026-12-05
- **影响范围**：`Features/Reading/ContextTranslationEngine.swift`、`Infrastructure/`

## 决策内容
1. **双模式诚实区分**：
   - `basicDirect`（零配置兜底）：接入 Apple 系统 `Translation` 框架（真机可用，Simulator 上显式返回能力不可用说明并保持 UI 可测），**仅翻译选中字符串本身**；UI 明确标示「基础直译（未启用语境消歧）」，严禁伪装成上下文语境释义。
   - `contextAware`（标准语境翻译）：通过用户配置的兼容 OpenAI API（后续可扩展其他服务），将 `targetText`（所选文本）、`contextText`（所属句子或邻近句）与 `glossaryHints` 结构化分离发送，仅返回当前所选内容在该语境下的精准译义与词性说明。
2. **默认引擎不可自动偷换**：遵循总计划第 9.6 节，当用户选定的默认引擎失败或未配置 Key 时，给出明确错误提示与重试/切换入口，不隐式切换为其他收费或远程服务。
3. **异步竞态与缓存隔离**：
   - 引入单调递增 `selectionRevision` + 主动 `Task.cancel()`；返回写回前必须校验 `response.selectionRevision == currentRevision`。
   - 本地缓存 Key 必须包含：`normalizedTarget + normalizedContext + sourceLang + targetLang + engineID + modelID + translationMode + glossaryHash`，读取目标 `P95 ≤ 20ms`。

## 风险与验证
- Simulator 无法运行 Apple `TranslationSession`：测试拆分为纯逻辑 XCTest（上下文窗口截取、版本防串台、缓存 Key 隔离、Mock API 响应）+ 真机物理设备验证系统翻译。
