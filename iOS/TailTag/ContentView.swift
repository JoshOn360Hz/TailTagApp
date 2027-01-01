import SwiftUI

enum TailTagTab {
    case recent
    case search
    case settings
}

struct ContentView: View {
    @EnvironmentObject var spottingStore: SpottingStore
    @EnvironmentObject var appSettings: AppSettings
    @EnvironmentObject var intentRouter: TailTagIntentRouter
    @State private var selectedTab: TailTagTab = .recent
    @State private var searchText = ""
    @State private var selectedSpotting: SpottingEntry?
    @State private var draft: SpottingDraft?

    var body: some View {
        mainAppView
            .libraryAlert($spottingStore.message)
            .task(id: intentRouter.request) { await handleRequest() }
            .onChange(of: spottingStore.revision) { openSpottingIfAvailable() }
            .sheet(item: $selectedSpotting) { spotting in
                SpottingDetailView(entry: spotting)
                    .environmentObject(spottingStore)
                    .environmentObject(appSettings)
            }
            .sheet(item: $draft) { draft in
                AddSpottingView(draft: draft)
                    .environmentObject(spottingStore)
                    .environmentObject(appSettings)
            }
    }

    private var mainAppView: AnyView {
        if #available(iOS 26.0, *) {
            return AnyView(TabView(selection: $selectedTab) {
                Tab("Recent", systemImage: "clock", value: TailTagTab.recent) {
                    RecentView()
                        .environmentObject(spottingStore)
                        .environmentObject(appSettings)
                }

                Tab("Search", systemImage: "magnifyingglass", value: TailTagTab.search, role: .search) {
                    SearchView(searchText: $searchText)
                        .environmentObject(spottingStore)
                        .environmentObject(appSettings)
                }

                Tab("Settings", systemImage: "gearshape", value: TailTagTab.settings) {
                    SettingsView()
                        .environmentObject(spottingStore)
                        .environmentObject(appSettings)
                }
            }
            .accentColor(appSettings.accentColor)
            .preferredColorScheme(appSettings.colorScheme)
            .tabViewStyle(.tabBarOnly)
            .tabViewSearchActivation(.searchTabSelection)
            )

        } else {
            return AnyView(TabView(selection: $selectedTab) {
                Tab("Recent", systemImage: "clock", value: TailTagTab.recent) {
                    RecentView()
                        .environmentObject(spottingStore)
                        .environmentObject(appSettings)
                }

                Tab("Search", systemImage: "magnifyingglass", value: TailTagTab.search) {
                    SearchView(searchText: $searchText)
                        .environmentObject(spottingStore)
                        .environmentObject(appSettings)
                }

                Tab("Settings", systemImage: "gearshape", value: TailTagTab.settings) {
                    SettingsView()
                        .environmentObject(spottingStore)
                        .environmentObject(appSettings)
                }
            }
            .accentColor(appSettings.accentColor)
            .preferredColorScheme(appSettings.colorScheme)
            .tabViewStyle(.tabBarOnly)
            )
        }
    }

    private func handleRequest() async {
        switch intentRouter.request {
        case let .search(text):
            searchText = text
            selectedTab = .search
        case let .open(id):
            openSpottingIfAvailable()
            guard intentRouter.request == .open(id) else { return }
            try? await Task.sleep(for: .seconds(15))
            guard !Task.isCancelled, intentRouter.request == .open(id) else { return }
            spottingStore.message = "This spotting isn’t on this device. It may have been deleted or may still be syncing."
        case let .add(prefill):
            selectedTab = .recent
            draft = prefill
        case nil:
            return
        }
        intentRouter.request = nil
    }

    private func openSpottingIfAvailable() {
        guard case let .open(id) = intentRouter.request,
              let spotting = spottingStore.entries.first(where: { $0.id == id }) else { return }
        selectedTab = .recent
        selectedSpotting = spotting
        intentRouter.request = nil
    }
}

extension View {
    func libraryAlert(_ message: Binding<String?>) -> some View {
        alert("TailTag Library", isPresented: Binding(
            get: { message.wrappedValue != nil },
            set: { if !$0 { message.wrappedValue = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(message.wrappedValue ?? "")
        }
    }
}
