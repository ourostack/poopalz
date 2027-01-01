#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import PoopalzRules

/// Pals: who wants to be one, who is, who you've asked and who you might know.
///
/// `/pals?invite=CODE` is a pal's invite, which asks before it adds them.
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
    /// Whose invite you opened, until you answer.
    private var inviter: Pal?
    private var inviteIsDead = false
    /// What just happened, until the next thing does.
    private var news: String?
    private var say: String?
    private var go: Go?

    init(requests: [Pal], pals: [Pal], invited: [InvitedPerson], suggestions: [Suggestion], code: String, calendar: Calendar) {
        (self.requests, self.pals, self.invited, self.suggestions, self.code, self.calendar) = (requests, pals, invited, suggestions, code, calendar)
    }

    func page(now: Date) -> Node {
        Node("Stack", "pals", ["gap": "large"], [
            Node("Heading", "pals-title", ["text": "My Pals", "level": 1]),
            news.map { Node("Alert", "pals-news", ["title": .text($0), "tone": "success"]) },
            inviteIsDead ? Node("Stack", "pals-dead", ["gap": "small"], [
                Node("Alert", "pals-dead-note", ["title": .text(Self.dead), "text": "The link is old or was changed. Ask your pal to send you a fresh one from the app.", "tone": "warning"]),
                Node("Screen.Button", "pals-dead-close", ["label": "Got it", "variant": "plain"]),
            ]) : nil,
            inviter.map { from in
                Node("Card", "pals-inviter", [:], [
                    Node("Heading", "pals-inviter-title", ["text": "Add a pal?", "level": 2]),
                    Node("Text", "pals-inviter-words", ["text": .text("\(from.name)\(from.handle.map { " (@\($0))" } ?? "") sent you their link. You'll each know when the other one goes.")]),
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
            pals.isEmpty
                ? Node("Heading", "pals-alone", ["text": "Pooping is better with pals", "level": 2])
                : section("yours", "Your pals (\(pals.count))", pals.map(row)),
            Node("Screen.Button", "pals-add", ["label": "Add a pal", "variant": "soft", "size": "lg"]),
            Node("Stack", "pals-link", ["gap": "small"], [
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
            Node("Stack", "pals-findable", ["gap": "small"], [
                Node("Heading", "pals-findable-title", ["text": "Let pals find me", "level": 2]),
                Node("Text", "pals-findable-words", ["text": "People who have your number or email, and your pals' pals, can find you here and see your name and handle. Never your gut log.", "tone": "muted"]),
                // In a row of its own, because the web stretches it across the page otherwise.
                Node("Stack", "pals-findable-now", ["direction": "horizontal", "gap": "small"], [
                    Node("Badge", "pals-findable-is", ["text": isFindable ? "On" : "Off", "tone": isFindable ? "success" : "neutral"]),
                ]),
                Node("Screen.Button", "pals-findable-turn", ["label": isFindable ? "Turn off" : "Turn on", "@label": isFindable ? "Turn off finding me" : "Turn on finding me", "variant": "soft"]),
            ]),
        ].compactMap(\.self))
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
        case "press": press(event.id, now: now)
        case "shown": if let link = event.value["invite"]?.text { opened(InviteLink.code(fromInput: link)) }
        case "returned": came(back: event.value, from: event.id, now: now)
        default: break
        }
        return nil
    }

    private mutating func press(_ id: String, now: Date) {
        news = nil
        switch id {
        case "pals-add": go = .open("addpal", given: .fields(["code": .text(code)]))
        case "pals-newlink": go = .open("newlink")
        case "pals-dead-close": inviteIsDead = false
        case "pals-inviter-no": inviter = nil
        case "pals-inviter-yes":
            guard let pal = inviter else { return }
            inviter = nil
            join(pal, now: now)
            tell("\(pal.name) is your pal now 🙌")
        case "pals-findable-turn":
            isFindable.toggle()
            say = isFindable ? "Pals can find you" : "Pals can't find you"
        default: pressRow(id, now: now)
        }
    }

    private mutating func pressRow(_ id: String, now: Date) {
        if let person = requests.first(where: { [Self.yesID($0), Self.noID($0)].contains(id) }) {
            guard id == Self.yesID(person) else { return requests.removeAll { $0.id == person.id } }
            join(person, now: now)
            tell(Self.duo(person))
        } else if let person = (requests + pals).first(where: { Self.moreID($0) == id }) {
            go = .open("palmore", given: person.value(["isPal": .flag(pals.contains { $0.id == person.id })]))
        } else if let person = suggestions.first(where: { Self.askID($0) == id }) {
            ask(person.name, person.handle)
            tell("Asked! You'll be pals when \(person.name) says yes.")
        } else if let person = suggestions.first(where: { Self.hideID($0) == id }) {
            suggestions.removeAll { $0.id == person.id }
        } else if let person = invited.first(where: { Self.takeBackID($0) == id }) {
            invited.removeAll { $0.id == person.id }
        }
    }

    /// An invite's link. Nothing could have a code that isn't one.
    private mutating func opened(_ invite: String?) {
        guard invite != code else { return }
        inviter = invite.flatMap { MadeUpPals.byCode[$0] }
        inviteIsDead = inviter == nil
        (news, say) = (nil, inviteIsDead ? Self.dead : nil)
    }

    private mutating func came(back said: Value, from page: String, now: Date) {
        switch page {
        case "addpal":
            guard let pal = Pal(said), let handle = pal.handle else { return }
            // They're pals at once when it was a code, or when they had asked you.
            if said["isCode"]?.flag == true || (requests + pals).contains(where: { $0.id == pal.id }) {
                join(pal, now: now)
                tell("\(pal.name) is your pal now 🙌")
            } else {
                ask(pal.name, handle)
                tell("Asked! You'll be pals when they say yes.")
            }
        case "newlink" where said["isNew"]?.flag == true:
            code = "new\(code)"
            tell("New link, who dis")
        case "palmore":
            guard let did = said["did"]?.text.flatMap(PalMore.Act.init(rawValue:)), let person = (requests + pals).first(where: { $0.id == said["id"]?.text }) else { return }
            switch did {
            case .mute, .unmute:
                guard let place = pals.firstIndex(where: { $0.id == person.id }) else { return }
                pals[place].muted = did == .mute
                tell(did == .mute ? "Shh. No more pings from \(person.name)." : "\(person.name) can ping you again")
            case .remove, .block, .report:
                pals.removeAll { $0.id == person.id }
                requests.removeAll { $0.id == person.id }
                tell(did == .report ? "Thanks. We'll take a look." : "\(person.name) is gone")
            }
        default: break
        }
    }

    private mutating func join(_ person: Pal, now: Date) {
        requests.removeAll { $0.id == person.id }
        suggestions.removeAll { $0.id == person.id }
        invited.removeAll { $0.id == "@\(person.handle ?? person.id)" }
        guard !pals.contains(where: { $0.id == person.id }) else { return }
        pals.append(Pal(id: person.id, name: person.name, handle: person.handle, since: now))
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

    private mutating func tell(_ words: String) { (news, say) = (words, words) }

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
    private static let dead = "This invite has gone down the drain"
    private static func askID(_ person: Suggestion) -> String { "suggestion-\(person.id)-ask" }
}

extension PalList {
    /// Made-up pals, until pages read the real ones.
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
