import AppKit
import CoreGraphics
import CoreImage
import Foundation

// MARK: - Localization (Italian / English matching macOS system locale)

public enum L10n {
    public static let isItalian: Bool = {
        Locale.preferredLanguages.first?.lowercased().hasPrefix("it") == true
    }()

    public static func t(_ en: String, _ it: String) -> String {
        isItalian ? it : en
    }

    // Menus & titles
    public static var appName: String { "G3 Studio" }
    public static var file: String { t("File", "File") }
    public static var open: String { t("Open…", "Apri…") }
    public static var save: String { t("Save", "Salva") }
    public static var saveAs: String { t("Save As…", "Salva col nome…") }
    public static var edit: String { t("Edit", "Modifica") }
    public static var undo: String { t("Undo", "Annulla") }
    public static var redo: String { t("Redo", "Ripeti") }
    public static var view: String { t("View", "Vista") }
    public static var tools: String { t("Tools", "Strumenti") }
    public static var help: String { t("Help", "Aiuto") }
    public static var preferences: String { t("Preferences…", "Impostazioni…") }
    public static var about: String { t("About G3 Studio", "Informazioni su G3 Studio") }

    // Toolbar actions
    public static var adjustWidth: String { t("Adjust to width", "Adatta alla larghezza") }
    public static var adjustHeight: String { t("Adjust to height", "Adatta all'altezza") }
    public static var zoomIn: String { t("Zoom in", "Ingrandisci") }
    public static var zoomOut: String { t("Zoom out", "Riduci") }
    public static var rotateCW: String { t("Rotate 90° clockwise", "Ruota di 90° in senso orario") }
    public static var rotateCCW: String { t("Rotate 90° counter-clockwise", "Ruota di 90° in senso antiorario") }
    public static var rotateSpecified: String { t("Rotate specified…", "Rotazione personalizzata…") }
    public static var flipH: String { t("Flip horizontally", "Capovolgi orizzontalmente") }
    public static var flipV: String { t("Flip vertically", "Capovolgi verticalmente") }
    public static var showAxes: String { t("Show axes…", "Mostra assi…") }
    public static var hideAxes: String { t("Hide axes", "Nascondi assi") }
    public static var showViewWindow: String { t("Show View Window…", "Mostra View Window…") }
    public static var resetEdits: String { t("Reset adjustments", "Reimposta modifiche") }

    // Video / timeline
    public static var start: String { "START" }
    public static var end: String { "END" }
    public static var back10: String { t("Back 10 frames", "Indietro di 10 fotogrammi") }
    public static var back1: String { t("Back 1 frame", "Indietro di 1 fotogramma") }
    public static var forward1: String { t("Forward 1 frame", "Avanti di 1 fotogramma") }
    public static var forward10: String { t("Forward 10 frames", "Avanti di 10 fotogrammi") }

