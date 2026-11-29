import Foundation

public func sendControlRequest(_ request: Request, timeout: TimeInterval = 5) throws -> Response {
    let fd = try connectUnixSocket(path: controlSocketPath, timeout: timeout)
    defer { close(fd) }

    let line = String(decoding: try JSONEncoder().encode(request), as: UTF8.self)
    guard writeSocketLine(fd, line), let reply = readSocketLine(fd) else { throw SocketError(code: errno) }
    return try JSONDecoder().decode(Response.self, from: Data(reply.utf8))
}
