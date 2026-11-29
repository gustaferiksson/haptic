import HapticCore
import SwiftUI
import os

let claudeSettingsFile = URL(filePath: NSHomeDirectory()).appending(path: ".claude/settings.json")

func keepClaudeHooksCurrent() {
    let log = Logger(subsystem: "dev.gustaf.Haptic", category: "claude")
    do {
        guard case .changed = try ClaudeSettingsChange.refreshInstalledHooks(in: claudeSettingsFile, cli: claudeHooksCommandLineTool()) else { return }
        log.info("settings.json changed while refreshing the hooks, left it alone")
    } catch {
        log.error("refreshing the hooks: \(error, privacy: .public)")
    }
}

struct ClaudeCodeRow: View {
    let settings: URL
    let cli: String
    @State private var state: ClaudeHooksState?
    @State private var problem: String?
    @State private var change: ClaudeSettingsChange?
    @State private var changedWhileReviewing = false

    var body: some View {
        LabeledContent {
            if problem != nil, state != .needsUpdate {
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([settings]) }
            } else if state == .needsUpdate {
                Button("Retry", action: refresh)
            } else if let state {
                Button(state == .setUp ? "Remove…" : "Set Up…") { review(state == .setUp ? .remove : .install(cli: cli)) }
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
        return "Feel it when Claude Code needs you or finishes."
    }

    private func refresh() {
        state = nil
        do {
            state = try currentState()
            problem = nil
            guard state == .needsUpdate else { return }

            if case .changed = try ClaudeSettingsChange.refreshInstalledHooks(in: settings, cli: cli) {
                problem = "settings.json changed while Haptic was updating it."
                return
            }
            state = try currentState()
        } catch {
            show(error)
        }
    }

    private func currentState() throws -> ClaudeHooksState {
        let data = FileManager.default.fileExists(atPath: settings.path) ? try Data(contentsOf: settings) : nil
        return try ClaudeHooks.state(of: data.map { try JSONDocument($0).root } ?? .object([]), cli: cli)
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
            ScrollView {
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

        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(marker)
            Text(line.kind == .skipped ? "⋯" : line.text)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.system(size: 11, design: .monospaced))
        .foregroundStyle(line.kind == .skipped ? .secondary : .primary)
        .padding(.horizontal, 8)
        .background(tint.opacity(0.16))
    }
}
