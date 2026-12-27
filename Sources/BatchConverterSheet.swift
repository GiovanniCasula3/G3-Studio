import AppKit
import CoreGraphics
import Foundation
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

public enum BatchOutputFormat: String, CaseIterable, Identifiable, Sendable {
    case separateG3P
    case chunkedG3B

    public var id: String { rawValue }
}

@MainActor
public final class BatchConverterState: ObservableObject {
    @Published public var inputURLs: [URL] = []
    @Published public var outputFolder: URL?
    @Published public var enhancement: ImageEnhancementMode = .original
    @Published public var dither: RGB565DitherMode = .none
    @Published public var invertColors: Bool = false
    @Published public var pdfSplitMode: PDFSplitMode = .autoSlice2to1
    @Published public var outputFormat: BatchOutputFormat = .separateG3P
    @Published public var isRunning: Bool = false
    @Published public var progress: Double = 0.0
    @Published public var statusText: String = ""

    public init() {}

    public func addFilesPanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.jpeg, .png, .gif, .bmp, .tiff, .heic, .webP, .pdf]
        panel.title = L10n.batchConvert
        guard panel.runModal() == .OK else { return }
        appendURLs(panel.urls)
    }

    public func appendURLs(_ urls: [URL]) {
        let fm = FileManager.default
        var collected: [URL] = []
        let allowed = EditorViewModel.imageExtensions.union(["pdf"])

        for url in urls {
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
                if let items = try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
                    collected.append(contentsOf: items.filter { allowed.contains($0.pathExtension.lowercased()) })
                }
            } else if allowed.contains(url.pathExtension.lowercased()) {
                collected.append(url)
            }
        }
        for u in collected.sorted(by: { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }) {
            if !inputURLs.contains(u) {
                inputURLs.append(u)
            }
        }
        if outputFolder == nil, let first = inputURLs.first {
            outputFolder = first.deletingLastPathComponent()
        }
    }

    public func pickOutputFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = outputFolder
        if panel.runModal() == .OK, let url = panel.url {
            outputFolder = url
        }
    }

    public func runBatch(viewWindow: G3ViewWindow, startTime: Double, stepTime: Double) {
        guard !inputURLs.isEmpty, let outDir = outputFolder else { return }
        isRunning = true
        progress = 0
        statusText = L10n.t("Preparing batch…", "Preparazione conversione batch…")

        let files = inputURLs
        let enhancement = self.enhancement
        let dither = self.dither
        let invert = self.invertColors
        let pdfMode = self.pdfSplitMode
        let format = self.outputFormat

        Task.detached(priority: .userInitiated) {
            var xform = ImageTransformState.identity
            xform.enhancement = enhancement
            xform.dither = dither
            xform.invertColors = invert

            var allFrames: [(name: String, image: CGImage)] = []
            var totalFilesWritten = 0
            var totalBytes = 0

            for (i, url) in files.enumerated() {
                await MainActor.run {
                    self.progress = Double(i) / Double(max(1, files.count)) * 0.6
                    self.statusText = url.lastPathComponent
                }
                let baseName = url.deletingPathExtension().lastPathComponent
                if url.pathExtension.lowercased() == "pdf" {
                    guard let doc = PDFDocument(url: url) else { continue }
                    var opts = PDFSplitOptions()
                    opts.splitMode = pdfMode
                    if let slices = try? PDFSplitter.split(document: doc, options: opts) {
                        let digits = max(2, String(slices.count).count)
                        for (idx, slice) in slices.enumerated() {
                            if let rendered = CasioImageRenderer.render(image: slice.image, transform: xform, pixelScale: 1) {
                                allFrames.append((String(format: "%@_%0*d", baseName, digits, idx + 1), rendered))
                            }
                        }
                    }
                } else {
                    if let img = CasioImageRenderer.loadCGImage(from: url),
                       let rendered = CasioImageRenderer.render(image: img, transform: xform, pixelScale: 1) {
                        allFrames.append((baseName, rendered))
                    }
                }
            }

            if format == .separateG3P {
                let frameTotal = max(1, allFrames.count)
                for (i, item) in allFrames.enumerated() {
                    if let data = try? G3FormatEncoder.encodeG3P(image: item.image, viewWindow: viewWindow, ditherMode: dither) {
                        let dst = outDir.appendingPathComponent("\(item.name).g3p")
                        try? data.write(to: dst, options: .atomic)
                        totalFilesWritten += 1
                        totalBytes += data.count
                    }
                    let frac = 0.6 + 0.4 * (Double(i + 1) / Double(frameTotal))
                    await MainActor.run {
                        self.progress = frac
                    }
                }
            } else {
                let chunkSize = 30
                var part = 1
                var offset = 0
                while offset < allFrames.count {
                    let end = min(allFrames.count, offset + chunkSize)
                    let chunk = allFrames[offset..<end].map(\.image)
                    let data: Data?
                    let ext: String
                    if chunk.count == 1 {
                        data = try? G3FormatEncoder.encodeG3P(image: chunk[0], viewWindow: viewWindow, ditherMode: dither)
                        ext = "g3p"
                    } else {
                        data = try? G3FormatEncoder.encodeG3B(
                            images: chunk,
                            viewWindow: viewWindow,
                            startTime: startTime,
                            stepTime: stepTime,
                            ditherMode: dither
                        )
                        ext = "g3b"
                    }
                    if let data {
                        let dst = outDir.appendingPathComponent(String(format: "batch_part%d.%@", part, ext))
                        try? data.write(to: dst, options: .atomic)
                        totalFilesWritten += 1
                        totalBytes += data.count
                    }
                    part += 1
                    offset = end
                }
            }

            let kb = Double(totalBytes) / 1024.0
            let written = totalFilesWritten
            let count = allFrames.count
            await MainActor.run {
                self.isRunning = false
                self.progress = 1.0
                self.statusText = String(
                    format: L10n.t("Done: %d image(s) → %d file(s) (%.1f KB)", "Completato: %d immagini → %d file (%.1f KB)"),
                    count, written, kb
                )
            }
        }
    }
}

