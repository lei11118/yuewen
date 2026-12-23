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
        XCTAssertEqual(matchedRuns.count, lineWords.count, "关键行必须完整匹配全部 7 个词框，实际=\(matchedRuns.map(\.text))")
        for i in 1..<matchedRuns.count {
            XCTAssertGreaterThan(
                matchedRuns[i].bounds.x,
                matchedRuns[i - 1].bounds.x + matchedRuns[i - 1].bounds.width - 1.5,
                "行内词框应自左向右分离递增：\(matchedRuns[i - 1]) vs \(matchedRuns[i])"
            )
        }

        // Page 1：/Rotate 90 坐标归一化验证（提取词框必须严格对齐 PDFPage.bounds(for: .mediaBox)）
        let rawLayer1 = await extractor.pageTextLayer(for: doc, documentFingerprint: "r1-openstax-p1", pageIndex: 1, diagnostics: diag)
        let layer1 = try XCTUnwrap(rawLayer1)
        XCTAssertEqual(layer1.sourceKind, .nativePDF)
        XCTAssertTrue(layer1.normalizedText.contains("Rotated"), "Rotate 90 页面应正确提取文本，实际=[\(layer1.normalizedText)]")
        XCTAssertTrue(layer1.normalizedText.contains("check"), "Rotate 90 页面应正确提取文本，实际=[\(layer1.normalizedText)]")

        let page1 = try XCTUnwrap(doc.page(at: 1))
        XCTAssertEqual(page1.rotation, 90)
        let bounds1 = page1.bounds(for: .mediaBox)
        XCTAssertFalse(layer1.originalRuns.isEmpty)
        for run in layer1.originalRuns {
            let r = run.bounds.cgRect
            XCTAssertGreaterThan(r.width, 0.5)
            XCTAssertGreaterThan(r.height, 0.5)
            XCTAssertGreaterThanOrEqual(r.minX, bounds1.minX - 2.0)
            XCTAssertLessThanOrEqual(r.maxX, bounds1.maxX + 2.0)
            XCTAssertGreaterThanOrEqual(r.minY, bounds1.minY - 2.0)
            XCTAssertLessThanOrEqual(r.maxY, bounds1.maxY + 2.0)
        }
        let rotatedRun = try XCTUnwrap(layer1.originalRuns.first { $0.text == "Rotated" })
        let rotatedHit = RangeSelectionEngine().select(
            at: PDFPagePoint(x: rotatedRun.bounds.cgRect.midX, y: rotatedRun.bounds.cgRect.midY),
            granularity: .word,
            in: layer1,
            documentFingerprint: "r1-openstax-p1"
        )
        XCTAssertEqual(rotatedHit?.selectedNormalizedText, "Rotated")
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
        let topColRange = try XCTUnwrap(norm.range(of: "Great places", options: .caseInsensitive), "缺失上半区内容，实际=[\(norm)]")
        let bannerRange = try XCTUnwrap(norm.range(of: "Vocabulary and grammar review", options: .caseInsensitive), "缺失通栏分隔带，实际=[\(norm)]")
        let bottomColRange = try XCTUnwrap(norm.range(of: "Getting from A to B", options: .caseInsensitive), "缺失下半区内容，实际=[\(norm)]")
        XCTAssertLessThan(topColRange.lowerBound, bannerRange.lowerBound, "上半区表格应排在通栏分隔带之前")
        XCTAssertLessThan(bannerRange.lowerBound, bottomColRange.lowerBound, "通栏分隔带应排在下半区表格之前")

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
            XCTFail("期望抛出 CancellationError")
        } catch is CancellationError {
            // 预期取消路径
        }
    }

    // MARK: - 4. R1 回归补充：/Rotate 90 坐标对齐、Type0 Identity-H CID32 宽度防护、TextNormalizer 边界与双碎片连字符拆词

    func testRotate90SyntheticPDFWordBoundsAlignWithMediaBox() async throws {
        let content = """
        BT
        /F1 12 Tf
        1 0 0 1 100 700 Tm
        (Rotated mediaBox alignment check) Tj
        ET
        """
        let pdfData = buildMinimalPDF(
            objects: [
                1: Data("<< /Type /Catalog /Pages 2 0 R >>".utf8),
                2: Data("<< /Type /Pages /Kids [3 0 R] /Count 1 >>".utf8),
                3: Data("<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Rotate 90 /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>".utf8),
                4: Data("<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>".utf8),
                5: makePDFStreamObject(content)
            ],
            rootObjectID: 1
        )

        let doc = try XCTUnwrap(PDFDocument(data: pdfData))
        let page = try XCTUnwrap(doc.page(at: 0))
        XCTAssertEqual(page.rotation, 90)
        let mediaBounds = page.bounds(for: .mediaBox)
        XCTAssertEqual(mediaBounds, CGRect(x: 0, y: 0, width: 612, height: 792))

        let extractor = DocumentTextExtractor()
        let rawLayer = await extractor.pageTextLayer(for: doc, documentFingerprint: "r1-rot90-synth", pageIndex: 0)
        let layer = try XCTUnwrap(rawLayer)
        XCTAssertEqual(layer.sourceKind, .nativePDF)
        XCTAssertTrue(layer.normalizedText.contains("Rotated mediaBox alignment check"))

        let firstRun = try XCTUnwrap(layer.originalRuns.first { $0.text == "Rotated" })
        XCTAssertEqual(firstRun.bounds.x, 100.0, accuracy: 6.0, "Rotate 90 页面词框 X 必须对齐未旋转 MediaBox 坐标")
        XCTAssertEqual(firstRun.bounds.y, 700.0, accuracy: 12.0, "Rotate 90 页面词框 Y 必须对齐未旋转 MediaBox 坐标")
        for run in layer.originalRuns {
            XCTAssertTrue(mediaBounds.insetBy(dx: -2, dy: -2).contains(run.bounds.cgRect), "词框 \(run.bounds.cgRect) 超出 MediaBox \(mediaBounds)")
        }
    }

    func testType0IdentityHCID32Width500WithoutSpaceMappingSplits020EmGap() async throws {
        let cmap = """
        /CIDInit /ProcSet findresource begin
        12 dict begin
        begincmap
        /CIDSystemInfo << /Registry (Adobe) /Ordering (UCS) /Supplement 0 >> def
        /CMapName /Yuewen-Test-Type0-UCS2 def
        /CMapType 2 def
        1 begincodespacerange
        <0000> <FFFF>
        endcodespacerange
        10 beginbfchar
        <0061> <0061>
        <0062> <0062>
        <0064> <0064>
        <0065> <0065>
        <0069> <0069>
        <006C> <006C>
        <006E> <006E>
        <006F> <006F>
        <0072> <0072>
        <0073> <0073>
        endbfchar
        endcmap
        CMapName currentdict /CMap defineresource pop
        end
        end
        """
        // "and" <0061006E0064>, TJ -200 (= +0.20em), "b" <0062>, TJ -200, "is" <00690073>, TJ -200, "ordered" <006F007200640065007200650064>
        let content = """
        BT
        /C0 10 Tf
        1 0 0 1 72 700 Tm
        [<0061006E0064>-200<0062>-200<00690073>-200<006F007200640065007200650064>] TJ
        ET
        """
        let pdfData = buildMinimalPDF(
            objects: [
                1: Data("<< /Type /Catalog /Pages 2 0 R >>".utf8),
                2: Data("<< /Type /Pages /Kids [3 0 R] /Count 1 >>".utf8),
                3: Data("<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << /Font << /C0 4 0 R >> >> /Contents 5 0 R >>".utf8),
                4: Data("<< /Type /Font /Subtype /Type0 /BaseFont /SyntheticType0 /Encoding /Identity-H /DescendantFonts [6 0 R] /ToUnicode 7 0 R >>".utf8),
                5: makePDFStreamObject(content),
                6: Data("<< /Type /Font /Subtype /CIDFontType2 /BaseFont /SyntheticType0 /CIDSystemInfo << /Registry (Adobe) /Ordering (Identity) /Supplement 0 >> /DW 500 /W [32 [500] 97 122 500] >>".utf8),
                7: makePDFStreamObject(cmap)
            ],
            rootObjectID: 1
        )

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("r1_type0_cid32_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let tempURL = tempDir.appendingPathComponent("type0_cid32.pdf")
        try pdfData.write(to: tempURL, options: .atomic)

        let doc = try XCTUnwrap(PDFDocument(url: tempURL))
        let page = try XCTUnwrap(doc.page(at: 0))
        let cgPage = try XCTUnwrap(page.pageRef)
        let streamRes = PDFContentStreamExtractor.extract(
            cgPage: cgPage,
            pageBounds: page.bounds(for: .mediaBox),
            pageIndex: 0
        )
        let streamTexts = streamRes.fragments.map(\.text)
        XCTAssertTrue(streamTexts.contains("and"), "0.20em 间距必须拆出 'and'，实际=\(streamTexts)")
        XCTAssertTrue(streamTexts.contains("b"), "0.20em 间距必须拆出 'b'，实际=\(streamTexts)")
        XCTAssertFalse(streamTexts.contains("andb"), "CID 32 宽度 500 不得误当成空格宽度导致 'andb' 粘连：\(streamTexts)")

        let extractor = DocumentTextExtractor()
        let rawLayer = await extractor.pageTextLayer(for: doc, documentFingerprint: "r1-type0-cid32", pageIndex: 0)
        let layer = try XCTUnwrap(rawLayer)
        XCTAssertEqual(layer.sourceKind, .nativePDF)
        XCTAssertTrue(layer.normalizedText.contains("and b"), "实际 normalized=[\(layer.normalizedText)]")
        XCTAssertFalse(layer.normalizedText.contains("andb"))

        let rawDataLayer = await extractor.pageTextLayer(
            for: .data(pdfData),
            documentFingerprint: "r1-type0-cid32-rawdata",
            pageIndex: 0
        )
        let dataLayer = try XCTUnwrap(rawDataLayer)
        XCTAssertEqual(dataLayer.sourceKind, .nativePDF)
        XCTAssertTrue(dataLayer.normalizedText.contains("and b"), "rawData 路径实际 normalized=[\(dataLayer.normalizedText)]")
        XCTAssertFalse(dataLayer.normalizedText.contains("andb"))
    }

    func testTextNormalizerEdgeCasesEquationLabelsHeaderBannerAndVerticalFraction() {
        // (a) 单栏含右对齐公式编号 (1.4)/(1.5)/(1.6) 不得误判为 2 栏
        let eqFrags: [RawTextFragment] = [
            RawTextFragment(pageIndex: 0, text: "f(x) = x^2 + 2x + 1", bounds: PDFPageRect(x: 72, y: 660, width: 160, height: 12)),
            RawTextFragment(pageIndex: 0, text: "(1.4)", bounds: PDFPageRect(x: 492, y: 660, width: 28, height: 12)),
            RawTextFragment(pageIndex: 0, text: "g(x) = sin(x) + cos(x)", bounds: PDFPageRect(x: 72, y: 628, width: 170, height: 12)),
            RawTextFragment(pageIndex: 0, text: "(1.5)", bounds: PDFPageRect(x: 492, y: 628, width: 28, height: 12)),
            RawTextFragment(pageIndex: 0, text: "h(x) = exp(x) - 1", bounds: PDFPageRect(x: 72, y: 596, width: 150, height: 12)),
            RawTextFragment(pageIndex: 0, text: "(1.6)", bounds: PDFPageRect(x: 492, y: 596, width: 28, height: 12))
        ]
        let (eqLines, eqCols) = TextNormalizer.restoreReadingLinesWithColumnCount(from: eqFrags, pageWidth: 595)
        XCTAssertEqual(eqCols, 1, "右对齐公式编号不得误判为多栏")
        XCTAssertEqual(eqLines.count, 3)
        XCTAssertEqual(eqLines.map { $0.last?.text }, ["(1.4)", "(1.5)", "(1.6)"])

        // (b) 顶部双端页眉 102 + Chapter 1 | Functions and Graphs 不被下方多栏吞并
        let headerAndTwoColFrags: [RawTextFragment] = [
            RawTextFragment(pageIndex: 0, text: "102", bounds: PDFPageRect(x: 48, y: 745, width: 22, height: 12)),
            RawTextFragment(pageIndex: 0, text: "Chapter 1 | Functions and Graphs", bounds: PDFPageRect(x: 340, y: 745, width: 205, height: 12)),
            RawTextFragment(pageIndex: 0, text: "Left column paragraph line one", bounds: PDFPageRect(x: 48, y: 680, width: 205, height: 12)),
            RawTextFragment(pageIndex: 0, text: "Right column paragraph line one", bounds: PDFPageRect(x: 330, y: 680, width: 210, height: 12)),
            RawTextFragment(pageIndex: 0, text: "Left column paragraph line two", bounds: PDFPageRect(x: 48, y: 650, width: 205, height: 12)),
            RawTextFragment(pageIndex: 0, text: "Right column paragraph line two", bounds: PDFPageRect(x: 330, y: 650, width: 210, height: 12)),
            RawTextFragment(pageIndex: 0, text: "Left column paragraph line three", bounds: PDFPageRect(x: 48, y: 620, width: 205, height: 12)),
            RawTextFragment(pageIndex: 0, text: "Right column paragraph line three", bounds: PDFPageRect(x: 330, y: 620, width: 210, height: 12))
        ]
        let (hdrLines, hdrCols) = TextNormalizer.restoreReadingLinesWithColumnCount(from: headerAndTwoColFrags, pageWidth: 595)
        XCTAssertGreaterThanOrEqual(hdrCols, 2)
        let firstLineText = hdrLines.first?.map(\.text).joined(separator: " ") ?? ""
        XCTAssertTrue(firstLineText.contains("102") && firstLineText.contains("Chapter 1 | Functions and Graphs"), "顶部双端页眉必须独立置顶，实际首行=[\(firstLineText)]")
        let fullText = hdrLines.map { $0.map(\.text).joined(separator: " ") }.joined(separator: "\n")
        if let left3 = fullText.range(of: "Left column paragraph line three"),
           let right1 = fullText.range(of: "Right column paragraph line one") {
            XCTAssertLessThan(left3.lowerBound, right1.lowerBound, "下方两栏应保持列主序")
        } else {
            XCTFail("缺失多栏文本：\(fullText)")
        }

        // (c) 垂直紧凑上下分式行不误合并为同行（midY 差 <= 容差但垂直重叠率 <= 0.30 且横向重叠）
        let fractionFrags: [RawTextFragment] = [
            RawTextFragment(pageIndex: 0, text: "x+1", bounds: PDFPageRect(x: 120, y: 500.0, width: 22, height: 5.0)),
            RawTextFragment(pageIndex: 0, text: "2", bounds: PDFPageRect(x: 126, y: 495.5, width: 10, height: 5.0))
        ]
        let fractionLines = TextNormalizer.restoreReadingLines(from: fractionFrags, pageWidth: 595)
        XCTAssertEqual(fractionLines.count, 2, "垂直紧凑上下分式不得误合并为同一行，实际=\(fractionLines.map { $0.map(\.text) })")
        XCTAssertEqual(fractionLines[0].map(\.text), ["x+1"])
        XCTAssertEqual(fractionLines[1].map(\.text), ["2"])

        // (d) 14.5pt 数学分式（垂直重叠 ~0.21）：opp / hyp 与 1 / 100 严禁合并为 "opphyp" / "1001" / "1100"
        let oppHypFrags: [RawTextFragment] = [
            RawTextFragment(pageIndex: 0, text: "=", bounds: PDFPageRect(x: 80, y: 400.0, width: 10, height: 14.5)),
            RawTextFragment(pageIndex: 0, text: "opp", bounds: PDFPageRect(x: 100, y: 406.0, width: 26, height: 14.5)),
            RawTextFragment(pageIndex: 0, text: "hyp", bounds: PDFPageRect(x: 100, y: 394.55, width: 26, height: 14.5))
        ]
        let oppHypLayer = TextNormalizer.buildPageTextLayer(pageIndex: 0, sourceKind: .nativePDF, fragments: oppHypFrags, pageWidth: 595)
        XCTAssertFalse(oppHypLayer.normalizedText.contains("opphyp"), "14.5pt 垂直分式 opp/hyp 不得合并为 opphyp，实际=[\(oppHypLayer.normalizedText)]")
        XCTAssertTrue(oppHypLayer.normalizedText.contains("opp") && oppHypLayer.normalizedText.contains("hyp"))

        let numDenFrags: [RawTextFragment] = [
            RawTextFragment(pageIndex: 0, text: "=", bounds: PDFPageRect(x: 148, y: 320.0, width: 10, height: 14.5)),
            RawTextFragment(pageIndex: 0, text: "1", bounds: PDFPageRect(x: 174, y: 326.0, width: 12, height: 14.5)),
            RawTextFragment(pageIndex: 0, text: "100", bounds: PDFPageRect(x: 168, y: 314.55, width: 24, height: 14.5))
        ]
        let numDenLayer = TextNormalizer.buildPageTextLayer(pageIndex: 0, sourceKind: .nativePDF, fragments: numDenFrags, pageWidth: 595)
        XCTAssertFalse(numDenLayer.normalizedText.contains("1001"), "14.5pt 垂直分式 1/100 不得合并为 1001，实际=[\(numDenLayer.normalizedText)]")
        XCTAssertFalse(numDenLayer.normalizedText.contains("1100"), "14.5pt 垂直分式 1/100 不得合并为 1100，实际=[\(numDenLayer.normalizedText)]")
        XCTAssertTrue(numDenLayer.normalizedText.contains("1") && numDenLayer.normalizedText.contains("100"))
    }

    func testAdjacentHyphenFragmentsSplitRightGluedWordWhilePreservingCrossLineHyphen() async throws {
        let tempDictDir = FileManager.default.temporaryDirectory.appendingPathComponent("r1_adj_hyphen_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDictDir) }
        let dict = DictionaryDatabaseService(workingDirectory: tempDictDir)
        await dict.prewarmAsync()

        // 同行相邻双碎片 "Short-" + "answerquestions" -> 拆分后片为 "answer" + "questions"
        let sameLineFragments = [
            RawTextFragment(pageIndex: 0, text: "Short-", bounds: PDFPageRect(x: 40, y: 300, width: 38, height: 14)),
            RawTextFragment(pageIndex: 0, text: "answerquestions", bounds: PDFPageRect(x: 78, y: 300, width: 100, height: 14))
        ]
        let processedSameLine = DocumentTextExtractor.postProcessExtractedFragments(sameLineFragments, dictionaryService: dict)
        XCTAssertEqual(processedSameLine.map(\.text), ["Short-", "answer", "questions"])

        // 跨行断词 "repre-" (y=300) + "sentation" (y=280) 绝不拆分，留给 TextNormalizer 合并
        let crossLineFragments = [
            RawTextFragment(pageIndex: 0, text: "repre-", bounds: PDFPageRect(x: 240, y: 300, width: 38, height: 14)),
            RawTextFragment(pageIndex: 0, text: "sentation", bounds: PDFPageRect(x: 40, y: 280, width: 64, height: 14))
        ]
        let processedCrossLine = DocumentTextExtractor.postProcessExtractedFragments(crossLineFragments, dictionaryService: dict)
        XCTAssertEqual(processedCrossLine.map(\.text), ["repre-", "sentation"])
    }

    func testNativeExtractionPreservesLongMathWordsWithoutSplitting() async throws {
        let content = """
        BT
        /F1 11 Tf
        1 0 0 1 72 700 Tm
        (Trigonometric antiderivatives and extrema) Tj
        ET
        """
        let pdfData = buildMinimalPDF(
            objects: [
                1: Data("<< /Type /Catalog /Pages 2 0 R >>".utf8),
                2: Data("<< /Type /Pages /Kids [3 0 R] /Count 1 >>".utf8),
                3: Data("<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>".utf8),
                4: Data("<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>".utf8),
                5: makePDFStreamObject(content)
            ],
            rootObjectID: 1
        )

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("r1_long_math_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let pdfURL = tempDir.appendingPathComponent("math_words.pdf")
        try pdfData.write(to: pdfURL, options: .atomic)

        let doc = try XCTUnwrap(PDFDocument(url: pdfURL))
        let page = try XCTUnwrap(doc.page(at: 0))
        let cgPage = try XCTUnwrap(page.pageRef)
        let streamRes = PDFContentStreamExtractor.extract(
            cgPage: cgPage,
            pageBounds: page.bounds(for: .mediaBox),
            pageIndex: 0
        )
        let streamWords = streamRes.fragments.map(\.text)
        XCTAssertTrue(streamWords.contains("Trigonometric"), "原生流不应切碎 Trigonometric，实际=\(streamWords)")
        XCTAssertTrue(streamWords.contains("antiderivatives"), "原生流不应切碎 antiderivatives，实际=\(streamWords)")
        XCTAssertTrue(streamWords.contains("extrema"), "原生流不应切碎 extrema，实际=\(streamWords)")

        let extractor = DocumentTextExtractor()
        let rawLayer = await extractor.pageTextLayer(for: doc, documentFingerprint: "r1-long-math", pageIndex: 0)
        let layer = try XCTUnwrap(rawLayer)
        XCTAssertEqual(layer.sourceKind, .nativePDF)
        for intact in ["Trigonometric", "antiderivatives", "extrema"] {
            XCTAssertTrue(layer.normalizedText.contains(intact), "缺失完整长词 '\(intact)'，实际=[\(layer.normalizedText)]")
        }
        for broken in ["Tri go no metric", "ant i derivatives", "ext rem a"] {
            XCTAssertFalse(layer.normalizedText.contains(broken), "长数学词被错误切碎为 '\(broken)'：[\(layer.normalizedText)]")
        }
    }

    func testEPUBSelfClosingHeadingParagraphAndBlockquoteDoNotPolluteSubsequentParagraphs() async throws {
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
            <dc:title>Self Closing Tags Book</dc:title>
            <dc:creator>Tester</dc:creator>
          </metadata>
          <manifest>
            <item id="c1" href="Text/ch1.xhtml" media-type="application/xhtml+xml"/>
          </manifest>
          <spine>
            <itemref idref="c1"/>
          </spine>
        </package>
        """.utf8)
        let ch1 = Data("""
        <html xmlns="http://www.w3.org/1999/xhtml">
          <head><title></title></head>
          <body>
            <h1 title="ONE"/>
            <p/>
            <blockquote/>
            <p>The afternoon sun slanted across the wooden desk.</p>
          </body>
        </html>
        """.utf8)
        let epubData = PureZIPArchive.encode(entries: [
            ("mimetype", mimetype),
            ("META-INF/container.xml", container),
            ("OEBPS/content.opf", opf),
            ("OEBPS/Text/ch1.xhtml", ch1)
        ])

        let book = try await EPUBDocumentService.parseBookAsync(from: epubData, fallbackTitle: "Self Closing Tags Book")
        XCTAssertEqual(book.chapters.count, 1)
        let ch = book.chapters[0]
        XCTAssertEqual(ch.title, "ONE", "自闭合 <h1 title=\"ONE\"/> 应作为章节标题而不吞并后续段落")
        XCTAssertEqual(ch.paragraphs, ["The afternoon sun slanted across the wooden desk."])
        XCTAssertEqual(
            ch.blocks,
            [.paragraph(text: "The afternoon sun slanted across the wooden desk.", isQuote: false)],
            "自闭合 <p/> / <blockquote/> 绝不能污染后续正文段落为 heading 或 quote"
        )
    }

    private func makePDFStreamObject(_ body: String) -> Data {
        let raw = Data(body.utf8)
        var out = Data("<< /Length \(raw.count) >>\nstream\n".utf8)
        out.append(raw)
        out.append(Data("\nendstream".utf8))
        return out
    }

    private func buildMinimalPDF(objects: [Int: Data], rootObjectID: Int) -> Data {
        var data = Data("%PDF-1.4\n".utf8)
        let sortedIDs = objects.keys.sorted()
        var offsets: [Int: Int] = [:]
        for objID in sortedIDs {
            offsets[objID] = data.count
            data.append(Data("\(objID) 0 obj\n".utf8))
            if let body = objects[objID] {
                data.append(body)
            }
            data.append(Data("\nendobj\n".utf8))
        }
        let xrefOffset = data.count
        let maxID = sortedIDs.last ?? 0
        data.append(Data("xref\n0 \(maxID + 1)\n0000000000 65535 f \n".utf8))
        for id in 1...maxID {
            let off = offsets[id] ?? 0
            data.append(Data(String(format: "%010d 00000 n \n", off).utf8))
        }
        data.append(Data("trailer\n<< /Size \(maxID + 1) /Root \(rootObjectID) 0 R >>\nstartxref\n\(xrefOffset)\n%%EOF\n".utf8))
        return data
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