    // Bottom / status
    public static var convert: String { t("Convert", "Converti") }
    public static var converting: String { t("Converting…", "Conversione in corso…") }
    public static var noImage: String { t("Drop images, a video, a PDF, or a .g3p/.g3b file", "Trascina immagini, un video, un PDF o un file .g3p/.g3b") }
    public static var noImageHint: String { t("Supports JPEG, PNG, GIF, BMP, TIFF, HEIC, PDF, MP4, MOV · Outputs 384×192 for fx-CG10/20/50", "Supporta JPEG, PNG, GIF, BMP, TIFF, HEIC, PDF, MP4, MOV · Output 384×192 per fx-CG10/20/50") }
    public static var calculatorPreview: String { t("Calculator Preview…", "Anteprima calcolatrice…") }
    public static var importPDF: String { t("Import & Split PDF…", "Importa e dividi PDF…") }
    public static var conversionComplete: String { t("Image conversion is complete.", "Conversione immagine completata.") }
    public static var autoConvertTitle: String { t("Auto convert?", "Convertire automaticamente?") }
    public static var autoConvertMessage: String {
        t("Do you want to convert the dropped image(s) immediately using the default framing, or open them for manual editing?",
          "Vuoi convertire subito le immagini trascinate con l'inquadratura predefinita o aprirle per modificarle manualmente?")
    }
    public static var yes: String { t("Yes", "Sì") }
    public static var no: String { t("No", "No") }
    public static var ok: String { "OK" }
    public static var cancel: String { t("Cancel", "Annulla") }
    public static var openManually: String { t("Open for Editing", "Apri per modificare") }
    public static var overwriteTitle: String { t("Overwrite existing file?", "Sovrascrivere il file esistente?") }
    public static var overwriteMessage: String {
        t("A file with the same name already exists. Do you want to overwrite it?",
          "Esiste già un file con lo stesso nome. Vuoi sovrascriverlo?")
    }
    public static var framesLabel: String { t("frames", "fotogrammi") }
    public static var squareLabel: String { t("Square (same scale for X and Y)", "Quadrato (stessa scala per X e Y)") }
    public static var prefsNumberOfFrames: String { t("Number of frames to extract (2–30)", "Numero di fotogrammi da estrarre (2–30)") }
    public static var prefsTimeInfo: String { t("Time information", "Informazioni temporali") }
    public static var prefsStartValue: String { t("Starting value", "Valore iniziale") }
    public static var prefsStepValue: String { t("Step", "Passo") }
    public static var sendToCalculator: String { t("Send to Calculator…", "Invia alla calcolatrice…") }
    public static var pasteImage: String { t("Paste Image", "Incolla immagine") }
    public static var copyPreview: String { t("Copy Calculator Preview", "Copia anteprima calcolatrice") }
    public static var exportPNG: String { t("Export PNG…", "Esporta PNG…") }
    public static var invertColors: String { t("Invert colors", "Inverti colori") }
    public static var addImages: String { t("Add images…", "Aggiungi immagini…") }
    public static var applyToAllFrames: String { t("Apply framing to all", "Applica a tutti") }
    public static var moveLeft: String { t("Move left", "Sposta a sinistra") }
    public static var moveRight: String { t("Move right", "Sposta a destra") }
    public static var duplicateFrame: String { t("Duplicate frame", "Duplica fotogramma") }
    public static var deleteFrame: String { t("Delete frame", "Elimina fotogramma") }
    public static var adjustments: String { t("Adjustments…", "Regolazioni…") }
    public static var editInDeck: String { t("Edit in Deck", "Modifica nel deck") }
    public static var saveProject: String { t("Save Project…", "Salva progetto…") }
    public static var openProject: String { t("Open Project…", "Apri progetto…") }
    public static var textNoteGenerator: String { t("New Text / Formula Card…", "Nuova scheda testo/formule…") }
    public static var batchConvert: String { t("Batch Convert…", "Conversione batch…") }
    public static var beforeAfter: String { t("Before / After", "Prima / Dopo") }
}

// MARK: - Transform, Enhancement & Axis Models

public enum ImageEnhancementMode: String, CaseIterable, Identifiable, Sendable, Codable {
    case original
    case crispDocument
    case highContrastBW

    public var id: String { rawValue }

    public var localizedName: String {
        switch self {
        case .original: return L10n.t("Original", "Originale")
        case .crispDocument: return L10n.t("Crisp Doc", "Documento nitido")
        case .highContrastBW: return L10n.t("High-Contrast B&W", "Testo B/N")
        }
    }
}

public extension RGB565DitherMode {
    var localizedName: String {
        switch self {
        case .none: return L10n.t("None", "Nessuno")
        case .floydSteinberg: return "Floyd-Steinberg"
        case .atkinson: return "Atkinson"
        case .bayer4x4: return "Bayer 4×4"
        }
    }
}

