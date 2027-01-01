#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import PoopalzRules

/// First run: you say hi, sign in, pick a name and bring a pal. Somebody coming back only signs in.
///
/// `/hello?invite=CODE` is a pal's invite. `/hello?step=` shows one step with made-up people: `invited`, `dead`, `name` or `pal`.
struct FirstRun: Page {
    private enum Step { case hello, signIn, pal }
    private enum Asked {
        case inviter(code: String, pasted: Bool)
        case claim
        case pals
        case add(String)
        case accept(Person)
    }

    struct Person: Decodable, Equatable {
        var id: String?
        var name: String
        var handle: String?
    }

    private var step = Step.hello
    private var signIn = SignIn()
    /// Made-up people answer here, and nobody asks the server about them.
    private var isMadeUp = false

    private var inviter: Person?
    /// The invite they came with, until it's added or dead.
    private var invite: String?
    private var inviteIsDead = false
    private var pasted = Typed(), pasteMissed = false

    private var pals: [Person] = [], requests: [Person] = [], waiting: [Person] = []
    private var anotherWay = false
    private var typed = Typed(), typedError: String?
    private var news: String?, trouble: String?

    private var asked: [String: Asked] = [:]
    private var jobs = 0
    private var focus: String?, say: String?, next: Go?

    init(given: Value, now: Date) {}

    // MARK: What happens

    mutating func hear(_ event: Event, now: Date) -> Job? {
        switch (event.name, event.id) {
        case ("shown", _): return shown(event.value)
        case ("returned", "pooping"): next = .to("drop")
        case ("change", "hello-invite"):
            if let text = event.text, let edit = event.edit, pasted.take(text, edit) { pasteMissed = false }
        case ("change", "pal-code"):
            if let text = event.text, let edit = event.edit, typed.take(text, edit) { typedError = nil }
        case ("press", "hello-start"): step = .signIn
        case ("press", "hello-look"), ("submit", "hello-invite"): return lookAtPasted()
        case ("press", "hello-dead-close"): inviteIsDead = false
        case ("press", "pal-again"): return claim()
        case ("press", "pal-another"): (anotherWay, focus) = (true, "pal-code")
        case ("press", "pal-add"), ("submit", "pal-code"): return add()
        case ("press", "pal-solo"), ("press", "pal-go"): next = .open("pooping", given: .fields(["firstRun": .flag(true)]))
        case ("press", let id) where id.hasPrefix("pal-yes-"):
            guard let person = requests.first(where: { "pal-yes-\($0.id ?? "")" == id }) else { return nil }
            return accept(person)
        case ("press", "signin-join") where isMadeUp, ("submit", "signin-handle") where isMadeUp: makeUp("pal")
        default:
            guard step == .signIn else { return nil }
            return signInCame(to: signIn.hear(event, now: now))
        }
        return nil
    }

    mutating func answer(_ id: String, _ outcome: Outcome, now: Date) -> Job? {
        guard let asked = asked.removeValue(forKey: id) else {
            return step == .signIn ? signInCame(to: signIn.answer(id, outcome, now: now)) : nil
        }
        switch asked {
        case .inviter(let code, let pasted):
            if let from = outcome.read(InviteFrom.self)?.from {
                (inviter, invite, inviteIsDead) = (from, code, false)
                if step == .hello { say = Self.hello(from) }
            } else if pasted {
                pasteMissed = true
                say = Self.missed
            } else if outcome.refusal?.code == "invite_not_found" {
                inviteDied()
            }
        case .claim:
            if let pal = outcome.read(Paired.self)?.pal {
                (invite, trouble) = (nil, nil)
                return paired(with: pal)
            }
            if outcome.refusal?.code == "invite_not_found" {
                inviteDied()
            } else {
                trouble = outcome.trouble
                // One the server turned down won't do better next time.
                if outcome.refusal != nil { invite = nil }
            }
            return look()
        case .pals:
            guard let list = outcome.read(Pals.self) else { return nil }
            let hadNobody = pals.isEmpty
            (pals, requests, waiting) = (list.pals, list.requests, list.asked ?? [])
            if hadNobody, let pal = pals.last { say = Self.duo(pal) }
        case .add(let words):
            if let pal = outcome.read(Paired.self)?.pal { return added(pal) }
            if let person = outcome.read(AskedFor.self)?.asked { return added(asking: person) }
            // A bare word can be a code or a handle.
            if outcome.refusal?.code == "invite_not_found", !words.contains("/"), !words.hasPrefix("@") {
                return ask(.add("@" + words), "POST", "/v1/requests", ["handle": Handle.clean(words)])
            }
            (typedError, focus) = (outcome.trouble, "pal-code")
        case .accept:
            guard let pal = outcome.read(Paired.self)?.pal else {
                trouble = outcome.trouble
                return look()
            }
            return paired(with: pal)
        }
        return nil
    }

