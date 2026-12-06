import CryptoKit
import PDFKit
import SQLite3
import XCTest
@testable import YuewenPrototype

@MainActor
final class P0PersistenceAndBackupTests: XCTestCase {

    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("yuewen_p0_test_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func fixturePDFURL(named name: String = "clean_single_column") throws -> URL {
        let url = Bundle.main.url(forResource: name, withExtension: "pdf", subdirectory: "Fixtures")
            ?? Bundle.main.url(forResource: name, withExtension: "pdf")
        return try XCTUnwrap(url)
    }

    func testUserDatabasePersonalDictionaryPersistenceAndCachePurgeIsolation() async throws {
        let tempDir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let userDBURL = tempDir.appendingPathComponent("user_data.sqlite")
        let cacheDBPath = tempDir.appendingPathComponent("cache.sqlite").path
        let db = UserDatabaseStore(databaseURL: userDBURL)
        let cache = TranslationCacheStore(databasePath: cacheDBPath)

        let engine = ContextTranslationEngine(cacheStore: cache, dictionaryStore: db)
        let sel = PrototypeTextSelection(
            selectionRevision: 1,
            documentFingerprint: "fp-1",
            pageIndex: 0,
            granularity: .word,
            selectedNormalizedText: "bank",
            selectedReadingText: "bank",
            normalizedRange: UTF16Range(location: 0, length: 4),
            readingRanges: [],
            pageBounds: [],
            contextSentence: "Along the river bank.",
            surroundingParagraph: "Along the river bank.",
            sourceKind: .nativePDF
        )
        let res = ContextTranslationResult(
            selectionRevision: 1,
            targetText: "bank",
            contextText: "Along the river bank.",
            sourceLanguage: "en",
            targetLanguage: "zh-Hans",
            primaryTranslation: "河岸",
            mode: .contextAware,
            engineName: "Mock",
            fromCache: false,
            elapsedMs: 1.0
        )

        engine.saveUserTranslation(from: sel, result: res, note: "地理语境常见释义")
        try await Task.sleep(nanoseconds: 80_000_000)

        // 清理临时缓存后重开数据库实例，验证词典及备注完整留存
        await engine.purgeTemporaryCacheOnly()
        let reopenedDB = UserDatabaseStore(databaseURL: userDBURL)
        let reopenedEngine = ContextTranslationEngine(cacheStore: cache, dictionaryStore: reopenedDB)
        await reopenedEngine.loadPersistedDictionary()

        XCTAssertEqual(reopenedEngine.savedEntries.count, 1)
        XCTAssertEqual(reopenedEngine.savedEntries[0].translation, "河岸")
        XCTAssertEqual(reopenedEngine.savedEntries[0].note, "地理语境常见释义")

        // 自动术语提示匹配验证（第 9.10 节）
        let hints = reopenedEngine.matchingGlossaryHints(for: sel)
        XCTAssertEqual(hints, ["bank => 河岸"])
    }

