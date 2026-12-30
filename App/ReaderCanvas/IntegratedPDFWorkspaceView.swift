import PDFKit
import SwiftUI
import UIKit

/// PDF 阅读与跨页无压缩手写协调桥。
public struct IntegratedPDFWorkspaceView: UIViewRepresentable {
    public let documentURL: URL?
    public let documentFingerprint: String
    public let editor: StrokeEditor
    public let diagnostics: DiagnosticsTracker
    public let toolMode: WritingToolMode
    public let eraserMode: EraserMode
    public let eraserScreenRadius: CGFloat
    public let inputPolicy: TouchInputPolicy
    public let brushHexColor: String
    public let baseWidth: CGFloat
    public let geometryAssistEnabled: Bool
    public let granularity: SelectionGranularity
    public let activeSelection: PrototypeTextSelection?
    public let savedHighlights: [TextHighlightAnnotation]
    public let hoverLookup: HoverLookupResult?
    public let rulerState: PhysicalRulerState
    public let revisionToken: Int
    public let restorePageIndex: Int?
    public let restoreZoomScale: Double?
    public let jumpToPageToken: Int
    public let requestedPageIndex: Int
    public let zoomRequestToken: Int
    public let requestedZoomScale: CGFloat?
    public let onSelectTextAtPoint: @MainActor (Int, PDFPagePoint) -> Void
    public let onSelectTextRange: @MainActor (Int, PDFPagePoint, PDFPagePoint) -> Void
    public let onSelectTextRangeLive: @MainActor (Int, PDFPagePoint, PDFPagePoint, Bool) -> Void
    public let onAdjustSelectionEdge: @MainActor (Int, Bool, PDFPagePoint, Bool) -> Void
    public let onCanvasMutated: @MainActor () -> Void
    public let onCommitCrossPageStrokes: @MainActor ([StrokeRecord]) -> Void
    public let onReadingStateChanged: @MainActor (Int, CGFloat) -> Void
    public let onHoverPagePoint: @MainActor (Int, PDFPagePoint) -> Void
    public let onHoverCleared: @MainActor () -> Void
    public let onScreenGeometryChanged: @MainActor (StageScreenGeometrySnapshot) -> Void
    public let onVisibleViewportChanged: @MainActor ([Int: PDFPageRect]) -> Void

