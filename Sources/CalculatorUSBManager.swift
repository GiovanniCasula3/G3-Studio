import AppKit
import Foundation
import SwiftUI

public struct MountedCalculatorVolume: Identifiable, Equatable, Sendable {
    public let url: URL
    public let name: String
    public let isLikelyCasio: Bool
    public let availableBytes: Int64?

    public var id: String { url.path }

    public var freeSpaceText: String {
        guard let bytes = availableBytes, bytes >= 0 else { return "" }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    public var displayBadge: String {
        isLikelyCasio ? "fx-CG" : "USB"
    }
}

@MainActor
public final class CalculatorUSBManager: ObservableObject {
    @Published public private(set) var volumes: [MountedCalculatorVolume] = []
    @Published public var selectedVolumeURL: URL?
    @Published public var subfolderName: String = ""
    @Published public var ejectAfterCopy: Bool = true
    @Published public var exportStatusMessage: String?

    private var mountObserver: NSObjectProtocol?
    private var unmountObserver: NSObjectProtocol?

    public init() {
        refreshVolumes()
        let nc = NSWorkspace.shared.notificationCenter
        mountObserver = nc.addObserver(forName: NSWorkspace.didMountNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.refreshVolumes() }
        }
        unmountObserver = nc.addObserver(forName: NSWorkspace.didUnmountNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.refreshVolumes() }
        }
    }

    deinit {
        let nc = NSWorkspace.shared.notificationCenter
        if let mountObserver { nc.removeObserver(mountObserver) }
        if let unmountObserver { nc.removeObserver(unmountObserver) }
    }

    public var preferredCasioVolume: MountedCalculatorVolume? {
        volumes.first(where: \.isLikelyCasio) ?? volumes.first
    }

    public func refreshVolumes() {
        let keys: [URLResourceKey] = [
            .volumeNameKey,
            .volumeIsRemovableKey,
            .volumeIsEjectableKey,
            .volumeIsInternalKey,
            .volumeAvailableCapacityKey
        ]
        guard let urls = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: keys,
            options: [.skipHiddenVolumes]
        ) else {
            volumes = []
            selectedVolumeURL = nil
            return
        }

        let fm = FileManager.default
        var found: [MountedCalculatorVolume] = []

        for url in urls {
            guard url.path != "/" else { continue }
            guard let vals = try? url.resourceValues(forKeys: Set(keys)) else { continue }

            let isInternal = vals.volumeIsInternal ?? true
            let isRemovable = vals.volumeIsRemovable ?? false
            let isEjectable = vals.volumeIsEjectable ?? false
            let name = vals.volumeName ?? url.lastPathComponent
            let lower = name.lowercased()

            let hasMainMem = fm.fileExists(atPath: url.appendingPathComponent("@MainMem").path)
            let matchesName = lower.contains("fx-cg") || lower.contains("fxcg") || lower.contains("casio") || lower.contains("prizm")
            let isLikelyCasio = hasMainMem || matchesName

            // Include Casio volumes always, plus removable/ejectable external USB drives.
            guard isLikelyCasio || isRemovable || isEjectable || !isInternal else { continue }

            let freeBytes: Int64? = vals.volumeAvailableCapacity.map { Int64($0) }
            found.append(MountedCalculatorVolume(
                url: url,
                name: name,
                isLikelyCasio: isLikelyCasio,
                availableBytes: freeBytes
            ))
        }

        found.sort { lhs, rhs in
            if lhs.isLikelyCasio != rhs.isLikelyCasio { return lhs.isLikelyCasio && !rhs.isLikelyCasio }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }

        volumes = found
        if let selected = selectedVolumeURL, found.contains(where: { $0.url == selected }) {
            return
        }
        selectedVolumeURL = found.first?.url
    }

    public func destinationURL(for volume: MountedCalculatorVolume, fileName: String) -> URL {
        let trimmed = subfolderName
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/\\"))
        if trimmed.isEmpty {
            return volume.url.appendingPathComponent(fileName)
        }
        return volume.url.appendingPathComponent(trimmed, isDirectory: true).appendingPathComponent(fileName)
    }

    public func eject(volume: MountedCalculatorVolume) -> Bool {
        do {
            try NSWorkspace.shared.unmountAndEjectDevice(at: volume.url)
            refreshVolumes()
            return true
        } catch {
            exportStatusMessage = error.localizedDescription
            return false
        }
    }
}

public struct SendToCalculatorSheet: View {
    @ObservedObject var vm: EditorViewModel
    @ObservedObject var usb: CalculatorUSBManager
    @Environment(\.dismiss) private var dismiss

