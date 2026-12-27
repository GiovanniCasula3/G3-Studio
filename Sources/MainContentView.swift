import AppKit
import AVKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Main Window View

public struct MainContentView: View {
    @ObservedObject var vm: EditorViewModel
    @Environment(\.displayScale) private var backingScale

    // Calculator logical frame size inside preview (scaled nicely for retina)
    private let calcAspect: CGFloat = 2.0 // 384 / 192

    public init(vm: EditorViewModel) {
        self.vm = vm
    }

    public var body: some View {
        VStack(spacing: 0) {
            // Main workspace row: Left toolbar | Canvas | Right toolbar
            HStack(spacing: 12) {
                leftToolbar
                canvasArea
                rightToolbar
            }
            .padding(.horizontal, 14)
            .padding(.top, 14)
            .padding(.bottom, 10)

            // Movie controls (shown when a movie is loaded)
            if case .movie = vm.mode {
                MovieControlBar(vm: vm)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 8)
            }

            // G3 preview metadata strip (shown when inspecting a .g3p/.g3b file)
            if case .g3Preview(_, let isMulti, let w, let h, let count, let size, let vw, let st, let step) = vm.mode {
                G3MetadataBanner(
                    isMultiFrame: isMulti,
                    width: w,
                    height: h,
                    frameCount: count,
                    fileSize: size,
                    viewWindow: vw,
                    startTime: st,
                    stepTime: step,
                    onEditInDeck: { vm.editCurrentG3InDeck() }
                )
                .padding(.horizontal, 14)
                .padding(.bottom, 8)
            }

            // Thumbnail strip (shown for multiple images, movies, or multi-frame g3b)
            if vm.sourceImages.count > 1 || isMovieMode {
                ThumbnailStripView(vm: vm)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 10)
            }

            Divider()
                .background(Color.white.opacity(0.08))

