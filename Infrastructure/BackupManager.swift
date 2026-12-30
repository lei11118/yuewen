import Compression
import CryptoKit
import Foundation

public enum BackupError: LocalizedError, Sendable {
    case invalidArchiveFormat(String)
    case missingRequiredEntry(String)
    case checksumMismatch(entry: String)
    case unsupportedBackupVersion(Int)
    case securityViolationContainsCredentials
    case commitFailedRolledBack(String)

    public var errorDescription: String? {
        switch self {
        case .invalidArchiveFormat(let msg):
            return "备份文件格式无效：\(msg)"
        case .missingRequiredEntry(let name):
            return "备份包缺少必要文件「\(name)」。"
        case .checksumMismatch(let entry):
            return "备份完整性校验失败（「\(entry)」SHA-256 或 CRC 校验不匹配），已中止恢复以保护现有数据。"
        case .unsupportedBackupVersion(let ver):
            return "不支持的备份格式版本（v\(ver)）。"
        case .securityViolationContainsCredentials:
            return "备份安全检查拒绝：发现未剥离的凭据字段。"
        case .commitFailedRolledBack(let reason):
            return "恢复提交失败，已安全回滚原有数据：\(reason)"
        }
    }
}

/// 完整备份与原子恢复服务（第 7.5 / 7.6 / 15.5 / 19 / 24.7 节）：
/// - 导出标准无外部依赖 ZIP `.yuewenbackup.zip`，内置每项资产 SHA-256 校验与版本号，且严格不写入 API Key；
/// - 恢复前先逐项校验 SHA-256 与格式版本，再生成恢复前本地安全快照并执行原子替换与失败回滚。
public enum BackupManager {

    public static func createBackupArchive(
        database: UserDatabaseStore,
        assetsDirectory: URL? = nil,
        preferences: StoredBackupPreferences,
        destinationURL: URL? = nil
    ) async throws -> (archiveURL: URL, manifest: BackupManifest) {
        let resolvedAssetsDir = assetsDirectory ?? LocalPDFImporter.defaultImportDirectory()
        let snapshot = await database.exportSnapshot(preferences: preferences)

        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        let dbData = try enc.encode(snapshot)
        let dbSHA = sha256Hex(dbData)

        var assetSources: [PureZIPArchive.StreamingSource] = []
        var checksums: [BackupAssetChecksum] = []

        for asset in snapshot.assets {
            guard let safeName = try? validatedSafeAssetFileName(asset.localFileName),
                  let fileURL = try? resolvedContainedURL(baseDirectory: resolvedAssetsDir, fileName: safeName),
                  FileManager.default.fileExists(atPath: fileURL.path),
                  let measured = try? measureFileStreaming(at: fileURL) else {
                continue
            }
            let entryName = "assets/\(safeName)"
            checksums.append(
                BackupAssetChecksum(
                    assetID: asset.assetID,
                    archiveEntryName: entryName,
                    sha256: measured.sha256Hex,
                    fileSizeBytes: Int64(measured.fileSize)
                )
            )
            assetSources.append(
                .file(name: entryName, url: fileURL, fileSize: measured.fileSize, crc32: measured.crc32)
            )
        }

        let manifest = BackupManifest(
            backupFormatVersion: BackupManifest.currentBackupFormatVersion,
            databaseSchemaVersion: snapshot.schemaVersion,
            strokeFormatVersion: snapshot.strokeFormatVersion,
            createdAt: Date(),
            databasePayloadSHA256: dbSHA,
            assets: checksums,
            containsCredentials: false
        )
        let manifestData = try enc.encode(manifest)

        var streamingSources: [PureZIPArchive.StreamingSource] = [
            .data(name: "manifest.json", data: manifestData),
            .data(name: "database.json", data: dbData)
        ]
        streamingSources.append(contentsOf: assetSources)

        let targetURL = destinationURL ?? FileManager.default.temporaryDirectory
            .appendingPathComponent("YuewenBackup_\(Int(Date().timeIntervalSince1970)).yuewenbackup.zip")

        let stageTemp = FileManager.default.temporaryDirectory
            .appendingPathComponent("tmp_backup_\(UUID().uuidString).zip")
        defer { try? FileManager.default.removeItem(at: stageTemp) }
        try PureZIPArchive.encodeStreaming(sources: streamingSources, to: stageTemp)

        if FileManager.default.fileExists(atPath: targetURL.path) {
            try FileManager.default.removeItem(at: targetURL)
        }
        try FileManager.default.copyItem(at: stageTemp, to: targetURL)
        return (targetURL, manifest)
    }

