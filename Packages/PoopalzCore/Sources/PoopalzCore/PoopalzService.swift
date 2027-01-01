import Foundation

/// What one account has on the server that only its phones can open: the gut log, and what's shown to its inner bowl.
public protocol LockedLogService: Sendable {
    /// The locked gut log, or nil when there's none.
    func backedUpLog() async throws -> LockedLog?
    /// Saves it if nobody has since `base`, the version last read (0 for none). Returns the new version.
    func backUpLog(_ blob: String, keyID: String, base: Int) async throws -> Int
    /// Swaps exactly this version for one locked with a new key. Returns the new version.
    func replaceBackedUpLog(version: Int, with blob: String, keyID: String) async throws -> Int
    func deleteBackedUpLog(version: Int) async throws
    /// Your public keys and your pals', by account id.
    func bowlKeys() async throws -> BowlKeys
    func addBowlKey(_ key: String) async throws
    /// Shows how a drop of yours went to exactly these pals: a blob for each of their keys, by account id and key id.
    /// Gives the ones who can see it now, which leaves out anybody who wasn't told about the drop.
    func show(_ locked: [String: [String: String]], of dropID: String) async throws -> [String]
}

public struct BowlKeys: Codable, Sendable, Equatable {
    public var mine: [String]
    public var pals: [String: [String]]

    public init(mine: [String] = [], pals: [String: [String]] = [:]) { (self.mine, self.pals) = (mine, pals) }
}

