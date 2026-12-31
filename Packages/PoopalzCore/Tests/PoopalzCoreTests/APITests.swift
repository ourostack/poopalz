import Foundation
import Testing
@testable import PoopalzCore

@Suite struct Invites {
    @Test func theLinkCarriesTheCode() {
        #expect(InviteLink.url(for: "ABC123").absoluteString == "https://poopalz.com/p/ABC123")
    }

    @Test(arguments: [
        ("https://poopalz.com/p/k3x9qa2m", "k3x9qa2m"),
        ("https://www.poopalz.com/p/K3X9QA2M/", "k3x9qa2m"),
        ("http://poopalz.com/p/k3x9qa2m?ref=x", "k3x9qa2m"),
        ("poopalz://p/k3x9qa2m", "k3x9qa2m"),
        ("POOPALZ://p/k3x9qa2m", "k3x9qa2m"),
    ])
    func linksParse(url: String, code: String) {
        #expect(InviteLink.code(from: URL(string: url)!) == code)
    }

    @Test(arguments: ["https://example.com/p/ABC123", "https://poopalz.com/q/ABC123", "https://poopalz.com/p/", "https://poopalz.org/p/ABC"])
    func otherLinksDont(url: String) {
        #expect(InviteLink.code(from: URL(string: url)!) == nil)
    }

    @Test(arguments: ["https://poopalz.com/p/", "https://www.poopalz.com/p/k3x9qa2m)", "poopalz://p/k!", "poopalz://p"])
    func aMangledInviteIsStillAnInvite(url: String) {
        #expect(InviteLink.isInvite(URL(string: url)!))
        #expect(InviteLink.code(from: URL(string: url)!) == nil)
    }

    @Test(arguments: ["https://example.com/p/k3x9qa2m", "https://poopalz.com/q/k3x9qa2m", "https://poopalz.com/", "poopalz://drop/coffee", "poopalz://pooping/worked"])
    func noOtherLinkIsAnInvite(url: String) {
        #expect(!InviteLink.isInvite(URL(string: url)!))
    }

    @Test func emailsGoOutAsTheHashTheAPIExpects() {
        // printf sam@example.com | shasum -a 256
        #expect(EmailHash.of(" Sam@Example.com ") == "cd25a6171969f2a3c6e35c7667e3908ef1bd2424241db04411a0eec454ca6c16")
    }

    @Test func aTextedLinkCarriesWhoItWentTo() {
        let link = InviteLink.url(for: "k7qp2xwmab", contact: "+1 (555) 010-0?")
        #expect(link.absoluteString == "https://poopalz.com/p/k7qp2xwmab#KzEgKDU1NSkgMDEwLTA_")
        #expect(InviteLink.code(from: link) == "k7qp2xwmab")
    }

    @Test func typedInput() {
        #expect(InviteLink.code(fromInput: "  ABCD1234 \n") == "abcd1234")
        #expect(InviteLink.code(fromInput: "poopalz.com/p/xyz78901") == "xyz78901")
        #expect(InviteLink.code(fromInput: "https://poopalz.com/p/XYZ78901") == "xyz78901")
        #expect(InviteLink.code(fromInput: "\(InviteLink.words(handle: "nina")) \(InviteLink.url(for: "nina4242", contact: "+15550100"))") == "nina4242")
        #expect(InviteLink.code(fromInput: "Get it at https://example.com/p/nope\nthen tap (HTTPS://www.poopalz.com/p/nina4242).") == "nina4242")
        #expect(InviteLink.code(fromInput: "https://example.com/p/nina4242") == nil)
        #expect(InviteLink.code(fromInput: "no spaces please") == nil)
        #expect(InviteLink.code(fromInput: "💩💩💩") == nil)
        #expect(InviteLink.code(fromInput: "") == nil)
    }
}

@Suite struct Decoding {
    @Test func feedDecodesFromTheContract() throws {
        let json = """
        {"items":[{"id":"d1","from":{"id":"u1","name":"Felix","handle":"felix"},"type":"goodOl","at":"2026-12-20T17:00:00.123Z","mine":false,
          "reactions":[{"from":{"id":"u2","name":"Maya"},"emoji":"🙌","at":"2026-12-20T17:01:00Z"}]}]}
        """
        struct Body: Decodable { var items: [FeedItem] }
        let body = try JSONDecoder.poopalz.decode(Body.self, from: Data(json.utf8))
        #expect(body.items[0].type == .goodOl)
        #expect(body.items[0].reactions[0].emoji == "🙌")
        #expect(body.items[0].at.timeIntervalSince1970.rounded() == 1_797_786_000)
    }

