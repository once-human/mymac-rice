import Foundation

/// Read-only facts about this Mac.
enum Machine {
    struct Server { let port: Int, name: String }
    struct Project: Sendable { let name: String, changes: Int, last: String, when: Int }

    static func cpu() -> (UInt64, UInt64) {
        var info = host_cpu_load_info(), n = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let host = mach_host_self(); defer { mach_port_deallocate(mach_task_self_, host) }
        _ = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { host_statistics(host, HOST_CPU_LOAD_INFO, $0, &n) } }
        let t = info.cpu_ticks, busy = UInt64(t.0) + UInt64(t.1) + UInt64(t.3)
        return (busy, busy + UInt64(t.2))
    }
    static func memory() -> Double {
        var v = vm_statistics64(), n = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let host = mach_host_self(); defer { mach_port_deallocate(mach_task_self_, host) }
        _ = withUnsafeMutablePointer(to: &v) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { host_statistics64(host, HOST_VM_INFO64, $0, &n) } }
        let app = Double(v.internal_page_count) - Double(v.purgeable_count)
        return min(1, (app + Double(v.wire_count) + Double(v.compressor_page_count)) * Double(getpagesize()) / Double(ProcessInfo.processInfo.physicalMemory))
    }
    static func disk() -> String {
        let v = try? URL(filePath: NSHomeDirectory()).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return ByteCountFormatter.string(fromByteCount: v?.volumeAvailableCapacityForImportantUsage ?? 0, countStyle: .file)
    }
    static func traffic() -> (UInt64, UInt64) {
        var first: UnsafeMutablePointer<ifaddrs>?, i: UInt64 = 0, o: UInt64 = 0
        guard getifaddrs(&first) == 0 else { return (0, 0) }
        defer { freeifaddrs(first) }
        for p in sequence(first: first!, next: { $0.pointee.ifa_next }) where p.pointee.ifa_addr?.pointee.sa_family == UInt8(AF_LINK) && String(cString: p.pointee.ifa_name).hasPrefix("en") {
            if let d = p.pointee.ifa_data?.assumingMemoryBound(to: if_data.self) { i += UInt64(d.pointee.ifi_ibytes); o += UInt64(d.pointee.ifi_obytes) }
        }
        return (i, o)
    }

    private static func run(_ tool: String, _ args: [String]) -> String {
        let p = Process(), out = Pipe()
        p.executableURL = URL(filePath: tool); p.arguments = args; p.standardOutput = out; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return "" }
        let d = out.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit(); return String(decoding: d, as: UTF8.self)
    }
    static func servers() async -> [Server] {
        await Task.detached(priority: .utility) {
            var name = "", found: [Int: Server] = [:]
            let tools: Set = ["node", "bun", "python3", "python", "python3.13", "go", "ruby", "deno", "php", "java", "next-server", "workerd"]
            for l in run("/usr/sbin/lsof", ["-nP", "-a", "-u", NSUserName(), "-iTCP", "-sTCP:LISTEN", "-F", "cn"]).split(separator: "\n") {
                if l.first == "c" { name = String(l.dropFirst()) }
                else if l.first == "n", let port = l.split(separator: ":").last.flatMap({ Int($0) }), tools.contains(name.lowercased()) { found[port] = Server(port: port, name: name) }
            }
            return found.values.sorted { $0.port < $1.port }
        }.value
    }
    static func projects() async -> [Project] {
        await Task.detached(priority: .utility) {
            let fm = FileManager.default, root = NSHomeDirectory() + "/Developer/now-playing"
            return ((try? fm.contentsOfDirectory(atPath: root)) ?? []).filter { fm.fileExists(atPath: "\(root)/\($0)/.git") }.map { n in
                let dir = "\(root)/\(n)", log = run("/usr/bin/git", ["-C", dir, "log", "-1", "--format=%ct%x09%s"]).split(separator: "\t", maxSplits: 1)
                let changes = run("/usr/bin/git", ["--no-optional-locks", "-C", dir, "status", "--porcelain"]).split(separator: "\n").count
                return Project(name: n, changes: changes, last: log.last.map { $0.trimmingCharacters(in: .newlines) } ?? "No commits yet", when: log.first.flatMap { Int($0) } ?? 0)
            }.sorted { $0.when > $1.when }
        }.value
    }
}
