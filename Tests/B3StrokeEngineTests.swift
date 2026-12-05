import Metal
import StrokeShaderTypes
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
}
