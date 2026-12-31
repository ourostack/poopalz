import Foundation
import Testing
@testable import PoopalzPages

@Suite struct PagesTests {
    /// Each page draws with ids of its own, and asks to be woken only later.
    @Test(arguments: Pages.names) func aPageDraws(name: String) {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let page = Pages.open(name, now: now)
        func ids(_ node: Node) -> [String] { [node.id] + node.children.flatMap(ids) }
        let all = ids(page.page(now: now))
        #expect(Set(all).count == all.count)
        if let next = page.nextChange(after: now) { #expect(next > now) }
    }

    @Test func aLinkOpensAPageWheneverItComes() throws {
        #expect(try drawn(#"{"type":"start","now":0,"link":"https://app.poopalz.com/signin"}"#) == ["signin"])
        let later = #"{"type":"device","now":0,"change":"link","value":"poopalz-pages://open/signin"}"#
        #expect(try drawn(#"{"type":"start","now":0}"#, later, #"{"type":"wake","now":0}"#) == ["toilet", "signin", "signin"])
        #expect(try drawn(#"{"type":"start","now":0,"link":"https://app.poopalz.com/nowhere"}"#) == ["toilet"])
        #expect(try drawn(#"{"type":"start","now":0}"#, #"{"type":"device","now":0,"change":"textScale","value":1.5}"#) == ["toilet", "toilet"])
    }

    private func drawn(_ messages: String...) throws -> [String] {
        struct Reply: Decodable { struct Tree: Decodable { var id: String }; var tree: Tree }
        var brain = Brain()
        return try messages.map { try JSONDecoder().decode(Reply.self, from: brain.reply(to: Data($0.utf8))).tree.id }
    }
}
