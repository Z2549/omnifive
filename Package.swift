// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "OmniFive",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "OmniFive", targets: ["OmniFive"])
    ],
    targets: [
        .executableTarget(
            name: "OmniFive",
            path: "Sources/OmniFive",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("Carbon"),
                .linkedFramework("ServiceManagement")
            ]
        )
    ],
    swiftLanguageVersions: [.v5]
)