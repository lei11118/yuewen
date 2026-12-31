import Metal
import StrokeShaderTypes
import UIKit
import XCTest
@testable import YuewenPrototype

@MainActor
final class B3StrokeEngineTests: XCTestCase {

    private func fixtureRecording() throws -> StrokeRecordingFixture {
        let url = Bundle.main.url(forResource: "sample_pencil_recording", withExtension: "json", subdirectory: "Fixtures")
            ?? Bundle.main.url(forResource: "sample_pencil_recording", withExtension: "json")
        let resolved = try XCTUnwrap(url, "Missing sample_pencil_recording.json")
        let data = try Data(contentsOf: resolved)
        return try JSONDecoder().decode(StrokeRecordingFixture.self, from: data)
    }

    func testReplayFixtureGeometryAndPersistenceIsolation() throws {
        let fixture = try fixtureRecording()
        let confirmed = fixture.toConfirmedSamples()
        XCTAssertEqual(confirmed.count, 120)

        let stroke = StrokeRecord(
            pageIndex: fixture.pageIndex,
            brush: fixture.brush,
            baseWidth: fixture.baseWidth,
            hexColor: fixture.hexColor,
            alpha: 1.0,
            samples: confirmed
        )

        // Codable 往返测试，确认持久化模型完整保存原始采样
        let encoded = try JSONEncoder().encode(stroke)
        let decoded = try JSONDecoder().decode(StrokeRecord.self, from: encoded)
        XCTAssertEqual(decoded.samples.count, confirmed.count)

        let vertices = StrokeGeometryBuilder.buildTriangleVertices(
            samples: decoded.samples,
            predictedTail: [TransientPredictedSample(point: PDFPagePoint(x: 320, y: 400), force: 0.4)],
            brush: decoded.brush,
            baseWidth: decoded.baseWidth,
            colorSIMD: StrokeGeometryBuilder.simdColor(hex: decoded.hexColor, alpha: decoded.alpha),
            pointConverter: { $0.cgPoint }
        )

        XCTAssertGreaterThan(vertices.count, 100)
        XCTAssertEqual(vertices.count % 3, 0, "三角网格顶点数必须为 3 的整数倍")
        for v in vertices {
            XCTAssertFalse(v.position.x.isNaN || v.position.y.isNaN)
            XCTAssertFalse(v.position.x.isInfinite || v.position.y.isInfinite)
        }
    }

    func testStrokeEditorLassoMoveEraserAndUndoRedo() throws {
        let fixture = try fixtureRecording()
        let editor = StrokeEditor()

        let stroke = StrokeRecord(
            pageIndex: 0,
            brush: .neutralPen,
            baseWidth: 2.4,
            hexColor: "#1E293B",
            alpha: 1.0,
            samples: fixture.toConfirmedSamples()
        )
        editor.addStroke(stroke)
        XCTAssertEqual(editor.strokes.count, 1)

        // 套索框选所有点（样本范围为 x: 80..300, y: 140..450）
        editor.beginLasso(at: PDFPagePoint(x: 40, y: 100))
        editor.appendLassoPoint(PDFPagePoint(x: 360, y: 100))
        editor.appendLassoPoint(PDFPagePoint(x: 360, y: 500))
        editor.appendLassoPoint(PDFPagePoint(x: 40, y: 500))
        editor.finishLassoSelection()
        XCTAssertEqual(editor.selectedStrokeIDs, [stroke.id])

        // 移动并提交 Undo
        let moveDelta = PDFPagePoint(x: 25, y: -15)
        editor.translateSelectedStrokes(by: moveDelta, recordUndo: false)
        editor.commitMoveUndo(totalDelta: moveDelta)
        XCTAssertEqual(editor.strokes[0].translationOffset.x, 25, accuracy: 0.001)

        // Undo 移动 -> 恢复原位
        editor.undo()
        XCTAssertEqual(editor.strokes[0].translationOffset.x, 0, accuracy: 0.001)

        // Redo 移动 -> 再偏移
        editor.redo()
        XCTAssertEqual(editor.strokes[0].translationOffset.x, 25, accuracy: 0.001)

        // 橡皮擦命中平移后的第一点
        let shiftedFirst = editor.strokes[0].translatedPoint(for: editor.strokes[0].samples[0])
        XCTAssertTrue(editor.eraseStrokes(near: shiftedFirst, radius: 8.0))
        XCTAssertEqual(editor.strokes.count, 0)

        editor.undo()
        XCTAssertEqual(editor.strokes.count, 1)
    }

