import Foundation
import Metal
import StrokeShaderTypes
import UIKit
import XCTest
@testable import YuewenPrototype

@MainActor
final class M3PhysicalWritingTests: XCTestCase {

    private func loadPencilFixture() throws -> StrokeRecordingFixture {
        let url = Bundle.main.url(forResource: "sample_pencil_recording", withExtension: "json", subdirectory: "Fixtures")
            ?? Bundle.main.url(forResource: "sample_pencil_recording", withExtension: "json")
        let resolved = try XCTUnwrap(url, "Missing Fixtures/sample_pencil_recording.json")
        let data = try Data(contentsOf: resolved)
        return try JSONDecoder().decode(StrokeRecordingFixture.self, from: data)
    }

    private func makeFastFlickSamples(brush: StrokeBrushKind = .brushPen) -> [RawTouchSample] {
        // 先稳定起笔，再在最后几步急转甩出（页面速度 > 900 pt/s 且角加速度 > 80 rad/s²）
        let samples: [RawTouchSample] = [
            RawTouchSample(point: PDFPagePoint(x: 100, y: 200), timestamp: 0.000, force: 0.72, altitudeAngle: 1.0, azimuthAngle: 0.2, rollAngle: 0.1),
            RawTouchSample(point: PDFPagePoint(x: 112, y: 202), timestamp: 0.016, force: 0.78, altitudeAngle: 1.0, azimuthAngle: 0.2, rollAngle: 0.1),
            RawTouchSample(point: PDFPagePoint(x: 126, y: 205), timestamp: 0.032, force: 0.80, altitudeAngle: 0.95, azimuthAngle: 0.25, rollAngle: 0.15),
            RawTouchSample(point: PDFPagePoint(x: 145, y: 214), timestamp: 0.044, force: 0.65, altitudeAngle: 0.90, azimuthAngle: 0.4, rollAngle: 0.2),
            RawTouchSample(point: PDFPagePoint(x: 162, y: 235), timestamp: 0.054, force: 0.50, altitudeAngle: 0.85, azimuthAngle: 0.7, rollAngle: 0.35),
            RawTouchSample(point: PDFPagePoint(x: 168, y: 268), timestamp: 0.062, force: 0.35, altitudeAngle: 0.80, azimuthAngle: 1.1, rollAngle: 0.5),
            RawTouchSample(point: PDFPagePoint(x: 158, y: 306), timestamp: 0.070, force: 0.22, altitudeAngle: 0.75, azimuthAngle: 1.4, rollAngle: 0.6)
        ]
        _ = brush
        return samples
    }

    private func makeSlowSteadySamples() -> [RawTouchSample] {
        (0..<12).map { idx in
            RawTouchSample(
                point: PDFPagePoint(x: 100 + CGFloat(idx) * 3.0, y: 300),
                timestamp: Double(idx) * 0.040,
                force: 0.65
            )
        }
    }

    private func makeSynthetic2000Strokes(pageIndex: Int = 0) -> [StrokeRecord] {
        let brushes: [StrokeBrushKind] = [.neutralPen, .fountainPen, .brushPen, .graphitePencil, .highlighter]
        let colors = ["#1B232E", "#1D3557", "#2A4D3E", "#7C2D12", "#FACC15"]
        var strokes: [StrokeRecord] = []
        strokes.reserveCapacity(2000)

        for idx in 0..<2000 {
            let col = idx % 20
            let row = idx / 20
            let baseX = 24.0 + CGFloat(col) * 28.0
            let baseY = 24.0 + CGFloat(row % 100) * 7.4
            let brush = brushes[idx % brushes.count]
            let color = colors[idx % colors.count]
            let alpha: CGFloat = brush == .highlighter ? 0.34 : (brush == .graphitePencil ? 0.84 : 1.0)

            var pts: [RawTouchSample] = []
            pts.reserveCapacity(6)
            for s in 0..<6 {
                let t = CGFloat(s) / 5.0
                pts.append(RawTouchSample(
                    point: PDFPagePoint(x: baseX + t * 22.0, y: baseY + sin(t * .pi) * 3.5),
                    timestamp: Double(idx) * 0.01 + Double(s) * 0.008,
                    force: 0.45 + 0.35 * t,
                    altitudeAngle: brush == .graphitePencil ? 0.65 : 1.15,
                    azimuthAngle: 0.3,
                    rollAngle: 0.25 * t
                ))
            }
            strokes.append(StrokeRecord(
                pageIndex: pageIndex,
                brush: brush,
                baseWidth: brush == .highlighter ? 3.2 : 2.0,
                hexColor: color,
                alpha: alpha,
                samples: pts
            ))
        }
        return strokes
    }

