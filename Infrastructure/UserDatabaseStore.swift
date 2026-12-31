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
    public var backdropPresetRaw: String
    public var customBackdropFileName: String?
    public var backdropFrostDensity: Double
    public var rainIntensity: Double
    public var palettePresetRaw: String
    public var carvedMotifRaw: String
    public var readerBackdropPresetRaw: String
    public var readerCustomBackdropFileName: String?
    public var readerBackdropFrostDensity: Double
    public var readerPalettePresetRaw: String
    public var activeDictionaryPackRaw: String

    enum CodingKeys: String, CodingKey {
        case engineKindRaw, openAIConfig, targetLanguage, sourceLanguageOverride
        case ocrLanguages, gesturePreferences
        case backdropPresetRaw, customBackdropFileName, backdropFrostDensity, rainIntensity
        case palettePresetRaw, carvedMotifRaw
        case readerBackdropPresetRaw, readerCustomBackdropFileName, readerBackdropFrostDensity, readerPalettePresetRaw
        case activeDictionaryPackRaw
    }

    public init(
        engineKindRaw: String = TranslationEngineKind.systemAppleTranslation.rawValue,
        openAIConfig: OpenAIAPIConfiguration = OpenAIAPIConfiguration(),
        targetLanguage: String = "zh-Hans",
        sourceLanguageOverride: String = "auto",
        ocrLanguages: [String] = ["en-US", "zh-Hans"],
        gesturePreferences: PencilGesturePreferences = PencilGesturePreferences(),
        backdropPresetRaw: String = BackdropPreset.deepNordicGlass.rawValue,
        customBackdropFileName: String? = nil,
        backdropFrostDensity: Double = 0.72,
        rainIntensity: Double = 0.78,
        palettePresetRaw: String = YuewenPalettePreset.emeraldApricot.rawValue,
        carvedMotifRaw: String = CarvedMotifKind.sunflower.rawValue,
        readerBackdropPresetRaw: String = BackdropPreset.deepNordicGlass.rawValue,
        readerCustomBackdropFileName: String? = nil,
        readerBackdropFrostDensity: Double = 0.72,
        readerPalettePresetRaw: String = YuewenPalettePreset.emeraldApricot.rawValue,
        activeDictionaryPackRaw: String = DictionaryPackKind.general.rawValue
    ) {
        self.engineKindRaw = engineKindRaw
        self.openAIConfig = openAIConfig
        self.targetLanguage = targetLanguage
        self.sourceLanguageOverride = sourceLanguageOverride
        self.ocrLanguages = ocrLanguages
        self.gesturePreferences = gesturePreferences
        self.backdropPresetRaw = backdropPresetRaw
        self.customBackdropFileName = customBackdropFileName
        self.backdropFrostDensity = backdropFrostDensity
        self.rainIntensity = rainIntensity
        self.palettePresetRaw = palettePresetRaw
        self.carvedMotifRaw = carvedMotifRaw
        self.readerBackdropPresetRaw = readerBackdropPresetRaw
        self.readerCustomBackdropFileName = readerCustomBackdropFileName
        self.readerBackdropFrostDensity = readerBackdropFrostDensity
        self.readerPalettePresetRaw = readerPalettePresetRaw
        self.activeDictionaryPackRaw = activeDictionaryPackRaw
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        engineKindRaw = try c.decodeIfPresent(String.self, forKey: .engineKindRaw)
            ?? TranslationEngineKind.systemAppleTranslation.rawValue
        openAIConfig = try c.decodeIfPresent(OpenAIAPIConfiguration.self, forKey: .openAIConfig)
            ?? OpenAIAPIConfiguration()
        targetLanguage = try c.decodeIfPresent(String.self, forKey: .targetLanguage) ?? "zh-Hans"
        sourceLanguageOverride = try c.decodeIfPresent(String.self, forKey: .sourceLanguageOverride) ?? "auto"
        ocrLanguages = try c.decodeIfPresent([String].self, forKey: .ocrLanguages) ?? ["en-US", "zh-Hans"]
        gesturePreferences = try c.decodeIfPresent(PencilGesturePreferences.self, forKey: .gesturePreferences)
            ?? PencilGesturePreferences()
        backdropPresetRaw = try c.decodeIfPresent(String.self, forKey: .backdropPresetRaw)
            ?? BackdropPreset.deepNordicGlass.rawValue
        customBackdropFileName = try c.decodeIfPresent(String.self, forKey: .customBackdropFileName)
        backdropFrostDensity = try c.decodeIfPresent(Double.self, forKey: .backdropFrostDensity) ?? 0.72
        rainIntensity = try c.decodeIfPresent(Double.self, forKey: .rainIntensity) ?? 0.78
        palettePresetRaw = try c.decodeIfPresent(String.self, forKey: .palettePresetRaw)
            ?? YuewenPalettePreset.emeraldApricot.rawValue
        carvedMotifRaw = try c.decodeIfPresent(String.self, forKey: .carvedMotifRaw)
            ?? CarvedMotifKind.sunflower.rawValue
        readerBackdropPresetRaw = try c.decodeIfPresent(String.self, forKey: .readerBackdropPresetRaw)
            ?? backdropPresetRaw
        readerCustomBackdropFileName = try c.decodeIfPresent(String.self, forKey: .readerCustomBackdropFileName)
        readerBackdropFrostDensity = try c.decodeIfPresent(Double.self, forKey: .readerBackdropFrostDensity)
            ?? backdropFrostDensity
        readerPalettePresetRaw = try c.decodeIfPresent(String.self, forKey: .readerPalettePresetRaw)
            ?? palettePresetRaw
        activeDictionaryPackRaw = try c.decodeIfPresent(String.self, forKey: .activeDictionaryPackRaw)
            ?? DictionaryPackKind.general.rawValue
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
    public let knowledgeNodes: [KnowledgeNodeRecord]
    public let knowledgeRelations: [KnowledgeRelationRecord]
    public let memoryCards: [MemoryCardRecord]
    public let reviewLogs: [ReviewTrainingLogRecord]
    public let occlusions: [FreeOcclusionMask]
    public let vocabFSRSStates: [String: FSRSCardState]
    public let fsrsParameters: FSRSParameters?
    public let paretoPresetRaw: String?
    public let deckPolicies: [String: DeckMemoryPolicy]
    public let sspMMCTargetDays: Double?
    public let implicitLedger: [ImplicitReviewLedgerEntry]

    enum CodingKeys: String, CodingKey {
        case schemaVersion, strokeFormatVersion, assets, strokes, highlights, ocrCorrections
        case dictionaryEntries, preferences, knowledgeNodes, knowledgeRelations
        case memoryCards, reviewLogs, occlusions
        case vocabFSRSStates, fsrsParameters, paretoPresetRaw
        case deckPolicies, sspMMCTargetDays, implicitLedger
    }

    public init(
        schemaVersion: Int,
        strokeFormatVersion: Int,
        assets: [LibraryAssetRecord],
        strokes: [StrokeRecordWithDoc],
        highlights: [TextHighlightAnnotation],
        ocrCorrections: [OCRPageCorrection],
        dictionaryEntries: [SavedDictionaryEntry],
        preferences: StoredBackupPreferences,
        knowledgeNodes: [KnowledgeNodeRecord] = [],
        knowledgeRelations: [KnowledgeRelationRecord] = [],
        memoryCards: [MemoryCardRecord] = [],
        reviewLogs: [ReviewTrainingLogRecord] = [],
        occlusions: [FreeOcclusionMask] = [],
        vocabFSRSStates: [String: FSRSCardState] = [:],
        fsrsParameters: FSRSParameters? = nil,
        paretoPresetRaw: String? = nil,
        deckPolicies: [String: DeckMemoryPolicy] = [:],
        sspMMCTargetDays: Double? = nil,
        implicitLedger: [ImplicitReviewLedgerEntry] = []
    ) {
        self.schemaVersion = schemaVersion
        self.strokeFormatVersion = strokeFormatVersion
        self.assets = assets
        self.strokes = strokes
        self.highlights = highlights
        self.ocrCorrections = ocrCorrections
        self.dictionaryEntries = dictionaryEntries
        self.preferences = preferences
        self.knowledgeNodes = knowledgeNodes
        self.knowledgeRelations = knowledgeRelations
        self.memoryCards = memoryCards
        self.reviewLogs = reviewLogs
        self.occlusions = occlusions
        self.vocabFSRSStates = vocabFSRSStates
        self.fsrsParameters = fsrsParameters
        self.paretoPresetRaw = paretoPresetRaw
        self.deckPolicies = deckPolicies
        self.sspMMCTargetDays = sspMMCTargetDays
        self.implicitLedger = implicitLedger
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decode(Int.self, forKey: .schemaVersion)
        strokeFormatVersion = try c.decode(Int.self, forKey: .strokeFormatVersion)
        assets = try c.decode([LibraryAssetRecord].self, forKey: .assets)
        strokes = try c.decode([StrokeRecordWithDoc].self, forKey: .strokes)
        highlights = try c.decode([TextHighlightAnnotation].self, forKey: .highlights)
        ocrCorrections = try c.decode([OCRPageCorrection].self, forKey: .ocrCorrections)
        dictionaryEntries = try c.decode([SavedDictionaryEntry].self, forKey: .dictionaryEntries)
        preferences = try c.decode(StoredBackupPreferences.self, forKey: .preferences)
        knowledgeNodes = try c.decodeIfPresent([KnowledgeNodeRecord].self, forKey: .knowledgeNodes) ?? []
        knowledgeRelations = try c.decodeIfPresent([KnowledgeRelationRecord].self, forKey: .knowledgeRelations) ?? []
        memoryCards = try c.decodeIfPresent([MemoryCardRecord].self, forKey: .memoryCards) ?? []
        reviewLogs = try c.decodeIfPresent([ReviewTrainingLogRecord].self, forKey: .reviewLogs) ?? []
        occlusions = try c.decodeIfPresent([FreeOcclusionMask].self, forKey: .occlusions) ?? []
        vocabFSRSStates = try c.decodeIfPresent([String: FSRSCardState].self, forKey: .vocabFSRSStates) ?? [:]
        fsrsParameters = try c.decodeIfPresent(FSRSParameters.self, forKey: .fsrsParameters)
        paretoPresetRaw = try c.decodeIfPresent(String.self, forKey: .paretoPresetRaw)
        deckPolicies = try c.decodeIfPresent([String: DeckMemoryPolicy].self, forKey: .deckPolicies) ?? [:]
        sspMMCTargetDays = try c.decodeIfPresent(Double.self, forKey: .sspMMCTargetDays)
        implicitLedger = try c.decodeIfPresent([ImplicitReviewLedgerEntry].self, forKey: .implicitLedger) ?? []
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
    public static let currentSchemaVersion: Int = 3
    public static let currentStrokeFormatVersion: Int = 2

    public let databaseURL: URL
    private let handleBox: UserDBHandleBox
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public init(databaseURL: URL? = nil, preMigrationSnapshotDirectory: URL? = nil) {
        let resolvedURL: URL
        if let databaseURL {
            try? FileManager.default.createDirectory(at: databaseURL.deletingLastPathComponent(), withIntermediateDirectories: true)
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

    public func close() {
        guard let pointer = handleBox.pointer else { return }
        sqlite3_wal_checkpoint_v2(pointer, nil, SQLITE_CHECKPOINT_TRUNCATE, nil, nil)
        sqlite3_close(pointer)
        handleBox.pointer = nil
    }

    // MARK: - Library Assets (资料库 + 阅读位置)

    public func listAssets() -> [LibraryAssetRecord] {
        guard let db = handleBox.pointer else { return [] }
        let sql = """
        SELECT asset_id, display_name, folder_name, media_format, local_file_name, page_count,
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
            let mediaFormat = DocumentMediaFormat(rawValue: colString(stmt, 3)) ?? .pdf
            let localFileName = colString(stmt, 4)
            let pageCount = Int(sqlite3_column_int(stmt, 5))
            let size = sqlite3_column_int64(stmt, 6)
            let sha256 = colString(stmt, 7)
            let importedAt = Date(timeIntervalSince1970: sqlite3_column_double(stmt, 8))
            let lastOpenedAt = Date(timeIntervalSince1970: sqlite3_column_double(stmt, 9))
            let lastReadPage = Int(sqlite3_column_int(stmt, 10))
            let lastZoomScale = sqlite3_column_double(stmt, 11)
            let bookmarks: [Int]
            if let blob = sqlite3_column_blob(stmt, 12) {
                let len = Int(sqlite3_column_bytes(stmt, 12))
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
                    mediaFormat: mediaFormat,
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
            asset_id, display_name, folder_name, media_format, local_file_name, page_count,
            file_size_bytes, sha256, imported_at, last_opened_at, last_read_page,
            last_zoom_scale, bookmarks_json
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(asset_id) DO UPDATE SET
            display_name = excluded.display_name,
            folder_name = excluded.folder_name,
            media_format = excluded.media_format,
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
        sqlite3_bind_text(stmt, 4, asset.mediaFormat.rawValue, -1, userDBTransient)
        sqlite3_bind_text(stmt, 5, asset.localFileName, -1, userDBTransient)
        sqlite3_bind_int(stmt, 6, Int32(asset.pageCount))
        sqlite3_bind_int64(stmt, 7, asset.fileSizeBytes)
        sqlite3_bind_text(stmt, 8, asset.sha256, -1, userDBTransient)
        sqlite3_bind_double(stmt, 9, asset.importedAt.timeIntervalSince1970)
        sqlite3_bind_double(stmt, 10, asset.lastOpenedAt.timeIntervalSince1970)
        sqlite3_bind_int(stmt, 11, Int32(asset.lastReadPage))
        sqlite3_bind_double(stmt, 12, asset.lastZoomScale)
        _ = bookmarksData.withUnsafeBytes { ptr in
            sqlite3_bind_blob(stmt, 13, ptr.baseAddress, Int32(bookmarksData.count), userDBTransient)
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

        let nodes = loadKnowledgeNodes()
        let relations = loadKnowledgeRelations()
        let cards = loadMemoryCards()
        let logs = loadReviewLogs()
        let occlusions = loadOcclusions()
        let vocabStates = Dictionary(uniqueKeysWithValues: loadVocabFSRSStates().map { ($0.key.uuidString, $0.value) })
        let fsrsParams = loadFSRSParameters()
        let paretoRaw = loadParetoPresetRaw()
        let deckPolicies = loadDeckPolicies()
        let targetDays = loadSSPMMCTargetDays()
        let implicitLedger = loadImplicitReviewLedger()

        return DatabaseBackupPayload(
            schemaVersion: Self.currentSchemaVersion,
            strokeFormatVersion: Self.currentStrokeFormatVersion,
            assets: assets,
            strokes: allStrokes,
            highlights: allHighlights,
            ocrCorrections: allCorrections,
            dictionaryEntries: dict,
            preferences: preferences,
            knowledgeNodes: nodes,
            knowledgeRelations: relations,
            memoryCards: cards,
            reviewLogs: logs,
            occlusions: occlusions,
            vocabFSRSStates: vocabStates,
            fsrsParameters: fsrsParams,
            paretoPresetRaw: paretoRaw,
            deckPolicies: deckPolicies,
            sspMMCTargetDays: targetDays,
            implicitLedger: implicitLedger
        )
    }

    // MARK: - Knowledge Management Persistence (第 12 章)

    public func loadKnowledgeNodes() -> [KnowledgeNodeRecord] {
        loadJSONTableRows(table: "knowledge_nodes", orderBy: "updated_at DESC", as: KnowledgeNodeRecord.self)
    }

    public func upsertKnowledgeNode(_ node: KnowledgeNodeRecord) {
        guard let db = handleBox.pointer, let data = try? encoder.encode(node) else { return }
        let sql = """
        INSERT INTO knowledge_nodes (node_id, folder_name, updated_at, payload_json)
        VALUES (?, ?, ?, ?)
        ON CONFLICT(node_id) DO UPDATE SET
            folder_name = excluded.folder_name,
            updated_at = excluded.updated_at,
            payload_json = excluded.payload_json;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, node.id.uuidString, -1, userDBTransient)
        sqlite3_bind_text(stmt, 2, node.folderName, -1, userDBTransient)
        sqlite3_bind_double(stmt, 3, node.updatedAt.timeIntervalSince1970)
        _ = data.withUnsafeBytes { ptr in
            sqlite3_bind_blob(stmt, 4, ptr.baseAddress, Int32(data.count), userDBTransient)
        }
        sqlite3_step(stmt)
    }

    public func deleteKnowledgeNode(id: UUID) {
        guard let db = handleBox.pointer else { return }
        deleteRow(db: db, sql: "DELETE FROM knowledge_nodes WHERE node_id = ?;", key: id.uuidString)
        deleteRow(db: db, sql: "DELETE FROM knowledge_relations WHERE from_node_id = ? OR to_node_id = ?;", keys: [id.uuidString, id.uuidString])
    }

    public func loadKnowledgeRelations() -> [KnowledgeRelationRecord] {
        loadJSONTableRows(table: "knowledge_relations", orderBy: "created_at ASC", as: KnowledgeRelationRecord.self)
    }

    public func upsertKnowledgeRelation(_ relation: KnowledgeRelationRecord) {
        guard let db = handleBox.pointer, let data = try? encoder.encode(relation) else { return }
        let sql = """
        INSERT INTO knowledge_relations (relation_id, from_node_id, to_node_id, created_at, payload_json)
        VALUES (?, ?, ?, ?, ?)
        ON CONFLICT(relation_id) DO UPDATE SET
            payload_json = excluded.payload_json;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, relation.id.uuidString, -1, userDBTransient)
        sqlite3_bind_text(stmt, 2, relation.fromNodeID.uuidString, -1, userDBTransient)
        sqlite3_bind_text(stmt, 3, relation.toNodeID.uuidString, -1, userDBTransient)
        sqlite3_bind_double(stmt, 4, relation.createdAt.timeIntervalSince1970)
        _ = data.withUnsafeBytes { ptr in
            sqlite3_bind_blob(stmt, 5, ptr.baseAddress, Int32(data.count), userDBTransient)
        }
        sqlite3_step(stmt)
    }

    public func deleteKnowledgeRelation(id: UUID) {
        guard let db = handleBox.pointer else { return }
        deleteRow(db: db, sql: "DELETE FROM knowledge_relations WHERE relation_id = ?;", key: id.uuidString)
    }

    // MARK: - Memory & FSRS Persistence (第 13 章)

    public func loadMemoryCards() -> [MemoryCardRecord] {
        loadJSONTableRows(table: "memory_cards", orderBy: "due_at ASC", as: MemoryCardRecord.self)
    }

    public func upsertMemoryCard(_ card: MemoryCardRecord) {
        guard let db = handleBox.pointer, let data = try? encoder.encode(card) else { return }
        let sql = """
        INSERT INTO memory_cards (card_id, due_at, updated_at, payload_json)
        VALUES (?, ?, ?, ?)
        ON CONFLICT(card_id) DO UPDATE SET
            due_at = excluded.due_at,
            updated_at = excluded.updated_at,
            payload_json = excluded.payload_json;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, card.id.uuidString, -1, userDBTransient)
        sqlite3_bind_double(stmt, 2, card.fsrsState.dueAt.timeIntervalSince1970)
        sqlite3_bind_double(stmt, 3, card.updatedAt.timeIntervalSince1970)
        _ = data.withUnsafeBytes { ptr in
            sqlite3_bind_blob(stmt, 4, ptr.baseAddress, Int32(data.count), userDBTransient)
        }
        sqlite3_step(stmt)
    }

    public func deleteMemoryCard(id: UUID) {
        guard let db = handleBox.pointer else { return }
        deleteRow(db: db, sql: "DELETE FROM memory_cards WHERE card_id = ?;", key: id.uuidString)
    }

    public func loadReviewLogs() -> [ReviewTrainingLogRecord] {
        loadJSONTableRows(table: "memory_review_logs", orderBy: "reviewed_at DESC", as: ReviewTrainingLogRecord.self)
    }

    public func appendReviewLog(_ log: ReviewTrainingLogRecord) {
        guard let db = handleBox.pointer, let data = try? encoder.encode(log) else { return }
        let sql = """
        INSERT OR IGNORE INTO memory_review_logs (log_id, card_id, reviewed_at, payload_json)
        VALUES (?, ?, ?, ?);
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, log.id.uuidString, -1, userDBTransient)
        sqlite3_bind_text(stmt, 2, log.cardID.uuidString, -1, userDBTransient)
        sqlite3_bind_double(stmt, 3, log.reviewedAt.timeIntervalSince1970)
        _ = data.withUnsafeBytes { ptr in
            sqlite3_bind_blob(stmt, 4, ptr.baseAddress, Int32(data.count), userDBTransient)
        }
        sqlite3_step(stmt)
    }

    public func deleteReviewLog(id: UUID) {
        guard let db = handleBox.pointer else { return }
        deleteRow(db: db, sql: "DELETE FROM memory_review_logs WHERE log_id = ?;", key: id.uuidString)
    }

    public func loadOcclusions() -> [FreeOcclusionMask] {
        loadJSONTableRows(table: "free_occlusions", orderBy: "created_at DESC", as: FreeOcclusionMask.self)
    }

    public func upsertOcclusion(_ mask: FreeOcclusionMask) {
        guard let db = handleBox.pointer, let data = try? encoder.encode(mask) else { return }
        let sql = """
        INSERT INTO free_occlusions (mask_id, document_id, page_index, created_at, payload_json)
        VALUES (?, ?, ?, ?, ?)
        ON CONFLICT(mask_id) DO UPDATE SET
            payload_json = excluded.payload_json;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, mask.id.uuidString, -1, userDBTransient)
        sqlite3_bind_text(stmt, 2, mask.documentFingerprint, -1, userDBTransient)
        sqlite3_bind_int(stmt, 3, Int32(mask.pageIndex))
        sqlite3_bind_double(stmt, 4, mask.createdAt.timeIntervalSince1970)
        _ = data.withUnsafeBytes { ptr in
            sqlite3_bind_blob(stmt, 5, ptr.baseAddress, Int32(data.count), userDBTransient)
        }
        sqlite3_step(stmt)
    }

    public func deleteOcclusion(id: UUID) {
        guard let db = handleBox.pointer else { return }
        deleteRow(db: db, sql: "DELETE FROM free_occlusions WHERE mask_id = ?;", key: id.uuidString)
    }

    // MARK: - Unified Full-Text Search (第 16 章 SQLite FTS5 + 跨模块索引)

    public func searchGlobal(
        query rawQuery: String,
        domains: Set<GlobalSearchDomain> = Set(GlobalSearchDomain.allCases),
        limit: Int = 40
    ) async -> [GlobalSearchHit] {
        let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return [] }
        await rebuildSearchIndexIfSupported()

        var hits: [GlobalSearchHit] = []
        let assets = listAssets()
        let dict = await loadDictionaryEntries()
        let nodes = loadKnowledgeNodes()
        let cards = loadMemoryCards()

        if domains.contains(.library) {
            for asset in assets where asset.displayName.localizedCaseInsensitiveContains(query) || asset.folderName.localizedCaseInsensitiveContains(query) {
                hits.append(
                    GlobalSearchHit(
                        id: "lib_\(asset.assetID)",
                        domain: .library,
                        title: asset.displayName,
                        snippet: "\(asset.mediaFormat.badgeText) · \(asset.folderName) · 第 \(asset.lastReadPage + 1)/\(asset.pageCount) 页",
                        documentFingerprint: asset.assetID,
                        pageIndex: asset.lastReadPage
                    )
                )
            }
        }

        if domains.contains(.dictionary) {
            for entry in dict where entry.wordOrPhrase.localizedCaseInsensitiveContains(query)
                || entry.translation.localizedCaseInsensitiveContains(query)
                || entry.contextSentence.localizedCaseInsensitiveContains(query)
                || (entry.note?.localizedCaseInsensitiveContains(query) ?? false) {
                hits.append(
                    GlobalSearchHit(
                        id: "dict_\(entry.id.uuidString)",
                        domain: .dictionary,
                        title: "\(entry.wordOrPhrase) → \(entry.translation)",
                        snippet: entry.note?.isEmpty == false ? "\(entry.note ?? "") · \(entry.contextSentence)" : entry.contextSentence,
                        documentFingerprint: entry.documentFingerprint,
                        pageIndex: entry.pageIndex
                    )
                )
            }
        }

        if domains.contains(.knowledge) {
            for node in nodes where node.title.localizedCaseInsensitiveContains(query)
                || node.plainTextSummary.localizedCaseInsensitiveContains(query)
                || node.tags.contains(where: { $0.localizedCaseInsensitiveContains(query) }) {
                let firstSnap = node.linkedSnapshots.first
                hits.append(
                    GlobalSearchHit(
                        id: "node_\(node.id.uuidString)",
                        domain: .knowledge,
                        title: node.title,
                        snippet: String(node.plainTextSummary.prefix(120)),
                        documentFingerprint: firstSnap?.documentFingerprint,
                        pageIndex: firstSnap?.pageIndex,
                        knowledgeNodeID: node.id
                    )
                )
            }
        }

        if domains.contains(.memory) {
            for card in cards where card.title.localizedCaseInsensitiveContains(query)
                || card.promptText.localizedCaseInsensitiveContains(query)
                || card.answerText.localizedCaseInsensitiveContains(query) {
                hits.append(
                    GlobalSearchHit(
                        id: "mem_\(card.id.uuidString)",
                        domain: .memory,
                        title: card.title,
                        snippet: "\(card.materialKind.title) · \(card.promptText)",
                        documentFingerprint: card.sourceSnapshot?.documentFingerprint,
                        pageIndex: card.sourceSnapshot?.pageIndex,
                        memoryCardID: card.id
                    )
                )
            }
        }

        if domains.contains(.ocrAnnotation), let db = handleBox.pointer {
            var stmt: OpaquePointer?
            let sql = "SELECT document_id, page_index, corrected_text FROM ocr_corrections_table;"
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                while sqlite3_step(stmt) == SQLITE_ROW {
                    let docID = colString(stmt, 0)
                    let pageIdx = Int(sqlite3_column_int(stmt, 1))
                    let corrected = colString(stmt, 2)
                    if corrected.localizedCaseInsensitiveContains(query) {
                        hits.append(
                            GlobalSearchHit(
                                id: "ocr_\(docID)_\(pageIdx)",
                                domain: .ocrAnnotation,
                                title: "OCR 人工纠错 · 第 \(pageIdx + 1) 页",
                                snippet: String(corrected.prefix(120)),
                                documentFingerprint: docID,
                                pageIndex: pageIdx
                            )
                        )
                    }
                }
                sqlite3_finalize(stmt)
            }
        }

        return Array(hits.prefix(limit))
    }

    private func rebuildSearchIndexIfSupported() async {
        guard let db = handleBox.pointer else { return }
        sqlite3_exec(db, "DELETE FROM search_index_fts;", nil, nil, nil)
    }

    private func loadJSONTableRows<T: Decodable>(table: String, orderBy: String, as type: T.Type) -> [T] {
        guard let db = handleBox.pointer else { return [] }
        let sql = "SELECT payload_json FROM \(table) ORDER BY \(orderBy);"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }
        var items: [T] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let blob = sqlite3_column_blob(stmt, 0) {
                let len = Int(sqlite3_column_bytes(stmt, 0))
                let data = Data(bytes: blob, count: len)
                if let item = try? decoder.decode(T.self, from: data) {
                    items.append(item)
                }
            }
        }
        return items
    }

    private func deleteRow(db: OpaquePointer, sql: String, key: String) {
        deleteRow(db: db, sql: sql, keys: [key])
    }

    private func deleteRow(db: OpaquePointer, sql: String, keys: [String]) {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }
        for (i, k) in keys.enumerated() {
            sqlite3_bind_text(stmt, Int32(i + 1), k, -1, userDBTransient)
        }
        sqlite3_step(stmt)
    }

    // MARK: - Vocab FSRS State, Implicit Ledger & Memory Settings Persistence (P0-3 + M5 SQLite)

    private static let settingKeyFSRSParameters = "fsrs6_parameters"
    private static let settingKeyParetoPreset = "pareto_preset"
    private static let settingKeyDeckPolicies = "deck_policies_v1"
    private static let settingKeySSPMMCTargetDays = "sspmmc_target_days_v1"

    public func loadVocabFSRSStates() -> [UUID: FSRSCardState] {
        guard let db = handleBox.pointer else { return [:] }
        let sql = "SELECT entry_id, payload_json FROM vocab_fsrs_states;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [:] }
        defer { sqlite3_finalize(stmt) }
        var result: [UUID: FSRSCardState] = [:]
        while sqlite3_step(stmt) == SQLITE_ROW {
            let rawID = colString(stmt, 0)
            guard let uid = UUID(uuidString: rawID),
                  let blob = sqlite3_column_blob(stmt, 1) else { continue }
            let data = Data(bytes: blob, count: Int(sqlite3_column_bytes(stmt, 1)))
            if let state = try? decoder.decode(FSRSCardState.self, from: data) {
                result[uid] = state
            }
        }
        return result
    }

    public func upsertVocabFSRSState(_ state: FSRSCardState, for entryID: UUID) {
        guard let db = handleBox.pointer else { return }
        upsertVocabFSRSStateRow(db: db, entryID: entryID, state: state)
    }

    public func upsertVocabFSRSStates(_ states: [UUID: FSRSCardState]) {
        guard !states.isEmpty, let db = handleBox.pointer else { return }
        if states.count == 1, let (uid, state) = states.first {
            upsertVocabFSRSStateRow(db: db, entryID: uid, state: state)
            return
        }
        guard sqlite3_exec(db, "BEGIN IMMEDIATE TRANSACTION;", nil, nil, nil) == SQLITE_OK else {
            for (uid, state) in states {
                upsertVocabFSRSStateRow(db: db, entryID: uid, state: state)
            }
            return
        }
        for (uid, state) in states {
            upsertVocabFSRSStateRow(db: db, entryID: uid, state: state)
        }
        sqlite3_exec(db, "COMMIT;", nil, nil, nil)
    }

    private func upsertVocabFSRSStateRow(db: OpaquePointer, entryID: UUID, state: FSRSCardState) {
        guard let data = try? encoder.encode(state) else { return }
        let sql = """
        INSERT OR REPLACE INTO vocab_fsrs_states (entry_id, due_at, updated_at, payload_json)
        VALUES (?, ?, ?, ?);
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, entryID.uuidString, -1, userDBTransient)
        sqlite3_bind_double(stmt, 2, state.dueAt.timeIntervalSince1970)
        sqlite3_bind_double(stmt, 3, Date().timeIntervalSince1970)
        data.withUnsafeBytes { rawBuf in
            _ = sqlite3_bind_blob(stmt, 4, rawBuf.baseAddress, Int32(data.count), userDBTransient)
        }
        sqlite3_step(stmt)
    }

    public func deleteVocabFSRSState(for entryID: UUID) {
        guard let db = handleBox.pointer else { return }
        deleteRow(db: db, sql: "DELETE FROM vocab_fsrs_states WHERE entry_id = ?;", key: entryID.uuidString)
    }

    public func saveFSRSParameters(_ parameters: FSRSParameters) {
        guard let data = try? encoder.encode(parameters) else { return }
        saveMemoryKVSetting(key: Self.settingKeyFSRSParameters, payload: data)
    }

    public func loadFSRSParameters() -> FSRSParameters? {
        guard let data = loadMemoryKVSetting(key: Self.settingKeyFSRSParameters) else { return nil }
        return try? decoder.decode(FSRSParameters.self, from: data)
    }

    public func saveParetoPresetRaw(_ rawValue: String) {
        guard let data = rawValue.data(using: .utf8) else { return }
        saveMemoryKVSetting(key: Self.settingKeyParetoPreset, payload: data)
    }

    public func loadParetoPresetRaw() -> String? {
        guard let data = loadMemoryKVSetting(key: Self.settingKeyParetoPreset) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public func saveDeckPolicies(_ policies: [String: DeckMemoryPolicy]) {
        guard let data = try? encoder.encode(policies) else { return }
        saveMemoryKVSetting(key: Self.settingKeyDeckPolicies, payload: data)
    }

    public func loadDeckPolicies() -> [String: DeckMemoryPolicy] {
        guard let data = loadMemoryKVSetting(key: Self.settingKeyDeckPolicies) else { return [:] }
        return (try? decoder.decode([String: DeckMemoryPolicy].self, from: data)) ?? [:]
    }

    public func saveSSPMMCTargetDays(_ targetDays: Double) {
        let clamped = max(30.0, min(3650.0, targetDays))
        guard let data = try? encoder.encode(clamped) else { return }
        saveMemoryKVSetting(key: Self.settingKeySSPMMCTargetDays, payload: data)
    }

    public func loadSSPMMCTargetDays() -> Double? {
        guard let data = loadMemoryKVSetting(key: Self.settingKeySSPMMCTargetDays) else { return nil }
        return try? decoder.decode(Double.self, from: data)
    }

    public func loadImplicitReviewLedger() -> [ImplicitReviewLedgerEntry] {
        loadJSONTableRows(table: "implicit_review_ledger", orderBy: "timestamp DESC", as: ImplicitReviewLedgerEntry.self)
    }

    public func appendImplicitReviewEntry(_ entry: ImplicitReviewLedgerEntry) {
        guard let db = handleBox.pointer else { return }
        appendImplicitReviewRow(db: db, entry: entry)
    }

    public func appendImplicitReviewEntries(_ entries: [ImplicitReviewLedgerEntry]) {
        guard !entries.isEmpty, let db = handleBox.pointer else { return }
        if entries.count == 1 {
            appendImplicitReviewRow(db: db, entry: entries[0])
            return
        }
        guard sqlite3_exec(db, "BEGIN IMMEDIATE TRANSACTION;", nil, nil, nil) == SQLITE_OK else {
            for entry in entries {
                appendImplicitReviewRow(db: db, entry: entry)
            }
            return
        }
        for entry in entries {
            appendImplicitReviewRow(db: db, entry: entry)
        }
        sqlite3_exec(db, "COMMIT;", nil, nil, nil)
    }

    private func appendImplicitReviewRow(db: OpaquePointer, entry: ImplicitReviewLedgerEntry) {
        guard let data = try? encoder.encode(entry) else { return }
        let sql = """
        INSERT OR IGNORE INTO implicit_review_ledger (entry_id, target_card_id, timestamp, payload_json)
        VALUES (?, ?, ?, ?);
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, entry.id.uuidString, -1, userDBTransient)
        sqlite3_bind_text(stmt, 2, entry.targetCardID.uuidString, -1, userDBTransient)
        sqlite3_bind_double(stmt, 3, entry.timestamp.timeIntervalSince1970)
        data.withUnsafeBytes { rawBuf in
            _ = sqlite3_bind_blob(stmt, 4, rawBuf.baseAddress, Int32(data.count), userDBTransient)
        }
        sqlite3_step(stmt)
    }

    public func deleteImplicitReviewEntries(ids: [UUID]) {
        guard !ids.isEmpty, let db = handleBox.pointer else { return }
        if ids.count == 1 {
            deleteRow(db: db, sql: "DELETE FROM implicit_review_ledger WHERE entry_id = ?;", key: ids[0].uuidString)
            return
        }
        guard sqlite3_exec(db, "BEGIN IMMEDIATE TRANSACTION;", nil, nil, nil) == SQLITE_OK else {
            for id in ids {
                deleteRow(db: db, sql: "DELETE FROM implicit_review_ledger WHERE entry_id = ?;", key: id.uuidString)
            }
            return
        }
        for id in ids {
            deleteRow(db: db, sql: "DELETE FROM implicit_review_ledger WHERE entry_id = ?;", key: id.uuidString)
        }
        sqlite3_exec(db, "COMMIT;", nil, nil, nil)
    }

    private func saveMemoryKVSetting(key: String, payload: Data) {
        guard let db = handleBox.pointer else { return }
        let sql = """
        INSERT OR REPLACE INTO memory_kv_settings (setting_key, payload_json, updated_at)
        VALUES (?, ?, ?);
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, key, -1, userDBTransient)
        payload.withUnsafeBytes { rawBuf in
            _ = sqlite3_bind_blob(stmt, 2, rawBuf.baseAddress, Int32(payload.count), userDBTransient)
        }
        sqlite3_bind_double(stmt, 3, Date().timeIntervalSince1970)
        sqlite3_step(stmt)
    }

    private func loadMemoryKVSetting(key: String) -> Data? {
        guard let db = handleBox.pointer else { return nil }
        let sql = "SELECT payload_json FROM memory_kv_settings WHERE setting_key = ? LIMIT 1;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, key, -1, userDBTransient)
        guard sqlite3_step(stmt) == SQLITE_ROW,
              let blob = sqlite3_column_blob(stmt, 0) else { return nil }
        return Data(bytes: blob, count: Int(sqlite3_column_bytes(stmt, 0)))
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
        DELETE FROM knowledge_nodes;
        DELETE FROM knowledge_relations;
        DELETE FROM memory_cards;
        DELETE FROM memory_review_logs;
        DELETE FROM free_occlusions;
        DELETE FROM vocab_fsrs_states;
        DELETE FROM memory_kv_settings;
        DELETE FROM implicit_review_ledger;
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

        for node in payload.knowledgeNodes {
            upsertKnowledgeNode(node)
        }

        for rel in payload.knowledgeRelations {
            upsertKnowledgeRelation(rel)
        }

        for card in payload.memoryCards {
            upsertMemoryCard(card)
        }

        for log in payload.reviewLogs {
            appendReviewLog(log)
        }

        for mask in payload.occlusions {
            upsertOcclusion(mask)
        }

        for (rawID, state) in payload.vocabFSRSStates {
            if let uid = UUID(uuidString: rawID) {
                upsertVocabFSRSStateRow(db: db, entryID: uid, state: state)
            }
        }
        if let params = payload.fsrsParameters {
            saveFSRSParameters(params)
        }
        if let presetRaw = payload.paretoPresetRaw {
            saveParetoPresetRaw(presetRaw)
        }
        if !payload.deckPolicies.isEmpty {
            saveDeckPolicies(payload.deckPolicies)
        }
        if let targetDays = payload.sspMMCTargetDays {
            saveSSPMMCTargetDays(targetDays)
        }
        for entry in payload.implicitLedger {
            appendImplicitReviewRow(db: db, entry: entry)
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

        let schemaV3SQL = """
        CREATE TABLE IF NOT EXISTS library_assets (
            asset_id TEXT PRIMARY KEY NOT NULL,
            display_name TEXT NOT NULL,
            folder_name TEXT NOT NULL DEFAULT '默认资料夹',
            media_format TEXT NOT NULL DEFAULT 'pdf',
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
        CREATE TABLE IF NOT EXISTS knowledge_nodes (
            node_id TEXT PRIMARY KEY NOT NULL,
            folder_name TEXT NOT NULL,
            updated_at REAL NOT NULL,
            payload_json BLOB NOT NULL
        );
        CREATE TABLE IF NOT EXISTS knowledge_relations (
            relation_id TEXT PRIMARY KEY NOT NULL,
            from_node_id TEXT NOT NULL,
            to_node_id TEXT NOT NULL,
            created_at REAL NOT NULL,
            payload_json BLOB NOT NULL
        );
        CREATE INDEX IF NOT EXISTS idx_krel_endpoints ON knowledge_relations(from_node_id, to_node_id);
        CREATE TABLE IF NOT EXISTS memory_cards (
            card_id TEXT PRIMARY KEY NOT NULL,
            due_at REAL NOT NULL,
            updated_at REAL NOT NULL,
            payload_json BLOB NOT NULL
        );
        CREATE INDEX IF NOT EXISTS idx_mem_due ON memory_cards(due_at);
        CREATE TABLE IF NOT EXISTS memory_review_logs (
            log_id TEXT PRIMARY KEY NOT NULL,
            card_id TEXT NOT NULL,
            reviewed_at REAL NOT NULL,
            payload_json BLOB NOT NULL
        );
        CREATE INDEX IF NOT EXISTS idx_memlog_card ON memory_review_logs(card_id, reviewed_at);
        CREATE TABLE IF NOT EXISTS free_occlusions (
            mask_id TEXT PRIMARY KEY NOT NULL,
            document_id TEXT NOT NULL,
            page_index INTEGER NOT NULL,
            created_at REAL NOT NULL,
            payload_json BLOB NOT NULL
        );
        CREATE TABLE IF NOT EXISTS vocab_fsrs_states (
            entry_id TEXT PRIMARY KEY NOT NULL,
            due_at REAL NOT NULL,
            updated_at REAL NOT NULL,
            payload_json BLOB NOT NULL
        );
        CREATE INDEX IF NOT EXISTS idx_vocab_fsrs_due ON vocab_fsrs_states(due_at);
        CREATE TABLE IF NOT EXISTS memory_kv_settings (
            setting_key TEXT PRIMARY KEY NOT NULL,
            payload_json BLOB NOT NULL,
            updated_at REAL NOT NULL
        );
        CREATE TABLE IF NOT EXISTS implicit_review_ledger (
            entry_id TEXT PRIMARY KEY NOT NULL,
            target_card_id TEXT NOT NULL,
            timestamp REAL NOT NULL,
            payload_json BLOB NOT NULL
        );
        CREATE INDEX IF NOT EXISTS idx_implicit_ledger_target ON implicit_review_ledger(target_card_id, timestamp);
        """
        sqlite3_exec(db, schemaV3SQL, nil, nil, nil)
        sqlite3_exec(db, "CREATE VIRTUAL TABLE IF NOT EXISTS search_index_fts USING fts5(domain, title, body, tokenize='unicode61');", nil, nil, nil)

        // V1/V2 -> V3 升级：安全补充缺省列（若已存在则忽略错误）
        if existingVersion == 1 {
            sqlite3_exec(db, "ALTER TABLE personal_dictionary ADD COLUMN note TEXT;", nil, nil, nil)
            sqlite3_exec(db, "ALTER TABLE strokes_table ADD COLUMN format_version INTEGER NOT NULL DEFAULT 2;", nil, nil, nil)
        }
        if existingVersion > 0 && existingVersion < 3 {
            sqlite3_exec(db, "ALTER TABLE library_assets ADD COLUMN media_format TEXT NOT NULL DEFAULT 'pdf';", nil, nil, nil)
        }

        sqlite3_exec(db, "PRAGMA user_version = \(currentSchemaVersion);", nil, nil, nil)
    }
}
