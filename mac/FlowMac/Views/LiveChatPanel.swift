import SwiftUI
import FlowCore

/// Android's live chat list. It stays at the newest message until you scroll up.
struct LiveChatPanel: View {
    let chat: LiveChatModel
    let isReplay: Bool
    /// Both nil in the chat's own window, which has a title bar in place of the panel's header.
    var onClose: (() -> Void)?
    var onPopOut: (() -> Void)?

    @State private var following = true
    @State private var isHovering = false
    @State private var scrollMonitor: Any?
    @State private var emojis = ChatEmojis()

    @Environment(\.colorScheme) private var colorScheme

    /// Android's membership green sits on a solid page there. On the panel's glass it needs to be
    /// lighter in the dark and a little deeper in the light to keep 4.5:1.
    private var memberGreen: Color {
        colorScheme == .dark ? Color(red: 0x5B / 255, green: 0xD6 / 255, blue: 0x8D / 255)
            : Color(red: 0x07 / 255, green: 0x6B / 255, blue: 0x37 / 255)
    }

    var body: some View {
        VStack(spacing: 0) {
            if let onClose {
                PanelHeader(title: isReplay ? "Chat replay" : "Live chat", accessory: popOutButton,
                            onClose: onClose)
                Divider()
            }
            content
        }
        .onAppear {
            scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
                // Scrolling up, towards older messages.
                if isHovering, event.scrollingDeltaY > 0 { following = false }
                return event
            }
        }
        .onDisappear {
            if let scrollMonitor { NSEvent.removeMonitor(scrollMonitor) }
            scrollMonitor = nil
        }
    }

    private var popOutButton: AnyView? {
        onPopOut.map { action in
            AnyView(IconButton("Pop out chat", systemImage: "macwindow.on.rectangle", action: action)
                .buttonStyle(.borderless))
        }
    }

    @ViewBuilder
    private var content: some View {
        if chat.messages.isEmpty {
            Group {
                if chat.isLoading {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Connecting to live chat…")
                    }
                } else {
                    Text("No chat messages yet")
                }
            }
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            list
        }
    }

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(chat.messages) { message in
                        row(message)
                    }
                    // In view means you're at the newest message again.
                    Color.clear.frame(height: 1)
                        .id("end")
                        .onAppear { following = true }
                }
                .padding(.vertical, 6)
                .padding(.horizontal, 6)
            }
            .onHover { isHovering = $0 }
            .onAppear { proxy.scrollTo("end", anchor: .bottom) }
            .onChange(of: chat.messages.last?.id) {
                if following { proxy.scrollTo("end", anchor: .bottom) }
            }
            .overlay(alignment: .bottomTrailing) {
                if !following {
                    Button {
                        following = true
                        withAnimation { proxy.scrollTo("end", anchor: .bottom) }
                    } label: {
                        Image(systemName: "chevron.down").font(.body.weight(.semibold)).roundIconLabel()
                    }
                    .roundGlass()
                    .tooltip("Jump to latest")
                    .accessibilityLabel("Jump to latest")
                    .clickable()
                    .padding(12)
                }
            }
        }
    }

    @ViewBuilder
    private func row(_ message: ChatMessage) -> some View {
        if message.isSuperChat {
            superChat(message)
        } else if message.isMembership {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    avatar(message)
                    Text(name(message)).font(.callout.weight(.semibold)).foregroundStyle(memberGreen)
                }
                messageText(message)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(8)
            .background(memberGreen.opacity(0.18), in: RoundedRectangle(cornerRadius: 10))
        } else {
            HStack(alignment: .top, spacing: 8) {
                avatar(message)
                VStack(alignment: .leading, spacing: 2) {
                    author(message)
                    messageText(message)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(tint(message), in: RoundedRectangle(cornerRadius: 10))
        }
    }

    private func superChat(_ message: ChatMessage) -> some View {
        let body = message.colour == 0 ? Color.accentColor.opacity(0.3) : Color(argb: message.colour)
        let header = message.headerColour == 0 ? body : Color(argb: message.headerColour)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                avatar(message)
                VStack(alignment: .leading) {
                    Text(name(message)).font(.callout.weight(.semibold))
                    if let amount = message.amount { Text(amount).fontWeight(.bold) }
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(ink(on: message.headerColour == 0 ? message.colour : message.headerColour))
            .padding(8)
            .background(header)
            if message.segments.contains(where: { !$0.text.isEmpty }) {
                messageText(message)
                    .foregroundStyle(ink(on: message.colour))
                    .padding(8)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(body)
        .clipShape(.rect(cornerRadius: Design.panelRadius, style: .continuous))
    }

    /// Black on a light colour, white on a dark one.
    private func ink(on argb: UInt32) -> Color {
        guard argb != 0 else { return .primary }
        let red = Double((argb >> 16) & 0xFF), green = Double((argb >> 8) & 0xFF), blue = Double(argb & 0xFF)
        return (0.2126 * red + 0.7152 * green + 0.0722 * blue) / 255 > 0.5 ? .black : .white
    }

    private func tint(_ message: ChatMessage) -> Color {
        if message.isOwner { return .red.opacity(0.18) }
        if message.isModerator { return .accentColor.opacity(0.1) }
        return .clear
    }

    private func author(_ message: ChatMessage) -> some View {
        HStack(spacing: 4) {
            if message.isModerator {
                Image(systemName: "shield.fill").font(.caption2).foregroundStyle(.tint)
            }
            Text(name(message))
                .font(.caption.weight(.semibold))
                .foregroundStyle(message.isOwner ? Color.red : message.isModerator ? .accentColor
                    : message.isMember ? memberGreen : Color.primary.opacity(0.75))
            if message.isVerified {
                Image(systemName: "checkmark.circle.fill").font(.caption2).foregroundStyle(.secondary)
            }
            if let timestamp = message.timestamp, !timestamp.isEmpty {
                Text(timestamp).font(.caption2).foregroundStyle(Color.primary.opacity(0.65))
            }
        }
    }

    private func name(_ message: ChatMessage) -> String {
        message.author.isEmpty ? "—" : message.author
    }

    /// The runs in one piece of text, with custom emoji drawn in line once their picture loads.
    private func messageText(_ message: ChatMessage) -> some View {
        message.segments.reduce(Text(verbatim: "")) { text, segment in
            guard let url = segment.emojiURL else { return text + Text(verbatim: segment.text) }
            // Lowered to sit on the line without pushing it down, with a hair of room each side.
            if let image = emojis.images[url] {
                return text + Text(verbatim: "\u{200A}") + Text(Image(nsImage: image)).baselineOffset(-4)
                    + Text(verbatim: "\u{200A}")
            }
            return text + Text(verbatim: segment.text)
        }
        .textSelection(.enabled)
        .task { await emojis.load(message.segments.compactMap(\.emojiURL)) }
    }

    private func avatar(_ message: ChatMessage) -> some View {
        AsyncImage(url: message.photoURL) { image in
            image.resizable().aspectRatio(contentMode: .fill)
        } placeholder: {
            Circle().fill(.quaternary)
        }
        .frame(width: 26, height: 26)
        .clipShape(Circle())
        .overlay(alignment: .bottomTrailing) {
            if let badge = message.badgeURL {
                AsyncImage(url: badge) { $0.resizable() } placeholder: { Color.clear }
                    .frame(width: 12, height: 12)
                    .clipShape(Circle())
            }
        }
    }
}

/// Custom emoji pictures, sized to sit in a line of text.
@MainActor @Observable
private final class ChatEmojis {
    private(set) var images: [URL: NSImage] = [:]
    @ObservationIgnored private var asked: Set<URL> = []

    func load(_ urls: [URL]) async {
        for url in urls where !asked.contains(url) {
            asked.insert(url)
            guard let data = try? await URLSession.shared.data(from: url).0, let image = NSImage(data: data) else {
                asked.remove(url)
                continue
            }
            image.size = NSSize(width: 18, height: 18)
            images[url] = image
        }
    }
}

private extension Color {
    init(argb: UInt32) {
        self.init(.sRGB, red: Double((argb >> 16) & 0xFF) / 255, green: Double((argb >> 8) & 0xFF) / 255,
                  blue: Double(argb & 0xFF) / 255, opacity: Double((argb >> 24) & 0xFF) / 255)
    }
}