            // Bottom Convert Bar
            bottomActionBar
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
        }
        .background(
            LinearGradient(
                colors: [Color(white: 0.16), Color(white: 0.11)],
                startPoint: .top,
                endPoint: .bottom
            )
        )
        .frame(minWidth: 860, minHeight: 580)
        .onDrop(of: [.fileURL], isTargeted: $vm.isDropTargeted) { providers in
            handleDrop(providers: providers)
        }
        .overlay {
            if vm.isDropTargeted {
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [10, 6]))
                    .background(Color.accentColor.opacity(0.10).cornerRadius(12))
                    .padding(8)
                    .allowsHitTesting(false)
            }
        }
        .alert(item: $vm.pendingAlert) { alert in
            Alert(
                title: Text(alert.title),
                message: Text(alert.message),
                dismissButton: .default(Text(L10n.ok))
            )
        }
        .confirmationDialog(
            L10n.autoConvertTitle,
            isPresented: Binding(
                get: { vm.pendingAutoConvertURLs != nil },
                set: { if !$0 { vm.pendingAutoConvertURLs = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button(L10n.yes) { vm.confirmAutoConvert(autoConvert: true) }
            Button(L10n.openManually) { vm.confirmAutoConvert(autoConvert: false) }
            Button(L10n.cancel, role: .cancel) { vm.pendingAutoConvertURLs = nil }
        } message: {
            Text(L10n.autoConvertMessage)
        }
        .confirmationDialog(
            L10n.overwriteTitle,
            isPresented: Binding(
                get: { vm.pendingOverwriteURL != nil },
                set: { if !$0 { vm.pendingOverwriteURL = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button(L10n.yes, role: .destructive) { vm.confirmOverwrite() }
            Button(L10n.no, role: .cancel) { vm.pendingOverwriteURL = nil }
        } message: {
            Text(L10n.overwriteMessage)
        }
        .sheet(isPresented: $vm.isShowingRotateSheet) {
            RotateSpecifiedSheet(vm: vm)
        }
        .sheet(isPresented: $vm.isShowingViewWindowSheet) {
            ViewWindowSheet(vm: vm)
        }
        .sheet(isPresented: $vm.isShowingPreferencesSheet) {
            PreferencesSheet(vm: vm)
        }
        .sheet(isPresented: $vm.isShowingAboutSheet) {
            AboutSheet(vm: vm)
        }
        .task(id: vm.currentSourceImage.map(ObjectIdentifier.init)) {
            await vm.refreshPDFPreview()
        }
        .sheet(isPresented: $vm.isShowingCalculatorPreview) {
            CalculatorPreviewSheet(vm: vm, state: vm.calculatorPreviewState)
        }
        .sheet(isPresented: $vm.isShowingSendToCalculatorSheet) {
            SendToCalculatorSheet(vm: vm, usb: vm.usbManager)
        }
        .sheet(isPresented: $vm.isShowingTextNoteSheet) {
            TextNoteGeneratorSheet(vm: vm, state: vm.textNoteState)
        }
        .sheet(isPresented: $vm.isShowingBatchSheet) {
            BatchConverterSheet(vm: vm, state: vm.batchState)
        }
        .sheet(
            isPresented: Binding(
                get: { vm.pdfImportState != nil },
                set: { if !$0 { vm.pdfImportState = nil } }
            ),
            onDismiss: vm.pdfImportSheetDidDismiss
        ) {
            if let pdfState = vm.pdfImportState {
                PDFImportSheet(vm: vm, state: pdfState)
            }
        }
        .onKeyPress(.leftArrow) {
            if vm.sourceImages.count > 1 {
                vm.stepThumbnail(delta: -1)
                return .handled
            } else if isMovieMode {
                vm.stepMovieFrame(delta: -1)
                return .handled
            }
            return .ignored
        }
        .onKeyPress(.rightArrow) {
            if vm.sourceImages.count > 1 {
                vm.stepThumbnail(delta: 1)
                return .handled
            } else if isMovieMode {
                vm.stepMovieFrame(delta: 1)
                return .handled
            }
            return .ignored
        }
        .onKeyPress(.space) {
            if isMovieMode {
                vm.togglePlayPause()
                return .handled
            }
            return .ignored
        }
    }

    private var isMovieMode: Bool {
        if case .movie = vm.mode { return true }
        return false
    }

    // MARK: - Left Toolbar (matches original CASIO layout)

    private var leftToolbar: some View {
        VStack(spacing: 8) {
            CasioToolButton(
                icon: "folder.badge.plus",
                tooltip: L10n.open,
                isActive: false
            ) {
                vm.openPanel()
            }

            CasioToolButton(
                icon: "doc.richtext",
                tooltip: L10n.importPDF,
                isActive: false
            ) {
                vm.openPDFPanel()
            }

            Divider().frame(width: 30).opacity(0.25)

            CasioToolButton(
                icon: "arrow.left.and.right.square",
                tooltip: L10n.adjustWidth,
                isEnabled: vm.currentSourceImage != nil && !isG3Preview
            ) {
                vm.adjustToWidth()
            }

            CasioToolButton(
                icon: "arrow.up.and.down.square",
                tooltip: L10n.adjustHeight,
                isEnabled: vm.currentSourceImage != nil && !isG3Preview
            ) {
                vm.adjustToHeight()
            }

            CasioToolButton(
                icon: "plus.magnifyingglass",
                tooltip: L10n.zoomIn,
                isEnabled: vm.currentSourceImage != nil && !isG3Preview
            ) {
                vm.zoomBy(factor: 1.2)
            }

            CasioToolButton(
                icon: "minus.magnifyingglass",
                tooltip: L10n.zoomOut,
                isEnabled: vm.currentSourceImage != nil && !isG3Preview
            ) {
                vm.zoomBy(factor: 1.0 / 1.2)
            }

            Spacer()

            CasioToolButton(
                icon: "arrow.uturn.backward",
                tooltip: L10n.undo,
                isEnabled: vm.canUndo
            ) {
                vm.undo()
            }

            CasioToolButton(
                icon: "arrow.uturn.forward",
                tooltip: L10n.redo,
                isEnabled: vm.canRedo
            ) {
                vm.redo()
            }

            CasioToolButton(
                icon: "arrow.counterclockwise",
                tooltip: L10n.resetEdits,
                isEnabled: vm.canResetAdjustments && !isG3Preview
            ) {
                vm.resetAdjustments()
            }
        }
        .frame(width: 50)
        .padding(.vertical, 8)
        .background(Color.black.opacity(0.22))
        .cornerRadius(10)
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.08)))
    }

    // MARK: - Right Toolbar (matches original CASIO layout)

    private var rightToolbar: some View {
        VStack(spacing: 8) {
            CasioToolButton(
                icon: "rotate.right",
                tooltip: L10n.rotateCW,
                isEnabled: vm.currentSourceImage != nil && !isG3Preview
            ) {
                vm.rotate90Clockwise()
            }

            CasioToolButton(
                icon: "rotate.left",
                tooltip: L10n.rotateCCW,
                isEnabled: vm.currentSourceImage != nil && !isG3Preview
            ) {
                vm.rotate90CounterClockwise()
            }

            CasioToolButton(
                icon: "angle",
                tooltip: L10n.rotateSpecified,
                isActive: abs(vm.transform.freeRotationDegrees) > 0.01,
                isEnabled: vm.currentSourceImage != nil && !isG3Preview
            ) {
                vm.isShowingRotateSheet = true
            }

            CasioToolButton(
                icon: "arrow.left.and.right.righttriangle.left.righttriangle.right",
                tooltip: L10n.flipH,
                isActive: vm.transform.flipH,
                isEnabled: vm.currentSourceImage != nil && !isG3Preview
            ) {
                vm.flipHorizontally()
            }

            CasioToolButton(
                icon: "arrow.up.and.down.righttriangle.up.righttriangle.down",
                tooltip: L10n.flipV,
                isActive: vm.transform.flipV,
                isEnabled: vm.currentSourceImage != nil && !isG3Preview
            ) {
                vm.flipVertically()
            }

            CasioToolButton(
                icon: "circle.lefthalf.filled",
                tooltip: L10n.invertColors,
                isActive: vm.transform.invertColors,
                isEnabled: vm.currentSourceImage != nil && !isG3Preview
            ) {
                vm.pushUndoSnapshot()
                vm.transform.invertColors.toggle()
            }

            CasioToolButton(
                icon: "slider.horizontal.3",
                tooltip: L10n.adjustments,
                isActive: vm.transform.hasManualToneAdjustments,
                isEnabled: vm.currentSourceImage != nil && !isG3Preview
            ) {
                vm.isShowingAdjustmentsPopover.toggle()
            }
            .popover(isPresented: $vm.isShowingAdjustmentsPopover, arrowEdge: .leading) {
                ToneAdjustmentsPopover(vm: vm)
            }

            Spacer()

            CasioToolButton(
                icon: "plus.viewfinder",
                tooltip: vm.axisState.isVisible ? L10n.hideAxes : L10n.showAxes,
                isActive: vm.axisState.isVisible,
                isEnabled: vm.currentSourceImage != nil
            ) {
                vm.toggleAxes()
            }
            .popover(isPresented: $vm.isShowingAxesPopover, arrowEdge: .leading) {
                AxisScalePopover(vm: vm)
            }

            CasioToolButton(
                icon: "tablecells",
                tooltip: L10n.showViewWindow,
                isEnabled: vm.currentSourceImage != nil
            ) {
                vm.isShowingViewWindowSheet = true
            }

            CasioToolButton(
                icon: "display",
                tooltip: L10n.calculatorPreview,
                isActive: vm.isShowingCalculatorPreview,
                isEnabled: vm.currentSourceImage != nil
            ) {
                vm.isShowingCalculatorPreview = true
            }
        }
        .frame(width: 50)
        .padding(.vertical, 8)
        .background(Color.black.opacity(0.22))
        .cornerRadius(10)
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.08)))
    }

    private var isG3Preview: Bool {
        if case .g3Preview = vm.mode { return true }
        return false
    }

    // MARK: - Center Display Canvas (384×192 exact crop frame)

    private var canvasPreviewLabel: String {
        if vm.isShowingRGB565Inline { return "384×192 · RGB565 LIVE" }
        if vm.hasPDFPreview { return L10n.t("PDF preview · 384×192 export", "Anteprima PDF · esportazione 384×192") }
        return "384×192 · 24-bit"
    }

    private var canvasArea: some View {
        GeometryReader { geo in
            let availW = max(320, geo.size.width - 24)
            let availH = max(160, geo.size.height - 24)
            let calcW = min(availW, availH * calcAspect)
            let calcH = calcW / calcAspect
            let displayScale = calcW / 384.0
            let previewPixelScale = CasioImageRenderer.previewPixelScale(width: calcW, displayScale: backingScale)

            ZStack {
                // Dark checkered workspace background
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color(white: 0.08))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(Color.white.opacity(0.10), lineWidth: 1)
                    )

                if case .empty = vm.mode {
                    emptyDropPlaceholder
                } else {
                    // Rendered calculator display frame (exact 384×192 aspect ratio)
                    ZStack {
                        if let img = vm.currentSourceImage {
                            if vm.isShowingRGB565Inline,
                               let rendered1x = CasioImageRenderer.render(
                                   image: img,
                                   transform: isG3Preview ? .identity : vm.transform,
                                   pixelScale: 1
                               ),
                               let quant = G3FormatEncoder.makeRGB565PreviewImage(
                                   from: rendered1x,
                                   ditherMode: isG3Preview ? .none : vm.transform.dither
                               ) {
                                Image(decorative: quant, scale: 1.0, orientation: .up)
                                    .interpolation(.none)
                                    .resizable()
                                    .frame(width: calcW, height: calcH)
                            } else if let rendered = CasioImageRenderer.render(
                                image: vm.currentPDFPreviewImage ?? img,
                                transform: isG3Preview ? .identity : vm.transform,
                                pixelScale: previewPixelScale
                            ) {
                                Image(decorative: rendered, scale: CGFloat(previewPixelScale), orientation: .up)
                                    .interpolation(.high)
                                    .resizable()
                                    .frame(width: calcW, height: calcH)
                            }
                        } else if case .movie = vm.mode, let player = vm.player {
                            VideoPlayerPreview(player: player)
                                .frame(width: calcW, height: calcH)
                        }

                        // Coordinate axes overlay when enabled
                        if vm.axisState.isVisible {
                            AxesOverlayView(
                                vm: vm,
                                calcWidth: calcW,
                                calcHeight: calcH,
                                displayScale: displayScale
                            )
                        }

                        // Scroll-wheel zoom helper (NSView overlay)
                        if !isG3Preview && vm.currentSourceImage != nil {
                            ScrollWheelCaptureView { deltaY in
                                let factor = deltaY > 0 ? 1.08 : (1.0 / 1.08)
                                vm.zoomBy(factor: factor)
                            }
                            .frame(width: calcW, height: calcH)
                            .allowsHitTesting(false)
                        }
                    }
                    .frame(width: calcW, height: calcH)
                    .clipped()
                    .background(Color.white)
                    .overlay(
                        Rectangle()
                            .stroke(Color(red: 0.25, green: 0.65, blue: 1.0).opacity(0.85), lineWidth: 1.5)
                    )
                    .shadow(color: .black.opacity(0.45), radius: 14, y: 6)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture()
                            .onChanged { value in
                                vm.panFrame(translation: value.translation, pointsPerPixel: displayScale)
                            }
                            .onEnded { _ in
                                vm.dragBaseOffset = nil
                            }
                    )

                    // Subtle top badge showing exact target dimensions, RGB565 toggle, and current zoom
                    VStack {
                        HStack {
                            Button {
                                vm.isShowingRGB565Inline.toggle()
                            } label: {
                                HStack(spacing: 4) {
                                    Circle()
                                        .fill(vm.isShowingRGB565Inline ? Color.green : Color.white.opacity(0.35))
                                        .frame(width: 6, height: 6)
                                    Text(canvasPreviewLabel)
                                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                                }
                                .foregroundColor(.white.opacity(0.9))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(vm.isShowingRGB565Inline ? Color.blue.opacity(0.65) : Color.black.opacity(0.55))
                                .cornerRadius(5)
                            }
                            .buttonStyle(.plain)
                            .help(L10n.t("Toggle real 16-bit RGB565 preview", "Attiva/disattiva anteprima reale RGB565 a 16 bit"))

                            Spacer()
                            if !isG3Preview && vm.currentSourceImage != nil {
                                Text(String(format: "%.0f%% · %.1f°", vm.transform.zoom * 100.0, vm.transform.totalRotationDegrees))
                                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                                    .foregroundColor(.white.opacity(0.8))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Color.black.opacity(0.55))
                                    .cornerRadius(5)
                            }
                        }
                        .padding(10)
                        Spacer()
                    }
                }

                // Loading / extracting spinner overlay
                if vm.isExtractingFrames || vm.isConverting {
                    VStack(spacing: 10) {
                        ProgressView()
                            .controlSize(.large)
                        Text(vm.isExtractingFrames
                             ? L10n.t("Extracting frames…", "Estrazione fotogrammi…")
                             : L10n.converting)
                            .font(.subheadline.weight(.medium))
                            .foregroundColor(.white)
                    }
                    .padding(20)
                    .background(Color.black.opacity(0.75))
                    .cornerRadius(12)
                }
            }
        }
    }

    private var emptyDropPlaceholder: some View {
        VStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 16)
                    .fill(Color.white.opacity(0.04))
                    .frame(width: 84, height: 84)
                Image(systemName: "photo.on.rectangle.angled")
                    .font(.system(size: 36, weight: .light))
                    .foregroundColor(.white.opacity(0.65))
            }
            Text(L10n.noImage)
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(.white.opacity(0.88))
            Text(L10n.noImageHint)
                .font(.system(size: 12))
                .foregroundColor(.white.opacity(0.50))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
            HStack(spacing: 12) {
                Button {
                    vm.openPanel()
                } label: {
                    Label(L10n.open, systemImage: "folder")
                        .padding(.horizontal, 12)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                Button {
                    vm.openPDFPanel()
                } label: {
                    Label(L10n.importPDF, systemImage: "doc.richtext")
                        .padding(.horizontal, 12)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)

                Button {
                    vm.pasteImageFromClipboard()
                } label: {
                    Label(L10n.pasteImage, systemImage: "doc.on.clipboard")
                        .padding(.horizontal, 12)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }
            .padding(.top, 4)
        }
    }

    // MARK: - Bottom Action Bar

    private var bottomActionBar: some View {
        HStack(spacing: 12) {
            // Left: View Window + Filter/Dither quick pickers
            if vm.hasEditableMedia || isG3Preview {
                HStack(spacing: 8) {
                    Button {
                        vm.isShowingViewWindowSheet = true
                    } label: {
                        let vw = vm.effectiveViewWindow
                        Label(
                            String(format: "X:[%.2g,%.2g] Y:[%.2g,%.2g]", vw.xMin, vw.xMax, vw.yMin, vw.yMax),
                            systemImage: "function"
                        )
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.white.opacity(0.75))
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(Color.white.opacity(0.06))
                    .cornerRadius(6)

                    if !isG3Preview && vm.currentSourceImage != nil {
                        Picker("", selection: $vm.transform.enhancement) {
                            ForEach(ImageEnhancementMode.allCases) { mode in
                                Text(mode.localizedName).tag(mode)
                            }
                        }
                        .labelsHidden()
                        .controlSize(.small)
                        .frame(width: 122)
                        .help(L10n.t("Readability preset (ideal for PDFs & formulas)", "Preset leggibilità (ideale per PDF e formule)"))

                        Picker("", selection: $vm.transform.dither) {
                            ForEach(RGB565DitherMode.allCases) { mode in
                                Text(mode.localizedName).tag(mode)
                            }
                        }
                        .labelsHidden()
                        .controlSize(.small)
                        .frame(width: 116)
                        .help(L10n.t("RGB565 dithering mode", "Algoritmo dithering RGB565"))
                        .onChange(of: vm.transform.dither) { _, newMode in
                            if newMode != .none {
                                vm.isShowingRGB565Inline = true
                            }
                        }
                    }
                }
            }

            Spacer()

            // Center: prominent CASIO Convert button
            Button {
                vm.performDefaultConvert()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                        .font(.system(size: 15))
                    Text(L10n.convert)
                        .font(.system(size: 14, weight: .semibold))
                    if vm.canConvert {
                        Text(".\(vm.outputExtension)")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.black.opacity(0.25))
                            .cornerRadius(4)
                    }
                }
                .padding(.horizontal, 26)
                .padding(.vertical, 7)
            }
            .buttonStyle(.borderedProminent)
            .tint(Color(red: 0.14, green: 0.50, blue: 0.94))
            .controlSize(.large)
            .disabled(!vm.canConvert)

            Spacer()

            // Right: USB Send, Preview, Save As & Status
            if vm.currentSourceImage != nil {
                Button {
                    vm.isShowingCalculatorPreview = true
                } label: {
                    Label(L10n.t("Preview", "Anteprima"), systemImage: "display")
                        .font(.system(size: 12))
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)
            }

            if vm.canConvert {
                Button {
                    vm.isShowingSendToCalculatorSheet = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "cable.connector")
                        Text(vm.usbManager.preferredCasioVolume?.isLikelyCasio == true ? "fx-CG" : "USB")
                    }
                    .font(.system(size: 12))
                }
                .buttonStyle(.bordered)
                .tint(vm.usbManager.preferredCasioVolume?.isLikelyCasio == true ? .green : nil)
                .controlSize(.regular)
                .help(L10n.sendToCalculator)

                Button {
                    vm.performSaveAs()
                } label: {
                    Label(L10n.saveAs, systemImage: "square.and.arrow.down")
                        .font(.system(size: 12))
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)
            } else if !vm.statusMessage.isEmpty && vm.currentSourceImage == nil {
                Text(vm.statusMessage)
                    .font(.system(size: 11))
                    .foregroundColor(.white.opacity(0.55))
                    .lineLimit(1)
            }
        }
    }

    // MARK: - Drag & Drop Helper

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        let group = DispatchGroup()
        var urls: [URL] = []
        let lock = NSLock()

        for provider in providers {
            guard provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) else { continue }
            group.enter()
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                defer { group.leave() }
                var found: URL?
                if let data = item as? Data {
                    found = URL(dataRepresentation: data, relativeTo: nil)
                } else if let url = item as? URL {
                    found = url
                }
                if let found {
                    lock.lock()
                    urls.append(found)
                    lock.unlock()
                }
            }
        }

        group.notify(queue: .main) {
            if !urls.isEmpty {
                vm.loadURLs(urls, fromDrop: true)
            }
        }
        return true
    }
}

