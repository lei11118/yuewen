import XCTest

final class YuewenUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testHomeFlowCleanReaderCapsuleSelectionAndMorphWindows() throws {
        let app = XCUIApplication()
        app.launch()

        // 1. V8.0 反差统一首页：左拟物黄白手写纸页账本 × 右深墨绿暖杏阴刻镂空雕版
        let openDocsBtn = app.buttons["home.openDocumentsBtn"]
        XCTAssertTrue(openDocsBtn.waitForExistence(timeout: 8.0), "Home '收录' button must exist")
        Thread.sleep(forTimeInterval: 0.85)
        XCTAssertTrue(app.buttons["home.accountSettingsBtn"].waitForExistence(timeout: 4.0), "Top-left ex-libris account entry must exist")
        XCTAssertTrue(app.descendants(matching: .any)["home.sunflower3D"].firstMatch.waitForExistence(timeout: 4.0), "Carved motif plate must render on right canvas")
        XCTAssertTrue(app.descendants(matching: .any)["home.dailyQuote"].firstMatch.exists, "Daily refreshed literary quote must be visible")

        // 验证左侧类别分布栏切换、雕版意象快捷切换（山百合 <-> 金葵）及每日金句刷新动画
        let pdfCategory = app.buttons["home.category.pdf"]
        if pdfCategory.waitForExistence(timeout: 4.0) {
            pdfCategory.tap()
            Thread.sleep(forTimeInterval: 0.30)
        }
        let allCategory = app.buttons["home.category.all"]
        if allCategory.exists {
            allCategory.tap()
            Thread.sleep(forTimeInterval: 0.30)
        }
        XCTAssertFalse(app.buttons["home.motif.lily"].exists, "Home screen must stay pure without direct bottom-left motif strip")
        let refreshQuote = app.buttons["home.refreshQuoteBtn"]
        if refreshQuote.exists {
            refreshQuote.tap()
            Thread.sleep(forTimeInterval: 0.45)
        }
        XCTAssertTrue(app.descendants(matching: .any)["home.ribbonResumeBtn"].firstMatch.exists, "Interactive pull-to-resume silk ribbon must exist")
        attachScreenshot(named: "01_home_botanical_sunflower_3d")

        // 1b. 验证横屏黄金手账对开构图（与精装硬壳质感一致），随后复原竖屏继续后续流程
        XCUIDevice.shared.orientation = .landscapeLeft
        Thread.sleep(forTimeInterval: 0.75)
        attachScreenshot(named: "01b_home_landscape_folio")
        XCUIDevice.shared.orientation = .portrait
        Thread.sleep(forTimeInterval: 0.65)

        // 2. 打开「双色主题 · 雕版与纸感定制」锚点飞入浮窗，测试首页与文内独立背景切换并保留深墨绿暖杏双色
        let backdropBtn = app.buttons["home.backdropBtn"]
        XCTAssertTrue(backdropBtn.waitForExistence(timeout: 3.0))
        backdropBtn.tap()
        let readerScopeBtn = app.buttons["backdrop.scope.reader"]
        let homeScopeBtn = app.buttons["backdrop.scope.home"]
        XCTAssertTrue(readerScopeBtn.waitForExistence(timeout: 3.0))
        XCTAssertTrue(homeScopeBtn.waitForExistence(timeout: 3.0))
        readerScopeBtn.tap()
        Thread.sleep(forTimeInterval: 0.2)
        homeScopeBtn.tap()
        Thread.sleep(forTimeInterval: 0.2)
        XCTAssertTrue(app.buttons["backdrop.palette.obsidianVermilion"].waitForExistence(timeout: 3.0))
        app.buttons["backdrop.palette.obsidianVermilion"].tap()
        Thread.sleep(forTimeInterval: 0.25)
        app.buttons["backdrop.palette.emeraldApricot"].tap()
        Thread.sleep(forTimeInterval: 0.35)
        let lilyMotif = app.buttons["backdrop.motif.lily"]
        if lilyMotif.exists {
            lilyMotif.tap()
            Thread.sleep(forTimeInterval: 0.25)
        }
        let sunflowerMotif = app.buttons["backdrop.motif.sunflower"]
        if sunflowerMotif.exists {
            sunflowerMotif.tap()
            Thread.sleep(forTimeInterval: 0.25)
        }
        attachScreenshot(named: "02_home_backdrop_customizer")
        let closeBackdrop = app.descendants(matching: .any)["backdrop.closeBtn"].firstMatch
        XCTAssertTrue(closeBackdrop.waitForExistence(timeout: 3.0), "Backdrop close button should be visible and accessible")
        closeBackdrop.tap()
        Thread.sleep(forTimeInterval: 0.3)

