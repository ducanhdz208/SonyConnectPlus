import SwiftUI
import SonyKit

/// Ambient sound level and Focus on Voice. Shown only in Ambient mode.
struct AmbientCard: View {
    @Environment(HeadphonesStore.self) private var store

    var body: some View {
        GlassCard {
            CardHeader(title: "Ambient Sound", symbol: "ear") {
                Text("\(store.level)")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(NoiseMode.ambient.accent)
                    .contentTransition(.numericText(value: Double(store.level)))
                    .animation(.snappy, value: store.level)
            }
            LevelSlider()
            if store.focusOnVoiceAvailable {
                SettingToggle(title: "Focus on Voice", subtitle: "Let voices through, keep the rest down",
                              isOn: store.focusOnVoice) { store.setFocusOnVoice($0) }
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .animation(.snappy, value: store.focusOnVoiceAvailable)
    }
}

struct LevelSlider: View {
    @Environment(HeadphonesStore.self) private var store

    var body: some View {
        Slider(value: Binding(get: { Double(store.level) }, set: { store.setLevel(Int($0.rounded())) }),
               in: 1...Double(AmbientState.maxLevel), step: 1) {
            Text("Ambient sound level")
        } minimumValueLabel: {
            Image(systemName: "speaker.fill").font(.system(size: 10)).foregroundStyle(.secondary)
        } maximumValueLabel: {
            Image(systemName: "speaker.wave.3.fill").font(.system(size: 10)).foregroundStyle(.secondary)
        }
        .labelsHidden()
        .tint(NoiseMode.ambient.accent)
    }
}

/// DSEE upscaling.
struct SoundCard: View {
    @Environment(HeadphonesStore.self) private var store

    var body: some View {
        GlassCard {
            CardHeader(title: "Sound Quality", symbol: "sparkles")
            if let dsee = store.dsee {
                SettingToggle(title: "DSEE", subtitle: "Upscale compressed music", isOn: dsee) { store.setDsee($0) }
            }
        }
    }
}

/// The optional features the headset confirmed on connect.
struct SettingsCard: View {
    @Environment(HeadphonesStore.self) private var store

    static func isVisible(_ store: HeadphonesStore) -> Bool {
        let caps = store.capabilities
        return caps.adaptiveVolume != nil || caps.speakToChat != nil || caps.autoPowerOff != nil || store.multipoint.multipointEnabled != nil
    }

    var body: some View {
        @Bindable var store = store
        GlassCard {
            CardHeader(title: "Settings", symbol: "gearshape")
            if let adaptive = store.capabilities.adaptiveVolume {
                SettingToggle(title: "Adaptive Volume", subtitle: "Adjust volume to your surroundings",
                              isOn: adaptive) { store.setAdaptiveVolume($0) }
            }
            if let speakToChat = store.capabilities.speakToChat {
                SettingToggle(title: "Speak-to-Chat", subtitle: "Pause music when you talk",
                              isOn: speakToChat) { store.setSpeakToChat($0) }
                Toggle("Turn off whenever Sony Connect+ connects", isOn: $store.keepSpeakToChatOff)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 2)
            }
            if let multipoint = store.multipoint.multipointEnabled {
                SettingToggle(title: "Connect to 2 Devices", subtitle: "Stay connected to two devices at once",
                              isOn: multipoint) { store.setMultipoint($0) }
            }
            if let autoPowerOff = store.capabilities.autoPowerOff {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Auto Power Off").font(.system(size: 13, weight: .medium))
                        Text("Turn off when idle").font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Picker("Auto Power Off", selection: Binding(get: { autoPowerOff }, set: { store.setAutoPowerOff($0) })) {
                        ForEach(AutoPowerOff.allCases) { Text($0.name).tag($0) }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .fixedSize()
                }
            }
        }
    }
}

/// A red pane for the last error, dismissed with its button.
struct ErrorBanner: View {
    @Environment(HeadphonesStore.self) private var store

    var body: some View {
        if let message = store.errorMessage {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                Text(message)
                    .font(.system(size: 12))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button {
                    store.errorMessage = nil
                } label: {
                    Image(systemName: "xmark").font(.system(size: 10, weight: .bold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }
            .padding(14)
            .glassEffect(.regular.tint(.red.opacity(0.18)), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .transition(.opacity.combined(with: .scale(scale: 0.96)))
        }
    }
}
