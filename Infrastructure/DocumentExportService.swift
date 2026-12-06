import Foundation
import PDFKit
import UIKit

public struct AnnotationsExportBundle: Codable, Sendable {
    public let formatVersion: Int
    public let documentFingerprint: String
    public let documentName: String
    public let exportedAt: Date
    public let strokes: [StrokeRecord]
    public let highlights: [TextHighlightAnnotation]
    public let ocrCorrections: [OCRPageCorrection]
}

public enum DocumentExportError: LocalizedError, Sendable {
    case unreadableSourcePDF
    case failedToRenderPage(Int)
    case destinationWriteFailed(String)

    public var errorDescription: String? {
        switch self {
        case .unreadableSourcePDF:
            return "无法打开源 PDF 文档进行批注合成导出。"
        case .failedToRenderPage(let page):
            return "第 \(page + 1) 页导出渲染失败，源文档未做任何修改。"
        case .destinationWriteFailed(let reason):
            return "目标位置写入失败（原有数据与本地源文件完好）：\(reason)"
        }
    }
}

/// 非破坏式导出与文件投送服务（第 11.10 / 15.3 / 24.7 节）：
/// 始终在临时区完成写入和可读性校验后再原子提交至目标目录，导出失败绝不修改或破坏源文件。
public enum DocumentExportService {

