// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "WTCore",
    platforms: [.iOS(.v26), .watchOS(.v26), .macOS(.v26)],
    products: [
        .library(name: "WTProto", targets: ["WTProto"]),
        .library(name: "WTConnect", targets: ["WTConnect"]),
        .library(name: "WTCore", targets: ["WTCore"]),
        .library(name: "WTSync", targets: ["WTSync"]),
    ],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift", from: "7.11.1"),
        .package(url: "https://github.com/apple/swift-protobuf", from: "1.38.1"),
        .package(url: "https://github.com/connectrpc/connect-swift", from: "1.2.3"),
    ],
    targets: [
        .target(name: "WTProto", dependencies: [
            .product(name: "SwiftProtobuf", package: "swift-protobuf"),
        ], path: "Sources/Generated/Proto"),
        .target(name: "WTConnect", dependencies: [
            "WTProto",
            .product(name: "Connect", package: "connect-swift"),
        ], path: "Sources/Generated/Connect"),
        .target(name: "WTCore", dependencies: [
            "WTProto",
            .product(name: "GRDB", package: "GRDB.swift"),
            .product(name: "SwiftProtobuf", package: "swift-protobuf"),
        ]),
        .target(name: "WTSync", dependencies: [
            "WTCore",
            "WTConnect",
            .product(name: "Connect", package: "connect-swift"),
            .product(name: "ConnectNIO", package: "connect-swift"),
        ]),
        .testTarget(name: "WTCoreTests", dependencies: [
            "WTCore",
            "WTProto",
            "WTConnect",
            .product(name: "GRDB", package: "GRDB.swift"),
            .product(name: "SwiftProtobuf", package: "swift-protobuf"),
        ]),
        .testTarget(name: "WTSyncTests", dependencies: [
            "WTSync",
            "WTCore",
            "WTConnect",
            "WTProto",
            .product(name: "Connect", package: "connect-swift"),
            .product(name: "GRDB", package: "GRDB.swift"),
        ]),
    ]
)
