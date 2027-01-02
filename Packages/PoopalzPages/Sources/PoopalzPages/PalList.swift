#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import PoopalzRules

/// Pals: who wants to be one, who is, who you've asked and who you might know.
///
/// `/pals?invite=CODE` is a pal's invite, which asks before it adds them.
///
/// They're made up while nobody is signed in. For somebody who is, `RealPals` has theirs, and a change shows once our server has it.
struct PalList: Page {
    var requests: [Pal]
    var pals: [Pal]
    var invited: [InvitedPerson]
    var suggestions: [Suggestion]
    /// Yours, for a pal to type in.
    var code: String
    /// Days, weeks and months turn over by this one.
    var calendar: Calendar
    private var isFindable = true
    /// The invite you opened, until you answer.
    private var offer: Offer?
    private var inviteIsDead = false
    /// What just happened, or couldn't, until the next thing does.
    private var news: (words: String, isBad: Bool, isAboutList: Bool)?
    private var real = RealPals()
    private var who: YouAndPals.Who?
    /// The phone hasn't said who is here yet.
    private var isComingUp = false
    /// What the phone kept can be out of date, so until our server has sent the list nobody hears that they have no pals.
    private var knowsAll = true
    /// Why the list didn't come.
    private var listTrouble: String?
    /// They pulled the page down, and the list hasn't come yet.
    private var isPulled = false
    /// A link's invite, until the phone has said who is here.
    private var link: String?
    private var pushAsking = PushAsking()
    private var say: String?
    private var go: Go?

    private struct Offer {
        var code: String
        /// Nothing until our server has said. After a try that failed, it's offered without.
        var from: RealPals.Inviter?
        var isShown = false
        var name: String { from?.name ?? "Someone" }
    }

    init(requests: [Pal], pals: [Pal], invited: [InvitedPerson], suggestions: [Suggestion], code: String, calendar: Calendar) {
        (self.requests, self.pals, self.invited, self.suggestions, self.code, self.calendar) = (requests, pals, invited, suggestions, code, calendar)
    }

    /// Nobody can send new ones while they're made up.
    var isRefreshing: Bool? { real.isReal ? isPulled : nil }

    func page(now: Date) -> Node {
        let title = Node("Heading", "pals-title", ["text": "My Pals", "level": 1])
        return Node("Stack", "pals", ["gap": "large"], isComingUp ? [title] : [title] + parts(now: now).map(showingBusy))
    }

    private func showingBusy(_ node: Node) -> Node {
        var node = node
        if real.isBusy(node.id) { node.props["busy"] = true }
        node.children = node.children.map(showingBusy)
        return node
    }

