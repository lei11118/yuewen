# ADR-001：公共契约层命名（Shared）与第一阶段最小架构边界

- **状态**：已采纳（Phase 1 / 阶段 a）
- **日期**：2026-12-05
- **影响范围**：`Shared/`、`Features/Reading/`、`Features/Writing/`、`App/`、`Tests/`

## 决策内容
1. 将总计划第 5.2 节逻辑层级名称与第 21 章目录命名统一为 **`Shared`**，不再建立名为 `Foundation` 的 Swift 模块或 Target，避免遮蔽 Apple 标准库 `import Foundation`。
2. 阶段 a（第一阶段）仅建立原型验证所需最小契约：`CoordinateSpace`、`TextRangeMapping`、`PrototypeAnchor`、`TranslationMode`，不提前建立 V0.1/V0.2 的通用 `ContentObject`、完整 GRDB Schema、Knowledge 节点或 Memory 调度结构。
3. 工程构建采用 **XcodeGen（`project.yml`）** 声明式生成 `.xcodeproj`，确保 Windows 开发机与 GitHub Actions `macos-26` 构建节点之间完全可复现。

## 替代方案与取舍
- 手工维护 `.xcodeproj/project.pbxproj`：在无本地 Xcode 的 Windows 环境中极易因 UUID 与文件引用错位导致构建失败，故放弃。
- 纯 Swift Package Manager 可执行包：无法直接产出完整 iPadOS `.ipa` 与 Metal Shader Bundle，故仅将跨平台纯逻辑测验放入标准 XCTest Target（由 `project.yml` 统一管理）。

## 验收方法
- GitHub Actions `macos-26` 执行 `xcodegen generate` 与 `xcodebuild test` 全绿；无循环依赖；代码中不出现空壳接口或占位模块。