public struct ImageTransformState: Equatable, Sendable, Codable {
    public var offsetX: Double = 0.0   // in calculator pixels (384×192 space)
    public var offsetY: Double = 0.0   // in calculator pixels (positive = down in UI coords)
    public var zoom: Double = 1.0      // multiplier relative to fit-to-canvas scale
    public var rotation90Steps: Int = 0 // 0, 1, 2, 3 (clockwise)
    public var freeRotationDegrees: Double = 0.0 // -90...+90
    public var flipH: Bool = false
    public var flipV: Bool = false
    public var enhancement: ImageEnhancementMode = .original
    public var dither: RGB565DitherMode = .none
    public var invertColors: Bool = false
    public var contrast: Double = 1.0        // 0.5 ... 2.5
    public var brightness: Double = 0.0      // -0.5 ... 0.5
    public var sharpness: Double = 0.0       // 0.0 ... 2.0
    public var bwThreshold: Double = 0.55    // 0.15 ... 0.90 (normalized luminance)

    public var totalRotationDegrees: Double {
        Double(rotation90Steps) * 90.0 + freeRotationDegrees
    }

    public var hasManualToneAdjustments: Bool {
        abs(contrast - 1.0) > 0.005 || abs(brightness) > 0.005 || sharpness > 0.005 || abs(bwThreshold - 0.55) > 0.005
    }

    public static let identity = ImageTransformState()
}

public enum AxisScalePreset: Double, CaseIterable, Identifiable, Sendable {
    case small = 0.5
    case normal = 1.0
    case wide = 2.0
    case extraWide = 5.0

    public var id: Double { rawValue }
}

public struct AxisState: Equatable, Sendable, Codable {
    public var isVisible: Bool = false
    /// Origin offset from the center of the 384×192 calculator display (in px).
    /// Positive originX moves origin right; positive originY moves origin down.
    public var originOffsetX: Double = 0.0
    public var originOffsetY: Double = 0.0
    /// Total X span and Y span shown on the 384×192 display.
    public var xSpan: Double = 12.6
    public var ySpan: Double = 6.2
    public var isSquare: Bool = false

    public static let `default` = AxisState()

    public var viewWindow: G3ViewWindow {
        // Casio origin is measured in pixels from the left/top (or center shifted).
        // When originOffset == (0, 0), axis is centered:
        //   xMin = -xSpan/2, xMax = +xSpan/2
        //   yMin = -ySpan/2, yMax = +ySpan/2
        let axisPixelX = 192.0 + originOffsetX
        let axisPixelY = 96.0 - originOffsetY
        let rawXMin = -axisPixelX * (xSpan / 384.0)
        let xMin = G3Math.marume(rawXMin)
        let xMax = G3Math.marume(xSpan + xMin)

        let rawYMin = -axisPixelY * (ySpan / 192.0)
        let yMin = G3Math.marume(rawYMin)
        let yMax = G3Math.marume(ySpan + yMin)
        return G3ViewWindow(xMin: xMin, xMax: xMax, yMin: yMin, yMax: yMax)
    }

    public mutating func applyScaleChange(xFactor: Double, yFactor: Double) {
        xSpan = max(0.01, min(10000.0, G3Math.marume(xSpan * xFactor)))
        if isSquare {
            ySpan = max(0.01, min(10000.0, G3Math.marume(xSpan / 2.0)))
        } else {
            ySpan = max(0.01, min(10000.0, G3Math.marume(ySpan * yFactor)))
        }
    }
}

// MARK: - App Preferences

public final class AppPreferences: ObservableObject {
    public static let shared = AppPreferences()

    private let defaults = UserDefaults.standard
    private let framesKey = "NumberOfFrames"
    private let startTimeKey = "StartTime"
    private let stepTimeKey = "StepTime"
    private let askAutoConvertKey = "AskAutoConvertOnDrop"

    @Published public var numberOfFrames: Int {
        didSet {
            let clamped = max(2, min(30, numberOfFrames))
            if clamped != numberOfFrames { numberOfFrames = clamped }
            defaults.set(clamped, forKey: framesKey)
        }
    }

    @Published public var startTime: Double {
        didSet {
            defaults.set(startTime, forKey: startTimeKey)
        }
    }

