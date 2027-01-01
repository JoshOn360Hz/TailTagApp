import SwiftUI
import PhotosUI

struct SpottingEditor: View {
    @EnvironmentObject private var store: SpottingStore
    @Environment(\.dismiss) private var dismiss

    private let original: SpottingEntry?
    @State private var entry: SpottingEntry
    @State private var aircraftType: String
    @State private var notes: String
    @State private var selection: [PhotosPickerItem] = []
    @State private var importing = false
    @State private var detectedRegistration: String?
    @State private var detectedAirline: String?
    @State private var photoDate: Date?
    @State private var showingDeleteAlert = false
    @State private var errorMessage: String?

    init(spotting: SpottingEntry? = nil, draft: SpottingDraft = SpottingDraft()) {
        original = spotting
        _entry = State(initialValue: spotting ?? SpottingEntry(
            photos: [], registration: draft.registration?.uppercased() ?? "",
            airline: draft.airline ?? "", location: draft.location ?? ""
        ))
        _aircraftType = State(initialValue: spotting?.aircraftType ?? draft.aircraftType ?? "")
        _notes = State(initialValue: spotting?.notes ?? "")
    }

    private var canSave: Bool {
        !importing && (original != nil || !entry.photos.isEmpty) &&
        [entry.registration, entry.airline, entry.location].allSatisfy {
            !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SpottingPhotos(photos: $entry.photos, selection: $selection,
                                   importing: importing, editing: original != nil)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                } footer: {
                    if entry.photos.isEmpty {
                        
                    }
                }

                Section("Aircraft") {
                    field("Registration", icon: "number", hint: "G-XWBA", text: $entry.registration,
                          detected: entry.registration == detectedRegistration)
                        .textInputAutocapitalization(.characters)
                    field("Airline", icon: "building.2", hint: "British Airways", text: $entry.airline,
                          detected: entry.airline == detectedAirline)
                    field("Aircraft type", icon: "airplane", hint: "Optional", text: $aircraftType)
                }
                .autocorrectionDisabled()

                Section("Sighting") {
                    field("Location", icon: "mappin.and.ellipse", hint: "EGLL or Heathrow", text: $entry.location)
                        .autocorrectionDisabled()
                    VStack(alignment: .leading, spacing: 6) {
                        DatePicker("Spotted", selection: $entry.timestamp, displayedComponents: [.date, .hourAndMinute])
                        if entry.timestamp == photoDate { detectionLabel }
                    }
                }

                Section("Notes") {
                    TextField("Add a note (optional)", text: $notes, axis: .vertical)
                        .lineLimit(3...8)
                }

                if let original {
                    Section {
                        TrashButton(title: "Delete Spotting") {
                            showingDeleteAlert = true
                        }
                        .alert("Delete Spotting?", isPresented: $showingDeleteAlert) {
                            Button("Cancel", role: .cancel) {}
                            Button("Delete", role: .destructive) {
                                do {
                                    try store.deleteSpotting(original)
                                    dismiss()
                                } catch { errorMessage = error.localizedDescription }
                            }
                        } message: {
                            Text("This permanently deletes the spotting and its photos from your logbook.")
                        }
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .centeredSheetTitle(original == nil ? Text("New Spotting") : Text("Edit Spotting"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(!canSave)
                }
            }
        }
        .libraryAlert($errorMessage)
        .task(id: selection) {
            guard !selection.isEmpty else { return }
            importing = true
            defer { importing = false; selection = [] }
            await importPhotos(selection)
        }
    }

    private func field(_ title: String, icon: String, hint: String, text: Binding<String>,
                       detected: Bool = false) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(.tint)
                .frame(width: 24).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField(title, text: text, prompt: Text(hint))
                if detected { detectionLabel }
            }
        }
        .padding(.vertical, 2)
    }

    private var detectionLabel: some View {
        Label("From photo", systemImage: "text.viewfinder")
            .font(.caption).foregroundStyle(.secondary)
    }

    private func save() {
        guard canSave else { return }
        func trim(_ value: String) -> String { value.trimmingCharacters(in: .whitespacesAndNewlines) }
        var edited = entry
        edited.registration = trim(entry.registration)
        edited.airline = trim(entry.airline)
        edited.location = trim(entry.location)
        edited.aircraftType = trim(aircraftType).isEmpty ? nil : trim(aircraftType)
        edited.notes = trim(notes).isEmpty ? nil : trim(notes)

        do {
            if let original {
                try store.updateSpotting(edited, original: original)
            } else {
                try store.addEntry(edited)
            }
            dismiss()
        } catch { errorMessage = error.localizedDescription }
    }

    private func importPhotos(_ items: [PhotosPickerItem]) async {
        var failed = false
        for item in items {
            guard !Task.isCancelled else { return }
            guard let data = try? await item.loadTransferable(type: Data.self), !data.isEmpty else {
                failed = true
                continue
            }
            let compressed = SpottingStore.compressImageData(data)
            entry.photos.append(compressed)
            guard entry.photos.count == 1 else { continue }
            if let date = PhotoMetadataExtractor.extractDateFromPhoto(data) {
                photoDate = date
                entry.timestamp = date
            }
            guard let image = UIImage(data: compressed) else { continue }
            let result = await withCheckedContinuation { continuation in
                AircraftTextDetector().detectAircraftInfo(in: image) {
                    continuation.resume(returning: $0)
                }
            }
            guard !Task.isCancelled, result.confidence > 0.6 else { continue }
            if let registration = result.registration,
               entry.registration.isEmpty || entry.registration == original?.registration {
                detectedRegistration = registration
                entry.registration = registration
            }
            if let airline = result.airline, entry.airline.isEmpty || entry.airline == original?.airline {
                detectedAirline = airline
                entry.airline = airline
            }
        }
        if failed { errorMessage = "Some photos couldn’t be loaded. Please try selecting them again." }
    }
}
