import CoreGraphics
import Foundation
import Observation

/// M1 独立书写会话状态机：隔离所有笔型/墨色/橡皮/物理直尺/双层工具弧盘及 120Hz 矢量批注状态，
/// 避免写画过程引发首页书架、词典卡或文档翻页视图树重绘。
@MainActor
@Observable
public final class WritingSession {
    public var activePenSubBrush: WorkspaceTool = .neutralPen
    public var workspaceTool: WorkspaceTool = .neutralPen {
        didSet {
            if workspaceTool != oldValue {
                if workspaceTool == .neutralPen || workspaceTool == .fountainPen || workspaceTool == .brushPen || workspaceTool == .graphitePencil {
                    activePenSubBrush = workspaceTool
                }
                arcController.occlusionCaptureActive = (workspaceTool == .occlusionCapture)
                if let slot = ArcPaletteSlotKind(rawValue: workspaceTool.rawValue) {
                    arcController.selectedSlot = slot
                } else if workspaceTool == .graphitePencil {
                    arcController.selectedSlot = .precisionTarget
                }
                if workspaceTool != .eraser && workspaceTool != .readSelect && workspaceTool != .occlusionCapture {
                    previousNonEraserOrOtherTool = workspaceTool
                }
            }
        }
    }
    public var previousNonEraserOrOtherTool: WorkspaceTool = .neutralPen
    public var allowFingerWriting: Bool = false
    public var geometryAssistEnabled: Bool = false {
        didSet { arcController.geometryAssistActive = geometryAssistEnabled }
    }
    public var brushHexColor: String = "#1B232E" {
        didSet { arcController.currentInkHex = brushHexColor }
    }
    public var baseStrokeWidth: CGFloat = 2.4
    public var eraserMode: EraserMode = .partial {
        didSet {
            guard shouldPersistDefaults else { return }
            UserDefaults.standard.set(eraserMode.rawValue, forKey: Self.keyEraserMode)
        }
    }
    public var eraserScreenRadius: CGFloat = 18.0 {
        didSet {
            guard shouldPersistDefaults else { return }
            UserDefaults.standard.set(Double(eraserScreenRadius), forKey: Self.keyEraserRadius)
        }
    }
    public var gesturePreferences: PencilGesturePreferences = PencilGesturePreferences()
    public var canvasRevisionToken: Int = 0
    public var rulerState = PhysicalRulerState()
    public var isInkDrawerOpen: Bool = false

    public var effectiveToolMode: WritingToolMode {
        workspaceTool.writingToolMode ?? .neutralPen
    }

    public var effectiveInputPolicy: TouchInputPolicy {
        if workspaceTool == .readSelect || workspaceTool == .occlusionCapture {
            return .passThroughToReader
        }
        return allowFingerWriting ? .pencilOrFinger : .pencilOnly
    }

    public let strokeEditor = StrokeEditor()
    public let arcController = ArcPaletteController()
    public let databaseStore: UserDatabaseStore
    public let diagnostics: DiagnosticsTracker

    @ObservationIgnored public var activeDocumentFingerprint: String = ""
    @ObservationIgnored public var activePageIndexProvider: () -> Int = { 0 }
    @ObservationIgnored public var highlightsSnapshotProvider: () -> [TextHighlightAnnotation] = { [] }
    @ObservationIgnored public var speakActiveHoverIfAvailable: () -> Bool = { false }
    @ObservationIgnored public var onShowBanner: ((String) -> Void)?

    private let shouldPersistDefaults: Bool
    @ObservationIgnored
    private var annotationSaveTask: Task<Void, Never>? {
        didSet { taskBag.store(annotationSaveTask, forKey: "annotationSave") }
    }
    @ObservationIgnored
    private nonisolated let taskBag = WorkspaceTaskBag()

    private static let keyEraserMode = "yuewen.eraser_mode.v1"
    private static let keyEraserRadius = "yuewen.eraser_radius.v1"

    public static let availableInkColors: [(name: String, hex: String)] = [
        ("墨黑", "#1B232E"),
        ("海蓝", "#1E5494"),
        ("朱红", "#B83C2F"),
        ("黛绿", "#1F513F"),
        ("琥珀", "#D99B16")
    ]

