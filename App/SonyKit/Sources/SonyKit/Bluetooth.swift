import Foundation
@preconcurrency import IOBluetooth

/// A paired Bluetooth device, as listed by macOS.
public struct PairedHeadset: Identifiable, Hashable, Sendable {
    /// IOBluetooth's form, "aa-bb-cc-dd-ee-ff".
    public let address: String
    public let name: String
    /// Connected at the system level. Headsets connected only for audio or BLE can report false.
    public let isConnected: Bool

    public var id: String { address }
    public var looksLikeSony: Bool { Headsets.looksLikeSony(name) }
}

@MainActor
public enum Headsets {
    /// Every paired device, connected ones first.
    public static func paired() -> [PairedHeadset] {
        devices().map { PairedHeadset(address: $0.addressString ?? "", name: $0.nameOrAddress ?? "Unknown device", isConnected: $0.isConnected()) }
            .filter { !$0.address.isEmpty }
            .sorted { $0.isConnected && !$1.isConnected }
    }

    /// The Sony headset to connect to without asking: a connected one, else any paired one.
    public static func preferred() -> PairedHeadset? {
        let sony = paired().filter(\.looksLikeSony)
        return sony.first(where: \.isConnected) ?? sony.first
    }

    nonisolated static func looksLikeSony(_ name: String) -> Bool {
        ["WH-", "WF-", "WI-", "MDR-", "XB", "LinkBuds", "ULT"].contains { name.contains($0) }
    }

    /// This Mac's Bluetooth address as the headset reports addresses: "AA:BB:CC:DD:EE:FF".
    public static var hostAddress: String? {
        IOBluetoothHostController.default()?.addressAsString().map(normalizedAddress)
    }

    nonisolated public static func normalizedAddress(_ address: String) -> String {
        address.uppercased().replacingOccurrences(of: "-", with: ":")
    }

    static func device(address: String) -> IOBluetoothDevice? {
        devices().first { $0.addressString == address } ?? IOBluetoothDevice(addressString: address)
    }

    private static func devices() -> [IOBluetoothDevice] {
        (IOBluetoothDevice.pairedDevices() ?? []).compactMap { $0 as? IOBluetoothDevice }
    }

    /// Opens the Sony control channel. Tries the v1 service first and falls back to v2, which also tells us
    /// which protocol generation the headset speaks.
    public static func connect(to headset: PairedHeadset) async throws -> (RFCOMMTransport, ProtocolVersion) {
        guard let device = device(address: headset.address) else {
            throw SonyError.connectFailed("\(headset.name) isn't paired with this Mac.")
        }
        if !device.isConnected() {
            device.openConnection()
        }

        var version = ProtocolVersion.v1
        var record = device.getServiceRecord(for: IOBluetoothSDPUUID(bytes: ServiceUUID.v1, length: 16))
        if record == nil {
            version = .v2
            record = device.getServiceRecord(for: IOBluetoothSDPUUID(bytes: ServiceUUID.v2, length: 16))
        }
        guard let record else {
            throw SonyError.connectFailed("\(headset.name) doesn't offer Sony's control service. Is it a supported Sony headset, and connected in Bluetooth settings?")
        }
        var channelID: BluetoothRFCOMMChannelID = 0
        guard record.getRFCOMMChannelID(&channelID) == kIOReturnSuccess else {
            throw SonyError.connectFailed("Found Sony's service on \(headset.name), but it has no RFCOMM channel.")
        }

        let transport = RFCOMMTransport()
        var channel: IOBluetoothRFCOMMChannel?
        let status = device.openRFCOMMChannelAsync(&channel, withChannelID: channelID, delegate: transport)
        guard status == kIOReturnSuccess, let channel else {
            throw SonyError.connectFailed(String(format: "Couldn't open the control channel (error 0x%08x).", UInt32(bitPattern: status)))
        }
        transport.attach(channel)
        try await transport.waitUntilOpen()
        return (transport, version)
    }
}

/// The RFCOMM channel to a headset. IOBluetooth delivers its callbacks on the main run loop.
public final class RFCOMMTransport: NSObject, Transport, IOBluetoothRFCOMMChannelDelegate, @unchecked Sendable {
    public let incoming: AsyncStream<[UInt8]>
    private let continuation: AsyncStream<[UInt8]>.Continuation
    // Writes block until sent, so they run off the main thread, one at a time.
    private let writeQueue = DispatchQueue(label: "SonyKit.RFCOMM.write")
    private let lock = NSLock()
    private var channel: IOBluetoothRFCOMMChannel?
    private var openStatus: IOReturn?

    override init() {
        (incoming, continuation) = AsyncStream.makeStream(of: [UInt8].self, bufferingPolicy: .bufferingNewest(256))
        super.init()
    }

    fileprivate func attach(_ channel: IOBluetoothRFCOMMChannel) {
        lock.withLock { self.channel = channel }
    }

    /// SDP, link setup and sometimes encryption renegotiation can take a few seconds.
    @MainActor
    fileprivate func waitUntilOpen(timeout: Duration = .seconds(8)) async throws {
        let deadline = ContinuousClock.now + timeout
        while ContinuousClock.now < deadline {
            let (channel, status) = lock.withLock { (self.channel, openStatus) }
            if let status, status != kIOReturnSuccess {
                await close()
                throw SonyError.connectFailed(String(format: "The headphones refused the control channel (error 0x%08x).", UInt32(bitPattern: status)))
            }
            guard let channel else { throw SonyError.disconnected }
            if channel.isOpen() { return }
            try await Task.sleep(for: .milliseconds(100))
        }
        await close()
        throw SonyError.connectFailed("Connecting timed out. Keep audio playing and try again: Sony headsets drop the control link when idle.")
    }

    public func write(_ bytes: [UInt8]) async throws {
        guard let channel = lock.withLock({ self.channel }) else { throw SonyError.disconnected }
        let box = ChannelBox(channel: channel)
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            writeQueue.async {
                var data = bytes
                let status = data.withUnsafeMutableBytes { buffer in
                    box.channel.writeSync(buffer.baseAddress, length: UInt16(buffer.count))
                }
                if status == kIOReturnSuccess {
                    continuation.resume()
                } else {
                    continuation.resume(throwing: SonyError.writeFailed(status))
                }
            }
        }
    }

    public func close() async {
        let channel = lock.withLock {
            defer { self.channel = nil }
            return self.channel
        }
        continuation.finish()
        guard let channel else { return }
        let box = ChannelBox(channel: channel)
        await MainActor.run {
            box.channel.setDelegate(nil)
            box.channel.close()
        }
    }

    // MARK: IOBluetoothRFCOMMChannelDelegate

    public func rfcommChannelData(_ rfcommChannel: IOBluetoothRFCOMMChannel!, data dataPointer: UnsafeMutableRawPointer!, length dataLength: Int) {
        guard let dataPointer, dataLength > 0 else { return }
        continuation.yield(Array(UnsafeRawBufferPointer(start: dataPointer, count: dataLength)))
    }

    public func rfcommChannelOpenComplete(_ rfcommChannel: IOBluetoothRFCOMMChannel!, status error: IOReturn) {
        lock.withLock { openStatus = error }
    }

    public func rfcommChannelClosed(_ rfcommChannel: IOBluetoothRFCOMMChannel!) {
        lock.withLock { channel = nil }
        continuation.finish()
    }
}

/// IOBluetooth's channel isn't marked Sendable; it is used from the write queue the way the old client did.
private struct ChannelBox: @unchecked Sendable {
    let channel: IOBluetoothRFCOMMChannel
}
