import Foundation
import SwiftData
import UIKit
import ImageIO

/// Shared by the search tab, App Shortcuts and Siri. Date intervals are local
/// calendar boundaries, with an exclusive upper bound even on DST transitions.
nonisolated struct SpottingSearch: Sendable {
    private let words: [String]
    private let interval: DateInterval?
    private let dateTerms: Bool
    private let registration: String?

    static func normalized(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .filter { $0.isLetter || $0.isNumber }
    }

    init(_ query: String = "", registration: String? = nil, now: Date = Date(), calendar: Calendar = .current) {
        self.registration = registration.map(Self.normalized)
        var text = " " + query.lowercased().split { $0.isWhitespace || "?!,.".contains($0) }.joined(separator: " ") + " "
        let periods: [(String, Calendar.Component, Int)] = [
            ("yesterday", .day, -1), ("today", .day, 0), ("this week", .weekOfYear, 0),
            ("last week", .weekOfYear, -1), ("this month", .month, 0), ("last month", .month, -1),
            ("this year", .year, 0), ("last year", .year, -1)
        ]
        var range: DateInterval?
        for (phrase, unit, offset) in periods where text.contains(" \(phrase) ") {
            text = text.replacingOccurrences(of: " \(phrase) ", with: " ")
            if let day = calendar.date(byAdding: unit, value: offset, to: now) {
                range = calendar.dateInterval(of: unit, for: day)
            }
            break
        }
        self.interval = range
        let fillers: Set<String> = ["show", "my", "me", "photos", "photo", "of", "at", "in", "from", "on",
                                    "what", "did", "i", "spot", "spotted", "aircraft", "spottings", "planes",
                                    "how", "many", "have", "before", "when", "last", "see", "latest"]
        let tokens = text.split(whereSeparator: \.isWhitespace).map { Self.normalized(String($0)) }.filter { !$0.isEmpty }
        var terms = tokens.filter { !fillers.contains($0) }
        if terms.isEmpty && range == nil && tokens.count == 1 { terms = tokens }
        words = terms.map { term in
            if term.last == "s", term.dropLast().last?.isNumber == true { return String(term.dropLast()) }
            return term
        }
        let months = calendar.monthSymbols + calendar.shortMonthSymbols
        dateTerms = words.contains { $0.first?.isNumber == true || months.contains($0.capitalized) }
    }

    func matches(_ entry: SpottingEntry) -> Bool {
        if let interval, !(interval.start..<interval.end).contains(entry.timestamp) { return false }
        if let registration, Self.normalized(entry.registration) != registration { return false }
        guard !words.isEmpty else { return true }
        let fields = [entry.registration, entry.airline, entry.location, entry.aircraftType ?? "", entry.notes ?? ""]
        let values = fields.map(Self.normalized)
        let remaining = words.filter { word in !values.contains { $0.contains(word) } }
        if remaining.isEmpty { return true }
        if dateTerms {
            var dates = [entry.timestamp.formatted(date: .abbreviated, time: .omitted)]
            dates.append(entry.timestamp.formatted(.dateTime.month(.wide).year().day()))
            dates.append(entry.timestamp.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day()))
            let dateValues = dates.map(Self.normalized)
            return remaining.allSatisfy { word in dateValues.contains { $0.contains(word) } }
        }
        return false
    }
}

nonisolated struct SpottingStatistics {
    let total: Int
    let aircraft: Int
    let topAirline: String?
    let topCount: Int

    init(_ rows: [SpottingEntry]) {
        total = rows.count
        aircraft = Set(rows.map { SpottingSearch.normalized($0.registration) }.filter { !$0.isEmpty }).count
        var counts = [String: Int]()
        var names = [String: String]()
        for row in rows {
            let key = SpottingSearch.normalized(row.airline)
            guard !key.isEmpty else { continue }
            names[key] = row.airline.trimmingCharacters(in: .whitespacesAndNewlines)
            counts[key, default: 0] += 1
        }
        let best = counts.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }.first
        topAirline = best.flatMap { names[$0.key] }
        topCount = best?.value ?? 0
    }
}

/// The context and all model objects live only on the worker. Only lightweight
/// values and explicitly requested images leave it.
nonisolated struct SpottingReader: Sendable {
    let container: ModelContainer

    static func current() async throws -> Self {
        let library = try await LibrarySession.library()
        guard FileManager.default.fileExists(atPath: SpottingMigrator.receipt(in: PersistenceController.directory).path)
        else { throw LibraryError.unavailable }
        return Self(container: library.container)
    }

    static func records(_ context: ModelContext, ids: [UUID]? = nil, limit: Int? = nil) throws -> [SpottingRecord] {
        var request = FetchDescriptor<SpottingRecord>(sortBy: [SortDescriptor(\.timestamp, order: .reverse)])
        if let ids { request.predicate = #Predicate { ids.contains($0.id) } }
        request.fetchLimit = limit
        return try context.fetch(request)
    }

    func entries(_ query: SpottingSearch = SpottingSearch(), ids: [UUID]? = nil, limit: Int? = nil) async throws -> [SpottingEntry] {
        try await Task.detached {
            let context = ModelContext(container)
            var seen = Set<UUID>()
            var result = [SpottingEntry]()
            for row in try Self.records(context, ids: ids, limit: limit) where seen.insert(row.id).inserted {
                let entry = row.summary
                if query.matches(entry) { result.append(entry) }
            }
            if let ids {
                let lookup = Dictionary(uniqueKeysWithValues: result.map { ($0.id, $0) })
                return ids.compactMap { lookup[$0] }
            }
            return result
        }.value
    }

    /// Process photos in short-lived contexts, preserving newest-first order.
    /// Never retain full-size photos for an entire result set.
    func withPhotos(_ query: SpottingSearch, id: UUID? = nil, index: Int? = nil,
                    limit: Int? = nil, previewCount: Int = 4, original: Bool = false) async throws -> [SpottingEntry] {
        let rows = try await entries(query, ids: id.map { [$0] })
        return try await Task.detached {
            var result: [SpottingEntry] = []
            for start in stride(from: 0, to: rows.count, by: 16) {
                let ids = rows[start..<min(start + 16, rows.count)].map(\.id)
                let context = ModelContext(container)
                var seen = Set<UUID>()
                for record in try Self.records(context, ids: ids) where seen.insert(record.id).inserted {
                    var row = record.summary
                    try Task.checkCancellation()
                    let photo: Data? = autoreleasepool {
                        let photos = record.attachments
                        if let index {
                            guard index >= 0, let photo = photos.first(where: { $0.index == index }),
                                  !photo.data.isEmpty else { return nil }
                            return photo.data
                        }
                        for photo in photos where !photo.data.isEmpty {
                            if original || result.count >= previewCount {
                                guard let source = CGImageSourceCreateWithData(photo.data as CFData, nil),
                                      CGImageSourceGetCount(source) > 0 else { continue }
                                return original ? photo.data : Data()
                            }
                            if let preview = SpottingStore.thumbnail(photo.data, pixels: 400)?.jpegData(compressionQuality: 0.8) {
                                return preview
                            }
                        }
                        return nil
                    }
                    guard let photo else { continue }
                    if !photo.isEmpty { row.photos = [photo] }
                    result.append(row)
                    if result.count == limit { return result }
                }
            }
            return result
        }.value
    }
}
