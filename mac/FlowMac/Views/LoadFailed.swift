import SwiftUI

/// What a page shows when it couldn't load, with a way to try again.
struct LoadFailed: View {
    let title: String
    let message: String
    let retry: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: "wifi.exclamationmark")
        } description: {
            Text(message)
        } actions: {
            Button("Try Again", action: retry).emptyStateButton()
        }
    }
}
