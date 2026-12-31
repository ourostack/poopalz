import Foundation
import PoopalzRules
import Testing
@testable import PoopalzPages

@Suite struct PalListTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let noa = Pal(id: "noa", name: "Noa", handle: "noa")

    @Test func whoWantsInComesFirstThenYourPals() {
        #expect(words(PalList(given: .nothing, now: now)) == [
            "My Pals", "2 people want in", "Noa", "@noaconstrictor", "Be pals", "Not now", "Kim", "@kimpossible", "Be pals", "Not now",
            "Your pals (2)", "Felix 🔥 4", "@felixcited", "Maya", "@mayapapaya · Best 🔥 9 · Muted", "Your code: pal42",
            "Who you've invited", "Sam", "Invite sent 3 minutes ago", "Ivy", "Opened your invite",
            "You might know", "Lee", "@leewhiz · pals with Felix", "Add",
        ])
    }

    @Test func aScreenReaderHearsWhoEachButtonIsFor() {
        func names(_ node: Node) -> [Prop] { [node.props["@label"]].compactMap(\.self) + node.children.flatMap(names) }
        #expect(names(PalList(given: .nothing, now: now).page(now: now)) == ["Be pals with Noa", "Not now, Noa", "Be pals with Kim", "Not now, Kim", "Add Lee"])
    }

    @Test func aYesMakesAPalAndANoIsQuiet() {
        var yes = holding(requests: [noa]), no = yes
        press("request-noa-yes", &yes)
        #expect(words(yes) == ["My Pals", "Your pals (1)", "Noa", "@noa", "Your code: pal42"])
        press("request-noa-no", &no)
        #expect(words(no) == ["My Pals", "Pooping is better with pals", "Your code: pal42"])
    }

    /// The server lists pals by name whatever its case, then by handle.
    @Test(arguments: [("Ada", "ada", 0), ("gus", "gus", 2), ("Felix", "aaron", 0), ("Felix", "zed", 1), ("Zoe", "zoe", 3)])
    func aNewPalGoesWhereTheServerPutsThem(name: String, handle: String, place: Int) {
        let pals = [("Felix", "felix"), ("Greta", "greta"), ("Maya", "maya")].map { Pal(id: $0.1, name: $0.0, handle: $0.1) }
        var page = holding(requests: [noa, Pal(id: "new", name: name, handle: handle)], pals: pals)
        press("request-new-yes", &page)
        #expect(page.pals.firstIndex { $0.id == "new" } == place && page.pals.filter { $0.id != "new" }.map(\.id) == pals.map(\.id))
        #expect(page.requests == [noa])
    }

    @Test func whoYouAskGoesBetweenOpenInvitesAndWhoSaidYes() {
        func person(_ id: String, _ status: InvitedPerson.Status) -> InvitedPerson { InvitedPerson(id: id, name: id, status: status) }
        var page = holding(invited: [person("open", .opened), person("here", .here), person("@old", .here), person("kim", .pals)],
                           suggestions: ["lee", "max", "ana"].map { Suggestion(id: $0, name: $0, handle: $0, via: "Felix") })
        press("suggestion-lee-ask", &page)
        press("suggestion-max-ask", &page)
        #expect(page.invited.map(\.id) == ["open", "here", "@max", "@lee", "@old", "kim"] && page.suggestions.map(\.id) == ["ana"])
    }

    @Test func someoneYouAskIsWaitedFor() {
        var page = holding(suggestions: [Suggestion(id: "lee", name: "Lee", handle: "leewhiz", via: "Felix")])
        press("suggestion-lee-ask", &page)
        press("suggestion-lee-ask", &page)
        #expect(words(page) == ["My Pals", "Pooping is better with pals", "Your code: pal42", "Who you've invited", "Lee", "On Poopalz, hasn't said yes yet"])
    }

    /// Your best shows only when it says more than the streak beside your pal's name.
    @Test(arguments: [(0, 1, "@noa"), (0, 2, "@noa · Best 🔥 2"), (3, 3, "@noa"), (3, 5, "@noa · Best 🔥 5")])
    func theBestStreak(streak: Int, best: Int, about: String) {
        #expect(words(holding(pals: [Pal(id: "noa", name: "Noa", handle: "noa", streak: streak, best: best)])).contains(about))
    }

    @Test func onlyASentInviteSaysWhenAndMovesOn() {
        var page = holding(invited: [InvitedPerson(id: "a", name: "Sam", status: .pals)])
        #expect(words(page).last == "Said yes. You're pals 🙌" && page.nextChange(after: now) == nil)
        page.invited = [InvitedPerson(id: "a", name: "Sam", status: .sent(now.addingTimeInterval(-90)))]
        #expect(words(page).last == "Invite sent 1 minute ago" && page.nextChange(after: now) == now.addingTimeInterval(30))
    }

    private func holding(requests: [Pal] = [], pals: [Pal] = [], invited: [InvitedPerson] = [], suggestions: [Suggestion] = []) -> PalList {
        PalList(requests: requests, pals: pals, invited: invited, suggestions: suggestions, code: "pal42", calendar: Calendar(identifier: .gregorian))
    }

    private func press(_ id: String, _ page: inout PalList) { _ = page.hear(Event(id: id, name: "press"), now: now) }

    private func words(_ page: PalList) -> [String] {
        func said(_ node: Node) -> [String] {
            [node.props["text"], node.props["label"]].compactMap { if case .text(let words) = $0 { words } else { nil } } + node.children.flatMap(said)
        }
        return said(page.page(now: now))
    }
}
