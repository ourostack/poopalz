#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import PoopalzRules

/// First run: you say hi, sign in, pick a name and bring a pal. Somebody coming back only signs in.
///
/// Whoever signed in and closed the app before the end comes back to bringing a pal, as in the iPhone app (`again`). Signing out
/// leads to signing in (`signIn`).
///
/// `/hello?invite=CODE` is a pal's invite. `/hello?step=` shows one step with made-up people: `invited`, `dead`, `name` or `pal`.
struct FirstRun: Page {
    private enum Step {
        case hello, signIn
        /// Waiting for the pal whose invite they came with.
        case adding
        case pal
        /// Somebody coming back, who may not have been asked about pings on this phone.
        case comingIn
    }
    private enum Asked {
        case inviter(code: String, pasted: Bool)
        case claim(code: String)
        /// `news` is how much had happened here by then.
        case pals(news: Int)
        case findable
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
    /// Why it isn't added. They can try again while there's still an invite.
    private var inviteTrouble: String?
    /// The invite that's being looked up. An answer about any other is too late.
    private var lookingAt: String?
    private var pasted = Typed(), pastedError: String?

    private var pals: [Person] = [], requests: [Person] = [], waiting: [Person] = []
    /// Goes up with every pal, so a list from before one is told apart.
    private var happened = 0
    private var isStillHidden = false
    private var anotherWay = false
    private var typed = Typed(), typedError: String?
    private var news: String?, trouble: String?

    private var pushAsking = PushAsking()
    /// The phone may have another answer about pings than it had.
    private var pingsAreOld = true
    /// The question they said yes to, while the phone asks its own. The page holds still for it.
    private var saidYesTo: String?

    private var asked: [String: Asked] = [:]
    private var jobs = 0
    private var focus: String?, say: String?, next: Go?
    /// Where to go once this phone has kept that first run is over.
    private var after: Go?
    private var isOver = false
    private var saves = Saves(id: "hello-kept")
    /// They signed in before the app was closed, and the phone hasn't said with which token yet.
    private var isUnread = false

    init(given: Value, now: Date) {
        if given["signIn"]?.flag == true { step = .signIn }
        if given["again"]?.flag == true { (step, isUnread) = (.pal, true) }
    }

    // MARK: What happens

    mutating func hear(_ event: Event, now: Date) -> Job? {
        // It has one job at a time, and these are about other pages' work.
        if ["again", "due", "news", "errand"].contains(event.name) { return nil }
        if event.name == "shown" { pingsAreOld = true }
        return lookAtPings(after: heard(event, now: now))
    }

    mutating func answer(_ id: String, _ outcome: Outcome, now: Date) -> Job? {
        lookAtPings(after: answered(id, outcome, now: now))
    }

    /// One job at a time, and the phone is asked about pings when there's no other.
    private mutating func lookAtPings(after job: Job?) -> Job? {
        var job = job
        if job == nil, pingsAreOld {
            pingsAreOld = false
            job = pushAsking.shown()
        }
        if step == .comingIn, !pingsAreOld, !pushAsking.isLooking, pingsQuestion == nil { after = .to("drop") }
        if after != nil, !isOver, signIn.token != nil {
            isOver = true
            saves.add([.save(setting: SavedAccount.onboarded, .flag(true))])
        }
        if job == nil { job = saves.next() }
        if let go = after, saves.isDone { (next, after) = (go, nil) }
        return job
    }