    public init(
        documentURL: URL?,
        documentFingerprint: String,
        editor: StrokeEditor,
        diagnostics: DiagnosticsTracker,
        toolMode: WritingToolMode,
        eraserMode: EraserMode = .partial,
        eraserScreenRadius: CGFloat = 18.0,
        inputPolicy: TouchInputPolicy,
        brushHexColor: String,
        baseWidth: CGFloat,
        geometryAssistEnabled: Bool = false,
        granularity: SelectionGranularity,
        activeSelection: PrototypeTextSelection?,
        savedHighlights: [TextHighlightAnnotation],
        hoverLookup: HoverLookupResult? = nil,
        rulerState: PhysicalRulerState = PhysicalRulerState(),
        revisionToken: Int,
        restorePageIndex: Int? = nil,
        restoreZoomScale: Double? = nil,
        jumpToPageToken: Int = 0,
        requestedPageIndex: Int = 0,
        zoomRequestToken: Int = 0,
        requestedZoomScale: CGFloat? = nil,
        onSelectTextAtPoint: @escaping @MainActor (Int, PDFPagePoint) -> Void,
        onSelectTextRange: @escaping @MainActor (Int, PDFPagePoint, PDFPagePoint) -> Void,
        onSelectTextRangeLive: (@MainActor (Int, PDFPagePoint, PDFPagePoint, Bool) -> Void)? = nil,
        onAdjustSelectionEdge: @escaping @MainActor (Int, Bool, PDFPagePoint, Bool) -> Void = { _, _, _, _ in },
        onCanvasMutated: @escaping @MainActor () -> Void,
        onCommitCrossPageStrokes: (@MainActor ([StrokeRecord]) -> Void)? = nil,
        onReadingStateChanged: @escaping @MainActor (Int, CGFloat) -> Void = { _, _ in },
        onHoverPagePoint: @escaping @MainActor (Int, PDFPagePoint) -> Void = { _, _ in },
        onHoverCleared: @escaping @MainActor () -> Void = {},
        onScreenGeometryChanged: @escaping @MainActor (StageScreenGeometrySnapshot) -> Void = { _ in },
        onVisibleViewportChanged: @escaping @MainActor ([Int: PDFPageRect]) -> Void = { _ in }
    ) {
        self.documentURL = documentURL
        self.documentFingerprint = documentFingerprint
        self.editor = editor
        self.diagnostics = diagnostics
        self.toolMode = toolMode
        self.eraserMode = eraserMode
        self.eraserScreenRadius = eraserScreenRadius
        self.inputPolicy = inputPolicy
        self.brushHexColor = brushHexColor
        self.baseWidth = baseWidth
        self.geometryAssistEnabled = geometryAssistEnabled
        self.granularity = granularity
        self.activeSelection = activeSelection
        self.savedHighlights = savedHighlights
        self.hoverLookup = hoverLookup
        self.rulerState = rulerState
        self.revisionToken = revisionToken
        self.restorePageIndex = restorePageIndex
        self.restoreZoomScale = restoreZoomScale
        self.jumpToPageToken = jumpToPageToken
        self.requestedPageIndex = requestedPageIndex
        self.zoomRequestToken = zoomRequestToken
        self.requestedZoomScale = requestedZoomScale
        self.onSelectTextAtPoint = onSelectTextAtPoint
        self.onSelectTextRange = onSelectTextRange
        self.onSelectTextRangeLive = onSelectTextRangeLive ?? { pageIdx, from, to, isFinal in
            if isFinal { onSelectTextRange(pageIdx, from, to) }
        }
        self.onAdjustSelectionEdge = onAdjustSelectionEdge
        self.onCanvasMutated = onCanvasMutated
        self.onCommitCrossPageStrokes = onCommitCrossPageStrokes ?? { slices in
            editor.addStrokeGroup(slices)
            onCanvasMutated()
        }
        self.onReadingStateChanged = onReadingStateChanged
        self.onHoverPagePoint = onHoverPagePoint
        self.onHoverCleared = onHoverCleared
        self.onScreenGeometryChanged = onScreenGeometryChanged
        self.onVisibleViewportChanged = onVisibleViewportChanged
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    public func makeUIView(context: Context) -> PDFView {
        let pdfView = Coordinator.buildConfiguredPDFView(coordinator: context.coordinator)
        context.coordinator.applyUpdate(self, pdfView: pdfView, isInitialSetup: true)
        return pdfView
    }

    public func updateUIView(_ uiView: PDFView, context: Context) {
        context.coordinator.applyUpdate(self, pdfView: uiView, isInitialSetup: false)
    }

    @MainActor
    public final class Coordinator: NSObject, @MainActor UIGestureRecognizerDelegate {
        struct StageSample {
            let stagePoint: CGPoint
            let timestamp: TimeInterval
            let force: CGFloat
            let altitude: CGFloat
            let azimuth: CGFloat
            let roll: CGFloat
        }

        var parent: IntegratedPDFWorkspaceView
        weak var pdfView: PDFView?
        weak var tapRecognizer: UITapGestureRecognizer?
        weak var doubleTapRecognizer: UITapGestureRecognizer?
        weak var longPressRecognizer: UILongPressGestureRecognizer?
        let overlayProvider: CompositeOverlayProvider
        public private(set) var updateInvocationCount: Int = 0

        var loadedURL: URL?
        var dragStart: (pageIndex: Int, point: PDFPagePoint)?
        var lastInputPolicy: TouchInputPolicy?
        var lastToolMode: WritingToolMode?
        var lastEraserMode: EraserMode?
        var lastEraserScreenRadius: CGFloat?
        var lastBrushHexColor: String?
        var lastBaseWidth: CGFloat?
        var lastGeometryAssist: Bool?
        var lastActiveSelection: PrototypeTextSelection?
        var lastHoverLookup: HoverLookupResult?
        var lastSavedHighlights: [TextHighlightAnnotation] = []
        var lastRevisionToken: Int = -1
        var lastJumpToken: Int = -1
        var lastZoomToken: Int = -1
        var hasAppliedScrollRoutingOnce = false
        var scaleDebounceTask: Task<Void, Never>?
        var isProgrammaticNavigation = false
        var pendingInitialFit = false
        var pendingRestoreZoom: Double?
        var pendingRestorePage: Int?
        var lastFreePanInsetSize: CGSize = .zero
        var lastEmittedGeometry = StageScreenGeometrySnapshot()
        var lastViewportSignature: String = ""

        weak var liveStrokeOverlayLayer: CAShapeLayer?
        weak var stageHostView: UIView?
        weak var stageVectorInkView: ViewportVectorInkView?
        var scrollOffsetObservation: NSKeyValueObservation?
        var activeLiveStageSlices: [StrokeRecord] = []
        /// 瞬态预测触点缓存（仅用于 120Hz 实时笔尖预览，永不写入 `liveSamples` 或持久化 `StrokeRecord`）。
        var activePredictedByPage: [Int: [TransientPredictedSample]] = [:]
        var liveSamples: [StageSample] = []
        var lockedRulerEdge: RulerRailEdge?
        var activeExternalLivePageIndices: Set<Int> = []

        init(parent: IntegratedPDFWorkspaceView) {
            self.parent = parent
            self.overlayProvider = CompositeOverlayProvider(editor: parent.editor, diagnostics: parent.diagnostics)
            self.overlayProvider.onCanvasMutated = parent.onCanvasMutated
        }

        static func buildConfiguredPDFView(coordinator: Coordinator) -> PDFView {
            let pdfView = PDFView()
            pdfView.autoScales = false
            pdfView.minScaleFactor = 0.25
            pdfView.maxScaleFactor = 8.0
            pdfView.displayMode = .singlePageContinuous
            pdfView.displayDirection = .vertical
            pdfView.displaysPageBreaks = true
            pdfView.pageShadowsEnabled = true
            pdfView.pageBreakMargins = UIEdgeInsets(top: 18, left: 22, bottom: 26, right: 22)
            pdfView.backgroundColor = .clear
            pdfView.isInMarkupMode = true
            pdfView.pageOverlayViewProvider = coordinator.overlayProvider
            if let scrollView = pdfView.subviews.compactMap({ $0 as? UIScrollView }).first {
                scrollView.contentInsetAdjustmentBehavior = .never
            }

            let doubleTap = UITapGestureRecognizer(target: coordinator, action: #selector(Coordinator.handleDoubleTap(_:)))
            doubleTap.numberOfTapsRequired = 2
            doubleTap.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
            doubleTap.cancelsTouchesInView = false
            doubleTap.delegate = coordinator
            pdfView.addGestureRecognizer(doubleTap)

            let tap = UITapGestureRecognizer(target: coordinator, action: #selector(Coordinator.handleTap(_:)))
            tap.require(toFail: doubleTap)
            tap.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
            tap.cancelsTouchesInView = false
            tap.delegate = coordinator
            pdfView.addGestureRecognizer(tap)

            let longPressDrag = UILongPressGestureRecognizer(target: coordinator, action: #selector(Coordinator.handleLongPressDrag(_:)))
            longPressDrag.minimumPressDuration = 0.24
            longPressDrag.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
            longPressDrag.cancelsTouchesInView = false
            longPressDrag.delegate = coordinator
            pdfView.addGestureRecognizer(longPressDrag)

            coordinator.pdfView = pdfView
            coordinator.tapRecognizer = tap
            coordinator.doubleTapRecognizer = doubleTap
            coordinator.longPressRecognizer = longPressDrag
            coordinator.observePDFNotifications(for: pdfView)
            return pdfView
        }

        private func observePDFNotifications(for pdfView: PDFView) {
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(handlePDFPageChanged(_:)),
                name: .PDFViewPageChanged,
                object: pdfView
            )
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(handlePDFScaleChanged(_:)),
                name: .PDFViewScaleChanged,
                object: pdfView
            )
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(handleScrollViewDidScroll(_:)),
                name: .PDFViewVisiblePagesChanged,
                object: pdfView
            )
            if let scrollView = pdfView.subviews.compactMap({ $0 as? UIScrollView }).first {
                scrollOffsetObservation = scrollView.observe(\.contentOffset, options: [.new]) { [weak self] _, _ in
                    Task { @MainActor [weak self] in
                        self?.emitScreenGeometrySnapshot()
                        self?.refreshStageVectorInk()
                    }
                }
            }
        }

        @objc private func handlePDFPageChanged(_ notification: Notification) {
            emitScreenGeometrySnapshot()
            refreshStageVectorInk()
            guard !isProgrammaticNavigation,
                  let pdfView,
                  let doc = pdfView.document,
                  let currentPage = pdfView.currentPage else {
                return
            }
            let idx = doc.index(for: currentPage)
            parent.onReadingStateChanged(idx, pdfView.scaleFactor)
        }

        @objc private func handlePDFScaleChanged(_ notification: Notification) {
            emitScreenGeometrySnapshot()
            if let pdfView {
                overlayProvider.applyZoomScale(pdfView.scaleFactor)
            }
            refreshStageVectorInk()
            guard !isProgrammaticNavigation, let pdfView else { return }
            let scale = pdfView.scaleFactor
            let idx = pdfView.currentPage.flatMap { pdfView.document?.index(for: $0) } ?? 0
            scaleDebounceTask?.cancel()
            scaleDebounceTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 140_000_000)
                guard !Task.isCancelled, let self else { return }
                self.overlayProvider.applyZoomScale(scale)
                self.parent.onReadingStateChanged(idx, scale)
                self.emitScreenGeometrySnapshot()
                self.refreshStageVectorInk()
            }
        }

