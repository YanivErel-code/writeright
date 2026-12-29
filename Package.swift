// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "WriteRight",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .library(name: "WriteRightCore", targets: ["WriteRightCore"]),
        .executable(name: "WriteRight", targets: ["WriteRight"])
    ],
    targets: [
        .target(
            name: "WriteRightCore",
            dependencies: []
        ),
        .executableTarget(
            name: "WriteRight",
            dependencies: ["WriteRightCore"]
        ),
        .testTarget(
            name: "WriteRightTests",
            dependencies: ["WriteRightCore"]
        )
    ],
    swiftLanguageModes: [.v5]
)
