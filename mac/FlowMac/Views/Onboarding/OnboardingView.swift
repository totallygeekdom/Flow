import FlowCore
import SwiftUI

/// Android's onboarding screens. Its Artists step waits for music mode.
enum OnboardingStep: Int, CaseIterable {
    case welcome, interests, channels, alerts, importData, ready

    static let progressSteps: [OnboardingStep] = [.interests, .channels, .alerts, .importData]

    var symbol: String {
        switch self {
        case .welcome: "play.circle"
        case .interests: "sparkles"
        case .channels: "person.2"
        case .alerts: "bell"
        case .importData: "tray.and.arrow.down"
        case .ready: "checkmark.circle"
        }
    }
}

/// Laid out as Android's tablet version: the step's title beside what you choose.
struct OnboardingView: View {
    /// How many topics Android asks for before Continue works.
    private static let minimumTopics = 3

    var finished: () -> Void

    @State private var step = OnboardingStep.welcome
    /// In the order picked, which decides how much each counts.
    @State private var topics: [String] = []
    /// Channels subscribed here, and which of them had their bell turned on.
    @State private var added: [Channel] = []
    @State private var belled: Set<String> = []
    @State private var imports = 0
    @State private var isFinishing = false
    @State private var errorMessage: String?

    private var topicsLeft: Int { max(0, Self.minimumTopics - topics.count) }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            switch step {
            case .welcome, .ready:
                bookend
            default:
                HStack(spacing: 0) {
                    heading.frame(width: 260).padding(24)
                    Divider()
                    stepBody.frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            Divider()
            bottomBar
        }
        .frame(width: 760, height: 580)
        .alert("Setup", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("Skip Setup") { done() }
            Button("Try Again", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    @ViewBuilder
    private var topBar: some View {
        if let index = OnboardingStep.progressSteps.firstIndex(of: step) {
            HStack(spacing: 12) {
                ProgressView(value: Double(index + 1), total: Double(OnboardingStep.progressSteps.count))
                    .accessibilityLabel("Step \(index + 1) of \(OnboardingStep.progressSteps.count)")
                Button("Skip") { move(1) }
            }
            .padding([.horizontal, .top], 16)
            .padding(.bottom, 8)
        }
    }

    private var title: String {
        switch step {
        case .welcome: "Make Flow yours"
        case .interests: "What do you enjoy?"
        case .channels: "Find channels"
        case .alerts: "Never miss an upload"
        case .importData: "Import your data"
        case .ready: "You're all set"
        }
    }

    private var subtitle: String {
        switch step {
        case .welcome: "Videos around what you love. Setup takes a minute."
        case .interests:
            topicsLeft > 0
                ? "Pick at least \(Self.minimumTopics) topics to personalise your feed. \(topicsLeft) more to go."
                : "Great selection. You can always update this later in settings."
        case .channels: "Search for channels you already follow and subscribe in one tap."
        case .alerts: "Get a heads up when your channels post."
        case .importData: "Bring your subscriptions and history from your phone. Everything is optional."
        case .ready: "Your feed is ready. It gets sharper as you watch."
        }
    }

    private var heading: some View {
        VStack(spacing: 12) {
            Image(systemName: step.symbol).font(.system(size: 56)).foregroundStyle(.tint)
            Text(title).font(.title.bold())
            Text(subtitle).foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
    }

    private var bookend: some View {
        VStack(spacing: 20) {
            Spacer()
            heading.frame(maxWidth: 420)
            if step == .ready { summary }
            Spacer()
        }
        .padding(24)
        .frame(maxWidth: .infinity)
    }

    /// What was chosen; each opens its step again.
    private var summary: some View {
        HStack {
            Button(counted(topics.count, "interest")) { step = .interests }
            Button(counted(added.count, "channel")) { step = .channels }
            if imports > 0 {
                Button(counted(imports, "import")) { step = .importData }
            }
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.capsule)
    }

    private func counted(_ count: Int, _ noun: String) -> String {
        "\(count) \(noun)\(count == 1 ? "" : "s")"
    }

    @ViewBuilder
    private var stepBody: some View {
        switch step {
        case .interests: OnboardingInterests(topics: $topics)
        case .channels: OnboardingChannels(topics: topics, added: $added, belled: $belled)
        case .alerts: OnboardingAlerts()
        case .importData: OnboardingImport(imports: $imports)
        case .welcome, .ready: EmptyView()
        }
    }

    private var bottomBar: some View {
        HStack {
            if step == .welcome {
                Button("Restore a Backup") { step = .importData }
                Spacer()
                Button("Get Started") { move(1) }.keyboardShortcut(.defaultAction)
            } else {
                Button { move(-1) } label: { Image(systemName: "chevron.left") }
                    .hoverHelp("Back")
                    .accessibilityLabel("Back")
                Spacer()
                if isFinishing { ProgressView().controlSize(.small) }
                if step == .ready {
                    Button("Start Watching") { finish() }
                        .keyboardShortcut(.defaultAction)
                        .disabled(isFinishing)
                } else if step == .interests, topicsLeft > 0 {
                    Button("Pick \(topicsLeft) more") {}.disabled(true)
                } else {
                    Button("Continue") { move(1) }.keyboardShortcut(.defaultAction)
                }
            }
        }
        .controlSize(.large)
        .padding(16)
    }

    private func move(_ by: Int) {
        if let next = OnboardingStep(rawValue: step.rawValue + by) { step = next }
    }

    private func finish() {
        isFinishing = true
        Task {
            do {
                try await SharedRecommendations.completeOnboarding(topics)
                done()
            } catch {
                errorMessage = error.localizedDescription
            }
            isFinishing = false
        }
    }

    private func done() {
        UserDefaults.standard.set(true, forKey: "onboardingDone")
        UserDefaults.standard.removeObject(forKey: "onboardingStarted")
        finished()
    }
}
