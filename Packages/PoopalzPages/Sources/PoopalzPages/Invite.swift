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

    private let code: String?
    private var step: Step
    private var from: From?
    private var token: String?
    /// They pressed yes, so signing in adds the pal without asking again.
    private var saidYes = false
    /// What went wrong, when another try may work.
    private var trouble: String?
    private var go: Go?

    /// `given` is what's kept of an invite: its `code`, or that it's `dead`. `own` is for your own link. Given nothing, it's made up.
    init(given: Value, now: Date) {
        code = given["code"]?.text
        step = given == .nothing ? .offered : given["own"] != nil ? .yourOwn : code == nil ? .dead : .asking
        from = given == .nothing ? From(name: "Maya", handle: "maya") : nil
    }

    /// What to keep of it, so it's still there after signing up or a restart. Nil for your own link and the made-up one.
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

    mutating func begin(_ session: Session, now: Date) -> Job? {
        token = session.token
        if let code, code == session.own { step = .yourOwn }
        return next()
    }

    mutating func reach(now: Date) -> Job? { trouble == nil ? nil : next() }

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
        guard let code, step == .asking || step == .offered else { return nil }
        trouble = nil
        if saidYes, let token {
            guard let body = try? JSONEncoder().encode(["inviteCode": code]) else { return nil }
            step = .adding
            return request("invite-add", "POST", "/v1/pals", token, body)
        }
        guard from == nil else { return nil }
        step = .asking
        // An app that says nobody is signed in has opened it, so whoever sent it can hear so.
        return request("invite-from", "GET", "/v1/invites/\(code)\(token == nil ? "?signedOut=1" : "")", token)
    }

    mutating func answer(_ id: String, _ outcome: Outcome, now: Date) -> Job? {
        guard id == (step == .adding ? "invite-add" : "invite-from"), step == .adding || step == .asking else { return nil }
        guard case .value(let value, let bytes) = outcome, let status = value["status"]?.number.flatMap({ Int(exactly: $0) }) else {
            return stuck("Can't reach Poopalz right now. Try again in a moment.")
        }
        let body = value["body"]?.number.flatMap { Int(exactly: $0) }.flatMap { bytes.indices.contains($0) ? bytes[$0] : nil } ?? Data()
        let error = (try? JSONDecoder().decode(Refused.self, from: body))?.error
        switch (id, status) {
        case ("invite-from", 200..<300):
            guard let answer = try? JSONDecoder().decode(Asked.self, from: body) else { return stuck(Self.odd) }
            (from, step) = (answer.from, .offered)
        case ("invite-add", 200..<300):
            guard let answer = try? JSONDecoder().decode(Added.self, from: body) else { return stuck(Self.odd) }
            (from, step) = (answer.pal, .added)
        // Signed out somewhere else since, so it's as if nobody is signed in here.
        case (_, 401):
            token = nil
            if from == nil { return next() }
            (step, trouble) = (.offered, nil)
        case _ where error?.code == "invite_not_found": step = .dead
        case _ where error?.code == "cannot_pal_self": step = .yourOwn
        default: return stuck(error?.message ?? Self.odd)
        }
        return nil
    }

    private static let odd = "Poopalz sent something odd back. Try again in a moment."

    private mutating func stuck(_ words: String) -> Job? {
        trouble = words
        if step == .adding { step = .offered }
        return nil
    }

    private func request(_ id: String, _ method: String, _ path: String, _ token: String?, _ body: Data? = nil) -> Job {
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
        // Going back is a no, so the invite isn't kept.
        parts.append(Node("Screen.Button", "back", ["label": step == .asking || step == .offered || step == .adding ? "Not now" : "Close", "variant": "plain", "size": "lg", "disabled": .flag(step == .adding)]))
        return Node("Stack", "invite", ["gap": "large"], parts)
    }
}

private extension Invite {
    struct Asked: Decodable { var from: From }
    struct Added: Decodable { var pal: From }
    struct Refused: Decodable {
        struct Reason: Decodable { var code: String; var message: String }
        var error: Reason
    }
}