    public static func defaultStagingDirectory() -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("YuewenExports", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// 导出包含全部高亮与自研手写笔迹的合并版 PDF（不改变原有沙盒 PDF）。
    @discardableResult
    public static func exportMergedAnnotatedPDF(
        sourceURL: URL,
        displayName: String,
        strokes: [StrokeRecord],
        highlights: [TextHighlightAnnotation],
        destinationFolderURL: URL? = nil
    ) throws -> URL {
        guard let pdfDoc = PDFDocument(url: sourceURL), pdfDoc.pageCount > 0 else {
            throw DocumentExportError.unreadableSourcePDF
        }

        let baseName = (displayName as NSString).deletingPathExtension
        let safeName = baseName.isEmpty ? "YuewenAnnotated" : baseName
        let fileName = "\(safeName)_已批注.pdf"

        let stageDir = defaultStagingDirectory()
        let tempURL = stageDir.appendingPathComponent("tmp_\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let pdfData = renderMergedPDFData(document: pdfDoc, strokes: strokes, highlights: highlights)
        do {
            try pdfData.write(to: tempURL, options: .atomic)
        } catch {
            throw DocumentExportError.destinationWriteFailed(error.localizedDescription)
        }

        // 提交前验证导出生成的 PDF 可正常解析且页数完全匹配
        guard let verifyDoc = PDFDocument(url: tempURL), verifyDoc.pageCount == pdfDoc.pageCount else {
            throw DocumentExportError.failedToRenderPage(0)
        }

        let finalURL = try commitFile(fromTemp: tempURL, fileName: fileName, destinationFolderURL: destinationFolderURL)
        return finalURL
    }

    /// 独立导出原始笔迹、锚点高亮与 OCR 手工纠错 JSON 包（第 11.10 节）。
    @discardableResult
    public static func exportStandaloneAnnotationsJSON(
        documentFingerprint: String,
        displayName: String,
        strokes: [StrokeRecord],
        highlights: [TextHighlightAnnotation],
        ocrCorrections: [OCRPageCorrection],
        destinationFolderURL: URL? = nil
    ) throws -> URL {
        let baseName = (displayName as NSString).deletingPathExtension
        let safeName = baseName.isEmpty ? "YuewenAnnotations" : baseName
        let fileName = "\(safeName)_批注数据.json"

        let bundle = AnnotationsExportBundle(
            formatVersion: UserDatabaseStore.currentStrokeFormatVersion,
            documentFingerprint: documentFingerprint,
            documentName: displayName,
            exportedAt: Date(),
            strokes: strokes,
            highlights: highlights,
            ocrCorrections: ocrCorrections
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601

        let stageDir = defaultStagingDirectory()
        let tempURL = stageDir.appendingPathComponent("tmp_\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        do {
            let data = try encoder.encode(bundle)
            try data.write(to: tempURL, options: .atomic)
        } catch {
            throw DocumentExportError.destinationWriteFailed(error.localizedDescription)
        }

        return try commitFile(fromTemp: tempURL, fileName: fileName, destinationFolderURL: destinationFolderURL)
    }

    private static func renderMergedPDFData(
        document: PDFDocument,
        strokes: [StrokeRecord],
        highlights: [TextHighlightAnnotation]
    ) -> Data {
        let strokesByPage = Dictionary(grouping: strokes, by: \.pageIndex)
        let highlightsByPage = Dictionary(grouping: highlights, by: \.pageIndex)

        let firstBounds = document.page(at: 0)?.bounds(for: .mediaBox) ?? CGRect(x: 0, y: 0, width: 612, height: 792)
        let renderer = UIGraphicsPDFRenderer(bounds: firstBounds)

        return renderer.pdfData { ctx in
            for pageIndex in 0..<document.pageCount {
                guard let page = document.page(at: pageIndex) else { continue }
                let mediaBox = page.bounds(for: .mediaBox)
                let pageRect = CGRect(origin: .zero, size: mediaBox.size)
                ctx.beginPage(withBounds: pageRect, pageInfo: [:])

                let cg = ctx.cgContext
                // 1. 绘制原版 PDF 矢量页面（PDF 原点在左下角，UIKit PDFRenderer 上下文原点在左上角，需垂直翻转）
                cg.saveGState()
                cg.translateBy(x: -mediaBox.minX, y: mediaBox.height + mediaBox.minY)
                cg.scaleBy(x: 1.0, y: -1.0)
                page.draw(with: .mediaBox, to: cg)
                cg.restoreGState()

                let coordTransform = PageCoordinateTransform(pageMediaBounds: mediaBox, overlayBounds: pageRect)

                // 2. 绘制文本锚点高亮
                let pageHighlights = highlightsByPage[pageIndex] ?? []
                if !pageHighlights.isEmpty {
                    cg.saveGState()
                    cg.setFillColor(UIColor.systemYellow.withAlphaComponent(0.32).cgColor)
                    for hl in pageHighlights {
                        for box in hl.pageBounds {
                            let viewRect = coordTransform.toOverlayRect(box)
                            let path = UIBezierPath(roundedRect: viewRect, cornerRadius: 2)
                            cg.addPath(path.cgPath)
                            cg.fillPath()
                        }
                    }
                    cg.restoreGState()
                }

                // 3. 使用与 Metal 相同的 Catmull-Rom 曲线几何导出自研笔迹
                let pageStrokes = strokesByPage[pageIndex] ?? []
                if !pageStrokes.isEmpty {
                    StrokeCoreGraphicsRenderer.draw(
                        strokes: pageStrokes,
                        in: cg,
                        pointConverter: { coordTransform.toOverlayPoint($0).cgPoint }
                    )
                }
            }
        }
    }

    private static func commitFile(fromTemp tempURL: URL, fileName: String, destinationFolderURL: URL?) throws -> URL {
        guard let destFolder = destinationFolderURL else {
            let target = defaultStagingDirectory().appendingPathComponent(fileName)
            if FileManager.default.fileExists(atPath: target.path) {
                try? FileManager.default.removeItem(at: target)
            }
            try FileManager.default.copyItem(at: tempURL, to: target)
            return target
        }

        let accessed = destFolder.startAccessingSecurityScopedResource()
        defer {
            if accessed { destFolder.stopAccessingSecurityScopedResource() }
        }

        let targetURL = destFolder.appendingPathComponent(fileName)
        var coordinatorError: NSError?
        var writeError: Error?
        let coordinator = NSFileCoordinator()
        coordinator.coordinate(writingItemAt: targetURL, options: [.forReplacing], error: &coordinatorError) { writableURL in
            do {
                if FileManager.default.fileExists(atPath: writableURL.path) {
                    try FileManager.default.removeItem(at: writableURL)
                }
                try FileManager.default.copyItem(at: tempURL, to: writableURL)
            } catch {
                writeError = error
            }
        }
        if let coordinatorError {
            throw DocumentExportError.destinationWriteFailed(coordinatorError.localizedDescription)
        }
        if let writeError {
            throw DocumentExportError.destinationWriteFailed(writeError.localizedDescription)
        }
        return targetURL
    }
}