    @Published public var stepTime: Double {
        didSet {
            defaults.set(stepTime, forKey: stepTimeKey)
        }
    }

    @Published public var askAutoConvertOnDrop: Bool {
        didSet {
            defaults.set(askAutoConvertOnDrop, forKey: askAutoConvertKey)
        }
    }

    private init() {
        let savedFrames = defaults.integer(forKey: framesKey)
        self.numberOfFrames = (2...30).contains(savedFrames) ? savedFrames : 10

        if defaults.object(forKey: startTimeKey) != nil {
            self.startTime = defaults.double(forKey: startTimeKey)
        } else {
            self.startTime = 0.0
        }

        if defaults.object(forKey: stepTimeKey) != nil {
            let s = defaults.double(forKey: stepTimeKey)
            self.stepTime = (s >= 0.001 && s <= 1000.0) ? s : 1.0
        } else {
            self.stepTime = 1.0
        }

        if defaults.object(forKey: askAutoConvertKey) != nil {
            self.askAutoConvertOnDrop = defaults.bool(forKey: askAutoConvertKey)
        } else {
            self.askAutoConvertOnDrop = true
        }
    }

    public func validateAndApply(framesText: String, startText: String, stepText: String) -> String? {
        guard let f = Int(framesText.trimmingCharacters(in: .whitespaces)), (2...30).contains(f) else {
            return L10n.t("Input a value from 2 to 30.", "Inserisci un valore compreso tra 2 e 30.")
        }
        let sClean = startText.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard let startVal = Double(sClean),
              startVal == 0.0 || (startVal >= 0.001 && startVal <= 1000.0) else {
            return L10n.t("Input 0 or a value from 0.001 to 1000.", "Inserisci 0 oppure un valore tra 0.001 e 1000.")
        }
        let stepClean = stepText.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard let stepVal = Double(stepClean), stepVal >= 0.001 && stepVal <= 1000.0 else {
            return L10n.t("Input a value from 0.001 to 1000.", "Inserisci un valore compreso tra 0.001 e 1000.")
        }
        numberOfFrames = f
        startTime = startVal
        stepTime = stepVal
        return nil
    }
}

// MARK: - CoreGraphics / CoreImage Renderer

public enum CasioImageRenderer {
    public static let canvasWidth = G3FormatEncoder.width   // 384
    public static let canvasHeight = G3FormatEncoder.height // 192

    /// Returns the effective rotated image bounding size before zoom.
    public static func rotatedSize(of image: CGImage, rotation90Steps: Int) -> CGSize {
        let isSwapped = (abs(rotation90Steps) % 2) == 1
        return isSwapped
            ? CGSize(width: image.height, height: image.width)
            : CGSize(width: image.width, height: image.height)
    }

    /// Computes zoom multiplier that fits the image width exactly to 384 px.
    public static func fitWidthZoom(for image: CGImage, rotation90Steps: Int) -> Double {
        let base = fitContainScale(for: image, rotation90Steps: rotation90Steps)
        let rot = rotatedSize(of: image, rotation90Steps: rotation90Steps)
        guard base > 0, rot.width > 0 else { return 1.0 }
        let targetScale = Double(canvasWidth) / Double(rot.width)
        return targetScale / base
    }

    /// Computes zoom multiplier that fits the image height exactly to 192 px.
    public static func fitHeightZoom(for image: CGImage, rotation90Steps: Int) -> Double {
        let base = fitContainScale(for: image, rotation90Steps: rotation90Steps)
        let rot = rotatedSize(of: image, rotation90Steps: rotation90Steps)
        guard base > 0, rot.height > 0 else { return 1.0 }
        let targetScale = Double(canvasHeight) / Double(rot.height)
        return targetScale / base
    }

    /// Base scale so image fits inside 384×192 (contain).
    public static func fitContainScale(for image: CGImage, rotation90Steps: Int) -> Double {
        let rot = rotatedSize(of: image, rotation90Steps: rotation90Steps)
        guard rot.width > 0, rot.height > 0 else { return 1.0 }
        return min(Double(canvasWidth) / Double(rot.width), Double(canvasHeight) / Double(rot.height))
    }