    /// One pal with a newer app must not cost you the whole feed, or the loo.
    @Test func aKindFromANewerAppIsAPoo() throws {
        let items = """
        [{"id":"d1","from":{"id":"u1","name":"Felix"},"type":"fromTheFuture","at":"2026-12-20T17:00:00Z","mine":false,"reactions":[]},
         {"id":"d2","from":{"id":"u1","name":"Felix"},"type":"pizza","at":"2026-12-20T16:00:00Z","mine":false,"reactions":[]}]
        """
        #expect(try JSONDecoder.poopalz.decode([FeedItem].self, from: Data(items.utf8)).map(\.type) == [.goodOl, .pizza])
        let person = #"{"seat":1,"hue":0,"poo":true,"asleep":false,"name":"Felix","kind":"fromTheFuture"}"#
        #expect(try JSONDecoder.poopalz.decode(PlayPerson.self, from: Data(person.utf8)).kind == .goodOl)
    }

    @Test func datesAcceptSecondsToo() throws {
        let json = #"{"id":"x","type":"baby","at":1797786000}"#
        let drop = try JSONDecoder.poopalz.decode(Drop.self, from: Data(json.utf8))
        #expect(drop.at.timeIntervalSince1970 == 1_797_786_000)
    }

    @Test func audienceEncodesAllOrIDs() throws {
        #expect(String(decoding: try JSONEncoder.poopalz.encode(Audience.all), as: UTF8.self) == "\"all\"")
        #expect(String(decoding: try JSONEncoder.poopalz.encode(Audience.pals(["a", "b"])), as: UTF8.self) == "[\"a\",\"b\"]")
    }

    @Test func tallySaysWhoInWheelOrder() {
        let item = FeedItem(id: "d", from: PersonRef(id: "u", name: "U"), type: .goodOl, at: .now, mine: false, reactions: [
            Reaction(from: PersonRef(id: "me", name: "Me"), emoji: "🧻", at: .now),
            Reaction(from: PersonRef(id: "x", name: "X"), emoji: "🙌", at: .now),
            Reaction(from: PersonRef(id: "y", name: "Y"), emoji: "🙌", at: .now),
            Reaction(from: PersonRef(id: "z", name: "Z"), emoji: "🧻", at: .now.addingTimeInterval(-9)),
        ])
        let tally = item.tally(me: "me")
        #expect(tally.map(\.emoji) == ["🙌", "🧻"])
        #expect(tally.map(\.names) == [["X", "Y"], ["You", "Z"]])
        #expect(tally.map(\.mine) == [false, true])
    }
}