    private mutating func heard(_ event: Event, now: Date) -> Job? {
        switch (event.name, event.id) {
        case ("shown", _): return shown(event.value, now: now)
        case ("returned", "pooping"): next = .to("drop")
        case ("change", "hello-invite"):
            let before = pasted.text
            guard let text = event.text, let edit = event.edit, pasted.take(text, edit) else { return nil }
            pastedError = nil
            // One nobody could look up yet goes with its link.
            if let invite, invite == InviteLink.code(fromInput: before) { self.invite = nil }
        case ("change", "pal-code"):
            if let text = event.text, let edit = event.edit, typed.take(text, edit) { typedError = nil }
        case ("press", "hello-start"):
            // Made-up people sign in to nothing.
            if isMadeUp { makeUp("name") } else { step = .signIn }
        case ("press", "hello-look"), ("submit", "hello-invite"): return lookAtPasted()
        case ("press", "hello-dead-close"):
            inviteIsDead = false
            guard step == .adding else { return nil }
            if signIn.isNew { return bringAPal() }
            comeIn()
        case ("press", "pal-again"): return claim()
        case ("press", "adding-skip"): comeIn()
        case ("press", "pal-another"): (anotherWay, focus) = (true, "pal-code")
        case ("press", "pal-add"), ("submit", "pal-code"): return add()
        case ("press", "pal-solo"), ("press", "pal-go"): goOn()
        case ("press", "pings-yes"):
            guard saidYesTo == nil, let question = pushAsking.question else { return nil }
            if !isAlone { saidYesTo = question }
            return pushAsking.answered(true)
        case ("press", "pings-no"), ("press", "pings-got-it"):
            saidYesTo = nil
            if !isAlone { goOn() }
            return pushAsking.answered(false)
        case ("press", let id) where id.hasPrefix("pal-yes-"):
            guard let person = requests.first(where: { "pal-yes-\($0.id ?? "")" == id }) else { return nil }
            return accept(person)
        case ("press", "signin-join") where isMadeUp, ("submit", "signin-handle") where isMadeUp: makeUp("pal")
        default:
            guard step == .signIn else { return nil }
            let job = signIn.hear(event, now: now)
            return isMadeUp ? nil : signInCame(to: job)
        }
        return nil
    }

