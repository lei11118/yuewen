import PDFKit
import UIKit

extension IntegratedPDFWorkspaceView.Coordinator {
    // MARK: - 跨页直尺贴边 & 无压缩切片处理

    func handleCrossPageBegan(touch: UITouch, event: UIEvent) {
        guard let stage = stageHostView ?? pdfView?.superview else { return }
        liveSamples.removeAll()
        activePredictedByPage.removeAll()
        lockedRulerEdge = nil
        appendCoalescedStageSamples(from: touch, event: event, in: stage)
        updatePredictedStageTail(from: touch, event: event, in: stage)
        redrawLiveStrokePath()
    }

    func handleCrossPageMoved(touch: UITouch, event: UIEvent) {
        guard let stage = stageHostView ?? pdfView?.superview else { return }
        appendCoalescedStageSamples(from: touch, event: event, in: stage)
        updatePredictedStageTail(from: touch, event: event, in: stage)
        redrawLiveStrokePath()
    }

    func handleCrossPageEnded(touch: UITouch, event: UIEvent) {
        guard let stage = stageHostView ?? pdfView?.superview else {
            cancelCrossPageStroke()
            return
        }
        appendCoalescedStageSamples(from: touch, event: event, in: stage)
        activePredictedByPage.removeAll()
        liveStrokeOverlayLayer?.path = nil
        liveStrokeOverlayLayer?.isHidden = true
        clearExternalLiveStrokes()

        defer {
            liveSamples.removeAll()
            activePredictedByPage.removeAll()
            lockedRulerEdge = nil
        }
        guard !liveSamples.isEmpty else { return }

        var builtSlices = buildPageStrokeSlices(from: liveSamples)
        if builtSlices.isEmpty { return }

        if parent.geometryAssistEnabled && builtSlices.count == 1 && builtSlices[0].samples.count >= 8 && !parent.rulerState.isVisible {
            if let snapped = StrokeGeometrySnapper.snapIfRecognizable(samples: builtSlices[0].samples, requireEndHold: true) {
                builtSlices[0].samples = snapped.samples
            }
        }

        parent.onCommitCrossPageStrokes(builtSlices)
        overlayProvider.syncAllVisibleCanvases(forceInvalidate: true)
        refreshStageVectorInk()
    }

    func cancelCrossPageStroke() {
        liveSamples.removeAll()
        activePredictedByPage.removeAll()
        lockedRulerEdge = nil
        activeLiveStageSlices.removeAll()
        liveStrokeOverlayLayer?.path = nil
        liveStrokeOverlayLayer?.isHidden = true
        clearExternalLiveStrokes()
        refreshStageVectorInk()
    }

    private func clearExternalLiveStrokes() {
        activeLiveStageSlices.removeAll()
        for idx in activeExternalLivePageIndices {
            overlayProvider.overlayViewIfCreated(forPageIndex: idx)?.pencilCanvasView.setExternalLiveStroke(nil)
        }
        activeExternalLivePageIndices.removeAll()
    }

    public func refreshStageVectorInk() {
        guard let stageInk = stageVectorInkView else { return }
        let useStage = stageInk.isMetalReady && (parent.toolMode != .lasso)
        overlayProvider.delegateRenderingToStage = useStage
        guard useStage else {
            stageInk.requestFrame(hasContent: false)
            return
        }
        guard let pdfView, let doc = pdfView.document else {
            stageInk.requestFrame(hasContent: false)
            return
        }
        let visibleIndices = Set(pdfView.visiblePages.map { doc.index(for: $0) })
        let hasVisibleCommitted = parent.editor.strokes.contains { visibleIndices.contains($0.pageIndex) }
        let hasLive = !activeLiveStageSlices.isEmpty
        stageInk.requestFrame(hasContent: hasVisibleCommitted || hasLive)
    }