        @objc private func handleScrollViewDidScroll(_ notification: Notification) {
            emitScreenGeometrySnapshot()
            refreshStageVectorInk()
        }

        func applyUpdate(_ newParent: IntegratedPDFWorkspaceView, pdfView: PDFView, isInitialSetup: Bool) {
            let urlChanged = (loadedURL != newParent.documentURL)
            let jumpChanged = (newParent.jumpToPageToken != lastJumpToken)
            let zoomChanged = (newParent.zoomRequestToken != lastZoomToken)
            let settingsChanged = isInitialSetup
                || (lastInputPolicy != newParent.inputPolicy)
                || (lastToolMode != newParent.toolMode)
                || (lastEraserMode != newParent.eraserMode)
                || (lastEraserScreenRadius != newParent.eraserScreenRadius)
                || (lastBrushHexColor != newParent.brushHexColor)
                || (lastBaseWidth != newParent.baseWidth)
                || (lastGeometryAssist != newParent.geometryAssistEnabled)
            let highlightsChanged = isInitialSetup
                || (lastActiveSelection != newParent.activeSelection)
                || (lastSavedHighlights != newParent.savedHighlights)
            let hoverChanged = isInitialSetup || (lastHoverLookup != newParent.hoverLookup)
            let revisionChanged = isInitialSetup || urlChanged || (lastRevisionToken != newParent.revisionToken)

            guard isInitialSetup || urlChanged || jumpChanged || zoomChanged || settingsChanged || highlightsChanged || hoverChanged || revisionChanged else {
                return
            }

            updateInvocationCount += 1
            self.parent = newParent

            if isInitialSetup || urlChanged {
                loadedURL = newParent.documentURL
                if urlChanged {
                    overlayProvider.resetForNewDocument()
                    lastViewportSignature = ""
                    lastEmittedGeometry = StageScreenGeometrySnapshot()
                }
                if let url = newParent.documentURL {
                    pdfView.document = PDFDocument(url: url)
                    applyInitialRestoreState(newParent, to: pdfView)
                } else {
                    pdfView.document = nil
                }
            }

            if jumpChanged {
                lastJumpToken = newParent.jumpToPageToken
                if let doc = pdfView.document, let page = doc.page(at: newParent.requestedPageIndex) {
                    isProgrammaticNavigation = true
                    pdfView.go(to: page)
                    Task { @MainActor [weak self] in
                        try? await Task.sleep(nanoseconds: 160_000_000)
                        self?.isProgrammaticNavigation = false
                        self?.emitScreenGeometrySnapshot()
                    }
                }
            }

            if zoomChanged {
                lastZoomToken = newParent.zoomRequestToken
                pdfView.autoScales = false
                if let requestedZoom = newParent.requestedZoomScale {
                    isProgrammaticNavigation = true
                    pdfView.scaleFactor = max(pdfView.minScaleFactor, min(pdfView.maxScaleFactor, requestedZoom))
                    overlayProvider.applyZoomScale(pdfView.scaleFactor)
                    Task { @MainActor [weak self] in
                        try? await Task.sleep(nanoseconds: 160_000_000)
                        self?.isProgrammaticNavigation = false
                        self?.emitScreenGeometrySnapshot()
                    }
                } else {
                    isProgrammaticNavigation = true
                    let oneShotFit = max(pdfView.minScaleFactor, min(pdfView.maxScaleFactor, pdfView.scaleFactorForSizeToFit))
                    pdfView.scaleFactor = oneShotFit
                    overlayProvider.applyZoomScale(pdfView.scaleFactor)
                    Task { @MainActor [weak self] in
                        try? await Task.sleep(nanoseconds: 160_000_000)
                        self?.isProgrammaticNavigation = false
                        self?.emitScreenGeometrySnapshot()
                    }
                }
            }

            if settingsChanged {
                overlayProvider.toolMode = newParent.toolMode
                overlayProvider.eraserMode = newParent.eraserMode
                overlayProvider.eraserScreenRadius = newParent.eraserScreenRadius
                overlayProvider.inputPolicy = newParent.inputPolicy
                overlayProvider.brushHexColor = newParent.brushHexColor
                overlayProvider.baseWidth = newParent.baseWidth
                overlayProvider.geometryAssistEnabled = newParent.geometryAssistEnabled
                overlayProvider.onCanvasMutated = newParent.onCanvasMutated
                overlayProvider.onImmediateCanvasRefresh = { [weak self] in
                    self?.refreshStageVectorInk()
                }
                overlayProvider.onAdjustSelectionEdge = newParent.onAdjustSelectionEdge
                overlayProvider.applyInteractionSettings()

                if !hasAppliedScrollRoutingOnce || lastInputPolicy != newParent.inputPolicy {
                    configureScrollRouting(pdfView: pdfView, inputPolicy: newParent.inputPolicy)
                    hasAppliedScrollRoutingOnce = true
                }

                lastInputPolicy = newParent.inputPolicy
                lastToolMode = newParent.toolMode
                lastEraserMode = newParent.eraserMode
                lastEraserScreenRadius = newParent.eraserScreenRadius
                lastBrushHexColor = newParent.brushHexColor
                lastBaseWidth = newParent.baseWidth
                lastGeometryAssist = newParent.geometryAssistEnabled
            }

            if highlightsChanged {
                overlayProvider.activeSelection = newParent.activeSelection
                overlayProvider.savedHighlights = newParent.savedHighlights
                overlayProvider.applyHighlights()
                lastActiveSelection = newParent.activeSelection
                lastSavedHighlights = newParent.savedHighlights
            }

            if hoverChanged {
                overlayProvider.hoverLookup = newParent.hoverLookup
                overlayProvider.applyHighlights()
                lastHoverLookup = newParent.hoverLookup
            }

            if isInitialSetup || urlChanged || lastRevisionToken != newParent.revisionToken {
                lastRevisionToken = newParent.revisionToken
                overlayProvider.syncAllVisibleCanvases(forceInvalidate: urlChanged || isInitialSetup || newParent.revisionToken > 0)
            }
            if isInitialSetup || urlChanged || settingsChanged || jumpChanged || zoomChanged || revisionChanged {
                refreshStageVectorInk()
            }

            if highlightsChanged || hoverChanged || isInitialSetup || urlChanged {
                Task { @MainActor [weak self] in
                    self?.emitScreenGeometrySnapshot()
                }
            }
        }

