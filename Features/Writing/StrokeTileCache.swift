import CoreGraphics
import Foundation
import Metal
import StrokeShaderTypes

/// 静态墨迹 1024×1024 离屏瓦片池（M3「瓦片烘焙 + 物理着纸」双路径核心）：
/// - 每页划分为固定 `1024×1024` 像素瓦片网格，仅分配与缓存当前视口可见瓦片（LRU 淘汰，严格封顶显存）；
/// - 瓦片烘焙与活动笔画共用完全一致的物理纸纤维/飞白/渗化/Kubelka-Munk 着色器及荧光笔 `.max` 零重叠遮罩；
/// - 当页面缩放倍率相对已烘焙分辨率变化超过 `1.5×` 时，继续平滑展示旧瓦片并在后台异步预构建顶点后重烘替换，零闪烁零掉帧；
/// - 正常 120Hz 书写期间，无论页面已存在 500 笔还是 2,000 笔，每帧背景墨迹恒定退化为可见瓦片的单次 `blitQuad`（`< 0.3ms`）。
@MainActor
public final class StrokeTilePool {
    public nonisolated static let tilePixelSize: Int = 1024
    public nonisolated static let rebakeScaleRatioThreshold: CGFloat = 1.5
    public nonisolated static let defaultMaxCachedTiles: Int = 24
    public nonisolated static let defaultPaperUVScale = SIMD2<Float>(1.0 / 128.0, 1.0 / 128.0)

    public struct TileCoord: Hashable, Sendable {
        public let pageIndex: Int
        public let spanBucket: Int
        public let col: Int
        public let row: Int

        public init(pageIndex: Int, spanBucket: Int = 512, col: Int, row: Int) {
            self.pageIndex = pageIndex
            self.spanBucket = spanBucket
            self.col = col
            self.row = row
        }
    }

    public struct VisibleTileDrawItem {
        public let coord: TileCoord
        public let texture: MTLTexture
        public let pageRect: CGRect
        public let bakedPixelsPerPagePoint: CGFloat
    }

    private struct BakedTileEntry {
        let coord: TileCoord
        let texture: MTLTexture
        let pageRect: CGRect
        let bakedPixelsPerPagePoint: CGFloat
        let contentSignature: Int
        var lastUsedFrame: UInt64
    }

    private struct PendingAsyncBakePayload: Sendable {
        let coord: TileCoord
        let pageRect: CGRect
        let targetPixelsPerPagePoint: CGFloat
        let contentSignature: Int
        let opaqueVertices: [StrokeMetalVertex]
        let highlighterPasses: [HighlighterBakePass]
    }

    private struct HighlighterBakePass: Sendable {
        let vertices: [StrokeMetalVertex]
        let tintColor: SIMD4<Float>
    }

    private let device: MTLDevice
    private let pixelFormat: MTLPixelFormat
    private let maxCachedTiles: Int
    private let bakeQueue = DispatchQueue(label: "com.yuewen.writing.tileBake", qos: .userInitiated)

    private var tiles: [TileCoord: BakedTileEntry] = [:]
    private var reusableTextures: [MTLTexture] = []
    private var scratchHighlighterMaskTexture: MTLTexture?
    private var frameCounter: UInt64 = 0

    // 后台异步重烘队列（主线程仅消费已完成顶点并执行轻量 GPU 烘焙）
    private var inFlightRebakeKeys: Set<TileCoord> = []
    private var readyAsyncPayloads: [TileCoord: PendingAsyncBakePayload] = [:]

    /// 后台异步重烘完成后回调宿主触发单帧刷新。
    public var onAsyncTileReady: (() -> Void)?

    public private(set) var lastStaticBlitCount: Int = 0
    public private(set) var asyncRebakeScheduledCount: Int = 0
    public private(set) var completedAsyncRebakeCount: Int = 0
    public private(set) var synchronousBakeCount: Int = 0

    public var cachedTileCount: Int { tiles.count }

