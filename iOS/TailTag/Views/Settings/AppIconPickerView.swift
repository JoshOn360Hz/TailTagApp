import SwiftUI

struct AppIconPickerView: View {
    @EnvironmentObject private var settings: AppSettings
    @State private var errorMessage: String?
    @State private var changing = false

    static let options: [(name: String, filename: String?)] = [
        ("Default", nil),
        ("Dark Blue", "icon-dark-blue"),
        ("Dark Green", "icon-dark-green"),
        ("Dark Mint", "icon-dark-mint"),
        ("Dark Orange", "icon-dark-orange"),
        ("Dark Purple", "icon-dark-purple"),
        ("Dark Red", "icon-dark-red"),
        ("Light Green", "icon-light-green"),
        ("Light Mint", "icon-light-mint"),
        ("Light Orange", "icon-light-orange"),
        ("Light Purple", "icon-light-purple"),
        ("Light Red", "icon-light-red")
    ]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 94), spacing: 8)], spacing: 24) {
                ForEach(Self.options, id: \.filename) { option in
                    Button { selectIcon(option.filename) } label: {
                        IconOptionView(option: option, isSelected: option.filename == settings.currentAppIcon)
                    }
                    .buttonStyle(.plain)
                    .disabled(changing)
                }
            }
            .padding(20)
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity)
        }
        .groupedPageBackground()
        .navigationTitle("App Icon")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { settings.currentAppIcon = UIApplication.shared.alternateIconName }
        .alert("Couldn’t Change Icon", isPresented: Binding(
            get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func selectIcon(_ name: String?) {
        guard settings.currentAppIcon != name else { return }
        guard UIApplication.shared.supportsAlternateIcons else {
            errorMessage = "Alternate icons are unavailable on this device."
            return
        }
        changing = true
        Task {
            defer { changing = false }
            do {
                try await UIApplication.shared.setAlternateIconName(name)
                settings.currentAppIcon = name
            } catch { errorMessage = error.localizedDescription }
        }
    }
}