/// Stubs URLSession so the live client is tested without a network.
final class StubProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: (@Sendable (URLRequest) -> (Int, Data))?
    nonisolated(unsafe) static var requests: [URLRequest] = []
    /// How each of the next requests fails, before any reach the handler.
    nonisolated(unsafe) static var failures: [URLError.Code] = []

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        var request = request
        if request.httpBody == nil, let stream = request.httpBodyStream {
            stream.open()
            var data = Data()
            var buffer = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let read = stream.read(&buffer, maxLength: buffer.count)
                if read <= 0 { break }
                data.append(buffer, count: read)
            }
            stream.close()
            request.httpBody = data
        }
        Self.requests.append(request)
        if !Self.failures.isEmpty { client?.urlProtocol(self, didFailWithError: URLError(Self.failures.removeFirst())); return }
        let (status, data) = Self.handler?(request) ?? (500, Data())
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: ["Content-Type": "application/json", "X-App-Proof": "unknown"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

/// Numbers its proofs, and keeps what it heard.
private actor CountingProver: RequestProver {
    private(set) var asked: [String] = []
    private(set) var heard: [String] = []
    func proof(method: String, path: String, body: Data) -> String {
        asked.append("\(method) \(path) \(String(decoding: body, as: UTF8.self))")
        return "proof\(asked.count)"
    }
    func heard(_ answer: String) { heard.append(answer) }
}

@Suite(.serialized) struct LiveClient {
    /// A proof works once, so a second try needs its own. Everything else goes without.
    @Test func theRequestsWorthFakingCarryAProof() async throws {
        let (plain, tokens) = client()
        let prover = CountingProver()
        let api = HTTPPoopalzService(base: plain.base, tokens: tokens, session: plain.session, prover: prover)
        StubProtocol.handler = { _ in (200, Data(#"{"ok":true}"#.utf8)) }
        StubProtocol.failures = [.networkConnectionLost]
        try await api.sendSignInCode(to: "ari@example.com", challenge: "abc")
        try await api.count(.signupDone, build: "1")
        #expect(StubProtocol.requests.map { $0.value(forHTTPHeaderField: "X-App-Proof") } == ["proof1", "proof2", nil])
        let body = String(decoding: try #require(StubProtocol.requests.first?.httpBody), as: UTF8.self)
        #expect(await prover.asked == Array(repeating: "POST /v1/signin/code \(body)", count: 2))
        #expect(await prover.heard == ["unknown", "unknown"])
    }

    func client(token: String? = "t0k") -> (HTTPPoopalzService, MemoryTokenStore) {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        let tokens = MemoryTokenStore(token)
        StubProtocol.requests = []
        StubProtocol.failures = []
        return (HTTPPoopalzService(base: URL(string: "https://api.test")!, tokens: tokens, session: URLSession(configuration: config)), tokens)
    }

    /// What was seen goes back with the time exactly as it came, or a visit that has changed since would be lost.
    @Test func whoCameLateIsReadAndMarkedSeen() async throws {
        let (api, _) = client()
        StubProtocol.handler = { $0.httpMethod == "GET" ? (200, Data(#"{"visits":[{"dropId":"d1","type":"coffee","at":"2026-12-29T09:40:00.000Z","from":{"id":"a1","name":"Jordan"},"came":"2026-12-29T09:42:00.001Z","left":"2026-12-29T09:42:07.123Z","here":true,"things":[{"id":"0a1b2c3d","kind":"pizza","emoji":"🦄"}]}]}"#.utf8)) : (200, Data(#"{"ok":true}"#.utf8)) }
        let visits = try await api.waiting()
        #expect(visits.map(\.from.name) == ["Jordan"])
        #expect(visits.first?.here == true)
        #expect(visits.first?.things == [LateVisit.Thing(id: "0a1b2c3d", kind: .pizza, emoji: "🦄")])
        try await api.seen(visits)
        let sent = try #require(StubProtocol.requests.last)
        #expect(sent.url?.path == "/v1/waiting/seen")
        let posted = try #require(sent.httpBody)
        let body = try #require(JSONSerialization.jsonObject(with: posted) as? NSDictionary)
        #expect(body == ["visits": [["dropId": "d1", "from": "a1", "left": "2026-12-29T09:42:07.123Z", "things": [["id": "0a1b2c3d", "kind": "pizza", "emoji": "🦄"]]]]])
    }

    /// A backup that's still going when the phone changes hands never reads or changes the next person's.
    @Test func aLockedLogKeepsToTheSessionItWasOpenedIn() async throws {
        let (api, tokens) = client(token: "ari")
        StubProtocol.handler = { $0.httpMethod == "PUT" ? (200, Data(#"{"version":2}"#.utf8)) : (200, Data(#"{"log":null}"#.utf8)) }
        let aris = api.lockedLogOfThisSession()
        tokens.setToken("guest")
        _ = try await aris.backedUpLog()
        _ = try await aris.backUpLog("b", keyID: "k", base: 1)
        try await aris.deleteBackedUpLog(version: 2)
        #expect(StubProtocol.requests.map { $0.value(forHTTPHeaderField: "Authorization") } == Array(repeating: "Bearer ari", count: 3))
        tokens.setToken(nil)
        let nobodys = api.lockedLogOfThisSession()
        tokens.setToken("guest")
        await #expect(throws: PoopalzServiceError.signedOut) { try await nobodys.backedUpLog() }
    }

    @Test func pickingALotOfPeopleLooksEveryoneUp50AtATime() async throws {
        let (api, _) = client()
        let last = "+15552010169"
        StubProtocol.handler = { request in
            let asked = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
            guard asked.contains(EmailHash.of(last)) else { return (200, Data(#"{"found":[]}"#.utf8)) }
            return (200, Data(#"{"found":[{"hash":"\#(EmailHash.of(last))","id":"u9","name":"Sam","handle":"sam"}]}"#.utf8))
        }
        let search = await api.findPals((100..<170).map { "+15552010\($0)" })
        #expect(StubProtocol.requests.count == 2)
        #expect(search.found.map(\.handle) == ["sam"])
        #expect(search.unchecked.isEmpty)
    }

    @Test(arguments: [0, 1, 2]) func whoeverNoAnswerCameForIsSaidToBeUnchecked(answers: Int) async throws {
        let (api, _) = client()
        let people = (100..<250).map { "+15552010\($0)" }
        let first = EmailHash.of(people[0])
        StubProtocol.handler = { request in
            let asked = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
            guard let batch = (0..<3).first(where: { asked.contains(EmailHash.of(people[$0 * 50])) }), batch < answers else {
                return (429, Data(#"{"error":{"code":"rate_limited","message":"Slow down."}}"#.utf8))
            }
            return (200, Data((batch == 0 ? #"{"found":[{"hash":"\#(first)","id":"u9","name":"Sam","handle":"sam"}]}"# : #"{"found":[]}"#).utf8))
        }
        let search = await api.findPals(people)
        #expect(search.found.map(\.handle) == (answers > 0 ? ["sam"] : []))
        #expect(search.unchecked == Set(people[(answers * 50)...]))
    }

    @Test func openingAnInviteSaysWhosAskingWhenThatsKnown() async throws {
        let (api, tokens) = client()
        StubProtocol.handler = { _ in (200, Data(#"{"from":{"name":"Ari","handle":"ari"}}"#.utf8)) }
        _ = try await api.inviter(code: "k7qp2xwmab")
        tokens.setToken(nil)
        _ = try await api.inviter(code: "k7qp2xwmab")
        #expect(StubProtocol.requests.map { $0.value(forHTTPHeaderField: "Authorization") } == ["Bearer t0k", nil])
        #expect(StubProtocol.requests.map { $0.url?.query } == [nil, "signedOut=1"])
    }

    @Test func aTextedInviteSaysWhoItWentToAsHashesOnly() async throws {
        let (api, _) = client()
        StubProtocol.handler = { _ in (200, Data(#"{"ok":true}"#.utf8)) }
        try await api.inviteSent(code: "k7qp2xwmab", number: "+15552010123", email: "Sam@example.com")
        let request = try #require(StubProtocol.requests.first)
        #expect(request.url?.path == "/v1/invites/k7qp2xwmab/sent")
        // printf +15552010123 | shasum -a 256
        #expect(try JSONDecoder().decode([String: String].self, from: request.httpBody ?? Data()) == [
            "toPhoneHash": "e750eed1c888959d65020d4712f0ec01e2606556fc7b7f5becc144cd8555d1fe",
            "toHash": "cd25a6171969f2a3c6e35c7667e3908ef1bd2424241db04411a0eec454ca6c16",
        ])
    }

    @Test func creatingAnAccountKeepsTheToken() async throws {
        let (api, tokens) = client(token: nil)
        StubProtocol.handler = { _ in (200, Data(#"{"id":"u1","token":"secret","name":"Ari","handle":"ari","inviteCode":"ARI1"}"#.utf8)) }
        let account = try await api.createAccount(name: "Ari", handle: "ari", proof: "p", findable: true)
        #expect(account.inviteCode == "ARI1")
        #expect(tokens.token() == "secret")
        let request = try #require(StubProtocol.requests.first)
        #expect(request.httpMethod == "POST")
        #expect(request.url?.path == "/v1/accounts")
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(String(decoding: request.httpBody ?? Data(), as: UTF8.self) == #"{"findable":true,"handle":"ari","name":"Ari","proof":"p"}"#)
    }

    @Test func yourNumberIsNamedOnlyWhenItFindsYou() {
        func by(_ findable: Bool?, _ byPhone: Bool?) -> [String] {
            Account(id: "u1", name: "Ari", handle: "ari", inviteCode: "ARI1", signIns: ["email", "phone"], findable: findable, byPhone: byPhone).findableBy
        }
        #expect(by(true, true) == ["email", "phone"])
        #expect(by(true, false) == ["email"] && by(true, nil) == ["email"], "turned on in an older build")
        #expect(by(false, false) == ["email", "phone"], "off, it says what turning it on does")
    }

    @Test func signingInSendsTheAccountAlreadyHereAndKeepsTheNewToken() async throws {
        let (api, tokens) = client(token: "old")
        StubProtocol.handler = { _ in (200, Data(#"{"token":"new","me":{"id":"u1","name":"Ari","handle":"ari","inviteCode":"ARI1","pooCount":0,"palCount":2,"signIns":["apple"]}}"#.utf8)) }
        guard case .signedIn(let account) = try await api.signIn(.apple(identityToken: "t", nonce: "n", code: nil)) else { return #expect(Bool(false)) }
        #expect(account.signIns == ["apple"])
        #expect(tokens.token() == "new")
        let request = try #require(StubProtocol.requests.first)
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer old")
        #expect(String(decoding: request.httpBody ?? Data(), as: UTF8.self) == #"{"apple":{"identityToken":"t","nonce":"n"}}"#)
    }

    @Test func someoneNewGetsAProofAndNoToken() async throws {
        let (api, tokens) = client(token: nil)
        StubProtocol.handler = { _ in (200, Data(#"{"proof":"p1","foundBy":["phone"]}"#.utf8)) }
        #expect(try await api.signIn(.link("l", verifier: "v")) == .isNew(proof: "p1", foundBy: ["phone"]))
        #expect(tokens.token() == nil)
        #expect(String(decoding: StubProtocol.requests[0].httpBody ?? Data(), as: UTF8.self) == #"{"link":"l","verifier":"v"}"#)
    }

    @Test func aCodeGoesToWhateverWasTypedAndComesBackWithItsSecret() async throws {
        let (api, _) = client(token: nil)
        StubProtocol.handler = { _ in (202, Data(#"{"ok":true}"#.utf8)) }
        try await api.sendSignInCode(to: "+15552010123", challenge: "c")
        #expect(StubProtocol.requests[0].url?.path() == "/v1/signin/code")
        #expect(String(decoding: StubProtocol.requests[0].httpBody ?? Data(), as: UTF8.self) == #"{"challenge":"c","to":"+15552010123"}"#)
        StubProtocol.handler = { _ in (200, Data(#"{"proof":"p1"}"#.utf8)) }
        #expect(try await api.signIn(.code("012345", verifier: "v")) == .isNew(proof: "p1"))
        #expect(String(decoding: StubProtocol.requests.last?.httpBody ?? Data(), as: UTF8.self) == #"{"code":"012345","verifier":"v"}"#)
    }

    /// The server can close a kept-open connection just as the app reuses it. iOS sends a GET again by itself, never a POST.
    @Test func aCodeIsAskedForAgainWhenTheConnectionDrops() async throws {
        let (api, _) = client(token: nil)
        StubProtocol.handler = { _ in (202, Data(#"{"ok":true}"#.utf8)) }
        StubProtocol.failures = [.networkConnectionLost]
        try await api.sendSignInCode(to: "jordan@example.com", challenge: "c")
        #expect(StubProtocol.requests.count == 2)
        #expect(StubProtocol.requests[0].httpBody == StubProtocol.requests[1].httpBody)
    }

    @Test func aDropWithItsOwnIDIsSentAgainAndOneWithoutIsNot() async throws {
        let (api, _) = client()
        StubProtocol.handler = { _ in (201, Data(#"{"drop":{"id":"d1","type":4,"at":"2026-12-23T21:33:09.000Z","recipientCount":1}}"#.utf8)) }
        StubProtocol.failures = [.networkConnectionLost]
        _ = try? await api.sendDrop(type: PooType.allCases[0], to: .all, clientID: "outbox-1", at: nil, live: nil, too: nil, loo: nil, says: Says(), brewed: nil)
        #expect(StubProtocol.requests.count == 2)
        StubProtocol.requests = []
        StubProtocol.failures = [.networkConnectionLost]
        await #expect(throws: PoopalzServiceError.unreachable) { try await api.sendDrop(type: PooType.allCases[0], to: .all) }
        #expect(StubProtocol.requests.count == 1)
    }

    /// Only a clear no counts: a server from before this question answers 404, and that says nothing about the account.
    @Test func askingWhetherAnAccountExistsNeedsAClearAnswer() async throws {
        let (api, _) = client(token: nil)
        for exists in [true, false] {
            StubProtocol.handler = { _ in (200, Data(#"{"exists":\#(exists)}"#.utf8)) }
            #expect(try await api.accountExists(id: "u1") == exists)
        }
        #expect(StubProtocol.requests[0].url?.path == "/v1/accounts/u1")
        #expect(StubProtocol.requests[0].value(forHTTPHeaderField: "Authorization") == nil)
        StubProtocol.handler = { _ in (404, Data(#"{"error":{"code":"not_found","message":"Nothing here but us pals."}}"#.utf8)) }
        await #expect(throws: PoopalzServiceError.self) { try await api.accountExists(id: "u1") }
    }

    /// The first try may have arrived, and each of these is used up by it: a second would answer "wrong code".
    @Test func signingInIsNeverSentTwice() async throws {
        let (api, _) = client(token: nil)
        for attempt in [{ _ = try await api.signIn(.code("012345", verifier: "v")) }, { _ = try await api.createAccount(name: "Ari", handle: "ari", proof: "p") }] as [@Sendable () async throws -> Void] {
            StubProtocol.requests = []
            StubProtocol.failures = [.networkConnectionLost]
            await #expect(throws: PoopalzServiceError.unreachable) { try await attempt() }
            #expect(StubProtocol.requests.count == 1)
        }
    }

    @Test func itTriesAgainOnceAndOnlyAfterADrop() async throws {
        let (api, _) = client(token: nil)
        for (failures, sent) in [([.networkConnectionLost, .networkConnectionLost], 2), ([.notConnectedToInternet], 1), ([.timedOut], 1)] as [([URLError.Code], Int)] {
            StubProtocol.requests = []
            StubProtocol.failures = failures
            await #expect(throws: PoopalzServiceError.unreachable) { try await api.sendSignInCode(to: "jordan@example.com", challenge: "c") }
            #expect(StubProtocol.requests.count == sent)
        }
    }

    @Test func countsAndReportsNeverCarryTheToken() async throws {
        let (api, _) = client()
        StubProtocol.handler = { _ in (202, Data(#"{"ok":true}"#.utf8)) }
        try await api.count(.dropLogged, build: "12")
        #expect(await api.sendDiagnostic(Data("{}".utf8)) == 202)
        #expect(StubProtocol.requests.count == 2)
        #expect(StubProtocol.requests.allSatisfy { $0.value(forHTTPHeaderField: "Authorization") == nil })
        #expect(String(decoding: StubProtocol.requests[0].httpBody ?? Data(), as: UTF8.self) == #"{"build":"12","name":"drop_logged"}"#)
    }

    @Test func dropsCarryTheBearerAndAudience() async throws {
        let (api, _) = client()
        StubProtocol.handler = { _ in (201, Data(#"{"drop":{"id":"d1","type":"spicy","at":"2026-12-20T17:00:00Z","recipientCount":3}}"#.utf8)) }
        let drop = try await api.sendDrop(type: .spicy, to: .all)
        #expect(drop.id == "d1")
        #expect(drop.recipientCount == 3)
        let request = try #require(StubProtocol.requests.first)
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer t0k")
        #expect(request.value(forHTTPHeaderField: "X-Poopalz-Kinds") == "any")
        #expect(String(decoding: request.httpBody ?? Data(), as: UTF8.self) .hasSuffix(#""to":"all","type":"spicy"}"#))
        // The date where you are, not in London.
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: Date(timeIntervalSince1970: 0))
        let day = String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
        _ = try await api.sendDrop(type: .spicy, to: .pals(["p1"]), clientID: "outbox-1", at: Date(timeIntervalSince1970: 0), live: nil, too: nil, loo: nil, says: Says(), brewed: "warning-1")
        #expect(String(decoding: StubProtocol.requests[1].httpBody ?? Data(), as: UTF8.self)
            == #"{"at":"1970-01-01T00:00:00.000Z","brewed":"warning-1","clientId":"outbox-1","day":"\#(day)","to":["p1"],"type":"spicy"}"#)
    }

    @Test func oneFromEarlierSaysSoAndAChangedTimeIsJustTheTime() async throws {
        let (api, _) = client()
        let at = Date(timeIntervalSince1970: 1_797_789_600)
        StubProtocol.handler = { _ in (201, Data(#"{"drop":{"id":"d1","type":"giant","at":"2026-12-20T18:00:00.000Z","recipientCount":1}}"#.utf8)) }
        _ = try await api.sendEarlier(type: .giant, to: .all, clientID: "earlier-1", at: at, says: Says())
        let body = String(decoding: StubProtocol.requests[0].httpBody ?? Data(), as: UTF8.self)
        #expect(body.contains(#""at":"2026-12-20T18:00:00.000Z""#) && body.contains(#""earlier":true"#) && body.contains(#""clientId":"earlier-1""#))
        #expect(!body.contains("line") && !body.contains("loo"))
        // iOS sends the same, if it gets there first.
        let waiting = OutboxDrop(id: "earlier-1", type: .giant, audience: .all, at: at, earlier: true)
        #expect(try api.request(sending: waiting).httpBody == StubProtocol.requests[0].httpBody)
        StubProtocol.handler = { _ in (200, Data(#"{"ok":true}"#.utf8)) }
        try await api.moveDrop(id: "d1", to: at)
        #expect(StubProtocol.requests[1].httpMethod == "PATCH" && StubProtocol.requests[1].url?.path == "/v1/drops/d1")
        #expect(String(decoding: StubProtocol.requests[1].httpBody ?? Data(), as: UTF8.self) == #"{"at":"2026-12-20T18:00:00.000Z"}"#)
    }

    @Test func errorsCarryTheMessage() async throws {
        let (api, _) = client()
        StubProtocol.handler = { _ in (404, Data(#"{"error":{"code":"not_found","message":"No pal has that code."}}"#.utf8)) }
        await #expect(throws: PoopalzServiceError.api(status: 404, code: "not_found", message: "No pal has that code.")) {
            _ = try await api.addPal(inviteCode: "NOPE")
        }
    }

    @Test func addingAPalReadsTheWrappedPal() async throws {
        let (api, _) = client()
        StubProtocol.handler = { _ in (201, Data(#"{"pal":{"id":"u9","name":"Nina","handle":"nina"},"created":false}"#.utf8)) }
        let pal = try await api.addPal(inviteCode: "nina4242")
        #expect(pal == Pal(id: "u9", name: "Nina", handle: "nina"))
    }

    @Test func serverTroubleReadsAsUnreachable() async throws {
        let (api, _) = client()
        StubProtocol.handler = { _ in (503, Data("<html>".utf8)) }
        await #expect(throws: PoopalzServiceError.unreachable) { _ = try await api.pals() }
    }

    @Test func noTokenNoCall() async throws {
        let (api, _) = client(token: nil)
        await #expect(throws: PoopalzServiceError.signedOut) { _ = try await api.pals() }
        #expect(StubProtocol.requests.isEmpty)
    }

    @Test func feedPagesWithBefore() async throws {
        let (api, _) = client()
        StubProtocol.handler = { _ in (200, Data(#"{"items":[],"nextBefore":"2026-12-20T17:00:00.000Z"}"#.utf8)) }
        let page = try await api.feed(before: "2026-12-20T18:00:00.000Z", limit: 500)
        #expect(page.nextBefore == "2026-12-20T17:00:00.000Z")
        let url = try #require(StubProtocol.requests.first?.url)
        #expect(url.path == "/v1/feed")
        #expect(url.query?.contains("limit=90") == true)
        #expect(url.query?.contains("before=2026-12-20T18:00:00.000Z") == true)
    }

    @Test func emptyBodiesAreFine() async throws {
        let (api, tokens) = client()
        StubProtocol.handler = { _ in (200, Data(#"{"ok":true}"#.utf8)) }
        try await api.react(dropID: "d1", emoji: "🙌", thrown: false)
        try await api.unreact(dropID: "d1")
        #expect(StubProtocol.requests[1].httpMethod == "DELETE")
        #expect(StubProtocol.requests[1].url?.path == "/v1/drops/d1/reactions")
        try await api.deleteMe()
        #expect(tokens.token() == nil)
        #expect(String(decoding: StubProtocol.requests[0].httpBody ?? Data(), as: UTF8.self) == #"{"emoji":"🙌"}"#)
    }

    @Test func aDeletionAnsweredLateLeavesTheNextPersonSignedIn() async throws {
        let (api, tokens) = client()
        StubProtocol.handler = { _ in
            tokens.setToken("guest")
            return (200, Data(#"{"ok":true}"#.utf8))
        }
        try await api.deleteMe()
        #expect(tokens.token() == "guest")
        #expect(StubProtocol.requests.map { $0.value(forHTTPHeaderField: "Authorization") } == ["Bearer t0k"])
    }

    @Test func aPictureGoesAsItIsAndThenByName() async throws {
        let (api, _) = client()
        StubProtocol.handler = { _ in (201, Data(#"{"id":"p1"}"#.utf8)) }
        let png = Data([0x89, 0x50, 0x4E, 0x47])
        #expect(try await api.sendPicture(png, about: "d1", drawn: false) == "p1")
        try await api.react(dropID: "d1", emoji: Chosen(picture: "p1"), thrown: true)
        _ = try await api.sendPicture(png, about: "d1", drawn: true)
        let sent = StubProtocol.requests
        #expect(sent[0].url?.path == "/v1/drops/d1/pictures")
        #expect(sent[0].url?.query == nil && sent[2].url?.query == "drawn=1")
        #expect(sent[0].httpBody == png)
        #expect(sent[0].value(forHTTPHeaderField: "Content-Type") == "image/png")
        let body = try #require(try JSONSerialization.jsonObject(with: sent[1].httpBody ?? Data()) as? NSDictionary)
        #expect(body == ["picture": "p1", "thrown": true])
    }
}

@Suite struct TheFake {
    @Test func aWholeJourney() async throws {
        let fake = FakePoopalzService(seed: .crowd())
        let me = try await fake.createAccount(name: "Ari", handle: "ari_m", proof: "p")
        #expect(me.name == "Ari")
        let nina = try await fake.addPal(inviteCode: "NINA4242")
        #expect(try await fake.pals().pals.contains { $0.id == nina.id })
        let drop = try await fake.sendDrop(type: .goodOl, to: .all)
        let feed = try await fake.feed(before: nil, limit: 50).items
        #expect(feed.first?.id == drop.id)
        #expect(feed.first?.mine == true)
        #expect(drop.recipientCount == 4)
        try await fake.react(dropID: "d1", emoji: "🔥", thrown: false)
        try await fake.react(dropID: "d1", emoji: "🙌", thrown: false)
        let reactions = try await fake.feed(before: nil, limit: 50).items.first { $0.id == "d1" }?.reactions
        #expect(reactions?.count == 3)
        #expect(reactions?.last?.emoji == "🙌")
        try await fake.unreact(dropID: "d1")
        #expect(try await fake.feed(before: nil, limit: 50).items.first { $0.id == "d1" }?.reactions.count == 2)
        try await fake.removePal(id: nina.id)
        #expect(try await !fake.pals().pals.contains(nina))
    }

    /// A drop's time can fall anywhere inside a millisecond; wherever it falls, the next page starts after it.
    @Test(arguments: [0.0, 0.000_000_4, 0.000_489, 0.000_495, 0.000_499_6, 0.000_5, 0.000_989, 0.000_995, 0.000_999_6])
    func aPageNeverRepeatsTheDropTheLastOneEndedOn(fraction: Double) async throws {
        let fake = FakePoopalzService(seed: .crowd(now: Date(timeIntervalSince1970: 1_800_000_000.847 + fraction)))
        _ = try await fake.createAccount(name: "Ari", handle: "ari_m", proof: "p")
        let first = try await fake.feed(before: nil, limit: 2)
        let second = try await fake.feed(before: first.nextBefore, limit: 2)
        #expect(second.items.map(\.id) == ["d3"])
        #expect(second.nextBefore == nil)
    }

    @Test func theFeedPages() async throws {
        let fake = FakePoopalzService(seed: .crowd())
        _ = try await fake.createAccount(name: "Ari", handle: "ari_m", proof: "p")
        let first = try await fake.feed(before: nil, limit: 2)
        #expect(first.items.map(\.id) == ["d1", "d2"])
        let second = try await fake.feed(before: first.nextBefore, limit: 2)
        #expect(second.items.map(\.id) == ["d3"])
        #expect(second.nextBefore == nil)
    }

    @Test func offlineFailsKindly() async throws {
        let fake = FakePoopalzService()
        await fake.setOffline(true)
        await #expect(throws: PoopalzServiceError.unreachable) { _ = try await fake.createAccount(name: "Ari", handle: "ari_m", proof: "p") }
    }
}

@Suite struct Pushes {
    @Test func aDropPushRoutesToItsDrop() {
        let route = PushRoute(userInfo: ["aps": [:], "kind": "drop", "dropId": "d1", "type": "goodOl"])
        #expect(route?.kind == .drop)
        #expect(route?.dropID == "d1")
    }

    @Test func aReactionPushToo() {
        #expect(PushRoute(userInfo: ["kind": "reaction", "dropId": "d2", "emoji": "🙌"])?.kind == .reaction)
        #expect(PushRoute(userInfo: ["kind": "details", "dropId": "d2"]) == PushRoute(kind: .details, dropID: "d2"))
    }

    @Test func aNewPalPushNeedsNoDrop() {
        let route = PushRoute(userInfo: ["kind": "pal"])
        #expect(route?.kind == .pal)
        #expect(route?.dropID == nil)
    }

    @Test func anythingElseIsIgnored() {
        #expect(PushRoute(userInfo: ["kind": "party", "dropId": "d2"]) == nil)
        #expect(PushRoute(userInfo: ["kind": "drop"]) == nil)
    }
}

@Suite struct Handles {
    @Test(arguments: [("@Turd_Ferguson ", "turd_ferguson"), ("ARI", "ari"), ("ari-7k2", "ari-7k2")])
    func cleanedAsStored(input: String, handle: String) {
        #expect(Handle.clean(input) == handle)
        #expect(Handle.problem(handle) == nil)
    }

    @Test(arguments: ["", "ab", "-ari", "ari_", "a b c", "ärï", "💩💩💩", String(repeating: "x", count: 21)])
    func badShapesSayWhy(handle: String) { #expect(Handle.problem(handle) != nil) }

    @Test func aFirstGuessFromTheName() {
        #expect(Handle.suggestion(from: "Ari Mendelow") == "arimendelow")
        #expect(Handle.suggestion(from: "Zoë") == "zoe")
        #expect(Handle.suggestion(from: "💩") == "")
        #expect(Handle.suggestion(from: "Al") == "")
    }

    @Test func aTakenOneComesWithAnother() async throws {
        let fake = FakePoopalzService()
        #expect(try await fake.checkHandle("ari") == HandleCheck(available: false, reason: "@ari is taken.", suggestion: "ari2"))
        await #expect(throws: PoopalzServiceError.self) { _ = try await fake.createAccount(name: "Ari", handle: "ari", proof: "p") }
        #expect(try await fake.createAccount(name: "Ari", handle: "ari2", proof: "p").handle == "ari2")
    }
}
