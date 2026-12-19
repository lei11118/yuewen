import CryptoKit
import Foundation
import PDFKit
import UIKit
import XCTest
@testable import YuewenPrototype

private actor LRUSpyOCRService: OCRRecognizing {
    private(set) var callsByPage: [Int: Int] = [:]
    private(set) var cancelledPages: Set<Int> = []
    private let delayNanoseconds: UInt64

    init(delayNanoseconds: UInt64 = 0) {
        self.delayNanoseconds = delayNanoseconds
    }

    func recognizeImage(
        _ cgImage: CGImage,
        pageBounds: CGRect,
        pageIndex: Int,
        languages: [String]
    ) async throws -> [RawTextFragment] {
        callsByPage[pageIndex, default: 0] += 1
        if delayNanoseconds > 0 {
            do {
                try await Task.sleep(nanoseconds: delayNanoseconds)
            } catch {
                cancelledPages.insert(pageIndex)
                throw error
            }
        }
        if Task.isCancelled {
            cancelledPages.insert(pageIndex)
            throw CancellationError()
        }
        return [
            RawTextFragment(
                pageIndex: pageIndex,
                text: "Page\(pageIndex)",
                bounds: PDFPageRect(x: 40, y: 600, width: 120, height: 18)
            )
        ]
    }

    func totalCalls() -> Int {
        callsByPage.values.reduce(0, +)
    }

    func calls(for page: Int) -> Int {
        callsByPage[page, default: 0]
    }

    func wasCancelled(_ page: Int) -> Bool {
        cancelledPages.contains(page)
    }
}

@MainActor
final class R3AsyncResponsivenessTests: XCTestCase {

    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("yuewen_r3_test_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func makeMultiPageBlankPDFURL(pageCount: Int, in dir: URL) throws -> URL {
        let pdfURL = dir.appendingPathComponent("multipage_\(pageCount).pdf")
        let pageRect = CGRect(x: 0, y: 0, width: 200, height: 260)
        let renderer = UIGraphicsPDFRenderer(bounds: pageRect)
        let data = renderer.pdfData { ctx in
            for _ in 0..<pageCount {
                ctx.beginPage()
                UIColor.white.setFill()
                ctx.fill(pageRect)
                UIColor.darkGray.setFill()
                ctx.fill(CGRect(x: 20, y: 40, width: 100, height: 12))
            }
        }
        try data.write(to: pdfURL)
        return pdfURL
    }

    // MARK: - 1. 1MB 分块流式全字节 SHA256（拒绝抽样、拒绝 OOM）

    func testChunkedStreamingSHA256MatchesFullFileDigestAcrossMultipleChunks() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        // 构造 2.35 MB 数据（跨越 3 个 1MB 读取分块），并在末尾修改 1 字节验证绝非抽样
        let totalSize = 2_464_000
        var bytes = [UInt8](repeating: 0x3A, count: totalSize)
        for i in stride(from: 0, to: totalSize, by: 4093) {
            bytes[i] = UInt8(i & 0xFF)
        }
        let data1 = Data(bytes)
        let file1 = dir.appendingPathComponent("large_sample_1.bin")
        try data1.write(to: file1)

        var bytes2 = bytes
        bytes2[totalSize - 17] ^= 0xFF // 仅修改尾部 1 字节（>2MB 处）
        let data2 = Data(bytes2)
        let file2 = dir.appendingPathComponent("large_sample_2.bin")
        try data2.write(to: file2)

        let expectedHex1 = SHA256.hash(data: data1).map { String(format: "%02x", $0) }.joined()
        let syncHex1 = try LocalPDFImporter.computeSHA256Hex(for: file1)
        let asyncHex1 = try await LocalPDFImporter.computeSHA256HexAsync(for: file1)
        let asyncHex2 = try await LocalPDFImporter.computeSHA256HexAsync(for: file2)

