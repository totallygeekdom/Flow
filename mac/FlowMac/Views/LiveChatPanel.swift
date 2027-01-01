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
                LazyVStack(alignment: .leading, spacing: 0) {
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
        Group {
            if message.isSuperChat {
                superChat(message)
            } else if message.isMembership {
                membership(message)
            } else {
                plain(message)
            }
        }
        .textSelection(.enabled)
        // The store outlives the row, so scrolling away doesn't stop a download.
        .onAppear {
            InlineImages.shared.load(message.segments.compactMap(\.emojiURL), height: Self.emojiHeight)
            InlineImages.shared.load(message.badgeURL.map { [$0] } ?? [], height: Self.badgeHeight)
        }
    }

    private static let emojiHeight: CGFloat = 20
    private static let badgeHeight: CGFloat = 14
    /// YouTube's membership green, as Android's `LiveChatColors`; white is readable on it.
    private static let membershipFill = Color(red: 0x0B / 255, green: 0x80 / 255, blue: 0x43 / 255)

    /// Name, badges, time and message run on as one paragraph, as on YouTube.
    private func plain(_ message: ChatMessage) -> some View {
        HStack(alignment: .top, spacing: 8) {
            avatar(message, size: 24)
            (author(message) + Text(verbatim: "  ") + messageText(message))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 2)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(tint(message), in: RoundedRectangle(cornerRadius: 8))
    }

    private func membership(_ message: ChatMessage) -> some View {
        HStack(alignment: .top, spacing: 10) {
            avatar(message, size: 32)
            VStack(alignment: .leading, spacing: 2) {
                (Text(name(message)).fontWeight(.semibold) + badge(message))
                messageText(message).font(.body.weight(.semibold))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(.white)
        .padding(10)
        .background(Self.membershipFill, in: RoundedRectangle(cornerRadius: 10))
        .padding(.vertical, 3)
    }

    private func superChat(_ message: ChatMessage) -> some View {
        let body = message.colour == 0 ? Color.accentColor.opacity(0.3) : Color(argb: message.colour)
        let header = message.headerColour == 0 ? body : Color(argb: message.headerColour)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                avatar(message, size: 32)
                VStack(alignment: .leading, spacing: 1) {
                    (Text(name(message)).fontWeight(.semibold) + badge(message))
                    if let amount = message.amount { Text(amount).font(.title3.bold()) }
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(ink(on: message.headerColour == 0 ? message.colour : message.headerColour))
            .padding(10)
            .background(header)
            if message.segments.contains(where: { !$0.text.isEmpty }) {
                messageText(message)
                    .foregroundStyle(ink(on: message.colour))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
            }
        }
        .background(body)
        .clipShape(.rect(cornerRadius: 10))
        .padding(.vertical, 3)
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

    private func author(_ message: ChatMessage) -> Text {
        var text = Text(verbatim: "")
        if message.isModerator {
            text = text + Text(Image(systemName: "shield.fill")).font(.caption2).foregroundStyle(Color.accentColor)
                + Text(verbatim: " ")
        }
        text = text + Text(name(message)).fontWeight(.semibold)
            .foregroundStyle(message.isOwner ? Color.red : message.isModerator ? .accentColor
                : message.isMember ? memberGreen : Color.primary.opacity(0.65))
        if message.isVerified {
            text = text + Text(verbatim: " ")
                + Text(Image(systemName: "checkmark.circle.fill")).font(.caption2).foregroundStyle(Color.secondary)
        }
        text = text + badge(message)
        if let timestamp = message.timestamp, !timestamp.isEmpty {
            text = text + Text(verbatim: " \(timestamp)").font(.caption2).foregroundStyle(Color.primary.opacity(0.55))
        }
        return text
    }

    /// A member's badge, beside the name.
    private func badge(_ message: ChatMessage) -> Text {
        guard let url = message.badgeURL else { return Text(verbatim: "") }
        return Text(verbatim: "\u{2009}") + InlineImages.shared.text(url, height: Self.badgeHeight, fallback: "")
    }

    private func name(_ message: ChatMessage) -> String {
        message.author.isEmpty ? "—" : message.author
    }

    /// The runs in one piece of text, with custom emoji drawn in line.
    private func messageText(_ message: ChatMessage) -> Text {
        message.segments.reduce(Text(verbatim: "")) { text, segment in
            guard let url = segment.emojiURL else { return text + Text(verbatim: segment.text) }
            // A hair of room each side.
            return text + Text(verbatim: "\u{200A}")
                + InlineImages.shared.text(url, height: Self.emojiHeight, fallback: segment.text)
                + Text(verbatim: "\u{200A}")
        }
    }

    private func avatar(_ message: ChatMessage, size: CGFloat) -> some View {
        AsyncImage(url: message.photoURL) { image in
            image.resizable().aspectRatio(contentMode: .fill)
        } placeholder: {
            Circle().fill(.quaternary)
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }
}

private extension Color {
    init(argb: UInt32) {
        self.init(.sRGB, red: Double((argb >> 16) & 0xFF) / 255, green: Double((argb >> 8) & 0xFF) / 255,
                  blue: Double(argb & 0xFF) / 255, opacity: Double((argb >> 24) & 0xFF) / 255)
    }
}