    func testCoordinateTransformRoundTripAcrossZoomLevels() {
        let media = CGRect(x: 0, y: 0, width: 612, height: 792)
        let testPoints = [
            PDFPagePoint(x: 72, y: 720),
            PDFPagePoint(x: 306, y: 396),
            PDFPagePoint(x: 540, y: 90)
        ]

        for scale in [0.5, 1.0, 2.5, 4.0] as [CGFloat] {
            let overlay = CGRect(x: 0, y: 0, width: 612 * scale, height: 792 * scale)
            let tf = PageCoordinateTransform(pageMediaBounds: media, overlayBounds: overlay)
            for pt in testPoints {
                let viewPt = tf.toOverlayPoint(pt)
                let back = tf.toPagePoint(viewPt)
                XCTAssertEqual(back.x, pt.x, accuracy: 0.001)
                XCTAssertEqual(back.y, pt.y, accuracy: 0.001)
            }
        }
    }

    func testMetalShaderPipelineAvailability() {
        if let device = MTLCreateSystemDefaultDevice() {
            let renderer = MetalStrokeRenderer()
            XCTAssertNotNil(device)
            XCTAssertTrue(renderer.isMetalAvailable, "Metal Shader 与渲染管线必须能在 Apple Silicon 环境中成功编译加载")
            let stageInk = ViewportVectorInkView(frame: CGRect(x: 0, y: 0, width: 1024, height: 1366))
            XCTAssertTrue(stageInk.isMetalReady, "视口原生分辨率纯矢量渲染器必须正常编译挂载 Metal 管线")
        }
    }

    func testLosslessStrokePreservesSubPixelSamplesRawForceAndZoomScale() {
        let samples = [
            RawTouchSample(point: PDFPagePoint(x: 100.00, y: 100.00), timestamp: 0.00, force: 0.15),
            RawTouchSample(point: PDFPagePoint(x: 100.05, y: 100.04), timestamp: 0.01, force: 0.95),
            RawTouchSample(point: PDFPagePoint(x: 100.12, y: 100.09), timestamp: 0.02, force: 0.20),
            RawTouchSample(point: PDFPagePoint(x: 105.00, y: 102.00), timestamp: 0.03, force: 0.80)
        ]

        let nodes1x = StrokeGeometryBuilder.buildDenseCurveNodes(
            samples: samples,
            brush: .neutralPen,
            baseWidth: 2.0,
            widthScale: 1.0,
            pointConverter: { $0.cgPoint }
        )
        // 验证 <0.25pt 的精细笔触采样点被完整保留（绝不丢点压缩）
        XCTAssertTrue(nodes1x.contains { hypot($0.pt.x - 100.05, $0.pt.y - 100.04) < 0.001 })
        XCTAssertTrue(nodes1x.contains { hypot($0.pt.x - 100.12, $0.pt.y - 100.09) < 0.001 })

        // 验证 4× 放大下视口矢量节点坐标与线宽严格等比放大，无压缩变形
        let nodes4x = StrokeGeometryBuilder.buildDenseCurveNodes(
            samples: samples,
            brush: .neutralPen,
            baseWidth: 2.0,
            widthScale: 4.0,
            pointConverter: { CGPoint(x: $0.x * 4.0, y: $0.y * 4.0) }
        )
        XCTAssertEqual(nodes4x.first!.halfWidth, nodes1x.first!.halfWidth * 4.0, accuracy: 0.01)
        XCTAssertEqual(nodes4x.last!.halfWidth, nodes1x.last!.halfWidth * 4.0, accuracy: 0.01)
    }

