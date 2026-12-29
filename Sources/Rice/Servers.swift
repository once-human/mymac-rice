import AppKit

/// Something on this Mac waiting for connections that you, not macOS, started.
struct Server {
    let pid: pid_t, project: String, folder: String?, kind: String, ports: [Int], from: String?, memory: UInt64, started: Date
    /// The server and the wrappers that would start it again, such as npm.
    let family: [pid_t]
    var simulator: String? = nil

    /// Every server running now. Reads the process list directly, so it takes a few milliseconds.
    static func all() -> [Server] {
        let table = Table()
        var found: [pid_t: Server] = [:]
        for pid in table.mine {
            let path = Table.path(pid)
            guard !path.isEmpty else { continue }
            // Apple keeps its Python inside Xcode, so a language running in one of your folders counts wherever it lives.
            let language = ["python", "node", "ruby", "php", "java", "perl"].contains { (path as NSString).lastPathComponent.lowercased().hasPrefix($0) }
            guard !isMac(path) || (language && Table.folder(pid).flatMap(project) != nil) else { continue }
            let ports = Table.ports(pid)
            guard !ports.isEmpty else { continue }
            let args = Table.args(pid), top = table.wrappers(of: pid), cwd = Table.folder(pid)
            let folder = cwd.flatMap(project)
            let family = table.family(top.last ?? pid)
            let memory = family.reduce(0) { $0 + Processes.usage($1).memory }
            // Two ports of one server, or a server and its helper, make one line.
            let key = top.last ?? pid
            let old = found[key]
            let commands = ([pid] + top).map { Table.args($0).joined(separator: " ") }.joined(separator: " ") + " " + args.joined(separator: " ")
            found[key] = Server(pid: pid, project: folder.map { ($0 as NSString).lastPathComponent } ?? (path as NSString).lastPathComponent, folder: folder,
                                kind: kind(commands, path), ports: Array(Set((old?.ports ?? []) + ports)).sorted(), from: table.app(of: pid), memory: memory, started: table.started(key), family: family)
        }
        // Phones on the Mac
        for pid in table.mine where table.name(pid) == "launchd_sim" {
            let args = Table.args(pid).joined(separator: " ")
            let id = args.firstMatch(of: /Devices\/([0-9A-F-]{36})/).map { String($0.1) }
            let plist = id.flatMap { NSDictionary(contentsOfFile: NSHomeDirectory() + "/Library/Developer/CoreSimulator/Devices/\($0)/device.plist") }
            let family = table.family(pid)
            found[pid] = Server(pid: pid, project: plist?["name"] as? String ?? "iPhone", folder: nil, kind: "iOS Simulator", ports: [], from: nil, memory: family.reduce(0) { $0 + Processes.usage($1).memory }, started: table.started(pid), family: [pid], simulator: id)
        }
        return found.values.sorted { ($0.project.lowercased(), $0.pid) < ($1.project.lowercased(), $1.pid) }
    }

    /// macOS itself and installed apps, which listen for their own reasons.
    private static func isMac(_ path: String) -> Bool {
        let home = NSHomeDirectory()
        if path.contains("/Android/sdk/emulator/") { return false }
        return ["/System/", "/usr/libexec/", "/usr/sbin/", "/sbin/", "/Library/Apple/", "/Library/PrivilegedHelperTools/", "/Applications/", home + "/Applications/", home + "/Library/"].contains { path.hasPrefix($0) }
    }

    private static func project(_ start: String) -> String? {
        let home = NSHomeDirectory(), marks = [".git", "package.json", "pyproject.toml", "requirements.txt", "go.mod", "Cargo.toml", "Package.swift", "Gemfile", "deno.json", "composer.json", "build.gradle", "build.gradle.kts"]
        guard start.hasPrefix(home + "/"), !start.hasPrefix(home + "/Library/") else { return start.hasPrefix("/private/tmp/") || start.hasPrefix("/tmp/") ? start : nil }
        var at = start
        while at.count > home.count { if marks.contains(where: { FileManager.default.fileExists(atPath: at + "/" + $0) }) { return at }; at = (at as NSString).deletingLastPathComponent }
        return start
    }

