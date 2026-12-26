import AppKit
import Charts
import SwiftUI

/// Which period's story to play.
struct RecapStory: Identifiable {
    let period: String
    var id: String { period }
}

/// Android's way into the recap from the Library: a link, or an invitation when a month or year
/// has just closed with enough in it.
struct RecapEntryRow: View {
    @State private var ready: String?
    @State private var story: RecapStory?

    var body: some View {
        Group {
            if let ready {
                VStack(alignment: .leading, spacing: 8) {
                    Label {
                        Text("Your \(RecapText.period(ready)) recap is ready").font(.headline)
                        Text("See what you watched, and share it if you like").foregroundStyle(.secondary)
                    } icon: {
                        Image(systemName: "chart.bar.xaxis")
                    }
                    HStack {
                        Spacer()
                        Button("Not now") { handled(ready) }
                            .buttonStyle(.borderless)
                            .clickable()
                        Button("Open") {
                            story = RecapStory(period: ready)
                            handled(ready)
                        }
                        .buttonStyle(.glassProminent)
                        .clickable()
                    }
                }
            } else {
                NavigationLink(value: RecapPage()) {
                    Label {
                        Text("Flow Recap")
                        Text("What you watched, month by month").foregroundStyle(.secondary)
                    } icon: {
                        Image(systemName: "chart.bar.xaxis")
                    }
                    .clickable()
                }
            }
        }
        .task { ready = await Recap.ready() }
        .sheet(item: $story) { RecapStoryView(period: $0.period) }
    }

    private func handled(_ period: String) {
        Recap.markShown(period)
        ready = nil
    }
}

/// Android's recap story: one card at a time, each for a few seconds. Hold to pause, click the
/// sides to step, drag to skip. Music's cards are left out, as the Mac has no music yet.
struct RecapStoryView: View {
    let period: String

    @Environment(\.dismiss) private var dismiss
    @Environment(\.controlActiveState) private var windowState
    @State private var recap: RecapData?
    @State private var page = 0
    /// How far through the page on screen, 0 to 1.
    @State private var progress = 0.0
    @State private var held: Date?
    @State private var paused = false
    @State private var shareImage: Image?

    private static let seconds = 6.5
    private static let tick = 0.05
    private static let size = CGSize(width: 480, height: 720)

    private var pages: [String] { recap?.story ?? [] }

