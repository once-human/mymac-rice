import AppKit

// A private space of our own that floats above every desktop, so switching desktops doesn't move what's in it.
@_silgen_name("SLSMainConnectionID") private func connection() -> Int32
@_silgen_name("SLSSpaceCreate") private func create(_ c: Int32, _ one: Int32, _ zero: Int32) -> UInt64
@_silgen_name("SLSSpaceSetAbsoluteLevel") private func setLevel(_ c: Int32, _ space: UInt64, _ level: Int32) -> Int32
@_silgen_name("SLSShowSpaces") private func show(_ c: Int32, _ spaces: CFArray) -> Int32
@_silgen_name("SLSSpaceAddWindowsAndRemoveFromSpaces") private func move(_ c: Int32, _ space: UInt64, _ windows: CFArray, _ mask: Int32) -> Int32

@MainActor enum Above {
    private static let space: UInt64 = {
        let c = connection(), s = create(c, 1, 0)
        _ = setLevel(c, s, 400); _ = show(c, [NSNumber(value: s)] as CFArray); return s
    }()
    static func lift(_ window: NSWindow) { _ = move(connection(), space, [NSNumber(value: window.windowNumber)] as CFArray, 7) }
}