    func testAnnotationsReadingPositionAndOCRCorrectionsPersistAcrossReload() async throws {
        let tempDir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let userDBURL = tempDir.appendingPathComponent("user_data.sqlite")
        let assetsDir = tempDir.appendingPathComponent("Assets", isDirectory: true)
        let srcPDF = try fixturePDFURL()
        let imported = try LocalPDFImporter.importPDF(from: srcPDF, destinationDirectory: assetsDir)
        let asset = LocalPDFImporter.makeLibraryAsset(from: imported, folderName: "精读文献")

        let db1 = UserDatabaseStore(databaseURL: userDBURL)
        await db1.upsertAsset(asset)
        await db1.updateReadingState(assetID: asset.assetID, page: 0, zoomScale: 1.85, bookmarks: [0])

        let stroke = StrokeRecord(
            pageIndex: 0,
            brush: .neutralPen,
            baseWidth: 2.4,
            hexColor: "#2563EB",
            alpha: 1.0,
            samples: [
                RawTouchSample(point: PDFPagePoint(x: 60, y: 120), timestamp: 0, force: 0.6),
                RawTouchSample(point: PDFPagePoint(x: 180, y: 140), timestamp: 0.02, force: 0.7)
            ]
        )
        let highlight = TextHighlightAnnotation(
            documentFingerprint: asset.assetID,
            pageIndex: 0,
            normalizedRange: UTF16Range(location: 0, length: 5),
            snapshotText: "Cross",
            pageBounds: [PDFPageRect(x: 72, y: 700, width: 42, height: 14)]
        )
        await db1.saveAnnotations(documentID: asset.assetID, strokes: [stroke], highlights: [highlight])
        await db1.saveOCRCorrection(OCRPageCorrection(documentFingerprint: asset.assetID, pageIndex: 0, correctedText: "Corrected text block"))

        // 重新实例化的数据库完整恢复阅读位置、缩放、书签、笔迹、高亮与 OCR 纠错
        let db2 = UserDatabaseStore(databaseURL: userDBURL)
        let assets = await db2.listAssets()
        XCTAssertEqual(assets.count, 1)
        XCTAssertEqual(assets[0].folderName, "精读文献")
        XCTAssertEqual(assets[0].lastZoomScale, 1.85, accuracy: 0.001)
        XCTAssertEqual(assets[0].bookmarks, [0])

        let restoredStrokes = await db2.loadStrokes(forDocumentID: asset.assetID)
        let restoredHighlights = await db2.loadHighlights(forDocumentID: asset.assetID)
        let restoredCorrections = await db2.loadOCRCorrections(forDocumentID: asset.assetID)
        XCTAssertEqual(restoredStrokes.count, 1)
        XCTAssertEqual(restoredStrokes[0].hexColor, "#2563EB")
        XCTAssertEqual(restoredHighlights.count, 1)
        XCTAssertEqual(restoredCorrections[0]?.correctedText, "Corrected text block")
        XCTAssertTrue(LocalPDFImporter.verifyIntegrity(of: imported.localURL, expectedSHA256: asset.sha256))
    }

    func testSchemaMigrationCreatesPreMigrationBackupAndUpgradesToLatestVersion() async throws {
        let tempDir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let legacyDBURL = tempDir.appendingPathComponent("legacy_v1.sqlite")
        let preMigDir = tempDir.appendingPathComponent("PreMig", isDirectory: true)

        // 先手动创建 v1 SQLite 数据库并写入旧词条
        var handle: OpaquePointer?
        XCTAssertEqual(sqlite3_open(legacyDBURL.path, &handle), SQLITE_OK)
        let setupV1SQL = """
        CREATE TABLE personal_dictionary (
            entry_id TEXT PRIMARY KEY NOT NULL,
            word_or_phrase TEXT NOT NULL,
            translation TEXT NOT NULL,
            context_sentence TEXT NOT NULL,
            source_language TEXT NOT NULL,
            target_language TEXT NOT NULL,
            document_fingerprint TEXT NOT NULL,
            page_index INTEGER NOT NULL,
            saved_at REAL NOT NULL
        );
        CREATE TABLE library_assets (
            asset_id TEXT PRIMARY KEY NOT NULL,
            display_name TEXT NOT NULL,
            folder_name TEXT NOT NULL DEFAULT '默认资料夹',
            local_file_name TEXT NOT NULL,
            page_count INTEGER NOT NULL,
            file_size_bytes INTEGER NOT NULL,
            sha256 TEXT NOT NULL,
            imported_at REAL NOT NULL,
            last_opened_at REAL NOT NULL,
            last_read_page INTEGER NOT NULL DEFAULT 0,
            last_zoom_scale REAL NOT NULL DEFAULT 0,
            bookmarks_json BLOB NOT NULL
        );
        CREATE TABLE strokes_table (
            stroke_id TEXT PRIMARY KEY NOT NULL,
            document_id TEXT NOT NULL,
            page_index INTEGER NOT NULL,
            sort_order INTEGER NOT NULL,
            payload_json BLOB NOT NULL,
            updated_at REAL NOT NULL
        );
        INSERT INTO personal_dictionary VALUES ('\(UUID().uuidString)', 'legacy', '旧版词条', 'ctx', 'en', 'zh-Hans', 'fp', 0, 1000);
        PRAGMA user_version = 1;
        """
        XCTAssertEqual(sqlite3_exec(handle, setupV1SQL, nil, nil, nil), SQLITE_OK)
        sqlite3_close(handle)

        let migratedDB = UserDatabaseStore(databaseURL: legacyDBURL, preMigrationSnapshotDirectory: preMigDir)
        let version = await migratedDB.readSchemaVersion()
        XCTAssertEqual(version, UserDatabaseStore.currentSchemaVersion)

        // 迁移前安全快照必须存在
        let preSnapshots = try FileManager.default.contentsOfDirectory(at: preMigDir, includingPropertiesForKeys: nil)
        XCTAssertEqual(preSnapshots.count, 1)

        // 旧数据必须保留可读
        let dict = await migratedDB.loadDictionaryEntries()
        XCTAssertEqual(dict.count, 1)
        XCTAssertEqual(dict[0].wordOrPhrase, "legacy")
    }

