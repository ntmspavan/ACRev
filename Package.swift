// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ReviewOps",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .library(name: "ReviewOpsIPC", targets: ["ReviewOpsIPC"]),
        .library(name: "ReviewOpsCore", targets: ["ReviewOpsCore"]),
        .executable(name: "reviewops-engine", targets: ["ReviewOpsEngine"]),
        .executable(name: "reviewops-cli", targets: ["ReviewOpsCLI"]),
        .executable(name: "ReviewOps", targets: ["ReviewOpsApp"]),
        .executable(name: "reviewops-tests", targets: ["ReviewOpsTestRunner"]),
    ],
    targets: [
        .target(
            name: "ReviewOpsIPC",
            dependencies: [],
            linkerSettings: [
                .linkedFramework("Security")
            ]
        ),
        .target(
            name: "ReviewOpsCore",
            dependencies: ["ReviewOpsIPC"],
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
            name: "ReviewOpsEngine",
            dependencies: ["ReviewOpsCore", "ReviewOpsIPC"],
            linkerSettings: [
                .linkedFramework("UserNotifications")
            ]
        ),
        .executableTarget(
            name: "ReviewOpsCLI",
            dependencies: ["ReviewOpsIPC", "ReviewOpsCore"]
        ),
        .executableTarget(
            name: "ReviewOpsApp",
            dependencies: ["ReviewOpsIPC", "ReviewOpsCore"],
            linkerSettings: [
                .linkedFramework("SwiftUI"),
                .linkedFramework("AppKit"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("UserNotifications"),
                .linkedFramework("Carbon"),
            ]
        ),
        .executableTarget(
            name: "ReviewOpsTestRunner",
            dependencies: ["ReviewOpsCore", "ReviewOpsIPC"],
            path: "Tests/ReviewOpsTestRunner",
            linkerSettings: [
                .linkedLibrary("sqlite3")
            ]
        ),
    ]
)