    /// 构建视口可见页的 1024×1024 瓦片池 + 实时活动笔画双路径渲染快照。
    func buildViewportPageSnapshots() -> [ViewportVectorInkView.PageRenderSnapshot] {
        guard let stage = stageHostView ?? pdfView?.superview,
              let pdfView,
              let doc = pdfView.document,
              parent.toolMode != .lasso else {
            return []
        }

        let visiblePages = pdfView.visiblePages
        guard !visiblePages.isEmpty else { return [] }

        var committedByPage: [Int: [StrokeRecord]] = [:]
        var visibleIndices = Set<Int>()
        for page in visiblePages {
            visibleIndices.insert(doc.index(for: page))
        }
        for stroke in parent.editor.strokes where visibleIndices.contains(stroke.pageIndex) {
            committedByPage[stroke.pageIndex, default: []].append(stroke)
        }
        var activeByPage: [Int: [StrokeRecord]] = [:]
        for live in activeLiveStageSlices where visibleIndices.contains(live.pageIndex) {
            activeByPage[live.pageIndex, default: []].append(live)
        }

        let stageBounds = stage.bounds.insetBy(dx: -48, dy: -48)
        let pdfVisibleRect = stage.convert(stageBounds, to: pdfView)
        var snapshots: [ViewportVectorInkView.PageRenderSnapshot] = []
        snapshots.reserveCapacity(visiblePages.count)

        for page in visiblePages {
            let pageIndex = doc.index(for: page)
            let committed = committedByPage[pageIndex] ?? []
            let activeList = activeByPage[pageIndex] ?? []
            guard !committed.isEmpty || !activeList.isEmpty else { continue }

            let pageMedia = page.bounds(for: .mediaBox)
            let visibleInPage = pdfView.convert(pdfVisibleRect, to: page)
                .intersection(pageMedia.insetBy(dx: -32, dy: -32))

            let origin = stage.convert(pdfView.convert(CGPoint.zero, from: page), from: pdfView)
            let ux = stage.convert(pdfView.convert(CGPoint(x: 1, y: 0), from: page), from: pdfView)
            let uy = stage.convert(pdfView.convert(CGPoint(x: 0, y: 1), from: page), from: pdfView)
            let ax = ux.x - origin.x
            let ay = ux.y - origin.y
            let bx = uy.x - origin.x
            let by = uy.y - origin.y
            let scale = max(0.1, hypot(ax, ay))
            let converter: (PDFPagePoint) -> CGPoint = { pt in
                CGPoint(x: origin.x + ax * pt.x + bx * pt.y, y: origin.y + ay * pt.x + by * pt.y)
            }

            let predictedTail = activePredictedByPage[pageIndex] ?? []
            let activeItems: [(stroke: StrokeRecord, predictedTail: [TransientPredictedSample])] = activeList.enumerated().map { idx, s in
                (s, idx == activeList.count - 1 ? predictedTail : [])
            }

            snapshots.append(ViewportVectorInkView.PageRenderSnapshot(
                pageIndex: pageIndex,
                pageMediaBounds: pageMedia,
                visiblePageRect: visibleInPage.isNull ? pageMedia : visibleInPage,
                widthScale: scale,
                committedStrokes: committed,
                selectedStrokeIDs: parent.editor.selectedStrokeIDs,
                activeStrokes: activeItems,
                pageToView: converter
            ))
        }
        return snapshots
    }

    func buildViewportRenderEntries() -> [ViewportVectorInkView.RenderStrokeEntry] {
        guard let stage = stageHostView ?? pdfView?.superview,
              let pdfView,
              let doc = pdfView.document,
              parent.toolMode != .lasso else {
            return []
        }
        var pageTransforms: [Int: (scale: CGFloat, converter: (PDFPagePoint) -> CGPoint)] = [:]
        func transform(for pageIndex: Int) -> (scale: CGFloat, converter: (PDFPagePoint) -> CGPoint)? {
            if let cached = pageTransforms[pageIndex] { return cached }
            guard let page = doc.page(at: pageIndex) else { return nil }
            let origin = stage.convert(pdfView.convert(CGPoint.zero, from: page), from: pdfView)
            let ux = stage.convert(pdfView.convert(CGPoint(x: 1, y: 0), from: page), from: pdfView)
            let uy = stage.convert(pdfView.convert(CGPoint(x: 0, y: 1), from: page), from: pdfView)
            let ax = ux.x - origin.x
            let ay = ux.y - origin.y
            let bx = uy.x - origin.x
            let by = uy.y - origin.y
            let scale = max(0.1, hypot(ax, ay))
            let converter: (PDFPagePoint) -> CGPoint = { pt in
                CGPoint(x: origin.x + ax * pt.x + bx * pt.y, y: origin.y + ay * pt.x + by * pt.y)
            }
            let item = (scale: scale, converter: converter)
            pageTransforms[pageIndex] = item
            return item
        }

        let visibleIndices = Set(pdfView.visiblePages.map { doc.index(for: $0) })
        var out: [ViewportVectorInkView.RenderStrokeEntry] = []
        for stroke in parent.editor.strokes where visibleIndices.contains(stroke.pageIndex) {
            guard let tf = transform(for: stroke.pageIndex) else { continue }
            out.append(
                ViewportVectorInkView.RenderStrokeEntry(
                    stroke: stroke,
                    isSelected: parent.editor.selectedStrokeIDs.contains(stroke.id),
                    widthScale: tf.scale,
                    pageToView: tf.converter
                )
            )
        }
        for live in activeLiveStageSlices {
            guard let tf = transform(for: live.pageIndex) else { continue }
            out.append(
                ViewportVectorInkView.RenderStrokeEntry(
                    stroke: live,
                    isSelected: false,
                    widthScale: tf.scale,
                    pageToView: tf.converter
                )
            )
        }
        return out
    }

