import SwiftUI
import FlowShared

/// Android's Deep Flow switch. See FlowDeepFlow in mac/SharedCore.
enum DeepFlow {
    static var isActive: Bool { FlowDeepFlow.shared.isActive() }
    /// On, and "Save to watch history" off.
    static var blocksWatchHistory: Bool { FlowDeepFlow.shared.blocksWatchHistory() }

    static func setActive(_ active: Bool) { FlowDeepFlow.shared.setActive(active: active) }

    /// Android's durations; 0 is never.
    static let durations = [1, 2, 4, 6, 8, 12, 24, 0]

    /// Waits until the timer runs out, then switches Deep Flow off.
    static func waitForTimer() async {
        guard isActive, let left = FlowDeepFlow.shared.remainingMs()?.int64Value else { return }
        try? await Task.sleep(for: .milliseconds(max(left, 0) + 500))
        if !Task.isCancelled { _ = isActive }
    }
}

extension View {
    /// As on Android, switching Deep Flow on or off pauses the video, and its timer switches it off.
    func followsDeepFlow(pause: @escaping () -> Void) -> some View { modifier(DeepFlowFollower(pause: pause)) }
}

private struct DeepFlowFollower: ViewModifier {
    let pause: () -> Void
    @AppStorage("deepFlowActive") private var active = false
    @AppStorage("deepFlowExpireHours") private var hours = 4

    func body(content: Content) -> some View {
        content
            .onChange(of: active) { pause() }
            .task(id: "\(active) \(hours)") { await DeepFlow.waitForTimer() }
    }
}

/// The menu bar's "Deep Flow" item. Android switches it by holding the Flow logo on Home.
struct DeepFlowCommands: Commands {
    @AppStorage("deepFlowActive", store: .profile) private var active = false

    var body: some Commands {
        CommandGroup(after: .appSettings) {
            Toggle("Deep Flow", isOn: Binding(get: { active }, set: { DeepFlow.setActive($0) }))
        }
    }
}