    @MainActor
    public static func restoreBackupArchive(
        from archiveURL: URL,
        into database: UserDatabaseStore,
        assetsDirectory: URL? = nil,
        preRestoreBackupDirectory: URL? = nil,
        applyPreferences: @MainActor @Sendable (StoredBackupPreferences) -> Void
    ) async throws -> BackupRestoreReport {
        let accessed = archiveURL.startAccessingSecurityScopedResource()
        defer {
            if accessed { archiveURL.stopAccessingSecurityScopedResource() }
        }

        let archiveData: Data
        do {
            archiveData = try Data(contentsOf: archiveURL)
        } catch {
            throw BackupError.invalidArchiveFormat(error.localizedDescription)
        }

        let entries = try PureZIPArchive.decode(archiveData)

        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601

        guard let manifestData = entries["manifest.json"] else {
            throw BackupError.missingRequiredEntry("manifest.json")
        }
        let manifest: BackupManifest
        do {
            manifest = try dec.decode(BackupManifest.self, from: manifestData)
        } catch {
            throw BackupError.invalidArchiveFormat("manifest.json 解析失败：\(error.localizedDescription)")
        }

        guard manifest.backupFormatVersion >= 1 && manifest.backupFormatVersion <= BackupManifest.currentBackupFormatVersion else {
            throw BackupError.unsupportedBackupVersion(manifest.backupFormatVersion)
        }
        guard !manifest.containsCredentials else {
            throw BackupError.securityViolationContainsCredentials
        }

        guard let dbData = entries["database.json"] else {
            throw BackupError.missingRequiredEntry("database.json")
        }
        guard sha256Hex(dbData) == manifest.databasePayloadSHA256 else {
            throw BackupError.checksumMismatch(entry: "database.json")
        }

        let payload: DatabaseBackupPayload
        do {
            payload = try dec.decode(DatabaseBackupPayload.self, from: dbData)
        } catch {
            throw BackupError.invalidArchiveFormat("database.json 解析失败：\(error.localizedDescription)")
        }

        // 在触碰任何磁盘文件或 SQLite 表之前，全量校验 database.json 中的资产文件名，杜绝 Zip Slip 注入
        for asset in payload.assets {
            _ = try validatedSafeAssetFileName(asset.localFileName)
        }

        // 在动任何现存数据前，逐项校验每个 PDF 二进制资产完整性
        for check in manifest.assets {
            guard let pdfData = entries[check.archiveEntryName] else {
                throw BackupError.missingRequiredEntry(check.archiveEntryName)
            }
            guard Int64(pdfData.count) == check.fileSizeBytes,
                  sha256Hex(pdfData) == check.sha256 else {
                throw BackupError.checksumMismatch(entry: check.archiveEntryName)
            }
        }

        let targetAssetsDir = assetsDirectory ?? LocalPDFImporter.defaultImportDirectory()
        try FileManager.default.createDirectory(at: targetAssetsDir, withIntermediateDirectories: true)

        // 生成恢复前当前状态保护快照，以便异常时回滚
        let liveSnapshot = await database.exportSnapshot(preferences: AppPreferencesStore.loadPreferences())
        if let preDir = preRestoreBackupDirectory {
            try? FileManager.default.createDirectory(at: preDir, withIntermediateDirectories: true)
            let preSnapURL = preDir.appendingPathComponent("pre_restore_\(Int(Date().timeIntervalSince1970)).yuewenbackup.zip")
            _ = try? await createBackupArchive(
                database: database,
                assetsDirectory: targetAssetsDir,
                preferences: liveSnapshot.preferences,
                destinationURL: preSnapURL
            )
        }

        // 先暂存即将替换的资产文件并执行可回滚拷贝
        let stagingAssets = FileManager.default.temporaryDirectory.appendingPathComponent("restore_assets_\(UUID().uuidString)", isDirectory: true)
        let rollbackDir = FileManager.default.temporaryDirectory.appendingPathComponent("rollback_assets_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: stagingAssets, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: stagingAssets)
            try? FileManager.default.removeItem(at: rollbackDir)
        }

        for check in manifest.assets {
            guard let data = entries[check.archiveEntryName],
                  let asset = payload.assets.first(where: { $0.assetID == check.assetID }) else { continue }
            let stagedURL = try resolvedContainedURL(baseDirectory: stagingAssets, fileName: asset.localFileName)
            try data.write(to: stagedURL, options: .atomic)
        }

        do {
            try FileManager.default.createDirectory(at: rollbackDir, withIntermediateDirectories: true)
            let existingFiles = (try? FileManager.default.contentsOfDirectory(at: targetAssetsDir, includingPropertiesForKeys: nil)) ?? []
            for oldURL in existingFiles {
                try FileManager.default.moveItem(at: oldURL, to: rollbackDir.appendingPathComponent(oldURL.lastPathComponent))
            }

            let newFiles = (try? FileManager.default.contentsOfDirectory(at: stagingAssets, includingPropertiesForKeys: nil)) ?? []
            for newURL in newFiles {
                try FileManager.default.moveItem(at: newURL, to: targetAssetsDir.appendingPathComponent(newURL.lastPathComponent))
            }

            guard await database.replaceAllFromBackup(payload) else {
                throw BackupError.commitFailedRolledBack("SQLite 事务提交失败")
            }
        } catch {
            // 回滚 PDF 资产并恢复 SQLite 快照
            let currentTargetFiles = (try? FileManager.default.contentsOfDirectory(at: targetAssetsDir, includingPropertiesForKeys: nil)) ?? []
            for cur in currentTargetFiles {
                try? FileManager.default.removeItem(at: cur)
            }
            let backupFiles = (try? FileManager.default.contentsOfDirectory(at: rollbackDir, includingPropertiesForKeys: nil)) ?? []
            for prev in backupFiles {
                try? FileManager.default.moveItem(at: prev, to: targetAssetsDir.appendingPathComponent(prev.lastPathComponent))
            }
            _ = await database.replaceAllFromBackup(liveSnapshot)
            throw BackupError.commitFailedRolledBack(error.localizedDescription)
        }

        await MainActor.run {
            applyPreferences(payload.preferences)
        }

        return BackupRestoreReport(
            restoredAssetCount: payload.assets.count,
            restoredStrokeCount: payload.strokes.count,
            restoredHighlightCount: payload.highlights.count,
            restoredDictionaryCount: payload.dictionaryEntries.count,
            restoredKnowledgeNodeCount: payload.knowledgeNodes.count,
            restoredMemoryCardCount: payload.memoryCards.count,
            migratedFromSchemaVersion: payload.schemaVersion,
            migratedToSchemaVersion: UserDatabaseStore.currentSchemaVersion,
            requiresCredentialReentry: true
        )
    }

