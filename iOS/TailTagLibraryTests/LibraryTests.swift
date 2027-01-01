import CoreData
import SwiftData
import XCTest
@testable import TailTag

final class LibraryTests: XCTestCase {
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private let defaults = UserDefaults(suiteName: UUID().uuidString)!

    override func setUpWithError() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
    }

    private func open(_ sync: Bool = false) throws -> Library {
        try PersistenceController.open(in: directory, sync: sync)
    }

    private func sample() -> SpottingEntry {
        SpottingEntry(photos: [Data([1, 2]), Data(repeating: 3, count: 640_000)], registration: "TEST",
                      airline: "Air", location: "LHR", timestamp: Date(timeIntervalSince1970: 1_600_000_000))
    }

    private func seedV4(_ name: String, _ entry: SpottingEntry) throws {
        let schema = Schema([VersionFour.SpottingRecord.self, VersionFour.PhotoRecord.self])
        let config = ModelConfiguration(schema: schema, url: directory.appendingPathComponent(name), cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = ModelContext(container)
        let row = VersionFour.SpottingRecord()
        row.id = entry.id
        row.timestamp = entry.timestamp
        row.registration = entry.registration
        row.airline = entry.airline
        row.location = entry.location
        context.insert(row)
        for index in entry.photos.indices.reversed() {
            let photo = VersionFour.PhotoRecord()
            photo.data = entry.photos[index]
            photo.index = index
            row.photoRecords.append(photo)
            context.insert(photo)
        }
        try context.save()
    }

    func testMergesEveryStoreRegardlessOfOldFlagAndDoesNotResurrectDeletes() throws {
        let entries = [sample(), sample(), sample()]
        for (name, entry) in zip(["TailTagLocal.store", "TailTagSync.store", "default.store"], entries) {
            try seedV4(name, entry)
        }
        defaults.set(true, forKey: "HasMigratedToCloudKitStore")
        let library = try open().container
        let extra = sample()
        let context = ModelContext(library)
        SpottingRecord.insert(extra, into: context)
        try context.save()
        _ = try SpottingMigrator.run(into: library, directory: directory, defaults: defaults)
        for entry in entries + [extra] {
            let copy = try XCTUnwrap(context.find(entry.id))
            XCTAssertEqual(copy.fullEntry, entry)
        }
        context.delete(try XCTUnwrap(context.find(entries[0].id)))
        try context.save()
        _ = try SpottingMigrator.run(into: library, directory: directory, defaults: defaults)
        XCTAssertEqual(try ModelContext(library).fetchCount(FetchDescriptor<SpottingRecord>()), 3)
        XCTAssertNil(try ModelContext(library).find(entries[0].id))
    }
}

extension LibraryTests {
    private func seedLegacy(_ entries: [SpottingEntry]) throws {
        let storeURL = directory.appendingPathComponent("SpottingModel.sqlite")
        let container = NSPersistentContainer(name: "SpottingModel")
        container.persistentStoreDescriptions = [NSPersistentStoreDescription(url: storeURL)]
        var problem: Error?
        container.loadPersistentStores { _, error in problem = error }
        if let problem { throw problem }
        let context = container.newBackgroundContext()
        try context.performAndWait {
            for (index, entry) in entries.enumerated() {
                let row = NSEntityDescription.insertNewObject(forEntityName: "SpottingEntryEntity", into: context)
                row.setValue(entry.id, forKey: "id")
                row.setValue(entry.registration, forKey: "registration")
                row.setValue(entry.airline, forKey: "airline")
                row.setValue(entry.location, forKey: "location")
                row.setValue(entry.timestamp, forKey: "timestamp")
                row.setValue(entry.photos.first, forKey: "photo")
                if entry.photos.count > 1 { row.setValue(entry.photos as NSArray, forKey: "photos") }
                if index % 10 == 9 { try context.save(); context.reset() }
            }
            try context.save()
        }
    }

    func testLegacyPhotoOrderAndRetryAfterFirstBatch() throws {
        var entries = (0..<37).map { _ in sample() }
        entries[0].photos = [Data([42])]
        try seedLegacy(entries)
        let library = try open().container
        let partial = ModelContext(library)
        var edited = entries[0]
        edited.notes = "Newer edit"
        SpottingRecord.insert(edited, into: partial)
        try partial.save()
        let result = try SpottingMigrator.run(into: library, directory: directory, defaults: defaults)
        XCTAssertEqual(result.retainedVariants, 1)
        let check = ModelContext(library)
        XCTAssertEqual(try check.fetchCount(FetchDescriptor<SpottingRecord>()), entries.count)
        XCTAssertEqual(try check.find(edited.id)?.fullEntry, edited)
        for entry in entries.dropFirst() { XCTAssertEqual(try check.find(entry.id)?.fullEntry, entry) }
    }