        public func emitScreenGeometrySnapshot() {
            guard let pdfView,
                  let doc = pdfView.document,
                  let stageView = stageHostView ?? pdfView.superview else {
                return
            }

            var selRect = CGRect.zero
            if let sel = parent.activeSelection,
               let page = doc.page(at: sel.pageIndex),
               !sel.pageBounds.isEmpty {
                let pageUnion = sel.pageBounds.reduce(CGRect.null) { $0.union($1.cgRect) }
                if !pageUnion.isNull {
                    let rInPDF = pdfView.convert(pageUnion, from: page)
                    selRect = pdfView.convert(rInPDF, to: stageView)
                }
            }

            var hoverPrimary = CGRect.zero
            var hoverWords: [String: CGRect] = [:]
            if let hover = parent.hoverLookup,
               let page = doc.page(at: hover.pageIndex) {
                let pInPDF = pdfView.convert(hover.primaryPageRect, from: page)
                hoverPrimary = pdfView.convert(pInPDF, to: stageView)
                for item in hover.wordItems {
                    let wInPDF = pdfView.convert(item.pageRect, from: page)
                    hoverWords[item.id] = pdfView.convert(wInPDF, to: stageView)
                }
            }

            let next = StageScreenGeometrySnapshot(
                selectionScreenRect: selRect,
                hoverPrimaryScreenRect: hoverPrimary,
                hoverWordScreenRects: hoverWords
            )
            if abs(next.selectionScreenRect.minX - lastEmittedGeometry.selectionScreenRect.minX) > 0.5
                || abs(next.selectionScreenRect.minY - lastEmittedGeometry.selectionScreenRect.minY) > 0.5
                || abs(next.selectionScreenRect.width - lastEmittedGeometry.selectionScreenRect.width) > 0.5
                || abs(next.selectionScreenRect.height - lastEmittedGeometry.selectionScreenRect.height) > 0.5
                || abs(next.hoverPrimaryScreenRect.minX - lastEmittedGeometry.hoverPrimaryScreenRect.minX) > 0.5
                || abs(next.hoverPrimaryScreenRect.minY - lastEmittedGeometry.hoverPrimaryScreenRect.minY) > 0.5
                || abs(next.hoverPrimaryScreenRect.width - lastEmittedGeometry.hoverPrimaryScreenRect.width) > 0.5
                || abs(next.hoverPrimaryScreenRect.height - lastEmittedGeometry.hoverPrimaryScreenRect.height) > 0.5
                || next.hoverWordScreenRects.count != lastEmittedGeometry.hoverWordScreenRects.count
                || next.selectionScreenRect.isEmpty != lastEmittedGeometry.selectionScreenRect.isEmpty
                || next.hoverPrimaryScreenRect.isEmpty != lastEmittedGeometry.hoverPrimaryScreenRect.isEmpty {
                lastEmittedGeometry = next
                let emit = parent.onScreenGeometryChanged
                Task { @MainActor in
                    emit(next)
                }
            }

            var visibleClips: [Int: PDFPageRect] = [:]
            var sigParts: [String] = [loadedURL?.lastPathComponent ?? ""]
            for page in pdfView.visiblePages {
                let idx = doc.index(for: page)
                let pageFrame = pdfView.convert(page.bounds(for: .mediaBox), from: page)
                let visibleInPDF = pageFrame.intersection(pdfView.bounds)
                guard !visibleInPDF.isNull && !visibleInPDF.isEmpty else { continue }
                let pageClip = pdfView.convert(visibleInPDF, to: page)
                visibleClips[idx] = PDFPageRect(pageClip)
                sigParts.append("\(idx):\(Int(pageClip.minY / 24)):\(Int(pageClip.maxY / 24))")
            }
            let viewportSig = sigParts.joined(separator: "|")
            if viewportSig != lastViewportSignature && !visibleClips.isEmpty {
                lastViewportSignature = viewportSig
                let emitViewport = parent.onVisibleViewportChanged
                let snapshot = visibleClips
                Task { @MainActor in
                    emitViewport(snapshot)
                }
            }
        }

