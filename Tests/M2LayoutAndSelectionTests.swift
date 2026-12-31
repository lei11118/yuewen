import CoreGraphics
import Foundation
import PDFKit
import UIKit
import XCTest
@testable import YuewenPrototype

private actor SpyLayoutOCRService: OCRLayoutRecognizing {
    private(set) var callCount: Int = 0

    func recognizeImage(
        _ cgImage: CGImage,
        pageBounds: CGRect,
        pageIndex: Int,
        languages: [String]
    ) async throws -> [RawTextFragment] {
        try await recognizeLayout(cgImage, pageBounds: pageBounds, pageIndex: pageIndex, languages: languages).fragments
    }

    func recognizeLayout(
        _ cgImage: CGImage,
        pageBounds: CGRect,
        pageIndex: Int,
        languages: [String]
    ) async throws -> OCRRecognitionResult {
        callCount += 1
        let line1Bounds = PDFPageRect(x: 48, y: 620, width: 490, height: 16)
        let line2Bounds = PDFPageRect(x: 48, y: 590, width: 490, height: 16)
        let style1 = TextFragmentStyleMetadata(fontName: "VisionOCR", fontSize: 12.5, ocrObservationBounds: line1Bounds)
        let style2 = TextFragmentStyleMetadata(fontName: "VisionOCR", fontSize: 12.5, ocrObservationBounds: line2Bounds)

        let frags: [RawTextFragment] = [
            RawTextFragment(pageIndex: pageIndex, text: "Alpha", bounds: PDFPageRect(x: 56, y: 620, width: 42, height: 14), followedByWhitespaceInSource: true, style: style1),
            RawTextFragment(pageIndex: pageIndex, text: "Metric", bounds: PDFPageRect(x: 102, y: 620, width: 48, height: 14), followedByWhitespaceInSource: false, style: style1),
            RawTextFragment(pageIndex: pageIndex, text: "99.4%", bounds: PDFPageRect(x: 330, y: 620, width: 44, height: 14), followedByWhitespaceInSource: false, style: style1),
            RawTextFragment(pageIndex: pageIndex, text: "Beta", bounds: PDFPageRect(x: 56, y: 590, width: 38, height: 14), followedByWhitespaceInSource: true, style: style2),
            RawTextFragment(pageIndex: pageIndex, text: "Latency", bounds: PDFPageRect(x: 98, y: 590, width: 58, height: 14), followedByWhitespaceInSource: false, style: style2),
            RawTextFragment(pageIndex: pageIndex, text: "3.1ms", bounds: PDFPageRect(x: 330, y: 590, width: 44, height: 14), followedByWhitespaceInSource: false, style: style2)
        ]
        let barriers: [LayoutGraphicBarrier] = [
            LayoutGraphicBarrier(kind: .tableBorder, bounds: PDFPageRect(x: 48, y: 576, width: 460, height: 66)),
            LayoutGraphicBarrier(kind: .verticalDivider, bounds: PDFPageRect(x: 280, y: 576, width: 1.5, height: 66)),
            LayoutGraphicBarrier(kind: .horizontalRule, bounds: PDFPageRect(x: 48, y: 610, width: 460, height: 1.0))
        ]
        return OCRRecognitionResult(fragments: frags, graphicBarriers: barriers)
    }
}

@MainActor
final class M2LayoutAndSelectionTests: XCTestCase {

    private func fixtureURL(named name: String, ext: String = "pdf", filePath: StaticString = #filePath) throws -> URL {
        if let bundled = Bundle.main.url(forResource: name, withExtension: ext, subdirectory: "Fixtures")
            ?? Bundle.main.url(forResource: name, withExtension: ext) {
            return bundled
        }
        let repoRoot = URL(fileURLWithPath: "\(filePath)")
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let fallback = repoRoot
            .appendingPathComponent("Fixtures", isDirectory: true)
            .appendingPathComponent("\(name).\(ext)")
        XCTAssertTrue(FileManager.default.fileExists(atPath: fallback.path), "Missing fixture \(fallback.path)")
        return fallback
    }

    private func testSampleURL(named name: String, ext: String = "pdf", filePath: StaticString = #filePath) throws -> URL {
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
        XCTAssertTrue(FileManager.default.fileExists(atPath: fallback.path), "Missing test sample \(fallback.path)")
        return fallback
    }

    // MARK: - 1. PDF 图形隔断提取（m/l/re/S/s/B/b/f/F/f*/h/W/W* + q/Q/cm）

