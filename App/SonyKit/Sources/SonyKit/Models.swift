// Value types the headset layer hands to the UI. Optional fields mean "the headset didn't report it".

public enum NoiseMode: String, CaseIterable, Sendable, Identifiable {
    case noiseCancelling
    case ambient
    case off

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .noiseCancelling: "Noise Canceling"
        case .ambient: "Ambient"
        case .off: "Off"
        }
    }
}

public struct AmbientState: Equatable, Sendable {
    public var mode: NoiseMode
    /// 1...20. Meaningful in Ambient mode; kept across the others so switching back restores it.
    public var level: Int
    public var focusOnVoice: Bool

    public init(mode: NoiseMode, level: Int, focusOnVoice: Bool) {
        self.mode = mode
        self.level = level
        self.focusOnVoice = focusOnVoice
    }

    public static let maxLevel = 20
}

public struct BatteryState: Equatable, Sendable {
    /// Headline level. On earbuds, the emptier of the two that are reporting.
    public var level: Int?
    public var charging = false
    /// True-wireless earbuds report each bud (and the case) separately.
    public var isDual = false
    /// nil while that earbud is docked or powered down.
    public var left: Int?
    public var right: Int?
    public var caseLevel: Int?
    public var leftCharging = false
    public var rightCharging = false
    public var caseCharging = false

    public init() {}
}

public struct EqualizerState: Equatable, Sendable {
    public var preset: EQPreset
    /// Five bands in -10...10, or on the ten-band layout ten raw steps in 0...12.
    public var bands: [Int]
    /// -10...10. Not on the ten-band layout.
    public var clearBass: Int
    public var isTenBand: Bool

    public init(preset: EQPreset, bands: [Int], clearBass: Int, isTenBand: Bool) {
        self.preset = preset
        self.bands = bands
        self.clearBass = clearBass
        self.isTenBand = isTenBand
    }

    public var bandRange: ClosedRange<Int> { isTenBand ? 0...12 : -10...10 }
    public var presets: [EQPreset] { isTenBand ? EQPreset.tenBandPresets : EQPreset.fiveBandPresets }
    public var bandLabels: [String] {
        isTenBand ? ["31", "63", "125", "250", "500", "1k", "2k", "4k", "8k", "16k"] : ["400", "1k", "2.5k", "6.3k", "16k"]
    }
}

/// Optional features, present only if the headset answered their inquiry. Never send a setting the headset
/// didn't confirm: an unknown command can do something else entirely (0x22 powers off a WH-1000XM4).
public struct Capabilities: Equatable, Sendable {
    public var firmware: String?
    public var codec: String?
    public var autoPowerOff: AutoPowerOff?
    public var speakToChat: Bool?
    public var adaptiveVolume: Bool?

    public init() {}
}

public struct PairedDevice: Identifiable, Equatable, Sendable {
    /// "AA:BB:CC:DD:EE:FF", exactly as the headset reports it.
    public var address: String
    public var name: String
    /// 0 = paired but not connected, 1 or 2 = connected in that multipoint slot.
    public var slot: Int
    /// 24-bit Bluetooth class of device, nil if not reported.
    public var classOfDevice: Int?
    /// Holds the playback (A2DP) right.
    public var playback: Bool

    public var id: String { address }
    public var isConnected: Bool { slot != 0 }
    public var displayName: String { name.isEmpty ? address : name }

    public init(address: String, name: String, slot: Int, classOfDevice: Int?, playback: Bool) {
        self.address = address
        self.name = name
        self.slot = slot
        self.classOfDevice = classOfDevice
        self.playback = playback
    }

    public enum Kind: Sendable { case computer, phone, other }

    /// From the major device class, bits 8-12 of the class of device.
    public var kind: Kind {
        guard let classOfDevice, classOfDevice != 0xFFFFFF else { return .other }
        switch (classOfDevice >> 8) & 0x1F {
        case 1: return .computer
        case 2: return .phone
        default: return .other
        }
    }
}

public struct MultipointState: Equatable, Sendable {
    /// The headset's paired-device list, if it sent one.
    public var devices: [PairedDevice]?
    /// Whether playback is fixed to one device (nil if the headset can't fix it).
    public var playbackPinned: Bool?
    /// The "Connect to 2 devices" setting, if the headset has one.
    public var multipointEnabled: Bool?
    /// Hex log of the init reply and every multipoint exchange, for bringing up models nobody has captured.
    public var diagnostics = ""

    public init() {}

    public var canSwitchPlayback: Bool { playbackPinned != nil }
}
