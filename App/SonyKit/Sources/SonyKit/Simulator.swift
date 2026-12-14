import Foundation

/// A fake headset at the byte level: it decodes each frame written to it, ACKs it the way real hardware does,
/// and sends back whatever the responder returns (nothing means the inquiry goes unanswered, like an
/// unsupported feature). Used by the tests and by the app's demo mode.
public final class ScriptedTransport: Transport, @unchecked Sendable {
    public typealias Responder = @Sendable (_ payload: [UInt8], _ table: DataType) -> [UInt8]?

    public let incoming: AsyncStream<[UInt8]>
    private let continuation: AsyncStream<[UInt8]>.Continuation
    private let responder: Responder
    private let lock = NSLock()
    private var decoder = FrameDecoder()
    private var deviceSequence: UInt8 = 0
    private var received: [Message] = []
    private var pendingNoise: [UInt8] = []
    private var pendingNotification: [UInt8]?

    public init(responder: @escaping Responder) {
        self.responder = responder
        (incoming, continuation) = AsyncStream.makeStream(of: [UInt8].self)
    }

    /// Every data frame the app sent, in order.
    public var requests: [Message] { lock.withLock { received } }
    /// Table 1 payloads the app sent.
    public var sentPayloads: [[UInt8]] { requests.filter { $0.dataType == .mdr }.map(\.payload) }

    public func sent(_ payload: [UInt8]) -> Bool { sentPayloads.contains(payload) }

    /// Transport noise to put in front of the next frame, as some RFCOMM stacks deliver.
    public func injectNoise(_ bytes: [UInt8]) { lock.withLock { pendingNoise = bytes } }

    /// An unsolicited table 1 frame to send before the next ACK.
    public func injectNotificationBeforeNextAck(_ payload: [UInt8]) { lock.withLock { pendingNotification = payload } }

    public func write(_ bytes: [UInt8]) async throws {
        let outgoing: [[UInt8]] = lock.withLock {
            var out: [[UInt8]] = []
            for case .success(let message) in decoder.feed(bytes) where message.dataType != .ack {
                received.append(message)
                if let notification = pendingNotification {
                    pendingNotification = nil
                    out.append(frame(notification, table: .mdr))
                }
                out.append(try! Frame.encode([], type: .ack, sequence: 1 &- message.sequence))
                if let reply = responder(message.payload, message.dataType) {
                    out.append(frame(reply, table: message.dataType))
                }
            }
            if !pendingNoise.isEmpty, !out.isEmpty {
                out[0] = pendingNoise + out[0]
                pendingNoise = []
            }
            return out
        }
        for chunk in outgoing { continuation.yield(chunk) }
    }

    /// Sends an unsolicited frame now, as the headset does when its own buttons change something.
    public func notify(_ payload: [UInt8], table: DataType = .mdr) {
        let chunk = lock.withLock { frame(payload, table: table) }
        continuation.yield(chunk)
    }

    public func close() async {
        continuation.finish()
    }

    private func frame(_ payload: [UInt8], table: DataType) -> [UInt8] {
        defer { deviceSequence ^= 1 }
        return try! Frame.encode(payload, type: table, sequence: deviceSequence)
    }
}

/// A simulated WH-1000XM5 with working state, for the demo mode: everything the app shows can be changed, and
/// the multipoint list holds this Mac and a phone.
public final class SimulatedXM5: @unchecked Sendable {
    public static let modelName = "WH-1000XM5"

    private let lock = NSLock()
    private var ambientOn = true
    private var ambientIsAmbient = false
    private var focusOnVoice = false
    private var ambientLevel = 12
    private var battery: UInt8 = 80
    private var preset = EQPreset.off.rawValue
    private var customBands: [Int] = [2, 0, -1, 1, 3]
    private var customBass = 3
    private var dsee = true
    private var autoPowerOff = AutoPowerOff.whenTakenOff
    private var speakToChat = false
    private var multipoint = true
    private var pinned = false
    private var playbackSlot = 1
    private var devices: [(address: String, name: String, slot: UInt8, cod: Int)]

    public init(hostAddress: String?) {
        devices = [
            (hostAddress ?? "F0:2F:4B:11:22:33", "MacBook Pro", 1, 0x1C010C),
            ("4C:7C:5F:AA:BB:CC", "iPhone 17 Pro", 2, 0x7A020C),
            ("38:F9:D3:44:55:66", "iPad", 0, 0xFFFFFF),
        ]
    }

    public func makeTransport() -> ScriptedTransport {
        ScriptedTransport { [self] payload, table in respond(payload, table: table) }
    }

    /// Flips noise cancelling and ambient sound, as the headset's own button does.
    public func pressNoiseButton() {
        lock.withLock {
            if !ambientOn {
                ambientOn = true
                ambientIsAmbient = false
            } else if ambientIsAmbient {
                ambientOn = false
            } else {
                ambientIsAmbient = true
            }
        }
    }

