#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import PoopalzRules

/// Pals: who wants to be one, who is, who you've asked and who you might know.
struct PalList: Page {
    var requests: [Pal]
    var pals: [Pal]
    var invited: [InvitedPerson]
    var suggestions: [Suggestion]
    /// Yours, for a pal to type in.
    var code: String
    /// Days, weeks and months turn over by this one.
    var calendar: Calendar

    func page(now: Date) -> Node {
        Node("Stack", "pals", ["gap": "large"], [
            Node("Heading", "pals-title", ["text": "My Pals", "level": 1]),
            section("requests", requests.count == 1 ? "Someone wants in" : "\(requests.count) people want in", requests.map { person in
                row("request-\(person.id)", person.name, person.handle.map { "@\($0)" }, [
                    Node("Screen.Button", Self.yesID(person), ["label": "Be pals", "@label": .text("Be pals with \(person.name)"), "variant": "soft"]),
                    Node("Screen.Button", Self.noID(person), ["label": "Not now", "@label": .text("Not now, \(person.name)"), "variant": "plain"]),
                ])
            }),
            pals.isEmpty
                ? Node("Heading", "pals-alone", ["text": "Pooping is better with pals", "level": 2])
                : section("yours", "Your pals (\(pals.count))", pals.map(row)),
            Node("Text", "pals-code", ["text": .text("Your code: \(code)"), "tone": "muted"]),
            section("invited", "Who you've invited", invited.map { row("invited-\($0.id)", $0.name, words($0.status, now: now)) }),
            section("suggestions", "You might know", suggestions.map { person in
                row("suggestion-\(person.id)", person.name, "@\(person.handle) · pals with \(person.via)", [
                    Node("Screen.Button", Self.askID(person), ["label": "Add", "@label": .text("Add \(person.name)"), "variant": "soft"]),
                ])
            }),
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
        return row("pal-\(pal.id)", pal.name + (streak > 0 ? " 🔥 \(streak)" : ""), about.compactMap(\.self).joined(separator: " · "))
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

    mutating func hear(_ event: Event, now: Date) -> Job? {
        guard event.name == "press" else { return nil }
        if let person = requests.first(where: { [Self.yesID($0), Self.noID($0)].contains(event.id) }) {
            requests.removeAll { $0.id == person.id }
            guard event.id == Self.yesID(person) else { return nil }
            pals.append(Pal(id: person.id, name: person.name, handle: person.handle, since: now))
            // The order the server lists them in.
            pals.sort { ($0.name.lowercased(), $0.handle ?? "") < ($1.name.lowercased(), $1.handle ?? "") }
        } else if let person = suggestions.first(where: { Self.askID($0) == event.id }) {
            suggestions.removeAll { $0.id == person.id }
            // Under the invites still out, over the people you asked before and the ones who said yes.
            let place = invited.firstIndex { $0.id.hasPrefix("@") || $0.status == .pals } ?? invited.endIndex
            invited.insert(InvitedPerson(id: "@\(person.handle)", name: person.name, status: .here), at: place)
        }
        return nil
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
    private static func askID(_ person: Suggestion) -> String { "suggestion-\(person.id)-ask" }
}

extension PalList {
    /// Made-up pals, until pages read the real ones.
    init(given: Value, now: Date) {
        // The host sends the time zone's name, and Swift has no zone tables here, so days turn over in UTC for now.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        var maya = Pal(id: "maya", name: "Maya", handle: "mayapapaya", best: 9)
        maya.muted = true
        self.init(requests: [Pal(id: "noa", name: "Noa", handle: "noaconstrictor"), Pal(id: "kim", name: "Kim", handle: "kimpossible")],
                  pals: [Pal(id: "felix", name: "Felix", handle: "felixcited", streak: 4, best: 4), maya],
                  invited: [InvitedPerson(id: "seat4sam", name: "Sam", status: .sent(now.addingTimeInterval(-3 * 60))),
                            InvitedPerson(id: "seat4ivy", name: "Ivy", status: .opened)],
                  suggestions: [Suggestion(id: "lee", name: "Lee", handle: "leewhiz", via: "Felix")],
                  code: "pal42",
                  calendar: calendar)
    }
}