    static func previewPixelScale(width: CGFloat, displayScale: CGFloat) -> Int {
        let scale = (width * displayScale / CGFloat(canvasWidth)).rounded(.up)
        return Int(min(8, max(1, scale)))
    }

    /// Renders an image with the user's transform onto the exact calculator canvas.
    /// A scale of 1 produces a 384×192 image for the encoder and LCD simulation.
    public static func render(
        image: CGImage,
        transform: ImageTransformState,
        pixelScale: Int = 1,
        backgroundColor: CGColor = CGColor(red: 1, green: 1, blue: 1, alpha: 1)
    ) -> CGImage? {
        let outW = canvasWidth * pixelScale
        let outH = canvasHeight * pixelScale
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                  data: nil,
                  width: outW,
                  height: outH,
                  bitsPerComponent: 8,
                  bytesPerRow: outW * 4,
                  space: colorSpace,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else { return nil }

        ctx.setFillColor(backgroundColor)
        ctx.fill(CGRect(x: 0, y: 0, width: outW, height: outH))
        ctx.interpolationQuality = .high

        // Work in logical 384×192 coordinates centered at (192, 96)
        ctx.scaleBy(x: CGFloat(pixelScale), y: CGFloat(pixelScale))
        ctx.translateBy(
            x: CGFloat(canvasWidth) / 2.0 + CGFloat(transform.offsetX),
            y: CGFloat(canvasHeight) / 2.0 - CGFloat(transform.offsetY)
        )

        // CoreGraphics positive angle is counter-clockwise; UI clockwise is negative angle.
        let radians = -CGFloat(transform.totalRotationDegrees) * .pi / 180.0
        ctx.rotate(by: radians)

        let baseScale = fitContainScale(for: image, rotation90Steps: transform.rotation90Steps)
        let effectiveScale = CGFloat(baseScale * transform.zoom)
        let sx: CGFloat = (transform.flipH ? -1 : 1) * effectiveScale
        let sy: CGFloat = (transform.flipV ? -1 : 1) * effectiveScale
        ctx.scaleBy(x: sx, y: sy)

        let drawRect = CGRect(
            x: -CGFloat(image.width) / 2.0,
            y: -CGFloat(image.height) / 2.0,
            width: CGFloat(image.width),
            height: CGFloat(image.height)
        )
        ctx.draw(image, in: drawRect)
        guard let baseImage = ctx.makeImage() else { return nil }
        guard let enhanced = applyEnhancement(
            to: baseImage,
            mode: transform.enhancement,
            contrast: transform.contrast,
            brightness: transform.brightness,
            sharpness: transform.sharpness,
            bwThreshold: transform.bwThreshold
        ) else { return nil }
        return transform.invertColors ? (invert(enhanced) ?? enhanced) : enhanced
    }

    public static func invert(_ image: CGImage) -> CGImage? {
        let w = image.width
        let h = image.height
        let bpr = w * 4
        var rgba = [UInt8](repeating: 255, count: bpr * h)
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                  data: &rgba, width: w, height: h, bitsPerComponent: 8, bytesPerRow: bpr,
                  space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        for i in stride(from: 0, to: rgba.count, by: 4) {
            rgba[i] = 255 - rgba[i]
            rgba[i + 1] = 255 - rgba[i + 1]
            rgba[i + 2] = 255 - rgba[i + 2]
            rgba[i + 3] = 255
        }
        return ctx.makeImage()
    }