    func testPencilCanvasGestureTouchRoutingAndNonNilHitTest() {
        let canvas = PencilCanvasView(pageIndex: 0, pageMediaBounds: CGRect(x: 0, y: 0, width: 612, height: 792))
        canvas.frame = CGRect(x: 0, y: 0, width: 612, height: 792)
        canvas.layoutIfNeeded()

        // 1. 默认 pencilOnly 模式下：即便 event == nil（UIKit 首次 hitTest 时机），hitTest 绝不能返回 nil，且手势仅允许 .pencil
        canvas.inputPolicy = .pencilOnly
        XCTAssertTrue(canvas.hitTest(CGPoint(x: 100, y: 100), with: nil) === canvas)
        XCTAssertTrue(canvas.isCaptureGestureEnabled)
        XCTAssertEqual(canvas.activeAllowedTouchTypes, [NSNumber(value: UITouch.TouchType.pencil.rawValue)])

        // 2. 开启“手指可写”后：手势同时接收 .pencil 与 .direct
        canvas.inputPolicy = .pencilOrFinger
        XCTAssertTrue(canvas.hitTest(CGPoint(x: 100, y: 100), with: nil) === canvas)
        XCTAssertTrue(canvas.isCaptureGestureEnabled)
        XCTAssertEqual(
            Set(canvas.activeAllowedTouchTypes),
            Set([
                NSNumber(value: UITouch.TouchType.pencil.rawValue),
                NSNumber(value: UITouch.TouchType.direct.rawValue)
            ])
        )

        // 3. 切回“选词阅读”模式后：禁用书写捕获手势且 hitTest 透传给底层 PDFView
        canvas.inputPolicy = .passThroughToReader
        XCTAssertFalse(canvas.isCaptureGestureEnabled)
        XCTAssertNil(canvas.hitTest(CGPoint(x: 100, y: 100), with: nil))
    }

    func testSmoothCatmullRomSubdivisionCornerPreservationAndTiltRollResponse() {
        // 带急转折的“L”形折线测试：曲线段应加密平滑，90° 急拐点必须保持清晰笔锋
        let samples = [
            RawTouchSample(point: PDFPagePoint(x: 50, y: 100), timestamp: 0.00, force: 0.4, altitudeAngle: 0.8, azimuthAngle: 0, rollAngle: 0.0),
            RawTouchSample(point: PDFPagePoint(x: 100, y: 108), timestamp: 0.01, force: 0.6, altitudeAngle: 0.8, azimuthAngle: 0, rollAngle: 0.0),
            RawTouchSample(point: PDFPagePoint(x: 150, y: 112), timestamp: 0.02, force: 0.7, altitudeAngle: 0.8, azimuthAngle: 0, rollAngle: 0.0),
            RawTouchSample(point: PDFPagePoint(x: 150, y: 220), timestamp: 0.04, force: 0.8, altitudeAngle: 0.8, azimuthAngle: 0, rollAngle: 0.0)
        ]

        let dense = StrokeGeometryBuilder.buildDenseCurveNodes(
            samples: samples,
            brush: .neutralPen,
            baseWidth: 2.4,
            pointConverter: { $0.cgPoint }
        )
        XCTAssertGreaterThan(dense.count, samples.count * 4, "向心 Catmull-Rom 加密应产出光滑致密节点")
        XCTAssertTrue(dense.contains(where: { $0.isSharpCorner }), "直角转折必须被检测并保留")

        let verts = StrokeGeometryBuilder.buildTriangleVertices(
            samples: samples,
            brush: .neutralPen,
            baseWidth: 2.4,
            colorSIMD: StrokeGeometryBuilder.simdColor(hex: "#1E293B", alpha: 1.0),
            pointConverter: { $0.cgPoint }
        )
        XCTAssertEqual(verts.count % 3, 0)
        XCTAssertTrue(verts.allSatisfy { $0.halfWidth > 0 && !$0.localCoord.x.isNaN && !$0.localCoord.y.isNaN })

        // 验证 Apple Pencil Pro rollAngle 对荧光笔宽度的响应
        let wFlat = StrokeGeometryBuilder.effectiveWidth(brush: .highlighter, baseWidth: 2.4, force: 0.5, speed: 100, altitude: 1.0, roll: 0.0)
        let wRolled = StrokeGeometryBuilder.effectiveWidth(brush: .highlighter, baseWidth: 2.4, force: 0.5, speed: 100, altitude: 1.0, roll: .pi / 2)
        XCTAssertNotEqual(wFlat, wRolled, accuracy: 0.05)

        // 验证停笔前后矢量宽度连续无突发收缩（Writing == Stopped）
        let tailPred = [TransientPredictedSample(point: PDFPagePoint(x: 152, y: 245), force: 0.8)]
        let denseWriting = StrokeGeometryBuilder.buildDenseCurveNodes(
            samples: samples,
            predictedTail: tailPred,
            brush: .neutralPen,
            baseWidth: 2.4,
            pointConverter: { $0.cgPoint }
        )
        XCTAssertGreaterThan(denseWriting.count, dense.count)
        XCTAssertEqual(dense.last!.halfWidth, dense[dense.count - 2].halfWidth, accuracy: 0.25, "抬笔清空预测点后末端线宽不得突兀细缩")

        // 验证荧光笔色板默认暖黄与自定义选色兼容
        XCTAssertEqual(PencilCanvasView.resolvedStrokeHex(tool: .highlighter, brushHexColor: "#1B232E"), "#FACC15")
        XCTAssertEqual(PencilCanvasView.resolvedStrokeHex(tool: .highlighter, brushHexColor: "#0E5A3E"), "#0E5A3E")

        // 验证弧形工具盘双向完整展翼（先顺时针展至 -9°，再逆时针展至 -252° 全 9 槽）
        let ctrl = ArcPaletteController()
        ctrl.open(at: CGPoint(x: 500, y: 500), within: CGRect(x: 0, y: 0, width: 1024, height: 1024))
        ctrl.toggleEdgeExpansion()
        ctrl.expandCounterClockwiseWing()
        XCTAssertEqual(ctrl.machine.revealedSlotIndices, Array(0..<9))
    }