    public var hasPendingAsyncRebakes: Bool {
        !inFlightRebakeKeys.isEmpty || !readyAsyncPayloads.isEmpty
    }

    public var estimatedVRAMBytes: Int {
        let tileBytes = Self.tilePixelSize * Self.tilePixelSize * 4
        let maskBytes = scratchHighlighterMaskTexture == nil ? 0 : tileBytes
        return (tiles.count + reusableTextures.count) * tileBytes + maskBytes
    }

    public init(
        device: MTLDevice,
        pixelFormat: MTLPixelFormat = .bgra8Unorm,
        maxCachedTiles: Int = StrokeTilePool.defaultMaxCachedTiles
    ) {
        self.device = device
        self.pixelFormat = pixelFormat
        self.maxCachedTiles = max(4, maxCachedTiles)
    }

    /// 判断当前像素密度相对已烘焙分辨率是否超出 `1.5×` 重烘阈值。
    public static func needsZoomRebake(currentPixelsPerPagePoint: CGFloat, bakedPixelsPerPagePoint: CGFloat) -> Bool {
        guard currentPixelsPerPagePoint > 0.05, bakedPixelsPerPagePoint > 0.05 else { return false }
        let ratio = currentPixelsPerPagePoint / bakedPixelsPerPagePoint
        return ratio > rebakeScaleRatioThreshold || ratio < (1.0 / rebakeScaleRatioThreshold)
    }

    public func invalidateAll() {
        for entry in tiles.values {
            recycleTexture(entry.texture)
        }
        tiles.removeAll(keepingCapacity: true)
        readyAsyncPayloads.removeAll()
        inFlightRebakeKeys.removeAll()
    }

    public func invalidatePage(_ pageIndex: Int) {
        let keys = tiles.keys.filter { $0.pageIndex == pageIndex }
        for k in keys {
            if let removed = tiles.removeValue(forKey: k) {
                recycleTexture(removed.texture)
            }
            readyAsyncPayloads.removeValue(forKey: k)
            inFlightRebakeKeys.remove(k)
        }
    }

    public func releaseAllGPUResources() {
        tiles.removeAll(keepingCapacity: false)
        reusableTextures.removeAll(keepingCapacity: false)
        scratchHighlighterMaskTexture = nil
        readyAsyncPayloads.removeAll(keepingCapacity: false)
        inFlightRebakeKeys.removeAll(keepingCapacity: false)
    }

