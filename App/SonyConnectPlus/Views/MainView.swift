import AppKit
import SwiftUI
import SonyKit

/// Reports whether the hosting window is actually on screen: not closed, minimised, or fully covered.
private struct WindowVisibilityObserver: NSViewRepresentable {
    let onChange: (Bool) -> Void

    func makeNSView(context: Context) -> ObserverView { ObserverView() }

    func updateNSView(_ view: ObserverView, context: Context) { view.onChange = onChange }

    final class ObserverView: NSView {
        var onChange: (Bool) -> Void = { _ in }
        nonisolated(unsafe) private var observations: [NSObjectProtocol] = []
        private var lastReported: Bool?

        deinit { observations.forEach(NotificationCenter.default.removeObserver) }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            observations.forEach(NotificationCenter.default.removeObserver)
            observations = []
            guard let window else {
                report(false)
                return
            }
            let center = NotificationCenter.default
            for name in [NSWindow.didChangeOcclusionStateNotification, NSWindow.didMiniaturizeNotification,
                         NSWindow.didDeminiaturizeNotification] {
                observations.append(center.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.refresh() }
                })
            }
            // The window still reports itself visible while it is closing.
            observations.append(center.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.report(false) }
            })
            refresh()
        }

        private func refresh() {
            guard let window else { return report(false) }
            report(window.isVisible && !window.isMiniaturized && window.occlusionState.contains(.visible))
        }

        private func report(_ visible: Bool) {
            guard lastReported != visible else { return }
            lastReported = visible
            onChange(visible)
        }
    }
}

/// The window: the colour field edge to edge, glass on top, and glass toolbar buttons floating over it.
struct MainView: View {
    @Environment(HeadphonesStore.self) private var store
    @State private var showInfo = false
    @State private var confirmPowerOff = false

    var body: some View {
        ZStack {
            Backdrop(mode: store.isConnected ? store.mode : .noiseCancelling)
            if store.isConnected {
                ConnectedView()
                    .tint(store.mode.accent)
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
            } else {
                DisconnectedView()
                    .transition(.opacity)
            }
        }
        .animation(.smooth(duration: 0.4), value: store.isConnected)
        .animation(.snappy, value: store.errorMessage)
        .background(WindowVisibilityObserver { store.setMainWindowVisible($0) })
        .onDisappear { store.setMainWindowVisible(false) }
        .frame(minWidth: 380, minHeight: 560)
        .toolbar(removing: .title)
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .toolbar {
            if store.isConnected {
                ToolbarSpacer(.flexible)
                ToolbarItemGroup {
                    Button {
                        showInfo.toggle()
                    } label: {
                        Label("Device Info", systemImage: "info")
                    }
                    .help("Device info")
                    .popover(isPresented: $showInfo, arrowEdge: .bottom) { InfoPopover() }

                    PowerToolbarButtons(confirmPowerOff: $confirmPowerOff)
                }
            }
        }
        .powerOffConfirmation(isPresented: $confirmPowerOff, deviceName: store.deviceName, action: store.powerOff)
    }
}

/// One column when narrow; two scrolling columns once the window is wide enough.
struct ConnectedView: View {
    @Environment(HeadphonesStore.self) private var store

    var body: some View {
        GeometryReader { proxy in
            if proxy.size.width >= 760 {
                HStack(alignment: .top, spacing: 0) {
                    column { primary }
                        .frame(width: 400)
                    column { secondary }
                        .frame(maxWidth: 560)
                }
                .frame(maxWidth: .infinity)
            } else {
                column {
                    primary
                    secondary
                }
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func column<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        ScrollView {
            VStack(spacing: 16, content: content)
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
                .padding(.top, 4)
        }
        .scrollIndicators(.never)
        .scrollEdgeEffectStyle(.soft, for: .top)
    }

    @ViewBuilder private var primary: some View {
        HeroView()
        ModeSwitcher()
        if store.mode == .ambient {
            AmbientCard()
                .transition(.blurReplace)
        }
        ErrorBanner()
    }

    @ViewBuilder private var secondary: some View {
        EqualizerCard()
        if store.dsee != nil {
            SoundCard()
        }
        if DevicesCard.isVisible(store) {
            DevicesCard()
        }
        if SettingsCard.isVisible(store) {
            SettingsCard()
        }
    }
}

/// Model details from the toolbar's info button.
struct InfoPopover: View {
    @Environment(HeadphonesStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(store.deviceName)
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .padding(.bottom, 10)
            if let battery = store.battery {
                if battery.isDual {
                    row("Left", level(battery.left, battery.leftCharging))
                    row("Right", level(battery.right, battery.rightCharging))
                    if battery.caseLevel != nil { row("Case", level(battery.caseLevel, battery.caseCharging)) }
                } else {
                    row("Battery", level(battery.level, battery.charging))
                }
            }
            if let codec = store.capabilities.codec { row("Codec", codec) }
            if let firmware = store.capabilities.firmware { row("Firmware", firmware) }
            if let version = store.protocolVersion { row("Protocol", version.rawValue) }
            row("Bluetooth", store.deviceAddress)
            let finishes = ProductFinish.available(for: store.deviceName)
            if finishes.count > 1 {
                HStack {
                    Text("Colour").foregroundStyle(.secondary)
                    Spacer()
                    Picker("Colour", selection: Binding(get: { store.finishOverride }, set: { store.finishOverride = $0 })) {
                        Text(store.detectedFinish.map { "Automatic (\($0.name))" } ?? "Automatic").tag(ProductFinish?.none)
                        Divider()
                        ForEach(finishes) { Text($0.name).tag(Optional($0)) }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .fixedSize()
                }
                .font(.system(size: 12))
                .padding(.top, 2)
            }
            Divider().padding(.vertical, 10)
            if store.isDemo {
                Button("Press the headset's noise button", action: store.simulateNoiseButton)
                    .buttonStyle(.glass)
                    .controlSize(.small)
                    .padding(.bottom, 8)
            }
            Text("Sony Connect+ · not affiliated with Sony")
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
        }
        .padding(18)
        .frame(width: 270)
    }

    private func level(_ level: Int?, _ charging: Bool) -> String {
        guard let level else { return "—" }
        return "\(level)%" + (charging ? ", charging" : "")
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Text(value).fontWeight(.medium).textSelection(.enabled)
        }
        .font(.system(size: 12))
        .padding(.vertical, 3)
    }
}
