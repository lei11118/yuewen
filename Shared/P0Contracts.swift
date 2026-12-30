import CoreGraphics
import Foundation

public enum DocumentMediaFormat: String, CaseIterable, Codable, Sendable {
    case pdf = "pdf"
    case epub = "epub"

    public var badgeText: String {
        rawValue.uppercased()
    }
}

/// 第 6.2 节最小公共身份与资料契约（不引入万能 ContentObject）。
public struct LibraryAssetRecord: Identifiable, Hashable, Codable, Sendable {
    public let assetID: String
    public var displayName: String
    public var folderName: String
    public var mediaFormat: DocumentMediaFormat
    public let localFileName: String
    public let pageCount: Int
    public let fileSizeBytes: Int64
    public let sha256: String
    public let importedAt: Date
    public var lastOpenedAt: Date
    public var lastReadPage: Int
    public var lastZoomScale: Double
    public var bookmarks: [Int]

    public var id: String { assetID }

    enum CodingKeys: String, CodingKey {
        case assetID, displayName, folderName, mediaFormat, localFileName, pageCount
        case fileSizeBytes, sha256, importedAt, lastOpenedAt, lastReadPage, lastZoomScale, bookmarks
    }

    public init(
        assetID: String,
        displayName: String,
        folderName: String = "默认资料夹",
        mediaFormat: DocumentMediaFormat = .pdf,
        localFileName: String,
        pageCount: Int,
        fileSizeBytes: Int64,
        sha256: String,
        importedAt: Date = Date(),
        lastOpenedAt: Date = Date(),
        lastReadPage: Int = 0,
        lastZoomScale: Double = 0,
        bookmarks: [Int] = []
    ) {
        self.assetID = assetID
        self.displayName = displayName
        self.folderName = folderName
        self.mediaFormat = mediaFormat
        self.localFileName = localFileName
        self.pageCount = pageCount
        self.fileSizeBytes = fileSizeBytes
        self.sha256 = sha256
        self.importedAt = importedAt
        self.lastOpenedAt = lastOpenedAt
        self.lastReadPage = lastReadPage
        self.lastZoomScale = lastZoomScale
        self.bookmarks = bookmarks
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        assetID = try c.decode(String.self, forKey: .assetID)
        displayName = try c.decode(String.self, forKey: .displayName)
        folderName = try c.decodeIfPresent(String.self, forKey: .folderName) ?? "默认资料夹"
        mediaFormat = try c.decodeIfPresent(DocumentMediaFormat.self, forKey: .mediaFormat) ?? .pdf
        localFileName = try c.decode(String.self, forKey: .localFileName)
        pageCount = try c.decode(Int.self, forKey: .pageCount)
        fileSizeBytes = try c.decode(Int64.self, forKey: .fileSizeBytes)
        sha256 = try c.decode(String.self, forKey: .sha256)
        importedAt = try c.decode(Date.self, forKey: .importedAt)
        lastOpenedAt = try c.decode(Date.self, forKey: .lastOpenedAt)
        lastReadPage = try c.decodeIfPresent(Int.self, forKey: .lastReadPage) ?? 0
        lastZoomScale = try c.decodeIfPresent(Double.self, forKey: .lastZoomScale) ?? 0
        bookmarks = try c.decodeIfPresent([Int].self, forKey: .bookmarks) ?? []
    }
}

/// 第 10.3 节：用户对当前页 OCR 结果的手工纠正（仅作用于当前文档该页，不建立跨文档规则库）。
public struct OCRPageCorrection: Hashable, Codable, Sendable {
    public let documentFingerprint: String
    public let pageIndex: Int
    public let correctedText: String
    public let updatedAt: Date

    public init(
        documentFingerprint: String,
        pageIndex: Int,
        correctedText: String,
        updatedAt: Date = Date()
    ) {
        self.documentFingerprint = documentFingerprint
        self.pageIndex = pageIndex
        self.correctedText = correctedText
        self.updatedAt = updatedAt
    }
}

public struct BackupAssetChecksum: Hashable, Codable, Sendable {
    public let assetID: String
    public let archiveEntryName: String
    public let sha256: String
    public let fileSizeBytes: Int64

    public init(assetID: String, archiveEntryName: String, sha256: String, fileSizeBytes: Int64) {
        self.assetID = assetID
        self.archiveEntryName = archiveEntryName
        self.sha256 = sha256
        self.fileSizeBytes = fileSizeBytes
    }
}

/// 第 15.5 / 7.5 节：可校验、含版本号且剥离敏感凭据的完整备份清单。
public struct BackupManifest: Hashable, Codable, Sendable {
    public static let currentBackupFormatVersion = 3

    public let backupFormatVersion: Int
    public let databaseSchemaVersion: Int
    public let strokeFormatVersion: Int
    public let createdAt: Date
    public let databasePayloadSHA256: String
    public let assets: [BackupAssetChecksum]
    public let containsCredentials: Bool

