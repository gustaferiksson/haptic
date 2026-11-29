@MainActor
final class CaptureTrigger {
    private let output: TriggerOutput
    private var live: Bool
    private var task: Task<Void, Never>?

    init(states: AsyncStream<Bool>, initial: Bool, output: TriggerOutput) {
        self.output = output
        live = initial
        task = Task { [weak self] in
            for await live in states {
                self?.handle(live)
            }
        }
    }

    private func handle(_ live: Bool) {
        guard live != self.live else { return }

        self.live = live
        output.fire(live ? .attention : .tap, for: .microphoneAndCamera)
    }
}
