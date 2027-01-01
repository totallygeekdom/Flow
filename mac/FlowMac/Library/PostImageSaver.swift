import Foundation
import UniformTypeIdentifiers

/// Pictures saved from community posts, into Pictures/Flow/Posts as on Android.
enum PostImageSaver {
    /// "Channel - postId", which Android follows with the picture's number.
    static func baseName(channel: String, postId: String) -> String {
        let safe = channel.components(separatedBy: CharacterSet(charactersIn: "/:\\?%*|\"<>").union(.controlCharacters))
            .joined().prefix(40).trimmingCharacters(in: .whitespaces)
        return "\(safe.isEmpty ? "Flow" : safe) - \(postId)"
    }

    /// True once the picture is there, including when it was saved before.
    static func save(_ url: URL, as name: String) async -> Bool {
        let files = FileManager.default
        guard let pictures = files.urls(for: .picturesDirectory, in: .userDomainMask).first else { return false }
        let folder = pictures.appending(path: "Flow/Posts", directoryHint: .isDirectory)
        let present = (try? files.contentsOfDirectory(atPath: folder.path)) ?? []
        if present.contains(where: { ($0 as NSString).deletingPathExtension == name }) { return true }
        do {
            let (data, response) = try await URLSession.shared.data(from: SharedEngine.originalPostImage(url))
            guard (response as? HTTPURLResponse)?.statusCode == 200, !data.isEmpty else { return false }
            let type = response.mimeType.flatMap { UTType(mimeType: $0) }
            let suffix = type?.conforms(to: .image) == true ? type?.preferredFilenameExtension : nil
            try files.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: folder.appending(path: "\(name).\(suffix ?? "jpg")"), options: .atomic)
            return true
        } catch {
            return false
        }
    }
}