/// Everything the app asks the Poopalz API. The live client speaks HTTP; tests and previews use ``FakePoopalzService``.
/// The private gut log only goes through here locked, as its backup.
public protocol PoopalzService: LockedLogService {
    /// The locked log of whoever is signed in now, and only ever theirs: someone else signing in doesn't change it.
    func lockedLogOfThisSession() -> any LockedLogService
    /// Signs in. The token already on this phone goes along, so an account from before sign-in is kept.
    func signIn(_ signIn: SignIn) async throws -> SignInResult
    /// Texts a sign-in code to a phone number, or emails a code and a link to an address. `challenge` is the SHA-256 of
    /// the secret they're used with.
    func sendSignInCode(to address: String, challenge: String) async throws
    /// Signs this phone out and stops pushes to it; the account stays.
    func signOut(apnsToken: String?) async throws
    /// Throws `handle_taken` or `invalid_handle` when the handle can't be used; the proof is still good then.
    /// `findable` is whether pals can find them by what they signed up with, as they left the switch.
    func createAccount(name: String, handle: String, proof: String, findable: Bool) async throws -> Account
    /// `told`: whoever is here has been told that PostHog gets the day's totals.
    func count(_ event: ProductEvent, build: String, told: Bool) async throws
    /// Sends one crash or hang report and gives the HTTP status, or nil when offline.
    func sendDiagnostic(_ report: Data) async -> Int?
    /// Is a handle free? Needs no account.
    func checkHandle(_ handle: String) async throws -> HandleCheck
    /// Who an invite code belongs to. Needs no account.
    func inviter(code: String) async throws -> Inviter
    /// Is there still an account with this id? Needs no sign-in, so a phone can ask about someone who has signed out of it.
    func accountExists(id: String) async throws -> Bool
    func me() async throws -> Account
    func updateMe(name: String, handle: String?) async throws -> Account
    func deleteMe() async throws
    func registerDevice(apnsToken: String, environment: String) async throws
    func addPal(inviteCode: String) async throws -> Pal
    func pals() async throws -> PalList
    /// A code for one person, so you can see when they join.
    func createInvite() async throws -> Invite
    /// Says who an invite went to, as hashes: if they sign up with that number, such as +15552010123, or that email, it's
    /// waiting for them. Only once it has gone, so nobody is matched to a text you didn't send.
    func inviteSent(code: String, number: String?, email: String?) async throws
    /// Which of these belong to people who let pals find them: emails, and numbers such as +15552010123.
    func findPals(_ contacts: [String]) async throws -> [FoundPal]
    func setFindable(_ on: Bool) async throws -> Account
    /// Pings about their ideas, on all their phones.
    func setIdeasPings(_ on: Bool) async throws -> Account
    /// Where the idea board sends its news for this person, or nil when none of their phones gets it. It makes a phone buzz, so
    /// keep it out of logs.
    func ideasAddress() async throws -> String?
    /// This phone no longer shows pings, so none are sent to it.
    func forgetDevice(apnsToken: String) async throws
    /// Hides a suggestion for good.
    func hideSuggestion(id: String) async throws
    func cancelInvite(code: String) async throws
    /// Replaces your link. The old one stops working.
    func newInviteCode() async throws -> Account
    /// Asks someone by handle. The pal when they had already asked you, nil when it's now up to them.
    func askPal(handle: String) async throws -> Pal?
    func answerRequest(id: String, yes: Bool) async throws
    /// Stops, or restarts, pings about a pal. They aren't told.
    func mutePal(id: String, _ on: Bool) async throws
    func removePal(id: String) async throws
    /// Ends the pal link for good; `report` also flags them to us.
    /// `drop` is the one whose words are being reported.
    func block(id: String, report: Bool, drop: String?, picture: String?) async throws
    /// The same for somebody in your loo, who may be nobody you know.
    func block(seat: Int, loo: String, report: Bool) async throws
    /// Sends a drop. `clientID` makes a retry idempotent (the API answers a repeat with the original drop);
    /// `at` is when it happened, for a drop sent late from the outbox.
    /// `live` is the drop whose loo you're in: it lands there. `too` is one in the feed you're answering with yours. `loo` finds you one otherwise. Nil for a drop sent late.
    /// `brewed` is your own 🚨 that this turned out to be. It becomes that drop instead of another one.
    func sendDrop(type: PooType, to audience: Audience, clientID: String?, at: Date?, live: String?, too: String?, loo: Company?, says: Says, brewed: String?) async throws -> Drop
    /// Sends one you'd forgotten, at the time it was, however long ago. It goes in your pals' feeds and pings nobody.
    func sendEarlier(type: PooType, to audience: Audience, clientID: String, at: Date, says: Says) async throws -> Drop
    /// Changes when a drop of yours was, for everybody. Nobody is pinged.
    func moveDrop(id: String, to at: Date) async throws
    /// Goes in to the loo of whoever dropped this, or back to the one called `back`. Throws `not_there` when they've
    /// gone, and `drop_not_found` when it wasn't sent to you. For a while after they've gone you still get in.
    /// `returning` is for a drop of your own that you've flushed: you're back to see who came, and it isn't another poo.
    func play(dropID: String, loo: Company, back: String?, returning: Bool, late: Bool) async throws -> any PlayLine
    /// Pals who came after you'd flushed and haven't been shown to you yet, oldest first.
    func waiting() async throws -> [LateVisit]
    /// You've been shown these. One that has had more chucked in since stays.
    func seen(_ visits: [LateVisit]) async throws
    /// You flushed while the line was down. Does nothing unless you're still in a loo with this drop.
    func stopPlaying(dropID: String) async throws
    /// A page of the feed, newest first. Pass the page's `nextBefore` back as `before` for the next one.
    func feed(before: String?, limit: Int) async throws -> FeedPage
    /// Sets your one reaction on a drop (a new one replaces the old). `thrown` when it's flying in their loo already.
    func react(dropID: String, emoji: Chosen, thrown: Bool) async throws
    /// Keeps a small PNG about a drop, for your pals who dropped it or were told about it. Gives the name to send it by.
    func sendPicture(_ png: Data, about dropID: String, drawn: Bool) async throws -> String
    /// The PNG, if it's for you.
    func picture(id: String) async throws -> Data
    /// Takes your reaction off a drop.
    func unreact(dropID: String) async throws
    /// Deletes a drop of yours for everybody. The key is its id, or the `clientID` it was sent with. A late send of it is refused.
    func deleteDrop(key: String) async throws
}