    public static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func validatedSafeAssetFileName(_ rawName: String) throws -> String {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              trimmed != ".",
              trimmed != "..",
              !trimmed.contains("/"),
              !trimmed.contains("\\"),
              !trimmed.contains("\0"),
              (trimmed as NSString).lastPathComponent == trimmed else {
            throw BackupError.invalidArchiveFormat("资产文件名包含非法路径片段：\(rawName)")
        }
        return trimmed
    }

    private static func resolvedContainedURL(baseDirectory: URL, fileName: String) throws -> URL {
        let safeName = try validatedSafeAssetFileName(fileName)
        let standardizedBase = baseDirectory.standardizedFileURL.path
        let basePrefix = standardizedBase.hasSuffix("/") ? standardizedBase : standardizedBase + "/"
        let candidate = baseDirectory.appendingPathComponent(safeName).standardizedFileURL
        guard candidate.path.hasPrefix(basePrefix) else {
            throw BackupError.invalidArchiveFormat("检测到越界资产路径：\(fileName)")
        }
        return candidate
    }

    private static func measureFileStreaming(at url: URL) throws -> (fileSize: UInt32, crc32: UInt32, sha256Hex: String) {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }

        var sha = SHA256()
        var crcState: UInt32 = 0xFFFFFFFF
        var totalBytes: UInt64 = 0
        let chunkSize = 256 * 1024

        while true {
            guard let chunk = try handle.read(upToCount: chunkSize), !chunk.isEmpty else {
                break
            }
            totalBytes += UInt64(chunk.count)
            guard totalBytes <= UInt64(UInt32.max) else {
                throw BackupError.invalidArchiveFormat("单个资产超过 4GB ZIP 限制：\(url.lastPathComponent)")
            }
            sha.update(data: chunk)
            crcState = PureZIPArchive.updateCRC32(crcState, chunk: chunk)
        }

        let digest = sha.finalize()
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return (UInt32(totalBytes), crcState ^ 0xFFFFFFFF, hex)
    }
}

/// ZIP 中央目录条目元数据（支持按需目录扫描与单条目偏移流式解压）。
public struct ZIPCentralDirectoryEntry: Hashable, Codable, Sendable {
    public let path: String
    public let compressionMethod: UInt16
    public let generalPurposeBitFlag: UInt16
    public let crc32: UInt32
    public let compressedSize: Int
    public let uncompressedSize: Int
    public let localHeaderOffset: Int

    public init(
        path: String,
        compressionMethod: UInt16,
        generalPurposeBitFlag: UInt16,
        crc32: UInt32,
        compressedSize: Int,
        uncompressedSize: Int,
        localHeaderOffset: Int
    ) {
        self.path = path
        self.compressionMethod = compressionMethod
        self.generalPurposeBitFlag = generalPurposeBitFlag
        self.crc32 = crc32
        self.compressedSize = compressedSize
        self.uncompressedSize = uncompressedSize
        self.localHeaderOffset = localHeaderOffset
    }

    public var isDirectory: Bool {
        path.hasSuffix("/")
    }
}

/// 纯 Swift 无外部依赖的标准 ZIP（Store + DEFLATE 解压 + IEEE 802.3 CRC-32 + UTF-8）编解码器，
/// 统一服务完整安全备份归档与商业级 EPUB 文档容器解析。
public enum PureZIPArchive {
    private static let crcTable: [UInt32] = (0..<256).map { i in
        var c = UInt32(i)
        for _ in 0..<8 {
            c = (c & 1) != 0 ? (0xEDB88320 ^ (c >> 1)) : (c >> 1)
        }
        return c
    }

    public static let maxTotalDecodedBytes: Int = 512 * 1024 * 1024

    public enum StreamingSource: Sendable {
        case data(name: String, data: Data)
        case file(name: String, url: URL, fileSize: UInt32, crc32: UInt32)
    }

