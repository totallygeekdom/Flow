import Foundation

/// Bonjour (mDNS) for sync, as Android's LanDiscovery: advertises `_flow._tcp` and finds the others.
/// The sharing itself is Kotlin's, so this only announces its port and reports what it finds.
/// Used from the main thread, where Foundation also calls its delegates.
final class SyncDiscovery: NSObject, NetServiceDelegate, NetServiceBrowserDelegate {
    private static let type = "_flow._tcp."
    private var advertised: NetService?
    private var browser: NetServiceBrowser?
    private var resolving: [NetService] = []
    private var ownName = ""
    /// Name, address, port and the hour's tag of a service that answered.
    var onFound: ((String, String, Int, String?) -> Void)?

    func start(name: String, port: Int, tag: String) {
        stop()
        ownName = name
        let service = NetService(domain: "", type: Self.type, name: name, port: Int32(port))
        service.setTXTRecord(NetService.data(fromTXTRecord: ["v": Data("2".utf8), "t": Data(tag.utf8)]))
        service.publish()
        advertised = service
        let browser = NetServiceBrowser()
        browser.delegate = self
        browser.searchForServices(ofType: Self.type, inDomain: "")
        self.browser = browser
    }

    func stop() {
        advertised?.stop()
        advertised = nil
        browser?.stop()
        browser = nil
        resolving.forEach { $0.stop() }
        resolving = []
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
        guard service.name != ownName else { return }
        service.delegate = self
        resolving.append(service)
        service.resolve(withTimeout: 5)
    }

    func netServiceDidResolveAddress(_ service: NetService) {
        let tag = service.txtRecordData()
            .flatMap { NetService.dictionary(fromTXTRecord: $0)["t"] }
            .map { String(decoding: $0, as: UTF8.self) }
        let hosts = (service.addresses ?? []).compactMap(Self.host)
        // IPv4 first: a link-local IPv6 address needs an interface the other side may not take.
        guard let host = hosts.first(where: { !$0.contains(":") }) ?? hosts.first else { return }
        onFound?(service.name, host, service.port, tag)
        forget(service)
    }

    func netService(_ sender: NetService, didNotResolve errorDict: [String: NSNumber]) {
        forget(sender)
    }

    private func forget(_ service: NetService) {
        resolving.removeAll { $0 === service }
    }

    private static func host(_ address: Data) -> String? {
        var name = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        let status = address.withUnsafeBytes { raw -> Int32 in
            guard let base = raw.baseAddress?.assumingMemoryBound(to: sockaddr.self) else { return -1 }
            return getnameinfo(base, socklen_t(address.count), &name, socklen_t(name.count), nil, 0, NI_NUMERICHOST)
        }
        return status == 0 ? String(cString: name) : nil
    }
}
