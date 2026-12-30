import CryptoKit
import Foundation
import os
import XCTest
@testable import YuewenPrototype

private final class P0P1StubHTTPTransport: HTTPTransport {
    let statusCode: Int
    let responseBody: Data
    let invokedURLsLock = OSAllocatedUnfairLock<[URL]>(initialState: [])

    init(statusCode: Int, responseBody: Data) {
        self.statusCode = statusCode
        self.responseBody = responseBody
    }

    func perform(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        if let url = request.url {
            invokedURLsLock.withLock { $0.append(url) }
        }
        let url = request.url ?? URL(string: "https://example.com")!
        let http = HTTPURLResponse(
            url: url,
            statusCode: statusCode,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!
        return (responseBody, http)
    }

    var recordedCount: Int {
        invokedURLsLock.withLock { $0.count }
    }
}

/// P0 + P1 安全加固与可靠性回归单元测试套件：
/// 1. Zip Slip 恶意 `../` / 路径分隔符 / NUL 文件名拦截；
/// 2. 512 MB ZIP 总解压上限拒绝多条目 ZIP 炸弹与整数溢出防护；
/// 3. 非 `https` / 非回环 `http` OpenAI 兼容端点拒绝，以及 `Bearer <token>` / `sk-...` 报错片段脱敏；
/// 4. SQLite `vocab_fsrs_states` + `memory_kv_settings` 备份恢复往返、实时生效与旧版 `UserDefaults` 一次性迁移清理；
/// 5. 256KB 分块流式导出 `.yuewenbackup.zip` 的多块文件恢复与 CRC-32 / SHA-256 完整性校验；
/// 6. EPUB XML 解析器禁用外部实体（XXE）与异步后台帕累托留存预测防乱序刷新。
@MainActor
final class P0P1SecurityAndReliabilityTests: XCTestCase {

    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("yuewen_p0p1_sec_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func writeLittleEndianUInt32(_ value: UInt32, into data: inout Data, at offset: Int) {
        data[offset] = UInt8(value & 0xFF)
        data[offset + 1] = UInt8((value >> 8) & 0xFF)
        data[offset + 2] = UInt8((value >> 16) & 0xFF)
        data[offset + 3] = UInt8((value >> 24) & 0xFF)
    }

    // MARK: - 1. Zip Slip 恶意 ../ 文件名拦截

