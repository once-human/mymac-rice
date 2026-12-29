// swift-tools-version: 6.0
import PackageDescription

let package = Package(name: "Rooms", platforms: [.macOS(.v15)],
    targets: [.target(name: "DockSwipe"),
              .executableTarget(name: "Rooms", dependencies: ["DockSwipe"], swiftSettings: [.swiftLanguageMode(.v5), .enableUpcomingFeature("BareSlashRegexLiterals")])])