    public static let availableStrokeWeights: [(name: String, width: CGFloat)] = [
        ("细", 1.6),
        ("中", 2.4),
        ("粗", 3.6)
    ]

    public static let availableEraserSizes: [(name: String, radius: CGFloat)] = [
        ("小", 10.0),
        ("中", 18.0),
        ("大", 32.0)
    ]

    public init(
        databaseStore: UserDatabaseStore,
        diagnostics: DiagnosticsTracker,
        shouldPersistDefaults: Bool = true
    ) {
        self.databaseStore = databaseStore
        self.diagnostics = diagnostics
        self.shouldPersistDefaults = shouldPersistDefaults

        if shouldPersistDefaults {
            if let rawEraser = UserDefaults.standard.string(forKey: Self.keyEraserMode),
               let parsedEraser = EraserMode(rawValue: rawEraser) {
                self.eraserMode = parsedEraser
            }
            let savedR = UserDefaults.standard.double(forKey: Self.keyEraserRadius)
            if savedR >= 6.0 && savedR <= 64.0 {
                self.eraserScreenRadius = CGFloat(savedR)
            }
        }
        arcController.currentInkHex = brushHexColor
    }

    deinit {
        taskBag.cancelAll()
    }

    public func cancelPendingTasks() {
        annotationSaveTask?.cancel()
        annotationSaveTask = nil
        taskBag.cancelAll()
    }

    public func resetForNewDocument(fingerprint: String) {
        annotationSaveTask?.cancel()
        activeDocumentFingerprint = fingerprint
        strokeEditor.replaceAllStrokes([])
        diagnostics.updateStrokeStats(strokes: 0, samples: 0)
        syncArcControllerUndoFlags()
        canvasRevisionToken += 1
    }

    public func commitCrossPageStrokeGroup(_ strokes: [StrokeRecord]) {
        guard !strokes.isEmpty else { return }
        strokeEditor.addStrokeGroup(strokes)
        onCanvasStrokeMutated()
        canvasRevisionToken += 1
    }

    public func onCanvasStrokeMutated() {
        diagnostics.updateStrokeStats(strokes: strokeEditor.strokes.count, samples: strokeEditor.totalSampleCount)
        syncArcControllerUndoFlags()
        scheduleAnnotationSave()
    }

    public func undoStroke() {
        strokeEditor.undo()
        onCanvasStrokeMutated()
        canvasRevisionToken += 1
    }

    public func redoStroke() {
        strokeEditor.redo()
        onCanvasStrokeMutated()
        canvasRevisionToken += 1
    }

    public func clearCurrentPageStrokes() {
        let pageIndex = activePageIndexProvider()
        strokeEditor.clearStrokes(onPage: pageIndex)
        onCanvasStrokeMutated()
        canvasRevisionToken += 1
        onShowBanner?("已清空第 \(pageIndex + 1) 页手写（可撤销）")
    }

    public func clearAllStrokes() {
        strokeEditor.clearAll()
        onCanvasStrokeMutated()
        canvasRevisionToken += 1
    }

    public func toggleRuler(in viewportSize: CGSize? = nil) {
        rulerState.isVisible.toggle()
        if rulerState.isVisible, let viewportSize, viewportSize.width > 120, viewportSize.height > 120 {
            rulerState.center = CGPoint(x: viewportSize.width * 0.5, y: viewportSize.height * 0.52)
        }
    }

    public func cycleInkColor() {
        let palette = Self.availableInkColors
        if let idx = palette.firstIndex(where: { $0.hex.caseInsensitiveCompare(brushHexColor) == .orderedSame }) {
            brushHexColor = palette[(idx + 1) % palette.count].hex
        } else {
            brushHexColor = palette[0].hex
        }
    }