    public static func updateCRC32(_ crc: UInt32, chunk: Data) -> UInt32 {
        var state = crc
        for byte in chunk {
            state = crcTable[Int((state ^ UInt32(byte)) & 0xFF)] ^ (state >> 8)
        }
        return state
    }

    public static func crc32(_ data: Data) -> UInt32 {
        updateCRC32(0xFFFFFFFF, chunk: data) ^ 0xFFFFFFFF
    }

    /// 流式写入 ZIP 归档（STORE 模式），按 256KB 分块搬运大文件，避免大库备份触发 iOS Jetsam OOM。
    public static func encodeStreaming(sources: [StreamingSource], to destinationURL: URL) throws {
        guard sources.count <= Int(UInt16.max) else {
            throw BackupError.invalidArchiveFormat("备份条目数量超过 ZIP 上限（\(UInt16.max)）")
        }

        let fm = FileManager.default
        if fm.fileExists(atPath: destinationURL.path) {
            try fm.removeItem(at: destinationURL)
        }
        guard fm.createFile(atPath: destinationURL.path, contents: nil) else {
            throw BackupError.invalidArchiveFormat("无法创建临时备份文件：\(destinationURL.lastPathComponent)")
        }

        let outHandle = try FileHandle(forWritingTo: destinationURL)
        defer { try? outHandle.close() }

        var centralDir = Data()
        var currentOffset: UInt64 = 0
        let chunkSize = 256 * 1024

        for source in sources {
            guard currentOffset <= UInt64(UInt32.max) else {
                throw BackupError.invalidArchiveFormat("备份归档总大小超过 4GB ZIP 限制")
            }
            let localOffset = UInt32(currentOffset)
            let name: String
            let crc: UInt32
            let size: UInt32

            switch source {
            case let .data(entryName, payload):
                name = entryName
                crc = crc32(payload)
                guard payload.count <= Int(UInt32.max) else {
                    throw BackupError.invalidArchiveFormat("单个条目超过 4GB ZIP 限制：\(entryName)")
                }
                size = UInt32(payload.count)
            case let .file(entryName, _, fileSize, fileCRC):
                name = entryName
                crc = fileCRC
                size = fileSize
            }

            let nameData = Data(name.utf8)
            guard nameData.count <= Int(UInt16.max) else {
                throw BackupError.invalidArchiveFormat("归档条目名过长：\(name)")
            }
            let nameLen = UInt16(nameData.count)

            var localHeader = Data()
            localHeader.reserveCapacity(30 + nameData.count)
            appendUInt32(0x04034B50, to: &localHeader)
            appendUInt16(20, to: &localHeader)
            appendUInt16(0x0800, to: &localHeader)
            appendUInt16(0, to: &localHeader)
            appendUInt16(0, to: &localHeader)
            appendUInt16(0, to: &localHeader)
            appendUInt32(crc, to: &localHeader)
            appendUInt32(size, to: &localHeader)
            appendUInt32(size, to: &localHeader)
            appendUInt16(nameLen, to: &localHeader)
            appendUInt16(0, to: &localHeader)
            localHeader.append(nameData)

            try outHandle.write(contentsOf: localHeader)
            currentOffset += UInt64(localHeader.count)

            switch source {
            case let .data(_, payload):
                if !payload.isEmpty {
                    try outHandle.write(contentsOf: payload)
                    currentOffset += UInt64(payload.count)
                }
            case let .file(entryName, url, expectedSize, _):
                let inHandle = try FileHandle(forReadingFrom: url)
                defer { try? inHandle.close() }
                var copied: UInt64 = 0
                while true {
                    guard let chunk = try inHandle.read(upToCount: chunkSize), !chunk.isEmpty else {
                        break
                    }
                    try outHandle.write(contentsOf: chunk)
                    copied += UInt64(chunk.count)
                }
                guard copied == UInt64(expectedSize) else {
                    throw BackupError.invalidArchiveFormat("流式写入资产长度变化：\(entryName)")
                }
                currentOffset += copied
            }

            appendUInt32(0x02014B50, to: &centralDir)
            appendUInt16(20, to: &centralDir)
            appendUInt16(20, to: &centralDir)
            appendUInt16(0x0800, to: &centralDir)
            appendUInt16(0, to: &centralDir)
            appendUInt16(0, to: &centralDir)
            appendUInt16(0, to: &centralDir)
            appendUInt32(crc, to: &centralDir)
            appendUInt32(size, to: &centralDir)
            appendUInt32(size, to: &centralDir)
            appendUInt16(nameLen, to: &centralDir)
            appendUInt16(0, to: &centralDir)
            appendUInt16(0, to: &centralDir)
            appendUInt16(0, to: &centralDir)
            appendUInt16(0, to: &centralDir)
            appendUInt32(0, to: &centralDir)
            appendUInt32(localOffset, to: &centralDir)
            centralDir.append(nameData)
        }

        guard currentOffset <= UInt64(UInt32.max) else {
            throw BackupError.invalidArchiveFormat("备份归档总大小超过 4GB ZIP 限制")
        }
        let cdOffset = UInt32(currentOffset)
        let cdSize = UInt32(centralDir.count)
        if !centralDir.isEmpty {
            try outHandle.write(contentsOf: centralDir)
        }

        var eocd = Data()
        eocd.reserveCapacity(22)
        appendUInt32(0x06054B50, to: &eocd)
        appendUInt16(0, to: &eocd)
        appendUInt16(0, to: &eocd)
        appendUInt16(UInt16(sources.count), to: &eocd)
        appendUInt16(UInt16(sources.count), to: &eocd)
        appendUInt32(cdSize, to: &eocd)
        appendUInt32(cdOffset, to: &eocd)
        appendUInt16(0, to: &eocd)
        try outHandle.write(contentsOf: eocd)
        try outHandle.synchronize()
    }

