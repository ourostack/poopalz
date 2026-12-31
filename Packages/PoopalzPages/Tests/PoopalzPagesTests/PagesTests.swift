import Foundation
import Testing
@testable import PoopalzPages

@Suite struct PagesTests {
    /// Each page draws with ids of its own, and asks to be woken only later.
    @Test(arguments: Pages.names) func aPageDraws(name: String) throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let page = try #require(Pages.open(name, now: now))
        func ids(_ node: Node) -> [String] { [node.id] + node.children.flatMap(ids) }
        let all = ids(page.page(now: now))
        #expect(Set(all).count == all.count)
        if let next = page.nextChange(after: now) { #expect(next > now) }
    }

    @Test func aLinkOpensAPageWheneverItComes() throws {
        #expect(try drawn(start(at: "https://app.poopalz.com/signin")) == ["signin"])
        #expect(try drawn(start(), later("poopalz-pages://open/signin"), wake) == ["toilet", "signin", "signin"])
        #expect(try drawn(start(at: "https://app.poopalz.com/nowhere")) == ["toilet"])
        #expect(try drawn(start(), #"{"type":"device","now":0,"change":"textScale","value":1.5}"#) == ["toilet", "toilet"])
    }

    @Test(arguments: ["https://app.poopalz.com/signin", "https://app.poopalz.com/nowhere", "https://app.poopalz.com/"])
    func aLinkInTheMiddleOfSigningInKeepsWhatYouTyped(link: String) throws {
        var brain = Brain()
        func page(_ message: String) throws -> String { String(decoding: try brain.reply(to: Data(message.utf8)), as: UTF8.self) }
        _ = try page(start(at: "https://app.poopalz.com/signin"))
        #expect(try page(#"{"type":"event","now":0,"event":"change","id":"signin-address","value":{"text":"sam@example.com","edit":1}}"#).contains("sam@example.com"))
        #expect(try page(later(link)).contains("sam@example.com"))
    }

    @Test func aSheetGoesInThePageItIsOver() {
        let sheet = Node("Screen.Sheet", "sheet"), page = Node("Screen.Page", "page", [:], [Node("Text", "words")])
        #expect(page.holding([sheet]).children.map(\.id) == ["words", "sheet"])
        #expect(page.holding([]) == page)
        let tabs = Node("Screen.TabView", "tabs", [:], [Node("Screen.Tab", "feed"), Node("Screen.Tab", "me", [:], [page]), Node("Screen.Tab", "pals")])
        let over = tabs.holding([sheet])
        #expect(over.children.map(\.id) == ["feed", "me", "pals"])
        #expect(over.children[1].children[0].children.map(\.id) == ["words", "sheet"])
    }

    private let wake = #"{"type":"wake","now":0}"#
    private func start(at link: String? = nil) -> String { #"{"type":"start","now":0\#(link.map { #","link":"\#($0)""# } ?? "")}"# }
    private func later(_ link: String) -> String { #"{"type":"device","now":0,"change":"link","value":"\#(link)"}"# }

    private func drawn(_ messages: String...) throws -> [String] {
        struct Reply: Decodable { struct Tree: Decodable { var id: String }; var tree: Tree }
        var brain = Brain()
        return try messages.map { try JSONDecoder().decode(Reply.self, from: brain.reply(to: Data($0.utf8))).tree.id }
    }
}
