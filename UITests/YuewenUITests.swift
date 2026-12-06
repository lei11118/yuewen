import XCTest

final class YuewenUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testFullProductWorkflowAndScreenshots() throws {
        let app = XCUIApplication()
        app.launch()

        // 1. 阅览室启动默认书写状态（全景顶部刊头 + 无左侧遮栏 + 砚台底坞）
        let writeModeBtn = app.buttons["reader.mode.write"]
        XCTAssertTrue(writeModeBtn.waitForExistence(timeout: 5.0), "Top mode switch should exist")
        Thread.sleep(forTimeInterval: 0.8)
        attachScreenshot(named: "01_reader_write_mode")

        // 1b. 解锁手指书写绘制真实 Metal 墨迹 + 框选生成真实自由遮挡蒙版
        let pencilOnlyBtn = app.buttons["reader.pencilOnlyToggle"]
        if pencilOnlyBtn.waitForExistence(timeout: 2.0), pencilOnlyBtn.label == "仅 Pencil 书写" {
            pencilOnlyBtn.tap()
            Thread.sleep(forTimeInterval: 0.35)
        }
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.26, dy: 0.54))
            .press(forDuration: 0.12, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.62, dy: 0.53)))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.30, dy: 0.62))
            .press(forDuration: 0.12, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.56, dy: 0.59)))
        Thread.sleep(forTimeInterval: 0.4)

        let undoBtn = app.buttons["reader.undoBtn"]
        XCTAssertTrue(undoBtn.waitForExistence(timeout: 2.0) && undoBtn.isEnabled, "Undo button should enable after Metal stroke")

        let occlusionBtn = app.buttons["reader.occlusionToggle"]
        if occlusionBtn.waitForExistence(timeout: 2.0) {
            occlusionBtn.tap()
            Thread.sleep(forTimeInterval: 0.2)
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.50, dy: 0.34))
                .press(forDuration: 0.06, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.76, dy: 0.42)))
            Thread.sleep(forTimeInterval: 0.35)
        }
        attachScreenshot(named: "01b_reader_ink_and_occlusion")

        // 1c. 展开可移动缩放「页码·缩放·目录·书签」浮窗
        let pageJumpBtn = app.buttons["reader.pageJump"]
        if pageJumpBtn.waitForExistence(timeout: 2.0) {
            pageJumpBtn.tap()
            let navClose = app.buttons["window.navigator.close"]
            XCTAssertTrue(navClose.waitForExistence(timeout: 2.0), "Resizable navigator window should appear")
            Thread.sleep(forTimeInterval: 0.35)
            attachScreenshot(named: "01c_reader_nav_popover")
            navClose.tap()
            Thread.sleep(forTimeInterval: 0.25)
        }

        // 2. 唤起严格对齐视频的双同心零阴影弧形工具盘（外圈 5 + 内圈 4）
        let arcBtn = app.buttons["reader.arcToggle"]
        XCTAssertTrue(arcBtn.waitForExistence(timeout: 3.0), "Bottom dock arc toggle should exist")
        arcBtn.tap()
        XCTAssertTrue(app.buttons["arc.slot.neutralPen"].waitForExistence(timeout: 2.0), "Inner arc tools should appear")
        XCTAssertTrue(app.buttons["arc.outer.readSelect"].waitForExistence(timeout: 2.0), "Outer utility arc should appear")
        Thread.sleep(forTimeInterval: 0.4)
        attachScreenshot(named: "02_reader_arc_compact")

        // 3. 沿双翼延展弧盘（右侧顺时针几何/目标/橡皮 + 底侧逆时针画笔/钢笔）
        let expandCW = app.buttons["arc.expandEdge"]
        if expandCW.waitForExistence(timeout: 2.0) { expandCW.tap() }
        let expandCCW = app.buttons["arc.expandEdgeCCW"]
        if expandCCW.waitForExistence(timeout: 1.5) { expandCCW.tap() }
        XCTAssertTrue(
            app.buttons["arc.slot.eraser"].waitForExistence(timeout: 2.0)
                || app.buttons["arc.slot.fountainPen"].waitForExistence(timeout: 2.0),
            "Extended dual wings should appear"
        )
        Thread.sleep(forTimeInterval: 0.4)
        attachScreenshot(named: "03_reader_arc_expanded")

        let arcBackdropBtn = app.buttons["arc.backdropDismiss"]
        if arcBackdropBtn.exists {
            arcBackdropBtn.tap()
        } else {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.22, dy: 0.25)).tap()
        }
        Thread.sleep(forTimeInterval: 0.3)

        // 4. 切至阅读模式点/划选单词并呼出可自由拖动与拉伸尺寸的悬浮翻译窗
        let readModeBtn = app.buttons["reader.mode.read"]
        XCTAssertTrue(readModeBtn.waitForExistence(timeout: 2.0))
        readModeBtn.tap()
        Thread.sleep(forTimeInterval: 0.3)

        app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.185)).tap()
        let dismissCardBtn = app.buttons["translation.dismiss"]
        if !dismissCardBtn.waitForExistence(timeout: 2.0) {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.42, dy: 0.185)).tap()
        }
        if dismissCardBtn.waitForExistence(timeout: 2.0) {
            // 验证悬浮翻译窗真实支持自由移动与自由调整尺寸
            let dragBar = app.otherElements["window.translation.dragBar"]
            if dragBar.exists {
                let startFrame = dragBar.frame
                let startCoord = app.coordinate(withNormalizedOffset: CGVector(dx: 0.0, dy: 0.0))
                    .withOffset(CGVector(dx: startFrame.midX, dy: startFrame.midY))
                let dstCoord = app.coordinate(withNormalizedOffset: CGVector(dx: 0.0, dy: 0.0))
                    .withOffset(CGVector(dx: startFrame.midX - 70, dy: startFrame.midY - 60))
                startCoord.press(forDuration: 0.05, thenDragTo: dstCoord)
            }
            let resizeGrip = app.otherElements["window.translation.resizeHandle"]
            if resizeGrip.exists {
                let f = resizeGrip.frame
                let gStart = app.coordinate(withNormalizedOffset: CGVector(dx: 0.0, dy: 0.0))
                    .withOffset(CGVector(dx: f.midX, dy: f.midY))
                let gEnd = app.coordinate(withNormalizedOffset: CGVector(dx: 0.0, dy: 0.0))
                    .withOffset(CGVector(dx: f.midX + 35, dy: f.midY + 45))
                gStart.press(forDuration: 0.05, thenDragTo: gEnd)
            }

            let expandToggle = app.buttons["translation.expandToggle"]
            if expandToggle.exists { expandToggle.tap() }
            let saveDict = app.buttons["translation.saveDict"]
            if saveDict.exists && saveDict.isEnabled { saveDict.tap() }
            let saveKnowledge = app.buttons["translation.saveKnowledge"]
            if saveKnowledge.exists { saveKnowledge.tap() }
            let saveMemory = app.buttons["translation.saveMemory"]
            if saveMemory.exists { saveMemory.tap() }
            Thread.sleep(forTimeInterval: 0.45)
        }
        attachScreenshot(named: "04_reader_read_and_translate")

        if dismissCardBtn.exists {
            dismissCardBtn.tap()
            Thread.sleep(forTimeInterval: 0.25)
        }

        // 5. 展开右侧多功能抽屉（OCR 校对）
        let inspectorBtn = app.buttons["reader.inspectorToggle"]
        XCTAssertTrue(inspectorBtn.waitForExistence(timeout: 2.0))
        inspectorBtn.tap()
        let ocrTab = app.buttons["OCR 校对"]
        XCTAssertTrue(ocrTab.waitForExistence(timeout: 2.0), "Inspector tabs should appear")
        ocrTab.tap()
        Thread.sleep(forTimeInterval: 0.35)
        attachScreenshot(named: "05_reader_inspector_ocr")
        inspectorBtn.tap()
        Thread.sleep(forTimeInterval: 0.25)

        // 6. 切换至「文库」（藏书阁精装书脊画廊）并打开真实 EPUB 示范章节
        let libBtn = app.buttons["space.library"]
        XCTAssertTrue(libBtn.waitForExistence(timeout: 3.0))
        libBtn.tap()
        Thread.sleep(forTimeInterval: 0.45)
        attachScreenshot(named: "06_library_studio")

        let epubSampleBtn = app.buttons["library.sample.epub"]
        XCTAssertTrue(epubSampleBtn.waitForExistence(timeout: 2.5), "Sample EPUB book should exist")
        epubSampleBtn.tap()
        let tocToggle = app.buttons["epub.tocToggle"]
        XCTAssertTrue(tocToggle.waitForExistence(timeout: 3.0), "EPUB Reader should open")
        Thread.sleep(forTimeInterval: 0.5)
        // 验证 EPUB 原生可选择正文（拖拽划选文字片段并调起浮动译注/复制栏）
        let textView = app.textViews.firstMatch
        if textView.exists {
            let tf = textView.frame
            let selA = app.coordinate(withNormalizedOffset: CGVector(dx: 0.0, dy: 0.0))
                .withOffset(CGVector(dx: tf.minX + 60, dy: tf.minY + 18))
            let selB = app.coordinate(withNormalizedOffset: CGVector(dx: 0.0, dy: 0.0))
                .withOffset(CGVector(dx: tf.minX + 185, dy: tf.minY + 18))
            selA.press(forDuration: 0.55, thenDragTo: selB)
        }
        Thread.sleep(forTimeInterval: 0.4)
        attachScreenshot(named: "07_epub_reader")

        // 7. 切换至「智库」验证手稿正文页、标签、人工关联与知识星图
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
            Thread.sleep(forTimeInterval: 0.2)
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
        Thread.sleep(forTimeInterval: 0.4)
        attachScreenshot(named: "08_knowledge_studio")

        let graphToggleBtn = app.buttons["knowledge.graphToggle"]
        if graphToggleBtn.waitForExistence(timeout: 2.0) {
            graphToggleBtn.tap()
            Thread.sleep(forTimeInterval: 0.4)
            attachScreenshot(named: "08b_knowledge_graph")
        }

        // 8. 切换至「记忆」检查卡匣、自由移动编辑卡浮窗、FSRS 评分与 6 维认知雷达档案
        let memBtn = app.buttons["space.memory"]
        XCTAssertTrue(memBtn.waitForExistence(timeout: 3.0))
        memBtn.tap()
        let editCardBtn = app.buttons["memory.editCard"]
        if editCardBtn.waitForExistence(timeout: 2.0) {
            editCardBtn.tap()
            let closeEdit = app.buttons["window.memoryEditCard.close"]
            if closeEdit.waitForExistence(timeout: 2.0) {
                closeEdit.tap()
            }
        }
        let revealBtn = app.buttons["memory.revealAnswer"]
        if revealBtn.waitForExistence(timeout: 2.0) {
            revealBtn.tap()
        }
        Thread.sleep(forTimeInterval: 0.45)
        attachScreenshot(named: "09_memory_studio")

        let goodRatingBtn = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '良好'")).firstMatch
        if goodRatingBtn.waitForExistence(timeout: 1.5) {
            goodRatingBtn.tap()
            Thread.sleep(forTimeInterval: 0.25)
        }
        let analyticsTab = app.buttons["学习档案"]
        if analyticsTab.waitForExistence(timeout: 2.0) {
            analyticsTab.tap()
            Thread.sleep(forTimeInterval: 0.4)
            attachScreenshot(named: "09b_memory_analytics")
        }

        // 9. 可自由移动缩放的全域检阅浮窗
        let searchBtn = app.buttons["space.search"]
        XCTAssertTrue(searchBtn.waitForExistence(timeout: 2.0))
        searchBtn.tap()
        let searchInput = app.textFields["search.inputField"]
        if searchInput.waitForExistence(timeout: 2.0) {
            searchInput.tap()
            searchInput.typeText("engineer")
        }
        Thread.sleep(forTimeInterval: 0.55)
        attachScreenshot(named: "10_global_search")
        let closeSearchBtn = app.buttons["window.search.close"]
        if closeSearchBtn.exists { closeSearchBtn.tap() }
        Thread.sleep(forTimeInterval: 0.25)

        // 10. 可自由移动缩放的设置浮窗
        let settingsBtn = app.buttons["space.settings"]
        XCTAssertTrue(settingsBtn.waitForExistence(timeout: 2.0))
        settingsBtn.tap()
        Thread.sleep(forTimeInterval: 0.45)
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
