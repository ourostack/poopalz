import Synchronization
#if canImport(Glibc)
import Glibc
#elseif canImport(Android)
import Android
#endif
func thread() -> UInt {
#if arch(wasm32)
    0
#elseif canImport(Glibc)
    UInt(pthread_self())
#else
    UInt(bitPattern: pthread_self())
#endif
}
// The door: the host hands in one line, everything that can run does, and the lines that come out are handed back.
// All the brain's code is on one actor whose executor is a plain queue, so async code runs only while the host is in here.
public final class DoorExecutor: SerialExecutor, TaskExecutor, @unchecked Sendable {
    private let queue = Mutex<[UnownedJob]>([])
    private let inside = Mutex<UInt?>(nil)
    /// Jobs that came from anywhere but the thread at the door. There should never be one.
    let strayed = Mutex(0)
    func enter() { inside.withLock { $0 = thread() } }
    func leave() { inside.withLock { $0 = nil } }
    public func enqueue(_ job: consuming ExecutorJob) {
        let job = UnownedJob(job)
        if inside.withLock({ $0 }) != thread() { strayed.withLock { $0 += 1 } }
        queue.withLock { $0.append(job) }
    }
    public func asUnownedSerialExecutor() -> UnownedSerialExecutor { UnownedSerialExecutor(ordinary: self) }
    public func asUnownedTaskExecutor() -> UnownedTaskExecutor { UnownedTaskExecutor(ordinary: self) }
    func drain() {
        while let job = queue.withLock({ $0.isEmpty ? nil : $0.removeFirst() }) { job.runSynchronously(isolatedTo: asUnownedSerialExecutor(), taskExecutor: asUnownedTaskExecutor()) }
    }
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

@Brain func one(_ i: Int) async -> Int { i }
/// The only way code in the brain starts a task. A bare `Task { }` goes back to Swift's shared threads when an answer resumes it.
@Brain @discardableResult func go<T: Sendable>(_ work: @escaping @Brain @Sendable () async -> T) -> Task<T, Never> {
    Task(executorPreference: Brain.executor) { await work() }
}
@Brain final class Room { static let it = Room(); var waiting: Task<Void, Never>?; var say: AsyncStream<String>.Continuation? }
func apart(_ i: Int) async -> Int { await one(i) }
@Brain func many(_ n: Int) async -> Int {
    await withTaskGroup(of: Int.self) { g in
        for i in 0..<n { g.addTask { @Sendable in await apart(i) } }
        var sum = 0
        for await i in g { sum += i }
        return sum
    }
}

@Brain func handle(_ line: String) async {
    let w = line.split(separator: " ", maxSplits: 2).map(String.init)
    switch w[0] {
    case "sync": await Backup.it.sync()
    case "log": Backup.it.log.insert(w[1])
    case "signout": Backup.it.signedIn = false
    case "answer": Host.it.answer(Int(w[1])!, w.count > 2 ? w[2] : "")
    case "many": // nested plain tasks, as the app starts them
        let all = (0..<Int(w[1])!).map { i in go { await one(i) } }
        var n = 0
        for one in all { n += await one.value }
        Host.it.out.append("sum \(n)")
    case "group": Host.it.out.append("sum \(await many(Int(w[1])!))")
    case "pause": // a pause is a job, never Task.sleep
        Room.it.waiting = go { do { _ = try await Host.it.ask("wake 500"); Host.it.out.append(Task.isCancelled ? "cancelled" : "woke") } catch { Host.it.out.append("stopped") } }
    case "cancel": Room.it.waiting?.cancel()
    case "listen":
        let (heard, say) = AsyncStream.makeStream(of: String.self)
        Room.it.say = say
        go { for await m in heard { Host.it.out.append("heard \(m)") }; Host.it.out.append("line closed") }
    case "say": Room.it.say?.yield(w[1])
    case "hangup": Room.it.say?.finish()
    default: Host.it.out.append("unknown")
    }
}
nonisolated(unsafe) private var taken: [String] = []
@Brain private func take() { taken = Host.it.out; Host.it.out = [] }

public func door(_ line: String) -> String {
    let e = Brain.executor
    e.enter(); defer { e.leave() }
    Task(executorPreference: e) { await handle(line) }
    e.drain()
    Task(executorPreference: e) { await take() }
    e.drain()
    let n = e.strayed.withLock { $0 }
    return (taken + (n == 0 ? [] : ["STRAYED \(n)"])).joined(separator: "\n")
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
