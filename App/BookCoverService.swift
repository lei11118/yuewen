import ImageIO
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

private struct BookCoverDiskMeta: Codable, Sendable {
    let totalCount: Int
}

private struct BookCoverPipelineResult: Sendable {
    let image: UIImage
    let totalCount: Int
}

/// 后台隔离封面解码、降采样（最大边 <= 420pt）与磁盘缩略图缓存管线。
private actor BookCoverPipeline {
    static let maxThumbnailDimension: CGFloat = 420.0

    private let cacheDirectory: URL
    private var inFlightTasks: [String: Task<BookCoverPipelineResult, Never>] = [:]

    init(cacheDirectory: URL? = nil) {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        self.cacheDirectory = cacheDirectory ?? base.appendingPathComponent("YuewenCoverThumbnails_v2", isDirectory: true)
    }

    func loadThumbnail(for request: BookCoverRequest, pageIndex: Int) async -> BookCoverPipelineResult {
        let safeIdx = max(0, pageIndex)
        let key = "\(request.cacheKey)#p\(safeIdx)"

        if let diskHit = readFromDisk(cacheKey: request.cacheKey, pageIndex: safeIdx) {
            return diskHit
        }

        if let existing = inFlightTasks[key] {
            return await existing.value
        }

        let dir = cacheDirectory
        let task = Task(priority: .userInitiated) { () -> BookCoverPipelineResult in
            if Task.isCancelled {
                return BookCoverPipelineResult(
                    image: BookCoverService.renderFallbackCoverOffMainThread(for: request),
                    totalCount: 1
                )
            }
            let (image, count) = BookCoverService.renderInteractivePageOffMainThread(for: request, pageIndex: safeIdx)
            let bounded = Self.downsampleIfNeeded(image, maxDimension: Self.maxThumbnailDimension)
            if !Task.isCancelled {
                Self.writeToDisk(image: bounded, totalCount: count, cacheKey: request.cacheKey, pageIndex: safeIdx, directory: dir)
            }
            return BookCoverPipelineResult(image: bounded, totalCount: count)
        }
        inFlightTasks[key] = task
        let result = await task.value
        inFlightTasks.removeValue(forKey: key)
        return result
    }

    func cancelLoad(for request: BookCoverRequest, pageIndex: Int? = nil) {
        if let pageIndex {
            let key = "\(request.cacheKey)#p\(max(0, pageIndex))"
            inFlightTasks[key]?.cancel()
            inFlightTasks.removeValue(forKey: key)
        } else {
            let prefix = "\(request.cacheKey)#"
            let matchingKeys = inFlightTasks.keys.filter { $0.hasPrefix(prefix) }
            for k in matchingKeys {
                inFlightTasks[k]?.cancel()
                inFlightTasks.removeValue(forKey: k)
            }
        }
    }

    func clearDiskCache() {
        for task in inFlightTasks.values {
            task.cancel()
        }
        inFlightTasks.removeAll()
        try? FileManager.default.removeItem(at: cacheDirectory)
    }

    private func readFromDisk(cacheKey: String, pageIndex: Int) -> BookCoverPipelineResult? {
        let (imgURL, metaURL) = Self.cacheFiles(for: cacheKey, pageIndex: pageIndex, directory: cacheDirectory)
        guard FileManager.default.fileExists(atPath: imgURL.path),
              let imgData = try? Data(contentsOf: imgURL),
              let image = UIImage(data: imgData) else {
            return nil
        }
        let metaCount: Int
        if let metaData = try? Data(contentsOf: metaURL),
           let meta = try? JSONDecoder().decode(BookCoverDiskMeta.self, from: metaData) {
            metaCount = max(1, meta.totalCount)
        } else {
            metaCount = 1
        }
        return BookCoverPipelineResult(image: image, totalCount: metaCount)
    }

    private static func writeToDisk(
        image: UIImage,
        totalCount: Int,
        cacheKey: String,
        pageIndex: Int,
        directory: URL
    ) {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let (imgURL, metaURL) = cacheFiles(for: cacheKey, pageIndex: pageIndex, directory: directory)
            if let jpegData = image.jpegData(compressionQuality: 0.86) {
                try jpegData.write(to: imgURL, options: .atomic)
                let metaData = try JSONEncoder().encode(BookCoverDiskMeta(totalCount: max(1, totalCount)))
                try metaData.write(to: metaURL, options: .atomic)
            }
        } catch {
            // 磁盘缩略图缓存失败不影响内存与界面渲染
        }
    }

    private static func cacheFiles(for cacheKey: String, pageIndex: Int, directory: URL) -> (URL, URL) {
        let safeName = cacheKey.map { ch -> Character in
            (ch.isLetter || ch.isNumber || ch == "_" || ch == "-") ? ch : "_"
        }
        let base = String(safeName)
        let imgURL = directory.appendingPathComponent("\(base)_p\(pageIndex).jpg")
        let metaURL = directory.appendingPathComponent("\(base)_p\(pageIndex).meta.json")
        return (imgURL, metaURL)
    }

    static func downsampleIfNeeded(_ image: UIImage, maxDimension: CGFloat) -> UIImage {
        let maxSide = max(image.size.width, image.size.height)
        guard maxSide > maxDimension, maxSide > 1 else {
            return image
        }
        let scale = maxDimension / maxSide
        let targetSize = CGSize(
            width: max(1, (image.size.width * scale).rounded()),
            height: max(1, (image.size.height * scale).rounded())
        )
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        return UIGraphicsImageRenderer(size: targetSize, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
    }
}

