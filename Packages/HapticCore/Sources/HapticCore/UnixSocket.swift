import Foundation

public struct SocketError: Error, Sendable {
    public let code: Int32
}

public func connectUnixSocket(path: String, timeout: TimeInterval) throws(SocketError) -> Int32 {
    let fd = try openUnixSocket(path: path) { fd, address, length in connect(fd, address, length) }
    var interval = timeval(tv_sec: Int(timeout), tv_usec: Int32((timeout - timeout.rounded(.down)) * 1_000_000))
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &interval, socklen_t(MemoryLayout<timeval>.size))
    setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &interval, socklen_t(MemoryLayout<timeval>.size))
    return fd
}

public func listenUnixSocket(path: String) throws(SocketError) -> Int32 {
    unlink(path)
    let fd = try openUnixSocket(path: path) { fd, address, length in bind(fd, address, length) }
    chmod(path, 0o600)
    guard listen(fd, 16) == 0 else {
        let code = errno
        close(fd)
        throw SocketError(code: code)
    }
    return fd
}

public func readSocketLine(_ fd: Int32) -> String? {
    var bytes: [UInt8] = []
    var byte: UInt8 = 0
    while read(fd, &byte, 1) == 1 {
        if byte == UInt8(ascii: "\n") { return String(decoding: bytes, as: UTF8.self) }
        bytes.append(byte)
    }
    return nil
}

@discardableResult
public func writeSocketLine(_ fd: Int32, _ line: String) -> Bool {
    let bytes = Array((line + "\n").utf8)
    return bytes.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) } == bytes.count
}

private func openUnixSocket(path: String, _ attach: (Int32, UnsafePointer<sockaddr>, socklen_t) -> Int32) throws(SocketError) -> Int32 {
    var address = sockaddr_un()
    address.sun_family = sa_family_t(AF_UNIX)
    let pathBytes = Array(path.utf8)
    guard pathBytes.count < MemoryLayout.size(ofValue: address.sun_path) else { throw SocketError(code: ENAMETOOLONG) }
    withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: pathBytes) }

    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    guard fd >= 0 else { throw SocketError(code: errno) }
    var noSigPipe: Int32 = 1
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))

    let result = withUnsafePointer(to: &address) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { attach(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
    }
    guard result == 0 else {
        let code = errno
        close(fd)
        throw SocketError(code: code)
    }
    return fd
}
