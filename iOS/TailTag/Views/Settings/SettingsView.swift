import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        NavigationStack {
            List {
                AppearanceSettingsView(settings: settings)
                iCloudSyncSettingsView()
                AboutSettingsView()
                AppSettingsView()
            }
            .safeAreaInset(edge: .top, spacing: 0) { LibraryActivityBanner() }
            .navigationTitle("Settings")
        }
    }
}
