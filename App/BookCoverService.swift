import PDFKit
import SwiftUI
import UIKit

public enum BookCoverRequest: Hashable, Sendable {
    case importedAsset(assetID: String, fileURL: URL, format: DocumentMediaFormat, title: String, subtitle: String)
    case bundledFixture(name: String, title: String)
    case builtInMultiPagePDF(title: String)
    case builtInDemoEPUB(title: String, author: String)

    public var cacheKey: String {
        switch self {
        case .importedAsset(let id, _, _, _, _):
            return "asset_\(id)"
        case .bundledFixture(let name, _):
            return "fixture_\(name)"
        case .builtInMultiPagePDF:
            return "builtin_multipage_pdf"
        case .builtInDemoEPUB:
            return "builtin_demo_epub"
        }
    }
}

/// 自动读取每本 PDF 首页与 EPUB 内嵌封面（或题页排版封面）并缓存，驱动首页 3D 预览与真书开合转场。
@MainActor
public final class BookCoverService {
    public static let shared = BookCoverService()

    private let cache = NSCache<NSString, UIImage>()

    private init() {
        cache.countLimit = 64
    }

    public func cachedCover(for request: BookCoverRequest) -> UIImage? {
        cache.object(forKey: request.cacheKey as NSString)
    }

    public func loadCover(for request: BookCoverRequest) async -> UIImage {
        if let hit = cache.object(forKey: request.cacheKey as NSString) {
            return hit
        }

        let image = await Task.detached(priority: .userInitiated) { () -> UIImage in
            Self.renderCoverOffMainThread(for: request)
        }.value

        cache.setObject(image, forKey: request.cacheKey as NSString)
        return image
    }

    private nonisolated static func renderCoverOffMainThread(for request: BookCoverRequest) -> UIImage {
        switch request {
        case .importedAsset(_, let fileURL, let format, let title, let subtitle):
            if format == .epub || fileURL.pathExtension.lowercased() == "epub" {
                let meta = EPUBDocumentService.extractCoverMetadata(at: fileURL)
                if let imgData = meta.coverImageData, let decoded = UIImage(data: imgData) {
                    return decoded
                }
                return renderEditorialTypographicCover(
                    title: meta.title ?? title,
                    author: meta.author ?? subtitle,
                    badge: "EPUB"
                )
            } else {
                if let pageImg = renderPDFPageOneThumbnail(url: fileURL) {
                    return pageImg
                }
                return renderEditorialTypographicCover(title: title, author: subtitle, badge: "PDF")
            }

        case .bundledFixture(let name, let title):
            let url = Bundle.main.url(forResource: name, withExtension: "pdf", subdirectory: "Fixtures")
                ?? Bundle.main.url(forResource: name, withExtension: "pdf")
            if let url, let pageImg = renderPDFPageOneThumbnail(url: url) {
                return pageImg
            }
            return renderEditorialTypographicCover(title: title, author: "学术期刊样本", badge: "PDF")

        case .builtInMultiPagePDF(let title):
            let tmpURL = FileManager.default.temporaryDirectory.appendingPathComponent("YuewenMultiPageAcademicSample.pdf")
            if FileManager.default.fileExists(atPath: tmpURL.path),
               let pageImg = renderPDFPageOneThumbnail(url: tmpURL) {
                return pageImg
            }
            return renderMultiPageSampleFirstPagePreview(title: title)

        case .builtInDemoEPUB(let title, let author):
            return renderEditorialTypographicCover(title: title, author: author, badge: "EPUB")
        }
    }

    private nonisolated static func renderPDFPageOneThumbnail(url: URL) -> UIImage? {
        guard let doc = PDFDocument(url: url), let page = doc.page(at: 0) else {
            return nil
        }
        let mediaBox = page.bounds(for: .cropBox)
        guard mediaBox.width > 1, mediaBox.height > 1 else { return nil }
        let targetW: CGFloat = 420
        let scale = targetW / mediaBox.width
        let targetSize = CGSize(width: targetW, height: max(220, mediaBox.height * scale))
        let thumb = page.thumbnail(of: targetSize, for: .cropBox)
        let renderer = UIGraphicsImageRenderer(size: targetSize)
        return renderer.image { ctx in
            UIColor(red: 0.992, green: 0.996, blue: 0.990, alpha: 1.0).setFill()
            ctx.fill(CGRect(origin: .zero, size: targetSize))
            thumb.draw(in: CGRect(origin: .zero, size: targetSize))
        }
    }

    private nonisolated static func renderMultiPageSampleFirstPagePreview(title: String) -> UIImage {
        let size = CGSize(width: 420, height: 560)
        return UIGraphicsImageRenderer(size: size).image { ctx in
            let cg = ctx.cgContext
            UIColor(red: 0.988, green: 0.992, blue: 0.984, alpha: 1.0).setFill()
            cg.fill(CGRect(origin: .zero, size: size))

            // 顶部翠绿页眉线条（还原多页样章第1页真实排版版心）
            UIColor(red: 0.10, green: 0.33, blue: 0.23, alpha: 1.0).setFill()
            cg.fill(CGRect(x: 34, y: 38, width: 42, height: 3))

            let titleAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 17, weight: .bold),
                .foregroundColor: UIColor(red: 0.08, green: 0.15, blue: 0.12, alpha: 1.0)
            ]
            "Yuewen Multi-Page Academic Reader · Page 1".draw(in: CGRect(x: 34, y: 54, width: 352, height: 48), withAttributes: titleAttrs)

