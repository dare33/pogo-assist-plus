import SwiftUI

/// The red warning about tap commands made for another screen, with the one way to clear it: the player says the old commands are deleted in Voice
/// Control. Nothing is shown when there is no warning.
struct TapCommandWarningView: View {
    @EnvironmentObject private var model: AppModel
    @State private var asking = false

    var body: some View {
        if let warning = model.tapCommandWarning {
            VStack(alignment: .leading, spacing: 8) {
                Label(warning, systemImage: "exclamationmark.octagon.fill").font(.figtree(14, .bold, relativeTo: .subheadline)).foregroundStyle(Theme.red)
                if let label = model.tapDeletedLabel {
                    Button(label) { asking = true }.font(.figtree(14, .bold, relativeTo: .subheadline)).foregroundStyle(Theme.ink)
                }
            }
            .confirmationDialog("Are the old commands deleted?", isPresented: $asking, titleVisibility: .visible) {
                Button("Yes, they are deleted") { model.forgetTapCommandsOnOtherScreens() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(model.tapDeletedQuestion ?? "")
            }
        }
    }
}
