// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "RightCmd",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "RightCmdCore", targets: ["RightCmdCore"]),
        .executable(name: "RightCmd", targets: ["RightCmd"])
    ],
    targets: [
        .target(
            name: "RightCmdCore",
            path: "Sources/RightCmdCore"
        ),
        .executableTarget(
            name: "RightCmd",
            dependencies: ["RightCmdCore"],
            path: "Sources/RightCmd",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("Carbon"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("ServiceManagement")
            ]
        ),
        .testTarget(
            name: "RightCmdCoreTests",
            dependencies: ["RightCmdCore"],
            path: "Tests/RightCmdCoreTests"
        )
    ]
)
