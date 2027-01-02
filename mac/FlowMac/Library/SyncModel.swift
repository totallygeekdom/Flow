import FlowCore
import FlowShared
import Foundation
import Observation

/// Sync with your other devices (Android's "Linked devices"): pairing, and the local-network link.
/// The protocol, encryption, merging, and the Flow server and WebDAV clients are Android's own code in mac/SharedCore.
@MainActor
@Observable
final class SyncModel {
    struct Device: Identifiable {
        let id: String
        let name: String
        let platform: String
    }

    /// What the pairing sheet shows: first the code, then the digits to compare.
    struct Pairing: Identifiable {
        let id = UUID()
        var code: String?
        var digits: String?
    }

    private(set) var isLinked = false
    private(set) var devices: [Device] = []
    private(set) var lastSynced: Date?
    /// Another device took this Mac out of the group.
    private(set) var isRemoved = false
    /// The group's WebDAV folder, or nil for a group that syncs over this network only.
    private(set) var folder: String?
    /// The group's Flow sync server, or nil.
    private(set) var server: String?
    /// The folder refused the login, so nothing is sent to it until it is entered again.
    private(set) var needsLogin = false
    private(set) var isSyncing = false
    private(set) var message: String?
    var pairing: Pairing?

    /// Android's "Sync automatically": on opening, after changes, every hour and when devices meet.
    static let automaticKey = "syncAutomatically"
    private var automatic: Bool { UserDefaults.standard.object(forKey: Self.automaticKey) as? Bool ?? true }

    /// Set once at launch.
    @ObservationIgnored var playOn: PlayOnModel?
    /// Per device: "ask", "allowed" or "declined" (Android's "Playback from this device").
    private(set) var consent: [String: String] = [:]
    private let library: LibraryModel
    private var core: SharedSync?
    private let discovery = SyncDiscovery()
    private var serving: Task<Void, Never>?
    private var pendingPush: Task<Void, Never>?
    private var answer: CheckedContinuation<Bool, Never>?
    private var started = false

    private static let support = FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Flow", isDirectory: true)
    private static let directory = support.appendingPathComponent("Sync", isDirectory: true)

    init(library: LibraryModel) {
        self.library = library
        library.onSaved = { [weak self] in self?.pushSoon() }
        library.onReplaced = { [weak self] in Task { await self?.leaveAfterReplacing() } }
    }

    private func shared() -> SharedSync {
        if let core { return core }
        let new = SharedSync(directory: Self.directory.path, keys: SyncKeychain(), host: SyncLibrary(library: library),
                             logins: SyncKeychain(SyncKeyStore(account: SyncKeyStore.webDavAccount)))
        new.automatic = automatic
        core = new
        return new
    }

    /// Once per launch. Nothing is created until this Mac has been linked.
    func start() async {
        guard !started else { return }
        started = true
        discovery.onFound = { [weak self] name, host, port, tag in
            Task { @MainActor in
                try? await self?.core?.found(serviceName: name, host: host, port: Int32(port), tag: tag)
                await self?.refresh()
            }
        }
        guard FileManager.default.fileExists(atPath: Self.directory.path) else { return }
        // A library that was replaced, or couldn't be read, is missing records that were never
        // removed. Syncing it would delete them on your other devices.
        if library.mustLeaveSync {
            await leaveAfterReplacing()
            return
        }
        await refresh()
        // Listening even with automatic sync off, so "Play on" reaches this Mac.
        if isLinked {
            serve()
            await attachPlayOn()
        }
    }

    private func attachPlayOn() async {
        await playOn?.attach(to: shared())
    }

    /// False when sync's own records couldn't be read, so whether this Mac is linked is unknown.
    @discardableResult
    func refresh() async -> Bool {
        if core == nil, !FileManager.default.fileExists(atPath: Self.directory.path) { return true }
        let core = shared()
        do {
            isLinked = try await core.isLinked().boolValue
            let status = try await core.status()
            devices = status.devices.map { Device(id: $0.id, name: $0.name, platform: $0.platform) }
            if status.lastSyncedMs > 0 {
                lastSynced = Foundation.Date(timeIntervalSince1970: Double(status.lastSyncedMs) / 1000)
            }
            isRemoved = status.problem == "removed"
            needsLogin = status.problem == "login"
            folder = status.folder
            server = status.server
            if let problem = status.problem, !isRemoved, !needsLogin { message = problem }
            var answers: [String: String] = [:]
            for device in devices { answers[device.id] = try await core.consent(did: device.id) }
            consent = answers
            return true
        } catch {
            message = error.localizedDescription
            return false
        }
    }

    // MARK: Pairing

