import Testing
@testable import SonyKit

/// A headset on a scripted transport. Unanswered inquiries time out quickly so probing stays fast.
private func headset(_ name: String, _ version: ProtocolVersion,
                     responder: @escaping ScriptedTransport.Responder) async -> (SonyHeadphones, ScriptedTransport) {
    let transport = ScriptedTransport(responder: responder)
    let session = Session(transport: transport, frameTimeout: .milliseconds(60))
    await session.start()
    return (SonyHeadphones(session: session, protocolVersion: version, modelName: name), transport)
}

private let multipointName = Array("MULTIPOINT_SETTING".utf8)

@Suite("WH-1000XM4 (v1)")
struct V1Tests {
    // Replies as an XM4 sends them.
    static let responder: ScriptedTransport.Responder = { p, _ in
        switch (p.first, p.count > 1 ? p[1] : nil) {
        case (0x00, _): [0x01, 0x00, 0x40, 0x10]
        case (0x04, _): [0x05, 0x02, 0x05] + Array("3.0.1".utf8)
        case (0x10, _): [0x11, 0x00, 87, 0x00]
        case (0x18, _): [0x19, 0x00, 0x10]
        case (0x56, _): [0x57, 0x01, 0x10, 0x06, 10, 10, 10, 10, 10, 10]
        case (0xe6, _): [0xe7, 0x02, 0x00, 0x01]
        case (0x66, _): [0x67, 0x02, 0x11, 0x02, 0x02, 0x01, 0x00, 0x00]
        case (0xf6, 0x04): [0xf7, 0x04, 0x01, 0x01, 0x01]
        case (0xf6, 0x05): [0xf7, 0x05, 0x01, 0x01]
        default: nil
        }
    }

    @Test func readsEverythingWithV1Commands() async throws {
        let (xm4, device) = await headset("WH-1000XM4", .v1, responder: Self.responder)
        // RFCOMM can deliver noise before a start marker; it must not reach the checksummed frame.
        device.injectNoise([0x00, 0x7f])
        try await xm4.initialize()

        let ambient = try #require(try await xm4.readAmbient())
        #expect(ambient.mode == .noiseCancelling)
        #expect(ambient.level == 0)
        #expect(try await xm4.readBattery()?.level == 87)
        let eq = try #require(try await xm4.readEqualizer())
        #expect(eq.preset == .bright && eq.bands == [0, 0, 0, 0, 0] && eq.clearBass == 0)
        #expect(try await xm4.readDsee() == true)

        let caps = await xm4.probeCapabilities()
        #expect(caps.firmware == "3.0.1")
        #expect(caps.codec == "LDAC")
        #expect(caps.autoPowerOff == .thirtyMinutes)
        #expect(caps.speakToChat == true)

        #expect(device.sent([0x10, 0x00]), "XM4 battery must use the v1 inquiry 10 00")
        // 0x22 is the v2 battery inquiry, and POWER OFF on v1.
        #expect(!device.sentPayloads.contains { $0.first == 0x22 })
    }

    @Test func writesAmbientEqualizerAndSettingsInV1Layout() async throws {
        let (xm4, device) = await headset("WH-1000XM4", .v1, responder: Self.responder)
        _ = try await xm4.readAmbient()
        _ = try await xm4.readEqualizer()
        _ = try await xm4.readDsee()
        _ = await xm4.probeCapabilities()

        try await xm4.writeAmbient(AmbientState(mode: .ambient, level: 20, focusOnVoice: false))
        #expect(device.sentPayloads.last == [0x68, 0x02, 0x11, 0x02, 0x00, 0x01, 0x00, 0x14])
        // Level 1 is ambient sound, not wind/noise cancelling.
        try await xm4.writeAmbient(AmbientState(mode: .ambient, level: 1, focusOnVoice: false))
        #expect(device.sentPayloads.last == [0x68, 0x02, 0x11, 0x02, 0x00, 0x01, 0x00, 0x01])
        try await xm4.writeAmbient(AmbientState(mode: .noiseCancelling, level: 7, focusOnVoice: false))
        #expect(device.sentPayloads.last == [0x68, 0x02, 0x11, 0x02, 0x02, 0x01, 0x00, 0x00])

        _ = try await xm4.setCustomEqualizer(bands: [-2, -1, 0, 1, 2], clearBass: 3)
        #expect(device.sentPayloads.last == [0x58, 0x01, 0xff, 0x06, 0x0d, 0x08, 0x09, 0x0a, 0x0b, 0x0c])

        // A notification arriving before the ACK must not be mistaken for it.
        device.injectNotificationBeforeNextAck([0x67, 0x02, 0x11, 0x02, 0x02, 0x01, 0x00, 0x00])
        try await xm4.setDsee(false)
        #expect(device.sentPayloads.last == [0xe8, 0x02, 0x00, 0x00])

        try await xm4.setSpeakToChat(false)
        #expect(device.sentPayloads.last == [0xf8, 0x05, 0x01, 0x00])
    }