    func testGraphicBarrierExtractionWithCTMAndClipPathFiltering() throws {
        let url = try fixtureURL(named: "complex_academic_layout")
        let doc = try XCTUnwrap(PDFDocument(url: url))
        XCTAssertEqual(doc.pageCount, 2)

        // Page 0: CTM 平移竖栏线 + 页眉/页脚/脚注横线 + 嵌入表框 + CTM 侧边栏框 + 全页裁剪/白底背景排除
        let page0 = try XCTUnwrap(doc.page(at: 0))
        let cgPage0 = try XCTUnwrap(page0.pageRef)
        let res0 = PDFContentStreamExtractor.extract(
            cgPage: cgPage0,
            pageBounds: page0.bounds(for: .mediaBox),
            pageIndex: 0
        )

        let verticals0 = res0.graphicBarriers.filter { $0.kind == .verticalDivider }
        let horizontals0 = res0.graphicBarriers.filter { $0.kind == .horizontalRule }
        let tables0 = res0.graphicBarriers.filter { $0.kind == .tableBorder }
        let boxes0 = res0.graphicBarriers.filter { $0.kind == .boxBorder }

        // 竖栏线：CTM 平移 x=282 + 表格内部竖线 x=376
        XCTAssertTrue(
            verticals0.contains { abs($0.bounds.cgRect.midX - 282.0) <= 2.0 && $0.bounds.height >= 400.0 },
            "应通过 q/cm/Q 准确提取 x=282 主竖栏分隔线，实际=\(verticals0)"
        )
        XCTAssertTrue(
            verticals0.contains { abs($0.bounds.cgRect.midX - 376.0) <= 2.0 && $0.bounds.height >= 90.0 },
            "应提取表格内竖线 x=376，实际=\(verticals0)"
        )

        // 水平线：页眉横线 y=742，脚注填充细线 y=176 (re f)，页脚横线 y=72，表内横线 y=562/536
        for expectedY in [742.0, 562.0, 536.0, 176.0, 72.0] {
            XCTAssertTrue(
                horizontals0.contains { abs($0.bounds.cgRect.midY - expectedY) <= 2.5 },
                "应提取 y=\(expectedY) 水平隔断线，实际=\(horizontals0.map(\.bounds.cgRect.midY))"
            )
        }

        // 表框 & 侧边栏框
        XCTAssertTrue(
            tables0.contains { abs($0.bounds.x - 294.0) <= 2.0 && abs($0.bounds.width - 156.0) <= 2.0 },
            "应提取嵌入表格外框 (294,492,156,98)，实际=\(tables0)"
        )
        XCTAssertTrue(
            boxes0.contains { abs($0.bounds.x - 464.0) <= 2.0 && abs($0.bounds.width - 102.0) <= 2.0 },
            "应通过 q/cm/re B/Q 提取侧边栏框 (464,448,102,230)，实际=\(boxes0)"
        )

        // 全页白底背景 (0,0,612,792) 与 W/n 裁剪路径绝不能被误报为隔断
        XCTAssertFalse(
            res0.graphicBarriers.contains { $0.bounds.width >= 580 && $0.bounds.height >= 720 },
            "全页背景/裁剪路径不得误报为图形隔断：\(res0.graphicBarriers)"
        )

        // Page 1: f* 细线 + s 局部脚注线 + h 闭合路径表框 + W* n 裁剪过滤
        let page1 = try XCTUnwrap(doc.page(at: 1))
        let cgPage1 = try XCTUnwrap(page1.pageRef)
        let res1 = PDFContentStreamExtractor.extract(
            cgPage: cgPage1,
            pageBounds: page1.bounds(for: .mediaBox),
            pageIndex: 1
        )
        XCTAssertTrue(res1.graphicBarriers.contains { $0.kind == .tableBorder && abs($0.bounds.width - 504.0) <= 2.0 })
        XCTAssertTrue(res1.graphicBarriers.contains { $0.kind == .horizontalRule && abs($0.bounds.cgRect.midY - 220.0) <= 2.0 && abs($0.bounds.width - 166.0) <= 2.0 })
        XCTAssertTrue(res1.graphicBarriers.contains { $0.kind == .horizontalRule && abs($0.bounds.cgRect.midY - 728.0) <= 2.0 })
        XCTAssertFalse(res1.graphicBarriers.contains { $0.bounds.width >= 580 && $0.bounds.height >= 720 })
    }

    // MARK: - 2. 2D 排版树（栏、块切分：Whitespace River / Leading Jump / First-Line Indent / Font Jump / Local Footnote）

