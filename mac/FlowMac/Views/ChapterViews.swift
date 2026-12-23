import SwiftUI
import FlowCore

// Android's chapters: a pill on the player, a seek bar divided by chapter, a "Chapters" row by the
// description, and one vertical list that opens beside the video in a wide window (Android's tablet
// layout) or over it when there's no room.

/// "12 chapters".
func chapterCountText(_ count: Int) -> String {
    count == 1 ? "1 chapter" : "\(count) chapters"
}

/// The list of chapters. The one playing is highlighted and shows how far into it you are.
/// Click one to jump there; the list stays open.
struct ChaptersPanel: View {
    var onClose: () -> Void
    @Environment(PlayerController.self) private var controller

    var body: some View {
        let chapters = controller.chapters
        let current = controller.currentChapter
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Chapters").font(.headline)
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                IconButton("Close", systemImage: "xmark", action: onClose)
                    .buttonStyle(.plain)
                    .clickable()
            }
            .padding(12)
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(Array(chapters.enumerated()), id: \.element.id) { index, chapter in
                            row(chapter, end: end(of: index, in: chapters), isCurrent: chapter == current)
                                .id(chapter.id)
                        }
                    }
                    .padding(8)
                }
                // Opens at the chapter that's playing, as on Android.
                .onAppear {
                    if let current { proxy.scrollTo(current.id, anchor: .top) }
                }
            }
        }
    }

    private var subtitle: String {
        let count = chapterCountText(controller.chapters.count)
        guard controller.duration > 0, let length = Video.format(seconds: controller.duration) else { return count }
        return "\(count) · \(length)"
    }

    /// A chapter ends where the next one starts, and the last one with the video.
    private func end(of index: Int, in chapters: [Chapter]) -> Double? {
        if index + 1 < chapters.count { return chapters[index + 1].start }
        return controller.duration > chapters[index].start ? controller.duration : nil
    }

    private func row(_ chapter: Chapter, end: Double?, isCurrent: Bool) -> some View {
        let length = end.map { $0 - chapter.start } ?? 0
        return Button {
            controller.seek(to: chapter.start)
        } label: {
            HStack(spacing: 12) {
                thumbnail(chapter, length: length)
                VStack(alignment: .leading, spacing: 4) {
                    Text(chapter.title)
                        .font(.callout.weight(isCurrent ? .semibold : .medium))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text(Video.format(seconds: chapter.start) ?? "0:00")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    if isCurrent {
                        ProgressView(value: length > 0 ? min(max((controller.currentTime - chapter.start) / length, 0), 1) : 0)
                            .progressViewStyle(.linear)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(8)
            .background(isCurrent ? Color.accentColor.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .clickable()
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }

    /// The chapter's own picture, or the video's when it has none, with the chapter's length.
    private func thumbnail(_ chapter: Chapter, length: Double) -> some View {
        AsyncImage(url: chapter.thumbnailURL ?? controller.info?.video.thumbnailURL) { image in
            image.resizable().aspectRatio(contentMode: .fill)
        } placeholder: {
            Rectangle().fill(.quaternary)
        }
        .frame(width: 104, height: 58)
        .overlay(alignment: .bottomTrailing) {
            if length >= 1, let text = Video.format(seconds: length) {
                Text(text)
                    .font(.caption2.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 4))
                    .padding(3)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }
}

/// The "Chapters" row above the description.
struct ChaptersRow: View {
    let count: Int
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Chapters").font(.headline)
                    Text(chapterCountText(count)).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.secondary)
            }
            .padding()
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .clickable()
    }
}

/// A seek bar's track with a small gap where each chapter starts.
struct SegmentedTrack: Shape {
    /// Where the gaps go, as fractions of the width.
    var fractions: [Double]
    var gap: CGFloat = 2

    func path(in rect: CGRect) -> Path {
        var path = Path()
        var start = rect.minX
        for fraction in fractions where fraction > 0 && fraction < 1 {
            let x = rect.minX + rect.width * fraction
            if x - gap / 2 > start {
                path.addRect(CGRect(x: start, y: rect.minY, width: x - gap / 2 - start, height: rect.height))
            }
            start = x + gap / 2
        }
        if rect.maxX > start {
            path.addRect(CGRect(x: start, y: rect.minY, width: rect.maxX - start, height: rect.height))
        }
        return path
    }
}

/// Where the scrub has reached and which chapter is there, centred over the knob
/// without running off either end of the bar.
struct ScrubReadout: View {
    let time: Double
    let chapter: String?
    var segment: SponsorSegment?
    let fraction: Double

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            ZStack(alignment: .topLeading) {
                HStack(spacing: 6) {
                    chip(Video.format(seconds: time) ?? "0:00").fixedSize()
                    if let chapter { chip(chapter) }
                    if let segment {
                        chip(SponsorCategory.title(segment.category), dot: SponsorCategory.color(segment.category))
                    }
                }
                .alignmentGuide(.leading) { size in
                    -min(max(width * fraction - size.width / 2, 0), max(width - size.width, 0))
                }
            }
            .frame(width: width, alignment: .leading)
        }
        .frame(height: 24)
        .allowsHitTesting(false)
    }

    private func chip(_ text: String, dot: Color? = nil) -> some View {
        HStack(spacing: 6) {
            if let dot { Circle().fill(dot).frame(width: 6, height: 6) }
            Text(text).lineLimit(1)
        }
            .padding(.horizontal, 10)
            .frame(height: 24)
            .background(.black.opacity(0.7), in: Capsule())
    }
}