    func testRecoveryOfIncorrectLegacyCompletionFlagIsExplicit() throws {
        var older = sample()
        older.photos = [Data([88])]
        try seedLegacy([older])
        defaults.set(true, forKey: "HasMigratedToSwiftData")
        let library = try open().container
        let result = try SpottingMigrator.run(into: library, directory: directory, defaults: defaults)
        XCTAssertTrue(result.hasLegacyArchive)
        XCTAssertEqual(result.missingLegacyCount, 1)
        XCTAssertNil(try ModelContext(library).find(older.id))
        _ = try SpottingMigrator.run(into: library, directory: directory, defaults: defaults, recover: true)
        XCTAssertEqual(try ModelContext(library).find(older.id)?.fullEntry, older)
    }

    func testMissingMainFileAndFailedImportCanBeRetried() throws {
        let orphan = directory.appendingPathComponent("SpottingModel.sqlite-wal")
        try Data([1,2,3]).write(to: orphan)
        let library = try open().container
        let entry = sample()
        try seedV4("TailTagLocal.store", entry)
        XCTAssertThrowsError(try SpottingMigrator.run(into: library, directory: directory, defaults: defaults))
        XCTAssertFalse(FileManager.default.fileExists(atPath: SpottingMigrator.receipt(in: directory).path))
        XCTAssertEqual(try Data(contentsOf: orphan), Data([1,2,3]))
        try FileManager.default.removeItem(at: orphan)
        _ = try SpottingMigrator.run(into: library, directory: directory, defaults: defaults)
        XCTAssertEqual(try ModelContext(library).find(entry.id)?.fullEntry, entry)
        XCTAssertEqual(try ModelContext(library).fetchCount(FetchDescriptor<SpottingRecord>()), 1)
    }

    @MainActor
    func testNotesEditPreservesPendingAndDownloadedPhotos() throws {
        let library = try open().container
        let entry = sample()
        let context = ModelContext(library)
        SpottingRecord.insert(entry, into: context)
        let row = try XCTUnwrap(context.find(entry.id))
        context.insert(PhotoRecord(Data(), index: 2, owner: row))
        try context.save()
        let before = row.attachments.map(\.persistentModelID)
        var edited = entry
        edited.notes = "Plane"
        try SpottingStore.edit(edited, original: entry, in: context)
        try context.save()
        let check = ModelContext(library)
        let copy = try XCTUnwrap(check.find(entry.id))
        XCTAssertEqual(copy.attachments.map(\.persistentModelID), before)
        XCTAssertEqual(copy.fullEntry, edited)
        XCTAssertTrue(copy.summary.photos.isEmpty)
        var removal = edited
        removal.photos.removeFirst()
        XCTAssertThrowsError(try SpottingStore.edit(removal, original: edited, in: check))
        XCTAssertFalse(check.hasChanges)
    }

    @MainActor
    func testFailedSyncDoesNotReportSuccess() {
        var sync = SyncActivity()
        let time = Date()
        sync.update(.import, id: UUID(), end: time, succeeded: false, error: "No network")
        sync.update(.export, id: UUID(), end: time, succeeded: true, error: nil)
        XCTAssertEqual(sync.errors[.import], "No network")
        XCTAssertNil(sync.lastImport)
        XCTAssertEqual(sync.lastExport, time)
        sync.update(.import, id: UUID(), end: time, succeeded: true, error: nil)
        XCTAssertTrue(sync.errors.isEmpty)
        XCTAssertEqual(sync.lastImport, time)
    }

    #if targetEnvironment(simulator)
    func testCloudModelOpensSameFileAcrossToggles() throws {
        // This tests local CloudKit schema validation only. Do not upload
        // fixture data to any signed-in account.
        let localURL = try autoreleasepool { try open().container.configurations.first?.url }
        try autoreleasepool {
            let cloud = try open(true)
            XCTAssertTrue(cloud.usesCloud, cloud.fallbackReason ?? "")
            XCTAssertEqual(cloud.container.configurations.first?.url, localURL)
        }
        XCTAssertEqual(try open().container.configurations.first?.url, localURL)
    }
    #endif
}

