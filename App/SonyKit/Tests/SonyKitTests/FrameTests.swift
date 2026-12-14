import Foundation
import Testing
@testable import SonyKit

/// One row of a golden file: id|data_type|sequence|payload|complete_frame
struct GoldenCase: CustomTestStringConvertible, Sendable {
    let id: String
    let type: DataType
    let sequence: UInt8
    let payload: [UInt8]
    let frame: [UInt8]

    var testDescription: String { id }

    static func load(_ name: String) throws -> [GoldenCase] {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "golden", subdirectory: "Fixtures"))
        return try String(contentsOf: url, encoding: .utf8)
            .split(separator: "\n")
            .filter { !$0.hasPrefix("#") && !$0.isEmpty }
            .map { line in
                let fields = line.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
                try #require(fields.count == 5, "bad golden row: \(line)")
                return GoldenCase(id: fields[0], type: DataType(rawValue: try #require(UInt8(fields[1], radix: 16))),
                                  sequence: try #require(UInt8(fields[2])), payload: try bytes(fields[3]), frame: try bytes(fields[4]))
            }
    }

    static func bytes(_ hex: String) throws -> [UInt8] {
        try hex.split(separator: " ").map { try #require(UInt8($0, radix: 16)) }
    }
}

// The same fixtures the C++ client was checked against: XM4 v1 frames cross-checked with GadgetBridge and an
// independent XM4 client, and v2 multipoint frames GadgetBridge verified on a WH-ULT900N.
@Suite("Golden frames")
struct GoldenFrameTests {
    static let cases = (try? GoldenCase.load("xm4_v1_frames")) ?? []
    static let multipointCases = (try? GoldenCase.load("ult900n_v2_multipoint")) ?? []

    @Test func fixturesLoaded() {
        #expect(Self.cases.count == 18)
        #expect(Self.multipointCases.count == 6)
    }

    @Test(arguments: cases + multipointCases)
    func encodesExactly(_ golden: GoldenCase) throws {
        let frame = try Frame.encode(golden.payload, type: golden.type, sequence: golden.sequence)
        #expect(frame.hex == golden.frame.hex)
    }

    @Test(arguments: cases + multipointCases)
    func decodesBack(_ golden: GoldenCase) throws {
        #expect(golden.frame.first == Frame.startMarker && golden.frame.last == Frame.endMarker)
        let message = try Frame.decode(Array(golden.frame.dropFirst().dropLast()))
        #expect(message == Message(dataType: golden.type, sequence: golden.sequence, payload: golden.payload))
    }
}

@Suite("Frame parsing")
struct FrameParsingTests {
    @Test func rejectsMalformedFrames() {
        #expect(throws: FrameError.tooShort) { try Frame.decode([]) }
        #expect(throws: FrameError.danglingEscape) { try Frame.decode([0x3d]) }
        #expect(throws: FrameError.unexpectedEscape(0x00)) { try Frame.decode([0x3d, 0x00]) }
        #expect(throws: FrameError.tooShort) { try Frame.decode([0x00, 0x00, 0x00]) }
        #expect(throws: FrameError.sizeExceedsData) { try Frame.decode([0x0c, 0, 0, 0, 0, 2, 0, 0]) }
        #expect(throws: FrameError.trailingData) { try Frame.decode([0x0c, 0, 0, 0, 0, 0, 0x0c, 0]) }
        #expect(throws: FrameError.badChecksum) { try Frame.decode([0x0c, 0, 0, 0, 0, 0, 0x00]) }
    }

    @Test func roundTripsEveryByteValueAndSequence() throws {
        // Every byte value, including the three that must be escaped, in every position class.
        let payload = (0...255).map(UInt8.init)
        for sequence in [UInt8(0), 1, 60, 61, 62, 255] {
            for type in [DataType.ack, .mdr, .mdr2, DataType(rawValue: 0x3e)] {
                let frame = try Frame.encode(payload, type: type, sequence: sequence)
                // A marker can only appear at the ends.
                #expect(!frame.dropFirst().dropLast().contains(Frame.startMarker))
                #expect(!frame.dropFirst().dropLast().contains(Frame.endMarker))
                #expect(try Frame.decode(Array(frame.dropFirst().dropLast())) == Message(dataType: type, sequence: sequence, payload: payload))
            }
        }
    }

    @Test func randomPayloadsRoundTrip() throws {
        var generator = SystemRandomNumberGenerator()
        for _ in 0..<500 {
            let payload = (0..<Int.random(in: 0...300, using: &generator)).map { _ in UInt8.random(in: 0...255, using: &generator) }
            let sequence = UInt8.random(in: 0...1, using: &generator)
            let frame = try Frame.encode(payload, type: .mdr, sequence: sequence)
            #expect(try Frame.decode(Array(frame.dropFirst().dropLast())).payload == payload)
        }
    }

    @Test func corruptingAnyByteIsDetected() throws {
        let frame = try Frame.encode([0x58, 0x00, 0xa0, 0x06, 0x0d, 0x08, 0x09, 0x0a, 0x0b, 0x0c], type: .mdr, sequence: 1)
        let body = Array(frame.dropFirst().dropLast())
        let original = try Frame.decode(body)
        for index in body.indices {
            for flip: UInt8 in [0x01, 0x80] {
                var corrupted = body
                corrupted[index] ^= flip
                let decoded = try? Frame.decode(corrupted)
                #expect(decoded != original, "flip at \(index) went unnoticed")
            }
        }
    }

    @Test func refusesFramesPastTheSizeLimit() throws {
        // 2048 bytes framed = markers (2) + header (6) + checksum (1) + payload, with no escapes.
        let largest = [UInt8](repeating: 0x01, count: Frame.maxSize - 9)
        #expect(try Frame.encode(largest, type: .mdr, sequence: 0).count == Frame.maxSize)
        #expect(throws: FrameError.tooLarge) { try Frame.encode(largest + [0x01], type: .mdr, sequence: 0) }
    }
}

@Suite("Stream decoding")
struct FrameDecoderTests {
    let ack = try! Frame.encode([], type: .ack, sequence: 1)
    let reply = try! Frame.encode([0x23, 0x00, 0x50, 0x00], type: .mdr, sequence: 0)

    @Test func dropsNoiseBeforeAFrame() throws {
        var decoder = FrameDecoder()
        let results = decoder.feed([0x00, 0x7f] + ack)
        #expect(results.count == 1)
        let message = try results[0].get()
        #expect(message.dataType == .ack)
    }

    @Test func splitsBackToBackFrames() throws {
        var decoder = FrameDecoder()
        let types = try decoder.feed(ack + reply).map { try $0.get().dataType }
        #expect(types == [.ack, .mdr])
    }

    @Test func joinsAFrameSplitAcrossChunks() throws {
        var decoder = FrameDecoder()
        #expect(decoder.feed(reply.prefix(5)).isEmpty)
        let results = decoder.feed(reply.dropFirst(5))
        let message = try #require(results.first).get()
        #expect(message.payload == [0x23, 0x00, 0x50, 0x00])
    }

    @Test func resyncsOnANewStartAfterATruncatedFrame() throws {
        var decoder = FrameDecoder()
        let results = decoder.feed(Array(reply.prefix(6)) + ack)
        #expect(results.count == 1)
        let message = try results[0].get()
        #expect(message.dataType == .ack)
    }

    @Test func dropsARunawayFrame() {
        var decoder = FrameDecoder()
        let results = decoder.feed([Frame.startMarker] + [UInt8](repeating: 0x01, count: Frame.maxSize + 1))
        #expect(results.count == 1)
        if case .failure(let error) = results[0] { #expect(error == .tooLarge) } else { Issue.record("expected tooLarge") }
        // And the next frame still decodes.
        #expect(decoder.feed(ack).count == 1)
    }
}
