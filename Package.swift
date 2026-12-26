// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "AkkoControl",
    platforms: [.macOS("15.0")],
    targets: [
        .target(name: "CHID", linkerSettings: [.linkedFramework("IOKit"), .linkedFramework("CoreFoundation")]),
        .target(name: "AkkoCore", dependencies: ["CHID"]),
        .executableTarget(name: "AkkoControl", dependencies: ["AkkoCore"]),
        .testTarget(name: "AkkoCoreTests", dependencies: ["AkkoCore"])
    ]
)