// MARK: - Toolbar Button Component

private struct CasioToolButton: View {
    let icon: String
    let tooltip: String
    var isActive: Bool = false
    var isEnabled: Bool = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .medium))
                .foregroundColor(
                    !isEnabled
                        ? .white.opacity(0.22)
                        : (isActive ? .white : .white.opacity(0.86))
                )
                .frame(width: 34, height: 34)
                .background(
                    RoundedRectangle(cornerRadius: 7)
                        .fill(isActive ? Color.accentColor : Color.white.opacity(isEnabled ? 0.06 : 0.02))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7)
                        .stroke(isActive ? Color.white.opacity(0.35) : Color.white.opacity(0.08), lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .help(tooltip)
    }
}

// MARK: - Interactive Coordinate Axes Overlay

private struct AxesOverlayView: View {
    @ObservedObject var vm: EditorViewModel
    let calcWidth: CGFloat
    let calcHeight: CGFloat
    let displayScale: CGFloat

    var body: some View {
        let axisState = vm.axisState
        let originX = calcWidth / 2.0 + CGFloat(axisState.originOffsetX) * displayScale
        let originY = calcHeight / 2.0 + CGFloat(axisState.originOffsetY) * displayScale
        let vw = axisState.viewWindow

        Canvas { context, size in
            // Subtle dashed grid lines
            var xAxisPath = Path()
            xAxisPath.move(to: CGPoint(x: 0, y: originY))
            xAxisPath.addLine(to: CGPoint(x: size.width, y: originY))

            var yAxisPath = Path()
            yAxisPath.move(to: CGPoint(x: originX, y: 0))
            yAxisPath.addLine(to: CGPoint(x: originX, y: size.height))

            let axisColor = Color(red: 1.0, green: 0.35, blue: 0.25)
            context.stroke(xAxisPath, with: .color(axisColor.opacity(0.95)), lineWidth: 1.5)
            context.stroke(yAxisPath, with: .color(axisColor.opacity(0.95)), lineWidth: 1.5)

            // Tick marks along X axis
            let xScale = vw.xScale
            if xScale > 0 && (vw.xMax - vw.xMin) / xScale <= 80 {
                let firstTick = ceil(vw.xMin / xScale) * xScale
                var t = firstTick
                while t <= vw.xMax {
                    let frac = (t - vw.xMin) / (vw.xMax - vw.xMin)
                    let px = CGFloat(frac) * size.width
                    var tick = Path()
                    tick.move(to: CGPoint(x: px, y: originY - 4))
                    tick.addLine(to: CGPoint(x: px, y: originY + 4))
                    context.stroke(tick, with: .color(axisColor), lineWidth: 1.2)
                    t += xScale
                }
            }

            // Tick marks along Y axis
            let yScale = vw.yScale
            if yScale > 0 && (vw.yMax - vw.yMin) / yScale <= 80 {
                let firstTick = ceil(vw.yMin / yScale) * yScale
                var t = firstTick
                while t <= vw.yMax {
                    let frac = 1.0 - (t - vw.yMin) / (vw.yMax - vw.yMin)
                    let py = CGFloat(frac) * size.height
                    var tick = Path()
                    tick.move(to: CGPoint(x: originX - 4, y: py))
                    tick.addLine(to: CGPoint(x: originX + 4, y: py))
                    context.stroke(tick, with: .color(axisColor), lineWidth: 1.2)
                    t += yScale
                }
            }
        }
        .allowsHitTesting(false)
        .overlay {
            // Draggable origin crosshair handle
            Circle()
                .fill(Color(red: 1.0, green: 0.35, blue: 0.25))
                .frame(width: 14, height: 14)
                .overlay(Circle().stroke(Color.white, lineWidth: 2))
                .shadow(radius: 3)
                .position(x: originX, y: originY)
                .help(L10n.t("Drag to move origin", "Trascina per spostare l'origine"))
                .gesture(
                    DragGesture()
                        .onChanged { value in
                            if vm.axisBaseOrigin == nil {
                                vm.axisBaseOrigin = CGSize(width: vm.axisState.originOffsetX, height: vm.axisState.originOffsetY)
                            }
                            if let base = vm.axisBaseOrigin {
                                let nx = base.width + Double(value.translation.width / displayScale)
                                let ny = base.height + Double(value.translation.height / displayScale)
                                vm.axisState.originOffsetX = max(-190, min(190, nx))
                                vm.axisState.originOffsetY = max(-94, min(94, ny))
                            }
                        }
                        .onEnded { _ in
                            vm.axisBaseOrigin = nil
                        }
                )
        }
    }
}

