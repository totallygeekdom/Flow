import AppKit
import ScreenCaptureKit

/// Pictures of the pages behind the current one, to show under a back swipe.
///
/// The navigation stack takes a page off screen as soon as you leave it, so the picture has to
/// be taken before that. It is asked for as the mouse goes down, while the page is certainly
/// still there, and comes from the window server: ScreenCaptureKit's "current process" content,
/// which covers only Flow's own windows and needs no Screen Recording permission. Nothing is
/// laid out or drawn by the app for it, so opening a page and resizing cost what they did.
/// (`cacheDisplay`, tried first, redrew the whole page on the main thread and froze the app.)
final class PageSnapshots {
    private final class Shot {
        /// How deep the pictured page is in the stack, and which section it belongs to.
        let depth: Int
        let place: String
        let taken = Date()
        var image: NSImage?

        init(depth: Int, place: String) {
            self.depth = depth
            self.place = place
        }
    }

    /// Lies over the part of the window the pages fill. Set by `PageCamera`.
    weak var area: NSView?
    /// The window as ScreenCaptureKit knows it, looked up again when its size changes.
    private var known: (number: Int, size: CGSize, window: SCWindow)?
    /// Asked for at the last click, not yet belonging to a page you've left.
    private var latest: Shot?
    private var behind: [Int: Shot] = [:]
    /// Set at the first refusal, so macOS is never asked twice.
    private var unavailable = false

    /// A click is coming: picture the page it may leave.
    func take(depth: Int, place: String, in window: NSWindow?) {
        guard !unavailable, let area, let window, area.window === window, window.windowNumber > 0 else { return }
        let shot = Shot(depth: depth, place: place)
        latest = shot
        let part = area.convert(area.bounds, to: nil)
        let size = window.frame.size
        if let known, known.number == window.windowNumber, known.size == size {
            capture(known.window, into: shot, part: part, size: size)
            return
        }
        let number = window.windowNumber
        SCShareableContent.getCurrentProcessShareableContent { [weak self] content, error in
            DispatchQueue.main.async {
                guard let self else { return }
                guard error == nil,
                      let found = content?.windows.first(where: { $0.windowID == CGWindowID(number) }) else {
                    self.unavailable = error != nil
                    return
                }
                self.known = (number, size, found)
                self.capture(found, into: shot, part: part, size: size)
            }
        }
    }

    /// `part` is in the window's own coordinates, which count from the bottom.
    private func capture(_ window: SCWindow, into shot: Shot, part: CGRect, size: CGSize) {
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let settings = SCStreamConfiguration()
        let pixels = CGFloat(filter.pointPixelScale)
        settings.width = Int(size.width * pixels)
        settings.height = Int(size.height * pixels)
        settings.showsCursor = false
        settings.ignoreShadowsSingleWindow = true
        SCScreenshotManager.captureImage(contentFilter: filter, configuration: settings) { [weak self] image, error in
            DispatchQueue.main.async {
                guard let image, error == nil else {
                    self?.unavailable = true
                    return
                }
                let crop = CGRect(x: part.minX * pixels, y: (size.height - part.maxY) * pixels,
                                  width: part.width * pixels, height: part.height * pixels)
                if let page = image.cropping(to: crop) { shot.image = NSImage(cgImage: page, size: part.size) }
            }
        }
    }

    /// The page at `depth` is about to be covered. Without a fresh picture (a page opened by a
    /// key or a menu) an earlier one of the same page stays.
    func leaving(depth: Int, place: String) {
        if let latest, latest.depth == depth, latest.place == place, -latest.taken.timeIntervalSinceNow < 30 {
            behind[depth] = latest
        }
        latest = nil
    }

    /// Only the pages still behind you, and few enough not to fill memory.
    func keep(upTo depth: Int) {
        behind = behind.filter { $0.key <= depth && $0.key >= depth - 4 }
    }

    func clear() {
        latest = nil
        behind = [:]
    }

    func image(depth: Int, place: String) -> NSImage? {
        guard let shot = behind[depth], shot.place == place else { return nil }
        return shot.image
    }
}