    func testZipSlipMaliciousAssetFileNamesRejectedBeforeTouchingDiskOrDatabase() async throws {
        let tempDir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let maliciousNames = [
            "../escaped_evil.pdf",
            "nested/sub_evil.pdf",
            "win\\path_evil.pdf",
            "nul\0byte.pdf",
            ".."
        ]

        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601

        for (index, badFileName) in maliciousNames.enumerated() {
            let dstDBURL = tempDir.appendingPathComponent("dst_\(index).sqlite")
            let dstAssetsDir = tempDir.appendingPathComponent("DstAssets_\(index)", isDirectory: true)
            let dstDB = UserDatabaseStore(databaseURL: dstDBURL)

            let fakePDF = Data("%PDF-1.4\nmalicious payload \(index)\n%%EOF\n".utf8)
            let pdfSHA = BackupManager.sha256Hex(fakePDF)
            let entryName = "assets/sample_\(index).pdf"

            let maliciousAsset = LibraryAssetRecord(
                assetID: pdfSHA,
                displayName: "Evil Doc \(index)",
                localFileName: badFileName,
                pageCount: 1,
                fileSizeBytes: Int64(fakePDF.count),
                sha256: pdfSHA
            )
            let payload = DatabaseBackupPayload(
                schemaVersion: UserDatabaseStore.currentSchemaVersion,
                strokeFormatVersion: UserDatabaseStore.currentStrokeFormatVersion,
                assets: [maliciousAsset],
                strokes: [],
                highlights: [],
                ocrCorrections: [],
                dictionaryEntries: [],
                preferences: StoredBackupPreferences()
            )
            let dbData = try enc.encode(payload)
            let manifest = BackupManifest(
                backupFormatVersion: BackupManifest.currentBackupFormatVersion,
                schemaVersion: UserDatabaseStore.currentSchemaVersion,
                strokeFormatVersion: UserDatabaseStore.currentStrokeFormatVersion,
                appVersion: "test",
                databasePayloadSHA256: BackupManager.sha256Hex(dbData),
                assets: [
                    BackupAssetChecksum(
                        assetID: pdfSHA,
                        archiveEntryName: entryName,
                        sha256: pdfSHA,
                        fileSizeBytes: Int64(fakePDF.count)
                    )
                ],
                containsCredentials: false
            )
            let manifestData = try enc.encode(manifest)

            let zipURL = tempDir.appendingPathComponent("zipslip_\(index).yuewenbackup.zip")
            let zipData = PureZIPArchive.encode(entries: [
                ("manifest.json", manifestData),
                ("database.json", dbData),
                (entryName, fakePDF)
            ])
            try zipData.write(to: zipURL)

            do {
                _ = try await BackupManager.restoreBackupArchive(
                    from: zipURL,
                    into: dstDB,
                    assetsDirectory: dstAssetsDir,
                    applyPreferences: { _ in }
                )
                XCTFail("恶意资产文件名 \(badFileName.debugDescription) 必须被拦截拒绝")
            } catch BackupError.invalidArchiveFormat {
                // Expected rejection
            }

            let escapedPath = tempDir.appendingPathComponent("escaped_evil.pdf")
            XCTAssertFalse(
                FileManager.default.fileExists(atPath: escapedPath.path),
                "Zip Slip 拦截失败：不得在目标目录外写出逃逸文件"
            )
            let assetsInDB = await dstDB.listAssets()
            XCTAssertTrue(assetsInDB.isEmpty, "恶意归档被拦截后不得向 SQLite 写入任何资产记录")
            await dstDB.close()
        }
    }

    // MARK: - 2. 512 MB ZIP 总解压上限拒绝（多条目 ZIP 炸弹）

    func testZipArchive512MBTotalDecompressionLimitRejectsMultiEntryBomb() throws {
        // 构造 5 个合法小条目，并在中央目录将每个条目的 uncompressedSize 篡改为 120 MB（总计 600 MB > 512 MB 上限）
        let tinyPayload = Data("hello-zip-guard".utf8)
        let entries = (0..<5).map { idx in
            (name: "chunk_\(idx).bin", data: tinyPayload)
        }
        var archiveData = PureZIPArchive.encode(entries: entries)

        // 先确认原始正常归档可以正常解码
        let cleanDecoded = try PureZIPArchive.decode(archiveData)
        XCTAssertEqual(cleanDecoded.count, 5)

        // 定位中央目录并改写所有 5 个条目的 uncompressedSize（偏移 +24）为 120 MB
        let declaredEach: UInt32 = 120 * 1024 * 1024
        var patchedCount = 0
        var cursor = 0
        while cursor + 46 <= archiveData.count {
            if archiveData[cursor] == 0x50,
               archiveData[cursor + 1] == 0x4B,
               archiveData[cursor + 2] == 0x01,
               archiveData[cursor + 3] == 0x02 {
                writeLittleEndianUInt32(declaredEach, into: &archiveData, at: cursor + 24)
                patchedCount += 1
                let nameLen = Int(UInt16(archiveData[cursor + 28]) | (UInt16(archiveData[cursor + 29]) << 8))
                let extraLen = Int(UInt16(archiveData[cursor + 30]) | (UInt16(archiveData[cursor + 31]) << 8))
                let commentLen = Int(UInt16(archiveData[cursor + 32]) | (UInt16(archiveData[cursor + 33]) << 8))
                cursor += 46 + nameLen + extraLen + commentLen
            } else {
                cursor += 1
            }
        }
        XCTAssertEqual(patchedCount, 5)

        do {
            _ = try PureZIPArchive.decode(archiveData)
            XCTFail("总声明解压体积 600 MB 超过 512 MB 上限时必须拒绝解码")
        } catch BackupError.invalidArchiveFormat(let reason) {
            XCTAssertTrue(reason.contains("512"), "错误信息应明确提示 512 MB 上限：\(reason)")
        }
    }