            let metaAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedSystemFont(ofSize: 10.5, weight: .semibold),
                .foregroundColor: UIColor(red: 0.15, green: 0.44, blue: 0.32, alpha: 1.0)
            ]
            "1. Polysemy & Contextual Disambiguation".draw(in: CGRect(x: 34, y: 106, width: 352, height: 22), withAttributes: metaAttrs)

            let bodyAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont(name: "Georgia", size: 13) ?? UIFont.systemFont(ofSize: 13),
                .foregroundColor: UIColor(red: 0.16, green: 0.22, blue: 0.19, alpha: 1.0)
            ]
            let body = "The engineer walked along the river bank before dusk while observing spring currents. By contrast, a central bank adjusts monetary reserves and credit stability across global markets.\n\nWhen electrical charge is conserved inside an isolated physical system, coil spring calibration ensures reliable experimental baselines."
            body.draw(in: CGRect(x: 34, y: 142, width: 352, height: 300), withAttributes: bodyAttrs)

            let labelAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 10, weight: .medium),
                .foregroundColor: UIColor(red: 0.40, green: 0.50, blue: 0.45, alpha: 1.0)
            ]
            title.draw(in: CGRect(x: 34, y: 510, width: 352, height: 24), withAttributes: labelAttrs)
        }
    }

    private nonisolated static func renderEditorialTypographicCover(
        title: String,
        author: String,
        badge: String
    ) -> UIImage {
        let size = CGSize(width: 420, height: 560)
        return UIGraphicsImageRenderer(size: size).image { ctx in
            let cg = ctx.cgContext
            let rect = CGRect(origin: .zero, size: size)

            // 边界分明的深林翠 × 暖象牙色块堆叠（参考编辑部典藏精装风）
            UIColor(red: 0.102, green: 0.329, blue: 0.231, alpha: 1.0).setFill()
            cg.fill(rect)

            UIColor(red: 0.945, green: 0.969, blue: 0.949, alpha: 1.0).setFill()
            let innerPaperRect = CGRect(x: 24, y: 26, width: size.width - 48, height: size.height - 52)
            UIBezierPath(roundedRect: innerPaperRect, cornerRadius: 12).fill()

            UIColor(red: 0.102, green: 0.329, blue: 0.231, alpha: 0.24).setStroke()
            let borderPath = UIBezierPath(roundedRect: innerPaperRect.insetBy(dx: 10, dy: 10), cornerRadius: 8)
            borderPath.lineWidth = 1.2
            borderPath.stroke()

            // 极简植物几何徽印，不标注生硬格式文字
            let emblemRect = CGRect(x: 48, y: 54, width: 28, height: 28)
            UIColor(red: 0.784, green: 0.494, blue: 0.165, alpha: 1.0).setFill()
            UIBezierPath(roundedRect: emblemRect, cornerRadius: 8).fill()

            let emblemAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont(name: "IowanOldStyle-Bold", size: 15) ?? UIFont.systemFont(ofSize: 15, weight: .bold),
                .foregroundColor: UIColor.white
            ]
            "文".draw(in: CGRect(x: 54.5, y: 58, width: 20, height: 22), withAttributes: emblemAttrs)

            let titleFont = UIFont(name: "IowanOldStyle-Bold", size: 28)
                ?? UIFont(name: "Georgia-Bold", size: 28)
                ?? UIFont.systemFont(ofSize: 28, weight: .bold)
            let titleAttrs: [NSAttributedString.Key: Any] = [
                .font: titleFont,
                .foregroundColor: UIColor(red: 0.075, green: 0.165, blue: 0.122, alpha: 1.0)
            ]
            title.draw(in: CGRect(x: 48, y: 108, width: size.width - 96, height: 230), withAttributes: titleAttrs)

            // 极简四分之一金葵装饰线条
            UIColor(red: 0.102, green: 0.329, blue: 0.231, alpha: 0.35).setStroke()
            cg.setLineWidth(1.2)
            let origin = CGPoint(x: size.width - 42, y: size.height - 44)
            for idx in 0..<8 {
                let rad = CGFloat(idx) * 0.21 + CGFloat.pi
                cg.move(to: CGPoint(x: origin.x + cos(rad) * 28, y: origin.y + sin(rad) * 28))
                cg.addLine(to: CGPoint(x: origin.x + cos(rad) * 78, y: origin.y + sin(rad) * 78))
            }
            cg.strokePath()

            let authorAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont(name: "Baskerville-Italic", size: 15) ?? UIFont.systemFont(ofSize: 14, weight: .medium),
                .foregroundColor: UIColor(red: 0.28, green: 0.42, blue: 0.34, alpha: 1.0)
            ]
            author.draw(in: CGRect(x: 48, y: size.height - 96, width: size.width - 140, height: 32), withAttributes: authorAttrs)
        }
    }
}
