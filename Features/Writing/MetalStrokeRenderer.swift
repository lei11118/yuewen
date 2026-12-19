import CoreGraphics
import Foundation
import Metal
import MetalKit
import QuartzCore
import StrokeShaderTypes

/// 无压缩纯矢量 Metal 书写渲染器：
/// - 所有已落笔不透明墨迹（中性笔/钢笔/毛笔/铅笔）直出全分辨率 GPU `MTLBuffer` 矢量图元（绝不降采样贴图模糊或压缩变形）；
/// - 荧光笔采用原分辨率孤立 `.max` 混合覆盖遮罩通道 + 统一低透明着墨合成，书写中与落笔后像素零重叠、零跳变。
@MainActor
public final class MetalStrokeRenderer: NSObject, MTKViewDelegate {
    private struct CachedHighlighterPass {
        let buffer: MTLBuffer
        let vertexCount: Int
        let tintColor: SIMD4<Float>
    }

    private let device: MTLDevice?
    private let commandQueue: MTLCommandQueue?
    private let strokePipeline: MTLRenderPipelineState?
    private let maxBlendStrokePipeline: MTLRenderPipelineState?
    private let blitPipeline: MTLRenderPipelineState?
    private let tintedBlitPipeline: MTLRenderPipelineState?

    private var committedOpaqueBuffer: MTLBuffer?
    private var committedOpaqueVertexCount: Int = 0
    private var cachedHighlighterPasses: [CachedHighlighterPass] = []

    private var highlighterMaskTexture: MTLTexture?
    private var highlighterCompositeTexture: MTLTexture?
    private var offscreenMaskPixelSize: CGSize = .zero
    private var committedHighlightDirty: Bool = true
    private var committedCacheDirty: Bool = true
    private var lastCachedOverlaySize: CGSize = .zero

    private var pendingFrameTimesMs: [Double] = []
    private let maxPendingFrameSamples = 120

    public var committedStrokes: [StrokeRecord] = [] {
        didSet {
            if oldValue != committedStrokes {
                committedCacheDirty = true
            }
        }
    }

    public var activeStroke: StrokeRecord?
    public var predictedTail: [TransientPredictedSample] = []
    public var selectedStrokeIDs: Set<UUID> = [] {
        didSet {
            if oldValue != selectedStrokeIDs {
                committedCacheDirty = true
            }
        }
    }
    public var lassoOverlayPoints: [CGPoint] = []
    public var pageMediaBounds: CGRect = CGRect(x: 0, y: 0, width: 612, height: 792) {
        didSet {
            if oldValue != pageMediaBounds {
                committedCacheDirty = true
            }
        }
    }
    public weak var diagnostics: DiagnosticsTracker?

    public var isMetalAvailable: Bool {
        device != nil
            && strokePipeline != nil
            && maxBlendStrokePipeline != nil
            && blitPipeline != nil
            && tintedBlitPipeline != nil
    }

    public init(mtkView: MTKView? = nil) {
        let dev = mtkView?.device ?? MTLCreateSystemDefaultDevice()
        self.device = dev
        self.commandQueue = dev?.makeCommandQueue()

        if let dev, let library = dev.makeDefaultLibrary() {
            let format = mtkView?.colorPixelFormat ?? .bgra8Unorm
            self.strokePipeline = Self.makeStrokePipeline(device: dev, library: library, pixelFormat: format, blendMax: false)
            self.maxBlendStrokePipeline = Self.makeStrokePipeline(device: dev, library: library, pixelFormat: format, blendMax: true)
            self.blitPipeline = Self.makeBlitPipeline(device: dev, library: library, fragmentName: "blitQuadFragmentShader", pixelFormat: format)
            self.tintedBlitPipeline = Self.makeBlitPipeline(device: dev, library: library, fragmentName: "blitTintedLayerFragmentShader", pixelFormat: format)
        } else {
            self.strokePipeline = nil
            self.maxBlendStrokePipeline = nil
            self.blitPipeline = nil
            self.tintedBlitPipeline = nil
        }

        super.init()
    }

