// swift-tools-version: 6.0
import PackageDescription

/// 跃文跨端共享核心 Swift Package（`YuewenCore`）：
/// - 零第三方依赖、零 UIKit 绑定，同时支持 iPadOS 主应用、iPhone 碎片复习伴侣端与 macOS 工具链；
/// - 封装 FSRS-6（21 参数）调度引擎、端侧正则化 Adam 拟合器、365 天帕累托耗时仿真控制器、
///   ARTS 响应时延二键评级映射、统一词典与记忆数据契约，以及 CSV/Anki TSV/JSON 开放导出器。
let package = Package(
    name: "YuewenCore",
    platforms: [
        .iOS(.v26),
        .macOS(.v15)
    ],
    products: [
        .library(
            name: "YuewenCore",
            targets: ["YuewenCore"]
        )
    ],
    targets: [
        .target(
            name: "YuewenCore",
            path: ".",
            exclude: [
                ".github",
                "App",
                "Docs",
                "Features/Knowledge",
                "Features/Memory/MemoryManager.swift",
                "Features/Reading",
                "Features/Writing",
                "Fixtures",
                "Infrastructure",
                "Shared/CoordinateSpace.swift",
                "Shared/DiagnosticsModels.swift",
                "Shared/P0Contracts.swift",
                "Shared/PrototypeAnchor.swift",
                "Shared/TextRangeMapping.swift",
                "Tests",
                "UITests",
                "scripts",
                "project.yml"
            ],
            sources: [
                "Shared/DictionaryStructuredContracts.swift",
                "Shared/KnowledgeAndMemoryContracts.swift",
                "Features/Memory/FSRSScheduler.swift",
                "Features/Memory/FSRS6Optimizer.swift",
                "Features/Memory/ParetoRetentionSimulator.swift",
                "Features/Memory/ARTSRatingMapper.swift",
                "Features/Memory/MemoryOpenExporter.swift"
            ]
        )
    ]
)
