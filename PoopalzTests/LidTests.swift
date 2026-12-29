import Foundation
import PoopalzCore
import Testing
@testable import Poopalz

/// What the app remembers about the Duo's lid, and what your poo has to tell you when you come back.
struct LidTests {
    let noon = Date(timeIntervalSince1970: 1_800_000_000)

    @Test(arguments: [(-40, -2, true), (-40, -6, false), (-150, -2, false), (-1, -3, false)] as [(Double, Double, Bool)])
    func onlyShuttingItJustAfterADropCounts(dropped: Double, shut: Double, isDown: Bool) {
        let lid = Lid(opened: true, shutAt: noon.addingTimeInterval(shut))
        #expect(lid.isDown(lastDrop: noon.addingTimeInterval(dropped), now: noon) == isDown)
        #expect(!lid.isDown(lastDrop: nil, now: noon))
    }

    @Test func theLidRemembersBeingOpenedAndWhenItShut() {
        let tall = Stage.resolve(size: CGSize(width: 669, height: 951), hinge: .none, regions: [], forced: .tall)
        var lid = Lid()
        #expect(!lid.opened)
        lid.moved(from: .cover, to: .cover, at: noon)
        #expect(!lid.opened)
        #expect(lid.shutAt == nil)
        lid.moved(from: .cover, to: tall, at: noon)
        #expect(lid.opened)
        lid.moved(from: tall, to: .cover, at: noon.addingTimeInterval(9))
        #expect(lid.shutAt == noon.addingTimeInterval(9))
        #expect(lid.opened)
    }

    @Test func anOrdinaryIPhoneHasNoLid() {
        var lid = Lid()
        lid.moved(from: .phone, to: .phone, at: noon)
        #expect(!lid.opened)
        #expect(lid.shutAt == nil)
    }

    private func drop(_ who: String, _ type: PooType, minutesAgo: Double, mine: Bool = false) -> FeedItem {
        FeedItem(id: "\(who)\(minutesAgo)", from: PersonRef(id: who, name: who), type: type, at: noon.addingTimeInterval(-minutesAgo * 60), mine: mine)
    }

    @Test @MainActor func heTellsYouAboutEachPalOnce() throws {
        let name = "ShowNews-\(UUID().uuidString)", defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let show = ShowStage(defaults: defaults, seed: 1)
        let feed = [drop("Felix", .goodOl, minutesAgo: 5), drop("You", .goodOl, minutesAgo: 6, mine: true), drop("Maya", .warning, minutesAgo: 8),
                    drop("Felix", .coffee, minutesAgo: 90), drop("Theo", .pizza, minutesAgo: 30), drop("Dana", .beer, minutesAgo: 3000)]
        #expect(show.news(in: feed, now: noon).map(\.name) == ["Felix", "Theo"], "newest first, one each, and no old news, warnings or you")
        #expect(show.news(in: feed, now: noon).isEmpty, "he has told you")
        #expect(show.news(in: [drop("Maya", .goodOl, minutesAgo: 1)] + feed, now: noon).map(\.name) == ["Maya"])
    }

    @Test @MainActor func aLongNameFitsInHisWindow() {
        #expect(ShowStage.short("Bartholomew Featherstone") == "Bartholomew")
        #expect(ShowStage.short("Felix") == "Felix")
    }
}
