// Command bytes for both protocol generations. Several opcodes mean entirely different things in v1 and v2
// (0x22 is "battery" on v2 but POWER OFF on v1), so code must pick a namespace only after the SDP service UUID
// has told us which generation the headset speaks.

public enum ProtocolVersion: String, Sendable {
    /// WH-1000XM4 and older.
    case v1
    /// WH-1000XM5, WH-CH720N, WF-series, LinkBuds, ULT and newer.
    case v2
}

enum ServiceUUID {
    static let v1: [UInt8] = [0x96, 0xcc, 0x20, 0x3e, 0x50, 0x68, 0x46, 0xad, 0xb3, 0x2d, 0xe3, 0x16, 0xf5, 0xe0, 0x69, 0xba]
    static let v2: [UInt8] = [0x95, 0x6c, 0x7b, 0x26, 0xd4, 0x9a, 0x4b, 0xa8, 0xb0, 0x3f, 0xb1, 0x7d, 0x39, 0x3c, 0xb6, 0xe2]
}

/// First-generation (MDR) protocol.
enum V1 {
    static let initRequest: UInt8 = 0x00
    static let initReply: UInt8 = 0x01
    static let firmwareGet: UInt8 = 0x04
    static let firmwareRet: UInt8 = 0x05
    static let batteryGet: UInt8 = 0x10
    static let batteryRet: UInt8 = 0x11
    static let codecGet: UInt8 = 0x18
    static let codecRet: UInt8 = 0x19
    static let eqGet: UInt8 = 0x56
    static let eqRet: UInt8 = 0x57
    static let eqSet: UInt8 = 0x58
    static let ambientGet: UInt8 = 0x66
    static let ambientRet: UInt8 = 0x67
    static let ambientSet: UInt8 = 0x68
    static let dseeGet: UInt8 = 0xe6
    static let dseeRet: UInt8 = 0xe7
    static let dseeSet: UInt8 = 0xe8
    static let buttonModeGet: UInt8 = 0xf6
    static let buttonModeRet: UInt8 = 0xf7
    static let buttonModeSet: UInt8 = 0xf8
    static let subAutoPowerOff: UInt8 = 0x04
    static let subSpeakToChat: UInt8 = 0x05
    /// 22 00 01 turns the headset off (GadgetBridge's SonyProtocolImplV1.powerOff). Shares its byte with v2's
    /// battery inquiry.
    static let powerOff: UInt8 = 0x22
    /// v1's byte for the manual EQ preset (v2 uses 0xa0).
    static let manualEQ: UInt8 = 0xff
}

/// Second-generation protocol, command table 1. Layouts from GadgetBridge's SonyProtocolImplV2, checked on
/// hardware as noted in the C++ client this was ported from (Client/Constants.h in the upstream repo).
enum V2 {
    static let initRequest: UInt8 = 0x00
    static let initReply: UInt8 = 0x01
    /// INIT_REPLY: 01 <type> <version, 4 bytes> <table1: 00=yes> <table2: 00=yes>
    static let initReplyTable2Index = 7

    static let batteryGet: UInt8 = 0x22
    static let batteryRet: UInt8 = 0x23
    // A device answers only the battery sub-types it has, so they're probed. Replies may be LONGER than the
    // documented layout (a WF-1000XM5 sends 8 bytes for DUAL), so length checks are lower bounds.
    static let batterySingle: UInt8 = 0x00
    /// WF-C500 / WF-C510 / WF-C700N.
    static let batteryDual2: UInt8 = 0x01
    /// WF-1000XM4 / WF-1000XM5 / LinkBuds. Reply: 23 09 <L> <Lchg> <R> <Rchg> ...; a level of 0 means docked.
    static let batteryDual: UInt8 = 0x09
    static let batteryCase: UInt8 = 0x0a

    static let eqGet: UInt8 = 0x56
    static let eqRet: UInt8 = 0x57
    static let eqSet: UInt8 = 0x58
    /// WH-1000XM6's ten-band layout: 56/57/58 04, ten raw bands 0...12, no clear bass.
    static let eqTenBand: UInt8 = 0x04

