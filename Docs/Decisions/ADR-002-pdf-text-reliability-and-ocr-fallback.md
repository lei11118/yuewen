# ADR-002：PDF 原生文字可靠性判定与三层文本映射契约

- **状态**：已采纳（Phase 1 / B1 原型验证中）
- **日期**：2026-12-05
- **影响范围**：`Features/Reading/`、`Shared/TextRangeMapping.swift`

## 决策内容
1. **混合文字提取准入判定**：对每页 `PDFPage` 先提取原生 `NSAttributedString` 与字符包围盒，计算 `PageTextReliabilityReport`：
   - 字符数 `< 20` 且页面含大面积栅格图像覆盖（或无文本层）→ 整页触发 `Vision` OCR；
   - 替换符（`U+FFFD`）或私有区（`U+E000...U+F8FF`）字符占比 `> 5%`，或非法/零尺寸包围盒占比 `> 25%` → 判定原生文本不可靠，回退页面/区域 OCR；
   - 通过检查的原生页面严格 **不触发** 重复 OCR。
2. **三层文本与双向偏移映射**：
   - `OriginalText`：原始 PDF 页字符/包围盒或 OCR 行候选；
   - `ReadingText`：经双栏聚类与 Y-X 投影恢复阅读顺序的文本；
   - `NormalizedText`：合并跨行连字符、规整多余空白后的文本，保留 `Normalized UTF-16 Range ↔ Reading UTF-16 Range ↔ [PageBounds]` 精确片段表，确保长按/点选规范化单词能精确高亮回原 PDF 页（包括跨行拆分的两段矩形框）。
3. **双语义高亮分离**：基于文本偏移的高亮属于 `Reading`（`PrototypeAnchor` / `ContentAnchor`），手写自由荧光笔迹属于 `Writing`（`Stroke`）。

## 风险与验证
- 复杂学术 PDF 的页眉/页脚/双栏混淆风险：通过多栏样本与人工标注选区语料（`Fixtures/`）在 XCTest 中进行准确率校验（干净 PDF 单词选择准确率目标 `≥ 98%`）。
