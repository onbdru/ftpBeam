// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "FTPBeam",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "FTPBeamCore",
            targets: ["FTPBeamCore"]
        )
    ],
    dependencies: [
        .package(url: "https://github.com/orlandos-nl/Citadel.git", from: "0.9.0")
    ],
    targets: [
        .target(
            name: "CLibCurl",
            path: "Sources/CLibCurl",
            publicHeadersPath: "include",
            linkerSettings: [
                .linkedLibrary("curl")
            ]
        ),
        .target(
            name: "FTPBeamCore",
            dependencies: [
                "CLibCurl",
                .product(name: "Citadel", package: "Citadel")
            ],
            path: "Sources/FTPBeamCore"
        ),
        .testTarget(
            name: "FTPBeamCoreTests",
            dependencies: ["FTPBeamCore"],
            path: "Tests/FTPBeamCoreTests"
        )
    ]
)
