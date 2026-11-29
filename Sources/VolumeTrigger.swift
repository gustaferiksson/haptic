import CoreAudio

struct VolumeState: Equatable, Sendable {
    var device: AudioObjectID
    var volume: Float
    var muted: Bool
}

@MainActor
final class VolumeTrigger {
    private let output: TriggerOutput
    private var last: VolumeState
    private var task: Task<Void, Never>?

    init(states: AsyncStream<VolumeState>, initial: VolumeState, output: TriggerOutput) {
        self.output = output
        last = initial
        task = Task { [weak self] in
            for await state in states {
                self?.handle(state)
            }
        }
    }

    private func handle(_ state: VolumeState) {
        defer { last = state }
        guard state.device == last.device else { return }

        if state.volume != last.volume, state.volume <= 0 || state.volume >= 1 { return output.fire(.bump, for: .volume) }
        if (state.volume * 16).rounded() != (last.volume * 16).rounded() { return output.fire(.tap, for: .volume) }
        if state.muted != last.muted, state.volume > 0 { output.fire(.tap, for: .volume) }
    }
}
