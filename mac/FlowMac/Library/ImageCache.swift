import Foundation

/// Android's artwork cache limit. Pictures are loaded through the system's shared URL cache, so that
/// is what gets the limit. Android's video cache has no counterpart: the Mac player keeps none.
enum ImageCache {
    /// In megabytes; 0 is Android's "Automatic", which leaves the size alone.
    static let key = "artworkCacheSizeMb"
    /// What the system gave the cache, read before anything changes it.
    private static let automatic = URLCache.shared.diskCapacity

    static func apply() {
        let system = automatic
        let megabytes = UserDefaults.standard.integer(forKey: "artworkCacheSizeMb")
        URLCache.shared.diskCapacity = megabytes > 0 ? megabytes * 1024 * 1024 : system
    }

    static var used: Int { URLCache.shared.currentDiskUsage }

    static func clear() { URLCache.shared.removeAllCachedResponses() }
}