// MARK: - Axis Scale Popover

private struct AxisScalePopover: View {
    @ObservedObject var vm: EditorViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.t("Changing the scale", "Modifica scala assi"))
                .font(.headline)

            Toggle(L10n.squareLabel, isOn: $vm.axisState.isSquare)
                .onChange(of: vm.axisState.isSquare) { _, isSq in
                    if isSq {
                        vm.axisState.ySpan = max(0.01, G3Math.marume(vm.axisState.xSpan / 2.0))
                    }
                }

            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.t("X-Axis Span", "Intervallo Asse X") + String(format: ": %.3g", vm.axisState.xSpan))
                    .font(.caption)
                    .foregroundColor(.secondary)
                HStack(spacing: 6) {
                    Button("− ½") { vm.axisState.applyScaleChange(xFactor: 0.5, yFactor: 1.0) }
                    Button("− 10%") { vm.axisState.applyScaleChange(xFactor: 0.9, yFactor: 1.0) }
                    Button("+ 10%") { vm.axisState.applyScaleChange(xFactor: 1.1, yFactor: 1.0) }
                    Button("+ 2×") { vm.axisState.applyScaleChange(xFactor: 2.0, yFactor: 1.0) }
                }
                .controlSize(.small)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.t("Y-Axis Span", "Intervallo Asse Y") + String(format: ": %.3g", vm.axisState.ySpan))
                    .font(.caption)
                    .foregroundColor(.secondary)
                HStack(spacing: 6) {
                    Button("− ½") { vm.axisState.applyScaleChange(xFactor: 1.0, yFactor: 0.5) }
                    Button("− 10%") { vm.axisState.applyScaleChange(xFactor: 1.0, yFactor: 0.9) }
                    Button("+ 10%") { vm.axisState.applyScaleChange(xFactor: 1.0, yFactor: 1.1) }
                    Button("+ 2×") { vm.axisState.applyScaleChange(xFactor: 1.0, yFactor: 2.0) }
                }
                .controlSize(.small)
                .disabled(vm.axisState.isSquare)
            }

            Divider()

            HStack {
                Button(L10n.t("Center Origin", "Centra origine")) {
                    vm.axisState.originOffsetX = 0
                    vm.axisState.originOffsetY = 0
                }
                Spacer()
                Button(L10n.t("Reset", "Reimposta")) {
                    vm.axisState = AxisState(isVisible: true)
                }
            }
            .controlSize(.small)
        }
        .padding(14)
        .frame(width: 280)
    }
}

