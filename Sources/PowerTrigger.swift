struct PowerState: Equatable, Sendable {
    var onCharger: Bool
    var batteryWarningLevel: Int
}

@MainActor
final class PowerTrigger {
    private let output: TriggerOutput
    private var last: PowerState
    private var task: Task<Void, Never>?

    init(states: AsyncStream<PowerState>, initial: PowerState, output: TriggerOutput) {
        self.output = output
        last = initial
        task = Task { [weak self] in
            for await state in states {
                self?.handle(state)
            }
        }
    }

    private func handle(_ state: PowerState) {
        if state.onCharger != last.onCharger { output.fire(state.onCharger ? .tap : .bump, for: .charger) }
        if state.batteryWarningLevel > last.batteryWarningLevel { output.fire(.warning, for: .lowBattery) }
        last = state
    }
}