    func testArcPaletteGeometryInitialFourToolsAndEdgeOnlyHoverExtensionToFullCircle() {
        var palette = ArcPaletteStateMachine()
        XCTAssertEqual(ArcPaletteStateMachine.innerRadius, 90.0)
        XCTAssertEqual(ArcPaletteStateMachine.outerRadius, 146.0)
        XCTAssertEqual(ArcPaletteStateMachine.allSlots.count, 9)
        XCTAssertEqual(ArcPaletteStateMachine.outerSlots.count, 6)

        let bounds = CGRect(x: 0, y: 0, width: 1024, height: 1024)
        let center = CGPoint(x: 500, y: 500)
        palette.open(at: center, within: bounds)

        // 1. 初始居中显示 4 枚工具 [2, 3, 4, 5]（覆盖 [-198°, -90°]），左右外翼默认隐藏不可误触
        XCTAssertTrue(palette.isPresented)
        XCTAssertEqual(palette.totalSpanDegrees, 108.0, accuracy: 0.01)
        XCTAssertEqual(palette.revealedSlotIndices, [2, 3, 4, 5])
        XCTAssertNil(palette.hitTestRevealedSlot(at: pointOnRing(center: center, angleDeg: -76.5)), "未展开区域的隐藏工具禁止误触命中")
        XCTAssertEqual(palette.hitTestOuterSlot(at: pointOnRing(center: center, angleDeg: -136.0, radius: ArcPaletteStateMachine.outerRadius))?.kind, .readSelect)
        XCTAssertEqual(palette.hitTestOuterSlot(at: pointOnRing(center: center, angleDeg: -120.0, radius: ArcPaletteStateMachine.outerRadius))?.kind, .occlusionCapture)

        // 2. 非 Pencil 悬浮、或 Pencil 悬浮在圆心空白/环内中间槽位时绝不能展开
        _ = palette.updatePencilHover(at: center, isPencilHover: true)
        _ = palette.updatePencilHover(at: pointOnRing(center: center, angleDeg: -130.5), isPencilHover: true)
        _ = palette.updatePencilHover(at: pointOnRing(center: center, angleDeg: -157.5), isPencilHover: true)
        _ = palette.updatePencilHover(at: pointOnRing(center: center, angleDeg: -90.0), isPencilHover: false)
        XCTAssertEqual(palette.revealedSlotIndices, [2, 3, 4, 5], "未触摸到边缘或非 Pencil 悬浮时不得展开隐藏工具")

        // 3. Pencil 沿顺时针触摸 -90° 边缘并扫掠，依次显露 6 (几何规整), 7 (聚焦), 8 (橡皮)
        _ = palette.updatePencilHover(at: pointOnRing(center: center, angleDeg: -90.0), isPencilHover: true)
        XCTAssertTrue(palette.isHoveringEdgeZone)
        _ = palette.updatePencilHover(at: pointOnRing(center: center, angleDeg: -76.5), isPencilHover: true)
        XCTAssertTrue(palette.isSlotRevealed(6))
        XCTAssertFalse(palette.isSlotRevealed(8))
        _ = palette.updatePencilHover(at: pointOnRing(center: center, angleDeg: -22.5), isPencilHover: true)
        XCTAssertEqual(palette.revealedSlotIndices, [2, 3, 4, 5, 6, 7, 8])

        let hitEraser = palette.hitTestRevealedSlot(at: pointOnRing(center: center, angleDeg: -22.5))
        XCTAssertEqual(hitEraser?.kind, .eraser)

        // 验证柔和回缩回初始 4 槽
        palette.retractTemporaryWings()
        XCTAssertEqual(palette.revealedSlotIndices, [2, 3, 4, 5])
        XCTAssertEqual(palette.totalSpanDegrees, 108.0, accuracy: 0.01)

        // 4. 验证逆时针下缘 (-198°) 扫掠可依次展开 1 (铅笔/笔刷) -> 0 (墨玉钢笔)
        var ccwPalette = ArcPaletteStateMachine()
        ccwPalette.open(at: center, within: bounds)
        _ = ccwPalette.updatePencilHover(at: pointOnRing(center: center, angleDeg: -198.0), isPencilHover: true)
        _ = ccwPalette.updatePencilHover(at: pointOnRing(center: center, angleDeg: -211.5), isPencilHover: true)
        XCTAssertTrue(ccwPalette.isSlotRevealed(1))
        XCTAssertFalse(ccwPalette.isSlotRevealed(0))
        _ = ccwPalette.updatePencilHover(at: pointOnRing(center: center, angleDeg: -238.5), isPencilHover: true)
        XCTAssertTrue(ccwPalette.isSlotRevealed(0))

        // 5. 验证外圈 6 枚功能翼精准命中（含物理直尺 -152°、撤回 -184°、重做 -168°、调参 -104°）且离开延伸区后自动触发缩回
        XCTAssertEqual(
            palette.hitTestOuterSlot(at: pointOnRing(center: center, angleDeg: -184.0, radius: ArcPaletteStateMachine.outerRadius))?.kind,
            .undo
        )
        XCTAssertEqual(
            palette.hitTestOuterSlot(at: pointOnRing(center: center, angleDeg: -168.0, radius: ArcPaletteStateMachine.outerRadius))?.kind,
            .redo
        )
        XCTAssertEqual(
            palette.hitTestOuterSlot(at: pointOnRing(center: center, angleDeg: -152.0, radius: ArcPaletteStateMachine.outerRadius))?.kind,
            .rulerToggle
        )
        XCTAssertEqual(
            palette.hitTestOuterSlot(at: pointOnRing(center: center, angleDeg: -104.0, radius: ArcPaletteStateMachine.outerRadius))?.kind,
            .paletteTune
        )
        _ = palette.updatePencilHover(at: pointOnRing(center: center, angleDeg: -90.0), isPencilHover: true)
        _ = palette.updatePencilHover(at: pointOnRing(center: center, angleDeg: -55.0), isPencilHover: true)
        _ = palette.updatePencilHover(at: pointOnRing(center: center, angleDeg: -22.5), isPencilHover: true)
        XCTAssertTrue(palette.hasExtendedWings)
        _ = palette.updatePencilHover(at: CGPoint(x: 920, y: 900), isPencilHover: true)
        XCTAssertFalse(palette.isHoveringExtendedWing)
    }