    private func parts(now: Date) -> [Node] {
        [
            news.map { Node("Alert", "pals-news", ["title": .text($0.words), "tone": $0.isBad ? "danger" : "success"]) },
            pushAsking.question.map { question in
                Node("Stack", "pals-pings", ["gap": "small"], [
                    Node("Text", "pals-pings-question", ["text": .text(question)]),
                    Node("Stack", "pals-pings-answers", ["direction": "horizontal", "gap": "small"], [
                        Node("Screen.Button", "pals-ping", ["label": "Yes, ping me"]),
                        Node("Screen.Button", "pals-no-ping", ["label": "Not now", "variant": "plain"]),
                    ]),
                ])
            },
            inviteIsDead ? Node("Stack", "pals-dead", ["gap": "small"], [
                Node("Alert", "pals-dead-note", ["title": .text(Self.dead), "text": "The link is old or was changed. Ask your pal to send you a fresh one from the app.", "tone": "warning"]),
                Node("Screen.Button", "pals-dead-close", ["label": "Got it", "variant": "plain"]),
            ]) : nil,
            offer.flatMap { $0.isShown ? $0 : nil }.map { from in
                Node("Card", "pals-inviter", [:], [
                    Node("Heading", "pals-inviter-title", ["text": "Add a pal?", "level": 2]),
                    Node("Text", "pals-inviter-words", ["text": .text("\(from.name)\(from.from.map { " (@\($0.handle))" } ?? "") sent you their link. You'll each know when the other one goes.")]),
                    Node("Stack", "pals-inviter-buttons", ["direction": "horizontal", "gap": "small"], [
                        Node("Screen.Button", "pals-inviter-yes", ["label": "Add pal", "@label": .text("Add pal, \(from.name)")]),
                        Node("Screen.Button", "pals-inviter-no", ["label": "Not now", "@label": .text("Not now, \(from.name)"), "variant": "plain"]),
                    ]),
                ])
            },
            section("requests", requests.count == 1 ? "Someone wants in" : "\(requests.count) people want in", requests.map { person in
                row("request-\(person.id)", person.name, person.handle.map { "@\($0)" }, [
                    Node("Screen.Button", Self.yesID(person), ["label": "Be pals", "@label": .text("Be pals with \(person.name)"), "variant": "soft"]),
                    Node("Screen.Button", Self.noID(person), ["label": "Not now", "@label": .text("Not now, \(person.name)"), "variant": "plain"]),
                    more(person),
                ])
            }),
            !pals.isEmpty ? section("yours", "Your pals (\(pals.count))", pals.map(row))
                : knowsAll ? Node("Heading", "pals-alone", ["text": "Pooping is better with pals", "level": 2])
                : Node("Text", "pals-coming", ["text": .text(listTrouble ?? "Getting your pals…"), "tone": "muted"]),
            who == .unclear ? nil : Node("Screen.Button", "pals-add", ["label": "Add a pal", "variant": "soft", "size": "lg"]),
            code.isEmpty ? nil : Node("Stack", "pals-link", ["gap": "small"], [
                Node("Text", "pals-code", ["text": .text("Your code: \(code)"), "tone": "muted"]),
                Node("Screen.Button", "pals-newlink", ["label": "Get a new link", "variant": "plain"]),
            ]),
            section("invited", "Who you've invited", invited.map { person in
                row("invited-\(person.id)", person.name, words(person.status, now: now), person.invite == nil || person.status == .pals ? [] : [
                    Node("Screen.Button", Self.takeBackID(person), ["label": "Take it back", "@label": .text("Take it back from \(person.name)"), "variant": "plain"]),
                ])
            }),
            section("suggestions", "You might know", suggestions.map { person in
                row("suggestion-\(person.id)", person.name, "@\(person.handle) · pals with \(person.via)", [
                    Node("Screen.Button", Self.askID(person), ["label": "Add", "@label": .text("Add \(person.name)"), "variant": "soft"]),
                    Node("Screen.Button", Self.hideID(person), ["label": "Hide", "@label": .text("Hide \(person.name)"), "variant": "plain"]),
                ])
            }),
            // Core has no switch for an app's own screen yet (ourostack/ouro-ui-core#452), so a badge says how it is.
            code.isEmpty ? nil : Node("Stack", "pals-findable", ["gap": "small"], [
                Node("Heading", "pals-findable-title", ["text": "Let pals find me", "level": 2]),
                Node("Text", "pals-findable-words", ["text": .text("\(whoFinds) can find you here and see your name and handle. Never your gut log."), "tone": "muted"]),
                // In a row of its own, because the web stretches it across the page otherwise.
                Node("Stack", "pals-findable-now", ["direction": "horizontal", "gap": "small"], [
                    Node("Badge", "pals-findable-is", ["text": isFindable ? "On" : "Off", "tone": isFindable ? "success" : "neutral"]),
                ]),
                Node("Screen.Button", "pals-findable-turn", ["label": isFindable ? "Turn off" : "Turn on", "@label": isFindable ? "Turn off finding me" : "Turn on finding me", "variant": "soft"]),
            ]),
        ].compactMap(\.self)
    }

    private var whoFinds: String {
        let by = real.isReal ? real.findableBy : ["phone", "email"]
        let ways = [by.contains("phone") ? "number" : nil, by.contains("email") ? "email" : nil].compactMap(\.self)
        return ways.isEmpty ? "Your pals' pals" : "People who have your \(ways.joined(separator: " or ")), and your pals' pals,"
    }

