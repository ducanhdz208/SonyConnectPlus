// Sony's framing layer, shared by both protocol generations.
//
// Wire format: START ESCAPE(<type> <seq> <size, 4 bytes BE> <payload> <checksum>) END
// The checksum is the byte sum of everything before it (unescaped). 60/61/62 never appear raw inside a frame:
// they're sent as 61 followed by 44/45/46, so a START byte can only ever begin a frame.

/// The frame's data type byte. Only a few are used, but unknown values are kept rather than rejected.
public struct DataType: RawRepresentable, Hashable, Sendable, CustomStringConvertible {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }

    public static let data = DataType(rawValue: 0x00)
    public static let ack = DataType(rawValue: 0x01)
    /// Command table 1: almost every headphone setting.
    public static let mdr = DataType(rawValue: 0x0c)
    /// Command table 2 (v2 devices only): multipoint and paired-device management.
    public static let mdr2 = DataType(rawValue: 0x0e)

    public var description: String {
        switch self {
        case .ack: "ACK"
        case .mdr: "T1"
        case .mdr2: "T2"
        default: String(format: "type %02x", rawValue)
        }
    }
}

public struct Message: Equatable, Sendable {
    public var dataType: DataType
    public var sequence: UInt8
    /// The command bytes, unescaped. Empty for a bare ACK.
    public var payload: [UInt8]

    public init(dataType: DataType, sequence: UInt8, payload: [UInt8]) {
        self.dataType = dataType
        self.sequence = sequence
        self.payload = payload
    }
}

public enum FrameError: Error, Equatable, Sendable {
    case danglingEscape
    case unexpectedEscape(UInt8)
    case tooShort
    case sizeExceedsData
    case trailingData
    case badChecksum
    case tooLarge
}

public enum Frame {
    public static let startMarker: UInt8 = 62
    public static let endMarker: UInt8 = 60
    static let escapeMarker: UInt8 = 61
    /// The largest frame (markers included) the protocol sends in one piece. Bigger ones would be chunked,
    /// which nothing here needs.
    public static let maxSize = 2048

    public static func encode(_ payload: [UInt8], type: DataType, sequence: UInt8) throws(FrameError) -> [UInt8] {
        var body: [UInt8] = [type.rawValue, sequence]
        let size = UInt32(payload.count)
        body += [UInt8(size >> 24 & 0xff), UInt8(size >> 16 & 0xff), UInt8(size >> 8 & 0xff), UInt8(size & 0xff)]
        body += payload
        body.append(checksum(body))

        let frame = [startMarker] + escape(body) + [endMarker]
        guard frame.count <= maxSize else { throw .tooLarge }
        return frame
    }

    /// Decodes the bytes between a START and an END marker.
    public static func decode(_ escapedBody: [UInt8]) throws(FrameError) -> Message {
        let body = try unescape(escapedBody)
        // type + seq + 4 size bytes + checksum, before any payload.
        guard body.count >= 7 else { throw .tooShort }

        let size = Int(body[2]) << 24 | Int(body[3]) << 16 | Int(body[4]) << 8 | Int(body[5])
        guard size <= body.count - 7 else { throw .sizeExceedsData }
        guard size == body.count - 7 else { throw .trailingData }
        guard body[6 + size] == checksum(body[0..<(6 + size)]) else { throw .badChecksum }

        return Message(dataType: DataType(rawValue: body[0]), sequence: body[1], payload: Array(body[6..<(6 + size)]))
    }

    static func checksum(_ bytes: some Collection<UInt8>) -> UInt8 {
        bytes.reduce(0, &+)
    }

    static func escape(_ bytes: [UInt8]) -> [UInt8] {
        var out: [UInt8] = []
        out.reserveCapacity(bytes.count)
        for byte in bytes {
            switch byte {
            case 60, 61, 62: out += [escapeMarker, byte - 16]
            default: out.append(byte)
            }
        }
        return out
    }

    static func unescape(_ bytes: [UInt8]) throws(FrameError) -> [UInt8] {
        var out: [UInt8] = []
        out.reserveCapacity(bytes.count)
        var index = 0
        while index < bytes.count {
            let byte = bytes[index]
            if byte == escapeMarker {
                guard index + 1 < bytes.count else { throw .danglingEscape }
                let escaped = bytes[index + 1]
                guard (44...46).contains(escaped) else { throw .unexpectedEscape(escaped) }
                out.append(escaped + 16)
                index += 2
            } else {
                out.append(byte)
                index += 1
            }
        }
        return out
    }
}

/// Splits a byte stream into frames. Bytes outside a frame are dropped, and a START in the middle of a frame
/// restarts it: since 62 is always escaped inside a frame, that can only mean the earlier one was cut short.
/// That resync is what keeps one garbled chunk from breaking every later command.
public struct FrameDecoder: Sendable {
    private var current: [UInt8]?

    public init() {}

    public mutating func feed(_ bytes: some Sequence<UInt8>) -> [Result<Message, FrameError>] {
        var results: [Result<Message, FrameError>] = []
        for byte in bytes {
            if byte == Frame.startMarker {
                current = []
            } else if current != nil {
                if byte == Frame.endMarker {
                    results.append(Result { () throws(FrameError) in try Frame.decode(current!) })
                    current = nil
                } else {
                    current!.append(byte)
                    if current!.count > Frame.maxSize {
                        results.append(.failure(.tooLarge))
                        current = nil
                    }
                }
            }
        }
        return results
    }
}

extension Array where Element == UInt8 {
    /// "3e 0c 00" style, as the diagnostics and the old app's logs print frames.
    public var hex: String {
        map { String(format: "%02x", $0) }.joined(separator: " ")
    }
}