    public init(
        backupFormatVersion: Int = BackupManifest.currentBackupFormatVersion,
        databaseSchemaVersion: Int,
        strokeFormatVersion: Int,
        createdAt: Date = Date(),
        databasePayloadSHA256: String,
        assets: [BackupAssetChecksum],
        containsCredentials: Bool = false
    ) {
        self.backupFormatVersion = backupFormatVersion
        self.databaseSchemaVersion = databaseSchemaVersion
        self.strokeFormatVersion = strokeFormatVersion
        self.createdAt = createdAt
        self.databasePayloadSHA256 = databasePayloadSHA256
        self.assets = assets
        self.containsCredentials = containsCredentials
    }
}

public struct BackupRestoreReport: Hashable, Sendable {
    public let restoredAssetCount: Int
    public let restoredStrokeCount: Int
    public let restoredHighlightCount: Int
    public let restoredDictionaryCount: Int
    public let restoredKnowledgeNodeCount: Int
    public let restoredMemoryCardCount: Int
    public let migratedFromSchemaVersion: Int
    public let migratedToSchemaVersion: Int
    public let requiresCredentialReentry: Bool

    public init(
        restoredAssetCount: Int,
        restoredStrokeCount: Int,
        restoredHighlightCount: Int,
        restoredDictionaryCount: Int,
        restoredKnowledgeNodeCount: Int = 0,
        restoredMemoryCardCount: Int = 0,
        migratedFromSchemaVersion: Int,
        migratedToSchemaVersion: Int,
        requiresCredentialReentry: Bool = true
    ) {
        self.restoredAssetCount = restoredAssetCount
        self.restoredStrokeCount = restoredStrokeCount
        self.restoredHighlightCount = restoredHighlightCount
        self.restoredDictionaryCount = restoredDictionaryCount
        self.restoredKnowledgeNodeCount = restoredKnowledgeNodeCount
        self.restoredMemoryCardCount = restoredMemoryCardCount
        self.migratedFromSchemaVersion = migratedFromSchemaVersion
        self.migratedToSchemaVersion = migratedToSchemaVersion
        self.requiresCredentialReentry = requiresCredentialReentry
    }
}

/// 白色磨砂纹理下的底层画布预设（兼容持久化的底图配置）。
public enum BackdropPreset: String, CaseIterable, Codable, Identifiable, Sendable {
    case pureFrostedWhite = "pureFrostedWhite"
    case rainMistSlate = "rainMistSlate"
    case warmParchmentFrost = "warmParchmentFrost"
    case deepNordicGlass = "deepNordicGlass"
    case customPhoto = "customPhoto"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .pureFrostedWhite: return "素白纸感"
        case .rainMistSlate: return "竹雾石青"
        case .warmParchmentFrost: return "杏宣微光"
        case .deepNordicGlass: return "深林松墨"
        case .customPhoto: return "自选映衬"
        }
    }
}

/// 跃文 V8.0 · 严选双色建筑级配色预设（深色优先，墨绿配微橙杏白为默认惊艳双色）。
public enum YuewenPalettePreset: String, CaseIterable, Codable, Identifiable, Sendable {
    case emeraldApricot = "emeraldApricot"
    case obsidianVermilion = "obsidianVermilion"
    case espressoAmber = "espressoAmber"
    case indigoCeladon = "indigoCeladon"
    case daylightEmerald = "daylightEmerald"

    public var id: String { rawValue }

    public var isDarkFirst: Bool {
        self != .daylightEmerald
    }

    public var title: String {
        switch self {
        case .emeraldApricot: return "墨绿 · 暖杏白"
        case .obsidianVermilion: return "玄青 · 银朱宣"
        case .espressoAmber: return "沉香 · 蜜蜡白"
        case .indigoCeladon: return "深靛 · 月见白"
        case .daylightEmerald: return "晴杏 · 松青墨"
        }
    }

    public var subtitle: String {
        switch self {
        case .emeraldApricot: return "深林松墨绿 × 微橙象牙白 · 默认双色典藏"
        case .obsidianVermilion: return "极夜玄青黑 × 温润朱宣白 · 锋锐金石气"
        case .espressoAmber: return "旧木胡桃褐 × 暖蜜蜡纸白 · 古籍藏书感"
        case .indigoCeladon: return "石青深矿靛 × 月光青白釉 · 冷峻书卷气"
        case .daylightEmerald: return "暖杏日光白 × 深翠松烟墨 · 明室对读"
        }
    }
}

