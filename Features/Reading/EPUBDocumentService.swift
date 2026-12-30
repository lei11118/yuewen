import Foundation

/// EPUB 章节内部结构化排版块（支持多级标题、引用段、按需插图与分隔线）。
public enum EPUBContentBlock: Hashable, Codable, Sendable {
    case heading(level: Int, text: String)
    case paragraph(text: String, isQuote: Bool)
    case image(archivePath: String, alt: String)
    case thematicBreak
}

public struct EPUBChapter: Identifiable, Hashable, Sendable {
    public let id: String
    public let index: Int
    public let title: String
    public let paragraphs: [String]
    public let level: Int
    public let href: String?
    public let blocks: [EPUBContentBlock]

    public init(
        id: String,
        index: Int,
        title: String,
        paragraphs: [String],
        level: Int = 0,
        href: String? = nil,
        blocks: [EPUBContentBlock] = []
    ) {
        self.id = id
        self.index = index
        self.title = title
        self.paragraphs = paragraphs
        self.level = level
        self.href = href
        self.blocks = blocks
    }

    public var fullText: String {
        paragraphs.joined(separator: "\n\n")
    }
}

public struct EPUBBookContent: Hashable, Sendable {
    public let title: String
    public let author: String
    public let chapters: [EPUBChapter]
    public let coverImageData: Data?
    public let sourceArchiveURL: URL?
    private let embeddedResources: [String: Data]

    public init(
        title: String,
        author: String,
        chapters: [EPUBChapter],
        coverImageData: Data? = nil,
        sourceArchiveURL: URL? = nil,
        embeddedResources: [String: Data] = [:]
    ) {
        self.title = title
        self.author = author
        self.chapters = chapters
        self.coverImageData = coverImageData
        self.sourceArchiveURL = sourceArchiveURL
        self.embeddedResources = embeddedResources
    }

    /// 按需读取 EPUB 内部图片/资源字节：磁盘文件优先使用 `PureZIPArchive` 单条目偏移解压，内存包使用延迟索引。
    public func loadResourceData(archivePath: String) -> Data? {
        let normalized = EPUBDocumentService.normalizeArchivePath(archivePath)
        if let direct = embeddedResources[normalized] ?? embeddedResources[archivePath] {
            return direct
        }
        if let url = sourceArchiveURL {
            return EPUBDocumentService.loadResourceData(archivePath: normalized, from: url)
        }
        return nil
    }
}

public enum EPUBParseError: LocalizedError, Sendable {
    case unreadableFile(String)
    case missingContainerOrOPF
    case emptySpine

    public var errorDescription: String? {
        switch self {
        case .unreadableFile(let reason):
            return "EPUB 读取失败：\(reason)"
        case .missingContainerOrOPF:
            return "无效的 EPUB 结构（缺少 container.xml 或 OPF 目录清单）。"
        case .emptySpine:
            return "该 EPUB 未包含可阅读的正文章节。"
        }
    }
}

/// 纯 Swift 无外部依赖 EPUB 2/3 解析器：
/// - 通过 `PureZIPArchive` 中央目录索引实现按需单条目解压（打开长篇插图 EPUB 时不一次性解压全部图片）；
/// - 严格遵循 4 级目录标题优先级：`EPUB 3 nav.xhtml` -> `EPUB 2 toc.ncx` -> `章节 XHTML DOM (h1..h3 / title|aria-label / img[alt] / <title>)` -> 兜底章节名；
/// - 完整支持 `.` 与 `..` 相对路径归一化与 `#fragment` 剥离，折叠块内软折行并保留 `.image` / `.thematicBreak` / `.paragraph(isQuote:)`。
public enum EPUBDocumentService {

    public static func parseBook(at fileURL: URL) throws -> EPUBBookContent {
        try parseBookCore(source: .url(fileURL), fallbackTitle: fileURL.deletingPathExtension().lastPathComponent) {
            // 同步解析保持零阻塞检查
        }
    }

    public static func parseBook(from archiveData: Data, fallbackTitle: String = "EPUB 电子书") throws -> EPUBBookContent {
        try parseBookCore(source: .data(archiveData), fallbackTitle: fallbackTitle) {
            // 同步解析保持零阻塞检查
        }
    }

    public static func parseBookAsync(at fileURL: URL) async throws -> EPUBBookContent {
        try Task.checkCancellation()
        return try await Task.detached(priority: .userInitiated) {
            try parseBookCore(source: .url(fileURL), fallbackTitle: fileURL.deletingPathExtension().lastPathComponent) {
                try Task.checkCancellation()
            }
        }.value
    }

    public static func parseBookAsync(from archiveData: Data, fallbackTitle: String = "EPUB 电子书") async throws -> EPUBBookContent {
        try Task.checkCancellation()
        return try await Task.detached(priority: .userInitiated) {
            try parseBookCore(source: .data(archiveData), fallbackTitle: fallbackTitle) {
                try Task.checkCancellation()
            }
        }.value
    }

    /// 从磁盘 EPUB 中按需单条目解压指定相对归档路径的资源数据（用于渲染期插图按需加载）。
    public static func loadResourceData(archivePath: String, from archiveURL: URL) -> Data? {
        let normalized = normalizeArchivePath(archivePath)
        guard !normalized.isEmpty else { return nil }
        if let exact = try? PureZIPArchive.extractEntry(at: normalized, archiveURL: archiveURL) {
            return exact
        }
        guard let entries = try? PureZIPArchive.listEntries(at: archiveURL) else { return nil }
        let lower = normalized.lowercased()
        if let match = entries.first(where: { normalizeArchivePath($0.path).lowercased() == lower }) {
            return try? PureZIPArchive.extractEntry(match, archiveURL: archiveURL)
        }
        return nil
    }

