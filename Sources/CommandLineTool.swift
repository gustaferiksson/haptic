import Foundation

enum CommandLineToolState: Equatable {
    case notInstalled, occupied
    case installed(path: String)
}

let commandLineToolLink = "/usr/local/bin/haptic"
private let bundledCommandLineTool = Bundle.main.bundleURL.appending(path: "Contents/Helpers/haptic")

func commandLineToolState() -> CommandLineToolState {
    let bundled = bundledCommandLineTool.resolvingSymlinksInPath().path
    if let path = ["/opt/homebrew/bin/haptic", commandLineToolLink].first(where: { URL(filePath: $0).resolvingSymlinksInPath().path == bundled }) {
        return .installed(path: path)
    }
    guard (try? FileManager.default.attributesOfItem(atPath: commandLineToolLink)) != nil else { return .notInstalled }
    return .occupied
}

@MainActor
func installCommandLineTool() -> String? {
    let target = bundledCommandLineTool.path.replacing("\\", with: "\\\\").replacing("\"", with: "\\\"")
    let privileges = FileManager.default.isWritableFile(atPath: "/usr/local/bin") ? "" : " with prompt \"Haptic wants to add the haptic command to /usr/local/bin.\" with administrator privileges"
    let source = "do shell script \"mkdir -p /usr/local/bin && ln -sfn \" & quoted form of \"\(target)\" & \" \(commandLineToolLink)\"\(privileges)"
    var error: NSDictionary?
    NSAppleScript(source: source)?.executeAndReturnError(&error)

    guard let error, error[NSAppleScript.errorNumber] as? Int != -128 else { return nil }
    return error[NSAppleScript.errorMessage] as? String ?? "The command couldn’t be linked."
}
