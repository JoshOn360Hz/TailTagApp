import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var appSettings: AppSettings

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                LibraryHeader(title: "Settings")
                List {
                    AppearanceSettingsView(settings: appSettings)
                    AppSettingsView()
                    iCloudSyncSettingsView()
                    AboutSettingsView()
                }
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Settings")
            .toolbar(.hidden, for: .navigationBar)
        }
    }
}
