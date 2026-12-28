import AppKit

/// Shows your room names in place of "Desktop 1", "Desktop 2" and so on in Mission Control.
///
/// macOS can't rename desktops, so this covers each word and writes the name there. The window sits in a space of
/// its own (see Above.swift), so macOS doesn't freeze it or slide it away while you switch desktops. The cover is
/// filled in live from the pixels on either side of the word, and the names follow the thumbnails frame by frame.
@MainActor final class Labels: NSObject {
    private var idle: Timer?, link: CADisplayLink?, manager: AXUIElement?, managerID: pid_t = 0
    private var openedAt = 0.0, closedAt: Double?, frameCount = 0, bar: Bar?, rows: [Row] = [], tilesSeen = false
    private struct Bar { var height: Double, spots: [(number: Int, x: Double, y: Double, size: CGSize)] }

    // Apple's lettering: SF 12 point, drawn 8/7 larger in the slim bar.
    private static let grown = 8.0 / 7, height = 240.0

    private let root = CALayer()
    private lazy var panel: NSPanel = {
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false; p.ignoresMouseEvents = true; p.hidesOnDeactivate = false
        p.level = .statusBar; p.animationBehavior = .none; p.collectionBehavior = [.stationary, .ignoresCycle]
        let v = NSView(); v.wantsLayer = true; p.contentView = v
        // AppKit resets the flip on a view's own layer, so everything sits in a flipped layer inside it.
        root.isGeometryFlipped = true; v.layer!.addSublayer(root)
        if let t = InpaintLayer.makeLiveSamplingTrigger() { root.addSublayer(t) }
        return p
    }()

    func start() {
        guard AXIsProcessTrusted(), idle == nil else { return }
        // The window is always there, empty and click-through. One that appeared mid-animation would be animated too.
        root.isHidden = true; place()
        NotificationCenter.default.addObserver(self, selector: #selector(place), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        let t = Timer(timeInterval: 0.016, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.wait() } }
        t.tolerance = 0.002; RunLoop.main.add(t, forMode: .common); idle = t
    }

    // MARK: Opening and closing

    /// One very cheap question, about 60 times a second: is Mission Control open?
    private func wait() {
        guard link == nil, isShowing(), let screen = NSScreen.screens.first else { return }
        openedAt = CACurrentMediaTime(); closedAt = nil; frameCount = 0; tilesSeen = false; bar = nil
        link = screen.displayLink(target: self, selector: #selector(tick)); link!.add(to: .main, forMode: .common)
        tick()
    }
    private func isShowing() -> Bool {
        if manager == nil, let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.WindowManager").first {
            managerID = app.processIdentifier; manager = AXUIElementCreateApplication(managerID); AXUIElementSetMessagingTimeout(manager!, 0.1)
        }
        guard let manager else { return false }
        var n = 0
        let e = AXUIElementGetAttributeValueCount(manager, kAXChildrenAttribute as CFString, &n)
        if e != .success && kill(managerID, 0) != 0 { self.manager = nil }
        return e == .success && n > 0
    }
    private func finish() {
        link?.invalidate(); link = nil
        CATransaction.begin(); CATransaction.setDisableActions(true); root.isHidden = true; CATransaction.commit()
    }
    @objc private func place() {
        guard let screen = NSScreen.screens.first else { return }
        panel.setFrame(CGRect(x: screen.frame.minX, y: screen.frame.maxY - Self.height, width: screen.frame.width, height: Self.height), display: true)
        root.frame = CGRect(x: 0, y: 0, width: screen.frame.width, height: Self.height)
        panel.orderFrontRegardless(); Above.lift(panel)
    }

    // MARK: Every frame

    @objc private func tick() {
        let now = CACurrentMediaTime()
        guard NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua else { finish(); return }
        if !isShowing() {      // closing: the slim bar takes about a tenth of a second to slide away
            let since = now - (closedAt ?? now); if closedAt == nil { closedAt = now }
            guard let bar, !tilesSeen, since < 0.11 else { finish(); return }
            draw(bar, tiles: [], slide: -10 - 360 * since); return
        }
        closedAt = nil
        let tiles = thumbnails()
        // The bar's plan only changes now and then, so it is read less often than the thumbnails.
        if bar == nil || frameCount % 4 == 0 || tiles.isEmpty == tilesSeen { bar = readBar() ?? bar }
        frameCount += 1; tilesSeen = !tiles.isEmpty
        guard let bar, !bar.spots.isEmpty else { return }
        if root.isHidden { openedAt = now }
        draw(bar, tiles: tiles, slide: -9.5 * exp(-(now - openedAt) / 0.055))
    }

    private func draw(_ bar: Bar, tiles: [CGRect], slide: Double) {
        guard let screen = NSScreen.screens.first else { return }

        CATransaction.begin(); CATransaction.setDisableActions(true); root.isHidden = false
        if rows.count < bar.spots.count { for _ in rows.count..<bar.spots.count { let r = Row(); rows.append(r); root.addSublayer(r) } }
        let here = Spaces.current() ?? 0
        let picture = Backing.picture(room: here, large: tilesSeen, screen: screen)
        for (i, row) in rows.enumerated() {
            guard i < bar.spots.count, let name = Room.all.first(where: { $0.id == bar.spots[i].number })?.name else { row.isHidden = true; continue }
            let spot = bar.spots[i]
            if tiles.count == bar.spots.count {
                // The slide eases out, so the next frame's place follows from where the thumbnail is and where it will stop.
                let tile = tiles[i], left = exp(-0.026 / 0.074), stopX = spot.x, stopY = spot.y + spot.size.height / 2
                let x = stopX + (tile.midX - stopX) * left, y = stopY + (tile.maxY - stopY) * left
                row.show(name, x: x, baseline: y - 7.1, grown: 1, above: 10.2, below: 4.5, picture: picture)
            } else if tiles.isEmpty && bar.height < 60 {
                // The bar slides down as Mission Control opens and up as it closes.
                row.show(name, x: spot.x - 0.25, baseline: bar.height - 14 + slide, grown: Self.grown, above: 12.5 + min(6, -slide), below: 5 + min(6, -slide * 0.6), picture: picture)
            }
        }
        CATransaction.commit()
    }

    // MARK: Reading Mission Control

    private func readBar() -> Bar? {
        guard let manager, let display = children(manager).first(where: { text($0, kAXIdentifierAttribute) == "mc.display" }),
              let strip = children(display).first(where: { text($0, kAXIdentifierAttribute) == "mc.spaces" }),
              let list = children(strip).first(where: { text($0, kAXIdentifierAttribute) == "mc.spaces.list" }) else { return nil }
        return Bar(height: frame(strip).height, spots: children(list).map { b in
            let f = frame(b), words = (text(b, kAXTitleAttribute) ?? "").split(separator: " ")
            // The origin Accessibility gives is really the middle.
            return (words.count == 2 ? Int(words[1]) ?? 0 : 0, f.minX, f.minY, f.size)
        })
    }
    /// The thumbnails are small windows of their own, and macOS reports where they really are while they move.
    private func thumbnails() -> [CGRect] {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return [] }
        let want = bar?.spots.first?.size ?? CGSize(width: 174, height: 129)
        return list.compactMap { w -> CGRect? in
            guard (w[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == managerID, let level = w[kCGWindowLayer as String] as? Int, level > 0, level < 19,
                  let d = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: d),
                  abs(r.width - want.width) < 5, abs(r.height - want.height) < 5 else { return nil }
            return r
        }.sorted { $0.midX < $1.midX }
    }
    private func get(_ e: AXUIElement, _ k: String) -> CFTypeRef? { var v: CFTypeRef?; AXUIElementCopyAttributeValue(e, k as CFString, &v); return v }
    private func text(_ e: AXUIElement, _ k: String) -> String? { get(e, k) as? String }
    private func children(_ e: AXUIElement) -> [AXUIElement] { get(e, kAXChildrenAttribute) as? [AXUIElement] ?? [] }
    private func frame(_ e: AXUIElement) -> CGRect { var r = CGRect.zero; if let v = get(e, "AXFrame") { AXValueGetValue(v as! AXValue, .cgRect, &r) }; return r }
}

/// One label: a saved picture of the bar, the live fill over it, and the name on top.
private final class Row: CALayer {
    private let still = CALayer(), fill = InpaintLayer(), word = CALayer()
    private var drawn = ""
    override init() { super.init(); [still, fill, word].forEach { addSublayer($0) } }
    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { nil }

