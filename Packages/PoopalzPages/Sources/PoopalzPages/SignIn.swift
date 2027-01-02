import AccountRules
#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import PoopalzRules

/// Signing in with a code sent to a phone number or an email address, and picking a name when somebody is new.
struct SignIn: Page {
    enum Step: Equatable {
        case address
        case code(AccountContact, sentAt: Date)
        /// Somebody new, whose sign-in checked out. `proof` makes their account, within the hour.
        case name(proof: String)
    }

    private enum Waiting {
        case secret(AccountContact)
        /// `edit` is the code field's as it was sent for, so a code typed meanwhile is told apart.
        case send(AccountContact, edit: Int)
        /// `edit` is the one that filled the code in.
        case check(edit: Int)
        case join
    }

    private(set) var step = Step.address
    /// The account's token, once you're in and this phone has kept who you are.
    private(set) var token: String?
    /// Whether that account was made just now.
    private(set) var isNew = false
    private var counts: [ProductEvent] = []
    /// The account was made, but pals can't find them yet, as they were told they could.
    private(set) var isStillHidden = false
    /// Where typing should go next. Read it once.
    private(set) var focus: String?

    private var address = Typed(), code = Typed(), name = Typed(), handle = Typed()
    private var addressError: String?, nameError: String?
    /// Until they type one of their own, the handle follows the name.
    private var hasOwnHandle = false
    /// What's known about the handle that's there.
    private var handleIs = Check.unknown
    /// The handle the server is looking up, and the job it is.
    private var lookingUp: (id: String, handle: String)?
    /// When a handle that can't be was typed. It may be half of one that can, so it's said once they stop.
    private var typedAt = Date.distantPast
    /// Handles sent to save, with no answer. The server may have made them theirs, and then says they're taken.
    private var unanswered: Set<String> = []
    private var isFindable = true
    /// What they signed up with, and so what pals can find them by: `phone` or `email`.
    private var foundBy: [String] = []
    /// What went wrong that isn't about one field.
    private var failure: String?
    private var waiting: (id: String, for: Waiting)?
    private var saves = Saves(id: "signin-kept")
    /// The token, until all of `saves` is done.
    private var saving: String?
    /// Nobody asks them anything else after this, so this is the end of the welcome.
    private var isAlone = false
    private var jobs = 0
    /// A code works only with the secret it was asked for with, so nobody else can use one they read over your shoulder.
    private var secret: String?

    private enum Check: Equatable {
        /// Nobody knows, and saving asks the server anyway.
        case unknown
        case checking, free
        case problem(String, suggestion: String? = nil)
    }

    private var busy: Bool { waiting != nil || saving != nil }
    private static let again: TimeInterval = 30, pause: TimeInterval = 0.7

    /// Being let in shows Drop.
    mutating func takeGo() -> Go? { token == nil ? nil : .to("drop") }

    // MARK: What happens

    mutating func hear(_ event: Event, now: Date) -> Job? {
        switch event.name {
        case "change":
            guard let text = event.text, let edit = event.edit else { return nil }
            return typed(text, edit: edit, in: event.id, now: now)
        case "press", "submit": return press(event.id, now: now)
        default: return nil
        }
    }

    mutating func typed(_ text: String, edit: Int, in id: String, now: Date) -> Job? {
        switch id {
        case "signin-address": if address.take(text, edit) { addressError = nil }
        case "signin-name":
            guard name.take(text, edit) else { return nil }
            nameError = name.trimmed.count > 24 ? "Keep it to 24 characters." : nil
            guard !hasOwnHandle else { return nil }
            let before = handle.text
            handle.put(Handle.suggestion(fromLatin: text))
            return handle.text == before ? nil : lookUp(now: now)
        case "signin-handle":
            guard handle.take(text, edit) else { return nil }
            hasOwnHandle = true
            return lookUp(now: now)
        case "signin-code": if code.take(text, edit), !busy { return check() }
        default: break
        }
        return nil
    }

    /// A button, or Return in a field.
    mutating func press(_ id: String, now: Date) -> Job? {
        guard !busy else { return nil }
        switch (id, step) {
        case ("signin-address", .address), ("signin-send", .address):
            guard let contact = AccountContact(address.text) else {
                (addressError, focus) = ("That doesn't look like a phone number or an email address.", "signin-address")
                return nil
            }
            return send(to: contact)
        case ("signin-again", .code(let contact, _)) where wait(now: now) == 0: return send(to: contact)
        case ("signin-check", .code): return check()
        case ("signin-other", .code):
            (step, failure, focus) = (.address, nil, "signin-address")
            code.clear()
            return nil
        case ("signin-name", .name): focus = "signin-handle"
        case ("signin-handle", .name), ("signin-join", .name): return join()
        case ("signin-suggestion", .name):
            guard case .problem(_, let free?) = handleIs else { return nil }
            handle.put(free)
            hasOwnHandle = true
            return lookUp(now: now)
        case ("signin-findable", .name): isFindable.toggle()
        default: break
        }
        return nil
    }