        private func applyInitialRestoreState(_ parent: IntegratedPDFWorkspaceView, to pdfView: PDFView) {
            pdfView.autoScales = false
            pendingInitialFit = true
            pendingRestoreZoom = parent.restoreZoomScale
            pendingRestorePage = parent.restorePageIndex
            lastFreePanInsetSize = .zero
            isProgrammaticNavigation = true
            if pdfView.bounds.width > 20 && pdfView.bounds.height > 20 {
                performPendingInitialFitIfReady(on: pdfView)
            }
            Task { @MainActor [weak self, weak pdfView] in
                try? await Task.sleep(nanoseconds: 45_000_000)
                guard let self, let pdfView else { return }
                self.performPendingInitialFitIfReady(on: pdfView)
                try? await Task.sleep(nanoseconds: 140_000_000)
                self.isProgrammaticNavigation = false
                self.overlayProvider.applyZoomScale(pdfView.scaleFactor)
                self.emitScreenGeometrySnapshot()
                self.refreshStageVectorInk()
            }
        }

        func performPendingInitialFitIfReady(on pdfView: PDFView) {
            guard let doc = pdfView.document,
                  pdfView.bounds.width > 20,
                  pdfView.bounds.height > 20 else {
                return
            }
            pdfView.autoScales = false
            if pendingInitialFit {
                pendingInitialFit = false
                let targetScale: CGFloat
                if let savedZoom = pendingRestoreZoom, savedZoom > 0.15 {
                    targetScale = max(pdfView.minScaleFactor, min(pdfView.maxScaleFactor, savedZoom))
                } else {
                    targetScale = max(0.35, min(3.5, pdfView.scaleFactorForSizeToFit))
                }
                pdfView.scaleFactor = targetScale
                pdfView.layoutDocumentView()
                let targetIdx = max(0, min(doc.pageCount - 1, pendingRestorePage ?? 0))
                if let page = doc.page(at: targetIdx) {
                    let media = page.bounds(for: .mediaBox)
                    pdfView.go(to: PDFDestination(page: page, at: CGPoint(x: media.minX, y: media.maxY)))
                }
                pendingRestoreZoom = nil
                pendingRestorePage = nil
                applyFreePanContentInset(to: pdfView, preservingOffset: true)
                overlayProvider.applyZoomScale(pdfView.scaleFactor)
            } else {
                applyFreePanContentInset(to: pdfView, preservingOffset: true)
            }
        }

