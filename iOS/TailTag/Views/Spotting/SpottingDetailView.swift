import AppIntents
import SwiftUI

struct SpottingDetailView: View {
    let entry: SpottingEntry
    @State private var loaded: SpottingEntry?
    private var current: SpottingEntry { loaded ?? entry }
    @EnvironmentObject var appSettings: AppSettings
    @EnvironmentObject var spottingStore: SpottingStore
    @Environment(\.dismiss) private var dismiss
    @State private var editing: SpottingEntry?
    @State private var showingDeleteAlert = false

    @State private var errorMessage: String?

    @State private var photoIndex = 0
    @State private var fullScreen = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if current.photos.isEmpty {
                        HeadingDial().frame(height: 144).frame(maxWidth: .infinity)
                            .overlay(alignment: .bottomTrailing) {
                                if loaded == nil { ProgressView() }
                            }
                    } else {
                        gallery
                            .aspectRatio(1.45, contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 22))
                            .overlay(alignment: .bottomTrailing) {
                                if current.photos.count > 1 {
                                    Text("\(photoIndex + 1) / \(current.photos.count)")
                                        .font(.caption.bold().monospacedDigit())
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(.black.opacity(0.6), in: Capsule())
                                        .padding(12)
                                        .allowsHitTesting(false)
                                }
                            }
                            .overlay(alignment: .topTrailing) {
                                Button("View Full Screen", systemImage: "arrow.up.left.and.arrow.down.right") {
                                    fullScreen = true
                                }
                                .labelStyle(.iconOnly)
                                .foregroundStyle(.white)
                                .frame(width: 44, height: 44)
                                .background(.black.opacity(0.55), in: Circle())
                                .padding(10)
                            }
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(current.airline).font(.title.bold())
                        if let type = current.aircraftType, !type.isEmpty {
                            Text(type).font(.title3).foregroundStyle(.secondary)
                        }
                    }
                    .textSelection(.enabled)

                    VStack(spacing: 14) {
                        detail("Location", icon: "mappin.and.ellipse", value: current.location)
                        Divider().padding(.leading, 40)
                        detail("Spotted", icon: "calendar", value: DateFormatter.spottingDetail.string(from: current.timestamp))
                    }
                    .padding(18)
                    .logbookPanel()
                    if let notes = current.notes, !notes.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Notes").font(.headline)
                            Text(notes).textSelection(.enabled)
                        }
                        .padding(.horizontal, 4)
                    }
                }
                .padding(20)
                .frame(maxWidth: 740)
                .frame(maxWidth: .infinity)
            }
            .groupedPageBackground()
            .centeredSheetTitle(Text(verbatim: current.registration))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Menu("Spotting Actions", systemImage: "ellipsis") {
                        Button("Edit", systemImage: "pencil") { editing = loaded }
                        Button("Copy Registration", systemImage: "doc.on.doc") {
                            UIPasteboard.general.string = current.registration
                        }
                        TrashButton(title: "Delete") { showingDeleteAlert = true }
                    }
                    .disabled(!spottingStore.ready || loaded == nil)
                }
            }
        }
        .fullScreenCover(isPresented: $fullScreen) {
            ZStack(alignment: .topTrailing) {
                Color.black.ignoresSafeArea()
                gallery.frame(maxWidth: .infinity, maxHeight: .infinity)
                Button("Close", systemImage: "xmark") { fullScreen = false }
                    .labelStyle(.iconOnly)
                    .frame(width: 44, height: 44)
                    .background(.regularMaterial, in: Circle())
                    .padding()
            }
            .tint(.white)
            .preferredColorScheme(.dark)
        }
        .onChange(of: current.photos.count) { _, count in
            photoIndex = min(photoIndex, max(0, count - 1))
            if count == 0 { fullScreen = false }
        }
        .libraryAlert($errorMessage)
        .task(id: spottingStore.revision) {
            do {
                let full = try await spottingStore.detail(for: entry.id)
                if !Task.isCancelled { loaded = full }
            } catch LibraryError.missingRecord {
                dismiss()
            } catch { errorMessage = error.localizedDescription }
        }
        .sheet(item: $editing) { original in
            SpottingEditor(spotting: original)
        }
        .alert("Delete Spotting", isPresented: $showingDeleteAlert) {
            Button("Cancel", role: .cancel) { }
            Button("Delete", role: .destructive) {
                do {
                    try spottingStore.deleteSpotting(current)
                    dismiss()
                } catch { errorMessage = error.localizedDescription }
            }
        } message: {
            Text("This will permanently delete this spotting. This action cannot be undone.")
        }
        .userActivity("com.Josh.TailTag.viewingSpotting", element: TailTagSpottingEntity(entry: entry)) { spottingEntity, activity in
            activity.title = "Viewing \(current.registration)"
            if #available(iOS 18.2, *) {
                activity.appEntityIdentifier = EntityIdentifier(for: spottingEntity)
            }
        }
    }

    private var gallery: some View {
        TabView(selection: $photoIndex) {
            ForEach(current.photos.indices, id: \.self) { index in
                if let image = UIImage(data: current.photos[index]) {
                    Image(uiImage: image)
                        .resizable()
                        .aspectRatio(contentMode: fullScreen ? .fit : .fill)
                        .containerRelativeFrame([.horizontal, .vertical])
                        .clipped()
                        .contentShape(Rectangle())
                        .onTapGesture { fullScreen.toggle() }
                        .accessibilityLabel("Photo \(index + 1) of \(current.photos.count)")
                        .tag(index)
                } else {
                    ContentUnavailableView("Photo unavailable", systemImage: "photo")
                        .tag(index)
                }
            }
        }
        .tabViewStyle(.page(indexDisplayMode: fullScreen && current.photos.count > 1 ? .always : .never))
        .indexViewStyle(.page(backgroundDisplayMode: .automatic))
    }

    private func detail(_ title: String, icon: String, value: String) -> some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: icon).foregroundStyle(appSettings.accentColor)
                .font(.title3).frame(width: 26)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.subheadline).foregroundStyle(.secondary)
                Text(value).font(.body.weight(.medium)).textSelection(.enabled)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }
}
