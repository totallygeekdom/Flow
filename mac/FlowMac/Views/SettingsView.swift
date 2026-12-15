import SwiftUI

/// The Settings window (Flow > Settings…, or ⌘,).
///
/// `@AppStorage` saves a value in UserDefaults automatically, so it survives
/// relaunches with no extra code.
struct SettingsView: View {
    @AppStorage("sponsorBlockEnabled") private var sponsorBlockEnabled = true
    @AppStorage("preferredQuality") private var preferredQuality = "1080p"
    @AppStorage("useSharedEngine") private var useSharedEngine = false
    @Environment(PlayerController.self) private var playerController
    @Environment(LibraryModel.self) private var library
    @State private var confirmingReset = false

    var body: some View {
        TabView {
            Form {
                Picker("Preferred quality", selection: $preferredQuality) {
                    ForEach(PlayerController.qualityOptions, id: \.self) { Text(verbatim: "\($0)p").tag("\($0)p") }
                }
                Toggle("Autoplay next video", isOn: Binding(
                    get: { playerController.autoplay },
                    set: { playerController.autoplay = $0 }
                ))
                Toggle("Use Flow's Android YouTube engine (beta)", isOn: $useSharedEngine)
                    .help("Search, related videos, comments, playlists, channels and Home recommendations use the Android app's own code, built for the Mac from mac/SharedCore.")
                Toggle("Skip sponsors with SponsorBlock", isOn: $sponsorBlockEnabled)
            }
            .tabItem { Label("Playback", systemImage: "play.rectangle") }

            Form {
                LabeledContent("Videos learned from", value: library.totalInteractions.formatted())
                LabeledContent("Top interests", value: library.topInterests(limit: 5).joined(separator: ", "))
                Button("Reset Recommendations…", role: .destructive) { confirmingReset = true }
            }
            .tabItem { Label("Recommendations", systemImage: "sparkles") }
            .onAppear { library.refreshSharedStats() }
            .confirmationDialog("Reset what FlowNeuro has learned?", isPresented: $confirmingReset) {
                Button("Reset", role: .destructive) { library.resetRecommendations() }
            } message: {
                Text("Your subscriptions and history stay. Home starts learning from scratch.")
            }

            Form {
                Text("Link this Mac to the Flow Android app. Coming in step 4.")
                    .foregroundStyle(.secondary)
            }
            .tabItem { Label("Sync", systemImage: "arrow.triangle.2.circlepath") }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 260)
    }
}
