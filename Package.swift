// swift-tools-version: 6.0
import Foundation
import PackageDescription

// A self-signed build (no Developer ID) is made without the updater. Under the hardened runtime a
// program may only load libraries signed by its own team, and a self-signed program has no team:
// it could not load the update framework at all. Switching that protection off instead would let
// any local program put code into an app that reads the keyboard. Such a build has no update
// feed either. scripts/package_dmg.sh sets this by itself.
let withoutUpdater = ProcessInfo.processInfo.environment["WRITERIGHT_NO_UPDATER"] == "1"

let package = Package(
    name: "WriteRight",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .library(name: "WriteRightCore", targets: ["WriteRightCore"]),
        .executable(name: "WriteRight", targets: ["WriteRight"])
    ],
    dependencies: [
        // The in-app updater. Pinned to one exact release; SwiftPM checks the downloaded framework
        // against the checksum in Sparkle's own manifest at that tag.
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.11.1")
    ],
    targets: [
        .target(
            name: "WriteRightCore",
            dependencies: []
        ),
        .executableTarget(
            name: "WriteRight",
            dependencies: withoutUpdater
                ? ["WriteRightCore"]
                : ["WriteRightCore", .product(name: "Sparkle", package: "Sparkle")],
            swiftSettings: withoutUpdater ? [.define("NO_UPDATER")] : []
        ),
        .testTarget(
            name: "WriteRightTests",
            dependencies: ["WriteRightCore"],
            // Test data, read from the source folder through #filePath; not built into a bundle
            exclude: ["Fixtures"]
        )
    ],
    swiftLanguageModes: [.v5]
)