/// 自动读取每本 PDF 首页与 EPUB 内嵌封面（或题页排版封面）并缓存，驱动首页 3D 预览与真书开合转场。
@MainActor
public final class BookCoverService {
    public static let shared = BookCoverService()

    private let cache = NSCache<NSString, UIImage>()
    private let pageCountCache = NSCache<NSString, NSNumber>()
    private let pipeline = BookCoverPipeline()

    private init() {
        cache.countLimit = 96
    }

    public func cachedCover(for request: BookCoverRequest) -> UIImage? {
        cache.object(forKey: request.cacheKey as NSString)
    }

    public func cachedPageCount(for request: BookCoverRequest) -> Int? {
        pageCountCache.object(forKey: request.cacheKey as NSString)?.intValue
    }

    public func loadCover(for request: BookCoverRequest) async -> UIImage {
        if let hit = cache.object(forKey: request.cacheKey as NSString) {
            return hit
        }

        let result = await pipeline.loadThumbnail(for: request, pageIndex: 0)
        if !Task.isCancelled {
            cache.setObject(result.image, forKey: request.cacheKey as NSString)
            pageCountCache.setObject(NSNumber(value: result.totalCount), forKey: request.cacheKey as NSString)
        }
        return result.image
    }

    /// 供左侧互动书本/册子缩略预览翻页使用：支持真实加载 PDF 第 N 页或 EPUB 内页章节（索引 0 为封面，1+ 为内页）。
    public func loadInteractivePage(for request: BookCoverRequest, pageIndex: Int) async -> (image: UIImage, totalCount: Int) {
        let safeIdx = max(0, pageIndex)
        let key = "\(request.cacheKey)#p\(safeIdx)" as NSString
        if let hit = cache.object(forKey: key),
           let cnt = pageCountCache.object(forKey: request.cacheKey as NSString)?.intValue {
            return (hit, max(1, cnt))
        }

        let result = await pipeline.loadThumbnail(for: request, pageIndex: safeIdx)
        if !Task.isCancelled {
            cache.setObject(result.image, forKey: key)
            pageCountCache.setObject(NSNumber(value: result.totalCount), forKey: request.cacheKey as NSString)
            if safeIdx == 0 {
                cache.setObject(result.image, forKey: request.cacheKey as NSString)
            }
        }
        return (result.image, result.totalCount)
    }

    public func cancelLoad(for request: BookCoverRequest, pageIndex: Int? = nil) {
        let pipelineRef = pipeline
        Task(priority: .utility) {
            await pipelineRef.cancelLoad(for: request, pageIndex: pageIndex)
        }
    }

    /// 切入纯阅读态时释放内存封面与内页缩略图缓存（保留磁盘缓存供返回首页瞬间重载）。
    public func purgeInMemoryCache() {
        cache.removeAllObjects()
        pageCountCache.removeAllObjects()
    }

    public func clearCache() {
        cache.removeAllObjects()
        pageCountCache.removeAllObjects()
        let pipelineRef = pipeline
        Task(priority: .utility) {
            await pipelineRef.clearDiskCache()
        }
    }

    fileprivate nonisolated static func renderFallbackCoverOffMainThread(for request: BookCoverRequest) -> UIImage {
        switch request {
        case .importedAsset(_, _, let format, let title, let subtitle):
            return renderEditorialTypographicCover(title: title, author: subtitle, badge: format == .epub ? "EPUB" : "PDF")
        case .bundledFixture(_, let title):
            return renderEditorialTypographicCover(title: title, author: "学术期刊样本", badge: "PDF")
        case .builtInMultiPagePDF(let title):
            return renderEditorialTypographicCover(title: title, author: "Yuewen", badge: "PDF")
        case .builtInDemoEPUB(let title, let author):
            return renderEditorialTypographicCover(title: title, author: author, badge: "EPUB")
        }
    }

