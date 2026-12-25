import AppKit
import SwiftUI
import SonyKit

/// Multipoint: the devices the headset knows, which one has playback, and switching or fixing it.
struct DevicesCard: View {
    @Environment(HeadphonesStore.self) private var store
    @Environment(\.appearsActive) private var appearsActive

    static func isVisible(_ store: HeadphonesStore) -> Bool {
        store.protocolVersion == .v2 && (!store.multipointLoaded || store.multipoint.devices != nil || store.multipoint.playbackPinned != nil)
    }

    var body: some View {
        let state = store.multipoint
        GlassCard {
            CardHeader(title: "Devices", symbol: "laptopcomputer.and.iphone") {
                if !store.multipointLoaded || store.refreshingMultipoint || store.multipointBusy {
                    ProgressView().controlSize(.small)
                } else {
                    Button(action: store.refreshMultipoint) {
                        Image(systemName: "arrow.clockwise").font(.system(size: 12, weight: .semibold))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("Read the device list again")
                }
            }

            if !store.multipointLoaded {
                Text("Reading devices from the headphones…")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            } else {
                if let pinned = state.playbackPinned {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Playback").font(.system(size: 13, weight: .medium))
                            Text(pinned ? "Fixed to one device" : "Follows whichever device plays")
                                .font(.system(size: 11)).foregroundStyle(.secondary)
                        }
                        Spacer()
                        PillButton(pinned ? "Unfix" : "Fix") { store.setPlaybackPinned(!pinned) }
                            .disabled(store.multipointBusy)
                    }
                }
                if let devices = state.devices {
                    let connected = devices.filter(\.isConnected).sorted { $0.slot < $1.slot }
                    let paired = devices.filter { !$0.isConnected }
                    if !connected.isEmpty { section("Connected", connected) }
                    if !paired.isEmpty { section("Paired", paired) }
                } else {
                    Text("These headphones didn't send a device list.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Divider().opacity(0.5)
                HStack {
                    Text(store.multipointBusy ? "Sending…" : "Switching and fixing are experimental")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                    Spacer()
                    Button("Copy Diagnostics") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(store.diagnosticsReport, forType: .string)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(store.mode.accent)
                }
            }
        }
    }

    private func section(_ title: String, _ devices: [PairedDevice]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title.uppercased())
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.8)
                .foregroundStyle(.tertiary)
            ForEach(devices) { row($0) }
        }
    }

    private func row(_ device: PairedDevice) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol(device))
                .font(.system(size: 15))
                .frame(width: 30, height: 30)
                .background(Circle().fill(.primary.opacity(device.isConnected ? 0.1 : 0.04)))
                .foregroundStyle(device.isConnected ? .primary : .secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(device.displayName)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(device.isConnected ? .primary : .secondary)
                    .lineLimit(1)
                if store.isThisMac(device) {
                    Text("This Mac").font(.system(size: 11)).foregroundStyle(store.mode.accent)
                }
            }
            Spacer()
            if device.playback {
                if store.multipoint.playbackPinned == true {
                    Image(systemName: "lock.fill").font(.system(size: 10)).foregroundStyle(store.mode.accent)
                }
                Image(systemName: "speaker.wave.2.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(store.mode.accent)
                    .symbolEffect(.variableColor.iterative, options: .repeat(.periodic(delay: 2)), isActive: appearsActive)
            }
            if device.isConnected, store.multipoint.canSwitchPlayback {
                Menu {
                    Button("Play Here and Fix") { store.switchPlayback(to: device, fix: true) }
                    if !device.playback {
                        Button("Play Here") { store.switchPlayback(to: device, fix: false) }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
                .disabled(store.multipointBusy)
            }
        }
    }

    private func symbol(_ device: PairedDevice) -> String {
        if store.isThisMac(device) { return "laptopcomputer" }
        switch device.kind {
        case .computer: return "desktopcomputer"
        case .phone: return device.name.localizedCaseInsensitiveContains("ipad") ? "ipad" : "iphone"
        case .other: return device.name.localizedCaseInsensitiveContains("ipad") ? "ipad" : "dot.radiowaves.left.and.right"
        }
    }
}
