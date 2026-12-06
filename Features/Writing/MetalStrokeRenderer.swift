import CoreGraphics
import Foundation
import Metal
import MetalKit
import QuartzCore
import StrokeShaderTypes

/// 双层增量 Metal 书写渲染器：已落笔轨迹缓存于离屏 MTLTexture，当前手写与预测点仅重绘前景层，
/// 避免画布累积上千笔迹后每帧重画全部顶点导致掉帧（ADR-004）。
@MainActor
public final class MetalStrokeRenderer: NSObject, MTKViewDelegate {
    private let device: MTLDevice?
    private let commandQueue: MTLCommandQueue?
    private let strokePipeline: MTLRenderPipelineState?
    private let blitPipeline: MTLRenderPipelineState?

    private var committedTexture: MTLTexture?
    private var committedTexturePixelSize: CGSize = .zero
    private var committedCacheDirty: Bool = true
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
        device != nil && strokePipeline != nil && blitPipeline != nil
    }

    public init(mtkView: MTKView? = nil) {
        let dev = mtkView?.device ?? MTLCreateSystemDefaultDevice()
        self.device = dev
        self.commandQueue = dev?.makeCommandQueue()

        if let dev, let library = dev.makeDefaultLibrary() {
            self.strokePipeline = Self.makeStrokePipeline(device: dev, library: library, pixelFormat: mtkView?.colorPixelFormat ?? .bgra8Unorm)
            self.blitPipeline = Self.makeBlitPipeline(device: dev, library: library, pixelFormat: mtkView?.colorPixelFormat ?? .bgra8Unorm)
        } else {
            self.strokePipeline = nil
            self.blitPipeline = nil
        }

        super.init()
    }

    public func invalidateCommittedCache() {
        committedCacheDirty = true
    }

    public func releaseOffscreenResources() {
        committedTexture = nil
        committedTexturePixelSize = .zero
        committedCacheDirty = true
    }

    public func flushDiagnostics() {
        guard !pendingFrameTimesMs.isEmpty else { return }
        let batch = pendingFrameTimesMs
        pendingFrameTimesMs.removeAll(keepingCapacity: true)
        diagnostics?.recordFrameTimeBatch(batch)
    }

    public func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        let normalized = Self.clampedOffscreenSize(for: size)
        if normalized != committedTexturePixelSize {
            committedTexture = nil
            committedTexturePixelSize = .zero
            committedCacheDirty = true
        }
    }

    public func draw(in view: MTKView) {
        let frameStart = CFAbsoluteTimeGetCurrent()

        guard let device,
              let commandQueue,
              let strokePipeline,
              let blitPipeline,
              view.bounds.width > 1,
              view.bounds.height > 1 else {
            return
        }

        let drawableSize = view.drawableSize
        guard drawableSize.width >= 1, drawableSize.height >= 1 else { return }

        let coordTransform = PageCoordinateTransform(pageMediaBounds: pageMediaBounds, overlayBounds: view.bounds)
        let viewBoundsSize = SIMD2<Float>(Float(view.bounds.width), Float(view.bounds.height))

        let hasCommitted = !committedStrokes.isEmpty
        let hasActiveDrawing = activeStroke != nil || !predictedTail.isEmpty || !lassoOverlayPoints.isEmpty

        if hasCommitted {
            let offscreenSize = Self.clampedOffscreenSize(for: drawableSize)
            if committedTexture == nil || committedTexturePixelSize != offscreenSize {
                committedTexture = Self.makeOffscreenTexture(device: device, size: offscreenSize, pixelFormat: view.colorPixelFormat)
                committedTexturePixelSize = offscreenSize
                committedCacheDirty = true
            }
        } else {
            committedTexture = nil
            committedTexturePixelSize = .zero
            committedCacheDirty = false
        }

        // 先在 CPU 侧构建前景顶点，再尽可能晚地申请 currentDrawable，缩短信号量持有窗口
        var activeVertices: [StrokeMetalVertex] = []
        if let active = activeStroke {
            let color = StrokeGeometryBuilder.simdColor(hex: active.hexColor, alpha: active.alpha)
            activeVertices = StrokeGeometryBuilder.buildTriangleVertices(
                samples: active.samples,
                predictedTail: predictedTail,
                translationOffset: active.translationOffset,
                brush: active.brush,
                baseWidth: active.baseWidth,
                colorSIMD: color,
                pointConverter: { coordTransform.toOverlayPoint($0).cgPoint }
            )
        }
        let lassoVerts = lassoOverlayPoints.count >= 2 ? buildLassoLineVertices(points: lassoOverlayPoints) : []

        guard let renderPass = view.currentRenderPassDescriptor,
              let drawable = view.currentDrawable,
              let commandBuffer = commandQueue.makeCommandBuffer() else {
            return
        }

        // 1. 仅在已提交笔迹发生变化或尺寸变化时重建离线纹理
        if hasCommitted, committedCacheDirty, let committedTexture {
            rebuildCommittedTexture(
                texture: committedTexture,
                viewportSize: viewBoundsSize,
                coordTransform: coordTransform,
                strokePipeline: strokePipeline,
                commandBuffer: commandBuffer
            )
            committedCacheDirty = false
        }

        // 2. 主屏幕通道：Blit 离线缓存 + 仅渲染活动一笔与预测点
        renderPass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
        renderPass.colorAttachments[0].loadAction = .clear
        renderPass.colorAttachments[0].storeAction = .store

        if let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: renderPass) {
            if let committedTexture {
                encoder.setRenderPipelineState(blitPipeline)
                encoder.setFragmentTexture(committedTexture, index: 0)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6)
            }

            if !activeVertices.isEmpty {
                drawVertices(activeVertices, viewportSize: viewBoundsSize, pipeline: strokePipeline, encoder: encoder)
            }

            if !lassoVerts.isEmpty {
                drawVertices(lassoVerts, viewportSize: viewBoundsSize, pipeline: strokePipeline, encoder: encoder)
            }

            encoder.endEncoding()
        }

        commandBuffer.present(drawable)
        commandBuffer.commit()

        // 仅记录主动手写期间帧耗时并暂存，避免在 draw(in:) / updateUIView 中触发 @Observable 重绘死循环
        if hasActiveDrawing {
            let elapsedMs = (CFAbsoluteTimeGetCurrent() - frameStart) * 1000.0
            pendingFrameTimesMs.append(elapsedMs)
            if pendingFrameTimesMs.count > maxPendingFrameSamples {
                pendingFrameTimesMs.removeFirst(pendingFrameTimesMs.count - maxPendingFrameSamples)
            }
        }
    }

    // MARK: - Private Metal Helpers

    private func rebuildCommittedTexture(
        texture: MTLTexture,
        viewportSize: SIMD2<Float>,
        coordTransform: PageCoordinateTransform,
        strokePipeline: MTLRenderPipelineState,
        commandBuffer: MTLCommandBuffer
    ) {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store

        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { return }

        var allVertices: [StrokeMetalVertex] = []
        for stroke in committedStrokes {
            let isSelected = selectedStrokeIDs.contains(stroke.id)
            let baseColor = StrokeGeometryBuilder.simdColor(hex: stroke.hexColor, alpha: stroke.alpha)
            let finalColor = isSelected ? SIMD4<Float>(0.15, 0.45, 0.98, max(0.75, baseColor.w)) : baseColor
            let verts = StrokeGeometryBuilder.buildTriangleVertices(
                samples: stroke.samples,
                predictedTail: [],
                translationOffset: stroke.translationOffset,
                brush: stroke.brush,
                baseWidth: isSelected ? stroke.baseWidth * 1.2 : stroke.baseWidth,
                colorSIMD: finalColor,
                pointConverter: { coordTransform.toOverlayPoint($0).cgPoint }
            )
            allVertices.append(contentsOf: verts)
        }

        drawVertices(allVertices, viewportSize: viewportSize, pipeline: strokePipeline, encoder: encoder)
        encoder.endEncoding()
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
        let maxDim: CGFloat = 4096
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

    private static func makeStrokePipeline(device: MTLDevice, library: MTLLibrary, pixelFormat: MTLPixelFormat) -> MTLRenderPipelineState? {
        guard let vfn = library.makeFunction(name: "strokeVertexShader"),
              let ffn = library.makeFunction(name: "strokeFragmentShader") else {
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

    private static func makeBlitPipeline(device: MTLDevice, library: MTLLibrary, pixelFormat: MTLPixelFormat) -> MTLRenderPipelineState? {
        guard let vfn = library.makeFunction(name: "blitQuadVertexShader"),
              let ffn = library.makeFunction(name: "blitQuadFragmentShader") else {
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
