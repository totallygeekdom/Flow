import FlowShared

/// Android's AI channel report, from mac/SharedCore.
enum SharedAiReport {
    enum Check {
        case ready(String)
        case listed(String)
        case noName, noHandle, lookupFailed
    }

    static func looksLikeCollaboration(_ channelName: String) -> Bool {
        FlowAiReport.shared.looksLikeCollaboration(channelName: channelName)
    }

    static func check(channelId: String) async -> Check {
        guard let found = try? await FlowAiReport.shared.check(channelId: channelId), !found.lookupFailed else {
            return .lookupFailed
        }
        guard let handle = found.handle else { return .noHandle }
        return found.listed.isEmpty ? .ready(handle) : .listed(found.listed)
    }

    /// Returns Android's message for how AiSList answered.
    static func submit(handle: String, videoId: String, name: String) async -> String {
        let failed = "Report failed, check your connection"
        guard let result = try? await FlowAiReport.shared.submit(handle: handle, videoId: videoId, name: name) else {
            return failed
        }
        return switch result {
        case .sent: "Reported, waiting for review"
        case .busy: "AiSList couldn't take the report, try again later"
        case .rateLimited: "Too many reports sent, try again later"
        case .rejected: "AiSList rejected the report"
        default: failed
        }
    }
}
