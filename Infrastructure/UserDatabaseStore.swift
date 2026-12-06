import CryptoKit
import Foundation
import SQLite3

private let userDBTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

private final class UserDBHandleBox: @unchecked Sendable {
    var pointer: OpaquePointer?

    init(_ pointer: OpaquePointer?) {
        self.pointer = pointer
    }

    deinit {
        if let pointer {
            sqlite3_close(pointer)
        }
    }
}

public struct StoredBackupPreferences: Codable, Hashable, Sendable {
    public var engineKindRaw: String
    public var openAIConfig: OpenAIAPIConfiguration
    public var targetLanguage: String
    public var sourceLanguageOverride: String
    public var ocrLanguages: [String]
    public var gesturePreferences: PencilGesturePreferences

    public init(
        engineKindRaw: String = TranslationEngineKind.systemAppleTranslation.rawValue,
        openAIConfig: OpenAIAPIConfiguration = OpenAIAPIConfiguration(),
        targetLanguage: String = "zh-Hans",
        sourceLanguageOverride: String = "auto",
        ocrLanguages: [String] = ["en-US", "zh-Hans"],
        gesturePreferences: PencilGesturePreferences = PencilGesturePreferences()
    ) {
        self.engineKindRaw = engineKindRaw
        self.openAIConfig = openAIConfig
        self.targetLanguage = targetLanguage
        self.sourceLanguageOverride = sourceLanguageOverride
        self.ocrLanguages = ocrLanguages
        self.gesturePreferences = gesturePreferences
    }
}

public struct DatabaseBackupPayload: Codable, Sendable {
    public let schemaVersion: Int
    public let strokeFormatVersion: Int
    public let assets: [LibraryAssetRecord]
    public let strokes: [StrokeRecordWithDoc]
    public let highlights: [TextHighlightAnnotation]
    public let ocrCorrections: [OCRPageCorrection]
    public let dictionaryEntries: [SavedDictionaryEntry]
    public let preferences: StoredBackupPreferences

    public init(
        schemaVersion: Int,
        strokeFormatVersion: Int,
        assets: [LibraryAssetRecord],
        strokes: [StrokeRecordWithDoc],
        highlights: [TextHighlightAnnotation],
        ocrCorrections: [OCRPageCorrection],
        dictionaryEntries: [SavedDictionaryEntry],
        preferences: StoredBackupPreferences
    ) {
        self.schemaVersion = schemaVersion
        self.strokeFormatVersion = strokeFormatVersion
        self.assets = assets
        self.strokes = strokes
        self.highlights = highlights
        self.ocrCorrections = ocrCorrections
        self.dictionaryEntries = dictionaryEntries
        self.preferences = preferences
    }
}

public struct StrokeRecordWithDoc: Codable, Hashable, Sendable {
    public let documentFingerprint: String
    public let stroke: StrokeRecord

    public init(documentFingerprint: String, stroke: StrokeRecord) {
        self.documentFingerprint = documentFingerprint
        self.stroke = stroke
    }
}

