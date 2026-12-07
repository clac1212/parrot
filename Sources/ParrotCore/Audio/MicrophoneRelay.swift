import AVFoundation
import CoreAudio
import Foundation

/// The Mac's microphone records until the chosen one answers (fork-024),
/// for the microphones slow to wake: the iPhone and a Bluetooth headset.
///
/// Through Continuity, the iPhone's microphone drops its link a few seconds
/// after each use; starting it again took 1.9–3.6 s (measured 2026-12-02,
/// 5 of 8 presses), 0.1–0.2 s right after another dictation. AirPods give
/// 0.5–0.65 s of exact zeros first (fork-007). Started on the press, as any
/// input, the iPhone lost everything said meanwhile and held the main
/// thread: no notch, no waveform, for seconds. Here the Mac's microphone
/// (started in ~60 ms) records from the press, the other starts on its own
/// queue, and its first buffer with sound in it takes over: what comes
/// after is its own. Release never waits for it. Nothing is kept awake
/// between dictations.
///
/// Any other microphone goes straight to the wrapped input, as before.
final class MicrophoneRelay: CaptureInput {
    /// Which microphone is recording, as it changes: the stand-in, then the
    /// chosen one. Called on any thread. Set by the daemon for the notch.
    nonisolated(unsafe) static var onSource: ((Microphones.Kind?) -> Void)?

    private let primary: CaptureInput
    private let targets = Targets()
    private let standIn: HALInput
    private let remote: HALInput
    /// The slow microphone's starts and stops, in order, off the caller's thread.
    private let remoteQueue = DispatchQueue(label: "parrot.capture.relay")
    private let gate = Gate()
    /// The kind being relayed to, while a recording is. Caller's thread.
    private var relaying: Microphones.Kind?

    /// The relay around `input`, for the AUHAL modes; the engine mode as is.
    static func wrap(_ input: CaptureInput, mode: CaptureMode) -> CaptureInput {
        mode == .engine ? input : MicrophoneRelay(input)
    }

    init(_ primary: CaptureInput) {
        self.primary = primary
        let targets = targets
        standIn = HALInput(keepsPrepared: false, follows: { targets.standIn })
        remote = HALInput(keepsPrepared: false, follows: { targets.remote })
    }

    func prepareIdle() {
        primary.prepareIdle()
    }

    func start(device: InputDevice, sink: InputSink) throws -> InputDevice {
        let kind = Microphones.kind(transport: PreferredInput.transportType(device.id))
        guard let kind, kind.wakes, let standInDevice = Self.standIn(for: device.id) else {
            relaying = nil
            let delivered = try primary.start(device: device, sink: sink)
            Self.report(kind)
            return delivered
        }
        targets.set(standIn: standInDevice.id, remote: device.id)
        let generation = gate.open()
        let delivered = try standIn.start(device: standInDevice, sink: gated(sink, .standIn, generation, to: kind))
        relaying = kind
        Self.report(Microphones.kind(transport: PreferredInput.transportType(standInDevice.id)))
        let remote = remote
        let remoteSink = gated(sink, .remote, generation, to: kind)
        let name = Self.name(kind)
        remoteQueue.async {
            do {
                _ = try remote.start(device: device, sink: remoteSink)
            } catch {
                Log.info("  relay: \(name) didn't start (\(error)); the Mac's microphone kept recording")
            }
        }
        return delivered
    }

    func stop() {
        guard let kind = relaying else { return primary.stop() }
        relaying = nil
        let tookOver = gate.close()
        standIn.stop()
        let remote = remote
        remoteQueue.async { remote.stop() }
        let name = Self.name(kind)
        Log.info(tookOver.map { String(format: "  relay: \(name) took over after %.0f ms", $0 * 1000) }
            ?? "  relay: \(name) didn't answer before the release; the Mac's microphone recorded it all")
    }

