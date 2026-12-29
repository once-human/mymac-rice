import AppKit

/// Edit this list to rename a desktop or change its wallpaper. Then run ./build.sh.
struct Room: Identifiable {
    let id: Int, name: String, wallpaper: String

    static let all = [
        Room(id: 1, name: "Home", wallpaper: "/System/Library/Desktop Pictures/Motion Green.madesktop"),
        Room(id: 2, name: "Browse", wallpaper: "Named/Browse.png"),
        Room(id: 3, name: "Claude", wallpaper: "Named/Claude.png"),
        Room(id: 4, name: "Build", wallpaper: "Named/Build.png"),
        Room(id: 5, name: "Studio", wallpaper: "Named/Studio.png"),
    ]
}

@main struct RoomsApp {
    @MainActor static func main() {
        if CommandLine.arguments.contains("--guardian") { Guardian.wait() }
        let app = NSApplication.shared, delegate = Host()
        app.delegate = delegate; app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}