/// 统一本地用户数据 SQLite 持久化层（第 7 章）：
/// 严格区分于临时翻译缓存 `TranslationCacheStore`，承载资料库元数据、非破坏式手写笔迹、
/// 文本锚点高亮、OCR 页级手工纠正与个人词典；支持显式 Schema 版本迁移与原子事务恢复。
public actor UserDatabaseStore: DictionaryPersisting {
    public static let currentSchemaVersion: Int = 2
    public static let currentStrokeFormatVersion: Int = 2

    public let databaseURL: URL
    private let handleBox: UserDBHandleBox
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public init(databaseURL: URL? = nil, preMigrationSnapshotDirectory: URL? = nil) {
        let resolvedURL: URL
        if let databaseURL {
            resolvedURL = databaseURL
        } else {
            let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory())
            let folder = support.appendingPathComponent("YuewenData", isDirectory: true)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            resolvedURL = folder.appendingPathComponent("yuewen_user_data.sqlite")
        }
        self.databaseURL = resolvedURL

        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        self.encoder = enc

        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        self.decoder = dec

        var handle: OpaquePointer?
        if sqlite3_open_v2(resolvedURL.path, &handle, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK {
            sqlite3_exec(handle, "PRAGMA journal_mode = WAL; PRAGMA synchronous = FULL;", nil, nil, nil)
            let box = UserDBHandleBox(handle)
            self.handleBox = box
            Self.initializeAndMigrate(db: handle, dbURL: resolvedURL, preMigrationDir: preMigrationSnapshotDirectory)
        } else {
            if let handle { sqlite3_close(handle) }
            self.handleBox = UserDBHandleBox(nil)
        }
    }

    public func readSchemaVersion() -> Int {
        guard let db = handleBox.pointer else { return 0 }
        return Self.queryUserVersion(db: db)
    }

    // MARK: - Library Assets (资料库 + 阅读位置)

    public func listAssets() -> [LibraryAssetRecord] {
        guard let db = handleBox.pointer else { return [] }
        let sql = """
        SELECT asset_id, display_name, folder_name, local_file_name, page_count,
               file_size_bytes, sha256, imported_at, last_opened_at, last_read_page,
               last_zoom_scale, bookmarks_json
        FROM library_assets
        ORDER BY last_opened_at DESC;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }

        var results: [LibraryAssetRecord] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let assetID = colString(stmt, 0)
            let displayName = colString(stmt, 1)
            let folderName = colString(stmt, 2)
            let localFileName = colString(stmt, 3)
            let pageCount = Int(sqlite3_column_int(stmt, 4))
            let size = sqlite3_column_int64(stmt, 5)
            let sha256 = colString(stmt, 6)
            let importedAt = Date(timeIntervalSince1970: sqlite3_column_double(stmt, 7))
            let lastOpenedAt = Date(timeIntervalSince1970: sqlite3_column_double(stmt, 8))
            let lastReadPage = Int(sqlite3_column_int(stmt, 9))
            let lastZoomScale = sqlite3_column_double(stmt, 10)
            let bookmarks: [Int]
            if let blob = sqlite3_column_blob(stmt, 11) {
                let len = Int(sqlite3_column_bytes(stmt, 11))
                let data = Data(bytes: blob, count: len)
                bookmarks = (try? decoder.decode([Int].self, from: data)) ?? []
            } else {
                bookmarks = []
            }
            results.append(
                LibraryAssetRecord(
                    assetID: assetID,
                    displayName: displayName,
                    folderName: folderName,
                    localFileName: localFileName,
                    pageCount: pageCount,
                    fileSizeBytes: size,
                    sha256: sha256,
                    importedAt: importedAt,
                    lastOpenedAt: lastOpenedAt,
                    lastReadPage: lastReadPage,
                    lastZoomScale: lastZoomScale,
                    bookmarks: bookmarks
                )
            )
        }
        return results
    }

    public func upsertAsset(_ asset: LibraryAssetRecord) {
        guard let db = handleBox.pointer else { return }
        let bookmarksData = (try? encoder.encode(asset.bookmarks)) ?? Data("[]".utf8)
        let sql = """
        INSERT INTO library_assets (
            asset_id, display_name, folder_name, local_file_name, page_count,
            file_size_bytes, sha256, imported_at, last_opened_at, last_read_page,
            last_zoom_scale, bookmarks_json
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(asset_id) DO UPDATE SET
            display_name = excluded.display_name,
            folder_name = excluded.folder_name,
            local_file_name = excluded.local_file_name,
            page_count = excluded.page_count,
            file_size_bytes = excluded.file_size_bytes,
            sha256 = excluded.sha256,
            last_opened_at = excluded.last_opened_at,
            last_read_page = excluded.last_read_page,
            last_zoom_scale = excluded.last_zoom_scale,
            bookmarks_json = excluded.bookmarks_json;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }

        sqlite3_bind_text(stmt, 1, asset.assetID, -1, userDBTransient)
        sqlite3_bind_text(stmt, 2, asset.displayName, -1, userDBTransient)
        sqlite3_bind_text(stmt, 3, asset.folderName, -1, userDBTransient)
        sqlite3_bind_text(stmt, 4, asset.localFileName, -1, userDBTransient)
        sqlite3_bind_int(stmt, 5, Int32(asset.pageCount))
        sqlite3_bind_int64(stmt, 6, asset.fileSizeBytes)
        sqlite3_bind_text(stmt, 7, asset.sha256, -1, userDBTransient)
        sqlite3_bind_double(stmt, 8, asset.importedAt.timeIntervalSince1970)
        sqlite3_bind_double(stmt, 9, asset.lastOpenedAt.timeIntervalSince1970)
        sqlite3_bind_int(stmt, 10, Int32(asset.lastReadPage))
        sqlite3_bind_double(stmt, 11, asset.lastZoomScale)
        _ = bookmarksData.withUnsafeBytes { ptr in
            sqlite3_bind_blob(stmt, 12, ptr.baseAddress, Int32(bookmarksData.count), userDBTransient)
        }
        sqlite3_step(stmt)
    }

    public func updateReadingState(assetID: String, page: Int, zoomScale: Double, bookmarks: [Int]) {
        guard let db = handleBox.pointer else { return }
        let bookmarksData = (try? encoder.encode(bookmarks)) ?? Data("[]".utf8)
        let sql = """
        UPDATE library_assets
        SET last_opened_at = ?, last_read_page = ?, last_zoom_scale = ?, bookmarks_json = ?
        WHERE asset_id = ?;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_double(stmt, 1, Date().timeIntervalSince1970)
        sqlite3_bind_int(stmt, 2, Int32(page))
        sqlite3_bind_double(stmt, 3, zoomScale)
        _ = bookmarksData.withUnsafeBytes { ptr in
            sqlite3_bind_blob(stmt, 4, ptr.baseAddress, Int32(bookmarksData.count), userDBTransient)
        }
        sqlite3_bind_text(stmt, 5, assetID, -1, userDBTransient)
        sqlite3_step(stmt)
    }

    public func deleteAsset(assetID: String) {
        guard let db = handleBox.pointer else { return }
        let sql = "DELETE FROM library_assets WHERE asset_id = ?;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, assetID, -1, userDBTransient)
        sqlite3_step(stmt)
    }

    // MARK: - Strokes & Highlights (非破坏式批注持久化)

    public func loadStrokes(forDocumentID docID: String) -> [StrokeRecord] {
        guard let db = handleBox.pointer else { return [] }
        let sql = "SELECT payload_json FROM strokes_table WHERE document_id = ? ORDER BY sort_order ASC;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, docID, -1, userDBTransient)

        var items: [StrokeRecord] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let bytes = sqlite3_column_blob(stmt, 0) {
                let len = Int(sqlite3_column_bytes(stmt, 0))
                let data = Data(bytes: bytes, count: len)
                if let stroke = try? decoder.decode(StrokeRecord.self, from: data) {
                    items.append(stroke)
                }
            }
        }
        return items
    }

    public func loadHighlights(forDocumentID docID: String) -> [TextHighlightAnnotation] {
        guard let db = handleBox.pointer else { return [] }
        let sql = "SELECT payload_json FROM highlights_table WHERE document_id = ? ORDER BY updated_at ASC;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, docID, -1, userDBTransient)

        var items: [TextHighlightAnnotation] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let bytes = sqlite3_column_blob(stmt, 0) {
                let len = Int(sqlite3_column_bytes(stmt, 0))
                let data = Data(bytes: bytes, count: len)
                if let item = try? decoder.decode(TextHighlightAnnotation.self, from: data) {
                    items.append(item)
                }
            }
        }
        return items
    }

    public func saveAnnotations(documentID: String, strokes: [StrokeRecord], highlights: [TextHighlightAnnotation]) {
        guard let db = handleBox.pointer, !documentID.isEmpty else { return }
        sqlite3_exec(db, "BEGIN IMMEDIATE TRANSACTION;", nil, nil, nil)
        let ok = writeAnnotationsInsideTransaction(db: db, documentID: documentID, strokes: strokes, highlights: highlights)
        sqlite3_exec(db, ok ? "COMMIT;" : "ROLLBACK;", nil, nil, nil)
    }

    // MARK: - OCR Page Corrections (第 10.3 节)

    public func saveOCRCorrection(_ correction: OCRPageCorrection) {
        guard let db = handleBox.pointer else { return }
        let key = "\(correction.documentFingerprint)#\(correction.pageIndex)"
        let sql = """
        INSERT INTO ocr_corrections_table (doc_page_key, document_id, page_index, corrected_text, updated_at)
        VALUES (?, ?, ?, ?, ?)
        ON CONFLICT(doc_page_key) DO UPDATE SET
            corrected_text = excluded.corrected_text,
            updated_at = excluded.updated_at;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, key, -1, userDBTransient)
        sqlite3_bind_text(stmt, 2, correction.documentFingerprint, -1, userDBTransient)
        sqlite3_bind_int(stmt, 3, Int32(correction.pageIndex))
        sqlite3_bind_text(stmt, 4, correction.correctedText, -1, userDBTransient)
        sqlite3_bind_double(stmt, 5, correction.updatedAt.timeIntervalSince1970)
        sqlite3_step(stmt)
    }

    public func loadOCRCorrections(forDocumentID docID: String) -> [Int: OCRPageCorrection] {
        guard let db = handleBox.pointer else { return [:] }
        let sql = "SELECT page_index, corrected_text, updated_at FROM ocr_corrections_table WHERE document_id = ?;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [:] }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, docID, -1, userDBTransient)

        var map: [Int: OCRPageCorrection] = [:]
        while sqlite3_step(stmt) == SQLITE_ROW {
            let pIdx = Int(sqlite3_column_int(stmt, 0))
            let txt = colString(stmt, 1)
            let dt = Date(timeIntervalSince1970: sqlite3_column_double(stmt, 2))
            map[pIdx] = OCRPageCorrection(documentFingerprint: docID, pageIndex: pIdx, correctedText: txt, updatedAt: dt)
        }
        return map
    }

    // MARK: - Personal Dictionary (第 9.10 节独立保存用户资产)

    public func loadDictionaryEntries() async -> [SavedDictionaryEntry] {
        guard let db = handleBox.pointer else { return [] }
        let sql = """
        SELECT entry_id, word_or_phrase, translation, context_sentence, source_language,
               target_language, document_fingerprint, page_index, note, saved_at
        FROM personal_dictionary
        ORDER BY saved_at DESC;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }

        var list: [SavedDictionaryEntry] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let id = UUID(uuidString: colString(stmt, 0)) ?? UUID()
            let word = colString(stmt, 1)
            let trans = colString(stmt, 2)
            let ctx = colString(stmt, 3)
            let src = colString(stmt, 4)
            let dst = colString(stmt, 5)
            let fp = colString(stmt, 6)
            let pageIdx = Int(sqlite3_column_int(stmt, 7))
            let noteStr: String? = sqlite3_column_type(stmt, 8) == SQLITE_NULL ? nil : colString(stmt, 8)
            let savedAt = Date(timeIntervalSince1970: sqlite3_column_double(stmt, 9))
            list.append(
                SavedDictionaryEntry(
                    id: id,
                    wordOrPhrase: word,
                    translation: trans,
                    contextSentence: ctx,
                    sourceLanguage: src,
                    targetLanguage: dst,
                    documentFingerprint: fp,
                    pageIndex: pageIdx,
                    note: noteStr,
                    savedAt: savedAt
                )
            )
        }
        return list
    }

    public func upsertDictionaryEntry(_ entry: SavedDictionaryEntry) async {
        guard let db = handleBox.pointer else { return }
        upsertDictionaryRow(db: db, entry: entry)
    }

    public func deleteDictionaryEntry(id: UUID) async {
        guard let db = handleBox.pointer else { return }
        let sql = "DELETE FROM personal_dictionary WHERE entry_id = ?;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, id.uuidString, -1, userDBTransient)
        sqlite3_step(stmt)
    }

    // MARK: - Snapshot & Transactional Restore

    public func exportSnapshot(preferences: StoredBackupPreferences) async -> DatabaseBackupPayload {
        let assets = listAssets()
        let dict = await loadDictionaryEntries()

        var allStrokes: [StrokeRecordWithDoc] = []
        var allHighlights: [TextHighlightAnnotation] = []
        var allCorrections: [OCRPageCorrection] = []

        if let db = handleBox.pointer {
            var sStmt: OpaquePointer?
            if sqlite3_prepare_v2(db, "SELECT document_id, payload_json FROM strokes_table ORDER BY document_id, sort_order ASC;", -1, &sStmt, nil) == SQLITE_OK {
                while sqlite3_step(sStmt) == SQLITE_ROW {
                    let docID = colString(sStmt, 0)
                    if let bytes = sqlite3_column_blob(sStmt, 1) {
                        let data = Data(bytes: bytes, count: Int(sqlite3_column_bytes(sStmt, 1)))
                        if let stroke = try? decoder.decode(StrokeRecord.self, from: data) {
                            allStrokes.append(StrokeRecordWithDoc(documentFingerprint: docID, stroke: stroke))
                        }
                    }
                }
                sqlite3_finalize(sStmt)
            }

            var hStmt: OpaquePointer?
            if sqlite3_prepare_v2(db, "SELECT payload_json FROM highlights_table ORDER BY updated_at ASC;", -1, &hStmt, nil) == SQLITE_OK {
                while sqlite3_step(hStmt) == SQLITE_ROW {
                    if let bytes = sqlite3_column_blob(hStmt, 0) {
                        let data = Data(bytes: bytes, count: Int(sqlite3_column_bytes(hStmt, 0)))
                        if let hl = try? decoder.decode(TextHighlightAnnotation.self, from: data) {
                            allHighlights.append(hl)
                        }
                    }
                }
                sqlite3_finalize(hStmt)
            }

            var cStmt: OpaquePointer?
            if sqlite3_prepare_v2(db, "SELECT document_id, page_index, corrected_text, updated_at FROM ocr_corrections_table;", -1, &cStmt, nil) == SQLITE_OK {
                while sqlite3_step(cStmt) == SQLITE_ROW {
                    allCorrections.append(
                        OCRPageCorrection(
                            documentFingerprint: colString(cStmt, 0),
                            pageIndex: Int(sqlite3_column_int(cStmt, 1)),
                            correctedText: colString(cStmt, 2),
                            updatedAt: Date(timeIntervalSince1970: sqlite3_column_double(cStmt, 3))
                        )
                    )
                }
                sqlite3_finalize(cStmt)
            }
        }

        return DatabaseBackupPayload(
            schemaVersion: Self.currentSchemaVersion,
            strokeFormatVersion: Self.currentStrokeFormatVersion,
            assets: assets,
            strokes: allStrokes,
            highlights: allHighlights,
            ocrCorrections: allCorrections,
            dictionaryEntries: dict,
            preferences: preferences
        )
    }

    @discardableResult
    public func replaceAllFromBackup(_ payload: DatabaseBackupPayload) -> Bool {
        guard let db = handleBox.pointer else { return false }
        guard sqlite3_exec(db, "BEGIN IMMEDIATE TRANSACTION;", nil, nil, nil) == SQLITE_OK else { return false }

        let clearSQL = """
        DELETE FROM library_assets;
        DELETE FROM strokes_table;
        DELETE FROM highlights_table;
        DELETE FROM ocr_corrections_table;
        DELETE FROM personal_dictionary;
        """
        guard sqlite3_exec(db, clearSQL, nil, nil, nil) == SQLITE_OK else {
            sqlite3_exec(db, "ROLLBACK;", nil, nil, nil)
            return false
        }

        for asset in payload.assets {
            upsertAsset(asset)
        }

        let strokesByDoc = Dictionary(grouping: payload.strokes, by: \.documentFingerprint)
        let highlightsByDoc = Dictionary(grouping: payload.highlights, by: \.documentFingerprint)
        let allDocIDs = Set(strokesByDoc.keys).union(highlightsByDoc.keys)
        for docID in allDocIDs {
            let strokes = strokesByDoc[docID]?.map(\.stroke) ?? []
            let highlights = highlightsByDoc[docID] ?? []
            if !writeAnnotationsInsideTransaction(db: db, documentID: docID, strokes: strokes, highlights: highlights) {
                sqlite3_exec(db, "ROLLBACK;", nil, nil, nil)
                return false
            }
        }

        for corr in payload.ocrCorrections {
            saveOCRCorrection(corr)
        }

        for entry in payload.dictionaryEntries {
            upsertDictionaryRow(db: db, entry: entry)
        }

        sqlite3_exec(db, "PRAGMA user_version = \(Self.currentSchemaVersion);", nil, nil, nil)
        return sqlite3_exec(db, "COMMIT;", nil, nil, nil) == SQLITE_OK
    }

    // MARK: - Private SQLite Helpers & Schema Migration

    private func writeAnnotationsInsideTransaction(
        db: OpaquePointer,
        documentID: String,
        strokes: [StrokeRecord],
        highlights: [TextHighlightAnnotation]
    ) -> Bool {
        do {
            var delS: OpaquePointer?
            guard sqlite3_prepare_v2(db, "DELETE FROM strokes_table WHERE document_id = ?;", -1, &delS, nil) == SQLITE_OK else { return false }
            sqlite3_bind_text(delS, 1, documentID, -1, userDBTransient)
            let sDelRes = sqlite3_step(delS)
            sqlite3_finalize(delS)
            guard sDelRes == SQLITE_DONE else { return false }

            let insertStrokeSQL = """
            INSERT INTO strokes_table (stroke_id, document_id, page_index, sort_order, format_version, payload_json, updated_at)
            VALUES (?, ?, ?, ?, ?, ?, ?);
            """
            let now = Date().timeIntervalSince1970
            for (idx, stroke) in strokes.enumerated() {
                let data = try encoder.encode(stroke)
                var stmt: OpaquePointer?
                guard sqlite3_prepare_v2(db, insertStrokeSQL, -1, &stmt, nil) == SQLITE_OK else { return false }
                sqlite3_bind_text(stmt, 1, stroke.id.uuidString, -1, userDBTransient)
                sqlite3_bind_text(stmt, 2, documentID, -1, userDBTransient)
                sqlite3_bind_int(stmt, 3, Int32(stroke.pageIndex))
                sqlite3_bind_int(stmt, 4, Int32(idx))
                sqlite3_bind_int(stmt, 5, Int32(Self.currentStrokeFormatVersion))
                _ = data.withUnsafeBytes { ptr in
                    sqlite3_bind_blob(stmt, 6, ptr.baseAddress, Int32(data.count), userDBTransient)
                }
                sqlite3_bind_double(stmt, 7, now)
                let step = sqlite3_step(stmt)
                sqlite3_finalize(stmt)
                guard step == SQLITE_DONE else { return false }
            }

            var delH: OpaquePointer?
            guard sqlite3_prepare_v2(db, "DELETE FROM highlights_table WHERE document_id = ?;", -1, &delH, nil) == SQLITE_OK else { return false }
            sqlite3_bind_text(delH, 1, documentID, -1, userDBTransient)
            let hDelRes = sqlite3_step(delH)
            sqlite3_finalize(delH)
            guard hDelRes == SQLITE_DONE else { return false }

            let insertHLSQL = """
            INSERT INTO highlights_table (highlight_id, document_id, page_index, payload_json, updated_at)
            VALUES (?, ?, ?, ?, ?);
            """
            for hl in highlights {
                let data = try encoder.encode(hl)
                var stmt: OpaquePointer?
                guard sqlite3_prepare_v2(db, insertHLSQL, -1, &stmt, nil) == SQLITE_OK else { return false }
                sqlite3_bind_text(stmt, 1, hl.id.uuidString, -1, userDBTransient)
                sqlite3_bind_text(stmt, 2, documentID, -1, userDBTransient)
                sqlite3_bind_int(stmt, 3, Int32(hl.pageIndex))
                _ = data.withUnsafeBytes { ptr in
                    sqlite3_bind_blob(stmt, 4, ptr.baseAddress, Int32(data.count), userDBTransient)
                }
                sqlite3_bind_double(stmt, 5, hl.createdAt.timeIntervalSince1970)
                let step = sqlite3_step(stmt)
                sqlite3_finalize(stmt)
                guard step == SQLITE_DONE else { return false }
            }
            return true
        } catch {
            return false
        }
    }

    private func upsertDictionaryRow(db: OpaquePointer, entry: SavedDictionaryEntry) {
        let sql = """
        INSERT INTO personal_dictionary (
            entry_id, word_or_phrase, translation, context_sentence, source_language,
            target_language, document_fingerprint, page_index, note, saved_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(entry_id) DO UPDATE SET
            word_or_phrase = excluded.word_or_phrase,
            translation = excluded.translation,
            context_sentence = excluded.context_sentence,
            source_language = excluded.source_language,
            target_language = excluded.target_language,
            note = excluded.note;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, entry.id.uuidString, -1, userDBTransient)
        sqlite3_bind_text(stmt, 2, entry.wordOrPhrase, -1, userDBTransient)
        sqlite3_bind_text(stmt, 3, entry.translation, -1, userDBTransient)
        sqlite3_bind_text(stmt, 4, entry.contextSentence, -1, userDBTransient)
        sqlite3_bind_text(stmt, 5, entry.sourceLanguage, -1, userDBTransient)
        sqlite3_bind_text(stmt, 6, entry.targetLanguage, -1, userDBTransient)
        sqlite3_bind_text(stmt, 7, entry.documentFingerprint, -1, userDBTransient)
        sqlite3_bind_int(stmt, 8, Int32(entry.pageIndex))
        if let note = entry.note {
            sqlite3_bind_text(stmt, 9, note, -1, userDBTransient)
        } else {
            sqlite3_bind_null(stmt, 9)
        }
        sqlite3_bind_double(stmt, 10, entry.savedAt.timeIntervalSince1970)
        sqlite3_step(stmt)
    }

    private func colString(_ stmt: OpaquePointer?, _ idx: Int32) -> String {
        guard let cStr = sqlite3_column_text(stmt, idx) else { return "" }
        return String(cString: cStr)
    }

    private static func queryUserVersion(db: OpaquePointer) -> Int {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "PRAGMA user_version;", -1, &stmt, nil) == SQLITE_OK else { return 0 }
        defer { sqlite3_finalize(stmt) }
        return sqlite3_step(stmt) == SQLITE_ROW ? Int(sqlite3_column_int(stmt, 0)) : 0
    }

    private static func initializeAndMigrate(db: OpaquePointer?, dbURL: URL, preMigrationDir: URL?) {
        guard let db else { return }
        let existingVersion = queryUserVersion(db: db)

        // 若从旧非零版本升级，遵循第 7.6 节在迁移前保留旧数据库文件安全副本
        if existingVersion > 0 && existingVersion < currentSchemaVersion {
            let backupFolder = preMigrationDir ?? dbURL.deletingLastPathComponent().appendingPathComponent("PreMigrationBackups", isDirectory: true)
            try? FileManager.default.createDirectory(at: backupFolder, withIntermediateDirectories: true)
            let snapURL = backupFolder.appendingPathComponent("user_data_v\(existingVersion)_\(Int(Date().timeIntervalSince1970)).sqlite")
            try? FileManager.default.copyItem(at: dbURL, to: snapURL)
        }

        let schemaV1SQL = """
        CREATE TABLE IF NOT EXISTS library_assets (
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
        CREATE TABLE IF NOT EXISTS strokes_table (
            stroke_id TEXT PRIMARY KEY NOT NULL,
            document_id TEXT NOT NULL,
            page_index INTEGER NOT NULL,
            sort_order INTEGER NOT NULL,
            format_version INTEGER NOT NULL DEFAULT 2,
            payload_json BLOB NOT NULL,
            updated_at REAL NOT NULL
        );
        CREATE INDEX IF NOT EXISTS idx_strokes_doc ON strokes_table(document_id, page_index);
        CREATE TABLE IF NOT EXISTS highlights_table (
            highlight_id TEXT PRIMARY KEY NOT NULL,
            document_id TEXT NOT NULL,
            page_index INTEGER NOT NULL,
            payload_json BLOB NOT NULL,
            updated_at REAL NOT NULL
        );
        CREATE INDEX IF NOT EXISTS idx_highlights_doc ON highlights_table(document_id, page_index);
        CREATE TABLE IF NOT EXISTS ocr_corrections_table (
            doc_page_key TEXT PRIMARY KEY NOT NULL,
            document_id TEXT NOT NULL,
            page_index INTEGER NOT NULL,
            corrected_text TEXT NOT NULL,
            updated_at REAL NOT NULL
        );
        CREATE TABLE IF NOT EXISTS personal_dictionary (
            entry_id TEXT PRIMARY KEY NOT NULL,
            word_or_phrase TEXT NOT NULL,
            translation TEXT NOT NULL,
            context_sentence TEXT NOT NULL,
            source_language TEXT NOT NULL,
            target_language TEXT NOT NULL,
            document_fingerprint TEXT NOT NULL,
            page_index INTEGER NOT NULL,
            note TEXT,
            saved_at REAL NOT NULL
        );
        """
        sqlite3_exec(db, schemaV1SQL, nil, nil, nil)

        // V1 -> V2 迁移示例：确保 note 与 format_version 列存在（安全忽略已存在列）
        if existingVersion == 1 {
            sqlite3_exec(db, "ALTER TABLE personal_dictionary ADD COLUMN note TEXT;", nil, nil, nil)
            sqlite3_exec(db, "ALTER TABLE strokes_table ADD COLUMN format_version INTEGER NOT NULL DEFAULT 2;", nil, nil, nil)
        }

        sqlite3_exec(db, "PRAGMA user_version = \(currentSchemaVersion);", nil, nil, nil)
    }
}
