import Foundation

public func sendControlRequest(_ request: Request, timeout: TimeInterval = 5) throws -> Response {
    let fd = try connectUnixSocket(path: controlSocketPath, timeout: timeout)
    defer { close(fd) }

    let line = String(decoding: try JSONEncoder().encode(request), as: UTF8.self)
    guard writeSocketLine(fd, line), let reply = readSocketLine(fd) else { throw SocketError(code: errno) }
    return try JSONDecoder().decode(Response.self, from: Data(reply.utf8))
}

public func waitForControlSocket() {
    for _ in 0..<100 {
        if let fd = try? connectUnixSocket(path: controlSocketPath, timeout: 1) {
            close(fd)
            return
        }
        usleep(50_000)
    }
}

public func runTool(_ path: String, _ arguments: [String]) -> Int32 {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = arguments
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    guard (try? process.run()) != nil else { return -1 }

    process.waitUntilExit()
    return process.terminationStatus
}
