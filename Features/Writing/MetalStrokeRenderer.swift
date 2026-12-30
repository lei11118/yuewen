import CoreGraphics
import Foundation
import Metal
import MetalKit
import QuartzCore
import StrokeShaderTypes

/// M3「瓦片烘焙 + 物理着纸」双路径 Metal 书写渲染器：
/// - 静态层：每页维护 `1024×1024` 离屏瓦片池（`StrokeTilePool`），仅缓存视口可见瓦片，缩放变化 `> 1.5×` 后台异步重烘；
///   每帧背景墨迹绘制恒定退化为可见瓦片的单次 `blitQuad`（`< 0.3ms`），彻底解除单页 2,000+ 笔画数上限；
/// - 活动层：仅实时计算并渲染当前正在书写的 1 根笔（含非持久化 `predictedTail` 预测尾部），与静态瓦片共用同一张
///   512×512 无缝平铺 R8 纸纤维高度图（256KB 显存）、飞白/毛细渗化/边缘积墨与 Kubelka-Munk 光学吸收着色器；
/// - 荧光笔严格保留孤立 `.max` 覆盖度遮罩通道，书写中与落盘后零重叠折痕、零视觉跳变。
@MainActor
public final class MetalStrokeRenderer: NSObject, MTKViewDelegate {
    public struct TiledBenchmarkReport: Sendable {
        public let frameCount: Int
        public let committedStrokeCount: Int
        public let cachedTileCount: Int
        public let staticBlitCountPerFrame: Int
        public let p50FrameMs: Double
        public let p95FrameMs: Double
        public let maxFrameMs: Double
        public let p95StaticBlitMs: Double
    }

    private let device: MTLDevice?
    private let commandQueue: MTLCommandQueue?
    private let strokePipeline: MTLRenderPipelineState?
    private let maxBlendStrokePipeline: MTLRenderPipelineState?
    private let blitPipeline: MTLRenderPipelineState?
    private let tileBlitPipeline: MTLRenderPipelineState?
    private let tintedBlitPipeline: MTLRenderPipelineState?
    private let paperHeightTexture: MTLTexture?
    public let tilePool: StrokeTilePool?

    private var highlighterMaskTexture: MTLTexture?
    private var offscreenMaskPixelSize: CGSize = .zero
    private var lastContentSignature: Int = 0
    private var contentSignatureDirty: Bool = true
    private var lastOverlaySize: CGSize = .zero

    private var pendingFrameTimesMs: [Double] = []
    private let maxPendingFrameSamples = 120

    public var pageIndex: Int = 0
    public var committedStrokes: [StrokeRecord] = [] {
        didSet {
            if oldValue != committedStrokes {
                contentSignatureDirty = true
            }
        }
    }

    public var activeStroke: StrokeRecord?
    public var predictedTail: [TransientPredictedSample] = []
    public var selectedStrokeIDs: Set<UUID> = [] {
        didSet {
            if oldValue != selectedStrokeIDs {
                contentSignatureDirty = true
            }
        }
    }
    public var lassoOverlayPoints: [CGPoint] = []
    public var pageMediaBounds: CGRect = CGRect(x: 0, y: 0, width: 612, height: 792) {
        didSet {
            if oldValue != pageMediaBounds {
                tilePool?.invalidateAll()
                contentSignatureDirty = true
            }
        }
    }
    public weak var diagnostics: DiagnosticsTracker?

    public var isMetalAvailable: Bool {
        device != nil
            && strokePipeline != nil
            && maxBlendStrokePipeline != nil
            && blitPipeline != nil
            && tileBlitPipeline != nil
            && tintedBlitPipeline != nil
            && paperHeightTexture != nil
            && tilePool != nil
    }

    public init(mtkView: MTKView? = nil) {
        let dev = mtkView?.device ?? MTLCreateSystemDefaultDevice()
        self.device = dev
        self.commandQueue = dev?.makeCommandQueue()

        if let dev, let library = dev.makeDefaultLibrary() {
            let format = mtkView?.colorPixelFormat ?? .bgra8Unorm
            self.strokePipeline = Self.makeStrokePipeline(device: dev, library: library, pixelFormat: format, blendMax: false)
            self.maxBlendStrokePipeline = Self.makeStrokePipeline(device: dev, library: library, pixelFormat: format, blendMax: true)
            self.blitPipeline = Self.makeBlitPipeline(device: dev, library: library, vertexName: "blitQuadVertexShader", fragmentName: "blitQuadFragmentShader", pixelFormat: format)
            self.tileBlitPipeline = Self.makeBlitPipeline(device: dev, library: library, vertexName: "tileBlitVertexShader", fragmentName: "tileBlitFragmentShader", pixelFormat: format)
            self.tintedBlitPipeline = Self.makeBlitPipeline(device: dev, library: library, vertexName: "blitQuadVertexShader", fragmentName: "blitTintedLayerFragmentShader", pixelFormat: format)
            self.paperHeightTexture = PaperTextureGenerator.sharedPaperHeightTexture(for: dev)
            self.tilePool = StrokeTilePool(device: dev, pixelFormat: format)
        } else {
            self.strokePipeline = nil
            self.maxBlendStrokePipeline = nil
            self.blitPipeline = nil
            self.tileBlitPipeline = nil
            self.tintedBlitPipeline = nil
            self.paperHeightTexture = nil
            self.tilePool = nil
        }

        super.init()
        self.tilePool?.onAsyncTileReady = { [weak mtkView] in
            mtkView?.setNeedsDisplay()
        }
    }

    public func invalidateCommittedCache() {
        contentSignatureDirty = true
        tilePool?.invalidatePage(pageIndex)
    }

    public func releaseOffscreenResources() {
        highlighterMaskTexture = nil
        offscreenMaskPixelSize = .zero
        tilePool?.releaseAllGPUResources()
        contentSignatureDirty = true
    }

    public func flushDiagnostics() {
        guard !pendingFrameTimesMs.isEmpty else { return }
        let batch = pendingFrameTimesMs
        pendingFrameTimesMs.removeAll(keepingCapacity: true)
        diagnostics?.recordFrameTimeBatch(batch)
    }

