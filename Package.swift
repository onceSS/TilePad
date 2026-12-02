// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "TilePad",
    platforms: [
        .macOS(.v14)
    ],
    dependencies: [.package(url: "https://github.com/microsoft/fluentui-apple.git", exact: "0.35.0")],
    targets: [
        .executableTarget(
            name: "TilePad",
            dependencies: [.product(name: "FluentUI", package: "fluentui-apple")],
            path: "Sources/TilePad"
        )
    ]
)
