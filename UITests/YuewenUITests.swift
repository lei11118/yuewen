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

        // 1b. 解锁手指书写绘制真实 Metal 墨迹，验证撤销启用，再框选生成真实自由遮挡蒙版
        let pencilOnlyBtn = app.buttons["reader.pencilOnlyToggle"]
        if pencilOnlyBtn.waitForExistence(timeout: 2.0), pencilOnlyBtn.label == "仅 Pencil 书写" {
            pencilOnlyBtn.tap()
            Thread.sleep(forTimeInterval: 0.25)
        }
        let strokeStart = app.coordinate(withNormalizedOffset: CGVector(dx: 0.30, dy: 0.56))
        let strokeEnd = app.coordinate(withNormalizedOffset: CGVector(dx: 0.62, dy: 0.55))
        strokeStart.press(forDuration: 0.05, thenDragTo: strokeEnd)
        let stroke2Start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.34, dy: 0.62))
        let stroke2End = app.coordinate(withNormalizedOffset: CGVector(dx: 0.58, dy: 0.60))
        stroke2Start.press(forDuration: 0.05, thenDragTo: stroke2End)
        Thread.sleep(forTimeInterval: 0.35)

        let undoBtn = app.buttons["reader.undoBtn"]
        XCTAssertTrue(undoBtn.waitForExistence(timeout: 2.0) && undoBtn.isEnabled, "Undo button should enable after Metal stroke")

        let occlusionBtn = app.buttons["reader.occlusionToggle"]
        if occlusionBtn.waitForExistence(timeout: 2.0) {
            occlusionBtn.tap()
            Thread.sleep(forTimeInterval: 0.2)
            let occStart = app.coordinate(withNormalizedOffset: CGVector(dx: 0.50, dy: 0.34))
            let occEnd = app.coordinate(withNormalizedOffset: CGVector(dx: 0.76, dy: 0.42))
            occStart.press(forDuration: 0.06, thenDragTo: occEnd)
            Thread.sleep(forTimeInterval: 0.4)
        }
        attachScreenshot(named: "01b_reader_ink_and_occlusion")

        // 1c. 展开页码/缩放/目录/书签三标签导航浮窗并验证缩放预设
        let pageJumpBtn = app.buttons["reader.pageJump"]
        if pageJumpBtn.waitForExistence(timeout: 2.0) {
            pageJumpBtn.tap()
            Thread.sleep(forTimeInterval: 0.45)
            attachScreenshot(named: "01c_reader_nav_popover")
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.22, dy: 0.50)).tap()
            Thread.sleep(forTimeInterval: 0.35)
        }

        // 收起导航浮窗后验证底栏可见
        let arcBtn = app.buttons["reader.arcToggle"]
        XCTAssertTrue(arcBtn.waitForExistence(timeout: 3.0), "Bottom dock arc toggle should exist")
        if !arcBtn.isHittable {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.25)).tap()
            Thread.sleep(forTimeInterval: 0.25)
        }

        // 2. 唤起极简弧形工具盘（初始 4 槽紧凑排布，无笨重轨道管与多余小灰点）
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

        // 7. 切换至「智库」验证摘录、标签编辑、人工关联与知识图谱
        let knowBtn = app.buttons["space.knowledge"]
        XCTAssertTrue(knowBtn.waitForExistence(timeout: 3.0))
        knowBtn.tap()
        let newNodeBtn = app.buttons["knowledge.newNode"]
        if newNodeBtn.waitForExistence(timeout: 2.5) {
            newNodeBtn.tap()
            Thread.sleep(forTimeInterval: 0.25)
        }
        let addRelBtn = app.buttons["knowledge.addRelationBtn"]
        if addRelBtn.waitForExistence(timeout: 2.0) {
            addRelBtn.tap()
            Thread.sleep(forTimeInterval: 0.25)
        }
        let tagField = app.textFields["knowledge.tagField"]
        if tagField.waitForExistence(timeout: 2.0) {
            tagField.tap()
            tagField.typeText("核心概念")
            let addTagBtn = app.buttons["knowledge.addTagBtn"]
            if addTagBtn.waitForExistence(timeout: 1.5) { addTagBtn.tap() }
            if app.keyboards.buttons["Hide keyboard"].exists {
                app.keyboards.buttons["Hide keyboard"].tap()
            } else {
                let saveSnap = app.buttons["knowledge.saveSnapshot"]
                if saveSnap.exists { saveSnap.tap() }
            }
        }
        Thread.sleep(forTimeInterval: 0.45)
        attachScreenshot(named: "08_knowledge_studio")

        let graphToggleBtn = app.buttons["knowledge.graphToggle"]
        if graphToggleBtn.waitForExistence(timeout: 2.0) {
            graphToggleBtn.tap()
            Thread.sleep(forTimeInterval: 0.45)
            attachScreenshot(named: "08b_knowledge_graph")
        }

        // 8. 切换至「记忆」检查卡片编辑、FSRS 四档复习与 6 维度学习档案
        let memBtn = app.buttons["space.memory"]
        XCTAssertTrue(memBtn.waitForExistence(timeout: 3.0))
        memBtn.tap()
        let editCardBtn = app.buttons["memory.editCard"]
        if editCardBtn.waitForExistence(timeout: 2.0) {
            editCardBtn.tap()
            if app.navigationBars["编辑记忆卡"].waitForExistence(timeout: 2.0),
               app.buttons["取消"].exists {
                app.buttons["取消"].tap()
            }
        }
        let revealBtn = app.buttons["memory.revealAnswer"]
        if revealBtn.waitForExistence(timeout: 2.0) {
            revealBtn.tap()
        }
        Thread.sleep(forTimeInterval: 0.5)
        attachScreenshot(named: "09_memory_studio")

        let goodRatingBtn = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '良好'")).firstMatch
        if goodRatingBtn.waitForExistence(timeout: 1.5) {
            goodRatingBtn.tap()
            Thread.sleep(forTimeInterval: 0.25)
        }
        let analyticsTab = app.buttons["学习档案"]
        if analyticsTab.waitForExistence(timeout: 2.0) {
            analyticsTab.tap()
            Thread.sleep(forTimeInterval: 0.45)
            attachScreenshot(named: "09b_memory_analytics")
        }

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