    func test2DLayoutTreeSplittingRulesAndMathSpanTagging() async throws {
        let url = try fixtureURL(named: "complex_academic_layout")
        let doc = try XCTUnwrap(PDFDocument(url: url))
        let extractor = DocumentTextExtractor()

        // Page 0
        let rawLayer0 = await extractor.pageTextLayer(for: doc, documentFingerprint: "m2-complex-p0", pageIndex: 0)
        let layer0 = try XCTUnwrap(rawLayer0)
        let tree0 = try XCTUnwrap(layer0.layoutTree, "PageTextLayer 必须挂载 PageLayoutTree")
        XCTAssertEqual(layer0.sourceKind, .nativePDF)

        let blocks0 = tree0.allBlocks
        XCTAssertTrue(tree0.regions.contains { $0.kind == .header }, "应识别顶部页眉 Region")
        XCTAssertTrue(tree0.regions.contains { $0.kind == .banner }, "应识别跨栏主标题 Banner")
        XCTAssertTrue(tree0.regions.contains { $0.kind == .body && $0.columns.count == 2 }, "正文区应分裂为左右 2 栏")
        XCTAssertTrue(tree0.regions.contains { $0.kind == .marginalia }, "应独立分离右侧 Marginalia 侧边栏 Region")
        XCTAssertTrue(tree0.regions.contains { $0.kind == .footnote }, "应分离底部脚注 Region")
        XCTAssertTrue(tree0.regions.contains { $0.kind == .footer }, "应识别底部页脚 Region")

        // 验证左栏内：标题 + 第1段(行距跳变) + 第2段(行距跳变+缩进) + 第3段(纯首行缩进无额外行距) 全部切分为独立 Block
        let bodyRegion0 = try XCTUnwrap(tree0.regions.first { $0.kind == .body })
        let leftCol0 = bodyRegion0.columns[0]
        let leftBlockTexts = leftCol0.blocks.map { block in
            block.readingRange.substring(in: layer0.readingText)
        }
        XCTAssertGreaterThanOrEqual(leftCol0.blocks.count, 4, "左栏应拆出标题 + 3 个段落块，实际=\(leftBlockTexts)")
        XCTAssertTrue(leftBlockTexts.contains { $0.contains("Column dividers prevent") && !$0.contains("Moreover") })
        XCTAssertTrue(leftBlockTexts.contains { $0.contains("Moreover") && !$0.contains("Furthermore") })
        XCTAssertTrue(leftBlockTexts.contains { $0.contains("Furthermore") && $0.contains("without extra") })

        // 验证右栏嵌入表格单元格块 (.tableCell)
        let rightCol0 = bodyRegion0.columns[1]
        let tableCellBlocks = rightCol0.blocks.filter { $0.kind == .tableCell }
        XCTAssertGreaterThanOrEqual(tableCellBlocks.count, 4, "右栏嵌入表格应拆出独立 tableCell 块，实际=\(rightCol0.blocks.map(\.kind))")

        // 验证 MathSpan 标记：CMMI10 数学字体、Ts 上下标、Type3 字体与缺失 CMap
        let mathSpans0 = tree0.allMathSpans
        XCTAssertFalse(mathSpans0.isEmpty, "Page 0 数学公式行必须标出 MathSpan")
        XCTAssertTrue(mathSpans0.contains { $0.reasons.contains(.mathFont) && $0.text == "x" }, "应标出 CMMI10 mathFont 'x'，实际=\(mathSpans0)")
        XCTAssertTrue(mathSpans0.contains { $0.reasons.contains(.superscript) && $0.text == "2" }, "应标出上标 '2'，实际=\(mathSpans0)")
        XCTAssertTrue(mathSpans0.contains { $0.reasons.contains(.type3Font) && $0.reasons.contains(.missingCMap) }, "应标出 Type3 缺 CMap 符号，实际=\(mathSpans0)")
        XCTAssertTrue(mathSpans0.contains { $0.reasons.contains(.subscriptOffset) && $0.text == "i" }, "应标出下标 'i'，实际=\(mathSpans0)")

        // 验证符号级点选（点击上标 '2' 绝不吞并基准变量 'x'）
        let selector = RangeSelectionEngine()
        let supSpan = try XCTUnwrap(mathSpans0.first { $0.reasons.contains(.superscript) && $0.text == "2" })
        let supCenter = PDFPagePoint(x: supSpan.bounds.cgRect.midX, y: supSpan.bounds.cgRect.midY)
        let supSel = try XCTUnwrap(selector.select(at: supCenter, granularity: .word, in: layer0, documentFingerprint: "m2-complex-p0"))
        XCTAssertEqual(supSel.selectedNormalizedText, "2", "点击 MathSpan 上标 '2' 应实现符号级单选而非合并成 'x2'")

        // Page 1: 纯 Whitespace River 分栏 + 字体字号跳变分块 + 左栏局部脚注不切断同 Y 右栏
        let rawLayer1 = await extractor.pageTextLayer(for: doc, documentFingerprint: "m2-complex-p1", pageIndex: 1)
        let layer1 = try XCTUnwrap(rawLayer1)
        let tree1 = try XCTUnwrap(layer1.layoutTree)
        let bodyRegions1 = tree1.regions.filter { $0.kind == .body }
        XCTAssertTrue(bodyRegions1.contains { $0.columns.count == 2 }, "无竖线页面必须凭 Whitespace River (>=1.6*bodyFS, >=3行) 自动分出 2 栏")

        let upperRiverRegion = try XCTUnwrap(bodyRegions1.first { $0.columns.count == 2 && $0.columns[0].blocks.count >= 2 })
        let riverRightTexts = upperRiverRegion.columns[1].blocks.map { block in
            block.readingRange.substring(in: layer1.readingText)
        }
        XCTAssertGreaterThanOrEqual(riverRightTexts.count, 3, "右栏应凭字体字号跳变切出独立标题块与正文块，实际=\(riverRightTexts)")
        XCTAssertTrue(riverRightTexts.contains { $0.contains("3. Font Jump Subheading") && !$0.contains("Following paragraph") })

        // Page 1 局部左栏脚注不得切裂同 Y 右栏正文
        let page1Norm = layer1.normalizedText
        let rightContRange = try XCTUnwrap(page1Norm.range(of: "Right column continues undisturbed"))
        let rightEndRange = try XCTUnwrap(page1Norm.range(of: "without slicing right prose."))
        XCTAssertLessThan(rightContRange.lowerBound, rightEndRange.lowerBound)
        XCTAssertTrue(tree1.regions.contains { $0.kind == .table }, "闭合路径 h+S 表格应识别为 .table 区域")
        _ = blocks0
    }

    // MARK: - 3. VisionOCR 识别结果接入统一 2D 排版树与表格块作用域选区

