import CoreGraphics
import Foundation
import SwiftUI

@MainActor
public final class TextNoteSheetState: ObservableObject {
    @Published public var options = TextNoteOptions()
    @Published public var previewPage: Int = 0
    @Published public var slides: [CGImage] = []

    public init() {
        options.title = L10n.t("Formula Sheet", "Formulario")
        options.body = "∫ xⁿ dx = xⁿ⁺¹/(n+1) + C\n∑ k = n(n+1)/2\ne^(iπ) + 1 = 0"
        regenerate()
    }

    public func regenerate() {
        slides = TextNoteGenerator.renderSlides(options: options)
        previewPage = max(0, min(max(0, slides.count - 1), previewPage))
    }

    public func insertSymbol(_ sym: String) {
        options.body.append(sym)
        regenerate()
    }
}

public struct TextNoteGeneratorSheet: View {
    @ObservedObject var vm: EditorViewModel
    @ObservedObject var state: TextNoteSheetState
    @Environment(\.dismiss) private var dismiss

    public init(vm: EditorViewModel, state: TextNoteSheetState) {
        self.vm = vm
        self.state = state
    }

    public var body: some View {
        VStack(spacing: 14) {
            HStack {
                Image(systemName: "text.badge.plus")
                    .font(.title2)
                    .foregroundColor(.accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.textNoteGenerator)
                        .font(.headline)
                    Text(L10n.t(
                        "Type notes or formulas and paginate automatically into 384×192 calculator slides.",
                        "Scrivi appunti o formule con paginazione automatica in slide 384×192 per calcolatrice."
                    ))
                    .font(.caption)
                    .foregroundColor(.secondary)
                }
                Spacer()
                Text("\(state.slides.count) \(L10n.t("slide(s)", "slide"))")
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundColor(.accentColor)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color.accentColor.opacity(0.14))
                    .cornerRadius(6)
            }

            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    TextField(L10n.t("Title (optional)", "Titolo (opzionale)"), text: $state.options.title)
                        .textFieldStyle(.roundedBorder)
                        .onChange(of: state.options.title) { _, _ in state.regenerate() }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 4) {
                            ForEach(TextNoteGenerator.mathSymbols, id: \.self) { sym in
                                Button(sym) { state.insertSymbol(sym) }
                                    .buttonStyle(.bordered)
                                    .controlSize(.mini)
                            }
                        }
                    }

                    TextEditor(text: $state.options.body)
                        .font(.system(size: 13, design: state.options.isMonospaced ? .monospaced : .default))
                        .frame(minHeight: 160)
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.3)))
                        .onChange(of: state.options.body) { _, _ in state.regenerate() }

                    HStack(spacing: 12) {
                        HStack(spacing: 6) {
                            Text(L10n.t("Size:", "Dim:"))
                                .font(.caption)
                                .foregroundColor(.secondary)
                            Slider(value: $state.options.fontSize, in: 16...40, step: 2)
                                .frame(width: 95)
                                .onChange(of: state.options.fontSize) { _, _ in state.regenerate() }
                        }
                        Toggle(L10n.t("Bold", "Grassetto"), isOn: $state.options.isBold)
                            .onChange(of: state.options.isBold) { _, _ in state.regenerate() }
                        Toggle(L10n.t("Mono", "Mono"), isOn: $state.options.isMonospaced)
                            .onChange(of: state.options.isMonospaced) { _, _ in state.regenerate() }
                        Toggle(L10n.t("Dark", "Scuro"), isOn: $state.options.isDarkTheme)
                            .onChange(of: state.options.isDarkTheme) { _, _ in state.regenerate() }
                    }
                    .font(.caption)
                }
                .frame(width: 340)

                VStack(spacing: 8) {
                    Text(L10n.t("RGB565 Preview (384×192)", "Anteprima RGB565 (384×192)"))
                        .font(.caption)
                        .foregroundColor(.secondary)

                    ZStack {
                        Color.black
                        if state.slides.indices.contains(state.previewPage),
                           let rgb = G3FormatEncoder.makeRGB565PreviewImage(from: state.slides[state.previewPage]) {
                            Image(decorative: rgb, scale: 1.0, orientation: .up)
                                .interpolation(.none)
                                .resizable()
                                .frame(width: 384, height: 192)
                        }
                    }
                    .frame(width: 384, height: 192)
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.accentColor.opacity(0.6), lineWidth: 1.5))

                    if state.slides.count > 1 {
                        HStack(spacing: 12) {
                            Button { state.previewPage = max(0, state.previewPage - 1) } label: {
                                Image(systemName: "chevron.left")
                            }
                            .disabled(state.previewPage <= 0)
                            Text("\(state.previewPage + 1) / \(state.slides.count)")
                                .font(.system(size: 12, design: .monospaced))
                            Button { state.previewPage = min(state.slides.count - 1, state.previewPage + 1) } label: {
                                Image(systemName: "chevron.right")
                            }
                            .disabled(state.previewPage >= state.slides.count - 1)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    Spacer()
                }
            }

            HStack {
                Button(L10n.cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button {
                    vm.loadGeneratedTextSlides(state.slides, title: state.options.title)
                    dismiss()
                } label: {
                    Label(L10n.t("Load into Deck", "Carica nel deck"), systemImage: "square.grid.2x2")
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(state.slides.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 780)
        .onAppear { state.regenerate() }
    }
}