    func testMergedPDFAndJSONExportNeverModifySourceDocument() throws {
        let tempDir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let srcBundlePDF = try fixturePDFURL()
        let assetsDir = tempDir.appendingPathComponent("Assets", isDirectory: true)
        let exportDir = tempDir.appendingPathComponent("Exports", isDirectory: true)
        try FileManager.default.createDirectory(at: exportDir, withIntermediateDirectories: true)

        let imported = try LocalPDFImporter.importPDF(from: srcBundlePDF, destinationDirectory: assetsDir)
        let originalSHA = LocalPDFImporter.sha256Hex(for: imported.localURL)

        let stroke = StrokeRecord(
            pageIndex: 0,
            brush: .highlighter,
            baseWidth: 2.8,
            hexColor: "#FACC15",
            alpha: 0.34,
            samples: [
                RawTouchSample(point: PDFPagePoint(x: 72, y: 690), timestamp: 0, force: 0.5),
                RawTouchSample(point: PDFPagePoint(x: 280, y: 690), timestamp: 0.03, force: 0.5)
            ]
        )
        let hl = TextHighlightAnnotation(
            documentFingerprint: imported.fingerprint,
            pageIndex: 0,
            normalizedRange: UTF16Range(location: 0, length: 4),
            snapshotText: "Text",
            pageBounds: [PDFPageRect(x: 80, y: 650, width: 100, height: 14)]
        )

        let mergedURL = try DocumentExportService.exportMergedAnnotatedPDF(
            sourceURL: imported.localURL,
            displayName: "sample.pdf",
            strokes: [stroke],
            highlights: [hl],
            destinationFolderURL: exportDir
        )
        let exportedDoc = try XCTUnwrap(PDFDocument(url: mergedURL))
        XCTAssertEqual(exportedDoc.pageCount, imported.pageCount)

        let jsonURL = try DocumentExportService.exportStandaloneAnnotationsJSON(
            documentFingerprint: imported.fingerprint,
            displayName: "sample.pdf",
            strokes: [stroke],
            highlights: [hl],
            ocrCorrections: [],
            destinationFolderURL: exportDir
        )
        let jsonData = try Data(contentsOf: jsonURL)
        let jsonDec = JSONDecoder()
        jsonDec.dateDecodingStrategy = .iso8601
        let decodedBundle = try jsonDec.decode(AnnotationsExportBundle.self, from: jsonData)
        XCTAssertEqual(decodedBundle.strokes.count, 1)
        XCTAssertEqual(decodedBundle.highlights.count, 1)

        // 原始 PDF 哈希值绝对保持一致
        XCTAssertEqual(LocalPDFImporter.sha256Hex(for: imported.localURL), originalSHA)
    }

