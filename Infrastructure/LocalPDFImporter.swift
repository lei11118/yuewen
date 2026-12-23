import CryptoKit
import Foundation
import PDFKit
import SwiftUI
import UIKit
import UniformTypeIdentifiers

public struct ImportedPDFRecord: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let displayName: String
    public let localURL: URL
    public let pageCount: Int
    public let fingerprint: String
    public let mediaFormat: DocumentMediaFormat
    public let importedAt: Date

    public init(
        id: UUID = UUID(),
        displayName: String,
        localURL: URL,
        pageCount: Int,
        fingerprint: String,
        mediaFormat: DocumentMediaFormat = .pdf,
        importedAt: Date = Date()
    ) {
        self.id = id
        self.displayName = displayName
        self.localURL = localURL
        self.pageCount = pageCount
        self.fingerprint = fingerprint
        self.mediaFormat = mediaFormat
        self.importedAt = importedAt
    }
}

public enum PDFImportError: LocalizedError, Sendable {
    case unreadableSourceFile(String)
    case invalidPDFDocument(String)

    public var errorDescription: String? {
        switch self {
        case .unreadableSourceFile(let msg):
            return "无法读取所选 PDF 文件：\(msg)"
        case .invalidPDFDocument(let name):
            return "文件「\(name)」不是有效的 PDF 文档或页数为 0。"
        }
    }
}

/// 负责在安全作用域仍有效期间同步复制外部 PDF 到应用沙盒（总计划第 15.1 节：默认采用复制方式）。
public enum LocalPDFImporter {