    /// Nothing when there's nobody in it.
    private func section(_ id: String, _ title: String, _ rows: [Node]) -> Node? {
        guard !rows.isEmpty else { return nil }
        let lined = rows.enumerated().flatMap { index, row in index == 0 ? [row] : [Node("Separator", "\(row.id)-line"), row] }
        return Node("Stack", "pals-\(id)", ["gap": "small"], [
            Node("Heading", "pals-\(id)-title", ["text": .text(title), "level": 2]),
            Node("Card", "pals-\(id)-card", [:], lined),
        ])
    }

    private func row(_ pal: Pal) -> Node {
        let streak = pal.streak ?? 0, best = pal.best ?? 0
        let about = [pal.handle.map { "@\($0)" }, best > max(1, streak) ? "Best 🔥 \(best)" : nil, pal.muted == true ? "Muted" : nil]
        return row("pal-\(pal.id)", pal.name + (streak > 0 ? " 🔥 \(streak)" : ""), about.compactMap(\.self).joined(separator: " · "), [more(pal)])
    }

    private func more(_ person: Pal) -> Node {
        Node("Screen.Button", Self.moreID(person), ["label": "More", "@label": .text("More about \(person.name)"), "variant": "plain"])
    }

    private func row(_ id: String, _ name: String, _ about: String?, _ buttons: [Node] = []) -> Node {
        Node("Stack", id, ["gap": "small"], [
            Node("Heading", "\(id)-name", ["text": .text(name), "level": 3]),
            about.flatMap { $0.isEmpty ? nil : Node("Text", "\(id)-about", ["text": .text($0), "tone": "muted"]) },
            buttons.isEmpty ? nil : Node("Stack", "\(id)-buttons", ["direction": "horizontal", "gap": "small"], buttons),
        ].compactMap(\.self))
    }

    private func words(_ status: InvitedPerson.Status, now: Date) -> String {
        switch status {
        case .sent(let at): "Invite sent \(timeAgo(at, now: now, calendar: calendar))"
        case .opened: "Opened your invite"
        case .here: "On Poopalz, hasn't said yes yet"
        case .pals: "Said yes. You're pals 🙌"
        }
    }

    // MARK: What happens

    mutating func hear(_ event: Event, now: Date) -> Job? {
        switch event.name {
        case "press":
            if event.id == "pals-ping" || event.id == "pals-no-ping" { return pushAsking.answered(event.id == "pals-ping") ?? real.next() }
            press(event.id, now: now)
        case "shown":
            link = event.value["invite"]?.text ?? link
            isComingUp = who == nil
            real.shown()
        case "refresh" where isRefreshing == false:
            (news, isPulled) = (nil, true)
            real.shown()
        case "again":
            if listTrouble != nil { real.look() }
            if let offer, offer.from == nil { real.lookUp(offer.code) }
            real.sendFindable()
        case "returned": came(back: event.value, from: event.id, now: now)
        default: break
        }
        return real.next()
    }

    mutating func answer(_ id: String, _ outcome: Outcome, now: Date) -> Job? {
        if PushAsking.isMine(id) { return pushAsking.answer(id, outcome) ?? real.next() }
        let heard = real.answer(id, outcome)
        takeWho(now: now)
        if real.isSignedOut {
            go = Leaving.go(.ended)
            return nil
        }
        switch heard {
        case .nothing: break
        case .phone:
            takeKept()
            if isPulled, !real.canAsk { noList(Self.unclear) }
            // There's nobody to ping while they're made up.
            if real.isReal, let job = pushAsking.shown() { return job }
        case .list(let list):
            if news?.isAboutList == true { news = nil }
            isPulled = false
            take(list, now: now)
        case .noList(let trouble): noList(trouble)
        case .inviter(let code, let outcome): heardWhoInvited(code, outcome)
        case .done(let change, let outcome): done(change, outcome, now: now)
        }
        if real.isReal {
            (code, isFindable) = (real.code, real.isFindable)
            if knowsAll { real.keep(pals) }
        }
        return real.next()
    }

