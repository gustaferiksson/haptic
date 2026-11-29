import Foundation
import HapticCore
import Testing

struct ClaudeHooksTests {
    let cli = "/Applications/Haptic.app/Contents/Helpers/haptic"
    let settings: URL

    init() throws {
        settings = URL(filePath: try makeSupportDirectory()).appending(path: "settings.json")
    }

    @Test(arguments: ["claude-settings", "claude-settings-no-hooks"])
    func installThenRemoveRestoresTheOriginalBytes(fixture name: String) throws {
        let original = try fixture(name)
        try original.write(to: settings)

        let installed = try ClaudeSettingsChange(.install(cli: cli), file: settings).apply()
        let removed = try ClaudeSettingsChange(.remove, file: settings).apply()

        #expect(installed == .written)
        #expect(removed == .written)
        #expect(try Data(contentsOf: settings) == original)
    }

    @Test func installAppendsAfterForeignHandlersAndKeepsKeyOrder() throws {
        let original = try JSONDocument(fixture("claude-settings")).root

        let installed = try ClaudeHooks.installing(cli: cli, into: original)

        #expect(keys(of: installed) == keys(of: original))
        #expect(keys(of: installed["hooks"]) == keys(of: original["hooks"]))
        guard case .array(let before) = original["hooks"]?["Notification"], case .array(let after) = installed["hooks"]?["Notification"] else {
            Issue.record("Notification isn't an array")
            return
        }
        #expect(Array(after.prefix(before.count)) == before)
        #expect(after.dropFirst(before.count).map { $0["matcher"]?.string } == ["permission_prompt|elicitation_dialog", "idle_prompt"])
        guard case .array(let handlers) = after[before.count]["hooks"] else {
            Issue.record("the added group has no handlers")
            return
        }
        #expect(handlers == [.object([
            JSONMember(key: "\"type\"", value: .string("command")),
            JSONMember(key: "\"command\"", value: .string("'/Applications/Haptic.app/Contents/Helpers/haptic' play attention --quiet 2>/dev/null; exit 0")),
            JSONMember(key: "\"async\"", value: .scalar("true")),
        ])])
        #expect(try ClaudeHooks.removing(from: installed) == original)
    }

    @Test func installAddsMissingEventsAndHooksAtTheEnd() throws {
        let original = try JSONDocument(fixture("claude-settings-no-hooks")).root

        let installed = try ClaudeHooks.installing(cli: cli, into: original)

        #expect(keys(of: installed) == keys(of: original) + ["\"hooks\""])
        #expect(keys(of: installed["hooks"]) == ["\"Notification\"", "\"Stop\"", "\"StopFailure\""])
    }

    @Test func reinstallingChangesNothing() throws {
        try fixture("claude-settings").write(to: settings)
        _ = try ClaudeSettingsChange(.install(cli: cli), file: settings).apply()
        let installed = try Data(contentsOf: settings)

        let again = try ClaudeSettingsChange(.install(cli: cli), file: settings)

        #expect(again.updated == installed)
        #expect(try ClaudeHooks.state(of: JSONDocument(installed).root, cli: cli) == .setUp)
    }

    @Test func stateFollowsWhereTheAppIs() throws {
        let original = try JSONDocument(fixture("claude-settings")).root
        let moved = try ClaudeHooks.installing(cli: "/Users/someone/Downloads/Haptic.app/Contents/Helpers/haptic", into: original)

        let updated = try ClaudeHooks.installing(cli: cli, into: moved)

        #expect(try ClaudeHooks.state(of: original, cli: cli) == .notSetUp)
        #expect(try ClaudeHooks.state(of: moved, cli: cli) == .needsUpdate)
        #expect(try ClaudeHooks.state(of: updated, cli: cli) == .setUp)
        #expect(!String(decoding: JSONDocument(root: updated).data, as: UTF8.self).contains("Downloads"))
    }

    @Test(arguments: commandLineToolLinks)
    func hooksCallingTheInstalledCommandAreHaptics(link: String) throws {
        let original = try fixture("claude-settings")
        try original.write(to: settings)

        _ = try ClaudeSettingsChange(.install(cli: link), file: settings).apply()
        let installed = try JSONDocument(Data(contentsOf: settings)).root
        let switched = try ClaudeHooks.installing(cli: cli, into: installed)
        _ = try ClaudeSettingsChange(.remove, file: settings).apply()

        #expect(String(decoding: JSONDocument(root: installed).data, as: UTF8.self).contains("'\(link)' play attention --quiet"))
        #expect(try ClaudeHooks.state(of: installed, cli: link) == .setUp)
        #expect(try ClaudeHooks.state(of: installed, cli: cli) == .needsUpdate)
        #expect(try ClaudeHooks.state(of: switched, cli: cli) == .setUp)
        #expect(!String(decoding: JSONDocument(root: switched).data, as: UTF8.self).contains(link))
        #expect(try Data(contentsOf: settings) == original)
    }

    @Test func staleHooksAreRewrittenAfterABackup() throws {
        try fixture("claude-settings").write(to: settings)
        _ = try ClaudeSettingsChange(.install(cli: "/Users/someone/Downloads/Haptic.app/Contents/Helpers/haptic"), file: settings).apply()
        let stale = try Data(contentsOf: settings)

        let outcome = try ClaudeSettingsChange.refreshInstalledHooks(in: settings, cli: commandLineToolLink)

        #expect(outcome == .written)
        #expect(try Data(contentsOf: settings.appendingPathExtension("haptic-backup")) == stale)
        #expect(try ClaudeHooks.state(of: JSONDocument(Data(contentsOf: settings)).root, cli: commandLineToolLink) == .setUp)
    }

    @Test(arguments: ["claude-settings", "claude-settings-no-hooks"])
    func hooksNeverSetUpAreNotInstalledByARefresh(fixture name: String) throws {
        let original = try fixture(name)
        try original.write(to: settings)

        let outcome = try ClaudeSettingsChange.refreshInstalledHooks(in: settings, cli: cli)

        #expect(outcome == nil)
        #expect(try Data(contentsOf: settings) == original)
        #expect(!FileManager.default.fileExists(atPath: settings.appendingPathExtension("haptic-backup").path))
    }

    @Test func currentHooksAndAMissingFileAreLeftAlone() throws {
        let missing = try ClaudeSettingsChange.refreshInstalledHooks(in: settings, cli: cli)
        try fixture("claude-settings").write(to: settings)
        _ = try ClaudeSettingsChange(.install(cli: cli), file: settings).apply()
        let installed = try Data(contentsOf: settings)

        let current = try ClaudeSettingsChange.refreshInstalledHooks(in: settings, cli: cli)

        #expect(missing == nil)
        #expect(current == nil)
        #expect(try Data(contentsOf: settings) == installed)
    }

    @Test func invalidJSONIsLeftAloneByARefresh() throws {
        let original = try fixture("claude-settings-invalid")
        try original.write(to: settings)

        #expect(throws: ClaudeSettingsError.invalidJSON) { try ClaudeSettingsChange.refreshInstalledHooks(in: self.settings, cli: self.cli) }
        #expect(try Data(contentsOf: settings) == original)
    }

    @Test func invalidJSONIsRefusedAndLeftAlone() throws {
        let original = try fixture("claude-settings-invalid")
        try original.write(to: settings)

        #expect(throws: ClaudeSettingsError.invalidJSON) { try ClaudeSettingsChange(.install(cli: self.cli), file: self.settings) }
        #expect(try Data(contentsOf: settings) == original)
    }

    @Test func unexpectedShapeIsRefused() throws {
        try Data("{\n  \"hooks\": []\n}\n".utf8).write(to: settings)

        #expect(throws: ClaudeSettingsError.unexpectedShape) { try ClaudeSettingsChange(.install(cli: self.cli), file: self.settings) }
    }

    @Test func fileChangedAfterTheDiffGetsANewDiffInsteadOfBeingOverwritten() throws {
        try fixture("claude-settings").write(to: settings)
        let change = try ClaudeSettingsChange(.install(cli: cli), file: settings)
        let edited = try fixture("claude-settings-no-hooks")
        try edited.write(to: settings)

        let outcome = try change.apply()

        #expect(try Data(contentsOf: settings) == edited)
        guard case .changed(let fresh) = outcome else {
            Issue.record("expected a new diff, got \(outcome)")
            return
        }
        #expect(fresh.original == edited)
        #expect(try fresh.apply() == .written)
        #expect(try Data(contentsOf: settings) == fresh.updated)
    }

    @Test func writeKeepsTheModeAndABackupOfTheOriginal() throws {
        let original = try fixture("claude-settings")
        try original.write(to: settings)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: settings.path)

        let change = try ClaudeSettingsChange(.install(cli: cli), file: settings)
        _ = try change.apply()

        #expect(try FileManager.default.attributesOfItem(atPath: settings.path)[.posixPermissions] as? Int == 0o600)
        #expect(try Data(contentsOf: change.backup) == original)
        #expect(change.backup.lastPathComponent == "settings.json.haptic-backup")
    }

    @Test func symlinkedSettingsEditTheTarget() throws {
        let target = settings.deletingLastPathComponent().appending(path: "dotfiles-settings.json")
        try fixture("claude-settings").write(to: target)
        try FileManager.default.createSymbolicLink(at: settings, withDestinationURL: target)

        _ = try ClaudeSettingsChange(.install(cli: cli), file: settings).apply()

        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: settings.path) == target.path)
        #expect(String(decoding: try Data(contentsOf: target), as: UTF8.self).contains(ClaudeHooks.marker))
    }

    @Test func missingFileStartsFromAnEmptyObject() throws {
        let change = try ClaudeSettingsChange(.install(cli: cli), file: settings)
        _ = try change.apply()

        #expect(change.original == nil)
        #expect(try ClaudeHooks.state(of: JSONDocument(Data(contentsOf: settings)).root, cli: cli) == .setUp)
    }

    @Test func diffShowsTheAddedHandlersAndSkipsTheRest() throws {
        try fixture("claude-settings").write(to: settings)

        let diff = try ClaudeSettingsChange(.install(cli: cli), file: settings).diff

        #expect(diff.contains { $0.kind == .added && $0.text.contains("play attention --quiet") })
        #expect(diff.contains { $0.kind == .skipped })
        #expect(!diff.contains { $0.text.contains("cleanupPeriodDays") })
    }

    private func fixture(_ name: String) throws -> Data {
        try Data(contentsOf: try #require(Bundle(for: BundleToken.self).url(forResource: name, withExtension: "json")))
    }

    private func keys(of value: JSONValue?) -> [String] {
        guard case .object(let members) = value else { return [] }
        return members.map(\.key)
    }
}
