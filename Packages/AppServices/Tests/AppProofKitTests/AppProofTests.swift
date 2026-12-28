import CryptoKit
import DeviceCheck
import Foundation
import Synchronization
import Testing
@testable import AppProofKit

/// A phone whose Secure Enclave we can steer.
private final class FakePhone: AppAttester {
    struct State {
        var made = 0
        var attested: [String] = []
        var signed: [(key: String, hash: Data)] = []
        var attestError: DCError.Code?
        /// Keys that aren't on this phone.
        var gone: Set<String> = []
        var wait = Duration.zero
    }

    let isSupported: Bool
    let state = Mutex(State())

    var now: State { state.withLock { $0 } }

    init(isSupported: Bool = true) { self.isSupported = isSupported }

    func makeKey() async throws -> String { state.withLock { $0.made += 1; return "key\($0.made)" } }

    func attest(_ key: String, hash: Data) async throws -> Data {
        // Like Apple's, it can't be cancelled.
        let wait = now.wait
        await Task.detached { try? await Task.sleep(for: wait) }.value
        return try state.withLock {
            if let code = $0.attestError { throw DCError(code) }
            if $0.gone.contains(key) { throw DCError(.invalidKey) }
            $0.attested.append(key)
            return Data("attested".utf8)
        }
    }

    func sign(_ key: String, hash: Data) async throws -> Data {
        try state.withLock {
            if $0.gone.contains(key) { throw DCError(.invalidKey) }
            $0.signed.append((key, hash))
            return Data("signed".utf8)
        }
    }
}

