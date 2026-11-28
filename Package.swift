// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "ClaudePet",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "ClaudePet",
            path: "Sources/ClaudePet",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("IOKit"),
                .linkedFramework("CoreMediaIO"),
                .linkedFramework("Network"),
            ]
        )
    ]
)
