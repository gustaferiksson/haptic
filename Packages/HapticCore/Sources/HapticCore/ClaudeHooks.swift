import Foundation

public enum ClaudeHooksState: Sendable {
    case notSetUp, setUp, needsUpdate
}

public enum ClaudeSettingsError: Error, Equatable {
    case invalidJSON, unexpectedShape
}

public enum ClaudeHooks {
    public static let marker = "/Haptic.app/Contents/Helpers/haptic"

    private static let entries: [(event: String, matcher: String?, haptic: Haptic)] = [
        ("Notification", "permission_prompt|elicitation_dialog", .attention),
        ("Notification", "idle_prompt", .notify),
        ("Stop", nil, .success),
        ("StopFailure", nil, .failure),
    ]

    public static func command(cli: String, haptic: Haptic) -> String {
        "'\(cli.replacing("'", with: "'\\''"))' play \(haptic.rawValue) --quiet 2>/dev/null; exit 0"
    }

    public static func state(of root: JSONValue, cli: String) throws(ClaudeSettingsError) -> ClaudeHooksState {
        let current = try ownGroups(in: root)
        if current.isEmpty { return .notSetUp }
        return current == (try ownGroups(in: installing(cli: cli, into: root))) ? .setUp : .needsUpdate
    }

    public static func installing(cli: String, into root: JSONValue) throws(ClaudeSettingsError) -> JSONValue {
        var result = try removing(from: root)
        var hooks = result["hooks"] ?? .object([])
        for entry in entries {
            var group = JSONValue.object([])
            if let matcher = entry.matcher { group["matcher"] = .string(matcher) }
            group["hooks"] = .array([.object([
                JSONMember(key: "\"type\"", value: .string("command")),
                JSONMember(key: "\"command\"", value: .string(command(cli: cli, haptic: entry.haptic))),
                JSONMember(key: "\"async\"", value: .scalar("true")),
            ])])
            guard case .array(let groups) = hooks[entry.event] ?? .array([]) else { throw .unexpectedShape }
            hooks[entry.event] = .array(groups + [group])
        }
        result["hooks"] = hooks
        return result
    }

    public static func removing(from root: JSONValue) throws(ClaudeSettingsError) -> JSONValue {
        guard case .object = root else { throw .unexpectedShape }
        guard let hooks = root["hooks"] else { return root }
        guard case .object(let events) = hooks else { throw .unexpectedShape }

        var kept: [JSONMember] = []
        for event in events {
            guard case .array(let groups) = event.value else { throw .unexpectedShape }
            let remaining = groups.compactMap(withoutOwnHandlers)
            if remaining.isEmpty, !groups.isEmpty { continue }
            kept.append(JSONMember(key: event.key, value: .array(remaining)))
        }
        var result = root
        result["hooks"] = kept.isEmpty && !events.isEmpty ? nil : .object(kept)
        return result
    }

    private static func withoutOwnHandlers(_ group: JSONValue) -> JSONValue? {
        guard case .array(let handlers) = group["hooks"] else { return group }
        let foreign = handlers.filter { handler in
            guard let command = handler["command"]?.string else { return true }
            return !command.contains(marker) && !commandLineToolLinks.contains { command.hasPrefix("'\($0)' play ") }
        }
        if foreign.count == handlers.count { return group }
        if foreign.isEmpty { return nil }

        var trimmed = group
        trimmed["hooks"] = .array(foreign)
        return trimmed
    }

    private static func ownGroups(in root: JSONValue) throws(ClaudeSettingsError) -> [JSONMember] {
        guard case .object(let events) = root["hooks"] ?? .object([]) else { throw .unexpectedShape }
        return events.flatMap { event -> [JSONMember] in
            guard case .array(let groups) = event.value else { return [] }
            return groups.filter { withoutOwnHandlers($0) != $0 }.map { JSONMember(key: event.key, value: $0) }
        }
    }
}

public struct ClaudeSettingsChange: Equatable, Sendable {
    public enum Action: Equatable, Sendable {
        case install(cli: String)
        case remove
    }

    public enum Outcome: Equatable, Sendable {
        case written
        case changed(ClaudeSettingsChange)
    }

    public let action: Action
    public let file: URL
    public let original: Data?
    public let updated: Data

    public init(_ action: Action, file: URL) throws {
        let target = file.resolvingSymlinksInPath()
        let original = FileManager.default.fileExists(atPath: target.path) ? try Data(contentsOf: target) : nil
        var document: JSONDocument
        do {
            document = try original.map { try JSONDocument($0) } ?? JSONDocument(root: .object([]))
        } catch {
            throw ClaudeSettingsError.invalidJSON
        }
        if case .install(let cli) = action {
            document.root = try ClaudeHooks.installing(cli: cli, into: document.root)
        } else {
            document.root = try ClaudeHooks.removing(from: document.root)
        }

        self.action = action
        self.file = target
        self.original = original
        updated = document.data
    }

    public static func refreshInstalledHooks(in file: URL, cli: String) throws -> Outcome? {
        let change = try ClaudeSettingsChange(.install(cli: cli), file: file)
        guard let original = change.original, try ClaudeHooks.state(of: JSONDocument(original).root, cli: cli) == .needsUpdate else { return nil }

        return try change.apply()
    }

    public var diff: [DiffLine] {
        lineDiff(from: String(decoding: original ?? Data(), as: UTF8.self), to: String(decoding: updated, as: UTF8.self))
    }

    public var backup: URL {
        file.deletingLastPathComponent().appending(path: file.lastPathComponent + ".haptic-backup")
    }

    public func apply() throws -> Outcome {
        let current = FileManager.default.fileExists(atPath: file.path) ? try Data(contentsOf: file) : nil
        guard current == original else { return .changed(try ClaudeSettingsChange(action, file: file)) }
        guard updated != original else { return .written }

        if let original {
            try original.write(to: backup)
        }
        let temporary = file.deletingLastPathComponent().appending(path: ".\(file.lastPathComponent).haptic-\(UUID().uuidString)")
        try updated.write(to: temporary)
        if let mode = try? FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] {
            try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: temporary.path)
        }
        guard rename(temporary.path, file.path) == 0 else {
            let code = errno
            try? FileManager.default.removeItem(at: temporary)
            throw CocoaError(.fileWriteUnknown, userInfo: [NSUnderlyingErrorKey: POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)])
        }
        return .written
    }
}
