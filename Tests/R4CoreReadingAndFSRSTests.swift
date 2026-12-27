import Foundation
import XCTest
@testable import YuewenPrototype

@MainActor
final class R4CoreReadingAndFSRSTests: XCTestCase {

    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("yuewen_r4_core_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func testVocabFSRSReviewProgressionAndIntervalOrdering() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let db = UserDatabaseStore(databaseURL: dir.appendingPathComponent("fsrs_vocab.sqlite"))
        let model = PrototypeWorkspaceModel(
            databaseStore: db,
            assetsDirectory: dir,
            shouldLoadDefaults: false
        )

        let t0 = Date(timeIntervalSince1970: 1_760_000_000)
        let entryA = SavedDictionaryEntry(
            wordOrPhrase: "epistemology",
            translation: "认识论；知识论",
            contextSentence: "Scientific epistemology distinguishes empirical corroboration from dogma.",
            sourceLanguage: "en",
            targetLanguage: "zh-Hans",
            documentFingerprint: "doc_fp_1",
            pageIndex: 2,
            note: "哲学核心词汇",
            savedAt: t0
        )
        let entryB = SavedDictionaryEntry(
            wordOrPhrase: "parsimonious",
            translation: "简约的；节俭的",
            contextSentence: "The model selects the most parsimonious explanation consistent with observation.",
            sourceLanguage: "en",
            targetLanguage: "zh-Hans",
            documentFingerprint: "doc_fp_1",
            pageIndex: 4,
            savedAt: t0.addingTimeInterval(5)
        )
        model.translationEngine.upsertEntry(entryA)
        model.translationEngine.upsertEntry(entryB)

        // 1) 新收藏词条全部进入初始待复习队列
        let initialDue = model.dueVocabularyEntries(now: t0)
        XCTAssertEqual(Set(initialDue.map(\.id)), Set([entryA.id, entryB.id]))
        XCTAssertEqual(model.previewFSRSIntervalText(for: entryA.id, rating: .again, now: t0), "10 分钟")
        let goodPreview = FSRSScheduler.schedule(state: model.fsrsState(for: entryA.id), rating: .good, now: t0)
        let easyPreview = FSRSScheduler.schedule(state: model.fsrsState(for: entryA.id), rating: .easy, now: t0)
        XCTAssertGreaterThanOrEqual(easyPreview.scheduledIntervalDays, goodPreview.scheduledIntervalDays)

        // 2) 对词条 A 评分「简单」：移出近期队列并计数 +1
        let outcomeA1 = model.reviewVocabularyEntry(entryA.id, rating: .easy, now: t0)
        XCTAssertEqual(model.vocabReviewedTodayCount, 1)
        XCTAssertEqual(outcomeA1.nextState.phase, .review)
        XCTAssertEqual(outcomeA1.nextState.reps, 1)

        // 3) 对词条 B 评分「重来」：保持短暂再学习（10 分钟后再次到期）
        let outcomeB1 = model.reviewVocabularyEntry(entryB.id, rating: .again, now: t0)
        XCTAssertEqual(model.vocabReviewedTodayCount, 2)
        XCTAssertEqual(outcomeB1.nextState.phase, .learning)
        XCTAssertEqual(outcomeB1.nextState.lapses, 1)

        let dueAfter15Min = model.dueVocabularyEntries(now: t0.addingTimeInterval(900))
        XCTAssertEqual(dueAfter15Min.map(\.id), [entryB.id])

        // 4) 到期后再次复习词条 A 应增长间隔稳定性
        let futureDate = outcomeA1.nextState.dueAt.addingTimeInterval(3600)
        let outcomeA2 = model.reviewVocabularyEntry(entryA.id, rating: .good, now: futureDate)
        XCTAssertGreaterThan(outcomeA2.scheduledIntervalDays, outcomeA1.scheduledIntervalDays)

        // 5) 验证 FSRS 状态 JSON 编解码保真
        let rawMap = [entryA.id.uuidString: outcomeA2.nextState]
        let encoded = try JSONEncoder().encode(rawMap)
        let decoded = try JSONDecoder().decode([String: FSRSCardState].self, from: encoded)
        XCTAssertEqual(decoded[entryA.id.uuidString], outcomeA2.nextState)

        await model.shutdownForTeardown()
    }

    func testTwoScopeAppearanceCustomizationIndependence() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        XCTAssertEqual(AppearanceCustomizationScope.allCases, [.home, .reader])

        let db = UserDatabaseStore(databaseURL: dir.appendingPathComponent("appearance.sqlite"))
        let model = PrototypeWorkspaceModel(
            databaseStore: db,
            assetsDirectory: dir,
            shouldLoadDefaults: false
        )

        let initialHomePalette = model.palettePreset(for: .home)
        let initialHomeBackdrop = model.backdropPreset(for: .home)

        model.setPalettePreset(.indigoCeladon, scope: .reader)
        XCTAssertEqual(model.palettePreset(for: .reader), .indigoCeladon)
        XCTAssertEqual(model.backdropPreset(for: .reader), .deepNordicGlass)
        XCTAssertEqual(model.palettePreset(for: .home), initialHomePalette)
        XCTAssertEqual(model.backdropPreset(for: .home), initialHomeBackdrop)

        model.setBackdropPreset(.warmParchmentFrost, scope: .home)
        XCTAssertEqual(model.backdropPreset(for: .home), .warmParchmentFrost)
        XCTAssertEqual(model.palettePreset(for: .home), .daylightEmerald)
        XCTAssertEqual(model.palettePreset(for: .reader), .indigoCeladon)
        XCTAssertEqual(model.backdropPreset(for: .reader), .deepNordicGlass)

        await model.shutdownForTeardown()
    }

    func testPageJumpClampingAndBookmarkToggleState() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let db = UserDatabaseStore(databaseURL: dir.appendingPathComponent("page_jump.sqlite"))
        let model = PrototypeWorkspaceModel(
            databaseStore: db,
            assetsDirectory: dir,
            shouldLoadDefaults: false
        )

        model.currentDocumentPageCount = 24
        model.activePageIndex = 3
        let tokenBefore = model.jumpToPageToken

        model.jumpToPage(999)
        XCTAssertEqual(model.requestedPageIndex, 23)
        XCTAssertEqual(model.jumpToPageToken, tokenBefore + 1)

        model.jumpToPage(-10)
        XCTAssertEqual(model.requestedPageIndex, 0)
        XCTAssertEqual(model.jumpToPageToken, tokenBefore + 2)

        XCTAssertFalse(model.currentBookmarks.contains(3))
        model.toggleCurrentPageBookmark()
        XCTAssertTrue(model.currentBookmarks.contains(3))
        model.toggleCurrentPageBookmark()
        XCTAssertFalse(model.currentBookmarks.contains(3))

        await model.shutdownForTeardown()
    }
}