    @Test func neverTouchesMultipoint() async throws {
        let (xm4, device) = await headset("WH-1000XM4", .v1, responder: Self.responder)
        let state = await xm4.readMultipoint()
        #expect(state.multipointEnabled == nil && state.devices == nil)
        await #expect(throws: SonyError.self) { try await xm4.setMultipoint(true) }
        #expect(!device.sentPayloads.contains { [0xd0, 0xd6, 0xd8, 0x98].contains($0.first) })
    }

    @Test func powersOffWithTheV1Command() async throws {
        let (xm4, device) = await headset("WH-1000XM4", .v1, responder: Self.responder)
        try await xm4.powerOff()
        #expect(device.sentPayloads.last == [0x22, 0x00, 0x01])
    }
}

@Suite("v2 headsets")
struct V2Tests {
    @Test func writesXM5AmbientLayout() async throws {
        let (xm5, device) = await headset("WH-1000XM5", .v2) { _, _ in nil }
        try await xm5.writeAmbient(AmbientState(mode: .noiseCancelling, level: 7, focusOnVoice: true))
        #expect(device.sentPayloads.last == [0x68, 0x17, 0x01, 0x01, 0x00, 0x00, 0x01])
        try await xm5.writeAmbient(AmbientState(mode: .ambient, level: 7, focusOnVoice: true))
        #expect(device.sentPayloads.last == [0x68, 0x17, 0x01, 0x01, 0x01, 0x01, 0x07])
        // Off keeps the previous mode's type and level, as the old client sent it.
        try await xm5.writeAmbient(AmbientState(mode: .off, level: 7, focusOnVoice: true))
        #expect(device.sentPayloads.last == [0x68, 0x17, 0x01, 0x00, 0x01, 0x01, 0x07])
    }

    @Test func ignoresAZeroedAmbientReply() async throws {
        let (xm5, _) = await headset("WH-1000XM5", .v2) { p, _ in
            p == [0x66, 0x17] ? [0x67, 0x17, 0x00, 0x00, 0x00, 0x00, 0x00] : nil
        }
        #expect(try await xm5.readAmbient() == nil)
    }

    @Test func readsTheModelColour() async throws {
        let (xm5, device) = await headset("WH-1000XM5", .v2) { p, _ in
            p == [0x04, 0x03] ? [0x05, 0x03, 0x30, 0x03] : nil
        }
        #expect(await xm5.readModelColor()?.family == .silver)
        #expect(device.sent([0x04, 0x03]))
        #expect(ModelColor(rawValue: 0x12).family == .white)
        #expect(ModelColor(rawValue: 0x00).family == nil)

        // v1 never gets the inquiry.
        let (xm4, v1Device) = await headset("WH-1000XM4", .v1) { _, _ in nil }
        #expect(await xm4.readModelColor() == nil)
        #expect(v1Device.sentPayloads.isEmpty)
    }

    @Test func readsXM5SingleBattery() async throws {
        let (xm5, device) = await headset("WH-1000XM5", .v2) { p, _ in
            p == [0x22, 0x00] ? [0x23, 0x00, 0x46, 0x01] : nil
        }
        let battery = try #require(try await xm5.readBattery())
        #expect(battery.level == 70 && battery.charging && !battery.isDual)
        #expect(device.sentPayloads == [[0x22, 0x00]], "an over-ear headset shouldn't be probed for earbuds first")
    }

