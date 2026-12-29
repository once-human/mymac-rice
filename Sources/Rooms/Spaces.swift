import AppKit

// macOS has no public way to ask which desktop you are on. These two calls only read.
@_silgen_name("CGSMainConnectionID") private func connection() -> Int32
@_silgen_name("CGSGetActiveSpace") private func activeSpace(_ c: Int32) -> UInt64
@_silgen_name("CGSCopyManagedDisplaySpaces") private func displaySpaces(_ c: Int32) -> CFArray?

enum Spaces {
    /// 1 for the first desktop, 2 for the second, and nil inside a full-screen app.
    static func current() -> Int? {
        let now = activeSpace(connection())
        for display in displaySpaces(connection()) as? [[String: Any]] ?? [] {
            let desktops = (display["Spaces"] as? [[String: Any]] ?? []).filter { ($0["type"] as? NSNumber)?.intValue == 0 }
            if let i = desktops.firstIndex(where: { ($0["id64"] as? NSNumber)?.uint64Value == now }) { return i + 1 }
        }
        return nil
    }

    /// How many places to move, and which way, to get from here to a desktop. Full-screen apps count as places too.
    static func steps(to desktop: Int) -> Int? {
        let now = activeSpace(connection())
        for display in displaySpaces(connection()) as? [[String: Any]] ?? [] {
            let all = display["Spaces"] as? [[String: Any]] ?? []
            func id(_ s: [String: Any]) -> UInt64? { (s["id64"] as? NSNumber)?.uint64Value }
            guard let here = all.firstIndex(where: { id($0) == now }) else { continue }
            let desktops = all.indices.filter { (all[$0]["type"] as? NSNumber)?.intValue == 0 }
            return desktops.indices.contains(desktop - 1) ? desktops[desktop - 1] - here : nil
        }
        return nil
    }

    /// Whether there is anything one place to the right (1) or left (-1).
    static func hasNeighbour(_ way: Int) -> Bool {
        let now = activeSpace(connection())
        for display in displaySpaces(connection()) as? [[String: Any]] ?? [] {
            let all = (display["Spaces"] as? [[String: Any]] ?? []).map { ($0["id64"] as? NSNumber)?.uint64Value }
            if let i = all.firstIndex(of: now) { return all.indices.contains(i + way) }
        }
        return false
    }
}