/// Why a call failed, in words a person can read.
public enum PoopalzServiceError: Error, Equatable, Sendable, LocalizedError {
    /// The API answered with an error body.
    case api(status: Int, code: String, message: String)
    /// No account token yet.
    case signedOut
    /// Couldn't reach the API (offline, timed out, DNS).
    case unreachable
    /// The answer wasn't what we expected.
    case badResponse

    public var errorDescription: String? {
        switch self {
        case .api(_, _, let message): message
        case .signedOut: "You're not signed in yet."
        case .unreachable: "Can't reach Poopalz right now. Your log is safe on this phone."
        case .badResponse: "Poopalz sent something odd back. Try again in a moment."
        }
    }

    /// True when the token is no good any more (the account was deleted or the token revoked).
    public var isUnauthorized: Bool {
        if case .api(let status, _, _) = self { return status == 401 }
        return self == .signedOut
    }

    public var isNotFound: Bool {
        if case .api(let status, _, _) = self { return status == 404 }
        return false
    }

    /// Poopalz knows of no such invite, so asking again won't help. A 404 from anything in between doesn't count.
    public var isUnknownInvite: Bool {
        if case .api(_, let code, _) = self { return code == "invite_not_found" }
        return false
    }

    /// True when the sign-in behind a new account ran out, so it has to be done again.
    public var isProofExpired: Bool {
        if case .api(_, "proof_expired", _) = self { return true }
        return false
    }

    /// True when the trouble is the handle, so the handle field can say so.
    public var isAboutHandle: Bool {
        if case .api(_, let code, _) = self { return code == "handle_taken" || code == "invalid_handle" }
        return false
    }
}

/// Holds the account token. The app keeps it in the Keychain.
public protocol TokenStore: Sendable {
    func token() -> String?
    func setToken(_ token: String?)
}

/// A token held in memory, for tests and the fake.
public final class MemoryTokenStore: TokenStore, @unchecked Sendable {
    private let lock = NSLock()
    private var value: String?

    public init(_ token: String? = nil) { value = token }

    public func token() -> String? { lock.withLock { value } }
    public func setToken(_ token: String?) { lock.withLock { value = token } }
}

/// Shows the API that a request comes from the real app on a real phone.
public protocol RequestProver: Sendable {
    /// What goes in `X-App-Proof`.
    func proof(method: String, path: String, body: Data) async -> String
    /// What came back in it.
    func heard(_ answer: String) async
}

/// The live client for api.poopalz.com.
public struct HTTPPoopalzService: PoopalzService {
    public static let defaultBase = URL(string: "https://api.poopalz.com")!

    public let base: URL
    public let tokens: any TokenStore
    let session: URLSession
    let prover: (any RequestProver)?
    /// The ones worth faking. The API counts who proves these.
    private static let proven: Set = ["/v1/accounts", "/v1/signin", "/v1/signin/code", "/v1/pals/find"]

    public init(base: URL = HTTPPoopalzService.defaultBase, tokens: any TokenStore, session: URLSession = .shared, prover: (any RequestProver)? = nil) {
        self.base = base
        self.tokens = tokens
        self.session = session
        self.prover = prover
    }