    func testVisionOCRLayoutTreeIntegrationAndRealScannedTable() async throws {
        // (a) 确定性 SpyLayoutOCRService 校验 OCR observation + graphicBarriers 无缝落入 PageLayoutTree
        let spyOCR = SpyLayoutOCRService()
        let extractor = DocumentTextExtractor(ocrService: spyOCR)
        let scannedURL = try fixtureURL(named: "scanned_image_only")
        let scannedDoc = try XCTUnwrap(PDFDocument(url: scannedURL))

        let rawLayer = await extractor.pageTextLayer(for: scannedDoc, documentFingerprint: "m2-ocr-layout", pageIndex: 0)
        let layer = try XCTUnwrap(rawLayer)
        XCTAssertEqual(layer.sourceKind, .visionOCR)
        let tree = try XCTUnwrap(layer.layoutTree)
        XCTAssertTrue(tree.regions.contains { $0.kind == .table }, "OCR 表格边框与隔断应生成 .table Region")
        let cells = tree.allBlocks.filter { $0.kind == .tableCell }
        XCTAssertGreaterThanOrEqual(cells.count, 4, "OCR 2x2 表格应切出 4 个独立 tableCell 块")

        // 同 Y 从左单元格拖入右单元格 (x: 65 -> 360, y: 627) 严禁跨栏吸入 "99.4%"
        let selector = RangeSelectionEngine()
        let ocrDrag = try XCTUnwrap(selector.selectRange(
            from: PDFPagePoint(x: 65, y: 627),
            to: PDFPagePoint(x: 360, y: 627),
            granularity: .customRange,
            in: layer,
            documentFingerprint: "m2-ocr-layout"
        ))
        XCTAssertTrue(ocrDrag.selectedNormalizedText.contains("Alpha"))
        XCTAssertFalse(ocrDrag.selectedNormalizedText.contains("99.4%"), "OCR 表格同 Y 拖拽不得误选右列单元格：\(ocrDrag.selectedNormalizedText)")

        // (b) 真实 VisionOCRService 在 synthetic_scanned_table_multicol.pdf 上产出完整 PageLayoutTree
        let realSampleURL = try testSampleURL(named: "synthetic_scanned_table_multicol")
        let realDoc = try XCTUnwrap(PDFDocument(url: realSampleURL))
        let realExtractor = DocumentTextExtractor(ocrService: VisionOCRService())
        let rawRealLayer = await realExtractor.pageTextLayer(for: realDoc, documentFingerprint: "m2-real-ocr", pageIndex: 0)
        let realLayer = try XCTUnwrap(rawRealLayer)
        XCTAssertEqual(realLayer.sourceKind, .visionOCR)
        let realTree = try XCTUnwrap(realLayer.layoutTree)
        XCTAssertFalse(realTree.allBlocks.isEmpty)
        XCTAssertGreaterThanOrEqual(realTree.regions.count, 1)
    }

    // MARK: - 4. CI 性能红线：单页 2D Layout Tree 构建 <= 8ms

