// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ReadingGlow",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "ReadingGlow", targets: ["ReadingGlow"])
    ],
    targets: [
        .executableTarget(
            name: "ReadingGlow",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("Carbon")
            ]
        )
    ]
)