    // MARK: - 1. 512×512 无缝平铺 R8 纸纤维高度图（256KB 显存）

    func testSeamlessPaperHeightmap512R8And256KBVRAM() throws {
        XCTAssertEqual(PaperTextureGenerator.textureDimension, 512)
        XCTAssertEqual(PaperTextureGenerator.expectedByteSize, 262_144, "512×512 R8 纹理必须严格为 256 KB")

        let bytes = PaperTextureGenerator.heightmapBytes()
        XCTAssertEqual(bytes.count, 262_144)

        let dim = 512
        var sum = 0.0
        for b in bytes { sum += Double(b) }
        let mean = sum / Double(bytes.count)
        XCTAssertGreaterThan(mean, 70.0)
        XCTAssertLessThan(mean, 200.0)

        var varSum = 0.0
        for b in bytes {
            let d = Double(b) - mean
            varSum += d * d
        }
        let stdDev = sqrt(varSum / Double(bytes.count))
        XCTAssertGreaterThan(stdDev, 18.0, "纸张微表面高度图应具备清晰的纤维峰谷对比度")

        // 校验环面无缝平铺连续性：接缝两侧像素差应与内部相邻像素差相近
        var seamDiffX = 0.0
        var innerDiffX = 0.0
        var seamDiffY = 0.0
        var innerDiffY = 0.0
        for i in 0..<dim {
            seamDiffX += abs(Double(bytes[i * dim + 0]) - Double(bytes[i * dim + (dim - 1)]))
            innerDiffX += abs(Double(bytes[i * dim + 256]) - Double(bytes[i * dim + 255]))
            seamDiffY += abs(Double(bytes[0 * dim + i]) - Double(bytes[(dim - 1) * dim + i]))
            innerDiffY += abs(Double(bytes[256 * dim + i]) - Double(bytes[255 * dim + i]))
        }
        let avgSeamX = seamDiffX / Double(dim)
        let avgInnerX = max(1.0, innerDiffX / Double(dim))
        let avgSeamY = seamDiffY / Double(dim)
        let avgInnerY = max(1.0, innerDiffY / Double(dim))
        XCTAssertLessThan(avgSeamX, avgInnerX * 1.65, "水平平铺接缝必须平滑无阶跃")
        XCTAssertLessThan(avgSeamY, avgInnerY * 1.65, "垂直平铺接缝必须平滑无阶跃")

        if let device = MTLCreateSystemDefaultDevice() {
            let tex1 = try XCTUnwrap(PaperTextureGenerator.sharedPaperHeightTexture(for: device))
            let tex2 = try XCTUnwrap(PaperTextureGenerator.sharedPaperHeightTexture(for: device))
            XCTAssertTrue(tex1 === tex2, "同一 MTLDevice 下纸纹高度图必须复用单例纹理")
            XCTAssertEqual(tex1.width, 512)
            XCTAssertEqual(tex1.height, 512)
            XCTAssertEqual(tex1.pixelFormat, .r8Unorm)
        }
    }

    // MARK: - 2. 干湿着墨 + Apple Pencil Pro 全维角量 + PDF 页面空间 UV 锁定