    /// Somebody else's pals aren't yours.
    private mutating func takeWho(now: Date) {
        guard let new = real.who, new != who else { return }
        defer { who = new }
        isComingUp = false
        guard new.id != who?.id || new == .unclear else { return }
        if new == .nobody {
            guard who != nil else { return }
            let link = link
            self = PalList(given: .nothing, now: now)
            self.link = link
            return
        }
        (requests, pals, invited, suggestions, code, knowsAll) = ([], [], [], [], "", false)
        (offer, inviteIsDead, news, isPulled, pushAsking) = (nil, false, nil, false, PushAsking())
        listTrouble = new == .unclear ? Self.unclear : nil
    }

    private mutating func takeKept() {
        let kept = real.takeKept()
        if !knowsAll, let pals = kept.pals { self.pals = pals }
        if kept.isDead { inviteIsDead = true }
        if let code = kept.invite, code != real.code { offered(code) }
        if let link {
            self.link = nil
            opened(InviteLink.code(fromInput: link))
        } else if let offer, offer.from == nil { real.lookUp(offer.code) }
    }

    private mutating func noList(_ trouble: String) {
        listTrouble = trouble
        guard isPulled else { return }
        isPulled = false
        // With nobody on the page, it says so where they'd be.
        if pals.isEmpty, !knowsAll { say = trouble } else { tell(trouble, isBad: true, isAboutList: true) }
    }

    private mutating func take(_ list: RealPals.List, now: Date) {
        (pals, requests, suggestions, knowsAll, listTrouble) = (list.pals, list.requests, list.suggestions, true, nil)
        invited = InvitedPerson.list(waiting: list.invites.filter { $0.joinedId == nil }, joined: Set(list.invites.compactMap(\.joinedId)), asked: list.asked ?? [], pals: pals, now: now) { id in
            real.name(for: id).map { ($0, nil) }
        }
        for invite in list.invites where invite.joinedId != nil { real.forget(invite.code) }
    }

    private mutating func press(_ id: String, now: Date) {
        news = nil
        switch id {
        case "pals-add": go = .open("addpal", given: .fields(["code": .text(code)]))
        case "pals-newlink": go = .open("newlink")
        case "pals-dead-close":
            inviteIsDead = false
            real.keep(invite: nil)
        case "pals-inviter-no":
            offer = nil
            real.keep(invite: nil)
        case "pals-inviter-yes": if let offer { change(.join(code: offer.code), from: id, now: now) }
        case "pals-findable-turn": change(.findable(!isFindable), from: id, now: now)
        default: pressRow(id, now: now)
        }
    }

    private mutating func pressRow(_ id: String, now: Date) {
        if let person = requests.first(where: { [Self.yesID($0), Self.noID($0)].contains(id) }) {
            change(id == Self.yesID(person) ? .yes(person) : .no(person), from: id, now: now)
        } else if let person = (requests + pals).first(where: { Self.moreID($0) == id }) {
            go = .open("palmore", given: person.value(["isPal": .flag(pals.contains { $0.id == person.id })]))
        } else if let person = suggestions.first(where: { [Self.askID($0), Self.hideID($0)].contains(id) }) {
            change(id == Self.askID(person) ? .ask(person) : .hide(person), from: id, now: now)
        } else if let person = invited.first(where: { Self.takeBackID($0) == id }) {
            change(.takeBack(person), from: id, now: now)
        }
    }

    private mutating func change(_ change: PalChange, from button: String, now: Date) {
        if real.isReal { real.change(change, from: button) } else { did(change, nil, now: now) }
    }

    private mutating func done(_ change: PalChange, _ outcome: Outcome, now: Date) {
        if outcome.isDone { return did(change, outcome, now: now) }
        if case .findable(_, isQuiet: true) = change { return }
        if case .join(let code) = change, outcome.refusal?.code == Self.unknownInvite { return died(code) }
        tell(outcome.trouble, isBad: true)
    }