    @Test func readsEarbudBatteriesFromALongerReply() async throws {
        // WF-1000XM5 frames: right bud docked, case at 100%. Replies are longer than the documented layout.
        let (buds, device) = await headset("WF-1000XM5", .v2) { p, _ in
            switch p {
            case [0x22, 0x09]: [0x23, 0x09, 0x64, 0x00, 0x00, 0x00, 0x64, 0x64]
            case [0x22, 0x0a]: [0x23, 0x0a, 0x64, 0x00, 0x1e]
            default: nil
            }
        }
        let battery = try #require(try await buds.readBattery())
        #expect(battery.isDual)
        #expect(battery.left == 100 && battery.right == nil)
        #expect(battery.level == 100)
        #expect(battery.caseLevel == 100)
        #expect(device.sentPayloads.first == [0x22, 0x09])
    }

    @Test func handlesWH1000XM6Layouts() async throws {
        let (xm6, device) = await headset("WH-1000XM6", .v2) { p, _ in
            switch p {
            case [0x66, 0x17]: [0x67, 0x17, 0x00, 0x00, 0x00, 0x00, 0x00]
            case [0x66, 0x19]: [0x67, 0x19, 0x01, 0x01, 0x01, 0x00, 0x0a, 0x00, 0x00]
            case [0x56, 0x04]: [0x57, 0x04, 0xa0, 0x0a, 6, 6, 6, 6, 6, 6, 6, 6, 6, 12]
            default: nil
            }
        }
        let ambient = try #require(try await xm6.readAmbient())
        #expect(device.sent([0x66, 0x19]) && !device.sent([0x66, 0x17]))
        #expect(ambient == AmbientState(mode: .ambient, level: 10, focusOnVoice: false))

        let eq = try #require(try await xm6.readEqualizer())
        #expect(eq.isTenBand && eq.preset == .manual)
        #expect(eq.bands == [6, 6, 6, 6, 6, 6, 6, 6, 6, 12])

        _ = try await xm6.setCustomEqualizer(bands: [0, 1, 2, 3, 4, 5, 6, 7, 8, 13], clearBass: 5)
        #expect(device.sentPayloads.last == [0x58, 0x04, 0xa0, 0x0a, 0, 1, 2, 3, 4, 5, 6, 7, 8, 12])
        _ = try await xm6.setEqualizerPreset(.off)
        #expect(device.sent([0x58, 0x04, 0x00, 0x00]))
    }

    @Test func refusesSettingsTheHeadsetNeverConfirmed() async throws {
        let (xm5, device) = await headset("WH-1000XM5", .v2) { _, _ in nil }
        _ = await xm5.probeCapabilities()
        await #expect(throws: SonyError.notConfirmed("Speak-to-Chat")) { try await xm5.setSpeakToChat(false) }
        await #expect(throws: SonyError.notConfirmed("The equalizer")) { try await xm5.setEqualizerPreset(.bright) }
        await #expect(throws: SonyError.notConfirmed("Auto power-off")) { try await xm5.setAutoPowerOff(.off) }
        #expect(!device.sentPayloads.contains { [0xf8, 0x58, 0x28].contains($0.first) })
    }

    @Test func powersOffWithTheV2Command() async throws {
        let (xm5, device) = await headset("WH-1000XM5", .v2) { _, _ in nil }
        try await xm5.powerOff()
        #expect(device.sentPayloads.last == [0x24, 0x03, 0x01])
    }

    @Test func powerOffSucceedsWhenTheLinkDropsBeforeTheAck() async throws {
        let transport = ScriptedTransport { _, _ in nil }
        let session = Session(transport: transport, frameTimeout: .milliseconds(60))
        await session.start()
        let xm5 = SonyHeadphones(session: session, protocolVersion: .v2, modelName: "WH-1000XM5")
        await transport.close()
        await session.waitUntilClosed()
        // Already gone: nothing is sent, but powering off a headset that's off isn't an error.
        try await xm5.powerOff()
    }
}