    static let dseeGet: UInt8 = 0xe6
    static let dseeRet: UInt8 = 0xe7
    static let dseeSet: UInt8 = 0xe8
    static let firmwareGet: UInt8 = 0x04
    static let firmwareRet: UInt8 = 0x05
    /// Device info inquiry type 03: 04 03 -> 05 03 <series> <colour>. From mos9527/SonyHeadphonesClient's
    /// generated headers (ProtocolV2T1.hpp, ConnectRetDeviceInfoSeriesAndColor); not yet seen on hardware.
    static let deviceInfoSeriesAndColor: UInt8 = 0x03
    static let codecGet: UInt8 = 0x12
    static let codecRet: UInt8 = 0x13
    static let autoPowerOffGet: UInt8 = 0x26
    static let autoPowerOffRet: UInt8 = 0x27
    static let autoPowerOffSet: UInt8 = 0x28
    /// POWER_SET_STATUS: 24 03 01 turns the headset off (type 03 = power off, value 01 = user power off).
    /// From GadgetBridge's SonyProtocolImplV2.powerOff; the headset ACKs and drops the link.
    static let powerSet: UInt8 = 0x24
    static let powerTypeOff: UInt8 = 0x03
    static let powerOffByUser: UInt8 = 0x01

    static let buttonModeGet: UInt8 = 0xf6
    static let buttonModeRet: UInt8 = 0xf7
    static let buttonModeSet: UInt8 = 0xf8
    static let subAdaptiveVolume: UInt8 = 0x0a
    static let subSpeakToChat: UInt8 = 0x0c

    static let ambientGet: UInt8 = 0x66
    static let ambientRet: UInt8 = 0x67
    static let ambientSet: UInt8 = 0x68
    static let ambientType: UInt8 = 0x17
    /// The WH-1000XM6 answers 66 17 with zeros; its noise control reads back via 0x19.
    static let ambientTypeXM6: UInt8 = 0x19

    // General settings: up to four model-defined settings in slots D1...D4, found by name.
    static let settingCapabilityGet: UInt8 = 0xd0   // d0 <slot> <language 01=English>
    static let settingCapabilityRet: UInt8 = 0xd1   // d1 <slot> <type> <format> <len> name <len> summary
    static let settingGet: UInt8 = 0xd6             // d6 <slot>
    static let settingRet: UInt8 = 0xd7             // d7 <slot> <type 00=boolean> <value 00=ON 01=OFF>
    static let settingSet: UInt8 = 0xd8             // d8 <slot> 00 <00=ON 01=OFF>
    static let settingSlots: ClosedRange<UInt8> = 0xd1...0xd4
    static let languageEnglish: UInt8 = 0x01
    /// After a multipoint setting write, this fixed frame commits it (same bytes for on and off).
    static let systemControlSet: UInt8 = 0x98
    static let subSystemMultipoint: UInt8 = 0x06
}

/// Second-generation protocol, command table 2 (frame type 0x0e): multipoint. NEVER send these on table 1,
/// where 0x30...0x3f are the firmware-update commands.
enum V2T2 {
    static let supportFunctionGet: UInt8 = 0x06   // 06 00
    static let supportFunctionRet: UInt8 = 0x07   // 07 00 <n> (<function> <priority>) x n
    static let peripheralGet: UInt8 = 0x36        // 36 <type>
    static let peripheralRet: UInt8 = 0x37
    static let peripheralSet: UInt8 = 0x38        // 38 01 <00=fixed, 01=free>
    static let peripheralNotify: UInt8 = 0x39     // 39 01 <value> <result>
    static let peripheralSetExtended: UInt8 = 0x3c   // 3c 01 <address, 17 ASCII>
    static let peripheralNotifyExtended: UInt8 = 0x3d // 3d 01 <result> <address>

    static let typeDevicesClassic: UInt8 = 0x00
    static let typeSourceSwitch: UInt8 = 0x01
    static let typeDevicesWithClass: UInt8 = 0x02

