import AppKit
import ScreenCaptureKit

/// Keeps a window in view. macOS won't let one app hold another app's window in front, so while you're in another app
/// this shows a live picture of the pinned window, on top and in the same place. Click it and you're in the real window.
/// The picture stays on the window's own desktop.
@MainActor final class Pins {
    private var all: [Pin] = [], timer: Timer?, monitor: Any?, observers: [Any] = []
    var changed: () -> Void = {}
    var names: [String] { all.map(\.name) }
    var apps: Set<pid_t> { Set(all.map(\.pid)) }

    func toggle(_ app: NSRunningApplication) {
        guard let w = Window.front(app), let id = w.id else { NSSound.beep(); return }
        let name = app.localizedName ?? "Window"
        if let i = all.firstIndex(where: { $0.id == id }) { all.remove(at: i).stop(); Note.show("\(name) unpinned", "pin.slash"); update(); return }
        guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else {
            Note.show("Allow Rice under Screen Recording first", "lock"); return
        }
        Task {
            guard let p = await Pin(window: w, id: id, app: app, name: name) else { Note.show("Couldn't pin \(name)", "exclamationmark.triangle"); return }
            all.append(p); Note.show("\(name) pinned on top", "pin.fill"); update()
        }
    }
    func clear() { all.forEach { $0.stop() }; all = []; update() }

    private func update() {
        changed()
        let center = NSWorkspace.shared.notificationCenter
        if all.isEmpty {
            timer?.invalidate(); timer = nil
            if let monitor { NSEvent.removeMonitor(monitor) }; monitor = nil
            observers.forEach(center.removeObserver); observers = []
        } else if timer == nil {
            let t = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.check() } }
            t.tolerance = 0.05; RunLoop.main.add(t, forMode: .common); timer = t
            // A click elsewhere is about to cover the window, so the picture is up before that happens.
            monitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] _ in
                MainActor.assumeIsolated { let at = NSEvent.mouseLocation; self?.all.forEach { $0.clicked(at) } }
            }
            for n in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification] {
                observers.append(center.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.check() } })
            }
        }
        check()
    }

    private func check() {
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let closed = all.filter { !$0.follow(front) }
        guard !closed.isEmpty else { return }
        closed.forEach { $0.stop() }; all.removeAll { p in closed.contains { $0 === p } }; update()
    }
}

/// One pinned window and its live picture.
@MainActor final class Pin: NSObject, SCStreamOutput, SCStreamDelegate {
    let id: CGWindowID, name: String
    var pid: pid_t { app.processIdentifier }
    private let window: Window, app: NSRunningApplication, panel: NSPanel, picture = Picture()
    private var stream: SCStream!, size = CGSize.zero, opening = false, dead = false
    private var home: Set<UInt64> = []     // the desktop the window is on, or was on before it was minimised
    private var here: Set<UInt64> { home.intersection(Spaces.showing()) }