// MARK: - Movie Control Bar (AVFoundation replacing QTKit)

private struct MovieControlBar: View {
    @ObservedObject var vm: EditorViewModel

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                Button(L10n.start) {
                    vm.setStartToCurrentTime()
                }
                .buttonStyle(.borderedProminent)
                .tint(Color(red: 0.16, green: 0.42, blue: 0.88))
                .controlSize(.small)

                Text(EditorViewModel.formatTime(vm.movieStartTime))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(.white.opacity(0.75))

                // Custom range scrubber
                GeometryReader { geo in
                    let w = max(1, geo.size.width)
                    let dur = max(0.001, vm.movieDuration)
                    let startX = CGFloat(vm.movieStartTime / dur) * w
                    let endX = CGFloat(vm.movieEndTime / dur) * w
                    let playX = CGFloat(vm.movieCurrentTime / dur) * w

                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.white.opacity(0.14))
                            .frame(height: 6)

                        // Selected extraction range (CASIO orange bar!)
                        Capsule()
                            .fill(Color.orange)
                            .frame(width: max(4, endX - startX), height: 6)
                            .offset(x: startX)

                        // Playhead triangle / pill
                        RoundedRectangle(cornerRadius: 2)
                            .fill(Color.white)
                            .frame(width: 6, height: 18)
                            .shadow(radius: 2)
                            .offset(x: max(0, min(w - 6, playX - 3)))
                    }
                    .frame(height: 22)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                let frac = max(0, min(1, Double(value.location.x / w)))
                                vm.seekMovie(to: frac * dur)
                            }
                    )
                }
                .frame(height: 22)

                Text(EditorViewModel.formatTime(vm.movieEndTime))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(.white.opacity(0.75))

                Button(L10n.end) {
                    vm.setEndToCurrentTime()
                }
                .buttonStyle(.borderedProminent)
                .tint(Color(red: 0.85, green: 0.22, blue: 0.20))
                .controlSize(.small)
            }

            // Transport buttons
            HStack(spacing: 10) {
                Text(EditorViewModel.formatTime(vm.movieCurrentTime))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(.orange)
                    .frame(width: 72, alignment: .leading)

                Spacer()

                Button { vm.stepMovieFrame(delta: -1) } label: { Image(systemName: "backward.frame.fill") }
                Button { vm.fastJumpMovie(seconds: -2.0) } label: { Image(systemName: "backward.fill") }
                Button { vm.togglePlayPause() } label: {
                    Image(systemName: vm.isPlayingMovie ? "pause.fill" : "play.fill")
                        .frame(width: 24)
                }
                Button { vm.stopMovie() } label: { Image(systemName: "stop.fill") }
                Button { vm.fastJumpMovie(seconds: 2.0) } label: { Image(systemName: "forward.fill") }
                Button { vm.stepMovieFrame(delta: 1) } label: { Image(systemName: "forward.frame.fill") }

                Spacer()

                Text("\(vm.preferences.numberOfFrames) \(L10n.framesLabel)")
                    .font(.system(size: 11))
                    .foregroundColor(.white.opacity(0.60))
                    .frame(width: 72, alignment: .trailing)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(10)
        .background(Color.black.opacity(0.24))
        .cornerRadius(10)
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.08)))
    }
}

