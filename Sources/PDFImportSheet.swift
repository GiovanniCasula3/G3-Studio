import CoreGraphics
import Foundation
import PDFKit
import SwiftUI

@MainActor
public final class PDFImportState: ObservableObject {
    public let url: URL
    public let document: PDFDocument
    @Published public var options: PDFSplitOptions = PDFSplitOptions()
    @Published public var previewPageIndex: Int = 0
    @Published public var previewImage: CGImage?
    @Published public var previewSlices: [CGRect] = []
    @Published public var estimatedTotalSlices: Int?
    @Published public var errorMessage: String?
    @Published public var isProcessing: Bool = false
    @Published private(set) var selectedCropIndex: Int?

    public init?(url: URL) {
        guard let doc = PDFDocument(url: url), doc.pageCount > 0 else { return nil }
        self.url = url
        self.document = doc
        refreshPreview()
    }

    public var pageCount: Int { document.pageCount }

    var isManualCrop: Bool { options.splitMode == .manualCrop }

    var manualCropsOnPage: [CGRect] { options.manualCrops[previewPageIndex] ?? [] }

    func showPage(_ index: Int) {
        previewPageIndex = index
        selectedCropIndex = nil
        refreshPreview()
    }

    func addCrop(_ rect: CGRect) {
        options.manualCrops[previewPageIndex, default: []].append(rect)
        selectedCropIndex = manualCropsOnPage.count - 1
        refreshSliceOutlines()
    }

    func selectCrop(at point: CGPoint) {
        selectedCropIndex = manualCropsOnPage.lastIndex { $0.contains(point) }
    }

    func removeSelectedCrop() {
        guard let index = selectedCropIndex, manualCropsOnPage.indices.contains(index) else { return }
        options.manualCrops[previewPageIndex]?.remove(at: index)
        selectedCropIndex = nil
        refreshSliceOutlines()
    }

    public func refreshPreview() {
        errorMessage = nil
        let clamped = max(0, min(document.pageCount - 1, previewPageIndex))
        previewPageIndex = clamped
        guard let page = document.page(at: clamped),
              let img = PDFSplitter.renderPage(page, targetWidth: 520) else {
            previewImage = nil
            previewSlices = []
            estimatedTotalSlices = nil
            errorMessage = L10n.t("This page could not be rendered.", "Impossibile visualizzare questa pagina.")
            return
        }
        previewImage = img
        refreshSliceOutlines()
    }

    private func refreshSliceOutlines() {
        errorMessage = nil
        if let img = previewImage {
            previewSlices = PDFSplitter.computeSliceRects(for: img, options: options, pageIndex: previewPageIndex)
        }
        if let count = PDFSplitter.estimateSlices(document: document, options: options) {
            estimatedTotalSlices = count
            // Auto-switch export target if > 30 slices since .g3b max is 30 frames per file
            if !isManualCrop && count > 30 && options.exportTarget == .loadIntoEditor {
                options.exportTarget = .exportChunkedG3B
            }
        } else {
            estimatedTotalSlices = nil
            errorMessage = L10n.t("Invalid page range (e.g. 1-3, 5).", "Intervallo pagine non valido (es. 1-3, 5).")
        }
    }
}

public struct PDFImportSheet: View {
    @ObservedObject var vm: EditorViewModel
    @ObservedObject var state: PDFImportState
    @Environment(\.dismiss) private var dismiss
    @GestureState private var draftCrop: CGRect?

    private var exceedsEditorLimit: Bool {
        state.isManualCrop && state.options.exportTarget == .loadIntoEditor && (state.estimatedTotalSlices ?? 0) > 30
    }

    public init(vm: EditorViewModel, state: PDFImportState) {
        self.vm = vm
        self.state = state
    }