    func testPhysicalRulerInfiniteRailsDetentsAndPencilEdgeSnap() {
        var ruler = PhysicalRulerState(
            isVisible: true,
            center: CGPoint(x: 500, y: 400),
            angleRadians: PhysicalRulerState.snappedAngleWithDetent(44.2 * .pi / 180.0),
            rulerThickness: 78,
            snapDistance: 26
        )
        // 44.2° 落在 45° 磁吸角阈值 2.6° 内，自动归整为 45°
        XCTAssertEqual(ruler.angleRadians * 180.0 / .pi, 45.0, accuracy: 0.01)
        XCTAssertEqual(ruler.formattedAngleText, "45°")

        let viewport = CGRect(x: 0, y: 0, width: 1024, height: 1366)
        let diag = hypot(viewport.width, viewport.height)
        let topRail = ruler.infiniteRailEndpoints(inside: viewport, edge: .top)
        let topLen = hypot(topRail.end.x - topRail.start.x, topRail.end.y - topRail.start.y)
        XCTAssertGreaterThan(topLen, diag * 2.0, "无限直尺边界长度必须远超视口对角线")

        XCTAssertTrue(ruler.hitTestRulerBody(at: CGPoint(x: 500, y: 400)))
        XCTAssertFalse(ruler.hitTestRulerBody(at: CGPoint(x: 100, y: 900)))

        // 设为水平 0° 验证上下导轨精确定向吸附
        ruler.angleRadians = 0
        // center.y=400, thickness=78 => top rail y=361, nibClearance=2 => snapped y=359
        let nearTop = CGPoint(x: 610, y: 350)
        let snap = ruler.snapPencilPoint(nearTop)
        XCTAssertEqual(snap?.railEdge, .top)
        XCTAssertEqual(snap?.snappedPoint.x ?? 0, 610, accuracy: 0.01)
        XCTAssertEqual(snap?.snappedPoint.y ?? 0, 359, accuracy: 0.01)

        // 远离直尺 80pt 时不吸附
        XCTAssertNil(ruler.snapPencilPoint(CGPoint(x: 610, y: 260)))
    }

