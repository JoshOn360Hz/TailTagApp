import Foundation
import SwiftData

@Model
nonisolated final class SpottingRecord {
    #Index<SpottingRecord>([\.id])

    var id: UUID = UUID()
    var registration: String = ""
    var airline: String = ""
    var location: String = ""
    var aircraftType: String?
    var notes: String?
    var timestamp: Date = Date()

    @Relationship(deleteRule: .cascade, inverse: \PhotoRecord.spotting)
    var photoRecords: [PhotoRecord]?

    init(_ entry: SpottingEntry) {
        id = entry.id
        applyMetadata(entry)
    }

    func applyMetadata(_ entry: SpottingEntry) {
        registration = entry.registration
        airline = entry.airline
        location = entry.location
        aircraftType = entry.aircraftType
        notes = entry.notes
        timestamp = entry.timestamp
    }

    var summary: SpottingEntry {
        SpottingEntry(id: id, photos: [], registration: registration, airline: airline,
                      location: location, aircraftType: aircraftType, notes: notes, timestamp: timestamp)
    }

    var attachments: [PhotoRecord] {
        (photoRecords ?? []).sorted { $0.index < $1.index }
    }

    var fullEntry: SpottingEntry {
        var entry = summary
        entry.photos = attachments.map(\.data).filter { !$0.isEmpty }
        return entry
    }

    static func insert(_ entry: SpottingEntry, into context: ModelContext) {
        let record = SpottingRecord(entry)
        context.insert(record)
        for (index, bytes) in entry.photos.enumerated() where !bytes.isEmpty {
            context.insert(PhotoRecord(bytes, index: index, owner: record))
        }
    }
}

@Model
nonisolated final class PhotoRecord {
    @Attribute(.externalStorage) var data: Data = Data()
    var index: Int = 0
    var spotting: SpottingRecord?

    init(_ data: Data, index: Int, owner: SpottingRecord) {
        self.data = data
        self.index = index
        self.spotting = owner
    }
}
