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
    @Published public var showPicturePlotUI: Bool = true
    @Published public var showPixelGrid: Bool = false
    @Published public var showAxes: Bool = false
    @Published public var scaleFactor: Double = 1.5 // 1.0x (384px), 1.5x (576px), 2.0x (768px)
    @Published public var isPlayingSlideshow: Bool = false
    @Published public var estimatedSizeBytes: Int?
    @Published public var isCalculatingSize: Bool = false
    private var slideshowTimer: Timer?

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

    public func computeEstimatedSize(vm: EditorViewModel) {
        guard !vm.sourceImages.isEmpty else {
            estimatedSizeBytes = nil
            return
        }
        let images = vm.sourceImages
        let xform = vm.transform
        let isG3 = {
            if case .g3Preview = vm.mode { return true }
            return false
        }()
        let vw = vm.effectiveViewWindow
        let st = vm.preferences.startTime
        let step = vm.preferences.stepTime
        isCalculatingSize = true
        estimatedSizeBytes = nil

        Task.detached(priority: .utility) {
            var rendered: [CGImage] = []
            for img in images {
                let finalXform = isG3 ? .identity : xform
                if let r = CasioImageRenderer.render(image: img, transform: finalXform, pixelScale: 1) {
                    rendered.append(r)
                }
            }
            let size: Int?
            if rendered.count == 1 {
                size = try? G3FormatEncoder.encodeG3P(image: rendered[0], viewWindow: vw, ditherMode: isG3 ? .none : xform.dither).count
            } else if rendered.count >= 2 && rendered.count <= 30 {
                size = try? G3FormatEncoder.encodeG3B(images: rendered, viewWindow: vw, startTime: st, stepTime: step, ditherMode: isG3 ? .none : xform.dither).count
            } else {
                size = nil
            }
            await MainActor.run {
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

    public init(vm: EditorViewModel, state: CalculatorPreviewState) {
        self.vm = vm
        self.state = state
    }

    private var isG3Preview: Bool {
        if case .g3Preview = vm.mode { return true }
        return false
    }

    private var lcdWidth: CGFloat { 384.0 * CGFloat(state.scaleFactor) }
    private var lcdImageHeight: CGFloat { 192.0 * CGFloat(state.scaleFactor) }
    private var statusBarHeight: CGFloat { state.showPicturePlotUI ? 24.0 * CGFloat(state.scaleFactor) : 0 }
    private var softKeyHeight: CGFloat { state.showPicturePlotUI ? 22.0 * CGFloat(state.scaleFactor) : 0 }

    public var body: some View {
        VStack(spacing: 16) {
            // Header
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.t("Calculator LCD Preview", "Anteprima Display Calcolatrice"))
                        .font(.headline)
                    Text(L10n.t(
                        "Exact 16-bit RGB565 quantization (384×192 px) as displayed on CASIO fx-CG calculators",
                        "Quantizzazione reale RGB565 a 16 bit (384×192 px) come apparirà su CASIO fx-CG"
                    ))
                    .font(.caption)
                    .foregroundColor(.secondary)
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

            // Realistic Calculator Bezel
            calculatorShell
                .padding(.vertical, 4)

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
                        .onChange(of: vm.transform.enhancement) { _, _ in
                            state.computeEstimatedSize(vm: vm)
                        }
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
                        .onChange(of: vm.transform.dither) { _, _ in
                            state.computeEstimatedSize(vm: vm)
                        }
                    }
                }
            }

            // Display options bar
            HStack(spacing: 16) {
                Picker("", selection: $state.model) {
                    ForEach(CalculatorModelStyle.allCases) { style in
                        Text(style.rawValue).tag(style)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 170)

                Picker("", selection: $state.scaleFactor) {
                    Text("1×").tag(1.0)
                    Text("1.5×").tag(1.5)
                    Text("2×").tag(2.0)
                }
                .pickerStyle(.segmented)
                .frame(width: 120)

                Toggle(L10n.t("Picture Plot UI", "UI Picture Plot"), isOn: $state.showPicturePlotUI)
                Toggle(L10n.t("Axes", "Assi"), isOn: $state.showAxes)
                Toggle(L10n.t("LCD Grid", "Griglia LCD"), isOn: $state.showPixelGrid)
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
            state.showAxes = vm.axisState.isVisible
            state.computeEstimatedSize(vm: vm)
        }
        .onDisappear {
            state.stopSlideshow()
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

                // Exact 384×192 RGB565 quantized image
                ZStack {
                    Color.white
                    if let src = vm.currentSourceImage,
                       let rendered = CasioImageRenderer.render(
                           image: src,
                           transform: isG3Preview ? .identity : vm.transform,
                           pixelScale: 1
                       ),
                       let rgb565 = G3FormatEncoder.makeRGB565PreviewImage(
                           from: rendered,
                           ditherMode: isG3Preview ? .none : vm.transform.dither
                       ) {
                        Image(decorative: rgb565, scale: 1.0, orientation: .up)
                            .interpolation(.none)
                            .resizable()
                            .frame(width: lcdWidth, height: lcdImageHeight)
                    } else {
                        Text(L10n.t("No Image", "Nessuna immagine"))
                            .foregroundColor(.gray)
                    }

                    if state.showAxes {
                        calcAxesOverlay
                    }

                    if state.showPixelGrid {
                        pixelGridOverlay
                    }
                }
                .frame(width: lcdWidth, height: lcdImageHeight)
                .clipped()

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

    private var lcdStatusBar: some View {
        let s = CGFloat(state.scaleFactor)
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
        let s = CGFloat(state.scaleFactor)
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
        let s = CGFloat(state.scaleFactor)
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
        let s = CGFloat(state.scaleFactor)
        return Canvas { context, size in
            guard s >= 1.5 else { return }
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