    private static let presetCurves: [UInt8: [Int]] = [
        0x10: [-2, -1, 1, 3, 4], 0x11: [3, 0, 1, 2, 2], 0x12: [1, 2, 0, -2, -3], 0x13: [-1, 1, 0, -2, -4],
        0x14: [-2, 0, 3, 2, 0], 0x15: [-3, -2, 0, 3, 6], 0x16: [5, 2, 0, -1, -1], 0x17: [-4, 2, 4, 1, -3],
    ]

    private func eqReply() -> [UInt8] {
        let (bass, bands): (Int, [Int]) = switch preset {
        case EQPreset.manual.rawValue: (customBass, customBands)
        case EQPreset.off.rawValue: (0, [0, 0, 0, 0, 0])
        default: (preset == 0x16 ? 6 : 0, Self.presetCurves[preset] ?? [0, 0, 0, 0, 0])
        }
        return [0x57, 0x00, preset, 0x06, UInt8(bass + 10)] + bands.map { UInt8($0 + 10) }
    }

    private func devicesReply() -> [UInt8] {
        var out: [UInt8] = [0x37, 0x02, UInt8(devices.count)]
        for device in devices {
            out += Array(device.address.utf8) + [device.slot, UInt8(device.cod >> 16 & 0xff), UInt8(device.cod >> 8 & 0xff), UInt8(device.cod & 0xff)]
            out += [UInt8(device.name.utf8.count)] + Array(device.name.utf8)
        }
        return out + [UInt8(playbackSlot)]
    }

    private func respond(_ p: [UInt8], table: DataType) -> [UInt8]? {
        lock.withLock {
            if table == .mdr2 { return respondTable2(p) }
            switch (p.first, p.count >= 2 ? p[1] : nil) {
            case (0x00, _): return [0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00]
            case (0x66, 0x17):
                return [0x67, 0x17, 0x01, ambientOn ? 1 : 0, ambientIsAmbient ? 1 : 0, focusOnVoice ? 1 : 0, UInt8(ambientLevel)]
            case (0x68, 0x17) where p.count >= 7:
                ambientOn = p[3] != 0
                ambientIsAmbient = p[4] != 0
                focusOnVoice = p[5] != 0
                ambientLevel = Int(p[6])
                return nil
            case (0x22, 0x00): return [0x23, 0x00, battery, 0x00]
            case (0x56, 0x00): return eqReply()
            case (0x58, 0x00) where p.count >= 10:
                preset = EQPreset.manual.rawValue
                customBass = Int(p[4]) - 10
                customBands = p[5..<10].map { Int($0) - 10 }
                return nil
            case (0x58, 0x00) where p.count >= 3:
                preset = p[2]
                return nil
            case (0xe6, 0x01): return [0xe7, 0x01, dsee ? 1 : 0]
            case (0xe8, 0x01) where p.count >= 3:
                dsee = p[2] != 0
                return nil
            case (0x04, 0x02): return [0x05, 0x02, 0x05] + Array("3.1.2".utf8)
            case (0x04, 0x03): return [0x05, 0x03, 0x30, 0x03] // premium series, silver
            case (0x12, 0x02): return [0x13, 0x02, 0x10]
            case (0x26, 0x05):
                let code = autoPowerOff.code
                return [0x27, 0x05, code.0, code.1]
            case (0x28, 0x05) where p.count >= 4:
                autoPowerOff = AutoPowerOff(code: p[2], p[3])
                return nil
            case (0xf6, 0x0c): return [0xf7, 0x0c, speakToChat ? 0 : 1, 0x01]
            case (0xf8, 0x0c) where p.count >= 3:
                speakToChat = p[2] == 0
                return nil
            case (0xd0, 0xd1):
                let name = Array("MULTIPOINT_SETTING".utf8)
                return [0xd1, 0xd1, 0x00, 0x00, UInt8(name.count)] + name + [0x00]
            case (0xd0, _): return [0xd1, p[1], 0x01, 0x00, 0x00, 0x00]
            case (0xd6, 0xd1): return [0xd7, 0xd1, 0x00, multipoint ? 0x00 : 0x01]
            case (0xd8, 0xd1) where p.count >= 4:
                multipoint = p[3] == 0
                return nil
            default: return nil
            }
        }
    }

    private func respondTable2(_ p: [UInt8]) -> [UInt8]? {
        switch (p.first, p.count >= 2 ? p[1] : nil) {
        case (0x06, 0x00): return [0x07, 0x00, 0x02, 0x32, 0x00, 0x31, 0x00]
        case (0x36, 0x02): return devicesReply()
        case (0x36, 0x01): return [0x37, 0x01, pinned ? 0x00 : 0x01]
        case (0x38, 0x01) where p.count >= 3:
            pinned = p[2] == 0x00
            return [0x39, 0x01, p[2], 0x00]
        case (0x3c, 0x01):
            let address = String(decoding: p[2...], as: UTF8.self)
            guard let device = devices.first(where: { $0.address == address && $0.slot != 0 }) else {
                return [0x3d, 0x01, 0x03] + Array(address.utf8)
            }
            playbackSlot = Int(device.slot)
            return [0x3d, 0x01, 0x00] + Array(address.utf8)
        default: return nil
        }
    }
}
