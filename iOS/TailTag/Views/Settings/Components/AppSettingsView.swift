import SwiftUI

struct AppSettingsView: View {
    @EnvironmentObject var appSettings: AppSettings
    @EnvironmentObject var spottingStore: SpottingStore
    @State private var confirmRecovery = false
    @State private var showResetConfirmation = false
    
    @State private var errorMessage: String?

    var body: some View {
        Section("App") {
            if spottingStore.canRecover {
                Button("Recover Missing Spottings", systemImage: "clock.arrow.circlepath") {
                    confirmRecovery = true
                }
                .disabled(spottingStore.recovering)
                .alert("Check older libraries?", isPresented: $confirmRecovery) {
                    Button("Cancel", role: .cancel) {}
                    Button("Recover") { Task { await spottingStore.recoverMissing() } }
                } message: {
                    Text("Add missing records from earlier versions of TailTag. This may bring back intentionally deleted spottings. Existing entries won’t be replaced.")
                }
            }
            Link(destination: URL(string: "mailto:joshcumulus@proton.me?subject=TailTag%20App%20Support")!) {
                HStack {
                    Image(systemName: "envelope")
                        .foregroundColor(appSettings.accentColor)
                        .frame(width: 25)
                    Text("Need Help?")
                        .foregroundColor(.primary)
                    Spacer()
                    Image(systemName: "arrow.up.right")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            
            Button {
                appSettings.hasCompletedOnboarding = false
            } label: {
                HStack {
                    Image(systemName: "play.circle")
                        .foregroundColor(appSettings.accentColor)
                        .frame(width: 25)
                    Text("Replay Onboarding")
                        .foregroundColor(.primary)
                }
            }
            
            Button(role: .destructive) {
                showResetConfirmation = true
            } label: {
                HStack {
                    Image(systemName: "arrow.clockwise")
                        .foregroundColor(.red)
                        .frame(width: 25)
                    Text("Reset App")
                }
            }
            .alert("Reset All Settings", isPresented: $showResetConfirmation) {
                Button("Cancel", role: .cancel) { }
                Button("Reset", role: .destructive) {
                    resetAppSettings()
                }
            } message: {
                Text("This clears the current library, including synced spottings if iCloud is enabled, and resets settings. Older on-device recovery files will remain.")
            }
        }
        .libraryAlert($errorMessage)
    }
    
    private func resetAppSettings() {
        do { try spottingStore.clearAllEntries() }
        catch {
            errorMessage = error.localizedDescription
            return
        }
        appSettings.accentColor = .blue
        appSettings.colorScheme = nil
        appSettings.currentAppIcon = nil
        appSettings.hasCompletedOnboarding = false
    }
}

#Preview {
    List {
        AppSettingsView()
            .environmentObject(AppSettings())
            .environmentObject(SpottingStore())
    }
}
