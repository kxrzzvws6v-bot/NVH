// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "NVHCore",
    products: [
        .library(name: "NVHCore", targets: ["NVHCore"])
    ],
    targets: [
        .target(name: "NVHCore"),
        .testTarget(name: "NVHCoreTests", dependencies: ["NVHCore"], resources: [
            .copy("Fixtures/vectors.json")
        ])
    ]
)