@Suite("Multipoint")
struct MultipointTests {
    // "Connect to 2 devices" on a WH-ULT900N, as GadgetBridge verified on hardware: slot D1, inverted enable bit.
    @Test func findsAndWritesTheMultipointSetting() async throws {
        let (ult, device) = await headset("ULT WEAR", .v2) { p, _ in
            switch p {
            case [0xd0, 0xd1, 0x01]: [0xd1, 0xd1, 0x00, 0x00, UInt8(multipointName.count)] + multipointName + [0x00]
            case [0xd6, 0xd1]: [0xd7, 0xd1, 0x00, 0x00]
            default: nil
            }
        }
        _ = await ult.probeCapabilities()
        let state = await ult.readMultipoint()
        #expect(state.multipointEnabled == true)

        try await ult.setMultipoint(false)
        #expect(Array(device.sentPayloads.suffix(2)) == [[0xd8, 0xd1, 0x00, 0x01], [0x98, 0x00, 0x06, 0x01]])
        try await ult.setMultipoint(true)
        #expect(Array(device.sentPayloads.suffix(2)) == [[0xd8, 0xd1, 0x00, 0x00], [0x98, 0x00, 0x06, 0x01]])
    }

    @Test func parsesThePairedDeviceList() throws {
        var reply: [UInt8] = [0x37, 0x02, 0x02]
        reply += Array("AA:BB:CC:DD:EE:FF".utf8) + [0x01, 0x1C, 0x01, 0x0C, 0x03] + Array("Mac".utf8)
        reply += Array("11:22:33:44:55:66".utf8) + [0x02, 0x7A, 0x02, 0x0C, 0x06] + Array("iPhone".utf8)
        reply += [0x02]
        let devices = try #require(SonyHeadphones.parsePairedDevices(reply, withClassOfDevice: true))
        #expect(devices.map(\.name) == ["Mac", "iPhone"])
        #expect(devices.map(\.kind) == [.computer, .phone])
        #expect(devices.map(\.playback) == [false, true])
        // One byte too many or too few rejects the whole list.
        #expect(SonyHeadphones.parsePairedDevices(reply + [0x00], withClassOfDevice: true) == nil)
        #expect(SonyHeadphones.parsePairedDevices(Array(reply.dropLast()), withClassOfDevice: true) == nil)
    }

    @Test func switchesAndFixesPlaybackOnTheSimulatedXM5() async throws {
        let simulated = SimulatedXM5(hostAddress: "F0:2F:4B:11:22:33")
        let transport = simulated.makeTransport()
        let session = Session(transport: transport, frameTimeout: .milliseconds(60))
        await session.start()
        let xm5 = SonyHeadphones(session: session, protocolVersion: .v2, modelName: SimulatedXM5.modelName)
        try await xm5.initialize()

        var state = await xm5.readMultipoint()
        #expect(state.devices?.count == 3)
        #expect(state.multipointEnabled == true)
        #expect(state.playbackPinned == false)
        #expect(state.devices?.first(where: \.playback)?.name == "MacBook Pro")

        state = try await xm5.switchPlayback(to: "4C:7C:5F:AA:BB:CC", fix: true)
        #expect(state.devices?.first(where: \.playback)?.name == "iPhone 17 Pro")
        #expect(state.playbackPinned == true)
        #expect(transport.requests.filter { $0.dataType == .mdr2 }.contains { $0.payload.first == 0x3c })

        // A plain switch ends with playback free again.
        state = try await xm5.switchPlayback(to: "F0:2F:4B:11:22:33", fix: false)
        #expect(state.devices?.first(where: \.playback)?.name == "MacBook Pro")
        #expect(state.playbackPinned == false)

        await #expect(throws: SonyError.self) { try await xm5.switchPlayback(to: "38:F9:D3:44:55:66", fix: false) }
        // Multipoint writes go on table 2, never table 1 (where 0x3c is a firmware-update command).
        #expect(!transport.sentPayloads.contains { (0x30...0x3f).contains($0.first ?? 0) })
    }
}