        private func applyFreePanContentInset(to pdfView: PDFView, preservingOffset: Bool) {
            guard let scrollView = pdfView.subviews.compactMap({ $0 as? UIScrollView }).first else { return }
            let size = pdfView.bounds.size
            guard size.width > 20, size.height > 20 else { return }
            if abs(size.width - lastFreePanInsetSize.width) < 1 && abs(size.height - lastFreePanInsetSize.height) < 1 {
                return
            }
            lastFreePanInsetSize = size
            let savedOffset = scrollView.contentOffset
            let padX = max(220, size.width * 0.65)
            let padY = max(200, size.height * 0.45)
            scrollView.contentInsetAdjustmentBehavior = .never
            scrollView.contentInset = UIEdgeInsets(top: padY, left: padX, bottom: padY, right: padX)
            if preservingOffset {
                scrollView.setContentOffset(savedOffset, animated: false)
            }
        }

        private func configureScrollRouting(pdfView: PDFView, inputPolicy: TouchInputPolicy) {
            guard let scrollView = pdfView.subviews.compactMap({ $0 as? UIScrollView }).first else { return }
            scrollView.panGestureRecognizer.minimumNumberOfTouches = (inputPolicy == .pencilOrFinger) ? 2 : 1
            scrollView.isScrollEnabled = true
            scrollView.panGestureRecognizer.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
            if let pinch = scrollView.pinchGestureRecognizer {
                pinch.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
            }
        }
    }
}
