import ServiceManagement
import AppKit

/// Shows the desktop's name in the menu bar, hangs its wallpaper and listens for the Mission Control key.
@MainActor final class Host: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let tap = SoloTap(), labels = Labels(), keys = Keys(), saver = Saver(), serverMenu = ServerMenu(), closer = Closer(), bar = BarSwipe(), dockSpace = DockSpace()
    private var item: NSStatusItem!, room: Room?

    func applicationDidFinishLaunching(_ n: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.autosaveName = "rooms"     // macOS remembers the icon's place under this name
        let menu = NSMenu(); menu.delegate = self; item.menu = menu

        moved()
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(moved), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        // Opens at login from wherever it lives now, unless you turned that off.
        let first = UserDefaults.standard.object(forKey: "started") == nil, home = Bundle.main.bundlePath
        if first || (UserDefaults.standard.string(forKey: "home") != home && UserDefaults.standard.object(forKey: "noLogin") == nil) { try? SMAppService.mainApp.register() }
        UserDefaults.standard.set(true, forKey: "started"); UserDefaults.standard.set(home, forKey: "home")
        keys.pins.changed = { [weak self] in self?.moved() }
        tap.start { [labels, keys, bar] in labels.start(); keys.start(); Swipes.shared.start(); bar.start() }
        Glide.far = { [weak self] in self?.press($0) }
        tap.toggle = { [labels] in
            func apple() { NSWorkspace.shared.openApplication(at: URL(filePath: "/System/Applications/Mission Control.app"), configuration: .init()) }
            guard Glide.on else { apple(); return }
            let was = labels.isShowing()
            Glide.missionControl(open: !was)
            // If macOS ever ignores the swipe, use Apple's way.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { if labels.isShowing() == was { apple() } }
        }
        keys.missionControl = { [labels] in labels.isShowing() }
        closer.windows = { [labels] in labels.windows() }
        closer.wake = { [saver] in saver.wake($0) }
        bar.missionControl = { [labels] in labels.isShowing() }
        keys.quit = { [closer] in closer.close(at: $0) }
        saver.pinned = { [keys] in keys.pins.apps }
        saver.start(); serverMenu.start()
        dockSpace.busy = { [labels] in NSEvent.pressedMouseButtons != 0 || Glide.busy || labels.isShowing() }
        dockSpace.start()
        labels.changed = { [keys, dockSpace] open in keys.clicksMatter(open); if !open { dockSpace.missionControlClosed() } }
    }

    @objc private func moved() {
        room = Spaces.current().flatMap { n in Room.all.first { $0.id == n } }
        item.button?.title = room.map { "\($0.id)  \($0.name)" } ?? Spaces.current().map { "Desktop \($0)" } ?? "Full screen"
        if !keys.pins.names.isEmpty { item.button?.title += "  ⦁ Pinned" }
        if let room { DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [self] in dress(room) } }
    }

    /// Hangs each room's wallpaper the first time you visit. After that, any wallpaper you choose yourself stays.
    private func dress(_ room: Room) {
        var hung = UserDefaults.standard.dictionary(forKey: "hung") as? [String: String] ?? [:]
        guard hung["\(room.id)"] != room.wallpaper, Spaces.current() == room.id, let screen = NSScreen.screens.first else { return }
        let path = room.wallpaper.hasPrefix("/") ? room.wallpaper : NSHomeDirectory() + "/Pictures/Desktops/" + room.wallpaper
        guard FileManager.default.fileExists(atPath: path),
              (try? NSWorkspace.shared.setDesktopImageURL(URL(filePath: path), for: screen, options: [:])) != nil else { return }
        hung["\(room.id)"] = room.wallpaper; UserDefaults.standard.set(hung, forKey: "hung")
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        for r in Room.all {
            let m = NSMenuItem(title: r.name, action: #selector(go), keyEquivalent: "\(r.id)")
            m.keyEquivalentModifierMask = .option; m.tag = r.id; m.target = self; m.state = r.id == room?.id ? .on : .off; menu.addItem(m)
        }
        menu.addItem(.separator())
        func add(_ title: String, _ on: Bool?, _ action: Selector) { let m = NSMenuItem(title: title, action: action, keyEquivalent: ""); m.target = self; if let on { m.state = on ? .on : .off }; menu.addItem(m) }
        if !AXIsProcessTrusted() { add("Allow the Mission Control Key…", nil, #selector(allow)) }
        add("Tap Globe for Mission Control", tap.globe, #selector(toggleGlobe))
        add("Fast Desktop Switching", Glide.on, #selector(toggleGlide))
        add("Drag the Menu Bar to Switch Desktops", bar.on, #selector(toggleBar))
        add("Freeze Idle Apps", saver.on, #selector(toggleSaver))
        for (pid, f) in saver.frozen { let m = NSMenuItem(title: "Wake \(f.name)", action: #selector(wake), keyEquivalent: ""); m.tag = Int(pid); m.target = self; m.indentationLevel = 1; menu.addItem(m) }
        add("Three-Finger Click Closes in Mission Control", closer.on, #selector(toggleCloser))
        add("Window Shortcuts", keys.on, #selector(toggleKeys))
        if !keys.pins.names.isEmpty { add("Unpin \(keys.pins.names.joined(separator: ", "))", nil, #selector(unpin)) }
        add("Open at Login", SMAppService.mainApp.status == .enabled, #selector(toggleLogin))
        menu.addItem(.separator())
        add("Quit Rice", nil, #selector(quit))
    }
    @objc private func go(_ m: NSMenuItem) {      
        guard AXIsProcessTrusted() else { allow(); return }
        if Glide.on { Glide.go(to: m.tag) } else { press(m.tag) }
    }
    /// Presses Option and the number, for Apple's own switch.
    private func press(_ n: Int) {
        guard let k: CGKeyCode = [1: 18, 2: 19, 3: 20, 4: 21, 5: 23][n] else { return }
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: nil, virtualKey: k, keyDown: down)
            e?.flags = .maskAlternate; e?.setIntegerValueField(.eventSourceUserData, value: Keys.ours); e?.post(tap: .cghidEventTap)
        }
    }
    @objc private func allow() { tap.ask() }
    @objc private func toggleGlobe() { tap.globe.toggle() }
    @objc private func toggleGlide() { Glide.on.toggle() }
    @objc private func toggleBar() { bar.on.toggle() }
    @objc private func toggleSaver() { saver.on.toggle() }
    @objc private func wake(_ m: NSMenuItem) { saver.wake(pid_t(m.tag)) }
    @objc private func toggleCloser() { closer.on.toggle() }
    @objc private func toggleKeys() { keys.on.toggle() }
    @objc private func unpin() { keys.pins.clear() }
    @objc private func toggleLogin() {
        let s = SMAppService.mainApp
        if s.status == .enabled { try? s.unregister(); UserDefaults.standard.set(true, forKey: "noLogin") } else { try? s.register(); UserDefaults.standard.removeObject(forKey: "noLogin") }
    }
    @objc private func quit() { NSApp.terminate(nil) }
}

/// Opens Mission Control when Globe is tapped on its own. Held keys, shortcuts and clicks don't count.
/// It never looks at which other key was pressed, only that one was.
@MainActor final class SoloTap {
    var toggle: () -> Void = {}
    var globe = UserDefaults.standard.object(forKey: "globe") as? Bool ?? true { didSet { UserDefaults.standard.set(globe, forKey: "globe") } }
    private var monitor: Any?, down: (key: UInt16, at: TimeInterval)?

    func start(whenAllowed: @escaping @MainActor () -> Void) {
        if !AXIsProcessTrusted() {
            if UserDefaults.standard.object(forKey: "asked") == nil { UserDefaults.standard.set(true, forKey: "asked"); ask() }
            Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { [weak self] t in
                if AXIsProcessTrusted() { t.invalidate(); MainActor.assumeIsolated { self?.listen(); whenAllowed() } } }
        } else { listen(); whenAllowed() }
    }
    func ask() { _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary) }

    private func listen() {
        guard monitor == nil else { return }
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.flagsChanged, .keyDown, .leftMouseDown, .rightMouseDown, .scrollWheel]) { [weak self] e in
            MainActor.assumeIsolated { self?.saw(e) }
        }
    }
    private func saw(_ e: NSEvent) {
        guard e.type == .flagsChanged else { down = nil; return }
        let held = e.modifierFlags.intersection([.command, .control, .option, .shift, .function])
        let wanted = globe && e.keyCode == 63 && held == .function
        if wanted && down == nil { down = (e.keyCode, e.timestamp); return }
        if held.isEmpty, let d = down, d.key == e.keyCode, e.timestamp - d.at < 0.28 {
            toggle()
        }
        down = nil
    }
}
