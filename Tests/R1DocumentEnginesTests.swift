import CoreGraphics
import Foundation
import os
import PDFKit
import XCTest
@testable import YuewenPrototype

@MainActor
final class R1DocumentEnginesTests: XCTestCase {

    // MARK: - 样本加载辅助（优先 Bundle.main，回退仓库 Fixtures/TestSamples）

    private func testSampleURL(named name: String, ext: String, filePath: StaticString = #filePath) throws -> URL {
        if let bundled = Bundle.main.url(forResource: name, withExtension: ext, subdirectory: "Fixtures/TestSamples")
            ?? Bundle.main.url(forResource: name, withExtension: ext, subdirectory: "TestSamples")
            ?? Bundle.main.url(forResource: name, withExtension: ext) {
            return bundled
        }

        let repoRoot = URL(fileURLWithPath: "\(filePath)")
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let fallback = repoRoot
            .appendingPathComponent("Fixtures", isDirectory: true)
            .appendingPathComponent("TestSamples", isDirectory: true)
            .appendingPathComponent("\(name).\(ext)")
        XCTAssertTrue(
            FileManager.default.fileExists(atPath: fallback.path),
            "缺少测试样本：\(fallback.path)"
        )
        return fallback
    }

    // MARK: - 1. 原生 PDF 内容流引擎（OpenStax 无空格 TJ 负位移 / CMap / Form XObject / Rotate）

    func testOpenStaxKerningPDFNativeExtraction() async throws {
        let url = try testSampleURL(named: "synthetic_openstax_kerning", ext: "pdf")
        let doc = try XCTUnwrap(PDFDocument(url: url))
        XCTAssertEqual(doc.pageCount, 2)

        let extractor = DocumentTextExtractor()
        let diag = DiagnosticsTracker()

        // Page 0：非零原点 /MediaBox [10 20 622 812] + TT0(/Differences) + TT1(无0x20空格全靠-320 TJ + -40微调 + bfrange数组连字) + C0_0(Identity-H) + Form XObject(/Fm1)
        let rawLayer0 = await extractor.pageTextLayer(for: doc, documentFingerprint: "r1-openstax-p0", pageIndex: 0, diagnostics: diag)
        let layer0 = try XCTUnwrap(rawLayer0)
        XCTAssertEqual(layer0.sourceKind, .nativePDF)
        XCTAssertEqual(diag.ocrInvocationCount, 0, "原生内容流有效时严禁触发 OCR")

        let norm0 = layer0.normalizedText
        XCTAssertFalse(norm0.contains("Thefunctionproduces"), "不得出现未按 TJ 负位移拆分的粘连串：\(norm0)")
        for expectedWord in ["The", "function", "produces", "straight", "triangles:", "Explicit", "space", "first", "floor.", "Slope", "along"] {
            XCTAssertTrue(norm0.contains(expectedWord), "缺失预期词 '\(expectedWord)'，实际 normalized=[\(norm0)]")
        }
        XCTAssertTrue(norm0.contains("f(x)"), "公式 f(x) 应完整保留，实际 normalized=[\(norm0)]")
        XCTAssertTrue(norm0.contains("x-axis"), "连字符复合词 x-axis 应完整保留，实际 normalized=[\(norm0)]")
        XCTAssertTrue(norm0.contains("A + B") || norm0.contains("A+B"), "Type0 Identity-H 公式行应准确解码，实际 normalized=[\(norm0)]")

        // 验证微调 kerning (-40) 不会将 'function' 或 'triangles:' 错误拆裂成孤立单字 run
        let runTexts = layer0.originalRuns.map(\.text)
        XCTAssertTrue(runTexts.contains("function"), "微调 kerning -40 不得拆裂 'function'，runs=\(runTexts)")
        XCTAssertTrue(runTexts.contains("triangles:") || runTexts.contains("triangles"), "微调 kerning -40 不得拆裂 'triangles'，runs=\(runTexts)")

        // 验证逐词包围盒落在页面合法范围且同水平行内严格递增不重叠错位
        let page0 = try XCTUnwrap(doc.page(at: 0))
        let bounds0 = page0.bounds(for: .mediaBox)
        for run in layer0.originalRuns {
            let r = run.bounds.cgRect
            XCTAssertGreaterThan(r.width, 0.5)
            XCTAssertGreaterThan(r.height, 0.5)
            XCTAssertGreaterThanOrEqual(r.minX, bounds0.minX - 2.0)
            XCTAssertLessThanOrEqual(r.maxX, bounds0.maxX + 2.0)
            XCTAssertGreaterThanOrEqual(r.minY, bounds0.minY - 2.0)
            XCTAssertLessThanOrEqual(r.maxY, bounds0.maxY + 2.0)
        }

        // 核验关键行内相邻词盒无反向交叉重叠
        let lineWords = ["The", "function", "produces", "a", "straight", "line", "that"]
        let matchedRuns = lineWords.compactMap { word in
            layer0.originalRuns.first { $0.text == word && $0.bounds.y > 660 }
        }
        if matchedRuns.count == lineWords.count {
            for i in 1..<matchedRuns.count {
                XCTAssertGreaterThan(
                    matchedRuns[i].bounds.x,
                    matchedRuns[i - 1].bounds.x + matchedRuns[i - 1].bounds.width - 1.5,
                    "行内词框应自左向右分离递增：\(matchedRuns[i - 1]) vs \(matchedRuns[i])"
                )
            }
        }

        // Page 1：/Rotate 90 坐标归一化验证
        let rawLayer1 = await extractor.pageTextLayer(for: doc, documentFingerprint: "r1-openstax-p1", pageIndex: 1, diagnostics: diag)
        let layer1 = try XCTUnwrap(rawLayer1)
        XCTAssertEqual(layer1.sourceKind, .nativePDF)
        XCTAssertTrue(layer1.normalizedText.contains("Rotated"), "Rotate 90 页面应正确提取文本，实际=[\(layer1.normalizedText)]")
        XCTAssertTrue(layer1.normalizedText.contains("check"), "Rotate 90 页面应正确提取文本，实际=[\(layer1.normalizedText)]")
    }