    public static func defaultImportDirectory() -> URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return docs.appendingPathComponent("ImportedPDFs", isDirectory: true)
    }

    public static func importDocument(from sourceURL: URL, destinationDirectory: URL? = nil) throws -> ImportedPDFRecord {
        if sourceURL.pathExtension.lowercased() == "epub" {
            return try importEPUB(from: sourceURL, destinationDirectory: destinationDirectory)
        }
        return try importPDF(from: sourceURL, destinationDirectory: destinationDirectory)
    }

    /// 异步非阻塞导入入口：在后台任务中完成安全复制、文档校验与 1MB 分块流式 SHA256 计算。
    public static func importDocumentAsync(
        from sourceURL: URL,
        destinationDirectory: URL? = nil
    ) async throws -> ImportedPDFRecord {
        try Task.checkCancellation()
        return try await Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            return try importDocument(from: sourceURL, destinationDirectory: destinationDirectory)
        }.value
    }

    public static func importEPUB(from sourceURL: URL, destinationDirectory: URL? = nil) throws -> ImportedPDFRecord {
        let accessed = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if accessed {
                sourceURL.stopAccessingSecurityScopedResource()
            }
        }

        let targetDir = destinationDirectory ?? defaultImportDirectory()
        do {
            try FileManager.default.createDirectory(at: targetDir, withIntermediateDirectories: true)
        } catch {
            throw PDFImportError.unreadableSourceFile(error.localizedDescription)
        }

        let originalName = sourceURL.lastPathComponent
        let sanitized = originalName.isEmpty ? "Imported.epub" : originalName
        let stagedURL = targetDir.appendingPathComponent(".tmp_\(UUID().uuidString.prefix(8))_\(sanitized)")
        try copyCoordinated(from: sourceURL, to: stagedURL)

        let parsed: EPUBBookContent
        do {
            parsed = try EPUBDocumentService.parseBook(at: stagedURL)
        } catch {
            try? FileManager.default.removeItem(at: stagedURL)
            throw PDFImportError.invalidPDFDocument("\(sanitized) (\(error.localizedDescription))")
        }

        let committed: (finalURL: URL, fingerprint: String)
        do {
            committed = try commitStagedFile(stagedURL, sanitizedName: sanitized, in: targetDir)
        } catch {
            try? FileManager.default.removeItem(at: stagedURL)
            throw error
        }

        return ImportedPDFRecord(
            displayName: parsed.title.isEmpty ? sanitized : parsed.title,
            localURL: committed.finalURL,
            pageCount: parsed.chapters.count,
            fingerprint: committed.fingerprint,
            mediaFormat: .epub
        )
    }

    public static func importPDF(from sourceURL: URL, destinationDirectory: URL? = nil) throws -> ImportedPDFRecord {
        let accessed = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if accessed {
                sourceURL.stopAccessingSecurityScopedResource()
            }
        }

        let targetDir = destinationDirectory ?? defaultImportDirectory()
        do {
            try FileManager.default.createDirectory(at: targetDir, withIntermediateDirectories: true)
        } catch {
            throw PDFImportError.unreadableSourceFile(error.localizedDescription)
        }

        let originalName = sourceURL.lastPathComponent
        let sanitized = originalName.isEmpty ? "Imported.pdf" : originalName
        let stagedURL = targetDir.appendingPathComponent(".tmp_\(UUID().uuidString.prefix(8))_\(sanitized)")
        try copyCoordinated(from: sourceURL, to: stagedURL)

        guard let doc = PDFDocument(url: stagedURL), doc.pageCount > 0 else {
            try? FileManager.default.removeItem(at: stagedURL)
            throw PDFImportError.invalidPDFDocument(sanitized)
        }

        let committed: (finalURL: URL, fingerprint: String)
        do {
            committed = try commitStagedFile(stagedURL, sanitizedName: sanitized, in: targetDir)
        } catch {
            try? FileManager.default.removeItem(at: stagedURL)
            throw error
        }

        return ImportedPDFRecord(
            displayName: sanitized,
            localURL: committed.finalURL,
            pageCount: doc.pageCount,
            fingerprint: committed.fingerprint
        )
    }

    private static func copyCoordinated(from sourceURL: URL, to destinationURL: URL) throws {
        do {
            var coordinatorError: NSError?
            var copyError: Error?
            let coordinator = NSFileCoordinator()
            coordinator.coordinate(readingItemAt: sourceURL, options: [.withoutChanges], error: &coordinatorError) { readableURL in
                do {
                    if FileManager.default.fileExists(atPath: destinationURL.path) {
                        try FileManager.default.removeItem(at: destinationURL)
                    }
                    try FileManager.default.copyItem(at: readableURL, to: destinationURL)
                } catch {
                    copyError = error
                }
            }
            if let coordinatorError { throw coordinatorError }
            if let copyError { throw copyError }
        } catch {
            throw PDFImportError.unreadableSourceFile(error.localizedDescription)
        }
    }

    private static func commitStagedFile(
        _ stagedURL: URL,
        sanitizedName: String,
        in targetDir: URL
    ) throws -> (finalURL: URL, fingerprint: String) {
        let fingerprint = try computeSHA256Hex(for: stagedURL)
        let deterministicName = "\(fingerprint.prefix(8))_\(sanitizedName)"
        let finalURL = targetDir.appendingPathComponent(deterministicName)

        if FileManager.default.fileExists(atPath: finalURL.path),
           verifyIntegrity(of: finalURL, expectedSHA256: fingerprint) {
            try? FileManager.default.removeItem(at: stagedURL)
            return (finalURL, fingerprint)
        }

        do {
            if FileManager.default.fileExists(atPath: finalURL.path) {
                try FileManager.default.removeItem(at: finalURL)
            }
            try FileManager.default.moveItem(at: stagedURL, to: finalURL)
        } catch {
            throw PDFImportError.unreadableSourceFile(error.localizedDescription)
        }
        return (finalURL, fingerprint)
    }

    public static func listImportedPDFs(in directory: URL? = nil) -> [ImportedPDFRecord] {
        let targetDir = directory ?? defaultImportDirectory()
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: targetDir,
            includingPropertiesForKeys: [.creationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        var records: [ImportedPDFRecord] = []
        for url in urls {
            let ext = url.pathExtension.lowercased()
            guard ext == "pdf" || ext == "epub" else { continue }
            guard let fingerprint = try? computeSHA256Hex(for: url), !fingerprint.isEmpty else { continue }

            let rawName = url.lastPathComponent
            let strippedName: String
            if let underscoreIdx = rawName.firstIndex(of: "_"), rawName.distance(from: rawName.startIndex, to: underscoreIdx) == 8 {
                strippedName = String(rawName[rawName.index(after: underscoreIdx)...])
            } else {
                strippedName = rawName
            }
            let createdAt = (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? Date.distantPast

            if ext == "epub" {
                guard let parsed = try? EPUBDocumentService.parseBook(at: url) else { continue }
                records.append(
                    ImportedPDFRecord(
                        displayName: parsed.title.isEmpty ? strippedName : parsed.title,
                        localURL: url,
                        pageCount: parsed.chapters.count,
                        fingerprint: fingerprint,
                        mediaFormat: .epub,
                        importedAt: createdAt
                    )
                )
            } else {
                guard let doc = PDFDocument(url: url), doc.pageCount > 0 else { continue }
                records.append(
                    ImportedPDFRecord(
                        displayName: strippedName,
                        localURL: url,
                        pageCount: doc.pageCount,
                        fingerprint: fingerprint,
                        mediaFormat: .pdf,
                        importedAt: createdAt
                    )
                )
            }
        }
        return records.sorted { $0.importedAt > $1.importedAt }
    }

    /// 基于 FileHandle 按 1 MB 分块完整读取全文件至 EOF，流式计算全字节 SHA-256（绝不抽样、避免大文件 OOM）。
    public static func computeSHA256Hex(for url: URL) throws -> String {
        do {
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            var hasher = SHA256()
            let chunkSize = 1_048_576 // 1 MB
            while true {
                let chunk: Data? = try autoreleasepool {
                    try handle.read(upToCount: chunkSize)
                }
                guard let chunk, !chunk.isEmpty else {
                    break
                }
                hasher.update(data: chunk)
            }
            let digest = hasher.finalize()
            return digest.map { String(format: "%02x", $0) }.joined()
        } catch {
            throw PDFImportError.unreadableSourceFile(error.localizedDescription)
        }
    }

    public static func computeSHA256HexAsync(for url: URL) async throws -> String {
        try Task.checkCancellation()
        return try await Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            return try computeSHA256Hex(for: url)
        }.value
    }

    public static func sha256Hex(for url: URL) -> String {
        (try? computeSHA256Hex(for: url)) ?? ""
    }

    public static func fileSizeBytes(of url: URL) -> Int64 {
        let values = try? url.resourceValues(forKeys: [.fileSizeKey])
        return Int64(values?.fileSize ?? 0)
    }

    public static func verifyIntegrity(of localURL: URL, expectedSHA256: String) -> Bool {
        guard !expectedSHA256.isEmpty,
              FileManager.default.fileExists(atPath: localURL.path) else {
            return false
        }
        return sha256Hex(for: localURL) == expectedSHA256
    }

    public static func makeLibraryAsset(from record: ImportedPDFRecord, folderName: String = "默认资料夹") -> LibraryAssetRecord {
        LibraryAssetRecord(
            assetID: record.fingerprint,
            displayName: record.displayName,
            folderName: folderName,
            mediaFormat: record.mediaFormat,
            localFileName: record.localURL.lastPathComponent,
            pageCount: record.pageCount,
            fileSizeBytes: fileSizeBytes(of: record.localURL),
            sha256: record.fingerprint,
            importedAt: record.importedAt,
            lastOpenedAt: Date()
        )
    }
}