    private static let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    /// Applies readability presets and manual tone sliders tuned for 384×192 calculator LCDs.
    public static func applyEnhancement(
        to image: CGImage,
        mode: ImageEnhancementMode,
        contrast: Double = 1.0,
        brightness: Double = 0.0,
        sharpness: Double = 0.0,
        bwThreshold: Double = 0.55
    ) -> CGImage? {
        let hasTone = abs(contrast - 1.0) > 0.005 || abs(brightness) > 0.005 || sharpness > 0.005
        guard mode != .original || hasTone else { return image }
        var ciImage = CIImage(cgImage: image)

        switch mode {
        case .original:
            if abs(contrast - 1.0) > 0.005 || abs(brightness) > 0.005 {
                if let adj = CIFilter(name: "CIColorControls", parameters: [
                    kCIInputImageKey: ciImage,
                    kCIInputContrastKey: contrast,
                    kCIInputBrightnessKey: brightness
                ])?.outputImage {
                    ciImage = adj
                }
            }
            if sharpness > 0.005 {
                if let sharp = CIFilter(name: "CISharpenLuminance", parameters: [
                    kCIInputImageKey: ciImage,
                    kCIInputSharpnessKey: sharpness
                ])?.outputImage {
                    ciImage = sharp
                }
            }
            return ciContext.createCGImage(ciImage, from: ciImage.extent) ?? image

        case .crispDocument:
            // High-contrast grayscale + unsharp mask for razor-sharp small formulas & text
            if let mono = CIFilter(name: "CIColorControls", parameters: [
                kCIInputImageKey: ciImage,
                kCIInputSaturationKey: 0.0,
                kCIInputContrastKey: 1.55 * contrast,
                kCIInputBrightnessKey: 0.06 + brightness
            ])?.outputImage {
                ciImage = mono
            }
            if let sharp = CIFilter(name: "CISharpenLuminance", parameters: [
                kCIInputImageKey: ciImage,
                kCIInputSharpnessKey: 0.75 + sharpness
            ])?.outputImage {
                ciImage = sharp
            }
            return ciContext.createCGImage(ciImage, from: ciImage.extent) ?? image

        case .highContrastBW:
            // Apply optional tone adjustments before thresholding
            var source = image
            if hasTone {
                if let adj = CIFilter(name: "CIColorControls", parameters: [
                    kCIInputImageKey: ciImage,
                    kCIInputContrastKey: contrast,
                    kCIInputBrightnessKey: brightness
                ])?.outputImage {
                    ciImage = adj
                }
                if sharpness > 0.005, let sharp = CIFilter(name: "CISharpenLuminance", parameters: [
                    kCIInputImageKey: ciImage,
                    kCIInputSharpnessKey: sharpness
                ])?.outputImage {
                    ciImage = sharp
                }
                source = ciContext.createCGImage(ciImage, from: ciImage.extent) ?? image
            }

            // Crisp black-and-white threshold (great for scanned notes / dense math PDFs)
            let w = source.width
            let h = source.height
            let bpr = w * 4
            var rgba = [UInt8](repeating: 255, count: bpr * h)
            guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
                  let ctx = CGContext(
                      data: &rgba, width: w, height: h, bitsPerComponent: 8, bytesPerRow: bpr,
                      space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  )
            else { return source }
            ctx.draw(source, in: CGRect(x: 0, y: 0, width: w, height: h))

            let threshold = min(245.0, max(20.0, bwThreshold * 255.0))
            for i in stride(from: 0, to: rgba.count, by: 4) {
                let lum = 0.299 * Double(rgba[i]) + 0.587 * Double(rgba[i + 1]) + 0.114 * Double(rgba[i + 2])
                let v: UInt8 = lum < threshold ? 0 : 255
                rgba[i] = v
                rgba[i + 1] = v
                rgba[i + 2] = v
                rgba[i + 3] = 255
            }
            return ctx.makeImage() ?? source
        }
    }

    /// Loads a CGImage from disk, applying EXIF orientation automatically via ImageIO.
    public static func loadCGImage(from url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: 4096
        ]
        if let oriented = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
            return oriented
        }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    /// Creates a crisp small thumbnail for the 10-slot filmstrip.
    public static func makeThumbnail(from image: CGImage, transform: ImageTransformState) -> CGImage? {
        render(image: image, transform: transform, pixelScale: 1)
    }
}
