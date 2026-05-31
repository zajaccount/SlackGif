import Foundation

enum ScreenshotCapture {
    /// Full-screen PNG. Saves to ClipStorage. Returns URL on success.
    static func full() -> URL? {
        let url = ClipStorage.newScreenshotURL()
        return run(args: ["-t", "png", "-x", url.path], url: url)
    }

    /// Interactive (native macOS crosshair) PNG. User can press Esc to cancel.
    /// Blocks on the background queue caller until user finishes.
    static func region() -> URL? {
        let url = ClipStorage.newScreenshotURL()
        return run(args: ["-i", "-t", "png", "-x", url.path], url: url)
    }

    private static func run(args: [String], url: URL) -> URL? {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        task.arguments = args
        do { try task.run() } catch { return nil }
        task.waitUntilExit()
        // screencapture exits 0 even on Esc; check the file exists + non-empty
        guard FileManager.default.fileExists(atPath: url.path),
              (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) ?? 0 > 0
        else {
            try? FileManager.default.removeItem(at: url)
            return nil
        }
        return url
    }
}
