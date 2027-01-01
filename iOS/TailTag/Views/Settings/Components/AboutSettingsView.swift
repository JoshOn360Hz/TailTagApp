import SwiftUI

struct AboutSettingsView: View {
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        Section("About TailTag") {
            Button { settings.hasCompletedOnboarding = false } label: {
                SettingsRowView(icon: "play.fill", title: "Replay Onboarding", iconColor: .indigo)
            }
            .tint(.primary)
            link("Contact Support", icon: "envelope.fill", color: .blue,
                 url: "mailto:joshcumulus@proton.me?subject=TailTag%20App%20Support")
            link("TailTag Website", icon: "globe", color: .teal, url: "https://appsbyjosh.com/tailtag.html")
            LabeledContent {
                Text(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0")
            } label: {
                SettingsRowView(icon: "info", title: "Version", iconColor: .gray)
            }
        }
    }

    private func link(_ title: String, icon: String, color: Color, url: String) -> some View {
        Link(destination: URL(string: url)!) {
            HStack {
                SettingsRowView(icon: icon, title: title, iconColor: color)
                Spacer()
                Image(systemName: "arrow.up.right").font(.footnote.weight(.medium)).foregroundStyle(.secondary)
            }
        }
        .tint(.primary)
    }
}
