import Foundation

enum ClipStorage {
    static let maxFiles = 5
    static let recognizedExtensions: Set<String> = ["mp4", "gif", "png", "mov"]

    static var folder: URL {
        let url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("SlackGifs", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func newURL(extension ext: String, prefix: String) -> URL {
        let timestamp = DateFormatter.clipTimestamp.string(from: Date())
        return folder.appendingPathComponent("\(prefix)-\(timestamp).\(ext)")
    }

    static func newVideoURL() -> URL      { newURL(extension: "mp4", prefix: "clip") }
    static func newGifURL() -> URL        { newURL(extension: "gif", prefix: "gif")  }
    static func newScreenshotURL() -> URL { newURL(extension: "png", prefix: "shot") }

    static var latest: URL? {
        sortedFiles.first
    }

    /// Delete files beyond the maxFiles cap, oldest first.
    static func prune(max: Int = maxFiles) {
        let extras = sortedFiles.dropFirst(max)
        for old in extras {
            try? FileManager.default.removeItem(at: old)
        }
    }

    private static var sortedFiles: [URL] {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles])) ?? []
        return files
            .filter { recognizedExtensions.contains($0.pathExtension.lowercased()) }
            .sorted { a, b in
                let da = (try? a.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let db = (try? b.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return da > db
            }
    }
}

private extension DateFormatter {
    static let clipTimestamp: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyyMMdd-HHmmss"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()
}