    func testPhysicalInkDepositAndPencilProRollAzimuthAltitudeModulation() {
        // 干湿着墨量：重压慢写驻留 > 轻压高速枯笔
        let wetDeposit = StrokeGeometryBuilder.computeInkDeposit(
            brush: .brushPen,
            force: 0.92,
            speed: 80,
            dwell: 0.08,
            altitude: 1.2
        )
        let dryDeposit = StrokeGeometryBuilder.computeInkDeposit(
            brush: .brushPen,
            force: 0.14,
            speed: 980,
            dwell: 0.004,
            altitude: 0.7
        )
        XCTAssertGreaterThan(wetDeposit, 0.95)
        XCTAssertLessThan(dryDeposit, 0.45)

        // 铅笔侧锋（低 altitude）比直立更松散且更宽
        let uprightPencilDep = StrokeGeometryBuilder.computeInkDeposit(brush: .graphitePencil, force: 0.5, speed: 120, dwell: 0.01, altitude: .pi / 2)
        let tiltedPencilDep = StrokeGeometryBuilder.computeInkDeposit(brush: .graphitePencil, force: 0.5, speed: 120, dwell: 0.01, altitude: 0.35)
        XCTAssertLessThan(tiltedPencilDep, uprightPencilDep)

        let uprightPencilW = StrokeGeometryBuilder.effectiveWidth(brush: .graphitePencil, baseWidth: 2.0, force: 0.5, speed: 120, altitude: .pi / 2, azimuth: 0, roll: 0, directionAngle: 0)
        let tiltedPencilW = StrokeGeometryBuilder.effectiveWidth(brush: .graphitePencil, baseWidth: 2.0, force: 0.5, speed: 120, altitude: 0.35, azimuth: .pi / 2, roll: 0, directionAngle: 0)
        XCTAssertGreaterThan(tiltedPencilW, uprightPencilW * 1.6, "铅笔低倾角侧锋排线应显著展宽")

        // 扁头钢笔：固定走笔方向下旋转 rollAngle（0 vs π/2）产生显著书法粗细对比
        let fountainThin = StrokeGeometryBuilder.effectiveWidth(
            brush: .fountainPen,
            baseWidth: 2.4,
            force: 0.65,
            speed: 150,
            altitude: 1.1,
            azimuth: 0,
            roll: -(.pi / 4.0),
            directionAngle: 0
        )
        let fountainBroad = StrokeGeometryBuilder.effectiveWidth(
            brush: .fountainPen,
            baseWidth: 2.4,
            force: 0.65,
            speed: 150,
            altitude: 1.1,
            azimuth: 0,
            roll: (.pi / 4.0),
            directionAngle: 0
        )
        XCTAssertGreaterThan(fountainBroad, fountainThin * 1.8, "扁头钢笔必须真实响应 Apple Pencil Pro rollAngle 滚转笔锋")

        // PDF 页面空间 pageUV 锁定验证：4× 缩放下屏幕 position 放大 4×，但纸纤维采样 pageUV 保持不变
        let samples = makeSlowSteadySamples()
        let verts1x = StrokeGeometryBuilder.buildTriangleVertices(
            samples: samples,
            brush: .fountainPen,
            baseWidth: 2.4,
            widthScale: 1.0,
            colorSIMD: SIMD4<Float>(0.1, 0.2, 0.3, 1.0),
            pointConverter: { $0.cgPoint }
        )
        let verts4x = StrokeGeometryBuilder.buildTriangleVertices(
            samples: samples,
            brush: .fountainPen,
            baseWidth: 2.4,
            widthScale: 4.0,
            colorSIMD: SIMD4<Float>(0.1, 0.2, 0.3, 1.0),
            pointConverter: { CGPoint(x: $0.x * 4.0, y: $0.y * 4.0) }
        )
        XCTAssertEqual(verts1x.first?.brushMode, UInt32(STROKE_BRUSH_FOUNTAIN))
        XCTAssertGreaterThan(verts1x.count, 18)
        XCTAssertGreaterThan(verts4x.count, 18)
        if let f1 = verts1x.first, let f4 = verts4x.first {
            XCTAssertEqual(f1.pageUV.x, f4.pageUV.x, accuracy: 2.0, "纸纤维纹理 UV 必须锁定在 72 DPI PDF 页面空间，缩放不漂移")
            XCTAssertEqual(f1.pageUV.y, f4.pageUV.y, accuracy: 2.0)
        }
    }

    // MARK: - 3. UUID 确定性动态泼溅（3–12 滴，缩放一致，零持久化开销）

