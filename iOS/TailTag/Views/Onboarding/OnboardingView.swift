import SwiftUI

struct OnboardingView: View {
    @EnvironmentObject private var settings: AppSettings
    @State private var syncEnabled: Bool
    let requiresRestart: Bool
    let onFinish: (Bool) -> Void

    init(syncEnabled: Bool, requiresRestart: Bool, onFinish: @escaping (Bool) -> Void) {
        _syncEnabled = State(initialValue: syncEnabled)
        self.requiresRestart = requiresRestart
        self.onFinish = onFinish
    }

    var body: some View {
        NavigationStack {
            adaptivePage { compact in
                VStack(spacing: 0) {
                    IconPreview(name: nil, size: compact ? 96 : 120)
                        .shadow(color: .black.opacity(0.12), radius: 12, y: 6)
                        .padding(.bottom, compact ? 18 : 26)
                    Text("TailTag")
                        .font(.system(.largeTitle, design: .rounded, weight: .bold))
                        .scaleEffect(1.22)
                        .padding(.bottom, 10)
                        .accessibilityAddTraits(.isHeader)
                    Text("Your aircraft spotting logbook")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    VStack(alignment: .leading, spacing: compact ? 16 : 23) {
                        feature("photo.stack", "Log a sighting", "Tap + to save photos, the location and your notes.")
                        feature("text.viewfinder", "Read details from photos", "TailTag can suggest a registration, airline and date on your device.")
                        feature("magnifyingglass", "Find an aircraft again", "Search by tail number or combine places, airlines and dates.")
                    }
                    .padding(.top, compact ? 24 : 38)
                }
                .frame(maxWidth: 440)
                .padding(.horizontal, 26)
                .padding(.vertical, compact ? 14 : 26)
                .frame(maxWidth: .infinity)
            }
            .background {
                LinearGradient(colors: [settings.accentColor.opacity(0.16), .clear],
                               startPoint: .top, endPoint: .center)
                    .ignoresSafeArea()
            }
            .safeAreaInset(edge: .bottom) {
                NavigationLink { appearance } label: {
                    Text("Get Started").frame(maxWidth: .infinity)
                }
                .primaryAction()
                .frame(maxWidth: 480)
                .padding(24)
            }
        }
    }

    // Keep the regular layout when it fits, with scrolling available for larger text.
    private func adaptivePage<Content: View>(@ViewBuilder content: (Bool) -> Content) -> some View {
        ViewThatFits(in: .vertical) {
            content(false)
            ScrollView {
                content(true)
            }
            .scrollBounceBehavior(.basedOnSize)
            .defaultScrollAnchor(.center, for: .alignment)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func feature(_ symbol: String, _ title: String, _ text: String) -> some View {
        HStack(spacing: 18) {
            Image(systemName: symbol)
                .font(.title2.weight(.medium))
                .foregroundStyle(settings.accentColor)
                .frame(width: 32)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(text).font(.subheadline).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var appearance: some View {
        List {
            AppearanceSettingsView(settings: settings)
        }
        .navigationTitle("Make TailTag yours")
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom) {
            NavigationLink { sync } label: {
                Text("Continue").frame(maxWidth: .infinity)
            }
            .primaryAction()
            .frame(maxWidth: 480)
            .padding([.horizontal, .bottom], 24)
            .padding(.top, 8)
        }
    }

    private var sync: some View {
        adaptivePage { compact in
            let diameter: CGFloat = compact ? 128 : 174
            VStack(spacing: compact ? 14 : 20) {
                HeadingDial(symbol: "icloud.fill").frame(width: diameter, height: diameter)
                    .padding(.bottom, compact ? 4 : 12)
                Text("Sync with iCloud")
                    .font(.largeTitle.bold())
                    .multilineTextAlignment(.center)
                Text("Keep photos, notes and spottings up to date on devices signed in to the same Apple Account.")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                VStack(alignment: .leading, spacing: 14) {
                    Toggle("iCloud Sync", isOn: $syncEnabled)
                        .font(.headline)
                        .accessibilityIdentifier("onboarding.sync")
                    Divider()
                    Text(syncEnabled
                         ? "TailTag saves on this device first. Changes sync when iCloud is available."
                         : "Your logbook stays on this device. You can turn on sync later in Settings.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    if requiresRestart && syncEnabled != settings.iCloudSyncEnabled {
                        Text("Restart TailTag after onboarding to apply this change.")
                            .font(.footnote)
                    }
                }
                .padding(20)
                .logbookPanel()
                .padding(.top, compact ? 4 : 12)
            }
            .frame(maxWidth: 440)
            .padding(.horizontal, 24)
            .padding(.vertical, compact ? 12 : 24)
            .frame(maxWidth: .infinity)
        }
        .groupedPageBackground()
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            Button { onFinish(syncEnabled) } label: {
                Text("Open TailTag").frame(maxWidth: .infinity)
            }
            .primaryAction()
            .frame(maxWidth: 480)
            .padding(24)
        }
    }
}

#Preview {
    OnboardingView(syncEnabled: false, requiresRestart: false) { _ in }
        .environmentObject(AppSettings())
}
