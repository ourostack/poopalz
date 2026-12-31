#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// A pal's invite: who it's from, and a yes or a no. Somebody new signs in first, and that is their yes.
struct Invite: Page {
    private enum Step: Equatable {
        case asking
        case offered
        case adding
        case added
        case dead
        case yourOwn
    }

    fileprivate struct From: Codable { var name: String; var handle: String }

    let code: String?
    private var step: Step
    private var from: From?
    private var token: String?
    /// Whether the token may still turn up on this device.
    private var isUnsure = false
    /// Whether the server has yet to answer, and whose token it was asked with.
    private var waiting = false, askedAs: String?
    /// The network came back, or somebody signed in, while it was being asked.
    private var again = false
    /// They pressed yes, so signing in adds the pal without asking again.
    private var saidYes = false
    /// What went wrong, when another try may work.
    private var trouble: String?
    private var go: Go?

    /// `given` is what's kept of an invite: its `code`, or that it's `dead`. Given nothing, it's made up.
    init(given: Value, now: Date) {
        code = given["code"]?.text
        step = given == .nothing ? .offered : code == nil ? .dead : .asking
        from = given == .nothing ? From(name: "Maya", handle: "maya") : nil
    }

    /// What to keep of it, so it's still there after signing up or a restart. Nil for the made-up one.
    var kept: Value? {
        switch step {
        case _ where code == nil && step != .dead: nil
        case .asking, .offered, .adding: code.map { .fields(["code": .text($0)]) } ?? .nothing
        case .dead: .fields(["dead": .flag(true)])
        case .added, .yourOwn: .nothing
        }
    }
    /// They said yes, and hear how it went before they go.
    var isAdding: Bool { step == .adding }
    /// A newer invite takes the place of this one. A yes stays until it's done and they've seen it.
    var canBeReplaced: Bool { step == .dead || kept != nil && (step == .asking || step == .offered) && !(saidYes && token != nil) }
    /// It takes the place of an older one. It doesn't while it may turn out to be their own link.
    var replacesOlder: Bool { step == .dead || kept != nil && !isUnsure && [.offered, .adding, .added].contains(step) }

    mutating func begin(_ session: Session, now: Date) -> Job? {
        (token, isUnsure) = (session.token, session.isUnsure)
        // Only the server knows every link of theirs, so it's asked again as them.
        if step == .offered, !saidYes, let token, token != askedAs { (from, step) = (nil, .asking) }
        if waiting { again = true }
        return next()
    }

    mutating func reach(now: Date) -> Job? {
        if waiting { again = true }
        return trouble == nil ? nil : next()
    }

    mutating func hear(_ event: Event, now: Date) -> Job? {
        guard event.name == "press" else { return nil }
        switch event.id {
        case "invite-yes" where step == .offered:
            saidYes = true
            if token == nil { go = .open("signin") } else { return next() }
        case "invite-again" where trouble != nil: return next()
        default: break
        }
        return nil
    }

    /// Finds out who it's from, or adds them once they've said yes.
    private mutating func next() -> Job? {
        guard let code, !waiting, step == .asking || step == .offered else { return nil }
        trouble = nil
        if saidYes, let token {
            guard let body = try? JSONEncoder().encode(["inviteCode": code]) else { return nil }
            step = .adding
            return request("invite-add", "POST", "/v1/pals", token, body)
        }
        guard from == nil else { return nil }
        step = .asking
        // An app that says nobody is signed in has opened it, so whoever sent it can hear so.
        return request("invite-from", "GET", "/v1/invites/\(code)\(token == nil && !isUnsure ? "?signedOut=1" : "")", token)
    }