    func testDeterministicUUIDSplatterGenerationAndZeroPersistenceOverhead() throws {
        let flickSamples = makeFastFlickSamples(brush: .brushPen)
        let strokeID = UUID()
        let otherID = UUID()

        let splatter1xA = StrokeGeometryBuilder.buildDeterministicSplatterVertices(
            samples: flickSamples,
            strokeID: strokeID,
            brush: .brushPen,
            baseWidth: 3.0,
            widthScale: 1.0,
            colorSIMD: SIMD4<Float>(0.1, 0.15, 0.2, 1.0),
            pointConverter: { $0.cgPoint }
        )
        let splatter1xB = StrokeGeometryBuilder.buildDeterministicSplatterVertices(
            samples: flickSamples,
            strokeID: strokeID,
            brush: .brushPen,
            baseWidth: 3.0,
            widthScale: 1.0,
            colorSIMD: SIMD4<Float>(0.1, 0.15, 0.2, 1.0),
            pointConverter: { $0.cgPoint }
        )
        let splatter3x = StrokeGeometryBuilder.buildDeterministicSplatterVertices(
            samples: flickSamples,
            strokeID: strokeID,
            brush: .brushPen,
            baseWidth: 3.0,
            widthScale: 3.0,
            colorSIMD: SIMD4<Float>(0.1, 0.15, 0.2, 1.0),
            pointConverter: { CGPoint(x: $0.x * 3.0, y: $0.y * 3.0) }
        )
        let splatterOther = StrokeGeometryBuilder.buildDeterministicSplatterVertices(
            samples: flickSamples,
            strokeID: otherID,
            brush: .brushPen,
            baseWidth: 3.0,
            widthScale: 1.0,
            colorSIMD: SIMD4<Float>(0.1, 0.15, 0.2, 1.0),
            pointConverter: { $0.cgPoint }
        )

        XCTAssertEqual(splatter1xA.count % 6, 0)
        let dropletCount = splatter1xA.count / 6
        XCTAssertGreaterThanOrEqual(dropletCount, 3, "急甩笔必须生成 3–12 个确定性微墨滴")
        XCTAssertLessThanOrEqual(dropletCount, 12, "急甩笔微墨滴数量上限为 12 个")
        XCTAssertEqual(splatter1xA.count, splatter1xB.count)
        XCTAssertEqual(splatter1xA.count, splatter3x.count, "缩放重绘微墨滴数量必须完全一致")

        for i in 0..<splatter1xA.count {
            XCTAssertEqual(splatter1xA[i].flags, UInt32(STROKE_VERTEX_FLAG_SPLATTER))
            XCTAssertEqual(splatter1xA[i].position.x, splatter1xB[i].position.x, accuracy: 0.0001)
            XCTAssertEqual(splatter1xA[i].position.y, splatter1xB[i].position.y, accuracy: 0.0001)
            XCTAssertEqual(splatter1xA[i].color.w, splatter3x[i].color.w, accuracy: 0.0001)
        }
        // 核对不同 UUID 的墨滴位置不同（确实以 stroke.id 为随机种子）
        if let firstA = splatter1xA.first, let firstOther = splatterOther.first {
            let delta = hypot(firstA.position.x - firstOther.position.x, firstA.position.y - firstOther.position.y)
            XCTAssertGreaterThan(delta, 0.01)
        }

        // 慢速稳定书写不应触发误泼溅
        let slowSplatter = StrokeGeometryBuilder.buildDeterministicSplatterVertices(
            samples: makeSlowSteadySamples(),
            strokeID: strokeID,
            brush: .brushPen,
            baseWidth: 3.0,
            colorSIMD: SIMD4<Float>(0.1, 0.15, 0.2, 1.0),
            pointConverter: { $0.cgPoint }
        )
        XCTAssertTrue(slowSplatter.isEmpty, "常规慢速书写不应产生飞溅墨滴")

        // 零额外持久化空间：StrokeRecord Codable 往返仅存原始触点
        let record = StrokeRecord(id: strokeID, pageIndex: 0, brush: .brushPen, baseWidth: 3.0, hexColor: "#1B232E", alpha: 1.0, samples: flickSamples)
        let data = try JSONEncoder().encode(record)
        let decoded = try JSONDecoder().decode(StrokeRecord.self, from: data)
        XCTAssertEqual(decoded.samples.count, flickSamples.count)
    }

