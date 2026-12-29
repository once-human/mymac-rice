import AppKit
import DockSwipe

/// Drag across empty space in the menu bar to slide between desktops, as in GNOME: left for the next, right for the
/// previous. The desktops follow the pointer. This only listens, so menus and icons work as before.
@MainActor final class BarSwipe {
    var on = UserDefaults.standard.object(forKey: "barSwipe") as? Bool ?? true { didSet { UserDefaults.standard.set(on, forKey: "barSwipe") } }
    var missionControl: () -> Bool = { false }
    private var press: Any?, drag: Any?, watch: Timer?
    private var from = CGPoint.zero, moving = false, reach = 0.0, trail: [(at: Double, reach: Double)] = []

    func start() {
        guard press == nil else { return }
        press = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] _ in MainActor.assumeIsolated { self?.down() } }
    }

    private func down() {
        end()
        let p = NSEvent.mouseLocation
        guard on, !Glide.busy, let s = NSScreen.screens.first, p.y >= s.visibleFrame.maxY, s.frame.contains(CGPoint(x: p.x, y: p.y - 1)), Self.isEmpty(CGPoint(x: p.x, y: s.frame.maxY - p.y)), !missionControl() else { return }
        from = p; moving = false; reach = 0; trail = []
        drag = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDragged, .leftMouseUp]) { [weak self] e in
            MainActor.assumeIsolated { e.type == .leftMouseUp ? self?.end() : self?.moved() }
        }
        // The Dock must always be told that a swipe has ended, even if the release is missed.
        let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { if NSEvent.pressedMouseButtons & 1 == 0 { self?.end() } } }
        RunLoop.main.add(t, forMode: .common); watch = t
    }

    /// Half the screen is one desktop. Positive is towards the next one.
    private func moved() {
        guard let s = NSScreen.screens.first else { return }
        let far = from.x - NSEvent.mouseLocation.x
        if !moving { guard abs(far) > 8 else { return }; moving = true; _ = dock_swipe(1, 1, Self.sign * 0.0001, 0) }
        reach = max(-1, min(1, far / (s.frame.width / 2)))
        let now = CACurrentMediaTime(); trail.append((now, reach)); trail.removeAll { now - $0.at > 0.1 }
        _ = dock_swipe(1, 2, Self.sign * reach, 0)
    }

    /// Lets the Dock land it. A flick or a quarter of the way is pushed on firmly, anything less only gently.
    private func end() {
        if let drag { NSEvent.removeMonitor(drag) }
        drag = nil; watch?.invalidate(); watch = nil
        guard moving else { return }
        moving = false
        let first = trail.first, now = CACurrentMediaTime(), speed = first.map { (reach - $0.reach) / max(0.016, now - $0.at) } ?? 0
        let way = reach < 0 ? -1.0 : 1.0, far = speed * way > 0.6 || (abs(reach) > 0.25 && speed * way > -0.6)
        // Past the first or last desktop there is nowhere to go.
        let go = far && Spaces.head(Int(way))
        _ = dock_swipe(1, 4, Self.sign * reach, Self.sign * way * (go ? 13 : -1))
    }

    private static var sign: Double { UserDefaults.standard.object(forKey: "com.apple.swipescrolldirection") as? Bool ?? true ? -1 : 1 }

    /// Menus and icons are buttons of their own. Between them there is only the bar.
    static func role(_ p: CGPoint) -> String {
        let all = AXUIElementCreateSystemWide(); AXUIElementSetMessagingTimeout(all, 0.15)
        var e: AXUIElement?, r: CFTypeRef?
        let err = AXUIElementCopyElementAtPosition(all, Float(p.x), Float(p.y), &e)
        guard err == .success, let e else { return "error \(err.rawValue)" }
        AXUIElementCopyAttributeValue(e, kAXRoleAttribute as CFString, &r); var pid: pid_t = 0; AXUIElementGetPid(e, &pid)
        return "\(r as? String ?? "?") \(NSRunningApplication(processIdentifier: pid)?.localizedName ?? "\(pid)")"
    }
    private static func isEmpty(_ p: CGPoint) -> Bool { let r = role(p); return r.hasPrefix("AXMenuBar ") || r == "AXWindow MenuBarAgent" }
}