    /// 轻量提取 EPUB 内嵌封面（按需单条目解压 container.xml / .opf / 封面图片，避免全量解压整包）。
    public static func extractCoverMetadata(at fileURL: URL) -> (title: String?, author: String?, coverImageData: Data?) {
        guard let reader = try? ArchiveReader(source: .url(fileURL)) else {
            return (nil, nil, nil)
        }
        guard let (opfPath, opfData) = resolveOPF(using: reader) else {
            return (nil, nil, nil)
        }
        let opfParsed = OPFPackageDelegate.parse(data: opfData)
        let opfDirectory = archiveDirectory(of: opfPath)
        let cover = resolveCoverImage(using: reader, opfParsed: opfParsed, opfDirectory: opfDirectory)
        return (opfParsed.title, opfParsed.author, cover?.data)
    }

    public static func makePageTextLayer(
        for chapter: EPUBChapter,
        documentFingerprint: String
    ) -> PageTextLayer {
        _ = documentFingerprint
        let joined = chapter.fullText
        let fullLength = (joined as NSString).length
        var runs: [OriginalTextRun] = []
        var mappings: [NormalizedMappingEntry] = []
        var offset = 0
        for (idx, para) in chapter.paragraphs.enumerated() {
            let len = (para as NSString).length
            let range = UTF16Range(location: offset, length: len)
            runs.append(
                OriginalTextRun(
                    pageIndex: chapter.index,
                    text: para,
                    bounds: PDFPageRect(x: 48, y: CGFloat(max(40, 740 - idx * 28)), width: 516, height: 22),
                    readingRange: range
                )
            )
            mappings.append(NormalizedMappingEntry(normalizedRange: range, readingRange: range))
            offset += len + 2
        }
        if mappings.isEmpty && fullLength > 0 {
            let r = UTF16Range(location: 0, length: fullLength)
            mappings.append(NormalizedMappingEntry(normalizedRange: r, readingRange: r))
        }
        return PageTextLayer(
            pageIndex: chapter.index,
            sourceKind: .nativePDF,
            originalRuns: runs,
            readingText: joined,
            normalizedText: joined,
            mappingEntries: mappings
        )
    }