    /// It has happened. `outcome` is what our server said, or nothing when they're made up.
    private mutating func did(_ change: PalChange, _ outcome: Outcome?, now: Date) {
        struct Answer: Decodable { var pal: Pal? }
        let pal = outcome?.read(Answer.self, by: .poopalz)?.pal
        switch change {
        case .yes(let person): paired(with: pal ?? person, Self.duo(person), now: now)
        case .no(let person): requests.removeAll { $0.id == person.id }
        case .ask(let person):
            if let pal { paired(with: pal, Self.duo(pal), now: now) } else { asked(person.name, person.handle, "Asked! You'll be pals when \(person.name) says yes.") }
        case .hide(let person): suggestions.removeAll { $0.id == person.id }
        case .takeBack(let person):
            invited.removeAll { $0.id == person.id }
            real.forget(person.id)
        case .act(let act, let person): did(act, person)
        case .join(let code):
            if offer?.code == code { offer = nil }
            real.keep(invite: offer?.code)
            guard let pal = pal ?? MadeUpPals.byCode[code] else { return }
            paired(with: pal, "\(pal.name) is your pal now 🙌", now: now)
        case .newLink:
            // Our server's comes with the account.
            if outcome == nil { code = "new\(code)" }
            tell("New link, who dis")
        case .findable(let on, let isQuiet):
            if outcome == nil { isFindable = on }
            if !isQuiet { say = on ? "Pals can find you" : "Pals can't find you" }
        }
    }

    private mutating func did(_ act: PalMore.Act, _ person: Pal) {
        switch act {
        case .mute, .unmute:
            guard let place = pals.firstIndex(where: { $0.id == person.id }) else { return }
            pals[place].muted = act == .mute
            tell(act == .mute ? "Shh. No more pings from \(person.name)." : "\(person.name) can ping you again")
        case .remove, .block, .report:
            pals.removeAll { $0.id == person.id }
            requests.removeAll { $0.id == person.id }
            tell(act == .report ? "Thanks. We'll take a look." : "\(person.name) is gone")
        }
    }

    // MARK: An invite

    /// An invite's link. Nothing could have a code that isn't one.
    private mutating func opened(_ invite: String?) {
        guard invite == nil || invite != (real.isReal ? real.code : code) else { return }
        (news, say, inviteIsDead) = (nil, nil, false)
        guard let invite else { return died(offer?.code) }
        offered(invite)
        real.keep(invite: invite)
    }

    private mutating func offered(_ code: String) {
        offer = Offer(code: code)
        if real.isReal { return real.lookUp(code) }
        guard let pal = MadeUpPals.byCode[code] else { return died(code) }
        offer = Offer(code: code, from: RealPals.Inviter(name: pal.name, handle: pal.handle ?? ""), isShown: true)
    }

    private mutating func heardWhoInvited(_ code: String, _ outcome: Outcome) {
        guard offer?.code == code else { return }
        if outcome.refusal?.code == Self.unknownInvite { return died(code) }
        struct Answer: Decodable { var from: RealPals.Inviter }
        offer?.from = outcome.read(Answer.self)?.from
        offer?.isShown = true
    }

    private mutating func died(_ code: String?) {
        guard offer?.code == code else { return }
        (offer, inviteIsDead, news, say) = (nil, true, nil, Self.dead)
        real.keep(invite: nil, isDead: true)
    }

    // MARK: From the pages it opens

    private mutating func came(back said: Value, from page: String, now: Date) {
        switch page {
        case "addpal":
            // They may have closed it before our server answered.
            real.look()
            guard let pal = Pal(said), let handle = pal.handle else { return }
            // They're pals at once when it was a code, or when they had asked you.
            if said["isCode"]?.flag == true || (requests + pals).contains(where: { $0.id == pal.id }) {
                paired(with: pal, "\(pal.name) is your pal now 🙌", now: now)
            } else {
                asked(pal.name, handle, "Asked! You'll be pals when they say yes.")
            }
        case "newlink" where said["isNew"]?.flag == true: change(.newLink, from: "pals-newlink", now: now)
        case "palmore":
            guard let act = said["did"]?.text.flatMap(PalMore.Act.init(rawValue:)), let person = (requests + pals).first(where: { $0.id == said["id"]?.text }) else { return }
            change(.act(act, person), from: Self.moreID(person), now: now)
        default: break
        }
    }