public struct BatchConverterSheet: View {
    @ObservedObject var vm: EditorViewModel
    @ObservedObject var state: BatchConverterState
    @Environment(\.dismiss) private var dismiss

    public init(vm: EditorViewModel, state: BatchConverterState) {
        self.vm = vm
        self.state = state
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "square.stack.3d.up.fill")
                    .font(.title2)
                    .foregroundColor(.accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.batchConvert)
                        .font(.headline)
                    Text(L10n.t(
                        "Convert entire folders of images and multiple PDFs in one pass.",
                        "Converti intere cartelle di immagini e più PDF in un unico passaggio."
                    ))
                    .font(.caption)
                    .foregroundColor(.secondary)
                }
                Spacer()
                Button {
                    state.addFilesPanel()
                } label: {
                    Label(L10n.t("Add Files / Folder…", "Aggiungi file / cartella…"), systemImage: "plus")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            if state.inputURLs.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "folder.badge.plus")
                        .font(.system(size: 28, weight: .light))
                        .foregroundColor(.secondary)
                    Text(L10n.t("No files queued yet.", "Nessun file in coda."))
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 120)
                .background(Color.secondary.opacity(0.08))
                .cornerRadius(8)
            } else {
                List {
                    ForEach(state.inputURLs, id: \.self) { url in
                        HStack {
                            Image(systemName: url.pathExtension.lowercased() == "pdf" ? "doc.richtext" : "photo")
                                .foregroundColor(.accentColor)
                            Text(url.lastPathComponent)
                            Spacer()
                            Button {
                                state.inputURLs.removeAll { $0 == url }
                            } label: {
                                Image(systemName: "xmark.circle.fill").foregroundColor(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(height: 130)
                .listStyle(.inset(alternatesRowBackgrounds: true))
                .cornerRadius(8)
            }

            GroupBox(L10n.t("Settings", "Impostazioni")) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 12) {
                        Picker(L10n.t("Preset", "Preset"), selection: $state.enhancement) {
                            ForEach(ImageEnhancementMode.allCases) { m in Text(m.localizedName).tag(m) }
                        }
                        Picker(L10n.t("Dither", "Dither"), selection: $state.dither) {
                            ForEach(RGB565DitherMode.allCases) { m in Text(m.localizedName).tag(m) }
                        }
                        Toggle(L10n.invertColors, isOn: $state.invertColors)
                    }
                    .font(.caption)

                    HStack(spacing: 12) {
                        Picker(L10n.t("PDF Mode", "Taglio PDF"), selection: $state.pdfSplitMode) {
                            Text(L10n.t("Auto 2:1", "Auto 2:1")).tag(PDFSplitMode.autoSlice2to1)
                            Text(L10n.t("1 per page", "1 per pagina")).tag(PDFSplitMode.onePerPage)
                        }
                        Picker(L10n.t("Output", "Output"), selection: $state.outputFormat) {
                            Text(L10n.t("Separate .g3p files", "File .g3p separati")).tag(BatchOutputFormat.separateG3P)
                            Text(L10n.t("Chunked .g3b (≤30)", "Pacchetti .g3b (≤30)")).tag(BatchOutputFormat.chunkedG3B)
                        }
                    }
                    .font(.caption)

                    HStack {
                        Text(L10n.t("Destination:", "Destinazione:")).font(.caption)
                        Text(state.outputFolder?.path ?? "—")
                            .font(.system(size: 11, design: .monospaced))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Button(L10n.t("Choose…", "Scegli…")) { state.pickOutputFolder() }
                            .controlSize(.small)
                    }
                }
                .padding(6)
            }

            if state.isRunning || !state.statusText.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ProgressView(value: state.progress)
                    Text(state.statusText)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
            }

            HStack {
                Button(L10n.t("Clear", "Svuota")) {
                    state.inputURLs.removeAll()
                    state.statusText = ""
                    state.progress = 0
                }
                .disabled(state.inputURLs.isEmpty || state.isRunning)

                Spacer()
                Button(L10n.t("Close", "Chiudi")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button {
                    state.runBatch(
                        viewWindow: vm.effectiveViewWindow,
                        startTime: vm.preferences.startTime,
                        stepTime: vm.preferences.stepTime
                    )
                } label: {
                    Label(L10n.t("Start Batch", "Avvia batch"), systemImage: "play.fill")
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(state.inputURLs.isEmpty || state.outputFolder == nil || state.isRunning)
            }
        }
        .padding(20)
        .frame(width: 580)
    }
}
