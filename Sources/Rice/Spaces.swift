import AppKit

// macOS has no public way to ask which desktop you are on. These calls only read.
@_silgen_name("CGSMainConnectionID") private func connection() -> Int32
@_silgen_name("CGSGetActiveSpace") private func activeSpace(_ c: Int32) -> UInt64
@_silgen_name("CGSCopyManagedDisplaySpaces") private func displaySpaces(_ c: Int32) -> CFArray?
@_silgen_name("CGSCopySpacesForWindows") private func windowSpaces(_ c: Int32, _ mask: Int32, _ windows: CFArray) -> CFArray?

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

    /// Every place you can be, left to right, and the one you are in. Full-screen apps count as places too.
    private static func places() -> (here: Int, desktops: [Int], count: Int)? {
        let now = activeSpace(connection())
        for display in displaySpaces(connection()) as? [[String: Any]] ?? [] {
            let all = display["Spaces"] as? [[String: Any]] ?? []
            guard let here = all.firstIndex(where: { ($0["id64"] as? NSNumber)?.uint64Value == now }) else { continue }
            return (heading() ?? here, all.indices.filter { (all[$0]["type"] as? NSNumber)?.intValue == 0 }, all.count)
        }
        return nil
    }

    // macOS only says you have moved a moment after the slide has landed. Until then, remember where you are going,
    // or a quick second swipe is judged from the wrong desktop.
    private static let lock = NSLock()
    nonisolated(unsafe) private static var goal: (place: Int, until: Double)?
    private static func heading() -> Int? { lock.withLock { goal.flatMap { CACurrentMediaTime() < $0.until ? $0.place : nil } } }
    static func forget() { lock.withLock { goal = nil } }

    static func id() -> UInt64? { activeSpace(connection()) }

    /// The desktops a window is on. Usually one.
    static func of(_ window: CGWindowID) -> Set<UInt64> {
        Set((windowSpaces(connection(), 7, [NSNumber(value: window)] as CFArray) as? [NSNumber] ?? []).map(\.uint64Value))
    }
    /// The desktop each display is showing now.
    static func showing() -> Set<UInt64> {
        Set((displaySpaces(connection()) as? [[String: Any]] ?? []).compactMap { (($0["Current Space"] as? [String: Any])?["id64"] as? NSNumber)?.uint64Value })
    }

    /// How many places to move, and which way, to get from here to a desktop.
    static func steps(to desktop: Int) -> Int? {
        guard let p = places(), p.desktops.indices.contains(desktop - 1) else { return nil }
        return p.desktops[desktop - 1] - p.here
    }
    /// Notes a move to the right (positive) or left. False if there is nothing there.
    @discardableResult static func head(_ steps: Int) -> Bool {
        guard let p = places() else { return false }
        let to = p.here + steps, fits = to >= 0 && to < p.count
        lock.withLock { goal = (fits ? to : p.here, CACurrentMediaTime() + 0.8) }
        return fits
    }
}