        // 2a. 验证 29.8 万词多领域专业词典切换 + 实时试译查词界面
        let dictBtn = app.buttons["home.dictionaryBtn"]
        if dictBtn.waitForExistence(timeout: 3.0) {
            dictBtn.tap()
            let financeChip = app.buttons["dict.chip.finance"]
            if financeChip.waitForExistence(timeout: 3.0) {
                financeChip.tap()
            } else {
                let financePack = app.buttons["dict.pack.finance"]
                XCTAssertTrue(financePack.waitForExistence(timeout: 3.0), "Finance dictionary pack button must exist")
                financePack.tap()
            }
            let textSearch = app.textFields["dict.searchField"].firstMatch
            if textSearch.waitForExistence(timeout: 2.0) {
                textSearch.tap()
                Thread.sleep(forTimeInterval: 0.35)
                if (textSearch.value(forKey: "hasKeyboardFocus") as? Bool) == true {
                    textSearch.typeText("equity\n")
                    Thread.sleep(forTimeInterval: 0.55)
                }
            }
            attachScreenshot(named: "02c_dictionary_domain_packs")
            let generalChip = app.buttons["dict.chip.general"]
            if generalChip.exists && generalChip.isHittable {
                generalChip.tap()
            } else {
                let generalPack = app.buttons["dict.pack.general"]
                if generalPack.exists && generalPack.isHittable { generalPack.tap() }
            }
            let closeDict = app.descendants(matching: .any)["dictionary.closeBtn"].firstMatch
            if closeDict.waitForExistence(timeout: 2.0) { closeDict.tap() }
            Thread.sleep(forTimeInterval: 0.25)
        }

        // 2b. 先验证精装书卷（EPUB）翻开后精装实体阅读感
        let epubBtn = app.buttons["home.sample.epub"]
        if epubBtn.waitForExistence(timeout: 3.0) {
            epubBtn.tap()
            let capsuleEPUB = app.descendants(matching: .any)["reader.capsule"].firstMatch
            XCTAssertTrue(capsuleEPUB.waitForExistence(timeout: 10.0), "EPUB bound hardcover reader should settle cleanly")
            Thread.sleep(forTimeInterval: 0.45)
            attachScreenshot(named: "03c_epub_bound_hardcover_reader")
            capsuleEPUB.tap()
            XCTAssertTrue(app.buttons["reader.bookmarkBtn"].waitForExistence(timeout: 3.0), "EPUB must expose bookmark toggle identical to PDF")
            XCTAssertTrue(app.buttons["reader.tocBtn"].exists, "EPUB must expose chapter TOC toggle")
            XCTAssertTrue(app.buttons["epub.typographyToggle"].exists, "EPUB must expose typography controls")
            XCTAssertTrue(app.buttons["capsule.petal.ink"].exists, "EPUB must expose full ink & eraser drawer identical to PDF")
            let returnHome = app.buttons["capsule.petal.home"]
            XCTAssertTrue(returnHome.waitForExistence(timeout: 3.0))
            returnHome.tap()
            Thread.sleep(forTimeInterval: 0.5)
        }

        // 3. 验证左侧索引区可互动小册子/书卷预览（轻滑翻页）-> 点击进入纯阅读舞台
        let multiPagePreview = app.descendants(matching: .any)["book.preview.multiPage"].firstMatch
        let epubPreview = app.descendants(matching: .any)["book.preview.epub"].firstMatch
        XCTAssertTrue(multiPagePreview.waitForExistence(timeout: 5.0), "Interactive PDF sheaf preview in left ledger should render")
        XCTAssertTrue(epubPreview.waitForExistence(timeout: 3.0), "Interactive EPUB hardcover preview in left ledger should render")
        multiPagePreview.swipeLeft()
        Thread.sleep(forTimeInterval: 0.3)
        let sampleBtn = app.buttons["home.sample.multiPage"]
        XCTAssertTrue(sampleBtn.waitForExistence(timeout: 3.0))
        sampleBtn.tap()
        Thread.sleep(forTimeInterval: 0.18)
        attachScreenshot(named: "02b_book_opening_3d")

