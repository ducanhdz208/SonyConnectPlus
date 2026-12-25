import Foundation
import Observation
import SonyKit

/// Everything the window and the menu-bar panel show, and every action they take. One per app: both drive the
/// same connection.
@Observable
final class HeadphonesStore {
    enum Phase: Equatable {
        case disconnected
        case connecting(String)
        case connected
    }

    private(set) var phase = Phase.disconnected
    private(set) var deviceName = ""
    private(set) var deviceAddress = ""
    private(set) var protocolVersion: ProtocolVersion?
    private(set) var isDemo = false

    // Noise control. `level` survives switching to the other modes.
    private(set) var mode = NoiseMode.off
    private(set) var level = 10
    private(set) var focusOnVoice = false

    private(set) var battery: BatteryState?
    private(set) var equalizer: EqualizerState?
    private(set) var dsee: Bool?
    private(set) var capabilities = Capabilities()
    private(set) var multipoint = MultipointState()
    private(set) var multipointLoaded = false
    private(set) var multipointBusy = false
    private(set) var refreshingMultipoint = false
    private(set) var hostAddress: String?

    /// The colour the headset reported, remembered per headset so the next connection starts with it.
    private(set) var detectedFinish: ProductFinish?
    private var detectedFinishes: [String: String] = UserDefaults.standard.dictionary(forKey: "DetectedFinishes") as? [String: String] ?? [:] {
        didSet { UserDefaults.standard.set(detectedFinishes, forKey: "DetectedFinishes") }
    }
    /// Colours picked by hand, per model, for headsets that don't report theirs.
    private var finishOverrides: [String: String] = UserDefaults.standard.dictionary(forKey: "ProductFinishes") as? [String: String] ?? [:] {
        didSet { UserDefaults.standard.set(finishOverrides, forKey: "ProductFinishes") }
    }

    /// nil means automatic: what the headset reports, else the standard image.
    var finishOverride: ProductFinish? {
        get { finishOverrides[deviceName].flatMap(ProductFinish.init(rawValue:)) }
        set { finishOverrides[deviceName] = newValue?.rawValue }
    }

    var finish: ProductFinish {
        let available = ProductFinish.available(for: deviceName)
        if let finishOverride, available.contains(finishOverride) { return finishOverride }
        if let detectedFinish, available.contains(detectedFinish) { return detectedFinish }
        return .standard
    }

    /// Headsets to pick from when none could be chosen automatically.
    private(set) var choices: [PairedHeadset] = []
    var errorMessage: String?

    /// Speak-to-Chat pauses audio whenever it hears speech, which fights dictation. When on, it's switched off
    /// each time the app connects.
    var keepSpeakToChatOff: Bool = UserDefaults.standard.object(forKey: "KeepSpeakToChatOffOnConnect") as? Bool ?? true {
        didSet { UserDefaults.standard.set(keepSpeakToChatOff, forKey: "KeepSpeakToChatOffOnConnect") }
    }

    // Whether anything on screen shows the headset's state. Not observed: toggling it redraws nothing.
    @ObservationIgnored private var isMainWindowVisible = false
    @ObservationIgnored private var isQuickControlsVisible = false
    private var isUIVisible: Bool { isMainWindowVisible || isQuickControlsVisible }

    private var headphones: SonyHeadphones?
    private var session: Session?
    private var simulated: SimulatedXM5?
    private var pollTask: Task<Void, Never>?
    private var watchTask: Task<Void, Never>?

    // Slider drags send a stream of values: while one write is in flight only the newest is kept, and it goes
    // out when the write finishes. Polls that started before a user change are ignored so they can't snap the
    // control back.
    private var ambientInFlight = false
    private var ambientPending: AmbientState?
    private var ambientGeneration = 0
    private var equalizerInFlight = false
    private var equalizerPending: (bands: [Int], clearBass: Int)?

    var isConnected: Bool { phase == .connected }
    var isConnecting: Bool { if case .connecting = phase { true } else { false } }

    var focusOnVoiceAvailable: Bool { mode == .ambient && level > 2 }

    var thisMac: PairedDevice? {
        guard let hostAddress else { return nil }
        return multipoint.devices?.first { $0.isConnected && Headsets.normalizedAddress($0.address) == hostAddress }
    }

