import Combine
import CoreData
import Foundation
import ImageIO
import SwiftData
import SwiftUI

struct SyncActivity {
    var lastImport: Date?
    var lastExport: Date?
    // CloudKit can have several imports or exports in flight at once.
    private var running: [UUID: NSPersistentCloudKitContainer.EventType] = [:]
    var busy: Set<NSPersistentCloudKitContainer.EventType> { Set(running.values) }
    private(set) var errors = [NSPersistentCloudKitContainer.EventType: String]()

    mutating func update(_ type: NSPersistentCloudKitContainer.EventType, id: UUID, end: Date?,
                         succeeded: Bool, error: String?) {
        guard let end else { running[id] = type; return }
        running[id] = nil
        guard succeeded else {
            errors[type] = error ?? "iCloud could not finish syncing."
            return
        }
        errors[type] = nil
        if type == .import { lastImport = end }
        if type == .export { lastExport = end }
    }
}

@MainActor
final class SpottingStore: ObservableObject {
    @Published private(set) var entries: [SpottingEntry] = []
    @Published private(set) var library: Library?
    @Published private(set) var ready = false
    @Published private(set) var migrationProgress: SpottingMigrator.Progress?
    @Published private(set) var startupError: String?
    @Published private(set) var sync = SyncActivity()
    @Published private(set) var revision = 0
    @Published private(set) var canRecover = false
    @Published private(set) var recovering = false
    @Published var message: String?

    private var starting = false
    private var loadTask: Task<Void, Never>?
    private var needsReload = false
    private var observers: [NSObjectProtocol] = []

