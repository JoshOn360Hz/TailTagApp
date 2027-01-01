import CoreData
import Foundation
import SwiftData

nonisolated enum LibraryError: LocalizedError {
    case incompleteFiles(String)
    case unreadableRecord
    case missingRecord
    case changed
    case duplicate
    case unavailable

    var errorDescription: String? {
        switch self {
        case .incompleteFiles(let name): "Some files for \(name) are missing. TailTag stopped to protect the remaining files."
        case .unreadableRecord: "An older spotting or one of its photos could not be read. The original library has been kept."
        case .missingRecord: "This spotting is no longer in the library."
        case .changed: "This spotting changed or has photos waiting to download. Reopen the spotting and try again."
        case .duplicate: "Multiple copies of this spotting were found. TailTag has kept both copies and paused editing this spotting."
        case .unavailable: "The library isn’t available yet."
        }
    }
}

nonisolated struct Library: Sendable {
    let container: ModelContainer
    let usesCloud: Bool
    let fallbackReason: String?
}

nonisolated enum PersistenceController {
    static let iCloudSyncKey = "iCloudSyncEnabled"
    static let cloudID = "iCloud.com.Josh.TailTag"
    static let directory = NSPersistentContainer.defaultDirectoryURL()

    static func open(in directory: URL, sync: Bool) throws -> Library {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("TailTagLibrary.store")
        let exists = try storeExists(url)
        if !exists && FileManager.default.fileExists(atPath: SpottingMigrator.receipt(in: directory).path) {
            throw LibraryError.incompleteFiles(url.lastPathComponent)
        }
        let schema = Schema([SpottingRecord.self, PhotoRecord.self])
        func open(_ cloud: ModelConfiguration.CloudKitDatabase) throws -> ModelContainer {
            let config = ModelConfiguration("TailTagLibrary", schema: schema, url: url, cloudKitDatabase: cloud)
            return try ModelContainer(for: schema, configurations: [config])
        }

        // Always open the same file, including when iCloud setup fails or sync is switched off.
        var failure: String?
        if sync {
            do {
                return Library(container: try open(.private(cloudID)), usesCloud: true, fallbackReason: nil)
            } catch {
                failure = error.localizedDescription
            }
        }
        return Library(container: try open(.none), usesCloud: false, fallbackReason: failure)
    }

    static func storeExists(_ url: URL) throws -> Bool {
        let files = FileManager.default
        let name = url.lastPathComponent
        let support = url.deletingLastPathComponent().appendingPathComponent(".\(name)_SUPPORT")
        if files.fileExists(atPath: url.path) {
            let attributes = try files.attributesOfItem(atPath: url.path)
            guard (attributes[.size] as? NSNumber)?.intValue ?? 0 > 0 else {
                throw LibraryError.incompleteFiles(name)
            }
            return true
        }
        if ["-wal", "-shm", "-journal"].contains(where: { files.fileExists(atPath: url.path + $0) })
            || files.fileExists(atPath: support.path) {
            throw LibraryError.incompleteFiles(name)
        }
        return false
    }
}

// App Intents and all scenes share the same open operation. Failed attempts may be retried.
@MainActor
enum LibrarySession {
    private static var opening: Task<Library, Error>?

    static func library() async throws -> Library {
        if let opening { return try await opening.value }
        // A background Siri query must not lock a new install into local mode
        // before the user has made their iCloud choice.
        guard UserDefaults.standard.bool(forKey: AppSettings.onboardingKey) else {
            throw LibraryError.unavailable
        }
        let sync = UserDefaults.standard.bool(forKey: PersistenceController.iCloudSyncKey)
        let task = Task.detached(priority: .userInitiated) {
            try PersistenceController.open(in: PersistenceController.directory, sync: sync)
        }
        opening = task
        do { return try await task.value }
        catch {
            opening = nil
            throw error
        }
    }
}