    mutating func answer(_ id: String, _ outcome: Outcome, now: Date) -> Job? {
        guard id == (step == .adding ? "invite-add" : "invite-from"), step == .adding || step == .asking else { return nil }
        waiting = false
        guard case .value(let value, let bytes) = outcome, let status = value["status"]?.number.flatMap({ Int(exactly: $0) }) else {
            stuck("Can't reach Poopalz right now. Try again in a moment.")
            return again ? next() : nil
        }
        let body = value["body"]?.number.flatMap { Int(exactly: $0) }.flatMap { bytes.indices.contains($0) ? bytes[$0] : nil } ?? Data()
        let error = (try? JSONDecoder().decode(Refused.self, from: body))?.error
        switch (id, status) {
        case ("invite-from", 200..<300):
            guard let answer = try? JSONDecoder().decode(Asked.self, from: body) else { stuck(Self.odd); return nil }
            // Somebody signed in while it was being asked.
            if token != nil, token != askedAs { return next() }
            (from, step) = (answer.from, answer.yours == true ? .yourOwn : .offered)
        case ("invite-add", 200..<300):
            guard let answer = try? JSONDecoder().decode(Added.self, from: body) else { stuck(Self.odd); return nil }
            (from, step) = (answer.pal, .added)
        // Signed out somewhere else since, so it's as if nobody is signed in here.
        case (_, 401):
            if token == askedAs { token = nil }
            if step == .adding { step = .offered }
            if from == nil || token != nil { return next() }
        case _ where error?.code == "invite_not_found": step = .dead
        case _ where error?.code == "cannot_pal_self": step = .yourOwn
        default: stuck(error?.message ?? Self.odd)
        }
        return nil
    }

    private static let odd = "Poopalz sent something odd back. Try again in a moment."

    private mutating func stuck(_ words: String) {
        trouble = words
        if step == .adding { step = .offered }
    }

    private mutating func request(_ id: String, _ method: String, _ path: String, _ token: String?, _ body: Data? = nil) -> Job {
        (waiting, again, askedAs) = (true, false, token)
        var headers: [String: Value] = [:], input: [String: Value] = ["url": .text(Job.api + path), "method": .text(method), "retryable": .flag(false)]
        if let token { headers["authorization"] = .text("Bearer \(token)") }
        if body != nil {
            headers["content-type"] = "application/json"
            input["body"] = .number(0)
        }
        input["headers"] = .fields(headers)
        return Job(id: id, work: .ask(kind: "request", input: .fields(input), bytes: body.map { [$0] } ?? []))
    }

    mutating func takeGo() -> Go? {
        defer { go = nil }
        return go
    }

    // MARK: The page

    func page(now: Date) -> Node {
        let who = from.map { "\($0.name) (@\($0.handle))" } ?? "Someone"
        let title: String, words: String?
        switch step {
        case .dead: (title, words) = ("This invite has gone down the drain", "The link is old or was changed. Ask your pal to send you a fresh one from the app.")
        case .yourOwn: (title, words) = ("That's your own link", "Send it to a pal, and you'll each know when the other one goes.")
        case .added: (title, words) = ("\(from?.name ?? "Someone") is your pal now 🙌", nil)
        case .asking: (title, words) = ("A pal sent you their link", trouble == nil ? "Seeing who it's from." : nil)
        case .offered, .adding:
            (title, words) = ("Add a pal?", token == nil ? "\(who) wants to be your pal. You'll each know when the other one goes."
                : "\(who) sent you their link. You'll each know when the other one goes.")
        }
        var parts = [Node("Heading", "invite-title", ["text": .text(title), "level": 1])]
        if let words { parts.append(Node("Text", "invite-words", ["text": .text(words), "tone": "muted"])) }
        if let trouble { parts.append(Node("Alert", "invite-trouble", ["title": .text(trouble), "tone": "danger"])) }
        if step == .offered || step == .adding, trouble == nil {
            let yes = token == nil ? "Say hi to \(from?.name ?? "the pals")" : "Add pal"
            parts.append(Node("Screen.Button", "invite-yes", ["label": .text(yes), "size": "lg", "busy": .flag(step == .adding)]))
        }
        if trouble != nil { parts.append(Node("Screen.Button", "invite-again", ["label": "Try again", "size": "lg"])) }
        // Going back is a no, and the invite goes.
        parts.append(Node("Screen.Button", "back", ["label": step == .asking || step == .offered || step == .adding ? "Not now" : "Close", "variant": "plain", "size": "lg", "disabled": .flag(step == .adding)]))
        return Node("Stack", "invite", ["gap": "large"], parts)
    }
}

private extension Invite {
    struct Asked: Decodable { var from: From; var yours: Bool? }
    struct Added: Decodable { var pal: From }
    struct Refused: Decodable {
        struct Reason: Decodable { var code: String; var message: String }
        var error: Reason
    }
}
