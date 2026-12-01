import SwiftUI
import PogoBox

/// The red warning about tap commands made for another screen, with the one way to clear it: the player says they did what it asks.
/// Nothing is shown when there is no warning, and the action only when it may clear something.
struct TapCommandWarningView: View {
    @EnvironmentObject private var model: AppModel
    @State private var asking = false

    var body: some View {
        if let warning = model.tapCommandWarning {
            VStack(alignment: .leading, spacing: 8) {
                Label(warning, systemImage: "exclamationmark.octagon.fill").font(.figtree(14, .bold, relativeTo: .subheadline)).foregroundStyle(Theme.red)
                if model.tapDoneAvailable {
                    Button(TapCommandCheck.doneLabel) { asking = true }.font(.figtree(14, .bold, relativeTo: .subheadline)).foregroundStyle(Theme.ink)
                }
            }
            .confirmationDialog(TapCommandCheck.confirmTitle, isPresented: $asking, titleVisibility: .visible) {
                Button(TapCommandCheck.confirmButton) { model.forgetTapCommandsOnOtherScreens() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(model.tapDoneQuestion ?? "")
            }
        }
    }
}