    mutating func answer(_ id: String, _ outcome: Outcome, now: Date) -> Job? {
        if id == saves.id {
            let next = saves.answered()
            if saves.isDone { (token, saving) = (saving, nil) }
            return next
        }
        if let asked = lookingUp, asked.id == id { return lookedUp(asked.handle, outcome, now: now) }
        guard let waiting, waiting.id == id else { return nil }
        self.waiting = nil
        switch (waiting.for, outcome) {
        case (.secret(let contact), .bytes(let bytes)):
            secret = hex(bytes)
            return send(to: contact)
        case (.send(let contact, let edit), .response(200..<300, _)):
            (step, focus) = (.code(contact, sentAt: now), "signin-code")
            // The first code can turn up while a second is being sent, and still works.
            guard code.edit == edit else { return check() }
            code.clear()
        case (.check, .response(200..<300, let body)):
            guard let answer = try? JSONDecoder().decode(SignedIn.self, from: body), answer.token != nil || answer.proof != nil else { return oddAnswer() }
            secret = nil
            code.clear()
            if let token = answer.token { return keep(answer.me, token) }
            if let proof = answer.proof { (step, focus, foundBy) = (.name(proof: proof), "signin-name", answer.foundBy ?? []) }
        case (.join, .response(200..<300, let body)):
            guard let made = try? JSONDecoder().decode(SignedIn.self, from: body), let token = made.token else { return oddAnswer() }
            (isNew, isStillHidden) = (true, isFindable && made.findable == false)
            let me = try? JSONDecoder().decode(Value.self, from: body)
            // First run says it to our server again while it's open. After that only today's iPhone app does, from this.
            if isStillHidden, let id = me?["id"]?.text { saves.add([.save(setting: SavedAccount.findableToSend(id), .flag(true))]) }
            counts.append(.signupDone)
            return keep(me, token)
        default: return fail(waiting.for, outcome)
        }
        return nil
    }

    private mutating func keep(_ me: Value?, _ token: String) -> Job? {
        saving = token
        saves.add(SavedAccount.signedIn(me, token: token) + (isAlone ? [.save(setting: SavedAccount.onboarded, .flag(true))] : []))
        return saves.next()
    }

    private mutating func fail(_ what: Waiting, _ outcome: Outcome) -> Job? {
        let problem = outcome.refusal, words = outcome.trouble
        if case .join = what, !outcome.mayPass { unanswered.remove(Handle.clean(handle.text)) }
        switch (what, problem?.code) {
        case (.join, "handle_taken"), (.join, "invalid_handle"):
            (handleIs, focus) = (.problem(words), "signin-handle")
            // Only a look-up knows one that's free.
            return askAbout(Handle.clean(handle.text))
        case (.join, "invalid_name"): (nameError, focus) = (words, "signin-name")
        case (.join, "proof_expired"), (.join, "identity_taken"): (failure, step) = (words, .address)
        case (.check(let edit), _):
            // They put it right while the first one was with the server.
            if code.edit != edit, let next = check() { return next }
            failure = words
            // One that's wrong makes room for the next. Any other may still be right, so it stays.
            if let problem, ["wrong_code", "proof_expired"].contains(problem.code), code.edit == edit {
                code.clear()
                focus = "signin-code"
            }
        default: failure = words
        }
        return nil
    }

    private mutating func oddAnswer() -> Job? {
        failure = Outcome.odd
        return nil
    }

    private mutating func send(to contact: AccountContact) -> Job? {
        (addressError, failure) = (nil, nil)
        guard let secret else { return start(.secret(contact), .random(count: 32)) }
        return post(.send(contact, edit: code.edit), "/v1/signin/code", SendCode(to: contact.address, challenge: hex(sha256(secret.utf8))))
    }

    private mutating func check() -> Job? {
        guard case .code = step, code.text.count == AccountCode.length, let secret else { return nil }
        failure = nil
        return post(.check(edit: code.edit), "/v1/signin", UseCode(code: code.text, verifier: secret))
    }

    private mutating func join() -> Job? {
        guard case .name(let proof) = step else { return nil }
        guard isReady else {
            if name.trimmed.isEmpty { focus = "signin-name" }
            return nil
        }
        failure = nil
        unanswered.insert(Handle.clean(handle.text))
        return post(.join, "/v1/accounts", Join(name: name.trimmed, handle: Handle.clean(handle.text), proof: proof, findable: isFindable))
    }

    /// An answer that's still on its way holds nobody up, because the server looks again as it makes the account.
    private var isReady: Bool {
        if case .problem = handleIs { return false }
        return !name.trimmed.isEmpty && nameError == nil && Handle.problem(Handle.clean(handle.text)) == nil
    }