    public static func encode(entries: [(name: String, data: Data)]) -> Data {
        var archive = Data()
        var centralDir = Data()

        for (name, payload) in entries {
            let nameData = Data(name.utf8)
            let crc = crc32(payload)
            let size = UInt32(payload.count)
            let localOffset = UInt32(archive.count)
            let nameLen = UInt16(nameData.count)

            // Local File Header (30 bytes)
            appendUInt32(0x04034B50, to: &archive)
            appendUInt16(20, to: &archive)
            appendUInt16(0x0800, to: &archive) // UTF-8 filename flag
            appendUInt16(0, to: &archive)      // Method 0 = STORE
            appendUInt16(0, to: &archive)
            appendUInt16(0, to: &archive)
            appendUInt32(crc, to: &archive)
            appendUInt32(size, to: &archive)
            appendUInt32(size, to: &archive)
            appendUInt16(nameLen, to: &archive)
            appendUInt16(0, to: &archive)
            archive.append(nameData)
            archive.append(payload)

            // Central Directory Header (46 bytes)
            appendUInt32(0x02014B50, to: &centralDir)
            appendUInt16(20, to: &centralDir)
            appendUInt16(20, to: &centralDir)
            appendUInt16(0x0800, to: &centralDir)
            appendUInt16(0, to: &centralDir)
            appendUInt16(0, to: &centralDir)
            appendUInt16(0, to: &centralDir)
            appendUInt32(crc, to: &centralDir)
            appendUInt32(size, to: &centralDir)
            appendUInt32(size, to: &centralDir)
            appendUInt16(nameLen, to: &centralDir)
            appendUInt16(0, to: &centralDir)
            appendUInt16(0, to: &centralDir)
            appendUInt16(0, to: &centralDir)
            appendUInt16(0, to: &centralDir)
            appendUInt32(0, to: &centralDir)
            appendUInt32(localOffset, to: &centralDir)
            centralDir.append(nameData)
        }

        let cdOffset = UInt32(archive.count)
        let cdSize = UInt32(centralDir.count)
        archive.append(centralDir)

        // End of Central Directory Record (22 bytes)
        appendUInt32(0x06054B50, to: &archive)
        appendUInt16(0, to: &archive)
        appendUInt16(0, to: &archive)
        appendUInt16(UInt16(entries.count), to: &archive)
        appendUInt16(UInt16(entries.count), to: &archive)
        appendUInt32(cdSize, to: &archive)
        appendUInt32(cdOffset, to: &archive)
        appendUInt16(0, to: &archive)
        return archive
    }

    /// 解析内存中的 ZIP 中央目录条目列表（不解压文件内容，O(CD) 开销）。
    public static func listEntries(_ data: Data) throws -> [ZIPCentralDirectoryEntry] {
        guard data.count >= 22 else {
            throw BackupError.invalidArchiveFormat("文件过短")
        }
        let eocd = try locateEOCD(inTail: data, tailOffsetFromFileStart: 0, totalFileSize: data.count)
        let totalEntries = Int(readUInt16(data, at: eocd + 10))
        let cdSize = Int(readUInt32(data, at: eocd + 12))
        let cdOffset = Int(readUInt32(data, at: eocd + 16))
        guard cdOffset >= 0, cdOffset <= eocd else {
            throw BackupError.invalidArchiveFormat("ZIP 偏移越界")
        }
        let cdEnd = min(eocd, cdOffset + max(cdSize, 0))
        let cdSlice = data.subdata(in: (data.startIndex + cdOffset)..<(data.startIndex + cdEnd))
        return try parseCentralDirectory(cdSlice, expectedEntries: totalEntries)
    }

