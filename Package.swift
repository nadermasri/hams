// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Hams",
    platforms: [.macOS("26.0")],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.6.0"),
    ],
    targets: [
        .executableTarget(
            name: "Hams",
            dependencies: [.product(name: "Sparkle", package: "Sparkle")],
            path: "Sources/Hams",
            swiftSettings: [.swiftLanguageMode(.v5)],
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        )
    ]
)