    private mutating func shown(_ said: Value) -> Job? {
        if let code = said["invite"]?.text.flatMap(InviteLink.code(fromInput:)) {
            invite = code
            guard signIn.token == nil else { return claim() }
            return ask(.inviter(code: code, pasted: false), "GET", "/v1/invites/\(code)?signedOut=1")
        }
        if let step = said["step"]?.text {
            makeUp(step)
            return nil
        }
        // Somebody may have said yes meanwhile.
        return step == .pal ? look() : nil
    }

    private mutating func lookAtPasted() -> Job? {
        guard !isAsking({ if case .inviter = $0 { true } else { false } }) else { return nil }
        guard let code = InviteLink.code(fromInput: pasted.text) else {
            (pasteMissed, say, focus) = (true, Self.missed, "hello-invite")
            return nil
        }
        return ask(.inviter(code: code, pasted: true), "GET", "/v1/invites/\(code)?signedOut=1")
    }

    /// The sign-in did something, which may have let them in.
    private mutating func signInCame(to job: Job?) -> Job? {
        guard signIn.token != nil else { return job }
        guard signIn.isNew else {
            next = .to("drop")
            return claim()
        }
        step = .pal
        return claim() ?? look()
    }

    private mutating func inviteDied() {
        (inviteIsDead, invite, inviter, say) = (true, nil, nil, Self.dead)
    }

    private mutating func add() -> Job? {
        let words = typed.trimmed
        guard !words.isEmpty, !isAdding else { return nil }
        (typedError, news, trouble) = (nil, nil, nil)
        let code = words.hasPrefix("@") ? nil : InviteLink.code(fromInput: words)
        if words.contains("/"), code == nil {
            (typedError, focus) = ("That doesn't look like a pal code.", "pal-code")
            return nil
        }
        if let code { return ask(.add(words), "POST", "/v1/pals", ["inviteCode": code]) ?? added(asking: Person(name: "@\(words)")) }
        return ask(.add(words), "POST", "/v1/requests", ["handle": Handle.clean(words)]) ?? added(asking: Person(name: words))
    }

    private mutating func added(_ pal: Person) -> Job? {
        typed.clear()
        return paired(with: pal)
    }

    private mutating func added(asking person: Person) -> Job? {
        typed.clear()
        waiting.removeAll { $0.handle != nil && $0.handle == person.handle }
        waiting.append(person)
        (news, say) = (Self.askedThem, Self.askedThem)
        return look()
    }

    private mutating func accept(_ person: Person) -> Job? {
        guard !isAsking({ if case .accept = $0 { true } else { false } }) else { return nil }
        trouble = nil
        return ask(.accept(person), "POST", "/v1/requests/\(person.id ?? "")/accept", [:]) ?? paired(with: person)
    }

    private mutating func paired(with pal: Person) -> Job? {
        requests.removeAll { $0.id == pal.id }
        pals.removeAll { $0.id == pal.id }
        pals.append(pal)
        say = Self.duo(pal)
        return nil
    }

    /// They joined from a pal's invite, and that's a yes to it.
    private mutating func claim() -> Job? { invite.flatMap { ask(.claim, "POST", "/v1/pals", ["inviteCode": $0]) } }

