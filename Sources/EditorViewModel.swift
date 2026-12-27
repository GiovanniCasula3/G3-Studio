import AppKit
@preconcurrency import AVFoundation
import CoreGraphics
import Foundation
import UniformTypeIdentifiers

public enum LoadedContentMode: Equatable {
    case empty
    case stillImages([URL])
    case movie(URL)
    case g3Preview(URL, isMultiFrame: Bool, width: Int, height: Int, frameCount: Int, fileSize: Int, viewWindow: G3ViewWindow?, startTime: Double?, stepTime: Double?)
}

public struct PendingAlert: Identifiable {
    public let id = UUID()
    public let title: String
    public let message: String
}

@MainActor
public final class EditorViewModel: ObservableObject {
    // Supported file extensions
    public static let imageExtensions: Set<String> = [
        "jpg", "jpeg", "png", "gif", "bmp", "tif", "tiff", "heic", "heif", "webp", "pict", "pct"
    ]
    public static let movieExtensions: Set<String> = [
        "mov", "mp4", "m4v", "avi", "mpg", "mpeg", "mp4v"
    ]
    public static let g3Extensions: Set<String> = ["g3p", "g3b"]

    private struct PDFFrameEdits {
        let transform: ImageTransformState
        let undoStack: [ImageTransformState]
        let redoStack: [ImageTransformState]
    }

    // Content state
    @Published public var mode: LoadedContentMode = .empty
    @Published public var sourceImages: [CGImage] = [] {
        didSet {
            guard !isMutatingFrameDeck else { return }
            pdfPreviewRenderer = nil
            pdfPreviewFrame = nil
            frameEdits.removeAll()
            dragBaseOffset = nil
        }
    }
    private var isMutatingFrameDeck = false
    private var pdfPreviewRenderer: PDFSlicePreviewRenderer?
    private var frameEdits: [Int: PDFFrameEdits] = [:]
    @Published private var pdfPreviewFrame: (index: Int, image: CGImage)?
    @Published public var sourceURLs: [URL] = []
    @Published public private(set) var selectedFrameIndex: Int = 0
    @Published public var thumbnailPage: Int = 0 // 10 thumbnails per page
    @Published public var transform: ImageTransformState = .identity
    @Published public var axisState: AxisState = .default

    // Video state
    @Published public var player: AVPlayer?
    @Published public var isPlayingMovie: Bool = false
    @Published public var movieDuration: Double = 0.0
    @Published public var movieCurrentTime: Double = 0.0
    @Published public var movieStartTime: Double = 0.0
    @Published public var movieEndTime: Double = 0.0
    @Published public var isExtractingFrames: Bool = false
    @Published public var hasExtractedFrames: Bool = false
    @Published public var movieFPS: Double = 30.0
    private var timeObserverToken: Any?
    private var playerEndObserver: NSObjectProtocol?
    private var currentAsset: AVURLAsset?

    // UI state
    @Published public var isConverting: Bool = false
    @Published public var isShowingAxesPopover: Bool = false
    @Published public var isShowingRotateSheet: Bool = false
    @Published public var isShowingViewWindowSheet: Bool = false
    @Published public var isShowingPreferencesSheet: Bool = false
    @Published public var isShowingAboutSheet: Bool = false
    @Published public var isShowingCalculatorPreview: Bool = false
    @Published public var isShowingSendToCalculatorSheet: Bool = false
    @Published public var isShowingAdjustmentsPopover: Bool = false
    @Published public var isShowingTextNoteSheet: Bool = false
    @Published public var isShowingBatchSheet: Bool = false
    @Published public var isShowingRGB565Inline: Bool = false
    @Published public var pdfImportState: PDFImportState?
    private var showPreviewAfterPDFImport = false
    public let calculatorPreviewState = CalculatorPreviewState()
    public let usbManager = CalculatorUSBManager()
    public let textNoteState = TextNoteSheetState()
    public let batchState = BatchConverterState()
    @Published public var isDropTargeted: Bool = false
    @Published public var dragBaseOffset: CGSize?
    @Published public var axisBaseOrigin: CGSize?
    @Published public var rotateSheetAngle: Double = 0.0
    @Published public var rotateSheetOriginalAngle: Double = 0.0
    @Published public var rotateSheetAngleText: String = "0"
    @Published public var prefsFramesText: String = "10"
    @Published public var prefsStartText: String = "0"
    @Published public var prefsStepText: String = "1"
    @Published public var prefsAskDrop: Bool = true
    @Published public var prefsErrorMsg: String?
    @Published public var statusMessage: String = ""
    @Published public var pendingAlert: PendingAlert?
    @Published public var pendingAutoConvertURLs: [URL]?
    @Published public var pendingOverwriteURL: URL?

