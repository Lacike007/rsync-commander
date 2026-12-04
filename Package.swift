// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "RsyncCommander",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "RsyncCommander",
            path: "Sources/RsyncCommander"
        )
    ]
)