    private mutating func look() -> Job? { ask(.pals, "GET", "/v1/pals") }

    /// Nothing for made-up people, whom the server doesn't know.
    private mutating func ask(_ what: Asked, _ method: String, _ path: String, _ body: [String: String]? = nil) -> Job? {
        guard !isMadeUp else { return nil }
        jobs += 1
        let id = "hello-\(jobs)"
        asked[id] = what
        return Job(id: id, work: .request(method, path, token: signIn.token, body: body.flatMap { try? JSONEncoder().encode($0) }))
    }

    private func isAsking(_ what: (Asked) -> Bool) -> Bool { asked.values.contains(where: what) }
    private var isAdding: Bool { isAsking { if case .add = $0 { true } else { false } } }

    private mutating func makeUp(_ step: String) {
        let noa = Person(id: "noa", name: "Noa", handle: "noaconstrictor")
        switch step {
        case "invited": (self.step, inviter) = (.hello, noa)
        case "dead": (self.step, inviteIsDead) = (.hello, true)
        case "name": (self.step, signIn) = (.signIn, .pickingAName())
        case "pal": (self.step, requests) = (.pal, [noa])
        default: return
        }
        isMadeUp = true
    }

    func nextChange(after now: Date) -> Date? { step == .signIn ? signIn.nextChange(after: now) : nil }

    mutating func takeFocus() -> String? {
        defer { focus = nil }
        return focus ?? (step == .signIn ? signIn.takeFocus() : nil)
    }

    mutating func takeSay() -> String? {
        defer { say = nil }
        return say
    }

    mutating func takeGo() -> Go? {
        defer { next = nil }
        return next
    }

    // MARK: The page

    private static let dead = "This invite has gone down the drain"
    private static let missed = "Couldn't find that invite. You can add your pal later with their code."
    private static let askedThem = "Asked! You'll be pals when they say yes."
    private static func duo(_ pal: Person) -> String { "You and \(pal.name) are a duo!" }
    private static func hello(_ from: Person) -> String {
        "\(from.name)\(from.handle.map { " (@\($0))" } ?? "") wants to be your pal. You'll each know when the other one goes."
    }

    func page(now: Date) -> Node {
        let parts = switch step {
        case .hello: hello
        case .signIn: [signIn.page(now: now)]
        case .pal: pals.last.map { duo($0) } ?? alone
        }
        return Node("Stack", "hello", ["gap": "large"], deadInvite + parts)
    }

    /// In the words poopalz.com uses.
    private var deadInvite: [Node] {
        guard inviteIsDead else { return [] }
        return [Node("Stack", "hello-dead", ["gap": "small"], [
            Node("Alert", "hello-dead-note", ["title": .text(Self.dead), "text": "The link is old or was changed. Ask your pal to send you a fresh one from the app.", "tone": "warning"]),
            button("hello-dead-close", "Got it", "plain"),
        ])]
    }

    private var hello: [Node] {
        let top = [
            Node("Stack", "hello-top", ["gap": "small"], [heading("hello-title", "Poopalz"), Node("Text", "hello-why", ["text": "Because sharing is caring."])]),
            words("hello-words", inviter.map(Self.hello) ?? "Take a 💩. Tell a pal. High-five about it. And keep a private log of your gut."),
            button("hello-start", .text("Say hi to \(inviter?.name ?? "the pals")"), "solid"),
        ]
        guard inviter == nil else { return top }
        let looking = isAsking { if case .inviter(_, true) = $0 { true } else { false } }
        var field = pasted.props.merging(["label": "Did a pal invite you?", "placeholder": "poopalz.com/p/…", "description": "Paste their link and see who it is.", "type": "url"]) { $1 }
        if pasteMissed { field["error"] = .text(Self.missed) }
        return top + [Node("Stack", "hello-paste", ["gap": "small"], [
            Node("Screen.TextField", "hello-invite", field),
            Node("Screen.Button", "hello-look", ["label": "See who it is", "variant": "soft", "busy": .flag(looking), "disabled": .flag(pasted.trimmed.isEmpty)]),
        ])]
    }

