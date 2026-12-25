import AppKit
import SwiftUI
import SonyKit

/// The menu-bar panel: the everyday controls without opening the window.
struct QuickControlsView: View {
    @Environment(HeadphonesStore.self) private var store
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if store.isConnected {
                connected
            } else {
                disconnected
            }
            Divider().opacity(0.6)
            footer
        }
        .padding(16)
        .frame(width: 320)
        .tint(store.mode.accent)
        .background {
            Backdrop(mode: store.isConnected ? store.mode : .off)
                .opacity(0.55)
        }
        .animation(.snappy, value: store.mode)
        .onAppear { store.setQuickControlsVisible(true) }
        .onDisappear { store.setQuickControlsVisible(false) }
    }

    @ViewBuilder private var connected: some View {
        HStack(alignment: .top, spacing: 12) {
            ProductImage(deviceName: store.deviceName, finish: store.finish, size: 52)
            VStack(alignment: .leading, spacing: 6) {
                Text(store.deviceName)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .lineLimit(1)
                StatusChips(compact: true)
            }
            .layoutPriority(1)
            Spacer(minLength: 0)
            PanelPowerButton()
        }

        ModeSwitcher(compact: true)

        if store.mode == .ambient {
            HStack(spacing: 10) {
                LevelSlider()
                Text("\(store.level)")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .frame(width: 22, alignment: .trailing)
            }
            if store.focusOnVoiceAvailable {
                SettingToggle(title: "Focus on Voice", subtitle: "Let voices through", isOn: store.focusOnVoice) {
                    store.setFocusOnVoice($0)
                }
            }
        }

        if store.equalizer != nil || store.multipoint.canSwitchPlayback {
            GlassCard(spacing: 12, padding: 14) {
                if let eq = store.equalizer {
                    HStack {
                        Label("Equalizer", systemImage: "slider.vertical.3")
                            .font(.system(size: 13, weight: .medium))
                        Spacer()
                        Picker("Equalizer", selection: Binding(get: { eq.preset }, set: { store.setEqualizerPreset($0) })) {
                            ForEach(eq.presets) { Text($0.name).tag($0) }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .fixedSize()
                    }
                }
                if store.multipoint.canSwitchPlayback {
                    playback
                }
            }
        }
        ErrorBanner()
    }

    private var playback: some View {
        let canPin = store.thisMac != nil && !store.playbackPinnedToThisMac
        let pinned = store.multipoint.playbackPinned == true
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "speaker.wave.2.fill")
                    .foregroundStyle(store.mode.accent)
                    .frame(width: 18)
                VStack(alignment: .leading, spacing: 1) {
                    Text(pinned ? "Playback fixed to" : "Playing on")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                    Text(store.playbackDevice?.displayName ?? "No device")
                        .font(.system(size: 13, weight: .medium)).lineLimit(1)
                }
            }
            if canPin || pinned {
                HStack(spacing: 8) {
                    if canPin {
                        PillButton("Pin to This Mac", tint: store.mode.accent, action: store.pinPlaybackToThisMac)
                    }
                    if pinned {
                        PillButton("Unfix") { store.setPlaybackPinned(false) }
                    }
                }
                .disabled(store.multipointBusy)
            }
        }
    }

    private var disconnected: some View {
        VStack(spacing: 12) {
            Image(systemName: "headphones")
                .font(.system(size: 30, weight: .light))
                .frame(width: 64, height: 64)
                .glassEffect(.regular, in: Circle())
            Text(store.isConnecting ? "Connecting…" : "No headphones connected")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
            if !store.isConnecting {
                Button {
                    store.connect()
                    // With no headset to pick automatically, the choice is made in the window.
                    if !store.choices.isEmpty { showWindow() }
                } label: {
                    Text("Connect").frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .tint(NoiseMode.noiseCancelling.accent)
            }
            ErrorBanner()
        }
        .frame(maxWidth: .infinity)
    }

    private var footer: some View {
        HStack {
            Button("Open Sony Connect+", action: showWindow)
            Spacer()
            Button("Quit") { NSApp.terminate(nil) }
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
        .font(.system(size: 12, weight: .medium))
    }

    private func showWindow() {
        openWindow(id: "main")
        NSApp.activate()
    }
}

/// The menu-bar icon: headphones, filled while playback is fixed to this Mac, with the playback device beside.
struct MenuBarLabel: View {
    let store: HeadphonesStore

    var body: some View {
        Image(nsImage: Self.icon(base: store.playbackPinnedToThisMac ? "headphones.circle.fill" : "headphones",
                                 accessory: accessory))
            .opacity(store.isConnected ? 1 : 0.5)
            .help(help)
    }

    private var accessory: String? {
        guard let device = store.playbackDevice else { return nil }
        if store.isThisMac(device) { return "laptopcomputer" }
        if device.kind == .phone || device.name.localizedCaseInsensitiveContains("phone") { return "iphone" }
        return "\(device.slot).circle"
    }

    private var help: String {
        guard let device = store.playbackDevice else { return store.isConnected ? store.deviceName : "Sony Connect+" }
        return "Playing on \(device.displayName)" + (store.multipoint.playbackPinned == true ? " (fixed)" : "")
    }

    /// One template image, so the menu bar tints it like any other item. Cached: the label re-evaluates often.
    private static var iconCache: [String: NSImage] = [:]

    static func icon(base: String, accessory: String?) -> NSImage {
        let key = "\(base)|\(accessory ?? "")"
        if let cached = iconCache[key] { return cached }
        let image = render(base: base, accessory: accessory)
        iconCache[key] = image
        return image
    }

    private static func render(base: String, accessory: String?) -> NSImage {
        let baseImage = NSImage(systemSymbolName: base, accessibilityDescription: "Sony Connect+")?
            .withSymbolConfiguration(.init(pointSize: 14, weight: .regular)) ?? NSImage()
        guard let accessory, let accessoryImage = NSImage(systemSymbolName: accessory, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 11, weight: .regular)) else {
            baseImage.isTemplate = true
            return baseImage
        }
        let size = NSSize(width: baseImage.size.width + 2 + accessoryImage.size.width,
                          height: max(baseImage.size.height, accessoryImage.size.height))
        let image = NSImage(size: size, flipped: false) { _ in
            baseImage.draw(in: NSRect(x: 0, y: (size.height - baseImage.size.height) / 2,
                                      width: baseImage.size.width, height: baseImage.size.height))
            accessoryImage.draw(in: NSRect(x: baseImage.size.width + 2, y: (size.height - accessoryImage.size.height) / 2,
                                           width: accessoryImage.size.width, height: accessoryImage.size.height))
            return true
        }
        image.isTemplate = true
        return image
    }
}
