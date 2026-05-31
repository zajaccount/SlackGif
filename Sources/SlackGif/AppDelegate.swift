import AppKit
import UserNotifications

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let hotkeys = HotkeyManager()
    private let recorder = Recorder()
    private var statusItem: NSStatusItem!
    private var statusLabel: NSMenuItem!

    /// Which hotkey started the current recording (so the same hotkey toggles it off).
    private var activeRecordingHotkey: HotkeyManager.Action?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        buildStatusItem()
        updateUI(recording: nil)

        hotkeys.register { [weak self] action in
            self?.handle(action)
        }
    }

    // MARK: - Routing

    private func handle(_ action: HotkeyManager.Action) {
        // If a recording is in progress, only the SAME hotkey stops it.
        if let active = activeRecordingHotkey {
            if action == active {
                stopActiveRecording()
            }
            return
        }

        switch action {
        case .fullVideo:   startVideo(region: nil, hotkey: action)
        case .regionVideo: pickRegion { rect in self.startVideo(region: rect, hotkey: action) }
        case .fullGif:     startGif(region: nil, hotkey: action)
        case .regionGif:   pickRegion { rect in self.startGif(region: rect, hotkey: action) }
        case .fullShot:    takeScreenshot(region: false)
        case .regionShot:  takeScreenshot(region: true)
        }
    }

    private func pickRegion(_ then: @escaping (CGRect) -> Void) {
        RegionOverlay.select { rect in
            guard let rect else { return }
            DispatchQueue.main.async { then(rect) }
        }
    }

    // MARK: - Video

    private func startVideo(region: CGRect?, hotkey: HotkeyManager.Action) {
        activeRecordingHotkey = hotkey
        updateUI(recording: "Recording video…")
        Task {
            do {
                try await recorder.start(mode: .mp4, region: region)
            } catch {
                self.activeRecordingHotkey = nil
                self.updateUI(recording: nil)
                self.notify(title: "Video start failed", body: error.localizedDescription)
            }
        }
    }

    // MARK: - GIF

    private func startGif(region: CGRect?, hotkey: HotkeyManager.Action) {
        activeRecordingHotkey = hotkey
        updateUI(recording: "Recording GIF…")
        Task {
            do {
                try await recorder.start(mode: .gif, region: region)
            } catch {
                self.activeRecordingHotkey = nil
                self.updateUI(recording: nil)
                self.notify(title: "GIF start failed", body: error.localizedDescription)
            }
        }
    }

    // MARK: - Stop

    private func stopActiveRecording() {
        let wasGif: Bool
        switch activeRecordingHotkey {
        case .fullGif, .regionGif: wasGif = true
        default: wasGif = false
        }
        activeRecordingHotkey = nil
        Task {
            let url = await recorder.stop()
            self.updateUI(recording: nil)
            guard let url else {
                self.notify(title: "Save failed", body: "No file produced.")
                return
            }
            ClipStorage.prune()
            if wasGif {
                ThumbnailWindow.show(gifURL: url)
                self.notify(title: "GIF ready — drag from preview", body: url.lastPathComponent)
            } else {
                self.copyToClipboard(url)
                self.notify(title: "Video ready — ⌘V in Slack", body: url.lastPathComponent)
            }
        }
    }

    // MARK: - Screenshots

    private func takeScreenshot(region: Bool) {
        DispatchQueue.global(qos: .userInitiated).async {
            let result = region ? ScreenshotCapture.region() : ScreenshotCapture.full()
            DispatchQueue.main.async {
                guard let url = result else {
                    if region {
                        // user cancelled — silent
                    } else {
                        self.notify(title: "Screenshot failed", body: "screencapture returned nothing.")
                    }
                    return
                }
                ClipStorage.prune()
                self.copyToClipboard(url)
                self.notify(title: "Screenshot — ⌘V in Slack", body: url.lastPathComponent)
            }
        }
    }

    // MARK: - Clipboard

    private func copyToClipboard(_ fileURL: URL) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([fileURL as NSURL])
    }

    // MARK: - Menu bar

    private func buildStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let btn = statusItem.button {
            btn.image = NSImage(systemSymbolName: "record.circle", accessibilityDescription: "SlackGif")
        }

        let menu = NSMenu()
        statusLabel = NSMenuItem(title: "Idle", action: nil, keyEquivalent: "")
        statusLabel.isEnabled = false
        menu.addItem(statusLabel)
        menu.addItem(.separator())

        menu.addItem(NSMenuItem(title: "Record Full Video        ⌃⌥⌘J",
                                action: #selector(menuFullVideo), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Record Region Video      ⌃⌥⌘I",
                                action: #selector(menuRegionVideo), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Record Full GIF          ⌃⌥⌘L",
                                action: #selector(menuFullGif), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Record Region GIF        ⌃⌥⌘P",
                                action: #selector(menuRegionGif), keyEquivalent: ""))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Screenshot Full          ⌃⌥⌘K",
                                action: #selector(menuFullShot), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Screenshot Region        ⌃⌥⌘O",
                                action: #selector(menuRegionShot), keyEquivalent: ""))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Open Folder",
                                action: #selector(menuOpenFolder), keyEquivalent: ""))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit SlackGif",
                                action: #selector(menuQuit), keyEquivalent: "q"))

        for item in menu.items where item.action != nil {
            item.target = self
        }
        statusItem.menu = menu
    }

    private func updateUI(recording label: String?) {
        DispatchQueue.main.async {
            self.statusLabel.title = label ?? "Idle"
            if let btn = self.statusItem.button {
                btn.image = NSImage(systemSymbolName: label != nil ? "record.circle.fill" : "record.circle",
                                    accessibilityDescription: "SlackGif")
            }
        }
    }

    // MARK: - Menu handlers

    @objc private func menuFullVideo()   { handle(.fullVideo) }
    @objc private func menuRegionVideo() { handle(.regionVideo) }
    @objc private func menuFullGif()     { handle(.fullGif) }
    @objc private func menuRegionGif()   { handle(.regionGif) }
    @objc private func menuFullShot()    { handle(.fullShot) }
    @objc private func menuRegionShot()  { handle(.regionShot) }
    @objc private func menuOpenFolder()  { NSWorkspace.shared.open(ClipStorage.folder) }
    @objc private func menuQuit()        { NSApp.terminate(nil) }

    // MARK: - Notifications

    private func notify(title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        let req = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req)
    }
}