    func testFullBackupVerifyRejectTamperingRestoreAndExcludeCredentials() async throws {
        let tempDir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let srcDBURL = tempDir.appendingPathComponent("src.sqlite")
        let srcAssetsDir = tempDir.appendingPathComponent("SrcAssets", isDirectory: true)
        let dstDBURL = tempDir.appendingPathComponent("dst.sqlite")
        let dstAssetsDir = tempDir.appendingPathComponent("DstAssets", isDirectory: true)
        let preRestoreDir = tempDir.appendingPathComponent("PreRestore", isDirectory: true)

        let srcPDF = try fixturePDFURL(named: "two_column_academic")
        let imported = try LocalPDFImporter.importPDF(from: srcPDF, destinationDirectory: srcAssetsDir)
        let asset = LocalPDFImporter.makeLibraryAsset(from: imported, folderName: "论文集")

        let srcDB = UserDatabaseStore(databaseURL: srcDBURL)
        await srcDB.upsertAsset(asset)
        await srcDB.saveAnnotations(
            documentID: asset.assetID,
            strokes: [
                StrokeRecord(
                    pageIndex: 0,
                    brush: .neutralPen,
                    baseWidth: 2.4,
                    hexColor: "#1E293B",
                    alpha: 1.0,
                    samples: [RawTouchSample(point: PDFPagePoint(x: 90, y: 200), timestamp: 0, force: 0.7)]
                )
            ],
            highlights: [
                TextHighlightAnnotation(
                    documentFingerprint: asset.assetID,
                    pageIndex: 0,
                    normalizedRange: UTF16Range(location: 0, length: 6),
                    snapshotText: "Papers",
                    pageBounds: [PDFPageRect(x: 50, y: 500, width: 60, height: 12)]
                )
            ]
        )
        await srcDB.upsertDictionaryEntry(
            SavedDictionaryEntry(
                wordOrPhrase: "empirical",
                translation: "实证的",
                contextSentence: "Empirical evidence supports this hypothesis.",
                sourceLanguage: "en",
                targetLanguage: "zh-Hans",
                documentFingerprint: asset.assetID,
                pageIndex: 0
            )
        )

        let backupURL = tempDir.appendingPathComponent("full.yuewenbackup.zip")
        let prefs = StoredBackupPreferences(
            engineKindRaw: TranslationEngineKind.openAICompatible.rawValue,
            openAIConfig: OpenAIAPIConfiguration(baseURLString: "https://api.deepseek.com/v1", modelName: "deepseek-chat", providerPresetName: "DeepSeek")
        )

        let (archiveURL, manifest) = try await BackupManager.createBackupArchive(
            database: srcDB,
            assetsDirectory: srcAssetsDir,
            preferences: prefs,
            destinationURL: backupURL
        )
        XCTAssertFalse(manifest.containsCredentials)
        XCTAssertEqual(manifest.assets.count, 1)

        // 1. 篡改验证：篡改 ZIP 中 PDF 的任意 1 个字节后恢复必须被校验拒绝，绝不污染目标库
        let rawArchiveData = try Data(contentsOf: archiveURL)
        var corruptedEntries = try PureZIPArchive.decode(rawArchiveData)
        if var tamperedPDF = corruptedEntries["assets/\(asset.localFileName)"], !tamperedPDF.isEmpty {
            tamperedPDF[tamperedPDF.count - 1] ^= 0xFF
            corruptedEntries["assets/\(asset.localFileName)"] = tamperedPDF
        }
        let tamperedZipURL = tempDir.appendingPathComponent("tampered.yuewenbackup.zip")
        let ordered = corruptedEntries.map { (name: $0.key, data: $0.value) }
        try PureZIPArchive.encode(entries: ordered).write(to: tamperedZipURL)

        let dstDB = UserDatabaseStore(databaseURL: dstDBURL)
        do {
            _ = try await BackupManager.restoreBackupArchive(
                from: tamperedZipURL,
                into: dstDB,
                assetsDirectory: dstAssetsDir,
                preRestoreBackupDirectory: preRestoreDir,
                applyPreferences: { _ in }
            )
            XCTFail("篡改校验失败的备份包必须被拒绝")
        } catch BackupError.checksumMismatch {
            // Expected
        }
        let emptyAfterReject = await dstDB.listAssets()
        XCTAssertTrue(emptyAfterReject.isEmpty, "校验失败中止后不得向目标库写入脏数据")

        // 2. 正常完整恢复并验证所有用户资产、偏好与密钥提醒标志
        @MainActor final class PrefsBox { var value: StoredBackupPreferences? }
        let box = PrefsBox()
        let report = try await BackupManager.restoreBackupArchive(
            from: archiveURL,
            into: dstDB,
            assetsDirectory: dstAssetsDir,
            preRestoreBackupDirectory: preRestoreDir,
            applyPreferences: { prefs in box.value = prefs }
        )
        XCTAssertEqual(report.restoredAssetCount, 1)
        XCTAssertEqual(report.restoredStrokeCount, 1)
        XCTAssertEqual(report.restoredHighlightCount, 1)
        XCTAssertEqual(report.restoredDictionaryCount, 1)
        XCTAssertTrue(report.requiresCredentialReentry)
        XCTAssertEqual(box.value?.openAIConfig.modelName, "deepseek-chat")

        let restoredPDFURL = dstAssetsDir.appendingPathComponent(asset.localFileName)
        XCTAssertTrue(LocalPDFImporter.verifyIntegrity(of: restoredPDFURL, expectedSHA256: asset.sha256))
    }
}