// MARK: - Thumbnail Strip (10 slots per page, 2×5 grid matching original)

private struct ThumbnailStripView: View {
    @ObservedObject var vm: EditorViewModel

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 5)

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                // Back buttons
                VStack(spacing: 6) {
                    Button { vm.stepThumbnail(delta: -1) } label: {
                        Image(systemName: "chevron.left")
                            .frame(width: 22, height: 28)
                    }
                    .help(L10n.back1)
                    Button { vm.stepThumbnail(delta: -10) } label: {
                        Image(systemName: "chevron.left.2")
                            .frame(width: 22, height: 28)
                    }
                    .help(L10n.back10)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(vm.selectedFrameIndex <= 0)

                // 10-slot filmstrip grid (2 rows × 5 columns)
                LazyVGrid(columns: columns, spacing: 6) {
                    let pageIndices = vm.currentPageIndices
                    ForEach(0..<10, id: \.self) { slot in
                        if slot < pageIndices.count {
                            let idx = pageIndices[slot]
                            let isSelected = idx == vm.selectedFrameIndex
                            Button {
                                vm.selectFrame(idx)
                            } label: {
                                ZStack(alignment: .topLeading) {
                                    if let thumb = CasioImageRenderer.makeThumbnail(
                                        from: vm.sourceImages[idx],
                                        transform: isG3Preview ? .identity : vm.transform(forFrameAt: idx)
                                    ) {
                                        Image(decorative: thumb, scale: 1.0, orientation: .up)
                                            .resizable()
                                            .aspectRatio(2.0, contentMode: .fit)
                                            .frame(height: 44)
                                    }
                                    Text("\(idx + 1)")
                                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                                        .foregroundColor(.white)
                                        .padding(.horizontal, 4)
                                        .padding(.vertical, 1)
                                        .background(isSelected ? Color.accentColor : Color.black.opacity(0.65))
                                        .cornerRadius(3)
                                        .padding(2)
                                }
                                .frame(maxWidth: .infinity)
                                .frame(height: 44)
                                .background(Color.white)
                                .cornerRadius(4)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 4)
                                        .stroke(isSelected ? Color.accentColor : Color.white.opacity(0.18), lineWidth: isSelected ? 2.5 : 1)
                                )
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                if !isG3Preview {
                                    Button(L10n.moveLeft) {
                                        vm.selectFrame(idx)
                                        vm.moveSelectedFrame(delta: -1)
                                    }
                                    .disabled(idx <= 0)

                                    Button(L10n.moveRight) {
                                        vm.selectFrame(idx)
                                        vm.moveSelectedFrame(delta: 1)
                                    }
                                    .disabled(idx >= vm.sourceImages.count - 1)

                                    Button(L10n.duplicateFrame) {
                                        vm.selectFrame(idx)
                                        vm.duplicateSelectedFrame()
                                    }
                                    .disabled(vm.sourceImages.count >= 30)

                                    Divider()

                                    Button(L10n.applyToAllFrames) {
                                        vm.selectFrame(idx)
                                        vm.applyCurrentFramingToAll()
                                    }

                                    Divider()

                                    Button(L10n.deleteFrame, role: .destructive) {
                                        vm.selectFrame(idx)
                                        vm.deleteSelectedFrame()
                                    }
                                    .disabled(vm.sourceImages.count <= 1)
                                }
                            }
                        } else {
                            RoundedRectangle(cornerRadius: 4)
                                .fill(Color.white.opacity(0.03))
                                .frame(height: 44)
                                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.white.opacity(0.06)))
                        }
                    }
                }

                // Forward buttons
                VStack(spacing: 6) {
                    Button { vm.stepThumbnail(delta: 1) } label: {
                        Image(systemName: "chevron.right")
                            .frame(width: 22, height: 28)
                    }
                    .help(L10n.forward1)
                    Button { vm.stepThumbnail(delta: 10) } label: {
                        Image(systemName: "chevron.right.2")
                            .frame(width: 22, height: 28)
                    }
                    .help(L10n.forward10)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(vm.selectedFrameIndex >= vm.sourceImages.count - 1)
            }

            if !isG3Preview && vm.sourceImages.count > 1 {
                HStack(spacing: 6) {
                    Text(String(
                        format: "%@ %d / %d  (%d/%d)",
                        L10n.t("Frame", "Fotogramma"),
                        vm.selectedFrameIndex + 1,
                        vm.sourceImages.count,
                        vm.thumbnailPage + 1,
                        vm.totalPages
                    ))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(.white.opacity(0.55))

                    Spacer()

                    Button { vm.moveSelectedFrame(delta: -1) } label: {
                        Image(systemName: "arrow.left")
                    }
                    .disabled(vm.selectedFrameIndex <= 0)
                    .help(L10n.moveLeft)

                    Button { vm.moveSelectedFrame(delta: 1) } label: {
                        Image(systemName: "arrow.right")
                    }
                    .disabled(vm.selectedFrameIndex >= vm.sourceImages.count - 1)
                    .help(L10n.moveRight)

                    Button { vm.duplicateSelectedFrame() } label: {
                        Image(systemName: "plus.square.on.square")
                    }
                    .disabled(vm.sourceImages.count >= 30)
                    .help(L10n.duplicateFrame)

                    Button { vm.appendImagesPanel() } label: {
                        Image(systemName: "photo.badge.plus")
                    }
                    .disabled(vm.sourceImages.count >= 30)
                    .help(L10n.addImages)

                    Button { vm.applyCurrentFramingToAll() } label: {
                        Image(systemName: "square.on.square.dashed")
                    }
                    .help(L10n.applyToAllFrames)

                    Button { vm.deleteSelectedFrame() } label: {
                        Image(systemName: "trash")
                    }
                    .disabled(vm.sourceImages.count <= 1)
                    .help(L10n.deleteFrame)
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }
        }
        .padding(8)
        .background(Color.black.opacity(0.24))
        .cornerRadius(10)
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.08)))
    }

    private var isG3Preview: Bool {
        if case .g3Preview = vm.mode { return true }
        return false
    }
}

