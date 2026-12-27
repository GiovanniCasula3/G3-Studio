import AppKit
import CoreGraphics
import Foundation
import SwiftUI

public enum CalculatorModelStyle: String, CaseIterable, Identifiable {
    case fxCG50 = "fx-CG50"
    case fxCG20 = "fx-CG20"

    public var id: String { rawValue }
}

@MainActor
public final class CalculatorPreviewState: ObservableObject {
    @Published public var model: CalculatorModelStyle = .fxCG50
    @Published public var showPicturePlotUI: Bool = false
    @Published public var showPixelGrid: Bool = false
    @Published var simulateLCD: Bool = true
    @Published public var showAxes: Bool = false
    @Published public var showBeforeAfter: Bool = false
    @Published public var splitPosition: Double = 0.5
    @Published public var scaleFactor: Double = 1
    @Published public var isPlayingSlideshow: Bool = false
    @Published public var estimatedSizeBytes: Int?
    @Published public var isCalculatingSize: Bool = false
    private var slideshowTimer: Timer?
    private var sizeEstimateTask: Task<Void, Never>?

    public init() {}

    public func toggleSlideshow(vm: EditorViewModel) {
        if isPlayingSlideshow {
            stopSlideshow()
        } else {
            guard vm.sourceImages.count > 1 else { return }
            isPlayingSlideshow = true
            let interval = max(0.15, min(2.0, vm.preferences.stepTime))
            slideshowTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak vm] _ in
                Task { @MainActor in
                    guard let vm, vm.sourceImages.count > 1 else { return }
                    let next = (vm.selectedFrameIndex + 1) % vm.sourceImages.count
                    vm.selectFrame(next)
                }
            }
        }
    }

    public func stopSlideshow() {
        slideshowTimer?.invalidate()
        slideshowTimer = nil
        isPlayingSlideshow = false
    }

    func cancelSizeEstimate() {
        sizeEstimateTask?.cancel()
        sizeEstimateTask = nil
        isCalculatingSize = false
    }

    public func computeEstimatedSize(vm: EditorViewModel) {
        cancelSizeEstimate()
        if case .g3Preview(_, _, _, _, _, let fileSize, _, _, _) = vm.mode {
            estimatedSizeBytes = fileSize
            return
        }

        let images = vm.sourceImages
        estimatedSizeBytes = nil
        guard !images.isEmpty else { return }
        let transforms = vm.exportTransforms
        let dither = vm.transform.dither
        let vw = vm.effectiveViewWindow
        let st = vm.preferences.startTime
        let step = vm.preferences.stepTime
        isCalculatingSize = true

        sizeEstimateTask = Task.detached(priority: .utility) {
            do {
                try await Task.sleep(for: .milliseconds(200))
            } catch {
                return
            }
            var rendered: [CGImage] = []
            for (image, transform) in zip(images, transforms) {
                guard !Task.isCancelled else { return }
                if let frame = CasioImageRenderer.render(image: image, transform: transform, pixelScale: 1) {
                    rendered.append(frame)
                }
            }

            let size: Int?
            if rendered.count == 1 {
                size = try? G3FormatEncoder.encodeG3P(image: rendered[0], viewWindow: vw, ditherMode: dither).count
            } else if rendered.count >= 2 && rendered.count <= 30 {
                size = try? G3FormatEncoder.encodeG3B(images: rendered, viewWindow: vw, startTime: st, stepTime: step, ditherMode: dither).count
            } else {
                size = nil
            }

            await MainActor.run {
                guard !Task.isCancelled else { return }
                self.estimatedSizeBytes = size
                self.isCalculatingSize = false
            }
        }
    }

}