    private struct AppleBody: Encodable { var identityToken: String; var nonce: String; var code: String? }
    private struct SignInBody: Encodable { var apple: AppleBody?; var code: String?; var link: String?; var verifier: String? }
    private struct SignInAnswer: Decodable { var token: String?; var me: Account?; var proof: String?; var foundBy: [String]? }
    private struct CodeBody: Encodable { var to: String; var challenge: String }
    private struct EventBody: Encodable { var name: ProductEvent; var build: String; var told: Bool? }
    private struct ProfileBody: Encodable { var name: String; var handle: String?; var proof: String?; var findable: Bool? }
    private struct BlockBody: Encodable { var id: String?; var loo: String?; var seat: Int?; var report: Bool; var drop: String?; var picture: String? }
    private struct PictureAnswer: Decodable { var id: String }
    private struct WaitingAnswer: Decodable { var visits: [LateVisit] }
    private struct SeenBody: Encodable {
        struct Visit: Encodable { var dropId: String; var from: String; var left: String; var things: [LateVisit.Thing] }
        var visits: [Visit]
    }
    private struct InviterBody: Decodable { var from: Inviter }
    private struct DeviceBody: Encodable { var apnsToken: String; var environment: String }
    private struct InviteBody: Encodable { var inviteCode: String }
    private struct ReactionBody: Encodable { var emoji: String?; var picture: String?; var thrown: Bool? }
    private struct DropBody: Encodable {
        var type: PooType
        var to: Audience
        var clientId: String?
        var at: Date?
        var with: String?
        var too: String?
        var day: String
        var loo: Company?
        var line: Int?
        var words: String?
        var brewed: String?
        var earlier: Bool?
    }
    private struct MoveBody: Encodable { var at: Date }
    private struct PalBody: Decodable { var pal: Pal }
    private struct AskBody: Encodable { var handle: String }
    private struct AskAnswer: Decodable { var pal: Pal? }
    private struct SentInvite: Encodable { var toHash: String?; var toPhoneHash: String? }
    private struct FindBody: Encodable { var hashes: [String] }
    private struct FoundBody: Decodable { var found: [FoundPal] }
    private struct MuteBody: Encodable { var muted: Bool }
    private struct IdeasPingsBody: Encodable { var ideasPings: Bool }
    private struct IdeasAddress: Decodable { var to: String? }
    private struct FindableBody: Encodable { var findable: Bool; var byPhone = true }
    private struct MadeInvite: Decodable { var invite: Invite }
    private struct DropResponse: Decodable { var drop: Drop }
    private struct ExistsBody: Decodable { var exists: Bool }
    private struct Empty: Decodable {}

    public func signIn(_ signIn: SignIn) async throws -> SignInResult {
        let body = switch signIn {
        case .apple(let identityToken, let nonce, let code): SignInBody(apple: AppleBody(identityToken: identityToken, nonce: nonce, code: code))
        case .code(let code, let verifier): SignInBody(code: code, verifier: verifier)
        case .link(let link, let verifier): SignInBody(link: link, verifier: verifier)
        }
        let answer: SignInAnswer = try await send("POST", "/v1/signin", body: body, authorized: tokens.token() != nil)
        if let proof = answer.proof { return .isNew(proof: proof, foundBy: answer.foundBy ?? []) }
        guard let token = answer.token, let me = answer.me else { throw PoopalzServiceError.badResponse }
        tokens.setToken(token)
        return .signedIn(me)
    }

    public func sendSignInCode(to address: String, challenge: String) async throws {
        _ = try await raw("POST", "/v1/signin/code", body: CodeBody(to: address, challenge: challenge), authorized: false, repeatable: true)
    }

    public func signOut(apnsToken: String?) async throws {
        _ = try await raw("DELETE", "/v1/session" + (apnsToken.map { "?device=\($0)" } ?? ""))
        tokens.setToken(nil)
    }

    public func count(_ event: ProductEvent, build: String, told: Bool) async throws {
        _ = try await raw("POST", "/v1/events", body: EventBody(name: event, build: build, told: told ? true : nil), authorized: false)
    }

    public func sendDiagnostic(_ report: Data) async -> Int? {
        guard var request = try? request("POST", "/v1/diagnostics", body: Optional<Int>.none, authorized: false) else { return nil }
        request.httpBody = report
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        return (try? await session.data(for: request).1 as? HTTPURLResponse)?.statusCode
    }

    public func createAccount(name: String, handle: String, proof: String, findable: Bool = false) async throws -> Account {
        let account: Account = try await send("POST", "/v1/accounts", body: ProfileBody(name: name, handle: handle, proof: proof, findable: findable), authorized: false)
        if let token = account.token { tokens.setToken(token) }
        return account
    }