    public func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        let normalized = Self.clampedOffscreenSize(for: size)
        if normalized != offscreenMaskPixelSize {
            highlighterMaskTexture = nil
            offscreenMaskPixelSize = .zero
        }
    }

    public func draw(in view: MTKView) {
        let frameStart = CFAbsoluteTimeGetCurrent()

        guard let device,
              let commandQueue,
              let strokePipeline,
              let maxBlendStrokePipeline,
              let tileBlitPipeline,
              let tintedBlitPipeline,
              let paperHeightTexture,
              let tilePool,
              view.bounds.width > 1,
              view.bounds.height > 1 else {
            return
        }

        let drawableSize = view.drawableSize
        guard drawableSize.width >= 1, drawableSize.height >= 1 else { return }

        if view.bounds.size != lastOverlaySize {
            lastOverlaySize = view.bounds.size
        }

        let coordTransform = PageCoordinateTransform(pageMediaBounds: pageMediaBounds, overlayBounds: view.bounds)
        let viewBoundsSize = SIMD2<Float>(Float(view.bounds.width), Float(view.bounds.height))
        let pixelsPerPagePoint = max(0.5, drawableSize.width / max(1.0, pageMediaBounds.width))
        let widthScale = max(0.1, view.bounds.width / max(1.0, pageMediaBounds.width))

        if contentSignatureDirty {
            lastContentSignature = StrokeTilePool.computeContentSignature(
                strokes: committedStrokes,
                selectedStrokeIDs: selectedStrokeIDs
            )
            contentSignatureDirty = false
        }

        let hasCommitted = !committedStrokes.isEmpty
        let hasActiveDrawing = activeStroke != nil || !predictedTail.isEmpty || !lassoOverlayPoints.isEmpty
        let isActiveHighlighter = (activeStroke?.brush == .highlighter)

        if isActiveHighlighter {
            let maskSize = Self.clampedOffscreenSize(for: drawableSize)
            if highlighterMaskTexture == nil || offscreenMaskPixelSize != maskSize {
                highlighterMaskTexture = Self.makeOffscreenTexture(device: device, size: maskSize, pixelFormat: view.colorPixelFormat)
                offscreenMaskPixelSize = maskSize
            }
        } else {
            highlighterMaskTexture = nil
            offscreenMaskPixelSize = .zero
        }

        // 先在 CPU 侧构建仅 1 根活动笔的前景顶点
        var activeVertices: [StrokeMetalVertex] = []
        var activeColorSIMD = SIMD4<Float>(0, 0, 0, 1)
        if let active = activeStroke {
            activeColorSIMD = StrokeGeometryBuilder.simdColor(hex: active.hexColor, alpha: active.alpha)
            let buildColor = isActiveHighlighter ? SIMD4<Float>(1, 1, 1, 1) : activeColorSIMD
            activeVertices = StrokeGeometryBuilder.buildTriangleVertices(
                samples: active.samples,
                predictedTail: predictedTail,
                translationOffset: active.translationOffset,
                brush: active.brush,
                baseWidth: active.baseWidth,
                widthScale: widthScale,
                colorSIMD: buildColor,
                strokeID: active.id,
                pointConverter: { coordTransform.toOverlayPoint($0).cgPoint }
            )
        }
        let lassoVerts = lassoOverlayPoints.count >= 2 ? buildLassoLineVertices(points: lassoOverlayPoints) : []

        guard let renderPass = view.currentRenderPassDescriptor,
              let drawable = view.currentDrawable,
              let commandBuffer = commandQueue.makeCommandBuffer() else {
            return
        }

        // 1. 静态层 1024×1024 瓦片池准备（稳态下零烘焙，直接返回可见缓存瓦片）
        let visibleTiles: [StrokeTilePool.VisibleTileDrawItem]
        if hasCommitted {
            visibleTiles = tilePool.prepareVisibleTiles(
                pageIndex: pageIndex,
                pageMediaBounds: pageMediaBounds,
                visiblePageRect: pageMediaBounds,
                pixelsPerPagePoint: pixelsPerPagePoint,
                committedStrokes: committedStrokes,
                selectedStrokeIDs: selectedStrokeIDs,
                contentSignature: lastContentSignature,
                paperTexture: paperHeightTexture,
                strokePipeline: strokePipeline,
                maxBlendPipeline: maxBlendStrokePipeline,
                tintedBlitPipeline: tintedBlitPipeline,
                commandBuffer: commandBuffer
            )
        } else {
            tilePool.invalidatePage(pageIndex)
            visibleTiles = []
        }

        // 2. 活动荧光笔 `.max` 零重叠遮罩通道
        if isActiveHighlighter, !activeVertices.isEmpty, let maskTex = highlighterMaskTexture {
            renderHighlighterMaskPass(
                maskTexture: maskTex,
                viewportSize: viewBoundsSize,
                paperTexture: paperHeightTexture,
                pipeline: maxBlendStrokePipeline,
                commandBuffer: commandBuffer
            ) { encoder in
                drawVertices(
                    activeVertices,
                    viewportSize: viewBoundsSize,
                    physicalShading: false,
                    paperTexture: paperHeightTexture,
                    pipeline: maxBlendStrokePipeline,
                    encoder: encoder
                )
            }
        }

        // 3. 主屏幕通道：静态瓦片 blitQuad (< 0.3ms) + 仅当前 1 根活动物理笔画 + 套索线
        renderPass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
        renderPass.colorAttachments[0].loadAction = .clear
        renderPass.colorAttachments[0].storeAction = .store

        if let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: renderPass) {
            for tile in visibleTiles {
                StrokeTilePool.encodeTileBlit(
                    tile: tile,
                    viewportSize: viewBoundsSize,
                    pageToView: { coordTransform.toOverlayPoint($0).cgPoint },
                    tileBlitPipeline: tileBlitPipeline,
                    encoder: encoder
                )
            }

            if isActiveHighlighter, !activeVertices.isEmpty, let maskTex = highlighterMaskTexture {
                encoder.setRenderPipelineState(tintedBlitPipeline)
                encoder.setFragmentTexture(maskTex, index: 0)
                var tint = activeColorSIMD
                encoder.setFragmentBytes(&tint, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6)
            }

            if !isActiveHighlighter, !activeVertices.isEmpty {
                drawVertices(
                    activeVertices,
                    viewportSize: viewBoundsSize,
                    physicalShading: true,
                    paperTexture: paperHeightTexture,
                    pipeline: strokePipeline,
                    encoder: encoder
                )
            }

            if !lassoVerts.isEmpty {
                drawVertices(
                    lassoVerts,
                    viewportSize: viewBoundsSize,
                    physicalShading: false,
                    paperTexture: paperHeightTexture,
                    pipeline: strokePipeline,
                    encoder: encoder
                )
            }

            encoder.endEncoding()
        }

        commandBuffer.present(drawable)
        commandBuffer.commit()

        if hasActiveDrawing {
            let elapsedMs = (CFAbsoluteTimeGetCurrent() - frameStart) * 1000.0
            pendingFrameTimesMs.append(elapsedMs)
            if pendingFrameTimesMs.count > maxPendingFrameSamples {
                pendingFrameTimesMs.removeFirst(pendingFrameTimesMs.count - maxPendingFrameSamples)
            }
        }
    }

    /// 供 CI 自动化压测调用的离屏 120Hz 物理书写基准测试入口：
    /// 在满载 `committedStrokes`（如 2,000 笔）的页面上，先完成静态 1024×1024 瓦片池冷启动烘焙，
    /// 再按真实触点流逐帧增量回放活动笔画（每帧走真实 Metal 静态瓦片 `blitQuad` + 活动笔物理着色器），
    /// 测量真实的 P50/P95/Max 帧耗时与静态 blit 耗时（红线：P95 <= 6.0ms）。
    public func benchmarkTiledFrameTimesMs(
        committedStrokes: [StrokeRecord],
        liveReplaySamples: [RawTouchSample],
        brush: StrokeBrushKind = .fountainPen,
        baseWidth: CGFloat = 2.6,
        hexColor: String = "#1D3557",
        viewportSize: CGSize = CGSize(width: 768, height: 1024),
        displayScale: CGFloat = 2.0
    ) -> TiledBenchmarkReport? {
        guard let device,
              let commandQueue,
              let strokePipeline,
              let maxBlendStrokePipeline,
              let tileBlitPipeline,
              let tintedBlitPipeline,
              let paperHeightTexture,
              let tilePool,
              !liveReplaySamples.isEmpty else {
            return nil
        }

        let targetW = max(1, Int((viewportSize.width * displayScale).rounded()))
        let targetH = max(1, Int((viewportSize.height * displayScale).rounded()))
        guard let offscreenTarget = Self.makeOffscreenTexture(
            device: device,
            size: CGSize(width: targetW, height: targetH),
            pixelFormat: .bgra8Unorm
        ) else {
            return nil
        }

        let boundsRect = CGRect(origin: .zero, size: viewportSize)
        let coordTransform = PageCoordinateTransform(pageMediaBounds: pageMediaBounds, overlayBounds: boundsRect)
        let viewSizeSIMD = SIMD2<Float>(Float(viewportSize.width), Float(viewportSize.height))
        let pixelsPerPagePoint = CGFloat(targetW) / max(1.0, pageMediaBounds.width)
        let widthScale = viewportSize.width / max(1.0, pageMediaBounds.width)
        let contentSig = StrokeTilePool.computeContentSignature(strokes: committedStrokes, selectedStrokeIDs: [])

        // 1. 冷启动一次性烘焙 2,000 笔静态层到 1024×1024 瓦片池
        if let warmupCB = commandQueue.makeCommandBuffer() {
            _ = tilePool.prepareVisibleTiles(
                pageIndex: pageIndex,
                pageMediaBounds: pageMediaBounds,
                visiblePageRect: pageMediaBounds,
                pixelsPerPagePoint: pixelsPerPagePoint,
                committedStrokes: committedStrokes,
                selectedStrokeIDs: [],
                contentSignature: contentSig,
                paperTexture: paperHeightTexture,
                strokePipeline: strokePipeline,
                maxBlendPipeline: maxBlendStrokePipeline,
                tintedBlitPipeline: tintedBlitPipeline,
                commandBuffer: warmupCB
            )
            warmupCB.commit()
            warmupCB.waitUntilCompleted()
        }

        let liveStrokeID = UUID()
        let activeColor = StrokeGeometryBuilder.simdColor(hex: hexColor, alpha: 1.0)
        var frameTimesMs: [Double] = []
        var blitTimesMs: [Double] = []
        frameTimesMs.reserveCapacity(liveReplaySamples.count)
        blitTimesMs.reserveCapacity(liveReplaySamples.count)

        var lastBlitCount = 0
        var accumulatedSamples: [RawTouchSample] = []
        accumulatedSamples.reserveCapacity(liveReplaySamples.count)

        // 2. 逐帧回放 120Hz 活动笔画（静态层纯瓦片 blitQuad + 仅 1 根活动笔物理着色）
        for sample in liveReplaySamples {
            accumulatedSamples.append(sample)

            let frameStart = CFAbsoluteTimeGetCurrent()
            let activeVerts = StrokeGeometryBuilder.buildTriangleVertices(
                samples: accumulatedSamples,
                predictedTail: [TransientPredictedSample(point: PDFPagePoint(x: sample.x + 2.0, y: sample.y + 1.0), force: sample.force)],
                brush: brush,
                baseWidth: baseWidth,
                widthScale: widthScale,
                colorSIMD: activeColor,
                strokeID: liveStrokeID,
                pointConverter: { coordTransform.toOverlayPoint($0).cgPoint }
            )

            guard let cb = commandQueue.makeCommandBuffer() else { continue }
            let blitStart = CFAbsoluteTimeGetCurrent()
            let visibleTiles = tilePool.prepareVisibleTiles(
                pageIndex: pageIndex,
                pageMediaBounds: pageMediaBounds,
                visiblePageRect: pageMediaBounds,
                pixelsPerPagePoint: pixelsPerPagePoint,
                committedStrokes: committedStrokes,
                selectedStrokeIDs: [],
                contentSignature: contentSig,
                paperTexture: paperHeightTexture,
                strokePipeline: strokePipeline,
                maxBlendPipeline: maxBlendStrokePipeline,
                tintedBlitPipeline: tintedBlitPipeline,
                commandBuffer: cb
            )
            lastBlitCount = visibleTiles.count

            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = offscreenTarget
            pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].storeAction = .store
            if let enc = cb.makeRenderCommandEncoder(descriptor: pass) {
                for tile in visibleTiles {
                    StrokeTilePool.encodeTileBlit(
                        tile: tile,
                        viewportSize: viewSizeSIMD,
                        pageToView: { coordTransform.toOverlayPoint($0).cgPoint },
                        tileBlitPipeline: tileBlitPipeline,
                        encoder: enc
                    )
                }
                let blitElapsedMs = (CFAbsoluteTimeGetCurrent() - blitStart) * 1000.0
                blitTimesMs.append(blitElapsedMs)

                if !activeVerts.isEmpty {
                    drawVertices(
                        activeVerts,
                        viewportSize: viewSizeSIMD,
                        physicalShading: true,
                        paperTexture: paperHeightTexture,
                        pipeline: strokePipeline,
                        encoder: enc
                    )
                }
                enc.endEncoding()
            }
            cb.commit()
            let frameElapsedMs = (CFAbsoluteTimeGetCurrent() - frameStart) * 1000.0
            frameTimesMs.append(frameElapsedMs)
        }

        if let drainCB = commandQueue.makeCommandBuffer() {
            drainCB.commit()
            drainCB.waitUntilCompleted()
        }

        guard !frameTimesMs.isEmpty else { return nil }
        let sortedFrames = frameTimesMs.sorted()
        let sortedBlits = blitTimesMs.sorted()
        func percentile(_ arr: [Double], p: Double) -> Double {
            guard !arr.isEmpty else { return 0 }
            let idx = min(arr.count - 1, max(0, Int(ceil(Double(arr.count) * p)) - 1))
            return arr[idx]
        }

        return TiledBenchmarkReport(
            frameCount: sortedFrames.count,
            committedStrokeCount: committedStrokes.count,
            cachedTileCount: tilePool.cachedTileCount,
            staticBlitCountPerFrame: lastBlitCount,
            p50FrameMs: percentile(sortedFrames, p: 0.50),
            p95FrameMs: percentile(sortedFrames, p: 0.95),
            maxFrameMs: sortedFrames.last ?? 0,
            p95StaticBlitMs: percentile(sortedBlits, p: 0.95)
        )
    }

    // MARK: - Private Metal Helpers

    private func renderHighlighterMaskPass(
        maskTexture: MTLTexture,
        viewportSize: SIMD2<Float>,
        paperTexture: MTLTexture,
        pipeline: MTLRenderPipelineState,
        commandBuffer: MTLCommandBuffer,
        drawContent: (MTLRenderCommandEncoder) -> Void
    ) {
        let maskPass = MTLRenderPassDescriptor()
        maskPass.colorAttachments[0].texture = maskTexture
        maskPass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
        maskPass.colorAttachments[0].loadAction = .clear
        maskPass.colorAttachments[0].storeAction = .store
        if let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: maskPass) {
            _ = (viewportSize, paperTexture, pipeline)
            drawContent(encoder)
            encoder.endEncoding()
        }
    }

    private func drawVertices(
        _ vertices: [StrokeMetalVertex],
        viewportSize: SIMD2<Float>,
        physicalShading: Bool,
        paperTexture: MTLTexture,
        pipeline: MTLRenderPipelineState,
        encoder: MTLRenderCommandEncoder
    ) {
        guard !vertices.isEmpty else { return }
        encoder.setRenderPipelineState(pipeline)
        var uniforms = StrokeRenderUniforms(
            viewportSize: viewportSize,
            paperUVScale: StrokeTilePool.defaultPaperUVScale,
            physicalShadingEnabled: physicalShading ? 1.0 : 0.0,
            paperFiberStrength: physicalShading ? 1.0 : 0.0,
            pad0: 0,
            pad1: 0
        )
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<StrokeRenderUniforms>.stride, index: 1)
        encoder.setFragmentTexture(paperTexture, index: 0)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<StrokeRenderUniforms>.stride, index: 0)

        let maxBytesPerChunk = 3072
        let stride = MemoryLayout<StrokeMetalVertex>.stride
        let vertsPerChunk = max(3, (maxBytesPerChunk / stride / 3) * 3)

        var start = 0
        while start < vertices.count {
            let end = min(vertices.count, start + vertsPerChunk)
            let count = end - start
            vertices.withUnsafeBufferPointer { ptr in
                guard let base = ptr.baseAddress else { return }
                encoder.setVertexBytes(base.advanced(by: start), length: count * stride, index: 0)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: count)
            }
            start = end
        }
    }

    private func buildLassoLineVertices(points: [CGPoint]) -> [StrokeMetalVertex] {
        let color = SIMD4<Float>(0.12, 0.52, 0.96, 0.85)
        let halfW: Float = 1.2
        let aaOuter: Float = halfW + 1.2
        let uiMode = UInt32(STROKE_BRUSH_UI_OVERLAY)
        var result: [StrokeMetalVertex] = []
        for i in 0..<(points.count - 1) {
            let a = points[i]
            let b = points[i + 1]
            let dx = b.x - a.x
            let dy = b.y - a.y
            let len = hypot(dx, dy)
            guard len > 0.5 else { continue }
            let nx = Float(-dy / len) * aaOuter
            let ny = Float(dx / len) * aaOuter
            let pa = SIMD2<Float>(Float(a.x), Float(a.y))
            let pb = SIMD2<Float>(Float(b.x), Float(b.y))
            let v0 = StrokeMetalVertex(position: pa + SIMD2(nx, ny), color: color, localCoord: SIMD2(0, -aaOuter), pageUV: .zero, halfWidth: halfW, inkDeposit: 1.0, brushMode: uiMode, flags: 0)
            let v1 = StrokeMetalVertex(position: pa - SIMD2(nx, ny), color: color, localCoord: SIMD2(0, aaOuter), pageUV: .zero, halfWidth: halfW, inkDeposit: 1.0, brushMode: uiMode, flags: 0)
            let v2 = StrokeMetalVertex(position: pb + SIMD2(nx, ny), color: color, localCoord: SIMD2(0, -aaOuter), pageUV: .zero, halfWidth: halfW, inkDeposit: 1.0, brushMode: uiMode, flags: 0)
            let v3 = StrokeMetalVertex(position: pb - SIMD2(nx, ny), color: color, localCoord: SIMD2(0, aaOuter), pageUV: .zero, halfWidth: halfW, inkDeposit: 1.0, brushMode: uiMode, flags: 0)
            result.append(contentsOf: [v0, v1, v2, v1, v3, v2])
        }
        return result
    }

    private static func clampedOffscreenSize(for size: CGSize) -> CGSize {
        let maxDim: CGFloat = 8192
        guard size.width > maxDim || size.height > maxDim else {
            return CGSize(width: max(1, floor(size.width)), height: max(1, floor(size.height)))
        }
        let ratio = min(maxDim / size.width, maxDim / size.height)
        return CGSize(
            width: max(1, floor(size.width * ratio)),
            height: max(1, floor(size.height * ratio))
        )
    }

    private static func makeOffscreenTexture(device: MTLDevice, size: CGSize, pixelFormat: MTLPixelFormat) -> MTLTexture? {
        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: pixelFormat,
            width: max(1, Int(size.width)),
            height: max(1, Int(size.height)),
            mipmapped: false
        )
        desc.usage = [.renderTarget, .shaderRead]
        desc.storageMode = .private
        return device.makeTexture(descriptor: desc)
    }

    private static func makeStrokePipeline(
        device: MTLDevice,
        library: MTLLibrary,
        pixelFormat: MTLPixelFormat,
        blendMax: Bool
    ) -> MTLRenderPipelineState? {
        guard let vfn = library.makeFunction(name: "strokeVertexShader"),
              let ffn = library.makeFunction(name: "strokeFragmentShader") else {
            return nil
        }
        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = vfn
        desc.fragmentFunction = ffn
        desc.colorAttachments[0].pixelFormat = pixelFormat
        desc.colorAttachments[0].isBlendingEnabled = true
        if blendMax {
            desc.colorAttachments[0].rgbBlendOperation = .max
            desc.colorAttachments[0].alphaBlendOperation = .max
            desc.colorAttachments[0].sourceRGBBlendFactor = .one
            desc.colorAttachments[0].sourceAlphaBlendFactor = .one
            desc.colorAttachments[0].destinationRGBBlendFactor = .one
            desc.colorAttachments[0].destinationAlphaBlendFactor = .one
        } else {
            desc.colorAttachments[0].rgbBlendOperation = .add
            desc.colorAttachments[0].alphaBlendOperation = .add
            desc.colorAttachments[0].sourceRGBBlendFactor = .one
            desc.colorAttachments[0].sourceAlphaBlendFactor = .one
            desc.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
            desc.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha
        }
        return try? device.makeRenderPipelineState(descriptor: desc)
    }

    private static func makeBlitPipeline(
        device: MTLDevice,
        library: MTLLibrary,
        vertexName: String,
        fragmentName: String,
        pixelFormat: MTLPixelFormat
    ) -> MTLRenderPipelineState? {
        guard let vfn = library.makeFunction(name: vertexName),
              let ffn = library.makeFunction(name: fragmentName) else {
            return nil
        }
        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = vfn
        desc.fragmentFunction = ffn
        desc.colorAttachments[0].pixelFormat = pixelFormat
        desc.colorAttachments[0].isBlendingEnabled = true
        desc.colorAttachments[0].rgbBlendOperation = .add
        desc.colorAttachments[0].alphaBlendOperation = .add
        desc.colorAttachments[0].sourceRGBBlendFactor = .one
        desc.colorAttachments[0].sourceAlphaBlendFactor = .one
        desc.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
        desc.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha
        return try? device.makeRenderPipelineState(descriptor: desc)
    }
}

