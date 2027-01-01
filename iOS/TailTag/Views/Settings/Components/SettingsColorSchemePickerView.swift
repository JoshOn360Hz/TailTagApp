import SwiftUI

struct SettingsColorSchemePickerView: View {
    @ObservedObject var settings: AppSettings
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var indicator

    var body: some View {
        if textSize.isAccessibilitySize {
            Picker("Color Scheme", selection: $settings.colorScheme) {
                ForEach(AppColorScheme.allCases) { scheme in
                    Text(scheme.displayName).tag(scheme.colorScheme)
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 10) {
                Text("Color Scheme")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)

                HStack(spacing: 0) {
                    ForEach(AppColorScheme.allCases) { scheme in
                        let selected = settings.colorScheme == scheme.colorScheme
                        Button {
                            settings.colorScheme = scheme.colorScheme
                        } label: {
                            VStack(spacing: 8) {
                                Image(systemName: scheme.icon)
                                    .symbolVariant(.fill)
                                    .font(.system(size: 22))
                                    .foregroundStyle(selected ? Color.white : .secondary)
                                    .accessibilityHidden(true)
                                Text(scheme.displayName)
                                    .font(.caption.weight(selected ? .semibold : .regular))
                                    .foregroundStyle(selected ? Color.white : .primary)
                            }
                            .frame(maxWidth: .infinity, minHeight: 80)
                            .contentShape(Rectangle())
                            .background {
                                if selected {
                                    RoundedRectangle(cornerRadius: 10)
                                        .fill(settings.accentColor)
                                        .padding(4)
                                        .matchedGeometryEffect(id: "selection", in: indicator)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                .background(Color.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
                .animation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.7),
                           value: settings.colorScheme)
            }
            .padding(.vertical, 6)
        }
    }
}
