import AppIntents
import Foundation
import ImageIO
import UniformTypeIdentifiers
import SwiftUI

struct FindSpottingsIntent: AppIntent {
    static let title: LocalizedStringResource = "Find TailTag Spottings"
    static let description = IntentDescription("Finds aircraft sightings, newest first. Combine airline, aircraft type, airport, notes and dates, for example Emirates A380 or Heathrow yesterday.")

    @Parameter(title: "Search", description: "Matching words and date, such as Heathrow yesterday. Leave empty for all spottings.")
    var query: String?

    func perform() async throws -> some IntentResult & ReturnsValue<[TailTagSpottingEntity]> & ProvidesDialog {
        let rows = try await SpottingReader.current().entries(SpottingSearch(query ?? ""))
        let entities = rows.map { TailTagSpottingEntity(entry: $0) }
        let preview = rows.prefix(3).map { "\($0.registration) at \($0.location)" }.joined(separator: ", ")
        let dialog: IntentDialog
        switch rows.count {
        case 0: dialog = "No matching spottings."
        case 1: dialog = "One sighting. \(preview)."
        default: dialog = "Found \(rows.count) spottings. \(preview)."
        }
        return .result(value: entities, dialog: dialog)
    }
}

struct CountAircraftIntent: AppIntent {
    static let title: LocalizedStringResource = "Count Aircraft in TailTag"
    static let description = IntentDescription("Counts distinct aircraft registrations and reports total sightings for a date range or search.")

    @Parameter(title: "Search", description: "Optional filters like this year, Emirates or Heathrow yesterday.")
    var query: String?

    func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
        let rows = try await SpottingReader.current().entries(SpottingSearch(query ?? ""))
        let stats = SpottingStatistics(rows)
        let dialog: IntentDialog = stats.total == 1
            ? "You logged one sighting of \(stats.aircraft) identified aircraft."
            : "You spotted \(stats.aircraft) distinct aircraft across \(stats.total) spottings."
        return .result(value: stats.aircraft, dialog: dialog)
    }
}

struct RegistrationHistoryIntent: AppIntent {
    static let title: LocalizedStringResource = "Look Up Registration in TailTag"
    static let description = IntentDescription("Checks whether you have spotted this exact aircraft before and returns its sightings.")

    @Parameter(title: "Registration", description: "The full aircraft registration, with or without a hyphen.")
    var registration: String

    func perform() async throws -> some IntentResult & ReturnsValue<[TailTagSpottingEntity]> & ProvidesDialog {
        guard !SpottingSearch.normalized(registration).isEmpty else {
            throw $registration.needsValueError("Which registration?")
        }
        let rows = try await SpottingReader.current().entries(SpottingSearch(registration: registration))
        let dialog: IntentDialog
        if let last = rows.first {
            let date = last.timestamp.formatted(date: .long, time: .omitted)
            dialog = rows.count == 1
                ? "Yes. You spotted \(last.registration) once at \(last.location) on \(date)."
                : "Yes. You spotted \(last.registration) \(rows.count) times, most recently at \(last.location) on \(date)."
        } else {
            dialog = "No sightings of \(registration) in this library."
        }
        return .result(value: rows.map { TailTagSpottingEntity(entry: $0) }, dialog: dialog)
    }
}

struct LatestSpottingIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Last TailTag Spotting"
    static let description = IntentDescription("Finds when and where you last saw an aircraft, airline or type.")

    @Parameter(title: "Search", description: "Optional airline, registration, aircraft type, place or date.")
    var query: String?

    func perform() async throws -> some IntentResult & ReturnsValue<TailTagSpottingEntity> & ProvidesDialog {
        guard let last = try await SpottingReader.current().entries(SpottingSearch(query ?? "")).first
        else { throw SearchError.noMatch }
        return .result(value: TailTagSpottingEntity(entry: last),
                       dialog: "You saw \(last.airline) \(last.registration) at \(last.location) on \(last.timestamp.formatted(date: .long, time: .shortened)).")
    }
}

struct TopAirlineIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Most Spotted Airline in TailTag"
    static let description = IntentDescription("Finds the airline with the most sightings in the library or in matching spottings.")

    @Parameter(title: "Search", description: "Optional place, date or aircraft type.")
    var query: String?

    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let rows = try await SpottingReader.current().entries(SpottingSearch(query ?? ""))
        let stats = SpottingStatistics(rows)
        guard let name = stats.topAirline else { throw SearchError.noMatch }
        let dialog: IntentDialog = stats.topCount == 1
            ? "Your most spotted airline is \(name) with one sighting."
            : "Your most spotted airline is \(name) with \(stats.topCount) sightings."
        return .result(value: name, dialog: dialog)
    }
}

struct GetSpottingPhotoIntent: AppIntent {
    static let title: LocalizedStringResource = "Get TailTag Photo"
    static let description = IntentDescription("Returns the latest available aircraft photo or a specific photo from a selected spotting.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Spotting", description: "Optional spotting. Leave empty for the latest available aircraft photo.")
    var spotting: TailTagSpottingEntity?
    @Parameter(title: "Photo Number", description: "Position in the spotting, starting at 1.")
    var number: Int?

    func perform() async throws -> some IntentResult & ReturnsValue<IntentFile> & ProvidesDialog & ShowsSnippetView {
        let id = spotting.flatMap { UUID(uuidString: $0.id) }
        guard spotting == nil || id != nil else { throw LibraryError.missingRecord }
        guard (number ?? 1) > 0 else { throw $number.needsValueError("Photo numbers start at 1.") }
        let index = number.map { $0 - 1 }
        let rows = try await SpottingReader.current().withPhotos(SpottingSearch(), id: id, index: index,
                                                                 limit: 1, original: true)
        guard let row = rows.first, let photo = row.photos.first,
              let source = CGImageSourceCreateWithData(photo as CFData, nil),
              let identifier = CGImageSourceGetType(source), let type = UTType(identifier as String) else {
            throw SearchError.noPhoto
        }
        let file = IntentFile(data: photo, filename: "TailTag-\(row.id).\(type.preferredFilenameExtension ?? "image")", type: type)
        let preview = await Task.detached {
            SpottingStore.thumbnail(photo, pixels: 640)
        }.value
        guard let preview else { throw SearchError.noPhoto }
        return .result(value: file, dialog: "\(row.registration) at \(row.location).",
                       view: Image(uiImage: preview).resizable().scaledToFit().frame(maxHeight: 300)
                        .accessibilityLabel("\(row.registration) at \(row.location)"))
    }
}

private enum SearchError: LocalizedError {
    case noMatch, noPhoto
    var errorDescription: String? {
        switch self {
        case .noMatch: "No matching spottings in this library."
        case .noPhoto: "That photo isn’t available on this device. It may still be downloading."
        }
    }
}

@available(iOS 27.3, *)
extension FindSpottingsIntent: ToolIntent {}
@available(iOS 27.3, *)
extension CountAircraftIntent: ToolIntent {}
@available(iOS 27.3, *)
extension RegistrationHistoryIntent: ToolIntent {}
@available(iOS 27.3, *)
extension LatestSpottingIntent: ToolIntent {}
@available(iOS 27.3, *)
extension TopAirlineIntent: ToolIntent {}
@available(iOS 27.3, *)
extension GetSpottingPhotoIntent: ToolIntent {}