    func testLayoutTreeBuildTimingRedlineUnder8msPerPage() async throws {
        let twoColURL = try fixtureURL(named: "two_column_academic")
        let twoColDoc = try XCTUnwrap(PDFDocument(url: twoColURL))
        let twoColCGPage = try XCTUnwrap(twoColDoc.page(at: 0)?.pageRef)
        let twoColBounds = try XCTUnwrap(twoColDoc.page(at: 0)?.bounds(for: .mediaBox))
        let twoColStream = PDFContentStreamExtractor.extract(cgPage: twoColCGPage, pageBounds: twoColBounds, pageIndex: 0)

        let complexURL = try fixtureURL(named: "complex_academic_layout")
        let complexDoc = try XCTUnwrap(PDFDocument(url: complexURL))
        let complexPage0 = try XCTUnwrap(complexDoc.page(at: 0))
        let complexStream0 = PDFContentStreamExtractor.extract(
            cgPage: try XCTUnwrap(complexPage0.pageRef),
            pageBounds: complexPage0.bounds(for: .mediaBox),
            pageIndex: 0
        )
        let complexPage1 = try XCTUnwrap(complexDoc.page(at: 1))
        let complexStream1 = PDFContentStreamExtractor.extract(
            cgPage: try XCTUnwrap(complexPage1.pageRef),
            pageBounds: complexPage1.bounds(for: .mediaBox),
            pageIndex: 1
        )

        // 构造 420 词双栏+脚注+侧边栏高密度压力页
        var denseFrags: [RawTextFragment] = []
        denseFrags.reserveCapacity(450)
        for row in 0..<28 {
            let y = CGFloat(710 - row * 18)
            for w in 0..<7 {
                denseFrags.append(RawTextFragment(
                    pageIndex: 0,
                    text: "left\(row)w\(w)",
                    bounds: PDFPageRect(x: 54 + CGFloat(w) * 32, y: y, width: 28, height: 10),
                    followedByWhitespaceInSource: w < 6,
                    style: TextFragmentStyleMetadata(fontName: "Helvetica", fontSize: 10)
                ))
                denseFrags.append(RawTextFragment(
                    pageIndex: 0,
                    text: "right\(row)w\(w)",
                    bounds: PDFPageRect(x: 316 + CGFloat(w) * 32, y: y, width: 28, height: 10),
                    followedByWhitespaceInSource: w < 6,
                    style: TextFragmentStyleMetadata(fontName: "Helvetica", fontSize: 10)
                ))
            }
        }
        let denseBarriers = [
            LayoutGraphicBarrier(kind: .verticalDivider, bounds: PDFPageRect(x: 294, y: 180, width: 1.0, height: 550)),
            LayoutGraphicBarrier(kind: .horizontalRule, bounds: PDFPageRect(x: 54, y: 170, width: 500, height: 0.8))
        ]

        // 预热
        _ = TextNormalizer.buildPageTextLayer(
            pageIndex: 0, sourceKind: .nativePDF, fragments: twoColStream.fragments,
            pageWidth: twoColBounds.width, graphicBarriers: twoColStream.graphicBarriers, pageHeight: twoColBounds.height
        )

        func measureAvgMs(iterations: Int = 10, _ work: () -> PageTextLayer) -> Double {
            var total = 0.0
            for _ in 0..<iterations {
                let t0 = CFAbsoluteTimeGetCurrent()
                let layer = work()
                let dt = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
                total += dt
                XCTAssertNotNil(layer.layoutTree)
            }
            return total / Double(iterations)
        }

        let twoColAvgMs = measureAvgMs {
            TextNormalizer.buildPageTextLayer(
                pageIndex: 0, sourceKind: .nativePDF, fragments: twoColStream.fragments,
                pageWidth: twoColBounds.width, graphicBarriers: twoColStream.graphicBarriers, pageHeight: twoColBounds.height
            )
        }
        let complexP0AvgMs = measureAvgMs {
            TextNormalizer.buildPageTextLayer(
                pageIndex: 0, sourceKind: .nativePDF, fragments: complexStream0.fragments,
                pageWidth: 612, graphicBarriers: complexStream0.graphicBarriers, pageHeight: 792
            )
        }
        let complexP1AvgMs = measureAvgMs {
            TextNormalizer.buildPageTextLayer(
                pageIndex: 1, sourceKind: .nativePDF, fragments: complexStream1.fragments,
                pageWidth: 612, graphicBarriers: complexStream1.graphicBarriers, pageHeight: 792
            )
        }
        let denseAvgMs = measureAvgMs {
            TextNormalizer.buildPageTextLayer(
                pageIndex: 0, sourceKind: .nativePDF, fragments: denseFrags,
                pageWidth: 612, graphicBarriers: denseBarriers, pageHeight: 792
            )
        }

        XCTAssertLessThanOrEqual(twoColAvgMs, 8.0, "two_column_academic.pdf 排版树构建超时：\(twoColAvgMs)ms > 8ms")
        XCTAssertLessThanOrEqual(complexP0AvgMs, 8.0, "complex_academic_layout p0 排版树构建超时：\(complexP0AvgMs)ms > 8ms")
        XCTAssertLessThanOrEqual(complexP1AvgMs, 8.0, "complex_academic_layout p1 排版树构建超时：\(complexP1AvgMs)ms > 8ms")
        XCTAssertLessThanOrEqual(denseAvgMs, 8.0, "高密度 400+ 片段双栏页排版树构建超时：\(denseAvgMs)ms > 8ms")
    }

    // MARK: - 5. 块级作用域拖拽选区：0% 同 Y 跨栏/脚注/侧边栏/表格误选率