    /// 构造标准无外部依赖 `.epub` 文件，用于内置样书与自动化单元测试。
    public static func buildSampleEPUBData(
        title: String,
        author: String,
        chapters: [(title: String, bodyHTML: String)]
    ) -> Data {
        let mimetypeData = Data("application/epub+zip".utf8)
        let containerXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
          <rootfiles>
            <rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>
          </rootfiles>
        </container>
        """

        var manifestLines: [String] = []
        var spineLines: [String] = []
        var extraEntries: [(name: String, data: Data)] = []

        for (i, ch) in chapters.enumerated() {
            let id = "chap\(i + 1)"
            let fname = "\(id).xhtml"
            manifestLines.append("    <item id=\"\(id)\" href=\"\(fname)\" media-type=\"application/xhtml+xml\"/>")
            spineLines.append("    <itemref idref=\"\(id)\"/>")
            let escapedChapterTitle = escapeXMLText(ch.title)
            let xhtml = """
            <?xml version="1.0" encoding="utf-8"?>
            <html xmlns="http://www.w3.org/1999/xhtml">
              <head><title>\(escapedChapterTitle)</title></head>
              <body>
                <h1>\(escapedChapterTitle)</h1>
                \(ch.bodyHTML)
              </body>
            </html>
            """
            extraEntries.append(("OEBPS/\(fname)", Data(xhtml.utf8)))
        }

        let opfXML = """
        <?xml version="1.0" encoding="utf-8"?>
        <package xmlns="http://www.idpf.org/2007/opf" version="3.0">
          <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
            <dc:title>\(escapeXMLText(title))</dc:title>
            <dc:creator>\(escapeXMLText(author))</dc:creator>
          </metadata>
          <manifest>
        \(manifestLines.joined(separator: "\n"))
          </manifest>
          <spine>
        \(spineLines.joined(separator: "\n"))
          </spine>
        </package>
        """

        var entries: [(name: String, data: Data)] = [
            ("mimetype", mimetypeData),
            ("META-INF/container.xml", Data(containerXML.utf8)),
            ("OEBPS/content.opf", Data(opfXML.utf8))
        ]
        entries.append(contentsOf: extraEntries)
        return PureZIPArchive.encode(entries: entries)
    }

    // MARK: - Core On-Demand Parser

    private enum ArchiveSource {
        case url(URL)
        case data(Data)
    }

    private struct ArchiveReader {
        let source: ArchiveSource
        let entries: [ZIPCentralDirectoryEntry]
        let exactByNormalized: [String: ZIPCentralDirectoryEntry]
        let lowerByNormalized: [String: ZIPCentralDirectoryEntry]

        init(source: ArchiveSource) throws {
            self.source = source
            switch source {
            case .url(let url):
                self.entries = try PureZIPArchive.listEntries(at: url)
            case .data(let data):
                self.entries = try PureZIPArchive.listEntries(data)
            }
            var exact: [String: ZIPCentralDirectoryEntry] = [:]
            var lower: [String: ZIPCentralDirectoryEntry] = [:]
            exact.reserveCapacity(entries.count)
            lower.reserveCapacity(entries.count)
            for entry in entries {
                let norm = EPUBDocumentService.normalizeArchivePath(entry.path)
                if exact[norm] == nil {
                    exact[norm] = entry
                }
                let lc = norm.lowercased()
                if lower[lc] == nil {
                    lower[lc] = entry
                }
            }
            self.exactByNormalized = exact
            self.lowerByNormalized = lower
        }

        func entry(forArchivePath rawPath: String) -> ZIPCentralDirectoryEntry? {
            let norm = EPUBDocumentService.normalizeArchivePath(rawPath)
            if let hit = exactByNormalized[norm] {
                return hit
            }
            return lowerByNormalized[norm.lowercased()]
        }

        func extract(_ rawPath: String) -> Data? {
            guard let entry = entry(forArchivePath: rawPath) else { return nil }
            return extract(entry: entry)
        }

        func extract(entry: ZIPCentralDirectoryEntry) -> Data? {
            switch source {
            case .url(let url):
                return try? PureZIPArchive.extractEntry(entry, archiveURL: url)
            case .data(let data):
                return try? PureZIPArchive.extractEntry(entry, archiveData: data)
            }
        }
    }

    private struct TOCEntryInfo {
        let title: String
        let level: Int
    }

    private static func parseBookCore(
        source: ArchiveSource,
        fallbackTitle: String,
        checkCancellation: () throws -> Void
    ) throws -> EPUBBookContent {
        let reader: ArchiveReader
        do {
            reader = try ArchiveReader(source: source)
        } catch {
            throw EPUBParseError.unreadableFile(error.localizedDescription)
        }

        try checkCancellation()
        guard let (opfPath, opfData) = resolveOPF(using: reader) else {
            throw EPUBParseError.missingContainerOrOPF
        }

        let opfParsed = OPFPackageDelegate.parse(data: opfData)
        let opfDirectory = archiveDirectory(of: opfPath)
        let title = opfParsed.title?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            ? (opfParsed.title ?? fallbackTitle)
            : fallbackTitle
        let authorRaw = opfParsed.author?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let author = authorRaw.isEmpty ? "未知作者" : authorRaw

        let coverResolved = resolveCoverImage(using: reader, opfParsed: opfParsed, opfDirectory: opfDirectory)
        let coverArchivePath = coverResolved?.archivePath.lowercased()

        // 1级与2级目录映射表（同时支持精确含 fragment 与剥离 fragment 的规范归档路径）
        let navTOC = parseNavXHTMLTOC(using: reader, opfParsed: opfParsed, opfDirectory: opfDirectory)
        let ncxTOC = parseNCXTOC(using: reader, opfParsed: opfParsed, opfDirectory: opfDirectory)
        let guideCoverPath = opfParsed.guideCoverHref.map {
            resolveArchivePath($0, relativeTo: opfDirectory).lowercased()
        }

        var chapters: [EPUBChapter] = []
        var fallbackCoverOnlyChapter: EPUBChapter?
        var referencedImagePaths = Set<String>()

        for (idx, idref) in opfParsed.spineItemIDs.enumerated() {
            try checkCancellation()
            guard let rawHref = opfParsed.manifestHrefs[idref] else { continue }
            let chapterArchivePath = resolveArchivePath(rawHref, relativeTo: opfDirectory)
            let chapterLookupPath = reader.entry(forArchivePath: chapterArchivePath) != nil
                ? chapterArchivePath
                : resolveArchivePath(rawHref, relativeTo: "")

            guard let htmlData = reader.extract(chapterLookupPath),
                  let rawHTML = decodeHTMLData(htmlData) else {
                continue
            }

            let chapterDir = archiveDirectory(of: chapterLookupPath)
            let extracted = extractStructuredChapter(
                fromHTML: rawHTML,
                chapterDirectory: chapterDir,
                fallbackIndex: chapters.count
            )
            guard !extracted.blocks.isEmpty else { continue }

            let tocHit = lookupTOCTitle(
                rawHref: rawHref,
                resolvedArchivePath: chapterLookupPath,
                navTOC: navTOC,
                ncxTOC: ncxTOC
            )
            let finalTitle: String = {
                if let tocTitle = tocHit?.title, !tocTitle.isEmpty {
                    return tocTitle
                }
                if let domTitle = extracted.domTitle, !domTitle.isEmpty {
                    return domTitle
                }
                return "第 \(chapters.count + 1) 章"
            }()
            let finalLevel = tocHit?.level ?? 0

            // 若当前 spine 项仅为封面图包装页（无正文文本且唯一图片即封面图，或 guide 标记为 cover 且无正文），
            // 在已有精装封面页时避免重复占章；若全书无其他章节则保留。
            let isCoverOnlyPage: Bool = {
                guard coverResolved != nil, extracted.paragraphs.isEmpty else { return false }
                if let guideCoverPath, guideCoverPath == chapterLookupPath.lowercased() {
                    return true
                }
                let imgPaths = extracted.blocks.compactMap { block -> String? in
                    if case .image(let path, _) = block { return path.lowercased() }
                    return nil
                }
                return imgPaths.count == 1 && imgPaths[0] == coverArchivePath
            }()

            if isCoverOnlyPage {
                if fallbackCoverOnlyChapter == nil {
                    fallbackCoverOnlyChapter = EPUBChapter(
                        id: idref + "_\(idx)",
                        index: 0,
                        title: finalTitle,
                        paragraphs: extracted.paragraphs,
                        level: finalLevel,
                        href: chapterLookupPath,
                        blocks: extracted.blocks
                    )
                }
                continue
            }

            for block in extracted.blocks {
                if case .image(let imgPath, _) = block {
                    referencedImagePaths.insert(imgPath)
                }
            }

            chapters.append(
                EPUBChapter(
                    id: idref + "_\(idx)",
                    index: chapters.count,
                    title: finalTitle,
                    paragraphs: extracted.paragraphs,
                    level: finalLevel,
                    href: chapterLookupPath,
                    blocks: extracted.blocks
                )
            )
        }

        if chapters.isEmpty, let coverChapter = fallbackCoverOnlyChapter {
            for block in coverChapter.blocks {
                if case .image(let imgPath, _) = block {
                    referencedImagePaths.insert(imgPath)
                }
            }
            chapters.append(coverChapter)
        }

        guard !chapters.isEmpty else {
            throw EPUBParseError.emptySpine
        }

        // 磁盘 URL 解析时绝不预解压章节插图进内存；仅当来源为纯内存 Data 时才提取已引用插图供渲染。
        var embeddedResources: [String: Data] = [:]
        let sourceURL: URL?
        switch source {
        case .url(let url):
            sourceURL = url
        case .data:
            sourceURL = nil
            for imgPath in referencedImagePaths {
                if let data = reader.extract(imgPath) {
                    embeddedResources[normalizeArchivePath(imgPath)] = data
                }
            }
        }

        return EPUBBookContent(
            title: title,
            author: author,
            chapters: chapters,
            coverImageData: coverResolved?.data,
            sourceArchiveURL: sourceURL,
            embeddedResources: embeddedResources
        )
    }

    private static func resolveOPF(using reader: ArchiveReader) -> (path: String, data: Data)? {
        let opfPath: String
        if let containerData = reader.extract("META-INF/container.xml"),
           let resolved = ContainerXMLDelegate.parseRootfilePath(data: containerData),
           !resolved.isEmpty {
            opfPath = normalizeArchivePath(resolved)
        } else if let candidate = reader.entries.first(where: { $0.path.lowercased().hasSuffix(".opf") }) {
            opfPath = normalizeArchivePath(candidate.path)
        } else {
            return nil
        }

        guard let opfData = reader.extract(opfPath) else {
            return nil
        }
        return (opfPath, opfData)
    }

    private static func resolveCoverImage(
        using reader: ArchiveReader,
        opfParsed: OPFPackageDelegate.Output,
        opfDirectory: String
    ) -> (archivePath: String, data: Data)? {
        var candidatePaths: [String] = []
        if let propID = opfParsed.coverPropertyID, let href = opfParsed.manifestHrefs[propID] {
            candidatePaths.append(resolveArchivePath(href, relativeTo: opfDirectory))
        }
        if let metaID = opfParsed.coverMetaID, let href = opfParsed.manifestHrefs[metaID] {
            candidatePaths.append(resolveArchivePath(href, relativeTo: opfDirectory))
        }
        for (id, href) in opfParsed.manifestHrefs {
            let lowerID = id.lowercased()
            let lowerHref = href.lowercased()
            let isImage = lowerHref.hasSuffix(".png") || lowerHref.hasSuffix(".jpg")
                || lowerHref.hasSuffix(".jpeg") || lowerHref.hasSuffix(".webp") || lowerHref.hasSuffix(".gif")
            if isImage && (lowerID.contains("cover") || lowerHref.contains("cover")) {
                candidatePaths.append(resolveArchivePath(href, relativeTo: opfDirectory))
            }
        }
        for path in candidatePaths {
            if let data = reader.extract(path) {
                return (path, data)
            }
        }
        for entry in reader.entries {
            let lower = entry.path.lowercased()
            if lower.contains("cover") && (lower.hasSuffix(".png") || lower.hasSuffix(".jpg") || lower.hasSuffix(".jpeg")) {
                if let data = reader.extract(entry: entry) {
                    return (normalizeArchivePath(entry.path), data)
                }
            }
        }
        return nil
    }

    private static func parseNavXHTMLTOC(
        using reader: ArchiveReader,
        opfParsed: OPFPackageDelegate.Output,
        opfDirectory: String
    ) -> [String: TOCEntryInfo] {
        guard let navID = opfParsed.navPropertyID,
              let navHref = opfParsed.manifestHrefs[navID] else {
            return [:]
        }
        let navPath = resolveArchivePath(navHref, relativeTo: opfDirectory)
        guard let navData = reader.extract(navPath),
              let navHTML = decodeHTMLData(navData) else {
            return [:]
        }
        let navDir = archiveDirectory(of: navPath)
        return extractNavLinks(from: navHTML, baseDirectory: navDir)
    }

    private static func parseNCXTOC(
        using reader: ArchiveReader,
        opfParsed: OPFPackageDelegate.Output,
        opfDirectory: String
    ) -> [String: TOCEntryInfo] {
        var ncxPath: String?
        if let tocID = opfParsed.spineTocID, let href = opfParsed.manifestHrefs[tocID] {
            ncxPath = resolveArchivePath(href, relativeTo: opfDirectory)
        } else if let ncxManifestID = opfParsed.ncxItemID, let href = opfParsed.manifestHrefs[ncxManifestID] {
            ncxPath = resolveArchivePath(href, relativeTo: opfDirectory)
        } else if let entry = reader.entries.first(where: { $0.path.lowercased().hasSuffix(".ncx") }) {
            ncxPath = normalizeArchivePath(entry.path)
        }

        guard let ncxPath, let ncxData = reader.extract(ncxPath) else {
            return [:]
        }
        let ncxDir = archiveDirectory(of: ncxPath)
        let points = NCXParserDelegate.parse(data: ncxData)
        var map: [String: TOCEntryInfo] = [:]
        for pt in points {
            let cleanTitle = collapseInlineWhitespace(decodeHTMLEntities(pt.title))
            guard !cleanTitle.isEmpty else { continue }
            let resolvedWithFrag = resolveArchivePath(pt.src, relativeTo: ncxDir, stripFragment: false).lowercased()
            let resolvedBase = resolveArchivePath(pt.src, relativeTo: ncxDir, stripFragment: true).lowercased()
            let info = TOCEntryInfo(title: cleanTitle, level: pt.level)
            if !resolvedWithFrag.isEmpty && map[resolvedWithFrag] == nil {
                map[resolvedWithFrag] = info
            }
            if !resolvedBase.isEmpty && map[resolvedBase] == nil {
                map[resolvedBase] = info
            }
        }
        return map
    }

    private static func lookupTOCTitle(
        rawHref: String,
        resolvedArchivePath: String,
        navTOC: [String: TOCEntryInfo],
        ncxTOC: [String: TOCEntryInfo]
    ) -> TOCEntryInfo? {
        let normBase = normalizeArchivePath(resolvedArchivePath).lowercased()
        let normFull = stripQueryOnly(rawHref).removingPercentEncoding?.lowercased() ?? rawHref.lowercased()
        if let hit = navTOC[normBase] ?? navTOC[normFull] {
            return hit
        }
        if let hit = ncxTOC[normBase] ?? ncxTOC[normFull] {
            return hit
        }
        // 文件名尾段回退匹配（防止部分非标 NCX 缺少子目录前缀）
        let lastComponent = (normBase as NSString).lastPathComponent
        if !lastComponent.isEmpty {
            if let hit = navTOC.first(where: { ($0.key as NSString).lastPathComponent == lastComponent })?.value {
                return hit
            }
            if let hit = ncxTOC.first(where: { ($0.key as NSString).lastPathComponent == lastComponent })?.value {
                return hit
            }
        }
        return nil
    }

    // MARK: - Path Normalization

    public static func normalizeArchivePath(_ raw: String) -> String {
        resolveArchivePath(raw, relativeTo: "", stripFragment: true)
    }

    public static func resolveArchivePath(
        _ rawHref: String,
        relativeTo baseDirectory: String,
        stripFragment: Bool = true
    ) -> String {
        var working = rawHref.trimmingCharacters(in: .whitespacesAndNewlines)
        if stripFragment {
            if let hashIdx = working.firstIndex(of: "#") {
                working = String(working[..<hashIdx])
            }
        }
        if let queryIdx = working.firstIndex(of: "?") {
            working = String(working[..<queryIdx])
        }
        if let decoded = working.removingPercentEncoding {
            working = decoded
        }
        working = working.replacingOccurrences(of: "\\", with: "/")

        let combined: String
        if working.hasPrefix("/") || baseDirectory.isEmpty {
            combined = working
        } else {
            combined = baseDirectory.replacingOccurrences(of: "\\", with: "/") + "/" + working
        }

        var segments: [String] = []
        for part in combined.split(separator: "/", omittingEmptySubsequences: true) {
            if part == "." {
                continue
            } else if part == ".." {
                if !segments.isEmpty {
                    segments.removeLast()
                }
            } else {
                segments.append(String(part))
            }
        }
        return segments.joined(separator: "/")
    }

    private static func stripQueryOnly(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let q = s.firstIndex(of: "?") {
            s = String(s[..<q])
        }
        return s.replacingOccurrences(of: "\\", with: "/")
    }

    private static func archiveDirectory(of archivePath: String) -> String {
        let norm = normalizeArchivePath(archivePath)
        guard let slash = norm.lastIndex(of: "/") else { return "" }
        return String(norm[..<slash])
    }

    // MARK: - EPUB 3 Nav TOC Extraction

    private static func extractNavLinks(from html: String, baseDirectory: String) -> [String: TOCEntryInfo] {
        let cleaned = stripCommentsScriptsAndStyles(html)
        guard let navRegex = try? NSRegularExpression(
            pattern: "<nav\\b([^>]*)>([\\s\\S]*?)</nav>",
            options: [.caseInsensitive]
        ) else {
            return [:]
        }
        let ns = cleaned as NSString
        let navMatches = navRegex.matches(in: cleaned, range: NSRange(location: 0, length: ns.length))
        var chosenNavBody: String?
        for m in navMatches {
            let attrs = ns.substring(with: m.range(at: 1)).lowercased()
            let body = ns.substring(with: m.range(at: 2))
            if attrs.contains("epub:type=\"toc\"") || attrs.contains("epub:type='toc'")
                || attrs.contains("role=\"doc-toc\"") || attrs.contains("role='doc-toc'") {
                chosenNavBody = body
                break
            }
            if chosenNavBody == nil && body.range(of: "<ol\\b", options: [.regularExpression, .caseInsensitive]) != nil {
                chosenNavBody = body
            }
        }
        guard let navBody = chosenNavBody else { return [:] }

        var map: [String: TOCEntryInfo] = [:]
        guard let tokenRegex = try? NSRegularExpression(
            pattern: "<(/?)(ol|ul)\\b[^>]*>|<a\\b([^>]*)>([\\s\\S]*?)</a>",
            options: [.caseInsensitive]
        ) else {
            return [:]
        }
        let bodyNS = navBody as NSString
        let matches = tokenRegex.matches(in: navBody, range: NSRange(location: 0, length: bodyNS.length))
        var olDepth = 0
        for m in matches {
            let listTagRange = m.range(at: 2)
            if listTagRange.location != NSNotFound {
                let isClosing = bodyNS.substring(with: m.range(at: 1)) == "/"
                if isClosing {
                    olDepth = max(0, olDepth - 1)
                } else {
                    olDepth += 1
                }
                continue
            }
            if m.range(at: 3).location != NSNotFound {
                let attrs = bodyNS.substring(with: m.range(at: 3))
                let inner = bodyNS.substring(with: m.range(at: 4))
                guard let href = extractAttribute("href", from: attrs) else { continue }
                let label = collapseInlineWhitespace(decodeHTMLEntities(stripAllTags(inner)))
                guard !label.isEmpty else { continue }
                let level = max(0, olDepth - 1)
                let withFrag = resolveArchivePath(href, relativeTo: baseDirectory, stripFragment: false).lowercased()
                let baseOnly = resolveArchivePath(href, relativeTo: baseDirectory, stripFragment: true).lowercased()
                let info = TOCEntryInfo(title: label, level: level)
                if !withFrag.isEmpty && map[withFrag] == nil {
                    map[withFrag] = info
                }
                if !baseOnly.isEmpty && map[baseOnly] == nil {
                    map[baseOnly] = info
                }
            }
        }
        return map
    }

    // MARK: - Structured HTML/XHTML Chapter Extraction

    private struct ExtractedChapter {
        let domTitle: String?
        let blocks: [EPUBContentBlock]
        let paragraphs: [String]
    }

    private static func extractStructuredChapter(
        fromHTML rawHTML: String,
        chapterDirectory: String,
        fallbackIndex _: Int
    ) -> ExtractedChapter {
        let noComments = stripCommentsScriptsAndStyles(rawHTML)

        // 提取 <head><title> 作为 DOM 第 4 级备选标题
        var headTitle: String?
        if let titleRange = noComments.range(of: "<title[^>]*>([\\s\\S]*?)</title>", options: [.regularExpression, .caseInsensitive]) {
            let inner = stripAllTags(String(noComments[titleRange]))
            let cleaned = collapseInlineWhitespace(decodeHTMLEntities(inner))
            if !cleaned.isEmpty {
                headTitle = cleaned
            }
        }

        // 只扫描 <body> 内部（若无 <body> 则移除 <head> 后全量扫描）
        let bodyContent: String
        if let bodyMatch = bodyRegex?.firstMatch(in: noComments, range: NSRange(location: 0, length: (noComments as NSString).length)),
           bodyMatch.range(at: 1).location != NSNotFound {
            bodyContent = (noComments as NSString).substring(with: bodyMatch.range(at: 1))
        } else {
            bodyContent = noComments.replacingOccurrences(
                of: "<head[^>]*>[\\s\\S]*?</head>",
                with: "",
                options: [.regularExpression, .caseInsensitive]
            )
        }

        var blocks: [EPUBContentBlock] = []
        var visibleHeadingTitle: String?
        var attrHeadingTitle: String?
        var firstImageAltTitle: String?

        var buffer = ""
        var activeHeadingLevel: Int?
        var activeHeadingAttrTitle: String?
        var quoteDepth = 0
        var activeBlockquoteHasInnerParagraph = false
        var listItemActive = false

        func flushBuffer(forceQuote: Bool? = nil) {
            let decoded = decodeHTMLEntities(buffer)
            let collapsed = collapseInlineWhitespace(decoded)
            buffer.removeAll(keepingCapacity: true)
            guard !collapsed.isEmpty else { return }

            if let hLevel = activeHeadingLevel {
                blocks.append(.heading(level: hLevel, text: collapsed))
                if hLevel <= 3 && visibleHeadingTitle == nil {
                    visibleHeadingTitle = collapsed
                }
            } else {
                let text = listItemActive && !collapsed.hasPrefix("•") ? "• \(collapsed)" : collapsed
                let isQ = forceQuote ?? (quoteDepth > 0)
                blocks.append(.paragraph(text: text, isQuote: isQ))
            }
        }

        let ns = bodyContent as NSString
        let matches = tagOrTextRegex?.matches(in: bodyContent, range: NSRange(location: 0, length: ns.length)) ?? []

        for match in matches {
            let token = ns.substring(with: match.range)
            if token.hasPrefix("<") {
                let inner = String(token.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !inner.isEmpty else { continue }
                let isClosing = inner.hasPrefix("/")
                let isSelfClosing = inner.hasSuffix("/")
                let rawBody = isClosing ? String(inner.dropFirst()) : (isSelfClosing ? String(inner.dropLast()) : inner)
                let parts = rawBody.split(maxSplits: 1, whereSeparator: { $0.isWhitespace })
                let tagName = parts.first.map { String($0).lowercased() } ?? ""
                let attrString = parts.count > 1 ? String(parts[1]) : ""

                switch tagName {
                case "h1", "h2", "h3", "h4", "h5", "h6":
                    let lvl = Int(tagName.dropFirst()) ?? 1
                    if isClosing {
                        let wasEmpty = collapseInlineWhitespace(decodeHTMLEntities(buffer)).isEmpty
                        flushBuffer()
                        if wasEmpty, let attrT = activeHeadingAttrTitle, !attrT.isEmpty, lvl <= 3, attrHeadingTitle == nil {
                            attrHeadingTitle = attrT
                        }
                        activeHeadingLevel = nil
                        activeHeadingAttrTitle = nil
                    } else {
                        flushBuffer()
                        let attrT = extractAttribute("title", from: attrString)
                            ?? extractAttribute("aria-label", from: attrString)
                        let cleanAttr = attrT.map { collapseInlineWhitespace(decodeHTMLEntities($0)) }
                        if let cleanAttr, !cleanAttr.isEmpty, lvl <= 3, attrHeadingTitle == nil {
                            attrHeadingTitle = cleanAttr
                        }
                        if isSelfClosing {
                            activeHeadingLevel = nil
                            activeHeadingAttrTitle = nil
                        } else {
                            activeHeadingLevel = lvl
                            activeHeadingAttrTitle = cleanAttr
                        }
                    }

                case "p", "div", "li", "tr":
                    if isClosing {
                        flushBuffer()
                        if tagName == "li" { listItemActive = false }
                    } else if isSelfClosing {
                        flushBuffer()
                        if tagName == "li" { listItemActive = false }
                    } else {
                        if quoteDepth > 0 && tagName == "p" {
                            activeBlockquoteHasInnerParagraph = true
                        }
                        flushBuffer()
                        if tagName == "li" { listItemActive = true }
                    }

                case "blockquote":
                    if isClosing {
                        flushBuffer(forceQuote: true)
                        quoteDepth = max(0, quoteDepth - 1)
                        if quoteDepth == 0 { activeBlockquoteHasInnerParagraph = false }
                    } else {
                        flushBuffer()
                        if !isSelfClosing {
                            quoteDepth += 1
                            activeBlockquoteHasInnerParagraph = false
                        }
                    }

                case "br":
                    // 保留显式 <br/> 软换行语义为单空格或换行
                    if !buffer.isEmpty && !buffer.hasSuffix("\n") {
                        buffer.append(" ")
                    }

                case "hr":
                    flushBuffer()
                    blocks.append(.thematicBreak)

                case "img", "image":
                    let rawSrc = extractAttribute("src", from: attrString)
                        ?? extractAttribute("xlink:href", from: attrString)
                        ?? extractAttribute("href", from: attrString)
                    if let rawSrc, !rawSrc.isEmpty {
                        flushBuffer()
                        let resolvedImg = resolveArchivePath(rawSrc, relativeTo: chapterDirectory)
                        let rawAlt = extractAttribute("alt", from: attrString) ?? ""
                        let cleanAlt = collapseInlineWhitespace(decodeHTMLEntities(rawAlt))
                        if !cleanAlt.isEmpty && firstImageAltTitle == nil {
                            firstImageAltTitle = cleanAlt
                        }
                        blocks.append(.image(archivePath: resolvedImg, alt: cleanAlt))
                    }

                default:
                    // 行内标签（i/em/b/strong/span/a/small/sub/sup）与 SVG 占位保留上下文流
                    _ = activeBlockquoteHasInnerParagraph
                    break
                }
            } else {
                buffer.append(token)
            }
        }
        flushBuffer()

        let paragraphs: [String] = blocks.compactMap { block in
            switch block {
            case .heading(_, let text):
                return text
            case .paragraph(let text, _):
                return text
            case .image, .thematicBreak:
                return nil
            }
        }

        // DOM 第 3 级标题优先级：可见 h1..h3 -> h1..h3[title|aria-label] -> 首图 img[alt] -> 非空 <title>
        let domTitle = visibleHeadingTitle
            ?? attrHeadingTitle
            ?? firstImageAltTitle
            ?? headTitle

        return ExtractedChapter(domTitle: domTitle, blocks: blocks, paragraphs: paragraphs)
    }

    private static func decodeHTMLData(_ data: Data) -> String? {
        String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .unicode)
            ?? String(data: data, encoding: .isoLatin1)
    }

    private static func stripCommentsScriptsAndStyles(_ raw: String) -> String {
        var text = raw
        if let commentRegex {
            text = commentRegex.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: (text as NSString).length), withTemplate: "")
        }
        if let scriptRegex {
            text = scriptRegex.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: (text as NSString).length), withTemplate: "")
        }
        if let styleRegex {
            text = styleRegex.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: (text as NSString).length), withTemplate: "")
        }
        return text
    }

    private static func stripAllTags(_ raw: String) -> String {
        guard let stripTagRegex else { return raw }
        return stripTagRegex.stringByReplacingMatches(
            in: raw,
            range: NSRange(location: 0, length: (raw as NSString).length),
            withTemplate: ""
        )
    }

    private static func extractAttribute(_ name: String, from attrString: String) -> String? {
        guard !attrString.isEmpty else { return nil }
        let escaped = NSRegularExpression.escapedPattern(for: name)
        guard let regex = try? NSRegularExpression(
            pattern: "(?:^|\\s)\(escaped)\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)')",
            options: [.caseInsensitive]
        ) else {
            return nil
        }
        let ns = attrString as NSString
        guard let match = regex.firstMatch(in: attrString, range: NSRange(location: 0, length: ns.length)) else {
            return nil
        }
        if match.range(at: 1).location != NSNotFound {
            return ns.substring(with: match.range(at: 1))
        }
        if match.range(at: 2).location != NSNotFound {
            return ns.substring(with: match.range(at: 2))
        }
        return nil
    }

    /// 折叠块级元素内部 `\r\n`/`\r`/`\n` 软折行与缩进为单个空格（CJK 字符相邻处不强插多余空格）。
    private static func collapseInlineWhitespace(_ raw: String) -> String {
        var result = ""
        result.reserveCapacity(raw.count)
        var pendingSpace = false
        var lastNonSpaceScalar: UnicodeScalar?

        for scalar in raw.unicodeScalars {
            if scalar == "\r" || scalar == "\n" || scalar == "\t" || scalar == " " || scalar == "\u{00A0}" || scalar.properties.isWhitespace {
                if lastNonSpaceScalar != nil {
                    pendingSpace = true
                }
            } else {
                if pendingSpace {
                    if let prev = lastNonSpaceScalar, isCJKScalar(prev) && isCJKScalar(scalar) {
                        // CJK 相邻断行不强插空格
                    } else {
                        result.append(" ")
                    }
                    pendingSpace = false
                }
                result.unicodeScalars.append(scalar)
                lastNonSpaceScalar = scalar
            }
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func isCJKScalar(_ scalar: UnicodeScalar) -> Bool {
        let v = scalar.value
        return (0x4E00...0x9FFF).contains(v)
            || (0x3400...0x4DBF).contains(v)
            || (0x3000...0x30FF).contains(v)
            || (0xFF00...0xFFEF).contains(v)
    }

    private static func escapeXMLText(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }

    /// 单遍扫描解码 HTML/XML 命名实体与十进制/十六进制数字实体（避免 `&amp;lt;` 二次误解码）。
    private static func decodeHTMLEntities(_ raw: String) -> String {
        guard raw.contains("&"), let regex = entityRegex else { return raw }
        let ns = raw as NSString
        let matches = regex.matches(in: raw, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return raw }

        var output = ""
        output.reserveCapacity(raw.count)
        var cursor = 0

        for m in matches {
            let fullRange = m.range
            if fullRange.location > cursor {
                output += ns.substring(with: NSRange(location: cursor, length: fullRange.location - cursor))
            }
            let body = ns.substring(with: m.range(at: 1))
            if let decoded = decodeSingleEntityBody(body) {
                output += decoded
            } else {
                output += ns.substring(with: fullRange)
            }
            cursor = NSMaxRange(fullRange)
        }
        if cursor < ns.length {
            output += ns.substring(from: cursor)
        }
        return output
    }

    private static func decodeSingleEntityBody(_ body: String) -> String? {
        if body.hasPrefix("#x") || body.hasPrefix("#X") {
            let hex = String(body.dropFirst(2))
            if let code = UInt32(hex, radix: 16), let scalar = UnicodeScalar(code) {
                return scalar.value == 0x00A0 ? " " : String(scalar)
            }
            return nil
        }
        if body.hasPrefix("#") {
            let dec = String(body.dropFirst())
            if let code = UInt32(dec, radix: 10), let scalar = UnicodeScalar(code) {
                return scalar.value == 0x00A0 ? " " : String(scalar)
            }
            return nil
        }
        return namedEntities[body] ?? namedEntities[body.lowercased()]
    }

    private static let namedEntities: [String: String] = [
        "nbsp": " ",
        "amp": "&",
        "lt": "<",
        "gt": ">",
        "quot": "\"",
        "apos": "'",
        "mdash": "—",
        "ndash": "–",
        "hellip": "…",
        "rsquo": "’",
        "lsquo": "‘",
        "rdquo": "”",
        "ldquo": "“",
        "copy": "©",
        "reg": "®",
        "trade": "™",
        "times": "×",
        "divide": "÷",
        "minus": "−",
        "plusmn": "±",
        "middot": "·",
        "bull": "•",
        "laquo": "«",
        "raquo": "»",
        "deg": "°",
        "frac12": "½",
        "frac14": "¼",
        "frac34": "¾",
        "prime": "′",
        "Prime": "″",
        "ensp": " ",
        "emsp": " ",
        "thinsp": " "
    ]

    private static let entityRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: "&([A-Za-z0-9#]+);"
    )
    private static let commentRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: "<!--[\\s\\S]*?-->"
    )
    private static let scriptRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: "<script[^>]*>[\\s\\S]*?</script>",
        options: [.caseInsensitive]
    )
    private static let styleRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: "<style[^>]*>[\\s\\S]*?</style>",
        options: [.caseInsensitive]
    )
    private static let bodyRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: "<body[^>]*>([\\s\\S]*?)</body>",
        options: [.caseInsensitive]
    )
    private static let tagOrTextRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: "<[^>]+>|[^<]+"
    )
    private static let stripTagRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: "<[^>]+>"
    )
}

private final class ContainerXMLDelegate: NSObject, XMLParserDelegate {
    private var rootfilePath: String?

    static func parseRootfilePath(data: Data) -> String? {
        let delegate = ContainerXMLDelegate()
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = delegate
        parser.parse()
        return delegate.rootfilePath
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        if elementName.lowercased().hasSuffix("rootfile"),
           let fullPath = attributeDict["full-path"] {
            rootfilePath = fullPath
        }
    }
}

private final class OPFPackageDelegate: NSObject, XMLParserDelegate {
    struct Output {
        var title: String?
        var author: String?
        var manifestHrefs: [String: String] = [:]
        var coverMetaID: String?
        var coverPropertyID: String?
        var navPropertyID: String?
        var ncxItemID: String?
        var spineTocID: String?
        var guideCoverHref: String?
        var spineItemIDs: [String] = []
    }

    private var output = Output()
    private var elementStack: [String] = []
    private var activeMetadataTag: String?
    private var currentCharacters: String = ""

    static func parse(data: Data) -> Output {
        let delegate = OPFPackageDelegate()
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = delegate
        parser.parse()
        return delegate.output
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        let lower = elementName.lowercased()
        elementStack.append(lower)

        if lower == "dc:title" || lower == "title" || lower == "dc:creator" || lower == "creator" {
            activeMetadataTag = lower
            currentCharacters = ""
        } else if lower == "item" || lower.hasSuffix(":item") {
            if let id = attributeDict["id"], let href = attributeDict["href"] {
                output.manifestHrefs[id] = href
                if let props = attributeDict["properties"]?.lowercased() {
                    let tokens = props.split(whereSeparator: { $0.isWhitespace })
                    if tokens.contains("cover-image") {
                        output.coverPropertyID = id
                    }
                    if tokens.contains("nav") {
                        output.navPropertyID = id
                    }
                }
                if attributeDict["media-type"]?.lowercased() == "application/x-dtbncx+xml" {
                    output.ncxItemID = id
                }
            }
        } else if lower == "meta" || lower.hasSuffix(":meta") {
            if attributeDict["name"]?.lowercased() == "cover",
               let content = attributeDict["content"] {
                output.coverMetaID = content
            }
        } else if lower == "spine" || lower.hasSuffix(":spine") {
            if let toc = attributeDict["toc"], !toc.isEmpty {
                output.spineTocID = toc
            }
        } else if lower == "itemref" || lower.hasSuffix(":itemref") {
            if let idref = attributeDict["idref"] {
                output.spineItemIDs.append(idref)
            }
        } else if lower == "reference" || lower.hasSuffix(":reference") {
            if attributeDict["type"]?.lowercased() == "cover",
               let href = attributeDict["href"], !href.isEmpty {
                output.guideCoverHref = href
            }
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if activeMetadataTag != nil {
            currentCharacters += string
        }
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let lower = elementName.lowercased()
        if let active = activeMetadataTag, active == lower {
            let trimmed = currentCharacters.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                if (active == "dc:title" || active == "title") && output.title == nil {
                    output.title = trimmed
                } else if (active == "dc:creator" || active == "creator") && output.author == nil {
                    output.author = trimmed
                }
            }
            activeMetadataTag = nil
            currentCharacters = ""
        }
        _ = elementStack.popLast()
    }
}

private final class NCXParserDelegate: NSObject, XMLParserDelegate {
    struct Point {
        let title: String
        let src: String
        let level: Int
    }

    private struct StackFrame {
        let level: Int
        var title: String = ""
        var src: String = ""
        var emitted: Bool = false
    }

    private var stack: [StackFrame] = []
    private var inNavLabelText = false
    private var points: [Point] = []

    static func parse(data: Data) -> [Point] {
        let delegate = NCXParserDelegate()
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = delegate
        parser.parse()
        return delegate.points
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        let lower = elementName.lowercased()
        if lower == "navpoint" || lower.hasSuffix(":navpoint") {
            let level = stack.count
            stack.append(StackFrame(level: level))
        } else if (lower == "text" || lower.hasSuffix(":text")), !stack.isEmpty {
            inNavLabelText = true
        } else if (lower == "content" || lower.hasSuffix(":content")), !stack.isEmpty {
            if let src = attributeDict["src"], !src.isEmpty {
                stack[stack.count - 1].src = src
                emitTopIfReady()
            }
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if inNavLabelText && !stack.isEmpty {
            stack[stack.count - 1].title += string
        }
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let lower = elementName.lowercased()
        if lower == "text" || lower.hasSuffix(":text") {
            inNavLabelText = false
        } else if lower == "navpoint" || lower.hasSuffix(":navpoint") {
            emitTopIfReady()
            _ = stack.popLast()
        }
    }

    private func emitTopIfReady() {
        guard !stack.isEmpty else { return }
        let idx = stack.count - 1
        let frame = stack[idx]
        if !frame.emitted {
            let t = frame.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let s = frame.src.trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty && !s.isEmpty {
                points.append(Point(title: t, src: s, level: frame.level))
                stack[idx].emitted = true
            }
        }
    }
}
