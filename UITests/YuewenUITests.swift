import XCTest

final class YuewenUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = true
    }

    @MainActor
    func testCaptureBaselineScreensAndBasicNavigation() throws {
        let app = XCUIApplication()
        app.launch()

        // 1. 阅览室初始启动界面
        Thread.sleep(forTimeInterval: 1.0)
        attachScreenshot(named: "01_reader_launch")

        // 2. 点开弧形工具盘
        let arcBtn = app.buttons["弧盘"]
        if arcBtn.waitForExistence(timeout: 3.0) {
            arcBtn.tap()
            Thread.sleep(forTimeInterval: 0.5)
            attachScreenshot(named: "02_reader_arc_palette")
            // 点空白区域收起弧盘
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.25)).tap()
            Thread.sleep(forTimeInterval: 0.4)
        }

        // 3. 切换右侧抽屉 & 书签
        let drawerBtn = app.buttons.matching(NSPredicate(format: "label CONTAINS 'sidebar' OR label CONTAINS '批注'")).firstMatch
        if drawerBtn.exists {
            drawerBtn.tap()
            Thread.sleep(forTimeInterval: 0.5)
            attachScreenshot(named: "03_reader_inspector_drawer")
            drawerBtn.tap()
            Thread.sleep(forTimeInterval: 0.3)
        }

        // 4. 切换至「文库」并打开 EPUB 示范书籍
        let libBtn = app.buttons["文库"]
        if libBtn.waitForExistence(timeout: 3.0) {
            libBtn.tap()
            Thread.sleep(forTimeInterval: 0.6)
            attachScreenshot(named: "04_library_studio")

            let epubSample = app.buttons.matching(NSPredicate(format: "label CONTAINS 'EPUB'")).firstMatch
            if epubSample.exists {
                epubSample.tap()
                Thread.sleep(forTimeInterval: 0.8)
                attachScreenshot(named: "05_epub_reader")
            }
        }

        // 5. 切换至「智库」与「记忆」
        let knowBtn = app.buttons["智库"]
        if knowBtn.waitForExistence(timeout: 3.0) {
            knowBtn.tap()
            Thread.sleep(forTimeInterval: 0.6)
            attachScreenshot(named: "06_knowledge_studio")
        }

        let memBtn = app.buttons["记忆"]
        if memBtn.waitForExistence(timeout: 3.0) {
            memBtn.tap()
            Thread.sleep(forTimeInterval: 0.6)
            attachScreenshot(named: "07_memory_studio")
        }

        // 6. 设置面板
        let settingsBtn = app.buttons["设置"]
        if settingsBtn.waitForExistence(timeout: 3.0) {
            settingsBtn.tap()
            Thread.sleep(forTimeInterval: 0.6)
            attachScreenshot(named: "08_settings_sheet")
        }
    }

    @MainActor
    private func attachScreenshot(named name: String) {
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
