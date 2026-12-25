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

        await model.shutdownForTeardown()
    }

    // MARK: - 3b. R3 回归补充：openLibraryAsset / switchTab 主链路异步加载与 navigateToSourceCitation 跨文档跳页

    private func makeTextPDFURL(named fileName: String, pageCount: Int, in dir: URL) throws -> URL {
        let pdfURL = dir.appendingPathComponent(fileName)
        let pageRect = CGRect(x: 0, y: 0, width: 420, height: 560)
        let renderer = UIGraphicsPDFRenderer(bounds: pageRect)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 14),
            .foregroundColor: UIColor.black
        ]
        let data = renderer.pdfData { ctx in
            for i in 0..<pageCount {
                ctx.beginPage()
                "Synthetic PDF \(fileName) Page \(i) readable academic text for layer extraction.".draw(
                    in: CGRect(x: 32, y: 60, width: 356, height: 120),
                    withAttributes: attrs
                )
            }
        }
        try data.write(to: pdfURL)
        return pdfURL
    }

    private func waitUntil(timeout: TimeInterval = 8.0, condition: () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() {
                return true
            }
            try? await Task.sleep(nanoseconds: 30_000_000)
        }
        return condition()
    }

    func testOpenLibraryAssetAndSwitchTabAsyncPDFAndEPUBDoNotSelfCancel() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let assetsDir = dir.appendingPathComponent("assets", isDirectory: true)
        let srcPDF = try makeTextPDFURL(named: "r3_asset_multi.pdf", pageCount: 3, in: dir)
        let epubData = EPUBDocumentService.buildSampleEPUBData(
            title: "R3 Tab Switch EPUB",
            author: "Tester",
            chapters: [
                (title: "Ch1", bodyHTML: "<p>First chapter body for async tab switching verification.</p>"),
                (title: "Ch2", bodyHTML: "<p>Second chapter body for async tab switching verification.</p>")
            ]
        )
        let srcEPUB = dir.appendingPathComponent("r3_asset_book.epub")
        try epubData.write(to: srcEPUB)

        let importedPDF = try LocalPDFImporter.importDocument(from: srcPDF, destinationDirectory: assetsDir)
        let importedEPUB = try LocalPDFImporter.importDocument(from: srcEPUB, destinationDirectory: assetsDir)
        let pdfAsset = LocalPDFImporter.makeLibraryAsset(from: importedPDF, folderName: "R3")
        let epubAsset = LocalPDFImporter.makeLibraryAsset(from: importedEPUB, folderName: "R3")

        let db = UserDatabaseStore(databaseURL: dir.appendingPathComponent("r3_tabs.sqlite"))
        await db.upsertAsset(pdfAsset)
        await db.upsertAsset(epubAsset)

        let model = PrototypeWorkspaceModel(
            databaseStore: db,
            assetsDirectory: assetsDir,
            shouldLoadDefaults: false,
            techTreeStore: TechTreeStore(storageURL: dir.appendingPathComponent("tree.json"))
        )
        model.libraryAssets = [pdfAsset, epubAsset]

        // 1) openLibraryAsset 打开 PDF（覆写恢复第 1 页），验证 documentLoadTask 绝不自取消
        model.openLibraryAsset(pdfAsset, activateReader: true, overrideRestorePage: 1)
        let pdfLoaded = await waitUntil(timeout: 8.0) {
            model.currentDocumentFingerprint == pdfAsset.assetID
                && !model.isLoadingDocument
                && model.currentPageLayer != nil
        }
        XCTAssertTrue(pdfLoaded, "openLibraryAsset 异步打开 PDF 必须顺利完成，不得因 documentLoadTask 自取消中断")
        XCTAssertEqual(model.currentMediaFormat, .pdf)
        XCTAssertEqual(model.activePageIndex, 1)
        XCTAssertEqual(model.currentPageLayer?.pageIndex, 1)
        XCTAssertTrue(model.isReaderActive)
        XCTAssertNil(model.importErrorMessage)

        // 2) openLibraryAsset 打开 EPUB
        model.openLibraryAsset(epubAsset, activateReader: true)
        let epubLoaded = await waitUntil(timeout: 10.0) {
            model.currentDocumentFingerprint == epubAsset.assetID
                && !model.isLoadingDocument
                && model.currentEPUBBook != nil
        }
        XCTAssertTrue(epubLoaded, "openLibraryAsset 异步打开 EPUB 必须顺利完成")
        XCTAssertEqual(model.currentMediaFormat, .epub)
        XCTAssertNotNil(model.currentPDFURL)
        XCTAssertEqual(model.currentEPUBBook?.chapters.count, 2)
        XCTAssertNil(model.importErrorMessage)

        let pdfTab = try XCTUnwrap(model.openTabs.first { $0.fingerprint == pdfAsset.assetID })
        let epubTab = try XCTUnwrap(model.openTabs.first { $0.fingerprint == epubAsset.assetID })

        // 3) switchTab 切回 PDF 与切回 EPUB 均异步完成且不自取消
        model.switchTab(to: pdfTab.id)
        let switchedBackToPDF = await waitUntil(timeout: 8.0) {
            model.currentDocumentFingerprint == pdfAsset.assetID
                && !model.isLoadingDocument
                && model.currentPageLayer != nil
        }
        XCTAssertTrue(switchedBackToPDF, "switchTab 切回 PDF 必须正常加载完成")
        XCTAssertEqual(model.activeTabID, pdfTab.id)
        XCTAssertEqual(model.currentMediaFormat, .pdf)
        XCTAssertEqual(model.activePageIndex, 1)

        model.switchTab(to: epubTab.id)
        let switchedBackToEPUB = await waitUntil(timeout: 10.0) {
            model.currentDocumentFingerprint == epubAsset.assetID
                && !model.isLoadingDocument
                && model.currentEPUBBook != nil
        }
        XCTAssertTrue(switchedBackToEPUB, "switchTab 切回 EPUB 必须正常加载完成")
        XCTAssertEqual(model.activeTabID, epubTab.id)
        XCTAssertEqual(model.currentMediaFormat, .epub)

        await model.shutdownForTeardown()
    }

    func testNavigateToSourceCitationCrossDocumentExactPageJump() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let assetsDir = dir.appendingPathComponent("assets", isDirectory: true)
        let pdfAURL = try makeTextPDFURL(named: "cite_a.pdf", pageCount: 4, in: dir)
        let pdfBURL = try makeTextPDFURL(named: "cite_b.pdf", pageCount: 5, in: dir)
        let epubData = EPUBDocumentService.buildSampleEPUBData(
            title: "Citation Target EPUB",
            author: "Tester",
            chapters: [
                (title: "Part 1", bodyHTML: "<p>First chapter paragraph for citation jump.</p>"),
                (title: "Part 2", bodyHTML: "<p>Second chapter paragraph for citation jump.</p>")
            ]
        )
        let epubCURL = dir.appendingPathComponent("cite_c.epub")
        try epubData.write(to: epubCURL)

        let recA = try LocalPDFImporter.importDocument(from: pdfAURL, destinationDirectory: assetsDir)
        let recB = try LocalPDFImporter.importDocument(from: pdfBURL, destinationDirectory: assetsDir)
        let recC = try LocalPDFImporter.importDocument(from: epubCURL, destinationDirectory: assetsDir)
        let assetA = LocalPDFImporter.makeLibraryAsset(from: recA, folderName: "Cite")
        let assetB = LocalPDFImporter.makeLibraryAsset(from: recB, folderName: "Cite")
        let assetC = LocalPDFImporter.makeLibraryAsset(from: recC, folderName: "Cite")

        let db = UserDatabaseStore(databaseURL: dir.appendingPathComponent("r3_cite.sqlite"))
        await db.upsertAsset(assetA)
        await db.upsertAsset(assetB)
        await db.upsertAsset(assetC)

        let model = PrototypeWorkspaceModel(
            databaseStore: db,
            assetsDirectory: assetsDir,
            shouldLoadDefaults: false,
            techTreeStore: TechTreeStore(storageURL: dir.appendingPathComponent("tree.json"))
        )
        model.libraryAssets = [assetA, assetB, assetC]

        // 先打开文档 A 第 0 页
        model.openLibraryAsset(assetA, activateReader: true, overrideRestorePage: 0)
        let loadedA = await waitUntil(timeout: 8.0) {
            model.currentDocumentFingerprint == assetA.assetID && !model.isLoadingDocument
        }
        XCTAssertTrue(loadedA)

        // 同文档跳页至第 2 页
        model.navigateToSourceCitation(documentFingerprint: assetA.assetID, pageIndex: 2)
        XCTAssertEqual(model.requestedPageIndex, 2)
        XCTAssertTrue(model.isReaderActive)

        // 跨文档精确跳页至文档 B 第 3 页
        model.navigateToSourceCitation(documentFingerprint: assetB.assetID, pageIndex: 3)
        let jumpedB = await waitUntil(timeout: 8.0) {
            model.currentDocumentFingerprint == assetB.assetID
                && !model.isLoadingDocument
                && model.currentPageLayer != nil
        }
        XCTAssertTrue(jumpedB, "navigateToSourceCitation 跨文档跳页至 PDF B 必须加载完成")
        XCTAssertEqual(model.activePageIndex, 3)
        XCTAssertEqual(model.restorePageIndex, 3)
        XCTAssertEqual(model.currentPageLayer?.pageIndex, 3)

        // 跨文档精确跳页至 EPUB C 第 1 页
        model.navigateToSourceCitation(documentFingerprint: assetC.assetID, pageIndex: 1)
        let jumpedC = await waitUntil(timeout: 10.0) {
            model.currentDocumentFingerprint == assetC.assetID
                && !model.isLoadingDocument
                && model.currentEPUBBook != nil
        }
        XCTAssertTrue(jumpedC, "navigateToSourceCitation 跨文档跳页至 EPUB C 必须加载完成")
        XCTAssertEqual(model.currentMediaFormat, .epub)
        XCTAssertEqual(model.activePageIndex, 1)
        XCTAssertEqual(model.restorePageIndex, 1)

        await model.shutdownForTeardown()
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
        var overlapPair: (Int, Int)?
        outer: for i in 0..<frames.count {
            let fi = frames[i]
            for j in (i + 1)..<frames.count {
                if fi.intersects(frames[j]) {
                    overlapPair = (i, j)
                    break outer
                }
            }
        }
        XCTAssertNil(overlapPair, "Sugiyama 布局节点不应重叠：\(String(describing: overlapPair))")

        let vertical = await engine.layout(for: graph, direction: .topToBottom)
        XCTAssertNotEqual(vertical.direction, s1.direction)
        XCTAssertEqual(vertical.nodeLayouts.count, graph.nodes.count)
    }
}
