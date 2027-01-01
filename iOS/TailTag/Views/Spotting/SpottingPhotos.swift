import SwiftUI
import PhotosUI

struct SpottingPhotos: View {
    @Binding var photos: [Data]
    @Binding var selection: [PhotosPickerItem]
    let importing: Bool
    let editing: Bool
    private let limit = 10

    private let cardSize = CGSize(width: 175, height: 140)
    private let cardShape = RoundedRectangle(cornerRadius: 18)

    var body: some View {
        VStack(spacing: 12) {
            if photos.isEmpty {
                if !importing { picker }
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal) {
                        HStack(spacing: 10) {
                            ForEach(photos.indices, id: \.self) { index in
                                thumbnail(at: index)
                            }
                            if photos.count < limit {
                                picker
                            }
                        }
                        .id("photoStrip")
                    }
                    .scrollIndicators(.hidden)
                    .onChange(of: importing) { _, reading in
                        if !reading { proxy.scrollTo("photoStrip", anchor: .trailing) }
                    }
                }
            }
            if importing {
                ProgressView("Reading photos…").frame(maxWidth: .infinity, minHeight: 48)
            }
        }
        .disabled(importing)
    }

    private var picker: some View {
        let empty = photos.isEmpty
        let shape = empty ? RoundedRectangle(cornerRadius: 22) : cardShape
        return PhotosPicker(selection: $selection, maxSelectionCount: limit - photos.count,
                            selectionBehavior: .ordered, matching: .images) {
            VStack(spacing: 8) {
                Image(systemName: "photo.badge.plus")
                    .font(empty ? .largeTitle : .title)
                    .symbolRenderingMode(.hierarchical)
                Text(empty ? "Choose Photos" : "Add Photos").font(.headline)
                if empty {
                    Text("Up to \(limit) photos").font(.subheadline).foregroundStyle(.secondary)
                } else {
                    Text("\(photos.count) of \(limit)").font(.caption).foregroundStyle(.secondary)
                }
            }
            .dynamicTypeSize(...(empty ? DynamicTypeSize.accessibility5 : .xxLarge))
            .frame(width: empty ? nil : cardSize.width, height: empty ? nil : cardSize.height)
            .frame(maxWidth: empty ? .infinity : nil, minHeight: empty ? 160 : nil)
            .background(.tint.opacity(0.08), in: shape)
            .overlay {
                shape.strokeBorder(.tint.opacity(0.45), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
            }
            .contentShape(shape)
        }
        .buttonStyle(.borderless)
    }

    private func thumbnail(at index: Int) -> some View {
        Color(.secondarySystemGroupedBackground)
            .frame(width: cardSize.width, height: cardSize.height)
            .overlay {
                if let image = UIImage(data: photos[index]) {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    Image(systemName: "photo")
                }
            }
            .clipShape(cardShape)
            .overlay(alignment: .topTrailing) {
                if !editing || photos.count > 1 {
                    Button { photos.remove(at: index) } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title2)
                            .foregroundStyle(.white, .black.opacity(0.65))
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remove photo \(index + 1)")
                }
            }
    }
}