    public func checkHandle(_ handle: String) async throws -> HandleCheck {
        try await send("GET", "/v1/handles/\(handle)", authorized: false)
    }

    public func accountExists(id: String) async throws -> Bool {
        let body: ExistsBody = try await send("GET", "/v1/accounts/\(id)", authorized: false)
        return body.exists
    }

    public func inviter(code: String) async throws -> Inviter {
        // Says who's asking, or that nobody is signed in: whoever made it hears it was opened, unless it's their own.
        let signedIn = tokens.token() != nil
        let body: InviterBody = try await send("GET", "/v1/invites/\(code)", query: signedIn ? [] : [URLQueryItem(name: "signedOut", value: "1")], authorized: signedIn)
        return body.from
    }

    public func me() async throws -> Account { try await send("GET", "/v1/me") }

    public func updateMe(name: String, handle: String?) async throws -> Account {
        try await send("PATCH", "/v1/me", body: ProfileBody(name: name, handle: handle))
    }

    public func deleteMe() async throws {
        let _: Empty? = try await sendOptional("DELETE", "/v1/me")
        tokens.setToken(nil)
    }

    public func registerDevice(apnsToken: String, environment: String) async throws {
        let _: Empty? = try await sendOptional("POST", "/v1/devices", body: DeviceBody(apnsToken: apnsToken, environment: environment), repeatable: true)
    }

    public func addPal(inviteCode: String) async throws -> Pal {
        let data = try await raw("POST", "/v1/pals", body: InviteBody(inviteCode: inviteCode))
        // Accept {pal: {...}} or the pal itself.
        if let wrapped = try? JSONDecoder.poopalz.decode(PalBody.self, from: data) { return wrapped.pal }
        do { return try JSONDecoder.poopalz.decode(Pal.self, from: data) } catch { throw PoopalzServiceError.badResponse }
    }

    private struct LogBody: Decodable { var log: LockedLog? }
    private struct NewLog: Encodable { var baseVersion: Int; var keyId: String; var blob: String; var startOver: Bool? }
    private struct SavedLog: Decodable { var version: Int }

    public func lockedLogOfThisSession() -> any LockedLogService {
        HTTPPoopalzService(base: base, tokens: MemoryTokenStore(tokens.token()), session: session)
    }

    public func backedUpLog() async throws -> LockedLog? {
        let body: LogBody = try await send("GET", "/v1/log")
        return body.log
    }

    public func backUpLog(_ blob: String, keyID: String, base: Int) async throws -> Int {
        let saved: SavedLog = try await send("PUT", "/v1/log", body: NewLog(baseVersion: base, keyId: keyID, blob: blob))
        return saved.version
    }

    public func replaceBackedUpLog(version: Int, with blob: String, keyID: String) async throws -> Int {
        let saved: SavedLog = try await send("PUT", "/v1/log", body: NewLog(baseVersion: version, keyId: keyID, blob: blob, startOver: true))
        return saved.version
    }

    public func deleteBackedUpLog(version: Int) async throws {
        _ = try await raw("DELETE", "/v1/log", query: [URLQueryItem(name: "version", value: String(version))])
    }

    public func bowlKeys() async throws -> BowlKeys { try await send("GET", "/v1/bowl") }

    public func addBowlKey(_ key: String) async throws { _ = try await raw("PUT", "/v1/bowl/key", body: ["key": key]) }

    public func show(_ locked: [String: [String: String]], of dropID: String) async throws -> [String] {
        let id = dropID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? dropID
        let answer: [String: [String]] = try await send("PUT", "/v1/drops/\(id)/details", body: ["to": locked])
        return answer["shown"] ?? []
    }

    public func pals() async throws -> PalList { try await send("GET", "/v1/pals") }

    public func createInvite() async throws -> Invite {
        let made: MadeInvite = try await send("POST", "/v1/invites", body: SentInvite())
        return made.invite
    }