    fileprivate nonisolated static func renderInteractivePageOffMainThread(for request: BookCoverRequest, pageIndex: Int) -> (UIImage, Int) {
        switch request {
        case .importedAsset(_, let fileURL, let format, let title, let subtitle):
            if format == .epub || fileURL.pathExtension.lowercased() == "epub" {
                if pageIndex == 0 {
                    // 优先按需单条目读取 EPUB coverImageData + 轻量读取 OPF <spine> 计数，避免翻看书架时解析全书章节
                    let meta = EPUBDocumentService.extractCoverMetadata(at: fileURL)
                    let resolvedTitle = (meta.title?.isEmpty == false ? meta.title : nil) ?? title
                    let resolvedAuthor = (meta.author?.isEmpty == false ? meta.author : nil) ?? subtitle
                    let chapterCountEstimate = lightweightEPUBPageCount(at: fileURL)
                    if let imgData = meta.coverImageData,
                       let decoded = downsampleImageData(imgData, maxDimension: 420.0) {
                        return (decoded, chapterCountEstimate)
                    }
                    return (renderEditorialTypographicCover(title: resolvedTitle, author: resolvedAuthor, badge: "EPUB"), chapterCountEstimate)
                }

                if let book = try? EPUBDocumentService.parseBook(at: fileURL) {
                    let count = max(2, 1 + book.chapters.count)
                    let modIdx = pageIndex % count
                    if modIdx == 0 {
                        if let imgData = book.coverImageData,
                           let decoded = downsampleImageData(imgData, maxDimension: 420.0) {
                            return (decoded, count)
                        }
                        return (renderEditorialTypographicCover(title: book.title, author: book.author, badge: "EPUB"), count)
                    } else {
                        let ch = book.chapters[min(modIdx - 1, book.chapters.count - 1)]
                        let excerpt = ch.paragraphs.first(where: { $0.count > 18 }) ?? ch.fullText
                        return (renderEPUBInnerLeafPreview(bookTitle: book.title, chapterNo: ch.index + 1, chapterTitle: ch.title, excerpt: excerpt), count)
                    }
                }
                return (renderEditorialTypographicCover(title: title, author: subtitle, badge: "EPUB"), 1)
            } else {
                if let doc = PDFDocument(url: fileURL) {
                    let count = max(1, doc.pageCount)
                    let clamped = min(pageIndex, count - 1)
                    if let img = renderPDFThumbnail(doc: doc, pageIndex: clamped) {
                        return (img, count)
                    }
                }
                return (renderEditorialTypographicCover(title: title, author: subtitle, badge: "PDF"), 1)
            }

        case .bundledFixture(let name, let title):
            let url = Bundle.main.url(forResource: name, withExtension: "pdf", subdirectory: "Fixtures")
                ?? Bundle.main.url(forResource: name, withExtension: "pdf")
            if let url, let doc = PDFDocument(url: url) {
                let count = max(1, doc.pageCount)
                let clamped = min(pageIndex, count - 1)
                if let img = renderPDFThumbnail(doc: doc, pageIndex: clamped) {
                    return (img, count)
                }
            }
            return (renderEditorialTypographicCover(title: title, author: "学术期刊样本", badge: "PDF"), 1)

        case .builtInMultiPagePDF(let title):
            let tmpURL = FileManager.default.temporaryDirectory.appendingPathComponent("YuewenMultiPageAcademicSample.pdf")
            if FileManager.default.fileExists(atPath: tmpURL.path), let doc = PDFDocument(url: tmpURL) {
                let count = max(1, doc.pageCount)
                let clamped = min(pageIndex, count - 1)
                if let img = renderPDFThumbnail(doc: doc, pageIndex: clamped) {
                    return (img, count)
                }
            }
            let total = 2
            if pageIndex % 2 == 1 {
                return (renderMultiPageSampleSecondPagePreview(title: title), total)
            }
            return (renderMultiPageSampleFirstPagePreview(title: title), total)

        case .builtInDemoEPUB(let title, let author):
            let total = 3
            let mod = pageIndex % total
            if mod == 0 {
                return (renderEditorialTypographicCover(title: title, author: author, badge: "EPUB"), total)
            } else if mod == 1 {
                return (renderEPUBInnerLeafPreview(
                    bookTitle: title,
                    chapterNo: 1,
                    chapterTitle: "Why Active Retrieval Strengthens Memory",
                    excerpt: "When learners engage in active retrieval practice rather than passive re-reading, durable synaptic pathways consolidate more reliably across spaced intervals."
                ), total)
            } else {
                return (renderEPUBInnerLeafPreview(
                    bookTitle: title,
                    chapterNo: 2,
                    chapterTitle: "Distributed Practice & Ink Marginalia",
                    excerpt: "Synthesizing cross-language marginalia reinforces deep semantic retrieval across reading sessions."
                ), total)
            }
        }
    }