    func testCrossPageStrokeGroupAtomicUndoRedoAndBrushPen() throws {
        let editor = StrokeEditor()
        let gid = UUID()
        let page0Slice = StrokeRecord(
            pageIndex: 0,
            brush: .brushPen,
            baseWidth: 2.6,
            hexColor: "#1E5494",
            alpha: 1.0,
            samples: [
                RawTouchSample(point: PDFPagePoint(x: 120, y: 40), timestamp: 0.01, force: 0.3),
                RawTouchSample(point: PDFPagePoint(x: 130, y: 12), timestamp: 0.02, force: 0.9)
            ],
            groupID: gid
        )
        let page1Slice = StrokeRecord(
            pageIndex: 1,
            brush: .brushPen,
            baseWidth: 2.6,
            hexColor: "#1E5494",
            alpha: 1.0,
            samples: [
                RawTouchSample(point: PDFPagePoint(x: 130, y: 780), timestamp: 0.02, force: 0.9),
                RawTouchSample(point: PDFPagePoint(x: 140, y: 740), timestamp: 0.03, force: 0.4)
            ],
            groupID: gid
        )

        let dense = StrokeGeometryBuilder.buildDenseCurveNodes(
            samples: page0Slice.samples,
            brush: .brushPen,
            baseWidth: 2.6
        ) { $0.cgPoint }
        XCTAssertGreaterThan(dense.count, 4)

        editor.addStrokeGroup([page0Slice, page1Slice])
        XCTAssertEqual(editor.strokes.count, 2)
        XCTAssertTrue(editor.canUndo)

        // 单次撤销将跨越 2 页的连续笔迹组完整撤回
        editor.undo()
        XCTAssertEqual(editor.strokes.count, 0)
        XCTAssertTrue(editor.canRedo)

        editor.redo()
        XCTAssertEqual(editor.strokes.count, 2)
        XCTAssertEqual(editor.strokes[0].groupID, gid)
        XCTAssertEqual(editor.strokes[1].groupID, gid)

        // 向后兼容不带 groupID 的历史 JSON 笔迹数据
        let legacyJSON = """
        {"id":"\(UUID().uuidString)","pageIndex":0,"brush":"neutralPen","brushVersion":1,"baseWidth":2.4,"hexColor":"#1B232E","alpha":1.0,"samples":[],"translationOffset":{"x":0,"y":0}}
        """.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(StrokeRecord.self, from: legacyJSON)
        XCTAssertNil(decoded.groupID)
    }

