// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Payhub",
    platforms: [
        .iOS(.v15),
        .macOS(.v12),
        .watchOS(.v8),
        .tvOS(.v15),
    ],
    products: [
        .library(name: "Payhub", targets: ["Payhub"]),
        .library(name: "PayhubUI", targets: ["PayhubUI"]),
    ],
    targets: [
        .target(
            name: "Payhub",
            path: "Sources/Payhub"
        ),
        .target(
            name: "PayhubUI",
            dependencies: ["Payhub"],
            path: "Sources/PayhubUI"
        ),
        .testTarget(
            name: "PayhubTests",
            dependencies: ["Payhub"],
            path: "Tests/PayhubTests",
            resources: [
                .copy("Resources/webhook-signing.json"),
                .copy("Resources/next-action-fixtures.json"),
            ]
        ),
    ]
)
