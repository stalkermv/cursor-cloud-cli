// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "cursor-cloud-cli",
    platforms: [
        .macOS(.v15),
    ],
    products: [
        .library(
            name: "CursorCloudKit",
            targets: ["CursorCloudKit"]
        ),
        .executable(
            name: "cursor-cloud",
            targets: ["CursorCloudCLI"]
        ),
    ],
    targets: [
        .target(
            name: "CursorCloudKit",
            path: "Sources/CursorCloudKit",
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .executableTarget(
            name: "CursorCloudCLI",
            dependencies: ["CursorCloudKit"],
            path: "Sources/CursorCloudCLI",
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "CursorCloudKitTests",
            dependencies: ["CursorCloudKit"],
            path: "Tests/CursorCloudKitTests",
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "CursorCloudCLITests",
            dependencies: ["CursorCloudCLI", "CursorCloudKit"],
            path: "Tests/CursorCloudCLITests",
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
    ],
    swiftLanguageModes: [.v6]
)
