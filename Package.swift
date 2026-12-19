// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Hams",
    platforms: [.macOS("26.0")],
    targets: [
        .executableTarget(
            name: "Hams",
            path: "Sources/Hams",
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