/// 视口物理瓦片 + 实时着纸双路径墨迹视图（阅读舞台 120Hz 主渲染器）：
/// - 静态已提交笔画走 `StrokeTilePool`（每页 1024×1024 视口可见瓦片池，每帧恒定单次 `blitQuad`，缩放 > 1.5× 异步重烘）；
/// - 仅当前正在书写的 1 根活动笔画（含非持久化预测尾部）走实时物理着纸着色器，抬笔零视觉跳变；
/// - 同步保留 `frameEntriesProvider` 兼容回退路径。
@MainActor
public final class ViewportVectorInkView: MTKView, MTKViewDelegate {
    public struct RenderStrokeEntry {
        public let stroke: StrokeRecord
        public let isSelected: Bool
        public let widthScale: CGFloat
        public let predictedTail: [TransientPredictedSample]
        public let pageToView: (PDFPagePoint) -> CGPoint

        public init(
            stroke: StrokeRecord,
            isSelected: Bool,
            widthScale: CGFloat,
            predictedTail: [TransientPredictedSample] = [],
            pageToView: @escaping (PDFPagePoint) -> CGPoint
        ) {
            self.stroke = stroke
            self.isSelected = isSelected
            self.widthScale = widthScale
            self.predictedTail = predictedTail
            self.pageToView = pageToView
        }
    }

