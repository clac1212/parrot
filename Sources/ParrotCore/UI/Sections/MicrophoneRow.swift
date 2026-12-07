import SwiftUI

/// « Micro » in the panel's Dictée card (fork-024): the microphone Parrot
/// records from, and the others connected, one click away. Only when there
/// is a choice: with the Mac's microphone alone, nothing shows.
struct MicrophoneRow: View {
    @ObservedObject var store: SettingsStore
    @StateObject private var list = MicrophoneList()

    var body: some View {
        if list.mics.count > 1 {
            PanelDivider()
            PanelRow("Micro", icon: current.map { NotchLeadingView.symbol($0.kind) } ?? "mic") {
                PanelMenu(title: current?.label ?? "Mac") {
                    ForEach(list.mics) { mic in
                        Toggle(mic.label, isOn: Binding(
                            get: { mic.id == current?.id },
                            set: { on in if on { store.update { $0.audio.microphone = mic.id } } }
                        ))
                    }
                }
            }
        }
    }

    /// The one recording now: the chosen one while connected, else the
    /// system's (fork-007's rule included).
    private var current: Microphones.Mic? {
        let device = Microphones.resolve(chosen: store.current.audio.microphone, available: list.mics)
            ?? InputDevice.defaultInputID()
        return list.mics.first { $0.device == device }
    }
}