    func testZeroSameYCrossColumnFootnoteSidebarTableMisSelectionRate() async throws {
        let extractor = DocumentTextExtractor()
        let selector = RangeSelectionEngine()

        // (A) two_column_academic.pdf：水平拖入右栏 -> 严禁跨越并吞右栏
        let twoColURL = try fixtureURL(named: "two_column_academic")
        let twoColDoc = try XCTUnwrap(PDFDocument(url: twoColURL))
        let rawTwoColLayer = await extractor.pageTextLayer(for: twoColDoc, documentFingerprint: "m2-2col", pageIndex: 0)
        let twoColLayer = try XCTUnwrap(rawTwoColLayer)

        let leftLine1Run = try XCTUnwrap(twoColLayer.originalRuns.first { $0.text == "Left" })
        let rightLine1Run = try XCTUnwrap(twoColLayer.originalRuns.first { $0.text == "Right" })
        let sameYDragTwoCol = try XCTUnwrap(selector.selectRange(
            from: PDFPagePoint(x: leftLine1Run.bounds.cgRect.midX, y: leftLine1Run.bounds.cgRect.midY),
            to: PDFPagePoint(x: rightLine1Run.bounds.cgRect.midX, y: leftLine1Run.bounds.cgRect.midY),
            granularity: .customRange,
            in: twoColLayer,
            documentFingerprint: "m2-2col"
        ))
        XCTAssertTrue(sameYDragTwoCol.selectedNormalizedText.contains("Left column line one explains"))
        XCTAssertFalse(sameYDragTwoCol.selectedNormalizedText.contains("Right"))
        XCTAssertFalse(sameYDragTwoCol.selectedNormalizedText.contains("Experimental"))

        // 显式开启 crossBlockUnlocked = true 后，允许按 2D 阅读顺序跨栏选中
        let unlockedDrag = try XCTUnwrap(selector.selectRange(
            from: PDFPagePoint(x: leftLine1Run.bounds.cgRect.midX, y: leftLine1Run.bounds.cgRect.midY),
            to: PDFPagePoint(x: rightLine1Run.bounds.cgRect.midX, y: rightLine1Run.bounds.cgRect.midY),
            granularity: .customRange,
            in: twoColLayer,
            documentFingerprint: "m2-2col",
            crossBlockUnlocked: true
        ))
        XCTAssertTrue(unlockedDrag.selectedNormalizedText.contains("multi-column academic papers."))
        XCTAssertTrue(unlockedDrag.selectedNormalizedText.contains("2. Experimental Setup"))

        // (B) complex_academic_layout.pdf Page 0 & Page 1 系统性 0% 误选率回归
        let complexURL = try fixtureURL(named: "complex_academic_layout")
        let complexDoc = try XCTUnwrap(PDFDocument(url: complexURL))
        let rawLayer0 = await extractor.pageTextLayer(for: complexDoc, documentFingerprint: "m2-c0", pageIndex: 0)
        let layer0 = try XCTUnwrap(rawLayer0)
        let rawLayer1 = await extractor.pageTextLayer(for: complexDoc, documentFingerprint: "m2-c1", pageIndex: 1)
        let layer1 = try XCTUnwrap(rawLayer1)

        struct MisSelectionProbe {
            let name: String
            let layer: PageTextLayer
            let startWord: String
            let targetWordAtSameYOrBelow: String
            let forbiddenSubstrings: [String]
            let requiredSubstrings: [String]
            let startMaxY: CGFloat?

            init(
                name: String,
                layer: PageTextLayer,
                startWord: String,
                targetWordAtSameYOrBelow: String,
                forbiddenSubstrings: [String],
                requiredSubstrings: [String],
                startMaxY: CGFloat? = nil
            ) {
                self.name = name
                self.layer = layer
                self.startWord = startWord
                self.targetWordAtSameYOrBelow = targetWordAtSameYOrBelow
                self.forbiddenSubstrings = forbiddenSubstrings
                self.requiredSubstrings = requiredSubstrings
                self.startMaxY = startMaxY
            }
        }

        let probes: [MisSelectionProbe] = [
            // 1. 左栏水平拖向右栏同 Y
            MisSelectionProbe(
                name: "LeftCol -> RightCol same-Y",
                layer: layer0,
                startWord: "Column",
                targetWordAtSameYOrBelow: "Empirical",
                forbiddenSubstrings: ["Empirical", "benchmarks", "Note:", "Sidebars"],
                requiredSubstrings: ["Column", "accidental"]
            ),
            // 2. 右栏水平拖向左侧栏同 Y
            MisSelectionProbe(
                name: "RightCol -> LeftCol same-Y",
                layer: layer0,
                startWord: "verify",
                targetWordAtSameYOrBelow: "dividers",
                forbiddenSubstrings: ["Column", "dividers", "accidental", "Moreover"],
                requiredSubstrings: ["Empirical", "verify"]
            ),
            // 3. 右栏水平拖向右侧 Marginalia 侧边栏同 Y
            MisSelectionProbe(
                name: "RightCol -> Marginalia same-Y",
                layer: layer0,
                startWord: "reading",
                targetWordAtSameYOrBelow: "leak",
                forbiddenSubstrings: ["Note:", "Sidebars", "leak", "during"],
                requiredSubstrings: ["reading", "invariant"]
            ),
            // 4. Marginalia 侧边栏水平向左拖向正文
            MisSelectionProbe(
                name: "Marginalia -> RightCol same-Y",
                layer: layer0,
                startWord: "Sidebars",
                targetWordAtSameYOrBelow: "Empirical",
                forbiddenSubstrings: ["Empirical", "Experimental", "Column", "dividers"],
                requiredSubstrings: ["Note:", "Sidebars"]
            ),
            // 5. 表格左列单元格水平拖向右列单元格 (Metric -> Target, TreeBuild -> 4.2ms)
            MisSelectionProbe(
                name: "Table Cell (0,0) -> Cell (0,1) same-Y",
                layer: layer0,
                startWord: "TreeBuild",
                targetWordAtSameYOrBelow: "4.2ms",
                forbiddenSubstrings: ["4.2ms", "Target", "0.0%", "Sidebars"],
                requiredSubstrings: ["TreeBuild"]
            ),
            // 6. 左栏正文向下拖过脚注横线 (crossBlockUnlocked == false) 不得吸入脚注
            MisSelectionProbe(
                name: "LeftCol Body -> Footnote across rule",
                layer: layer0,
                startWord: "Moreover",
                targetWordAtSameYOrBelow: "Footnote",
                forbiddenSubstrings: ["Footnote", "commentary", "clamp cleanly.", "Page 1"],
                requiredSubstrings: ["Moreover,", "Furthermore"]
            ),
            // 7. Page 1 纯 Whitespace River 左栏水平拖向右栏同 Y
            MisSelectionProbe(
                name: "River LeftCol -> RightCol same-Y",
                layer: layer1,
                startWord: "Left",
                targetWordAtSameYOrBelow: "holds",
                forbiddenSubstrings: ["Right", "holds", "independent", "corridor"],
                requiredSubstrings: ["Left", "tests"]
            ),
            // 8. Page 1 局部左栏脚注向右拖入同 Y 右栏正文
            MisSelectionProbe(
                name: "Local Footnote -> Same-Y Right Prose",
                layer: layer1,
                startWord: "Local",
                targetWordAtSameYOrBelow: "slicing",
                forbiddenSubstrings: ["Right", "continues", "undisturbed", "slicing", "coordinate"],
                requiredSubstrings: ["Local", "footnote"],
                startMaxY: 260.0
            ),
            // 9. Page 1 闭合路径表格左列单元格拖向右列单元格
            MisSelectionProbe(
                name: "Closed Path Table Cell -> Right Cell same-Y",
                layer: layer1,
                startWord: "Passed",
                targetWordAtSameYOrBelow: "row",
                forbiddenSubstrings: ["Left cell", "row one"],
                requiredSubstrings: ["Passed"]
            )
        ]

        var misSelections = 0
        for probe in probes {
            let startRun = try XCTUnwrap(probe.layer.originalRuns.first { run in
                guard run.text == probe.startWord else { return false }
                if let maxY = probe.startMaxY, run.bounds.cgRect.midY > maxY { return false }
                return true
            }, "Missing \(probe.startWord)")
            let endRun = try XCTUnwrap(probe.layer.originalRuns.first { $0.text == probe.targetWordAtSameYOrBelow }, "Missing \(probe.targetWordAtSameYOrBelow)")
            let startPt = PDFPagePoint(x: startRun.bounds.cgRect.midX, y: startRun.bounds.cgRect.midY)
            let endPt = PDFPagePoint(x: endRun.bounds.cgRect.midX, y: endRun.bounds.cgRect.midY)

            let sel = try XCTUnwrap(selector.selectRange(
                from: startPt,
                to: endPt,
                granularity: .customRange,
                in: probe.layer,
                documentFingerprint: "probe-\(probe.name)"
            ))
            for req in probe.requiredSubstrings {
                XCTAssertTrue(sel.selectedNormalizedText.contains(req), "[\(probe.name)] 缺少预期文本 '\(req)'，实际=[\(sel.selectedNormalizedText)]")
            }
            for forbidden in probe.forbiddenSubstrings {
                if sel.selectedNormalizedText.contains(forbidden) {
                    misSelections += 1
                    XCTFail("[\(probe.name)] 发生跨区误选 '\(forbidden)'：[\(sel.selectedNormalizedText)]")
                }
            }
        }
        let misSelectionRate = Double(misSelections) / Double(probes.count)
        XCTAssertEqual(misSelectionRate, 0.0, accuracy: 0.0001, "同 Y 跨栏/脚注/侧边栏/表格误选率必须严格为 0%")

        // 额外验证：同栏内垂直向下拖过 Paragraph 1 底边进入 Paragraph 2（遵守阅读流）
        let p1Start = try XCTUnwrap(layer0.originalRuns.first { $0.text == "Column" })
        let p2Target = try XCTUnwrap(layer0.originalRuns.first { $0.text == "mathematical" })
        let verticalFlowSel = try XCTUnwrap(selector.selectRange(
            from: PDFPagePoint(x: p1Start.bounds.cgRect.midX, y: p1Start.bounds.cgRect.midY),
            to: PDFPagePoint(x: p2Target.bounds.cgRect.midX, y: p2Target.bounds.cgRect.midY),
            granularity: .customRange,
            in: layer0,
            documentFingerprint: "m2-c0-flow"
        ))
        XCTAssertTrue(verticalFlowSel.selectedNormalizedText.contains("Column dividers"))
        XCTAssertTrue(verticalFlowSel.selectedNormalizedText.contains("Moreover, mathematical"))
        XCTAssertFalse(verticalFlowSel.selectedNormalizedText.contains("Empirical"))
    }

