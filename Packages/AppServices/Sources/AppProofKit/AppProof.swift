import CryptoKit
import DeviceCheck
import Foundation
import Synchronization

/// Shows a server that a request comes from the real app on a real phone. Nobody sees it, and it holds a request up for
/// `patience` at most. The server's half is api/src/attest.ts.
///
/// The phone makes a key once, and Apple says it's our app's. Then it signs each request that matters, with a challenge the
/// server gave out and takes once.
public actor AppProof {
    /// What `X-App-Proof` says when there's no proof. The server lets the request through and counts why.
    public enum Without: String, Sendable {
        /// This device can't make one, such as the simulator.
        case unsupported
        /// Apple or our server didn't answer.
        case unavailable
        /// This phone or our server said no.
        case failed
        /// It took longer than `patience`.
        case late
    }

    private enum Failure: Error { case unreachable, refused }
    private struct Challenge: Decodable { var challenge: String; var seconds: Double }
    private struct Key: Encodable { var key: String; var challenge: String; var attestation: Data }
    private struct Proof: Encodable { var key: String; var challenge: String; var assertion: Data }

    private static let keyName = "AppProof.key"
    private static let newKeyName = "AppProof.newKey"

    private let base: URL
    private let session: URLSession
    private let suite: String?
    private let patience: Duration
    private let attester: any AppAttester
    private var held: (challenge: String, until: Date)?
    private var preparing: Task<Void, any Error>?
    /// Proofs still being made after their request went without.
    private var overdue: Set<UUID> = []
    private var making: Set<UUID> = []
    /// Once Apple or the server refuses a key, another would go the same way, so it waits for the next launch.
    private var refused = false
    /// Goes up when the key is forgotten, so one still being made isn't kept for whoever comes next.
    private var turn = 0

    public init(base: URL, session: URLSession = .shared, suite: String? = nil, patience: Duration = .seconds(1.5)) {
        self.init(base: base, session: session, suite: suite, patience: patience, attester: SystemAppAttester())
    }

    init(base: URL, session: URLSession, suite: String?, patience: Duration, attester: any AppAttester) {
        self.base = base
        self.session = session
        self.suite = suite
        self.patience = patience
        self.attester = attester
    }

    private var defaults: UserDefaults { suite.flatMap(UserDefaults.init(suiteName:)) ?? .standard }

    /// Gets a key and a challenge ready, so the next proof is quick. Call it when somebody might be about to sign in.
    public func prepare() async {
        guard attester.isSupported else { return }
        try? await getReady()
    }

    /// What to send as `X-App-Proof` with this request.
    public nonisolated func proof(method: String, path: String, body: Data) async -> String {
        guard attester.isSupported else { return Without.unsupported.rawValue }
        // One slow answer is enough of a wait. Until it comes, the rest go without at once.
        if await !overdue.isEmpty { return Without.late.rawValue }
        let id = UUID()
        // A task group would wait for the slow one, so whichever is first answers.
        return await withCheckedContinuation { continuation in
            let first = First(continuation)
            Task { first.answer(await self.make(id, method: method, path: path, body: body)) }
            Task {
                try? await Task.sleep(for: patience)
                if first.answer(Without.late.rawValue) { await self.isOverdue(id) }
            }
        }
    }

    /// Call it with the `X-App-Proof` a response carries. `unknown` means the server no longer has this key.
    public func heard(_ answer: String) {
        guard answer == "unknown" else { return }
        forget()
        Task { await prepare() }
    }

    /// Somebody signed out. The next person gets their own key.
    public func startOver() async {
        forget()
        await prepare()
    }

    private func forget() {
        turn += 1
        defaults.removeObject(forKey: Self.keyName)
        defaults.removeObject(forKey: Self.newKeyName)
    }

    private func isOverdue(_ id: UUID) {
        if making.contains(id) { overdue.insert(id) }
    }

    private func make(_ id: UUID, method: String, path: String, body: Data) async -> String {
        making.insert(id)
        defer {
            making.remove(id)
            overdue.remove(id)
        }
        return await sign(method: method, path: path, body: body)
    }

    private func sign(method: String, path: String, body: Data) async -> String {
        do {
            let bodyHash = SHA256.hash(data: body).map { String(format: "%02x", $0) }.joined()
            let end = [method, path, bodyHash].joined(separator: "\n")
            let proof: Proof
            do {
                proof = try await signed(end)
            } catch let error as DCError where error.code == .invalidKey {
                // Keys don't move to a new phone, but what we remember about them does.
                forget()
                proof = try await signed(end)
            }
            Task { await prepare() }
            return try JSONEncoder().encode(proof).base64EncodedString()
        } catch Failure.unreachable {
            return Without.unavailable.rawValue
        } catch let error as DCError where error.code == .serverUnavailable {
            return Without.unavailable.rawValue
        } catch {
            return Without.failed.rawValue
        }
    }

    private func signed(_ end: String) async throws -> Proof {
        let (key, challenge) = try await take()
        let assertion = try await attester.sign(key, hash: Data(SHA256.hash(data: Data("\(challenge)\n\(end)".utf8))))
        return Proof(key: key, challenge: challenge, assertion: assertion)
    }

    /// The key, and a challenge nobody else gets.
    private func take() async throws -> (key: String, challenge: String) {
        while true {
            if let ready {
                held = nil
                return ready
            }
            try await getReady()
        }
    }

    private var ready: (key: String, challenge: String)? {
        guard let key = defaults.string(forKey: Self.keyName), let held, held.until > .now else { return nil }
        return (key, held.challenge)
    }

    /// One at a time, so two callers never make two keys. It looks again after waiting, because the key can be forgotten
    /// meanwhile.
    private func getReady() async throws {
        while ready == nil {
            if let preparing {
                try await preparing.value
                continue
            }
            let task = Task {
                defer { preparing = nil }
                if defaults.string(forKey: Self.keyName) == nil { try await register() }
                if held.map({ $0.until <= .now }) ?? true { held = try await challenge() }
            }
            preparing = task
            try await task.value
        }
    }

    private func register() async throws {
        if refused { throw Failure.refused }
        let turn = turn
        let challenge = try await challenge().challenge
        let remembered = defaults.string(forKey: Self.newKeyName)
        do {
            let key: String
            if let remembered {
                key = remembered
            } else {
                key = try await attester.makeKey()
                guard turn == self.turn else { return }
                defaults.set(key, forKey: Self.newKeyName)
            }
            let attestation = try await attester.attest(key, hash: Data(SHA256.hash(data: Data(challenge.utf8))))
            _ = try await post("/v1/app/keys", Key(key: key, challenge: challenge, attestation: attestation))
            guard turn == self.turn else { return }
            defaults.set(key, forKey: Self.keyName)
            defaults.removeObject(forKey: Self.newKeyName)
        } catch let error as DCError where error.code == .serverUnavailable {
            // Apple asks for the same key again later.
            throw error
        } catch {
            // Apple attests a key once, so this one is spent.
            defaults.removeObject(forKey: Self.newKeyName)
            // One we remember may have been made on another phone, which says nothing about the next.
            let moved = remembered != nil && (error as? DCError)?.code == .invalidKey
            if case Failure.unreachable = error {} else if !moved { refused = true }
            throw error
        }
    }

    private func challenge() async throws -> (challenge: String, until: Date) {
        let sent = Date.now
        let data = try await post("/v1/app/challenge", Optional<Key>.none)
        guard let answer = try? JSONDecoder().decode(Challenge.self, from: data) else { throw Failure.unreachable }
        // A minute early, so it can't run out on the way.
        return (answer.challenge, sent.addingTimeInterval(answer.seconds - 60))
    }

    private func post(_ path: String, _ body: Key?) async throws -> Data {
        var request = URLRequest(url: base.appendingPathComponent(path))
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        if let body {
            request.httpBody = try JSONEncoder().encode(body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        guard let (data, response) = try? await session.data(for: request), let status = (response as? HTTPURLResponse)?.statusCode else { throw Failure.unreachable }
        switch status {
        case 200..<300: return data
        case 400: throw Failure.refused
        default: throw Failure.unreachable
        }
    }
}

/// Gives a continuation the first answer and drops the rest. Says whether this was the first.
private final class First: Sendable {
    private let waiting: Mutex<CheckedContinuation<String, Never>?>

    init(_ continuation: CheckedContinuation<String, Never>) { waiting = Mutex(continuation) }

    @discardableResult func answer(_ value: String) -> Bool {
        let first = waiting.withLock { waiting in
            defer { waiting = nil }
            return waiting
        }
        first?.resume(returning: value)
        return first != nil
    }
}
