import SwiftUI

/// The Settings window (Flow > Settings…, or ⌘,).
///
/// `@AppStorage` saves a value in UserDefaults automatically, so it survives
/// relaunches with no extra code.
struct SettingsView: View {
    @AppStorage("sponsorBlockEnabled") private var sponsorBlockEnabled = true
    @AppStorage("preferredQuality") private var preferredQuality = "1080p"

    var body: some View {
        TabView {
            Form {
                Picker("Preferred quality", selection: $preferredQuality) {
                    ForEach(["1080p", "720p", "480p", "360p"], id: \.self) { Text($0) }
                }
                Toggle("Skip sponsors with SponsorBlock", isOn: $sponsorBlockEnabled)
            }
            .tabItem { Label("Playback", systemImage: "play.rectangle") }

            Form {
                Text("Link this Mac to the Flow Android app. Coming in step 4.")
                    .foregroundStyle(.secondary)
            }
            .tabItem { Label("Sync", systemImage: "arrow.triangle.2.circlepath") }
        }
        .formStyle(.grouped)
        .frame(width: 450, height: 250)
    }
}
