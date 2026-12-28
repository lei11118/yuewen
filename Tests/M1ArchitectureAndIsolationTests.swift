import Foundation
import SwiftUI
import UIKit
import XCTest
@testable import YuewenPrototype

@MainActor
final class M1ArchitectureAndIsolationTests: XCTestCase {

    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("yuewen_m1_iso_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func pumpMainRunLoop(seconds: TimeInterval = 0.05) {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.01))
        }
    }

    private func makeHostedWindow<V: View>(
        rootView: V,
        size: CGSize = CGSize(width: 1024, height: 1366)
    ) -> (UIWindow, UIHostingController<V>) {
        let host = UIHostingController(rootView: rootView)
        let window = UIWindow(frame: CGRect(origin: .zero, size: size))
        window.rootViewController = host
        window.makeKeyAndVisible()
        host.view.layoutIfNeeded()
        return (window, host)
    }

    private func teardownWindow(_ window: UIWindow) {
        window.isHidden = true
        window.rootViewController = nil
        pumpMainRunLoop(seconds: 0.03)
    }

    /// M1 状态机严格隔离：4 个 `@Observable` 会话状态机 (`reading`, `writing`, `lookup`, `memory`)
    /// 各自独立运作，切换阅读态强制收敛所有非阅读态浮窗并保持默认 Zero-UI。
    func testFourObservableSessionMachinesAreDecoupledAndZeroUIByDefault() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let db = UserDatabaseStore(databaseURL: dir.appendingPathComponent("m1_sessions.sqlite"))
        let model = PrototypeWorkspaceModel(
            databaseStore: db,
            assetsDirectory: dir.appendingPathComponent("Assets", isDirectory: true),
            shouldLoadDefaults: false
        )

        let reading: ReadingSession = model.reading
        let writing: WritingSession = model.writing
        let lookup: LookupSession = model.lookup
        let memory: MemorySession = model.memory

        // 验证四大独立状态机引用身份与职责边界
        XCTAssertTrue(reading === model.reading)
        XCTAssertTrue(writing === model.writing)
        XCTAssertTrue(lookup === model.lookup)
        XCTAssertTrue(memory === model.memory)

        // 模拟进入阅读态前首页曾打开抽屉与弹窗
        model.isBackdropSettingsOpen = true
        model.isDictionarySheetOpen = true
        model.isEdgeDrawerOpen = true
        model.isCapsuleExpanded = true

        reading.loadBuiltInMultiPageSamplePDF(activateReader: true)
        XCTAssertTrue(model.isReaderActive)
        XCTAssertFalse(model.isBackdropSettingsOpen)
        XCTAssertFalse(model.isDictionarySheetOpen)
        XCTAssertFalse(model.isEdgeDrawerOpen, "切入 ArchivalReaderView 时必须保证默认 0-UI")
        XCTAssertFalse(model.isCapsuleExpanded, "切入阅读态不得残留旧版胶囊展开态")

        // 修改 WritingSession 不干扰 ReadingSession / MemorySession
        let pageBefore = reading.activePageIndex
        writing.workspaceTool = .fountainPen
        writing.brushHexColor = "#B83C2F"
        writing.replayPencilFixture()
        XCTAssertEqual(writing.strokeEditor.strokes.count, 1)
        XCTAssertEqual(reading.activePageIndex, pageBefore)
        XCTAssertEqual(memory.vocabReviewedTodayCount, 0)

        // LookupSession 独立加载页面与更新 Pack
        await lookup.loadPageLayer(pageIndex: 0)
        XCTAssertNotNil(lookup.currentPageLayer)
        lookup.setActiveDictionaryPack(.finance)
        XCTAssertEqual(lookup.activeDictionaryPack, .finance)

        await model.shutdownForTeardown()
    }

    /// M1 双态美学硬隔离 CI 红线断言：
    /// 进入 `ArchivalReaderView` 后，非阅读态视图（`SanctuaryShellView` / `Botanical3DViews` / `FrostedBackdropCanvas`）
    /// 与活跃 `TimelineView` 实例严格归零，非阅读态缓存显式释放，驻留物理内存 `<= 280MB`。
    func testDualStateHardIsolationTearsDownSanctuaryViewsAndStaysWithin280MBMemoryBudget() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let db = UserDatabaseStore(databaseURL: dir.appendingPathComponent("m1_isolation.sqlite"))
        let model = PrototypeWorkspaceModel(
            databaseStore: db,
            assetsDirectory: dir.appendingPathComponent("Assets", isDirectory: true),
            shouldLoadDefaults: false
        )

        let rootView = PrototypeRootView(model: model)
        let (window, _) = makeHostedWindow(rootView: rootView)
        defer {
            teardownWindow(window)
        }

        // 1) 非阅读态 SanctuaryShellView 挂载快照
        pumpMainRunLoop(seconds: 0.30)
        let homeSnap = model.diagnostics.captureIsolationSnapshot()
        XCTAssertEqual(homeSnap.liveSanctuaryShellCount, 1, "首页态应挂载 SanctuaryShellView")
        XCTAssertEqual(homeSnap.liveBackdropCanvasCount, 1, "首页态应渲染 FrostedBackdropCanvas")
        XCTAssertEqual(homeSnap.liveBotanicalPlateCount, 1, "首页态应渲染雕版植物视窗")
        XCTAssertEqual(homeSnap.liveArchivalReaderCount, 0, "首页态不得提前挂载 ArchivalReaderView")
        XCTAssertEqual(homeSnap.activeTimelineViewCount, 0, "首页态不得存在常驻空转 TimelineView")

        // 2) 切换进入 ArchivalReaderView：强制销毁非阅读态一切视图实例并清理缓存
        model.reading.loadBuiltInMultiPageSamplePDF(activateReader: true)
        pumpMainRunLoop(seconds: 0.35)

        let readerSnap = model.diagnostics.captureIsolationSnapshot()
        XCTAssertEqual(readerSnap.liveArchivalReaderCount, 1, "阅读态应唯一挂载 ArchivalReaderView")
        XCTAssertEqual(readerSnap.liveSanctuaryShellCount, 0, "进入阅读态后 SanctuaryShellView 必须彻底从视图树卸载")
        XCTAssertEqual(readerSnap.liveBackdropCanvasCount, 0, "进入阅读态后 FrostedBackdropCanvas 必须销毁")
        XCTAssertEqual(readerSnap.liveBotanicalPlateCount, 0, "进入阅读态后 Botanical3DViews 雕版必须销毁")
        XCTAssertEqual(readerSnap.activeTimelineViewCount, 0, "阅读态必须保证 0 个活跃 TimelineView")
        XCTAssertTrue(readerSnap.isReaderStrictlyIsolated)
        XCTAssertNotNil(readerSnap.lastPurgedNonReadingCacheAt, "退出 SanctuaryShellView 必须触发非阅读态缓存回收")
        XCTAssertGreaterThan(readerSnap.residentMemoryMB, 0.0)
        XCTAssertLessThanOrEqual(readerSnap.residentMemoryMB, 280.0, "阅读态驻留内存必须 <= 280MB，实测 \(readerSnap.residentMemoryMB)MB")

        // 3) 返回书斋再切回阅读态，确认多次切换无泄漏累积
        model.returnHome()
        pumpMainRunLoop(seconds: 0.35)
        let returnedHomeSnap = model.diagnostics.captureIsolationSnapshot()
        XCTAssertEqual(returnedHomeSnap.liveSanctuaryShellCount, 1)
        XCTAssertEqual(returnedHomeSnap.liveArchivalReaderCount, 0)

        model.isReaderActive = true
        pumpMainRunLoop(seconds: 0.35)
        let secondReaderSnap = model.diagnostics.captureIsolationSnapshot()
        XCTAssertTrue(secondReaderSnap.isReaderStrictlyIsolated)
        XCTAssertLessThanOrEqual(secondReaderSnap.residentMemoryMB, 280.0)

        teardownWindow(window)
        pumpMainRunLoop(seconds: 0.05)
        await model.shutdownForTeardown()
    }
}