    func isThisMac(_ device: PairedDevice) -> Bool {
        hostAddress != nil && Headsets.normalizedAddress(device.address) == hostAddress
    }

    var playbackDevice: PairedDevice? {
        isConnected ? multipoint.devices?.first(where: \.playback) : nil
    }

    var playbackPinnedToThisMac: Bool {
        multipoint.playbackPinned == true && thisMac?.playback == true
    }

    // MARK: - Connecting

    /// Connects to the given headset, or picks the connected Sony one. With nothing to pick, lists the paired
    /// devices instead.
    func connect(to headset: PairedHeadset? = nil) {
        guard !isConnecting, !isConnected else { return }
        errorMessage = nil
        guard let headset = headset ?? Headsets.preferred() else {
            choices = Headsets.paired()
            errorMessage = choices.isEmpty
                ? "No Bluetooth devices are paired with this Mac. Pair your headphones in System Settings first."
                : "Choose your headphones."
            return
        }
        choices = []
        phase = .connecting(headset.name)
        Task {
            do {
                let (transport, version) = try await Headsets.connect(to: headset)
                await start(transport: transport, version: version, name: headset.name,
                            address: Headsets.normalizedAddress(headset.address), frameTimeout: .milliseconds(2500))
            } catch {
                phase = .disconnected
                errorMessage = error.localizedDescription
            }
        }
    }

    /// Runs the whole app against a simulated WH-1000XM5: real protocol code, no Bluetooth.
    func connectDemo(then loaded: (() -> Void)? = nil) {
        guard !isConnecting, !isConnected else { return }
        errorMessage = nil
        choices = []
        phase = .connecting(SimulatedXM5.modelName)
        // A made-up address: the demo never touches Bluetooth, so it can't trigger the permission prompt.
        let host = "F0:2F:4B:11:22:33"
        let simulated = SimulatedXM5(hostAddress: host)
        self.simulated = simulated
        isDemo = true
        Task {
            await start(transport: simulated.makeTransport(), version: .v2, name: SimulatedXM5.modelName,
                        address: "AC:80:0A:12:34:56", frameTimeout: .milliseconds(300), hostAddress: host)
            loaded?()
        }
    }

    #if DEBUG
    /// For checking screens without clicking: `-demoState ambient,custom` puts the demo in those states.
    func applyDemoStates(_ states: [String]) {
        for state in states {
            switch state {
            case "ambient":
                setMode(.ambient)
                setLevel(14)
                setFocusOnVoice(true)
            case "nc": setMode(.noiseCancelling)
            case "off": setMode(.off)
            case "custom": setEqualizerPreset(.manual)
            case "bright": setEqualizerPreset(.bright)
            case "pinned": setPlaybackPinned(true)
            case "error": errorMessage = "The headphones didn't answer in time."
            case "cycle":
                // Steps through the presets, to watch the curve morph.
                Task {
                    for preset in [EQPreset.bright, .bassBoost, .trebleBoost, .relaxed, .manual, .off].cycled() {
                        try? await Task.sleep(for: .seconds(1.6))
                        guard isConnected else { return }
                        setEqualizerPreset(preset)
                    }
                }
            default: break
            }
        }
    }
    #endif

    /// In demo mode, acts like pressing the headset's own noise button.
    func simulateNoiseButton() {
        simulated?.pressNoiseButton()
        if let headphones { Task { await refreshAmbient(headphones) } }
    }

    // MARK: - Visibility

    func setMainWindowVisible(_ visible: Bool) {
        guard isMainWindowVisible != visible else { return }
        let wasVisible = isUIVisible
        isMainWindowVisible = visible
        handleVisibilityChange(wasVisible: wasVisible)
    }

    func setQuickControlsVisible(_ visible: Bool) {
        guard isQuickControlsVisible != visible else { return }
        let wasVisible = isUIVisible
        isQuickControlsVisible = visible
        handleVisibilityChange(wasVisible: wasVisible)
    }

    private func handleVisibilityChange(wasVisible: Bool) {
        let nowVisible = isUIVisible
        guard nowVisible != wasVisible, isConnected else { return }
        startPolling(refreshImmediately: nowVisible)
    }

