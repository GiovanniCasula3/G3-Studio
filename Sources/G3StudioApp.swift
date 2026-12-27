import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    var onOpenURLs: (([URL]) -> Void)?

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func application(_ sender: NSApplication, open urls: [URL]) {
        onOpenURLs?(urls)
    }
}

@main
struct G3StudioApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var vm = EditorViewModel()

    var body: some Scene {
        WindowGroup(vm.windowTitle) {
            MainContentView(vm: vm)
                .preferredColorScheme(.dark)
                .onAppear {
                    appDelegate.onOpenURLs = { urls in
                        Task { @MainActor in
                            vm.loadURLs(urls, fromDrop: false)
                        }
                    }
                }
        }
        .windowResizability(.contentMinSize)
        .defaultSize(width: 960, height: 680)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button(L10n.about) {
                    vm.isShowingAboutSheet = true
                }
            }
            CommandGroup(replacing: .appSettings) {
                Button(L10n.preferences) {
                    vm.isShowingPreferencesSheet = true
                }
                .keyboardShortcut(",", modifiers: .command)
            }
            CommandGroup(replacing: .newItem) {
                Button(L10n.open) {
                    vm.openPanel()
                }
                .keyboardShortcut("o", modifiers: .command)

                Button(L10n.importPDF) {
                    vm.openPDFPanel()
                }
                .keyboardShortcut("i", modifiers: [.command, .shift])

                Button(L10n.batchConvert) {
                    vm.isShowingBatchSheet = true
                }
                .keyboardShortcut("b", modifiers: [.command, .shift])

                Divider()

                Button(L10n.openProject) {
                    vm.openProjectPanel()
                }

                Button(L10n.saveProject) {
                    vm.saveProjectPanel()
                }
                .keyboardShortcut("s", modifiers: [.command, .option])
                .disabled(vm.sourceImages.isEmpty)

                Menu(L10n.t("Open Recent", "Apri recenti")) {
                    if vm.recentFiles.isEmpty {
                        Text(L10n.t("No Recent Files", "Nessun file recente"))
                    } else {
                        ForEach(vm.recentFiles, id: \.self) { url in
                            Button(url.lastPathComponent) {
                                vm.loadURLs([url], fromDrop: false)
                            }
                        }
                        Divider()
                        Button(L10n.t("Clear Menu", "Cancella menu")) {
                            vm.clearRecentFiles()
                        }
                    }
                }

                Divider()

                Button(L10n.save) {
                    vm.performDefaultConvert()
                }
                .keyboardShortcut("s", modifiers: .command)
                .disabled(!vm.canConvert)

                Button(L10n.saveAs) {
                    vm.performSaveAs()
                }
                .keyboardShortcut("s", modifiers: [.command, .shift])
                .disabled(!vm.canConvert)

                Button(L10n.exportPNG) {
                    vm.exportPNGPanel()
                }
                .keyboardShortcut("p", modifiers: [.command, .shift])
                .disabled(vm.currentSourceImage == nil)
            }

            CommandGroup(replacing: .undoRedo) {
                Button(L10n.undo) { vm.undo() }
                    .keyboardShortcut("z", modifiers: .command)
                    .disabled(!vm.canUndo)

                Button(L10n.redo) { vm.redo() }
                    .keyboardShortcut("z", modifiers: [.command, .shift])
                    .disabled(!vm.canRedo)

                Divider()

                Button(L10n.copyPreview) { vm.copyCalculatorPreviewToClipboard() }
                    .keyboardShortcut("c", modifiers: .command)
                    .disabled(vm.currentSourceImage == nil)

                Button(L10n.pasteImage) { vm.pasteImageFromClipboard() }
                    .keyboardShortcut("v", modifiers: .command)

                Divider()

                Button(L10n.rotateCW) { vm.rotate90Clockwise() }
                    .keyboardShortcut("r", modifiers: .command)
                    .disabled(vm.currentSourceImage == nil)

                Button(L10n.rotateCCW) { vm.rotate90CounterClockwise() }
                    .keyboardShortcut("r", modifiers: [.command, .shift])
                    .disabled(vm.currentSourceImage == nil)

                Button(L10n.rotateSpecified) { vm.isShowingRotateSheet = true }
                    .disabled(vm.currentSourceImage == nil)

                Divider()

                Button(L10n.flipH) { vm.flipHorizontally() }
                    .disabled(vm.currentSourceImage == nil)

                Button(L10n.flipV) { vm.flipVertically() }
                    .disabled(vm.currentSourceImage == nil)

                Button(L10n.invertColors) {
                    vm.pushUndoSnapshot()
                    vm.transform.invertColors.toggle()
                }
                .disabled(vm.currentSourceImage == nil)
            }

            CommandMenu(L10n.view) {
                Button(L10n.calculatorPreview) {
                    vm.isShowingCalculatorPreview = true
                }
                .keyboardShortcut("p", modifiers: .command)
                .disabled(vm.currentSourceImage == nil)

                Button(L10n.t("Toggle Inline RGB565 Preview", "Attiva/disattiva anteprima RGB565 sul canvas")) {
                    vm.isShowingRGB565Inline.toggle()
                }
                .disabled(vm.currentSourceImage == nil)

                Divider()

                Button(vm.axisState.isVisible ? L10n.hideAxes : L10n.showAxes) {
                    vm.toggleAxes()
                }
                .disabled(vm.currentSourceImage == nil)

                Button(L10n.showViewWindow) {
                    vm.isShowingViewWindowSheet = true
                }
                .disabled(vm.currentSourceImage == nil)

                Divider()

                Button(L10n.adjustWidth) { vm.adjustToWidth() }
                    .disabled(vm.currentSourceImage == nil)

                Button(L10n.adjustHeight) { vm.adjustToHeight() }
                    .disabled(vm.currentSourceImage == nil)

                Button(L10n.zoomIn) { vm.zoomBy(factor: 1.2) }
                    .keyboardShortcut("+", modifiers: .command)
                    .disabled(vm.currentSourceImage == nil)

                Button(L10n.zoomOut) { vm.zoomBy(factor: 1.0 / 1.2) }
                    .keyboardShortcut("-", modifiers: .command)
                    .disabled(vm.currentSourceImage == nil)

                Divider()

                Button(L10n.resetEdits) { vm.resetAdjustments() }
                    .disabled(!vm.canResetAdjustments)
            }

            CommandMenu(L10n.tools) {
                Button(L10n.convert) { vm.performDefaultConvert() }
                    .keyboardShortcut("e", modifiers: .command)
                    .disabled(!vm.canConvert)

                Button(L10n.sendToCalculator) { vm.isShowingSendToCalculatorSheet = true }
                    .keyboardShortcut("e", modifiers: [.command, .shift])
                    .disabled(!vm.canConvert)

                Divider()

                Button(L10n.addImages) { vm.appendImagesPanel() }
                    .disabled(vm.sourceImages.count >= 30)

                Button(L10n.textNoteGenerator) { vm.isShowingTextNoteSheet = true }
                    .keyboardShortcut("t", modifiers: [.command, .shift])

                Button(L10n.applyToAllFrames) { vm.applyCurrentFramingToAll() }
                    .disabled(vm.sourceImages.count <= 1)

                if case .movie = vm.mode {
                    Divider()
                    Button(L10n.t("Set extraction start time", "Imposta inizio estrazione")) {
                        vm.setStartToCurrentTime()
                    }
                    Button(L10n.t("Set extraction end time", "Imposta fine estrazione")) {
                        vm.setEndToCurrentTime()
                    }
                }
            }
        }
    }
}