    /// 通过 PureZIPArchive 按需读取 container.xml 与 OPF `<spine>` 统计章节数，避免整书解析。
    private nonisolated static func lightweightEPUBPageCount(at fileURL: URL) -> Int {
        guard let entries = try? PureZIPArchive.listEntries(at: fileURL) else {
            return 2
        }
        func extractCaseInsensitive(_ path: String) -> Data? {
            let norm = EPUBDocumentService.normalizeArchivePath(path).lowercased()
            guard let entry = entries.first(where: { EPUBDocumentService.normalizeArchivePath($0.path).lowercased() == norm }) else {
                return nil
            }
            return try? PureZIPArchive.extractEntry(entry, archiveURL: fileURL)
        }

        let containerData = (try? PureZIPArchive.extractEntry(at: "META-INF/container.xml", archiveURL: fileURL))
            ?? extractCaseInsensitive("META-INF/container.xml")
        let opfPath: String? = {
            if let containerData,
               let xml = String(data: containerData, encoding: .utf8),
               let regex = try? NSRegularExpression(pattern: "full-path\\s*=\\s*[\"']([^\"']+)[\"']", options: [.caseInsensitive]),
               let match = regex.firstMatch(in: xml, range: NSRange(location: 0, length: (xml as NSString).length)),
               match.range(at: 1).location != NSNotFound {
                return (xml as NSString).substring(with: match.range(at: 1))
            }
            return entries.first(where: { $0.path.lowercased().hasSuffix(".opf") })?.path
        }()

        guard let opfPath,
              let opfData = (try? PureZIPArchive.extractEntry(at: opfPath, archiveURL: fileURL)) ?? extractCaseInsensitive(opfPath),
              let opfXML = String(data: opfData, encoding: .utf8) else {
            return 2
        }

        let spineSlice: String
        if let spineRegex = try? NSRegularExpression(pattern: "<spine\\b[^>]*>([\\s\\S]*?)</spine>", options: [.caseInsensitive]),
           let spineMatch = spineRegex.firstMatch(in: opfXML, range: NSRange(location: 0, length: (opfXML as NSString).length)),
           spineMatch.range(at: 1).location != NSNotFound {
            spineSlice = (opfXML as NSString).substring(with: spineMatch.range(at: 1))
        } else {
            spineSlice = opfXML
        }

        guard let itemrefRegex = try? NSRegularExpression(pattern: "<itemref\\b", options: [.caseInsensitive]) else {
            return 2
        }
        let spineCount = itemrefRegex.numberOfMatches(in: spineSlice, range: NSRange(location: 0, length: (spineSlice as NSString).length))
        return max(2, 1 + spineCount)
    }