public struct CalculatorPreviewSheet: View {
    @ObservedObject var vm: EditorViewModel
    @ObservedObject var state: CalculatorPreviewState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.displayScale) private var backingScale

    public init(vm: EditorViewModel, state: CalculatorPreviewState) {
        self.vm = vm
        self.state = state
    }

    private var isG3Preview: Bool {
        if case .g3Preview = vm.mode { return true }
        return false
    }

    private var simulateLCD: Bool { !vm.hasPDFPreview || state.simulateLCD }

    private var nativeG3Frame: CGImage? {
        guard isG3Preview, let frame = vm.currentSourceImage,
              frame.width <= 384, frame.height <= 216 else { return nil }
        return frame
    }

    private var imageWidth: Int { nativeG3Frame?.width ?? G3FormatEncoder.width }
    private var imageHeight: Int { nativeG3Frame?.height ?? G3FormatEncoder.height }
    private var pointsPerPixel: CGFloat { state.scaleFactor / backingScale }
    private var lcdWidth: CGFloat { CGFloat(imageWidth) * pointsPerPixel }
    private var lcdImageHeight: CGFloat { CGFloat(imageHeight) * pointsPerPixel }
    private var statusBarHeight: CGFloat { state.showPicturePlotUI ? 24 * pointsPerPixel : 0 }
    private var softKeyHeight: CGFloat { state.showPicturePlotUI ? 22 * pointsPerPixel : 0 }

    public var body: some View {
        VStack(spacing: 16) {
            // Header
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(simulateLCD
                         ? L10n.t("Calculator LCD Preview", "Anteprima display calcolatrice")
                         : L10n.t("Document Preview", "Anteprima documento"))
                        .font(.headline)
                    if simulateLCD {
                        Text(L10n.t(
                            "File image: \(imageWidth)×\(imageHeight) px RGB565 · LCD: 384×216 px",
                            "Immagine nel file: \(imageWidth)×\(imageHeight) px RGB565 · LCD: 384×216 px"
                        ))
                        .font(.caption)
                        .foregroundColor(.secondary)
                    }
                }

                Spacer()

                if state.isCalculatingSize {
                    ProgressView().controlSize(.small)
                } else if let bytes = state.estimatedSizeBytes {
                    let kb = Double(bytes) / 1024.0
                    Text(String(format: ".%@ ≈ %.1f KB", vm.sourceImages.count > 1 ? "g3b" : "g3p", kb))
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundColor(.accentColor)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Color.accentColor.opacity(0.14))
                        .cornerRadius(6)
                }
            }

            if vm.hasPDFPreview {
                Picker(L10n.t("Preview mode", "Modalità anteprima"), selection: $state.simulateLCD) {
                    Text(L10n.t("Calculator LCD", "Display calcolatrice")).tag(true)
                    Text(L10n.t("Document HD", "Documento HD")).tag(false)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 290)
            }

            if simulateLCD {
                calculatorShell
                    .padding(.vertical, 4)
            } else {
                previewFrame
            }

            // Playback controls when multiple frames are loaded
            if vm.sourceImages.count > 1 {
                HStack(spacing: 12) {
                    Button {
                        state.stopSlideshow()
                        vm.stepThumbnail(delta: -1)
                    } label: {
                        Image(systemName: "backward.frame.fill")
                    }
                    .disabled(vm.selectedFrameIndex <= 0)

                    Button {
                        state.toggleSlideshow(vm: vm)
                    } label: {
                        Image(systemName: state.isPlayingSlideshow ? "pause.fill" : "play.fill")
                            .frame(width: 24)
                    }

                    Button {
                        state.stopSlideshow()
                        vm.stepThumbnail(delta: 1)
                    } label: {
                        Image(systemName: "forward.frame.fill")
                    }
                    .disabled(vm.selectedFrameIndex >= vm.sourceImages.count - 1)

                    let tVal = vm.preferences.startTime + Double(vm.selectedFrameIndex) * vm.preferences.stepTime
                    Text(String(format: "Frame %d / %d   ·   t = %g", vm.selectedFrameIndex + 1, vm.sourceImages.count, tVal))
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            if vm.hasPDFPreview {
                HStack(spacing: 8) {
                    Button {
                        state.stopSlideshow()
                        vm.zoomBy(factor: 1 / 1.15)
                    } label: {
                        Label(L10n.t("Zoom out", "Riduci zoom"), systemImage: "minus.magnifyingglass")
                            .labelStyle(.iconOnly)
                    }
                    .disabled(vm.transform.zoom <= 0.1)

                    Text(vm.transform.zoom, format: .percent.precision(.fractionLength(0)))
                        .monospacedDigit()
                        .frame(minWidth: 42)

                    Button {
                        state.stopSlideshow()
                        vm.zoomBy(factor: 1.15)
                    } label: {
                        Label(L10n.t("Zoom in", "Aumenta zoom"), systemImage: "plus.magnifyingglass")
                            .labelStyle(.iconOnly)
                    }
                    .disabled(vm.transform.zoom >= 16)

                    Button(L10n.t("Reset framing", "Ripristina inquadratura")) {
                        state.stopSlideshow()
                        vm.resetAdjustments()
                    }
                    .disabled(!vm.canResetAdjustments)

                    Text(L10n.t("Drag the image to move this frame.", "Trascina l’immagine per spostare questo fotogramma."))
                        .foregroundStyle(.secondary)
                }
                .font(.caption)
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            // Filter & Dithering controls right inside Calculator Preview!
            if !isG3Preview {
                HStack(spacing: 14) {
                    HStack(spacing: 6) {
                        Text(L10n.t("Preset:", "Preset:"))
                            .font(.caption)
                            .foregroundColor(.secondary)
                        Picker("", selection: $vm.transform.enhancement) {
                            ForEach(ImageEnhancementMode.allCases) { mode in
                                Text(mode.localizedName).tag(mode)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 145)
                    }

                    HStack(spacing: 6) {
                        Text(L10n.t("Dither:", "Dither:"))
                            .font(.caption)
                            .foregroundColor(.secondary)
                        Picker("", selection: $vm.transform.dither) {
                            ForEach(RGB565DitherMode.allCases) { mode in
                                Text(mode.localizedName).tag(mode)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 140)
                    }

                    Toggle(L10n.invertColors, isOn: $vm.transform.invertColors)
                        .font(.caption)

                    Toggle(L10n.beforeAfter, isOn: $state.showBeforeAfter)
                        .font(.caption)
                }
            }

            // Display options bar
            HStack(spacing: 16) {
                if simulateLCD {
                    Picker("", selection: $state.model) {
                        ForEach(CalculatorModelStyle.allCases) { style in
                            Text(style.rawValue).tag(style)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 170)
                }

                Picker(L10n.t("Preview size", "Dimensione anteprima"), selection: $state.scaleFactor) {
                    Text("1×").tag(1.0)
                    Text("2×").tag(2.0)
                    Text("3×").tag(3.0)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 120)
                .help(L10n.t(
                    "At 1×, each file pixel uses one screen pixel",
                    "A 1× ogni pixel del file occupa un pixel dello schermo"
                ))

                if simulateLCD {
                    Toggle(L10n.t("Picture Plot UI", "UI Picture Plot"), isOn: $state.showPicturePlotUI)
                    Toggle(L10n.t("LCD Grid", "Griglia LCD"), isOn: $state.showPixelGrid)
                }
                Toggle(L10n.t("Axes", "Assi"), isOn: $state.showAxes)
            }
            .font(.caption)

            // Bottom buttons
            HStack {
                if vm.canConvert {
                    Button {
                        state.stopSlideshow()
                        dismiss()
                        vm.performDefaultConvert()
                    } label: {
                        Label(L10n.convert + " (.\(vm.outputExtension))", systemImage: "arrow.triangle.2.circlepath.circle.fill")
                    }
                    .buttonStyle(.bordered)

                    Button {
                        state.stopSlideshow()
                        dismiss()
                        vm.isShowingSendToCalculatorSheet = true
                    } label: {
                        Label(L10n.sendToCalculator, systemImage: "cable.connector")
                    }
                    .buttonStyle(.bordered)
                }
                Spacer()
                Button(L10n.t("Close", "Chiudi")) {
                    state.stopSlideshow()
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(minWidth: 520)
        .onAppear {
            state.simulateLCD = true
            state.scaleFactor = 1
            state.showAxes = vm.axisState.isVisible
        }
        .onChange(of: vm.exportTransforms, initial: true) { _, _ in
            state.computeEstimatedSize(vm: vm)
        }
        .onDisappear {
            state.stopSlideshow()
            state.cancelSizeEstimate()
            vm.dragBaseOffset = nil
        }
    }

    private var calculatorShell: some View {
        let isCG50 = (state.model == .fxCG50)
        let bodyTop = isCG50 ? Color(white: 0.14) : Color(red: 0.24, green: 0.26, blue: 0.30)
        let bodyBottom = isCG50 ? Color(white: 0.08) : Color(red: 0.14, green: 0.16, blue: 0.20)
        let accentLine = isCG50 ? Color(red: 0.25, green: 0.56, blue: 0.90) : Color(red: 0.45, green: 0.65, blue: 0.85)

        return VStack(spacing: 10) {
            // Top branding bar
            HStack {
                Text("CASIO")
                    .font(.system(size: 13, weight: .black, design: .default))
                    .tracking(2.0)
                    .foregroundColor(.white.opacity(0.92))
                Spacer()
                Text(isCG50 ? "fx-CG50" : "fx-CG20")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .italic()
                    .foregroundColor(accentLine)
            }
            .padding(.horizontal, 6)

            // Recessed LCD Bezel
            VStack(spacing: 0) {
                if state.showPicturePlotUI {
                    lcdStatusBar
                }

                previewFrame

                if state.showPicturePlotUI {
                    lcdSoftKeyBar
                }
            }
            .background(Color.black)
            .padding(6)
            .background(Color(white: 0.04))
            .cornerRadius(6)
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.white.opacity(0.18), lineWidth: 1))

            // Cosmetic F1–F6 physical hardware keys strip
            HStack(spacing: 12) {
                ForEach(1...6, id: \.self) { i in
                    VStack(spacing: 2) {
                        RoundedRectangle(cornerRadius: 3)
                            .fill(
                                LinearGradient(
                                    colors: [Color(white: 0.34), Color(white: 0.22)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .frame(width: lcdWidth / 8.5, height: 14)
                            .overlay(
                                Text("F\(i)")
                                    .font(.system(size: 8, weight: .bold))
                                    .foregroundColor(.white.opacity(0.75))
                            )
                            .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color.black.opacity(0.6), lineWidth: 0.8))
                    }
                }
            }
            .padding(.top, 2)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        .background(
            LinearGradient(colors: [bodyTop, bodyBottom], startPoint: .top, endPoint: .bottom)
        )
        .cornerRadius(18)
        .overlay(
            RoundedRectangle(cornerRadius: 18)
                .stroke(accentLine.opacity(0.35), lineWidth: 1.5)
        )
        .shadow(color: .black.opacity(0.55), radius: 20, y: 10)
    }

    private var previewFrame: some View {
        let transform = isG3Preview ? ImageTransformState.identity : vm.transform
        let pixelScale = simulateLCD ? 1 : CasioImageRenderer.previewPixelScale(
            width: lcdWidth, displayScale: backingScale
        )
        let source = simulateLCD ? vm.currentSourceImage : (vm.currentPDFPreviewImage ?? vm.currentSourceImage)
        let preview = nativeG3Frame ?? source.flatMap { image in
            guard let rendered = CasioImageRenderer.render(
                image: image, transform: transform, pixelScale: pixelScale
            ) else { return nil }
            if simulateLCD {
                return G3FormatEncoder.makeRGB565PreviewImage(from: rendered, ditherMode: transform.dither)
            }
            return rendered
        }

        let beforeImage: CGImage? = (state.showBeforeAfter && !isG3Preview)
            ? source.flatMap { image in
                var neutral = transform
                neutral.enhancement = .original
                neutral.invertColors = false
                neutral.contrast = 1.0
                neutral.brightness = 0.0
                neutral.sharpness = 0.0
                return CasioImageRenderer.render(image: image, transform: neutral, pixelScale: max(1, pixelScale))
            }
            : nil

        return ZStack {
            Color.white
            if let preview {
                Image(decorative: preview, scale: CGFloat(pixelScale), orientation: .up)
                    .interpolation(simulateLCD ? .none : .high)
                    .resizable()
            } else {
                Text(L10n.t("No Image", "Nessuna immagine"))
                    .foregroundColor(.gray)
            }

            // Before / After split overlay (left = unquantized original, right = RGB565 calculator output)
            if state.showBeforeAfter, let beforeImage {
                let splitX = lcdWidth * CGFloat(state.splitPosition)
                Image(decorative: beforeImage, scale: CGFloat(max(1, pixelScale)), orientation: .up)
                    .interpolation(.high)
                    .resizable()
                    .frame(width: lcdWidth, height: lcdImageHeight)
                    .mask(alignment: .leading) {
                        Rectangle().frame(width: max(0, splitX), height: lcdImageHeight)
                    }
                    .allowsHitTesting(false)

                Rectangle()
                    .fill(Color.orange)
                    .frame(width: 2, height: lcdImageHeight)
                    .position(x: splitX, y: lcdImageHeight / 2)
                    .allowsHitTesting(false)

                Circle()
                    .fill(Color.orange)
                    .frame(width: 16, height: 16)
                    .overlay(Circle().stroke(Color.white, lineWidth: 1.5))
                    .position(x: splitX, y: lcdImageHeight / 2)
                    .gesture(
                        DragGesture()
                            .onChanged { value in
                                state.splitPosition = max(0.05, min(0.95, Double(value.location.x / lcdWidth)))
                            }
                    )
            }

            if state.showAxes {
                calcAxesOverlay
            }

            if simulateLCD && state.showPixelGrid {
                pixelGridOverlay
            }
        }
        .frame(width: lcdWidth, height: lcdImageHeight)
        .clipped()
        .contentShape(Rectangle())
        .gesture(
            DragGesture()
                .onChanged { value in
                    state.stopSlideshow()
                    vm.panFrame(translation: value.translation, pointsPerPixel: pointsPerPixel)
                }
                .onEnded { _ in vm.dragBaseOffset = nil },
            including: vm.hasPDFPreview ? .all : .none
        )
    }

    private var lcdStatusBar: some View {
        let s = pointsPerPixel
        return HStack(spacing: 6 * s) {
            Text("Picture Plot")
                .font(.system(size: 10 * s, weight: .bold, design: .monospaced))
                .foregroundColor(.black)
            Spacer()
            Text("Deg")
                .font(.system(size: 9 * s, weight: .medium, design: .monospaced))
                .foregroundColor(Color(white: 0.25))
            Text("Real")
                .font(.system(size: 9 * s, weight: .medium, design: .monospaced))
                .foregroundColor(Color(white: 0.25))
            // Mini battery icon
            RoundedRectangle(cornerRadius: 1)
                .stroke(Color.black, lineWidth: 1)
                .frame(width: 12 * s, height: 7 * s)
                .overlay(
                    Rectangle()
                        .fill(Color.green.opacity(0.85))
                        .padding(1)
                )
        }
        .padding(.horizontal, 6 * s)
        .frame(width: lcdWidth, height: statusBarHeight)
        .background(
            LinearGradient(
                colors: [Color(red: 0.90, green: 0.93, blue: 0.98), Color(red: 0.78, green: 0.84, blue: 0.94)],
                startPoint: .top,
                endPoint: .bottom
            )
        )
    }

    private var lcdSoftKeyBar: some View {
        let s = pointsPerPixel
        let labels = ["FILE", "PLOT", "TRACE", "ZOOM", "V-WIN", "OPTN"]
        return HStack(spacing: 2 * s) {
            ForEach(labels, id: \.self) { label in
                Text(label)
                    .font(.system(size: 8.5 * s, weight: .bold, design: .monospaced))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(red: 0.10, green: 0.22, blue: 0.45))
                    .cornerRadius(2)
            }
        }
        .padding(.horizontal, 2 * s)
        .padding(.vertical, 2 * s)
        .frame(width: lcdWidth, height: softKeyHeight)
        .background(Color(white: 0.88))
    }

    private var calcAxesOverlay: some View {
        let vw = vm.effectiveViewWindow
        let s = pointsPerPixel
        return Canvas { context, size in
            let originX = size.width / 2.0 + CGFloat(vm.axisState.originOffsetX) * s
            let originY = size.height / 2.0 + CGFloat(vm.axisState.originOffsetY) * s
            var xPath = Path()
            xPath.move(to: CGPoint(x: 0, y: originY))
            xPath.addLine(to: CGPoint(x: size.width, y: originY))
            var yPath = Path()
            yPath.move(to: CGPoint(x: originX, y: 0))
            yPath.addLine(to: CGPoint(x: originX, y: size.height))
            context.stroke(xPath, with: .color(.black.opacity(0.85)), lineWidth: 1.0)
            context.stroke(yPath, with: .color(.black.opacity(0.85)), lineWidth: 1.0)

            let xs = vw.xScale
            if xs > 0 && (vw.xMax - vw.xMin) / xs <= 80 {
                var t = ceil(vw.xMin / xs) * xs
                while t <= vw.xMax {
                    let px = CGFloat((t - vw.xMin) / (vw.xMax - vw.xMin)) * size.width
                    var tick = Path()
                    tick.move(to: CGPoint(x: px, y: originY - 2 * s))
                    tick.addLine(to: CGPoint(x: px, y: originY + 2 * s))
                    context.stroke(tick, with: .color(.black), lineWidth: 1.0)
                    t += xs
                }
            }
            let ys = vw.yScale
            if ys > 0 && (vw.yMax - vw.yMin) / ys <= 80 {
                var t = ceil(vw.yMin / ys) * ys
                while t <= vw.yMax {
                    let py = CGFloat(1.0 - (t - vw.yMin) / (vw.yMax - vw.yMin)) * size.height
                    var tick = Path()
                    tick.move(to: CGPoint(x: originX - 2 * s, y: py))
                    tick.addLine(to: CGPoint(x: originX + 2 * s, y: py))
                    context.stroke(tick, with: .color(.black), lineWidth: 1.0)
                    t += ys
                }
            }
        }
        .allowsHitTesting(false)
    }

    private var pixelGridOverlay: some View {
        let s = pointsPerPixel
        return Canvas { context, size in
            guard state.scaleFactor >= 2 else { return }
            var path = Path()
            var x: CGFloat = 0
            while x <= size.width {
                path.move(to: CGPoint(x: x, y: 0))
                path.addLine(to: CGPoint(x: x, y: size.height))
                x += s
            }
            var y: CGFloat = 0
            while y <= size.height {
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: size.width, y: y))
                y += s
            }
            context.stroke(path, with: .color(Color.black.opacity(0.14)), lineWidth: 0.4)
        }
        .allowsHitTesting(false)
    }
}