    // Undo / Redo
    @Published private var undoStack: [ImageTransformState] = []
    @Published private var redoStack: [ImageTransformState] = []
    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }

    // Recent files
    @Published public var recentFiles: [URL] = []

    public let preferences = AppPreferences.shared

    public init() {
        loadRecentFiles()
    }

    // MARK: - Derived State

    public var currentSourceImage: CGImage? {
        guard selectedFrameIndex >= 0 && selectedFrameIndex < sourceImages.count else { return nil }
        return sourceImages[selectedFrameIndex]
    }

    var hasPDFPreview: Bool { pdfPreviewRenderer != nil }

    var usesPerFrameEdits: Bool {
        sourceImages.count > 1 && !isG3ReadOnly
    }

    private var isG3ReadOnly: Bool {
        if case .g3Preview = mode { return true }
        return false
    }

    func transform(forFrameAt index: Int) -> ImageTransformState {
        guard usesPerFrameEdits, index != selectedFrameIndex else { return transform }
        return applyingCurrentFilters(to: frameEdits[index]?.transform ?? .identity)
    }

    var exportTransforms: [ImageTransformState] {
        sourceImages.indices.map { transform(forFrameAt: $0) }
    }

    private func applyingCurrentFilters(to geometry: ImageTransformState) -> ImageTransformState {
        var result = geometry
        result.enhancement = transform.enhancement
        result.dither = transform.dither
        result.invertColors = transform.invertColors
        result.contrast = transform.contrast
        result.brightness = transform.brightness
        result.sharpness = transform.sharpness
        result.bwThreshold = transform.bwThreshold
        return result
    }

    var currentPDFPreviewImage: CGImage? {
        guard let frame = pdfPreviewFrame, frame.index == selectedFrameIndex else { return nil }
        return frame.image
    }

    func refreshPDFPreview() async {
        guard let renderer = pdfPreviewRenderer else { return }
        let index = selectedFrameIndex
        guard currentPDFPreviewImage == nil else { return }
        let image = await renderer.render(at: index)
        guard !Task.isCancelled, renderer === pdfPreviewRenderer,
              index == selectedFrameIndex, let image else { return }
        pdfPreviewFrame = (index, image)
    }

    public var hasEditableMedia: Bool {
        switch mode {
        case .stillImages, .movie: return !sourceImages.isEmpty || player != nil
        default: return false
        }
    }

    public var canConvert: Bool {
        switch mode {
        case .stillImages:
            return !sourceImages.isEmpty && !isConverting
        case .movie:
            return sourceImages.count >= 2 && !isConverting && !isExtractingFrames
        case .empty, .g3Preview:
            return false
        }
    }

    public var outputExtension: String {
        switch mode {
        case .stillImages:
            return sourceImages.count <= 1 ? "g3p" : "g3b"
        case .movie:
            return "g3b"
        case .empty, .g3Preview:
            return "g3p"
        }
    }

    public var windowTitle: String {
        switch mode {
        case .empty:
            return L10n.appName
        case .stillImages(let urls):
            if urls.count == 1 {
                return "\(L10n.appName) — \(urls[0].lastPathComponent)"
            }
            return "\(L10n.appName) — \(urls.count) \(L10n.t("images", "immagini"))"
        case .movie(let url):
            return "\(L10n.appName) — \(url.lastPathComponent)"
        case .g3Preview(let url, _, _, _, _, _, _, _, _):
            return "\(L10n.appName) — \(url.lastPathComponent)"
        }
    }

    public var effectiveViewWindow: G3ViewWindow {
        axisState.viewWindow
    }

    public var totalPages: Int {
        max(1, Int(ceil(Double(sourceImages.count) / 10.0)))
    }

    public var currentPageIndices: [Int] {
        let start = thumbnailPage * 10
        guard start < sourceImages.count else { return [] }
        let end = min(start + 10, sourceImages.count)
        return Array(start..<end)
    }

    // MARK: - Open / Drop Files

    public func openPanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [
            .jpeg, .png, .gif, .bmp, .tiff, .heic, .webP, .pdf,
            .movie, .mpeg4Movie, .quickTimeMovie,
            UTType(filenameExtension: "g3p") ?? .data,
            UTType(filenameExtension: "g3b") ?? .data
        ]
        panel.title = L10n.open
        if panel.runModal() == .OK, !panel.urls.isEmpty {
            loadURLs(panel.urls, fromDrop: false)
        }
    }

    public func openPDFPanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.pdf]
        panel.title = L10n.importPDF
        if panel.runModal() == .OK, let url = panel.url {
            openPDF(url: url)
        }
    }

    public func openPDF(url: URL) {
        guard let state = PDFImportState(url: url) else {
            pendingAlert = PendingAlert(
                title: L10n.t("Error", "Errore"),
                message: L10n.t("Cannot open this PDF file or it contains no pages.", "Impossibile aprire questo file PDF o non contiene pagine.")
            )
            return
        }
        addRecentFile(url)
        showPreviewAfterPDFImport = false
        self.pdfImportState = state
    }

    func pdfImportSheetDidDismiss() {
        guard showPreviewAfterPDFImport else { return }
        showPreviewAfterPDFImport = false
        isShowingCalculatorPreview = hasPDFPreview && currentSourceImage != nil
    }

    public func executePDFImport(state: PDFImportState, onDone: @escaping () -> Void) {
        let url = state.url
        let opts = state.options
        let doc = state.document
        let viewWindow = self.effectiveViewWindow
        let startTime = self.preferences.startTime
        let stepTime = self.preferences.stepTime

        if opts.exportTarget == .loadIntoEditor {
            state.isProcessing = true
            Task.detached(priority: .userInitiated) {
                do {
                    let slices = try PDFSplitter.split(document: doc, options: opts)
                    let limited = Array(slices.prefix(30))
                    let images = limited.map(\.image)
                    await MainActor.run {
                        state.isProcessing = false
                        self.teardownMovie()
                        self.sourceImages = images
                        self.pdfPreviewRenderer = PDFSlicePreviewRenderer(document: doc, slices: limited)
                        self.isShowingRGB565Inline = false
                        self.sourceURLs = [url]
                        self.selectedFrameIndex = 0
                        self.thumbnailPage = 0
                        self.mode = .stillImages([url])
                        var initialXform = ImageTransformState.identity
                        initialXform.enhancement = opts.enhancement
                        initialXform.dither = opts.dither
                        self.transform = initialXform
                        self.undoStack.removeAll()
                        self.redoStack.removeAll()
                        self.hasExtractedFrames = false
                        let suffix = slices.count > 30
                            ? L10n.t(" (first 30 of \(slices.count))", " (prime 30 di \(slices.count))")
                            : ""
                        self.statusMessage = "\(images.count) \(L10n.t("PDF slices loaded", "porzioni PDF caricate"))\(suffix)"
                        self.showPreviewAfterPDFImport = true
                        onDone()
                    }
                } catch {
                    await MainActor.run {
                        state.isProcessing = false
                        state.errorMessage = error.localizedDescription
                    }
                }
            }
            return
        }

        // Batch export to chosen folder
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = url.deletingLastPathComponent()
        panel.prompt = L10n.t("Export Here", "Esporta qui")
        guard panel.runModal() == .OK, let folderURL = panel.url else { return }

        state.isProcessing = true
        let baseName = url.deletingPathExtension().lastPathComponent

        Task.detached(priority: .userInitiated) {
            do {
                let slices = try PDFSplitter.split(document: doc, options: opts)
                var writtenCount = 0
                var totalBytes = 0

                if opts.exportTarget == .exportSeparateG3P {
                    let digits = max(2, String(slices.count).count)
                    var pdfXform = ImageTransformState.identity
                    pdfXform.enhancement = opts.enhancement
                    pdfXform.dither = opts.dither
                    for (idx, slice) in slices.enumerated() {
                        guard let rendered = CasioImageRenderer.render(image: slice.image, transform: pdfXform, pixelScale: 1) else {
                            continue
                        }
                        let data = try G3FormatEncoder.encodeG3P(
                            image: rendered,
                            viewWindow: viewWindow,
                            ditherMode: opts.dither
                        )
                        let fileName = String(format: "%@_%0*d.g3p", baseName, digits, idx + 1)
                        try data.write(to: folderURL.appendingPathComponent(fileName), options: .atomic)
                        writtenCount += 1
                        totalBytes += data.count
                    }
                } else {
                    // Chunk into .g3b packs of max 30 frames each (Casio limit)
                    let chunkSize = 30
                    var pdfXform = ImageTransformState.identity
                    pdfXform.enhancement = opts.enhancement
                    pdfXform.dither = opts.dither
                    var part = 1
                    var offset = 0
                    while offset < slices.count {
                        let end = min(slices.count, offset + chunkSize)
                        var renderedChunk: [CGImage] = []
                        for s in slices[offset..<end] {
                            if let r = CasioImageRenderer.render(image: s.image, transform: pdfXform, pixelScale: 1) {
                                renderedChunk.append(r)
                            }
                        }
                        let data: Data
                        let ext: String
                        if renderedChunk.count == 1 {
                            data = try G3FormatEncoder.encodeG3P(
                                image: renderedChunk[0],
                                viewWindow: viewWindow,
                                ditherMode: opts.dither
                            )
                            ext = "g3p"
                        } else {
                            data = try G3FormatEncoder.encodeG3B(
                                images: renderedChunk,
                                viewWindow: viewWindow,
                                startTime: startTime,
                                stepTime: stepTime,
                                ditherMode: opts.dither
                            )
                            ext = "g3b"
                        }
                        let fileName = slices.count <= 30
                            ? "\(baseName).\(ext)"
                            : String(format: "%@_part%d.%@", baseName, part, ext)
                        try data.write(to: folderURL.appendingPathComponent(fileName), options: .atomic)
                        writtenCount += 1
                        totalBytes += data.count
                        part += 1
                        offset = end
                    }
                }

                let kb = Double(totalBytes) / 1024.0
                let sliceTotal = slices.count
                let finalWritten = writtenCount
                await MainActor.run {
                    state.isProcessing = false
                    onDone()
                    self.statusMessage = String(format: "%d file · %.1f KB", finalWritten, kb)
                    self.pendingAlert = PendingAlert(
                        title: L10n.t("PDF Export Complete", "Esportazione PDF completata"),
                        message: String(
                            format: L10n.t(
                                "Exported %d slice(s) into %d file(s) (%.1f KB total):\n%@",
                                "Esportate %d porzioni in %d file (%.1f KB totali):\n%@"
                            ),
                            sliceTotal, finalWritten, kb, folderURL.path
                        )
                    )
                }
            } catch {
                await MainActor.run {
                    state.isProcessing = false
                    state.errorMessage = error.localizedDescription
                }
            }
        }
    }

    public func loadURLs(_ urls: [URL], fromDrop: Bool) {
        let sorted = urls.sorted {
            $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
        }
        guard let first = sorted.first else { return }

        let ext = first.pathExtension.lowercased()
        if ext == G3ProjectStore.fileExtension {
            openProject(url: first)
            return
        }

        if ext == "pdf" {
            openPDF(url: first)
            return
        }

        if Self.g3Extensions.contains(ext) {
            loadG3File(url: first)
            return
        }

        if Self.movieExtensions.contains(ext) {
            loadMovie(url: first)
            return
        }

        let imageURLs = sorted.filter { Self.imageExtensions.contains($0.pathExtension.lowercased()) }
        guard !imageURLs.isEmpty else {
            pendingAlert = PendingAlert(
                title: L10n.t("Unsupported File", "File non supportato"),
                message: L10n.t("This is a non-supported file type.", "Questo tipo di file non è supportato.")
            )
            return
        }

        if imageURLs.count > 30 {
            pendingAlert = PendingAlert(
                title: L10n.t("Too Many Images", "Troppe immagini"),
                message: L10n.t(
                    "You are attempting to open \(imageURLs.count) images. The maximum number of files that can be open at one time is 30.",
                    "Stai tentando di aprire \(imageURLs.count) immagini. Il numero massimo consentito contemporaneamente è 30."
                )
            )
            return
        }

        if fromDrop && preferences.askAutoConvertOnDrop {
            pendingAutoConvertURLs = imageURLs
            return
        }

        loadStillImages(urls: imageURLs)
    }

    public func confirmAutoConvert(autoConvert: Bool) {
        guard let urls = pendingAutoConvertURLs else { return }
        pendingAutoConvertURLs = nil
        loadStillImages(urls: urls)
        if autoConvert && !sourceImages.isEmpty {
            performDefaultConvert()
        }
    }

    public func loadStillImages(urls: [URL]) {
        teardownMovie()

        var images: [CGImage] = []
        var loadedURLs: [URL] = []

        for url in urls {
            guard let img = CasioImageRenderer.loadCGImage(from: url) else { continue }
            images.append(img)
            loadedURLs.append(url)
        }

        guard !images.isEmpty else {
            pendingAlert = PendingAlert(
                title: L10n.t("Error", "Errore"),
                message: L10n.t("This is an incorrect format file.", "Il formato del file non è valido.")
            )
            return
        }

        // Check if images are smaller than Casio minimum (192x96) and warn gently
        if images.contains(where: { $0.width < 192 || $0.height < 96 }) {
            statusMessage = L10n.t(
                "Note: Image is smaller than 192×96 and will be upscaled to 384×192.",
                "Nota: l'immagine è più piccola di 192×96 e verrà scalata a 384×192."
            )
        } else {
            statusMessage = images.count == 1
                ? "\(images[0].width)×\(images[0].height) → 384×192 (.g3p)"
                : "\(images.count) \(L10n.framesLabel) → 384×192 (.g3b)"
        }

        self.sourceImages = images
        self.sourceURLs = loadedURLs
        self.selectedFrameIndex = 0
        self.thumbnailPage = 0
        self.mode = .stillImages(loadedURLs)
        self.transform = .identity
        self.undoStack.removeAll()
        self.redoStack.removeAll()
        self.hasExtractedFrames = false
        for u in loadedURLs.prefix(5) { addRecentFile(u) }
    }

    public func loadG3File(url: URL) {
        teardownMovie()
        do {
            let data = try Data(contentsOf: url)
            let decoded = try G3FormatDecoder.decode(data: data, sourceURL: url)
            self.sourceImages = decoded.frames
            self.sourceURLs = [url]
            self.selectedFrameIndex = 0
            self.thumbnailPage = 0
            self.transform = .identity
            self.undoStack.removeAll()
            self.redoStack.removeAll()
            self.mode = .g3Preview(
                url,
                isMultiFrame: decoded.isMultiFrame,
                width: decoded.width,
                height: decoded.height,
                frameCount: decoded.frames.count,
                fileSize: decoded.rawFileSize,
                viewWindow: decoded.viewWindow,
                startTime: decoded.startTime,
                stepTime: decoded.stepTime
            )
            if let vw = decoded.viewWindow {
                axisState.xSpan = max(0.01, vw.xMax - vw.xMin)
                axisState.ySpan = max(0.01, vw.yMax - vw.yMin)
            }
            let fmt = decoded.isMultiFrame ? "G3B" : "G3P"
            let kb = Double(decoded.rawFileSize) / 1024.0
            statusMessage = String(format: "%@ · %d×%d · %d %@ · %.1f KB",
                                   fmt, decoded.width, decoded.height,
                                   decoded.frames.count, L10n.framesLabel, kb)
            addRecentFile(url)
        } catch {
            pendingAlert = PendingAlert(
                title: L10n.t("Cannot Open File", "Impossibile aprire il file"),
                message: error.localizedDescription
            )
        }
    }

    // MARK: - Video (AVFoundation)

    public func loadMovie(url: URL) {
        teardownMovie()
        let asset = AVURLAsset(url: url)
        self.currentAsset = asset
        let item = AVPlayerItem(asset: asset)
        let newPlayer = AVPlayer(playerItem: item)
        self.player = newPlayer
        self.mode = .movie(url)
        self.sourceURLs = [url]
        self.sourceImages = []
        self.selectedFrameIndex = 0
        self.thumbnailPage = 0
        self.transform = .identity
        self.undoStack.removeAll()
        self.redoStack.removeAll()
        self.hasExtractedFrames = false
        self.isPlayingMovie = false
        addRecentFile(url)

        // Periodic time observer
        let interval = CMTime(seconds: 0.05, preferredTimescale: 600)
        timeObserverToken = newPlayer.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor in
                guard let self else { return }
                let secs = CMTimeGetSeconds(time)
                if secs.isFinite {
                    self.movieCurrentTime = max(0, min(self.movieDuration, secs))
                }
            }
        }

        playerEndObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.isPlayingMovie = false
            }
        }

        Task {
            do {
                let durCM = try await asset.load(.duration)
                let dur = CMTimeGetSeconds(durCM)
                guard dur.isFinite && dur > 0 else {
                    self.pendingAlert = PendingAlert(
                        title: L10n.t("Error", "Errore"),
                        message: L10n.t("This video file cannot be decoded.", "Impossibile decodificare questo file video.")
                    )
                    return
                }
                if let track = try? await asset.loadTracks(withMediaType: .video).first,
                   let rate = try? await track.load(.nominalFrameRate), rate > 0 {
                    self.movieFPS = Double(rate)
                }
                self.movieDuration = dur
                self.movieStartTime = 0.0
                self.movieEndTime = dur
                self.movieCurrentTime = 0.0
                self.statusMessage = "\(L10n.t("Video loaded", "Video caricato")) · \(Self.formatTime(dur))"
                await self.extractMovieFrames()
            } catch {
                self.pendingAlert = PendingAlert(
                    title: L10n.t("Error", "Errore"),
                    message: error.localizedDescription
                )
            }
        }
    }

    private func teardownMovie() {
        if let token = timeObserverToken, let p = player {
            p.removeTimeObserver(token)
        }
        timeObserverToken = nil
        if let obs = playerEndObserver {
            NotificationCenter.default.removeObserver(obs)
        }
        playerEndObserver = nil
        player?.pause()
        player = nil
        currentAsset = nil
        isPlayingMovie = false
        movieDuration = 0
        movieCurrentTime = 0
        movieStartTime = 0
        movieEndTime = 0
        hasExtractedFrames = false
    }

    public func togglePlayPause() {
        guard let player else { return }
        if isPlayingMovie {
            player.pause()
            isPlayingMovie = false
        } else {
            if movieCurrentTime >= movieDuration - 0.05 {
                seekMovie(to: movieStartTime)
            }
            player.play()
            isPlayingMovie = true
        }
    }

    public func stopMovie() {
        player?.pause()
        isPlayingMovie = false
        seekMovie(to: movieStartTime)
    }

    public func seekMovie(to seconds: Double) {
        guard let player, movieDuration > 0 else { return }
        let clamped = max(0, min(movieDuration, seconds))
        movieCurrentTime = clamped
        let cm = CMTime(seconds: clamped, preferredTimescale: 600)
        player.seek(to: cm, toleranceBefore: .zero, toleranceAfter: .zero)
    }

    public func stepMovieFrame(delta: Int) {
        player?.pause()
        isPlayingMovie = false
        let step = 1.0 / max(1.0, movieFPS)
        seekMovie(to: movieCurrentTime + Double(delta) * step)
    }

    public func fastJumpMovie(seconds: Double) {
        seekMovie(to: movieCurrentTime + seconds)
    }

    public func setStartToCurrentTime() {
        let val = max(0, min(movieDuration, movieCurrentTime))
        if val >= movieEndTime {
            movieStartTime = max(0, movieEndTime - 0.05)
        } else {
            movieStartTime = val
        }
        Task { await extractMovieFrames() }
    }

    public func setEndToCurrentTime() {
        let val = max(0, min(movieDuration, movieCurrentTime))
        if val <= movieStartTime {
            movieEndTime = min(movieDuration, movieStartTime + 0.05)
        } else {
            movieEndTime = val
        }
        Task { await extractMovieFrames() }
    }

    public func extractMovieFrames() async {
        guard let asset = currentAsset, movieDuration > 0 else { return }
        if abs(movieEndTime - movieStartTime) < 0.001 {
            pendingAlert = PendingAlert(
                title: L10n.t("Error", "Errore"),
                message: L10n.t(
                    "The start time and end time are identical. The file cannot be created.",
                    "Il tempo di inizio e di fine coincidono. Impossibile estrarre i fotogrammi."
                )
            )
            return
        }

        isExtractingFrames = true
        statusMessage = L10n.t("Extracting frames…", "Estrazione fotogrammi…")

        let count = preferences.numberOfFrames
        let start = min(movieStartTime, movieEndTime)
        let end = max(movieStartTime, movieEndTime)
        let step = (count > 1) ? (end - start) / Double(count - 1) : 0.0

        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.05, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.05, preferredTimescale: 600)

        var extracted: [CGImage] = []
        extracted.reserveCapacity(count)

        for i in 0..<count {
            let t = min(movieDuration, start + Double(i) * step)
            let cm = CMTime(seconds: t, preferredTimescale: 600)
            if let (cg, _) = try? await generator.image(at: cm) {
                extracted.append(cg)
            }
        }

        isExtractingFrames = false
        if !extracted.isEmpty {
            self.sourceImages = extracted
            self.selectedFrameIndex = min(self.selectedFrameIndex, extracted.count - 1)
            self.thumbnailPage = self.selectedFrameIndex / 10
            self.hasExtractedFrames = true
            self.statusMessage = "\(extracted.count) \(L10n.framesLabel) · \(Self.formatTime(start)) – \(Self.formatTime(end)) (.g3b)"
        }
    }

    public static func formatTime(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "00:00:00" }
        let total = Int(seconds.rounded(.down))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        return String(format: "%02d:%02d:%02d", h, m, s)
    }

    // MARK: - Transform Actions & Undo/Redo

    public func pushUndoSnapshot(_ snapshot: ImageTransformState? = nil) {
        let state = snapshot ?? transform
        if undoStack.last != state {
            undoStack.append(state)
            if undoStack.count > 50 { undoStack.removeFirst() }
        }
        redoStack.removeAll()
    }

    public func undo() {
        guard let prev = undoStack.popLast() else { return }
        redoStack.append(transform)
        transform = usesPerFrameEdits ? applyingCurrentFilters(to: prev) : prev
    }

    public func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(transform)
        transform = usesPerFrameEdits ? applyingCurrentFilters(to: next) : next
    }

    func panFrame(translation: CGSize, pointsPerPixel: CGFloat) {
        guard hasEditableMedia, currentSourceImage != nil, pointsPerPixel > 0 else { return }
        if dragBaseOffset == nil {
            pushUndoSnapshot()
            dragBaseOffset = CGSize(width: transform.offsetX, height: transform.offsetY)
        }
        guard let base = dragBaseOffset else { return }
        var updated = transform
        updated.offsetX = base.width + translation.width / pointsPerPixel
        updated.offsetY = base.height + translation.height / pointsPerPixel
        transform = updated
    }

    public func adjustToWidth() {
        guard let img = currentSourceImage else { return }
        pushUndoSnapshot()
        transform.zoom = CasioImageRenderer.fitWidthZoom(for: img, rotation90Steps: transform.rotation90Steps)
        transform.offsetX = 0
        transform.offsetY = 0
    }

    public func adjustToHeight() {
        guard let img = currentSourceImage else { return }
        pushUndoSnapshot()
        transform.zoom = CasioImageRenderer.fitHeightZoom(for: img, rotation90Steps: transform.rotation90Steps)
        transform.offsetX = 0
        transform.offsetY = 0
    }

    public func zoomBy(factor: Double) {
        guard currentSourceImage != nil else { return }
        let oldZoom = transform.zoom
        let newZoom = max(0.1, min(16.0, oldZoom * factor))
        guard abs(newZoom - oldZoom) > 0.0001 else { return }

        pushUndoSnapshot()
        let ratio = newZoom / oldZoom
        if axisState.isVisible {
            // Match CASIO behavior: zoom around axes origin when axes are visible!
            transform.offsetX = axisState.originOffsetX + (transform.offsetX - axisState.originOffsetX) * ratio
            transform.offsetY = axisState.originOffsetY + (transform.offsetY - axisState.originOffsetY) * ratio
        }
        transform.zoom = newZoom
    }

    public func rotate90Clockwise() {
        guard currentSourceImage != nil else { return }
        pushUndoSnapshot()
        transform.rotation90Steps = (transform.rotation90Steps + 1) % 4
    }

    public func rotate90CounterClockwise() {
        guard currentSourceImage != nil else { return }
        pushUndoSnapshot()
        transform.rotation90Steps = (transform.rotation90Steps + 3) % 4
    }

    public func flipHorizontally() {
        guard currentSourceImage != nil else { return }
        pushUndoSnapshot()
        transform.flipH.toggle()
    }

    public func flipVertically() {
        guard currentSourceImage != nil else { return }
        pushUndoSnapshot()
        transform.flipV.toggle()
    }

    public func applyFreeRotation(degrees: Double) {
        let clamped = max(-90.0, min(90.0, degrees))
        pushUndoSnapshot()
        transform.freeRotationDegrees = clamped
    }

    private var resetTransform: ImageTransformState {
        usesPerFrameEdits ? applyingCurrentFilters(to: .identity) : .identity
    }

    var canResetAdjustments: Bool { transform != resetTransform }

    public func resetAdjustments() {
        guard canResetAdjustments else { return }
        pushUndoSnapshot()
        transform = resetTransform
    }

    public func toggleAxes() {
        axisState.isVisible.toggle()
        if axisState.isVisible {
            isShowingAxesPopover = true
        }
    }

    // MARK: - Thumbnail Navigation

    public func selectFrame(_ index: Int) {
        guard sourceImages.indices.contains(index) else { return }
        if usesPerFrameEdits && index != selectedFrameIndex {
            let nextTransform = transform(forFrameAt: index)
            frameEdits[selectedFrameIndex] = PDFFrameEdits(
                transform: transform, undoStack: undoStack, redoStack: redoStack
            )
            undoStack = frameEdits[index]?.undoStack ?? []
            redoStack = frameEdits[index]?.redoStack ?? []
            dragBaseOffset = nil
            transform = nextTransform
        }
        selectedFrameIndex = index
        thumbnailPage = index / 10
    }

    public func stepThumbnail(delta: Int) {
        guard !sourceImages.isEmpty else { return }
        let target = max(0, min(sourceImages.count - 1, selectedFrameIndex + delta))
        selectFrame(target)
    }

    // MARK: - Edit Existing G3P/G3B, Projects (.g3proj) & Generated Text Slides

    public func editCurrentG3InDeck() {
        guard case .g3Preview(let url, _, _, _, _, _, let vw, let st, let step) = mode,
              !sourceImages.isEmpty else { return }
        if let vw {
            axisState.xSpan = max(0.01, vw.xMax - vw.xMin)
            axisState.ySpan = max(0.01, vw.yMax - vw.yMin)
        }
        if let st { preferences.startTime = st }
        if let step, step >= 0.001 && step <= 1000 { preferences.stepTime = step }

        isMutatingFrameDeck = true
        self.mode = .stillImages([url])
        isMutatingFrameDeck = false
        self.sourceURLs = [url]
        self.transform = .identity
        self.undoStack.removeAll()
        self.redoStack.removeAll()
        self.statusMessage = "\(sourceImages.count) \(L10n.framesLabel) · \(L10n.t("Editable deck", "Deck modificabile"))"
    }

    public func loadGeneratedTextSlides(_ slides: [CGImage], title: String) {
        guard !slides.isEmpty else { return }
        teardownMovie()
        let safeTitle = title
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/", with: "-")
        let fileBase = safeTitle.isEmpty ? "notes" : safeTitle
        let fallbackURL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Desktop")
            .appendingPathComponent("\(fileBase).png")

        self.sourceImages = Array(slides.prefix(30))
        self.sourceURLs = [fallbackURL]
        self.selectedFrameIndex = 0
        self.thumbnailPage = 0
        self.mode = .stillImages([fallbackURL])
        self.transform = .identity
        self.undoStack.removeAll()
        self.redoStack.removeAll()
        self.hasExtractedFrames = false
        self.statusMessage = "\(self.sourceImages.count) \(L10n.t("text slide(s) ready", "slide testo pronte")) (.\(outputExtension))"
    }

    public func saveProjectPanel() {
        guard !sourceImages.isEmpty else { return }
        let panel = NSSavePanel()
        panel.canCreateDirectories = true
        panel.title = L10n.saveProject
        if let ut = UTType(filenameExtension: G3ProjectStore.fileExtension) {
            panel.allowedContentTypes = [ut]
        }
        let baseName = sourceURLs.first?.deletingPathExtension().lastPathComponent ?? "project"
        panel.nameFieldStringValue = "\(baseName).\(G3ProjectStore.fileExtension)"
        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            try G3ProjectStore.save(
                sourceURLs: sourceURLs,
                images: sourceImages,
                transforms: exportTransforms,
                selectedFrameIndex: selectedFrameIndex,
                axisState: axisState,
                startTime: preferences.startTime,
                stepTime: preferences.stepTime,
                to: url
            )
            addRecentFile(url)
            statusMessage = "\(L10n.t("Project saved:", "Progetto salvato:")) \(url.lastPathComponent)"
        } catch {
            pendingAlert = PendingAlert(title: L10n.t("Error", "Errore"), message: error.localizedDescription)
        }
    }

    public func openProjectPanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        if let ut = UTType(filenameExtension: G3ProjectStore.fileExtension) {
            panel.allowedContentTypes = [ut]
        }
        panel.title = L10n.openProject
        guard panel.runModal() == .OK, let url = panel.url else { return }
        openProject(url: url)
    }

    public func openProject(url: URL) {
        do {
            let (doc, images) = try G3ProjectStore.load(from: url)
            teardownMovie()
            self.sourceImages = images
            let urls = doc.sourcePaths.map { URL(fileURLWithPath: $0) }
            self.sourceURLs = urls.isEmpty ? [url] : urls
            self.mode = .stillImages(self.sourceURLs)
            self.axisState = doc.axisState
            self.preferences.startTime = doc.startTime
            if doc.stepTime >= 0.001 && doc.stepTime <= 1000 {
                self.preferences.stepTime = doc.stepTime
            }
            for (idx, frame) in doc.frames.enumerated() where idx < images.count {
                self.frameEdits[idx] = PDFFrameEdits(transform: frame.transform, undoStack: [], redoStack: [])
            }
            let safeIdx = max(0, min(images.count - 1, doc.selectedFrameIndex))
            self.selectedFrameIndex = safeIdx
            self.thumbnailPage = safeIdx / 10
            self.transform = doc.frames.indices.contains(safeIdx) ? doc.frames[safeIdx].transform : .identity
            self.undoStack.removeAll()
            self.redoStack.removeAll()
            addRecentFile(url)
            self.statusMessage = "\(L10n.t("Project opened:", "Progetto aperto:")) \(url.lastPathComponent) (\(images.count) \(L10n.framesLabel))"
        } catch {
            pendingAlert = PendingAlert(title: L10n.t("Error", "Errore"), message: error.localizedDescription)
        }
    }

    // MARK: - Frame Deck Editing (Move, Duplicate, Delete, Add, Apply to All)

    private func saveCurrentFrameEdits() {
        frameEdits[selectedFrameIndex] = PDFFrameEdits(
            transform: transform, undoStack: undoStack, redoStack: redoStack
        )
    }

    public func applyCurrentFramingToAll() {
        guard sourceImages.count > 1, !isG3ReadOnly else { return }
        let template = transform
        for idx in sourceImages.indices {
            frameEdits[idx] = PDFFrameEdits(transform: template, undoStack: [], redoStack: [])
        }
        statusMessage = L10n.t(
            "Applied current framing to all \(sourceImages.count) frames.",
            "Inquadratura applicata a tutti i \(sourceImages.count) fotogrammi."
        )
    }

    public func moveSelectedFrame(delta: Int) {
        guard sourceImages.count > 1, !isG3ReadOnly else { return }
        let src = selectedFrameIndex
        let dst = src + delta
        guard sourceImages.indices.contains(dst) else { return }

        saveCurrentFrameEdits()
        let srcEdit = frameEdits[src]
        let dstEdit = frameEdits[dst]

        isMutatingFrameDeck = true
        sourceImages.swapAt(src, dst)
        isMutatingFrameDeck = false

        frameEdits[src] = dstEdit
        frameEdits[dst] = srcEdit
        pdfPreviewFrame = nil
        if let renderer = pdfPreviewRenderer {
            Task { await renderer.swap(src, dst) }
        }
        selectedFrameIndex = dst
        thumbnailPage = dst / 10
    }

    public func duplicateSelectedFrame() {
        guard !sourceImages.isEmpty, sourceImages.count < 30, !isG3ReadOnly else { return }
        let idx = selectedFrameIndex
        saveCurrentFrameEdits()

        let clonedImage = sourceImages[idx]
        var shifted: [Int: PDFFrameEdits] = [:]
        for (k, v) in frameEdits {
            if k <= idx {
                shifted[k] = v
            } else {
                shifted[k + 1] = v
            }
        }
        shifted[idx + 1] = PDFFrameEdits(transform: transform, undoStack: [], redoStack: [])

        isMutatingFrameDeck = true
        sourceImages.insert(clonedImage, at: idx + 1)
        isMutatingFrameDeck = false

        frameEdits = shifted
        pdfPreviewFrame = nil
        if let renderer = pdfPreviewRenderer {
            Task { await renderer.duplicate(at: idx) }
        }
        selectedFrameIndex = idx + 1
        thumbnailPage = (idx + 1) / 10
        statusMessage = "\(sourceImages.count) \(L10n.framesLabel) → 384×192 (.g3b)"
    }

    public func deleteSelectedFrame() {
        guard sourceImages.count > 1, !isG3ReadOnly else { return }
        let idx = selectedFrameIndex
        saveCurrentFrameEdits()

        var shifted: [Int: PDFFrameEdits] = [:]
        for (k, v) in frameEdits {
            if k < idx {
                shifted[k] = v
            } else if k > idx {
                shifted[k - 1] = v
            }
        }

        isMutatingFrameDeck = true
        sourceImages.remove(at: idx)
        isMutatingFrameDeck = false

        frameEdits = shifted
        pdfPreviewFrame = nil
        if let renderer = pdfPreviewRenderer {
            Task { await renderer.remove(at: idx) }
        }

        let newIdx = min(idx, sourceImages.count - 1)
        selectedFrameIndex = newIdx
        thumbnailPage = newIdx / 10
        let restored = frameEdits[newIdx]
        transform = applyingCurrentFilters(to: restored?.transform ?? .identity)
        undoStack = restored?.undoStack ?? []
        redoStack = restored?.redoStack ?? []
        dragBaseOffset = nil
        statusMessage = "\(sourceImages.count) \(L10n.framesLabel) → 384×192 (.\(outputExtension))"
    }

    public func appendImagesPanel() {
        guard !isG3ReadOnly, sourceImages.count < 30 else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.jpeg, .png, .gif, .bmp, .tiff, .heic, .webP]
        panel.title = L10n.addImages
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }

        let remaining = max(0, 30 - sourceImages.count)
        let sorted = panel.urls.sorted {
            $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
        }
        var added: [CGImage] = []
        for url in sorted.prefix(remaining) {
            if let img = CasioImageRenderer.loadCGImage(from: url) {
                added.append(img)
                addRecentFile(url)
            }
        }
        guard !added.isEmpty else { return }

        if sourceImages.isEmpty {
            loadStillImages(urls: Array(sorted.prefix(remaining)))
            return
        }

        saveCurrentFrameEdits()
        let firstNewIndex = sourceImages.count
        isMutatingFrameDeck = true
        sourceImages.append(contentsOf: added)
        isMutatingFrameDeck = false
        pdfPreviewRenderer = nil
        pdfPreviewFrame = nil
        if case .movie = mode {
            // Keep movie mode if user just appends a frame
        } else {
            mode = .stillImages(sourceURLs)
        }
        selectFrame(firstNewIndex)
        statusMessage = "\(sourceImages.count) \(L10n.framesLabel) → 384×192 (.g3b)"
    }

    // MARK: - Clipboard (Paste ⌘V / Copy RGB565 Preview ⌘C)

    public func pasteImageFromClipboard() {
        let pb = NSPasteboard.general
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           !urls.isEmpty {
            loadURLs(urls, fromDrop: false)
            return
        }

        guard let nsImage = NSImage(pasteboard: pb),
              let cgImage = nsImage.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            statusMessage = L10n.t("No image found in clipboard.", "Nessuna immagine trovata negli appunti.")
            return
        }

        teardownMovie()
        let fallbackURL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Desktop")
            .appendingPathComponent("clipboard.png")
        self.sourceImages = [cgImage]
        self.sourceURLs = [fallbackURL]
        self.selectedFrameIndex = 0
        self.thumbnailPage = 0
        self.mode = .stillImages([fallbackURL])
        self.transform = .identity
        self.undoStack.removeAll()
        self.redoStack.removeAll()
        self.hasExtractedFrames = false
        self.statusMessage = "\(cgImage.width)×\(cgImage.height) (clipboard) → 384×192 (.g3p)"
    }

    public func copyCalculatorPreviewToClipboard() {
        guard let src = currentSourceImage else { return }
        let xform = isG3ReadOnly ? ImageTransformState.identity : transform
        guard let rendered = CasioImageRenderer.render(image: src, transform: xform, pixelScale: 1),
              let rgb565 = G3FormatEncoder.makeRGB565PreviewImage(from: rendered, ditherMode: xform.dither) else {
            return
        }
        let nsImage = NSImage(cgImage: rgb565, size: NSSize(width: rgb565.width, height: rgb565.height))
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([nsImage])
        statusMessage = L10n.t(
            "Copied 384×192 RGB565 preview to clipboard.",
            "Anteprima 384×192 RGB565 copiata negli appunti."
        )
    }

    // MARK: - Export PNG

    public func exportPNGPanel() {
        guard !sourceImages.isEmpty else { return }
        let baseName = sourceURLs.first?.deletingPathExtension().lastPathComponent ?? "g3_export"

        if sourceImages.count == 1 {
            let panel = NSSavePanel()
            panel.canCreateDirectories = true
            panel.allowedContentTypes = [.png]
            panel.nameFieldStringValue = "\(baseName).png"
            panel.title = L10n.exportPNG
            guard panel.runModal() == .OK, let url = panel.url else { return }

            let xform = isG3ReadOnly ? ImageTransformState.identity : transform
            guard let rendered = CasioImageRenderer.render(image: sourceImages[0], transform: xform, pixelScale: 1),
                  let rgb565 = G3FormatEncoder.makeRGB565PreviewImage(from: rendered, ditherMode: xform.dither),
                  let pngData = NSBitmapImageRep(cgImage: rgb565).representation(using: .png, properties: [:]) else {
                return
            }
            do {
                try pngData.write(to: url, options: .atomic)
                statusMessage = "\(L10n.t("Exported PNG:", "PNG esportato:")) \(url.lastPathComponent)"
            } catch {
                pendingAlert = PendingAlert(title: L10n.t("Error", "Errore"), message: error.localizedDescription)
            }
            return
        }

        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = L10n.t("Export PNGs Here", "Esporta PNG qui")
        guard panel.runModal() == .OK, let folder = panel.url else { return }

        let digits = max(2, String(sourceImages.count).count)
        let transforms = exportTransforms
        let readOnly = isG3ReadOnly
        var written = 0
        for (idx, img) in sourceImages.enumerated() {
            let xf = readOnly ? ImageTransformState.identity : transforms[idx]
            guard let rendered = CasioImageRenderer.render(image: img, transform: xf, pixelScale: 1),
                  let rgb565 = G3FormatEncoder.makeRGB565PreviewImage(from: rendered, ditherMode: xf.dither),
                  let pngData = NSBitmapImageRep(cgImage: rgb565).representation(using: .png, properties: [:]) else {
                continue
            }
            let outURL = folder.appendingPathComponent(String(format: "%@_%0*d.png", baseName, digits, idx + 1))
            if (try? pngData.write(to: outURL, options: .atomic)) != nil {
                written += 1
            }
        }
        statusMessage = "\(written) PNG → \(folder.lastPathComponent)"
    }

    // MARK: - Direct USB Calculator Send

    public func sendConvertedFile(to volume: MountedCalculatorVolume, onDone: @escaping () -> Void) {
        guard canConvert else { return }
        let fileName = defaultOutputURL()?.lastPathComponent ?? "picture.\(outputExtension)"
        let destination = usbManager.destinationURL(for: volume, fileName: fileName)
        let shouldEject = usbManager.ejectAfterCopy

        isConverting = true
        statusMessage = L10n.t("Sending to \(volume.name)…", "Invio a \(volume.name)…")

        let images = self.sourceImages
        let transforms = self.exportTransforms
        let dither = self.transform.dither
        let viewWindow = self.effectiveViewWindow
        let startTime = self.preferences.startTime
        let stepTime = self.preferences.stepTime
        let isMulti = (images.count >= 2)

        Task.detached(priority: .userInitiated) {
            do {
                let parent = destination.deletingLastPathComponent()
                try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)

                var renderedFrames: [CGImage] = []
                renderedFrames.reserveCapacity(images.count)
                for (img, framing) in zip(images, transforms) {
                    guard let rendered = CasioImageRenderer.render(image: img, transform: framing, pixelScale: 1) else {
                        throw G3FormatError.bitmapCreationFailed
                    }
                    renderedFrames.append(rendered)
                }

                let data: Data
                if isMulti {
                    data = try G3FormatEncoder.encodeG3B(
                        images: renderedFrames,
                        viewWindow: viewWindow,
                        startTime: startTime,
                        stepTime: stepTime,
                        ditherMode: dither
                    )
                } else {
                    data = try G3FormatEncoder.encodeG3P(
                        image: renderedFrames[0],
                        viewWindow: viewWindow,
                        ditherMode: dither
                    )
                }

                try data.write(to: destination, options: .atomic)
                let kb = Double(data.count) / 1024.0
                await MainActor.run {
                    self.isConverting = false
                    let ejected = shouldEject ? self.usbManager.eject(volume: volume) : false
                    onDone()
                    let ejectNote = shouldEject
                        ? (ejected
                            ? L10n.t("\nThe calculator has been safely ejected.", "\nLa calcolatrice è stata espulsa in sicurezza.")
                            : L10n.t("\nPlease eject the calculator manually.", "\nEspelli manualmente la calcolatrice."))
                        : ""
                    self.statusMessage = String(format: "%@ → %@ (%.1f KB)", fileName, volume.name, kb)
                    self.pendingAlert = PendingAlert(
                        title: L10n.t("Sent to Calculator", "Inviato alla calcolatrice"),
                        message: String(format: "%@\n(%.1f KB)%@", destination.path, kb, ejectNote)
                    )
                }
            } catch {
                await MainActor.run {
                    self.isConverting = false
                    self.usbManager.exportStatusMessage = error.localizedDescription
                }
            }
        }
    }

    // MARK: - Conversion & Saving

    public func defaultOutputURL() -> URL? {
        guard let first = sourceURLs.first else { return nil }
        return first.deletingPathExtension().appendingPathExtension(outputExtension)
    }

    public func performDefaultConvert() {
        guard canConvert, let target = defaultOutputURL() else { return }
        if FileManager.default.fileExists(atPath: target.path) {
            pendingOverwriteURL = target
        } else {
            writeConvertedFile(to: target)
        }
    }

    public func confirmOverwrite() {
        guard let target = pendingOverwriteURL else { return }
        pendingOverwriteURL = nil
        writeConvertedFile(to: target)
    }

    public func performSaveAs() {
        guard canConvert else { return }
        let panel = NSSavePanel()
        panel.canCreateDirectories = true
        panel.title = L10n.saveAs
        let ext = outputExtension
        if let ut = UTType(filenameExtension: ext) {
            panel.allowedContentTypes = [ut]
        }
        let baseName = sourceURLs.first?.deletingPathExtension().lastPathComponent ?? "picture"
        panel.nameFieldStringValue = "\(baseName).\(ext)"
        if let dir = sourceURLs.first?.deletingLastPathComponent() {
            panel.directoryURL = dir
        }
        if panel.runModal() == .OK, let url = panel.url {
            let finalURL = url.pathExtension.lowercased() == ext
                ? url
                : url.deletingPathExtension().appendingPathExtension(ext)
            writeConvertedFile(to: finalURL)
        }
    }

    public func writeConvertedFile(to destination: URL) {
        guard !sourceImages.isEmpty else { return }
        isConverting = true
        statusMessage = L10n.converting

        let images = self.sourceImages
        let transforms = self.exportTransforms
        let dither = self.transform.dither
        let viewWindow = self.effectiveViewWindow
        let startTime = self.preferences.startTime
        let stepTime = self.preferences.stepTime
        let isMulti = (images.count >= 2)

        Task.detached(priority: .userInitiated) {
            do {
                var renderedFrames: [CGImage] = []
                renderedFrames.reserveCapacity(images.count)
                for (img, framing) in zip(images, transforms) {
                    guard let rendered = CasioImageRenderer.render(image: img, transform: framing, pixelScale: 1) else {
                        throw G3FormatError.bitmapCreationFailed
                    }
                    renderedFrames.append(rendered)
                }

                let data: Data
                if isMulti {
                    data = try G3FormatEncoder.encodeG3B(
                        images: renderedFrames,
                        viewWindow: viewWindow,
                        startTime: startTime,
                        stepTime: stepTime,
                        ditherMode: dither
                    )
                } else {
                    data = try G3FormatEncoder.encodeG3P(
                        image: renderedFrames[0],
                        viewWindow: viewWindow,
                        ditherMode: dither
                    )
                }

                try data.write(to: destination, options: .atomic)
                let kb = Double(data.count) / 1024.0
                let frameCount = renderedFrames.count
                await MainActor.run {
                    self.isConverting = false
                    self.statusMessage = String(
                        format: "%@ %@ (%.1f KB)",
                        L10n.t("Saved:", "Salvato:"),
                        destination.lastPathComponent,
                        kb
                    )
                    self.pendingAlert = PendingAlert(
                        title: L10n.conversionComplete,
                        message: String(
                            format: "%@\n(%.1f KB · 384×192 · %d %@)",
                            destination.path,
                            kb,
                            frameCount,
                            L10n.framesLabel
                        )
                    )
                }
            } catch {
                await MainActor.run {
                    self.isConverting = false
                    self.statusMessage = error.localizedDescription
                    self.pendingAlert = PendingAlert(
                        title: L10n.t("Conversion Error", "Errore di conversione"),
                        message: error.localizedDescription
                    )
                }
            }
        }
    }

    // MARK: - Recent Files

    private let recentKey = "RecentFilesList"

    private func loadRecentFiles() {
        let paths = UserDefaults.standard.stringArray(forKey: recentKey) ?? []
        recentFiles = paths.map { URL(fileURLWithPath: $0) }.filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    private func addRecentFile(_ url: URL) {
        recentFiles.removeAll { $0.path == url.path }
        recentFiles.insert(url, at: 0)
        if recentFiles.count > 10 { recentFiles = Array(recentFiles.prefix(10)) }
        UserDefaults.standard.set(recentFiles.map(\.path), forKey: recentKey)
        NSDocumentController.shared.noteNewRecentDocumentURL(url)
    }

    public func clearRecentFiles() {
        recentFiles.removeAll()
        UserDefaults.standard.removeObject(forKey: recentKey)
    }
}
