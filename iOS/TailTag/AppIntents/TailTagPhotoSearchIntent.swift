import AppIntents
import Combine
import Foundation
import SwiftUI

struct TailTagSearchEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "TailTag Search"
    static var defaultQuery = TailTagSearchEntityQuery()

    @Property(title: "Search Text", description: "The search terms for aircraft photos, such as G-XWBA, Emirates A380 or Heathrow yesterday.")
    private(set) var searchText: String

    var id: String { searchText }

    init(id: String) {
        searchText = id
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(id)")
    }
}

struct TailTagSearchEntityQuery: EntityStringQuery {
    func entities(for identifiers: [TailTagSearchEntity.ID]) async throws -> [TailTagSearchEntity] {
        identifiers.map { TailTagSearchEntity(id: $0) }
    }

    func entities(matching string: String) async throws -> [TailTagSearchEntity] {
        let trimmedString = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedString.isEmpty else { return [] }

        return [TailTagSearchEntity(id: trimmedString)]
    }

    func suggestedEntities() async throws -> [TailTagSearchEntity] {
        let entries = try await SpottingReader.current().entries(limit: 12)
        var seen = Set<String>()
        var suggestions = [TailTagSearchEntity]()
        for entry in entries {
            for term in [entry.registration, entry.location, entry.airline, entry.aircraftType ?? ""] {
                let text = term.trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty, seen.insert(text.lowercased()).inserted {
                    suggestions.append(TailTagSearchEntity(id: text))
                    if suggestions.count == 12 { return suggestions }
                }
            }
        }
        return suggestions
    }
}

struct TailTagPhotoSearchIntent: AppIntent {
    static var title: LocalizedStringResource { "Show TailTag Photos" }
    static var description: IntentDescription {
        "Shows aircraft photos matching a registration, airline, type, airport or date. Combine terms like Emirates A380 or Heathrow yesterday."
    }

    @Parameter(title: "Search", description: "A registration, airline, aircraft type, or location to show in TailTag.")
    var search: TailTagSearchEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Show photos matching \(\.$search)")
    }

    init() { }

    init(searchText: String) {
        self.search = TailTagSearchEntity(id: searchText)
    }

    func perform() async throws -> some IntentResult & ProvidesDialog & ShowsSnippetView {
        let searchText = search.searchText
        guard !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw $search.needsValueError("Which aircraft, airline or airport?")
        }
        // The fifth match only determines whether to offer Show More.
        let results = try await SpottingReader.current().withPhotos(SpottingSearch(searchText), limit: 5)
        let dialog: IntentDialog
        switch results.count {
        case 0: dialog = "No matching photos are available on this device."
        case 1: dialog = "I found one matching spotting with photos."
        case 5...: dialog = "Here are the four most recent matches. Open TailTag to see more."
        default: dialog = "I found \(results.count) matching spottings with photos."
        }
        return .result(dialog: dialog, view: TailTagPhotoSearchSnippet(searchText: searchText, results: results))
    }
}

@AppIntent(schema: .system.search)
struct TailTagSystemSearchIntent: ShowInAppSearchResultsIntent {
    static var searchScopes: [StringSearchScope] = [.general]
    static var openAppWhenRun: Bool { true }
    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { [.foreground(.immediate)] }

    var criteria: StringSearchCriteria

    init() {}
    init(searchText: String) { criteria = StringSearchCriteria(term: searchText) }

    func perform() async throws -> some IntentResult {
        await TailTagIntentRouter.requestPhotoSearch(for: criteria.term)
        return .result()
    }
}

