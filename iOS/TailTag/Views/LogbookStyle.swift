import SwiftUI

extension View {
    @ViewBuilder
    func centeredSheetTitle(_ title: Text) -> some View {
        let page = navigationTitle(title).navigationBarTitleDisplayMode(.inline)
        if #available(iOS 27.2, *) {
            page.toolbarTitleAlignment(.center)
        } else {
            page
        }
    }

    // Page backgrounds should reach the window edges even when content has a width limit.
    func groupedPageBackground() -> some View {
        frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { Color(.systemGroupedBackground).ignoresSafeArea() }
    }

    func logbookPanel(radius: CGFloat = 22) -> some View {
        let outline = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background(Color(.secondarySystemGroupedBackground), in: outline)
            .clipShape(outline)
            .overlay(outline.strokeBorder(.primary.opacity(0.05)))
            .shadow(color: .black.opacity(0.04), radius: 6, y: 3)
    }

    func primaryAction() -> some View {
        self.font(.headline)
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .controlSize(.extraLarge)
    }
}

/// Heading scale shared by the empty library, sync setup and photo fallback.
struct HeadingDial: View {
    @EnvironmentObject private var settings: AppSettings
    var symbol = "airplane"

    var body: some View {
        let ink = settings.accentColor
        GeometryReader { geometry in
            let diameter = min(geometry.size.width, geometry.size.height)
            ZStack {
                Circle().fill(ink.opacity(0.06))
                Circle().stroke(ink.opacity(0.25), lineWidth: 1)
                Circle().stroke(ink.opacity(0.32), style: StrokeStyle(lineWidth: 1, dash: [2, 4]))
                    .padding(diameter * 0.19)
                Canvas { context, size in
                    let radius = size.width / 2
                    context.translateBy(x: radius, y: radius)
                    for tick in 0..<72 {
                        let major = tick.isMultiple(of: 6)
                        let length = radius * (major ? 0.10 : 0.045)
                        let rect = CGRect(x: -0.8, y: -radius + 5, width: 1.6, height: length)
                        context.fill(Path(roundedRect: rect, cornerRadius: 0.8),
                                     with: .color(ink.opacity(major ? 0.9 : 0.38)))
                        context.rotate(by: .degrees(5))
                    }
                }
                if diameter > 135 {
                    ForEach(Array(["N", "E", "S", "W"].enumerated()), id: \.offset) { index, label in
                        Text(label)
                            .font(.system(size: diameter * 0.054, weight: .semibold, design: .monospaced))
                            .foregroundStyle(ink.opacity(0.85))
                            .rotationEffect(.degrees(Double(index) * -90))
                            .offset(y: -diameter * 0.37)
                            .rotationEffect(.degrees(Double(index) * 90))
                    }
                }
                Circle().fill(ink)
                    .frame(width: diameter * 0.04)
                    .offset(y: -diameter / 2)
                    .rotationEffect(.degrees(45))
                Image(systemName: symbol)
                    .font(.system(size: diameter * 0.43, weight: .medium))
                    .foregroundStyle(ink.gradient)
                    .rotationEffect(.degrees(symbol == "airplane" ? -45 : 0))
                    .shadow(color: ink.opacity(0.22), radius: 7, y: 5)
            }
            .frame(width: diameter, height: diameter)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

struct SortMenu: View {
    @Binding var selection: SortOption

    var body: some View {
        Menu {
            Picker("Sort by", selection: $selection) {
                ForEach(SortOption.allCases) { option in
                    Label(option.rawValue, systemImage: option.icon).tag(option)
                }
            }
        } label: {
            Label("Sort", systemImage: "arrow.up.arrow.down")
                .labelStyle(.iconOnly)
        }
        .accessibilityValue(selection.rawValue)
    }
}

struct TrashButton: View {
    let title: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        Button(role: .destructive, action: action) {
            Label {
                Text(title)
            } icon: {
                Image(systemName: "trash").foregroundStyle(.red)
            }
        }
        .tint(.red)
    }
}
