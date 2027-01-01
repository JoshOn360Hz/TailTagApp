import AppIntents
import CoreSpotlight
import Foundation
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

// Keep the same property identifiers for Shortcuts on earlier versions of iOS.
extension EntityProperty where Value.ValueType == String {
    convenience init(title: LocalizedStringResource, description: LocalizedStringResource) {
        if #available(iOS 27.3, *) {
            self.init(title: title, description: description, authenticationPolicy: nil)
        } else {
            self.init(title: title)
        }
    }
}

private extension EntityProperty where Value.ValueType == Date {
    convenience init(title: LocalizedStringResource, description: LocalizedStringResource) {
        if #available(iOS 27.3, *) {
            self.init(title: title, description: description, authenticationPolicy: nil)
        } else {
            self.init(title: title)
        }
    }
}

struct TailTagSpottingEntity: IndexedEntity, Hashable {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "TailTag Spotting"
    static var defaultQuery = TailTagSpottingEntityQuery()

    let id: String
    @Property(title: "Registration", description: "The aircraft’s registration or tail number, such as G-XWBA.")
    var registration: String
    @Property(title: "Airline", description: "The airline operating the aircraft at the time of the sighting.")
    var airline: String
    @Property(title: "Location", description: "Where the aircraft was seen, such as an airport name or code.")
    var location: String
    @Property(title: "Aircraft Type", description: "The aircraft model, such as Airbus A350, if recorded.")
    var aircraftType: String?
    @Property(title: "Date Spotted", description: "The date and time the aircraft was seen.")
    var timestamp: Date
    let notes: String?
    let thumbnailData: Data?

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(
            title: "\(registration)",
            subtitle: "\(airline) at \(location)",
            image: .init(systemName: "airplane")
        )
    }

    var attributeSet: CSSearchableItemAttributeSet {
        let attributes = CSSearchableItemAttributeSet(contentType: .image)
        attributes.title = registration
        attributes.displayName = "\(registration) - \(airline)"
        attributes.namedLocation = location
        // The iOS 27.3 entity translator rejects the Date in the timestamp field.
        attributes.contentCreationDate = timestamp
        attributes.thumbnailData = thumbnailData
        attributes.containerDisplayName = "TailTag"
        attributes.rankingHint = 80
        attributes.userCurated = true

        var descriptionParts = [
            "Aircraft registration: \(registration)",
            "Airline: \(airline)",
            "Location: \(location)",
            "Date spotted: \(DateFormatter.spottingDetail.string(from: timestamp))"
        ]

        if let aircraftType, !aircraftType.isEmpty {
            descriptionParts.append("Aircraft type: \(aircraftType)")
        }

        if let notes, !notes.isEmpty {
            descriptionParts.append("Notes: \(notes)")
        }

        attributes.contentDescription = descriptionParts.joined(separator: "\n")
        attributes.keywords = searchableTerms
        return attributes
    }

    var searchableTerms: [String] {
        [registration, SpottingSearch.normalized(registration), airline, location, aircraftType, notes, DateFormatter.searchFilter.string(from: timestamp)]
            .compactMap { $0 }
            .flatMap { value in
                value
                    .components(separatedBy: CharacterSet.alphanumerics.inverted)
                    .filter { !$0.isEmpty }
                    + [value]
            }
    }

    init(entry: SpottingEntry, thumbnail: Data? = nil) {
        id = entry.id.uuidString
        notes = entry.notes
        thumbnailData = thumbnail
        registration = entry.registration
        airline = entry.airline
        location = entry.location
        aircraftType = entry.aircraftType
        timestamp = entry.timestamp
    }
}

struct TailTagPhotoAssetEntity: AppEntity, Hashable {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "TailTag Photo"
    static var defaultQuery = TailTagPhotoAssetEntityQuery()

    let id: String
    let spotting: TailTagSpottingEntity
    let photoIndex: Int

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(
            title: "\(spotting.registration) photo",
            subtitle: "\(spotting.airline) at \(spotting.location)",
            image: .init(systemName: "photo")
        )
    }
}

