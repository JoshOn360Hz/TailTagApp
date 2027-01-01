import SwiftUI

struct AccentColorPickerView: View {
    @ObservedObject var settings: AppSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            LabeledContent {
                Text(AccentColorOption.defaultOptions.first { $0.color == settings.accentColor }?.name ?? "")
            } label: {
                Text("Accent Color").font(.headline).accessibilityAddTraits(.isHeader)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 5), spacing: 14) {
                ForEach(AccentColorOption.defaultOptions) { option in
                    let selected = option.color == settings.accentColor
                    Button {
                        settings.accentColor = option.color
                    } label: {
                        Circle()
                            .fill(option.color)
                            .frame(width: 44, height: 44)
                            .overlay {
                                if selected {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundStyle(option.color)
                                        .frame(width: 18, height: 18)
                                        .background(.white, in: Circle())
                                }
                            }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(option.name)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .frame(maxWidth: 420)
            .frame(maxWidth: .infinity)
        }
        .padding(.vertical, 6)
        .sensoryFeedback(.selection, trigger: settings.accentColor)
    }
}
