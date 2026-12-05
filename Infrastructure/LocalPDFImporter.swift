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
    public let importedAt: Date

    public init(
        id: UUID = UUID(),
        displayName: String,
        localURL: URL,
        pageCount: Int,
        fingerprint: String,
        importedAt: Date = Date()
    ) {
        self.id = id
        self.displayName = displayName
        self.localURL = localURL
        self.pageCount = pageCount
        self.fingerprint = fingerprint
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
        let uniqueName = "\(UUID().uuidString.prefix(8))_\(sanitized)"
        let destinationURL = targetDir.appendingPathComponent(uniqueName)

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
            if let coordinatorError {
                throw coordinatorError
            }
            if let copyError {
                throw copyError
            }
        } catch {
            throw PDFImportError.unreadableSourceFile(error.localizedDescription)
        }

        guard let doc = PDFDocument(url: destinationURL), doc.pageCount > 0 else {
            try? FileManager.default.removeItem(at: destinationURL)
            throw PDFImportError.invalidPDFDocument(sanitized)
        }

        let fingerprint = sha256Hex(for: destinationURL)
        return ImportedPDFRecord(
            displayName: sanitized,
            localURL: destinationURL,
            pageCount: doc.pageCount,
            fingerprint: fingerprint
        )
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
        for url in urls where url.pathExtension.lowercased() == "pdf" {
            guard let doc = PDFDocument(url: url), doc.pageCount > 0 else { continue }
            let rawName = url.lastPathComponent
            let displayName: String
            if let underscoreIdx = rawName.firstIndex(of: "_"), rawName.distance(from: rawName.startIndex, to: underscoreIdx) == 8 {
                displayName = String(rawName[rawName.index(after: underscoreIdx)...])
            } else {
                displayName = rawName
            }
            let createdAt = (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? Date.distantPast
            records.append(
                ImportedPDFRecord(
                    displayName: displayName,
                    localURL: url,
                    pageCount: doc.pageCount,
                    fingerprint: sha256Hex(for: url),
                    importedAt: createdAt
                )
            )
        }
        return records.sorted { $0.importedAt > $1.importedAt }
    }

    private static func sha256Hex(for url: URL) -> String {
        if let data = try? Data(contentsOf: url, options: .mappedIfSafe) {
            let digest = SHA256.hash(data: data)
            return digest.map { String(format: "%02x", $0) }.joined()
        }
        return url.lastPathComponent
    }
}

/// 基于 UIKit UIDocumentPickerViewController(asCopy: true) 的文件导入选择器，避免 SwiftUI .fileImporter 在复杂容器中失效。
public struct PDFDocumentPicker: UIViewControllerRepresentable {
    public let onPick: @MainActor (URL) -> Void
    public let onCancel: @MainActor () -> Void

    public init(onPick: @escaping @MainActor (URL) -> Void, onCancel: @escaping @MainActor () -> Void = {}) {
        self.onPick = onPick
        self.onCancel = onCancel
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick, onCancel: onCancel)
    }

    public func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.pdf], asCopy: true)
        picker.allowsMultipleSelection = false
        picker.delegate = context.coordinator
        return picker
    }

    public func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    @MainActor
    public final class Coordinator: NSObject, @MainActor UIDocumentPickerDelegate {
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
}
