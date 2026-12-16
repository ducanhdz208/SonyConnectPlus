import Foundation

/// One connected Sony headset: every read and write the app does, in the right protocol generation.
///
/// Each public method runs to completion before the next starts (one serial queue, like the old client),
/// so a slow capability probe never interleaves with a write or a poll. Reads return what the headset said;
/// nil means it didn't answer in a usable way.
public actor SonyHeadphones {
    public nonisolated let protocolVersion: ProtocolVersion
    public nonisolated let modelName: String

    private let session: Session
    private let gate = SerialGate()

    // Learned from the headset over the connection.
    private var initReply: [UInt8] = []
    private var table2Supported = false
    private var confirmed: Set<Feature> = []
    private var ambientWire = AmbientWire()
    private var battery = BatteryState()
    private var equalizer: EqualizerState
    private var table2Functions: [UInt8]?
    private var multipointSlot: UInt8?
    private var multipointSlotSearched = false
    private var multipoint = MultipointState()
    private var discoveryLog = ""
    private var writeLog = ""
    private var refreshLog = ""

    private enum Feature: Hashable {
        case equalizer, dsee, autoPowerOff, speakToChat, adaptiveVolume, multipointSetting, sourceSwitch
    }

    /// The last ambient/NC values on the wire. "Off" is sent with the previous mode's type and level, as the
    /// old client did, so it has to remember them.
    private struct AmbientWire {
        var on = false
        /// 0 means noise cancelling.
        var level = 0
        var focusOnVoice = false
        // v1 only: echoed back from the headset's own report.
        var v1NoiseSettingType: UInt8 = 0x02
        var v1AmbientSettingType: UInt8 = 0x01
    }

    public init(session: Session, protocolVersion: ProtocolVersion, modelName: String) {
        self.session = session
        self.protocolVersion = protocolVersion
        self.modelName = modelName
        let name = modelName.lowercased()
        isXM6 = name.contains("wh-1000xm6") || name.contains("wh1000xm6")
        looksLikeEarbuds = name.contains("wf-") || name.contains("linkbuds")
        equalizer = EqualizerState(preset: .off, bands: Array(repeating: isXM6 && protocolVersion == .v2 ? 6 : 0, count: isXM6 && protocolVersion == .v2 ? 10 : 5),
                                   clearBass: 0, isTenBand: isXM6 && protocolVersion == .v2)
    }

    /// The WH-1000XM6 reads noise control via 0x19 and has the ten-band equalizer.
    private let isXM6: Bool
    /// Only picks which battery layout to probe first; an unrecognised name still finds both.
    private let looksLikeEarbuds: Bool
    private var isV1: Bool { protocolVersion == .v1 }

    private func serialized<T>(_ body: () async throws -> T) async rethrows -> T {
        await gate.enter()
        defer { gate.leave() }
        return try await body()
    }

    // MARK: - Handshake

    /// Both generations want this exchange before they answer inquiries. On v2 the reply also says whether
    /// the headset has command table 2, which gates every multipoint read.
    public func initialize() async throws {
        try await serialized {
            let reply = try await session.request([V2.initRequest, 0x00], expecting: isV1 ? V1.initReply : V2.initReply)
            initReply = reply
            table2Supported = !isV1 && reply.count > V2.initReplyTable2Index && reply[V2.initReplyTable2Index] == 0x00
        }
    }

    // MARK: - Noise cancelling / ambient sound

    public func readAmbient() async throws -> AmbientState? {
        try await serialized { try await _readAmbient() }
    }

    private func _readAmbient() async throws -> AmbientState? {
        if isV1 {
            // 67 02 <effect> <setting type> <setting value> <asm type> <voice> <level>
            let r = try await session.request([V1.ambientGet, 0x02], expecting: V1.ambientRet, subtype: 0x02)
            guard r.count == 8 else { return nil }
            let enabled = r[2] != 0
            let level = Int(r[7])
            let ambient = enabled && r[4] == 0x00 && level > 0
            if r[3] <= 0x02 { ambientWire.v1NoiseSettingType = r[3] }
            if r[5] <= 0x01 { ambientWire.v1AmbientSettingType = r[5] }
            ambientWire.on = enabled
            ambientWire.level = ambient ? level : 0
            ambientWire.focusOnVoice = ambient && r[6] != 0
            return state(from: ambientWire)
        }
        // 66 17 -> 67 17 01 <on> <0=NC 1=ambient> <voice> <level>. The subtype has to match: 0x67 also carries
        // notifications with another layout. Byte 2 is always 01 in a real report; the XM6 answers 66 17 with
        // all zeros, which must not read as "Off".
        let type = isXM6 ? V2.ambientTypeXM6 : V2.ambientType
        let r = try await session.request([V2.ambientGet, type], expecting: V2.ambientRet, subtype: type)
        guard r.count >= 7, r[2] == 0x01 else { return nil }
        let ambient = r[4] != 0
        ambientWire.on = r[3] != 0
        ambientWire.level = ambient ? Int(r[6]) : 0
        ambientWire.focusOnVoice = r[5] != 0
        return state(from: ambientWire)
    }

    private func state(from wire: AmbientWire) -> AmbientState {
        let mode: NoiseMode = !wire.on ? .off : (wire.level > 0 ? .ambient : .noiseCancelling)
        return AmbientState(mode: mode, level: wire.level, focusOnVoice: wire.focusOnVoice)
    }

    public func writeAmbient(_ target: AmbientState) async throws {
        try await serialized {
            var wire = ambientWire
            switch target.mode {
            case .off:
                wire.on = false
            case .noiseCancelling:
                wire.on = true
                wire.level = 0
                wire.focusOnVoice = false
            case .ambient:
                wire.on = true
                wire.level = min(max(target.level, 1), AmbientState.maxLevel)
                wire.focusOnVoice = target.focusOnVoice
            }
            try await session.send(Self.ambientCommand(wire, version: protocolVersion))
            ambientWire = wire
        }
    }

    private static func ambientCommand(_ wire: AmbientWire, version: ProtocolVersion) -> [UInt8] {
        let voice: UInt8 = wire.focusOnVoice ? 0x01 : 0x00
        switch version {
        case .v2:
            // 68 17 01 <on> <0=NC 1=ambient> <voice> <level 1-based>
            return [V2.ambientSet, V2.ambientType, 0x01, wire.on ? 0x01 : 0x00, wire.level > 0 ? 0x01 : 0x00,
                    voice, UInt8(max(wire.level, 1))]
        case .v1:
            // 68 02 <effect> <nc setting type> <nc value> <asm setting type> <voice> <level>
            let noiseCancelling = wire.on && wire.level == 0
            let ncValue: UInt8 = noiseCancelling ? (wire.v1NoiseSettingType == 0x02 ? 0x02 : 0x01) : 0x00
            return [V1.ambientSet, 0x02, wire.on ? 0x11 : 0x00, wire.v1NoiseSettingType, ncValue,
                    wire.v1AmbientSettingType, voice, wire.on ? UInt8(wire.level) : 0x00]
        }
    }

    // MARK: - Battery

    public func readBattery() async throws -> BatteryState? {
        try await serialized {
            if isV1 {
                // 10 00. Never send the v2 22 00 here: 0x22 is POWER OFF on v1.
                let r = try await session.request([V1.batteryGet, 0x00], expecting: V1.batteryRet, subtype: 0x00)
                guard r.count >= 4 else { return nil }
                battery.level = Int(r[2])
                battery.charging = r[3] == 1
                return battery
            }
            // An unsupported sub-type costs a full timeout, so probe the likely layout first. On earbuds the dual
            // probe must come first: some answer the single inquiry too, with a combined or zero level.
            if looksLikeEarbuds, await readDualBattery() { return battery }
            if let single = await readSingleBattery(V2.batterySingle) {
                battery.level = single.level
                battery.charging = single.charging
                return battery
            }
            if !looksLikeEarbuds, await readDualBattery() { return battery }
            return nil
        }
    }

    private func readDualBattery() async -> Bool {
        var found = await readDualBattery(V2.batteryDual)
        if !found { found = await readDualBattery(V2.batteryDual2) }
        guard found else { return false }
        if let reading = await readSingleBattery(V2.batteryCase), reading.level > 0 {
            // The case reports 0 while it's apart from the buds; keep the last real reading.
            battery.caseLevel = reading.level
            battery.caseCharging = reading.charging
        }
        return true
    }

    private func readDualBattery(_ subtype: UInt8) async -> Bool {
        guard let r = try? await session.request([V2.batteryGet, subtype], expecting: V2.batteryRet, subtype: subtype),
              r.count >= 6 else { return false }
        // Both zero is still an answer: both buds docked. Rejecting it would fall through to probes that time
        // out on these models, on every poll.
        battery.isDual = true
        battery.left = r[2] > 0 ? Int(r[2]) : nil
        battery.right = r[4] > 0 ? Int(r[4]) : nil
        battery.leftCharging = r[3] == 1
        battery.rightCharging = r[5] == 1
        switch (battery.left, battery.right) {
        case let (left?, right?): battery.level = min(left, right)
        case let (left, right): battery.level = left ?? right
        }
        battery.charging = battery.leftCharging || battery.rightCharging
        return true
    }

    private func readSingleBattery(_ subtype: UInt8) async -> (level: Int, charging: Bool)? {
        guard let r = try? await session.request([V2.batteryGet, subtype], expecting: V2.batteryRet, subtype: subtype),
              r.count >= 4 else { return nil }
        return (Int(r[2]), r[3] == 1)
    }

    // MARK: - Equalizer

    public func readEqualizer() async throws -> EqualizerState? {
        try await serialized { try await _readEqualizer() }
    }

    private func _readEqualizer() async throws -> EqualizerState? {
        if equalizer.isTenBand {
            // 56 04 -> 57 04 <preset> <count> <bands...>, raw 0...12.
            let r = try await session.request([V2.eqGet, V2.eqTenBand], expecting: V2.eqRet, subtype: V2.eqTenBand)
            guard r.count >= 4, r.count >= 4 + Int(r[3]) else { return nil }
            equalizer.preset = EQPreset(rawValue: r[2])
            equalizer.bands = r[4..<(4 + Int(r[3]))].map(Int.init)
            equalizer.clearBass = 0
            confirmed.insert(.equalizer)
            return equalizer
        }
        // v1 subtype 01, v2 subtype 00; then <preset> 06 <bass+10> <b1...b5 +10>.
        let subtype: UInt8 = isV1 ? 0x01 : 0x00
        let r = try await session.request([V2.eqGet, subtype], expecting: V2.eqRet, subtype: subtype)
        guard r.count >= 3 else { return nil }
        equalizer.preset = isV1 && r[2] == V1.manualEQ ? .manual : EQPreset(rawValue: r[2])
        if r.count >= 10 {
            equalizer.clearBass = Int(r[4]) - 10
            equalizer.bands = (0..<5).map { Int(r[5 + $0]) - 10 }
        }
        confirmed.insert(.equalizer)
        return equalizer
    }

    /// Selects a preset, then reads the bands back: they live on the headset (Custom restores the curve the
    /// user last stored there), so the cached ones would belong to the previous preset.
    public func setEqualizerPreset(_ preset: EQPreset) async throws -> EqualizerState {
        try await serialized {
            try require(.equalizer, "The equalizer")
            let rawPreset = isV1 && preset == .manual ? V1.manualEQ : preset.rawValue
            let subtype: UInt8 = isV1 ? 0x01 : (equalizer.isTenBand ? V2.eqTenBand : 0x00)
            try await session.send([V2.eqSet, subtype, rawPreset, 0x00])
            equalizer.preset = preset
            // A failed read-back mustn't fail the write that already went through.
            _ = try? await _readEqualizer()
            return equalizer
        }
    }

    /// Custom EQ. Five-band: clear bass and bands in -10...10. Ten-band: raw 0...12, no clear bass.
    public func setCustomEqualizer(bands: [Int], clearBass: Int) async throws -> EqualizerState {
        try await serialized {
            try require(.equalizer, "The equalizer")
            if equalizer.isTenBand {
                let raw = bands.map { min(max($0, 0), 12) }
                try await session.send([V2.eqSet, V2.eqTenBand, EQPreset.manual.rawValue, UInt8(raw.count)] + raw.map { UInt8($0) })
                equalizer.preset = .manual
                equalizer.bands = raw
                return equalizer
            }
            let clamped = (0..<5).map { min(max($0 < bands.count ? bands[$0] : 0, -10), 10) }
            let bass = min(max(clearBass, -10), 10)
            let command: [UInt8] = [V2.eqSet, isV1 ? 0x01 : 0x00, isV1 ? V1.manualEQ : EQPreset.manual.rawValue, 0x06,
                                    UInt8(bass + 10)] + clamped.map { UInt8($0 + 10) }
            try await session.send(command)
            equalizer.preset = .manual
            equalizer.bands = clamped
            equalizer.clearBass = bass
            return equalizer
        }
    }

    // MARK: - DSEE

    public func readDsee() async throws -> Bool? {
        try await serialized {
            let subtype: UInt8 = isV1 ? 0x02 : 0x01
            let r = try await session.request([V2.dseeGet, subtype], expecting: V2.dseeRet, subtype: subtype)
            let index = isV1 ? 3 : 2
            guard r.count > index else { return nil }
            confirmed.insert(.dsee)
            return r[index] != 0
        }
    }

    public func setDsee(_ enabled: Bool) async throws {
        try await serialized {
            try require(.dsee, "DSEE")
            let value: UInt8 = enabled ? 0x01 : 0x00
            // v1: e8 02 00 <on>; v2: e8 01 <on>
            try await session.send(isV1 ? [V1.dseeSet, 0x02, 0x00, value] : [V2.dseeSet, 0x01, value])
        }
    }

    /// The headset's colour, for picking the matching product image. v2 only; nil if it doesn't say.
    public func readModelColor() async -> ModelColor? {
        await serialized {
            guard !isV1,
                  let r = try? await session.request([V2.firmwareGet, V2.deviceInfoSeriesAndColor], expecting: V2.firmwareRet,
                                                     subtype: V2.deviceInfoSeriesAndColor),
                  r.count >= 4 else { return nil }
            return ModelColor(rawValue: r[3])
        }
    }

    // MARK: - Optional features

    /// Sends each optional feature's inquiry. An unsupported one times out and stays unsupported.
    public func probeCapabilities() async -> Capabilities {
        await serialized {
            var caps = Capabilities()
            if isV1 {
                if let r = try? await session.request([V1.firmwareGet, 0x02], expecting: V1.firmwareRet, subtype: 0x02), r.count > 3 {
                    caps.firmware = String(decoding: r[3...], as: UTF8.self)
                }
                if let r = try? await session.request([V1.codecGet, 0x00], expecting: V1.codecRet, subtype: 0x00), r.count >= 3 {
                    caps.codec = codecName(r[2])
                }
                if let r = try? await session.request([V1.buttonModeGet, V1.subAutoPowerOff], expecting: V1.buttonModeRet,
                                                      subtype: V1.subAutoPowerOff), r.count >= 5 {
                    caps.autoPowerOff = AutoPowerOff(code: r[3], r[4])
                }
                if let r = try? await session.request([V1.buttonModeGet, V1.subSpeakToChat], expecting: V1.buttonModeRet,
                                                      subtype: V1.subSpeakToChat), r.count >= 4, r[2] == 0x01 {
                    caps.speakToChat = r[3] != 0
                }
            } else {
                if let r = try? await session.request([V2.firmwareGet, 0x02], expecting: V2.firmwareRet), r.count > 3 {
                    caps.firmware = String(decoding: r[3...], as: UTF8.self)
                }
                if let r = try? await session.request([V2.codecGet, 0x02], expecting: V2.codecRet), r.count >= 3 {
                    caps.codec = codecName(r[2])
                }
                if let r = try? await session.request([V2.autoPowerOffGet, 0x05], expecting: V2.autoPowerOffRet), r.count >= 4 {
                    caps.autoPowerOff = AutoPowerOff(code: r[2], r[3])
                }
                // These two use an inverted enable bit: 00 = on.
                if let r = try? await session.request([V2.buttonModeGet, V2.subAdaptiveVolume], expecting: V2.buttonModeRet,
                                                      subtype: V2.subAdaptiveVolume), r.count >= 3 {
                    caps.adaptiveVolume = r[2] == 0
                }
                if let r = try? await session.request([V2.buttonModeGet, V2.subSpeakToChat], expecting: V2.buttonModeRet,
                                                      subtype: V2.subSpeakToChat), r.count >= 3 {
                    caps.speakToChat = r[2] == 0
                }
            }
            if caps.autoPowerOff != nil { confirmed.insert(.autoPowerOff) }
            if caps.speakToChat != nil { confirmed.insert(.speakToChat) }
            if caps.adaptiveVolume != nil { confirmed.insert(.adaptiveVolume) }
            return caps
        }
    }

    public func setAutoPowerOff(_ option: AutoPowerOff) async throws {
        try await serialized {
            try require(.autoPowerOff, "Auto power-off")
            let (c0, c1) = option.code
            try await session.send(isV1 ? [V1.buttonModeSet, V1.subAutoPowerOff, 0x01, c0, c1] : [V2.autoPowerOffSet, 0x05, c0, c1])
        }
    }

    public func setSpeakToChat(_ enabled: Bool) async throws {
        try await serialized {
            try require(.speakToChat, "Speak-to-Chat")
            try await session.send(isV1
                ? [V1.buttonModeSet, V1.subSpeakToChat, 0x01, enabled ? 0x01 : 0x00]
                : [V2.buttonModeSet, V2.subSpeakToChat, enabled ? 0x00 : 0x01, 0x01])
        }
    }

    public func setAdaptiveVolume(_ enabled: Bool) async throws {
        try await serialized {
            guard !isV1 else { throw SonyError.notConfirmed("Adaptive volume") }
            try require(.adaptiveVolume, "Adaptive volume")
            try await session.send([V2.buttonModeSet, V2.subAdaptiveVolume, enabled ? 0x00 : 0x01])
        }
    }

    /// Turns the headset off, as the phone app's Power Off does. The headset may drop the link before its ACK
    /// arrives, so a timeout or disconnect after the write went out still means it worked.
    public func powerOff() async throws {
        try await serialized {
            let command: [UInt8] = isV1 ? [V1.powerOff, 0x00, 0x01] : [V2.powerSet, V2.powerTypeOff, V2.powerOffByUser]
            do {
                try await session.send(command)
            } catch SonyError.timedOut, SonyError.noAcknowledgement, SonyError.disconnected {
                // Sent; the headset went away before acknowledging.
            }
        }
    }

    // MARK: - Multipoint (v2 only)

    /// Reads the paired-device list, the playback pin and the "Connect to 2 devices" setting. GETs only, and
    /// table 2 is used only if the init reply advertised it. Each piece is reported only if the headset answered.
    public func readMultipoint() async -> MultipointState {
        await serialized { await _readMultipoint() }
    }

    private func _readMultipoint() async -> MultipointState {
        guard !isV1 else { return MultipointState() }
        refreshLog = ""
        var result = MultipointState()

        if !table2Supported {
            refreshLog += "table 2 not advertised in the init reply; skipped the device list\n"
        } else {
            if table2Functions == nil {
                // 07 00 <n> (<function> <priority>) x n
                let r = await read([V2T2.supportFunctionGet, 0x00], expecting: V2T2.supportFunctionRet, subtype: 0x00,
                                   table: .mdr2, discovery: true)
                if r.count >= 3 {
                    table2Functions = stride(from: 3, to: min(r.count, 3 + Int(r[2]) * 2), by: 2).map { r[$0] }
                }
            }
            let functions = table2Functions ?? []
            let withClass = functions.contains(V2T2.functionDevicesWithClass) || functions.contains(V2T2.functionDevicesWithClassLE)
            if withClass || functions.contains(V2T2.functionDevicesClassic) {
                let type = withClass ? V2T2.typeDevicesWithClass : V2T2.typeDevicesClassic
                let r = await read([V2T2.peripheralGet, type], expecting: V2T2.peripheralRet, subtype: type, table: .mdr2)
                result.devices = Self.parsePairedDevices(r, withClassOfDevice: withClass)
                if !r.isEmpty, result.devices == nil { refreshLog += "device list: unexpected layout\n" }
            }
            if functions.contains(V2T2.functionSourceSwitch) {
                // 37 01 <1 = switches freely, 0 = fixed>
                let r = await read([V2T2.peripheralGet, V2T2.typeSourceSwitch], expecting: V2T2.peripheralRet,
                                   subtype: V2T2.typeSourceSwitch, table: .mdr2)
                if r.count >= 3 {
                    result.playbackPinned = r[2] == 0x00
                    confirmed.insert(.sourceSwitch)
                }
            }
        }

        // The on/off switch is a table 1 general setting whose slot differs per model: find it by name once.
        if !multipointSlotSearched {
            for slot in V2.settingSlots {
                let r = await read([V2.settingCapabilityGet, slot, V2.languageEnglish], expecting: V2.settingCapabilityRet,
                                   subtype: slot, table: .mdr, discovery: true)
                guard r.count >= 5, r[2] == 0x00, r.count >= 5 + Int(r[4]) else { continue }
                if String(decoding: r[5..<(5 + Int(r[4]))], as: UTF8.self) == "MULTIPOINT_SETTING" {
                    multipointSlot = slot
                    break
                }
            }
            multipointSlotSearched = true
        }
        if let slot = multipointSlot {
            // d7 <slot> <type 00=boolean> <00=ON 01=OFF>
            let r = await read([V2.settingGet, slot], expecting: V2.settingRet, subtype: slot, table: .mdr)
            if r.count >= 4, r[2] == 0x00 {
                result.multipointEnabled = r[3] == 0x00
                confirmed.insert(.multipointSetting)
            }
        }

        result.diagnostics = "init " + (initReply.isEmpty ? "(no reply)" : initReply.hex) + "\n" + discoveryLog + writeLog + refreshLog
        multipoint = result
        return result
    }

    /// One logged multipoint read; an unanswered one returns no bytes.
    private func read(_ command: [UInt8], expecting: UInt8, subtype: UInt8, table: DataType, discovery: Bool = false) async -> [UInt8] {
        var line = "\(table) \(command.hex) -> "
        let reply: [UInt8]
        do {
            reply = try await session.request(command, expecting: expecting, subtype: subtype, table: table)
            line += reply.hex
        } catch {
            reply = []
            line += "(\(error.localizedDescription))"
        }
        if discovery { discoveryLog += line + "\n" } else { refreshLog += line + "\n" }
        return reply
    }

    /// 37 <type> <count> { <address, 17 ASCII> <slot> [<class of device, 3 bytes>] <name length> <name> } x count
    /// <playback slot>. Any length mismatch rejects the whole list, so a misread never reaches the UI.
    static func parsePairedDevices(_ r: [UInt8], withClassOfDevice: Bool) -> [PairedDevice]? {
        guard r.count >= 4 else { return nil }
        var position = 3
        var devices: [PairedDevice] = []
        for _ in 0..<Int(r[2]) {
            let fixed = V2T2.addressLength + 1 + (withClassOfDevice ? 3 : 0) + 1
            guard position + fixed <= r.count else { return nil }
            let address = String(decoding: r[position..<(position + V2T2.addressLength)], as: UTF8.self)
            position += V2T2.addressLength
            let slot = Int(r[position])
            position += 1
            var classOfDevice: Int?
            if withClassOfDevice {
                classOfDevice = Int(r[position]) << 16 | Int(r[position + 1]) << 8 | Int(r[position + 2])
                position += 3
            }
            let nameLength = Int(r[position])
            position += 1
            guard position + nameLength <= r.count else { return nil }
            // Names are UTF-8 as far as anyone knows; fall back to Latin-1 so one bad byte can't drop the row.
            let nameBytes = Data(r[position..<(position + nameLength)])
            let name = String(data: nameBytes, encoding: .utf8) ?? String(data: nameBytes, encoding: .isoLatin1) ?? ""
            position += nameLength
            devices.append(PairedDevice(address: address, name: name, slot: slot, classOfDevice: classOfDevice, playback: false))
        }
        guard position + 1 == r.count else { return nil }
        // The trailing byte is the slot (1/2) holding playback, not an index into the list.
        let playbackSlot = Int(r[position])
        for index in devices.indices {
            devices[index].playback = devices[index].slot != 0 && devices[index].slot == playbackSlot
        }
        return devices
    }

    /// Moves playback to a connected device. With `fix`, Sound Connect's "Switch playback device and fix":
    /// unfix if fixed, switch (skipped if it already plays), then fix, stopping at the first refused step.
    /// Without, it switches and then unfixes if playback was fixed, so it ends switching freely.
    /// Returns the state re-read from the headset afterwards.
    public func switchPlayback(to address: String, fix: Bool) async throws -> MultipointState {
        try await serialized {
            let failure = try await performSwitch(to: address, fix: fix)
            let state = await _readMultipoint()
            if let failure { throw SonyError.refused(failure) }
            return state
        }
    }

    public func setPlaybackPinned(_ pinned: Bool) async throws -> MultipointState {
        try await serialized {
            try require(.sourceSwitch, "Fixing the playback device")
            let failure = Self.describe(await writePin(pinned))
            let state = await _readMultipoint()
            if let failure { throw SonyError.refused(failure) }
            return state
        }
    }

    /// "Connect to 2 devices". The state frame goes first, then the fixed commit 98 00 06 01; each waits for
    /// its ACK, which reproduces the frame/ACK order GadgetBridge verified on hardware.
    public func setMultipoint(_ enabled: Bool) async throws {
        try await serialized {
            guard let slot = multipointSlot, confirmed.contains(.multipointSetting) else {
                throw SonyError.notConfirmed("The multipoint setting")
            }
            try await session.send([V2.settingSet, slot, 0x00, enabled ? 0x00 : 0x01])
            try await session.send([V2.systemControlSet, 0x00, V2.subSystemMultipoint, 0x01])
            multipoint.multipointEnabled = enabled
        }
    }

    private func performSwitch(to address: String, fix: Bool) async throws -> String? {
        try require(.sourceSwitch, "Switching the playback device")
        // Decide from the state as of now, not the tap: the phone may have moved playback in between.
        let devices = multipoint.devices ?? []
        guard let target = devices.first(where: { $0.isConnected && $0.address.caseInsensitiveCompare(address) == .orderedSame }) else {
            throw SonyError.invalidArgument("That device isn't connected to the headphones.")
        }
        let pinned = multipoint.playbackPinned ?? false
        if !fix {
            // The fix follows a switch to the new device, so a plain switch frees it afterwards.
            let result = await writeSwitch(target.address)
            guard result == .success, pinned else { return Self.describe(result) }
            return Self.describe(await writePin(false))
        }
        var unfixed = false
        if pinned && !target.playback {
            let result = await writePin(false)
            guard result == .success else { return Self.describe(result) }
            unfixed = true
        }
        if !target.playback {
            let result = await writeSwitch(target.address)
            guard result == .success else {
                // Don't leave the old device unfixed after a refused switch (mid-call, say).
                if unfixed { _ = await writePin(true) }
                return Self.describe(result)
            }
        }
        return Self.describe(await writePin(true))
    }

    enum WriteResult: Equatable {
        case success, failed, calling, notConnectedForAudio, voiceAssistant, noConfirmation, other(Int)

        init(code: Int) {
            switch code {
            case 0: self = .success
            case 1: self = .failed
            case 2: self = .calling
            case 3: self = .notConnectedForAudio
            case 4: self = .voiceAssistant
            default: self = .other(code)
            }
        }
    }

    static func describe(_ result: WriteResult) -> String? {
        switch result {
        case .success: nil
        case .calling: "The headphones refused: a call is in progress."
        case .notConnectedForAudio: "The headphones refused: that device isn't connected for audio."
        case .voiceAssistant: "The headphones refused: the voice assistant has priority."
        case .noConfirmation: "The headphones didn't confirm the change. Showing the state they report now."
        case .failed: "The headphones refused the change."
        case .other(let code): "The headphones refused the change (result \(code))."
        }
    }

    /// 3c 01 <address as the headset reported it> -> 3d 01 <result> <address>
    private func writeSwitch(_ address: String) async -> WriteResult {
        let command = [V2T2.peripheralSetExtended, V2T2.typeSourceSwitch] + Array(address.utf8)
        var line = "W T2 \(command.hex) -> "
        var result = WriteResult.noConfirmation
        do {
            let r = try await session.request(command, expecting: V2T2.peripheralNotifyExtended,
                                              subtype: V2T2.typeSourceSwitch, table: .mdr2)
            line += r.hex
            if r.count >= 3 { result = WriteResult(code: Int(r[2])) }
        } catch {
            line += "(\(error.localizedDescription))"
        }
        writeLog += line + "\n"
        return result
    }

    /// 38 01 <00=fixed 01=free> -> 39 01 <value> <result>
    private func writePin(_ pinned: Bool) async -> WriteResult {
        let value: UInt8 = pinned ? 0x00 : 0x01
        let command = [V2T2.peripheralSet, V2T2.typeSourceSwitch, value]
        var line = "W T2 \(command.hex) -> "
        var result = WriteResult.noConfirmation
        do {
            let r = try await session.request(command, expecting: V2T2.peripheralNotify, subtype: V2T2.typeSourceSwitch, table: .mdr2)
            line += r.hex
            if r.count >= 4 {
                result = WriteResult(code: Int(r[3]))
            } else if r.count == 3 {
                result = r[2] == value ? .success : .failed
            }
        } catch {
            line += "(\(error.localizedDescription))"
        }
        writeLog += line + "\n"
        return result
    }

    // MARK: -

    private func require(_ feature: Feature, _ name: String) throws {
        guard confirmed.contains(feature) else { throw SonyError.notConfirmed(name) }
    }
}