    private func buildPageStrokeSlices(from samples: [StageSample]) -> [StrokeRecord] {
        guard let stage = stageHostView ?? pdfView?.superview,
              let pdfView,
              let doc = pdfView.document,
              !samples.isEmpty else {
            return []
        }

        let brush = parent.toolMode.brushKind ?? .neutralPen
        let hex = PencilCanvasView.resolvedStrokeHex(tool: parent.toolMode, brushHexColor: parent.brushHexColor)
        let alpha: CGFloat = {
            switch parent.toolMode {
            case .highlighter: return 0.34
            case .graphitePencil: return 0.84
            default: return 1.0
            }
        }()

        var pageBuckets: [(pageIndex: Int, samples: [RawTouchSample])] = []

        for sample in samples {
            let ptInPDF = stage.convert(sample.stagePoint, to: pdfView)
            guard let page = pdfView.page(for: ptInPDF, nearest: true) else { continue }
            let pageIndex = doc.index(for: page)
            let pagePt = pdfView.convert(ptInPDF, to: page)
            let raw = RawTouchSample(
                point: PDFPagePoint(pagePt),
                timestamp: sample.timestamp,
                force: sample.force,
                altitudeAngle: sample.altitude,
                azimuthAngle: sample.azimuth,
                rollAngle: sample.roll
            )

            if let lastIdx = pageBuckets.last?.pageIndex, lastIdx == pageIndex {
                pageBuckets[pageBuckets.count - 1].samples.append(raw)
            } else {
                if let prevBucket = pageBuckets.last,
                   let prevSample = prevBucket.samples.last,
                   let prevPage = doc.page(at: prevBucket.pageIndex) {
                    let seamOnPrev = pdfView.convert(ptInPDF, to: prevPage)
                    pageBuckets[pageBuckets.count - 1].samples.append(
                        RawTouchSample(
                            point: PDFPagePoint(seamOnPrev),
                            timestamp: sample.timestamp,
                            force: sample.force,
                            altitudeAngle: sample.altitude,
                            azimuthAngle: sample.azimuth,
                            rollAngle: sample.roll
                        )
                    )
                    let prevInPDF = pdfView.convert(prevSample.pagePoint.cgPoint, from: prevPage)
                    let seamOnCur = pdfView.convert(prevInPDF, to: page)
                    pageBuckets.append((
                        pageIndex: pageIndex,
                        samples: [
                            RawTouchSample(
                                point: PDFPagePoint(seamOnCur),
                                timestamp: prevSample.timestamp,
                                force: prevSample.force,
                                altitudeAngle: prevSample.altitudeAngle,
                                azimuthAngle: prevSample.azimuthAngle,
                                rollAngle: prevSample.rollAngle
                            ),
                            raw
                        ]
                    ))
                } else {
                    pageBuckets.append((pageIndex: pageIndex, samples: [raw]))
                }
            }
        }

        let groupID = UUID()
        return pageBuckets.map { bucket in
            StrokeRecord(
                pageIndex: bucket.pageIndex,
                brush: brush,
                baseWidth: parent.baseWidth,
                hexColor: hex,
                alpha: alpha,
                samples: bucket.samples,
                groupID: pageBuckets.count > 1 ? groupID : nil
            )
        }
    }

