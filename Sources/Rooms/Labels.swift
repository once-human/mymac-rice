import AppKit

/// Shows your room names in place of "Desktop 1", "Desktop 2" and so on in Mission Control.
/// macOS can't rename desktops, so this asks Accessibility where each label is, then covers only the word
/// with a picture of the bar behind it (from the bar folder) and writes the name there.
@MainActor final class Labels {
    private var timer: Timer?, manager: AXUIElement?, isOpen = false, last = "", pictures: [String: CGImage] = [:]

    private lazy var panel: NSPanel = {
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false; p.ignoresMouseEvents = true; p.hidesOnDeactivate = false
        p.level = .statusBar; p.animationBehavior = .none
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        p.contentView = NSView(); p.contentView!.wantsLayer = true
        return p
    }()

    func start() { if AXIsProcessTrusted(), timer == nil { watch(every: 0.05) } }

    private func watch(every seconds: Double) {
        timer?.invalidate()
        let t = Timer(timeInterval: seconds, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }
        t.tolerance = seconds / 5; RunLoop.main.add(t, forMode: .common); timer = t
    }

    private func look() {
        // On macOS 27 Mission Control belongs to WindowManager.
        if manager == nil, let pid = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.WindowManager").first?.processIdentifier {
            manager = AXUIElementCreateApplication(pid); AXUIElementSetMessagingTimeout(manager!, 0.2)
        }
        guard let manager else { return }
        var value: CFTypeRef?
        if AXUIElementCopyAttributeValue(manager, kAXChildrenAttribute as CFString, &value) == .invalidUIElement { self.manager = nil }
        let display = (value as? [AXUIElement] ?? []).first { text($0, kAXIdentifierAttribute) == "mc.display" }
        if (display != nil) != isOpen { isOpen = display != nil; watch(every: isOpen ? 1.0 / 60 : 0.05) }
        guard let display, let room = Spaces.current().flatMap({ n in Room.all.first { $0.id == n } }), usual(room) else { hide(); return }
        draw(display, on: room)
    }
    private func hide() { if !last.isEmpty { last = ""; panel.orderOut(nil) } }

    /// The bar pictures only match the room's own wallpaper in Dark Mode on the built-in screen size.
    private func usual(_ room: Room) -> Bool {
        guard let screen = NSScreen.screens.first, screen.frame.size == CGSize(width: 1680, height: 1050),
              let url = NSWorkspace.shared.desktopImageURL(for: screen) else { return false }
        // Apple's own wallpapers come back as a .heic in another folder, so compare names only.
        let same = url.deletingPathExtension().lastPathComponent == URL(filePath: room.wallpaper).deletingPathExtension().lastPathComponent
        return same && NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    }

    private func draw(_ display: AXUIElement, on room: Room) {
        guard let bar = children(display).first(where: { text($0, kAXIdentifierAttribute) == "mc.spaces" }), let screen = NSScreen.screens.first,
              let list = children(bar).first(where: { text($0, kAXIdentifierAttribute) == "mc.spaces.list" }) else { hide(); return }
        let large = frame(bar).height > 60, buttons = children(list)
        let known: [Double] = large ? [488, 664, 840, 1016, 1192] : [660.5, 748.5, 838, 928, 1018]
        // The origin Accessibility gives is really the button's middle.
        let middles = buttons.map { frame($0).minX }
        // Extra desktops or full-screen apps move the labels, and the pictures no longer fit.
        guard middles.count == known.count, zip(middles, known).allSatisfy({ abs($0 - $1) < 1 }),
              let picture = picture("\(room.id)-\(large ? "large" : "small")") else { hide(); return }
        let state = "\(room.id) \(large)"
        guard state != last else { return }
        let first = last.isEmpty; last = state
        CATransaction.begin(); CATransaction.setDisableActions(true)
        panel.setFrame(screen.frame, display: false)
        let words = zip(Room.all, known).map { word($0, at: $1, large: large, on: picture, height: screen.frame.height) }
        // Apple's labels slide into place first, so the names wait for them and then fade in.
        let fade = CABasicAnimation(keyPath: "opacity"); fade.fromValue = 0; fade.toValue = 1; fade.duration = 0.08
        fade.beginTime = CACurrentMediaTime() + (first ? 0.12 : 0.34); fade.fillMode = .backwards
        for w in words { w.add(fade, forKey: "fade") }
        panel.contentView!.layer!.sublayers = words
        CATransaction.commit()
        if first { panel.orderFrontRegardless() }
    }

    /// One word: the bar behind it, then the name in Apple's lettering.
    private func word(_ room: Room, at middle: Double, large: Bool, on picture: CGImage, height: Double) -> CALayer {
        let top = large ? 124.0 : 11.0, start = large ? 121.0 : 11.0, size = CGSize(width: 72, height: large ? 15 : 18)
        let crop = picture.cropping(to: CGRect(x: (middle - 36 - 400) * 2, y: (top - start) * 2, width: size.width * 2, height: size.height * 2))!
        let g = CGContext(data: nil, width: crop.width, height: crop.height, bitsPerComponent: 8, bytesPerRow: 0, space: crop.colorSpace!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        g.draw(crop, in: CGRect(x: 0, y: 0, width: crop.width, height: crop.height)); g.scaleBy(x: 2, y: 2)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: room.name, attributes: [.font: NSFont.systemFont(ofSize: large ? 11.6 : 13.4), .foregroundColor: NSColor.white]))
        g.textPosition = CGPoint(x: (size.width - CTLineGetTypographicBounds(line, nil, nil, nil)) / 2, y: top + size.height - (large ? 134.3 : 25.2)); CTLineDraw(line, g)
        let l = CALayer(); l.contents = g.makeImage(); l.contentsScale = 2
        l.frame = CGRect(x: middle - 36, y: height - top - size.height, width: size.width, height: size.height); return l
    }
    private func picture(_ name: String) -> CGImage? {
        if let p = pictures[name] { return p }
        let p = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "bar").flatMap { NSImage(contentsOf: $0) }?.cgImage(forProposedRect: nil, context: nil, hints: nil)
        pictures[name] = p; return p
    }

    private func get(_ e: AXUIElement, _ k: String) -> CFTypeRef? { var v: CFTypeRef?; AXUIElementCopyAttributeValue(e, k as CFString, &v); return v }
    private func text(_ e: AXUIElement, _ k: String) -> String? { get(e, k) as? String }
    private func children(_ e: AXUIElement) -> [AXUIElement] { get(e, kAXChildrenAttribute) as? [AXUIElement] ?? [] }
    private func frame(_ e: AXUIElement) -> CGRect { var r = CGRect.zero; if let v = get(e, "AXFrame") { AXValueGetValue(v as! AXValue, .cgRect, &r) }; return r }
}