    init?(window: Window, id: CGWindowID, app: NSRunningApplication, name: String) async {
        self.window = window; self.id = id; self.app = app; self.name = name
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        super.init()
        guard let found = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false).windows.first(where: { $0.windowID == id }) else { return nil }
        size = found.frame.size
        stream = SCStream(filter: SCContentFilter(desktopIndependentWindow: found), configuration: Self.config(size), delegate: self)
        guard (try? stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: .main)) != nil, (try? await stream.startCapture()) != nil else { return nil }
        panel.level = .floating; panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = true; panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.contentView = picture; picture.open = { [weak self] in self?.enter($0) }
    }

    private static func config(_ s: CGSize) -> SCStreamConfiguration {
        let c = SCStreamConfiguration(), scale = NSScreen.main?.backingScaleFactor ?? 2
        c.width = Int(s.width * scale); c.height = Int(s.height * scale)
        c.minimumFrameInterval = CMTime(value: 1, timescale: 60); c.queueDepth = 4
        c.pixelFormat = kCVPixelFormatType_32BGRA; c.shouldBeOpaque = false
        c.showsCursor = false; c.ignoreShadowsSingleWindow = true; c.backgroundColor = .clear; c.capturesAudio = false
        return c
    }

    func stop() { dead = true; panel.orderOut(nil); let s = stream; Task { try? await s?.stopCapture() } }

    /// Shows or hides the picture and keeps it where the window is. False once the window is closed.
    func follow(_ front: pid_t?) -> Bool {
        if dead || app.isTerminated || window.gone { return false }
        if let f = window.frame, let main = NSScreen.screens.first, f.width > 1 {
            let r = NSRect(x: f.minX, y: main.frame.maxY - f.maxY, width: f.width, height: f.height)
            if panel.frame != r { panel.setFrame(r, display: true) }
            if f.size != size { size = f.size; let s = stream; Task { try? await s?.updateConfiguration(Self.config(f.size)) } }
        }
        if opening { return true }
        let on = Spaces.of(id); if !on.isEmpty { home = on }
        // A panel opens on the desktop you're looking at and stays there, so if the window has moved, take it down first.
        if panel.isVisible {
            let at = Spaces.of(CGWindowID(panel.windowNumber))
            if !at.isEmpty, at.isDisjoint(with: here.isEmpty ? home : here) { panel.orderOut(nil) }
        }
        if here.isEmpty { return true }     // you're on another desktop
        if front == app.processIdentifier { panel.orderOut(nil) } else { show() }
        return true
    }
    private func show() { if !panel.isVisible { panel.orderFrontRegardless() } }

    func clicked(_ at: NSPoint) { if !opening, !panel.isVisible, !here.isEmpty, !panel.frame.contains(at) { _ = follow(app.processIdentifier); show() } }

    /// Into the real window. The picture stays up until that window is really in front.
    private func enter(_ at: NSPoint) {
        guard !opening else { return }
        opening = true
        window.raise(); app.activate(); window.raise()
        settle(at, tries: 40)
    }
    private func settle(_ at: NSPoint, tries: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.012) { [self] in
            if isOnTop(at) {
                window.raise(); panel.orderOut(nil); opening = false
                // The click that opened it counts as a click in the window too.
                guard let main = NSScreen.screens.first, tries > 0 else { return }
                let p = CGPoint(x: at.x, y: main.frame.maxY - at.y)
                for t in [CGEventType.leftMouseDown, .leftMouseUp] { CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap) }
            } else if tries == 0 { opening = false } else { settle(at, tries: tries - 1) }
        }
    }
    /// Whether the real window is the one at this point, not counting our picture.
    private func isOnTop(_ at: NSPoint) -> Bool {
        guard app.isActive, let main = NSScreen.screens.first else { return false }
        let p = CGPoint(x: at.x, y: main.frame.maxY - at.y)
        for w in CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]] ?? [] where w[kCGWindowLayer] as? Int == 0 {
            if let b = w[kCGWindowBounds] as? NSDictionary, CGRect(dictionaryRepresentation: b)?.contains(p) == true { return w[kCGWindowNumber] as? CGWindowID == id }
        }
        return false
    }

    nonisolated func stream(_ s: SCStream, didOutputSampleBuffer b: CMSampleBuffer, of type: SCStreamOutputType) {
        guard let image = b.imageBuffer, let surface = CVPixelBufferGetIOSurface(image)?.takeUnretainedValue() else { return }
        nonisolated(unsafe) let frame = surface
        MainActor.assumeIsolated { picture.layer?.contents = frame }
    }
    nonisolated func stream(_ s: SCStream, didStopWithError error: any Error) { Task { @MainActor in dead = true } }
}

private final class Picture: NSView {
    var open: (NSPoint) -> Void = { _ in }
    override init(frame: NSRect) { super.init(frame: frame); wantsLayer = true; layer?.contentsGravity = .resize; layer?.actions = ["contents": NSNull(), "bounds": NSNull()] }
    required init?(coder: NSCoder) { fatalError() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseUp(with e: NSEvent) { open(NSEvent.mouseLocation) }
}

/// A short note near the bottom of the screen, like the volume one.
@MainActor enum Note {
    private static var panel: NSPanel?, hide: DispatchWorkItem?
    static func show(_ text: String, _ symbol: String) {
        hide?.cancel(); panel?.orderOut(nil)
        let label = NSTextField(labelWithString: text); label.font = .systemFont(ofSize: 15, weight: .medium)
        let icon = NSImageView(image: NSImage(systemSymbolName: symbol, accessibilityDescription: nil) ?? NSImage())
        let row = NSStackView(views: [icon, label]); row.spacing = 8; row.edgeInsets = NSEdgeInsets(top: 12, left: 18, bottom: 12, right: 18)
        let back = NSVisualEffectView(); back.material = .hudWindow; back.state = .active; back.wantsLayer = true; back.layer?.cornerRadius = 14; back.layer?.masksToBounds = true
        let size = row.fittingSize; back.frame.size = size; row.frame = back.bounds; back.addSubview(row)
        let p = NSPanel(contentRect: back.bounds, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .statusBar; p.isOpaque = false; p.backgroundColor = .clear; p.ignoresMouseEvents = true; p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]; p.contentView = back
        if let s = NSScreen.main?.visibleFrame { p.setFrameOrigin(NSPoint(x: s.midX - size.width / 2, y: s.minY + 90)) }
        p.orderFrontRegardless(); panel = p
        let h = DispatchWorkItem { NSAnimationContext.runAnimationGroup({ $0.duration = 0.25; p.animator().alphaValue = 0 }) { p.orderOut(nil) } }
        hide = h; DispatchQueue.main.asyncAfter(deadline: .now() + 1.4, execute: h)
    }
}
