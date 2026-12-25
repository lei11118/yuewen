import XCTest

final class YuewenUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    override func tearDownWithError() throws {
        runOnMainActor {
            let app = XCUIApplication()
            if app.state != .notRunning {
                app.terminate()
                _ = app.wait(for: .notRunning, timeout: 10.0)
            }
        }
    }

    private func runOnMainActor(_ work: @MainActor @Sendable () -> Void) {
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                work()
            }
        } else {
            DispatchQueue.main.sync {
                MainActor.assumeIsolated {
                    work()
                }
            }
        }
    }

    @MainActor
    private func launchApp(arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        if app.state != .notRunning {
            app.terminate()
            _ = app.wait(for: .notRunning, timeout: 10.0)
        }
        app.launchArguments = arguments
        app.launch()
        return app
    }

    @MainActor
    @discardableResult
    private func waitUntilNotExists(_ element: XCUIElement, timeout: TimeInterval = 3.5) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while element.exists && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
        return !element.exists
    }

    @MainActor
    func testHomeFlowCleanReaderCapsuleSelectionAndMorphWindows() throws {
        let app = launchApp()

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
                if (textSearch.value(forKey: "hasKeyboardFocus") as? Bool) != true {
                    textSearch.tap()
                    Thread.sleep(forTimeInterval: 0.35)
                }
                textSearch.typeText("equity\n")
                Thread.sleep(forTimeInterval: 0.55)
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
            XCTAssertTrue(capsuleEPUB.waitForExistence(timeout: 12.0), "EPUB bound hardcover reader should settle cleanly")
            let loadingEPUB = app.descendants(matching: .any)["reader.loadingBanner"].firstMatch
            if loadingEPUB.exists {
                XCTAssertTrue(waitUntilNotExists(loadingEPUB, timeout: 15.0), "EPUB reader must finish loading before interaction")
            }
            Thread.sleep(forTimeInterval: 0.45)
            attachScreenshot(named: "03c_epub_bound_hardcover_reader")
            capsuleEPUB.tap()
            XCTAssertTrue(app.buttons["reader.bookmarkBtn"].waitForExistence(timeout: 4.0), "EPUB must expose bookmark toggle identical to PDF")
            XCTAssertTrue(app.buttons["reader.tocBtn"].waitForExistence(timeout: 4.0), "EPUB must expose chapter TOC toggle")
            XCTAssertTrue(app.buttons["epub.typographyToggle"].exists, "EPUB must expose typography controls")
            XCTAssertTrue(app.buttons["capsule.petal.ink"].exists, "EPUB must expose full ink & eraser drawer identical to PDF")
            let returnHome = app.buttons["capsule.petal.home"]
            XCTAssertTrue(returnHome.waitForExistence(timeout: 4.0))
            returnHome.tap()
            _ = app.buttons["home.openDocumentsBtn"].waitForExistence(timeout: 12.0)
            Thread.sleep(forTimeInterval: 0.7)
        }

        // 3. 验证左侧索引区可互动小册子/书卷预览（轻滑翻页）-> 点击进入纯阅读舞台
        let multiPagePreview = app.descendants(matching: .any)["book.preview.multiPage"].firstMatch
        let epubPreview = app.descendants(matching: .any)["book.preview.epub"].firstMatch
        XCTAssertTrue(multiPagePreview.waitForExistence(timeout: 12.0), "Interactive PDF sheaf preview in left ledger should render")
        XCTAssertTrue(epubPreview.waitForExistence(timeout: 4.0), "Interactive EPUB hardcover preview in left ledger should render")
        multiPagePreview.swipeLeft()
        Thread.sleep(forTimeInterval: 0.9)
        let sampleBtn = app.buttons["home.sample.multiPage"]
        XCTAssertTrue(sampleBtn.waitForExistence(timeout: 4.0))
        let hittableDeadline = Date().addingTimeInterval(2.5)
        while !sampleBtn.isHittable && Date() < hittableDeadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
        XCTAssertTrue(sampleBtn.isHittable, "home.sample.multiPage must be hittable after swipeLeft")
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
        XCTAssertTrue(app.buttons["capsule.petal.ruler"].waitForExistence(timeout: 5.0))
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

        // 收尾返回首页并确保阅读舞台干净释放，避免 Xcode 26 Runner 在下一个测试 launch 时 terminate 超时
        if !app.buttons["capsule.petal.home"].exists {
            let cap = app.descendants(matching: .any)["reader.capsule"].firstMatch
            if cap.exists {
                cap.tap()
            }
        }
        let finishHomePetal = app.buttons["capsule.petal.home"]
        if finishHomePetal.waitForExistence(timeout: 2.5) {
            finishHomePetal.tap()
            _ = app.buttons["home.openDocumentsBtn"].waitForExistence(timeout: 4.0)
        }
    }

    @MainActor
    func testHoverSingleWordAndPhrasePopupsRulerAndArcPaletteScreenshots() throws {
        // 单次启动复用 Showcase Harness，在同进程内切换 4 个高精度截屏场景，避免 Xcode 26 模拟器反复冷启与 terminate IPC 卡死
        let app = launchApp(arguments: ["-YUEWEN_SCENE_SHOWCASE_HARNESS", "-YUEWEN_SCENE_SINGLE_HOVER"])

        // 场景 A：Pencil 悬停单词 -> 上下双自适应窗（语境翻译 + 词典翻译）
        XCTAssertTrue(app.descendants(matching: .any)["hover.popupContainer"].firstMatch.waitForExistence(timeout: 12.0))
        let contextPopup = app.descendants(matching: .any)["hover.contextPopup"].firstMatch
        XCTAssertTrue(contextPopup.waitForExistence(timeout: 2.0))
        XCTAssertTrue(app.descendants(matching: .any)["hover.dictionaryPopup"].firstMatch.exists)
        let singleSaveBtn = app.buttons["hover.saveDictBtn"].firstMatch
        let singleSpeakBtn = app.buttons["hover.speakBtn"].firstMatch
        XCTAssertTrue(singleSaveBtn.waitForExistence(timeout: 2.0), "Single-word hover card must expose hover.saveDictBtn")
        XCTAssertTrue(singleSpeakBtn.waitForExistence(timeout: 2.0), "Single-word hover card must expose hover.speakBtn")
        Thread.sleep(forTimeInterval: 0.55)
        let paddedContextFrame = contextPopup.frame.insetBy(dx: -2.0, dy: -2.0)
        XCTAssertTrue(
            paddedContextFrame.contains(singleSaveBtn.frame),
            "hover.saveDictBtn frame \(singleSaveBtn.frame) overflowed hover.contextPopup frame \(contextPopup.frame)"
        )
        XCTAssertTrue(
            paddedContextFrame.contains(singleSpeakBtn.frame),
            "hover.speakBtn frame \(singleSpeakBtn.frame) overflowed hover.contextPopup frame \(contextPopup.frame)"
        )
        Thread.sleep(forTimeInterval: 0.45)
        attachScreenshot(named: "07_hover_single_word_dual_popups")

        // 场景 A 扩展（R2/R5）：展开结构化词典卡片（词形/领域/搭配/例句）并收藏一条入个人生词本
        let expandExtrasBtn = app.buttons["hover.expandExtrasBtn"].firstMatch
        XCTAssertTrue(expandExtrasBtn.waitForExistence(timeout: 4.0), "Single-word hover card must expose hover.expandExtrasBtn")
        expandExtrasBtn.tap()
        Thread.sleep(forTimeInterval: 0.65)
        XCTAssertTrue(app.descendants(matching: .any)["hover.extrasSection"].firstMatch.waitForExistence(timeout: 3.5), "Expanded hover extras section must appear")

        let saveHoverDictBtn = app.buttons["hover.saveDictBtn"].firstMatch
        XCTAssertTrue(saveHoverDictBtn.waitForExistence(timeout: 3.5), "Hover card must expose hover.saveDictBtn")
        let saveDeadline = Date().addingTimeInterval(3.0)
        while !saveHoverDictBtn.isHittable && Date() < saveDeadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
        XCTAssertTrue(saveHoverDictBtn.isHittable, "hover.saveDictBtn must be hittable")
        saveHoverDictBtn.tap()
        Thread.sleep(forTimeInterval: 0.25)
        attachScreenshot(named: "19_hover_structured_dict_card")

        // 场景 B：Pencil 悬停识别词组（river bank）-> 逐词上方小窗 + 统领大窗
        let phraseTrigger = app.buttons["test.scene.phraseHover"]
        XCTAssertTrue(phraseTrigger.waitForExistence(timeout: 3.0))
        phraseTrigger.tap()
        let phrasePopup = app.descendants(matching: .any)["hover.phraseSummaryPopup"].firstMatch
        XCTAssertTrue(phrasePopup.waitForExistence(timeout: 4.0))
        XCTAssertTrue(app.descendants(matching: .any)["hover.miniWord.0"].firstMatch.exists)
        XCTAssertTrue(app.descendants(matching: .any)["hover.miniWord.1"].firstMatch.exists)
        let riverBankTitle = phrasePopup.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "river bank")).firstMatch
        XCTAssertTrue(riverBankTitle.waitForExistence(timeout: 2.0), "hover.phraseSummaryPopup must display 'river bank' title without clipping")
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

    @MainActor
    func testTechTreeAtlasNavigationImportAndMasteryFlow() throws {
        let app = launchApp()

        let techTreeEntry = app.buttons["home.techTreeButton"]
        XCTAssertTrue(techTreeEntry.waitForExistence(timeout: 8.0), "Home TechTree entry pill must exist")
        techTreeEntry.tap()

        let atlas = app.descendants(matching: .any)["techtree.atlas"].firstMatch
        XCTAssertTrue(atlas.waitForExistence(timeout: 6.0), "TechTreeAtlasView must present cleanly")
        Thread.sleep(forTimeInterval: 0.75)
        attachScreenshot(named: "11_tech_tree_full_atlas")

        // 打开全息量化雷达面板 + 国内基础教育主科认领确认窗 + 撤回条验证
        let dashboardToggle = app.buttons["techtree.dashboardToggleBtn"]
        XCTAssertTrue(dashboardToggle.waitForExistence(timeout: 3.0), "Cosmic HUD dashboard toggle must exist")
        dashboardToggle.tap()
        let dashboard = app.descendants(matching: .any)["techtree.dashboardSheet"].firstMatch
        XCTAssertTrue(dashboard.waitForExistence(timeout: 3.0), "Quantified holographic dashboard must open")

        let claimPrimary = app.buttons["techtree.claim.elementary"]
        if !claimPrimary.waitForExistence(timeout: 2.0) || !claimPrimary.isHittable {
            dashboard.swipeUp()
        }
        if claimPrimary.waitForExistence(timeout: 2.0) {
            claimPrimary.tap()
            let claimSheet = app.descendants(matching: .any)["techtree.claim.confirmSheet"].firstMatch
            XCTAssertTrue(claimSheet.waitForExistence(timeout: 3.0), "China main-subject confirm modal must open")
            let excludedSection = app.descendants(matching: .any)["techtree.claim.excludedSection"].firstMatch
            XCTAssertTrue(excludedSection.exists, "Excluded non-core literacy courses section must be shown")
            Thread.sleep(forTimeInterval: 0.35)
            attachScreenshot(named: "11b_tech_tree_china_claim_modal")

            let confirmClaim = app.buttons["techtree.claim.confirmBtn"]
            XCTAssertTrue(confirmClaim.exists)
            confirmClaim.tap()
            Thread.sleep(forTimeInterval: 0.35)
        }

        // 从 24 学科大陆矩阵点击「物理」，执行连续光学飞跃与缩放入岛（显影研究分支与未决空洞海岸）
        let physicsDomain = app.buttons["techtree.domain.physics"]
        if !physicsDomain.isHittable {
            dashboard.swipeDown()
            Thread.sleep(forTimeInterval: 0.2)
        }
        XCTAssertTrue(physicsDomain.waitForExistence(timeout: 3.0), "Physics discipline pill must exist in 24-discipline matrix")
        physicsDomain.tap()
        Thread.sleep(forTimeInterval: 0.65)

        let zoomInBtn = app.buttons["techtree.zoomInBtn"]
        if zoomInBtn.waitForExistence(timeout: 2.0) && zoomInBtn.isHittable {
            zoomInBtn.tap()
            Thread.sleep(forTimeInterval: 0.28)
            zoomInBtn.tap()
        }
        Thread.sleep(forTimeInterval: 0.65)
        attachScreenshot(named: "11c_tech_tree_physics_optical_zoom")

        // 切换观测透镜验证
        let questLens = app.buttons["techtree.lens.quest_frontier"]
        if questLens.exists && questLens.isHittable {
            questLens.tap()
            Thread.sleep(forTimeInterval: 0.2)
        }
        let defaultLens = app.buttons["techtree.lens.domain_nebula"]
        if defaultLens.exists && defaultLens.isHittable {
            defaultLens.tap()
        }

        // 检索聚焦凝聚态物理前沿专题模块并打开右侧透明钛金 Inspector Blade
        let searchField = app.textFields["techtree.searchField"]
        XCTAssertTrue(searchField.waitForExistence(timeout: 3.0), "Cosmic HUD search field must exist")
        searchField.tap()
        Thread.sleep(forTimeInterval: 0.3)
        if (searchField.value(forKey: "hasKeyboardFocus") as? Bool) != true {
            searchField.tap()
            Thread.sleep(forTimeInterval: 0.3)
        }
        searchField.typeText("phys.cm_superconductivity_bcs\n")
        Thread.sleep(forTimeInterval: 0.75)

        let targetNodeBtn = app.buttons["techtree.node.phys.cm_superconductivity_bcs"]
        if targetNodeBtn.waitForExistence(timeout: 4.0) && targetNodeBtn.isHittable {
            targetNodeBtn.tap()
        } else {
            let anyPhysicsBtn = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'techtree.node.phys.'")).firstMatch
            if anyPhysicsBtn.waitForExistence(timeout: 3.0) && anyPhysicsBtn.isHittable {
                anyPhysicsBtn.tap()
            } else {
                let anyVisibleBtn = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'techtree.node.'")).firstMatch
                XCTAssertTrue(anyVisibleBtn.waitForExistence(timeout: 4.0), "At least one cosmic star node must be hittable")
                anyVisibleBtn.tap()
            }
        }

        let drawer = app.descendants(matching: .any)["techtree.detailDrawer"].firstMatch
        XCTAssertTrue(drawer.waitForExistence(timeout: 4.0), "Cosmic Inspector Blade must open")
        let textbooksCard = app.descendants(matching: .any)["techtree.detail.textbooksCard"].firstMatch
        XCTAssertTrue(textbooksCard.waitForExistence(timeout: 3.0), "Dual CN/Global classic textbooks card must appear in inspector blade")

        let firstUnitBtn = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'techtree.unit.'")).firstMatch
        if firstUnitBtn.waitForExistence(timeout: 3.0) {
            firstUnitBtn.tap()
            Thread.sleep(forTimeInterval: 0.25)
        }
        let bookmarkGoalBtn = app.buttons["techtree.detail.bookmarkBtn"]
        if bookmarkGoalBtn.exists {
            bookmarkGoalBtn.tap()
            Thread.sleep(forTimeInterval: 0.2)
        }
        Thread.sleep(forTimeInterval: 0.35)
        attachScreenshot(named: "12_tech_tree_domain_detail")

        let prereqRow = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'techtree.prereq.'")).firstMatch
        let nextStepRow = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'techtree.nextStep.'")).firstMatch
        if nextStepRow.exists && nextStepRow.isHittable {
            nextStepRow.tap()
            Thread.sleep(forTimeInterval: 0.3)
        } else if prereqRow.exists && prereqRow.isHittable {
            prereqRow.tap()
            Thread.sleep(forTimeInterval: 0.3)
        }

        let closeDrawer = app.buttons["techtree.detailCloseBtn"]
        if closeDrawer.exists {
            closeDrawer.tap()
            Thread.sleep(forTimeInterval: 0.25)
        }

        // 切换「横脉」布局再切回「星云」验证三态无卡顿切换
        let dirBtn = app.buttons["techtree.directionBtn"]
        if dirBtn.exists && dirBtn.isHittable {
            dirBtn.tap()
            Thread.sleep(forTimeInterval: 0.4)
        }

        // 打开大纲导入向导 -> 点击 Markdown 示例 -> 预览校验 -> 确认导入
        let importBtn = app.buttons["techtree.importButton"]
        XCTAssertTrue(importBtn.waitForExistence(timeout: 3.0))
        importBtn.tap()

        let mdSampleBtn = app.buttons["techtree.import.sample.markdown"]
        XCTAssertTrue(mdSampleBtn.waitForExistence(timeout: 4.0), "Markdown template sample button must exist")
        mdSampleBtn.tap()
        Thread.sleep(forTimeInterval: 0.45)

        let previewCard = app.descendants(matching: .any)["techtree.import.previewCard"].firstMatch
        XCTAssertTrue(previewCard.waitForExistence(timeout: 3.0), "Import validation preview card must appear")
        attachScreenshot(named: "13_tech_tree_import_flow")

        let confirmImport = app.buttons["techtree.import.confirmBtn"]
        if confirmImport.exists && confirmImport.isEnabled {
            confirmImport.tap()
            Thread.sleep(forTimeInterval: 0.5)
        } else {
            let closeImport = app.buttons["techtree.import.closeBtn"]
            if closeImport.exists { closeImport.tap() }
        }

        let closeAtlas = app.buttons["techtree.closeBtn"]
        XCTAssertTrue(closeAtlas.waitForExistence(timeout: 3.0))
        closeAtlas.tap()
        Thread.sleep(forTimeInterval: 0.35)
    }

    @MainActor
    func testTechTreeAllTeachableCanonCompletionCeremony() throws {
        let app = launchApp(arguments: ["-YUEWEN_SCENE_TECHTREE_NEAR_COMPLETE"])

        let atlas = app.descendants(matching: .any)["techtree.atlas"].firstMatch
        XCTAssertTrue(atlas.waitForExistence(timeout: 8.0), "Near-complete TechTree must present cleanly")
        Thread.sleep(forTimeInterval: 0.65)

        let quickQuest = app.buttons["techtree.quickQuestBtn"]
        XCTAssertTrue(quickQuest.waitForExistence(timeout: 5.0), "Final direction apex quest button must appear")
        quickQuest.tap()

        let masterBtn = app.buttons["techtree.status.mastered"]
        XCTAssertTrue(masterBtn.waitForExistence(timeout: 4.0), "Final apex node drawer must open")
        masterBtn.tap()

        let ceremony = app.descendants(matching: .any)["techtree.canonCompendiumOverlay"].firstMatch
        XCTAssertTrue(ceremony.waitForExistence(timeout: 5.0), "Completing all teachable textbooks must present 已修毕人类可授之学 compendium")
        XCTAssertTrue(app.staticTexts["已修毕人类可授之学"].exists, "Compendium title must show 已修毕人类可授之学")
        Thread.sleep(forTimeInterval: 0.5)
        attachScreenshot(named: "13b_tech_tree_human_canon_summit")

        let closeCeremony = app.buttons["techtree.canonCompendium.closeBtn"]
        XCTAssertTrue(closeCeremony.waitForExistence(timeout: 3.0))
        closeCeremony.tap()
    }

    @MainActor
    func testR5AtelierDelightsEPUBTocRibbonAndStructuredDict() throws {
        let app = launchApp()

        // 1. 打开示例 EPUB 验证多级目录抽屉 + 章节阅读节奏胶囊
        let epubBtn = app.buttons["home.sample.epub"]
        XCTAssertTrue(epubBtn.waitForExistence(timeout: 8.0))
        epubBtn.tap()

        let capsule = app.descendants(matching: .any)["reader.capsule"].firstMatch
        XCTAssertTrue(capsule.waitForExistence(timeout: 12.0), "EPUB reader must settle cleanly")
        let loadingBanner = app.descendants(matching: .any)["reader.loadingBanner"].firstMatch
        if loadingBanner.exists {
            XCTAssertTrue(waitUntilNotExists(loadingBanner, timeout: 15.0), "EPUB reader must finish loading before opening TOC")
        }
        capsule.tap()

        let tocBtn = app.buttons["reader.tocBtn"]
        XCTAssertTrue(tocBtn.waitForExistence(timeout: 6.0))
        tocBtn.tap()
        Thread.sleep(forTimeInterval: 0.45)
        XCTAssertTrue(app.descendants(matching: .any)["reader.toc.pacePill"].firstMatch.waitForExistence(timeout: 3.0))
        attachScreenshot(named: "14_epub_toc_illustrations_clean")

        let tocWindow = app.descendants(matching: .any)["window.readerTOC"].firstMatch
        let closeTOC = app.buttons["readerTOC.closeBtn"]
        XCTAssertTrue(closeTOC.waitForExistence(timeout: 3.0), "TOC close button must exist")
        closeTOC.tap()
        XCTAssertTrue(waitUntilNotExists(tocWindow, timeout: 3.5), "TOC window must dismiss before expanding capsule")

        // 2. 点击 readerTOC 时胶囊会自动收起，因此先检查并重新展开 reader.capsule，再强断言丝带书签与聚光带交互
        if !app.buttons["reader.ribbon.peek"].exists || !app.buttons["capsule.petal.ruler"].exists {
            XCTAssertTrue(capsule.waitForExistence(timeout: 3.0), "Reader capsule must exist after closing TOC")
            capsule.tap()
            Thread.sleep(forTimeInterval: 0.35)
        }

        let ribbonBtn = app.buttons["reader.ribbon.peek"]
        XCTAssertTrue(ribbonBtn.waitForExistence(timeout: 3.0), "Expanded capsule must expose reader.ribbon.peek")
        ribbonBtn.tap()
        Thread.sleep(forTimeInterval: 0.25)

        let rulerPetal = app.buttons["capsule.petal.ruler"]
        XCTAssertTrue(rulerPetal.waitForExistence(timeout: 3.0), "Expanded capsule must expose capsule.petal.ruler")
        rulerPetal.tap()

        let spotlightToggle = app.buttons["ruler.spotlightToggle"]
        XCTAssertTrue(spotlightToggle.waitForExistence(timeout: 3.5), "Physical ruler must expose ruler.spotlightToggle")
        spotlightToggle.tap()
        Thread.sleep(forTimeInterval: 0.45)
        attachScreenshot(named: "15_ribbon_bookmark_spotlight")

        // 还原关闭聚光带与直尺
        if spotlightToggle.exists {
            spotlightToggle.tap()
            Thread.sleep(forTimeInterval: 0.2)
        }
        if !rulerPetal.exists {
            capsule.tap()
        }
        XCTAssertTrue(rulerPetal.waitForExistence(timeout: 2.5))
        rulerPetal.tap()
        Thread.sleep(forTimeInterval: 0.25)

        if !app.buttons["capsule.petal.home"].exists {
            capsule.tap()
        }
        let returnHome = app.buttons["capsule.petal.home"]
        XCTAssertTrue(returnHome.waitForExistence(timeout: 3.0))
        returnHome.tap()
        XCTAssertTrue(app.buttons["home.openDocumentsBtn"].waitForExistence(timeout: 5.0), "Must return cleanly to Home screen")

        // 3. 个人词典与生词书摘遮挡自测（确保至少收藏 1 条后再切换遮挡自测）
        let dictBtn = app.buttons["home.dictionaryBtn"]
        XCTAssertTrue(dictBtn.waitForExistence(timeout: 4.0))
        dictBtn.tap()

        let dictWindow = app.descendants(matching: .any)["window.dictionary"].firstMatch
        XCTAssertTrue(dictWindow.waitForExistence(timeout: 3.5), "Personal dictionary window must open")

        let searchField = app.textFields["dict.searchField"].firstMatch
        XCTAssertTrue(searchField.waitForExistence(timeout: 3.0), "dict.searchField must exist")
        searchField.tap()
        Thread.sleep(forTimeInterval: 0.3)
        if (searchField.value(forKey: "hasKeyboardFocus") as? Bool) != true {
            searchField.tap()
            Thread.sleep(forTimeInterval: 0.3)
        }
        searchField.typeText("function\n")
        Thread.sleep(forTimeInterval: 0.6)

        let saveHit0 = app.buttons["dict.hit.save.0"].firstMatch
        XCTAssertTrue(saveHit0.waitForExistence(timeout: 4.0), "Searching 'function' must display dict.hit.save.0")
        saveHit0.tap()
        Thread.sleep(forTimeInterval: 0.25)

        let savedTab = app.buttons["dict.tab.saved"]
        XCTAssertTrue(savedTab.waitForExistence(timeout: 3.0), "dict.tab.saved must exist")
        savedTab.tap()
        Thread.sleep(forTimeInterval: 0.35)

        let flashcardToggle = app.buttons["dict.flashcard.modeToggle"]
        XCTAssertTrue(flashcardToggle.waitForExistence(timeout: 3.5), "Saved tab must contain at least 1 entry card and show dict.flashcard.modeToggle")
        flashcardToggle.tap()
        Thread.sleep(forTimeInterval: 0.3)

        let revealBtn = app.buttons["dict.flashcard.reveal"].firstMatch
        XCTAssertTrue(revealBtn.waitForExistence(timeout: 3.0), "Flashcard mask mode must show dict.flashcard.reveal")
        revealBtn.tap()
        Thread.sleep(forTimeInterval: 0.25)
        XCTAssertTrue(app.buttons["dict.flashcard.reveal.hide"].firstMatch.waitForExistence(timeout: 2.5), "Revealed card must transition to hide state")

        attachScreenshot(named: "16_personal_dictionary_flashcard")
        let closeDict = app.descendants(matching: .any)["dictionary.closeBtn"].firstMatch
        XCTAssertTrue(closeDict.waitForExistence(timeout: 2.5))
        closeDict.tap()
        XCTAssertTrue(waitUntilNotExists(dictWindow, timeout: 3.5), "Dictionary window must close cleanly before opening search")

        // 4. 全局检索与备份设置精装书斋皮肤统一检查（关闭前一个弹窗并等待彻底消失后再开启下一个）
        let searchBtn = app.buttons["home.searchBtn"]
        XCTAssertTrue(searchBtn.waitForExistence(timeout: 3.0))
        searchBtn.tap()
        let searchSheet = app.descendants(matching: .any)["search.sheet"].firstMatch
        XCTAssertTrue(searchSheet.waitForExistence(timeout: 3.0))
        Thread.sleep(forTimeInterval: 0.35)
        attachScreenshot(named: "17_global_search_atelier")

        let closeGlobalSearch = app.descendants(matching: .any)["globalSearch.closeBtn"].firstMatch
        let closeReaderSearch = app.descendants(matching: .any)["search.closeBtn"].firstMatch
        if closeGlobalSearch.exists {
            closeGlobalSearch.tap()
        } else if closeReaderSearch.exists {
            closeReaderSearch.tap()
        } else {
            XCTFail("Search close button (globalSearch.closeBtn / search.closeBtn) must exist")
        }
        XCTAssertTrue(waitUntilNotExists(searchSheet, timeout: 3.5), "Search sheet must fully disappear before opening settings")

        let settingsBtn = app.buttons["home.accountSettingsBtn"]
        XCTAssertTrue(settingsBtn.waitForExistence(timeout: 3.0))
        settingsBtn.tap()
        let settingsSheet = app.descendants(matching: .any)["settings.sheet"].firstMatch
        XCTAssertTrue(settingsSheet.waitForExistence(timeout: 3.0))
        Thread.sleep(forTimeInterval: 0.35)
        attachScreenshot(named: "18_backup_settings_atelier")
        let closeSettings = app.descendants(matching: .any)["settings.closeBtn"].firstMatch
        XCTAssertTrue(closeSettings.waitForExistence(timeout: 2.5))
        closeSettings.tap()
        XCTAssertTrue(waitUntilNotExists(settingsSheet, timeout: 3.5), "Settings sheet must dismiss cleanly")
    }

    @MainActor
    private func attachScreenshot(from _: XCUIApplication? = nil, named name: String) {
        let img = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: img)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