// MARK: - G3P / G3B Preview Metadata Banner

private struct G3MetadataBanner: View {
    let isMultiFrame: Bool
    let width: Int
    let height: Int
    let frameCount: Int
    let fileSize: Int
    let viewWindow: G3ViewWindow?
    let startTime: Double?
    let stepTime: Double?
    var onEditInDeck: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 14) {
            Label(isMultiFrame ? "G3B" : "G3P", systemImage: "doc.richtext")
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .foregroundColor(.accentColor)

            Text("\(width)×\(height) px")
                .font(.system(size: 11, design: .monospaced))
            Text("\(frameCount) \(L10n.framesLabel)")
                .font(.system(size: 11))
            Text(String(format: "%.1f KB", Double(fileSize) / 1024.0))
                .font(.system(size: 11, design: .monospaced))

            if let vw = viewWindow {
                Text(String(format: "X:[%.3g, %.3g] Y:[%.3g, %.3g]", vw.xMin, vw.xMax, vw.yMin, vw.yMax))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(.white.opacity(0.75))
            }

            if let st = startTime, let step = stepTime {
                Text(String(format: "T₀=%.3g ΔT=%.3g", st, step))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(.orange)
            }

            Spacer()

            Text(L10n.t("Read-only preview", "Anteprima sola lettura"))
                .font(.system(size: 11))
                .foregroundColor(.white.opacity(0.45))

            if let onEditInDeck {
                Button {
                    onEditInDeck()
                } label: {
                    Label(L10n.editInDeck, systemImage: "pencil.and.outline")
                        .font(.system(size: 11, weight: .medium))
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
        }
        .foregroundColor(.white.opacity(0.88))
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.black.opacity(0.28))
        .cornerRadius(8)
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.white.opacity(0.08)))
    }
}

// MARK: - Sheets: Rotate Specified, View Window, Preferences, About

private struct RotateSpecifiedSheet: View {
    @ObservedObject var vm: EditorViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 16) {
            Text(L10n.t("Rotate specified", "Rotazione personalizzata"))
                .font(.headline)

            Text(L10n.t("Input an angle in the range of -90° to +90°.", "Inserisci un angolo compreso tra -90° e +90°."))
                .font(.subheadline)
                .foregroundColor(.secondary)

            HStack(spacing: 12) {
                Text("-90°").font(.caption).foregroundColor(.secondary)
                Slider(value: $vm.rotateSheetAngle, in: -90...90, step: 0.5)
                    .onChange(of: vm.rotateSheetAngle) { _, newVal in
                        vm.rotateSheetAngleText = String(format: "%.1f", newVal)
                        vm.transform.freeRotationDegrees = newVal
                    }
                Text("+90°").font(.caption).foregroundColor(.secondary)
            }

            HStack {
                Text(L10n.t("Angle:", "Angolo:"))
                TextField("0", text: $vm.rotateSheetAngleText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 90)
                    .onSubmit {
                        if let v = Double(vm.rotateSheetAngleText.replacingOccurrences(of: ",", with: ".")) {
                            let clamped = max(-90, min(90, v))
                            vm.rotateSheetAngle = clamped
                            vm.transform.freeRotationDegrees = clamped
                        }
                    }
                Text("°")
            }

            HStack {
                Button(L10n.cancel) {
                    vm.transform.freeRotationDegrees = vm.rotateSheetOriginalAngle
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                Button(L10n.t("Reset", "0°")) {
                    vm.rotateSheetAngle = 0
                    vm.rotateSheetAngleText = "0"
                    vm.transform.freeRotationDegrees = 0
                }

                Button(L10n.ok) {
                    if let v = Double(vm.rotateSheetAngleText.replacingOccurrences(of: ",", with: ".")) {
                        let clamped = max(-90, min(90, v))
                        vm.transform.freeRotationDegrees = clamped
                    }
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 380)
        .onAppear {
            vm.rotateSheetOriginalAngle = vm.transform.freeRotationDegrees
            vm.rotateSheetAngle = vm.rotateSheetOriginalAngle
            vm.rotateSheetAngleText = String(format: "%.1f", vm.rotateSheetOriginalAngle)
            vm.pushUndoSnapshot()
        }
    }
}

private struct ViewWindowSheet: View {
    @ObservedObject var vm: EditorViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let vw = vm.effectiveViewWindow
        VStack(alignment: .leading, spacing: 14) {
            Text(L10n.t("View Window Settings", "Impostazioni View Window"))
                .font(.headline)

            Text(L10n.t(
                "These values are embedded in the .g3p/.g3b file for Casio Picture Plot.",
                "Questi valori vengono salvati nel file .g3p/.g3b per Casio Picture Plot."
            ))
            .font(.caption)
            .foregroundColor(.secondary)

            Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 8) {
                GridRow {
                    Text("Xmin").foregroundColor(.secondary)
                    Text(G3Math.convertDoubleToString(vw.xMin)).font(.system(.body, design: .monospaced))
                    Text("Ymin").foregroundColor(.secondary)
                    Text(G3Math.convertDoubleToString(vw.yMin)).font(.system(.body, design: .monospaced))
                }
                GridRow {
                    Text("Xmax").foregroundColor(.secondary)
                    Text(G3Math.convertDoubleToString(vw.xMax)).font(.system(.body, design: .monospaced))
                    Text("Ymax").foregroundColor(.secondary)
                    Text(G3Math.convertDoubleToString(vw.yMax)).font(.system(.body, design: .monospaced))
                }
                GridRow {
                    Text("Xscale").foregroundColor(.secondary)
                    Text(G3Math.convertDoubleToString(vw.xScale)).font(.system(.body, design: .monospaced))
                    Text("Yscale").foregroundColor(.secondary)
                    Text(G3Math.convertDoubleToString(vw.yScale)).font(.system(.body, design: .monospaced))
                }
                GridRow {
                    Text("Xdot").foregroundColor(.secondary)
                    Text(String(format: "%.6g", vw.xDot)).font(.system(.body, design: .monospaced))
                    Text("Xdot (CG50/2)").foregroundColor(.secondary)
                    Text(String(format: "%.6g", vw.xDot2)).font(.system(.body, design: .monospaced))
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.secondary.opacity(0.1))
            .cornerRadius(8)

            HStack {
                Spacer()
                Button(L10n.ok) { dismiss() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 420)
    }
}

private struct PreferencesSheet: View {
    @ObservedObject var vm: EditorViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L10n.preferences)
                .font(.headline)

            GroupBox(L10n.t("Movie Frame Extraction", "Estrazione fotogrammi video")) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(L10n.prefsNumberOfFrames)
                        .font(.subheadline)
                    HStack {
                        TextField("10", text: $vm.prefsFramesText)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 80)
                        Text(L10n.framesLabel)
                            .foregroundColor(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(6)
            }

            GroupBox(L10n.prefsTimeInfo) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(L10n.prefsStartValue).frame(width: 110, alignment: .leading)
                        TextField("0", text: $vm.prefsStartText)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 100)
                    }
                    HStack {
                        Text(L10n.prefsStepValue).frame(width: 110, alignment: .leading)
                        TextField("1", text: $vm.prefsStepText)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 100)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(6)
            }

            Toggle(
                L10n.t("Ask to auto-convert when dropping images", "Chiedi conversione automatica quando trascini immagini"),
                isOn: $vm.prefsAskDrop
            )

            if let errorMsg = vm.prefsErrorMsg {
                Text(errorMsg)
                    .font(.caption)
                    .foregroundColor(.red)
            }

            HStack {
                Button(L10n.cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button(L10n.ok) {
                    if let err = vm.preferences.validateAndApply(
                        framesText: vm.prefsFramesText,
                        startText: vm.prefsStartText,
                        stepText: vm.prefsStepText
                    ) {
                        vm.prefsErrorMsg = err
                    } else {
                        vm.preferences.askAutoConvertOnDrop = vm.prefsAskDrop
                        if case .movie = vm.mode {
                            Task { await vm.extractMovieFrames() }
                        }
                        dismiss()
                    }
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 390)
        .onAppear {
            vm.prefsErrorMsg = nil
            vm.prefsFramesText = "\(vm.preferences.numberOfFrames)"
            vm.prefsStartText = G3Math.convertDoubleToString(vm.preferences.startTime)
            vm.prefsStepText = G3Math.convertDoubleToString(vm.preferences.stepTime)
            vm.prefsAskDrop = vm.preferences.askAutoConvertOnDrop
        }
    }
}

