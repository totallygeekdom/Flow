import SwiftUI
import FlowCore

struct SubscribeButton: View {
    let channel: Channel
    @Environment(LibraryModel.self) private var library

    var body: some View {
        let subscribed = library.isSubscribed(channel.id)
        Button {
            library.toggleSubscription(channel)
        } label: {
            Label(subscribed ? "Subscribed" : "Subscribe",
                  systemImage: subscribed ? "checkmark" : "plus")
        }
        .buttonStyle(.borderedProminent)
        .clickable()
        .tint(subscribed ? Color.secondary : Color.red)
        .help(subscribed ? "Unsubscribe from \(channel.name)" : "Subscribe to \(channel.name)")
    }
}
