// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ACRev",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .library(name: "ACRevIPC", targets: ["ACRevIPC"]),
        .library(name: "ACRevCore", targets: ["ACRevCore"]),
        .executable(name: "acrev-engine", targets: ["ACRevEngine"]),
        .executable(name: "acrev-cli", targets: ["ACRevCLI"]),
        .executable(name: "ACRev", targets: ["ACRevApp"]),
        .executable(name: "acrev-tests", targets: ["ACRevTestRunner"]),
    ],
    targets: [
        .target(
            name: "ACRevIPC",
            dependencies: [],
            linkerSettings: [
                .linkedFramework("Security")
            ]
        ),
        .target(
            name: "ACRevCore",
            dependencies: ["ACRevIPC"],
            linkerSettings: [
                .linkedLibrary("sqlite3"),
                .linkedFramework("Security"),
                .linkedFramework("IOKit"),
                .linkedFramework("Network"),
                .linkedFramework("UserNotifications"),
                .linkedFramework("CryptoKit"),
                .linkedFramework("OSLog"),
            ]
        ),
        .executableTarget(
            name: "ACRevEngine",
            dependencies: ["ACRevCore", "ACRevIPC"],
            linkerSettings: [
                .linkedFramework("UserNotifications")
            ]
        ),
        .executableTarget(
            name: "ACRevCLI",
            dependencies: ["ACRevIPC", "ACRevCore"]
        ),
        .executableTarget(
            name: "ACRevApp",
            dependencies: ["ACRevIPC", "ACRevCore"],
            linkerSettings: [
                .linkedFramework("SwiftUI"),
                .linkedFramework("AppKit"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("UserNotifications"),
                .linkedFramework("Carbon"),
            ]
        ),
        .executableTarget(
            name: "ACRevTestRunner",
            dependencies: ["ACRevCore", "ACRevIPC"],
            path: "Tests/ACRevTestRunner",
            linkerSettings: [
                .linkedLibrary("sqlite3")
            ]
        ),
    ]
)