private struct AboutSheet: View {
    @ObservedObject var vm: EditorViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 12) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 72, height: 72)

            Text("G3 Studio")
                .font(.headline)

            Text(L10n.t("Native Apple Silicon Edition (arm64)", "Edizione Nativa Apple Silicon (arm64)"))
                .font(.subheadline)
                .foregroundColor(.accentColor)

            Text("v2.2.0 · Swift / SwiftUI / AVFoundation / PDFKit / zlib")
                .font(.caption)
                .foregroundColor(.secondary)

            Text(L10n.t(
                "Unofficial open-source tool compatible with CASIO fx-CG10 / fx-CG20 / fx-CG50 calculators. Converts images, videos, and PDFs into 384×192 RGB565 .g3p / .g3b files. Not affiliated with Casio Computer Co., Ltd.",
                "Strumento open-source non ufficiale compatibile con calcolatrici CASIO fx-CG10 / fx-CG20 / fx-CG50. Converte immagini, video e PDF in file .g3p / .g3b 384×192 RGB565. Non affiliato a Casio Computer Co., Ltd."
            ))
            .font(.caption)
            .multilineTextAlignment(.center)
            .foregroundColor(.secondary)
            .padding(.horizontal, 12)

            Button(L10n.ok) { dismiss() }
                .buttonStyle(.borderedProminent)
                .padding(.top, 6)
        }
        .padding(24)
        .frame(width: 360)
    }
}

// MARK: - Native AVPlayer & Scroll Helpers

private struct VideoPlayerPreview: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .none
        view.player = player
        return view
    }

    func updateNSView(_ nsView: AVPlayerView, context: Context) {
        if nsView.player !== player {
            nsView.player = player
        }
    }
}

private struct ScrollWheelCaptureView: NSViewRepresentable {
    let onScroll: (CGFloat) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = ScrollCaptureNSView()
        view.onScroll = onScroll
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        (nsView as? ScrollCaptureNSView)?.onScroll = onScroll
    }

    final class ScrollCaptureNSView: NSView {
        var onScroll: ((CGFloat) -> Void)?
        override func scrollWheel(with event: NSEvent) {
            onScroll?(event.scrollingDeltaY)
        }
    }
}

// MARK: - Manual Tone Adjustments Popover

private struct ToneAdjustmentsPopover: View {
    @ObservedObject var vm: EditorViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.t("Image Adjustments", "Regolazioni immagine"))
                .font(.headline)

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(L10n.t("Contrast", "Contrasto")).font(.caption)
                    Spacer()
                    Text(String(format: "%.2f×", vm.transform.contrast))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.secondary)
                }
                Slider(value: $vm.transform.contrast, in: 0.5...2.5, step: 0.05)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(L10n.t("Brightness", "Luminosità")).font(.caption)
                    Spacer()
                    Text(String(format: "%+.2f", vm.transform.brightness))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.secondary)
                }
                Slider(value: $vm.transform.brightness, in: -0.5...0.5, step: 0.02)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(L10n.t("Sharpness", "Nitidezza")).font(.caption)
                    Spacer()
                    Text(String(format: "%.2f", vm.transform.sharpness))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.secondary)
                }
                Slider(value: $vm.transform.sharpness, in: 0.0...2.0, step: 0.05)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(L10n.t("B&W Threshold", "Soglia B/N")).font(.caption)
                    Spacer()
                    Text(String(format: "%.0f%%", vm.transform.bwThreshold * 100.0))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.secondary)
                }
                Slider(value: $vm.transform.bwThreshold, in: 0.15...0.90, step: 0.01)
                if vm.transform.enhancement != .highContrastBW {
                    Text(L10n.t(
                        "Applies when preset is High-Contrast B&W.",
                        "Attivo quando il preset è Testo B/N."
                    ))
                    .font(.caption2)
                    .foregroundColor(.secondary)
                }
            }

            Divider()

            HStack {
                Button(L10n.t("Reset Tone", "Reimposta")) {
                    vm.pushUndoSnapshot()
                    vm.transform.contrast = 1.0
                    vm.transform.brightness = 0.0
                    vm.transform.sharpness = 0.0
                    vm.transform.bwThreshold = 0.55
                }
                .controlSize(.small)
                Spacer()
            }
        }
        .padding(14)
        .frame(width: 260)
    }
}