    init() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: .NSPersistentStoreRemoteChange, object: nil, queue: nil) { [weak self] _ in
            Task { @MainActor in self?.loadEntries() }
        })
        observers.append(center.addObserver(forName: NSPersistentCloudKitContainer.eventChangedNotification,
                                            object: nil, queue: nil) { [weak self] notification in
            guard let event = notification.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
                    as? NSPersistentCloudKitContainer.Event else { return }
            Task { @MainActor in
                self?.sync.update(event.type, id: event.identifier, end: event.endDate, succeeded: event.succeeded,
                                  error: event.error?.localizedDescription)
                if event.type == .import && event.succeeded { self?.loadEntries() }
            }
        })
    }

    deinit {
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
    }

    func start() async {
        guard !starting, !ready else { return }
        starting = true
        defer { starting = false }
        startupError = nil
        do {
            let opened = try await LibrarySession.library()
            library = opened
            let report = try await migrate(opened, recover: false)
            canRecover = report.hasLegacyArchive
            entries = try await Self.summaries(opened.container)
            var notices: [String] = []
            if opened.fallbackReason != nil {
                notices.append("iCloud didn’t start. Your library is available on this device. Check Settings for details.")
            }
            if !UserDefaults.standard.bool(forKey: "ExplainedLibraryUpgrade") {
                if report.missingLegacyCount > 0 {
                    notices.append("An earlier library contains \(report.missingLegacyCount) spottings missing from this one. These may include deletions. Choose Recover Missing Spottings in Settings to restore them.")
                } else if report.missingLegacyCount < 0 {
                    notices.append("TailTag couldn’t check an older archive. You can retry recovery in Settings.")
                }
                if report.retainedVariants > 0 {
                    notices.append("Some older spottings differed from saved copies. TailTag kept the current entries and preserved the older library on this device.")
                }
                if report.incompletePhotos > 0 {
                    notices.append("Some photo files were empty in the earlier library. TailTag preserved the spottings and all available photos.")
                }
                UserDefaults.standard.set(true, forKey: "ExplainedLibraryUpgrade")
            }
            if !notices.isEmpty { message = notices.joined(separator: "\n\n") }
            ready = true
            if needsReload { loadEntries() }
        } catch {
            if let library, let available = try? await Self.summaries(library.container) {
                entries = available
            }
            startupError = error.localizedDescription
        }
    }

    private func migrate(_ library: Library, recover: Bool) async throws -> SpottingMigrator.Receipt {
        let updates = AsyncStream<SpottingMigrator.Progress>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let worker = Task.detached(priority: .userInitiated) {
            defer { updates.continuation.finish() }
            return try SpottingMigrator.run(into: library.container, directory: PersistenceController.directory,
                                            defaults: .standard, recover: recover) { progress in
                updates.continuation.yield(progress)
            }
        }
        defer { migrationProgress = nil }
        for await progress in updates.stream { migrationProgress = progress }
        return try await worker.value
    }

    func recoverMissing() async {
        guard let library, !recovering else { return }
        recovering = true
        do {
            let report = try await migrate(library, recover: true)
            recovering = false
            loadEntries()
            message = "Recovery finished. Existing entries were kept. \(report.retainedVariants) older versions differed and remain in the original library."
        } catch {
            recovering = false
            loadEntries()
            message = "Recovery could not finish. \(error.localizedDescription)"
        }
    }

    private static func summaries(_ container: ModelContainer) async throws -> [SpottingEntry] {
        try await SpottingReader(container: container).entries()
    }

    func loadEntries() {
        needsReload = true
        guard ready, let library, loadTask == nil else { return }
        loadTask = Task {
            defer { loadTask = nil }
            while needsReload {
                needsReload = false
                do {
                    let snapshot = try await Self.summaries(library.container)
                    if !needsReload {
                        entries = snapshot
                        revision += 1
                        TailTagSpotlightIndexer.shared.refresh(library.container)
                    }
                } catch {
                    message = "Couldn’t refresh the library. \(error.localizedDescription)"
                }
            }
        }
    }

    func detail(for id: UUID) async throws -> SpottingEntry {
        guard let library else { throw LibraryError.unavailable }
        return try await Task.detached {
            let context = ModelContext(library.container)
            guard let row = try SpottingReader.records(context, ids: [id], limit: 1).first else { throw LibraryError.missingRecord }
            return row.fullEntry
        }.value
    }

    func preview(for id: UUID) async -> (UIImage?, Int) {
        guard let library else { return (nil, 0) }
        return await Task.detached {
            let context = ModelContext(library.container)
            guard let row = try? SpottingReader.records(context, ids: [id], limit: 1).first else { return (nil, 0) }
            let photos = row.attachments
            let data = photos.first(where: { !$0.data.isEmpty })?.data
            return (data.flatMap { Self.thumbnail($0, pixels: 850) }, photos.count)
        }.value
    }

    nonisolated static func thumbnail(_ data: Data, pixels: Int) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: pixels
              ] as CFDictionary) else { return nil }
        return UIImage(cgImage: image)
    }

    // Only newly selected photos pass through this compressor, once.
    static func compressImageData(_ data: Data) -> Data {
        guard data.count > 800 * 1024, let image = thumbnail(data, pixels: 2560) else { return data }
        for quality in [0.85, 0.7, 0.5, 0.35] {
            if let bytes = image.jpegData(compressionQuality: quality), !bytes.isEmpty,
               bytes.count <= 800 * 1024 || (quality == 0.35 && bytes.count < data.count) {
                return bytes
            }
        }
        return data
    }

    // Use a short-lived context per edit. Discarding a failed context also
    // avoids rolling back unresolved external blobs into the main context.
    private func write(_ change: (ModelContext) throws -> Void) throws {
        guard ready, let library, !recovering else { throw LibraryError.unavailable }
        let context = ModelContext(library.container)
        context.autosaveEnabled = false
        try change(context)
        try context.save()
        loadEntries()
    }

    func addEntry(_ entry: SpottingEntry) throws {
        try write { context in
            guard try context.find(entry.id) == nil else { throw LibraryError.duplicate }
            SpottingRecord.insert(entry, into: context)
        }
    }

    func deleteSpotting(_ entry: SpottingEntry) throws {
        try write { context in
            guard let record = try context.find(entry.id) else { throw LibraryError.missingRecord }
            context.delete(record)
        }
    }

    func updateSpotting(_ edited: SpottingEntry, original: SpottingEntry) throws {
        try write { context in
            try Self.edit(edited, original: original, in: context)
        }
    }

    static func edit(_ edited: SpottingEntry, original: SpottingEntry, in context: ModelContext) throws {
        guard let row = try context.find(original.id) else { throw LibraryError.missingRecord }
        var baseline = original
        baseline.photos = []
        guard row.summary == baseline, edited.id == original.id else { throw LibraryError.changed }

        if edited.photos != original.photos {
            var remaining = row.attachments
            guard !remaining.contains(where: { $0.data.isEmpty }),
                  remaining.map(\.data) == original.photos else { throw LibraryError.changed }
            for (index, bytes) in edited.photos.enumerated() where !bytes.isEmpty {
                if let existing = remaining.firstIndex(where: { $0.data == bytes }) {
                    remaining.remove(at: existing).index = index
                } else {
                    context.insert(PhotoRecord(bytes, index: index, owner: row))
                }
            }
            for removed in remaining { context.delete(removed) }
        }
        row.applyMetadata(edited)
    }

    func clearAllEntries() throws {
        try write { context in
            try context.delete(model: SpottingRecord.self)
        }
    }

    // MARK: - Filtering / Sorting

    func filteredEntries(searchText: String) -> [SpottingEntry] {
        guard !searchText.isEmpty else { return entries }
        let query = SpottingSearch(searchText)
        return entries.filter(query.matches)
    }

    var mostRecentEntries: [SpottingEntry] {
        entries.sorted { $0.timestamp > $1.timestamp }
    }

    func sortedEntries(by sortOption: SortOption) -> [SpottingEntry] {
        sortEntries(entries, by: sortOption)
    }

    func filteredAndSortedEntries(searchText: String, sortOption: SortOption) -> [SpottingEntry] {
        sortEntries(filteredEntries(searchText: searchText), by: sortOption)
    }

    private func sortEntries(_ entries: [SpottingEntry], by sortOption: SortOption) -> [SpottingEntry] {
        switch sortOption {
        case .dateNewest:
            return entries.sorted { $0.timestamp > $1.timestamp }
        case .dateOldest:
            return entries.sorted { $0.timestamp < $1.timestamp }
        case .aircraftTypeAZ:
            return entries.sorted {
                ($0.aircraftType?.lowercased() ?? "") < ($1.aircraftType?.lowercased() ?? "")
            }
        case .aircraftTypeZA:
            return entries.sorted {
                ($0.aircraftType?.lowercased() ?? "") > ($1.aircraftType?.lowercased() ?? "")
            }
        case .airlineAZ:
            return entries.sorted { $0.airline.lowercased() < $1.airline.lowercased() }
        case .airlineZA:
            return entries.sorted { $0.airline.lowercased() > $1.airline.lowercased() }
        case .registrationAZ:
            return entries.sorted { $0.registration.lowercased() < $1.registration.lowercased() }
        case .registrationZA:
            return entries.sorted { $0.registration.lowercased() > $1.registration.lowercased() }
        }
    }
}
