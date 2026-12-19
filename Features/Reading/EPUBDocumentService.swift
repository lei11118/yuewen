import Foundation

public struct EPUBChapter: Identifiable, Hashable, Sendable {
    public let id: String
    public let index: Int
    public let title: String
    public let paragraphs: [String]

    public var fullText: String {
        paragraphs.joined(separator: "\n\n")
    }
}

public struct EPUBBookContent: Hashable, Sendable {
    public let title: String
    public let author: String
    public let chapters: [EPUBChapter]
    public let coverImageData: Data?

    public init(title: String, author: String, chapters: [EPUBChapter], coverImageData: Data? = nil) {
        self.title = title
        self.author = author
        self.chapters = chapters
        self.coverImageData = coverImageData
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

/// 纯 Swift 无外部依赖 EPUB 2/3 解析器（第 4.2 节 P1 核心阅读能力）：
/// 复用 `PureZIPArchive` 解包 + `XMLParser` 解析 `container.xml` / `.opf` / XHTML 章节，
/// 生成结构化章节正文并映射为统一 `PageTextLayer`，直接复用 `ContextTranslationEngine` 进行语境翻译与词典收藏。
public enum EPUBDocumentService {

    public static func parseBook(at fileURL: URL) throws -> EPUBBookContent {
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch {
            throw EPUBParseError.unreadableFile(error.localizedDescription)
        }
        return try parseBook(from: data, fallbackTitle: fileURL.deletingPathExtension().lastPathComponent)
    }

    public static func parseBook(from archiveData: Data, fallbackTitle: String = "EPUB 电子书") throws -> EPUBBookContent {
        let entries: [String: Data]
        do {
            entries = try PureZIPArchive.decode(archiveData)
        } catch {
            throw EPUBParseError.unreadableFile(error.localizedDescription)
        }

        let opfPath: String
        if let containerData = lookupEntry(in: entries, named: "META-INF/container.xml"),
           let resolved = ContainerXMLDelegate.parseRootfilePath(data: containerData),
           !resolved.isEmpty {
            opfPath = resolved
        } else if let candidateOPF = entries.keys.first(where: { $0.lowercased().hasSuffix(".opf") }) {
            opfPath = candidateOPF
        } else {
            throw EPUBParseError.missingContainerOrOPF
        }

        guard let opfData = lookupEntry(in: entries, named: opfPath) else {
            throw EPUBParseError.missingContainerOrOPF
        }

        let opfParsed = OPFPackageDelegate.parse(data: opfData)
        let opfDirectory = (opfPath as NSString).deletingLastPathComponent
        let title = opfParsed.title?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            ? (opfParsed.title ?? fallbackTitle)
            : fallbackTitle
        let author = opfParsed.author?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "未知作者"
        let coverData = resolveCoverImageData(in: entries, opfParsed: opfParsed, opfDirectory: opfDirectory)

        var chapters: [EPUBChapter] = []
        for (idx, idref) in opfParsed.spineItemIDs.enumerated() {
            guard let href = opfParsed.manifestHrefs[idref] else { continue }
            let cleanHref = (href.components(separatedBy: "#").first ?? href)
                .removingPercentEncoding ?? (href.components(separatedBy: "#").first ?? href)
            let fullEntryPath = opfDirectory.isEmpty ? cleanHref : "\(opfDirectory)/\(cleanHref)"
            guard let htmlData = lookupEntry(in: entries, named: fullEntryPath)
                ?? lookupEntry(in: entries, named: cleanHref),
                  let rawHTML = String(data: htmlData, encoding: .utf8)
                    ?? String(data: htmlData, encoding: .unicode) else {
                continue
            }

            let extracted = extractReadableChapter(fromHTML: rawHTML, fallbackIndex: chapters.count)
            guard !extracted.paragraphs.isEmpty else { continue }
            chapters.append(
                EPUBChapter(
                    id: idref + "_\(idx)",
                    index: chapters.count,
                    title: extracted.title,
                    paragraphs: extracted.paragraphs
                )
            )
        }

        guard !chapters.isEmpty else {
            throw EPUBParseError.emptySpine
        }
        return EPUBBookContent(title: title, author: author, chapters: chapters, coverImageData: coverData)
    }

    /// 轻量提取 EPUB 内嵌封面（优先 EPUB 3 cover-image 属性，其次 EPUB 2 meta cover 与图片文件名兜底）。
    public static func extractCoverMetadata(at fileURL: URL) -> (title: String?, author: String?, coverImageData: Data?) {
        guard let data = try? Data(contentsOf: fileURL),
              let entries = try? PureZIPArchive.decode(data) else {
            return (nil, nil, nil)
        }
        let opfPath: String? = {
            if let containerData = lookupEntry(in: entries, named: "META-INF/container.xml"),
               let resolved = ContainerXMLDelegate.parseRootfilePath(data: containerData),
               !resolved.isEmpty {
                return resolved
            }
            return entries.keys.first(where: { $0.lowercased().hasSuffix(".opf") })
        }()
        guard let opfPath, let opfData = lookupEntry(in: entries, named: opfPath) else {
            return (nil, nil, nil)
        }
        let opfParsed = OPFPackageDelegate.parse(data: opfData)
        let opfDirectory = (opfPath as NSString).deletingLastPathComponent
        let cover = resolveCoverImageData(in: entries, opfParsed: opfParsed, opfDirectory: opfDirectory)
        return (opfParsed.title, opfParsed.author, cover)
    }

    private static func resolveCoverImageData(
        in entries: [String: Data],
        opfParsed: OPFPackageDelegate.Output,
        opfDirectory: String
    ) -> Data? {
        var candidateHrefs: [String] = []
        if let propID = opfParsed.coverPropertyID, let href = opfParsed.manifestHrefs[propID] {
            candidateHrefs.append(href)
        }
        if let metaID = opfParsed.coverMetaID, let href = opfParsed.manifestHrefs[metaID] {
            candidateHrefs.append(href)
        }
        for (id, href) in opfParsed.manifestHrefs {
            let lowerID = id.lowercased()
            let lowerHref = href.lowercased()
            let isImage = lowerHref.hasSuffix(".png") || lowerHref.hasSuffix(".jpg")
                || lowerHref.hasSuffix(".jpeg") || lowerHref.hasSuffix(".webp")
            if isImage && (lowerID.contains("cover") || lowerHref.contains("cover")) {
                candidateHrefs.append(href)
            }
        }
        for rawHref in candidateHrefs {
            let clean = rawHref.components(separatedBy: "#").first ?? rawHref
            let fullPath = opfDirectory.isEmpty ? clean : "\(opfDirectory)/\(clean)"
            if let data = lookupEntry(in: entries, named: fullPath) ?? lookupEntry(in: entries, named: clean) {
                return data
            }
        }
        for (key, data) in entries {
            let lower = key.lowercased()
            if lower.contains("cover") && (lower.hasSuffix(".png") || lower.hasSuffix(".jpg") || lower.hasSuffix(".jpeg")) {
                return data
            }
        }
        return nil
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

    private static func lookupEntry(in entries: [String: Data], named target: String) -> Data? {
        if let direct = entries[target] { return direct }
        let normalizedTarget = target.replacingOccurrences(of: "\\", with: "/").lowercased()
        for (key, value) in entries {
            if key.replacingOccurrences(of: "\\", with: "/").lowercased() == normalizedTarget {
                return value
            }
        }
        return nil
    }

    private static func extractReadableChapter(fromHTML html: String, fallbackIndex: Int) -> (title: String, paragraphs: [String]) {
        // 提取标题 (<h1|h2|title>)
        var extractedTitle = "第 \(fallbackIndex + 1) 章"
        for tag in ["h1", "h2", "title"] {
            if let range = html.range(of: "<\(tag)[^>]*>(.*?)</\(tag)>", options: [.regularExpression, .caseInsensitive]) {
                let raw = String(html[range])
                let cleaned = stripHTMLTags(raw)
                if !cleaned.isEmpty {
                    extractedTitle = cleaned
                    break
                }
            }
        }

        // 将常见块级闭合标签替换为换行，清理 script/style 后剥离标签
        var normalized = html
            .replacingOccurrences(of: "<script[^>]*>[\\s\\S]*?</script>", with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: "<style[^>]*>[\\s\\S]*?</style>", with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: "</(p|div|h1|h2|h3|h4|li|blockquote|tr)>", with: "\n", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: "<br\\s*/?>", with: "\n", options: [.regularExpression, .caseInsensitive])

        normalized = stripHTMLTagsPreservingNewlines(normalized)
        let paragraphs = normalized
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        return (extractedTitle, paragraphs)
    }

    private static func stripHTMLTags(_ raw: String) -> String {
        stripHTMLTagsPreservingNewlines(raw)
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func escapeXMLText(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }

    private static func stripHTMLTagsPreservingNewlines(_ raw: String) -> String {
        var text = raw
            .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&mdash;", with: "—")
            .replacingOccurrences(of: "&ndash;", with: "–")
            .replacingOccurrences(of: "&hellip;", with: "…")
            .replacingOccurrences(of: "&rsquo;", with: "’")
            .replacingOccurrences(of: "&lsquo;", with: "‘")
            .replacingOccurrences(of: "&rdquo;", with: "”")
            .replacingOccurrences(of: "&ldquo;", with: "“")
            .replacingOccurrences(of: "&copy;", with: "©")
            .replacingOccurrences(of: "&reg;", with: "®")
            .replacingOccurrences(of: "&times;", with: "×")
            .replacingOccurrences(of: "&minus;", with: "−")
        if let numRegex = numericEntityRegex {
            let ns = text as NSString
            let matches = numRegex.matches(in: text, range: NSRange(location: 0, length: ns.length))
            for m in matches.reversed() {
                let isHex = m.range(at: 1).location != NSNotFound
                let valStr = isHex ? ns.substring(with: m.range(at: 1)) : ns.substring(with: m.range(at: 2))
                if let code = UInt32(valStr, radix: isHex ? 16 : 10), let scalar = UnicodeScalar(code) {
                    text = (text as NSString).replacingCharacters(in: m.range, with: String(scalar))
                }
            }
        }
        return text
    }

    private static let numericEntityRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: "&#[xX]([0-9A-Fa-f]+);|&#([0-9]+);"
    )
}

private final class ContainerXMLDelegate: NSObject, XMLParserDelegate {
    private var rootfilePath: String?

    static func parseRootfilePath(data: Data) -> String? {
        let delegate = ContainerXMLDelegate()
        let parser = XMLParser(data: data)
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
        var spineItemIDs: [String] = []
    }

    private var output = Output()
    private var elementStack: [String] = []
    private var activeMetadataTag: String?
    private var currentCharacters: String = ""

    static func parse(data: Data) -> Output {
        let delegate = OPFPackageDelegate()
        let parser = XMLParser(data: data)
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
                if let props = attributeDict["properties"]?.lowercased(), props.contains("cover-image") {
                    output.coverPropertyID = id
                }
            }
        } else if lower == "meta" || lower.hasSuffix(":meta") {
            if attributeDict["name"]?.lowercased() == "cover",
               let content = attributeDict["content"] {
                output.coverMetaID = content
            }
        } else if lower == "itemref" || lower.hasSuffix(":itemref") {
            if let idref = attributeDict["idref"] {
                output.spineItemIDs.append(idref)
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
