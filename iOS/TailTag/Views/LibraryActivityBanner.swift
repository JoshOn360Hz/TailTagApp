import CoreData
import SwiftUI

enum LibraryActivity: Equatable {
    case migrating(SpottingMigrator.Progress)
    case recovering(SpottingMigrator.Progress?)
    case connecting
    case downloading
    case uploading
    case syncing
    case syncProblem

    static func current(progress: SpottingMigrator.Progress?, recovering: Bool,
                        usesCloud: Bool, sync: SyncActivity) -> Self? {
        if recovering { return .recovering(progress) }
        if let progress { return .migrating(progress) }
        guard usesCloud else { return nil }
        let active = sync.busy
        if active.contains(.import) && active.contains(.export) { return .syncing }
        if active.contains(.import) { return .downloading }
        if active.contains(.export) { return .uploading }
        if active.contains(.setup) { return .connecting }
        return sync.errors.isEmpty ? nil : .syncProblem
    }

    var title: String {
        switch self {
        case .migrating, .recovering: "Migrating spottings"
        case .connecting: "Connecting to iCloud"
        case .downloading, .uploading, .syncing: "Syncing with iCloud"
        case .syncProblem: "iCloud couldn’t finish syncing"
        }
    }

    var detail: String {
        switch self {
        case .migrating(let progress), .recovering(.some(let progress)):
            "\(progress.source) · \(progress.checked.formatted()) of \(progress.total.formatted()) checked"
        case .recovering(nil): "Looking for earlier libraries…"
        case .connecting: "Setting up your logbook…"
        case .downloading: "Downloading changes…"
        case .uploading: "Uploading changes…"
        case .syncing: "Uploading and downloading changes…"
        case .syncProblem: "See iCloud Sync in Settings for details."
        }
    }

    var symbol: String {
        switch self {
        case .migrating: "books.vertical.fill"
        case .recovering: "clock.arrow.circlepath"
        case .downloading: "icloud.and.arrow.down.fill"
        case .uploading: "icloud.and.arrow.up.fill"
        case .connecting, .syncing: "icloud.fill"
        case .syncProblem: "exclamationmark.icloud.fill"
        }
    }

    var progress: SpottingMigrator.Progress? {
        switch self {
        case .migrating(let value), .recovering(.some(let value)): value
        default: nil
        }
    }
}

// Keep the title and activity together. Otherwise iOS can collapse a
// navigation title when the banner moves the scroll view below the bar.
struct LibraryHeader: View {
    let title: LocalizedStringKey

    var body: some View {
        VStack(spacing: 0) {
            Text(title)
                .font(.largeTitle.bold())
                .accessibilityAddTraits(.isHeader)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.top, 12)
            LibraryActivityBanner()
        }
    }
}

private struct LibraryActivityBanner: View {
    @EnvironmentObject private var store: SpottingStore
    @EnvironmentObject private var settings: AppSettings

    private var activity: LibraryActivity? {
        .current(progress: store.migrationProgress, recovering: store.recovering,
                 usesCloud: store.library?.usesCloud == true, sync: store.sync)
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var visible = false

    var body: some View {
        VStack(spacing: 0) {
            if let activity, visible {
                banner(activity)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                    .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: visible)
        // Debounce quick sync events without restarting the timer on each batch.
        .task(id: activity != nil) {
            visible = false
            guard activity != nil else { return }
            do {
                try await Task.sleep(for: .milliseconds(350))
                visible = true
            } catch { return }
        }
        .onChange(of: activity == .syncProblem) { _, failed in
            if !failed && activity != nil { visible = true }
        }
    }

    private func banner(_ activity: LibraryActivity) -> some View {
        let tint = activity == .syncProblem ? Color.orange : settings.accentColor
        return HStack(spacing: 12) {
            Image(systemName: activity.symbol)
                .font(.title3.weight(.medium))
                .foregroundStyle(tint)
                .frame(width: 40, height: 40)
                .background(tint.opacity(0.12), in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(activity.title)
                    .font(.subheadline.weight(.semibold))
                Text(activity.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                if let progress = activity.progress {
                    ProgressView(value: Double(progress.checked), total: Double(progress.total))
                        .tint(tint)
                        .accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            if activity == .syncProblem {
                Button { visible = false } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Dismiss sync message")
            } else if activity.progress == nil {
                ProgressView().tint(tint).accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(.primary.opacity(0.08)))
        .shadow(color: .black.opacity(0.07), radius: 6, y: 3)
        .frame(maxWidth: 560)
        .accessibilityIdentifier("library.activity")
    }
}
