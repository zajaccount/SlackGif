import AppKit

/// Floating panel showing an animated GIF that can be dragged out as a file.
/// Used only for GIF results (Slack flattens pasted GIFs, so drag-drop is the only way).
final class ThumbnailWindow {
    private static var current: ThumbnailWindow?

    private let panel: NSPanel
    private var autoHideWork: DispatchWorkItem?

    static func show(gifURL: URL) {
        DispatchQueue.main.async {
            current?.close()
            current = ThumbnailWindow(gifURL: gifURL)
            current?.panel.orderFrontRegardless()
        }
    }

    private init(gifURL: URL) {
        let size = NSSize(width: 240, height: 180)
        let screen = NSScreen.main?.visibleFrame ?? .zero
        let origin = NSPoint(
            x: screen.maxX - size.width - 20,
            y: screen.minY + 20
        )
        panel = NSPanel(
            contentRect: NSRect(origin: origin, size: size),
            styleMask: [.nonactivatingPanel, .titled, .closable, .utilityWindow],
            backing: .buffered,
            defer: false
        )
        panel.title = "Drag GIF to Slack"
        panel.level = .floating
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let imageView = DraggableImageView(
            frame: NSRect(x: 0, y: 0, width: size.width, height: size.height - 22)
        )
        imageView.fileURL = gifURL
        imageView.image = NSImage(contentsOf: gifURL)
        imageView.animates = true
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.autoresizingMask = [.width, .height]
        imageView.wantsLayer = true
        imageView.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        imageView.onDragEnded = { [weak self] in self?.scheduleAutoHide(after: 0.5) }
        panel.contentView = imageView

        scheduleAutoHide(after: 15.0)
    }

    private func scheduleAutoHide(after seconds: TimeInterval) {
        autoHideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.close() }
        autoHideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    fileprivate func close() {
        autoHideWork?.cancel()
        panel.orderOut(nil)
        if ThumbnailWindow.current === self { ThumbnailWindow.current = nil }
    }
}

private final class DraggableImageView: NSImageView, NSDraggingSource {
    var fileURL: URL?
    var onDragEnded: (() -> Void)?
    private var dragOrigin: NSPoint?

    override func mouseDown(with event: NSEvent) {
        dragOrigin = event.locationInWindow
    }

    override func mouseDragged(with event: NSEvent) {
        guard let fileURL,
              let dragOrigin,
              hypot(event.locationInWindow.x - dragOrigin.x,
                    event.locationInWindow.y - dragOrigin.y) > 3
        else { return }

        let item = NSDraggingItem(pasteboardWriter: fileURL as NSURL)
        let dragSize = NSSize(width: 160, height: 110)
        let local = convert(event.locationInWindow, from: nil)
        let dragRect = NSRect(
            x: local.x - dragSize.width / 2,
            y: local.y - dragSize.height / 2,
            width: dragSize.width,
            height: dragSize.height
        )
        item.setDraggingFrame(dragRect, contents: self.image)
        beginDraggingSession(with: [item], event: event, source: self)
        self.dragOrigin = nil
    }

    func draggingSession(_ session: NSDraggingSession,
                         sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        return .copy
    }

    func draggingSession(_ session: NSDraggingSession,
                         endedAt screenPoint: NSPoint,
                         operation: NSDragOperation) {
        onDragEnded?()
    }
}
