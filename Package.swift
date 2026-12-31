// swift-tools-version: 6.0
import PackageDescription

/// 跃文跨端共享核心 Swift Package（`YuewenCore`）：
/// - 零第三方依赖、零 UIKit 绑定，同时支持 iPadOS 主应用、iPhone 碎片复习伴侣端与 macOS 工具链；
/// - 完整封装 `Shared/` 契约、`Features/Memory/` 五层记忆引擎（FSRS-6 21 参数、端侧正则化 Adam 拟合、
///   365 天帕累托仿真、ARTS 响应时延二键评级、确定性隐式双账本、开放导出）与统一离线 SQLite/LZFSE 词库引擎。
let package = Package(
    name: "YuewenCore",
    platforms: [
        .iOS(.v18),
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
                "Features/Reading/BuiltInDictionaryCatalog.swift",
                "Features/Reading/ContextTranslationEngine.swift",
                "Features/Reading/DocumentTextExtractor.swift",
                "Features/Reading/EPUBDocumentService.swift",
                "Features/Reading/EPUBToPDFRenderer.swift",
                "Features/Reading/HoverLookupEngine.swift",
                "Features/Reading/L2ContextualDisambiguator.swift",
                "Features/Reading/PDFContentStreamExtractor.swift",
                "Features/Reading/RangeSelectionEngine.swift",
                "Features/Reading/TextNormalizer.swift",
                "Features/Reading/TranslationSheetBridge.swift",
                "Features/Reading/ViewportContextTranslator.swift",
                "Features/Reading/VisionOCRService.swift",
                "Features/Writing",
                "Fixtures",
                "Infrastructure",
                "Shared/DiagnosticsModels.swift",
                "Shared/PrototypeAnchor.swift",
                "Tests",
                "UITests",
                "scripts",
                "project.yml"
            ],
            sources: [
                "Shared/CoordinateSpace.swift",
                "Shared/DictionaryStructuredContracts.swift",
                "Shared/KnowledgeAndMemoryContracts.swift",
                "Shared/P0Contracts.swift",
                "Shared/TextRangeMapping.swift",
                "Features/Knowledge/KnowledgeManager.swift",
                "Features/Memory/FSRSScheduler.swift",
                "Features/Memory/FSRS6Optimizer.swift",
                "Features/Memory/SSPMMCController.swift",
                "Features/Memory/WorkingMemoryLoadController.swift",
                "Features/Memory/ParetoRetentionSimulator.swift",
                "Features/Memory/ARTSRatingMapper.swift",
                "Features/Memory/MemoryManager.swift",
                "Features/Memory/MemoryOpenExporter.swift",
                "Features/Reading/DictionaryDatabaseService.swift"
            ],
            linkerSettings: [
                .linkedLibrary("sqlite3")
            ]
        )
    ]
)
