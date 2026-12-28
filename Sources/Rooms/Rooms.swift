import SwiftUI

/// Edit this list to rename a desktop, recolour it or change what it shows. Then run ./build.sh.
struct Room: Identifiable {
    enum Widget { case calendar, network, projects, servers, system, palette }
    let id: Int, name: String, tint: Color, wallpaper: String, widgets: [Widget]

    static let all = [
        Room(id: 1, name: "Home", tint: Color(0x8FD0A4), wallpaper: "/System/Library/Desktop Pictures/Motion Green.madesktop", widgets: [.calendar]),
        Room(id: 2, name: "Browse", tint: Color(0x86B4E6), wallpaper: "Browse.png", widgets: [.network]),
        Room(id: 3, name: "Claude", tint: Color(0xE8936F), wallpaper: "Claude.png", widgets: [.projects]),
        Room(id: 4, name: "Build", tint: Color(0x7CC7B5), wallpaper: "Build.png", widgets: [.system, .servers]),
        Room(id: 5, name: "Studio", tint: Color(0xCB93C6), wallpaper: "Studio.png", widgets: [.palette]),
    ]
}

extension Color {
    init(_ h: UInt32) { self.init(.sRGB, red: Double(h >> 16 & 255) / 255, green: Double(h >> 8 & 255) / 255, blue: Double(h & 255) / 255) }
    static let ivory = Color(0xF5F1E8)
}

@main struct RoomsApp {
    @MainActor static func main() {
        let app = NSApplication.shared, delegate = Host()
        app.delegate = delegate; app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}