    // MARK: - 2. 扫描表格多栏 OCR + 分带列主序 + 连字符右半粘连拆分

    func testScannedMultiColumnTableOCRAndHyphenPreservation() async throws {
        let url = try testSampleURL(named: "synthetic_scanned_table_multicol", ext: "pdf")
        let doc = try XCTUnwrap(PDFDocument(url: url))
        let extractor = DocumentTextExtractor()
        let diag = DiagnosticsTracker()

        let rawLayer = await extractor.pageTextLayer(for: doc, documentFingerprint: "r1-scanned-table", pageIndex: 0, diagnostics: diag)
        let layer = try XCTUnwrap(rawLayer)
        XCTAssertEqual(layer.sourceKind, .visionOCR)
        XCTAssertEqual(diag.ocrInvocationCount, 1)

        let norm = layer.normalizedText
        XCTAssertTrue(norm.localizedCaseInsensitiveContains("Map of the units"), "应识别反白顶部表头，实际=[\(norm)]")
        XCTAssertTrue(norm.localizedCaseInsensitiveContains("Vocabulary and grammar review"), "应识别通栏分隔带，实际=[\(norm)]")
        XCTAssertTrue(norm.localizedCaseInsensitiveContains("Great places to be"), "应识别第1栏内容，实际=[\(norm)]")
        XCTAssertTrue(norm.localizedCaseInsensitiveContains("Table completion"), "应识别多栏表格内容，实际=[\(norm)]")

        // 验证水平分隔带与多栏列主序：通栏分隔带应位于第 1 栏下方内容之后、下半区表格之前
        if let topColRange = norm.range(of: "Great places", options: .caseInsensitive),
           let bannerRange = norm.range(of: "Vocabulary and grammar review", options: .caseInsensitive),
           let bottomColRange = norm.range(of: "Getting from A to B", options: .caseInsensitive) {
            XCTAssertLessThan(topColRange.lowerBound, bannerRange.lowerBound, "上半区表格应排在通栏分隔带之前")
            XCTAssertLessThan(bannerRange.lowerBound, bottomColRange.lowerBound, "通栏分隔带应排在下半区表格之前")
        }

        // 构造纯几何多栏 + 通栏分隔带测试片段，直接确定性验证 TextNormalizer 不跨带且列主序排序
        let syntheticFrags: [RawTextFragment] = [
            RawTextFragment(pageIndex: 0, text: "Map of the units", bounds: PDFPageRect(x: 48, y: 740, width: 490, height: 22), followedByWhitespaceInSource: false),
            // 上半区 2 行 2 栏
            RawTextFragment(pageIndex: 0, text: "1 Great places to be", bounds: PDFPageRect(x: 48, y: 660, width: 140, height: 14), followedByWhitespaceInSource: false),
            RawTextFragment(pageIndex: 0, text: "Booking a room", bounds: PDFPageRect(x: 330, y: 660, width: 140, height: 14), followedByWhitespaceInSource: false),
            RawTextFragment(pageIndex: 0, text: "2 People's lives", bounds: PDFPageRect(x: 48, y: 632, width: 140, height: 14), followedByWhitespaceInSource: false),
            RawTextFragment(pageIndex: 0, text: "Short-answer questions", bounds: PDFPageRect(x: 330, y: 632, width: 160, height: 14), followedByWhitespaceInSource: false),
            // 宽幅通栏分隔带 (> 70% 版心)
            RawTextFragment(pageIndex: 0, text: "Vocabulary and grammar review Units 1 and 2", bounds: PDFPageRect(x: 48, y: 560, width: 490, height: 18), followedByWhitespaceInSource: false),
            // 下半区 2 行 2 栏
            RawTextFragment(pageIndex: 0, text: "3 Getting from A to B", bounds: PDFPageRect(x: 48, y: 490, width: 140, height: 14), followedByWhitespaceInSource: false),
            RawTextFragment(pageIndex: 0, text: "Labelling a map", bounds: PDFPageRect(x: 330, y: 490, width: 140, height: 14), followedByWhitespaceInSource: false),
            RawTextFragment(pageIndex: 0, text: "4 It was all new once", bounds: PDFPageRect(x: 48, y: 462, width: 140, height: 14), followedByWhitespaceInSource: false),
            RawTextFragment(pageIndex: 0, text: "Multiple choice", bounds: PDFPageRect(x: 330, y: 462, width: 140, height: 14), followedByWhitespaceInSource: false)
        ]
        let (orderedLines, colCount) = TextNormalizer.restoreReadingLinesWithColumnCount(from: syntheticFrags, pageWidth: 595)
        XCTAssertGreaterThanOrEqual(colCount, 2)
        let joined = orderedLines.map { $0.map(\.text).joined(separator: " ") }.joined(separator: "\n")
        let idx1 = try XCTUnwrap(joined.range(of: "1 Great places to be")?.lowerBound)
        let idx2 = try XCTUnwrap(joined.range(of: "2 People's lives")?.lowerBound)
        let idxR1 = try XCTUnwrap(joined.range(of: "Booking a room")?.lowerBound)
        let idxBanner = try XCTUnwrap(joined.range(of: "Vocabulary and grammar review")?.lowerBound)
        let idx3 = try XCTUnwrap(joined.range(of: "3 Getting from A to B")?.lowerBound)
        XCTAssertLessThan(idx1, idx2)
        XCTAssertLessThan(idx2, idxR1, "带内应采用列主序：左栏所有行早于右栏")
        XCTAssertLessThan(idxR1, idxBanner, "上半区右栏不得越过通栏分隔带")
        XCTAssertLessThan(idxBanner, idx3, "通栏分隔带必须排在下半区之前")

        // 验证连字符右半粘连拆分 + 合法复合词保护
        let tempDictDir = FileManager.default.temporaryDirectory.appendingPathComponent("r1_dict_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDictDir) }
        let dict = DictionaryDatabaseService(workingDirectory: tempDictDir)
        await dict.prewarmAsync()

        let rightGluedRanges = DocumentTextExtractor.splitGluedASCIIWordRanges("answerquestions", dictionaryService: dict)
        XCTAssertEqual(rightGluedRanges?.count, 2, "answerquestions 应拆分为 answer + questions")

        let processed = DocumentTextExtractor.postProcessExtractedFragments(
            [
                RawTextFragment(pageIndex: 0, text: "Short-answerquestions", bounds: PDFPageRect(x: 40, y: 300, width: 160, height: 14)),
                RawTextFragment(pageIndex: 0, text: "x-axis", bounds: PDFPageRect(x: 40, y: 280, width: 60, height: 14)),
                RawTextFragment(pageIndex: 0, text: "well-known", bounds: PDFPageRect(x: 40, y: 260, width: 80, height: 14))
            ],
            dictionaryService: dict
        )
        let texts = processed.map(\.text)
        XCTAssertTrue(texts.contains("Short-answer"), "Short-answerquestions 应拆出左段 Short-answer，实际=\(texts)")
        XCTAssertTrue(texts.contains("questions"), "Short-answerquestions 应拆出右段 questions，实际=\(texts)")
        XCTAssertTrue(texts.contains("x-axis"), "x-axis 必须完整保留，实际=\(texts)")
        XCTAssertTrue(texts.contains("well-known"), "well-known 必须完整保留，实际=\(texts)")
    }

    // MARK: - 3. 商业长篇 EPUB 解析、CRLF 折叠、按需插图与异步渲染取消

    func testCommercialEPUBTocCollapseCRLFImagesAndAsyncRender() async throws {
        let url = try testSampleURL(named: "synthetic_commercial_long", ext: "epub")
        let book = try await EPUBDocumentService.parseBookAsync(at: url)

        XCTAssertEqual(book.title, "The Signal of Glass")
        XCTAssertEqual(book.chapters.map(\.title), ["Frontispiece", "ONE", "TWO", "THREE", "FOUR", "FIVE", "SIX", "SEVEN"])
        XCTAssertNotNil(book.coverImageData, "必须提取 OEBPS/Images/cover.jpg 封面数据")

        // 第 2 章（index == 1，标题 ONE）验证 CRLF 折叠与相对路径插图提取
        let chOne = book.chapters[1]
        XCTAssertEqual(chOne.title, "ONE")
        XCTAssertTrue(
            chOne.paragraphs.contains("The afternoon sun slanted across the wooden desk."),
            "段落内 CRLF 软折行必须折叠为单个空格，实际=\(chOne.paragraphs)"
        )
        let hasImgBlock = chOne.blocks.contains { block in
            if case .image(let path, let alt) = block {
                return path == "OEBPS/Images/img001.png" && alt == "Chapter One Divider"
            }
            return false
        }
        XCTAssertTrue(hasImgBlock, "相对路径 ../Images/img001.png 应归一化为 OEBPS/Images/img001.png")
        let loadedImg = book.loadResourceData(archivePath: "OEBPS/Images/img001.png")
        XCTAssertNotNil(loadedImg, "按需单条目解压必须能读取插图字节")

        // 额外验证二级嵌套 toc.ncx 指向独立章节文件时正确还原 level == 1
        let nestedEPUB = buildNestedTocEPUBData()
        let nestedBook = try await EPUBDocumentService.parseBookAsync(from: nestedEPUB, fallbackTitle: "Nested")
        XCTAssertEqual(nestedBook.chapters.count, 2)
        XCTAssertEqual(nestedBook.chapters[0].title, "Part I")
        XCTAssertEqual(nestedBook.chapters[0].level, 0)
        XCTAssertEqual(nestedBook.chapters[1].title, "Section 1.1")
        XCTAssertEqual(nestedBook.chapters[1].level, 1)

        // 验证异步排版渲染包含封面页（chapterStartPages[0] == 1）与插图的多页 PDF
        let cacheDir = FileManager.default.temporaryDirectory.appendingPathComponent("r1_epub_cache_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: cacheDir) }

        let progressLock = OSAllocatedUnfairLock(initialState: [Double]())
        let rendered = try await EPUBToPDFRenderer.renderPDFAsync(
            for: book,
            fingerprint: "r1-commercial-epub",
            fontSize: 16.0,
            useSerif: true,
            cacheDirectory: cacheDir,
            imageProvider: { archivePath in book.loadResourceData(archivePath: archivePath) },
            onProgress: { p in progressLock.withLock { $0.append(p) } }
        )
        XCTAssertEqual(rendered.chapterStartPages.first, 1, "存在 coverImageData 时封面占第 0 页，正文首章从第 1 页开始")
        XCTAssertGreaterThan(rendered.pageCount, 8)
        XCTAssertFalse(progressLock.withLock { $0.isEmpty })
        let renderedPDF = try XCTUnwrap(PDFDocument(url: rendered.pdfURL))
        XCTAssertEqual(renderedPDF.pageCount, rendered.pageCount)

        // 验证异步渲染支持协作取消
        let cancelCacheDir = FileManager.default.temporaryDirectory.appendingPathComponent("r1_epub_cancel_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: cancelCacheDir) }
        let task = Task {
            try await EPUBToPDFRenderer.renderPDFAsync(
                for: book,
                fingerprint: "r1-commercial-cancel",
                fontSize: 15.0,
                useSerif: true,
                cacheDirectory: cancelCacheDir,
                imageProvider: { archivePath in book.loadResourceData(archivePath: archivePath) }
            )
        }
        task.cancel()
        do {
            _ = try await task.value
        } catch is CancellationError {
            // 预期取消路径
        }
    }

    private func buildNestedTocEPUBData() -> Data {
        let mimetype = Data("application/epub+zip".utf8)
        let container = Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
          <rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles>
        </container>
        """.utf8)
        let opf = Data("""
        <?xml version="1.0" encoding="utf-8"?>
        <package version="2.0" unique-identifier="id" xmlns="http://www.idpf.org/2007/opf">
          <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
            <dc:title>Nested TOC Book</dc:title>
            <dc:creator>Author</dc:creator>
          </metadata>
          <manifest>
            <item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>
            <item id="c1" href="Text/ch1.xhtml" media-type="application/xhtml+xml"/>
            <item id="c2" href="Text/ch1_1.xhtml" media-type="application/xhtml+xml"/>
          </manifest>
          <spine toc="ncx">
            <itemref idref="c1"/>
            <itemref idref="c2"/>
          </spine>
        </package>
        """.utf8)
        let ncx = Data("""
        <?xml version="1.0" encoding="utf-8"?>
        <ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1">
          <navMap>
            <navPoint id="n1" playOrder="1">
              <navLabel><text>Part I</text></navLabel>
              <content src="Text/ch1.xhtml"/>
              <navPoint id="n2" playOrder="2">
                <navLabel><text>Section 1.1</text></navLabel>
                <content src="Text/ch1_1.xhtml"/>
              </navPoint>
            </navPoint>
          </navMap>
        </ncx>
        """.utf8)
        let ch1 = Data("<html xmlns=\"http://www.w3.org/1999/xhtml\"><head><title></title></head><body><p>First part body.</p></body></html>".utf8)
        let ch2 = Data("<html xmlns=\"http://www.w3.org/1999/xhtml\"><head><title></title></head><body><p>Nested section body.</p></body></html>".utf8)

        return PureZIPArchive.encode(entries: [
            ("mimetype", mimetype),
            ("META-INF/container.xml", container),
            ("OEBPS/content.opf", opf),
            ("OEBPS/toc.ncx", ncx),
            ("OEBPS/Text/ch1.xhtml", ch1),
            ("OEBPS/Text/ch1_1.xhtml", ch2)
        ])
    }
}