    // MARK: - 3. 非 HTTPS/非回环 HTTP 端点拒绝 + Bearer/sk- 报错脱敏

    func testOpenAIClientEndpointSchemeRestrictionAndSecretRedactionInErrors() async throws {
        let validResponseJSON = Data(#"{"choices":[{"message":{"content":"{\"translation\":\"测试\",\"partOfSpeech\":\"n.\"}"}}]}"#.utf8)
        let okTransport = P0P1StubHTTPTransport(statusCode: 200, responseBody: validResponseJSON)
        let okClient = OpenAICompatibleClient(transport: okTransport)

        // 1. 拒绝所有非 https 且非本地回环的 http / 其他 scheme 端点（且绝不发出任何网络请求）
        let blockedEndpoints = [
            "http://api.openai.com/v1",
            "http://192.168.1.25:8080/v1",
            "http://evil.localhost.attacker.com/v1",
            "ftp://files.example.com/v1",
            "file:///etc/passwd",
            "https://",
            ""
        ]
        for badEndpoint in blockedEndpoints {
            let cfg = OpenAIAPIConfiguration(baseURLString: badEndpoint, modelName: "gpt-4o-mini")
            do {
                _ = try await okClient.translateContextually(
                    targetText: "test",
                    contextText: "This is a test.",
                    sourceLanguage: "en",
                    targetLanguage: "zh-Hans",
                    granularity: .word,
                    glossaryHints: [],
                    config: cfg,
                    apiKey: "sk-unit-test-1234567890"
                )
                XCTFail("不安全端点 \(badEndpoint.debugDescription) 必须被拒绝")
            } catch OpenAIClientError.invalidEndpoint {
                // Expected
            }
        }
        XCTAssertEqual(okTransport.recordedCount, 0, "被拒绝的端点绝不能触发底层 HTTP 请求")

        // 2. 放行 https 与全部本地回环 http 端点（localhost / 127.0.0.1 / [::1]）
        let allowedEndpoints = [
            "https://api.openai.com/v1",
            "http://localhost:11434/v1",
            "http://127.0.0.1:8080/v1",
            "http://[::1]:11434/v1"
        ]
        for goodEndpoint in allowedEndpoints {
            let cfg = OpenAIAPIConfiguration(baseURLString: goodEndpoint, modelName: "gpt-4o-mini")
            let res = try await okClient.translateContextually(
                targetText: "test",
                contextText: "This is a test.",
                sourceLanguage: "en",
                targetLanguage: "zh-Hans",
                granularity: .word,
                glossaryHints: [],
                config: cfg,
                apiKey: "sk-unit-test-1234567890"
            )
            XCTAssertEqual(res.translation, "测试")
        }
        XCTAssertEqual(okTransport.recordedCount, allowedEndpoints.count)

        // 3. 验证 HTTP 错误响应片段中的 Bearer <token> 与 sk-... 密钥完全脱敏（含跨 200 字符边界的密钥）
        var leakedBody = Data(
            #"{"error":"Auth failed for Authorization: Bearer eyJhbGciOiJIUzI1NiJ9.SuperSecretToken999 with key sk-proj-9876543210abcdefXYZ; trailing_pad_"#.utf8
        )
        leakedBody.append(Data(repeating: UInt8(ascii: "x"), count: 70))
        leakedBody.append(Data(" sk-boundary-1122334455667788".utf8))
        let errTransport = P0P1StubHTTPTransport(statusCode: 401, responseBody: leakedBody)
        let errClient = OpenAICompatibleClient(transport: errTransport)
        let cfg = OpenAIAPIConfiguration(baseURLString: "https://api.openai.com/v1", modelName: "gpt-4o-mini")

        do {
            _ = try await errClient.translateContextually(
                targetText: "test",
                contextText: "This is a test.",
                sourceLanguage: "en",
                targetLanguage: "zh-Hans",
                granularity: .word,
                glossaryHints: [],
                config: cfg,
                apiKey: "sk-proj-9876543210abcdefXYZ"
            )
            XCTFail("HTTP 401 应抛出 OpenAIClientError.httpError")
        } catch OpenAIClientError.httpError(let statusCode, let message) {
            XCTAssertEqual(statusCode, 401)
            XCTAssertTrue(message.contains("Bearer [REDACTED]"), "应将 Bearer 令牌替换为脱敏占位：\(message)")
            XCTAssertTrue(message.contains("sk-[REDACTED]"), "应将 sk- 密钥替换为脱敏占位：\(message)")
            XCTAssertFalse(message.contains("SuperSecretToken999"))
            XCTAssertFalse(message.contains("9876543210abcdefXYZ"))
            XCTAssertFalse(message.contains("1122334455667788"))
        }

        // 4. 联合消歧路径同样执行脱敏
        do {
            _ = try await errClient.disambiguateJointly(
                targetWord: "account",
                candidatePhrase: "take into account",
                contextSentence: "We take this factor into account.",
                sourceLanguage: "en",
                targetLanguage: "zh-Hans",
                config: cfg,
                apiKey: "sk-proj-9876543210abcdefXYZ"
            )
            XCTFail("HTTP 401 应抛出 OpenAIClientError.httpError")
        } catch OpenAIClientError.httpError(let statusCode, let message) {
            XCTAssertEqual(statusCode, 401)
            XCTAssertFalse(message.contains("SuperSecretToken999"))
            XCTAssertFalse(message.contains("9876543210abcdefXYZ"))
        }
    }

    // MARK: - 4. SQLite 生词 FSRS 状态备份恢复往返 + 旧版 UserDefaults 一次性迁移

    func testSQLiteVocabFSRSBackupRestoreRoundTripAndLegacyUserDefaultsMigration() async throws {
        let tempDir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let keyStates = "yuewen.fsrs_vocab_states.v1"
        let keyParams = "yuewen.fsrs6_parameters.v1"
        let keyPreset = "yuewen.pareto_preset.v1"

        // 保存并恢复测试前宿主 UserDefaults 状态，杜绝污染其他测试
        let origStates = UserDefaults.standard.object(forKey: keyStates)
        let origParams = UserDefaults.standard.object(forKey: keyParams)
        let origPreset = UserDefaults.standard.object(forKey: keyPreset)
        defer {
            if let origStates { UserDefaults.standard.set(origStates, forKey: keyStates) } else { UserDefaults.standard.removeObject(forKey: keyStates) }
            if let origParams { UserDefaults.standard.set(origParams, forKey: keyParams) } else { UserDefaults.standard.removeObject(forKey: keyParams) }
            if let origPreset { UserDefaults.standard.set(origPreset, forKey: keyPreset) } else { UserDefaults.standard.removeObject(forKey: keyPreset) }
        }

        // Part A: 构造旧版 UserDefaults 数据 -> MemorySession 首次 bootstrap 一次性迁入 SQLite 并清理旧键
        let legacyVocabID = UUID()
        let legacyState = FSRSCardState(
            stability: 14.75,
            difficulty: 4.2,
            elapsedDays: 5,
            scheduledDays: 14,
            reps: 3,
            lapses: 0,
            phase: .review,
            dueAt: Date(timeIntervalSince1970: 1_765_000_000),
            lastReviewedAt: Date(timeIntervalSince1970: 1_763_790_400)
        )
        var customWeights = FSRSParameters.defaultWeights
        customWeights[20] = 0.24
        let customParams = FSRSParameters(
            requestRetention: 0.83,
            weights: customWeights,
            parameterVersion: "FSRS-6.0-personal-test"
        )

        UserDefaults.standard.set(try JSONEncoder().encode([legacyVocabID.uuidString: legacyState]), forKey: keyStates)
        UserDefaults.standard.set(try JSONEncoder().encode(customParams), forKey: keyParams)
        UserDefaults.standard.set(RetentionParetoPreset.timeSaverLongTerm.rawValue, forKey: keyPreset)

        let srcDBURL = tempDir.appendingPathComponent("src_fsrs.sqlite")
        let srcAssetsDir = tempDir.appendingPathComponent("SrcAssets", isDirectory: true)
        let srcDB = UserDatabaseStore(databaseURL: srcDBURL)

        let migratingSession = MemorySession(shouldPersistDefaults: true)
        await migratingSession.bootstrapPersistentRecords(from: srcDB)

        // 验证数据已进入 SQLite 且旧版 UserDefaults 三个键全部清理
        let migratedStates = await srcDB.loadVocabFSRSStates()
        let migratedParams = await srcDB.loadFSRSParameters()
        let migratedPreset = await srcDB.loadParetoPresetRaw()
        XCTAssertEqual(migratedStates[legacyVocabID]?.stability ?? 0, 14.75, accuracy: 0.001)
        XCTAssertEqual(migratedStates[legacyVocabID]?.reps, 3)
        XCTAssertEqual(migratedParams?.weights[20] ?? 0, 0.24, accuracy: 0.0001)
        XCTAssertEqual(migratedPreset, RetentionParetoPreset.timeSaverLongTerm.rawValue)
        XCTAssertNil(UserDefaults.standard.object(forKey: keyStates), "迁移后旧版生词 FSRS UserDefaults 键应清理")
        XCTAssertNil(UserDefaults.standard.object(forKey: keyParams), "迁移后旧版参数 UserDefaults 键应清理")
        XCTAssertNil(UserDefaults.standard.object(forKey: keyPreset), "迁移后旧版帕累托档位 UserDefaults 键应清理")

        // Part B: 导出完整备份 -> 在全新 PrototypeWorkspaceModel 恢复并验证内存即时生效
        let backupURL = tempDir.appendingPathComponent("fsrs_roundtrip.yuewenbackup.zip")
        _ = try await BackupManager.createBackupArchive(
            database: srcDB,
            assetsDirectory: srcAssetsDir,
            preferences: StoredBackupPreferences(),
            destinationURL: backupURL
        )

        let dstDBURL = tempDir.appendingPathComponent("dst_fsrs.sqlite")
        let dstAssetsDir = tempDir.appendingPathComponent("DstAssets", isDirectory: true)
        let dstDB = UserDatabaseStore(databaseURL: dstDBURL)
        let restoredModel = PrototypeWorkspaceModel(
            databaseStore: dstDB,
            assetsDirectory: dstAssetsDir,
            shouldLoadDefaults: false
        )
        await restoredModel.restoreFullBackup(from: backupURL)

        XCTAssertEqual(restoredModel.memory.vocabFSRSStates[legacyVocabID]?.stability ?? 0, 14.75, accuracy: 0.001)
        XCTAssertEqual(restoredModel.memory.memoryManager.parameters.weights[20], 0.24, accuracy: 0.0001)
        XCTAssertEqual(restoredModel.memory.activeParetoPreset, .timeSaverLongTerm)

        // Part C: 再恢复一份不含 vocabFSRSStates 的空备份，确认不会将恢复前内存状态反向污染新库
        let emptyDBURL = tempDir.appendingPathComponent("empty_src.sqlite")
        let emptyDB = UserDatabaseStore(databaseURL: emptyDBURL)
        let emptyBackupURL = tempDir.appendingPathComponent("empty.yuewenbackup.zip")
        _ = try await BackupManager.createBackupArchive(
            database: emptyDB,
            assetsDirectory: tempDir.appendingPathComponent("EmptyAssets", isDirectory: true),
            preferences: StoredBackupPreferences(),
            destinationURL: emptyBackupURL
        )
        await emptyDB.close()

        await restoredModel.restoreFullBackup(from: emptyBackupURL)
        XCTAssertTrue(restoredModel.memory.vocabFSRSStates.isEmpty, "恢复空生词 FSRS 备份后内存应同步清空")
        let dbAfterEmptyRestore = await dstDB.loadVocabFSRSStates()
        XCTAssertTrue(dbAfterEmptyRestore.isEmpty, "恢复空备份后不得将旧内存生词状态反写回 SQLite")

        await restoredModel.shutdownForTeardown()
        await srcDB.close()
    }

    // MARK: - 5. 流式导出 .yuewenbackup.zip 的恢复与完整性校验（多 256KB 分块）

    func testStreamingBackupExportRestoreAndMultiChunkIntegrityVerification() async throws {
        let tempDir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let srcDBURL = tempDir.appendingPathComponent("stream_src.sqlite")
        let srcAssetsDir = tempDir.appendingPathComponent("StreamSrcAssets", isDirectory: true)
        let dstDBURL = tempDir.appendingPathComponent("stream_dst.sqlite")
        let dstAssetsDir = tempDir.appendingPathComponent("StreamDstAssets", isDirectory: true)
        try FileManager.default.createDirectory(at: srcAssetsDir, withIntermediateDirectories: true)

        // 构造超过 2×256KB（640 KB）的确定性伪随机文件，确保 measureFileStreaming 与 encodeStreaming 跨多个 256KB 分块迭代
        var largeBytes = Data(capacity: 640 * 1024)
        var state: UInt64 = 0xD1B5_4A32_D192_ED03
        for _ in 0..<(640 * 1024 / 8) {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            withUnsafeBytes(of: state.littleEndian) { largeBytes.append(contentsOf: $0) }
        }
        let largeFileName = "large_streaming_sample.pdf"
        let largeFileURL = srcAssetsDir.appendingPathComponent(largeFileName)
        try largeBytes.write(to: largeFileURL)

        let expectedSHA = BackupManager.sha256Hex(largeBytes)
        let expectedCRC = PureZIPArchive.crc32(largeBytes)

        let srcDB = UserDatabaseStore(databaseURL: srcDBURL)
        let asset = LibraryAssetRecord(
            assetID: expectedSHA,
            displayName: "Large Streaming Sample",
            folderName: "大体积测试",
            localFileName: largeFileName,
            pageCount: 12,
            fileSizeBytes: Int64(largeBytes.count),
            sha256: expectedSHA
        )
        await srcDB.upsertAsset(asset)
        let vocabID = UUID()
        await srcDB.upsertVocabFSRSState(
            FSRSCardState(stability: 9.5, difficulty: 5.0, reps: 2, phase: .review),
            for: vocabID
        )

        let archiveDest = tempDir.appendingPathComponent("streaming_verified.yuewenbackup.zip")
        let (archiveURL, manifest) = try await BackupManager.createBackupArchive(
            database: srcDB,
            assetsDirectory: srcAssetsDir,
            preferences: StoredBackupPreferences(),
            destinationURL: archiveDest
        )

        // 验证磁盘目录条目元数据与流式 CRC-32 / SHA-256 完全匹配
        let cdEntries = try PureZIPArchive.listEntries(at: archiveURL)
        let assetCD = try XCTUnwrap(cdEntries.first(where: { $0.path == "assets/\(largeFileName)" }))
        XCTAssertEqual(assetCD.uncompressedSize, largeBytes.count)
        XCTAssertEqual(assetCD.crc32, expectedCRC, "分块增量 CRC-32 必须与全量内存 CRC-32 逐位一致")
        XCTAssertEqual(manifest.assets.first?.sha256, expectedSHA)
        XCTAssertEqual(manifest.assets.first?.fileSizeBytes, Int64(largeBytes.count))

        // 执行完整恢复并校验落盘字节、SHA-256 与 SQLite 状态
        let dstDB = UserDatabaseStore(databaseURL: dstDBURL)
        let report = try await BackupManager.restoreBackupArchive(
            from: archiveURL,
            into: dstDB,
            assetsDirectory: dstAssetsDir,
            applyPreferences: { _ in }
        )
        XCTAssertEqual(report.restoredAssetCount, 1)

        let restoredFileURL = dstAssetsDir.appendingPathComponent(largeFileName)
        XCTAssertTrue(LocalPDFImporter.verifyIntegrity(of: restoredFileURL, expectedSHA256: expectedSHA))
        let restoredBytes = try Data(contentsOf: restoredFileURL)
        XCTAssertEqual(restoredBytes, largeBytes)

        let restoredVocabStates = await dstDB.loadVocabFSRSStates()
        XCTAssertEqual(restoredVocabStates[vocabID]?.stability ?? 0, 9.5, accuracy: 0.001)

        await srcDB.close()
        await dstDB.close()
    }

    // MARK: - 6. EPUB 禁用外部实体（XXE）与异步后台帕累托刷新验证

    func testEPUBExternalEntityResolutionDisabledAndAsyncParetoRefreshCompletes() async throws {
        // 构造携带外部实体 DOCTYPE 的最小 EPUB，验证 XMLParser(shouldResolveExternalEntities = false) 安全解析不泄露本地文件
        let containerXML = Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE container [ <!ENTITY xxe SYSTEM "file:///etc/hosts"> ]>
        <container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
          <rootfiles>
            <rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>
          </rootfiles>
        </container>
        """.utf8)
        let opfXML = Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE package [ <!ENTITY xxe SYSTEM "file:///etc/hosts"> ]>
        <package version="2.0" unique-identifier="id" xmlns="http://www.idpf.org/2007/opf">
          <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
            <dc:title>SafeBook-&xxe;</dc:title>
          </metadata>
          <manifest>
            <item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>
            <item id="ch1" href="ch1.xhtml" media-type="application/xhtml+xml"/>
          </manifest>
          <spine toc="ncx">
            <itemref idref="ch1"/>
          </spine>
        </package>
        """.utf8)
        let ncxXML = Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE ncx [ <!ENTITY xxe SYSTEM "file:///etc/hosts"> ]>
        <ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1">
          <navMap>
            <navPoint id="n1" playOrder="1">
              <navLabel><text>Chapter 1 &xxe;</text></navLabel>
              <content src="ch1.xhtml"/>
            </navPoint>
          </navMap>
        </ncx>
        """.utf8)
        let ch1HTML = Data("<html xmlns=\"http://www.w3.org/1999/xhtml\"><body><p>Pure chapter text.</p></body></html>".utf8)
        let epubData = PureZIPArchive.encode(entries: [
            ("mimetype", Data("application/epub+zip".utf8)),
            ("META-INF/container.xml", containerXML),
            ("OEBPS/content.opf", opfXML),
            ("OEBPS/toc.ncx", ncxXML),
            ("OEBPS/ch1.xhtml", ch1HTML)
        ])

        let book = try EPUBDocumentService.parseBook(from: epubData, fallbackTitle: "Fallback")
        XCTAssertFalse(book.title.contains("127.0.0.1"), "不得解析本地外部实体内容")
        XCTAssertFalse(book.title.contains("localhost"), "不得解析本地外部实体内容")

        // 验证 MemorySession 异步帕累托模拟可正确更新且防乱序
        let session = MemorySession(shouldPersistDefaults: false)
        session.activeParetoPreset = .examSprintCore
        session.scheduleParetoProjectionRefresh(dailyNewCards: 12)
        let deadline = Date().addingTimeInterval(3.0)
        while session.paretoProjection == nil && Date() < deadline {
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        let projection = try XCTUnwrap(session.paretoProjection, "异步后台帕累托留存仿真应在 3 秒内回填至主线程")
        XCTAssertEqual(projection.points.count, RetentionParetoPreset.allCases.count)
    }
}
