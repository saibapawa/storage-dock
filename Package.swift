// swift-tools-version:5.9
import PackageDescription
let package = Package(
    name: "StorageDock",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "StorageDock", path: "Sources/StorageDock"),
        .testTarget(name: "StorageDockTests", dependencies: ["StorageDock"]),
    ]
)
