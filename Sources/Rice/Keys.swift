import AppKit
import Carbon.HIToolbox

/// The window shortcuts. They work in every app, so the jobs those keys had before move to the same key plus Control.
@MainActor final class Keys {
    enum Key: UInt32, CaseIterable {
        case fill = 1, fullScreen, pin, oldD, oldF, oldS
        var combo: (code: Int, mods: Int) {
            switch self {
            case .fill: (kVK_ANSI_D, cmdKey)
            case .fullScreen: (kVK_ANSI_F, cmdKey)
            case .pin: (kVK_ANSI_P, cmdKey | controlKey)
            case .oldD: (kVK_ANSI_D, cmdKey | controlKey)
            case .oldF: (kVK_ANSI_F, cmdKey | controlKey)
            case .oldS: (kVK_ANSI_S, cmdKey | controlKey)
            }
        }
    }
    var on = UserDefaults.standard.object(forKey: "keys") as? Bool ?? true { didSet { UserDefaults.standard.set(on, forKey: "keys"); register() } }
    let pins = Pins()
    static let ours: Int64 = 0x524F_4F4D     // marks key presses Rice makes itself
    var missionControl: () -> Bool = { false }, quit: (CGPoint) -> Void = { _ in }
    private var refs: [EventHotKeyRef] = [], handler: EventHandlerRef?, tap: CFMachPort?, clicks: CFMachPort?, press: CFMachPort?, watching = false, taken = false, last: (key: Key, at: Date)?

    func start() {
        guard handler == nil else { return }
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, me in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            let keys = Unmanaged<Keys>.fromOpaque(me!).takeUnretainedValue()
            MainActor.assumeIsolated { if let k = Key(rawValue: id.id) { keys.press(k) } }
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
        listen()
        register()
    }

    /// Some apps switch off other apps' shortcuts while they're in front. Taking the keys here, before any app gets
    /// them, works everywhere. The registered shortcuts stay as a backup for when macOS hides typing, as in password boxes.
    private func listen() {
        tap = listen(for: [.keyDown], .headInsertEventTap)
        // Ordinary clicks never pass through Rice. This is switched on only while Mission Control is open.
        press = listen(for: [.leftMouseDown, .leftMouseUp], .headInsertEventTap)
        clicksMatter(false)
        // Last in line, so it also sees middle clicks that other apps make.
        clicks = listen(for: [.otherMouseDown], .tailAppendEventTap)
        Fingers.shared.start()
    }
    func clicksMatter(_ on: Bool) { watching = on; if !on { taken = false }; if let press { CGEvent.tapEnable(tap: press, enable: on) } }
    private func listen(for types: [CGEventType], _ place: CGEventTapPlacement) -> CFMachPort? {
        let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: place, options: .defaultTap, eventsOfInterest: types.reduce(0) { $0 | 1 << $1.rawValue }, callback: { _, type, event, me in
            let keys = Unmanaged<Keys>.fromOpaque(me!).takeUnretainedValue()
            let ours = MainActor.assumeIsolated { keys.take(type, event) }
            return ours ? nil : Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque())
        guard let tap else { NSLog("Rice: can't listen for keys or clicks"); return nil }
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
        return tap
    }
    private func take(_ type: CGEventType, _ e: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput { for t in [tap, clicks, watching ? press : nil] { if let t { CGEvent.tapEnable(tap: t, enable: true) } }; return false }
        if type == .leftMouseUp { defer { taken = false }; return taken }     // the other half of a click taken below
        if type == .leftMouseDown {
            taken = Fingers.shared.count == 3 && missionControl()
            if taken { let p = e.location; DispatchQueue.main.async { self.quit(p) } }
            return taken
        }
        if type == .otherMouseDown {
            guard e.getIntegerValueField(.mouseEventButtonNumber) == 2, missionControl() else { return false }
            let p = e.location; DispatchQueue.main.async { self.quit(p) }
            return true
        }
        let f = e.flags, code = Int(e.getIntegerValueField(.keyboardEventKeycode))
        if e.getIntegerValueField(.eventSourceUserData) == Self.ours { return false }
        if code == kVK_ANSI_Q, f.isDisjoint(with: [.maskAlternate, .maskControl, .maskShift]), missionControl() {
            if e.getIntegerValueField(.keyboardEventAutorepeat) == 0 { let p = e.location; DispatchQueue.main.async { self.quit(p) } }
            return true
        }
        if Glide.on, let n = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5].firstIndex(of: code),
           f.intersection([.maskAlternate, .maskCommand, .maskControl, .maskShift]) == .maskAlternate, Glide.busy || !missionControl() {
            if e.getIntegerValueField(.keyboardEventAutorepeat) == 0 { DispatchQueue.main.async { Glide.go(to: n + 1) } }
            return true
        }
        guard on else { return false }
        guard f.contains(.maskCommand), !f.contains(.maskShift), !f.contains(.maskAlternate) else { return false }
        let mods = cmdKey | (f.contains(.maskControl) ? controlKey : 0)
        guard let k = Key.allCases.first(where: { $0.combo == (code, mods) }) else { return false }
        if e.getIntegerValueField(.keyboardEventAutorepeat) == 0 { DispatchQueue.main.async { self.press(k) } }
        return true
    }

    private func register() {
        refs.forEach { UnregisterEventHotKey($0) }; refs = []
        guard on else { return }
        for k in Key.allCases {
            var ref: EventHotKeyRef?
            let s = RegisterEventHotKey(UInt32(k.combo.code), UInt32(k.combo.mods), EventHotKeyID(signature: 0x524F_4F4D, id: k.rawValue), GetApplicationEventTarget(), 0, &ref)
            if let ref { refs.append(ref) } else { NSLog("Rice: %@ is taken (%d)", "\(k)", s) }
        }
    }

    func press(_ k: Key) {
        if let last, last.key == k, Date.now.timeIntervalSince(last.at) < 0.08 { return }
        last = (k, .now)
        guard let app = NSWorkspace.shared.frontmostApplication else { return }
        switch k {
        case .fill: Window.front(app)?.fill(app)
        case .fullScreen: Window.front(app)?.toggleFullScreen()
        case .pin: pins.toggle(app)
        case .oldD: send(kVK_ANSI_D, .maskCommand, app)
        case .oldF: send(kVK_ANSI_F, .maskCommand, app)
        case .oldS: send(kVK_ANSI_S, [.maskCommand, .maskShift], app)
        }
    }

    /// Straight to the app, so it doesn't set off the shortcuts above again.
    private func send(_ code: Int, _ flags: CGEventFlags, _ app: NSRunningApplication) {
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(code), keyDown: down)
            e?.flags = flags; e?.postToPid(app.processIdentifier)
        }
    }
}