    private func appendCoalescedStageSamples(from touch: UITouch, event: UIEvent, in view: UIView) {
        let coalesced = event.coalescedTouches(for: touch) ?? [touch]
        for t in coalesced {
            var stagePt = t.preciseLocation(in: view)
            if parent.rulerState.isVisible,
               let snap = parent.rulerState.snapPencilPoint(stagePt, lockedEdge: lockedRulerEdge) {
                lockedRulerEdge = snap.railEdge
                stagePt = snap.snappedPoint
            }
            let normalizedForce: CGFloat = t.maximumPossibleForce > 0
                ? max(0.05, min(1.0, t.force / t.maximumPossibleForce))
                : 0.5
            liveSamples.append(StageSample(
                stagePoint: stagePt,
                timestamp: t.timestamp,
                force: normalizedForce,
                altitude: t.altitudeAngle,
                azimuth: t.azimuthAngle(in: view),
                roll: t.rollAngle
            ))
        }
    }

    private func updatePredictedStageTail(from touch: UITouch, event: UIEvent, in view: UIView) {
        activePredictedByPage.removeAll(keepingCapacity: true)
        guard let pdfView,
              let doc = pdfView.document,
              let predicted = event.predictedTouches(for: touch),
              !predicted.isEmpty else {
            return
        }
        for t in predicted {
            var stagePt = t.preciseLocation(in: view)
            if parent.rulerState.isVisible,
               let snap = parent.rulerState.snapPencilPoint(stagePt, lockedEdge: lockedRulerEdge) {
                stagePt = snap.snappedPoint
            }
            let ptInPDF = view.convert(stagePt, to: pdfView)
            guard let page = pdfView.page(for: ptInPDF, nearest: true) else { continue }
            let pageIndex = doc.index(for: page)
            let pagePt = PDFPagePoint(pdfView.convert(ptInPDF, to: page))
            let normalizedForce: CGFloat = t.maximumPossibleForce > 0
                ? max(0.05, min(1.0, t.force / t.maximumPossibleForce))
                : 0.5
            activePredictedByPage[pageIndex, default: []].append(
                TransientPredictedSample(
                    point: pagePt,
                    force: normalizedForce,
                    altitudeAngle: t.altitudeAngle,
                    azimuthAngle: t.azimuthAngle(in: view),
                    rollAngle: t.rollAngle
                )
            )
        }
    }

    private func redrawLiveStrokePath() {
        let slices = buildPageStrokeSlices(from: liveSamples)
        if let stageInk = stageVectorInkView, stageInk.isMetalReady, parent.toolMode != .lasso {
            activeLiveStageSlices = slices
            liveStrokeOverlayLayer?.path = nil
            liveStrokeOverlayLayer?.isHidden = true
            stageInk.requestFrame(hasContent: !slices.isEmpty || !parent.editor.strokes.isEmpty)
            return
        }

        var updatedPages = Set<Int>()
        var allRoutedThroughMetal = !slices.isEmpty

        for slice in slices {
            if let overlay = overlayProvider.overlayViewIfCreated(forPageIndex: slice.pageIndex),
               overlay.pencilCanvasView.isMetalReady {
                let predicted = activePredictedByPage[slice.pageIndex] ?? []
                overlay.pencilCanvasView.setExternalLiveStroke(slice, predictedTail: predicted)
                updatedPages.insert(slice.pageIndex)
            } else {
                allRoutedThroughMetal = false
            }
        }

        for oldIdx in activeExternalLivePageIndices where !updatedPages.contains(oldIdx) {
            overlayProvider.overlayViewIfCreated(forPageIndex: oldIdx)?.pencilCanvasView.setExternalLiveStroke(nil)
        }
        activeExternalLivePageIndices = updatedPages

        if allRoutedThroughMetal {
            liveStrokeOverlayLayer?.path = nil
            liveStrokeOverlayLayer?.isHidden = true
            return
        }

        guard let layer = liveStrokeOverlayLayer, liveSamples.count >= 1 else { return }
        let path = UIBezierPath()
        path.move(to: liveSamples[0].stagePoint)
        if liveSamples.count == 2 {
            path.addLine(to: liveSamples[1].stagePoint)
        } else if liveSamples.count > 2 {
            for i in 1..<(liveSamples.count - 1) {
                let mid = CGPoint(
                    x: (liveSamples[i].stagePoint.x + liveSamples[i + 1].stagePoint.x) * 0.5,
                    y: (liveSamples[i].stagePoint.y + liveSamples[i + 1].stagePoint.y) * 0.5
                )
                path.addQuadCurve(to: mid, controlPoint: liveSamples[i].stagePoint)
            }
            path.addLine(to: liveSamples[liveSamples.count - 1].stagePoint)
        }

        let hex = PencilCanvasView.resolvedStrokeHex(tool: parent.toolMode, brushHexColor: parent.brushHexColor)
        let simd = StrokeGeometryBuilder.simdColor(hex: hex, alpha: parent.toolMode == .highlighter ? 0.34 : 0.96)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.isHidden = false
        layer.strokeColor = UIColor(red: CGFloat(simd.x), green: CGFloat(simd.y), blue: CGFloat(simd.z), alpha: CGFloat(simd.w)).cgColor
        layer.lineWidth = parent.toolMode == .highlighter
            ? max(12.0, parent.baseWidth * 4.5)
            : max(1.6, parent.baseWidth * (pdfView?.scaleFactor ?? 1.0))
        layer.lineCap = .round
        layer.lineJoin = .round
        layer.path = path.cgPath
        CATransaction.commit()
    }