    public func inviteSent(code: String, number: String?, email: String?) async throws {
        _ = try await raw("POST", "/v1/invites/\(code)/sent", body: SentInvite(toHash: email.map(EmailHash.of), toPhoneHash: number.map(EmailHash.of)))
    }

    public func findPals(_ contacts: [String]) async throws -> [FoundPal] {
        var found: [FoundPal] = []
        // The server takes 50 at a time.
        for start in stride(from: 0, to: contacts.count, by: 50) {
            let some = contacts[start..<min(start + 50, contacts.count)]
            do {
                let body: FoundBody = try await send("POST", "/v1/pals/find", body: FindBody(hashes: some.map(EmailHash.of)))
                found += body.found
            } catch { if found.isEmpty { throw error } else { break } }
        }
        return found
    }

    public func setFindable(_ on: Bool) async throws -> Account { try await send("PATCH", "/v1/me", body: FindableBody(findable: on)) }

    public func setIdeasPings(_ on: Bool) async throws -> Account { try await send("PATCH", "/v1/me", body: IdeasPingsBody(ideasPings: on)) }

    public func ideasAddress() async throws -> String? {
        let answer: IdeasAddress = try await send("GET", "/v1/ideas/news")
        return answer.to
    }

    public func forgetDevice(apnsToken: String) async throws { _ = try await raw("DELETE", "/v1/devices/\(apnsToken)") }

    public func hideSuggestion(id: String) async throws { _ = try await raw("DELETE", "/v1/suggestions/\(id)") }

    public func cancelInvite(code: String) async throws { _ = try await raw("DELETE", "/v1/invites/\(code)") }

    public func newInviteCode() async throws -> Account { try await send("POST", "/v1/me/invite-code") }

    public func askPal(handle: String) async throws -> Pal? {
        let answer: AskAnswer = try await send("POST", "/v1/requests", body: AskBody(handle: handle))
        return answer.pal
    }

    public func answerRequest(id: String, yes: Bool) async throws {
        _ = try await raw(yes ? "POST" : "DELETE", "/v1/requests/\(id)" + (yes ? "/accept" : ""))
    }

    public func mutePal(id: String, _ on: Bool) async throws { let _: Empty? = try await sendOptional("PATCH", "/v1/pals/\(id)", body: MuteBody(muted: on)) }

    public func removePal(id: String) async throws {
        let _: Empty? = try await sendOptional("DELETE", "/v1/pals/\(id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id)")
    }

    public func block(id: String, report: Bool, drop: String?, picture: String?) async throws {
        let _: Empty? = try await sendOptional("POST", "/v1/blocks", body: BlockBody(id: id, report: report, drop: drop, picture: picture))
    }

    public func block(seat: Int, loo: String, report: Bool) async throws {
        let _: Empty? = try await sendOptional("POST", "/v1/blocks", body: BlockBody(loo: loo, seat: seat, report: report))
    }

    public func sendDrop(type: PooType, to audience: Audience, clientID: String?, at: Date?, live: String?, too: String?, loo: Company?, says: Says, brewed: String?) async throws -> Drop {
        let body: DropResponse = try await send("POST", "/v1/drops", body: DropBody(type: type, to: audience, clientId: clientID, at: at, with: live, too: too, day: Self.day(at ?? .now), loo: loo, line: says.line, words: says.words, brewed: brewed), repeatable: clientID != nil)
        return body.drop
    }

    /// What sends a drop that's waiting, for iOS to send by itself.
    public func request(sending drop: OutboxDrop) throws -> URLRequest {
        let says = drop.says ?? Says()
        return try request("POST", "/v1/drops", body: DropBody(type: drop.type, to: drop.audience, clientId: drop.id, at: drop.at, too: drop.too, day: Self.day(drop.at), line: says.line, words: says.words, brewed: drop.brewed, earlier: drop.earlier), authorized: true)
    }

    public func sendEarlier(type: PooType, to audience: Audience, clientID: String, at: Date, says: Says) async throws -> Drop {
        let body: DropResponse = try await send("POST", "/v1/drops", body: DropBody(type: type, to: audience, clientId: clientID, at: at, day: Self.day(at), line: says.line, words: says.words, earlier: true), repeatable: true)
        return body.drop
    }

