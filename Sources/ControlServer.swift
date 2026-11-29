import Foundation
import HapticCore

final class ControlServer: Sendable {
    private let source: any DispatchSourceRead

    init(listener: Int32, player: Player, openSettings: @escaping @Sendable () async -> Void = {}) {
        source = DispatchSource.makeReadSource(fileDescriptor: listener, queue: .global())
        source.setEventHandler { Self.acceptClient(on: listener, player: player, openSettings: openSettings) }
        source.setCancelHandler { close(listener) }
        source.resume()
    }

    func stop() {
        source.cancel()
    }

    private static func acceptClient(on listener: Int32, player: Player, openSettings: @escaping @Sendable () async -> Void) {
        let client = accept(listener, nil, nil)
        guard client >= 0 else { return }
        Task.detached { await serve(client, player: player, openSettings: openSettings) }
    }

    private static func serve(_ client: Int32, player: Player, openSettings: @Sendable () async -> Void) async {
        defer { close(client) }

        var timeout = timeval(tv_sec: 2, tv_usec: 0)
        setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        var noSigPipe: Int32 = 1
        setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))
        guard let line = readSocketLine(client) else { return }

        let response = await respond(to: line, player: player, openSettings: openSettings)
        guard let data = try? JSONEncoder().encode(response) else { return }
        writeSocketLine(client, String(decoding: data, as: UTF8.self))
    }

    private static func respond(to line: String, player: Player, openSettings: @Sendable () async -> Void) async -> Response {
        guard let request = try? JSONDecoder().decode(Request.self, from: Data(line.utf8)) else {
            return Response(ok: false, error: .badRequest, message: "Haptic couldn't read that request.")
        }
        if request.cmd == .status { return await player.status() }
        if request.cmd == .settings {
            await openSettings()
            return Response(ok: true)
        }

        guard let haptic = request.haptic else {
            return Response(ok: false, error: .badRequest, message: "A play request needs a haptic name.")
        }
        return await player.play(haptic, on: request.device)
    }
}
