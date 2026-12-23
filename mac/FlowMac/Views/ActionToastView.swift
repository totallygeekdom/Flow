import SwiftUI

/// Android's snackbar after a menu action: what happened, with Undo, gone after a few seconds.
struct ActionToastView: View {
    @Environment(LibraryModel.self) private var library

    var body: some View {
        if let toast = library.toast {
            HStack(spacing: 14) {
                Text(toast.message).lineLimit(2)
                if let undo = toast.undo {
                    Button("Undo") {
                        library.toast = nil
                        undo()
                    }
                    .buttonStyle(.borderless)
                    .fontWeight(.semibold)
                    .clickable()
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .background(.regularMaterial, in: Capsule())
            .shadow(radius: 8, y: 2)
            .padding(.bottom, 20)
            // A newer message starts its own count.
            .task(id: toast.id) {
                try? await Task.sleep(for: .seconds(4))
                if !Task.isCancelled, library.toast?.id == toast.id { library.toast = nil }
            }
        }
    }
}
