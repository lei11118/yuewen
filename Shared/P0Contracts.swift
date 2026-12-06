import CoreGraphics
import Foundation

/// 第 6.2 节最小公共身份与资料契约（不引入万能 ContentObject）。
public struct LibraryAssetRecord: Identifiable, Hashable, Codable, Sendable {
    public let assetID: String
    public var displayName: String
    public var folderName: String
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

    public init(
        assetID: String,
        displayName: String,
        folderName: String = "默认资料夹",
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
    public static let currentBackupFormatVersion = 2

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
    public let migratedFromSchemaVersion: Int
    public let migratedToSchemaVersion: Int
    public let requiresCredentialReentry: Bool

    public init(
        restoredAssetCount: Int,
        restoredStrokeCount: Int,
        restoredHighlightCount: Int,
        restoredDictionaryCount: Int,
        migratedFromSchemaVersion: Int,
        migratedToSchemaVersion: Int,
        requiresCredentialReentry: Bool = true
    ) {
        self.restoredAssetCount = restoredAssetCount
        self.restoredStrokeCount = restoredStrokeCount
        self.restoredHighlightCount = restoredHighlightCount
        self.restoredDictionaryCount = restoredDictionaryCount
        self.migratedFromSchemaVersion = migratedFromSchemaVersion
        self.migratedToSchemaVersion = migratedToSchemaVersion
        self.requiresCredentialReentry = requiresCredentialReentry
    }
}
