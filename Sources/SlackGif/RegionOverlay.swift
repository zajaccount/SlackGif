import AppKit

/// Full-screen crosshair selector for the main display.
/// Returns a CGRect in **display points** (origin top-left, matching SCStream coordinates),
/// or nil if user cancels (Esc / right-click).
enum RegionOverlay {
    static func select(completion: @escaping (CGRect?) -> Void) {
        DispatchQueue.main.async {
            guard let screen = NSScreen.main else { completion(nil); return }
            let window = OverlayWindow(screen: screen, completion: completion)
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
    }
}

private final class OverlayWindow: NSWindow {
    private let completion: (CGRect?) -> Void
    private let targetScreen: NSScreen
    private var didFinish = false

    init(screen target: NSScreen, completion: @escaping (CGRect?) -> Void) {
        self.completion = completion
        self.targetScreen = target
        super.init(contentRect: target.frame,
                   styleMask: .borderless,
                   backing: .buffered,
                   defer: false)
        self.isOpaque = false
        self.backgroundColor = .clear
        self.level = .screenSaver
        self.ignoresMouseEvents = false
        self.acceptsMouseMovedEvents = true
        self.hasShadow = false
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]

        let view = OverlayView(frame: target.frame, screen: target) { [weak self] rect in
            self?.finish(rect: rect)
        }
        self.contentView = view
        view.window?.makeFirstResponder(view)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    fileprivate func finish(rect: CGRect?) {
        guard !didFinish else { return }
        didFinish = true
        completion(rect)
        orderOut(nil)
    }
}

private final class OverlayView: NSView {
    private let targetScreen: NSScreen
    private let onFinish: (CGRect?) -> Void
    private var startPoint: NSPoint?
    private var currentPoint: NSPoint?

    init(frame: NSRect, screen target: NSScreen, onFinish: @escaping (CGRect?) -> Void) {
        self.targetScreen = target
        self.onFinish = onFinish
        super.init(frame: frame)
        wantsLayer = true
        NSCursor.crosshair.push()
    }

    required init?(coder: NSCoder) { fatalError() }

    deinit { NSCursor.pop() }

    override var acceptsFirstResponder: Bool { true }
    override func becomeFirstResponder() -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        startPoint = convert(event.locationInWindow, from: nil)
        currentPoint = startPoint
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        currentPoint = convert(event.locationInWindow, from: nil)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        defer { startPoint = nil; currentPoint = nil }
        guard let s = startPoint, let c = currentPoint else {
            onFinish(nil); return
        }
        let viewRect = NSRect(
            x: min(s.x, c.x),
            y: min(s.y, c.y),
            width: abs(c.x - s.x),
            height: abs(c.y - s.y)
        )
        if viewRect.width < 4 || viewRect.height < 4 {
            onFinish(nil); return
        }
        onFinish(convertToDisplayPoints(viewRect))
    }

    override func rightMouseDown(with event: NSEvent) { onFinish(nil) }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 0x35 { // Escape
            onFinish(nil)
        }
    }

    /// Convert from view (bottom-left origin) → display points (top-left origin),
    /// which is what SCStreamConfiguration.sourceRect expects.
    private func convertToDisplayPoints(_ viewRect: NSRect) -> CGRect {
        let h = targetScreen.frame.height
        return CGRect(
            x: viewRect.origin.x,
            y: h - viewRect.origin.y - viewRect.height,
            width: viewRect.width,
            height: viewRect.height
        )
    }

    override func draw(_ dirtyRect: NSRect) {
        // Dim everything, cut out the selection (even-odd fill).
        let path = NSBezierPath(rect: bounds)
        path.windingRule = .evenOdd
        if let s = startPoint, let c = currentPoint {
            let sel = NSRect(
                x: min(s.x, c.x),
                y: min(s.y, c.y),
                width: abs(c.x - s.x),
                height: abs(c.y - s.y)
            )
            path.append(NSBezierPath(rect: sel))
            NSColor.black.withAlphaComponent(0.35).setFill()
            path.fill()
            NSColor.white.setStroke()
            NSBezierPath(rect: sel).stroke()

            let label = "\(Int(sel.width)) × \(Int(sel.height))"
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 11, weight: .medium),
                .foregroundColor: NSColor.white
            ]
            let size = (label as NSString).size(withAttributes: attrs)
            let x = sel.maxX - size.width - 4
            let y = sel.minY - size.height - 4
            (label as NSString).draw(at: NSPoint(x: x, y: max(2, y)), withAttributes: attrs)
        } else {
            NSColor.black.withAlphaComponent(0.25).setFill()
            path.fill()
        }
    }
}