    // MARK: Whether a handle is free

    private mutating func lookUp(now: Date) -> Job? {
        let handle = Handle.clean(handle.text)
        guard !handle.isEmpty else {
            handleIs = .unknown
            return nil
        }
        if let problem = Handle.problem(handle) {
            (handleIs, typedAt) = (.problem(problem), now)
            return nil
        }
        handleIs = .checking
        // One at a time: the answer to that one asks about what's there by then.
        return lookingUp == nil ? askAbout(handle) : nil
    }

    private mutating func askAbout(_ handle: String) -> Job {
        jobs += 1
        let id = "signin-\(jobs)"
        lookingUp = (id, handle)
        return Job(id: id, work: .request("GET", "/v1/handles/\(handle)"))
    }

    private mutating func lookedUp(_ handle: String, _ outcome: Outcome, now: Date) -> Job? {
        lookingUp = nil
        guard case .name = step else { return nil }
        guard handle == Handle.clean(self.handle.text) else { return lookUp(now: now) }
        guard let found = outcome.read(HandleCheck.self), found.available || !unanswered.contains(handle) else {
            // Not knowing isn't a no.
            if handleIs == .checking { handleIs = .unknown }
            return nil
        }
        handleIs = found.available ? .free : .problem(found.reason ?? "@\(handle) is taken.", suggestion: found.suggestion)
        return nil
    }

    private mutating func post(_ what: Waiting, _ path: String, _ body: some Encodable) -> Job? {
        guard let body = try? JSONEncoder().encode(body) else { return nil }
        return start(what, .post(path: path, body: body))
    }

    private mutating func start(_ what: Waiting, _ work: Job.Work) -> Job {
        jobs += 1
        let id = "signin-\(jobs)"
        waiting = (id, what)
        return Job(id: id, work: work)
    }

    mutating func takeCounts() -> [ProductEvent] {
        defer { counts = [] }
        return counts
    }

    /// Where to put the typing, once.
    mutating func takeFocus() -> String? {
        defer { focus = nil }
        return focus
    }

    // MARK: The page

    /// Seconds until a code can go again.
    private func wait(now: Date) -> Int {
        guard case .code(_, let sentAt) = step else { return 0 }
        let gone = now.timeIntervalSince(sentAt)
        // A clock put back mustn't keep anybody waiting.
        return gone < 0 ? 0 : max(0, Int((Self.again - gone).rounded(.up)))
    }

    private func isStillTyping(now: Date) -> Bool { 0..<Self.pause ~= now.timeIntervalSince(typedAt) }

    /// While the page counts down, every second.
    func nextChange(after now: Date) -> Date? {
        if case .name = step, isStillTyping(now: now) { return typedAt.addingTimeInterval(Self.pause) }
        return wait(now: now) > 0 ? now.addingTimeInterval(1) : nil
    }

    func page(now: Date) -> Node {
        let trouble = failure.map { [Node("Alert", "signin-failure", ["title": .text($0), "tone": "danger"])] } ?? []
        return Node("Stack", "signin", ["gap": "large"], heading + trouble + parts(now: now))
    }

    private var heading: [Node] {
        let (title, words): (String, String?) = switch step {
        case .address: ("Who goes there?", "Sign in so your handle and pals are here too. Been here before? Sign in the same way as last time.")
        case .code(.phone(let number), _): ("Check your texts", "We texted a code to \(AccountContact.phone(number).formatted).")
        case .code(let contact, _): ("Check your email", "We sent a code to \(contact.formatted).")
        case .name: ("What should your pals call you?", nil)
        }
        return [Node("Heading", "signin-title", ["text": .text(title), "level": 1])]
            + (words.map { [Node("Text", "signin-words", ["text": .text($0), "tone": "muted"])] } ?? [])
    }