    public init(vm: EditorViewModel, usb: CalculatorUSBManager) {
        self.vm = vm
        self.usb = usb
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "cable.connector")
                    .font(.title2)
                    .foregroundColor(.accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.t("Send to Calculator (USB)", "Invia alla calcolatrice (USB)"))
                        .font(.headline)
                    Text(L10n.t(
                        "Connect your fx-CG calculator via USB and select Storage mode (F1).",
                        "Collega la calcolatrice fx-CG via USB e seleziona modalità Storage (F1)."
                    ))
                    .font(.caption)
                    .foregroundColor(.secondary)
                }
                Spacer()
                Button {
                    usb.refreshVolumes()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help(L10n.t("Refresh USB volumes", "Aggiorna volumi USB"))
            }

            if usb.volumes.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "externaldrive.badge.questionmark")
                        .font(.system(size: 32, weight: .light))
                        .foregroundColor(.secondary)
                    Text(L10n.t("No USB calculator volume detected", "Nessun volume USB rilevato"))
                        .font(.subheadline.weight(.medium))
                    Text(L10n.t(
                        "Once connected in USB Flash mode, the drive will appear here automatically.",
                        "Appena collegata in modalità USB Flash, la memoria apparirà qui automaticamente."
                    ))
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
                .background(Color.secondary.opacity(0.08))
                .cornerRadius(10)
            } else {
                List(usb.volumes) { vol in
                    Button {
                        usb.selectedVolumeURL = vol.url
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: vol.isLikelyCasio ? "candybarphone" : "externaldrive.fill")
                                .foregroundColor(vol.isLikelyCasio ? .accentColor : .secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(vol.name).font(.body.weight(.medium))
                                    Text(vol.displayBadge)
                                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                                        .foregroundColor(.white)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1)
                                        .background(vol.isLikelyCasio ? Color.accentColor : Color.gray)
                                        .cornerRadius(3)
                                }
                                if !vol.freeSpaceText.isEmpty {
                                    Text("\(L10n.t("Free:", "Libero:")) \(vol.freeSpaceText)")
                                        .font(.caption2)
                                        .foregroundColor(.secondary)
                                }
                            }
                            Spacer()
                            if usb.selectedVolumeURL == vol.url {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundColor(.accentColor)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .frame(height: 120)
                .listStyle(.inset(alternatesRowBackgrounds: true))
                .cornerRadius(8)
            }

            GroupBox(L10n.t("Destination on calculator", "Destinazione sulla calcolatrice")) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(L10n.t("File:", "File:"))
                            .frame(width: 72, alignment: .leading)
                        Text(vm.defaultOutputURL()?.lastPathComponent ?? "picture.\(vm.outputExtension)")
                            .font(.system(.body, design: .monospaced))
                    }
                    HStack {
                        Text(L10n.t("Folder:", "Cartella:"))
                            .frame(width: 72, alignment: .leading)
                        TextField(L10n.t("Root (or e.g. PICT)", "Root (es. PICT)"), text: $usb.subfolderName)
                            .textFieldStyle(.roundedBorder)
                    }
                    Toggle(
                        L10n.t("Safely eject calculator after saving", "Espelli in sicurezza dopo il salvataggio"),
                        isOn: $usb.ejectAfterCopy
                    )
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(6)
            }

            if let msg = usb.exportStatusMessage {
                Text(msg)
                    .font(.caption)
                    .foregroundColor(.red)
            }

            if let selected = usb.volumes.first(where: { $0.url == usb.selectedVolumeURL }),
               let free = selected.availableBytes, free > 0,
               let est = vm.calculatorPreviewState.estimatedSizeBytes {
                let ratio = min(1.0, Double(est) / Double(free))
                let estText = ByteCountFormatter.string(fromByteCount: Int64(est), countStyle: .file)
                let freeText = ByteCountFormatter.string(fromByteCount: free, countStyle: .file)
                VStack(alignment: .leading, spacing: 3) {
                    ProgressView(value: max(0.01, ratio))
                        .tint(ratio > 0.8 ? .red : (ratio > 0.4 ? .orange : .green))
                    Text("\(L10n.t("Estimated size:", "Peso stimato:")) \(estText) / \(L10n.t("Free:", "Libero:")) \(freeText)")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }

            HStack {
                Button(L10n.cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button {
                    if let selected = usb.volumes.first(where: { $0.url == usb.selectedVolumeURL }) {
                        usb.exportStatusMessage = nil
                        vm.sendConvertedFile(to: selected) {
                            dismiss()
                        }
                    }
                } label: {
                    Label(L10n.t("Send Now", "Invia ora"), systemImage: "paperplane.fill")
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(!vm.canConvert || usb.selectedVolumeURL == nil || vm.isConverting)
            }
        }
        .padding(20)
        .frame(width: 440)
        .onAppear {
            usb.exportStatusMessage = nil
            usb.refreshVolumes()
            vm.calculatorPreviewState.computeEstimatedSize(vm: vm)
        }
    }
}