    // MARK: - 6. 单栏版权页防伪分栏竖切 + 多词长 Run 精确边界选区回归

    func testSingleColumnCopyrightPageNeverSplitsAndMultiWordRunBoundarySelection() throws {
        // (A) 模拟单栏版权页：10 行完整英文单栏文本，词间空格偶发对齐在 x ≈ 235，且偶发 1 行含双项 ISBN
        let linesContent: [[(String, CGFloat, CGFloat)]] = [
            [("Copyright", 72, 56), ("2016", 132, 28), ("Rice", 164, 24), ("University", 192, 40), ("Creative", 242, 44), ("Commons", 290, 52), ("License", 346, 44)],
            [("Textbook", 72, 52), ("content", 128, 44), ("produced", 176, 54), ("by", 232, 14), ("OpenStax", 252, 52), ("is", 308, 12), ("licensed", 324, 48)],
            [("under", 72, 34), ("a", 110, 8), ("Creative", 122, 46), ("Commons", 172, 54), ("Attribution", 232, 62), ("4.0", 298, 18), ("International", 320, 68)],
            [("You", 72, 22), ("may", 98, 24), ("redistribute", 126, 62), ("this", 192, 22), ("material", 220, 44), ("in", 268, 12), ("whole", 284, 34), ("or", 322, 14), ("part", 340, 24)],
            [("ISBN-10:", 72, 48), ("1-938168-02-X", 124, 82), ("ISBN-13:", 264, 48), ("978-1-938168-02-4", 316, 102)],
            [("All", 72, 18), ("trademarks", 94, 58), ("including", 156, 50), ("OpenStax", 210, 52), ("logo", 266, 26), ("and", 296, 22), ("covers", 322, 38)],
            [("are", 72, 18), ("the", 94, 18), ("exclusive", 116, 48), ("property", 168, 46), ("of", 218, 12), ("Rice", 238, 24), ("University", 266, 56)],
            [("Printed", 72, 40), ("in", 116, 12), ("the", 132, 18), ("United", 154, 38), ("States", 196, 36), ("of", 236, 12), ("America", 252, 46)],
            [("Revision", 72, 46), ("History", 122, 42), ("published", 168, 52), ("online", 224, 36), ("at", 264, 12), ("openstax.org", 280, 72)],
            [("For", 72, 20), ("questions", 96, 52), ("regarding", 152, 52), ("this", 208, 22), ("license", 236, 40), ("contact", 280, 42), ("support", 326, 44)]
        ]
        var copyrightFrags: [RawTextFragment] = []
        let bodyStyle = TextFragmentStyleMetadata(fontName: "Times-Roman", fontSize: 10.5)
        for (rowIdx, tokens) in linesContent.enumerated() {
            let y = 660.0 - CGFloat(rowIdx) * 16.0
            for (tIdx, tok) in tokens.enumerated() {
                copyrightFrags.append(RawTextFragment(
                    pageIndex: 0,
                    text: tok.0,
                    bounds: PDFPageRect(x: tok.1, y: y, width: tok.2, height: 11.0),
                    followedByWhitespaceInSource: tIdx < tokens.count - 1,
                    style: bodyStyle
                ))
            }
        }
        let copyrightLayer = TextNormalizer.buildPageTextLayer(
            pageIndex: 0,
            sourceKind: .nativePDF,
            fragments: copyrightFrags,
            pageWidth: 612,
            graphicBarriers: [],
            pageHeight: 792
        )
        let copyrightTree = try XCTUnwrap(copyrightLayer.layoutTree)
        let maxBodyCols = copyrightTree.regions.filter { $0.kind == .body }.map(\.columns.count).max() ?? 0
        XCTAssertEqual(maxBodyCols, 1, "单栏版权页偶发词间空白对齐绝不可误切为多栏")

        let selector = RangeSelectionEngine()
        // 从第 1 行左端横跨到第 2 行右端拖选：必须连贯选中两整行，绝不竖着截断
        let dragAcrossLines = try XCTUnwrap(selector.selectRange(
            from: PDFPagePoint(x: 80, y: 665),
            to: PDFPagePoint(x: 350, y: 649),
            granularity: .customRange,
            in: copyrightLayer,
            documentFingerprint: "m2-copyright"
        ))
        XCTAssertTrue(dragAcrossLines.selectedNormalizedText.contains("Copyright 2016 Rice University Creative Commons License"))
        XCTAssertTrue(dragAcrossLines.selectedNormalizedText.contains("Textbook content produced by OpenStax is licensed"))

        // (B) 单条多词长 Run & 连续中文 Run 的字符/词边界精确截断
        let multiWordFrags = [
            RawTextFragment(
                pageIndex: 0,
                text: "Copyright 2016 Rice University All rights reserved",
                bounds: PDFPageRect(x: 72, y: 500, width: 300, height: 12),
                followedByWhitespaceInSource: false,
                style: bodyStyle
            ),
            RawTextFragment(
                pageIndex: 0,
                text: "本书版权所有翻印必究",
                bounds: PDFPageRect(x: 72, y: 476, width: 120, height: 12),
                followedByWhitespaceInSource: false,
                style: bodyStyle
            )
        ]
        let multiLayer = TextNormalizer.buildPageTextLayer(
            pageIndex: 0,
            sourceKind: .nativePDF,
            fragments: multiWordFrags,
            pageWidth: 612,
            graphicBarriers: [],
            pageHeight: 792
        )
        // 50 字符宽 300pt => 每字符 6pt；"Rice" 在字符 15..18 (x ≈ 162..186)，"University" 在字符 20..29 (x ≈ 192..252)
        let partialLatin = try XCTUnwrap(selector.selectRange(
            from: PDFPagePoint(x: 174, y: 506),
            to: PDFPagePoint(x: 222, y: 506),
            granularity: .customRange,
            in: multiLayer,
            documentFingerprint: "m2-multiword"
        ))
        XCTAssertEqual(partialLatin.selectedNormalizedText, "Rice University", "多词长 run 局部拖选应按词边界精确截断")

        // 10 个汉字宽 120pt => 每字 12pt；"版"(idx 2, x=96..108) 到 "有"(idx 5, x=132..144)
        let partialCJK = try XCTUnwrap(selector.selectRange(
            from: PDFPagePoint(x: 102, y: 482),
            to: PDFPagePoint(x: 138, y: 482),
            granularity: .customRange,
            in: multiLayer,
            documentFingerprint: "m2-multiword"
        ))
        XCTAssertEqual(partialCJK.selectedNormalizedText, "版权所有", "无空格中文长 run 局部拖选应按单字边界精确截断")
    }
}