struct TailTagShortcutsProvider: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: TailTagPhotoSearchIntent(),
            phrases: [
                "Show photos of \(\.$search) in \(.applicationName)",
                "Show photos at \(\.$search) using \(.applicationName)",
                "Find \(\.$search) in \(.applicationName)",
                "Search \(.applicationName) for \(\.$search)"
            ],
            shortTitle: "Show Photos",
            systemImageName: "airplane"
        )

        AppShortcut(
            intent: AddTailTagSpottingIntent(),
            phrases: [
                "Add a spotting in \(.applicationName)",
                "Add aircraft in \(.applicationName)",
                "Log a plane in \(.applicationName)"
            ],
            shortTitle: "Add Spotting",
            systemImageName: "plus.circle"
        )

        AppShortcut(
            intent: OpenTailTagSpottingShortcutIntent(),
            phrases: [
                "Open \(\.$spotting) in \(.applicationName)",
                "Show \(\.$spotting) in \(.applicationName)"
            ],
            shortTitle: "Open Spotting",
            systemImageName: "arrow.up.forward.app"
        )
        AppShortcut(intent: FindSpottingsIntent(), phrases: ["Find my spottings in \(.applicationName)"],
                    shortTitle: "Find Spottings", systemImageName: "magnifyingglass")
        AppShortcut(intent: CountAircraftIntent(), phrases: ["Count my aircraft in \(.applicationName)"],
                    shortTitle: "Count Aircraft", systemImageName: "number")
        AppShortcut(intent: RegistrationHistoryIntent(), phrases: ["Check a registration in \(.applicationName)"],
                    shortTitle: "Registration History", systemImageName: "clock.arrow.circlepath")
        AppShortcut(intent: LatestSpottingIntent(), phrases: ["Get my last spotting in \(.applicationName)"],
                    shortTitle: "Last Spotting", systemImageName: "clock")
        AppShortcut(intent: TopAirlineIntent(), phrases: ["Show my most spotted airline in \(.applicationName)"],
                    shortTitle: "Top Airline", systemImageName: "chart.bar")
        AppShortcut(intent: GetSpottingPhotoIntent(), phrases: ["Show my latest aircraft photo in \(.applicationName)"],
                    shortTitle: "Latest Photo", systemImageName: "photo")
    }
}

struct TailTagPhotoSearchSnippet: View {
    let searchText: String
    let results: [SpottingEntry]

    private var visibleResults: [SpottingEntry] {
        Array(results.prefix(4))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("TailTag")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("Photos for \"\(searchText)\"")
                    .font(.headline)
                Text(resultSummary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if visibleResults.isEmpty {
                Label("No matching aircraft photos", systemImage: "magnifyingglass")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 12)
            } else {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    ForEach(visibleResults) { result in
                        Button(intent: OpenTailTagSpottingShortcutIntent(spotting: TailTagSpottingEntity(entry: result))) {
                            TailTagPhotoSearchSnippetTile(result: result)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Open \(result.registration) at \(result.location)")
                    }
                }

                if results.count > visibleResults.count {
                    Button("Show More in TailTag", systemImage: "magnifyingglass",
                           intent: TailTagSystemSearchIntent(searchText: searchText))
                        .buttonStyle(.bordered)
                }
            }
        }
        .padding()
    }

    private var resultSummary: String {
        if results.count > visibleResults.count { return "Latest four matching spottings" }
        if results.count == 1 {
            return "1 matching spotting"
        }

        return "\(results.count) matching spottings"
    }
}

private struct TailTagPhotoSearchSnippetTile: View {
    let result: SpottingEntry

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            if let image = UIImage(data: result.photo), !result.photo.isEmpty {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                Rectangle()
                    .fill(.tertiary)
                    .overlay {
                        Image(systemName: "airplane")
                            .font(.title)
                            .foregroundStyle(.secondary)
                    }
            }

            VStack(alignment: .leading, spacing: 1) {
                Text(result.registration)
                    .font(.caption)
                    .fontWeight(.semibold)
                    .lineLimit(1)
                Text(result.location)
                    .font(.caption2)
                    .lineLimit(1)
            }
            .foregroundStyle(.white)
            .padding(6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.black.opacity(0.45))
        }
        .frame(height: 112)
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}

nonisolated struct SpottingDraft: Identifiable, Equatable, Sendable {
    let id = UUID()
    var registration: String? = nil
    var location: String? = nil
    var airline: String? = nil
    var aircraftType: String? = nil
}

// All foreground intents run in the app target. Keep one pending request
// across cold launch, onboarding and migration without persisting queries.
@MainActor
final class TailTagIntentRouter: ObservableObject {
    enum Request: Equatable {
        case search(String)
        case open(UUID)
        case add(SpottingDraft)
    }

    static let shared = TailTagIntentRouter()
    @Published var request: Request?

    static func requestPhotoSearch(for text: String) {
        shared.request = .search(text.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    static func requestSpottingOpen(for identifier: String) {
        guard let id = UUID(uuidString: identifier) else { return }
        shared.request = .open(id)
    }

    static func requestAddSpotting(_ draft: SpottingDraft) { shared.request = .add(draft) }
}

@available(iOS 27.3, *)
extension TailTagPhotoSearchIntent: ToolIntent {}
