import Foundation
import Synchronization

/// A byte link to a headset: the RFCOMM channel, or a simulated device.
public protocol Transport: AnyObject, Sendable {
    /// Bytes from the headset, in arrival order. Finishes when the link closes.
    var incoming: AsyncStream<[UInt8]> { get }
    /// Writes one complete frame.
    func write(_ bytes: [UInt8]) async throws
    func close() async
}

public enum SonyError: LocalizedError, Equatable, Sendable {
    case timedOut
    case noAcknowledgement
    case noMatchingReply
    case disconnected
    case writeFailed(Int32)
    case notConfirmed(String)
    case invalidArgument(String)
    case connectFailed(String)
    case refused(String)

    public var errorDescription: String? {
        switch self {
        case .timedOut: "The headphones didn't answer in time."
        case .noAcknowledgement: "The headphones didn't acknowledge the command."
        case .noMatchingReply: "The headphones didn't send the expected reply."
        case .disconnected: "The headphones disconnected."
        case .writeFailed(let status): String(format: "Couldn't send to the headphones (error 0x%08x).", UInt32(bitPattern: status))
        case .notConfirmed(let feature): "\(feature) isn't supported on these headphones."
        case .invalidArgument(let message), .connectFailed(let message), .refused(let message): message
        }
    }
}

/// Runs one async operation at a time, in arrival order. An actor alone doesn't give that: it lets other
/// calls in at every `await`, and a Sony command exchange spans several.
final class SerialGate: Sendable {
    private struct State {
        var busy = false
        var waiters: [CheckedContinuation<Void, Never>] = []
    }

    private let state = Mutex(State())

    func enter() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let runNow = state.withLock { state in
                if state.busy {
                    state.waiters.append(continuation)
                    return false
                }
                state.busy = true
                return true
            }
            if runNow { continuation.resume() }
        }
    }

    func leave() {
        let next = state.withLock { state -> CheckedContinuation<Void, Never>? in
            if state.waiters.isEmpty {
                state.busy = false
                return nil
            }
            return state.waiters.removeFirst()
        }
        next?.resume()
    }
}

/// The command/response layer over a transport: sequence numbers, ACKs both ways, and matching replies.
public actor Session {
    /// How long to wait for each frame. An unsupported inquiry simply never gets a reply, so this is also
    /// how long probing a missing feature costs.
    public let frameTimeout: Duration
    /// Frames read per exchange before giving up. The headset interleaves ACKs and unrelated notifications
    /// with the reply, so a few strays are normal.
    static let maxFramesPerExchange = 16

    private let transport: any Transport
    private let gate = SerialGate()
    private var decoder = FrameDecoder()
    private var inbox: [Message] = []
    private var waiter: (id: UInt64, continuation: CheckedContinuation<Message, any Error>, timeoutTask: Task<Void, Never>)?
    private var nextWaiterID: UInt64 = 0
    private var sequence: UInt8 = 0
    private var isClosed = false
    private var closeWaiters: [CheckedContinuation<Void, Never>] = []
    private var pump: Task<Void, Never>?

    public init(transport: any Transport, frameTimeout: Duration = .milliseconds(2500)) {
        self.transport = transport
        self.frameTimeout = frameTimeout
    }

    /// Starts reading from the transport. Call once, before the first command.
    public func start() {
        guard pump == nil else { return }
        let stream = transport.incoming
        pump = Task { [weak self] in
            for await chunk in stream {
                await self?.ingest(chunk)
            }
            await self?.linkClosed()
        }
    }

    public var closed: Bool { isClosed }

    /// Returns once the link has closed, from either end.
    public func waitUntilClosed() async {
        if isClosed { return }
        await withCheckedContinuation { closeWaiters.append($0) }
    }

    public func close() async {
        await transport.close()
        linkClosed()
    }

    /// Sends a command and waits for the headset's ACK.
    public func send(_ payload: [UInt8], table: DataType = .mdr) async throws {
        await gate.enter()
        defer { gate.leave() }
        try await transmit(payload, table: table)
        for _ in 0..<Self.maxFramesPerExchange {
            let message = try await nextMessage()
            if message.dataType == .ack {
                sequence = message.sequence
                return
            }
        }
        throw SonyError.noAcknowledgement
    }

    /// Sends an inquiry and returns the payload of the first reply on the same table whose command byte is
    /// `command` and, when given, whose second byte is `subtype` (for command families that share an opcode).
    public func request(_ payload: [UInt8], expecting command: UInt8, subtype: UInt8? = nil,
                        table: DataType = .mdr) async throws -> [UInt8] {
        await gate.enter()
        defer { gate.leave() }
        try await transmit(payload, table: table)
        for _ in 0..<Self.maxFramesPerExchange {
            let message = try await nextMessage()
            if message.dataType == .ack {
                sequence = message.sequence
                continue
            }
            if message.dataType == table, message.payload.first == command,
               subtype == nil || (message.payload.count >= 2 && message.payload[1] == subtype) {
                return message.payload
            }
        }
        throw SonyError.noMatchingReply
    }

    // MARK: - Internals

    private func transmit(_ payload: [UInt8], table: DataType) async throws {
        guard !isClosed else { throw SonyError.disconnected }
        // Anything that arrived before this command can't be its reply.
        inbox.removeAll()
        let frame = try Frame.encode(payload, type: table, sequence: sequence)
        // The headset's ACK carries the next sequence number; toggling covers an ACK that never comes.
        sequence ^= 1
        try await transport.write(frame)
    }

    private func ingest(_ chunk: [UInt8]) async {
        for result in decoder.feed(chunk) {
            guard case .success(let message) = result else { continue }
            // The headset resends every data frame until it's acknowledged, with the toggled sequence bit.
            // Both tables share the one counter.
            if message.dataType == .mdr || message.dataType == .mdr2,
               let ack = try? Frame.encode([], type: .ack, sequence: 1 &- message.sequence) {
                try? await transport.write(ack)
            }
            deliver(message)
        }
    }

    private func deliver(_ message: Message) {
        if let waiter {
            self.waiter = nil
            waiter.timeoutTask.cancel()
            waiter.continuation.resume(returning: message)
        } else {
            inbox.append(message)
            // Notifications pile up here between commands; only recent ones could matter.
            if inbox.count > 64 { inbox.removeFirst(inbox.count - 64) }
        }
    }

    private func nextMessage() async throws -> Message {
        if !inbox.isEmpty { return inbox.removeFirst() }
        if isClosed { throw SonyError.disconnected }
        nextWaiterID &+= 1
        let id = nextWaiterID
        let timeout = frameTimeout
        return try await withCheckedThrowingContinuation { continuation in
            let timeoutTask = Task { [weak self] in
                try? await Task.sleep(for: timeout)
                guard !Task.isCancelled else { return }
                await self?.expire(id)
            }
            waiter = (id, continuation, timeoutTask)
        }
    }

    private func expire(_ id: UInt64) {
        guard let waiter, waiter.id == id else { return }
        self.waiter = nil
        waiter.continuation.resume(throwing: SonyError.timedOut)
    }

    private func linkClosed() {
        guard !isClosed else { return }
        isClosed = true
        pump?.cancel()
        if let waiter {
            self.waiter = nil
            waiter.timeoutTask.cancel()
            waiter.continuation.resume(throwing: SonyError.disconnected)
        }
        for continuation in closeWaiters { continuation.resume() }
        closeWaiters.removeAll()
    }
}
