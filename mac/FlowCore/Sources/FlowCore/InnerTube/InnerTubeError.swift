import Foundation

public enum InnerTubeError: Error, LocalizedError, Equatable {
    case http(status: Int)
    case unplayable(reason: String)
    case noPlayableStream

    public var errorDescription: String? {
        switch self {
        case .http(let status): "YouTube answered with HTTP \(status)."
        case .unplayable(let reason): reason
        case .noPlayableStream: "YouTube didn't offer a stream this Mac can play."
        }
    }
}
