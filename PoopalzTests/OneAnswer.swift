import Foundation
import Network

/// A server on this computer that takes anything, and remembers the body of each request.
actor OneAnswer {
    nonisolated let url: URL
    private let listener: NWListener
    private(set) var bodies: [String] = []

    init() async throws {
        let listener = try NWListener(using: .tcp, on: .any)
        self.listener = listener
        let (calls, call) = AsyncStream<NWConnection>.makeStream()
        listener.newConnectionHandler = { call.yield($0) }
        let port = await withCheckedContinuation { (ready: CheckedContinuation<UInt16, Never>) in
            listener.stateUpdateHandler = { if case .ready = $0 { ready.resume(returning: listener.port!.rawValue) } }
            listener.start(queue: .global())
        }
        url = URL(string: "http://localhost:\(port)/")!
        Task { [weak self] in for await one in calls { Task { await self?.take(one) } } }
    }

    deinit { listener.cancel() }

    private func take(_ connection: NWConnection) async {
        connection.start(queue: .global())
        var got = ""
        while true {
            let more = await withCheckedContinuation { next in
                connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { data, _, _, _ in next.resume(returning: data) }
            }
            guard let more else { return connection.cancel() }
            got += String(decoding: more, as: UTF8.self)
            guard let head = got.range(of: "\r\n\r\n") else { continue }
            let length = got[..<head.lowerBound].lowercased().split(separator: "\r\n").first { $0.hasPrefix("content-length:") }.flatMap { Int($0.dropFirst(15).trimmingCharacters(in: .whitespaces)) } ?? 0
            let body = got[head.upperBound...]
            guard body.utf8.count >= length else { continue }
            bodies.append(String(body))
            connection.send(content: Data("HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\n{}".utf8), completion: .contentProcessed { _ in connection.cancel() })
            return
        }
    }
}
