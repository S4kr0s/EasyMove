// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "EasyMove",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(url: "https://github.com/S4kr0s/EasyKit.git", from: "1.0.0")
    ],
    targets: [
        // Logic without AppKit UI: window placement, migration and the permission state, covered by tests.
        .target(
            name: "EasyMoveCore",
            dependencies: [.product(name: "EasyKit", package: "EasyKit")],
            path: "Sources/EasyMoveCore",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "EasyMove",
            dependencies: [
                "EasyMoveCore",
                .product(name: "EasyKit", package: "EasyKit"),
                // Sparkle updates. build.sh embeds and signs Sparkle.framework.
                .product(name: "EasyUpdater", package: "EasyKit")
            ],
            path: "Sources/EasyMove",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "EasyMoveTests",
            dependencies: ["EasyMoveCore"],
            path: "Tests/EasyMoveTests",
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
