import AppKit
import CoreGraphics
import Foundation

public struct G3ProjectFrame: Codable, Sendable {
    public var pngDataBase64: String
    public var transform: ImageTransformState
}

public struct G3ProjectDocument: Codable, Sendable {
    public static let currentVersion = 1

    public var version: Int = currentVersion
    public var sourcePaths: [String]
    public var frames: [G3ProjectFrame]
    public var selectedFrameIndex: Int
    public var axisState: AxisState
    public var startTime: Double
    public var stepTime: Double

    public init(
        sourcePaths: [String],
        frames: [G3ProjectFrame],
        selectedFrameIndex: Int,
        axisState: AxisState,
        startTime: Double,
        stepTime: Double
    ) {
        self.sourcePaths = sourcePaths
        self.frames = frames
        self.selectedFrameIndex = selectedFrameIndex
        self.axisState = axisState
        self.startTime = startTime
        self.stepTime = stepTime
    }
}

public enum G3ProjectError: LocalizedError {
    case encodingFailed
    case decodingFailed
    case emptyProject

    public var errorDescription: String? {
        switch self {
        case .encodingFailed:
            return L10n.t("Failed to encode project file.", "Impossibile salvare il file progetto.")
        case .decodingFailed:
            return L10n.t("Invalid or corrupted .g3proj file.", "File .g3proj non valido o danneggiato.")
        case .emptyProject:
            return L10n.t("The project contains no valid frames.", "Il progetto non contiene fotogrammi validi.")
        }
    }
}

public enum G3ProjectStore {
    public static let fileExtension = "g3proj"

    public static func save(
        sourceURLs: [URL],
        images: [CGImage],
        transforms: [ImageTransformState],
        selectedFrameIndex: Int,
        axisState: AxisState,
        startTime: Double,
        stepTime: Double,
        to url: URL
    ) throws {
        var encodedFrames: [G3ProjectFrame] = []
        encodedFrames.reserveCapacity(images.count)

        for (idx, image) in images.enumerated() {
            guard let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
                throw G3ProjectError.encodingFailed
            }
            let xf = idx < transforms.count ? transforms[idx] : .identity
            encodedFrames.append(G3ProjectFrame(
                pngDataBase64: png.base64EncodedString(),
                transform: xf
            ))
        }

        let doc = G3ProjectDocument(
            sourcePaths: sourceURLs.map(\.path),
            frames: encodedFrames,
            selectedFrameIndex: max(0, min(encodedFrames.count - 1, selectedFrameIndex)),
            axisState: axisState,
            startTime: startTime,
            stepTime: stepTime
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(doc)
        try data.write(to: url, options: .atomic)
    }

    public static func load(from url: URL) throws -> (document: G3ProjectDocument, images: [CGImage]) {
        let data = try Data(contentsOf: url)
        guard let doc = try? JSONDecoder().decode(G3ProjectDocument.self, from: data) else {
            throw G3ProjectError.decodingFailed
        }

        var images: [CGImage] = []
        images.reserveCapacity(doc.frames.count)
        for frame in doc.frames {
            guard let pngData = Data(base64Encoded: frame.pngDataBase64),
                  let nsImage = NSImage(data: pngData),
                  let cgImage = nsImage.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
                throw G3ProjectError.decodingFailed
            }
            images.append(cgImage)
        }
        guard !images.isEmpty else {
            throw G3ProjectError.emptyProject
        }
        return (doc, images)
    }
}
