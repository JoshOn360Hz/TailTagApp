import AppIntents
import CoreSpotlight
import SwiftData
import UIKit

/// The cache contains no notes or image data. Losing it costs a Spotlight
/// rebuild. It is entirely independent of the library and migration receipt.
nonisolated struct SpotlightCheckpoint: Codable, Sendable {
    var token: DefaultHistoryToken?
    var ids: Set<UUID>
    // Only the attachment that supplied each thumbnail matters on deletion.
    var previews: [UUID: PersistentIdentifier] = [:]
}

nonisolated struct SpotlightPlan: Sendable {
    let next: SpotlightCheckpoint
    let changed: [UUID]
    let removed: Set<UUID>

    static func make(container: ModelContainer, previous: SpotlightCheckpoint?,
                     requested: Set<UUID> = [], rebuild: Bool = false) throws -> Self {
        let context = ModelContext(container)
        // Read the token before the snapshot. A concurrent save will be seen
        // again on the next refresh, even if it also appears in this snapshot.
        var descriptor = HistoryDescriptor<DefaultHistoryTransaction>()
        var all = rebuild || previous?.token == nil
        var expired = false
        if let token = previous?.token {
            descriptor.predicate = #Predicate { $0.token > token }
        }
        if #available(iOS 26.0, *), previous?.token == nil {
            descriptor.sortBy = [SortDescriptor(\.transactionIdentifier, order: .reverse)]
            descriptor.fetchLimit = 1
        }
        let history: [DefaultHistoryTransaction]
        do {
            history = try context.fetchHistory(descriptor)
        } catch {
            // The store can prune old history or replace its tokens.
            all = true
            expired = true
            history = (try? context.fetchHistory(HistoryDescriptor<DefaultHistoryTransaction>())) ?? []
        }
        let token = history.last?.token ?? (expired ? nil : previous?.token)
        let touched = all ? [] : Set(history.flatMap { $0.changes.map(\.changedPersistentIdentifier) })
        var photoOwners = Set<UUID>()
        if let previous, !touched.isEmpty {
            for (owner, source) in previous.previews where touched.contains(source) {
                photoOwners.insert(owner)
            }
        }
        // An attachment can be inserted, changed and deleted between launches.
        // Fetch only live objects. Accessing a fault for a deleted photo can crash.
        let photos = Array(touched.filter { $0.entityName == "PhotoRecord" })
        for start in stride(from: 0, to: photos.count, by: 32) {
            let keys = Array(photos[start..<min(start + 32, photos.count)])
            let request = FetchDescriptor<PhotoRecord>(predicate: #Predicate { keys.contains($0.persistentModelID) })
            let batch = try context.fetch(request)
            photoOwners.formUnion(batch.compactMap { $0.spotting?.id })
        }

        var ids = Set<UUID>()
        var updates = [UUID]()
        let known = previous?.ids ?? []
        for record in try SpottingReader.records(context) where ids.insert(record.id).inserted {
            if all || !known.contains(record.id) || requested.contains(record.id)
                || photoOwners.contains(record.id) || touched.contains(record.persistentModelID) {
                updates.append(record.id)
            }
        }
        var next = SpotlightCheckpoint(token: token, ids: ids)
        if !all, let previous {
            next.previews = previous.previews.filter { ids.contains($0.key) }
            for id in updates { next.previews[id] = nil }
        }
        return Self(next: next, changed: updates,
                    removed: known.union(requested).subtracting(ids))
    }

    struct Page: Sendable {
        var rows: [SpottingEntry] = []
        var previews: [UUID: PersistentIdentifier] = [:]
    }

    static func page(_ ids: [UUID], in container: ModelContainer) throws -> Page {
        let context = ModelContext(container)
        var seen = Set<UUID>()
        var page = Page()
        for record in try SpottingReader.records(context, ids: ids) where seen.insert(record.id).inserted {
            var entry = record.summary
            autoreleasepool {
                for photo in record.attachments {
                    if let data = SpottingStore.thumbnail(photo.data, pixels: 180)?.jpegData(compressionQuality: 0.7) {
                        page.previews[record.id] = photo.persistentModelID
                        entry.photos = [data]
                        break
                    }
                }
            }
            page.rows.append(entry)
        }
        return page
    }
}

@MainActor
final class TailTagSpotlightIndexer: NSObject, CSSearchableIndexDelegate {
    static let shared = TailTagSpotlightIndexer()
    static let domain = "com.Josh.TailTag.spotting"
    private let cache = URL.cachesDirectory.appending(path: "TailTagSpotlight-v2.json")
    private var running = false
    private var pending = false
    private var rebuild = false
    private var requested = Set<UUID>()
    private var acknowledgements: [() -> Void] = []
    private var retry: Task<Void, Never>?

