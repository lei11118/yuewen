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
        }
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
    }

    func testArcPaletteGeometryInitialFourToolsAndEdgeOnlyHoverExtensionToFullCircle() {
        var palette = ArcPaletteStateMachine()
        XCTAssertEqual(ArcPaletteStateMachine.innerRadius, 90.0)
        XCTAssertEqual(ArcPaletteStateMachine.outerRadius, 146.0)
        XCTAssertEqual(ArcPaletteStateMachine.allSlots.count, 9)
        XCTAssertEqual(ArcPaletteStateMachine.outerSlots.count, 5)

        let bounds = CGRect(x: 0, y: 0, width: 1024, height: 1024)
        let center = CGPoint(x: 500, y: 500)
        palette.open(at: center, within: bounds)

        // 1. 初始居中显示 4 枚工具 [2, 3, 4, 5]（覆盖 [-198°, -90°]），左右外翼默认隐藏不可误触
        XCTAssertTrue(palette.isPresented)
        XCTAssertEqual(palette.totalSpanDegrees, 108.0, accuracy: 0.01)
        XCTAssertEqual(palette.revealedSlotIndices, [2, 3, 4, 5])
        XCTAssertNil(palette.hitTestRevealedSlot(at: pointOnRing(center: center, angleDeg: -76.5)), "未展开区域的隐藏工具禁止误触命中")
        XCTAssertEqual(palette.hitTestOuterSlot(at: pointOnRing(center: center, angleDeg: -127.0, radius: ArcPaletteStateMachine.outerRadius))?.kind, .readSelect)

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
    }

    private func pointOnRing(center: CGPoint, angleDeg: CGFloat, radius: CGFloat = ArcPaletteStateMachine.innerRadius) -> CGPoint {
        let rad = angleDeg * .pi / 180.0
        return CGPoint(x: center.x + cos(rad) * radius, y: center.y + sin(rad) * radius)
    }
}
