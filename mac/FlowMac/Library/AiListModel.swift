import FlowCore
import Foundation
import Observation

/// The AI channel filter's switches (in UserDefaults) and what the shared core says about the list.
@MainActor
@Observable
final class AiListModel {
    private(set) var state = SharedAiList.State()

    @ObservationIgnored private var subscribed: [String] = []
    @ObservationIgnored private var applied = ""
    @ObservationIgnored private var queue: Task<Void, Never>?
    @ObservationIgnored private var observer: (any NSObjectProtocol)?

    init() {
        send { try await SharedAiList.start() }
        observer = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.apply() }
        }
        let started = queue
        Task { [weak self] in
            await started?.value
            var version: Int32 = 0
            while let next = try? await SharedAiList.nextState(after: version) {
                version = next.version
                guard let self else { return }
                state = next
            }
        }
    }

    /// Subscribed channels are never hidden or flagged.
    func follow(_ channelIds: [String]) {
        subscribed = channelIds
        apply()
    }

    private func apply() {
        let defaults = UserDefaults.profile
        let block = defaults.bool(forKey: "aiListBlockEnabled")
        let warn = defaults.bool(forKey: "aiListWarnEnabled")
        let allowed = defaults.string(forKey: "aiListAllowed") ?? ""
        let url = UserDefaults.standard.string(forKey: "aiListSourceUrl") ?? ""
        let key = UserDefaults.standard.string(forKey: "aiListSourceKey") ?? ""
        let ids = subscribed
        let next = "\(block) \(warn) \(allowed) \(url) \(key) \(ids.joined(separator: ","))"
        guard next != applied else { return }
        applied = next
        send {
            try await SharedAiList.configure(block: block, warn: warn, allowed: allowed, sourceUrl: url,
                                             sourceKey: key, subscribed: ids)
        }
    }

    /// "Suspected AI" for a card. Reading the version redraws it when the list changes.
    func warns(_ channelId: String?) -> Bool {
        guard state.version > 0, let channelId else { return false }
        return SharedAiList.warns(channelId)
    }

    func verdict(_ channelId: String, handle: String) -> String {
        guard state.version > 0 else { return "" }
        return SharedAiList.verdict(channelId, handle: handle)
    }

    /// "Show its videos": never hide or flag this channel.
    func allow(id: String, name: String, handle: String?) {
        let json = UserDefaults.profile.string(forKey: "aiListAllowed") ?? ""
        UserDefaults.profile.set(SharedAiList.allowing(json, id: id, name: name, handle: handle), forKey: "aiListAllowed")
    }

    func disallow(_ id: String) {
        let json = UserDefaults.profile.string(forKey: "aiListAllowed") ?? ""
        UserDefaults.profile.set(SharedAiList.disallowing(json, id: id), forKey: "aiListAllowed")
    }

    func resetHidden() {
        send { try await SharedAiList.resetHidden() }
    }

    private func send(_ work: @escaping @Sendable () async throws -> Void) {
        let previous = queue
        queue = Task {
            await previous?.value
            do { try await work() } catch { print("AI list failed: \(error)") }
        }
    }
}