    private var alone: [Node] {
        let isWaiting = !waiting.isEmpty
        let invites = requests.map { person in
            Node("Card", "pal-from-\(person.id ?? "")", [:], [
                heading("pal-from-\(person.id ?? "")-name", "\(person.name) invited you", level: 3),
                words("pal-from-\(person.id ?? "")-handle", person.handle.map { "@\($0)" } ?? ""),
                Node("Screen.Button", "pal-yes-\(person.id ?? "")", ["label": "Be pals", "@label": .text("Be pals with \(person.name)")]),
            ].filter { $0.props["text"] != "" })
        }
        let solo = [
            button("pal-solo", isWaiting ? "Start logging while you wait" : "Go solo for now", isWaiting ? "solid" : "plain"),
            words("pal-later", isWaiting ? "You'll find who you asked in My Pals." : "You can invite pals any time."),
        ]
        return [heading("pal-title", isWaiting ? "You've asked" : "Who's your number two?")]
            + invites
            + [words("pal-words", isWaiting ? "Here's where everyone's at." : "One pal is all you need. Pick someone who'll laugh.")]
            + problem
            + (news.map { [Node("Alert", "pal-news", ["title": .text($0), "tone": "success"])] } ?? [])
            + asking
            + (isWaiting ? solo : [])
            + (anotherWay ? [byCode] : [button("pal-another", "Type their handle or code", "soft")])
            + (isWaiting ? [] : solo)
            // No store passes an invite on, and one can't always be matched to who signed up.
            + (isWaiting || !requests.isEmpty ? [] : [words("pal-invited", "Did a pal invite you? Tap the link in their text again and you're pals.")])
    }

    private func duo(_ pal: Person) -> [Node] {
        [heading("pal-title", Self.duo(pal)), words("pal-words", "Drop one and they'll know. They drop one, you'll know."), button("pal-go", "Let's go", "solid")] + problem + asking
    }

    private var problem: [Node] {
        guard let trouble else { return [] }
        return [Node("Alert", "pal-trouble", ["title": .text(trouble), "tone": "danger"])] + (invite == nil ? [] : [button("pal-again", "Try again", "soft")])
    }

    /// Who hasn't said yes yet.
    private var asking: [Node] {
        guard !waiting.isEmpty else { return [] }
        return [Node("Card", "pal-asked", [:], waiting.enumerated().flatMap { index, person in
            (index == 0 ? [] : [Node("Separator", "pal-asked-\(index)-line")])
                + [heading("pal-asked-\(index)", person.name, level: 3), words("pal-asked-\(index)-about", "On Poopalz, hasn't said yes yet")]
        })]
    }

    private var byCode: Node {
        var field = typed.props.merging(["label": "Handle, code or link", "placeholder": "@theirhandle", "description": "Type their handle, or the code or link they sent you."]) { $1 }
        if let typedError { field["error"] = .text(typedError) }
        return Node("Stack", "pal-by-code", ["gap": "small"], [
            Node("Screen.TextField", "pal-code", field),
            Node("Screen.Button", "pal-add", ["label": "Add pal", "variant": "soft", "busy": .flag(isAdding), "disabled": .flag(typed.trimmed.isEmpty)]),
        ])
    }

    private func heading(_ id: String, _ text: String, level: Int = 1) -> Node { Node("Heading", id, ["text": .text(text), "level": .number(level)]) }
    private func words(_ id: String, _ text: String) -> Node { Node("Text", id, ["text": .text(text), "tone": "muted"]) }
    private func button(_ id: String, _ label: Prop, _ variant: Prop) -> Node { Node("Screen.Button", id, ["label": label, "variant": variant, "size": "lg"]) }
}

private struct InviteFrom: Decodable { var from: FirstRun.Person }
private struct Paired: Decodable { var pal: FirstRun.Person }
private struct AskedFor: Decodable { var asked: FirstRun.Person }
private struct Pals: Decodable { var pals: [FirstRun.Person]; var requests: [FirstRun.Person]; var asked: [FirstRun.Person]? }
