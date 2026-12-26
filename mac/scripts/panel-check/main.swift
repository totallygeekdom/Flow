// Resizes the mini player's real window class with animation, as opening the queue or transcript
// does. Only an optimised build shows the crash this guards against. The window is invisible.
import AppKit

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)

let window = MiniPlayerPanel(contentRect: NSRect(x: 0, y: 0, width: 320, height: 180),
                             styleMask: [.titled, .resizable], backing: .buffered, defer: false)
window.alphaValue = 0
window.ignoresMouseEvents = true
window.orderFrontRegardless()

var placed = 0
window.place = { placed += 1; return $0 }

for height in [600, 180, 600] as [CGFloat] {
    let target = NSRect(x: window.frame.minX, y: window.frame.minY, width: 320, height: height)
    NSAnimationContext.runAnimationGroup { context in
        context.duration = 0.25
        window.animator().setFrame(target, display: true)
    }
    RunLoop.main.run(until: Date().addingTimeInterval(0.6))
    guard window.frame.height == height else {
        print("FAIL: height \(window.frame.height), wanted \(height)")
        exit(1)
    }
}
guard placed > 0 else {
    print("FAIL: the override never ran")
    exit(1)
}
print("OK: animated resizes, override ran \(placed) times")
