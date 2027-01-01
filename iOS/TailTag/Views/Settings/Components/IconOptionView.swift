import SwiftUI

struct IconPreview: View {
    let name: String?
    let size: CGFloat

    // Alternate icons are standalone PNGs in the app bundle, outside Assets.car.
    static func image(named name: String?) -> UIImage? {
        let resource = name ?? "icon-default"
        if let path = Bundle.main.path(forResource: resource, ofType: "png"),
           let icon = UIImage(contentsOfFile: path) {
            return icon
        }
        return UIImage(named: resource)
    }

    var body: some View {
        Image(uiImage: Self.image(named: name) ?? UIImage(resource: .iconDefault))
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.23))
            .overlay {
                RoundedRectangle(cornerRadius: size * 0.23).strokeBorder(.primary.opacity(0.08))
            }
            .accessibilityHidden(true)
    }
}

struct IconOptionView: View {
    let option: (name: String, filename: String?)
    let isSelected: Bool
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        VStack(spacing: 10) {
            IconPreview(name: option.filename, size: 70)
                .padding(5)
                .overlay {
                    if isSelected {
                        RoundedRectangle(cornerRadius: 21).strokeBorder(settings.accentColor, lineWidth: 2)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.title3)
                            .foregroundStyle(.white, settings.accentColor)
                            .background(.white, in: Circle())
                            .offset(x: 3, y: 3)
                            .accessibilityHidden(true)
                    }
                }
            Text(option.name).font(.subheadline.weight(isSelected ? .semibold : .regular))
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
