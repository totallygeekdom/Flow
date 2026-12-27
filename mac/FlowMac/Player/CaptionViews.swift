import SwiftUI
import AVFoundation
import FlowCore

/// How captions look: Android Flow's subtitle style, with its options and starting values.
/// Colours are stored as ARGB numbers, like Android stores them.
struct CaptionStyle: DynamicProperty {
    enum Edge: String, CaseIterable {
        case noEdge = "NONE", outline = "OUTLINE", dropShadow = "DROP_SHADOW", raised = "RAISED", depressed = "DEPRESSED"
        var label: String {
            switch self {
            case .noEdge: "None"
            case .outline: "Outline"
            case .dropShadow: "Drop shadow"
            case .raised: "Raised"
            case .depressed: "Depressed"
            }
        }
    }

    /// Strips behind each line, or one rounded box around the whole caption.
    enum BoxShape: String { case lines = "LINES", box = "BOX" }

    static let white = 0xFFFF_FFFF
    static let black = 0xFF00_0000
    static let translucentBlack = 0x9900_0000
    /// The fullscreen position that means "at the top of the picture".
    static let top = -1.0
    /// The fullscreen position before it has been set: it follows the normal one.
    static let following = -2.0

    static let textSwatches = [0xFFFFFF, 0xFFF59D, 0x80DEEA, 0xA5D6A7, 0xFFCC80, 0xF8BBD0]
    static let backgroundSwatches = [0x000000, 0x1F2937, 0x263238, 0x4E342E, 0x102A43, 0x37474F]
    static let edgeSwatches = [0x000000, 0xFFFFFF, 0x263238, 0xFFF59D, 0x80DEEA, 0xF8BBD0]

    @AppStorage("subtitleFontSize") var fontSize = 14.0
    @AppStorage("subtitleTextColor") var textColor = CaptionStyle.white
    @AppStorage("subtitleBackgroundColor") var backgroundColor = CaptionStyle.translucentBlack
    @AppStorage("subtitleWindowColor") var windowColor = 0
    @AppStorage("subtitleEdgeType") var edge = Edge.noEdge
    @AppStorage("subtitleEdgeColor") var edgeColor = CaptionStyle.black
    @AppStorage("subtitleBold") var isBold = true
    @AppStorage("subtitleBottomPadding") var bottomPadding = 48.0
    @AppStorage("subtitleFullscreenBottomPadding") var storedFullscreenPadding = CaptionStyle.following
    @AppStorage("subtitleBoxShape") var shape = BoxShape.lines
    @AppStorage("subtitleCornerRadius") var cornerRadius = 0.0
    @AppStorage("subtitleBorderWidth") var borderWidth = 0.0
    @AppStorage("subtitleBorderColor") var borderColor = CaptionStyle.white

    var fullscreenPadding: Double {
        storedFullscreenPadding == Self.following ? bottomPadding : storedFullscreenPadding
    }

    func reset() {
        fontSize = 14
        textColor = Self.white
        backgroundColor = Self.translucentBlack
        windowColor = 0
        edge = .noEdge
        edgeColor = Self.black
        isBold = true
        bottomPadding = 48
        storedFullscreenPadding = Self.following
        shape = .lines
        cornerRadius = 0
        borderWidth = 0
        borderColor = Self.white
    }
}

extension Color {
    /// From an ARGB number, signed or not (Android stores signed ones).
    init(argb: Int) {
        let value = UInt32(truncatingIfNeeded: argb)
        self.init(
            .sRGB,
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255,
            opacity: Double(value >> 24) / 255
        )
    }
}

/// One caption drawn in the chosen style. `scale` grows everything with the picture.
struct CaptionText: View {
    let text: String
    var scale: CGFloat = 1
    private let style = CaptionStyle()