    private nonisolated static func downsampleImageData(_ data: Data, maxDimension: CGFloat) -> UIImage? {
        let sourceOpts: [CFString: Any] = [kCGImageSourceShouldCache: false]
        if let source = CGImageSourceCreateWithData(data as CFData, sourceOpts as CFDictionary) {
            let thumbOpts: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: Int(maxDimension)
            ]
            if let cgThumb = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOpts as CFDictionary) {
                return UIImage(cgImage: cgThumb, scale: 1.0, orientation: .up)
            }
        }
        guard let decoded = UIImage(data: data) else { return nil }
        let maxSide = max(decoded.size.width, decoded.size.height)
        guard maxSide > maxDimension, maxSide > 1 else { return decoded }
        let scale = maxDimension / maxSide
        let targetSize = CGSize(
            width: max(1, (decoded.size.width * scale).rounded()),
            height: max(1, (decoded.size.height * scale).rounded())
        )
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        return UIGraphicsImageRenderer(size: targetSize, format: format).image { _ in
            decoded.draw(in: CGRect(origin: .zero, size: targetSize))
        }
    }

    private nonisolated static func renderPDFThumbnail(doc: PDFDocument, pageIndex: Int) -> UIImage? {
        guard let page = doc.page(at: pageIndex) else {
            return nil
        }
        let mediaBox = page.bounds(for: .cropBox)
        guard mediaBox.width > 1, mediaBox.height > 1 else { return nil }
        let maxSide: CGFloat = 420.0
        let scale = min(maxSide / mediaBox.width, maxSide / mediaBox.height)
        let targetSize = CGSize(
            width: max(120, (mediaBox.width * scale).rounded()),
            height: max(120, (mediaBox.height * scale).rounded())
        )
        let thumb = page.thumbnail(of: targetSize, for: .cropBox)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        return renderer.image { ctx in
            UIColor(red: 0.992, green: 0.996, blue: 0.990, alpha: 1.0).setFill()
            ctx.fill(CGRect(origin: .zero, size: targetSize))
            thumb.draw(in: CGRect(origin: .zero, size: targetSize))
        }
    }

    private nonisolated static func renderMultiPageSampleSecondPagePreview(title: String) -> UIImage {
        let size = CGSize(width: 420, height: 560)
        return UIGraphicsImageRenderer(size: size).image { ctx in
            let cg = ctx.cgContext
            UIColor(red: 0.988, green: 0.992, blue: 0.984, alpha: 1.0).setFill()
            cg.fill(CGRect(origin: .zero, size: size))
            UIColor(red: 0.863, green: 0.486, blue: 0.212, alpha: 1.0).setFill()
            cg.fill(CGRect(x: 34, y: 38, width: 42, height: 3))

            let titleAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 17, weight: .bold),
                .foregroundColor: UIColor(red: 0.08, green: 0.15, blue: 0.12, alpha: 1.0)
            ]
            "2. Active Retrieval & Cognitive Load · Page 2".draw(in: CGRect(x: 34, y: 54, width: 352, height: 48), withAttributes: titleAttrs)

            let bodyAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont(name: "Georgia", size: 13) ?? UIFont.systemFont(ofSize: 13),
                .foregroundColor: UIColor(red: 0.16, green: 0.22, blue: 0.19, alpha: 1.0)
            ]
            "Learners practicing active retrieval strengthen durable synaptic pathways over spaced intervals, significantly outperforming passive re-reading under comparable cognitive load.".draw(in: CGRect(x: 34, y: 122, width: 352, height: 300), withAttributes: bodyAttrs)

            let labelAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 10, weight: .medium),
                .foregroundColor: UIColor(red: 0.40, green: 0.50, blue: 0.45, alpha: 1.0)
            ]
            "\(title) · Page 2".draw(in: CGRect(x: 34, y: 510, width: 352, height: 24), withAttributes: labelAttrs)
        }
    }

    private nonisolated static func renderEPUBInnerLeafPreview(
        bookTitle: String,
        chapterNo: Int,
        chapterTitle: String,
        excerpt: String
    ) -> UIImage {
        let size = CGSize(width: 420, height: 560)
        return UIGraphicsImageRenderer(size: size).image { ctx in
            let cg = ctx.cgContext
            UIColor(red: 0.984, green: 0.953, blue: 0.894, alpha: 1.0).setFill()
            cg.fill(CGRect(origin: .zero, size: size))

            UIColor(red: 0.812, green: 0.400, blue: 0.192, alpha: 1.0).setFill()
            cg.fill(CGRect(x: 36, y: 42, width: 32, height: 2.5))

            let kAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedSystemFont(ofSize: 11, weight: .bold),
                .foregroundColor: UIColor(red: 0.812, green: 0.400, blue: 0.192, alpha: 1.0)
            ]
            String(format: "CHAPTER %02d · %@", chapterNo, bookTitle).draw(in: CGRect(x: 36, y: 54, width: 348, height: 22), withAttributes: kAttrs)

            let chAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont(name: "IowanOldStyle-Bold", size: 22) ?? UIFont.systemFont(ofSize: 22, weight: .bold),
                .foregroundColor: UIColor(red: 0.055, green: 0.137, blue: 0.102, alpha: 1.0)
            ]
            chapterTitle.draw(in: CGRect(x: 36, y: 86, width: 348, height: 90), withAttributes: chAttrs)

            let bodyAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont(name: "Georgia", size: 13.5) ?? UIFont.systemFont(ofSize: 13.5),
                .foregroundColor: UIColor(red: 0.12, green: 0.18, blue: 0.15, alpha: 1.0)
            ]
            excerpt.draw(in: CGRect(x: 36, y: 196, width: 348, height: 300), withAttributes: bodyAttrs)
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
