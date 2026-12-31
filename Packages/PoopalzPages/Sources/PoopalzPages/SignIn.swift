import AccountRules
#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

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
    /// Who you are, once you're in.
    private(set) var session: Session?
    /// Where typing should go next. Read it once.
    private(set) var focus: String?

    private var address = Typed(), code = Typed(), name = Typed(), handle = Typed()
    private var addressError: String?, nameError: String?, handleError: String?
    /// What went wrong that isn't about one field.
    private var failure: String?
    private var waiting: (id: String, for: Waiting)?
    private var jobs = 0
    /// A code works only with the secret it was asked for with, so nobody else can use one they read over your shoulder.
    private var secret: String?

    private var busy: Bool { waiting != nil }
    private static let again: TimeInterval = 30

    /// Being let in shows The Toilet.
    mutating func takeGo() -> Go? { session == nil ? nil : .to("toilet") }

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
        case "signin-name": if name.take(text, edit) { nameError = nil }
        case "signin-handle": if handle.take(text, edit) { handleError = nil }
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
        case ("signin-name", .name), ("signin-handle", .name), ("signin-join", .name): return join()
        default: return nil
        }
    }

    mutating func answer(_ id: String, _ outcome: Outcome, now: Date) -> Job? {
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
            if let token = answer.token { session = Session(token: token, account: answer.me?.id, own: answer.me?.inviteCode) }
            else if let proof = answer.proof { (step, focus) = (.name(proof: proof), "signin-name") }
        case (.join, .response(200..<300, let body)):
            guard let made = try? JSONDecoder().decode(SignedIn.self, from: body), let token = made.token else { return oddAnswer() }
            session = Session(token: token, account: made.id, own: made.inviteCode)
        default: return fail(waiting.for, outcome)
        }
        return nil
    }

    private mutating func fail(_ what: Waiting, _ outcome: Outcome) -> Job? {
        let problem: Problem? = if case .response(_, let body) = outcome { (try? JSONDecoder().decode(Refusal.self, from: body))?.error } else { nil }
        let words = if let problem { problem.message } else if case .response = outcome { Self.odd } else { "Can't reach Poopalz right now. Try again in a moment." }
        switch (what, problem?.code) {
        case (.join, "handle_taken"), (.join, "invalid_handle"): (handleError, focus) = (words, "signin-handle")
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

    private static let odd = "Poopalz sent something odd back. Try again in a moment."

    private mutating func oddAnswer() -> Job? {
        failure = Self.odd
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
        let name = name.trimmed, handle = handle.trimmed
        nameError = name.isEmpty ? "What should they call you?" : name.count > 24 ? "Keep it to 24 characters." : nil
        guard nameError == nil else {
            focus = "signin-name"
            return nil
        }
        (failure, handleError) = (nil, nil)
        return post(.join, "/v1/accounts", Join(name: name, handle: handle.isEmpty ? nil : handle, proof: proof))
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

    /// While the page counts down, every second.
    func nextChange(after now: Date) -> Date? { wait(now: now) > 0 ? now.addingTimeInterval(1) : nil }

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
            return [
                field("signin-name", name, error: nameError, ["label": "Name", "placeholder": "What your pals call you"]),
                field("signin-handle", handle, error: handleError, ["label": "Handle", "placeholder": "Like turd_ferguson",
                                                                    "description": "How pals know it's you. Leave it empty and we'll make one from your name."]),
                Node("Screen.Button", "signin-join", ["label": "That's me", "size": "lg", "busy": .flag(busy)]),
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
private struct Typed {
    private(set) var text = ""
    private(set) var edit = 0

    mutating func take(_ text: String, _ edit: Int) -> Bool {
        guard edit > self.edit else { return false }
        (self.text, self.edit) = (text, edit)
        return true
    }

    /// Empties it. Only for what the latest edit said: a kit drops this when they've typed since.
    mutating func clear() { text = "" }

    var props: [String: Prop] { ["text": .text(text), "edit": .text(String(edit))] }

    var trimmed: String {
        var text = text
        while text.first?.isWhitespace == true { text.removeFirst() }
        while text.last?.isWhitespace == true { text.removeLast() }
        return text
    }
}

private struct SendCode: Encodable { var to: String; var challenge: String }
private struct UseCode: Encodable { var code: String; var verifier: String }
private struct Join: Encodable { var name: String; var handle: String?; var proof: String }
/// Signing in answers with `me`, and a new account is the answer itself.
private struct SignedIn: Decodable {
    struct Me: Decodable { var id: String?, inviteCode: String? }
    var token: String?, proof: String?, id: String?, inviteCode: String?, me: Me?
}
private struct Problem: Decodable { var code: String; var message: String }
private struct Refusal: Decodable { var error: Problem }