struct TailTagSpottingEntityQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [TailTagSpottingEntity] {
        let ids = identifiers.compactMap(UUID.init(uuidString:))
        return try await SpottingReader.current().entries(ids: ids).map { TailTagSpottingEntity(entry: $0) }
    }

    func entities(matching string: String) async throws -> [TailTagSpottingEntity] {
        try await SpottingReader.current().entries(SpottingSearch(string)).map { TailTagSpottingEntity(entry: $0) }
    }

    func suggestedEntities() async throws -> [TailTagSpottingEntity] {
        try await SpottingReader.current().entries(limit: 8).map { TailTagSpottingEntity(entry: $0) }
    }
}

struct TailTagPhotoAssetEntityQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [TailTagPhotoAssetEntity] {
        let reader = try await SpottingReader.current()
        var assets = [TailTagPhotoAssetEntity]()
        for identifier in identifiers {
            let parts = identifier.split(separator: ":", omittingEmptySubsequences: false)
            guard parts.count == 2, let id = UUID(uuidString: String(parts[0])),
                  let index = Int(parts[1]), index >= 0,
                  let entry = try await reader.withPhotos(SpottingSearch(), id: id, index: index).first else { continue }
            assets.append(TailTagPhotoAssetEntity(id: identifier, spotting: TailTagSpottingEntity(entry: entry), photoIndex: index))
        }
        return assets
    }
}

struct OpenTailTagSpottingIntent: OpenIntent {
    static var title: LocalizedStringResource { "Open TailTag Spotting" }
    static var description: IntentDescription {
        "Opens a saved aircraft sighting in TailTag to view its photos and details."
    }
    static var openAppWhenRun: Bool { true }
    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { [.foreground(.immediate)] }

    @Parameter(title: "Spotting", description: "The specific sighting to open from the user’s TailTag logbook.")
    var target: TailTagSpottingEntity

    func perform() async throws -> some IntentResult {
        await TailTagIntentRouter.requestSpottingOpen(for: target.id)
        return .result()
    }
}

struct OpenTailTagSpottingShortcutIntent: AppIntent {
    static var title: LocalizedStringResource { "Open TailTag Spotting" }
    static var description: IntentDescription { "Opens a specific aircraft spotting in TailTag." }
    static var openAppWhenRun: Bool { true }
    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { [.foreground(.immediate)] }

    @Parameter(title: "Spotting")
    var spotting: TailTagSpottingEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Open \(\.$spotting)")
    }

    init() { }

    init(spotting: TailTagSpottingEntity) {
        self.spotting = spotting
    }

    func perform() async throws -> some IntentResult {
        await TailTagIntentRouter.requestSpottingOpen(for: spotting.id)
        return .result()
    }
}

struct AddTailTagSpottingIntent: AppIntent {
    static var title: LocalizedStringResource { "Add TailTag Spotting" }
    static var description: IntentDescription { "Opens TailTag ready to add a new aircraft spotting." }
    static var openAppWhenRun: Bool { true }
    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { [.foreground(.immediate)] }

    @Parameter(title: "Registration", description: "Aircraft registration, for example G-XWBA.")
    var registration: String?
    @Parameter(title: "Location", description: "Where the aircraft was seen.")
    var location: String?
    @Parameter(title: "Airline", description: "Operating airline, if known.")
    var airline: String?
    @Parameter(title: "Aircraft Type", description: "Aircraft model, if known.")
    var aircraftType: String?

    func perform() async throws -> some IntentResult {
        await TailTagIntentRouter.requestAddSpotting(SpottingDraft(registration: registration, location: location,
                                                                  airline: airline, aircraftType: aircraftType))
        return .result()
    }
}

@available(iOS 27.3, *)
extension AddTailTagSpottingIntent: ToolIntent {}

@available(iOS 27.3, *)
extension OpenTailTagSpottingIntent: ToolIntent {}
