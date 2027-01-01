import SwiftUI

struct RecentView: View {
    @EnvironmentObject private var store: SpottingStore
    @State private var showingAddView = false
    @State private var sort: SortOption = .dateNewest

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    LibraryActivityBanner()
                    if store.entries.isEmpty {
                        EmptyStateView { showingAddView = true }
                    } else {
                        VStack(spacing: 16) {
                            HStack(alignment: .firstTextBaseline) {
                                Text("Aircraft")
                                    .font(.title2.weight(.medium))
                                    .accessibilityAddTraits(.isHeader)
                                Spacer()
                                Text(sort.rawValue)
                                    .font(.caption)
                                    .multilineTextAlignment(.trailing)
                            }
                            .foregroundStyle(.secondary)
                            SpottingGrid(entries: store.sortedEntries(by: sort))
                        }
                        .padding(.horizontal, 20)
                        .padding(.top, 8)
                        .padding(.bottom, 24)
                        .frame(maxWidth: 1120)
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .defaultScrollAnchor(store.entries.isEmpty ? .center : .top, for: .alignment)
            .groupedPageBackground()
            .navigationTitle("TailTag")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    SortMenu(selection: $sort)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Add Spotting", systemImage: "plus") { showingAddView = true }
                        .buttonStyle(.borderedProminent)
                }
            }
        }
        .sheet(isPresented: $showingAddView) { SpottingEditor() }
    }
}