    func refresh(_ container: ModelContainer, all: Bool = false,
                 ids: Set<UUID> = [], acknowledge: (() -> Void)? = nil) {
        let index = CSSearchableIndex.default()
        index.indexDelegate = self
        pending = true
        rebuild = rebuild || all
        requested.formUnion(ids)
        if let acknowledge { acknowledgements.append(acknowledge) }
        guard !running else { return }
        retry?.cancel()
        running = true
        // A single writer coalesces remote notifications, edits and requests
        // that arrive while thumbnails are being prepared.
        Task {
            while pending {
                let force = rebuild
                let targets = requested
                let callbacks = acknowledgements
                pending = false
                rebuild = false
                requested.removeAll()
                acknowledgements.removeAll()
                TailTagShortcutsProvider.updateAppShortcutParameters()
                do {
                    try await reconcile(container, index: index, all: force, ids: targets)
                } catch {
                    print("Spotlight refresh paused: \(error.localizedDescription)")
                    rebuild = rebuild || force
                    requested.formUnion(targets)
                    retry?.cancel()
                    retry = Task {
                        do { try await Task.sleep(for: .seconds(60)) } catch { return }
                        self.refresh(container)
                    }
                }
                callbacks.forEach { $0() }
            }
            running = false
        }
    }

    static func item(for entry: SpottingEntry) -> CSSearchableItem {
        let entity = TailTagSpottingEntity(entry: entry, thumbnail: entry.photos.first)
        let attributes = entity.attributeSet
        attributes.associateAppEntity(entity, priority: 10)
        let item = CSSearchableItem(uniqueIdentifier: entity.id, domainIdentifier: domain, attributeSet: attributes)
        item.expirationDate = .distantFuture
        return item
    }

    private func reconcile(_ container: ModelContainer, index: CSSearchableIndex, all: Bool, ids: Set<UUID>) async throws {
        let cache = self.cache
        let (plan, reset) = try await Task.detached(priority: .utility) {
            let previous = try? JSONDecoder().decode(SpotlightCheckpoint.self, from: Data(contentsOf: cache))
            let plan = try SpotlightPlan.make(container: container, previous: previous, requested: ids, rebuild: all)
            return (plan, previous == nil)
        }.value
        // Only reset this app's derived domain when replacing an unknown index.
        // Never clear a domain until the library snapshot has succeeded.
        if reset {
            try await index.deleteSearchableItems(withDomainIdentifiers: [Self.domain])
        } else if !plan.removed.isEmpty {
            try await index.deleteSearchableItems(withIdentifiers: plan.removed.map(\.uuidString))
        }
        // A crash after submitting an insertion but before committing its token
        // must not orphan a result if that spotting is deleted while we are away.
        if !plan.changed.isEmpty {
            try await Task.detached(priority: .utility) {
                let pending = SpotlightCheckpoint(token: nil, ids: plan.next.ids)
                try JSONEncoder().encode(pending).write(to: cache, options: .atomic)
            }.value
        }
        var checkpoint = plan.next
        for offset in stride(from: 0, to: plan.changed.count, by: 16) {
            let ids = Array(plan.changed[offset..<min(offset + 16, plan.changed.count)])
            let page = try await Task.detached(priority: .utility) {
                try SpotlightPlan.page(ids, in: container)
            }.value
            guard !page.rows.isEmpty else { continue }
            try await index.indexSearchableItems(page.rows.map(Self.item))
            checkpoint.previews.merge(page.previews) { _, latest in latest }
        }
        try await Task.detached(priority: .utility) { [checkpoint] in
            try JSONEncoder().encode(checkpoint).write(to: cache, options: .atomic)
        }.value
    }

    nonisolated func searchableIndex(_ searchableIndex: CSSearchableIndex,
        reindexAllSearchableItemsWithAcknowledgementHandler acknowledgementHandler: @escaping () -> Void) {
        reindex(all: true, ids: [], acknowledge: acknowledgementHandler)
    }

    nonisolated func searchableIndex(_ searchableIndex: CSSearchableIndex, reindexSearchableItemsWithIdentifiers identifiers: [String],
        acknowledgementHandler: @escaping () -> Void) {
        reindex(all: false, ids: Set(identifiers.compactMap(UUID.init(uuidString:))), acknowledge: acknowledgementHandler)
    }

    private nonisolated func reindex(all: Bool, ids: Set<UUID>, acknowledge: @escaping () -> Void) {
        Task { @MainActor in
            guard let reader = try? await SpottingReader.current() else { acknowledge(); return }
            refresh(reader.container, all: all, ids: ids, acknowledge: acknowledge)
        }
    }
}
