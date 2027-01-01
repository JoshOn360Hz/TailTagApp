import SwiftUI

struct SpottingGrid: View {
    let entries: [SpottingEntry]

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 315), spacing: 18)], spacing: 18) {
            ForEach(entries) { entry in
                SpottingCardView(entry: entry)
            }
        }
    }
}

struct SpottingCardView: View {
    let entry: SpottingEntry
    var compact = false

    @EnvironmentObject private var store: SpottingStore
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var thumbnail: UIImage?
    @State private var count = 0
    @State private var showingDetail = false

    var body: some View {
        Button { showingDetail = true } label: {
            if compact && !textSize.isAccessibilitySize {
                HStack(spacing: 14) {
                    photo.frame(width: 86, height: 80)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(entry.registration).font(.headline)
                        Text(entry.airline).font(.subheadline)
                        Text("\(entry.location) · \(entry.timestamp.formatted(date: .abbreviated, time: .omitted))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.right")
                        .font(.caption.bold()).foregroundStyle(.tertiary)
                }
                .padding(10)
                .padding(.trailing, 4)
                .logbookPanel()
            } else {
                VStack(spacing: 0) {
                    photo.aspectRatio(1.85, contentMode: .fit)
                        .overlay(alignment: .topTrailing) {
                            if count > 1 {
                                Label("\(count)", systemImage: "photo.stack")
                                    .font(.caption.bold())
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(.black.opacity(0.6), in: Capsule())
                                    .padding(12)
                                    .accessibilityLabel("\(count) photos")
                            }
                        }
                    VStack(alignment: .leading, spacing: 7) {
                        AircraftTitle(entry: entry)
                        Divider().padding(.vertical, 4)
                        ViewThatFits(in: .horizontal) {
                            HStack {
                                place.lineLimit(1)
                                Spacer(minLength: 8)
                                date.fixedSize()
                            }
                            VStack(alignment: .leading) { place; date }
                        }
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    }
                    .padding(16)
                }
                .logbookPanel()
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .task(id: store.revision) {
            let preview = await store.preview(for: entry.id)
            guard !Task.isCancelled else { return }
            (thumbnail, count) = preview
        }
        .onDisappear { thumbnail = nil }
        .sheet(isPresented: $showingDetail) { SpottingDetailView(entry: entry) }
    }

    private var photo: some View {
        Color(.tertiarySystemGroupedBackground)
            .overlay {
                if let thumbnail {
                    Image(uiImage: thumbnail).resizable().scaledToFill()
                } else {
                    HeadingDial().padding(10)
                }
            }
            .clipped()
    }

    private var place: some View { Label(entry.location, systemImage: "mappin") }
    private var date: some View { Text(entry.timestamp, format: .dateTime.day().month().year()) }
}

private struct AircraftTitle: View {
    let entry: SpottingEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) {
                    registration.fixedSize()
                    Spacer(minLength: 10)
                    type.fixedSize()
                }
                VStack(alignment: .leading, spacing: 4) { registration; type }
            }
            Text(entry.airline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var registration: some View {
        Text(entry.registration)
            .font(.title2.bold())
            .fontDesign(.rounded)
    }

    @ViewBuilder private var type: some View {
        if let aircraft = entry.aircraftType, !aircraft.isEmpty {
            Text(aircraft)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
        }
    }
}
