// swift-tools-version: 6.0
import PackageDescription

let package = Package(name: "Rice", platforms: [.macOS(.v15)],
    targets: [.target(name: "DockSwipe"),
              .executableTarget(name: "Rice", dependencies: ["DockSwipe"], swiftSettings: [.swiftLanguageMode(.v5), .enableUpcomingFeature("BareSlashRegexLiterals")])])
