import AppKit
import IOKit.pwr_mgt

/// Freezes apps you haven't used for a while. A frozen app stays open exactly as you left
/// it, but does nothing, so macOS can move its memory out of the way for good. Going back to it wakes it at once.
/// Anything that is doing something is left alone.
@MainActor final class Saver {
    /// How long an app must go unused. The tighter memory is, the sooner it is frozen.
    static var idle: TimeInterval { switch pressure { case 4...: 5 * 60; case 2...: 10 * 60; default: 20 * 60 } }
    /// Freezing anything smaller gains nothing.
    static let smallest: UInt64 = 40 << 20
    /// These bring you messages, files or calls, or work quietly in the background. They are never frozen.
    /// Safari's pages run outside Safari, so freezing it would stop only half of the browser.
    static let keep: Set<String> = ["com.apple.finder", "com.apple.Safari", "com.apple.mail", "com.apple.MobileSMS", "com.apple.FaceTime", "com.apple.mobilephone", "com.apple.iCal",
        "net.whatsapp.WhatsApp", "ru.keepcoder.Telegram", "com.apple.Terminal", "com.vorssaint.utils", "local.oncehuman.rooms", "in.onkaryaglewad.DeskAgent",
        "local.oncehuman.crate", "org.localsend.localsendApp", "com.apple.ScreenContinuity", "com.apple.iphonesimulator"]
    static let shells: Set<String> = ["zsh", "bash", "fish", "sh"], workers: Set<String> = ["claude", "codex-exec", "xcodebuild", "swift-build", "ffmpeg", "java"]

    var on = UserDefaults.standard.object(forKey: "saver") as? Bool ?? true { didSet { UserDefaults.standard.set(on, forKey: "saver"); if !on { wakeAll() } } }
    var pinned: () -> Set<pid_t> = { [] }
    private(set) var frozen: [pid_t: (name: String, size: UInt64, family: [pid_t])] = [:]
    private var used: [pid_t: Date] = [:], cpu: [pid_t: (seconds: Double, at: Date)] = [:], timer: Timer?, clicks: Any?
    private let began = Date.now, guardian = Guardian()

    func start() {
        guard timer == nil else { return }
        // In case Rice and its guardian were both killed last time.
        (UserDefaults.standard.array(forKey: "frozen") as? [Int] ?? []).forEach { kill(pid_t($0), SIGCONT) }
        let center = NSWorkspace.shared.notificationCenter
        for n in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.didDeactivateApplicationNotification, NSWorkspace.didUnhideApplicationNotification] {
            center.addObserver(forName: n, object: nil, queue: .main) { [weak self] note in
                guard let pid = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier else { return }
                MainActor.assumeIsolated { self?.used[pid] = .now; self?.wake(pid) }
            }
        }
        // Everything has to be awake to sleep, log out or shut down cleanly. The same goes for the display turning off:
        // Chrome stops drawing then, and stays blank if it was frozen and never heard the display come back on.
        for n in [NSWorkspace.willPowerOffNotification, NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            center.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.wakeAll() } }
        }
        // A click on a frozen window wakes the app before macOS brings it forward. A click on the Dock could be for any app.
        clicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in MainActor.assumeIsolated { self?.clicked() } }
        let t = Timer(timeInterval: 60, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.check() } }
        t.tolerance = 15; RunLoop.main.add(t, forMode: .common); timer = t
    }

    func freeze(_ v: Verdict) {
        let pid = v.app.processIdentifier, family = Processes().family(pid)
        frozen[pid] = (v.app.localizedName ?? "App", v.size, family); guardian.tell(frozen.values.flatMap(\.family))
        family.forEach { kill($0, SIGSTOP) }
    }
    func wake(_ pid: pid_t) { thaw(pid); used[pid] = .now }
    /// You didn't go back to these, so they still count as unused and can freeze again soon.
    func wakeAll() { frozen.keys.forEach(thaw) }
    private func thaw(_ pid: pid_t) {
        guard let f = frozen.removeValue(forKey: pid) else { return }
        f.family.reversed().forEach { kill($0, SIGCONT) }
        cpu[pid] = nil; guardian.tell(frozen.values.flatMap(\.family))
    }

    private func clicked() {
        guard !frozen.isEmpty else { return }
        let at = NSEvent.mouseLocation, top = NSScreen.screens.first?.frame.maxY ?? 0, p = CGPoint(x: at.x, y: top - at.y)
        for w in CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]] ?? [] {
            guard let b = w[kCGWindowBounds] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b), r.contains(p), let pid = w[kCGWindowOwnerPID] as? pid_t, (w[kCGWindowAlpha] as? Double ?? 1) > 0 else { continue }
            if frozen[pid] != nil { wake(pid) }
            if w[kCGWindowLayer] as? Int == 0 { return }
        }
    }

    /// 1 is fine, 2 is tight, 4 is critical.
    static var pressure: Int32 { var v: Int32 = 1, n = 4; sysctlbyname("kern.memorystatus_vm_pressure_level", &v, &n, nil, 0); return v }

    struct Verdict { let app: NSRunningApplication, size: UInt64, stays: String? }

    func check() {
        guard on, CGDisplayIsAsleep(CGMainDisplayID()) == 0 else { return }
        let ready = verdicts(idle: Self.idle)      // also keeps the processor readings fresh
        for (pid, _) in frozen where kill(pid, 0) != 0 { frozen[pid] = nil }
        ready.filter { $0.stays == nil }.forEach(freeze)
    }

    func verdicts(idle: TimeInterval) -> [Verdict] {
        let tree = Processes(), awake = Self.holdingAwake(), pinned = pinned(), front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        return NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.map { app in
            let pid = app.processIdentifier, family = tree.family(pid), size = family.reduce(0) { $0 + Processes.usage($1).memory }
            let seconds = family.reduce(0) { $0 + Processes.usage($1).cpu }, before = cpu[pid]
            cpu[pid] = (seconds, .now)
            let load = before.map { (seconds - $0.seconds) / max(1, Date.now.timeIntervalSince($0.at)) }
            let stays: String? =
                pid == front ? "in front"
                : frozen[pid] != nil ? "frozen"
                : Self.keep.contains(app.bundleIdentifier ?? "") ? "always kept"
                : size < Self.smallest ? "small"
                : Date.now.timeIntervalSince(used[pid] ?? began) < idle ? "used recently"
                : pinned.contains(pid) ? "pinned"
                : !awake.isDisjoint(with: family) ? "playing, downloading or working"
                : load == nil ? "not measured yet"
                : load! > 0.05 ? "busy"
                : tree.isWorking(family) ? "running a command" : nil
            return Verdict(app: app, size: size, stays: stays)
        }
    }

    /// Apps that stop the Mac sleeping are playing, downloading, recording or on a call.
    private static func holdingAwake() -> Set<pid_t> {
        var raw: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&raw) == kIOReturnSuccess, let d = raw?.takeRetainedValue() as? [NSNumber: [[String: Any]]] else { return [] }
        var out = Set<pid_t>()
        for (pid, list) in d { out.insert(pid.int32Value); for a in list { if let p = a["AssertionOnBehalfOfPID"] as? NSNumber { out.insert(p.int32Value) } } }
        return out
    }
}

