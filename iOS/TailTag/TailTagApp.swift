import CoreSpotlight
import SwiftUI
import SwiftData

@main
struct TailTagApp: App {
    @StateObject private var spottingStore = SpottingStore()
    @StateObject private var appSettings = AppSettings()
    @StateObject private var intentRouter = TailTagIntentRouter.shared

    @State private var browsingPartialLibrary = false

    var body: some Scene {
        WindowGroup {
            ZStack { libraryContent }
                .onContinueUserActivity(CSSearchableItemActionType) { activity in
                    if let id = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String {
                        TailTagIntentRouter.requestSpottingOpen(for: id)
                    }
                }
                .task(id: appSettings.hasCompletedOnboarding) {
                    if appSettings.hasCompletedOnboarding { await spottingStore.start() }
                }
        }
    }

    @ViewBuilder
    private var libraryContent: some View {
        if !appSettings.hasCompletedOnboarding {
            OnboardingView(syncEnabled: appSettings.iCloudSyncEnabled, requiresRestart: spottingStore.ready) { sync in
                let changed = sync != appSettings.iCloudSyncEnabled
                appSettings.finishOnboarding(sync: sync)
                if changed && spottingStore.ready {
                    spottingStore.message = "Close TailTag completely and reopen it to apply your iCloud preference."
                }
            }
            .environmentObject(appSettings)
        } else if let error = spottingStore.startupError {
            ContentUnavailableView {
                Label("Couldn’t open your library", systemImage: "externaldrive.badge.exclamationmark")
            } description: {
                Text("\(error)\n\nKeep TailTag installed. Check available storage and try again. Your original library has not been deleted.")
            } actions: {
                Button("Try Again") { Task { await spottingStore.start() } }
                if !spottingStore.entries.isEmpty {
                    Button("View Available Spottings") { browsingPartialLibrary = true }
                }
                Link("Contact Support", destination: URL(string: "mailto:joshcumulus@proton.me")!)
            }
            .sheet(isPresented: $browsingPartialLibrary) {
                NavigationStack {
                    ScrollView {
                        LazyVStack {
                            ForEach(spottingStore.entries) { entry in
                                SpottingCardView(entry: entry)
                            }
                        }
                    }
                    .navigationTitle("Read-Only Library")
                    .toolbar {
                        Button("Done") { browsingPartialLibrary = false }
                    }
                }
                .environmentObject(spottingStore)
                .environmentObject(appSettings)
            }
        } else if spottingStore.ready, let library = spottingStore.library {
            ContentView()
                .modelContainer(library.container)
                .environmentObject(spottingStore)
                .environmentObject(appSettings)
                .environmentObject(intentRouter)
                .task {
                    TailTagSpotlightIndexer.shared.refresh(library.container)
                }
        } else {
            VStack(spacing: 0) {
                LibraryHeader(title: "TailTag")
                Spacer()
                if spottingStore.migrationProgress != nil {
                    VStack(spacing: 16) {
                        Image(systemName: "airplane.circle.fill")
                            .font(.system(size: 68))
                            .foregroundStyle(appSettings.accentColor)
                        Text("Preparing your spottings")
                            .font(.title2.bold())
                        Text("Your original logbook and photos will stay on this device.")
                            .foregroundStyle(.secondary)
                    }
                    .multilineTextAlignment(.center)
                    .padding(32)
                } else {
                    ProgressView("Opening your library…")
                }
                Spacer()
            }
            .frame(maxWidth: .infinity)
            .environmentObject(spottingStore)
            .environmentObject(appSettings)
        }
    }
}