    private func commitAndAwait(_ commandBuffer: MTLCommandBuffer) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            commandBuffer.addCompletedHandler { _ in
                continuation.resume()
            }
            commandBuffer.commit()
        }
    }

    // MARK: - 4. 1024×1024 视口按需瓦片池 + 缩放 > 1.5× 异步重烘

    func testTilePoolViewportCachingAndZoomAsyncRebakeThreshold() async throws {
        XCTAssertEqual(StrokeTilePool.tilePixelSize, 1024)
        XCTAssertEqual(StrokeTilePool.rebakeScaleRatioThreshold, 1.5, accuracy: 0.001)
        XCTAssertFalse(StrokeTilePool.needsZoomRebake(currentPixelsPerPagePoint: 2.9, bakedPixelsPerPagePoint: 2.0))
        XCTAssertTrue(StrokeTilePool.needsZoomRebake(currentPixelsPerPagePoint: 3.2, bakedPixelsPerPagePoint: 2.0))
        XCTAssertTrue(StrokeTilePool.needsZoomRebake(currentPixelsPerPagePoint: 1.2, bakedPixelsPerPagePoint: 2.0))

        guard let device = MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue(),
              let library = device.makeDefaultLibrary(),
              let paperTex = PaperTextureGenerator.sharedPaperHeightTexture(for: device) else {
            return
        }

        func makePipe(v: String, f: String, maxBlend: Bool) -> MTLRenderPipelineState? {
            guard let vf = library.makeFunction(name: v), let ff = library.makeFunction(name: f) else { return nil }
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = vf
            d.fragmentFunction = ff
            d.colorAttachments[0].pixelFormat = .bgra8Unorm
            d.colorAttachments[0].isBlendingEnabled = true
            if maxBlend {
                d.colorAttachments[0].rgbBlendOperation = .max
                d.colorAttachments[0].alphaBlendOperation = .max
                d.colorAttachments[0].sourceRGBBlendFactor = .one
                d.colorAttachments[0].sourceAlphaBlendFactor = .one
                d.colorAttachments[0].destinationRGBBlendFactor = .one
                d.colorAttachments[0].destinationAlphaBlendFactor = .one
            } else {
                d.colorAttachments[0].sourceRGBBlendFactor = .one
                d.colorAttachments[0].sourceAlphaBlendFactor = .one
                d.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
                d.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha
            }
            return try? device.makeRenderPipelineState(descriptor: d)
        }

        let strokePipe = try XCTUnwrap(makePipe(v: "strokeVertexShader", f: "strokeFragmentShader", maxBlend: false))
        let maxPipe = try XCTUnwrap(makePipe(v: "strokeVertexShader", f: "strokeFragmentShader", maxBlend: true))
        let tintPipe = try XCTUnwrap(makePipe(v: "blitQuadVertexShader", f: "blitTintedLayerFragmentShader", maxBlend: false))

        let pool = StrokeTilePool(device: device, pixelFormat: .bgra8Unorm, maxCachedTiles: 12)
        let pageMedia = CGRect(x: 0, y: 0, width: 612, height: 792)
        let strokes = [
            StrokeRecord(pageIndex: 0, brush: .fountainPen, baseWidth: 2.4, hexColor: "#1D3557", alpha: 1.0, samples: makeSlowSteadySamples())
        ]
        let sig = StrokeTilePool.computeContentSignature(strokes: strokes, selectedStrokeIDs: [])

        // 1. 仅视口左下方可见（笔画位于 x=100..133, y=300）：只分配 1 块 1024×1024 瓦片
        let cb1 = try XCTUnwrap(queue.makeCommandBuffer())
        let tiles1 = pool.prepareVisibleTiles(
            pageIndex: 0,
            pageMediaBounds: pageMedia,
            visiblePageRect: CGRect(x: 0, y: 0, width: 400, height: 400),
            pixelsPerPagePoint: 2.0,
            committedStrokes: strokes,
            selectedStrokeIDs: [],
            contentSignature: sig,
            paperTexture: paperTex,
            strokePipeline: strokePipe,
            maxBlendPipeline: maxPipe,
            tintedBlitPipeline: tintPipe,
            commandBuffer: cb1
        )
        await commitAndAwait(cb1)

        XCTAssertEqual(tiles1.count, 1)
        XCTAssertEqual(tiles1[0].texture.width, 1024)
        XCTAssertEqual(tiles1[0].texture.height, 1024)
        XCTAssertEqual(pool.cachedTileCount, 1)

        // 2. 缩放变化 > 1.5×（2.0 -> 4.2 px/pt）：立即无阻塞返回旧瓦片并调度后台异步重烘
        let readyExpectation = expectation(description: "Async zoom rebake completes")
        readyExpectation.assertForOverFulfill = false
        pool.onAsyncTileReady = {
            readyExpectation.fulfill()
        }

        let cb2 = try XCTUnwrap(queue.makeCommandBuffer())
        let tilesDuringZoom = pool.prepareVisibleTiles(
            pageIndex: 0,
            pageMediaBounds: pageMedia,
            visiblePageRect: CGRect(x: 0, y: 0, width: 400, height: 400),
            pixelsPerPagePoint: 4.2,
            committedStrokes: strokes,
            selectedStrokeIDs: [],
            contentSignature: sig,
            paperTexture: paperTex,
            strokePipeline: strokePipe,
            maxBlendPipeline: maxPipe,
            tintedBlitPipeline: tintPipe,
            commandBuffer: cb2
        )
        await commitAndAwait(cb2)

        XCTAssertFalse(tilesDuringZoom.isEmpty, "缩放异步重烘期间必须继续 blit 旧瓦片避免白屏闪烁")
        XCTAssertGreaterThan(pool.asyncRebakeScheduledCount, 0, "缩放倍率变化 > 1.5× 必须触发后台异步重烘")

        await fulfillment(of: [readyExpectation], timeout: 5.0)

        // 3. 下一帧消费异步重烘结果并平滑切换到高分辨率瓦片
        let cb3 = try XCTUnwrap(queue.makeCommandBuffer())
        let tilesAfterRebake = pool.prepareVisibleTiles(
            pageIndex: 0,
            pageMediaBounds: pageMedia,
            visiblePageRect: CGRect(x: 0, y: 0, width: 400, height: 400),
            pixelsPerPagePoint: 4.2,
            committedStrokes: strokes,
            selectedStrokeIDs: [],
            contentSignature: sig,
            paperTexture: paperTex,
            strokePipeline: strokePipe,
            maxBlendPipeline: maxPipe,
            tintedBlitPipeline: tintPipe,
            commandBuffer: cb3
        )
        await commitAndAwait(cb3)

        XCTAssertGreaterThan(pool.completedAsyncRebakeCount, 0)
        XCTAssertFalse(tilesAfterRebake.isEmpty)
        XCTAssertEqual(tilesAfterRebake[0].bakedPixelsPerPagePoint, 4.2, accuracy: 0.05)
    }

    // MARK: - 5. CI 红线压测：含 2,000 笔静态页 120Hz 物理书写 P95 <= 6.0ms

    func test2000StaticStrokes120HzFrameTimeRedlineUnder6ms() throws {
        guard MTLCreateSystemDefaultDevice() != nil else {
            return
        }
        let fixture = try loadPencilFixture()
        let replaySamples = fixture.toConfirmedSamples()
        XCTAssertGreaterThanOrEqual(replaySamples.count, 100)

        let renderer = MetalStrokeRenderer()
        XCTAssertTrue(renderer.isMetalAvailable, "M3 物理手写与瓦片管线必须完整就绪")

        let static2000 = makeSynthetic2000Strokes(pageIndex: 0)
        let report = try XCTUnwrap(
            renderer.benchmarkTiledFrameTimesMs(
                committedStrokes: static2000,
                liveReplaySamples: replaySamples,
                brush: .fountainPen,
                baseWidth: 2.6,
                hexColor: "#1D3557",
                viewportSize: CGSize(width: 768, height: 1024),
                displayScale: 2.0
            ),
            "2000 笔静态页 120Hz 瓦片基准测试必须返回有效报告"
        )

        print(String(
            format: "[M3-BENCH] committed=%d frames=%d tiles=%d blitsPerFrame=%d P50=%.2fms P95=%.2fms Max=%.2fms staticBlitP95=%.2fms",
            report.committedStrokeCount,
            report.frameCount,
            report.cachedTileCount,
            report.staticBlitCountPerFrame,
            report.p50FrameMs,
            report.p95FrameMs,
            report.maxFrameMs,
            report.p95StaticBlitMs
        ))

        XCTAssertEqual(report.committedStrokeCount, 2000)
        XCTAssertGreaterThan(report.cachedTileCount, 0)
        XCTAssertLessThanOrEqual(report.staticBlitCountPerFrame, 6, "单页静态背景应仅需少量 1024×1024 瓦片 blitQuad")
        XCTAssertLessThanOrEqual(
            report.p95FrameMs,
            6.0,
            String(format: "CI 红线失败：含 2,000 笔静态页的 120Hz 物理书写帧耗时 P95 (%.2fms) 超过 6.0ms", report.p95FrameMs)
        )
    }

    // MARK: - 6. Zero-UI 阅读态 Apple Pencil Pro Squeeze 唤出笔刷轮盘

    func testZeroUIArchivalReaderPencilProSqueezeSummonsArcPalette() {
        let controller = ArcPaletteController()
        let viewport = CGRect(x: 0, y: 0, width: 1024, height: 1366)
        XCTAssertFalse(controller.machine.isPresented)

        // 模拟在 Zero-UI 阅读态轻捏 Apple Pencil Pro 瞬时呼出笔刷轮盘
        controller.open(at: CGPoint(x: 420, y: 580), within: viewport)
        XCTAssertTrue(controller.machine.isPresented)

        // 选中钢笔后自动收敛回零杂物阅读态
        controller.close()
        XCTAssertFalse(controller.machine.isPresented)
    }
}
