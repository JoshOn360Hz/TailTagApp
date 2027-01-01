import CoreData
import CloudKit
import SwiftUI

struct iCloudSyncSettingsView: View {
    @EnvironmentObject var appSettings: AppSettings
    @EnvironmentObject var store: SpottingStore
    @Environment(\.scenePhase) private var phase
    @State private var showRestartAlert = false
    @State private var accountMessage: String?

    var body: some View {
        Section {
            Toggle(isOn: $appSettings.iCloudSyncEnabled) {
                SettingsRowView(icon: "icloud.fill", title: "iCloud Sync", iconColor: .blue)
            }
            .onChange(of: appSettings.iCloudSyncEnabled) { showRestartAlert = true }

            if let library = store.library {
                if library.usesCloud {
                    if let accountMessage {
                        Label(accountMessage, systemImage: "icloud.slash")
                    }
                    if let problem = store.sync.errors[.setup] {
                        Label(problem, systemImage: "exclamationmark.icloud")
                    }
                    activity("Last download", date: store.sync.lastImport, error: store.sync.errors[.import])
                    activity("Last upload", date: store.sync.lastExport, error: store.sync.errors[.export])
                } else if let failure = library.fallbackReason {
                    Label("Saved on this device only. iCloud couldn’t start. \(failure)", systemImage: "icloud.slash")
                        .foregroundStyle(.orange)
                }
                if library.usesCloud != appSettings.iCloudSyncEnabled {
                    Text("Restart TailTag to apply your iCloud preference.")
                }
            }
        } header: {
            Text("Library")
        } footer: {
            if store.library?.usesCloud == true {
                Text("Times show successful syncs since opening TailTag. Changes may take time to appear on other devices.")
            } else {
                Text("Sync your logbook and photos across devices using the same Apple Account. Your library stays on this device.")
            }
        }
        .alert("Restart Required", isPresented: $showRestartAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Close TailTag completely and reopen it to apply this change.")
        }
        .task(id: phase) {
            guard phase == .active, store.library?.usesCloud == true else { return }
            do {
                switch try await CKContainer(identifier: PersistenceController.cloudID).accountStatus() {
                case .available: accountMessage = nil
                case .noAccount: accountMessage = "Sign in to iCloud in Settings."
                case .restricted: accountMessage = "iCloud access is restricted."
                default: accountMessage = "iCloud is currently unavailable."
                }
            } catch { accountMessage = error.localizedDescription }
        }
    }

    private func activity(_ label: String, date: Date?, error: String?) -> some View {
        VStack(alignment: .leading) {
            LabeledContent(label, value: date?.formatted(date: .abbreviated, time: .shortened) ?? "None yet")
            if let error {
                Label(error, systemImage: "exclamationmark.icloud")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
    }
}
