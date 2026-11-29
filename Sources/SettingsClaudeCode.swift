import HapticCore
import SwiftUI

let claudeSettingsFile = URL(filePath: NSHomeDirectory()).appending(path: ".claude/settings.json")

struct ClaudeCodeRow: View {
    let settings: URL
    let cli: String
    @State private var state: ClaudeHooksState?
    @State private var problem: String?
    @State private var change: ClaudeSettingsChange?
    @State private var changedWhileReviewing = false

    var body: some View {
        LabeledContent {
            if problem != nil {
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([settings]) }
            } else if let state {
                Button(state == .setUp ? "Remove…" : state == .needsUpdate ? "Update…" : "Set Up…") { review(state == .setUp ? .remove : .install(cli: cli)) }
            }
        } label: {
            Text("Claude Code")
            Text(subtitle)
        }
        .onAppear(perform: refresh)
        .sheet(isPresented: Binding(get: { change != nil }, set: { if !$0 { change = nil } })) {
            if let change {
                ClaudeHooksSheet(change: change, changedWhileReviewing: changedWhileReviewing, confirm: confirm) { self.change = nil }
            }
        }
    }

    private var subtitle: String {
        if let problem { return problem }
        if state == .setUp { return "Plays when Claude Code needs you or finishes." }
        if state == .needsUpdate { return "Haptic moved since setup. Update the hooks to keep them working." }
        return "Feel it when Claude Code needs you or finishes."
    }

    private func refresh() {
        do {
            let data = FileManager.default.fileExists(atPath: settings.path) ? try Data(contentsOf: settings) : nil
            let root = try data.map { try JSONDocument($0).root } ?? .object([])
            state = try ClaudeHooks.state(of: root, cli: cli)
            problem = nil
        } catch {
            show(error)
        }
    }

    private func review(_ action: ClaudeSettingsChange.Action) {
        do {
            changedWhileReviewing = false
            change = try ClaudeSettingsChange(action, file: settings)
        } catch {
            show(error)
        }
    }

    private func confirm() {
        guard let change else { return }
        do {
            if case .changed(let fresh) = try change.apply() {
                changedWhileReviewing = true
                self.change = fresh
                return
            }
            self.change = nil
            refresh()
        } catch {
            self.change = nil
            show(error)
        }
    }

    private func show(_ error: any Error) {
        if error is JSONDocumentError || error as? ClaudeSettingsError == .invalidJSON {
            problem = "settings.json isn’t valid JSON. Fix it, then reopen Settings."
        } else if error as? ClaudeSettingsError == .unexpectedShape {
            problem = "settings.json has hooks Haptic can’t read."
        } else {
            problem = "Couldn’t change settings.json: \(error.localizedDescription)"
        }
    }
}

struct ClaudeHooksSheet: View {
    let change: ClaudeSettingsChange
    let changedWhileReviewing: Bool
    let confirm: () -> Void
    let cancel: () -> Void

    var body: some View {
        let installing = change.action != .remove
        let path = (change.file.path as NSString).abbreviatingWithTildeInPath

        VStack(alignment: .leading, spacing: 12) {
            Text(installing ? "Set Up Claude Code" : "Remove Haptic from Claude Code")
                .font(.headline)
            Text(changedWhileReviewing
                ? "\(path) changed while you were reviewing. Check the new changes."
                : "Haptic will make these changes to \(path) and keep the current file as \(change.backup.lastPathComponent).")
                .fixedSize(horizontal: false, vertical: true)
            ScrollView([.vertical, .horizontal]) {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(change.diff.enumerated()), id: \.offset) { _, line in
                        DiffLineView(line: line)
                    }
                }
                .padding(.vertical, 4)
            }
            .frame(height: 320)
            .background(Color(nsColor: .textBackgroundColor), in: .rect(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.separator))
            HStack {
                Spacer()
                Button("Cancel", role: .cancel, action: cancel)
                    .keyboardShortcut(.cancelAction)
                Button(installing ? "Set Up" : "Remove", action: confirm)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 560)
    }
}

private struct DiffLineView: View {
    let line: DiffLine

    var body: some View {
        let marker = line.kind == .added ? "+" : line.kind == .removed ? "−" : " "
        let tint: Color = line.kind == .added ? .green : line.kind == .removed ? .red : .clear

        Text(line.kind == .skipped ? "  ⋯" : "\(marker) \(line.text)")
            .font(.system(size: 11, design: .monospaced))
            .foregroundStyle(line.kind == .skipped ? .secondary : .primary)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(tint.opacity(0.16))
    }
}
