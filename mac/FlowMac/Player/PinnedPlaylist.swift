import AVFoundation
import ObjectiveC

/// Hands AVPlayer a master playlist the app holds in memory. It's asked for under a made-up
/// scheme, which makes AVFoundation come here for it; everything the playlist lists is an
/// ordinary https address it loads by itself.
final class PinnedPlaylist: NSObject, AVAssetResourceLoaderDelegate {
    static let scheme = "flowpinned"
    nonisolated(unsafe) private static var owner: UInt8 = 0

    private let data: Data

    private init(_ playlist: String) {
        data = Data(playlist.utf8)
    }

    static func asset(_ playlist: String, userAgent: String) -> AVURLAsset {
        let asset = AVURLAsset(url: URL(string: "\(scheme)://video/master.m3u8")!, options: [
            "AVURLAssetHTTPHeaderFieldsKey": ["User-Agent": userAgent],
        ])
        let loader = PinnedPlaylist(playlist)
        asset.resourceLoader.setDelegate(loader, queue: .main)
        // The resource loader doesn't keep its delegate, so the asset does.
        objc_setAssociatedObject(asset, &owner, loader, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        return asset
    }

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader,
                        shouldWaitForLoadingOfRequestedResource request: AVAssetResourceLoadingRequest) -> Bool {
        if let about = request.contentInformationRequest {
            about.contentType = "public.m3u-playlist"
            about.contentLength = Int64(data.count)
            about.isByteRangeAccessSupported = true
        }
        if let wanted = request.dataRequest {
            let start = min(Int(wanted.requestedOffset), data.count)
            let end = wanted.requestsAllDataToEndOfResource ? data.count : min(start + wanted.requestedLength, data.count)
            wanted.respond(with: data.subdata(in: start..<end))
        }
        request.finishLoading()
        return true
    }
}