    public func invalidateCommittedCache() {
        committedCacheDirty = true
        committedHighlightDirty = true
    }

    public func releaseOffscreenResources() {
        highlighterMaskTexture = nil
        highlighterCompositeTexture = nil
        offscreenMaskPixelSize = .zero
        committedOpaqueBuffer = nil
        committedOpaqueVertexCount = 0
        cachedHighlighterPasses.removeAll()
        committedCacheDirty = true
        committedHighlightDirty = true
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
            highlighterCompositeTexture = nil
            offscreenMaskPixelSize = .zero
            committedHighlightDirty = true
        }
        if view.bounds.size != lastCachedOverlaySize {
            committedCacheDirty = true
        }
    }

    public func draw(in view: MTKView) {
        let frameStart = CFAbsoluteTimeGetCurrent()

        guard let device,
              let commandQueue,
              let strokePipeline,
              let maxBlendStrokePipeline,
              let blitPipeline,
              let tintedBlitPipeline,
              view.bounds.width > 1,
              view.bounds.height > 1 else {
            return
        }

        let drawableSize = view.drawableSize
        guard drawableSize.width >= 1, drawableSize.height >= 1 else { return }

        if view.bounds.size != lastCachedOverlaySize {
            lastCachedOverlaySize = view.bounds.size
            committedCacheDirty = true
        }

        let coordTransform = PageCoordinateTransform(pageMediaBounds: pageMediaBounds, overlayBounds: view.bounds)
        let viewBoundsSize = SIMD2<Float>(Float(view.bounds.width), Float(view.bounds.height))

        let hasCommitted = !committedStrokes.isEmpty
        let hasActiveDrawing = activeStroke != nil || !predictedTail.isEmpty || !lassoOverlayPoints.isEmpty

        if hasCommitted && committedCacheDirty {
            rebuildCommittedVectorCaches(device: device, coordTransform: coordTransform)
            committedCacheDirty = false
            committedHighlightDirty = true
        } else if !hasCommitted {
            committedOpaqueBuffer = nil
            committedOpaqueVertexCount = 0
            cachedHighlighterPasses.removeAll()
            committedCacheDirty = false
            committedHighlightDirty = false
        }

        let hasCommittedHighlighters = !cachedHighlighterPasses.isEmpty
        let isActiveHighlighter = (activeStroke?.brush == .highlighter)
        let needsMaskTextures = hasCommittedHighlighters || isActiveHighlighter

        if needsMaskTextures {
            let maskSize = Self.clampedOffscreenSize(for: drawableSize)
            if highlighterMaskTexture == nil || highlighterCompositeTexture == nil || offscreenMaskPixelSize != maskSize {
                highlighterMaskTexture = Self.makeOffscreenTexture(device: device, size: maskSize, pixelFormat: view.colorPixelFormat)
                highlighterCompositeTexture = hasCommittedHighlighters
                    ? Self.makeOffscreenTexture(device: device, size: maskSize, pixelFormat: view.colorPixelFormat)
                    : nil
                offscreenMaskPixelSize = maskSize
                committedHighlightDirty = true
            } else if hasCommittedHighlighters && highlighterCompositeTexture == nil {
                highlighterCompositeTexture = Self.makeOffscreenTexture(device: device, size: maskSize, pixelFormat: view.colorPixelFormat)
                committedHighlightDirty = true
            } else if !hasCommittedHighlighters {
                highlighterCompositeTexture = nil
            }
        } else {
            highlighterMaskTexture = nil
            highlighterCompositeTexture = nil
            offscreenMaskPixelSize = .zero
            committedHighlightDirty = false
        }

        // 先在 CPU 侧构建前景顶点，再尽可能晚地申请 currentDrawable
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
                colorSIMD: buildColor,
                pointConverter: { coordTransform.toOverlayPoint($0).cgPoint }
            )
        }
        let lassoVerts = lassoOverlayPoints.count >= 2 ? buildLassoLineVertices(points: lassoOverlayPoints) : []

        guard let renderPass = view.currentRenderPassDescriptor,
              let drawable = view.currentDrawable,
              let commandBuffer = commandQueue.makeCommandBuffer() else {
            return
        }

        // 1. 仅在已提交荧光笔或分辨率变更时重建孤立荧光笔叠加纹理
        if hasCommittedHighlighters, committedHighlightDirty,
           let maskTex = highlighterMaskTexture,
           let compTex = highlighterCompositeTexture {
            rebuildCommittedHighlighterComposite(
                maskTexture: maskTex,
                compositeTexture: compTex,
                viewportSize: viewBoundsSize,
                maxBlendPipeline: maxBlendStrokePipeline,
                tintedBlitPipeline: tintedBlitPipeline,
                commandBuffer: commandBuffer
            )
            committedHighlightDirty = false
        }

        // 2. 若当前正用荧光笔实时书写，先用 `.max` 隔离渲染进 maskTexture 消除内部锯齿折痕重叠
        if isActiveHighlighter, !activeVertices.isEmpty, let maskTex = highlighterMaskTexture {
            renderHighlighterMaskPass(
                maskTexture: maskTex,
                viewportSize: viewBoundsSize,
                pipeline: maxBlendStrokePipeline,
                commandBuffer: commandBuffer
            ) { encoder in
                drawVertices(activeVertices, viewportSize: viewBoundsSize, pipeline: maxBlendStrokePipeline, encoder: encoder)
            }
        }

        // 3. 主屏幕通道（原生屏分辨率零压缩直出：荧光笔在底层，矢量墨迹直出在上方）
        renderPass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
        renderPass.colorAttachments[0].loadAction = .clear
        renderPass.colorAttachments[0].storeAction = .store

        if let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: renderPass) {
            if hasCommittedHighlighters, let compTex = highlighterCompositeTexture {
                encoder.setRenderPipelineState(blitPipeline)
                encoder.setFragmentTexture(compTex, index: 0)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6)
            }

            if isActiveHighlighter, !activeVertices.isEmpty, let maskTex = highlighterMaskTexture {
                encoder.setRenderPipelineState(tintedBlitPipeline)
                encoder.setFragmentTexture(maskTex, index: 0)
                var tint = activeColorSIMD
                encoder.setFragmentBytes(&tint, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6)
            }

            if let opaqueBuf = committedOpaqueBuffer, committedOpaqueVertexCount > 0 {
                drawBuffer(
                    opaqueBuf,
                    vertexCount: committedOpaqueVertexCount,
                    viewportSize: viewBoundsSize,
                    pipeline: strokePipeline,
                    encoder: encoder
                )
            }

            if !isActiveHighlighter, !activeVertices.isEmpty {
                drawVertices(activeVertices, viewportSize: viewBoundsSize, pipeline: strokePipeline, encoder: encoder)
            }

            if !lassoVerts.isEmpty {
                drawVertices(lassoVerts, viewportSize: viewBoundsSize, pipeline: strokePipeline, encoder: encoder)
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

    // MARK: - Private Metal Helpers

    private func rebuildCommittedVectorCaches(device: MTLDevice, coordTransform: PageCoordinateTransform) {
        var opaqueVerts: [StrokeMetalVertex] = []
        var hlPasses: [CachedHighlighterPass] = []

        for stroke in committedStrokes {
            let isSelected = selectedStrokeIDs.contains(stroke.id)
            let baseColor = StrokeGeometryBuilder.simdColor(hex: stroke.hexColor, alpha: stroke.alpha)
            let finalColor = isSelected ? SIMD4<Float>(0.15, 0.45, 0.98, max(0.75, baseColor.w)) : baseColor
            let finalWidth = isSelected ? stroke.baseWidth * 1.2 : stroke.baseWidth

            if stroke.brush == .highlighter {
                let maskVerts = StrokeGeometryBuilder.buildTriangleVertices(
                    samples: stroke.samples,
                    predictedTail: [],
                    translationOffset: stroke.translationOffset,
                    brush: .highlighter,
                    baseWidth: finalWidth,
                    colorSIMD: SIMD4<Float>(1, 1, 1, 1),
                    pointConverter: { coordTransform.toOverlayPoint($0).cgPoint }
                )
                if let buf = Self.makeVertexBuffer(device: device, vertices: maskVerts) {
                    hlPasses.append(CachedHighlighterPass(buffer: buf, vertexCount: maskVerts.count, tintColor: finalColor))
                }
            } else {
                let verts = StrokeGeometryBuilder.buildTriangleVertices(
                    samples: stroke.samples,
                    predictedTail: [],
                    translationOffset: stroke.translationOffset,
                    brush: stroke.brush,
                    baseWidth: finalWidth,
                    colorSIMD: finalColor,
                    pointConverter: { coordTransform.toOverlayPoint($0).cgPoint }
                )
                opaqueVerts.append(contentsOf: verts)
            }
        }

        committedOpaqueBuffer = Self.makeVertexBuffer(device: device, vertices: opaqueVerts)
        committedOpaqueVertexCount = opaqueVerts.count
        cachedHighlighterPasses = hlPasses
    }

    private func rebuildCommittedHighlighterComposite(
        maskTexture: MTLTexture,
        compositeTexture: MTLTexture,
        viewportSize: SIMD2<Float>,
        maxBlendPipeline: MTLRenderPipelineState,
        tintedBlitPipeline: MTLRenderPipelineState,
        commandBuffer: MTLCommandBuffer
    ) {
        for (idx, hl) in cachedHighlighterPasses.enumerated() {
            renderHighlighterMaskPass(
                maskTexture: maskTexture,
                viewportSize: viewportSize,
                pipeline: maxBlendPipeline,
                commandBuffer: commandBuffer
            ) { encoder in
                drawBuffer(hl.buffer, vertexCount: hl.vertexCount, viewportSize: viewportSize, pipeline: maxBlendPipeline, encoder: encoder)
            }

            let blitPass = MTLRenderPassDescriptor()
            blitPass.colorAttachments[0].texture = compositeTexture
            blitPass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
            blitPass.colorAttachments[0].loadAction = idx == 0 ? .clear : .load
            blitPass.colorAttachments[0].storeAction = .store
            if let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: blitPass) {
                encoder.setRenderPipelineState(tintedBlitPipeline)
                encoder.setFragmentTexture(maskTexture, index: 0)
                var tint = hl.tintColor
                encoder.setFragmentBytes(&tint, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6)
                encoder.endEncoding()
            }
        }
    }

    private func renderHighlighterMaskPass(
        maskTexture: MTLTexture,
        viewportSize: SIMD2<Float>,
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
            _ = (viewportSize, pipeline)
            drawContent(encoder)
            encoder.endEncoding()
        }
    }

    private func drawBuffer(
        _ buffer: MTLBuffer,
        vertexCount: Int,
        viewportSize: SIMD2<Float>,
        pipeline: MTLRenderPipelineState,
        encoder: MTLRenderCommandEncoder
    ) {
        guard vertexCount > 0 else { return }
        encoder.setRenderPipelineState(pipeline)
        var uniforms = viewportSize
        encoder.setVertexBuffer(buffer, offset: 0, index: 0)
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<SIMD2<Float>>.stride, index: 1)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: vertexCount)
    }

    private static func makeVertexBuffer(device: MTLDevice, vertices: [StrokeMetalVertex]) -> MTLBuffer? {
        guard !vertices.isEmpty else { return nil }
        let byteCount = vertices.count * MemoryLayout<StrokeMetalVertex>.stride
        return vertices.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return nil }
            return device.makeBuffer(bytes: base, length: byteCount, options: .storageModeShared)
        }
    }

    private func drawVertices(
        _ vertices: [StrokeMetalVertex],
        viewportSize: SIMD2<Float>,
        pipeline: MTLRenderPipelineState,
        encoder: MTLRenderCommandEncoder
    ) {
        guard !vertices.isEmpty else { return }
        encoder.setRenderPipelineState(pipeline)
        var uniforms = viewportSize
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<SIMD2<Float>>.stride, index: 1)

        // 分块发送防止大笔迹超出 4KB setVertexBytes 上限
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
            let v0 = StrokeMetalVertex(position: pa + SIMD2(nx, ny), color: color, localCoord: SIMD2(0, -aaOuter), halfWidth: halfW)
            let v1 = StrokeMetalVertex(position: pa - SIMD2(nx, ny), color: color, localCoord: SIMD2(0, aaOuter), halfWidth: halfW)
            let v2 = StrokeMetalVertex(position: pb + SIMD2(nx, ny), color: color, localCoord: SIMD2(0, -aaOuter), halfWidth: halfW)
            let v3 = StrokeMetalVertex(position: pb - SIMD2(nx, ny), color: color, localCoord: SIMD2(0, aaOuter), halfWidth: halfW)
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
        fragmentName: String,
        pixelFormat: MTLPixelFormat
    ) -> MTLRenderPipelineState? {
        guard let vfn = library.makeFunction(name: "blitQuadVertexShader"),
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

/// 视口原生物理像素分辨率纯矢量墨迹视图：
/// - 始终锁定物理屏幕 1:1 分辨率（绝不随 PDF 放大而拉伸模糊或压缩），固定 ~22MB 显存上限兼容 1×~50× 任意倍率缩放；
/// - 书写中实时态与抬笔提交态共用完全一致的 GPU 矢量三角网及荧光笔 `.max` 零重叠遮罩管线。
@MainActor
public final class ViewportVectorInkView: MTKView, MTKViewDelegate {
    public struct RenderStrokeEntry {
        public let stroke: StrokeRecord
        public let isSelected: Bool
        public let widthScale: CGFloat
        public let pageToView: (PDFPagePoint) -> CGPoint

        public init(
            stroke: StrokeRecord,
            isSelected: Bool,
            widthScale: CGFloat,
            pageToView: @escaping (PDFPagePoint) -> CGPoint
        ) {
            self.stroke = stroke
            self.isSelected = isSelected
            self.widthScale = widthScale
            self.pageToView = pageToView
        }
    }

    public var frameEntriesProvider: (() -> [RenderStrokeEntry])?

    private let metalDevice: MTLDevice?
    private let commandQueue: MTLCommandQueue?
    private let strokePipeline: MTLRenderPipelineState?
    private let maxBlendPipeline: MTLRenderPipelineState?
    private let tintedBlitPipeline: MTLRenderPipelineState?
    private var highlighterMaskTexture: MTLTexture?
    private var maskPixelSize: CGSize = .zero

    public var isMetalReady: Bool {
        metalDevice != nil && commandQueue != nil && strokePipeline != nil && maxBlendPipeline != nil && tintedBlitPipeline != nil
    }

    public init(frame: CGRect = .zero) {
        let dev = MTLCreateSystemDefaultDevice()
        self.metalDevice = dev
        self.commandQueue = dev?.makeCommandQueue()

        if let dev, let library = dev.makeDefaultLibrary() {
            let format: MTLPixelFormat = .bgra8Unorm
            self.strokePipeline = Self.makePipeline(device: dev, library: library, vName: "strokeVertexShader", fName: "strokeFragmentShader", pixelFormat: format, blendMax: false)
            self.maxBlendPipeline = Self.makePipeline(device: dev, library: library, vName: "strokeVertexShader", fName: "strokeFragmentShader", pixelFormat: format, blendMax: true)
            self.tintedBlitPipeline = Self.makePipeline(device: dev, library: library, vName: "blitQuadVertexShader", fName: "blitTintedLayerFragmentShader", pixelFormat: format, blendMax: false)
        } else {
            self.strokePipeline = nil
            self.maxBlendPipeline = nil
            self.tintedBlitPipeline = nil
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
              let tintedBlitPipeline,
              bounds.width > 1,
              bounds.height > 1,
              drawableSize.width >= 1,
              drawableSize.height >= 1 else {
            return
        }

        let entries = frameEntriesProvider?() ?? []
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

            // 视口快速裁剪：完全在屏幕外的笔迹直接跳过三角剖分
            let bb = stroke.boundingRect.cgRect
            let p0 = entry.pageToView(PDFPagePoint(x: bb.minX, y: bb.minY))
            let p1 = entry.pageToView(PDFPagePoint(x: bb.maxX, y: bb.minY))
            let p2 = entry.pageToView(PDFPagePoint(x: bb.minX, y: bb.maxY))
            let p3 = entry.pageToView(PDFPagePoint(x: bb.maxX, y: bb.maxY))
            let minX: CGFloat = min(min(p0.x, p1.x), min(p2.x, p3.x))
            let maxX: CGFloat = max(max(p0.x, p1.x), max(p2.x, p3.x))
            let minY: CGFloat = min(min(p0.y, p1.y), min(p2.y, p3.y))
            let maxY: CGFloat = max(max(p0.y, p1.y), max(p2.y, p3.y))
            let pad: CGFloat = max(8.0, stroke.baseWidth * entry.widthScale * 4.5)
            let screenRect = CGRect(
                x: minX - pad,
                y: minY - pad,
                width: (maxX - minX) + pad * 2.0,
                height: (maxY - minY) + pad * 2.0
            )
            guard screenRect.intersects(safeCullRect) else { continue }

            let baseColor = StrokeGeometryBuilder.simdColor(hex: stroke.hexColor, alpha: stroke.alpha)
            let finalColor = entry.isSelected ? SIMD4<Float>(0.15, 0.45, 0.98, max(0.75, baseColor.w)) : baseColor
            let finalBaseWidth = entry.isSelected ? stroke.baseWidth * 1.2 : stroke.baseWidth

            if stroke.brush == .highlighter {
                let verts = StrokeGeometryBuilder.buildTriangleVertices(
                    samples: stroke.samples,
                    predictedTail: [],
                    translationOffset: stroke.translationOffset,
                    brush: .highlighter,
                    baseWidth: finalBaseWidth,
                    widthScale: entry.widthScale,
                    aaPadding: screenAA,
                    colorSIMD: SIMD4<Float>(1, 1, 1, 1),
                    pointConverter: entry.pageToView
                )
                if !verts.isEmpty {
                    highlighterVerts.append((verts, finalColor))
                }
            } else {
                let verts = StrokeGeometryBuilder.buildTriangleVertices(
                    samples: stroke.samples,
                    predictedTail: [],
                    translationOffset: stroke.translationOffset,
                    brush: stroke.brush,
                    baseWidth: finalBaseWidth,
                    widthScale: entry.widthScale,
                    aaPadding: screenAA,
                    colorSIMD: finalColor,
                    pointConverter: entry.pageToView
                )
                opaqueVerts.append(contentsOf: verts)
            }
        }

        if opaqueVerts.isEmpty && highlighterVerts.isEmpty {
            if let renderPass = currentRenderPassDescriptor,
               let drawable = currentDrawable,
               let cmd = commandQueue.makeCommandBuffer() {
                renderPass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
                renderPass.colorAttachments[0].loadAction = .clear
                renderPass.colorAttachments[0].storeAction = .store
                if let enc = cmd.makeRenderCommandEncoder(descriptor: renderPass) {
                    enc.endEncoding()
                }
                cmd.present(drawable)
                cmd.commit()
            }
            return
        }

        if !highlighterVerts.isEmpty {
            let needSize = CGSize(width: max(1, floor(drawableSize.width)), height: max(1, floor(drawableSize.height)))
            if highlighterMaskTexture == nil || maskPixelSize != needSize {
                let desc = MTLTextureDescriptor.texture2DDescriptor(
                    pixelFormat: colorPixelFormat,
                    width: max(1, Int(needSize.width)),
                    height: max(1, Int(needSize.height)),
                    mipmapped: false
                )
                desc.usage = [.renderTarget, .shaderRead]
                desc.storageMode = .private
                highlighterMaskTexture = metalDevice.makeTexture(descriptor: desc)
                maskPixelSize = needSize
            }
        } else {
            highlighterMaskTexture = nil
            maskPixelSize = .zero
        }

        guard let renderPass = currentRenderPassDescriptor,
              let drawable = currentDrawable,
              let commandBuffer = commandQueue.makeCommandBuffer() else {
            return
        }

        // 1. 先逐笔以 `.max` 写入全屏原生分辨率遮罩通道并统一着墨叠加，保持荧光笔零重叠
        var preparedHighlightPasses: [(buffer: MTLBuffer, count: Int, color: SIMD4<Float>)] = []
        if let maskTex = highlighterMaskTexture {
            for item in highlighterVerts {
                let byteCount = item.verts.count * MemoryLayout<StrokeMetalVertex>.stride
                let buf = item.verts.withUnsafeBytes { raw -> MTLBuffer? in
                    guard let base = raw.baseAddress else { return nil }
                    return metalDevice.makeBuffer(bytes: base, length: byteCount, options: .storageModeShared)
                }
                if let buf {
                    preparedHighlightPasses.append((buf, item.verts.count, item.color))
                }
                _ = maskTex
            }
        }

        let opaqueBuffer: MTLBuffer? = {
            guard !opaqueVerts.isEmpty else { return nil }
            let byteCount = opaqueVerts.count * MemoryLayout<StrokeMetalVertex>.stride
            return opaqueVerts.withUnsafeBytes { raw in
                guard let base = raw.baseAddress else { return nil }
                return metalDevice.makeBuffer(bytes: base, length: byteCount, options: .storageModeShared)
            }
        }()

        // 若包含荧光笔，先将主通道清屏，再逐笔渲染遮罩并 tinted blit（避免荧光笔彼此破坏或内部折痕叠黑）
        if let maskTex = highlighterMaskTexture, !preparedHighlightPasses.isEmpty {
            renderPass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
            renderPass.colorAttachments[0].loadAction = .clear
            renderPass.colorAttachments[0].storeAction = .store
            if let clearEnc = commandBuffer.makeRenderCommandEncoder(descriptor: renderPass) {
                clearEnc.endEncoding()
            }

            for pass in preparedHighlightPasses {
                let maskPass = MTLRenderPassDescriptor()
                maskPass.colorAttachments[0].texture = maskTex
                maskPass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
                maskPass.colorAttachments[0].loadAction = .clear
                maskPass.colorAttachments[0].storeAction = .store
                if let enc = commandBuffer.makeRenderCommandEncoder(descriptor: maskPass) {
                    enc.setRenderPipelineState(maxBlendPipeline)
                    var vp = viewportSize
                    enc.setVertexBuffer(pass.buffer, offset: 0, index: 0)
                    enc.setVertexBytes(&vp, length: MemoryLayout<SIMD2<Float>>.stride, index: 1)
                    enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: pass.count)
                    enc.endEncoding()
                }

                renderPass.colorAttachments[0].loadAction = .load
                renderPass.colorAttachments[0].storeAction = .store
                if let enc = commandBuffer.makeRenderCommandEncoder(descriptor: renderPass) {
                    enc.setRenderPipelineState(tintedBlitPipeline)
                    enc.setFragmentTexture(maskTex, index: 0)
                    var tint = pass.color
                    enc.setFragmentBytes(&tint, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
                    enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6)
                    enc.endEncoding()
                }
            }

            renderPass.colorAttachments[0].loadAction = .load
            renderPass.colorAttachments[0].storeAction = .store
        } else {
            renderPass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
            renderPass.colorAttachments[0].loadAction = .clear
            renderPass.colorAttachments[0].storeAction = .store
        }

        if let opaqueBuffer, !opaqueVerts.isEmpty,
           let enc = commandBuffer.makeRenderCommandEncoder(descriptor: renderPass) {
            enc.setRenderPipelineState(strokePipeline)
            var vp = viewportSize
            enc.setVertexBuffer(opaqueBuffer, offset: 0, index: 0)
            enc.setVertexBytes(&vp, length: MemoryLayout<SIMD2<Float>>.stride, index: 1)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: opaqueVerts.count)
            enc.endEncoding()
        }

        commandBuffer.present(drawable)
        commandBuffer.commit()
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
