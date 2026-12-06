import XCTest

final class YuewenUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testFullProductWorkflowAndScreenshots() throws {
        let app = XCUIApplication()
        app.launch()

        // 1. 阅览室启动默认书写状态（单源顶栏 + 底部极简书写微坞，无上方遮挡浮条）
        let writeModeBtn = app.buttons["reader.mode.write"]
        XCTAssertTrue(writeModeBtn.waitForExistence(timeout: 5.0), "Top mode switch should exist")
        Thread.sleep(forTimeInterval: 0.9)
        attachScreenshot(named: "01_reader_write_mode")

        // 2. 唤起极简弧形工具盘（初始 4 槽紧凑排布，无笨重轨道管与多余小灰点）
        let arcBtn = app.buttons["reader.arcToggle"]
        XCTAssertTrue(arcBtn.waitForExistence(timeout: 3.0), "Bottom dock arc toggle should exist")
        arcBtn.tap()
        XCTAssertTrue(app.buttons["arc.slot.neutralPen"].waitForExistence(timeout: 2.0), "Arc slots should appear")
        Thread.sleep(forTimeInterval: 0.45)
        attachScreenshot(named: "02_reader_arc_compact")

        // 3. 延展弧盘至全 8 工具（验证全圆盘工具真正出现且不会误收起）
        let expandEdgeBtn = app.buttons["arc.expandEdge"]
        XCTAssertTrue(expandEdgeBtn.waitForExistence(timeout: 2.0), "Arc expand petal should exist")
        expandEdgeBtn.tap()
        XCTAssertTrue(
            app.buttons["arc.slot.undo"].waitForExistence(timeout: 2.0)
                || app.buttons["arc.slot.readSelect"].waitForExistence(timeout: 2.0),
            "Expanded arc slots should appear"
        )
        Thread.sleep(forTimeInterval: 0.5)
        attachScreenshot(named: "03_reader_arc_expanded")

        // 收起弧盘
        let arcBackdropBtn = app.buttons["arc.backdropDismiss"]
        if arcBackdropBtn.exists {
            arcBackdropBtn.tap()
        } else {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.25)).tap()
        }
        Thread.sleep(forTimeInterval: 0.35)

        // 4. 切至阅读取词模式并真实点击正文单词，保存至词典/智库/记忆队列
        let readModeBtn = app.buttons["reader.mode.read"]
        XCTAssertTrue(readModeBtn.waitForExistence(timeout: 2.0))
        readModeBtn.tap()
        Thread.sleep(forTimeInterval: 0.35)

        // 命中 PDF 首页第 1 行正文（engineer / bank）
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.185)).tap()
        let dismissCardBtn = app.buttons["translation.dismiss"]
        if !dismissCardBtn.waitForExistence(timeout: 2.0) {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.42, dy: 0.185)).tap()
        }
        if dismissCardBtn.waitForExistence(timeout: 2.0) {
            let expandToggle = app.buttons["translation.expandToggle"]
            if expandToggle.exists { expandToggle.tap() }
            let saveDict = app.buttons["translation.saveDict"]
            if saveDict.exists && saveDict.isEnabled { saveDict.tap() }
            let saveKnowledge = app.buttons["translation.saveKnowledge"]
            if saveKnowledge.exists { saveKnowledge.tap() }
            let saveMemory = app.buttons["translation.saveMemory"]
            if saveMemory.exists { saveMemory.tap() }
            Thread.sleep(forTimeInterval: 0.55)
        }
        attachScreenshot(named: "04_reader_read_and_translate")

        if dismissCardBtn.exists {
            dismissCardBtn.tap()
            Thread.sleep(forTimeInterval: 0.3)
        }

        // 5. 展开右侧多功能抽屉（译注 + 批注遮挡 + 同屏 OCR 校对）
        let inspectorBtn = app.buttons["reader.inspectorToggle"]
        XCTAssertTrue(inspectorBtn.waitForExistence(timeout: 2.0))
        inspectorBtn.tap()
        let ocrTab = app.buttons["OCR 校对"]
        XCTAssertTrue(ocrTab.waitForExistence(timeout: 2.0), "Inspector tabs should appear")
        ocrTab.tap()
        Thread.sleep(forTimeInterval: 0.45)
        attachScreenshot(named: "05_reader_inspector_ocr")
        inspectorBtn.tap()
        Thread.sleep(forTimeInterval: 0.3)

        // 6. 切换至「文库」并打开真实 EPUB 示范章节
        let libBtn = app.buttons["space.library"]
        XCTAssertTrue(libBtn.waitForExistence(timeout: 3.0))
        libBtn.tap()
        Thread.sleep(forTimeInterval: 0.5)
        attachScreenshot(named: "06_library_studio")

        let epubSampleBtn = app.buttons["library.sample.epub"]
        XCTAssertTrue(epubSampleBtn.waitForExistence(timeout: 2.5), "Sample EPUB card should exist in library")
        epubSampleBtn.tap()
        let tocToggle = app.buttons["epub.tocToggle"]
        XCTAssertTrue(tocToggle.waitForExistence(timeout: 3.0), "EPUB Reader should open")
        Thread.sleep(forTimeInterval: 0.5)
        // 轻点首段唤醒单段速查条，同时保持页面整洁可读
        let firstPara = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'active retrieval'")).firstMatch
        if firstPara.exists { firstPara.tap() }
        Thread.sleep(forTimeInterval: 0.45)
        attachScreenshot(named: "07_epub_reader")

        // 7. 切换至「智库」验证摘录与多栏编辑台
        let knowBtn = app.buttons["space.knowledge"]
        XCTAssertTrue(knowBtn.waitForExistence(timeout: 3.0))
        knowBtn.tap()
        Thread.sleep(forTimeInterval: 0.55)
        attachScreenshot(named: "08_knowledge_studio")

        // 8. 切换至「记忆」并揭示答案检查 FSRS 四档复习按钮与参考译义
        let memBtn = app.buttons["space.memory"]
        XCTAssertTrue(memBtn.waitForExistence(timeout: 3.0))
        memBtn.tap()
        let revealBtn = app.buttons["memory.revealAnswer"]
        if revealBtn.waitForExistence(timeout: 2.0) {
            revealBtn.tap()
        }
        Thread.sleep(forTimeInterval: 0.55)
        attachScreenshot(named: "09_memory_studio")

        // 9. 全局检索面板（搜索已采集词条 engineer，验证顶部对齐与实时命中）
        let searchBtn = app.buttons["space.search"]
        XCTAssertTrue(searchBtn.waitForExistence(timeout: 2.0))
        searchBtn.tap()
        let searchInput = app.textFields["search.inputField"]
        if searchInput.waitForExistence(timeout: 2.0) {
            searchInput.tap()
            searchInput.typeText("engineer")
        }
        Thread.sleep(forTimeInterval: 0.7)
        attachScreenshot(named: "10_global_search")
        let closeSearchBtn = app.buttons["关闭"]
        if closeSearchBtn.exists { closeSearchBtn.tap() }
        Thread.sleep(forTimeInterval: 0.3)

        // 10. 设置与数据安全
        let settingsBtn = app.buttons["space.settings"]
        XCTAssertTrue(settingsBtn.waitForExistence(timeout: 2.0))
        settingsBtn.tap()
        Thread.sleep(forTimeInterval: 0.55)
        attachScreenshot(named: "11_settings_sheet")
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