extension LibraryTests {
    func testSinglePhotoUserDefaultsUpgradeKeepsSource() throws {
        let entry = sample()
        let values: [[String: Any]] = [[
            "id": entry.id.uuidString, "registration": entry.registration, "airline": entry.airline,
            "location": entry.location, "photo": entry.photos[0].base64EncodedString(),
            "timestamp": entry.timestamp.timeIntervalSinceReferenceDate
        ]]
        let data = try JSONSerialization.data(withJSONObject: values)
        defaults.set(data, forKey: "SpottingEntries")
        let library = try open().container
        _ = try SpottingMigrator.run(into: library, directory: directory, defaults: defaults)
        XCTAssertEqual(try ModelContext(library).find(entry.id)?.fullEntry.photos, [entry.photos[0]])
        XCTAssertEqual(defaults.data(forKey: "SpottingEntries"), data)
    }

    func testCorruptFileIsNotReplacedWithAnEmptyLibrary() throws {
        let url = directory.appendingPathComponent("TailTagLibrary.store")
        let original = Data("Unreadable SQLite file".utf8)
        try original.write(to: url)
        XCTAssertThrowsError(try open())
        XCTAssertEqual(try Data(contentsOf: url), original)
    }

    func testMissingVerifiedLibraryNeverOpensAsEmpty() throws {
        try Data("{}".utf8).write(to: SpottingMigrator.receipt(in: directory))
        XCTAssertThrowsError(try open())
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.appendingPathComponent("TailTagLibrary.store").path))
    }

    @MainActor
    func testStaleEditsAreRejectedAndPhotoEditsKeepOriginalBytes() throws {
        let container = try open().container
        let context = ModelContext(container)
        let entry = sample()
        SpottingRecord.insert(entry, into: context)
        try context.save()
        let photoID = try XCTUnwrap(context.find(entry.id)?.attachments.last?.persistentModelID)
        var edited = entry
        edited.photos = [entry.photos[1], Data([99])]
        edited.notes = "Saved"
        try SpottingStore.edit(edited, original: entry, in: context)
        try context.save()
        let check = ModelContext(container)
        let row = try XCTUnwrap(check.find(entry.id))
        XCTAssertEqual(row.fullEntry, edited)
        XCTAssertEqual(row.attachments.first?.persistentModelID, photoID)
        XCTAssertThrowsError(try SpottingStore.edit(entry, original: entry, in: check))
        XCTAssertEqual(row.fullEntry, edited)
    }
}

extension LibraryTests {
    func testUpgradeFromOriginalSinglePhotoModel() throws {
        let bundle = Bundle(for: LibraryTests.self)
        let modelURL = try XCTUnwrap(bundle.url(forResource: "SinglePhoto", withExtension: "mom"))
        let source = try XCTUnwrap(NSManagedObjectModel(contentsOf: modelURL))
        let coordinator = NSPersistentStoreCoordinator(managedObjectModel: source)
        let url = directory.appendingPathComponent("SpottingModel.sqlite")
        let store = try coordinator.addPersistentStore(ofType: NSSQLiteStoreType, configurationName: nil, at: url)
        let context = NSManagedObjectContext(concurrencyType: .privateQueueConcurrencyType)
        context.persistentStoreCoordinator = coordinator
        var entry = sample()
        entry.photos.removeFirst()
        try context.performAndWait {
            let row = NSEntityDescription.insertNewObject(forEntityName: "SpottingEntryEntity", into: context)
            row.setValue(entry.id, forKey: "id")
            row.setValue(entry.registration, forKey: "registration")
            row.setValue(entry.airline, forKey: "airline")
            row.setValue(entry.location, forKey: "location")
            row.setValue(entry.timestamp, forKey: "timestamp")
            row.setValue(entry.photo, forKey: "photo")
            try context.save()
        }
        try coordinator.remove(store)
        let destination = try open().container
        _ = try SpottingMigrator.run(into: destination, directory: directory, defaults: defaults)
        XCTAssertEqual(try ModelContext(destination).find(entry.id)?.fullEntry, entry)
        let metadata = try NSPersistentStoreCoordinator.metadataForPersistentStore(ofType: NSSQLiteStoreType, at: url)
        XCTAssertTrue(source.isConfiguration(withName: nil, compatibleWithStoreMetadata: metadata))
    }
}

