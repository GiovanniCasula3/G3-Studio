// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "CasioPictureConversionEngine",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(
            name: "CasioPictureConversionEngine",
            targets: ["CasioPictureConversionEngine"]
        )
    ],
    targets: [
        .executableTarget(
            name: "CasioPictureConversionEngine",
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
