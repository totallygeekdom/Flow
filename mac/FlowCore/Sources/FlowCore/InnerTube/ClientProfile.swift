import Foundation

/// The identity a request presents to YouTube: which official app we claim to be.
///
/// Values are copied from the Android app's `innertube/models/YouTubeClient.kt`.
/// When YouTube breaks a client there, update the matching values here too.
public struct ClientProfile: Sendable, Hashable {
    public let name: String
    public let version: String
    /// Numeric id sent as the `X-YouTube-Client-Name` header.
    public let id: String
    public let userAgent: String
    public var osName: String?
    public var osVersion: String?
    public var deviceMake: String?
    public var deviceModel: String?
    public var platform: String?

    /// The desktop website. Used for search and browsing, where its responses are richest.
    public static let web = ClientProfile(
        name: "WEB",
        version: "2.20261123.08.00",
        id: "1",
        userAgent: "Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:140.0) Gecko/20100101 Firefox/140.0",
        platform: "DESKTOP"
    )

    /// The Apple Vision Pro app. The Android app's primary stream client: its stream URLs
    /// need no PO token and no signature decoding, so AVPlayer can play them directly.
    /// Stream URLs it returns must be fetched with this same user agent.
    public static let visionOS = ClientProfile(
        name: "VISIONOS",
        version: "1.02",
        id: "101",
        userAgent: "Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15",
        osName: "visionOS",
        osVersion: "26.5.23O471",
        deviceMake: "Apple",
        deviceModel: "RealityDevice17,1"
    )

    func context(gl: String, hl: String, visitorData: String?) -> [String: Any] {
        var client: [String: Any] = [
            "clientName": name,
            "clientVersion": version,
            "gl": gl,
            "hl": hl,
        ]
        client["osName"] = osName
        client["osVersion"] = osVersion
        client["deviceMake"] = deviceMake
        client["deviceModel"] = deviceModel
        client["platform"] = platform
        client["visitorData"] = visitorData
        return ["client": client]
    }
}
