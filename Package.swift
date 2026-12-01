// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "TilePad",
    platforms: [
        .macOS(.v14)
    ],
    targets: [
        .executableTarget(
            name: "TilePad",
            path: "Sources/TilePad"
        )
    ]
)
