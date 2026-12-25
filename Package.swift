// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "FnSay",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "FnSay", targets: ["FnSay"])
    ],
    targets: [
        .executableTarget(name: "FnSay")
    ]
)
