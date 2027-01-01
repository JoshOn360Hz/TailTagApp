import SwiftUI

struct AppearanceSettingsView: View {
    @ObservedObject var settings: AppSettings

    var body: some View {
        Section("Appearance") {
            AccentColorPickerView(settings: settings)
            SettingsColorSchemePickerView(settings: settings)
            NavigationLink {
                AppIconPickerView()
            } label: {
                HStack(spacing: 12) {
                    IconPreview(name: settings.currentAppIcon, size: 38)
                    Text("App Icon")
                    Spacer()
                    Text(AppIconPickerView.options.first { $0.filename == settings.currentAppIcon }?.name ?? "Default")
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 3)
            }
        }
    }
}
