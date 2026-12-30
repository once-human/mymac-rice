import AppKit

/// Shows your room names in place of "Desktop 1", "Desktop 2" and so on in Mission Control.
///
/// macOS can't rename desktops, so this covers each word and writes the name there. The window sits in a space of
/// its own (see Above.swift), so macOS doesn't freeze it or slide it away while you switch desktops. The cover is
/// filled in live from the bar on either side of the word, so its colour changes with the bar. The names never move:
/// they step aside while the bar or its thumbnails slide, and fade in once those have stopped.
@MainActor final class Labels: NSObject {
    /// Told when Mission Control opens and when it has closed.
    var changed: (Bool) -> Void = { _ in }
    private var showing = false
    private var idle: Timer?, link: CADisplayLink?, manager: AXUIElement?, managerID: pid_t = 0
    private var changedAt = 0.0, frameCount = 0, bar: Bar?, rows: [Row] = [], wasLarge = false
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
        if let t = InpaintLayer.makeLiveSamplingTrigger() { v.layer!.addSublayer(t) }   // must stay visible, or the covers only show up in screenshots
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
        guard link == nil else { return }
        let open = isShowing()
        if open != showing { showing = open; changed(open) }
        guard open, let screen = NSScreen.screens.first else { return }
        changedAt = CACurrentMediaTime(); frameCount = 0; wasLarge = false; bar = nil
        link = screen.displayLink(target: self, selector: #selector(tick)); link!.add(to: .main, forMode: .common)
        tick()
    }
    /// The windows Mission Control knows about, with the identity of the app each belongs to and whether it is on this desktop.
    func windows() -> [(app: String, title: String, frame: CGRect, here: Bool)] {
        guard isShowing(), let manager, let now = Spaces.id(), let display = children(manager).first(where: { text($0, kAXIdentifierAttribute) == "mc.display" }) else { return [] }
        return children(display).compactMap { b in
            guard let id = text(b, kAXIdentifierAttribute), let cut = id.range(of: ".space.", options: .backwards) else { return nil }
            return (String(id[..<cut.lowerBound]), text(b, kAXTitleAttribute) ?? "", frame(b), id[cut.upperBound...] == "\(now)")
        }
    }
    func isShowing() -> Bool {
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
        hide()
    }
    private func hide() {
        guard !root.isHidden else { return }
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
        guard isShowing(), NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua else { finish(); return }
        let now = CACurrentMediaTime(), tiles = thumbnails(), large = !tiles.isEmpty
        // The bar's plan only changes now and then, so it is read less often than the thumbnails.
        if bar == nil || frameCount % 6 == 0 || large != wasLarge { bar = readBar() ?? bar }
        frameCount += 1
        if large != wasLarge { wasLarge = large; changedAt = now }
        guard let bar, !bar.spots.isEmpty, (bar.height > 60) == large else { hide(); return }
        if large {
            // A thumbnail changes size while you drag a window onto it. Leave the names alone then.
            guard tiles.count == bar.spots.count else { return }
            let still = zip(tiles, bar.spots).allSatisfy { abs($0.midX - $1.x) < 1.2 && abs($0.maxY - $1.y - $1.size.height / 2) < 1.2 }
            guard still else { hide(); return }
        } else if now - changedAt < 0.14 { hide(); return }      // the slim bar is still sliding
        draw(bar, large: large)
    }

    private func draw(_ bar: Bar, large: Bool) {
        let appearing = root.isHidden
        CATransaction.begin(); CATransaction.setDisableActions(true)
        while rows.count < bar.spots.count { let r = Row(); rows.append(r); root.addSublayer(r) }
        for (i, row) in rows.enumerated() {
            guard i < bar.spots.count, let name = Room.all.first(where: { $0.id == bar.spots[i].number })?.name else { row.isHidden = true; continue }
            let spot = bar.spots[i]
            if large { row.show(name, x: spot.x, baseline: spot.y + spot.size.height / 2 - 7.1, grown: 1, above: 10.2, below: 4.5) }
            else { row.show(name, x: spot.x - 0.25, baseline: bar.height - 14, grown: Self.grown, above: 12.5, below: 5) }
            if appearing { row.fadeIn() }
        }
        root.isHidden = false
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

/// One label: the live fill that covers Apple's word, and the name on top.
private final class Row: CALayer {
    private let fill = InpaintLayer(), word = CALayer()
    private var drawn = ""
    override init() { super.init(); [fill, word].forEach { addSublayer($0) } }
    override init(layer: Any) { super.init(layer: layer) }
    required init?(coder: NSCoder) { nil }

    /// Only the lettering fades. The cover is there at once, in the bar's own colour.
    func fadeIn() {
        let a = CABasicAnimation(keyPath: "opacity"); a.fromValue = 0; a.toValue = 1; a.duration = 0.16
        a.timingFunction = CAMediaTimingFunction(name: .easeOut); word.add(a, forKey: "fade")
    }

    func show(_ name: String, x: Double, baseline: Double, grown: Double, above: Double, below: Double) {
        isHidden = false
        let half = grown > 1 ? 37.0 : 33.0
        let cover = CGRect(x: ((x - half) * 2).rounded() / 2, y: ((baseline - above) * 2).rounded() / 2, width: half * 2, height: above + below)
        if fill.frame != cover { fill.frame = cover }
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