    private static func kind(_ command: String, _ path: String) -> String {
        let c = command.lowercased()
        for (word, name) in [("next", "Next.js"), ("vite", "Vite"), ("astro", "Astro"), ("nuxt", "Nuxt"), ("remix", "Remix"), ("webpack", "Webpack"), ("expo", "Expo"), ("metro", "Metro"), ("react-native", "React Native"), ("wrangler", "Wrangler"), ("firebase", "Firebase"), ("storybook", "Storybook"), ("prisma", "Prisma"), ("jekyll", "Jekyll"), ("hugo", "Hugo"),
                             ("uvicorn", "Uvicorn"), ("gunicorn", "Gunicorn"), ("fastapi", "FastAPI"), ("flask", "Flask"), ("manage.py", "Django"), ("jupyter", "Jupyter"), ("http.server", "Python web server"), ("rails", "Rails"), ("puma", "Puma"), ("postgres", "Postgres"), ("redis", "Redis"), ("mysqld", "MySQL"), ("mongod", "MongoDB"), ("ollama", "Ollama"), ("qemu-system", "Android Emulator"), ("ngrok", "ngrok"), ("cloudflared", "Cloudflare Tunnel")]
        where c.range(of: "(^|[^a-z])" + NSRegularExpression.escapedPattern(for: word) + "($|[^a-z])", options: .regularExpression) != nil { return name }
        let n = (path as NSString).lastPathComponent.lowercased()
        return n.hasPrefix("python") ? "Python" : ["node": "Node.js", "bun": "Bun", "deno": "Deno", "ruby": "Ruby", "php": "PHP", "java": "Java"][n] ?? (path as NSString).lastPathComponent
    }

    /// Asks it to stop, the way Control C does. With force, it has no say.
    func stop(force: Bool = false) {
        if let simulator {
            let p = Process(); p.executableURL = URL(filePath: "/usr/bin/xcrun"); p.arguments = ["simctl", "shutdown", simulator]; try? p.run(); return
        }
        // A number may have been handed to a new process since the menu opened.
        let table = Table()
        guard table.started(family.first ?? pid) == started else { return }
        for p in family { kill(p, force ? SIGKILL : SIGTERM) }
    }
}

/// The process list, with what each one listens on, where it runs and who started it.
private struct Table {
    private var parent: [pid_t: pid_t] = [:], names: [pid_t: String] = [:], children: [pid_t: [pid_t]] = [:], begun: [pid_t: Date] = [:]
    private(set) var mine: [pid_t] = []

    init() {
        var mib = [CTL_KERN, KERN_PROC, KERN_PROC_ALL], n = 0
        sysctl(&mib, 3, nil, &n, nil, 0); n += n / 8
        var list = [kinfo_proc](repeating: kinfo_proc(), count: n / MemoryLayout<kinfo_proc>.stride)
        guard sysctl(&mib, 3, &list, &n, nil, 0) == 0 else { return }
        for p in list.prefix(n / MemoryLayout<kinfo_proc>.stride) {
            let pid = p.kp_proc.p_pid, t = p.kp_proc.p_un.__p_starttime
            parent[pid] = p.kp_eproc.e_ppid; children[p.kp_eproc.e_ppid, default: []].append(pid)
            names[pid] = withUnsafeBytes(of: p.kp_proc.p_comm) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
            begun[pid] = Date(timeIntervalSince1970: Double(t.tv_sec) + Double(t.tv_usec) / 1e6)
            if p.kp_eproc.e_ucred.cr_uid == getuid(), pid != getpid() { mine.append(pid) }
        }
    }
    func name(_ pid: pid_t) -> String { names[pid] ?? "" }
    func started(_ pid: pid_t) -> Date { begun[pid] ?? .distantPast }
    func family(_ pid: pid_t) -> [pid_t] { [pid] + (children[pid] ?? []).flatMap(family) }