    private mutating func answered(_ id: String, _ outcome: Outcome, now: Date) -> Job? {
        if id == saves.id { return saves.answered() }
        if id == Self.tokenJob { return cameAgain(outcome) }
        if PushAsking.isMine(id) {
            if PushAsking.isAnswer(id), saidYesTo != nil {
                saidYesTo = nil
                goOn()
            }
            return pushAsking.answer(id, outcome)
        }
        guard let asked = asked.removeValue(forKey: id) else {
            return step == .signIn ? signInCame(to: signIn.answer(id, outcome, now: now)) : nil
        }
        if signIn.token != nil, outcome.isSignedOut {
            next = Leaving.go(.ended)
            return nil
        }
        switch asked {
        case .inviter(let code, let pasted):
            guard lookingAt == code else { return nil }
            lookingAt = nil
            if let from = outcome.read(InviteFrom.self)?.from {
                (inviter, invite, inviteIsDead) = (from, code, false)
                if step == .hello { say = Self.hello(from) }
            } else if pasted {
                // It can still be theirs, so it's asked about again once they're in.
                if outcome.mayPass { invite = code }
                pastedError = outcome.mayPass ? outcome.trouble : Self.missed
                say = pastedError
            } else if outcome.refusal?.code == "invite_not_found" {
                inviteDied()
            }
        case .claim(let code):
            let pal = outcome.read(Paired.self)?.pal
            if let pal {
                let anotherIsDead = inviteIsDead
                _ = paired(with: pal)
                inviteIsDead = anotherIsDead
            }
            if invite != code {
                // Another link came while it was asking.
                if invite != nil { return claim() }
            } else if pal != nil {
                (invite, inviteTrouble) = (nil, nil)
            } else if outcome.refusal?.code == "invite_not_found" {
                inviteDied()
            } else {
                // Their own link isn't from anybody.
                inviteTrouble = outcome.refusal?.code == "cannot_pal_self" ? nil : outcome.trouble
                if !outcome.mayPass { invite = nil }
            }
            return letIn()
        case .findable:
            let me = outcome.read(Value.self)
            isStillHidden = outcome.mayPass && me?["findable"]?.flag != true
            if !isStillHidden, let me, let id = me["id"]?.text { saves.add([.delete(setting: SavedAccount.findableToSend(id))] + SavedAccount.account(me)) }
            return claim() ?? letIn()
        case .pals(let news):
            guard news == happened, let list = outcome.read(Pals.self) else { return nil }
            let hadNobody = pals.isEmpty
            (pals, requests, waiting) = (list.pals, list.requests, list.asked ?? [])
            if let pal = pals.last {
                if hadNobody { say = Self.duo(pal) }
                pushAsking.happened(.drops(pal.name))
            }
        case .add(let words):
            if let pal = outcome.read(Paired.self)?.pal { return added(pal) }
            if let person = outcome.read(AskedFor.self)?.asked { return added(asking: person) }
            // A bare word can be a code or a handle.
            if outcome.refusal?.code == "invite_not_found", !words.contains("/"), !words.hasPrefix("@") {
                return ask(.add("@" + words), "POST", "/v1/requests", ["handle": .text(Handle.clean(words))])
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

    /// With no token, our server can't know them, as when the app was closed halfway through signing out.
    private mutating func cameAgain(_ outcome: Outcome) -> Job? {
        guard isUnread else { return nil }
        guard let token = outcome.kept.flatMap({ String(data: $0, encoding: .utf8) }) else {
            next = outcome.isNotThere ? Leaving.go(.ended) : .start("drop")
            return nil
        }
        (signIn, isUnread) = (.again(token: token), false)
        return claim() ?? look()
    }

    private static let tokenJob = "hello-token"

    private mutating func shown(_ said: Value, now: Date) -> Job? {
        if let link = said["invite"]?.text {
            if isMadeUp { self = FirstRun(given: .nothing, now: now) }
            if step == .comingIn { step = .adding }
            (inviter, invite, lookingAt, inviteIsDead, inviteTrouble) = (nil, InviteLink.code(fromInput: link), nil, false, nil)
            guard let code = invite else {
                inviteDied()
                return nil
            }
            guard signIn.token == nil else { return claim() }
            return lookAt(code, pasted: false)
        }
        if let step = said["step"]?.text {
            makeUp(step)
            return nil
        }
        if isUnread { return Job(id: Self.tokenJob, work: .read(key: SavedAccount.token)) }
        if isStillHidden { return findable() }
        switch step {
        case .hello:
            guard inviter == nil, lookingAt == nil, let invite else { return nil }
            return lookAt(invite, pasted: false)
        case .signIn, .comingIn: return nil
        case .adding: return claim()
        // Somebody may have said yes meanwhile.
        case .pal: return claim() ?? look()
        }
    }

    private mutating func lookAtPasted() -> Job? {
        guard !isLookingAtPasted else { return nil }
        guard let code = InviteLink.code(fromInput: pasted.text) else {
            (pastedError, say, focus) = (Self.missed, Self.missed, "hello-invite")
            return nil
        }
        return lookAt(code, pasted: true)
    }

    private mutating func lookAt(_ code: String, pasted: Bool) -> Job? {
        lookingAt = code
        return ask(.inviter(code: code, pasted: pasted), "GET", "/v1/invites/\(code)?signedOut=1")
    }

    /// The sign-in did something, which may have let them in.
    private mutating func signInCame(to job: Job?) -> Job? {
        guard signIn.token != nil else { return job }
        step = invite == nil ? .pal : .adding
        isStillHidden = signIn.isStillHidden
        if isStillHidden { return findable() }
        return claim() ?? letIn()
    }

    /// Nothing is left to wait for: somebody new brings a pal, and anybody else goes on once they've read what went wrong.
    private mutating func letIn() -> Job? {
        if signIn.isNew { return bringAPal() }
        if inviteTrouble == nil, !inviteIsDead { comeIn() }
        return nil
    }

    /// On to the wheel, once it's known whether to ask about pings, and they've answered.
    private mutating func comeIn() {
        step = .comingIn
        pushAsking.happened(.pals)
    }

    /// Past the last question here. Somebody coming back goes by themselves when there's nothing to ask.
    private mutating func goOn() {
        if step == .pal { after = .open("pooping", given: .fields(["firstRun": .flag(true)])) }
    }

    private mutating func bringAPal() -> Job? {
        step = .pal
        return look()
    }

    private mutating func inviteDied() {
        (inviteIsDead, invite, inviter, inviteTrouble, say) = (true, nil, nil, nil, Self.dead)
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
        if let code { return ask(.add(words), "POST", "/v1/pals", ["inviteCode": .text(code)]) ?? added(asking: Person(name: "@\(words)")) }
        return ask(.add(words), "POST", "/v1/requests", ["handle": .text(Handle.clean(words))]) ?? added(asking: Person(name: words))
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
        if pals.isEmpty { pushAsking.happened(.saysYes(person.name)) }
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
        (happened, inviteIsDead) = (happened + 1, false)
        say = Self.duo(pal)
        pushAsking.happened(.drops(pal.name))
        return nil
    }

    /// They joined from a pal's invite, and that's a yes to it.
    private mutating func claim() -> Job? {
        guard let code = invite, !isAsking({ if case .claim(code) = $0 { true } else { false } }) else { return nil }
        return ask(.claim(code: code), "POST", "/v1/pals", ["inviteCode": .text(code)])
    }

    private mutating func look() -> Job? { ask(.pals(news: happened), "GET", "/v1/pals") }

    private mutating func findable() -> Job? {
        guard !isAsking({ if case .findable = $0 { true } else { false } }) else { return nil }
        return ask(.findable, "PATCH", "/v1/me", ["findable": .flag(true), "byPhone": .flag(true)])
    }

    /// Nothing for made-up people, whom the server doesn't know.
    private mutating func ask(_ what: Asked, _ method: String, _ path: String, _ body: [String: Value]? = nil) -> Job? {
        guard !isMadeUp else { return nil }
        jobs += 1
        let id = "hello-\(jobs)"
        asked[id] = what
        return Job(id: id, work: .request(method, path, token: signIn.token, body: body.flatMap { try? JSONEncoder().encode($0) }))
    }

    private var isAlone: Bool { step == .pal && pals.isEmpty }
    private var pingsQuestion: String? { saidYesTo ?? pushAsking.question ?? pushAsking.homeScreenQuestion }
    private func isAsking(_ what: (Asked) -> Bool) -> Bool { asked.values.contains(where: what) }
    private var isLookingAtPasted: Bool { isAsking { if case .inviter(let code, true) = $0 { code == lookingAt } else { false } } }
    private var isClaiming: Bool { isAsking { if case .claim = $0 { true } else { false } } }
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

    mutating func takeCounts() -> [ProductEvent] { signIn.takeCounts() }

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
        case .adding: adding
        case .pal: pals.last.map { duo($0) } ?? alone
        case .comingIn: pingsQuestion.map { [heading("pings-question", $0)] + pingsAnswers } ?? [heading("pings-title", "You're in")]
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

    private var adding: [Node] {
        guard !inviteIsDead else { return [] }
        let name = inviter?.name ?? "your pal"
        guard inviteTrouble != nil else { return [heading("adding-title", "Adding \(name)")] }
        return [heading("adding-title", "You're in, but \(name) isn't added yet")] + problem + [button("adding-skip", "Skip for now", "plain")]
    }

    private var hello: [Node] {
        let top = [
            Node("Stack", "hello-top", ["gap": "small"], [heading("hello-title", "Poopalz"), Node("Text", "hello-why", ["text": "Because sharing is caring."])]),
            words("hello-words", inviter.map(Self.hello) ?? "Take a 💩. Tell a pal. High-five about it. And keep a private log of your gut."),
            button("hello-start", .text("Say hi to \(inviter?.name ?? "the pals")"), "solid"),
        ]
        guard inviter == nil else { return top }
        var field = pasted.props.merging(["label": "Did a pal invite you?", "placeholder": "poopalz.com/p/…", "description": "Paste their link and see who it is.", "type": "url", "disabled": .flag(isLookingAtPasted)]) { $1 }
        if let pastedError { field["error"] = .text(pastedError) }
        return top + [Node("Stack", "hello-paste", ["gap": "small"], [
            Node("Screen.TextField", "hello-invite", field),
            Node("Screen.Button", "hello-look", ["label": "See who it is", "variant": "soft", "busy": .flag(isLookingAtPasted), "disabled": .flag(pasted.trimmed.isEmpty)]),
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
            + (pingsQuestion.map { [pingsCard($0)] } ?? [])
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
        let rest = pingsQuestion.map { [heading("pings-question", $0, level: 2)] + pingsAnswers }
            ?? [words("pal-words", "Drop one and they'll know. They drop one, you'll know."), button("pal-go", "Let's go", "solid")]
        return [heading("pal-title", Self.duo(pal))] + rest + problem + asking
    }

    /// "Not now" stays while the phone asks its own question, because a browser's can stay up for good.
    private var pingsAnswers: [Node] {
        guard pushAsking.homeScreenQuestion == nil else { return [homeScreen, button("pings-got-it", "Got it", "solid")] }
        return [
            words("pings-words", "We'll only ping you when a pal drops one, reacts or joins you. Never ads, never your health details."),
            Node("Stack", "pings-answers", ["gap": "small"], [
                Node("Screen.Button", "pings-yes", ["label": "Yes, ping me", "size": "lg", "busy": .flag(saidYesTo != nil)]),
                button("pings-no", "Not now", "plain"),
            ]),
        ]
    }

    private var homeScreen: Node {
        words("pings-words", "On an iPhone or iPad, pings only come once Poopalz is on your Home Screen. Tap Share, which can be in the menu by the address bar, then Add to Home Screen, and open it from there. You'll sign in once more.")
    }

    private func pingsCard(_ question: String) -> Node {
        let title = heading("pings-question", question, level: 3)
        guard pushAsking.homeScreenQuestion == nil else {
            return Node("Card", "pings", [:], [title, homeScreen, Node("Screen.Button", "pings-got-it", ["label": "Got it", "variant": "soft"])])
        }
        return Node("Card", "pings", [:], [
            title,
            words("pings-words", "Only ever about your pals. Never ads."),
            Node("Stack", "pings-answers", ["direction": "horizontal", "gap": "small"], [
                Node("Screen.Button", "pings-yes", ["label": "Yes, ping me"]),
                Node("Screen.Button", "pings-no", ["label": "Not now", "variant": "plain"]),
            ]),
        ])
    }

    private var problem: [Node] {
        (inviteTrouble.map { [alert("invite-trouble", $0)] } ?? [])
            + (inviteTrouble == nil || invite == nil ? [] : [
                Node("Screen.Button", "pal-again", ["label": "Try again", "variant": "soft", "size": "lg", "busy": .flag(isClaiming)]),
            ])
            + (trouble.map { [alert("pal-trouble", $0)] } ?? [])
    }

    private func alert(_ id: String, _ text: String) -> Node { Node("Alert", id, ["title": .text(text), "tone": "danger"]) }

    /// Who hasn't said yes yet.
    private var asking: [Node] {
        guard !waiting.isEmpty else { return [] }
        return [Node("Card", "pal-asked", [:], waiting.enumerated().flatMap { index, person in
            (index == 0 ? [] : [Node("Separator", "pal-asked-\(index)-line")])
                + [heading("pal-asked-\(index)", person.name, level: 3), words("pal-asked-\(index)-about", "On Poopalz, hasn't said yes yet")]
        })]
    }

    private var byCode: Node {
        var field = typed.props.merging(["label": "Handle, code or link", "placeholder": "@theirhandle", "description": "Type their handle, or the code or link they sent you.", "disabled": .flag(isAdding)]) { $1 }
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
private struct Findable: Decodable { var findable: Bool }
