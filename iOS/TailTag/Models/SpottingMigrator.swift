import CoreData
import Foundation
import SwiftData

// Keep the 4.0 model frozen. Opening an old store with the current models could
// migrate it in place before we have verified the copy, including external photos.
nonisolated enum VersionFour {
    @Model
    nonisolated final class SpottingRecord {
        var id: UUID = UUID()
        var registration: String = ""
        var airline: String = ""
        var location: String = ""
        var aircraftType: String? = nil
        var notes: String? = nil
        var timestamp: Date = Date()
        @Relationship(deleteRule: .cascade) var photoRecords: [PhotoRecord] = []
        init() {}
    }

    @Model
    nonisolated final class PhotoRecord {
        @Attribute(.externalStorage) var data: Data = Data()
        var index: Int = 0
        var spotting: SpottingRecord? = nil
        init() {}
    }
}

nonisolated enum SpottingMigrator {
    static let batchSize = 10
    static func receipt(in directory: URL) -> URL {
        directory.appendingPathComponent("TailTagLibrary.import.json")
    }

    // Each archive has a separate, known row count. The next archive may
    // contain the same UUIDs, so counts describe checks, not new insertions.
    struct Progress: Equatable, Sendable {
        let source: String
        let checked: Int
        let total: Int
    }

    struct Receipt: Codable, Sendable {
        var hasLegacyArchive = false
        var retainedVariants = 0
        var missingLegacyCount = 0
        var incompletePhotos = 0
    }

    // The receipt belongs to this library, independent of the old flags which
    // 4.0 set even on failure. Until it is durable the UI stays read-only.
    static func run(into destination: ModelContainer, directory: URL, defaults: UserDefaults,
                    recover: Bool = false, progress: @escaping @Sendable (Progress) -> Void = { _ in }) throws -> Receipt {
        let marker = receipt(in: directory)
        if !recover, FileManager.default.fileExists(atPath: marker.path) {
            return try JSONDecoder().decode(Receipt.self, from: Data(contentsOf: marker))
        }

        var result = Receipt()
        let writer = try ImportWriter(destination, progress: progress)
        // 4.0 could silently fall back to TailTagLocal despite sync being enabled.
        // Keep both archives and never use a preference or a count as proof of a copy.
        var sourceError: Error?
        let sources = ["TailTagLocal.store", "TailTagSync.store", "default.store"]
        for name in sources {
            let url = directory.appendingPathComponent(name)
            do {
                guard try PersistenceController.storeExists(url) else { continue }
                result.hasLegacyArchive = true
                try importSwiftData(from: url, writer: writer)
            } catch {
                // Salvage independent sources for read-only browsing. Never
                // finalize the import if any file failed to open or save.
                if error is CancellationError { throw error }
                sourceError = sourceError ?? error
            }
        }

        let legacy = directory.appendingPathComponent("SpottingModel.sqlite")
        if try PersistenceController.storeExists(legacy) {
            // Distinguish old completion flags from verified copies without
            // restoring intentional deletions. Only scan UUIDs when already imported.
            let auditOnly = !recover && defaults.bool(forKey: "HasMigratedToSwiftData")
            if auditOnly {
                do {
                    result.missingLegacyCount = try importCoreData(from: legacy, writer: writer, auditOnly: true)
                } catch {
                    // A stale, unreadable archive must not lock a working 4.0 library.
                    guard !writer.seen.isEmpty else { throw error }
                    result.missingLegacyCount = -1
                }
            } else {
                try importCoreData(from: legacy, writer: writer)
            }
            result.hasLegacyArchive = result.hasLegacyArchive || result.missingLegacyCount != 0 || !auditOnly
        }
        if let data = defaults.data(forKey: "SpottingEntries") {
            result.hasLegacyArchive = true
            if recover || !defaults.bool(forKey: "HasMigratedToCoreData") {
                try importDefaults(data, writer: writer)
            }
        }
        if let sourceError { throw sourceError }
        result.retainedVariants = writer.variants
        result.incompletePhotos = writer.incompletePhotos
        try JSONEncoder().encode(result).write(to: marker, options: .atomic)
        return result
    }

    private static func importSwiftData(from url: URL, writer: ImportWriter) throws {
        let schema = Schema([VersionFour.SpottingRecord.self, VersionFour.PhotoRecord.self])
        let config = ModelConfiguration(schema: schema, url: url, allowsSave: false, cloudKitDatabase: .none)
        let source = try ModelContainer(for: schema, configurations: [config])
        let ids = try ModelContext(source).fetchIdentifiers(FetchDescriptor<VersionFour.SpottingRecord>())
        let label = switch url.lastPathComponent {
        case "TailTagLocal.store": "On-device library"
        case "TailTagSync.store": "iCloud library"
        default: "Previous library"
        }
        try writer.batches(ids, source: label) { page in
            let context = ModelContext(source)
            return try page.map { id in
                guard let row = context.model(for: id) as? VersionFour.SpottingRecord else {
                    throw LibraryError.unreadableRecord
                }
                let photos = row.photoRecords.sorted { $0.index < $1.index }.map(\.data)
                // Older builds could save zero-byte placeholders for pending photos.
                if photos.contains(where: \.isEmpty) { writer.incompletePhotos += 1 }
                return SpottingEntry(id: row.id, photos: photos, registration: row.registration,
                                     airline: row.airline, location: row.location, aircraftType: row.aircraftType,
                                     notes: row.notes, timestamp: row.timestamp)
            }
        }
    }

    @discardableResult
    private static func importCoreData(from url: URL, writer: ImportWriter, auditOnly: Bool = false) throws -> Int {
        guard let modelURL = Bundle.main.url(forResource: "SpottingModel", withExtension: "momd"),
              let model = NSManagedObjectModel(contentsOf: modelURL) else { throw LibraryError.unreadableRecord }
        let options = [NSReadOnlyPersistentStoreOption: true, NSMigratePersistentStoresAutomaticallyOption: false]
        let metadata = try NSPersistentStoreCoordinator.metadataForPersistentStore(
            ofType: NSSQLiteStoreType, at: url, options: options
        )
        if !model.isConfiguration(withName: nil, compatibleWithStoreMetadata: metadata) {
            // Version 2 required "photo" and predates the transformable "photos" array.
            // Reconstruct its model in memory and require an exact metadata match.
            guard let entity = model.entitiesByName["SpottingEntryEntity"] else { throw LibraryError.unreadableRecord }
            entity.properties = entity.properties.filter { $0.name != "photos" }
            entity.attributesByName["photo"]?.isOptional = false
            guard model.isConfiguration(withName: nil, compatibleWithStoreMetadata: metadata) else {
                throw LibraryError.unreadableRecord
            }
        }
        let coordinator = NSPersistentStoreCoordinator(managedObjectModel: model)
        try coordinator.addPersistentStore(ofType: NSSQLiteStoreType, configurationName: nil, at: url, options: options)
        let context = NSManagedObjectContext(concurrencyType: .privateQueueConcurrencyType)
        context.persistentStoreCoordinator = coordinator
        if auditOnly {
            let ids = try context.performAndWait {
                let request = NSFetchRequest<NSDictionary>(entityName: "SpottingEntryEntity")
                request.resultType = .dictionaryResultType
                request.propertiesToFetch = ["id"]
                return try context.fetch(request).compactMap { $0["id"] as? UUID }
            }
            return Set(ids).subtracting(writer.seen).count
        }
        // Sorting the transformable photo column's rows caused GB-sized SQLite
        // spills in 4.0. Fetch only IDs, then fault in a bounded set with no sort.
        let ids = try context.performAndWait {
            let request = NSFetchRequest<NSManagedObjectID>(entityName: "SpottingEntryEntity")
            request.resultType = .managedObjectIDResultType
            return try context.fetch(request)
        }
        try writer.batches(ids, source: "Earlier logbook") { page in
            try context.performAndWait {
                defer { context.reset() }
                return try page.map { id in
                    let object = try context.existingObject(with: id)
                    guard let uuid = object.value(forKey: "id") as? UUID,
                          let registration = object.value(forKey: "registration") as? String,
                          let airline = object.value(forKey: "airline") as? String,
                          let location = object.value(forKey: "location") as? String,
                          let date = object.value(forKey: "timestamp") as? Date else {
                        throw LibraryError.unreadableRecord
                    }
                    let raw = object.entity.attributesByName["photos"] == nil ? nil : object.value(forKey: "photos")
                    guard raw == nil || raw is [Data] else { throw LibraryError.unreadableRecord }
                    var photos = (raw as? [Data] ?? []).filter { !$0.isEmpty }
                    if photos.isEmpty, let first = object.value(forKey: "photo") as? Data { photos = [first] }
                    return SpottingEntry(id: uuid, photos: photos, registration: registration, airline: airline,
                                         location: location, aircraftType: object.value(forKey: "aircraftType") as? String,
                                         notes: object.value(forKey: "notes") as? String, timestamp: date)
                }
            }
        }
        return 0
    }

    private static func importDefaults(_ data: Data, writer: ImportWriter) throws {
        // The earliest builds encoded one "photo" rather than an array.
        guard let rows = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            throw LibraryError.unreadableRecord
        }
        try writer.batches(rows, source: "Original logbook") { page in
            try page.map { row in
                var row = row
                if row["photos"] == nil, let photo = row["photo"] { row["photos"] = [photo] }
                return try JSONDecoder().decode(SpottingEntry.self, from: JSONSerialization.data(withJSONObject: row))
            }
        }
    }

    private final class ImportWriter {
        let container: ModelContainer
        let progress: @Sendable (Progress) -> Void
        var seen: Set<UUID>
        var variants = 0
        var incompletePhotos = 0

        init(_ container: ModelContainer, progress: @escaping @Sendable (Progress) -> Void) throws {
            self.container = container
            self.progress = progress
            seen = Set(try ModelContext(container).fetch(FetchDescriptor<SpottingRecord>()).map(\.id))
        }

        func batches<T>(_ items: [T], source: String, read: (ArraySlice<T>) throws -> [SpottingEntry]) throws {
            guard !items.isEmpty else { return }
            progress(Progress(source: source, checked: 0, total: items.count))
            for start in stride(from: 0, to: items.count, by: batchSize) {
                try Task.checkCancellation()
                try autoreleasepool {
                    let entries = try read(items[start..<min(start + batchSize, items.count)])
                    let context = ModelContext(container)
                    context.autosaveEnabled = false
                    var inserted = [SpottingEntry]()
                    for entry in entries {
                        if let pending = inserted.first(where: { $0.id == entry.id }) {
                            if pending != entry { variants += 1 }
                            continue
                        }
                        if seen.contains(entry.id) {
                            // Never replace newer data, including photos edited on a second device.
                            if try context.find(entry.id)?.fullEntry != entry { variants += 1 }
                            continue
                        }
                        SpottingRecord.insert(entry, into: context)
                        inserted.append(entry)
                    }
                    if context.hasChanges { try context.save() }
                    // Read through a new context so the check includes external photo storage.
                    let check = ModelContext(container)
                    for entry in inserted {
                        guard try check.find(entry.id)?.fullEntry == entry else { throw LibraryError.unreadableRecord }
                        seen.insert(entry.id)
                    }
                    progress(Progress(source: source, checked: start + entries.count, total: items.count))
                }
            }
        }
    }
}

nonisolated extension ModelContext {
    func find(_ id: UUID) throws -> SpottingRecord? {
        var request = FetchDescriptor<SpottingRecord>(predicate: #Predicate { $0.id == id })
        request.fetchLimit = 2
        let matches = try fetch(request)
        guard matches.count < 2 else { throw LibraryError.duplicate }
        return matches.first
    }
}