    public func moveDrop(id: String, to at: Date) async throws {
        let id = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
        let _: Empty? = try await sendOptional("PATCH", "/v1/drops/\(id)", body: MoveBody(at: at), repeatable: true)
    }

    /// The drop in the API's answer to one of those.
    public static func drop(in answer: Data) -> Drop? { try? JSONDecoder.poopalz.decode(DropResponse.self, from: answer).drop }

    private static func day(_ at: Date) -> String { Date.ISO8601FormatStyle(timeZone: .current).year().month().day().format(at) }

    public func play(dropID: String, loo: Company, back: String?, returning: Bool, late: Bool) async throws -> any PlayLine {
        let id = dropID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? dropID
        var request = try request("GET", "/v1/drops/\(id)/play", body: Optional<Int>.none, authorized: true)
        var parts = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!
        parts.scheme = parts.scheme == "http" ? "ws" : "wss"
        parts.queryItems = [URLQueryItem(name: "loo", value: loo.rawValue)] + (late ? [URLQueryItem(name: "late", value: "1")] : []) + (returning ? [URLQueryItem(name: "return", value: "1")] : []) + (back.map { [URLQueryItem(name: "back", value: $0)] } ?? [])
        request.url = parts.url
        return try await SocketLine.open(session.webSocketTask(with: request))
    }

    public func waiting() async throws -> [LateVisit] {
        let body: WaitingAnswer = try await send("GET", "/v1/waiting")
        return body.visits
    }

    public func seen(_ visits: [LateVisit]) async throws {
        let _: Empty? = try await sendOptional("POST", "/v1/waiting/seen", body: SeenBody(visits: visits.map { SeenBody.Visit(dropId: $0.dropID, from: $0.from.id, left: $0.left, things: $0.things) }), repeatable: true)
    }

    public func stopPlaying(dropID: String) async throws {
        let id = dropID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? dropID
        _ = try await raw("DELETE", "/v1/drops/\(id)/play", repeatable: true)
    }

    /// The API's largest page.
    public static let maxFeedLimit = 90

    public func feed(before: String?, limit: Int) async throws -> FeedPage {
        var query = [URLQueryItem(name: "limit", value: String(min(limit, Self.maxFeedLimit)))]
        if let before { query.append(URLQueryItem(name: "before", value: before)) }
        return try await send("GET", "/v1/feed", query: query)
    }

    public func react(dropID: String, emoji: Chosen, thrown: Bool) async throws {
        let id = dropID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? dropID
        let _: Empty? = try await sendOptional("POST", "/v1/drops/\(id)/reactions", body: ReactionBody(emoji: emoji.picture == nil ? emoji.emoji : nil, picture: emoji.picture, thrown: thrown ? true : nil), repeatable: true)
    }

    public func sendPicture(_ png: Data, about dropID: String, drawn: Bool) async throws -> String {
        let id = dropID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? dropID
        let kept: PictureAnswer = try await send("POST", "/v1/drops/\(id)/pictures", query: drawn ? [URLQueryItem(name: "drawn", value: "1")] : [], body: png)
        return kept.id
    }

    public func picture(id: String) async throws -> Data {
        try await raw("GET", "/v1/pictures/\(id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id)")
    }

    public func unreact(dropID: String) async throws {
        let id = dropID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? dropID
        let _: Empty? = try await sendOptional("DELETE", "/v1/drops/\(id)/reactions")
    }

    public func deleteDrop(key: String) async throws {
        let key = key.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? key
        let _: Empty? = try await sendOptional("DELETE", "/v1/drops/\(key)")
    }

    // MARK: Plumbing

