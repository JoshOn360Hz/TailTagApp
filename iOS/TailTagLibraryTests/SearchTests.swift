import AppIntents
import CoreSpotlight
import SwiftData
import UIKit
import XCTest
@testable import TailTag

final class SearchTests: XCTestCase {
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private var container: ModelContainer!
    private var now: Date { Date(timeIntervalSince1970: 1_800_000_000) }

    override func setUpWithError() throws {
        container = try PersistenceController.open(in: directory, sync: false).container
    }

    override func tearDownWithError() throws {
        container = nil
        try FileManager.default.removeItem(at: directory)
    }

    private func sample(_ registration: String = "G-XWBA", days: Int = 0) -> SpottingEntry {
        SpottingEntry(photos: [], registration: registration, airline: "Emirates", location: "London Heathrow",
                      aircraftType: "Airbus A380-800", notes: "Special livery",
                      timestamp: Calendar.current.date(byAdding: .day, value: days, to: now)!)
    }

    private func save(_ entries: [SpottingEntry]) throws {
        let context = ModelContext(container)
        for entry in entries { SpottingRecord.insert(entry, into: context) }
        try context.save()
    }

    private func image(_ color: UIColor) -> Data {
        UIGraphicsImageRenderer(size: CGSize(width: 32, height: 60)).jpegData(withCompressionQuality: 0.9) { context in
            color.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 32, height: 60))
        }
    }

    func testCombinedAndRelativeSearch() {
        let row = sample(days: -1)
        for text in ["Show my Emirates A380s", "What did I spot at Heathrow yesterday?", "G-XWBA", "gxwba",
                     "special livery", "Emirates at Heathrow", "How many aircraft have I spotted this year?", "A380-800",
                     "Have I spotted G-XWBA before?"] {
            XCTAssertTrue(SpottingSearch(text, now: now).matches(row), text)
        }
        for text in ["Emirates at Gatwick", "Heathrow today", "last year", "Ryanair A380"] {
            XCTAssertFalse(SpottingSearch(text, now: now).matches(row), text)
        }
        XCTAssertFalse(SpottingSearch(registration: "G-XWB").matches(row))
        XCTAssertTrue(SpottingSearch(registration: "g xwba").matches(row))
    }

    func testLocalYearAndDayBoundaries() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        let midnight = try XCTUnwrap(calendar.date(from: DateComponents(year: 2027, month: 1, day: 1)))
        let year = SpottingSearch("this year", now: midnight, calendar: calendar)
        let yesterday = SpottingSearch("yesterday", now: midnight, calendar: calendar)
        var row = sample()
        row.timestamp = midnight.addingTimeInterval(-1)
        XCTAssertFalse(year.matches(row))
        XCTAssertTrue(yesterday.matches(row))
        row.timestamp = midnight
        XCTAssertTrue(year.matches(row))
        XCTAssertFalse(yesterday.matches(row))
    }

    func testStatisticsHistoryLatestAndDeduplication() async throws {
        let first = sample(days: -2)
        let second = sample("GXWBA", days: -1)
        var other = sample("EI-123")
        other.airline = "Ryanair"
        try save([first, second, other, other])
        let reader = SpottingReader(container: container)
        let rows = try await reader.entries(SpottingSearch("this year", now: now))
        let stats = SpottingStatistics(rows)
        XCTAssertEqual(stats.total, 3)
        XCTAssertEqual(stats.aircraft, 2)
        XCTAssertEqual(stats.topAirline, "Emirates")
        XCTAssertEqual(stats.topCount, 2)
        let history = try await reader.entries(SpottingSearch(registration: "G-XWBA"))
        XCTAssertEqual(history.map(\.id), [second.id, first.id])
        let latest = try await reader.entries(SpottingSearch("When did I last see Ryanair?"))
        XCTAssertEqual(latest.first?.timestamp, other.timestamp)
        XCTAssertEqual(try ModelContext(container).fetchCount(FetchDescriptor<SpottingRecord>()), 4)
    }

    func testPhotoAvailabilityNumberingAndBoundedPreviews() async throws {
        let reader = SpottingReader(container: container)
        var rows = (1...6).map { sample("G-TEST\($0)", days: -$0) }
        let blue = image(.blue)
        let red = image(.red)
        for i in rows.indices { rows[i].photos = [blue, red] }
        var corrupt = sample("INVALID")
        corrupt.photos = [Data([0, 1, 2])]
        try save([sample(), corrupt] + rows)
        let results = try await reader.withPhotos(SpottingSearch("Emirates"))
        let snippet = try await reader.withPhotos(SpottingSearch("Emirates"), limit: 5)
        XCTAssertEqual(snippet.count, 5)
        XCTAssertEqual(snippet.map(\.id), Array(results.prefix(5)).map(\.id))
        XCTAssertEqual(results.count, 6)
        XCTAssertEqual(results.filter { !$0.photos.isEmpty }.count, 4)
        let latest = try await reader.withPhotos(SpottingSearch(), limit: 1, original: true)
        XCTAssertEqual(latest.first?.id, rows.first?.id)
        XCTAssertEqual(latest.first?.photo, blue)
        let second = try await reader.withPhotos(SpottingSearch(), id: rows[0].id, index: 1)
        XCTAssertEqual(second.first?.photo, red)
        for index in [-1, 2, 999] {
            let invalid = try await reader.withPhotos(SpottingSearch(), id: rows[0].id, index: index)
            XCTAssertTrue(invalid.isEmpty)
        }
    }

    func testEmptyStartThenRemoteImportEditDeleteAndRebuild() throws {
        let empty = try SpotlightPlan.make(container: container, previous: nil)
        XCTAssertTrue(empty.changed.isEmpty)
        var row = sample()
        row.photos = [image(.blue)]
        try save([row, sample("G-OTHER", days: -1)])
        let imported = try SpotlightPlan.make(container: container, previous: empty.next)
        XCTAssertEqual(imported.changed.count, 2)
        XCTAssertNotNil(imported.next.token)
        let cached = try JSONDecoder().decode(SpotlightCheckpoint.self, from: JSONEncoder().encode(imported.next))
        let idle = try SpotlightPlan.make(container: container, previous: cached)
        XCTAssertTrue(idle.changed.isEmpty)
        let edit = ModelContext(container)
        let record = try XCTUnwrap(edit.find(row.id))
        record.airline = "Ryanair"
        try edit.save()
        let edited = try SpotlightPlan.make(container: container, previous: cached)
        XCTAssertEqual(edited.changed, [row.id])
        let forced = try SpotlightPlan.make(container: container, previous: edited.next, requested: [row.id])
        XCTAssertEqual(forced.changed, [row.id])
        let full = try SpotlightPlan.make(container: container, previous: edited.next, rebuild: true)
        XCTAssertEqual(full.changed.count, 2)
        edit.delete(record)
        try edit.save()
        let deleted = try SpotlightPlan.make(container: container, previous: edited.next)
        XCTAssertEqual(deleted.removed, [row.id])
        XCTAssertFalse(deleted.changed.contains(row.id))
        let stale = try SpotlightPlan.make(container: container, previous: deleted.next, requested: [row.id])
        XCTAssertEqual(stale.removed, [row.id])
    }

    @MainActor
    func testLatePhotoAndSpotlightMetadata() throws {
        let row = sample()
        try save([row, sample("OTHER", days: -2)])
        let before = try SpotlightPlan.make(container: container, previous: nil)
        let context = ModelContext(container)
        let record = try XCTUnwrap(context.find(row.id))
        let photo = PhotoRecord(image(.blue), index: 0, owner: record)
        context.insert(photo)
        try context.save()
        let imported = try SpotlightPlan.make(container: container, previous: before.next)
        XCTAssertEqual(imported.changed, [row.id])
        let page = try SpotlightPlan.page(imported.changed, in: container)
        let entry = try XCTUnwrap(page.rows.first)
        let item = TailTagSpotlightIndexer.item(for: entry)
        XCTAssertEqual(item.uniqueIdentifier, row.id.uuidString)
        XCTAssertEqual(item.expirationDate, Date.distantFuture)
        XCTAssertNotNil(item.attributeSet.thumbnailData)
        XCTAssertNil(item.attributeSet.timestamp)
        XCTAssertEqual(item.attributeSet.contentCreationDate, row.timestamp)
        XCTAssertTrue(item.attributeSet.keywords?.contains("gxwba") == true)
        photo.data = image(.red)
        try context.save()
        let replaced = try SpotlightPlan.make(container: container, previous: imported.next)
        XCTAssertEqual(replaced.changed, [row.id])
        var checkpoint = replaced.next
        checkpoint.previews = page.previews
        checkpoint = try JSONDecoder().decode(SpotlightCheckpoint.self, from: JSONEncoder().encode(checkpoint))
        context.delete(photo)
        try context.save()
        let removed = try SpotlightPlan.make(container: container, previous: checkpoint)
        XCTAssertEqual(removed.changed, [row.id])
    }

    @MainActor
    func testPhotoSearchEntityPreservesShortcutIdentifiers() async throws {
        let query = TailTagSearchEntityQuery()
        let identifiers = ["G-XWBA", "Emirates A380", "Heathrow yesterday"]
        let restored = try await query.entities(for: identifiers)
        XCTAssertEqual(restored.map(\.id), identifiers)
        XCTAssertEqual(restored.map(\.searchText), identifiers)

        let matches = try await query.entities(matching: "  G-XWBA  ")
        XCTAssertEqual(matches.map(\.searchText), ["G-XWBA"])
        XCTAssertEqual(TailTagPhotoSearchIntent(searchText: "Emirates A380").search.id, "Emirates A380")
    }

    @MainActor
    func testForegroundRoutesAndPrefilledForm() async throws {
        let router = TailTagIntentRouter.shared
        let previous = router.request
        defer { router.request = previous }
        let intent = AddTailTagSpottingIntent()
        intent.registration = "G-XWBA"
        intent.location = "Heathrow"
        _ = try await intent.perform()
        guard case let .add(draft) = router.request else { return XCTFail("Expected draft") }
        XCTAssertEqual(draft.registration, "G-XWBA")
        XCTAssertEqual(draft.location, "Heathrow")
        _ = try await TailTagSystemSearchIntent(searchText: "Emirates A380").perform()
        XCTAssertEqual(router.request, .search("Emirates A380"))
        let entry = sample()
        _ = try await OpenTailTagSpottingShortcutIntent(spotting: TailTagSpottingEntity(entry: entry)).perform()
        XCTAssertEqual(router.request, .open(entry.id))
        XCTAssertEqual(try ModelContext(container).fetchCount(FetchDescriptor<SpottingRecord>()), 0)
    }
}