    public struct PageRenderSnapshot {
        public let pageIndex: Int
        public let pageMediaBounds: CGRect
        public let visiblePageRect: CGRect
        public let widthScale: CGFloat
        public let committedStrokes: [StrokeRecord]
        public let selectedStrokeIDs: Set<UUID>
        public let activeStrokes: [(stroke: StrokeRecord, predictedTail: [TransientPredictedSample])]
        public let pageToView: (PDFPagePoint) -> CGPoint

        public init(
            pageIndex: Int,
            pageMediaBounds: CGRect,
            visiblePageRect: CGRect,
            widthScale: CGFloat,
            committedStrokes: [StrokeRecord],
            selectedStrokeIDs: Set<UUID>,
            activeStrokes: [(stroke: StrokeRecord, predictedTail: [TransientPredictedSample])],
            pageToView: @escaping (PDFPagePoint) -> CGPoint
        ) {
            self.pageIndex = pageIndex
            self.pageMediaBounds = pageMediaBounds
            self.visiblePageRect = visiblePageRect
            self.widthScale = widthScale
            self.committedStrokes = committedStrokes
            self.selectedStrokeIDs = selectedStrokeIDs
            self.activeStrokes = activeStrokes
            self.pageToView = pageToView
        }
    }

    /// 优先瓦片双路径数据源（由 `PDFCoordinatorInkAndSelection` 提供）。
    public var pageSnapshotsProvider: (() -> [PageRenderSnapshot])?
    /// 旧单入口兼容回退数据源。
    public var frameEntriesProvider: (() -> [RenderStrokeEntry])?