extension LibraryTests {
    func testBrokenSourceDoesNotPreventAccessToOtherStores() throws {
        try Data([1,2,3]).write(to: directory.appendingPathComponent("TailTagLocal.store-wal"))
        let intact = sample()
        try seedV4("TailTagSync.store", intact)
        let container = try open().container
        XCTAssertThrowsError(try SpottingMigrator.run(into: container, directory: directory, defaults: defaults))
        XCTAssertEqual(try ModelContext(container).find(intact.id)?.fullEntry, intact)
        XCTAssertFalse(FileManager.default.fileExists(atPath: SpottingMigrator.receipt(in: directory).path))
    }

    func testAnEmptyOldPhotoDoesNotHideOtherAttachmentsOrBlockLaunch() throws {
        var entry = sample()
        entry.photos.insert(Data(), at: 1)
        try seedV4("TailTagLocal.store", entry)
        let container = try open().container
        let report = try SpottingMigrator.run(into: container, directory: directory, defaults: defaults)
        XCTAssertEqual(report.incompletePhotos, 1)
        XCTAssertEqual(try ModelContext(container).find(entry.id)?.fullEntry.photos, entry.photos.filter { !$0.isEmpty })
    }
}

extension LibraryTests {
    @MainActor
    func testOnboardingStoresOptInBeforeNextLibraryOpen() {
        let settings = AppSettings(defaults: defaults)
        XCTAssertFalse(settings.iCloudSyncEnabled)
        XCTAssertFalse(settings.hasCompletedOnboarding)
        settings.finishOnboarding(sync: true)
        let reopened = AppSettings(defaults: defaults)
        XCTAssertTrue(reopened.iCloudSyncEnabled)
        XCTAssertTrue(reopened.hasCompletedOnboarding)
        reopened.finishOnboarding(sync: false)
        XCTAssertFalse(defaults.bool(forKey: PersistenceController.iCloudSyncKey))
    }

    @MainActor
    func testActivityTracksOverlappingSyncAndRecovery() {
        var sync = SyncActivity()
        func activity() -> LibraryActivity? {
            .current(progress: nil, recovering: false, usesCloud: true, sync: sync)
        }
        XCTAssertNil(activity())
        let first = UUID(), second = UUID(), upload = UUID()
        sync.update(.import, id: first, end: nil, succeeded: false, error: nil)
        sync.update(.import, id: second, end: nil, succeeded: false, error: nil)
        sync.update(.import, id: first, end: Date(), succeeded: true, error: nil)
        XCTAssertEqual(activity(), .downloading)
        sync.update(.export, id: upload, end: nil, succeeded: false, error: nil)
        XCTAssertEqual(activity(), .syncing)
        let progress = SpottingMigrator.Progress(source: "Earlier logbook", checked: 10, total: 12)
        XCTAssertEqual(LibraryActivity.migrating(progress).title, "Migrating spottings")
        XCTAssertEqual(LibraryActivity.recovering(progress).title, "Migrating spottings")
        XCTAssertEqual(LibraryActivity.current(progress: progress, recovering: false, usesCloud: true, sync: sync),
                       .migrating(progress))
        XCTAssertEqual(LibraryActivity.current(progress: progress, recovering: true, usesCloud: true, sync: sync),
                       .recovering(progress))
        sync.update(.import, id: second, end: Date(), succeeded: true, error: nil)
        XCTAssertEqual(activity(), .uploading)
        sync.update(.export, id: upload, end: Date(), succeeded: false, error: "Offline")
        XCTAssertEqual(activity(), .syncProblem)
        XCTAssertNil(LibraryActivity.current(progress: nil, recovering: false, usesCloud: false, sync: sync))
        sync.update(.export, id: UUID(), end: Date(), succeeded: true, error: nil)
        XCTAssertNil(activity())
    }

    func testMigrationProgressCountsVerifiedBatches() throws {
        let count = SpottingMigrator.batchSize + 1
        try seedLegacy((0..<count).map { _ in sample() })
        let container = try open().container
        let progress = XCTestExpectation(description: "Initial count and both completed batches")
        progress.expectedFulfillmentCount = 3
        _ = try SpottingMigrator.run(into: container, directory: directory, defaults: defaults) { update in
            XCTAssertEqual(update.total, count)
            XCTAssertEqual(update.checked, try? ModelContext(container).fetchCount(FetchDescriptor<SpottingRecord>()))
            progress.fulfill()
        }
        wait(for: [progress], timeout: 1)
    }
}