/// 跃文 V8.0 · 深色雕版阴刻镂空植物/数理意象（统一镂空透光语言）。
public enum CarvedMotifKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case sunflower = "sunflower"
    case lily = "lily"
    case plumBlossom = "plumBlossom"
    case camellia = "camellia"
    case pineNeedles = "pineNeedles"
    case astrolabe = "astrolabe"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .sunflower: return "金葵"
        case .lily: return "山百合"
        case .plumBlossom: return "疏寒梅"
        case .camellia: return "折山茶"
        case .pineNeedles: return "岁寒松"
        case .astrolabe: return "黄道仪"
        }
    }

    public var subtitle: String {
        switch self {
        case .sunflower: return "斐波那契 137.5° 葵瓣镂空"
        case .lily: return "幽谷折棱百合 · 剑叶流光"
        case .plumBlossom: return "宋漆冷梅疏枝 · 棱角剪刻"
        case .camellia: return "建筑叠阶山茶 · 重冠几何"
        case .pineNeedles: return "劲直松针簇影 · 松鳞矩阵"
        case .astrolabe: return "黄道星盘刻环 · 黄金分度"
        }
    }
}

/// 外观背景设置作用域：将「首页硬壳」与「文档内部阅读桌境」彻底解耦独立保存。
public enum AppearanceCustomizationScope: String, CaseIterable, Identifiable, Sendable {
    case home = "home"
    case reader = "reader"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .home: return "首页硬壳封面"
        case .reader: return "文内研读背景"
        }
    }
}

/// 多领域离线词典库选择：支持通用大词典与数理工程/计算机/金融经济/医学/法学专业分库即时切换。
public enum DictionaryPackKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case general = "general"
    case academic = "academic"
    case stem = "stem"
    case computerScience = "cs"
    case finance = "finance"
    case medical = "medical"
    case law = "law"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .general: return "通用综合大词典"
        case .academic: return "学术留学词典"
        case .stem: return "数理工程词典"
        case .computerScience: return "计算机与 AI 词典"
        case .finance: return "金融经管词典"
        case .medical: return "医学生命科学词典"
        case .law: return "法学双语词典"
        }
    }

    public var shortBadge: String {
        switch self {
        case .general: return "通用词库"
        case .academic: return "学术词库"
        case .stem: return "数理工程"
        case .computerScience: return "计算机"
        case .finance: return "金融经管"
        case .medical: return "医学生物"
        case .law: return "法学词汇"
        }
    }

    public var subtitle: String {
        switch self {
        case .general: return "50万+ 开源统一英汉词条与 15万+ 高频短语"
        case .academic: return "雅思 · 托福 · GRE · 考研 · 四六级学术精选"
        case .stem: return "微积分 · 物理 · 化学 · 电子与工程术语优先"
        case .computerScience: return "算法 · 系统架构 · 人工智能术语前置"
        case .finance: return "金融市场 · 银行储备 · 财务股权释义优先"
        case .medical: return "临床医学 · 解剖 · 生化与药学词汇优先"
        case .law: return "双语民商刑法典与国际条约术语优先"
        }
    }
}

/// 个人生词本与记忆卡片共享词条契约（独立归属 Shared/，支持 `YuewenCore` 跨端复用）。
public struct SavedDictionaryEntry: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    public var wordOrPhrase: String
    public var translation: String
    public var contextSentence: String
    public let sourceLanguage: String
    public let targetLanguage: String
    public let documentFingerprint: String
    public let pageIndex: Int
    public var note: String?
    public let savedAt: Date

    public init(
        id: UUID = UUID(),
        wordOrPhrase: String,
        translation: String,
        contextSentence: String,
        sourceLanguage: String,
        targetLanguage: String,
        documentFingerprint: String,
        pageIndex: Int,
        note: String? = nil,
        savedAt: Date = Date()
    ) {
        self.id = id
        self.wordOrPhrase = wordOrPhrase
        self.translation = translation
        self.contextSentence = contextSentence
        self.sourceLanguage = sourceLanguage
        self.targetLanguage = targetLanguage
        self.documentFingerprint = documentFingerprint
        self.pageIndex = pageIndex
        self.note = note
        self.savedAt = savedAt
    }

    private enum CodingKeys: String, CodingKey {
        case id, wordOrPhrase, translation, contextSentence, sourceLanguage, targetLanguage, documentFingerprint, pageIndex, note, savedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        self.wordOrPhrase = try c.decode(String.self, forKey: .wordOrPhrase)
        self.translation = try c.decode(String.self, forKey: .translation)
        self.contextSentence = try c.decodeIfPresent(String.self, forKey: .contextSentence) ?? ""
        self.sourceLanguage = try c.decodeIfPresent(String.self, forKey: .sourceLanguage) ?? "en"
        self.targetLanguage = try c.decodeIfPresent(String.self, forKey: .targetLanguage) ?? "zh-Hans"
        self.documentFingerprint = try c.decodeIfPresent(String.self, forKey: .documentFingerprint) ?? ""
        self.pageIndex = try c.decodeIfPresent(Int.self, forKey: .pageIndex) ?? 0
        self.note = try c.decodeIfPresent(String.self, forKey: .note)
        self.savedAt = try c.decodeIfPresent(Date.self, forKey: .savedAt) ?? Date()
    }
}