    private let metalDevice: MTLDevice?
    private let commandQueue: MTLCommandQueue?
    private let strokePipeline: MTLRenderPipelineState?
    private let maxBlendPipeline: MTLRenderPipelineState?
    private let tileBlitPipeline: MTLRenderPipelineState?
    private let tintedBlitPipeline: MTLRenderPipelineState?
    private let paperHeightTexture: MTLTexture?
    public let tilePool: StrokeTilePool?

    private var highlighterMaskTexture: MTLTexture?
    private var maskPixelSize: CGSize = .zero

    public var isMetalReady: Bool {
        metalDevice != nil
            && commandQueue != nil
            && strokePipeline != nil
            && maxBlendPipeline != nil
            && tileBlitPipeline != nil
            && tintedBlitPipeline != nil
            && paperHeightTexture != nil
            && tilePool != nil
    }

    public init(frame: CGRect = .zero) {
        let dev = MTLCreateSystemDefaultDevice()
        self.metalDevice = dev
        self.commandQueue = dev?.makeCommandQueue()

        if let dev, let library = dev.makeDefaultLibrary() {
            let format: MTLPixelFormat = .bgra8Unorm
            self.strokePipeline = Self.makePipeline(device: dev, library: library, vName: "strokeVertexShader", fName: "strokeFragmentShader", pixelFormat: format, blendMax: false)
            self.maxBlendPipeline = Self.makePipeline(device: dev, library: library, vName: "strokeVertexShader", fName: "strokeFragmentShader", pixelFormat: format, blendMax: true)
            self.tileBlitPipeline = Self.makePipeline(device: dev, library: library, vName: "tileBlitVertexShader", fName: "tileBlitFragmentShader", pixelFormat: format, blendMax: false)
            self.tintedBlitPipeline = Self.makePipeline(device: dev, library: library, vName: "blitQuadVertexShader", fName: "blitTintedLayerFragmentShader", pixelFormat: format, blendMax: false)
            self.paperHeightTexture = PaperTextureGenerator.sharedPaperHeightTexture(for: dev)
            self.tilePool = StrokeTilePool(device: dev, pixelFormat: format)
        } else {
            self.strokePipeline = nil
            self.maxBlendPipeline = nil
            self.tileBlitPipeline = nil
            self.tintedBlitPipeline = nil
            self.paperHeightTexture = nil
            self.tilePool = nil
        }

        super.init(frame: frame, device: dev)
        isOpaque = false
        backgroundColor = .clear
        clearColor = MTLClearColorMake(0, 0, 0, 0)
        colorPixelFormat = .bgra8Unorm
        preferredFramesPerSecond = 120
        isPaused = true
        enableSetNeedsDisplay = true
        isHidden = true
        isUserInteractionEnabled = false
        if let metalLayer = layer as? CAMetalLayer {
            metalLayer.isOpaque = false
            metalLayer.presentsWithTransaction = false
        }
        delegate = self
        self.tilePool?.onAsyncTileReady = { [weak self] in
            self?.setNeedsDisplay()
        }
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        refreshBackingScale()
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        refreshBackingScale()
    }

    public func refreshBackingScale() {
        let scale = max(1.0, window?.windowScene?.screen.scale ?? traitCollection.displayScale)
        if abs(contentScaleFactor - scale) > 0.05 {
            contentScaleFactor = scale
            if let metalLayer = layer as? CAMetalLayer {
                metalLayer.contentsScale = scale
            }
        }
    }

