// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Outlines",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "OutlinesCore"),
        .executableTarget(name: "Outlines", dependencies: ["OutlinesCore"]),
        .executableTarget(name: "OutlinesCheck", dependencies: ["OutlinesCore"]),
    ]
)