    private func start(transport: any Transport, version: ProtocolVersion, name: String, address: String,
                       frameTimeout: Duration, hostAddress: String? = nil) async {
        let session = Session(transport: transport, frameTimeout: frameTimeout)
        await session.start()
        let headphones = SonyHeadphones(session: session, protocolVersion: version, modelName: name)
        self.session = session
        self.headphones = headphones
        self.hostAddress = hostAddress ?? Headsets.hostAddress
        deviceName = name
        deviceAddress = address
        protocolVersion = version
        detectedFinish = detectedFinishes[address].flatMap(ProductFinish.init(rawValue:))
        phase = .connected

        watchTask = Task { [weak self] in
            await session.waitUntilClosed()
            self?.linkLost()
        }
        await loadEverything(headphones)
        startPolling()
    }

    private func loadEverything(_ headphones: SonyHeadphones) async {
        try? await headphones.initialize()
        await refreshAmbient(headphones)
        battery = try? await headphones.readBattery()
        equalizer = try? await headphones.readEqualizer()
        dsee = try? await headphones.readDsee()
        if let color = await headphones.readModelColor(), let finish = ProductFinish(color) {
            detectedFinish = finish
            detectedFinishes[deviceAddress] = finish.rawValue
        }

        // The optional-feature probes can each take a few seconds to time out on a headset without them.
        capabilities = await headphones.probeCapabilities()
        if keepSpeakToChatOff, capabilities.speakToChat == true {
            setSpeakToChat(false)
        }
        multipoint = await headphones.readMultipoint()
        multipointLoaded = true
    }

    func disconnect() {
        let session = self.session
        reset()
        Task { await session?.close() }
    }

    /// Turns the headset off, like the phone app's Power Off, and drops the connection without reporting it as
    /// lost.
    func powerOff() {
        guard let headphones, let session else { return }
        errorMessage = nil
        reset()
        Task {
            do {
                try await headphones.powerOff()
            } catch {
                errorMessage = error.localizedDescription
            }
            await session.close()
        }
    }

    private func linkLost() {
        guard isConnected else { return }
        reset()
        errorMessage = "The headphones disconnected."
    }

    private func reset() {
        pollTask?.cancel()
        watchTask?.cancel()
        pollTask = nil
        watchTask = nil
        headphones = nil
        session = nil
        simulated = nil
        isDemo = false
        phase = .disconnected
        deviceName = ""
        deviceAddress = ""
        protocolVersion = nil
        battery = nil
        equalizer = nil
        dsee = nil
        detectedFinish = nil
        capabilities = Capabilities()
        multipoint = MultipointState()
        multipointLoaded = false
        multipointBusy = false
        refreshingMultipoint = false
        ambientInFlight = false
        ambientPending = nil
        equalizerInFlight = false
        equalizerPending = nil
    }

    // MARK: - Polling