    private mutating func paired(with pal: Pal, _ words: String, now: Date) {
        join(pal, now: now)
        tell(words)
        pushAsking.happened(.drops(pal.name))
    }

    private mutating func asked(_ name: String, _ handle: String, _ words: String) {
        ask(name, handle)
        tell(words)
        pushAsking.happened(.saysYes("@\(handle)"))
    }

    private mutating func join(_ person: Pal, now: Date) {
        requests.removeAll { $0.id == person.id }
        suggestions.removeAll { $0.id == person.id }
        invited.removeAll { $0.id == "@\(person.handle ?? person.id)" }
        guard !pals.contains(where: { $0.id == person.id }) else { return }
        pals.append(Pal(id: person.id, name: person.name, handle: person.handle, since: person.since ?? now))
        // The order the server lists them in.
        pals.sort { ($0.name.lowercased(), $0.handle ?? "") < ($1.name.lowercased(), $1.handle ?? "") }
    }

    private mutating func ask(_ name: String, _ handle: String) {
        suggestions.removeAll { $0.handle == handle }
        // Asking again changes nothing.
        guard !invited.contains(where: { $0.id == "@\(handle)" }) else { return }
        // Under the invites still out, over the people you asked before and the ones who said yes.
        let place = invited.firstIndex { $0.id.hasPrefix("@") || $0.status == .pals } ?? invited.endIndex
        invited.insert(InvitedPerson(id: "@\(handle)", name: name, status: .here), at: place)
    }

    private mutating func tell(_ words: String, isBad: Bool = false, isAboutList: Bool = false) { (news, say) = ((words, isBad, isAboutList), words) }

    mutating func takeGo() -> Go? {
        defer { go = nil }
        return go
    }

    mutating func takeSay() -> String? {
        defer { say = nil }
        return say
    }

    /// When a time on the page next reads differently.
    func nextChange(after now: Date) -> Date? {
        invited.compactMap { person in
            guard case .sent(let at) = person.status else { return nil }
            return at.addingTimeInterval((minutesGone(since: at, now: now) + 1) * 60)
        }.min()
    }

    private static func yesID(_ person: Pal) -> String { "request-\(person.id)-yes" }
    private static func noID(_ person: Pal) -> String { "request-\(person.id)-no" }
    private static func moreID(_ person: Pal) -> String { "pal-\(person.id)-more" }
    private static func takeBackID(_ person: InvitedPerson) -> String { "invited-\(person.id)-back" }
    private static func hideID(_ person: Suggestion) -> String { "suggestion-\(person.id)-hide" }
    private static func duo(_ pal: Pal) -> String { "You and \(pal.name) are a duo 🙌" }
    private static let unknownInvite = "invite_not_found"
    private static let unclear = "Can't tell who's here right now. Try again in a moment."
    private static let dead = "This invite has gone down the drain"
    private static func askID(_ person: Suggestion) -> String { "suggestion-\(person.id)-ask" }
}

extension PalList {
    /// Made-up pals, for while nobody is signed in.
    init(given: Value, now: Date) {
        // The host sends the time zone's name, and Swift has no zone tables here, so days turn over in UTC for now.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        func invited(_ code: String, _ name: String, _ status: InvitedPerson.Status, _ minutes: Double) -> InvitedPerson {
            InvitedPerson(id: code, name: name, status: status, invite: Invite(code: code, at: now.addingTimeInterval(-minutes * 60)))
        }
        self.init(requests: [MadeUpPals.noa, MadeUpPals.kim],
                  pals: [MadeUpPals.felix, MadeUpPals.maya],
                  invited: [invited("seat4sam", "Sam", .sent(now.addingTimeInterval(-3 * 60)), 3), invited("seat4ivy", "Ivy", .opened, 60)],
                  suggestions: [MadeUpPals.lee],
                  code: MadeUpPals.code,
                  calendar: calendar)
    }
}