/// Our server: numbered challenges, and whatever it says about a key.
private final class FakeServer: URLProtocol, @unchecked Sendable {
    struct State { var challenges = 0; var keys = 0; var keyStatus = 201; var down = false }
    static let state = Mutex(State())
    static var now: State { state.withLock { $0 } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let answer: (Int, String)? = Self.state.withLock {
            if $0.down { return nil }
            if request.url?.path == "/v1/app/challenge" {
                $0.challenges += 1
                return (201, #"{"challenge":"c\#($0.challenges)","seconds":600}"#)
            }
            $0.keys += 1
            return ($0.keyStatus, "{}")
        }
        guard let (status, body) = answer else { client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet)); return }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@Suite(.serialized) struct AppProofTests {
    private struct Sent: Decodable { var key: String; var challenge: String; var assertion: Data }

    private let phone = FakePhone()
    private let suite = "AppProofTests.\(UUID().uuidString)"

    init() { FakeServer.state.withLock { $0 = .init() } }

    private func app(_ phone: FakePhone? = nil, patience: Duration = .seconds(30)) -> AppProof {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [FakeServer.self]
        return AppProof(base: URL(string: "https://api.test")!, session: URLSession(configuration: config), suite: suite, patience: patience, attester: phone ?? self.phone)
    }

    private func ask(_ app: AppProof) async -> String { await app.proof(method: "POST", path: "/v1/accounts", body: Data("{}".utf8)) }

    private func sent(_ header: String) throws -> Sent { try JSONDecoder().decode(Sent.self, from: try #require(Data(base64Encoded: header))) }

    @Test func itSignsTheRequestWithAFreshChallengeAndOneKey() async throws {
        let app = app()
        await app.prepare()
        let (first, second) = (try sent(await ask(app)), try sent(await ask(app)))
        #expect([first.key, second.key] == ["key1", "key1"])
        #expect(first.challenge != second.challenge)
        let text = "\(first.challenge)\nPOST\n/v1/accounts\n44136fa355b3678a1146ad16f7e8649e94fb4fc21fe77e8310c060f61caaff8a"
        #expect(phone.now.signed[0].hash == Data(SHA256.hash(data: Data(text.utf8))))
        // The next launch uses the same key.
        #expect(try sent(await ask(self.app())).key == "key1")
        #expect(phone.now.attested == ["key1"])
    }

    @Test func requestsAtTheSameTimeShareAKeyAndNeverAChallenge() async throws {
        let app = app()
        async let a = ask(app)
        async let b = ask(app)
        async let c = ask(app)
        let all = try await [a, b, c].map(sent)
        #expect(Set(all.map(\.key)) == ["key1"])
        #expect(Set(all.map(\.challenge)).count == 3)
    }

    @Test func aDeviceThatCantSaysSoAndAsksNobody() async {
        #expect(await ask(app(FakePhone(isSupported: false))) == "unsupported")
        #expect(FakeServer.now.challenges == 0)
    }

    @Test func whenAppleIsDownItTriesTheSameKeyLater() async throws {
        let app = app()
        phone.state.withLock { $0.attestError = .serverUnavailable }
        #expect(await ask(app) == "unavailable")
        phone.state.withLock { $0.attestError = nil }
        #expect(try sent(await ask(app)).key == "key1")
    }

    @Test func whenOurServerIsDownItTriesAgainNextTime() async throws {
        let app = app()
        FakeServer.state.withLock { $0.down = true }
        #expect(await ask(app) == "unavailable")
        FakeServer.state.withLock { $0.down = false }
        #expect(try sent(await ask(app)).key == "key1")
    }

    @Test func aSlowPhoneHoldsNobodyUp() async throws {
        phone.state.withLock { $0.wait = .seconds(60) }
        let app = app(patience: .milliseconds(50))
        let began = ContinuousClock.now
        #expect(await ask(app) == "late")
        #expect(ContinuousClock.now - began < .seconds(30))
    }

    @Test func onlyTheFirstWaitsForASlowPhone() async throws {
        phone.state.withLock { $0.wait = .seconds(12) }
        let app = app(patience: .seconds(4))
        #expect(await ask(app) == "late")
        let began = ContinuousClock.now
        for _ in 0..<5 { #expect(await ask(app) == "late") }
        #expect(ContinuousClock.now - began < .seconds(4))
        // Once it's there, it's used.
        await app.prepare()
        try await Task.sleep(for: .seconds(1))
        #expect(try sent(await ask(app)).key == "key1")
    }

    @Test func aRefusedKeyIsntTriedAgainUntilTheNextLaunch() async throws {
        FakeServer.state.withLock { $0.keyStatus = 400 }
        let app = app()
        #expect(await ask(app) == "failed")
        #expect(await ask(app) == "failed")
        #expect(FakeServer.now.keys == 1)
        FakeServer.state.withLock { $0.keyStatus = 201 }
        #expect(try sent(await ask(self.app())).key == "key2")
    }

    @Test func itMakesAnotherKeyWhenThisOneIsGone() async throws {
        let app = app()
        #expect(try sent(await ask(app)).key == "key1")
        // Moved to a new phone, so the key we remember isn't here.
        phone.state.withLock { $0.gone = ["key1"] }
        #expect(try sent(await ask(app)).key == "key2")
        // The server lost it.
        await app.heard("unknown")
        // It has another before anybody asks.
        for _ in 0..<500 where phone.now.attested.last != "key3" { try await Task.sleep(for: .milliseconds(20)) }
        #expect(phone.now.attested.last == "key3")
        #expect(try sent(await ask(app)).key == "key3")
        await app.startOver()
        #expect(try sent(await ask(app)).key == "key4")
    }

    @Test func aHalfMadeKeyFromAnotherPhoneIsReplaced() async throws {
        phone.state.withLock { $0.attestError = .serverUnavailable }
        #expect(await ask(app()) == "unavailable")
        phone.state.withLock { $0.attestError = nil; $0.gone = ["key1"] }
        #expect(try sent(await ask(app())).key == "key2")
    }

    @Test func aKeyBeingMadeAtSignOutIsntKeptForTheNextPerson() async throws {
        phone.state.withLock { $0.wait = .seconds(2) }
        let app = app()
        let first = Task { await app.prepare() }
        while phone.now.made == 0 { try await Task.sleep(for: .milliseconds(10)) }
        await app.startOver()
        await first.value
        #expect(try sent(await ask(app)).key == "key2")
    }
}