    var body: some View {
        let size = style.fontSize * scale
        if style.shape == .box {
            // Android pads the box's sides by an eighth of the text size, plus its border and corner.
            let side = (size * 0.125).rounded() + (style.borderWidth + style.cornerRadius * 0.3) * scale
            let box = RoundedRectangle(cornerRadius: style.cornerRadius * scale)
            edged
                .padding(.horizontal, side)
                .background(Color(argb: style.backgroundColor), in: box)
                .overlay {
                    if style.borderWidth > 0 {
                        box.strokeBorder(Color(argb: style.borderColor), lineWidth: style.borderWidth * scale)
                    }
                }
        } else {
            ZStack {
                // The strips behind each line go under the edge, so they're a layer of their own.
                Text(strips).font(font).multilineTextAlignment(.center)
                edged
            }
            .background(Color(argb: style.windowColor))
        }
    }

    private var font: Font {
        .system(size: style.fontSize * scale, weight: style.isBold ? .bold : .regular)
    }

    private var strips: AttributedString {
        var result = AttributedString(text)
        result.foregroundColor = .clear
        result.backgroundColor = Color(argb: style.backgroundColor)
        return result
    }

    private func line(_ color: Color) -> some View {
        Text(text).font(font).multilineTextAlignment(.center).foregroundStyle(color)
    }

    @ViewBuilder
    private var edged: some View {
        let edge = Color(argb: style.edgeColor)
        let fill = line(Color(argb: style.textColor))
        let step = scale
        switch style.edge {
        case .noEdge:
            fill
        case .outline:
            ZStack {
                ForEach(0..<8, id: \.self) { index in
                    let angle = Double(index) * .pi / 4
                    line(edge).offset(x: cos(angle) * step, y: sin(angle) * step)
                }
                fill
            }
        case .dropShadow:
            fill.shadow(color: edge, radius: 2 * step, x: 2 * step, y: 2 * step)
        case .raised, .depressed:
            ZStack {
                line(style.edge == .raised ? .white : edge).offset(x: -step, y: -step)
                line(style.edge == .raised ? edge : .white).offset(x: step, y: step)
                fill
            }
        }
    }
}

/// The captions over the video. They're laid out over the picture, not the black bars around it.
struct CaptionLayer: View {
    let controlsVisible: Bool
    /// Text lies over the bottom of the video, this high: captions go just above it, as on
    /// Android's Shorts.
    var above: CGFloat?

    @Environment(PlayerController.self) private var controller
    @Environment(AppState.self) private var appState
    @Environment(\.isPlayerScreen) private var isPlayerScreen
    private let style = CaptionStyle()

    var body: some View {
        GeometryReader { geometry in
            if let text = controller.currentCaption {
                let picture = pictureRect(in: geometry.size)
                // Android sizes captions for a phone; grow them with a bigger picture.
                let scale = max(1, picture.width / 850)
                let isFullscreen = appState.isTheaterMode || isPlayerScreen
                let padding = isFullscreen ? style.fullscreenPadding : style.bottomPadding
                let atTop = above == nil && padding == CaptionStyle.top
                // Above the controls while they show, and never out of the picture's top.
                let highest = max(picture.height - style.fontSize * scale * 2.5, 0)
                let lifted = above.map { $0 - (geometry.size.height - picture.maxY) }
                let inset = min(max(lifted ?? max(padding * scale, controlsVisible ? 90 : 0), 0), highest)
                CaptionText(text: text, scale: scale)
                    .padding(.horizontal, 16)
                    .padding(.top, atTop ? 16 : 0)
                    .padding(.bottom, atTop ? 0 : inset)
                    .frame(width: picture.width, height: picture.height, alignment: atTop ? .top : .bottom)
                    .offset(x: picture.minX, y: picture.minY)
            }
        }
        .allowsHitTesting(false)
    }

    private func pictureRect(in size: CGSize) -> CGRect {
        let video = controller.player.currentItem?.presentationSize ?? .zero
        guard video.width > 0, video.height > 0 else { return CGRect(origin: .zero, size: size) }
        return AVMakeRect(aspectRatio: video, insideRect: CGRect(origin: .zero, size: size))
    }
}
