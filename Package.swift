// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DashBar",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "DashBar", targets: ["DashBar"])
    ],
    targets: [
        .target(
            name: "CPrivateBridge",
            path: "Sources/CPrivateBridge",
            publicHeadersPath: "include"
        ),
        .executableTarget(
            name: "DashBar",
            dependencies: ["CPrivateBridge"],
            path: "Sources/DashBar",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("AudioToolbox"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("CoreMediaIO"),
                .linkedFramework("CoreWLAN"),
                .linkedFramework("EventKit"),
                .linkedFramework("IOBluetooth"),
                .linkedFramework("IOKit"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("ServiceManagement")
            ]
        )
    ]
)
