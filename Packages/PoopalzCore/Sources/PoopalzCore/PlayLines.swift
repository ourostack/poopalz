import Foundation

/// The line over a WebSocket. It pings every 10 seconds: that's how the server knows a phone is still there, and how the
/// phone finds out that it isn't connected any more.
struct SocketLine: PlayLine {
    let heard: AsyncStream<PlayHeard>
    private let task: URLSessionWebSocketTask

    /// Waits for the server's hello, or throws what the API said instead.
    static func open(_ task: URLSessionWebSocketTask) async throws -> SocketLine {
        task.resume()
        do {
            let hi = try await next(task)
            return SocketLine(task: task, first: hi)
        } catch {
            task.cancel()
            // A refusal comes before there is a WebSocket, so only its status is known.
            switch (task.response as? HTTPURLResponse)?.statusCode {
            case 401: throw PoopalzServiceError.api(status: 401, code: "unauthorized", message: "Sign in again.")
            case 404: throw PoopalzServiceError.api(status: 404, code: "drop_not_found", message: "No such drop.")
            case 409: throw PoopalzServiceError.api(status: 409, code: "not_there", message: "They've finished.")
            default: throw PoopalzServiceError.unreachable
            }
        }
    }

    private init(task: URLSessionWebSocketTask, first: PlayHeard?) {
        self.task = task
        let (stream, heard) = AsyncStream.makeStream(of: PlayHeard.self)
        self.heard = stream
        if let first { heard.yield(first) }
        let alive = Heartbeat()
        let listening = Task {
            do {
                while true { if let message = try await Self.next(task, alive: alive) { heard.yield(message) } }
            } catch { heard.finish() }
        }
        let pinging = Task {
            while !Task.isCancelled {
                task.send(.string("ping")) { _ in }
                try? await Task.sleep(for: .seconds(10))
                if await alive.silent(for: 25) { task.cancel() }
            }
        }
        heard.onTermination = { _ in
            pinging.cancel()
            listening.cancel()
            task.cancel(with: .normalClosure, reason: nil)
        }
    }

    /// The next message, or nil for one this version doesn't know. Throws when the line has closed.
    private static func next(_ task: URLSessionWebSocketTask, alive: Heartbeat? = nil) async throws -> PlayHeard? {
        let message = try await task.receive()
        await alive?.beat()
        guard case .string(let text) = message else { return nil }
        return try? JSONDecoder.poopalz.decode(PlayHeard.self, from: Data(text.utf8))
    }

    func say(_ said: PlaySaid) {
        guard let body = try? JSONEncoder.poopalz.encode(said) else { return }
        let task = task
        task.send(.string(String(decoding: body, as: UTF8.self))) { _ in
            if said == .bye { task.cancel(with: .normalClosure, reason: nil) }
        }
    }

    func close() { task.cancel(with: .goingAway, reason: nil) }
}

private actor Heartbeat {
    private var last = ContinuousClock.now
    func beat() { last = .now }
    func silent(for seconds: Int) -> Bool { ContinuousClock.now - last > .seconds(seconds) }
}

/// A line with nobody at the other end but the test that holds it.
public final class FakeLine: PlayLine, @unchecked Sendable {
    public let heard: AsyncStream<PlayHeard>
    private let hearing: AsyncStream<PlayHeard>.Continuation
    private let lock = NSLock()
    private var log: [PlaySaid] = []
    private var shut = false

    init() { (heard, hearing) = AsyncStream.makeStream(of: PlayHeard.self) }

    /// Everything the app has said on it.
    public var said: [PlaySaid] { lock.withLock { log } }
    public var isClosed: Bool { lock.withLock { shut } }

    public func hear(_ message: PlayHeard) { hearing.yield(message) }

    public func say(_ said: PlaySaid) {
        lock.withLock { log.append(said) }
        if said == .bye { close() }
    }

    public func close() {
        lock.withLock { shut = true }
        hearing.finish()
    }
}
