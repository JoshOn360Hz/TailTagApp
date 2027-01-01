import SwiftUI

struct SearchView: View {
    @EnvironmentObject private var store: SpottingStore
    @Binding var searchText: String
    @State private var sort: SortOption = .dateNewest
    @State private var adding = false

    var body: some View {
        NavigationStack {
            ScrollView {
                LibraryActivityBanner()
                if store.entries.isEmpty {
                    ContentUnavailableView {
                        Label("Nothing to search yet", systemImage: "magnifyingglass")
                    } description: {
                        Text("Add a spotting to look up tail numbers, airlines, places and dates.")
                    } actions: {
                        Button("Add Spotting") { adding = true }.primaryAction()
                    }
                } else {
                    results
                }
            }
            .defaultScrollAnchor(store.entries.isEmpty ? .center : .top, for: .alignment)
            .scrollDismissesKeyboard(.interactively)
            .groupedPageBackground()
            .navigationTitle("Search")
            .searchable(text: $searchText, prompt: "Registration, airline, place, date")
            .searchSuggestions {
                if searchText.isEmpty && !store.entries.isEmpty {
                    ForEach(["Today", "This week", "This month", "Last month", "This year"], id: \.self) { term in
                        Label(term, systemImage: "calendar").searchCompletion(term)
                    }
                }
            }
            .autocorrectionDisabled()
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    SortMenu(selection: $sort)
                }
            }
            .sheet(isPresented: $adding) { SpottingEditor() }
        }
    }

    @ViewBuilder private var results: some View {
        let matches = store.filteredAndSortedEntries(searchText: searchText, sortOption: sort)
        if matches.isEmpty {
            ContentUnavailableView.search(text: searchText)
                .padding(.top, 36)
            Button("Clear Search") { searchText = "" }.buttonStyle(.bordered)
        } else {
            LazyVStack(alignment: .leading, spacing: 10) {
                if !searchText.isEmpty {
                    HStack {
                        Text("Results for “\(searchText)”").font(.headline)
                        Spacer()
                        Text(matches.count, format: .number).font(.caption.weight(.semibold))
                    }
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 8)
                }
                ForEach(matches) { entry in
                    SpottingCardView(entry: entry, compact: true)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
    }
}