        XCTAssertEqual(syncHex1, expectedHex1)
        XCTAssertEqual(asyncHex1, expectedHex1)
        XCTAssertNotEqual(asyncHex1, asyncHex2, "全文件流式 SHA256 不得抽样，尾部 1 字节变化必须改变指纹")
    }

    // MARK: - 2. PageExtractionPipeline 48 页 LRU 缓存与离屏取消

    func testPageExtractionPipelineLRUCap48AndViewportCancellation() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let pdfURL = try makeMultiPageBlankPDFURL(pageCount: 52, in: dir)
        let spy = LRUSpyOCRService()
        let pipeline = PageExtractionPipeline()
        let source = PDFExtractionSource.url(pdfURL)
        let fp = "r3-lru-52"

        // 依次提取 0..51 共 52 页，超出 48 页上限后最久未用的 0..3 页应被淘汰
        for pageIdx in 0..<52 {
            let out = await pipeline.extractPage(
                source: source,
                documentFingerprint: fp,
                logicalPageIndex: pageIdx,
                ocrService: spy
            )
            XCTAssertNotNil(out.layer)
        }
        let callsAfter52 = await spy.totalCalls()
        XCTAssertEqual(callsAfter52, 52)

        // 第 51 页应在 LRU 缓存内，重复提取不调用 OCR
        _ = await pipeline.extractPage(source: source, documentFingerprint: fp, logicalPageIndex: 51, ocrService: spy)
        let callsAfterHit51 = await spy.totalCalls()
        XCTAssertEqual(callsAfterHit51, 52, "最近访问的第 51 页必须命中 48 页 LRU 缓存")

        // 第 0 页已被 LRU 淘汰，重新提取应再次触发 OCR
        _ = await pipeline.extractPage(source: source, documentFingerprint: fp, logicalPageIndex: 0, ocrService: spy)
        let callsAfterMiss0 = await spy.totalCalls()
        XCTAssertEqual(callsAfterMiss0, 53, "超出 48 页容量后最早页 0 必须被 LRU 淘汰")

        // 测试离开视口超过 2 页的预取任务被立即取消
        let slowSpy = LRUSpyOCRService(delayNanoseconds: 300_000_000)
        let cancelPipeline = PageExtractionPipeline()
        await cancelPipeline.prefetchPages(
            around: 1,
            totalPageCount: 20,
            source: source,
            documentFingerprint: "r3-cancel-doc",
            ocrService: slowSpy
        )
        try await Task.sleep(nanoseconds: 30_000_000)
        await cancelPipeline.cancelPendingOutsideViewport(centerPage: 10, radius: 2, documentFingerprint: "r3-cancel-doc")
        try await Task.sleep(nanoseconds: 80_000_000)

        let p0Cancelled = await slowSpy.wasCancelled(0)
        let p2Cancelled = await slowSpy.wasCancelled(2)
        XCTAssertTrue(p0Cancelled || p2Cancelled, "离开视口 > 2 页的在途预取任务必须被 cancel()")
    }

    // MARK: - 3. EPUB 异步加载、排版防抖取消与同步接口兼容

    func testEPUBAsyncOpenTypographyDebounceCancellationAndSyncCompatibility() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let epubData = EPUBDocumentService.buildSampleEPUBData(
            title: "Async Responsive Book",
            author: "Tester",
            chapters: [
                (title: "Chapter 1", bodyHTML: "<p>First chapter paragraph for typography reflow verification.</p>"),
                (title: "Chapter 2", bodyHTML: "<p>Second chapter paragraph for smooth page restoration.</p>")
            ]
        )
        let epubURL = dir.appendingPathComponent("async_book.epub")
        try epubData.write(to: epubURL)

        let db = UserDatabaseStore(databaseURL: dir.appendingPathComponent("db.sqlite"))
        let treeStore = TechTreeStore(storageURL: dir.appendingPathComponent("tree.json"))
        let assetsDir = dir.appendingPathComponent("assets", isDirectory: true)
        let model = PrototypeWorkspaceModel(
            databaseStore: db,
            assetsDirectory: assetsDir,
            shouldLoadDefaults: false,
            techTreeStore: treeStore
        )

        await model.openLocalEPUBAsync(at: epubURL, title: "Async Responsive Book")
        XCTAssertFalse(model.isLoadingDocument)
        XCTAssertEqual(model.currentMediaFormat, .epub)
        XCTAssertNotNil(model.currentPDFURL)
        XCTAssertEqual(model.currentEPUBBook?.chapters.count, 2)

        // 连续快速点击 3 次字号调整，前两次应被 180ms 防抖取消，最终仅生效 21.5pt
        model.updateEPUBTypographyAsync(fontSize: 16.0, useSerif: true)
        try await Task.sleep(nanoseconds: 40_000_000)
        model.updateEPUBTypographyAsync(fontSize: 19.0, useSerif: false)
        try await Task.sleep(nanoseconds: 40_000_000)
        model.updateEPUBTypographyAsync(fontSize: 21.5, useSerif: false)

        // 等待防抖 + 异步重排完成
        let deadline = Date().addingTimeInterval(4.0)
        while Date() < deadline {
            if !model.isLoadingDocument && model.epubFontSize == 21.5 && model.epubUseSerifFont == false {
                try await Task.sleep(nanoseconds: 240_000_000)
                if !model.isLoadingDocument {
                    break
                }
            }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTAssertEqual(model.epubFontSize, 21.5, accuracy: 0.01)
        XCTAssertFalse(model.epubUseSerifFont)
        XCTAssertNotNil(model.currentPDFURL)

        // 保持旧同步 API 向后兼容
        model.openLocalEPUB(at: epubURL, title: "Sync Compat Book", restoreChapter: 0)
        XCTAssertEqual(model.currentDocumentTitle, "Async Responsive Book")
        model.updateEPUBTypography(fontSize: 17.5, useSerif: true)
        XCTAssertEqual(model.epubFontSize, 17.5, accuracy: 0.01)
        XCTAssertTrue(model.epubUseSerifFont)
    }

    // MARK: - 4. TechTreeLayoutEngine 缓存与 DictionaryDatabaseService 并发 prewarmAsync 幂等

    func testTechTreeLayoutCachingAndConcurrentDictionaryPrewarmIdempotence() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        // 并发多次 prewarmAsync() 必须安全幂等，无崩溃或重复解压损坏
        let dict = DictionaryDatabaseService(workingDirectory: dir.appendingPathComponent("dict", isDirectory: true))
        await withTaskGroup(of: Int.self) { group in
            for _ in 0..<8 {
                group.addTask {
                    await dict.prewarmAsync()
                    return dict.totalEntryCount
                }
            }
            var counts: [Int] = []
            for await c in group {
                counts.append(c)
            }
            XCTAssertEqual(counts.count, 8)
            XCTAssertTrue(counts.allSatisfy { $0 == counts[0] && $0 > 200_000 })
        }

        // 后台布局引擎缓存一致性与零节点重叠验证
        let engine = TechTreeLayoutEngine()
        let graph = BuiltInAllIndustryTechTree.graph
        let s1 = await engine.layout(for: graph, direction: .leftToRight)
        let s2 = await engine.layout(for: graph, direction: .leftToRight)
        XCTAssertEqual(s1, s2, "同 revision + direction 应命中确定性缓存返回完全一致布局快照")
        XCTAssertEqual(s1.nodeLayouts.count, graph.nodes.count)

        // 校验任意两节点矩形无重叠
        let frames = s1.nodeLayouts.map(\.frame)
        for i in 0..<frames.count {
            for j in (i + 1)..<frames.count {
                XCTAssertFalse(frames[i].intersects(frames[j]), "Sugiyama 布局节点不应重叠：\(i) vs \(j)")
            }
        }

        let vertical = await engine.layout(for: graph, direction: .topToBottom)
        XCTAssertNotEqual(vertical.direction, s1.direction)
        XCTAssertEqual(vertical.nodeLayouts.count, graph.nodes.count)
    }
}