/// A tiny second copy of Rice that only waits. If Rice ever stops for any reason, it wakes every frozen app.
@MainActor final class Guardian {
    private var pipe: Pipe?
    func tell(_ pids: [pid_t]) {
        UserDefaults.standard.set(pids.map(Int.init), forKey: "frozen")
        if pipe == nil {
            signal(SIGPIPE, SIG_IGN)
            let p = Process(), i = Pipe(); p.executableURL = Bundle.main.executableURL; p.arguments = ["--guardian"]; p.standardInput = i
            guard (try? p.run()) != nil else { return }
            pipe = i
        }
        try? pipe?.fileHandleForWriting.write(contentsOf: Data((pids.map(String.init).joined(separator: " ") + "\n").utf8))
    }
    nonisolated static func wait() -> Never {
        signal(SIGTERM, SIG_IGN); signal(SIGINT, SIG_IGN)
        var last: [pid_t] = []
        while let line = readLine() { last = line.split(separator: " ").compactMap { pid_t($0) } }
        last.reversed().forEach { kill($0, SIGCONT) }
        exit(0)
    }
}

/// Which process belongs to which app, and what each one uses.
struct Processes {
    private var children: [pid_t: [pid_t]] = [:], names: [pid_t: String] = [:]

    init() {
        var mib = [CTL_KERN, KERN_PROC, KERN_PROC_ALL], n = 0
        sysctl(&mib, 3, nil, &n, nil, 0); n += n / 8
        var list = [kinfo_proc](repeating: kinfo_proc(), count: n / MemoryLayout<kinfo_proc>.stride)
        guard sysctl(&mib, 3, &list, &n, nil, 0) == 0 else { return }
        for p in list.prefix(n / MemoryLayout<kinfo_proc>.stride) {
            children[p.kp_eproc.e_ppid, default: []].append(p.kp_proc.p_pid)
            names[p.kp_proc.p_pid] = withUnsafeBytes(of: p.kp_proc.p_comm) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
        }
    }
    func family(_ pid: pid_t) -> [pid_t] { [pid] + (children[pid] ?? []).flatMap(family) }
    /// A terminal inside the app with something running in it, or a known tool at work.
    @MainActor func isWorking(_ family: [pid_t]) -> Bool {
        family.dropFirst().contains { Saver.workers.contains(names[$0] ?? "") || (Saver.shells.contains(names[$0] ?? "") && !(children[$0] ?? []).isEmpty) }
    }
    static func usage(_ pid: pid_t) -> (memory: UInt64, cpu: Double) {
        var r = rusage_info_v4()
        let ok = withUnsafeMutablePointer(to: &r) { $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) } }
        guard ok == 0 else { return (0, 0) }
        var t = mach_timebase_info(); mach_timebase_info(&t)
        return (r.ri_phys_footprint, Double(r.ri_user_time + r.ri_system_time) * Double(t.numer) / Double(t.denom) / 1e9)
    }
}