    static let functionDevicesClassic: UInt8 = 0x30
    static let functionSourceSwitch: UInt8 = 0x31
    static let functionDevicesWithClass: UInt8 = 0x32
    static let functionDevicesWithClassLE: UInt8 = 0x33

    static let addressLength = 17
}

/// Equalizer presets (v2 byte values; v1 uses the same ones except Manual).
public struct EQPreset: RawRepresentable, Hashable, Sendable, Identifiable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }
    public var id: UInt8 { rawValue }

    public static let off = EQPreset(rawValue: 0x00)
    public static let bright = EQPreset(rawValue: 0x10)
    public static let excited = EQPreset(rawValue: 0x11)
    public static let mellow = EQPreset(rawValue: 0x12)
    public static let relaxed = EQPreset(rawValue: 0x13)
    public static let vocal = EQPreset(rawValue: 0x14)
    public static let trebleBoost = EQPreset(rawValue: 0x15)
    public static let bassBoost = EQPreset(rawValue: 0x16)
    public static let speech = EQPreset(rawValue: 0x17)
    public static let manual = EQPreset(rawValue: 0xa0)

    public static let fiveBandPresets: [EQPreset] = [.off, .bright, .excited, .mellow, .relaxed, .vocal, .trebleBoost, .bassBoost, .speech, .manual]
    /// WH-1000XM6: only Off and Custom have known codes on the ten-band layout.
    public static let tenBandPresets: [EQPreset] = [.off, .manual]

    public var name: String {
        switch self {
        case .off: "Off"
        case .bright: "Bright"
        case .excited: "Excited"
        case .mellow: "Mellow"
        case .relaxed: "Relaxed"
        case .vocal: "Vocal"
        case .trebleBoost: "Treble"
        case .bassBoost: "Bass"
        case .speech: "Speech"
        case .manual: "Custom"
        default: String(format: "Preset %02X", rawValue)
        }
    }
}

/// Auto power-off choices, in the order the UI lists them.
public enum AutoPowerOff: Int, CaseIterable, Sendable, Identifiable {
    case off, fiveMinutes, thirtyMinutes, oneHour, threeHours, whenTakenOff

    public var id: Int { rawValue }

    var code: (UInt8, UInt8) {
        switch self {
        case .off: (0x11, 0x00)
        case .fiveMinutes: (0x00, 0x00)
        case .thirtyMinutes: (0x01, 0x01)
        case .oneHour: (0x02, 0x02)
        case .threeHours: (0x03, 0x03)
        case .whenTakenOff: (0x10, 0x00)
        }
    }

    init(code c0: UInt8, _ c1: UInt8) {
        self = Self.allCases.first { $0.code == (c0, c1) } ?? .off
    }

    public var name: String {
        switch self {
        case .off: "Off"
        case .fiveMinutes: "5 min"
        case .thirtyMinutes: "30 min"
        case .oneHour: "1 hour"
        case .threeHours: "3 hours"
        case .whenTakenOff: "When taken off"
        }
    }
}

func codecName(_ code: UInt8) -> String? {
    switch code {
    case 0x01: "SBC"
    case 0x02: "AAC"
    case 0x10: "LDAC"
    case 0x20: "aptX"
    case 0x21: "aptX HD"
    default: nil
    }
}

/// The colour a v2 headset reports for itself (ModelColor in Sound Connect). Values 0x11...0x1e are a second set
/// of the same colours, 0x10 apart; what tells them apart isn't known.
public struct ModelColor: RawRepresentable, Hashable, Sendable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }

    public enum Family: Sendable { case black, white, silver, red, blue, pink, yellow, green, gray, gold, cream, orange, brown, violet }

    public var family: Family? {
        let base = rawValue >= 0x11 ? rawValue - 0x10 : rawValue
        let families: [Family] = [.black, .white, .silver, .red, .blue, .pink, .yellow, .green, .gray, .gold, .cream, .orange, .brown, .violet]
        return (1...14).contains(base) ? families[Int(base) - 1] : nil
    }
}
