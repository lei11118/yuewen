import PDFKit
import SwiftUI
import UIKit
import XCTest
@testable import YuewenPrototype

@MainActor
final class WorkspaceResponsivenessTests: XCTestCase {

    private func makeHostedWindow<Content: View>(rootView: Content, size: CGSize = CGSize(width: 1024, height: 1366)) -> (UIWindow, UIHostingController<Content>) {
        let controller = UIHostingController(rootView: rootView)
        let window = UIWindow(frame: CGRect(origin: .zero, size: size))
        window.rootViewController = controller
        window.makeKeyAndVisible()
        controller.view.frame = window.bounds
        controller.view.layoutIfNeeded()
        return (window, controller)
    }

    private func pumpMainRunLoop(seconds: TimeInterval = 0.03) {
        RunLoop.current.run(until: Date().addingTimeInterval(seconds))
    }

    private func teardownWindow(_ window: UIWindow) {
        window.isHidden = true
        window.rootViewController = nil
    }

    func testPencilCanvasEmptyHidingAndLayoutIdempotence() throws {
        let url = try XCTUnwrap(
            Bundle.main.url(forResource: "sample_pencil_recording", withExtension: "json", subdirectory: "Fixtures")
                ?? Bundle.main.url(forResource: "sample_pencil_recording", withExtension: "json")
        )
        let fixture = try JSONDecoder().decode(StrokeRecordingFixture.self, from: Data(contentsOf: url))

        let editor = StrokeEditor()
        let diagnostics = DiagnosticsTracker()
        let canvas = PencilCanvasView(pageIndex: 0, pageMediaBounds: CGRect(x: 0, y: 0, width: 612, height: 792), editor: editor)
        canvas.diagnostics = diagnostics

        let host = UIViewController()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 612, height: 792))
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { teardownWindow(window) }

        canvas.frame = window.bounds
        host.view.addSubview(canvas)
        host.view.layoutIfNeeded()

        XCTAssertTrue(canvas.isMetalLayerHidden, "无笔迹的空白页必须隐藏 MTKView，禁止占用 GPU Drawable 造成阻塞")

        let baselineSchedules = canvas.renderScheduleCount
        for _ in 0..<10 {
            canvas.setNeedsLayout()
            canvas.layoutIfNeeded()
        }
        XCTAssertEqual(canvas.renderScheduleCount, baselineSchedules, "相同尺寸下重复 layoutSubviews 不得反复触发重绘")

        canvas.replayFixture(fixture)
        pumpMainRunLoop(seconds: 0.02)
        XCTAssertFalse(canvas.isMetalLayerHidden, "存在笔迹后必须显示 MTKView 并异步调度绘制")
        XCTAssertGreaterThan(canvas.renderScheduleCount, baselineSchedules)

        let postReplaySchedules = canvas.renderScheduleCount
        canvas.setNeedsLayout()
        canvas.layoutIfNeeded()
        XCTAssertEqual(canvas.renderScheduleCount, postReplaySchedules)

        editor.undo()
        canvas.syncFromEditor(forceInvalidate: false)
        XCTAssertTrue(canvas.isMetalLayerHidden, "撤销全部笔迹回到空页后应释放离屏资源并重新隐藏 MTKView")
    }

    func testIntegratedPDFWorkspaceViewMarkupStabilityAndDiffing() throws {
        let pdfURL = try XCTUnwrap(
            Bundle.main.url(forResource: "clean_single_column", withExtension: "pdf", subdirectory: "Fixtures")
                ?? Bundle.main.url(forResource: "clean_single_column", withExtension: "pdf")
        )
        let editor = StrokeEditor()
        let diagnostics = DiagnosticsTracker()

        func makeRepresentable(tool: WritingToolMode, policy: TouchInputPolicy, revision: Int) -> IntegratedPDFWorkspaceView {
            IntegratedPDFWorkspaceView(
                documentURL: pdfURL,
                documentFingerprint: "test-doc",
                editor: editor,
                diagnostics: diagnostics,
                toolMode: tool,
                inputPolicy: policy,
                brushHexColor: "#1E293B",
                baseWidth: 2.4,
                granularity: .word,
                activeSelection: nil,
                savedHighlights: [],
                revisionToken: revision,
                onSelectTextAtPoint: { _, _ in },
                onSelectTextRange: { _, _, _ in },
                onCanvasMutated: {}
            )
        }

        let initial = makeRepresentable(tool: .neutralPen, policy: .pencilOnly, revision: 0)
        let coordinator = initial.makeCoordinator()

        let host = UIViewController()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 900, height: 1200))
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { teardownWindow(window) }

        let pdfView = PDFView(frame: window.bounds)
        pdfView.autoScales = true
        pdfView.displayMode = .singlePageContinuous
        pdfView.displayDirection = .vertical
        pdfView.isInMarkupMode = true
        pdfView.pageOverlayViewProvider = coordinator.overlayProvider

        let tap = UITapGestureRecognizer(target: coordinator, action: #selector(IntegratedPDFWorkspaceView.Coordinator.handleTap(_:)))
        tap.cancelsTouchesInView = false
        tap.delegate = coordinator
        pdfView.addGestureRecognizer(tap)

        let longPress = UILongPressGestureRecognizer(target: coordinator, action: #selector(IntegratedPDFWorkspaceView.Coordinator.handleLongPressDrag(_:)))
        longPress.delegate = coordinator
        pdfView.addGestureRecognizer(longPress)

        coordinator.pdfView = pdfView
        coordinator.tapRecognizer = tap
        coordinator.longPressRecognizer = longPress

        host.view.addSubview(pdfView)
        coordinator.applyUpdate(initial, pdfView: pdfView, isInitialSetup: true)
        host.view.layoutIfNeeded()
        pumpMainRunLoop(seconds: 0.05)

        // 若首次布局后 UIScrollView 才挂载完成，补齐一次稳定态更新后再统计幂等性
        coordinator.applyUpdate(initial, pdfView: pdfView, isInitialSetup: false)

        XCTAssertTrue(pdfView.isInMarkupMode)
        XCTAssertNotNil(pdfView.document)
        XCTAssertFalse(pdfView.autoScales, "PDF 必须关闭 autoScales，严禁自动居中或布局变化后重置用户位置")
        let scrollView = try XCTUnwrap(pdfView.subviews.compactMap { $0 as? UIScrollView }.first)
        XCTAssertGreaterThanOrEqual(scrollView.contentInset.left, 200, "PDF 必须配置自由拖曳水平留白边距，避免强制贴中回弹")

        // 1. 相同参数连续触发 30 次 updateUIView（模拟开关弹窗/翻译卡片变化）：不得做任何多余刷新
        let countAfterSetup = coordinator.updateInvocationCount
        for _ in 0..<30 {
            let same = makeRepresentable(tool: .neutralPen, policy: .pencilOnly, revision: 0)
            coordinator.applyUpdate(same, pdfView: pdfView, isInitialSetup: false)
        }
        XCTAssertEqual(coordinator.updateInvocationCount, countAfterSetup, "无变化的状态刷新绝不得触发重绘或重建叠加层")

        // 2. 切换至「选词」模式：isInMarkupMode 必须始终保持 true，选词手势与单指滚动可用
        let readSelect = makeRepresentable(tool: .neutralPen, policy: .passThroughToReader, revision: 0)
        coordinator.applyUpdate(readSelect, pdfView: pdfView, isInitialSetup: false)
        XCTAssertTrue(pdfView.isInMarkupMode)
        XCTAssertTrue(tap.isEnabled)
        XCTAssertEqual(scrollView.panGestureRecognizer.minimumNumberOfTouches, 1)

        if let overlay = coordinator.overlayProvider.overlayViewIfCreated(forPageIndex: 0) {
            XCTAssertNil(overlay.hitTest(CGPoint(x: 40, y: 40), with: nil), "选词模式下叠加层必须将触摸透传给 PDFView")
        }

        // 3. 切换至「橡皮 + 手指可写」：双指滚动，单指/Pencil 路由给擦除画布
        let fingerWrite = makeRepresentable(tool: .eraser, policy: .pencilOrFinger, revision: 0)
        coordinator.applyUpdate(fingerWrite, pdfView: pdfView, isInitialSetup: false)
        XCTAssertTrue(pdfView.isInMarkupMode)
        XCTAssertEqual(scrollView.panGestureRecognizer.minimumNumberOfTouches, 2)

        if let overlay = coordinator.overlayProvider.overlayViewIfCreated(forPageIndex: 0) {
            XCTAssertTrue(overlay.hitTest(CGPoint(x: 40, y: 40), with: nil) === overlay.pencilCanvasView)
        }
    }

    func testPrototypeRootViewAndLabSheetRapidButtonSwitchingDoesNotFreezeMainThread() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("yuewen_ui_test_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let testDB = UserDatabaseStore(databaseURL: tempDir.appendingPathComponent("ui_test.sqlite"))
        let model = PrototypeWorkspaceModel(
            databaseStore: testDB,
            assetsDirectory: tempDir.appendingPathComponent("Assets", isDirectory: true),
            shouldLoadDefaults: false
        )
        let rootView = PrototypeRootView(model: model)
        let (window, _) = makeHostedWindow(rootView: rootView)
        defer { teardownWindow(window) }

        pumpMainRunLoop(seconds: 0.08)

        let switchStart = CFAbsoluteTimeGetCurrent()
        // 连续 5 轮切换全部 5 个工具、颜色/笔粗与手指书写开关，同时呼出与边缘延展弧形工具盘，绝不得阻塞主线程
        for _ in 0..<5 {
            for tool in WorkspaceTool.allCases {
                model.workspaceTool = tool
                pumpMainRunLoop(seconds: 0.01)
            }
            model.cycleInkColor()
            model.allowFingerWriting.toggle()
            pumpMainRunLoop(seconds: 0.01)
        }

        // 测试弧形工具盘真实宿主渲染及 Pencil 悬浮边缘伸长、选取与收起
        let paletteCenter = CGPoint(x: 500, y: 500)
        model.arcController.open(at: paletteCenter, within: window.bounds)
        pumpMainRunLoop(seconds: 0.03)
        XCTAssertTrue(model.arcController.machine.isPresented)
        XCTAssertEqual(model.arcController.machine.revealedSlotIndices, [2, 3, 4, 5])

        let radEdge = -90.0 * .pi / 180.0
        let edgePoint = CGPoint(x: paletteCenter.x + cos(radEdge) * ArcPaletteStateMachine.innerRadius, y: paletteCenter.y + sin(radEdge) * ArcPaletteStateMachine.innerRadius)
        model.arcController.handlePencilHover(at: edgePoint, isPencilHover: true)
        let radEraser = -22.5 * .pi / 180.0
        model.arcController.handlePencilHover(
            at: CGPoint(x: paletteCenter.x + cos(radEraser) * ArcPaletteStateMachine.innerRadius, y: paletteCenter.y + sin(radEraser) * ArcPaletteStateMachine.innerRadius),
            isPencilHover: true
        )
        pumpMainRunLoop(seconds: 0.02)
        XCTAssertTrue(model.arcController.machine.isSlotRevealed(8))
        model.handleOuterArcSlotSelection(.readSelect)
        XCTAssertEqual(model.workspaceTool, .readSelect)
        XCTAssertFalse(model.arcController.machine.isPresented)

        // 验证 Squeeze 优先朗读语义与弧盘隔离：悬停有词时不唤起弧盘，离开悬停时按捏才召唤双层弧盘
        await model.loadPageLayer(pageIndex: 0)
        if let firstWord = model.currentPageLayer?.originalRuns.first(where: { $0.text.count > 3 }) {
            let hoverResult = HoverLookupEngine.resolveHover(
                at: PDFPagePoint(x: firstWord.bounds.cgRect.midX, y: firstWord.bounds.cgRect.midY),
                in: model.currentPageLayer!,
                documentFingerprint: model.currentDocumentFingerprint
            )
            model.hoverLookupTarget = hoverResult
            model.arcController.close()
            model.executePencilShortcut(.toggleArcPalette, at: CGPoint(x: 420, y: 420), containerBounds: CGRect(x: 0, y: 0, width: 1024, height: 1366))
            XCTAssertFalse(model.arcController.machine.isPresented, "悬停识别到词/词组时轻捏必须自动朗读，不得误弹工具弧盘")
            XCTAssertEqual(model.lastSpokenHoverText, hoverResult?.spokenText)
            model.clearHoverLookup()
        }

        // 回放样本并测试撤销/重做/选词/高亮按钮动作链
        model.workspaceTool = .neutralPen
        model.replayPencilFixture()
        pumpMainRunLoop(seconds: 0.02)
        XCTAssertEqual(model.strokeEditor.strokes.count, 1)

        model.undoStroke()
        pumpMainRunLoop(seconds: 0.01)
        XCTAssertEqual(model.strokeEditor.strokes.count, 0)

        model.redoStroke()
        pumpMainRunLoop(seconds: 0.01)
        XCTAssertEqual(model.strokeEditor.strokes.count, 1)

        await model.loadPageLayer(pageIndex: 0)
        model.handleTapSelection(pageIndex: 0, pagePoint: PDFPagePoint(x: 150, y: 680))
        pumpMainRunLoop(seconds: 0.05)
        model.copyCurrentSelectionToPasteboard()
        model.addHighlightFromCurrentSelection()
        pumpMainRunLoop(seconds: 0.02)

        let rootElapsed = CFAbsoluteTimeGetCurrent() - switchStart
        XCTAssertLessThan(rootElapsed, 5.5, "高频切换工具栏与交互操作出现异常阻塞（耗时 \(rootElapsed)s）")

        // 验证硬质雨玻/液态水滴首页与超净阅读界面均可零死循环挂载，且空闲状态不触发渲染循环
        let idleFramesBefore = model.diagnostics.recentFrameTimesMs.count
        model.isReaderActive = true
        model.rulerState.isVisible = true
        model.isCapsuleExpanded = true
        model.isInkDrawerOpen = true
        pumpMainRunLoop(seconds: 0.12)
        let idleFramesAfter = model.diagnostics.recentFrameTimesMs.count
        XCTAssertEqual(idleFramesAfter, idleFramesBefore, "阅读与胶囊界面空闲期绝不能触发 draw(in:) -> @Observable 无限刷新循环")

        let panels: [(String, AnyView)] = [
            ("Home", AnyView(HomeLibraryView(model: model, onTapOpenDocuments: {}, onOpenBackdropSettings: { _ in }, onOpenDictionary: { _ in }, onOpenBackupSettings: { _ in }))),
            ("Reader", AnyView(FluidReaderStageView(model: model, onTapOpenDocumentPicker: {}, onExportPDFURL: { _ in }))),
            ("Backdrop", AnyView(BackdropSettingsView(model: model, onOpenBackupSettings: {}, onClose: {}))),
            ("Dictionary", AnyView(PersonalDictionarySheet(model: model))),
            ("Search", AnyView(GlobalSearchSheet(model: model))),
            ("Settings", AnyView(BackupAndSettingsSheet(model: model)))
        ]
        for (name, view) in panels {
            let t0 = CFAbsoluteTimeGetCurrent()
            let (sheetWin, _) = makeHostedWindow(rootView: view, size: CGSize(width: 900, height: 1100))
            pumpMainRunLoop(seconds: 0.03)
            teardownWindow(sheetWin)
            XCTAssertLessThan(CFAbsoluteTimeGetCurrent() - t0, 1.2, "\(name) 视图挂载耗时异常")
        }

        // 先释放主窗口与事件循环，再彻底关闭模型后台任务和 SQLite 连接，避免删除 tempDir 时产生 vnode unlinked while in use 警告
        teardownWindow(window)
        pumpMainRunLoop(seconds: 0.05)
        await model.shutdownForTeardown()
    }
}
