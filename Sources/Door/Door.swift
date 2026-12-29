// The door: the host hands in one line, everything that can run does, and the lines that come out are handed back.
// All the brain's code is on one actor whose executor is a plain queue, so async code runs only while the host is in here.
public final class DoorExecutor: SerialExecutor, @unchecked Sendable {
    private var queue: [UnownedJob] = []
    public func enqueue(_ job: consuming ExecutorJob) { queue.append(UnownedJob(job)) }
    public func asUnownedSerialExecutor() -> UnownedSerialExecutor { UnownedSerialExecutor(ordinary: self) }
    func drain() { while !queue.isEmpty { queue.removeFirst().runSynchronously(on: asUnownedSerialExecutor()) } }
}
@globalActor public actor Brain {
    public static let shared = Brain()
    static let executor = DoorExecutor()
    public nonisolated var unownedExecutor: UnownedSerialExecutor { Self.executor.asUnownedSerialExecutor() }
}

@Brain final class Host {
    static let it = Host()
    var out: [String] = [], waiting: [Int: CheckedContinuation<String, any Error>] = [:], next = 1
    struct Refused: Error { var why: String }
    func ask(_ job: String) async throws -> String {
        let id = next; next += 1
        out.append("job \(id) \(job)")
        return try await withCheckedThrowingContinuation { waiting[id] = $0 }
    }
    func answer(_ id: Int, _ text: String) {
        guard let one = waiting.removeValue(forKey: id) else { return out.append("late \(id)") }
        text.hasPrefix("!") ? one.resume(throwing: Refused(why: text)) : one.resume(returning: text)
    }
}

/// The shape of LogBackup.syncOnce: it reads the log again after every answer, goes round again on a 409, and stops for a sign-out.
@Brain final class Backup {
    static let it = Backup()
    var log: Set<String> = ["a"], signedIn = true, running = false, again = false
    func sync() async {
        guard !running else { return again = true }
        running = true; defer { running = false }
        repeat { again = false; Host.it.out.append("status \(await once())") } while again
    }
    private func once() async -> String {
        for _ in 0..<5 {
            do {
                let server = Set(try await Host.it.ask("get").split(separator: ",").map(String.init))
                guard signedIn else { return "stopped" }
                let both = log.union(server)
                do { _ = try await Host.it.ask("put " + both.sorted().joined(separator: ",")) } catch let r as Host.Refused where r.why == "!409" { continue }
                guard signedIn else { return "stopped" }
                if !log.isSubset(of: both) { again = true }
                log.formUnion(both)
                return "saved " + log.sorted().joined(separator: ",")
            } catch { return "failed \(error)" }
        }
        return "gave up"
    }
}

@Brain func handle(_ line: String) async {
    let w = line.split(separator: " ", maxSplits: 2).map(String.init)
    switch w[0] {
    case "sync": await Backup.it.sync()
    case "log": Backup.it.log.insert(w[1])
    case "signout": Backup.it.signedIn = false
    case "answer": Host.it.answer(Int(w[1])!, w.count > 2 ? w[2] : "")
    case "many":
        let all = (0..<Int(w[1])!).map { i in Task { @Brain in await Task.yield(); return i } }
        var n = 0
        for one in all { n += await one.value }
        Host.it.out.append("sum \(n)")
    default: Host.it.out.append("unknown")
    }
}
@Brain private func take() { taken = Host.it.out; Host.it.out = [] }
nonisolated(unsafe) private var taken: [String] = []

public func door(_ line: String) -> String {
    Task { @Brain in await handle(line) }
    Brain.executor.drain()
    Task { @Brain in take() }
    Brain.executor.drain()
    return taken.joined(separator: "\n")
}

// The same call as two C functions, for a browser and for Android's Java side.
nonisolated(unsafe) private var room = UnsafeMutablePointer<UInt8>.allocate(capacity: 1)
nonisolated(unsafe) private var reply = UnsafeMutablePointer<UInt8>.allocate(capacity: 1)
#if arch(wasm32)
@_expose(wasm, "brain_room") @_cdecl("brain_room") public func brainRoom(_ n: Int32) -> UnsafeMutablePointer<UInt8> { room.deallocate(); room = .allocate(capacity: Int(n)); return room }
@_expose(wasm, "brain_on") @_cdecl("brain_on") public func brainOn(_ n: Int32) -> Int32 {
    let bytes = Array(door(String(decoding: UnsafeBufferPointer(start: room, count: Int(n)), as: UTF8.self)).utf8)
    reply.deallocate(); reply = .allocate(capacity: bytes.count + 1); reply.initialize(from: bytes, count: bytes.count)
    return Int32(bytes.count)
}
@_expose(wasm, "brain_reply") @_cdecl("brain_reply") public func brainReply() -> UnsafeMutablePointer<UInt8> { reply }
#endif
