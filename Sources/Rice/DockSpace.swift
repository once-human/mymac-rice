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
    private var timer: Timer?, since: Double?, next = 0.0, tries = 0

    func start() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.check(CACurrentMediaTime()) } }
        t.tolerance = 0.3; RunLoop.main.add(t, forMode: .common); timer = t
    }

    /// Acts only once the space has been stuck for over a second, and tries less often if that doesn't help.
    func check(_ now: Double) {
        guard hidden(), reserved() > 10 else { since = nil; if now > next { tries = 0 }; return }
        guard let s = since else { since = now; return }
        guard now - s > 0.9, now >= next, !busy() else { return }
        since = nil; tries += 1; next = now + min(600, 5 * pow(3, Double(tries)))
        NSLog("Rice: the hidden Dock kept %.0f points, giving them back. In front: %@", reserved(), NSWorkspace.shared.frontmostApplication?.localizedName ?? "nothing")
        hide(false)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self.hide(true) }
    }
}