    func testPartialEraserSplitsStrokeAtomicSessionUndoAndPageClear() {
        let editor = StrokeEditor()
        let horizontal = StrokeRecord(
            pageIndex: 0,
            brush: .neutralPen,
            baseWidth: 2.0,
            hexColor: "#1B232E",
            alpha: 1.0,
            samples: [
                RawTouchSample(point: PDFPagePoint(x: 100, y: 200), timestamp: 0.0, force: 0.5),
                RawTouchSample(point: PDFPagePoint(x: 300, y: 200), timestamp: 0.1, force: 0.5)
            ]
        )
        let otherPageStroke = StrokeRecord(
            pageIndex: 1,
            brush: .neutralPen,
            baseWidth: 2.0,
            hexColor: "#1E5494",
            alpha: 1.0,
            samples: [
                RawTouchSample(point: PDFPagePoint(x: 100, y: 200), timestamp: 0.2, force: 0.5),
                RawTouchSample(point: PDFPagePoint(x: 200, y: 200), timestamp: 0.3, force: 0.5)
            ]
        )
        editor.addStroke(horizontal)
        editor.addStroke(otherPageStroke)

        // 开启单次擦除手势事务：先从中间切开成左右两段，再削掉左端
        editor.beginEraseSession()
        XCTAssertTrue(editor.erasePartialStrokes(near: PDFPagePoint(x: 200, y: 200), pageIndex: 0, radius: 16.0))
        let page0AfterCut = editor.strokes.filter { $0.pageIndex == 0 }.sorted { $0.boundingRect.x < $1.boundingRect.x }
        XCTAssertEqual(page0AfterCut.count, 2, "局部擦除横线中段应精准切分成左右 2 段独立矢量笔迹")
        XCTAssertEqual(page0AfterCut[0].samples.last!.x, 183.0, accuracy: 0.6)
        XCTAssertEqual(page0AfterCut[1].samples.first!.x, 217.0, accuracy: 0.6)
        XCTAssertEqual(editor.strokes.filter { $0.pageIndex == 1 }.count, 1, "跨页笔迹不得受第 0 页擦除影响")

        XCTAssertTrue(editor.erasePartialStrokes(near: PDFPagePoint(x: 100, y: 200), pageIndex: 0, radius: 16.0))
        editor.commitEraseSession()
        let trimmedState = editor.strokes
        XCTAssertEqual(trimmedState.filter { $0.pageIndex == 0 }.count, 2)

        // 单次撤销必须完整还原整次手势之前未切分的原始笔迹
        editor.undo()
        let restoredPage0 = editor.strokes.filter { $0.pageIndex == 0 }
        XCTAssertEqual(restoredPage0.count, 1)
        XCTAssertEqual(restoredPage0[0].id, horizontal.id)
        XCTAssertEqual(restoredPage0[0].samples.first!.x, 100.0, accuracy: 0.01)
        XCTAssertEqual(restoredPage0[0].samples.last!.x, 300.0, accuracy: 0.01)

        // 单次重做再次恢复整次手势擦除后的结果
        editor.redo()
        XCTAssertEqual(editor.strokes.count, trimmedState.count)

        // 清空当前页：仅清空 page 0，不影响 page 1，且可一键撤销恢复
        editor.clearStrokes(onPage: 0)
        XCTAssertEqual(editor.strokes.filter { $0.pageIndex == 0 }.count, 0)
        XCTAssertEqual(editor.strokes.filter { $0.pageIndex == 1 }.count, 1)
        editor.undo()
        XCTAssertEqual(editor.strokes.filter { $0.pageIndex == 0 }.count, 2)
        XCTAssertEqual(editor.strokes.filter { $0.pageIndex == 1 }.count, 1)
    }

