import SwiftUI

struct EmptyStateView: View {
    var addSpotting: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            HeadingDial().frame(width: 164, height: 164)
                .padding(.bottom, 14)
            Text("Your first spotting")
                .font(.title.bold())
            Text("Choose a photo and record where you saw the aircraft. Your spottings will appear here.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Add Spotting", systemImage: "plus", action: addSpotting)
                .primaryAction()
                .padding(.top, 14)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: 340)
        .padding(28)
    }
}