@_silgen_name("_AXUIElementGetWindow") private func windowID(_ e: AXUIElement, _ id: UnsafeMutablePointer<CGWindowID>) -> AXError

/// Another app's window, through Accessibility.
@MainActor struct Window {
    let ax: AXUIElement

    static func front(_ app: NSRunningApplication) -> Window? {
        let a = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(a, 1)
        return (read(a, "AXFocusedWindow") ?? read(a, "AXMainWindow")).map { Window(ax: $0 as! AXUIElement) }
    }
    static func read(_ e: AXUIElement, _ name: String) -> CFTypeRef? { var v: CFTypeRef?; return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil }

    var id: CGWindowID? { var i: CGWindowID = 0; return windowID(ax, &i) == .success && i != 0 ? i : nil }
    var gone: Bool { var v: CFTypeRef?; return AXUIElementCopyAttributeValue(ax, "AXRole" as CFString, &v) == .invalidUIElement }
    func raise() { AXUIElementPerformAction(ax, "AXRaise" as CFString) }

    /// Measured from the top left of the main screen, as Accessibility does.
    var frame: CGRect? {
        guard let p = Self.read(ax, "AXPosition"), let s = Self.read(ax, "AXSize") else { return nil }
        var r = CGRect.zero
        AXValueGetValue(p as! AXValue, .cgPoint, &r.origin); AXValueGetValue(s as! AXValue, .cgSize, &r.size); return r
    }
    private func set(_ r: CGRect) {
        var o = r.origin, s = r.size
        let p = AXValueCreate(.cgPoint, &o)!, z = AXValueCreate(.cgSize, &s)!
        AXUIElementSetAttributeValue(ax, "AXSize" as CFString, z); AXUIElementSetAttributeValue(ax, "AXPosition" as CFString, p); AXUIElementSetAttributeValue(ax, "AXSize" as CFString, z)
    }

    func grow(to size: CGSize) { var s = size; AXUIElementSetAttributeValue(ax, "AXSize" as CFString, AXValueCreate(.cgSize, &s)!) }

    func toggleFullScreen() {
        let now = Self.read(ax, "AXFullScreen") as? Bool ?? false
        if AXUIElementSetAttributeValue(ax, "AXFullScreen" as CFString, (!now) as CFBoolean) != .success { NSSound.beep() }
    }

    private static var before: [CGWindowID: CGRect] = [:]

    /// Fills the space between the menu bar and the Dock. Again puts the window back.
    func fill(_ app: NSRunningApplication) {
        if Self.read(ax, "AXFullScreen") as? Bool == true { toggleFullScreen(); return }
        guard let now = frame, let main = NSScreen.screens.first else { return }
        let mid = CGPoint(x: now.midX, y: main.frame.maxY - now.midY)
        let v = (NSScreen.screens.first { $0.frame.contains(mid) } ?? main).visibleFrame
        let full = CGRect(x: v.minX, y: main.frame.maxY - v.maxY, width: v.width, height: v.height)
        let filled = abs(now.minX - full.minX) < 14 && abs(now.minY - full.minY) < 14 && abs(now.width - full.width) < 28 && abs(now.height - full.height) < 28
        if filled { if let id, let old = Self.before.removeValue(forKey: id) { set(old) }; return }
        if let id { Self.before[id] = now }
        if !pressFill(app) { set(full) }
    }

    /// The Mac's own Window > Fill, which has the animation. False if this app doesn't have it.
    private func pressFill(_ app: NSRunningApplication) -> Bool {
        guard let bar = Self.read(AXUIElementCreateApplication(app.processIdentifier), "AXMenuBar") else { return false }
        func kids(_ e: AXUIElement) -> [AXUIElement] { Self.read(e, "AXChildren") as? [AXUIElement] ?? [] }
        for menu in kids(bar as! AXUIElement).reversed() {
            for item in kids(menu).flatMap(kids) where Self.read(item, "AXIdentifier") as? String == "_zoomFill:" {
                return Self.read(item, "AXEnabled") as? Bool == true && AXUIElementPerformAction(item, "AXPress" as CFString) == .success
            }
        }
        return false
    }
}