    var body: some View {
        ZStack {
            background
            if let recap, pages.indices.contains(page) {
                content(pages[page], recap)
                    .padding(32)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .id(page)
                    .transition(.opacity)
                    .contentShape(Rectangle())
                    .gesture(touch)
            } else {
                ProgressView()
            }
            VStack {
                header
                Spacer()
                footer
            }
            .padding(16)
        }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .frame(width: Self.size.width, height: Self.size.height)
        .background(arrowKeys)
        .task {
            recap = await Recap.summary(period)
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(Self.tick))
                advance()
            }
        }
    }

    private func advance() {
        guard recap != nil, held == nil, !paused, windowState != .inactive, progress < 1 else { return }
        progress = min(progress + Self.tick / Self.seconds, 1)
        // The last page waits.
        if progress >= 1, page < pages.count - 1 { step(1) }
    }

    private func step(_ by: Int) {
        let next = page + by
        guard pages.indices.contains(next) else { return }
        withAnimation(.easeInOut(duration: 0.3)) { page = next }
        progress = 0
    }

    private var touch: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { _ in if held == nil { held = Date() } }
            .onEnded { drag in
                let heldFor = held.map { Date().timeIntervalSince($0) } ?? 0
                held = nil
                if abs(drag.translation.width) > 60 {
                    step(drag.translation.width < 0 ? 1 : -1)
                } else if heldFor < 0.5 {
                    // Android's left 30% steps back.
                    step(drag.startLocation.x < (Self.size.width - 64) * 0.3 ? -1 : 1)
                }
            }
    }

    private var arrowKeys: some View {
        Group {
            Button("Previous") { step(-1) }.keyboardShortcut(.leftArrow, modifiers: [])
            Button("Next") { step(1) }.keyboardShortcut(.rightArrow, modifiers: [])
        }
        .opacity(0)
        .accessibilityHidden(true)
    }

    // MARK: - Chrome

    private static let tints: [String: Color] = [
        "Intro": .indigo, "TopChannel": .purple, "OnRepeat": .pink, "Topics": .teal, "Clock": .blue,
        "Streak": .orange, "NewToYou": .green, "PassedOn": .gray, "Formats": .cyan, "Sponsor": .mint,
        "Summary": .indigo,
    ]

    private var tint: Color {
        pages.indices.contains(page) ? Self.tints[pages[page]] ?? .indigo : .indigo
    }

    private var background: some View {
        ZStack {
            Color.black
            LinearGradient(colors: [tint.opacity(0.75), tint.opacity(0.25)], startPoint: .top, endPoint: .bottom)
        }
        .animation(.easeInOut(duration: 0.4), value: page)
    }

    private var header: some View {
        HStack(spacing: 12) {
            HStack(spacing: 4) {
                ForEach(pages.indices, id: \.self) { index in
                    GeometryReader { bar in
                        ZStack(alignment: .leading) {
                            Capsule().fill(.white.opacity(0.3))
                            Capsule().fill(.white)
                                .frame(width: bar.size.width * (index < page ? 1 : index == page ? progress : 0))
                        }
                    }
                    .frame(height: 4)
                }
            }
            .accessibilityElement()
            .accessibilityLabel("Page \(page + 1) of \(pages.count)")
            Button { dismiss() } label: { Image(systemName: "xmark") }
                .buttonStyle(.borderless)
                .keyboardShortcut(.cancelAction)
                .hoverHelp("Close")
                .clickable()
        }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            Spacer()
            Button { paused.toggle() } label: {
                Image(systemName: paused ? "play.fill" : "pause.fill")
            }
            .buttonStyle(.glass)
            .keyboardShortcut(.space, modifiers: [])
            .hoverHelp(paused ? "Play" : "Pause")
            .clickable()
            if page == pages.count - 1, let shareImage, let recap {
                ShareLink(
                    item: shareImage,
                    subject: Text("Share your recap"),
                    message: Text("My \(RecapText.period(period)) in Flow: \(RecapText.spent(recap.totalMs))"),
                    preview: SharePreview("Flow Recap", image: shareImage)
                ) {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.glassProminent)
                .tint(tint)
                .clickable()
            }
        }
    }

    // MARK: - Pages

    private func content(_ name: String, _ recap: RecapData) -> some View {
        VStack(spacing: 20) {
            switch name {
            case "Intro": introPage(recap)
            case "TopChannel": topChannelPage(recap)
            case "OnRepeat": onRepeatPage(recap)
            case "Topics": topicsPage(recap)
            case "Clock": clockPage(recap)
            case "Streak": streakPage(recap)
            case "NewToYou": newToYouPage(recap)
            case "PassedOn": passedOnPage(recap)
            case "Formats": formatsPage(recap)
            case "Sponsor": sponsorPage(recap)
            case "Summary": summaryPage(recap)
            default: EmptyView()
            }
        }
        .multilineTextAlignment(.center)
    }

    @ViewBuilder
    private func introPage(_ recap: RecapData) -> some View {
        eyebrow("Your \(RecapText.period(period)) in Flow")
        hero(RecapText.spent(recap.totalMs))
        line("Spread over \(RecapText.counted(recap.activeDays, "day"))")
        HStack(spacing: 10) {
            if recap.views > 0 { pill("\(recap.views)", "Videos watched") }
            pill("\(recap.longestStreak)", "Longest streak")
        }
    }

    @ViewBuilder
    private func topChannelPage(_ recap: RecapData) -> some View {
        if let channel = recap.topChannels.first {
            portrait(channel, diameter: 176)
            eyebrow("Your top channel")
            headline(channel.name)
            line("\(RecapText.counted(channel.count, "view")), \(RecapText.spent(channel.durationMs)) of watching")
            faces(Array(recap.topChannels.dropFirst().prefix(4)))
        }
    }

    @ViewBuilder
    private func onRepeatPage(_ recap: RecapData) -> some View {
        if let video = recap.topVideos.first {
            artwork(video)
                .frame(width: 360, height: 202)
                .overlay(alignment: .bottomTrailing) {
                    Text("×\(video.count)").font(.title2.weight(.black))
                        .padding(12)
                        .background(tint, in: Circle())
                        .offset(x: 16, y: 16)
                }
            eyebrow("On repeat")
            headline(video.name.isEmpty ? "Something you played" : video.name)
            if !video.detail.isEmpty { line(video.detail) }
        }
    }

    @ViewBuilder
    private func topicsPage(_ recap: RecapData) -> some View {
        eyebrow("Where your mind went")
        VStack(spacing: 10) {
            ForEach(Array(recap.topTopics.prefix(7).enumerated()), id: \.element.id) { index, topic in
                Text(RecapText.topic(topic.name))
                    .font(index == 0 ? .largeTitle.bold() : .title3)
                    .padding(.horizontal, 18).padding(.vertical, 8)
                    .background(.white.opacity(index == 0 ? 0.3 : 0.15), in: Capsule())
            }
        }
        if !recap.newTopics.isEmpty {
            line("New to you: \(recap.newTopics.map(RecapText.topic).joined(separator: ", "))")
        }
    }

    @ViewBuilder
    private func clockPage(_ recap: RecapData) -> some View {
        eyebrow("Your clock")
        if let insight = recap.insights.first.flatMap({ RecapText.insights[$0] }) {
            headline(insight.0)
            line(insight.1)
        }
        Chart(Array(recap.hourCounts.enumerated()), id: \.offset) { hour in
            BarMark(x: .value("Hour", hour.offset), y: .value("Views", hour.element))
                .foregroundStyle(.white)
        }
        .chartXAxis { AxisMarks(values: [0, 6, 12, 18, 23]) }
        .frame(height: 180)
    }

    @ViewBuilder
    private func streakPage(_ recap: RecapData) -> some View {
        eyebrow("Your longest streak")
        hero(RecapText.counted(recap.longestStreak, "day"))
        if let busiest = recap.days.max(by: { $0.watchedMs < $1.watchedMs }), let date = RecapText.day(busiest.date) {
            line("Your busiest day was \(date.formatted(date: .abbreviated, time: .omitted)), with \(RecapText.spent(busiest.watchedMs))")
        }
        if period.count == 7 { RecapCalendar(month: period, days: recap.days) }
    }

    @ViewBuilder
    private func newToYouPage(_ recap: RecapData) -> some View {
        eyebrow("New to you")
        headline(RecapText.counted(recap.discoveredChannels.count, "new channel"))
        faces(Array(recap.discoveredChannels.prefix(4)))
        faces(Array(recap.discoveredChannels.dropFirst(4).prefix(4)))
    }

    @ViewBuilder
    private func passedOnPage(_ recap: RecapData) -> some View {
        eyebrow("What you passed on")
        HStack(spacing: 10) {
            pill("\(recap.dislikes)", "Dislikes")
            pill("\(recap.notInterested)", "Not interested")
        }
        ForEach(Array(recap.skippedVideos.prefix(3).enumerated()), id: \.element.id) { index, video in
            HStack(spacing: 10) {
                Text("\(index + 1)").font(.title2.bold())
                artwork(video).frame(width: 92, height: 52)
                Text(video.name.isEmpty ? "Something you played" : video.name).lineLimit(2)
                Spacer(minLength: 0)
                Text(RecapText.counted(video.count, "time")).font(.callout)
            }
            .padding(10)
            .background(.white.opacity(0.15), in: RoundedRectangle(cornerRadius: 14))
        }
    }

    @ViewBuilder
    private func formatsPage(_ recap: RecapData) -> some View {
        formats(recap)
    }

    @ViewBuilder
    private func sponsorPage(_ recap: RecapData) -> some View {
        eyebrow("Time SponsorBlock gave back")
        hero(RecapText.spent(recap.sponsorSavedMs))
        line("Skipped for you")
    }

    @ViewBuilder
    private func summaryPage(_ recap: RecapData) -> some View {
        RecapShareCard(recap: recap, period: period, tint: tint, portrait: nil)
            .scaleEffect(0.88)
            .task { await renderShareImage(recap) }
    }

    @ViewBuilder
    private func formats(_ recap: RecapData) -> some View {
        let shares = [("Videos", recap.longMs, 1.0), ("Shorts", recap.shortMs, 0.62), ("Live", recap.liveMs, 0.34)]
        headline("How you watch")
        Chart(shares.filter { $0.1 > 0 }, id: \.0) { share in
            SectorMark(angle: .value("Time", share.1), innerRadius: .ratio(0.62), angularInset: 2)
                .foregroundStyle(.white.opacity(share.2))
        }
        .frame(width: 220, height: 220)
        VStack(alignment: .leading, spacing: 10) {
            ForEach(shares, id: \.0) { share in
                HStack {
                    Circle().fill(.white.opacity(share.2)).frame(width: 12, height: 12)
                    Text("\(share.0), \(RecapText.spent(share.1))")
                }
            }
        }
    }

    /// The share card as a picture. The channel's picture is fetched first, as a renderer won't.
    private func renderShareImage(_ recap: RecapData) async {
        var picture: NSImage?
        if let url = recap.topChannels.first.flatMap({ URL(string: $0.imageUrl) }),
           let (data, _) = try? await URLSession.shared.data(from: url) {
            picture = NSImage(data: data)
        }
        let renderer = ImageRenderer(content: RecapShareCard(recap: recap, period: period, tint: tint, portrait: picture)
            .foregroundStyle(.white)
            .environment(\.colorScheme, .dark))
        renderer.scale = 3
        shareImage = renderer.nsImage.map(Image.init(nsImage:))
    }

    private func eyebrow(_ text: String) -> some View {
        Text(text).font(.title3.weight(.semibold)).opacity(0.85)
    }

    private func hero(_ text: String) -> some View {
        Text(text).font(.system(size: 56, weight: .black)).minimumScaleFactor(0.5).lineLimit(1)
    }

    private func headline(_ text: String) -> some View {
        Text(text).font(.system(size: 34, weight: .bold)).lineLimit(3)
    }

    private func line(_ text: String) -> some View {
        Text(text).font(.title3)
    }

    private func pill(_ value: String, _ label: String) -> some View {
        VStack {
            Text(value).font(.title2.bold())
            Text(label).font(.caption)
        }
        .padding(.horizontal, 18).padding(.vertical, 10)
        .background(.white.opacity(0.18), in: RoundedRectangle(cornerRadius: 22))
    }

    private func portrait(_ item: RecapData.Row, diameter: CGFloat) -> some View {
        AsyncImage(url: URL(string: item.imageUrl)) { image in
            image.resizable().scaledToFill()
        } placeholder: {
            ZStack {
                Color.white.opacity(0.2)
                Text(item.name.prefix(1).uppercased()).font(.system(size: diameter * 0.4, weight: .bold))
            }
        }
        .frame(width: diameter, height: diameter)
        .clipShape(Circle())
    }

    private func artwork(_ item: RecapData.Row) -> some View {
        Color.white.opacity(0.2)
            .overlay {
                AsyncImage(url: URL(string: item.imageUrl)) { $0.resizable().scaledToFill() } placeholder: { Color.clear }
            }
            .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private func faces(_ items: [RecapData.Row]) -> some View {
        HStack(alignment: .top, spacing: 12) {
            ForEach(items, id: \.id) { item in
                VStack {
                    portrait(item, diameter: 56)
                    Text(item.name).font(.caption).lineLimit(1)
                }
                .frame(width: 80)
            }
        }
    }
}

