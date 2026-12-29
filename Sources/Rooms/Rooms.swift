import AppKit

@main struct RoomsApp {
    @MainActor static func main() {
        let app = NSApplication.shared, delegate = Host()
        app.delegate = delegate; app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}
