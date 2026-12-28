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
}
