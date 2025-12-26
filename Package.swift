// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "PeerTalkSwift",
    platforms: [
        .iOS(.v15),
        .macOS(.v12)
    ],
    products: [
        .library(
            name: "PeerTalkSwift",
            targets: ["PeerTalkSwift"]
        )
    ],
    targets: [
        .target(
            name: "PeerTalkSwift",
            path: "Sources"
        ),
        .testTarget(
            name: "PeerTalkSwiftTests",
            dependencies: ["PeerTalkSwift"],
            path: "Tests"
        )
    ],
    swiftLanguageModes: [.v6]
)