    func testDrawAndHoldGeometrySnapperRejectsQuickWritingAndSnapsOnHold() {
        // 1. 快速正常手写横线（无末端停顿）：启用 requireEndHold 时绝不误规整
        let quickLine: [RawTouchSample] = (0...14).map { i in
            RawTouchSample(
                point: PDFPagePoint(x: 60.0 + CGFloat(i) * 8.0, y: 200.0 + sin(CGFloat(i)) * 0.8),
                timestamp: Double(i) * 0.008,
                force: 0.55
            )
        }
        XCTAssertFalse(StrokeGeometrySnapper.hasEndOfStrokeHold(samples: quickLine))
        XCTAssertNil(StrokeGeometrySnapper.snapIfRecognizable(samples: quickLine, requireEndHold: true), "快速书写横划未停顿不得误触发图形规整")

        // 2. 相同直线末尾刻意停顿 0.42s（漂移 < 2pt）：应精准规整为 .line
        var heldLine = quickLine
        let endPt = heldLine.last!.pagePoint
        heldLine.append(RawTouchSample(point: PDFPagePoint(x: endPt.x + 1.0, y: endPt.y - 0.5), timestamp: 0.34, force: 0.5))
        heldLine.append(RawTouchSample(point: PDFPagePoint(x: endPt.x + 0.4, y: endPt.y + 0.6), timestamp: 0.54, force: 0.5))
        XCTAssertTrue(StrokeGeometrySnapper.hasEndOfStrokeHold(samples: heldLine))
        XCTAssertEqual(StrokeGeometrySnapper.snapIfRecognizable(samples: heldLine, requireEndHold: true)?.kind, .line)

        // 3. 短笔画（总长 30pt < 42pt，即使停顿也不应误变图形，保护汉字短横/竖/英文字母 l）
        var shortHeldLine: [RawTouchSample] = (0...10).map { i in
            RawTouchSample(point: PDFPagePoint(x: 100.0 + CGFloat(i) * 3.0, y: 120.0), timestamp: Double(i) * 0.01, force: 0.5)
        }
        shortHeldLine.append(RawTouchSample(point: PDFPagePoint(x: 130.0, y: 120.0), timestamp: 0.55, force: 0.5))
        XCTAssertNil(StrokeGeometrySnapper.snapIfRecognizable(samples: shortHeldLine, requireEndHold: true))

        // 4. 小字号字母 O / 汉字“口”（对角线 34pt < 48pt，即使停顿也不误变椭圆/矩形）
        var smallO: [RawTouchSample] = (0...24).map { i in
            let theta = CGFloat(i) * (.pi * 2.0) / 24.0
            return RawTouchSample(
                point: PDFPagePoint(x: 200.0 + cos(theta) * 12.0, y: 200.0 + sin(theta) * 12.0),
                timestamp: Double(i) * 0.01,
                force: 0.5
            )
        }
        smallO.append(RawTouchSample(point: smallO.last!.pagePoint, timestamp: 0.70, force: 0.5))
        XCTAssertNil(StrokeGeometrySnapper.snapIfRecognizable(samples: smallO, requireEndHold: true))

        // 5. 刻意绘制大椭圆（r=48pt）+ 末端停顿 -> .ellipse
        var bigCircle: [RawTouchSample] = (0...32).map { i in
            let theta = CGFloat(i) * (.pi * 2.0) / 32.0
            return RawTouchSample(
                point: PDFPagePoint(x: 260.0 + cos(theta) * 48.0, y: 260.0 + sin(theta) * 42.0),
                timestamp: Double(i) * 0.01,
                force: 0.55
            )
        }
        bigCircle.append(RawTouchSample(point: bigCircle.last!.pagePoint, timestamp: 0.80, force: 0.55))
        XCTAssertEqual(StrokeGeometrySnapper.snapIfRecognizable(samples: bigCircle, requireEndHold: true)?.kind, .ellipse)

        // 6. 刻意绘制大矩形（四边完整闭合覆盖）+ 末端停顿 -> .rectangle
        var rectPts: [PDFPagePoint] = []
        for i in 0...6 { rectPts.append(PDFPagePoint(x: 100.0 + CGFloat(i) * 20.0, y: 100.0)) }
        for i in 1...6 { rectPts.append(PDFPagePoint(x: 220.0, y: 100.0 + CGFloat(i) * 15.0)) }
        for i in 1...6 { rectPts.append(PDFPagePoint(x: 220.0 - CGFloat(i) * 20.0, y: 190.0)) }
        for i in 1...6 { rectPts.append(PDFPagePoint(x: 100.0, y: 190.0 - CGFloat(i) * 15.0)) }
        var bigRect: [RawTouchSample] = rectPts.enumerated().map { idx, pt in
            RawTouchSample(point: pt, timestamp: Double(idx) * 0.015, force: 0.5)
        }
        bigRect.append(RawTouchSample(point: rectPts.last!, timestamp: 0.90, force: 0.5))
        XCTAssertEqual(StrokeGeometrySnapper.snapIfRecognizable(samples: bigRect, requireEndHold: true)?.kind, .rectangle)
    }

    private func pointOnRing(center: CGPoint, angleDeg: CGFloat, radius: CGFloat = ArcPaletteStateMachine.innerRadius) -> CGPoint {
        let rad = angleDeg * .pi / 180.0
        return CGPoint(x: center.x + cos(rad) * radius, y: center.y + sin(rad) * radius)
    }
}