/// The 9:16 card the story ends on, and the picture that gets shared.
private struct RecapShareCard: View {
    let recap: RecapData
    let period: String
    let tint: Color
    /// The top channel's picture for the rendered image; on screen it loads by itself.
    let portrait: NSImage?

    var body: some View {
        VStack(spacing: 12) {
            Text("FLOW RECAP").font(.callout.bold()).tracking(2)
            Text(RecapText.period(period)).font(.title.weight(.black))
            if let channel = recap.topChannels.first {
                Group {
                    if let portrait {
                        Image(nsImage: portrait).resizable().scaledToFill()
                    } else {
                        AsyncImage(url: URL(string: channel.imageUrl)) { $0.resizable().scaledToFill() } placeholder: {
                            Color.white.opacity(0.2)
                        }
                    }
                }
                .frame(width: 124, height: 124)
                .clipShape(Circle())
            }
            VStack {
                Text(RecapText.spent(recap.totalMs)).font(.system(size: 36, weight: .black))
                Text("Time in Flow").font(.headline)
            }
            HStack(spacing: 8) {
                tile("\(recap.views)", "Videos watched")
                tile("\(recap.activeDays)", "Days active")
            }
            HStack(spacing: 8) {
                tile("\(recap.longestStreak)", "Longest streak")
                tile("\(recap.discoveredChannels.count)", "New channels")
            }
            if let channel = recap.topChannels.first {
                VStack {
                    Text("Top channel").font(.caption)
                    Text(channel.name).font(.headline).lineLimit(1)
                }
            }
            if let insight = recap.insights.first.flatMap({ RecapText.insights[$0] }) {
                Label(insight.0, systemImage: "sun.max.fill").font(.headline)
            }
            Spacer(minLength: 0)
            Text("Made with Flow").font(.caption)
        }
        .padding(24)
        .frame(width: 360, height: 640)
        .background {
            ZStack {
                Color.black
                tint.opacity(0.7)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 24))
    }

    private func tile(_ value: String, _ label: String) -> some View {
        VStack {
            Text(value).font(.title2.weight(.black))
            Text(label).font(.caption).lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(10)
        .background(.white.opacity(0.18), in: RoundedRectangle(cornerRadius: 14))
    }
}
