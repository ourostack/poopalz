import Foundation
import PoopalzRules
import Testing
@testable import PoopalzPages

@Suite struct PalListTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let noa = Pal(id: "noa", name: "Noa", handle: "noa")

    @Test func whoWantsInComesFirstThenYourPals() {
        #expect(words(PalList(given: .nothing, now: now)) == [
            "My Pals", "2 people want in", "Noa", "@noaconstrictor", "Be pals", "Not now", "More", "Kim", "@kimpossible", "Be pals", "Not now", "More",
            "Your pals (2)", "Felix 🔥 4", "@felixcited", "More", "Maya", "@mayapapaya · Best 🔥 9 · Muted", "More",
        ] + yourCode + [
            "Who you've invited", "Sam", "Invite sent 3 minutes ago", "Take it back", "Ivy", "Opened your invite", "Take it back",
            "You might know", "Lee", "@leewhiz · pals with Felix", "Add", "Hide",
        ] + findable)
    }

    @Test func aScreenReaderHearsWhoEachButtonIsFor() {
        func names(_ node: Node) -> [Prop] { [node.props["@label"]].compactMap(\.self) + node.children.flatMap(names) }
        #expect(names(PalList(given: .nothing, now: now).page(now: now)) == [
            "Be pals with Noa", "Not now, Noa", "More about Noa", "Be pals with Kim", "Not now, Kim", "More about Kim", "More about Felix", "More about Maya",
            "Take it back from Sam", "Take it back from Ivy", "Add Lee", "Hide Lee", "Turn off finding me",
        ])
    }

    @Test func aYesMakesAPalAndANoIsQuiet() {
        var yes = holding(requests: [noa]), no = yes
        press("request-noa-yes", &yes)
        #expect(words(yes) == ["My Pals", "You and Noa are a duo 🙌", "Your pals (1)", "Noa", "@noa", "More"] + yourCode + findable)
        #expect(yes.takeSay() == "You and Noa are a duo 🙌" && yes.takeSay() == nil)
        press("request-noa-no", &no)
        #expect(words(no) == ["My Pals", "Pooping is better with pals"] + yourCode + findable && no.takeSay() == nil)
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
        #expect(words(page) == ["My Pals", "Pooping is better with pals"] + yourCode + ["Who you've invited", "Lee", "On Poopalz, hasn't said yes yet"] + findable)
    }

    /// Your best shows only when it says more than the streak beside your pal's name.
    @Test(arguments: [(0, 1, "@noa"), (0, 2, "@noa · Best 🔥 2"), (3, 3, "@noa"), (3, 5, "@noa · Best 🔥 5")])
    func theBestStreak(streak: Int, best: Int, about: String) {
        #expect(words(holding(pals: [Pal(id: "noa", name: "Noa", handle: "noa", streak: streak, best: best)])).contains(about))
    }

    @Test func onlyASentInviteSaysWhenAndMovesOn() {
        var page = holding(invited: [InvitedPerson(id: "a", name: "Sam", status: .pals)])
        #expect(words(page).contains("Said yes. You're pals 🙌") && page.nextChange(after: now) == nil)
        page.invited = [InvitedPerson(id: "a", name: "Sam", status: .sent(now.addingTimeInterval(-90)))]
        #expect(words(page).contains("Invite sent 1 minute ago") && page.nextChange(after: now) == now.addingTimeInterval(30))
    }

    @Test(arguments: [("mute", "Shh. No more pings from Felix.", ["felix", "maya"]), ("remove", "Felix is gone", ["maya"]),
                      ("block", "Felix is gone", ["maya"]), ("report", "Thanks. We'll take a look.", ["maya"])])
    func whatYouChoseAboutAPalHappens(did: String, says: String, left: [String]) {
        var page = PalList(given: .nothing, now: now)
        press("pal-felix-more", &page)
        guard case .open("palmore", let given)? = page.takeGo() else { return #expect(Bool(false), "didn't open") }
        var more = PalMore(given: given, now: now)
        _ = more.hear(Event(id: "pal-more-\(did)", name: "press"), now: now)
        if did != "mute" {
            #expect(more.takeGo() == nil && more.asking?.rawValue == did)
            _ = more.hear(Event(id: "pal-more-yes", name: "press"), now: now)
        }
        guard case .back(let said)? = more.takeGo() else { return #expect(Bool(false), "didn't go back") }
        returned("palmore", said, &page)
        #expect(page.pals.map(\.id) == left && page.takeSay() == says && words(page).contains(says))
        #expect(page.pals.first?.muted == true)
    }

    @Test func nothingHappensToAPalUntilYouSayYes() {
        var more = PalMore(given: MadeUpPals.maya.value(["isPal": .flag(true)]), now: now)
        #expect(said(more.page(now: now)) == ["Maya", "@mayapapaya", "Unmute", "Remove", "Block", "Report", "Back"])
        _ = more.hear(Event(id: "pal-more-yes", name: "press"), now: now)
        _ = more.hear(Event(id: "pal-more-block", name: "press"), now: now)
        _ = more.hear(Event(id: "pal-more-no", name: "press"), now: now)
        #expect(more.takeGo() == nil && said(more.page(now: now)).first == "Maya")
    }

    @Test func someoneWhoOnlyAskedCanBeBlockedOrReported() {
        var page = holding(requests: [noa])
        press("pal-noa-more", &page)
        guard case .open("palmore", let given)? = page.takeGo() else { return #expect(Bool(false), "didn't open") }
        #expect(said(PalMore(given: given, now: now).page(now: now)) == ["Noa", "@noa", "Block", "Report", "Back"])
        returned("palmore", .fields(["id": "noa", "did": "block"]), &page)
        #expect(page.requests.isEmpty)
    }

    /// A code or their own ask makes you pals at once. A handle asks them.
    @Test(arguments: [("zoe4you", "Zoe is your pal now 🙌", "zoe"), (" https://poopalz.com/p/ZOE4YOU ", "Zoe is your pal now 🙌", "zoe"),
                      ("@noaconstrictor", "Noa is your pal now 🙌", "noa"), ("GusTotal", "Asked! You'll be pals when they say yes.", nil)])
    func aPalYouTypeIn(typed: String, says: String, pal: String?) {
        var page = PalList(given: .nothing, now: now), add = AddPal(given: .nothing, now: now)
        type(typed, 1, &add)
        _ = add.hear(Event(id: "addpal-add", name: "press"), now: now)
        guard case .back(let said)? = add.takeGo() else { return #expect(Bool(false), "didn't go back") }
        returned("addpal", said, &page)
        #expect(page.takeSay() == says)
        #expect(page.pals.contains { $0.id == pal } == (pal != nil) && page.invited.contains { $0.id == "@gustotal" } == (pal == nil))
    }

    @Test(arguments: [("@nobody", "Nobody has that handle."), ("nobody", "Nobody has that handle."), ("poopalz.com/p/gone", "No pal has that invite code."),
                      ("example.com/p/zoe4you", "That doesn't look like a pal code."), ("pal42", "You can't be your own pal (we checked)."), ("@Poopcorn", "You can't be your own pal (we checked).")])
    func aPalNobodyKnowsIsSaidInTheField(typed: String, error: String) {
        var add = AddPal(given: .nothing, now: now)
        type(typed, 1, &add)
        _ = add.hear(Event(id: "addpal-who", name: "submit"), now: now)
        #expect(add.takeGo() == nil && fieldError(add) == .text(error) && add.takeSay() == error && add.takeFocus() == "addpal-who")
        type("@", 2, &add)
        #expect(fieldError(add) == nil)
    }

    @Test func anInviteAsksBeforeItAddsThem() {
        var page = PalList(given: .nothing, now: now)
        open("zoe4you", &page)
        #expect(words(page).contains("Zoe (@zoeology) sent you their link. You'll each know when the other one goes.") && page.pals.count == 2)
        press("pals-inviter-yes", &page)
        #expect(page.pals.map(\.id) == ["felix", "maya", "zoe"] && page.takeSay() == "Zoe is your pal now 🙌")
        open("pal42", &page)
        #expect(!words(page).contains("Add a pal?") && !words(page).contains("This invite has gone down the drain"))
        open("gone", &page)
        #expect(words(page).contains("This invite has gone down the drain"))
        press("pals-dead-close", &page)
        #expect(!words(page).contains("This invite has gone down the drain"))
    }

    @Test func aNewLinkTakesTheOldOnesPlaceOnlyAfterAYes() {
        var page = holding()
        returned("newlink", .nothing, &page)
        #expect(page.code == "pal42")
        returned("newlink", .fields(["isNew": .flag(true)]), &page)
        #expect(page.code != "pal42" && page.takeSay() == "New link, who dis")
    }

    @Test func anInviteIsTakenBackAndSomeoneYouMightKnowIsHidden() {
        var page = PalList(given: .nothing, now: now)
        press("invited-seat4sam-back", &page)
        press("suggestion-lee-hide", &page)
        press("pals-findable-turn", &page)
        #expect(page.invited.map(\.id) == ["seat4ivy"] && page.suggestions.isEmpty && words(page).suffix(2) == ["Off", "Turn on"])
    }

    private let yourCode = ["Add a pal", "Your code: pal42", "Get a new link"]
    private let findable = ["Let pals find me", "People who have your number or email, and your pals' pals, can find you here and see your name and handle. Never your gut log.", "On", "Turn off"]

    private func returned(_ from: String, _ said: Value, _ page: inout PalList) { _ = page.hear(Event(id: from, name: "returned", value: said), now: now) }
    /// The page waits for the phone to say that nobody is signed in.
    private func open(_ invite: String, _ page: inout PalList) {
        var job = page.hear(Event(id: "pals", name: "shown", value: .fields(["invite": .text(invite)])), now: now)
        while let asked = job { job = page.answer(asked.id, .failed("missing"), now: now) }
    }
    private func type(_ text: String, _ edit: Double, _ page: inout AddPal) {
        _ = page.hear(Event(id: "addpal-who", name: "change", value: .fields(["text": .text(text), "edit": .number(edit)])), now: now)
    }
    private func fieldError(_ page: AddPal) -> Prop? { page.page(now: now).children.first { $0.id == "addpal-who" }?.props["error"] }

    private func holding(requests: [Pal] = [], pals: [Pal] = [], invited: [InvitedPerson] = [], suggestions: [Suggestion] = []) -> PalList {
        PalList(requests: requests, pals: pals, invited: invited, suggestions: suggestions, code: "pal42", calendar: Calendar(identifier: .gregorian))
    }

    private func press(_ id: String, _ page: inout PalList) { _ = page.hear(Event(id: id, name: "press"), now: now) }

    private func words(_ page: PalList) -> [String] { said(page.page(now: now)) }

    private func said(_ node: Node) -> [String] {
        [node.props["title"], node.props["text"], node.props["label"]].compactMap { if case .text(let words) = $0 { words } else { nil } } + node.children.flatMap(said)
    }
}
