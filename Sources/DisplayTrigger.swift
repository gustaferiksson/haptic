import CoreGraphics

struct DisplayChange: Sendable {
    let display: CGDirectDisplayID
    let added: Bool
    let builtIn: Bool
}

@MainActor
final class DisplayTrigger {
    private let output: TriggerOutput
    private var externals: Set<CGDirectDisplayID>
    private var task: Task<Void, Never>?

    init(changes: AsyncStream<DisplayChange>, externals: Set<CGDirectDisplayID>, output: TriggerOutput) {
        self.output = output
        self.externals = externals
        task = Task { [weak self] in
            for await change in changes {
                self?.handle(change)
            }
        }
    }

    private func handle(_ change: DisplayChange) {
        guard !change.builtIn else { return }
        let changed = change.added ? externals.insert(change.display).inserted : externals.remove(change.display) != nil
        guard changed else { return }

        output.fire(change.added ? .notify : .bump, for: .displays)
    }
}