    func show(_ name: String, x: Double, baseline: Double, grown: Double, above: Double, below: Double, picture: CGImage?) {
        isHidden = false
        let half = grown > 1 ? 37.0 : 33.0
        let cover = CGRect(x: ((x - half) * 2).rounded() / 2, y: ((baseline - above) * 2).rounded() / 2, width: half * 2, height: above + below)
        // Saved pictures start 400 points from the left and are 880 wide.
        still.isHidden = picture == nil; still.contents = picture; still.frame = cover
        still.contentsRect = CGRect(x: (cover.minX - 400) / 880, y: 0.2, width: cover.width / 880, height: 0.7)
        fill.frame = cover
        if drawn != "\(name) \(grown)" {
            drawn = "\(name) \(grown)"
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: name, attributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.white]))
            let w = CTLineGetTypographicBounds(line, nil, nil, nil) * grown, size = CGSize(width: ceil(w) + 4, height: 20)
            let g = CGContext(data: nil, width: Int(size.width * 2), height: 40, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            g.setAllowsFontSmoothing(false); g.setShouldSmoothFonts(false)
            g.scaleBy(x: 2, y: 2); g.translateBy(x: (size.width - w) / 2, y: 6); g.scaleBy(x: grown, y: grown); g.textPosition = .zero; CTLineDraw(line, g)
            word.contents = g.makeImage(); word.contentsScale = 2; word.bounds = CGRect(origin: .zero, size: size)
        }
        word.position = CGPoint(x: ((x - word.bounds.width / 2) * 2).rounded() / 2 + word.bounds.width / 2, y: ((baseline + 6) * 2).rounded() / 2 - 10)
    }
}

/// Saved pictures of the bar without its words, used under the live fill. They only fit each room's own wallpaper.
@MainActor private enum Backing {
    private static var saved: [String: CGImage] = [:], checked = (room: 0, at: 0.0, fits: false)
    static func picture(room: Int, large: Bool, screen: NSScreen) -> CGImage? {
        let now = CACurrentMediaTime()
        if checked.room != room || now - checked.at > 2 {
            let mine = Room.all.first { $0.id == room }.map { URL(filePath: $0.wallpaper).deletingPathExtension().lastPathComponent }
            let shown = NSWorkspace.shared.desktopImageURL(for: screen)?.deletingPathExtension().lastPathComponent
            checked = (room, now, mine != nil && mine == shown && screen.frame.size == CGSize(width: 1680, height: 1050))
        }
        guard checked.fits else { return nil }
        let name = "\(room)-\(large ? "large" : "small")"
        if saved[name] == nil, let u = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "bar") { saved[name] = NSImage(contentsOf: u)?.cgImage(forProposedRect: nil, context: nil, hints: nil) }
        return saved[name]
    }
}
