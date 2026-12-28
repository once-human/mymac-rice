import ServiceManagement
import SwiftUI

@MainActor @Observable final class Now { var room: Room? = Room.all[0]; var visible = true }

/// Keeps the menu bar name, the desktop panel and the Mission Control key in step with the desktop you are on.
@MainActor final class Host: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let now = Now(), tap = SoloTap()
    private var item: NSStatusItem!, panel: NSPanel!

    func applicationDidFinishLaunching(_ n: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu(); menu.delegate = self; item.menu = menu

        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 1)     // above the wallpaper, below icons and windows
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = false
        panel.ignoresMouseEvents = true; panel.hidesOnDeactivate = false; panel.isReleasedWhenClosed = false
        panel.contentView = NSHostingView(rootView: Wall().environment(now))
        place(); panel.orderFrontRegardless(); moved()

        let ws = NSWorkspace.shared.notificationCenter, nc = NotificationCenter.default
        ws.addObserver(self, selector: #selector(moved), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        nc.addObserver(self, selector: #selector(place), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        nc.addObserver(self, selector: #selector(covered), name: NSWindow.didChangeOcclusionStateNotification, object: panel)
        if UserDefaults.standard.object(forKey: "started") == nil {
            UserDefaults.standard.set(true, forKey: "started"); try? SMAppService.mainApp.register()
        }
        tap.start()
    }

    @objc private func place() { if let f = NSScreen.screens.first?.visibleFrame { panel.setFrame(f, display: true) } }
    @objc private func covered() { now.visible = panel.occlusionState.contains(.visible) }   // hidden widgets do no work
    @objc private func moved() {
        let room = Spaces.current().flatMap { n in Room.all.first { $0.id == n } }
        withAnimation(.smooth(duration: 0.25)) { now.room = room }
        item.button?.title = room.map { "\($0.id)  \($0.name)" } ?? Spaces.current().map { "Desktop \($0)" } ?? "Full screen"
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
            m.keyEquivalentModifierMask = .option; m.tag = r.id; m.target = self; m.state = r.id == now.room?.id ? .on : .off; menu.addItem(m)
        }
        menu.addItem(.separator())
        func add(_ title: String, _ on: Bool?, _ action: Selector) { let m = NSMenuItem(title: title, action: action, keyEquivalent: ""); m.target = self; if let on { m.state = on ? .on : .off }; menu.addItem(m) }
        if !AXIsProcessTrusted() { add("Allow the Mission Control Key…", nil, #selector(allow)) }
        add("Tap Globe for Mission Control", tap.globe, #selector(toggleGlobe))
        add("Tap Option for Mission Control", tap.option, #selector(toggleOption))
        add("Open at Login", SMAppService.mainApp.status == .enabled, #selector(toggleLogin))
        menu.addItem(.separator())
        add("Quit Rooms", nil, #selector(quit))
    }
    @objc private func go(_ m: NSMenuItem) {      // presses Option and the number for you
        guard AXIsProcessTrusted() else { allow(); return }
        let keys: [Int: CGKeyCode] = [1: 18, 2: 19, 3: 20, 4: 21, 5: 23]
        guard let k = keys[m.tag] else { return }
        for down in [true, false] { let e = CGEvent(keyboardEventSource: nil, virtualKey: k, keyDown: down); e?.flags = .maskAlternate; e?.post(tap: .cghidEventTap) }
    }
    @objc private func allow() { tap.ask() }
    @objc private func toggleGlobe() { tap.globe.toggle() }
    @objc private func toggleOption() { tap.option.toggle() }
    @objc private func toggleLogin() { let s = SMAppService.mainApp; if s.status == .enabled { try? s.unregister() } else { try? s.register() } }
    @objc private func quit() { NSApp.terminate(nil) }
}

/// Opens Mission Control when Globe or Option is tapped on its own. Held keys, shortcuts and clicks don't count.
/// It never looks at which other key was pressed, only that one was.
@MainActor final class SoloTap {
    var globe = UserDefaults.standard.object(forKey: "globe") as? Bool ?? true { didSet { UserDefaults.standard.set(globe, forKey: "globe") } }
    var option = UserDefaults.standard.object(forKey: "option") as? Bool ?? true { didSet { UserDefaults.standard.set(option, forKey: "option") } }
    private var monitor: Any?, down: (key: UInt16, at: TimeInterval)?

    func start() {
        if !AXIsProcessTrusted() {
            if UserDefaults.standard.object(forKey: "asked") == nil { UserDefaults.standard.set(true, forKey: "asked"); ask() }
            Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { [weak self] t in
                if AXIsProcessTrusted() { t.invalidate(); MainActor.assumeIsolated { self?.listen() } } }
        } else { listen() }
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
        let wanted = (globe && e.keyCode == 63 && held == .function) || (option && (e.keyCode == 58 || e.keyCode == 61) && held == .option)
        if wanted && down == nil { down = (e.keyCode, e.timestamp); return }
        if held.isEmpty, let d = down, d.key == e.keyCode, e.timestamp - d.at < 0.28 {
            NSWorkspace.shared.openApplication(at: URL(filePath: "/System/Applications/Mission Control.app"), configuration: .init())
        }
        down = nil
    }
}
