import AppKit

/// Counts the fingers on the trackpad. A click doesn't say how many fingers made it, so this asks Apple's private
/// MultitouchSupport. It keeps only the number, never where the fingers are.
final class Fingers: @unchecked Sendable {
    static let shared = Fingers()
    private let lock = NSLock()
    private var number = 0, at = 0.0
    /// How many are touching right now. An old answer doesn't count.
    var count: Int { lock.withLock { CACurrentMediaTime() - at < 0.5 ? number : 0 } }
    func saw(_ n: Int) { lock.withLock { number = n; at = CACurrentMediaTime() } }

    private typealias Frame = @convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer?, Int32, Double, Int32) -> Int32
    private typealias Hook = @convention(c) (UnsafeRawPointer, Frame) -> Void
    private typealias Start = @convention(c) (UnsafeRawPointer, Int32) -> Int32
    private typealias Stop = @convention(c) (UnsafeRawPointer) -> Int32
    private typealias List = @convention(c) () -> Unmanaged<CFArray>?
    private let lib = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_LAZY)
    private var pads: [AnyObject] = [], watching = false
    private func find<T>(_ name: String, _ type: T.Type) -> T? { dlsym(lib, name).map { unsafeBitCast($0, to: type) } }

    @MainActor func start() {
        guard !watching else { return }
        watching = true; connect()
        // The trackpad stops reporting after sleep until it is asked again.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { MainActor.assumeIsolated { self?.connect() } }
        }
    }
    @MainActor private func connect() {
        guard let list = find("MTDeviceCreateList", List.self), let hook = find("MTRegisterContactFrameCallback", Hook.self),
              let unhook = find("MTUnregisterContactFrameCallback", Hook.self),
              let start = find("MTDeviceStart", Start.self), let stop = find("MTDeviceStop", Stop.self) else { NSLog("Rice: can't read the trackpad"); return }
        for p in pads { let d = UnsafeRawPointer(Unmanaged.passUnretained(p).toOpaque()); unhook(d, Self.frame); _ = stop(d) }
        pads = list()?.takeRetainedValue() as? [AnyObject] ?? []
        for p in pads { let d = UnsafeRawPointer(Unmanaged.passUnretained(p).toOpaque()); hook(d, Self.frame); _ = start(d, 0) }
        if pads.isEmpty { NSLog("Rice: no trackpad found") }
    }
    private static let frame: Frame = { _, touches, count, _, _ in
        var n = 0
        // Each finger takes 96 bytes, with its state at 20: 3 is landing, 4 is touching.
        if let touches { for i in 0..<Int(count) { let s = touches.load(fromByteOffset: i * 96 + 20, as: Int32.self); if s == 3 || s == 4 { n += 1 } } }
        Fingers.shared.saw(n); return 0
    }
}