    /// 为指定可见页与视口裁剪矩形准备静态 1024×1024 瓦片列表：
    /// - 仅计算并缓存与 `visiblePageRect` 相交的瓦片；
    /// - 缩放偏离 `> 1.5×` 时：继续无闪烁返回当前页面既有旧瓦片，同时后台异步重烘目标分辨率瓦片，就绪后无缝切换并回收旧瓦片；
    /// - 首次建页或内容变动：按视口裁剪仅烘焙相交笔画的可见瓦片，此后每帧仅 `blitQuad`。
    public func prepareVisibleTiles(
        pageIndex: Int,
        pageMediaBounds: CGRect,
        visiblePageRect: CGRect,
        pixelsPerPagePoint: CGFloat,
        committedStrokes: [StrokeRecord],
        selectedStrokeIDs: Set<UUID>,
        contentSignature: Int,
        paperTexture: MTLTexture,
        strokePipeline: MTLRenderPipelineState,
        maxBlendPipeline: MTLRenderPipelineState,
        tintedBlitPipeline: MTLRenderPipelineState,
        commandBuffer: MTLCommandBuffer
    ) -> [VisibleTileDrawItem] {
        frameCounter &+= 1
        guard !committedStrokes.isEmpty else {
            invalidatePage(pageIndex)
            return []
        }

        let clampedVisible = visiblePageRect.intersection(pageMediaBounds.insetBy(dx: -32, dy: -32))
        guard !clampedVisible.isNull, clampedVisible.width > 0.5, clampedVisible.height > 0.5 else {
            return []
        }

        let targetDensity = max(0.5, min(16.0, pixelsPerPagePoint))

        // 先消费本页已经后台预构建好的异步重烘成果（极速 GPU 烘焙）
        let readyKeysForPage = readyAsyncPayloads.keys.filter { $0.pageIndex == pageIndex }
        for readyKey in readyKeysForPage {
            guard let ready = readyAsyncPayloads.removeValue(forKey: readyKey) else { continue }
            guard ready.contentSignature == contentSignature else { continue }
            if let bakedTex = bakePayloadToTexture(
                payload: ready,
                existingTexture: tiles[readyKey]?.texture,
                paperTexture: paperTexture,
                strokePipeline: strokePipeline,
                maxBlendPipeline: maxBlendPipeline,
                tintedBlitPipeline: tintedBlitPipeline,
                commandBuffer: commandBuffer
            ) {
                tiles[readyKey] = BakedTileEntry(
                    coord: readyKey,
                    texture: bakedTex,
                    pageRect: ready.pageRect,
                    bakedPixelsPerPagePoint: ready.targetPixelsPerPagePoint,
                    contentSignature: contentSignature,
                    lastUsedFrame: frameCounter
                )
                completedAsyncRebakeCount += 1
            }
        }

        // 检查同内容下是否已有有效瓦片（区分满足分辨率的与旧倍率待替换的）
        let sameContentPageTiles = tiles.values.filter {
            $0.coord.pageIndex == pageIndex && $0.contentSignature == contentSignature
        }
        let targetSpan = Self.quantizedTilePageSpan(for: targetDensity)
        let targetSpanBucket = Int(targetSpan.rounded())

        let desiredSlots = Self.visibleTileSlots(
            pageIndex: pageIndex,
            pageMediaBounds: pageMediaBounds,
            visibleRect: clampedVisible,
            tilePageSpan: targetSpan,
            spanBucket: targetSpanBucket
        )

        // 检查目标分辨率网格中哪些瓦片需要内容（过滤掉空瓦片）
        var targetDrawItems: [VisibleTileDrawItem] = []
        var missingOrDriftedSlots: [(coord: TileCoord, rect: CGRect)] = []
        var matchedFreshCount = 0

        for slot in desiredSlots {
            if var cached = tiles[slot.coord],
               cached.contentSignature == contentSignature,
               cached.pageRect == slot.rect {
                cached.lastUsedFrame = frameCounter
                tiles[slot.coord] = cached
                if Self.needsZoomRebake(currentPixelsPerPagePoint: targetDensity, bakedPixelsPerPagePoint: cached.bakedPixelsPerPagePoint) {
                    missingOrDriftedSlots.append(slot)
                } else {
                    matchedFreshCount += 1
                }
                targetDrawItems.append(VisibleTileDrawItem(
                    coord: cached.coord,
                    texture: cached.texture,
                    pageRect: cached.pageRect,
                    bakedPixelsPerPagePoint: cached.bakedPixelsPerPagePoint
                ))
            } else {
                missingOrDriftedSlots.append(slot)
            }
        }

        // 情况 A：存在同内容旧倍率瓦片覆盖视口，但当前缩放已漂移 > 1.5× -> 零阻塞！派发后台异步重烘并无缝 blit 旧瓦片
        let fallbackOldTiles = sameContentPageTiles.filter { entry in
            entry.pageRect.intersects(clampedVisible)
                && Self.needsZoomRebake(currentPixelsPerPagePoint: targetDensity, bakedPixelsPerPagePoint: entry.bakedPixelsPerPagePoint)
        }
        if !missingOrDriftedSlots.isEmpty && !fallbackOldTiles.isEmpty {
            // 仅对包含笔画的目标槽派发异步重烘（空白槽无需分配瓦片）
            for slot in missingOrDriftedSlots {
                scheduleAsyncRebake(
                    coord: slot.coord,
                    tileRect: slot.rect,
                    targetDensity: targetDensity,
                    committedStrokes: committedStrokes,
                    selectedStrokeIDs: selectedStrokeIDs,
                    contentSignature: contentSignature
                )
            }
            let pageStillRebaking = inFlightRebakeKeys.contains(where: { $0.pageIndex == pageIndex })
                || readyAsyncPayloads.keys.contains(where: { $0.pageIndex == pageIndex })

            // 当本页所有有笔画的新分辨率瓦片均已就绪时，立即无缝切换并清理旧分辨率瓦片
            let drawList: [VisibleTileDrawItem]
            if matchedFreshCount > 0 && !pageStillRebaking {
                drawList = targetDrawItems
                for oldEntry in fallbackOldTiles {
                    if let removed = tiles.removeValue(forKey: oldEntry.coord) {
                        recycleTexture(removed.texture)
                    }
                }
            } else {
                var items: [VisibleTileDrawItem] = []
                for oldEntry in fallbackOldTiles {
                    var touched = oldEntry
                    touched.lastUsedFrame = frameCounter
                    tiles[oldEntry.coord] = touched
                    items.append(VisibleTileDrawItem(
                        coord: oldEntry.coord,
                        texture: oldEntry.texture,
                        pageRect: oldEntry.pageRect,
                        bakedPixelsPerPagePoint: oldEntry.bakedPixelsPerPagePoint
                    ))
                }
                drawList = items
            }
            evictOverflowTilesLRU(keeping: Set(drawList.map(\.coord)))
            lastStaticBlitCount = drawList.count
            return drawList
        }

        // 情况 B：首次渲染或内容变更（如落笔/撤销/擦除）-> 仅对可见且包含笔画的缺失瓦片做同步烘焙
        for slot in missingOrDriftedSlots {
            if let existing = tiles[slot.coord],
               existing.contentSignature == contentSignature,
               Self.needsZoomRebake(currentPixelsPerPagePoint: targetDensity, bakedPixelsPerPagePoint: existing.bakedPixelsPerPagePoint) {
                scheduleAsyncRebake(
                    coord: slot.coord,
                    tileRect: slot.rect,
                    targetDensity: targetDensity,
                    committedStrokes: committedStrokes,
                    selectedStrokeIDs: selectedStrokeIDs,
                    contentSignature: contentSignature
                )
                continue
            }

            let intersecting = Self.filterIntersectingStrokes(committedStrokes, tileRect: slot.rect)
            guard !intersecting.isEmpty else {
                if let stale = tiles.removeValue(forKey: slot.coord) {
                    recycleTexture(stale.texture)
                }
                continue
            }

            let payload = Self.buildBakePayload(
                coord: slot.coord,
                tileRect: slot.rect,
                targetDensity: targetDensity,
                strokes: intersecting,
                selectedStrokeIDs: selectedStrokeIDs,
                contentSignature: contentSignature
            )
            if let bakedTex = bakePayloadToTexture(
                payload: payload,
                existingTexture: tiles[slot.coord]?.texture,
                paperTexture: paperTexture,
                strokePipeline: strokePipeline,
                maxBlendPipeline: maxBlendPipeline,
                tintedBlitPipeline: tintedBlitPipeline,
                commandBuffer: commandBuffer
            ) {
                let entry = BakedTileEntry(
                    coord: slot.coord,
                    texture: bakedTex,
                    pageRect: slot.rect,
                    bakedPixelsPerPagePoint: targetDensity,
                    contentSignature: contentSignature,
                    lastUsedFrame: frameCounter
                )
                tiles[slot.coord] = entry
                synchronousBakeCount += 1
                targetDrawItems.append(VisibleTileDrawItem(
                    coord: slot.coord,
                    texture: bakedTex,
                    pageRect: slot.rect,
                    bakedPixelsPerPagePoint: targetDensity
                ))
            }
        }

        // 当目标网格全部新鲜就绪后，清理同页残留的旧网格或旧内容瓦片
        let activeCoords = Set(targetDrawItems.map(\.coord))
        if !activeCoords.isEmpty && !inFlightRebakeKeys.contains(where: { $0.pageIndex == pageIndex }) {
            let obsoleteKeys = tiles.keys.filter { key in
                key.pageIndex == pageIndex && (key.spanBucket != targetSpanBucket || tiles[key]?.contentSignature != contentSignature)
            }
            for k in obsoleteKeys {
                if let removed = tiles.removeValue(forKey: k) {
                    recycleTexture(removed.texture)
                }
            }
        }

        evictOverflowTilesLRU(keeping: activeCoords)
        lastStaticBlitCount = targetDrawItems.count
        return targetDrawItems
    }