    /// For the log: the kind, never a device's name.
    private static func name(_ kind: Microphones.Kind) -> String {
        kind == .iPhone ? "the iPhone" : "the headset"
    }

    /// The Mac's microphone, or what macOS would use if it is quick to start.
    static func standIn(for remote: AudioDeviceID) -> InputDevice? {
        let system = InputDevice.systemDefaultInputID().map(PreferredInput.withoutPanel)
        let candidates = [system, PreferredInput.builtInInputID()].compactMap { $0 }
        guard let id = candidates.first(where: {
            $0 != remote && Microphones.kind(transport: PreferredInput.transportType($0))?.wakes != true
        }) else { return nil }
        let device = InputDevice(sampleRate: InputDevice.nominalSampleRate(id), channels: InputDevice.inputChannels(id), id: id)
        guard (try? InputDevice.validate(sampleRate: device.sampleRate, channels: device.channels)) != nil else { return nil }
        return device
    }

    private static func report(_ kind: Microphones.Kind?) {
        onSource?(kind)
    }

    /// `sink` as one of the two sources sees it: the stand-in's buffers
    /// until the other's first with sound in it (AirPods give zeros first),
    /// the other's after; nothing from an older recording.
    private func gated(_ sink: InputSink, _ source: Gate.Source, _ generation: Int, to kind: Microphones.Kind) -> InputSink {
        let gate = gate
        return InputSink(
            deliver: { pcm, firstFrame, now in
                let sounds = source == .standIn || AudioCapture.firstNonZeroFrame(pcm) != nil
                let switched = gate.pass(source, generation, sounds: sounds) { sink.deliver(pcm, firstFrame, now) }
                if switched { Self.report(kind) }
            },
            routeChanged: { gate.pass(source, generation, switching: false) { sink.routeChanged() } },
            inputFailed: { gate.pass(source, generation, switching: false) { sink.inputFailed() } }
        )
    }
}

/// The devices the relay's two inputs were started for, read by their
/// device watchers on Core Audio queues.
private final class Targets: @unchecked Sendable {
    private let lock = NSLock()
    private var ids: (standIn: AudioDeviceID?, remote: AudioDeviceID?) = (nil, nil)

    var standIn: AudioDeviceID? { lock.withLock { ids.standIn } }
    var remote: AudioDeviceID? { lock.withLock { ids.remote } }

    func set(standIn: AudioDeviceID, remote: AudioDeviceID) {
        lock.withLock { ids = (standIn, remote) }
    }
}

/// Who may deliver, on the two inputs' realtime threads. One delivery at a
/// time: the two share the capture's converter.
final class Gate: @unchecked Sendable {
    enum Source { case standIn, remote }

    private let lock = NSLock()
    private var generation = 0
    private var isOpen = false
    private var openedAt: UInt64 = 0
    private var remoteSince: UInt64?

    /// A new recording; returns its generation.
    func open() -> Int {
        lock.withLock {
            generation += 1
            isOpen = true
            openedAt = HostClock.now()
            remoteSince = nil
            return generation
        }
    }

    /// Ends the recording; returns how long the other took to take over.
    func close() -> TimeInterval? {
        lock.withLock {
            isOpen = false
            return remoteSince.map { HostClock.seconds(from: openedAt, to: $0) }
        }
    }

    /// Runs `body` if `source` may deliver now; returns whether this
    /// delivery was the other microphone taking over. It takes over only
    /// with a buffer that `sounds` (not all zeros), and only on a delivery
    /// (`switching`), not on a route change or a failure.
    @discardableResult
    func pass(_ source: Source, _ generation: Int, switching: Bool = true, sounds: Bool = true, _ body: () -> Void) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard isOpen, generation == self.generation else { return false }
        switch source {
        case .standIn:
            guard remoteSince == nil else { return false }
            body()
            return false
        case .remote:
            let first = remoteSince == nil
            if first {
                guard switching, sounds else { return false }
                remoteSince = HostClock.now()
            }
            body()
            return first
        }
    }
}