    /// Keeps the app in step with the headset's own buttons: ambient/NC every 2 s, battery every 30 s (it costs
    /// up to three inquiries on earbuds), and which device has playback every 10 s.
    private func startPolling(refreshImmediately: Bool = false) {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            if refreshImmediately {
                guard let self, let headphones = self.headphones else { return }
                await self.refreshAmbient(headphones)
                await self.refreshBattery(headphones)
                await self.refreshMultipointIfIdle(headphones)
            }
            var tick = 0
            while !Task.isCancelled {
                let active = self?.isUIVisible ?? false
                // Looser timers when idle let macOS coalesce wake-ups.
                if active {
                    try? await Task.sleep(for: .seconds(3), tolerance: .milliseconds(500))
                } else {
                    try? await Task.sleep(for: .seconds(15), tolerance: .seconds(3))
                }
                guard let self, let headphones = self.headphones, !Task.isCancelled else { return }
                tick += 1
                if active {
                    await self.refreshAmbient(headphones)
                    if tick % 20 == 0 { await self.refreshBattery(headphones) }
                    if tick % 4 == 0 { await self.refreshMultipointIfIdle(headphones) }
                } else {
                    // Menu bar only: nothing shows the noise mode, but the icon follows the playback device.
                    if tick % 8 == 0 { await self.refreshBattery(headphones) }
                    await self.refreshMultipointIfIdle(headphones)
                }
            }
        }
    }

    /// v2 only: on v1 the battery opcode family is risky to poll blindly.
    private func refreshBattery(_ headphones: SonyHeadphones) async {
        guard protocolVersion == .v2, let next = try? await headphones.readBattery() else { return }
        guard headphones === self.headphones, next != battery else { return }
        battery = next
    }

    private func refreshMultipointIfIdle(_ headphones: SonyHeadphones) async {
        guard multipoint.devices != nil, !multipointBusy, !refreshingMultipoint else { return }
        let next = await headphones.readMultipoint()
        // A write may have started while the read was out; its result is newer.
        guard headphones === self.headphones, !multipointBusy, next != multipoint else { return }
        multipoint = next
    }

    private func refreshAmbient(_ headphones: SonyHeadphones) async {
        let generation = ambientGeneration
        guard let state = try? await headphones.readAmbient() else { return }
        // A change made while the read was out wins over what the headset said before it.
        guard generation == ambientGeneration, !ambientInFlight, headphones === self.headphones else { return }
        // Assigning an equal value still wakes every view that reads it, so only real changes are written.
        if mode != state.mode { mode = state.mode }
        if state.level > 0, level != state.level { level = state.level }
        if focusOnVoice != state.focusOnVoice { focusOnVoice = state.focusOnVoice }
    }

    // MARK: - Noise control

    func setMode(_ newMode: NoiseMode) {
        mode = newMode
        pushAmbient()
    }

    func setLevel(_ newLevel: Int) {
        level = min(max(newLevel, 1), AmbientState.maxLevel)
        if mode == .ambient { pushAmbient() }
    }

    func setFocusOnVoice(_ on: Bool) {
        focusOnVoice = on
        pushAmbient()
    }

    private func pushAmbient() {
        ambientGeneration += 1
        errorMessage = nil
        let target = AmbientState(mode: mode, level: level, focusOnVoice: focusOnVoice)
        if ambientInFlight {
            ambientPending = target
            return
        }
        sendAmbient(target)
    }

    private func sendAmbient(_ target: AmbientState) {
        guard let headphones else { return }
        ambientInFlight = true
        Task {
            var failure: (any Error)?
            do { try await headphones.writeAmbient(target) } catch { failure = error }
            guard headphones === self.headphones else { return }
            ambientInFlight = false
            if let pending = ambientPending {
                ambientPending = nil
                if pending != target {
                    sendAmbient(pending)
                    return
                }
            }
            if let failure {
                errorMessage = failure.localizedDescription
                // Show what the headset is really set to rather than the value it refused.
                ambientGeneration += 1
                await refreshAmbient(headphones)
            }
        }
    }

    // MARK: - Equalizer, DSEE

    func setEqualizerPreset(_ preset: EQPreset) {
        // Selecting Custom makes the headset restore the curve last stored on it; the read-back shows it.
        guard let headphones, var equalizer else { return }
        errorMessage = nil
        equalizer.preset = preset
        self.equalizer = equalizer
        Task {
            do {
                self.equalizer = try await headphones.setEqualizerPreset(preset)
            } catch {
                errorMessage = error.localizedDescription
                self.equalizer = try? await headphones.readEqualizer()
            }
        }
    }

    func setBand(_ index: Int, to value: Int) {
        guard var equalizer, equalizer.bands.indices.contains(index) else { return }
        equalizer.bands[index] = value
        applyCustomEqualizer(bands: equalizer.bands, clearBass: equalizer.clearBass)
    }

    func setClearBass(_ value: Int) {
        guard let equalizer else { return }
        applyCustomEqualizer(bands: equalizer.bands, clearBass: value)
    }

    private func applyCustomEqualizer(bands: [Int], clearBass: Int) {
        guard var equalizer else { return }
        errorMessage = nil
        equalizer.preset = .manual
        equalizer.bands = bands
        equalizer.clearBass = clearBass
        self.equalizer = equalizer
        if equalizerInFlight {
            equalizerPending = (bands, clearBass)
            return
        }
        sendCustomEqualizer(bands: bands, clearBass: clearBass)
    }

    private func sendCustomEqualizer(bands: [Int], clearBass: Int) {
        guard let headphones else { return }
        equalizerInFlight = true
        Task {
            var failure: (any Error)?
            do { _ = try await headphones.setCustomEqualizer(bands: bands, clearBass: clearBass) } catch { failure = error }
            guard headphones === self.headphones else { return }
            equalizerInFlight = false
            if let pending = equalizerPending {
                equalizerPending = nil
                if pending.bands != bands || pending.clearBass != clearBass {
                    sendCustomEqualizer(bands: pending.bands, clearBass: pending.clearBass)
                    return
                }
            }
            if let failure { errorMessage = failure.localizedDescription }
        }
    }

    func setDsee(_ on: Bool) {
        guard let headphones else { return }
        let previous = dsee
        dsee = on
        perform(revert: { self.dsee = previous }) { try await headphones.setDsee(on) }
    }

    // MARK: - Settings

    func setAutoPowerOff(_ option: AutoPowerOff) {
        guard let headphones else { return }
        let previous = capabilities.autoPowerOff
        capabilities.autoPowerOff = option
        perform(revert: { self.capabilities.autoPowerOff = previous }) { try await headphones.setAutoPowerOff(option) }
    }

    func setSpeakToChat(_ on: Bool) {
        guard let headphones else { return }
        let previous = capabilities.speakToChat
        capabilities.speakToChat = on
        perform(revert: { self.capabilities.speakToChat = previous }) { try await headphones.setSpeakToChat(on) }
    }

    func setAdaptiveVolume(_ on: Bool) {
        guard let headphones else { return }
        let previous = capabilities.adaptiveVolume
        capabilities.adaptiveVolume = on
        perform(revert: { self.capabilities.adaptiveVolume = previous }) { try await headphones.setAdaptiveVolume(on) }
    }

    func setMultipoint(_ on: Bool) {
        guard let headphones else { return }
        let previous = multipoint.multipointEnabled
        multipoint.multipointEnabled = on
        perform(revert: { self.multipoint.multipointEnabled = previous }) { try await headphones.setMultipoint(on) }
    }

    /// Optimistic write: the control moves at once and moves back if the headset refuses.
    private func perform(revert: @escaping () -> Void, _ write: @escaping () async throws -> Void) {
        errorMessage = nil
        let headphones = self.headphones
        Task {
            do {
                try await write()
            } catch {
                guard headphones === self.headphones else { return }
                revert()
                errorMessage = error.localizedDescription
            }
        }
    }

    // MARK: - Multipoint

    func refreshMultipoint() {
        guard let headphones, !refreshingMultipoint, !multipointBusy else { return }
        refreshingMultipoint = true
        Task {
            let state = await headphones.readMultipoint()
            guard headphones === self.headphones else { return }
            multipoint = state
            multipointLoaded = true
            refreshingMultipoint = false
        }
    }

    func switchPlayback(to device: PairedDevice, fix: Bool) {
        runMultipointWrite { try await $0.switchPlayback(to: device.address, fix: fix) }
    }

    func setPlaybackPinned(_ pinned: Bool) {
        runMultipointWrite { try await $0.setPlaybackPinned(pinned) }
    }

    func pinPlaybackToThisMac() {
        if let thisMac { switchPlayback(to: thisMac, fix: true) }
    }

    private func runMultipointWrite(_ write: @escaping (SonyHeadphones) async throws -> MultipointState) {
        guard let headphones, !multipointBusy else { return }
        multipointBusy = true
        errorMessage = nil
        Task {
            let state: MultipointState
            var failure: (any Error)?
            do {
                state = try await write(headphones)
            } catch {
                failure = error
                state = await headphones.readMultipoint()
            }
            guard headphones === self.headphones else { return }
            multipoint = state
            multipointBusy = false
            if let failure { errorMessage = failure.localizedDescription }
        }
    }

    var diagnosticsReport: String {
        "\(deviceName) · fw \(capabilities.firmware ?? "?") · \(protocolVersion?.rawValue ?? "?")\n" + multipoint.diagnostics
    }
}

#if DEBUG
private extension Array {
    /// The elements over and over, for the demo's preset cycle.
    func cycled() -> AnySequence<Element> {
        AnySequence { () -> AnyIterator<Element> in
            var index = 0
            return AnyIterator {
                guard !isEmpty else { return nil }
                defer { index = (index + 1) % count }
                return self[index]
            }
        }
    }
}
#endif