    /// 仅读取磁盘 ZIP 文件尾部与中央目录，返回全部条目元信息（不将大归档全量读入内存）。
    public static func listEntries(at archiveURL: URL) throws -> [ZIPCentralDirectoryEntry] {
        let handle: FileHandle
        do {
            handle = try FileHandle(forReadingFrom: archiveURL)
        } catch {
            throw BackupError.invalidArchiveFormat("无法打开归档文件：\(error.localizedDescription)")
        }
        defer { try? handle.close() }

        let fileSizeUInt64 = try handle.seekToEnd()
        guard fileSizeUInt64 >= 22, fileSizeUInt64 <= UInt64(Int.max) else {
            throw BackupError.invalidArchiveFormat("文件过短或体积越界")
        }
        let fileSize = Int(fileSizeUInt64)
        let tailReadCount = min(fileSize, 65557)
        let tailOffset = fileSize - tailReadCount
        try handle.seek(toOffset: UInt64(tailOffset))
        let tailData = try handle.read(upToCount: tailReadCount) ?? Data()

        let eocdInTail = try locateEOCD(
            inTail: tailData,
            tailOffsetFromFileStart: tailOffset,
            totalFileSize: fileSize
        )
        let totalEntries = Int(readUInt16(tailData, at: eocdInTail + 10))
        let cdSizeRaw = Int(readUInt32(tailData, at: eocdInTail + 12))
        let cdOffset = Int(readUInt32(tailData, at: eocdInTail + 16))
        let eocdAbsolute = tailOffset + eocdInTail

        guard cdOffset >= 0, cdOffset <= eocdAbsolute else {
            throw BackupError.invalidArchiveFormat("ZIP 偏移越界")
        }
        let bytesToRead = cdSizeRaw > 0 ? min(cdSizeRaw, eocdAbsolute - cdOffset) : (eocdAbsolute - cdOffset)
        try handle.seek(toOffset: UInt64(cdOffset))
        let cdData = try handle.read(upToCount: bytesToRead) ?? Data()
        return try parseCentralDirectory(cdData, expectedEntries: totalEntries)
    }

    /// 按路径从内存 ZIP 数据中按需解压单个条目（仅解压目标条目并校验 CRC-32）。
    public static func extractEntry(at path: String, archiveData: Data) throws -> Data {
        let entries = try listEntries(archiveData)
        guard let target = resolveEntry(matching: path, in: entries) else {
            throw BackupError.missingRequiredEntry(path)
        }
        return try extractEntry(target, archiveData: archiveData)
    }

    /// 便捷重载：与 `SPEC.md` 1.3 节命名一致的按需单条目解压接口。
    public static func extractEntry(_ archiveData: Data, path: String) throws -> Data {
        try extractEntry(at: path, archiveData: archiveData)
    }

    /// 根据已知中央目录条目从内存 ZIP 数据中解压单个条目。
    public static func extractEntry(_ entry: ZIPCentralDirectoryEntry, archiveData: Data) throws -> Data {
        try validateSupportedEntry(entry)
        let base = archiveData.startIndex
        let localOffset = entry.localHeaderOffset
        guard localOffset >= 0,
              localOffset + 30 <= archiveData.count,
              readUInt32(archiveData, at: localOffset) == 0x04034B50 else {
            throw BackupError.invalidArchiveFormat("本地文件头损坏: \(entry.path)")
        }
        let lNameLen = Int(readUInt16(archiveData, at: localOffset + 26))
        let lExtraLen = Int(readUInt16(archiveData, at: localOffset + 28))
        let payloadStart = localOffset + 30 + lNameLen + lExtraLen
        let payloadEnd = payloadStart + entry.compressedSize
        guard payloadStart >= 0, payloadEnd <= archiveData.count else {
            throw BackupError.invalidArchiveFormat("文件数据区截断: \(entry.path)")
        }
        let rawSlice = archiveData.subdata(in: (base + payloadStart)..<(base + payloadEnd))
        return try decompressAndVerify(rawSlice, entry: entry)
    }

    /// 按路径从磁盘 ZIP 文件中按需 seek 读取并解压单个条目（避免整包加载）。
    public static func extractEntry(at path: String, archiveURL: URL) throws -> Data {
        let entries = try listEntries(at: archiveURL)
        guard let target = resolveEntry(matching: path, in: entries) else {
            throw BackupError.missingRequiredEntry(path)
        }
        return try extractEntry(target, archiveURL: archiveURL)
    }

    /// 根据已知中央目录条目从磁盘 ZIP 文件中按需 seek 读取并解压。
    public static func extractEntry(_ entry: ZIPCentralDirectoryEntry, archiveURL: URL) throws -> Data {
        try validateSupportedEntry(entry)
        let handle: FileHandle
        do {
            handle = try FileHandle(forReadingFrom: archiveURL)
        } catch {
            throw BackupError.invalidArchiveFormat("无法打开归档文件：\(error.localizedDescription)")
        }
        defer { try? handle.close() }

        let localOffset = UInt64(max(0, entry.localHeaderOffset))
        try handle.seek(toOffset: localOffset)
        guard let localHeader = try handle.read(upToCount: 30),
              localHeader.count == 30,
              readUInt32(localHeader, at: 0) == 0x04034B50 else {
            throw BackupError.invalidArchiveFormat("本地文件头损坏: \(entry.path)")
        }
        let lNameLen = Int(readUInt16(localHeader, at: 26))
        let lExtraLen = Int(readUInt16(localHeader, at: 28))
        let payloadOffset = localOffset + UInt64(30 + lNameLen + lExtraLen)
        try handle.seek(toOffset: payloadOffset)

        let rawSlice: Data
        if entry.compressedSize == 0 {
            rawSlice = Data()
        } else {
            guard let readData = try handle.read(upToCount: entry.compressedSize),
                  readData.count == entry.compressedSize else {
                throw BackupError.invalidArchiveFormat("文件数据区截断: \(entry.path)")
            }
            rawSlice = readData
        }
        return try decompressAndVerify(rawSlice, entry: entry)
    }

