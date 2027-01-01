import Foundation
import PoopalzRules
import Testing
@testable import PoopalzPages

@Suite struct MeTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func theLogSaysWhatTheAppSaysAboutIt() {
        let words = words(Me(given: .nothing, now: now))
        for said in ["💩 16", "🔥 5", "See all 16 drops", "5 drops this week, about your usual.", "Mostly on the loose side this week, where you're usually in the comfy middle.",
                     "This week: 0 hard, 1 middle, 4 loose", "Your usual: 0 hard, 11 middle, 0 loose",
                     "You noted blood recently.", "Source: NIDDK: symptoms and causes of GI bleeding",
                     "Things have been on the loose side for more than a few days, which isn't your usual.", "Source: American Cancer Society: signs of colorectal cancer",
                     "🎩 Hat Trick", "🔮 Called It"] {
            #expect(words.contains(said), "no “\(said)”")
        }
    }

    @Test func withNothingDroppedItOnlySaysHowToStart() {
        var page = Me(given: .nothing, now: now)
        _ = page.hear(Event(id: "me", name: "shown", value: .fields(["show": "empty"])), now: now)
        let words = words(page)
        #expect(words.contains("💩 0") && words.contains("🔥 0") && words.contains { $0.hasPrefix("Drop your first one") })
        for gone in ["Your 2026", "Worth getting checked", "Badges"] { #expect(!words.contains(gone)) }
        #expect(!words.contains { $0.hasPrefix("See ") })
        #expect(find("me-export", in: page.page(now: now))?.props["disabled"] == .flag(true))
        _ = press(&page, "me-export")
        #expect(page.takeGo() == nil)
    }

    @Test func exportGetsThisLogAndName() throws {
        var page = Me(given: .nothing, now: now)
        _ = press(&page, "me-export")
        guard case .open("export", let given)? = page.takeGo() else { Issue.record("it stayed"); return }
        #expect(given["name"] == "Sam")
        #expect(words(Export(given: given, now: now).page(now: now)).contains { $0.hasPrefix("16 drops, ") })
    }

    @Test func yourLogGetsThisLog() throws {
        var page = Me(given: .nothing, now: now)
        _ = press(&page, "me-log")
        guard case .open("log", let given)? = page.takeGo() else { Issue.record("it stayed"); return }
        #expect(LogBook(given: given, now: now).log?.count == 16)
    }

    @Test(arguments: [("neverAsked", true), ("off", true), ("noBanners", false), ("inSummary", false), ("shows", false)])
    func itOffersPingsOnlyWhileTheyreOff(dropDown: String, offers: Bool) {
        var page = Me(given: .nothing, now: now)
        // Settings may have turned them on.
        let look = page.hear(Event(id: "settings", name: "returned"), now: now)
        #expect(!words(page).contains("Turn on pings"))
        _ = page.answer(look?.id ?? "", .value(.fields(["dropDown": .text(dropDown)]), bytes: []), now: now)
        #expect(words(page).contains("Turn on pings") == offers)
    }

    @Test(arguments: [("x", "At least 3 characters."), ("two words", "Letters, numbers, - and _ only."), ("-sam", "Start and end with a letter or number."),
                      ("samsamsamsamsamsamsam", "20 characters at most.")])
    func aBadHandleSaysWhyAfterAPauseAndCantBeSaved(handle: String, why: String) {
        var page = EditProfile(given: .nothing, now: now)
        type(&page, "editprofile-handle", handle)
        #expect(find("editprofile-handle", in: page.page(now: now))?.props["error"] == nil)
        let later = page.nextChange(after: now)
        #expect(later == now.addingTimeInterval(0.7))
        #expect(find("editprofile-handle", in: page.page(now: later ?? now))?.props["error"] == .text(why))
        #expect(page.nextChange(after: later ?? now) == nil)
        _ = press(&page, "editprofile-save")
        #expect(page.takeGo() == nil)
    }

    @Test func aNameHasToFit() {
        var page = EditProfile(given: .nothing, now: now)
        type(&page, "editprofile-name", String(repeating: "a", count: 25))
        #expect(find("editprofile-name", in: page.page(now: now))?.props["error"] == "Keep it to 24 characters.")
        type(&page, "editprofile-name", " \u{200B}", edit: 2)
        #expect(find("editprofile-save", in: page.page(now: now))?.props["disabled"] == .flag(true))
        type(&page, "editprofile-name", " \(String(repeating: "a", count: 24)) ", edit: 3)
        #expect(find("editprofile-save", in: page.page(now: now))?.props["disabled"] == .flag(false))
    }

    @Test func returnGoesFromTheNameToTheHandleAndThenSaves() {
        var page = EditProfile(given: .nothing, now: now)
        _ = page.hear(Event(id: "editprofile-name", name: "submit"), now: now)
        #expect(page.takeGo() == nil)
        #expect(page.takeFocus() == "editprofile-handle")
        _ = page.hear(Event(id: "editprofile-handle", name: "submit"), now: now)
        #expect(page.takeGo() != nil)
    }

    /// Through the brain, because what Edit profile goes back saying reaches Me through the tabs.
    @Test func whatIsSavedIsOnMe() throws {
        var brain = Brain()
        func reply(_ message: String) throws -> String {
            String(decoding: try brain.reply(to: Data(#"{"now":1800000000000,\#(message)}"#.utf8)), as: UTF8.self)
        }
        func press(_ id: String) throws -> String { try reply(#""type":"event","id":"\#(id)","event":"press""#) }
        func type(_ id: String, _ text: String) throws { _ = try reply(#""type":"event","id":"\#(id)","event":"change","value":{"text":"\#(text)","edit":1}"#) }
        _ = try reply(#""type":"start","link":"poopalz-pages://open/me""#)
        #expect(try press("me-edit").contains("Your profile"))
        try type("editprofile-name", "Nobody")
        let same = try press("back")
        #expect(same.contains("@turd_ferguson") && !same.contains("Nobody"))
        _ = try press("me-edit")
        try type("editprofile-name", " Robin ")
        try type("editprofile-handle", " @Robin_P ")
        let saved = try press("editprofile-save")
        #expect(saved.contains(#""Robin""#) && saved.contains(#""@robin_p""#))
    }

    private func press(_ page: inout some Page, _ id: String) -> Job? { page.hear(Event(id: id, name: "press"), now: now) }
    private func type(_ page: inout some Page, _ id: String, _ text: String, edit: Int = 1) {
        _ = page.hear(Event(id: id, name: "change", value: .fields(["text": .text(text), "edit": .number(Double(edit))])), now: now)
    }

    private func words(_ page: Me) -> [String] { words(page.page(now: now)) }
    private func words(_ node: Node) -> [String] {
        ["text", "label"].compactMap { if case .text(let words)? = node.props[$0] { words } else { nil } } + node.children.flatMap(words)
    }
    private func find(_ id: String, in node: Node) -> Node? {
        node.id == id ? node : node.children.lazy.compactMap { find(id, in: $0) }.first
    }
}