    /// npm, npx and friends above a server, nearest first. Stops at your shell, so the terminal tab stays.
    func wrappers(of pid: pid_t) -> [pid_t] {
        let tools: Set<String> = ["node", "npm", "npx", "pnpm", "yarn", "bun", "deno", "uv", "python", "python3", "Python", "make", "ruby", "go", "nodemon"]
        var out: [pid_t] = [], held: [pid_t] = [], at = parent[pid] ?? 1
        while at > 1 {
            let n = name(at)
            if tools.contains(n) || n.hasPrefix("npm ") || n.hasPrefix("next") { out += held + [at]; held = [] }
            else if ["sh", "zsh", "bash"].contains(n), Self.args(at).contains("-c") { held.append(at) }      // only if a tool started it
            else { break }
            at = parent[at] ?? 1
        }
        return out
    }
    /// The app it was started from, such as Terminal or Visual Studio Code.
    func app(of pid: pid_t) -> String? {
        var at = parent[pid] ?? 1
        while at > 1 { if let a = NSRunningApplication(processIdentifier: at), a.activationPolicy == .regular { return a.localizedName }; at = parent[at] ?? 1 }
        return nil
    }

    static func path(_ pid: pid_t) -> String {
        var b = [CChar](repeating: 0, count: 4096)
        return proc_pidpath(pid, &b, 4096) > 0 ? String(cString: b) : ""
    }
    static func folder(_ pid: pid_t) -> String? {
        var i = proc_vnodepathinfo(), size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        size = proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &i, size)
        guard size > 0 else { return nil }
        let s = withUnsafeBytes(of: i.pvi_cdir.vip_path) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
        return s.isEmpty || s == "/" ? nil : s
    }
    static func args(_ pid: pid_t) -> [String] {
        var mib = [CTL_KERN, KERN_PROCARGS2, pid], n = 0
        guard sysctl(&mib, 3, nil, &n, nil, 0) == 0, n > 4 else { return [] }
        var b = [UInt8](repeating: 0, count: n)
        guard sysctl(&mib, 3, &b, &n, nil, 0) == 0, n > 4 else { return [] }
        let count = Int(b.withUnsafeBytes { $0.load(as: Int32.self) })
        // The program's path comes first, padded with zeros. What follows the arguments is the environment, which is never read.
        var i = 4; while i < n, b[i] != 0 { i += 1 }; while i < n, b[i] == 0 { i += 1 }
        var out: [String] = []
        while out.count < count, i < n { let s = i; while i < n, b[i] != 0 { i += 1 }; out.append(String(decoding: b[s..<i], as: UTF8.self)); i += 1 }
        return out
    }
    static func ports(_ pid: pid_t) -> [Int] {
        let need = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard need > 0 else { return [] }
        var fds = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(need) / MemoryLayout<proc_fdinfo>.stride + 8)
        let got = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, &fds, Int32(fds.count * MemoryLayout<proc_fdinfo>.stride))
        guard got > 0 else { return [] }
        var out = Set<Int>()
        for f in fds.prefix(Int(got) / MemoryLayout<proc_fdinfo>.stride) where f.proc_fdtype == UInt32(PROX_FDTYPE_SOCKET) {
            var s = socket_fdinfo()
            guard proc_pidfdinfo(pid, f.proc_fd, PROC_PIDFDSOCKETINFO, &s, Int32(MemoryLayout<socket_fdinfo>.size)) > 0, s.psi.soi_kind == Int32(SOCKINFO_TCP),
                  s.psi.soi_proto.pri_tcp.tcpsi_state == Int32(TSI_S_LISTEN) else { continue }
            out.insert(Int(UInt16(bigEndian: UInt16(truncatingIfNeeded: s.psi.soi_proto.pri_tcp.tcpsi_ini.insi_lport))))
        }
        return out.sorted()
    }
}

/// A small arrow in the menu bar. It opens a list of the servers running on this Mac.
@MainActor final class ServerMenu: NSObject, NSMenuDelegate {
    private var item: NSStatusItem!, servers: [Server] = [], timer: Timer?, asked: Set<pid_t> = []

