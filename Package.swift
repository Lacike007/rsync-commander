// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "RsyncFinder",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "RsyncFinder",
            path: "Sources/RsyncFinder"
        )
    ]
)
