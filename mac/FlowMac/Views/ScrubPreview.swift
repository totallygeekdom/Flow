import SwiftUI
import ImageIO

/// One preview picture: which sheet it's on and where.
struct StoryTile {
    let sheet: String
    let rect: CGRect
}

/// The storyboard sheets already downloaded.
@Observable @MainActor
final class StorySheets {
    static let shared = StorySheets()
    private var images: [String: CGImage] = [:]
    @ObservationIgnored private var order: [String] = []
    @ObservationIgnored private var loading: Set<String> = []

    /// The picture for `tile`, or nil while its sheet is still on the way.
    func picture(_ tile: StoryTile) -> CGImage? {
        if let sheet = images[tile.sheet] { return sheet.cropping(to: tile.rect) }
        load(tile.sheet)
        return nil
    }

    private func load(_ address: String) {
        guard !loading.contains(address), let url = URL(string: address) else { return }
        loading.insert(address)
        Task {
            defer { loading.remove(address) }
            guard let (data, _) = try? await URLSession.shared.data(from: url),
                  let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return }
            images[address] = image
            order.append(address)
            if order.count > 40 { images[order.removeFirst()] = nil }
        }
    }
}

/// Android's "Scrub Preview": a filmstrip along the seek bar, or a single frame over the knob.
struct ScrubPreview: View {
    let storyboard: Storyboard
    let time: Double
    let fraction: Double
    let style: String

    var body: some View {
        if style == "FRAME" { frame } else { strip }
    }

    private var strip: some View {
        let sheets = StorySheets.shared
        return GeometryReader { geometry in
            let size = geometry.size
            let thumbX = size.width * fraction
            // Read here so the strip redraws when a sheet arrives.
            let pictures = storyboard.strip(at: time, thumbX: thumbX, size: size)
                .compactMap { item in sheets.picture(item.tile).map { (left: item.left, image: $0) } }
            Canvas { context, size in
                for picture in pictures {
                    let width = size.height * CGFloat(picture.image.width) / CGFloat(picture.image.height)
                    context.draw(Image(decorative: picture.image, scale: 1),
                                 in: CGRect(x: picture.left, y: 0, width: max(width - 2, 0), height: size.height))
                }
                context.fill(Path(CGRect(x: thumbX - 1, y: 0, width: 2, height: size.height)), with: .color(.white))
            }
        }
        .frame(height: 64)
        .background(.black.opacity(0.6))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .allowsHitTesting(false)
    }

    private var frame: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            ZStack(alignment: .topLeading) {
                Group {
                    if let tile = storyboard.frame(at: time, targetWidth: 320),
                       let picture = StorySheets.shared.picture(tile) {
                        Image(decorative: picture, scale: 1).resizable().aspectRatio(contentMode: .fill)
                    } else {
                        Color.black.opacity(0.6)
                    }
                }
                .frame(width: 160, height: 90)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .alignmentGuide(.leading) { size in
                    -min(max(width * fraction - size.width / 2, 0), max(width - size.width, 0))
                }
            }
            .frame(width: width, alignment: .leading)
        }
        .frame(height: 90)
        .allowsHitTesting(false)
    }
}