    func start() {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength); item.autosaveName = "servers"
        let icon = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: "Running servers")?.withSymbolConfiguration(.init(pointSize: 9, weight: .semibold))
        icon?.isTemplate = true; item.button?.image = icon; item.button?.imagePosition = .imageTrailing
        item.button?.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        let menu = NSMenu(); menu.delegate = self; menu.autoenablesItems = false; item.menu = menu
        refresh()
        let t = Timer(timeInterval: 30, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.refresh() } }
        t.tolerance = 10; RunLoop.main.add(t, forMode: .common); timer = t
    }
    /// The number beside the arrow. Nothing is shown when nothing runs.
    private func refresh() {
        servers = Server.all(); asked.formIntersection(servers.map(\.pid))
        item.button?.title = servers.isEmpty ? "" : "\(servers.count)"
        item.button?.toolTip = servers.isEmpty ? "No servers running" : servers.map(\.project).joined(separator: ", ")
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        refresh(); menu.removeAllItems()
        guard !servers.isEmpty else { let m = NSMenuItem(title: "No servers running", action: nil, keyEquivalent: ""); m.isEnabled = false; menu.addItem(m); return }
        for (i, s) in servers.enumerated() {
            let m = NSMenuItem(title: s.project, action: nil, keyEquivalent: ""); m.image = dot(asked.contains(s.pid) ? .systemOrange : .systemGreen)
            m.subtitle = ([s.kind] + (s.ports.isEmpty ? [] : [s.ports.prefix(3).map { ":\($0)" }.joined(separator: " ")]) + [size(s.memory)]).joined(separator: "  ·  ")
            let sub = NSMenu(); sub.autoenablesItems = false
            func add(_ title: String, _ action: Selector?, _ tag: Int = 0) { let x = NSMenuItem(title: title, action: action, keyEquivalent: ""); x.target = self; x.tag = tag; x.representedObject = i; x.isEnabled = action != nil; sub.addItem(x) }
            add("Running for \(age(s.started))" + (s.from.map { ", from \($0)" } ?? ""), nil)
            if let f = s.folder { add((f as NSString).abbreviatingWithTildeInPath, nil) }
            sub.addItem(.separator())
            for p in s.ports.prefix(3) where !["Postgres", "Redis", "MySQL", "MongoDB", "Android Emulator"].contains(s.kind) { add("Open localhost:\(p)", #selector(open), p) }
            if s.folder != nil { add("Show in Finder", #selector(reveal)) }
            sub.addItem(.separator())
            if asked.contains(s.pid) { add("Force Stop", #selector(force)) } else { add("Stop", #selector(stop)) }
            m.submenu = sub; menu.addItem(m)
        }
        if servers.count > 1 { menu.addItem(.separator()); let m = NSMenuItem(title: "Stop All", action: #selector(stopAll), keyEquivalent: ""); m.target = self; menu.addItem(m) }
    }

    private func server(_ m: NSMenuItem) -> Server? { (m.representedObject as? Int).flatMap { servers.indices.contains($0) ? servers[$0] : nil } }
    @objc private func open(_ m: NSMenuItem) { NSWorkspace.shared.open(URL(string: "http://localhost:\(m.tag)")!) }
    @objc private func reveal(_ m: NSMenuItem) { if let f = server(m)?.folder { NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: f) } }
    @objc private func stop(_ m: NSMenuItem) { if let s = server(m) { end(s) } }
    @objc private func force(_ m: NSMenuItem) { server(m)?.stop(force: true); later() }
    @objc private func stopAll() { servers.forEach(end) }
    private func end(_ s: Server) { asked.insert(s.pid); s.stop(); later() }
    private func later() { for t in [0.6, 3] { DispatchQueue.main.asyncAfter(deadline: .now() + t) { [weak self] in self?.refresh() } } }

    private func dot(_ c: NSColor) -> NSImage { NSImage(size: NSSize(width: 8, height: 8), flipped: false) { r in c.setFill(); NSBezierPath(ovalIn: r.insetBy(dx: 1, dy: 1)).fill(); return true } }
    private func size(_ b: UInt64) -> String { b >= 1 << 30 ? String(format: "%.1f GB", Double(b) / Double(1 << 30)) : "\(b >> 20) MB" }
    private func age(_ d: Date) -> String {
        let f = DateComponentsFormatter(); f.unitsStyle = .full; f.maximumUnitCount = 1; f.allowedUnits = [.day, .hour, .minute, .second]
        return f.string(from: max(1, Date.now.timeIntervalSince(d))) ?? "a moment"
    }
}