    public static func decode(_ data: Data) throws -> [String: Data] {
        let entries = try listEntries(data)
        var declaredTotal = 0
        for entry in entries {
            let (next, overflow) = declaredTotal.addingReportingOverflow(max(0, entry.uncompressedSize))
            if overflow || next > maxTotalDecodedBytes {
                throw BackupError.invalidArchiveFormat("归档总解压体积超限（上限 \(maxTotalDecodedBytes / (1024 * 1024)) MB）")
            }
            declaredTotal = next
        }

        var result: [String: Data] = [:]
        result.reserveCapacity(entries.count)
        var actualTotal = 0
        for entry in entries {
            let extracted = try extractEntry(entry, archiveData: data)
            let (next, overflow) = actualTotal.addingReportingOverflow(extracted.count)
            if overflow || next > maxTotalDecodedBytes {
                throw BackupError.invalidArchiveFormat("归档总解压体积超限（上限 \(maxTotalDecodedBytes / (1024 * 1024)) MB）")
            }
            actualTotal = next
            result[entry.path] = extracted
        }
        return result
    }

    private static func locateEOCD(
        inTail tailData: Data,
        tailOffsetFromFileStart: Int,
        totalFileSize: Int
    ) throws -> Int {
        guard tailData.count >= 22 else {
            throw BackupError.invalidArchiveFormat("文件过短")
        }
        var fallbackMatch: Int?
        var i = tailData.count - 22
        while i >= 0 {
            if readUInt32(tailData, at: i) == 0x06054B50 {
                let commentLen = Int(readUInt16(tailData, at: i + 20))
                if tailOffsetFromFileStart + i + 22 + commentLen == totalFileSize {
                    return i
                }
                if fallbackMatch == nil {
                    fallbackMatch = i
                }
            }
            i -= 1
        }
        if let fallbackMatch {
            return fallbackMatch
        }
        throw BackupError.invalidArchiveFormat("找不到 ZIP 中央目录结束标记")
    }

    private static func parseCentralDirectory(
        _ cdData: Data,
        expectedEntries: Int
    ) throws -> [ZIPCentralDirectoryEntry] {
        var cursor = 0
        var entries: [ZIPCentralDirectoryEntry] = []
        entries.reserveCapacity(expectedEntries)

        for _ in 0..<expectedEntries {
            guard cursor + 46 <= cdData.count, readUInt32(cdData, at: cursor) == 0x02014B50 else {
                throw BackupError.invalidArchiveFormat("中央目录条目损坏")
            }
            let flags = readUInt16(cdData, at: cursor + 8)
            let method = readUInt16(cdData, at: cursor + 10)
            let expectedCRC = readUInt32(cdData, at: cursor + 16)
            let compSize = Int(readUInt32(cdData, at: cursor + 20))
            let uncompSize = Int(readUInt32(cdData, at: cursor + 24))
            let nameLen = Int(readUInt16(cdData, at: cursor + 28))
            let extraLen = Int(readUInt16(cdData, at: cursor + 30))
            let commentLen = Int(readUInt16(cdData, at: cursor + 32))
            let localOffset = Int(readUInt32(cdData, at: cursor + 42))

            guard cursor + 46 + nameLen <= cdData.count else {
                throw BackupError.invalidArchiveFormat("条目文件名越界")
            }
            let base = cdData.startIndex
            let nameData = cdData.subdata(in: (base + cursor + 46)..<(base + cursor + 46 + nameLen))
            let entryName = String(data: nameData, encoding: .utf8)
                ?? String(data: nameData, encoding: .isoLatin1)
                ?? ""
            cursor += 46 + nameLen + extraLen + commentLen

            entries.append(
                ZIPCentralDirectoryEntry(
                    path: entryName,
                    compressionMethod: method,
                    generalPurposeBitFlag: flags,
                    crc32: expectedCRC,
                    compressedSize: compSize,
                    uncompressedSize: uncompSize,
                    localHeaderOffset: localOffset
                )
            )
        }
        return entries
    }

    private static func resolveEntry(
        matching path: String,
        in entries: [ZIPCentralDirectoryEntry]
    ) -> ZIPCentralDirectoryEntry? {
        if let exact = entries.first(where: { $0.path == path }) {
            return exact
        }
        let normalized = normalizeArchivePath(path)
        if let normalizedExact = entries.first(where: { normalizeArchivePath($0.path) == normalized }) {
            return normalizedExact
        }
        let lower = normalized.lowercased()
        return entries.first(where: { normalizeArchivePath($0.path).lowercased() == lower })
    }

    private static func normalizeArchivePath(_ raw: String) -> String {
        var cleaned = raw.replacingOccurrences(of: "\\", with: "/")
        while cleaned.hasPrefix("./") {
            cleaned.removeFirst(2)
        }
        while cleaned.hasPrefix("/") {
            cleaned.removeFirst()
        }
        return cleaned
    }

