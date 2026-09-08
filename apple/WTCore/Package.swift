// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "WTCore",
    platforms: [.iOS(.v17), .watchOS(.v10), .macOS(.v14)],
    products: [
        .library(name: "WTCore", targets: ["WTCore"]),
        .library(name: "WTSync", targets: ["WTSync"]),
    ],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift", from: "7.11.1"),
        .package(url: "https://github.com/apple/swift-protobuf", from: "1.38.1"),
        .package(url: "https://github.com/connectrpc/connect-swift", from: "1.2.3"),
    ],
    targets: [
        .target(name: "WTCore", dependencies: [
            .product(name: "GRDB", package: "GRDB.swift"),
            .product(name: "SwiftProtobuf", package: "swift-protobuf"),
        ]),
        .target(name: "WTSync", dependencies: [
            "WTCore",
            .product(name: "Connect", package: "connect-swift"),
        ]),
        .testTarget(name: "WTCoreTests", dependencies: ["WTCore"]),
    ]
)
