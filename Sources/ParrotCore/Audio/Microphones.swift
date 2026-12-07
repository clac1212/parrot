import CoreAudio
import Foundation

/// The microphones the menu-bar panel offers, and the one the user chose
/// there (fork-024). The iPhone, through Continuity, near the mouth hears
/// better than the Mac's microphone across a desk or in a noisy room; going
/// to System Settings › Sound each time was too much (the user,
/// 2026-12-02). The choice is Parrot's only: macOS's input, the one Meet
/// or Zoom use, stays as it is.
///
/// Offered: the Mac's own microphone, an iPhone, a Bluetooth headset
/// (AirPods), and wired ones (USB, a display's). The iPhone and a headset
/// take time to wake; `MicrophoneRelay` covers it with the Mac's. Not
/// virtual or aggregate devices: nothing to dictate into. The user picks;
/// nothing switches by itself (the user, 2026-12-07).
enum Microphones {
    enum Kind: Equatable {
        case mac, iPhone, headset, wired

        /// Slow to start: recorded through the relay.
        var wakes: Bool { self == .iPhone || self == .headset }
    }

    struct Mic: Identifiable, Equatable {
        /// The device's UID: stable across launches, unlike its id.
        let id: String
        let device: AudioDeviceID
        let name: String
        let kind: Kind

        /// What the panel shows: « Mac », « iPhone de César », or the name.
        var label: String { Microphones.label(name: name, kind: kind) }
    }

    /// The UID chosen in the panel, nil for the system's input. Read on
    /// capture and Core Audio queues; the daemon sets it from `Settings`.
    static var chosen: String? {
        get { choice.read() }
        set { choice.write(newValue) }
    }

    /// The chosen device while it is connected; nil: what macOS would use
    /// (with fork-007's rule).
    static func resolve(chosen: String?, available: [Mic]) -> AudioDeviceID? {
        guard let chosen else { return nil }
        return available.first { $0.id == chosen }?.device
    }

    static func kind(transport: UInt32) -> Kind? {
        switch transport {
        case kAudioDeviceTransportTypeBuiltIn: return .mac
        case kAudioDeviceTransportTypeContinuityCaptureWired, kAudioDeviceTransportTypeContinuityCaptureWireless: return .iPhone
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: return .headset
        case kAudioDeviceTransportTypeUSB, kAudioDeviceTransportTypeDisplayPort, kAudioDeviceTransportTypeHDMI,
             kAudioDeviceTransportTypeThunderbolt, kAudioDeviceTransportTypeFireWire, kAudioDeviceTransportTypePCI,
             kAudioDeviceTransportTypeAVB:
            return .wired
        default: return nil
        }
    }

    /// The iPhone's input is named « Micro de « iPhone de César » » in
    /// French: the phone's name is what is inside the quotes.
    static func label(name: String, kind: Kind) -> String {
        switch kind {
        case .mac: return "Mac"
        case .iPhone:
            guard let open = name.firstIndex(of: "«"), let close = name.lastIndex(of: "»"), open < close else { return name }
            let inner = name[name.index(after: open)..<close].trimmingCharacters(in: .whitespaces)
            return inner.isEmpty ? name : inner
        case .headset, .wired: return name
        }
    }

    /// The offered microphones connected now, the Mac's first.
    static func available() -> [Mic] {
        allDevices().compactMap { id -> Mic? in
            guard InputDevice.inputChannels(id) > 0,
                  let kind = kind(transport: PreferredInput.transportType(id)),
                  let uid = uid(of: id)
            else { return nil }
            return Mic(id: uid, device: id, name: InputDevice.name(of: id) ?? uid, kind: kind)
        }
        .sorted { order($0.kind) < order($1.kind) }
    }

    /// For the latency log: which kind of microphone recorded.
    static func logName(of id: AudioDeviceID) -> String {
        switch kind(transport: PreferredInput.transportType(id)) {
        case .mac: return "mac"
        case .iPhone: return "iphone"
        case .headset: return "bluetooth"
        case .wired: return "wired"
        case nil: return "other"
        }
    }

    private static func order(_ kind: Kind) -> Int {
        switch kind {
        case .mac: return 0
        case .iPhone: return 1
        case .headset: return 2
        case .wired: return 3
        }
    }

    static func allDevices() -> [AudioDeviceID] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let system = AudioObjectID(kAudioObjectSystemObject)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids
    }

    private static func uid(of id: AudioDeviceID) -> String? {
        var uid: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceUID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &uid) == noErr,
              let value = uid?.takeRetainedValue()
        else { return nil }
        return value as String
    }

    private static let choice = LockedString()
}

private final class LockedString: @unchecked Sendable {
    private let lock = NSLock()
    private var value: String?

    func read() -> String? {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    func write(_ new: String?) {
        lock.lock()
        defer { lock.unlock() }
        value = new
    }
}

/// Keeps the panel's list live: the iPhone comes and goes as it is carried
/// in and out of range. Listens only while the panel's row exists.
@MainActor
final class MicrophoneList: ObservableObject {
    @Published private(set) var mics: [Microphones.Mic] = Microphones.available()
    private var listener: AudioObjectPropertyListenerBlock?
    private var address = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDevices,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain
    )

    init() {
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            MainActor.assumeIsolated { self?.mics = Microphones.available() }
        }
        if AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, block) == noErr {
            listener = block
        }
    }

    deinit {
        guard let listener else { return }
        AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, listener)
    }
}