    public func handleArcSlotSelection(_ slot: ArcPaletteSlotKind) {
        switch slot {
        case .fountainPen:
            workspaceTool = .fountainPen
            arcController.close()
        case .brushPen:
            workspaceTool = .brushPen
            arcController.close()
        case .neutralPen:
            workspaceTool = .neutralPen
            arcController.close()
        case .highlighter:
            workspaceTool = .highlighter
            arcController.close()
        case .inkColor:
            cycleInkColor()
        case .lasso:
            workspaceTool = .lasso
            arcController.close()
        case .geometryAssist:
            geometryAssistEnabled.toggle()
            arcController.close()
        case .precisionTarget:
            workspaceTool = .graphitePencil
            arcController.close()
        case .eraser:
            workspaceTool = .eraser
            arcController.close()
        }
    }

    public func handleOuterArcSlotSelection(_ slot: ArcPaletteOuterSlotKind) {
        switch slot {
        case .undo:
            undoStroke()
        case .redo:
            redoStroke()
        case .rulerToggle:
            toggleRuler()
            arcController.close()
        case .readSelect:
            workspaceTool = .readSelect
            arcController.close()
        case .occlusionCapture:
            let nextTool: WorkspaceTool = (workspaceTool == .occlusionCapture) ? previousNonEraserOrOtherTool : .occlusionCapture
            workspaceTool = nextTool
            if nextTool == .occlusionCapture {
                isInkDrawerOpen = false
            }
            arcController.close()
        case .paletteTune:
            isInkDrawerOpen.toggle()
            cycleInkColor()
        }
    }

    public func executePencilShortcut(
        _ action: PencilShortcutAction,
        at location: CGPoint?,
        containerBounds: CGRect
    ) {
        if (action == .followSystem || action == .toggleArcPalette), speakActiveHoverIfAvailable() {
            arcController.triggerSelectionFeedback()
            return
        }

        switch action {
        case .followSystem, .toggleArcPalette:
            let center = location ?? CGPoint(x: containerBounds.midX, y: containerBounds.midY)
            arcController.toggle(at: center, within: containerBounds)
        case .switchEraser:
            if workspaceTool == .eraser {
                workspaceTool = previousNonEraserOrOtherTool == .eraser ? .neutralPen : previousNonEraserOrOtherTool
            } else {
                workspaceTool = .eraser
            }
        case .switchPrevious:
            workspaceTool = previousNonEraserOrOtherTool
        case .undo:
            undoStroke()
        case .ignore:
            break
        }
    }

    public func syncArcControllerUndoFlags() {
        arcController.canUndo = strokeEditor.canUndo
        arcController.canRedo = strokeEditor.canRedo
        arcController.currentInkHex = brushHexColor
        arcController.geometryAssistActive = geometryAssistEnabled
        if let slot = ArcPaletteSlotKind(rawValue: workspaceTool.rawValue) {
            arcController.selectedSlot = slot
        } else if workspaceTool == .graphitePencil {
            arcController.selectedSlot = .precisionTarget
        }
    }

    public func replayPencilFixture() {
        let url = Bundle.main.url(forResource: "sample_pencil_recording", withExtension: "json", subdirectory: "Fixtures")
            ?? Bundle.main.url(forResource: "sample_pencil_recording", withExtension: "json")
        guard let url,
              let data = try? Data(contentsOf: url),
              let fixture = try? JSONDecoder().decode(StrokeRecordingFixture.self, from: data) else {
            return
        }
        let stroke = StrokeRecord(
            pageIndex: activePageIndexProvider(),
            brush: fixture.brush,
            baseWidth: fixture.baseWidth,
            hexColor: fixture.hexColor,
            alpha: fixture.brush == .highlighter ? 0.34 : 1.0,
            samples: fixture.toConfirmedSamples()
        )
        strokeEditor.addStroke(stroke)
        onCanvasStrokeMutated()
        canvasRevisionToken += 1
    }

    public func scheduleAnnotationSave() {
        let docID = activeDocumentFingerprint
        guard !docID.isEmpty else { return }
        let strokesCopy = strokeEditor.strokes
        let highlightsCopy = highlightsSnapshotProvider()
        annotationSaveTask?.cancel()
        annotationSaveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 120_000_000)
            guard !Task.isCancelled, let self else { return }
            await self.databaseStore.saveAnnotations(documentID: docID, strokes: strokesCopy, highlights: highlightsCopy)
        }
    }
}