    // MARK: - 手指选词（双击 & 长按拖动）

    public func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        if gestureRecognizer === tapRecognizer || gestureRecognizer === doubleTapRecognizer {
            return true
        }
        if gestureRecognizer === longPressRecognizer {
            let viewName = String(describing: type(of: otherGestureRecognizer))
            if viewName.contains("ScrollView") {
                return false
            }
        }
        return false
    }

    @objc func handleDoubleTap(_ recognizer: UITapGestureRecognizer) {
        selectWordAtGestureLocation(recognizer)
    }

    @objc func handleTap(_ recognizer: UITapGestureRecognizer) {
        parent.onHoverCleared()
        if parent.inputPolicy == .passThroughToReader {
            selectWordAtGestureLocation(recognizer)
            return
        }
        if parent.activeSelection != nil {
            guard let pdfView else { return }
            let viewPoint = recognizer.location(in: pdfView)
            if let page = pdfView.page(for: viewPoint, nearest: false),
               let doc = pdfView.document {
                let pageIdx = doc.index(for: page)
                let pagePt = PDFPagePoint(pdfView.convert(viewPoint, to: page))
                parent.onSelectTextAtPoint(pageIdx, pagePt)
            } else {
                parent.onSelectTextAtPoint(0, PDFPagePoint(x: -9999, y: -9999))
            }
        }
    }

    private func selectWordAtGestureLocation(_ recognizer: UIGestureRecognizer) {
        guard let pdfView, let doc = pdfView.document else { return }
        let viewPoint = recognizer.location(in: pdfView)
        guard let page = pdfView.page(for: viewPoint, nearest: false) else { return }
        let pageIndex = doc.index(for: page)
        let pagePt = pdfView.convert(viewPoint, to: page)
        parent.onSelectTextAtPoint(pageIndex, PDFPagePoint(pagePt))
    }

    @objc func handleLongPressDrag(_ recognizer: UILongPressGestureRecognizer) {
        guard let pdfView, let doc = pdfView.document else { return }
        let viewPoint = recognizer.location(in: pdfView)
        let targetPage = pdfView.page(for: viewPoint, nearest: false)
            ?? dragStart.flatMap { doc.page(at: $0.pageIndex) }
        guard let page = targetPage else {
            if recognizer.state == .ended || recognizer.state == .cancelled || recognizer.state == .failed {
                pdfView.subviews.compactMap({ $0 as? UIScrollView }).first?.isScrollEnabled = true
                dragStart = nil
            }
            return
        }
        let pageIndex = doc.index(for: page)
        let pagePt = PDFPagePoint(pdfView.convert(viewPoint, to: page))

        switch recognizer.state {
        case .began:
            pdfView.subviews.compactMap({ $0 as? UIScrollView }).first?.isScrollEnabled = false
            dragStart = (pageIndex, pagePt)
            parent.onSelectTextRangeLive(pageIndex, pagePt, pagePt, false)
        case .changed:
            if let start = dragStart, start.pageIndex == pageIndex {
                parent.onSelectTextRangeLive(pageIndex, start.point, pagePt, false)
            }
        case .ended:
            pdfView.subviews.compactMap({ $0 as? UIScrollView }).first?.isScrollEnabled = true
            if let start = dragStart, start.pageIndex == pageIndex {
                parent.onSelectTextRangeLive(pageIndex, start.point, pagePt, true)
            }
            dragStart = nil
        case .cancelled, .failed:
            pdfView.subviews.compactMap({ $0 as? UIScrollView }).first?.isScrollEnabled = true
            dragStart = nil
        default:
            break
        }
    }
}
