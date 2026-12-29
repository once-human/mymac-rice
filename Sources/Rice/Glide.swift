import AppKit
import DockSwipe

/// Switches desktops with the Mac's own slide, only faster. macOS has no speed setting, but the Dock lets the slide
/// follow a trackpad swipe, so this plays a swipe with its own timing.
@MainActor enum Glide {
    static var on = UserDefaults.standard.object(forKey: "glide") as? Bool ?? true { didSet { UserDefaults.standard.set(on, forKey: "glide"); Swipes.shared.on = on } }
    /// Seconds for one desktop, and how firmly it ends. Firm enough that nothing is left to settle.
    private static let length = 0.16, fling = 200.0
    private static var timer: DispatchSourceTimer?
    static var busy: Bool { timer != nil }

    static var far: (Int) -> Void = { _ in }
    private static var next: Int?
    /// To a desktop by its number. Pressing another number during the slide goes there next.
    static func go(to desktop: Int) {
        if busy { next = desktop; return }
        guard let n = Spaces.steps(to: desktop), n != 0 else { return }
        // Apple's own jump is the quickest way past several desktops.
        guard abs(n) == 1 else { far(desktop); return }
        Spaces.head(n)
        move(n) { DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { if let d = next { next = nil; go(to: d) } } }
    }

    /// Moves this many desktops, to the right if positive.
    static func move(_ steps: Int, done: @escaping @MainActor () -> Void = {}) {
        guard steps != 0, timer == nil else { return }
        let natural = UserDefaults.standard.object(forKey: "com.apple.swipescrolldirection") as? Bool ?? true
        play(axis: 1, to: Double(steps) * (natural ? -1 : 1), seconds: length, done: done)
    }

    /// Opens or closes Mission Control. Quicker than Apple's own way, which starts a little app first.
    static func missionControl(open: Bool) { if timer == nil { play(axis: 2, to: open ? 1 : -1, seconds: 0.1) } }

    private static func play(axis: Int32, to end: Double, seconds total: Double, done: @escaping @MainActor () -> Void = {}) {
        let start = CACurrentMediaTime()
        _ = dock_swipe(axis, 1, end * 0.0001, 0)
        let t = DispatchSource.makeTimerSource(flags: .strict, queue: .main)
        t.schedule(deadline: .now(), repeating: .milliseconds(8), leeway: .milliseconds(1))
        t.setEventHandler { MainActor.assumeIsolated {
            let x = min(1, (CACurrentMediaTime() - start) / total), ease = 1 - pow(1 - x, 2.2)
            _ = dock_swipe(axis, 2, end * max(0.0001, ease), 0)
            guard x >= 1 else { return }
            _ = dock_swipe(axis, 4, end, end * fling)
            timer?.cancel(); timer = nil; done()
        } }
        timer = t; t.resume()
    }
}

/// Makes trackpad swipes between desktops, and into Mission Control, land sooner. The slide still follows your fingers. Only the last event, when
/// you let go, is changed: a gentle finish is given the strength of a firm one.
final class Swipes: @unchecked Sendable {
    static let shared = Swipes()
    var on = UserDefaults.standard.object(forKey: "glide") as? Bool ?? true
    /// After you let go, Apple's slide takes about 0.42 seconds to land. This makes it about 0.23.
    private let firm = 13.0
    private var tap: CFMachPort?

    func start() {
        guard tap == nil else { return }
        // 30 is the Dock's own swipe event. Ordinary scrolling and other gestures never come through here.
        tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: 1 << 30, callback: { _, type, event, _ in
            if let firmer = Swipes.shared.finish(type, event) { return Unmanaged.passRetained(firmer) }
            return Unmanaged.passUnretained(event)
        }, userInfo: nil)
        guard let tap else { return }
        let t = Thread { CFRunLoopAddSource(CFRunLoopGetCurrent(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes); CFRunLoopRun() }
        t.name = "swipes"; t.qualityOfService = .userInteractive; t.start()
    }

    private func finish(_ type: CGEventType, _ e: CGEvent) -> CGEvent? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput { if let tap { CGEvent.tapEnable(tap: tap, enable: true) }; return nil }
        func f(_ n: UInt32) -> CGEventField { CGEventField(rawValue: n)! }
        let axis = e.getIntegerValueField(f(123))     // 1 is sideways, 2 is up and down
        // A Dock swipe that has just ended
        guard on, e.getIntegerValueField(.eventSourceUserData) != Int64(DOCK_SWIPE_OURS), e.getIntegerValueField(f(110)) == 23, axis == 1 || axis == 2, e.getIntegerValueField(f(132)) == 4 else { return nil }
        let written = e.getDoubleValueField(f(axis == 2 ? 130 : 129)), progress = e.getDoubleValueField(f(124)), speed = dock_swipe_speed(e)
        // Flicking back means you changed your mind.
        guard abs(speed) > 0.05, written * progress > 0 else { if axis == 1 { Spaces.forget() }; return nil }
        if axis == 1 {
            // There has to be a desktop there to land on, or you'd be thrown against the edge.
            let natural = UserDefaults.standard.object(forKey: "com.apple.swipescrolldirection") as? Bool ?? true
            guard Spaces.head((speed < 0) == natural ? 1 : -1) else { return nil }
        }
        return abs(speed) < firm ? dock_swipe_with_speed(e, firm) : nil
    }
}