    public var body: some View {
        VStack(spacing: 14) {
            // Header
            HStack {
                Image(systemName: "doc.richtext.fill")
                    .font(.title2)
                    .foregroundColor(.accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.t("Import PDF", "Importa PDF"))
                        .font(.headline)
                    Text("\(state.url.lastPathComponent) · \(state.pageCount) \(L10n.t("pages", "pagine"))")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
                if let total = state.estimatedTotalSlices {
                    Text("\(total) \(L10n.t("output images", "immagini"))")
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundColor(total > 30 ? .orange : .accentColor)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background((total > 30 ? Color.orange : Color.accentColor).opacity(0.14))
                        .cornerRadius(6)
                }
            }

            HStack(alignment: .top, spacing: 18) {
                // Left: Visual PDF Page Preview with slice cut overlay
                VStack(spacing: 8) {
                    pagePreview
                        .frame(width: state.isManualCrop ? 440 : 280,
                               height: state.isManualCrop ? 500 : 340)

                    if state.isManualCrop {
                        Text(L10n.t(
                            "Drag on the page to draw a crop. Click a crop to select it.",
                            "Trascina sulla pagina per creare un ritaglio. Fai clic su un ritaglio per selezionarlo."
                        ))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        Button(L10n.t("Remove selected crop", "Elimina ritaglio selezionato"), systemImage: "trash") {
                            state.removeSelectedCrop()
                        }
                        .disabled(state.selectedCropIndex == nil)
                    }

                    // Page stepper
                    HStack(spacing: 12) {
                        Button {
                            state.showPage(state.previewPageIndex - 1)
                        } label: {
                            Image(systemName: "chevron.left")
                        }
                        .disabled(state.previewPageIndex <= 0)

                        Text("\(L10n.t("Page", "Pagina")) \(state.previewPageIndex + 1) / \(state.pageCount)")
                            .font(.system(size: 12, design: .monospaced))

                        Button {
                            state.showPage(state.previewPageIndex + 1)
                        } label: {
                            Image(systemName: "chevron.right")
                        }
                        .disabled(state.previewPageIndex >= state.pageCount - 1)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                // Right: Split Controls
                VStack(alignment: .leading, spacing: 12) {
                    GroupBox(L10n.t("Split Mode", "Modalità di taglio")) {
                        VStack(alignment: .leading, spacing: 8) {
                            Picker("", selection: $state.options.splitMode) {
                                Text(L10n.t("Auto-slice 2:1 (readable)", "Auto-dividi 2:1 (leggibile)")).tag(PDFSplitMode.autoSlice2to1)
                                Text(L10n.t("One page = one image", "1 pagina = 1 immagine")).tag(PDFSplitMode.onePerPage)
                                Text(L10n.t("Manual grid (rows × cols)", "Griglia manuale (righe × col.)")).tag(PDFSplitMode.manualGrid)
                                Text(L10n.t("Manual crops", "Ritagli manuali")).tag(PDFSplitMode.manualCrop)
                            }
                            .labelsHidden()
                            .onChange(of: state.options.splitMode) { _, mode in
                                if mode == .manualCrop { state.options.exportTarget = .loadIntoEditor }
                                state.refreshPreview()
                            }

                            if state.options.splitMode == .manualGrid {
                                HStack(spacing: 12) {
                                    Stepper(
                                        "\(L10n.t("Rows", "Righe")): \(state.options.gridRows)",
                                        value: $state.options.gridRows,
                                        in: 1...12
                                    )
                                    .onChange(of: state.options.gridRows) { _, _ in state.refreshPreview() }

                                    Stepper(
                                        "\(L10n.t("Cols", "Col.")): \(state.options.gridCols)",
                                        value: $state.options.gridCols,
                                        in: 1...6
                                    )
                                    .onChange(of: state.options.gridCols) { _, _ in state.refreshPreview() }
                                }
                                .font(.caption)
                            }

                            if state.options.splitMode == .autoSlice2to1 || state.options.splitMode == .manualGrid {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(String(format: "%@: %.0f%%", L10n.t("Overlap between slices", "Sovrapposizione tra porzioni"), state.options.overlapPercent))
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                    Slider(value: $state.options.overlapPercent, in: 0...25, step: 1)
                                        .onChange(of: state.options.overlapPercent) { _, _ in state.refreshPreview() }
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(6)
                    }

                    if !state.isManualCrop {
                        GroupBox(L10n.t("Options", "Opzioni")) {
                            VStack(alignment: .leading, spacing: 8) {
                                Toggle(L10n.t("Trim white margins automatically", "Ritaglia margini bianchi in automatico"), isOn: $state.options.trimMargins)
                                    .onChange(of: state.options.trimMargins) { _, _ in state.refreshPreview() }
                                Toggle(L10n.t("Skip blank slices", "Salta porzioni vuote"), isOn: $state.options.skipBlankSlices)
                                    .onChange(of: state.options.skipBlankSlices) { _, _ in state.refreshPreview() }

                                HStack {
                                    Text(L10n.t("Pages:", "Pagine:"))
                                        .font(.caption)
                                    TextField(L10n.t("All (e.g. 1-3, 5)", "Tutte (es. 1-3, 5)"), text: $state.options.pageRangeText)
                                        .textFieldStyle(.roundedBorder)
                                        .onChange(of: state.options.pageRangeText) { _, _ in state.refreshPreview() }
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(6)
                        }
                    }

                    GroupBox(L10n.t("Readability & Output", "Leggibilità e Output")) {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 10) {
                                Text(L10n.t("Preset:", "Preset:"))
                                    .font(.caption)
                                Picker("", selection: $state.options.enhancement) {
                                    ForEach(ImageEnhancementMode.allCases) { mode in
                                        Text(mode.localizedName).tag(mode)
                                    }
                                }
                                .labelsHidden()
                            }

                            HStack(spacing: 10) {
                                Text(L10n.t("Dither:", "Dither:"))
                                    .font(.caption)
                                Picker("", selection: $state.options.dither) {
                                    ForEach(RGB565DitherMode.allCases) { mode in
                                        Text(mode.localizedName).tag(mode)
                                    }
                                }
                                .labelsHidden()
                            }

                            Divider()

                            Picker("", selection: $state.options.exportTarget) {
                                Text(L10n.t("Load into editor (up to 30)", "Carica nell'editor (max 30)")).tag(PDFExportTarget.loadIntoEditor)
                                Text(L10n.t("Export separate .g3p files", "Esporta file .g3p separati")).tag(PDFExportTarget.exportSeparateG3P)
                                Text(L10n.t("Export .g3b packs (max 30 each)", "Esporta pacchetti .g3b (max 30 cad.)")).tag(PDFExportTarget.exportChunkedG3B)
                            }
                            .labelsHidden()
                            .pickerStyle(.radioGroup)

                            if exceedsEditorLimit {
                                Text(L10n.t(
                                    "Keep up to 30 crops to review them in the editor, or choose batch export for all crops.",
                                    "Mantieni al massimo 30 ritagli per rivederli nell’editor, oppure esportali tutti in batch."
                                ))
                                .font(.caption2)
                                .foregroundColor(.orange)
                            } else if let total = state.estimatedTotalSlices, total > 30,
                                      state.options.exportTarget == .loadIntoEditor {
                                Text(L10n.t(
                                    "More than 30 slices detected: only the first 30 will load into the editor. Choose Export for all slices.",
                                    "Rilevate più di 30 porzioni: nell'editor verranno caricate solo le prime 30. Scegli Esporta per salvarle tutte."
                                ))
                                .font(.caption2)
                                .foregroundColor(.orange)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(6)
                    }

                    if let errorMessage = state.errorMessage {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundColor(.red)
                    }
                }
                .frame(width: 340)
            }

            .disabled(state.isProcessing)

            // Bottom action buttons
            HStack {
                Button(L10n.cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .disabled(state.isProcessing)

                Spacer()

                if state.isProcessing {
                    ProgressView().controlSize(.small)
                }

                Button {
                    vm.executePDFImport(state: state) {
                        dismiss()
                    }
                } label: {
                    let isLoad = state.options.exportTarget == .loadIntoEditor
                    Label(
                        isLoad
                            ? L10n.t("Load Slices", "Carica porzioni")
                            : L10n.t("Export to Folder…", "Esporta nella cartella…"),
                        systemImage: isLoad ? "square.grid.2x2" : "folder.badge.gearshape"
                    )
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(state.isProcessing || (state.estimatedTotalSlices ?? 0) == 0 || exceedsEditorLimit)
            }
        }
        .padding(20)
        .frame(width: state.isManualCrop ? 835 : 670)
        .interactiveDismissDisabled(state.isProcessing)
    }

    private var pagePreview: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8)
                .fill(Color(white: 0.08))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.white.opacity(0.12)))

            if let image = state.previewImage {
                GeometryReader { geo in
                    let scale = min((geo.size.width - 16) / CGFloat(image.width),
                                    (geo.size.height - 16) / CGFloat(image.height))
                    let size = CGSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)

                    ZStack(alignment: .topLeading) {
                        Image(decorative: image, scale: 1.0, orientation: .up)
                            .interpolation(.high)
                            .resizable()
                            .frame(width: size.width, height: size.height)

                        ForEach(Array(state.previewSlices.enumerated()), id: \.offset) { index, rect in
                            cropOutline(number: index + 1, selected: state.isManualCrop && state.selectedCropIndex == index)
                                .frame(width: rect.width * scale, height: rect.height * scale)
                                .offset(x: rect.minX * scale, y: rect.minY * scale)
                                .allowsHitTesting(false)
                        }

                        if state.isManualCrop {
                            if let draftCrop {
                                Rectangle()
                                    .strokeBorder(Color.accentColor, lineWidth: 2)
                                    .frame(width: draftCrop.width * size.width, height: draftCrop.height * size.height)
                                    .offset(x: draftCrop.minX * size.width, y: draftCrop.minY * size.height)
                                    .allowsHitTesting(false)
                            }

                            Rectangle()
                                .fill(.clear)
                                .contentShape(Rectangle())
                                .gesture(
                                    DragGesture(minimumDistance: 4)
                                        .updating($draftCrop) { value, draft, _ in
                                            draft = cropRect(for: value, in: size)
                                        }
                                        .onEnded { value in
                                            let rect = cropRect(for: value, in: size)
                                            guard rect.width * size.width >= 4, rect.height * size.height >= 4 else { return }
                                            state.addCrop(rect)
                                        }
                                )
                                .onTapGesture { location in
                                    state.selectCrop(at: CGPoint(x: location.x / size.width, y: location.y / size.height))
                                }
                                .accessibilityLabel(L10n.t("Draw crops on the PDF page", "Disegna i ritagli sulla pagina PDF"))
                        }
                    }
                    .frame(width: size.width, height: size.height)
                    .clipped()
                    .position(x: geo.size.width / 2, y: geo.size.height / 2)
                }
            }
        }
    }

    private func cropRect(for drag: DragGesture.Value, in size: CGSize) -> CGRect {
        let clampedX = min(max(drag.location.x, 0), size.width)
        let clampedY = min(max(drag.location.y, 0), size.height)
        let x = min(max(drag.startLocation.x, 0), size.width)
        let y = min(max(drag.startLocation.y, 0), size.height)
        return CGRect(x: min(x, clampedX) / size.width, y: min(y, clampedY) / size.height,
                      width: abs(clampedX - x) / size.width, height: abs(clampedY - y) / size.height)
    }

    private func cropOutline(number: Int, selected: Bool) -> some View {
        let color = selected ? Color.accentColor : .orange
        return Rectangle()
            .fill(color.opacity(0.13))
            .overlay(Rectangle().strokeBorder(color, style: StrokeStyle(lineWidth: selected ? 2 : 1.5, dash: selected ? [] : [5, 3])))
            .overlay(alignment: .topLeading) {
                Text("\(number)")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(color, in: RoundedRectangle(cornerRadius: 3))
                    .padding(3)
            }
    }
}