public enum PickerContentMode {
    case pdfImport
    case documentImport
    case backupArchiveImport
    case folderAuthorization
}

@MainActor
public final class DocumentPickerCoordinator: NSObject, @MainActor UIDocumentPickerDelegate {
    let onPick: @MainActor (URL) -> Void
    let onCancel: @MainActor () -> Void

    init(onPick: @escaping @MainActor (URL) -> Void, onCancel: @escaping @MainActor () -> Void) {
        self.onPick = onPick
        self.onCancel = onCancel
    }

    public func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        if let first = urls.first {
            onPick(first)
        } else {
            onCancel()
        }
    }

    public func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        onCancel()
    }
}

/// 基于 UIKit UIDocumentPickerViewController 的统一系统文件与文件夹选择器。
public struct SystemDocumentPicker: UIViewControllerRepresentable {
    public let mode: PickerContentMode
    public let onPick: @MainActor (URL) -> Void
    public let onCancel: @MainActor () -> Void

    public init(mode: PickerContentMode, onPick: @escaping @MainActor (URL) -> Void, onCancel: @escaping @MainActor () -> Void = {}) {
        self.mode = mode
        self.onPick = onPick
        self.onCancel = onCancel
    }

    public func makeCoordinator() -> DocumentPickerCoordinator {
        DocumentPickerCoordinator(onPick: onPick, onCancel: onCancel)
    }

    public func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker: UIDocumentPickerViewController
        switch mode {
        case .pdfImport:
            picker = UIDocumentPickerViewController(forOpeningContentTypes: [.pdf], asCopy: true)
        case .documentImport:
            let epubType = UTType(filenameExtension: "epub") ?? .data
            picker = UIDocumentPickerViewController(forOpeningContentTypes: [.pdf, epubType], asCopy: true)
        case .backupArchiveImport:
            picker = UIDocumentPickerViewController(forOpeningContentTypes: [.zip, .data], asCopy: true)
        case .folderAuthorization:
            picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder], asCopy: false)
        }
        picker.allowsMultipleSelection = false
        picker.delegate = context.coordinator
        return picker
    }

    public func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}
}

/// 向后兼容别名，复用统一选择器。
public struct PDFDocumentPicker: View {
    public let onPick: @MainActor (URL) -> Void
    public let onCancel: @MainActor () -> Void

    public init(onPick: @escaping @MainActor (URL) -> Void, onCancel: @escaping @MainActor () -> Void = {}) {
        self.onPick = onPick
        self.onCancel = onCancel
    }

    public var body: some View {
        SystemDocumentPicker(mode: .pdfImport, onPick: onPick, onCancel: onCancel)
    }
}

/// 系统分享与隔空投送弹出页（支持 URL 文件与纯文本/富摘要数组）。
public struct ShareActivitySheet: UIViewControllerRepresentable {
    public let activityItems: [Any]

    public init(urls: [URL]) {
        self.activityItems = urls
    }

    public init(items: [Any]) {
        self.activityItems = items
    }

    public func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
    }

    public func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
