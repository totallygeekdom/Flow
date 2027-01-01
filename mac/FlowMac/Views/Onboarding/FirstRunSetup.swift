import FlowCore
import SwiftUI

/// Opens Android's first-run setup on a copy of the app that has nothing in it yet.
struct FirstRunSetup: ViewModifier {
    let library: LibraryModel
    let player: PlayerController
    let notifications: NotificationsModel
    @State private var showing = false

    func body(content: Content) -> some View {
        content
            // One window asks, however many are opened.
            .task { if AppTabs.shared.takeFirstRun() { showing = await Self.isNeeded(library.data) } }
            .sheet(isPresented: $showing) {
                OnboardingView { showing = false }
                    .environment(library)
                    .environment(player)
                    .environment(notifications)
                    .interactiveDismissDisabled()
            }
    }

    /// Android asks its engine. The Mac first looks at the library, so a copy that is already in
    /// use is only marked as set up, and nothing else about it is touched.
    private static func isNeeded(_ library: LibraryData) async -> Bool {
        let defaults = UserDefaults.standard
        if defaults.bool(forKey: "onboardingDone") { return false }
        // Quit part way through: carry on, even though channels may have been added by now.
        if defaults.bool(forKey: "onboardingStarted") { return true }
        if library != LibraryData() {
            defaults.set(true, forKey: "onboardingDone")
            return false
        }
        // If the engine can't say, don't get in the way; it is asked again next launch.
        guard let needed = try? await SharedRecommendations.needsOnboarding() else { return false }
        defaults.set(true, forKey: needed ? "onboardingStarted" : "onboardingDone")
        return needed
    }
}