    public func requestFrame(hasContent: Bool) {
        if !hasContent {
            isHidden = true
            highlighterMaskTexture = nil
            maskPixelSize = .zero
            tilePool?.invalidateAll()
            return
        }
        guard isMetalReady else {
            isHidden = true
            return
        }
        refreshBackingScale()
        isHidden = false
        guard bounds.width > 1, bounds.height > 1 else { return }
        setNeedsDisplay()
    }

    public func releaseTileCache() {
        tilePool?.releaseAllGPUResources()
        highlighterMaskTexture = nil
        maskPixelSize = .zero
    }

    public func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        let target = CGSize(width: max(1, floor(size.width)), height: max(1, floor(size.height)))
        if target != maskPixelSize {
            highlighterMaskTexture = nil
            maskPixelSize = .zero
        }
    }

    public func draw(in view: MTKView) {
        guard let metalDevice,
              let commandQueue,
              let strokePipeline,
              let maxBlendPipeline,
              let tileBlitPipeline,
              let tintedBlitPipeline,
              let paperHeightTexture,
              let tilePool,
              bounds.width > 1,
              bounds.height > 1,
              drawableSize.width >= 1,
              drawableSize.height >= 1 else {
            return
        }

        if let snapshotsProvider = pageSnapshotsProvider {
            drawTiledSnapshots(
                snapshotsProvider(),
                device: metalDevice,
                commandQueue: commandQueue,
                strokePipeline: strokePipeline,
                maxBlendPipeline: maxBlendPipeline,
                tileBlitPipeline: tileBlitPipeline,
                tintedBlitPipeline: tintedBlitPipeline,
                paperTexture: paperHeightTexture,
                tilePool: tilePool
            )
            return
        }

        // 兼容旧单列表路径（直接物理着色绘制）
        let entries = frameEntriesProvider?() ?? []
        drawFallbackEntries(
            entries,
            device: metalDevice,
            commandQueue: commandQueue,
            strokePipeline: strokePipeline,
            maxBlendPipeline: maxBlendPipeline,
            tintedBlitPipeline: tintedBlitPipeline,
            paperTexture: paperHeightTexture
        )
    }

    private func drawTiledSnapshots(
        _ snapshots: [PageRenderSnapshot],
        device: MTLDevice,
        commandQueue: MTLCommandQueue,
        strokePipeline: MTLRenderPipelineState,
        maxBlendPipeline: MTLRenderPipelineState,
        tileBlitPipeline: MTLRenderPipelineState,
        tintedBlitPipeline: MTLRenderPipelineState,
        paperTexture: MTLTexture,
        tilePool: StrokeTilePool
    ) {
        let hasAnyContent = snapshots.contains { !$0.committedStrokes.isEmpty || !$0.activeStrokes.isEmpty }
        guard hasAnyContent else {
            isHidden = true
            highlighterMaskTexture = nil
            maskPixelSize = .zero
            return
        }

        let viewportSize = SIMD2<Float>(Float(bounds.width), Float(bounds.height))
        let displayScale = max(1.0, contentScaleFactor)
        let screenAA = Float(1.15 / displayScale)

        // 先为当前正在书写的活动笔画（通常仅 1 根）构建前景三角网
        var liveOpaqueVerts: [StrokeMetalVertex] = []
        var liveHighlighterPasses: [(verts: [StrokeMetalVertex], color: SIMD4<Float>)] = []

        for snap in snapshots {
            for item in snap.activeStrokes {
                let stroke = item.stroke
                guard !stroke.samples.isEmpty else { continue }
                let color = StrokeGeometryBuilder.simdColor(hex: stroke.hexColor, alpha: stroke.alpha)
                if stroke.brush == .highlighter {
                    let verts = StrokeGeometryBuilder.buildTriangleVertices(
                        samples: stroke.samples,
                        predictedTail: item.predictedTail,
                        translationOffset: stroke.translationOffset,
                        brush: .highlighter,
                        baseWidth: stroke.baseWidth,
                        widthScale: snap.widthScale,
                        aaPadding: screenAA,
                        colorSIMD: SIMD4<Float>(1, 1, 1, 1),
                        strokeID: stroke.id,
                        pointConverter: snap.pageToView
                    )
                    if !verts.isEmpty {
                        liveHighlighterPasses.append((verts, color))
                    }
                } else {
                    let verts = StrokeGeometryBuilder.buildTriangleVertices(
                        samples: stroke.samples,
                        predictedTail: item.predictedTail,
                        translationOffset: stroke.translationOffset,
                        brush: stroke.brush,
                        baseWidth: stroke.baseWidth,
                        widthScale: snap.widthScale,
                        aaPadding: screenAA,
                        colorSIMD: color,
                        strokeID: stroke.id,
                        pointConverter: snap.pageToView
                    )
                    liveOpaqueVerts.append(contentsOf: verts)
                }
            }
        }

        if !liveHighlighterPasses.isEmpty {
            ensureHighlighterMaskTexture(device: device)
        } else {
            highlighterMaskTexture = nil
            maskPixelSize = .zero
        }

        guard let renderPass = currentRenderPassDescriptor,
              let drawable = currentDrawable,
              let commandBuffer = commandQueue.makeCommandBuffer() else {
            return
        }

        // 1. 准备每个可见页的 1024×1024 静态墨迹瓦片（稳态下仅 O(可见瓦片数) 查表）
        var pageTileBatches: [(tiles: [StrokeTilePool.VisibleTileDrawItem], pageToView: (PDFPagePoint) -> CGPoint)] = []
        var totalBlitCount = 0
        for snap in snapshots where !snap.committedStrokes.isEmpty {
            let pixelsPerPagePoint = max(0.5, snap.widthScale * displayScale)
            let sig = StrokeTilePool.computeContentSignature(
                strokes: snap.committedStrokes,
                selectedStrokeIDs: snap.selectedStrokeIDs
            )
            let tiles = tilePool.prepareVisibleTiles(
                pageIndex: snap.pageIndex,
                pageMediaBounds: snap.pageMediaBounds,
                visiblePageRect: snap.visiblePageRect,
                pixelsPerPagePoint: pixelsPerPagePoint,
                committedStrokes: snap.committedStrokes,
                selectedStrokeIDs: snap.selectedStrokeIDs,
                contentSignature: sig,
                paperTexture: paperTexture,
                strokePipeline: strokePipeline,
                maxBlendPipeline: maxBlendPipeline,
                tintedBlitPipeline: tintedBlitPipeline,
                commandBuffer: commandBuffer
            )
            if !tiles.isEmpty {
                pageTileBatches.append((tiles, snap.pageToView))
                totalBlitCount += tiles.count
            }
        }
        tilePool.recordFrameBlitCount(totalBlitCount)

        // 2. 清屏并逐块 blit 静态 1024×1024 瓦片（< 0.3ms）
        renderPass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
        renderPass.colorAttachments[0].loadAction = .clear
        renderPass.colorAttachments[0].storeAction = .store

        if let enc = commandBuffer.makeRenderCommandEncoder(descriptor: renderPass) {
            for batch in pageTileBatches {
                for tile in batch.tiles {
                    StrokeTilePool.encodeTileBlit(
                        tile: tile,
                        viewportSize: viewportSize,
                        pageToView: batch.pageToView,
                        tileBlitPipeline: tileBlitPipeline,
                        encoder: enc
                    )
                }
            }
            enc.endEncoding()
        }

        // 3. 活动荧光笔（若有）走 `.max` 零重叠遮罩 -> Kubelka-Munk 着墨叠加
        if let maskTex = highlighterMaskTexture, !liveHighlighterPasses.isEmpty {
            var maskUniforms = StrokeRenderUniforms(
                viewportSize: viewportSize,
                paperUVScale: StrokeTilePool.defaultPaperUVScale,
                physicalShadingEnabled: 0.0,
                paperFiberStrength: 0.0,
                pad0: 0,
                pad1: 0
            )
            for item in liveHighlighterPasses {
                guard let vBuf = makeBuffer(device: device, vertices: item.verts) else { continue }
                let maskPass = MTLRenderPassDescriptor()
                maskPass.colorAttachments[0].texture = maskTex
                maskPass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
                maskPass.colorAttachments[0].loadAction = .clear
                maskPass.colorAttachments[0].storeAction = .store
                if let enc = commandBuffer.makeRenderCommandEncoder(descriptor: maskPass) {
                    enc.setRenderPipelineState(maxBlendPipeline)
                    enc.setVertexBuffer(vBuf, offset: 0, index: 0)
                    enc.setVertexBytes(&maskUniforms, length: MemoryLayout<StrokeRenderUniforms>.stride, index: 1)
                    enc.setFragmentTexture(paperTexture, index: 0)
                    enc.setFragmentBytes(&maskUniforms, length: MemoryLayout<StrokeRenderUniforms>.stride, index: 0)
                    enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: item.verts.count)
                    enc.endEncoding()
                }

                renderPass.colorAttachments[0].loadAction = .load
                renderPass.colorAttachments[0].storeAction = .store
                if let enc = commandBuffer.makeRenderCommandEncoder(descriptor: renderPass) {
                    enc.setRenderPipelineState(tintedBlitPipeline)
                    enc.setFragmentTexture(maskTex, index: 0)
                    var tint = item.color
                    enc.setFragmentBytes(&tint, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
                    enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6)
                    enc.endEncoding()
                }
            }
        }

        // 4. 活动不透明物理笔迹（仅 1 根笔）直出到最上层
        if !liveOpaqueVerts.isEmpty, let liveBuf = makeBuffer(device: device, vertices: liveOpaqueVerts) {
            renderPass.colorAttachments[0].loadAction = .load
            renderPass.colorAttachments[0].storeAction = .store
            if let enc = commandBuffer.makeRenderCommandEncoder(descriptor: renderPass) {
                var physUniforms = StrokeRenderUniforms(
                    viewportSize: viewportSize,
                    paperUVScale: StrokeTilePool.defaultPaperUVScale,
                    physicalShadingEnabled: 1.0,
                    paperFiberStrength: 1.0,
                    pad0: 0,
                    pad1: 0
                )
                enc.setRenderPipelineState(strokePipeline)
                enc.setVertexBuffer(liveBuf, offset: 0, index: 0)
                enc.setVertexBytes(&physUniforms, length: MemoryLayout<StrokeRenderUniforms>.stride, index: 1)
                enc.setFragmentTexture(paperTexture, index: 0)
                enc.setFragmentBytes(&physUniforms, length: MemoryLayout<StrokeRenderUniforms>.stride, index: 0)
                enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: liveOpaqueVerts.count)
                enc.endEncoding()
            }
        }

        commandBuffer.present(drawable)
        commandBuffer.commit()
    }

    private func drawFallbackEntries(
        _ entries: [RenderStrokeEntry],
        device: MTLDevice,
        commandQueue: MTLCommandQueue,
        strokePipeline: MTLRenderPipelineState,
        maxBlendPipeline: MTLRenderPipelineState,
        tintedBlitPipeline: MTLRenderPipelineState,
        paperTexture: MTLTexture
    ) {
        guard !entries.isEmpty else {
            isHidden = true
            highlighterMaskTexture = nil
            maskPixelSize = .zero
            return
        }

        let viewportSize = SIMD2<Float>(Float(bounds.width), Float(bounds.height))
        let screenAA = Float(1.15 / max(1.0, contentScaleFactor))
        let safeCullRect = bounds.insetBy(dx: -48, dy: -48)

        var opaqueVerts: [StrokeMetalVertex] = []
        var highlighterVerts: [(verts: [StrokeMetalVertex], color: SIMD4<Float>)] = []

        for entry in entries {
            let stroke = entry.stroke
            guard !stroke.samples.isEmpty else { continue }
            let bb = stroke.boundingRect.cgRect
            let p0 = entry.pageToView(PDFPagePoint(x: bb.minX, y: bb.minY))
            let p1 = entry.pageToView(PDFPagePoint(x: bb.maxX, y: bb.minY))
            let p2 = entry.pageToView(PDFPagePoint(x: bb.minX, y: bb.maxY))
            let p3 = entry.pageToView(PDFPagePoint(x: bb.maxX, y: bb.maxY))
            let minX = min(min(p0.x, p1.x), min(p2.x, p3.x))
            let maxX = max(max(p0.x, p1.x), max(p2.x, p3.x))
            let minY = min(min(p0.y, p1.y), min(p2.y, p3.y))
            let maxY = max(max(p0.y, p1.y), max(p2.y, p3.y))
            let pad = max(8.0, stroke.baseWidth * entry.widthScale * 4.5)
            let screenRect = CGRect(x: minX - pad, y: minY - pad, width: (maxX - minX) + pad * 2, height: (maxY - minY) + pad * 2)
            guard screenRect.intersects(safeCullRect) else { continue }

            let baseColor = StrokeGeometryBuilder.simdColor(hex: stroke.hexColor, alpha: stroke.alpha)
            let finalColor = entry.isSelected ? SIMD4<Float>(0.15, 0.45, 0.98, max(0.75, baseColor.w)) : baseColor
            let finalBaseWidth = entry.isSelected ? stroke.baseWidth * 1.2 : stroke.baseWidth

            if stroke.brush == .highlighter {
                let verts = StrokeGeometryBuilder.buildTriangleVertices(
                    samples: stroke.samples,
                    predictedTail: entry.predictedTail,
                    translationOffset: stroke.translationOffset,
                    brush: .highlighter,
                    baseWidth: finalBaseWidth,
                    widthScale: entry.widthScale,
                    aaPadding: screenAA,
                    colorSIMD: SIMD4<Float>(1, 1, 1, 1),
                    strokeID: stroke.id,
                    pointConverter: entry.pageToView
                )
                if !verts.isEmpty { highlighterVerts.append((verts, finalColor)) }
            } else {
                let verts = StrokeGeometryBuilder.buildTriangleVertices(
                    samples: stroke.samples,
                    predictedTail: entry.predictedTail,
                    translationOffset: stroke.translationOffset,
                    brush: stroke.brush,
                    baseWidth: finalBaseWidth,
                    widthScale: entry.widthScale,
                    aaPadding: screenAA,
                    colorSIMD: finalColor,
                    strokeID: stroke.id,
                    pointConverter: entry.pageToView
                )
                opaqueVerts.append(contentsOf: verts)
            }
        }

        if !highlighterVerts.isEmpty {
            ensureHighlighterMaskTexture(device: device)
        } else {
            highlighterMaskTexture = nil
            maskPixelSize = .zero
        }

        guard let renderPass = currentRenderPassDescriptor,
              let drawable = currentDrawable,
              let commandBuffer = commandQueue.makeCommandBuffer() else {
            return
        }

        renderPass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
        renderPass.colorAttachments[0].loadAction = .clear
        renderPass.colorAttachments[0].storeAction = .store
        if let clearEnc = commandBuffer.makeRenderCommandEncoder(descriptor: renderPass) {
            clearEnc.endEncoding()
        }

        if let maskTex = highlighterMaskTexture, !highlighterVerts.isEmpty {
            var maskUniforms = StrokeRenderUniforms(
                viewportSize: viewportSize,
                paperUVScale: StrokeTilePool.defaultPaperUVScale,
                physicalShadingEnabled: 0.0,
                paperFiberStrength: 0.0,
                pad0: 0,
                pad1: 0
            )
            for item in highlighterVerts {
                guard let buf = makeBuffer(device: device, vertices: item.verts) else { continue }
                let maskPass = MTLRenderPassDescriptor()
                maskPass.colorAttachments[0].texture = maskTex
                maskPass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
                maskPass.colorAttachments[0].loadAction = .clear
                maskPass.colorAttachments[0].storeAction = .store
                if let enc = commandBuffer.makeRenderCommandEncoder(descriptor: maskPass) {
                    enc.setRenderPipelineState(maxBlendPipeline)
                    enc.setVertexBuffer(buf, offset: 0, index: 0)
                    enc.setVertexBytes(&maskUniforms, length: MemoryLayout<StrokeRenderUniforms>.stride, index: 1)
                    enc.setFragmentTexture(paperTexture, index: 0)
                    enc.setFragmentBytes(&maskUniforms, length: MemoryLayout<StrokeRenderUniforms>.stride, index: 0)
                    enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: item.verts.count)
                    enc.endEncoding()
                }

                renderPass.colorAttachments[0].loadAction = .load
                renderPass.colorAttachments[0].storeAction = .store
                if let enc = commandBuffer.makeRenderCommandEncoder(descriptor: renderPass) {
                    enc.setRenderPipelineState(tintedBlitPipeline)
                    enc.setFragmentTexture(maskTex, index: 0)
                    var tint = item.color
                    enc.setFragmentBytes(&tint, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
                    enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6)
                    enc.endEncoding()
                }
            }
        }

        if let opaqueBuf = makeBuffer(device: device, vertices: opaqueVerts), !opaqueVerts.isEmpty {
            renderPass.colorAttachments[0].loadAction = .load
            renderPass.colorAttachments[0].storeAction = .store
            if let enc = commandBuffer.makeRenderCommandEncoder(descriptor: renderPass) {
                var physUniforms = StrokeRenderUniforms(
                    viewportSize: viewportSize,
                    paperUVScale: StrokeTilePool.defaultPaperUVScale,
                    physicalShadingEnabled: 1.0,
                    paperFiberStrength: 1.0,
                    pad0: 0,
                    pad1: 0
                )
                enc.setRenderPipelineState(strokePipeline)
                enc.setVertexBuffer(opaqueBuf, offset: 0, index: 0)
                enc.setVertexBytes(&physUniforms, length: MemoryLayout<StrokeRenderUniforms>.stride, index: 1)
                enc.setFragmentTexture(paperTexture, index: 0)
                enc.setFragmentBytes(&physUniforms, length: MemoryLayout<StrokeRenderUniforms>.stride, index: 0)
                enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: opaqueVerts.count)
                enc.endEncoding()
            }
        }

        commandBuffer.present(drawable)
        commandBuffer.commit()
    }

    private func ensureHighlighterMaskTexture(device: MTLDevice) {
        let needSize = CGSize(width: max(1, floor(drawableSize.width)), height: max(1, floor(drawableSize.height)))
        guard highlighterMaskTexture == nil || maskPixelSize != needSize else { return }
        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: colorPixelFormat,
            width: max(1, Int(needSize.width)),
            height: max(1, Int(needSize.height)),
            mipmapped: false
        )
        desc.usage = [.renderTarget, .shaderRead]
        desc.storageMode = .private
        highlighterMaskTexture = device.makeTexture(descriptor: desc)
        maskPixelSize = needSize
    }

    private func makeBuffer(device: MTLDevice, vertices: [StrokeMetalVertex]) -> MTLBuffer? {
        guard !vertices.isEmpty else { return nil }
        let byteCount = vertices.count * MemoryLayout<StrokeMetalVertex>.stride
        return vertices.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return nil }
            return device.makeBuffer(bytes: base, length: byteCount, options: .storageModeShared)
        }
    }

    private static func makePipeline(
        device: MTLDevice,
        library: MTLLibrary,
        vName: String,
        fName: String,
        pixelFormat: MTLPixelFormat,
        blendMax: Bool
    ) -> MTLRenderPipelineState? {
        guard let vfn = library.makeFunction(name: vName),
              let ffn = library.makeFunction(name: fName) else {
            return nil
        }
        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = vfn
        desc.fragmentFunction = ffn
        desc.colorAttachments[0].pixelFormat = pixelFormat
        desc.colorAttachments[0].isBlendingEnabled = true
        if blendMax {
            desc.colorAttachments[0].rgbBlendOperation = .max
            desc.colorAttachments[0].alphaBlendOperation = .max
            desc.colorAttachments[0].sourceRGBBlendFactor = .one
            desc.colorAttachments[0].sourceAlphaBlendFactor = .one
            desc.colorAttachments[0].destinationRGBBlendFactor = .one
            desc.colorAttachments[0].destinationAlphaBlendFactor = .one
        } else {
            desc.colorAttachments[0].rgbBlendOperation = .add
            desc.colorAttachments[0].alphaBlendOperation = .add
            desc.colorAttachments[0].sourceRGBBlendFactor = .one
            desc.colorAttachments[0].sourceAlphaBlendFactor = .one
            desc.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
            desc.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha
        }
        return try? device.makeRenderPipelineState(descriptor: desc)
    }
}
