// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "G3Studio",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(
            name: "G3Studio",
            targets: ["G3Studio"]
        )
    ],
    targets: [
        .executableTarget(
            name: "G3Studio",
            path: "Sources",
            linkerSettings: [
                .linkedLibrary("z"),
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("AVKit"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("CoreImage"),
                .linkedFramework("ImageIO"),
                .linkedFramework("PDFKit"),
                .linkedFramework("UniformTypeIdentifiers")
            ]
        )
    ]
)
