import AppKit

/// Closes windows from Mission Control: middle click one, or point at it and press Q. Vorssaint turns a three-finger tap
/// into a middle click, so that works too.
/// Closing an app's last window quits the app.
@MainActor final class Closer {
    var on = UserDefaults.standard.object(forKey: "closer") as? Bool ?? true { didSet { UserDefaults.standard.set(on, forKey: "closer") } }
    var windows: () -> [(app: String, title: String, frame: CGRect, here: Bool)] = { [] }
    var wake: (pid_t) -> Void = { _ in }
    private var last = 0.0

    /// Asks politely, as the red button and Command Q do, so an app can still ask about unsaved work.
    @discardableResult func close(at p: CGPoint) -> Bool {
        // One shaky tap must not close two windows.
        guard on, CACurrentMediaTime() - last > 0.5 else { return false }
        let all = windows()
        guard let w = all.first(where: { $0.here && $0.frame.contains(p) }) else { return false }
        last = CACurrentMediaTime()
        let found = NSRunningApplication.runningApplications(withBundleIdentifier: w.app)
        found.forEach { wake($0.processIdentifier) }
        // Both Claudes share one identity, so tell them apart by the window's title.
        let owners = found.count < 2 ? found : found.filter { list($0).contains { title($0) == w.title } }
        guard owners.count == 1, let app = owners.first, app != .current else { NSSound.beep(); return false }
        let others = found.count < 2 ? all.filter { $0.app == w.app }.count - 1 : list(app).count - 1
        if others < 1 && w.app != "com.apple.finder" { return app.terminate() }
        let same = list(app).filter { title($0) == w.title }
        var button: CFTypeRef?
        guard same.count == 1, AXUIElementCopyAttributeValue(same[0], kAXCloseButtonAttribute as CFString, &button) == .success, let button else { NSSound.beep(); return false }
        return AXUIElementPerformAction(button as! AXUIElement, kAXPressAction as CFString) == .success
    }
    private func list(_ app: NSRunningApplication) -> [AXUIElement] {
        let e = AXUIElementCreateApplication(app.processIdentifier); AXUIElementSetMessagingTimeout(e, 0.5)
        var v: CFTypeRef?; AXUIElementCopyAttributeValue(e, kAXWindowsAttribute as CFString, &v)
        return v as? [AXUIElement] ?? []
    }
    private func title(_ w: AXUIElement) -> String? { var t: CFTypeRef?; AXUIElementCopyAttributeValue(w, kAXTitleAttribute as CFString, &t); return t as? String }
}
