import AppKit

// The Dock's own switches, the same ones System Settings uses.
@_silgen_name("CoreDockGetAutoHideEnabled") private func hides() -> Bool
@_silgen_name("CoreDockSetAutoHideEnabled") private func setHides(_ on: Bool)

/// Sometimes macOS keeps the Dock's space reserved although the Dock is hidden, so windows can't reach the edge.
/// This notices, and turns hiding off and on again, which gives the space back. A Dock you keep visible is left alone.
@MainActor final class DockSpace {
    var hidden: () -> Bool = { hides() }, hide: (Bool) -> Void = { setHides($0) }
    /// The points kept free at the edges where a Dock can be.
    var reserved: () -> Double = {
        NSScreen.screens.map { s in max(s.visibleFrame.minY - s.frame.minY, s.visibleFrame.minX - s.frame.minX, s.frame.maxX - s.visibleFrame.maxX) }.max() ?? 0
    }
    var busy: () -> Bool = { false }
    /// How much room the Dock takes, from the last time it took any.
    var depth = UserDefaults.standard.double(forKey: "dockDepth") { didSet { UserDefaults.standard.set(depth, forKey: "dockDepth") } }
    private var grown: [CGWindowID: Double] = [:]
    private var timer: Timer?, since: Double?, next = 0.0, tries = 0

    func start() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.check(CACurrentMediaTime()) } }
        t.tolerance = 0.3; RunLoop.main.add(t, forMode: .common); timer = t
    }

    /// The space usually gets stuck as Mission Control closes, so look right after that.
    func missionControlClosed() {
        for d in [0.5, 1.5] { DispatchQueue.main.asyncAfter(deadline: .now() + d) { [weak self] in self?.check(CACurrentMediaTime()) } }
    }

    /// Acts only once the space has been stuck for over a second, and tries less often if that doesn't help.
    func check(_ now: Double) {
        let kept = reserved()
        if kept > 10, kept != depth { depth = kept }
        guard hidden(), kept > 10 else { since = nil; if now > next { tries = 0 }; if hidden(), !busy() { stretch(now) }; return }
        guard let s = since else { since = now; return }
        guard now - s > 0.9, now >= next, !busy() else { return }
        since = nil; tries += 1; next = now + min(600, 5 * pow(3, Double(tries)))
        NSLog("Rice: the hidden Dock kept %.0f points, giving them back. In front: %@", reserved(), NSWorkspace.shared.frontmostApplication?.localizedName ?? "nothing")
        hide(false)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self.hide(true) }
    }

    /// Windows that filled the screen while the space was kept stay short afterwards. This makes the one in front reach
    /// the bottom again. Only a window that is full width and short by exactly the Dock's size counts.
    private func stretch(_ now: Double) {
        guard depth > 10, let screen = NSScreen.screens.first, let app = NSWorkspace.shared.frontmostApplication,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]],
              let w = list.first(where: { $0[kCGWindowOwnerPID] as? pid_t == app.processIdentifier && $0[kCGWindowLayer] as? Int == 0 }),
              let id = w[kCGWindowNumber] as? CGWindowID, let b = w[kCGWindowBounds] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b),
              Self.isShort(r, screen: screen.frame.size, bar: screen.frame.maxY - screen.visibleFrame.maxY, depth: depth), now - (grown[id] ?? 0) > 5,
              let window = Window.front(app), window.id == id else { return }
        grown[id] = now
        window.grow(to: CGSize(width: r.width, height: screen.frame.height - r.minY))
    }
    nonisolated static func isShort(_ r: CGRect, screen: CGSize, bar: Double, depth: Double) -> Bool {
        abs(r.minX) < 2 && abs(r.width - screen.width) < 3 && abs(r.minY - bar) < 3 && abs(screen.height - r.maxY - depth) < 2
    }
}