    func request(_ method: String, _ path: String, query: [URLQueryItem] = [], body: (some Encodable)?, authorized: Bool) throws -> URLRequest {
        var components = URLComponents(url: base.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { components.queryItems = query }
        var request = URLRequest(url: components.url!)
        request.httpMethod = method
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        // This app can read a kind it doesn't know. Without this the API sends a 💩 instead of a newer one.
        request.setValue("any", forHTTPHeaderField: "X-Poopalz-Kinds")
        if let png = body as? Data {
            request.httpBody = png
            request.setValue("image/png", forHTTPHeaderField: "Content-Type")
        } else if let body {
            request.httpBody = try JSONEncoder.poopalz.encode(body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        if authorized {
            guard let token = tokens.token() else { throw PoopalzServiceError.signedOut }
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        return request
    }

    private func proving(_ request: URLRequest) async -> URLRequest {
        guard let prover, let method = request.httpMethod, let path = request.url?.path, Self.proven.contains(path) else { return request }
        var request = request
        request.setValue(await prover.proof(method: method, path: path, body: request.httpBody ?? Data()), forHTTPHeaderField: "X-App-Proof")
        return request
    }

    /// `repeatable`: the API takes this twice with no harm, so it's sent once more when the connection drops. The server
    /// can close a kept-open connection just as this reuses it, and iOS tries again by itself only for a GET. Leave it off for
    /// what the first try may have used up, such as a sign-in code.
    func raw(_ method: String, _ path: String, query: [URLQueryItem] = [], body: (some Encodable)? = Optional<Int>.none, authorized: Bool = true, repeatable: Bool = false) async throws -> Data {
        let request = try request(method, path, query: query, body: body, authorized: authorized)
        let data: Data
        let response: URLResponse
        do {
            do {
                (data, response) = try await session.data(for: await proving(request))
            } catch URLError.networkConnectionLost where repeatable || method == "PATCH" {
                // A proof works once, so this makes another.
                (data, response) = try await session.data(for: await proving(request))
            }
        } catch {
            throw PoopalzServiceError.unreachable
        }
        guard let http = response as? HTTPURLResponse else { throw PoopalzServiceError.badResponse }
        if let answer = http.value(forHTTPHeaderField: "X-App-Proof") { await prover?.heard(answer) }
        guard (200..<300).contains(http.statusCode) else {
            if let body = try? JSONDecoder.poopalz.decode(APIErrorBody.self, from: data) {
                throw PoopalzServiceError.api(status: http.statusCode, code: body.error.code, message: body.error.message)
            }
            if http.statusCode >= 500 { throw PoopalzServiceError.unreachable }
            throw PoopalzServiceError.api(status: http.statusCode, code: "http_\(http.statusCode)", message: "Something went wrong (\(http.statusCode)).")
        }
        return data
    }

    func send<T: Decodable>(_ method: String, _ path: String, query: [URLQueryItem] = [], body: (some Encodable)? = Optional<Int>.none, authorized: Bool = true, repeatable: Bool = false) async throws -> T {
        let data = try await raw(method, path, query: query, body: body, authorized: authorized, repeatable: repeatable)
        do { return try JSONDecoder.poopalz.decode(T.self, from: data) } catch { throw PoopalzServiceError.badResponse }
    }

    func sendOptional<T: Decodable>(_ method: String, _ path: String, body: (some Encodable)? = Optional<Int>.none, repeatable: Bool = false) async throws -> T? {
        let data = try await raw(method, path, body: body, repeatable: repeatable)
        return data.isEmpty ? nil : try? JSONDecoder.poopalz.decode(T.self, from: data)
    }
}

extension PoopalzService {
    /// A drop sent now, with no outbox key.
    public func sendDrop(type: PooType, to audience: Audience) async throws -> Drop {
        try await sendDrop(type: type, to: audience, clientID: nil, at: nil, live: nil, too: nil, loo: nil, says: Says(), brewed: nil)
    }
}

extension Audience: Codable {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let all = try? container.decode(String.self), all == "all" {
            self = .all
        } else {
            self = .pals(try container.decode([String].self))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .all: try container.encode("all")
        case .pals(let ids): try container.encode(ids)
        }
    }
}