    /// Shows a code for the phone to scan. A copy of the library is saved first.
    func pair() async {
        message = nil
        do {
            try library.copyBeforeSync()
        } catch {
            message = "Couldn't save a copy of your library, so nothing was linked: \(error.localizedDescription)"
            return
        }
        pairing = Pairing()
        let screen = SyncPairingScreen(
            code: { [weak self] code in self?.pairing?.code = code },
            matches: { [weak self] digits in await self?.compare(digits) ?? false })
        do {
            try await shared().pair(deviceName: Host.current().localizedName ?? "Mac", screen: screen)
            pairing = nil
            await refresh()
            serve()
            await attachPlayOn()
        } catch {
            // Closing the sheet cancels, which needs no message.
            if pairing != nil { message = "Linking failed: \(error.localizedDescription)" }
            pairing = nil
        }
    }

    private func compare(_ digits: String) async -> Bool {
        guard pairing != nil else { return false }
        pairing?.digits = digits
        return await withCheckedContinuation { answer = $0 }
    }

    /// The answer to "does your phone show the same digits?".
    func confirm(_ matches: Bool) {
        answer?.resume(returning: matches)
        answer = nil
    }

    func cancelPairing() {
        pairing = nil
        confirm(false)
        core?.cancelPairing()
    }

    // MARK: Syncing

    /// Advertises this Mac and listens. Starts over each hour, when the advertised tag changes.
    private func serve() {
        serving?.cancel()
        serving = Task { [weak self] in
            while !Task.isCancelled {
                await self?.listen()
                if self?.automatic == true { await self?.exchange() }
                await self?.refresh()
                let hour = 3600.0
                let left = hour - Foundation.Date().timeIntervalSince1970.truncatingRemainder(dividingBy: hour)
                try? await Task.sleep(for: .seconds(left + 1))
            }
        }
    }

    private func listen() async {
        do {
            let last = Int32(UserDefaults.standard.integer(forKey: "syncLastPort"))
            guard let service = try await shared().start(lastPort: last) else { return }
            UserDefaults.standard.set(Int(service.port), forKey: "syncLastPort")
            discovery.start(name: service.name, port: Int(service.port), tag: service.tag)
        } catch {
            message = error.localizedDescription
        }
    }

    private func stopServing() {
        serving?.cancel()
        serving = nil
        discovery.stop()
        core?.stop()
    }

    private func exchange() async {
        do {
            _ = try await shared().syncNow()
        } catch {
            message = error.localizedDescription
        }
        await refresh()
    }

    /// "Sync now". With automatic sync off, this Mac is only reachable while this runs.
    func syncNow() async {
        guard isLinked, !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }
        message = nil
        if serving == nil { await listen() }
        await exchange()
        if serving == nil {
            try? await Task.sleep(for: .seconds(30))
            discovery.stop()
            core?.stop()
            await refresh()
        }
    }

    /// Sends what changed here shortly after it changes.
    private func pushSoon() {
        guard isLinked, automatic, serving != nil else { return }
        pendingPush?.cancel()
        pendingPush = Task { [weak self] in
            try? await Task.sleep(for: .seconds(10))
            if !Task.isCancelled { await self?.exchange() }
        }
    }

    func setAutomatic(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: Self.automaticKey)
        core?.automatic = on
        if isLinked { serve() }
    }

    /// Whether a device may play here and control playback; "ask" asks again next time.
    func setConsent(_ device: String, _ answer: String) async {
        do {
            try await shared().setConsent(did: device, answer: answer)
            consent[device] = answer
        } catch {
            message = error.localizedDescription
        }
    }

    /// The folder's new user name and password, after it refused the saved ones.
    func updateLogin(user: String, password: String) async {
        message = nil
        do {
            guard try await shared().updateLogin(user: user, password: password).boolValue else {
                message = "That folder no longer holds this group."
                return
            }
            await refresh()
            await syncNow()
        } catch {
            message = error.localizedDescription
        }
    }

    // MARK: Leaving

    func leave() async {
        stopServing()
        pendingPush?.cancel()
        playOn?.detach()
        do {
            let told = try await shared().leave().boolValue
            SyncKeyStore().delete()
            SyncKeyStore(account: SyncKeyStore.webDavAccount).delete()
            library.didLeaveSync()
            isLinked = false
            devices = []
            lastSynced = nil
            isRemoved = false
            needsLogin = false
            folder = nil
            server = nil
            message = told ? nil : "Your other devices couldn't be told. Remove this Mac under Linked devices on one of them."
        } catch {
            message = error.localizedDescription
        }
    }

    private func leaveAfterReplacing() async {
        // Unknown: stay blocked, and try again at the next launch.
        guard await refresh() else { return }
        guard isLinked else {
            library.didLeaveSync()
            return
        }
        await leave()
        message = "This Mac left your linked devices because its library was replaced. Link it again to sync."
    }
}