    private static func validateSupportedEntry(_ entry: ZIPCentralDirectoryEntry) throws {
        if (entry.generalPurposeBitFlag & 0x0001) != 0 {
            throw BackupError.invalidArchiveFormat("不支持加密的 ZIP 条目: \(entry.path)")
        }
        guard entry.compressionMethod == 0 || entry.compressionMethod == 8 else {
            throw BackupError.invalidArchiveFormat("不支持的 ZIP 压缩方式(\(entry.compressionMethod))")
        }
    }

    private static func decompressAndVerify(_ rawSlice: Data, entry: ZIPCentralDirectoryEntry) throws -> Data {
        let payload: Data
        if entry.compressionMethod == 0 {
            payload = rawSlice
        } else {
            payload = try inflateDeflateRaw(
                rawSlice,
                expectedUncompressedSize: entry.uncompressedSize,
                entryName: entry.path
            )
        }
        guard crc32(payload) == entry.crc32 else {
            throw BackupError.checksumMismatch(entry: entry.path)
        }
        return payload
    }

    private static func inflateDeflateRaw(_ compressed: Data, expectedUncompressedSize: Int, entryName: String) throws -> Data {
        guard expectedUncompressedSize >= 0 && expectedUncompressedSize <= 256 * 1024 * 1024 else {
            throw BackupError.invalidArchiveFormat("解压体积异常: \(entryName)")
        }
        if expectedUncompressedSize == 0 {
            if compressed.isEmpty {
                return Data()
            }
            return try inflateDeflateStreaming(compressed, entryName: entryName)
        }
        var output = Data(count: expectedUncompressedSize)
        let decodedCount: Int = output.withUnsafeMutableBytes { outPtr in
            guard let dst = outPtr.bindMemory(to: UInt8.self).baseAddress else { return 0 }
            return compressed.withUnsafeBytes { inPtr in
                guard let src = inPtr.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return compression_decode_buffer(dst, expectedUncompressedSize, src, compressed.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard decodedCount == expectedUncompressedSize else {
            throw BackupError.invalidArchiveFormat("DEFLATE 解压长度不匹配: \(entryName)")
        }
        return output
    }

    private static func inflateDeflateStreaming(_ compressed: Data, entryName: String) throws -> Data {
        let dummyDst = UnsafeMutablePointer<UInt8>.allocate(capacity: 1)
        let dummySrc = UnsafePointer<UInt8>(dummyDst)
        defer { dummyDst.deallocate() }

        var stream = compression_stream(
            dst_ptr: dummyDst,
            dst_size: 0,
            src_ptr: dummySrc,
            src_size: 0,
            state: nil
        )
        let initStatus = compression_stream_init(&stream, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB)
        guard initStatus != COMPRESSION_STATUS_ERROR else {
            throw BackupError.invalidArchiveFormat("无法初始化 DEFLATE 解压流: \(entryName)")
        }
        defer { compression_stream_destroy(&stream) }

        let chunkSize = 64 * 1024
        var output = Data()
        let outBuffer = UnsafeMutablePointer<UInt8>.allocate(capacity: chunkSize)
        defer { outBuffer.deallocate() }

        try compressed.withUnsafeBytes { rawIn in
            guard let baseSrc = rawIn.bindMemory(to: UInt8.self).baseAddress else { return }
            stream.src_ptr = baseSrc
            stream.src_size = compressed.count

            while true {
                stream.dst_ptr = outBuffer
                stream.dst_size = chunkSize
                let flags = stream.src_size == 0 ? Int32(COMPRESSION_STREAM_FINALIZE.rawValue) : 0
                let status = compression_stream_process(&stream, flags)
                let produced = chunkSize - stream.dst_size
                if produced > 0 {
                    output.append(outBuffer, count: produced)
                }
                if status == COMPRESSION_STATUS_END {
                    break
                }
                if status == COMPRESSION_STATUS_ERROR {
                    throw BackupError.invalidArchiveFormat("DEFLATE 流式解压失败: \(entryName)")
                }
                if output.count > 256 * 1024 * 1024 {
                    throw BackupError.invalidArchiveFormat("解压体积超限: \(entryName)")
                }
            }
        }
        return output
    }

    private static func appendUInt16(_ v: UInt16, to data: inout Data) {
        var le = v.littleEndian
        withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
    }

    private static func appendUInt32(_ v: UInt32, to data: inout Data) {
        var le = v.littleEndian
        withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
    }

    private static func readUInt16(_ data: Data, at offset: Int) -> UInt16 {
        let i = data.startIndex + offset
        return UInt16(data[i]) | (UInt16(data[i + 1]) << 8)
    }

    private static func readUInt32(_ data: Data, at offset: Int) -> UInt32 {
        let i = data.startIndex + offset
        return UInt32(data[i])
            | (UInt32(data[i + 1]) << 8)
            | (UInt32(data[i + 2]) << 16)
            | (UInt32(data[i + 3]) << 24)
    }
}
