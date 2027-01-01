import Foundation
import Network

/// What the current connection costs, for Android's "on Wi-Fi only" choices. A Mac's nearest
/// thing to mobile data is a phone's hotspot, and to Data Saver, Low Data Mode.
@MainActor
@Observable
final class NetworkCost {
    static let shared = NetworkCost()

    private(set) var isExpensive = false
    private(set) var isConstrained = false
    private let monitor = NWPathMonitor()

    private init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let expensive = path.isExpensive, constrained = path.isConstrained
            Task { @MainActor in
                self?.isExpensive = expensive
                self?.isConstrained = constrained
            }
        }
        monitor.start(queue: .global(qos: .utility))
    }
}
