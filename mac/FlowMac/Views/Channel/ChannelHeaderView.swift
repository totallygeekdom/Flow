import SwiftUI
import FlowCore

/// Banner, avatar, name, handle and counts, and Subscribe.
struct ChannelHeaderView: View {
    let header: ChannelHeaderInfo

    @State private var showsAvatar = false
    @Environment(LibraryModel.self) private var library

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let banner = header.bannerURL {
                Color.clear
                    .aspectRatio(6.2, contentMode: .fit)
                    .overlay {
                        AsyncImage(url: banner) { image in
                            image.resizable().aspectRatio(contentMode: .fill)
                        } placeholder: {
                            Rectangle().fill(.quaternary)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .padding([.horizontal, .top])
            }
            HStack(spacing: 14) {
                Button { showsAvatar = true } label: {
                    ChannelAvatar(channel: header.channel, size: 72)
                }
                .buttonStyle(.plain)
                .disabled(header.avatarURL == nil)
                .tooltip("View channel picture")
                .clickable()
                VStack(alignment: .leading, spacing: 4) {
                    Text(header.channel.name)
                        .font(.title.bold())
                        .contextMenu {
                            Button("Copy Name") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(header.channel.name, forType: .string)
                            }
                        }
                    Text([header.handle, header.channel.subscriberText ?? "", header.videoCountText]
                        .filter { !$0.isEmpty }.joined(separator: "   "))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                SubscribeButton(channel: header.channel)
            }
            .padding()
            aiBanner
        }
        .sheet(isPresented: $showsAvatar) {
            VStack {
                AsyncImage(url: header.avatarURL) { image in
                    image.resizable().aspectRatio(contentMode: .fit)
                } placeholder: {
                    ProgressView()
                }
                .frame(width: 480, height: 480)
                Button("Close") { showsAvatar = false }
                    .keyboardShortcut(.cancelAction)
                    .clickable()
            }
            .padding()
        }
    }
}

/// Android's About tab: the description, the links and the facts.
private extension ChannelHeaderView {
    /// Says the channel is on an AI list, with a way to see its videos anyway.
    @ViewBuilder
    var aiBanner: some View {
        let verdict = library.aiList.verdict(header.channel.id, handle: header.handle)
        if !verdict.isEmpty {
            HStack {
                Label(verdict == "BLOCK" ? "This channel is on the AiSList block list"
                      : "This channel is on the AiSList warn list", systemImage: "sparkles")
                Spacer()
                Button("Show Its Videos") {
                    library.aiList.allow(id: header.channel.id, name: header.channel.name, handle: header.handle)
                }
                .clickable()
            }
            .padding(10)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
            .padding([.horizontal, .bottom])
        }
    }
}

struct ChannelAboutView: View {
    let header: ChannelHeaderInfo

    private var facts: [(icon: String, text: String)] {
        var address = header.canonicalURL
        for prefix in ["http://", "https://"] where address.hasPrefix(prefix) { address.removeFirst(prefix.count) }
        let all: [(String, String)] = [
            ("globe", address),
            ("person", header.handle),
            ("person.2", header.channel.subscriberText ?? ""),
            ("play.rectangle.on.rectangle", header.videoCountText),
            ("chart.line.uptrend.xyaxis", header.viewsText),
            ("map", header.countryText),
            ("calendar", header.joinedText),
        ]
        return all.filter { !$0.1.isEmpty }.map { (icon: $0.0, text: $0.1) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            if !header.about.isEmpty {
                Text("About").font(.headline)
                Text(header.about).selectableText().fixedSize(horizontal: false, vertical: true)
            }
            if !header.links.isEmpty {
                Divider()
                Text("Links").font(.headline)
                ForEach(Array(header.links.enumerated()), id: \.offset) { _, link in
                    if let url = link.url {
                        Link(destination: url) {
                            HStack(spacing: 14) {
                                AsyncImage(url: link.iconURL) { image in
                                    image.resizable().aspectRatio(contentMode: .fit)
                                } placeholder: {
                                    Image(systemName: "link").foregroundStyle(.secondary)
                                }
                                .frame(width: 24, height: 24)
                                VStack(alignment: .leading) {
                                    Text(link.title).foregroundStyle(.primary)
                                    Text(link.displayText).foregroundStyle(.tint)
                                }
                                .lineLimit(1)
                            }
                        }
                        .clickable()
                    }
                }
            }
            if !facts.isEmpty {
                Divider()
                Text("More info").font(.headline)
                ForEach(facts, id: \.icon) { fact in
                    HStack(spacing: 14) {
                        Image(systemName: fact.icon).frame(width: 24).foregroundStyle(.secondary)
                        Text(fact.text).selectableText()
                    }
                }
            }
        }
        .padding()
        .frame(maxWidth: 640, alignment: .leading)
        .frame(maxWidth: .infinity)
    }
}