    /// 记录外部总计静态 blit 次数（用于多页联合绘制指标统计）。
    public func recordFrameBlitCount(_ count: Int) {
        lastStaticBlitCount = count
    }

    /// 将单块 1024×1024 瓦片以单次 `blitQuad`（6 顶点）绘入目标编码器（`< 0.3ms`）。
    public static func encodeTileBlit(
        tile: VisibleTileDrawItem,
        viewportSize: SIMD2<Float>,
        pageToView: (PDFPagePoint) -> CGPoint,
        tileBlitPipeline: MTLRenderPipelineState,
        encoder: MTLRenderCommandEncoder,
        opacity: Float = 1.0
    ) {
        let r = tile.pageRect
        let tlView = pageToView(PDFPagePoint(x: r.minX, y: r.maxY))
        let trView = pageToView(PDFPagePoint(x: r.maxX, y: r.maxY))
        let blView = pageToView(PDFPagePoint(x: r.minX, y: r.minY))
        let brView = pageToView(PDFPagePoint(x: r.maxX, y: r.minY))

        let verts: [TileBlitVertex] = [
            TileBlitVertex(position: SIMD2(Float(tlView.x), Float(tlView.y)), texCoord: SIMD2(0, 0)),
            TileBlitVertex(position: SIMD2(Float(trView.x), Float(trView.y)), texCoord: SIMD2(1, 0)),
            TileBlitVertex(position: SIMD2(Float(blView.x), Float(blView.y)), texCoord: SIMD2(0, 1)),
            TileBlitVertex(position: SIMD2(Float(trView.x), Float(trView.y)), texCoord: SIMD2(1, 0)),
            TileBlitVertex(position: SIMD2(Float(brView.x), Float(brView.y)), texCoord: SIMD2(1, 1)),
            TileBlitVertex(position: SIMD2(Float(blView.x), Float(blView.y)), texCoord: SIMD2(0, 1))
        ]
        var uniforms = TileBlitUniforms(viewportSize: viewportSize, opacity: opacity, pad0: 0)

        encoder.setRenderPipelineState(tileBlitPipeline)
        verts.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            encoder.setVertexBytes(base, length: raw.count, index: 0)
        }
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<TileBlitUniforms>.stride, index: 1)
        encoder.setFragmentTexture(tile.texture, index: 0)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<TileBlitUniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6)
    }

    /// 供主渲染器快速计算页面笔画集合内容签名（O(N) 轻量哈希，零拷贝）。
    public static func computeContentSignature(strokes: [StrokeRecord], selectedStrokeIDs: Set<UUID>) -> Int {
        var hasher = Hasher()
        hasher.combine(strokes.count)
        for s in strokes {
            hasher.combine(s.id)
            hasher.combine(s.samples.count)
            hasher.combine(s.translationOffset.x)
            hasher.combine(s.translationOffset.y)
            hasher.combine(s.baseWidth)
            hasher.combine(s.hexColor)
            if selectedStrokeIDs.contains(s.id) {
                hasher.combine(1)
            }
        }
        return hasher.finalize()
    }

    // MARK: - Private Baking & Eviction

    private static func visibleTileSlots(
        pageIndex: Int,
        pageMediaBounds: CGRect,
        visibleRect: CGRect,
        tilePageSpan: CGFloat,
        spanBucket: Int
    ) -> [(coord: TileCoord, rect: CGRect)] {
        let minCol = max(0, Int(floor((visibleRect.minX - pageMediaBounds.minX) / tilePageSpan)))
        let maxCol = max(minCol, Int(floor((visibleRect.maxX - pageMediaBounds.minX) / tilePageSpan)))
        let minRow = max(0, Int(floor((visibleRect.minY - pageMediaBounds.minY) / tilePageSpan)))
        let maxRow = max(minRow, Int(floor((visibleRect.maxY - pageMediaBounds.minY) / tilePageSpan)))

        var slots: [(coord: TileCoord, rect: CGRect)] = []
        slots.reserveCapacity((maxCol - minCol + 1) * (maxRow - minRow + 1))
        for row in minRow...maxRow {
            for col in minCol...maxCol {
                let rect = CGRect(
                    x: pageMediaBounds.minX + CGFloat(col) * tilePageSpan,
                    y: pageMediaBounds.minY + CGFloat(row) * tilePageSpan,
                    width: tilePageSpan,
                    height: tilePageSpan
                )
                if rect.intersects(visibleRect) {
                    slots.append((TileCoord(pageIndex: pageIndex, spanBucket: spanBucket, col: col, row: row), rect))
                }
            }
        }
        return slots
    }

    private static func quantizedTilePageSpan(for pixelsPerPagePoint: CGFloat) -> CGFloat {
        // 1× 常规全页阅读（~2.0–2.8 px/pt）落在 512pt 档，整页仅需 4 块 1024×1024 瓦片（16MB 显存，<0.25ms blit）；
        // 放大超过 1.5× 时自动细分至 256pt / 128pt 档保持原生视网膜锐度
        let ideal = CGFloat(tilePixelSize) / max(1.0, pixelsPerPagePoint)
        if ideal >= 340 { return 512.0 }
        if ideal >= 180 { return 256.0 }
        return 128.0
    }

    private nonisolated static func filterIntersectingStrokes(_ strokes: [StrokeRecord], tileRect: CGRect) -> [StrokeRecord] {
        let expanded = tileRect.insetBy(dx: -36.0, dy: -36.0)
        var out: [StrokeRecord] = []
        out.reserveCapacity(min(strokes.count, 128))
        for s in strokes where !s.samples.isEmpty {
            if s.boundingRect.cgRect.intersects(expanded) {
                out.append(s)
            }
        }
        return out
    }

    private func scheduleAsyncRebake(
        coord: TileCoord,
        tileRect: CGRect,
        targetDensity: CGFloat,
        committedStrokes: [StrokeRecord],
        selectedStrokeIDs: Set<UUID>,
        contentSignature: Int
    ) {
        guard !inFlightRebakeKeys.contains(coord) else { return }
        let intersecting = Self.filterIntersectingStrokes(committedStrokes, tileRect: tileRect)
        guard !intersecting.isEmpty else { return }

        inFlightRebakeKeys.insert(coord)
        asyncRebakeScheduledCount += 1

        let strokesCopy = intersecting
        let selectedCopy = selectedStrokeIDs
        bakeQueue.async { [weak self] in
            let payload = StrokeTilePool.buildBakePayload(
                coord: coord,
                tileRect: tileRect,
                targetDensity: targetDensity,
                strokes: strokesCopy,
                selectedStrokeIDs: selectedCopy,
                contentSignature: contentSignature
            )
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.inFlightRebakeKeys.remove(coord)
                self.readyAsyncPayloads[coord] = payload
                self.onAsyncTileReady?()
            }
        }
    }

    private nonisolated static func buildBakePayload(
        coord: TileCoord,
        tileRect: CGRect,
        targetDensity: CGFloat,
        strokes: [StrokeRecord],
        selectedStrokeIDs: Set<UUID>,
        contentSignature: Int
    ) -> PendingAsyncBakePayload {
        let pixelDim = CGFloat(tilePixelSize)
        let scaleX = pixelDim / max(1.0, tileRect.width)
        let scaleY = pixelDim / max(1.0, tileRect.height)
        let tileWidthScale = (scaleX + scaleY) * 0.5
        let aaPad: Float = 1.15

        let converter: (PDFPagePoint) -> CGPoint = { pt in
            CGPoint(
                x: (pt.x - tileRect.minX) * scaleX,
                y: (tileRect.maxY - pt.y) * scaleY
            )
        }

        var opaqueVerts: [StrokeMetalVertex] = []
        var hlPasses: [HighlighterBakePass] = []

        for stroke in strokes where !stroke.samples.isEmpty {
            let isSelected = selectedStrokeIDs.contains(stroke.id)
            let baseColor = StrokeGeometryBuilder.simdColor(hex: stroke.hexColor, alpha: stroke.alpha)
            let finalColor = isSelected ? SIMD4<Float>(0.15, 0.45, 0.98, max(0.75, baseColor.w)) : baseColor
            let finalBaseWidth = isSelected ? stroke.baseWidth * 1.2 : stroke.baseWidth

            if stroke.brush == .highlighter {
                let verts = StrokeGeometryBuilder.buildTriangleVertices(
                    samples: stroke.samples,
                    predictedTail: [],
                    translationOffset: stroke.translationOffset,
                    brush: .highlighter,
                    baseWidth: finalBaseWidth,
                    widthScale: tileWidthScale,
                    aaPadding: aaPad,
                    colorSIMD: SIMD4<Float>(1, 1, 1, 1),
                    strokeID: stroke.id,
                    pointConverter: converter
                )
                if !verts.isEmpty {
                    hlPasses.append(HighlighterBakePass(vertices: verts, tintColor: finalColor))
                }
            } else {
                let verts = StrokeGeometryBuilder.buildTriangleVertices(
                    samples: stroke.samples,
                    predictedTail: [],
                    translationOffset: stroke.translationOffset,
                    brush: stroke.brush,
                    baseWidth: finalBaseWidth,
                    widthScale: tileWidthScale,
                    aaPadding: aaPad,
                    colorSIMD: finalColor,
                    strokeID: stroke.id,
                    pointConverter: converter
                )
                opaqueVerts.append(contentsOf: verts)
            }
        }

        return PendingAsyncBakePayload(
            coord: coord,
            pageRect: tileRect,
            targetPixelsPerPagePoint: targetDensity,
            contentSignature: contentSignature,
            opaqueVertices: opaqueVerts,
            highlighterPasses: hlPasses
        )
    }

    private func bakePayloadToTexture(
        payload: PendingAsyncBakePayload,
        existingTexture: MTLTexture?,
        paperTexture: MTLTexture,
        strokePipeline: MTLRenderPipelineState,
        maxBlendPipeline: MTLRenderPipelineState,
        tintedBlitPipeline: MTLRenderPipelineState,
        commandBuffer: MTLCommandBuffer
    ) -> MTLTexture? {
        guard let targetTex = existingTexture ?? acquireTileTexture() else {
            return nil
        }

        let tileDim = Float(Self.tilePixelSize)
        let tileViewport = SIMD2<Float>(tileDim, tileDim)

        let clearPass = MTLRenderPassDescriptor()
        clearPass.colorAttachments[0].texture = targetTex
        clearPass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)
        clearPass.colorAttachments[0].loadAction = .clear
        clearPass.colorAttachments[0].storeAction = .store
        if let enc = commandBuffer.makeRenderCommandEncoder(descriptor: clearPass) {
            enc.endEncoding()
        }

        if !payload.highlighterPasses.isEmpty, let maskTex = ensureScratchHighlighterMaskTexture() {
            var maskUniforms = StrokeRenderUniforms(
                viewportSize: tileViewport,
                paperUVScale: Self.defaultPaperUVScale,
                physicalShadingEnabled: 0.0,
                paperFiberStrength: 0.0,
                pad0: 0,
                pad1: 0
            )
            for hl in payload.highlighterPasses {
                guard let vBuf = makeVertexBuffer(vertices: hl.vertices) else { continue }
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
                    enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: hl.vertices.count)
                    enc.endEncoding()
                }

                let compPass = MTLRenderPassDescriptor()
                compPass.colorAttachments[0].texture = targetTex
                compPass.colorAttachments[0].loadAction = .load
                compPass.colorAttachments[0].storeAction = .store
                if let enc = commandBuffer.makeRenderCommandEncoder(descriptor: compPass) {
                    enc.setRenderPipelineState(tintedBlitPipeline)
                    enc.setFragmentTexture(maskTex, index: 0)
                    var tint = hl.tintColor
                    enc.setFragmentBytes(&tint, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
                    enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6)
                    enc.endEncoding()
                }
            }
        }

        if !payload.opaqueVertices.isEmpty, let opaqueBuf = makeVertexBuffer(vertices: payload.opaqueVertices) {
            var physUniforms = StrokeRenderUniforms(
                viewportSize: tileViewport,
                paperUVScale: Self.defaultPaperUVScale,
                physicalShadingEnabled: 1.0,
                paperFiberStrength: 1.0,
                pad0: 0,
                pad1: 0
            )
            let drawPass = MTLRenderPassDescriptor()
            drawPass.colorAttachments[0].texture = targetTex
            drawPass.colorAttachments[0].loadAction = .load
            drawPass.colorAttachments[0].storeAction = .store
            if let enc = commandBuffer.makeRenderCommandEncoder(descriptor: drawPass) {
                enc.setRenderPipelineState(strokePipeline)
                enc.setVertexBuffer(opaqueBuf, offset: 0, index: 0)
                enc.setVertexBytes(&physUniforms, length: MemoryLayout<StrokeRenderUniforms>.stride, index: 1)
                enc.setFragmentTexture(paperTexture, index: 0)
                enc.setFragmentBytes(&physUniforms, length: MemoryLayout<StrokeRenderUniforms>.stride, index: 0)
                enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: payload.opaqueVertices.count)
                enc.endEncoding()
            }
        }

        return targetTex
    }

    private func makeVertexBuffer(vertices: [StrokeMetalVertex]) -> MTLBuffer? {
        guard !vertices.isEmpty else { return nil }
        let byteCount = vertices.count * MemoryLayout<StrokeMetalVertex>.stride
        return vertices.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return nil }
            return device.makeBuffer(bytes: base, length: byteCount, options: .storageModeShared)
        }
    }

    private func acquireTileTexture() -> MTLTexture? {
        if let recycled = reusableTextures.popLast() {
            return recycled
        }
        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: pixelFormat,
            width: Self.tilePixelSize,
            height: Self.tilePixelSize,
            mipmapped: false
        )
        desc.usage = [.renderTarget, .shaderRead]
        desc.storageMode = .private
        return device.makeTexture(descriptor: desc)
    }

    private func ensureScratchHighlighterMaskTexture() -> MTLTexture? {
        if let existing = scratchHighlighterMaskTexture {
            return existing
        }
        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: pixelFormat,
            width: Self.tilePixelSize,
            height: Self.tilePixelSize,
            mipmapped: false
        )
        desc.usage = [.renderTarget, .shaderRead]
        desc.storageMode = .private
        let tex = device.makeTexture(descriptor: desc)
        scratchHighlighterMaskTexture = tex
        return tex
    }

    private func recycleTexture(_ texture: MTLTexture) {
        if reusableTextures.count < 4 {
            reusableTextures.append(texture)
        }
    }

    private func evictOverflowTilesLRU(keeping protected: Set<TileCoord>) {
        guard tiles.count > maxCachedTiles else { return }
        let sortedCandidates = tiles.values
            .filter { !protected.contains($0.coord) }
            .sorted { $0.lastUsedFrame < $1.lastUsedFrame }

        var toDrop = tiles.count - maxCachedTiles
        for candidate in sortedCandidates where toDrop > 0 {
            if let removed = tiles.removeValue(forKey: candidate.coord) {
                recycleTexture(removed.texture)
            }
            toDrop -= 1
        }
    }
}