        let capsule = app.descendants(matching: .any)["reader.capsule"].firstMatch
        XCTAssertTrue(capsule.waitForExistence(timeout: 7.0), "Pure reader must settle after 3D book-opening transition")
        Thread.sleep(forTimeInterval: 0.5)
        attachScreenshot(named: "03_pure_reader_open_book")

        // 自由拖动移动角落书签晶珠
        let capFrame = capsule.frame
        let cStart = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: capFrame.midX, dy: capFrame.midY))
        let cEnd = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: capFrame.midX - 180, dy: capFrame.midY - 80))
        cStart.press(forDuration: 0.06, thenDragTo: cEnd)
        Thread.sleep(forTimeInterval: 0.45)
        attachScreenshot(named: "03b_reader_corner_leaf_moved")

        // 4. 点开液态胶囊：向外散发弹出 7 个非重叠常用工具花瓣（弧盘已迁入笔盒）
        capsule.tap()
        XCTAssertTrue(app.buttons["capsule.petal.ruler"].waitForExistence(timeout: 2.5))
        XCTAssertTrue(app.buttons["capsule.petal.ink"].waitForExistence(timeout: 2.0))
        XCTAssertFalse(app.buttons["capsule.petal.arc"].exists, "Overlapping arc petal must be removed from capsule bloom")
        Thread.sleep(forTimeInterval: 0.5)
        attachScreenshot(named: "04_reader_capsule_bloomed")

        // 5. 打开硬质->液态形变笔刷与导出浮盒（支持弧盘入口 + 所有笔型 + 指绘模式 + 导出）
        app.buttons["capsule.petal.ink"].tap()
        let inkDrawer = app.descendants(matching: .any)["reader.inkDrawer"].firstMatch
        XCTAssertTrue(inkDrawer.waitForExistence(timeout: 2.5))
        XCTAssertTrue(app.buttons["ink.openArcBtn"].waitForExistence(timeout: 1.5), "Arc palette toggle should live cleanly inside ink drawer")
        let brushBtn = app.buttons["ink.tool.brushPen"]
        if brushBtn.exists { brushBtn.tap() }
        let fingerBtn = app.buttons["ink.fingerToggle"]
        if fingerBtn.exists { fingerBtn.tap() }
        Thread.sleep(forTimeInterval: 0.45)
        attachScreenshot(named: "05_reader_ink_morph_drawer")

        // 用指绘分别以毛笔和折叠转角荧光笔书写连续平滑矢量笔迹后截图验重与关闭笔盒
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.55))
            .press(forDuration: 0.08, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.58)))
        Thread.sleep(forTimeInterval: 0.20)

        let highlighterBtn = app.buttons["ink.tool.highlighter"]
        if highlighterBtn.exists {
            highlighterBtn.tap()
            Thread.sleep(forTimeInterval: 0.15)
            // Z 字折叠荧光笔画法（专门检验折叠角与往返处零重叠暗斑）
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.26, dy: 0.62))
                .press(forDuration: 0.06, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.56, dy: 0.63)))
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.56, dy: 0.63))
                .press(forDuration: 0.06, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.28, dy: 0.70)))
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.28, dy: 0.70))
                .press(forDuration: 0.06, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.58, dy: 0.71)))
            Thread.sleep(forTimeInterval: 0.30)
            attachScreenshot(named: "05b_highlighter_zero_overlap")
        }
        if fingerBtn.exists { fingerBtn.tap() }
        if app.buttons["ink.tool.readSelect"].exists { app.buttons["ink.tool.readSelect"].tap() }

        let inkClose = app.buttons["ink.closeBtn"]
        if inkClose.exists { inkClose.tap() }
        Thread.sleep(forTimeInterval: 0.3)

        // 6. 手指双击 / 长按选中文字 -> 上方弹出「复制 · 翻译 · 编辑 · 查询 · 共享」并唤起可调翻译详情窗
        let wordCoord = app.coordinate(withNormalizedOffset: CGVector(dx: 0.30, dy: 0.29))
        wordCoord.doubleTap()
        let callout = app.descendants(matching: .any)["selection.calloutBar"].firstMatch
        if !callout.waitForExistence(timeout: 2.5) {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.44, dy: 0.29)).doubleTap()
        }
        if callout.waitForExistence(timeout: 3.0) {
            XCTAssertTrue(app.buttons["selection.btn.copy"].exists)
            XCTAssertTrue(app.buttons["selection.btn.translate"].exists)
            XCTAssertTrue(app.buttons["selection.btn.edit"].exists)
            XCTAssertTrue(app.buttons["selection.btn.query"].exists)
            XCTAssertTrue(app.buttons["selection.btn.share"].exists)
            attachScreenshot(named: "06a_selection_callout_bar")
            app.buttons["selection.btn.translate"].tap()
            Thread.sleep(forTimeInterval: 0.45)
            attachScreenshot(named: "06_selection_callout_and_detail")
            let closeDetail = app.descendants(matching: .any)["detailTranslation.closeBtn"].firstMatch
            if closeDetail.exists { closeDetail.tap() }
            if app.buttons["selection.btn.dismiss"].exists {
                app.buttons["selection.btn.dismiss"].tap()
            }
        }
    }

    @MainActor
    func testHoverSingleWordAndPhrasePopupsRulerAndArcPaletteScreenshots() throws {
        // 单次启动复用 Showcase Harness，在同进程内切换 4 个高精度截屏场景，避免 Xcode 26 模拟器反复冷启与 terminate IPC 卡死
        let app = XCUIApplication()
        app.launchArguments = ["-YUEWEN_SCENE_SHOWCASE_HARNESS", "-YUEWEN_SCENE_SINGLE_HOVER"]
        app.launch()

        // 场景 A：Pencil 悬停单词 -> 上下双自适应窗（语境翻译 + 词典翻译）
        XCTAssertTrue(app.descendants(matching: .any)["hover.popupContainer"].firstMatch.waitForExistence(timeout: 6.0))
        XCTAssertTrue(app.descendants(matching: .any)["hover.contextPopup"].firstMatch.waitForExistence(timeout: 2.0))
        XCTAssertTrue(app.descendants(matching: .any)["hover.dictionaryPopup"].firstMatch.exists)
        Thread.sleep(forTimeInterval: 0.45)
        attachScreenshot(named: "07_hover_single_word_dual_popups")

        // 场景 B：Pencil 悬停识别词组（river bank）-> 逐词上方小窗 + 统领大窗
        let phraseTrigger = app.buttons["test.scene.phraseHover"]
        XCTAssertTrue(phraseTrigger.waitForExistence(timeout: 3.0))
        phraseTrigger.tap()
        XCTAssertTrue(app.descendants(matching: .any)["hover.phraseSummaryPopup"].firstMatch.waitForExistence(timeout: 4.0))
        XCTAssertTrue(app.descendants(matching: .any)["hover.miniWord.0"].firstMatch.exists)
        XCTAssertTrue(app.descendants(matching: .any)["hover.miniWord.1"].firstMatch.exists)
        Thread.sleep(forTimeInterval: 0.45)
        attachScreenshot(named: "08_hover_phrase_multi_popups")

        // 场景 D（在画笔提交前截取洁净纸面）：双层同心工具弧盘展开（深墨绿暗色调）
        let arcTrigger = app.buttons["test.scene.arcExtended"]
        XCTAssertTrue(arcTrigger.waitForExistence(timeout: 3.0))
        arcTrigger.tap()
        XCTAssertTrue(app.descendants(matching: .any)["arc.overlay"].firstMatch.waitForExistence(timeout: 4.0))
        XCTAssertTrue(app.buttons["arc.outer.rulerToggle"].exists)
        XCTAssertTrue(app.buttons["arc.slot.eraser"].exists)
        Thread.sleep(forTimeInterval: 0.45)
        attachScreenshot(named: "10_arc_palette_dual_layer_dark_frost")

        // 场景 C：自研无限光学折射直尺 + 实时角度水滴 + 跨页连续矢量笔迹
        let rulerTrigger = app.buttons["test.scene.rulerCrosspage"]
        XCTAssertTrue(rulerTrigger.waitForExistence(timeout: 3.0))
        rulerTrigger.tap()
        XCTAssertTrue(app.descendants(matching: .any)["reader.physicalRuler"].firstMatch.waitForExistence(timeout: 4.0))
        XCTAssertTrue(app.descendants(matching: .any)["ruler.angleBadge"].firstMatch.exists)
        Thread.sleep(forTimeInterval: 0.55)
        attachScreenshot(named: "09_physical_ruler_refraction_crosspage")

        let cleanupTrigger = app.buttons["test.scene.cleanup"]
        if cleanupTrigger.exists {
            cleanupTrigger.tap()
            Thread.sleep(forTimeInterval: 0.2)
        }
    }

    private func attachScreenshot(from _: XCUIApplication? = nil, named name: String) {
        let img = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: img)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