    private func parts(now: Date) -> [Node] {
        switch step {
        case .address:
            let label = switch AccountContact(address.text) {
            case .phone: "Text me a code"
            case .email: "Email me a code"
            case nil: "Send me a code"
            }
            return [
                field("signin-address", address, error: addressError, ["label": "Phone number or email", "placeholder": "(555) 010-0123 or you@example.com", "type": "email"]),
                Node("Screen.Button", "signin-send", ["label": .text(label), "size": "lg", "busy": .flag(busy)]),
            ]
        case .code:
            let wait = wait(now: now)
            // A full code is checked by itself. This is for one that got no answer.
            let unanswered = !busy && code.text.count == AccountCode.length
            let checking = if case .check = waiting?.for { true } else { false }
            return [Node("Screen.OtpField", "signin-code", code.props.merging(["label": "Six-digit code", "hideLabel": true, "disabled": .flag(busy)]) { $1 })]
                + (unanswered ? [Node("Screen.Button", "signin-check", ["label": "Check it again", "size": "lg"])] : [])
                + [
                    Node("Screen.Button", "signin-again", ["label": .text(wait > 0 ? "Send it again in \(wait)s" : "Send it again"), "variant": "outline", "size": "lg",
                                                           "disabled": .flag(wait > 0 || checking), "busy": .flag(busy && !checking)]),
                    Node("Screen.Button", "signin-other", ["label": "Use another way", "variant": "plain", "size": "lg", "disabled": .flag(busy)]),
                ]
        case .name:
            let typed = Handle.clean(handle.text)
            let (about, problem, free): (String, String?, String?) = switch handleIs {
            // Their name has no letters to make one from.
            case .unknown where typed.isEmpty && !name.trimmed.isEmpty: ("Pick one too, with letters from a to z. It's how pals know it's you.", nil, nil)
            case .problem where isStillTyping(now: now), .unknown: ("How pals know it's you. Change it any time.", nil, nil)
            case .checking: ("Checking @\(typed)", nil, nil)
            case .free: ("@\(typed) is yours if you want it", nil, nil)
            case .problem(let words, let free): ("How pals know it's you. Change it any time.", words, free)
            }
            let ways = [foundBy.contains("phone") ? "number" : nil, foundBy.contains("email") ? "email" : nil].compactMap(\.self)
            let who = ways.isEmpty ? "Your pals' pals" : "People who have your \(ways.joined(separator: " or ")), and your pals' pals,"
            return [
                field("signin-name", name, error: nameError, ["label": "Name", "placeholder": "What your pals call you"]),
                field("signin-handle", handle, error: problem, ["label": "Handle", "placeholder": "Like turd_ferguson", "description": .text(about)]),
            ] + (free.map { [Node("Screen.Button", "signin-suggestion", ["label": .text("Use @\($0)"), "variant": "soft", "disabled": .flag(busy)])] } ?? []) + [
                Node("Stack", "signin-find", ["gap": "small"], [
                    Node("Heading", "signin-find-title", ["text": "Let pals find me", "level": 3]),
                    Node("Badge", "signin-find-is", ["text": isFindable ? "On" : "Off", "tone": isFindable ? "success" : "neutral"]),
                    Node("Text", "signin-find-why", ["text": .text("\(who) can find you here and see your name and handle. Never your gut log."), "tone": "muted"]),
                    Node("Screen.Button", "signin-findable", ["label": isFindable ? "Turn off" : "Turn on", "@label": isFindable ? "Turn off Let pals find me" : "Turn on Let pals find me",
                                                              "variant": "plain", "disabled": .flag(busy)]),
                ]),
                Node("Screen.Button", "signin-join", ["label": "That's me", "size": "lg", "busy": .flag(busy), "disabled": .flag(!isReady)]),
            ]
        }
    }

    private func field(_ id: String, _ typed: Typed, error: String?, _ props: [String: Prop]) -> Node {
        var all = typed.props.merging(props) { $1 }
        all["disabled"] = .flag(busy)
        if let error { all["error"] = .text(error) }
        return Node("Screen.TextField", id, all)
    }
}

/// What's in a field, and which of the person's edits it answers. Typing runs ahead of us, so an old edit changes nothing.
struct Typed {
    private(set) var text = ""
    private(set) var edit = 0

    mutating func take(_ text: String, _ edit: Int) -> Bool {
        guard edit > self.edit else { return false }
        (self.text, self.edit) = (text, edit)
        return true
    }

    /// Empties it. Only for what the latest edit said: a kit drops this when they've typed since.
    mutating func clear() { put("") }

    /// Something the page puts there, such as words they used before.
    mutating func put(_ text: String) { self.text = text }

    var props: [String: Prop] { ["text": .text(text), "edit": .text(String(edit))] }

    var trimmed: String { text.trimmed }
}

private struct SendCode: Encodable { var to: String; var challenge: String }
private struct UseCode: Encodable { var code: String; var verifier: String }
private struct Join: Encodable { var name: String; var handle: String; var proof: String; var findable: Bool }
private struct SignedIn: Decodable { var token: String?; var me: Value?; var proof: String?; var foundBy: [String]?; var findable: Bool? }

extension SignIn {
    /// With no first run around it.
    static func alone() -> SignIn {
        var it = SignIn()
        it.isAlone = true
        return it
    }

    /// Somebody new who closed the app before first run was over, by the token this phone kept.
    static func again(token: String) -> SignIn {
        var it = SignIn()
        (it.token, it.isNew) = (token, true)
        return it
    }

    /// Somebody made up, picking a name.
    static func pickingAName() -> SignIn {
        var it = SignIn()
        (it.step, it.foundBy) = (.name(proof: "made-up"), ["phone"])
        it.name.put("Sam Poole")
        it.handle.put("sampoole")
        it.handleIs = .free
        return it
    }
}
