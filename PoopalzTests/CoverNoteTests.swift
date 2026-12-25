import Foundation
import PoopalzCore
import Testing
@testable import Poopalz

/// What the Duo's cover screen says under the wheel, and what the app remembers about the lid.
struct CoverNoteTests {
    let noon = Date(timeIntervalSince1970: 1_800_000_000)
    var felix: FeedItem { FeedItem(id: "d1", from: PersonRef(id: "p1", name: "Felix"), type: .goodOl, at: noon.addingTimeInterval(-360), mine: false) }

    @Test func itShowsTheNewestDrop() {
        #expect(CoverNote.resolve(newest: felix, loaded: true, lastDrop: nil, shut: nil, now: noon) == .drop(felix))
    }

    @Test func itSaysNothingUntilTheFeedHasLoaded() {
        #expect(CoverNote.resolve(newest: nil, loaded: false, lastDrop: nil, shut: nil, now: noon) == .loading)
    }

    @Test func itShowsWhatItHadWhileTheFeedLoadsAgain() {
        #expect(CoverNote.resolve(newest: felix, loaded: false, lastDrop: nil, shut: nil, now: noon) == .drop(felix))
    }

    @Test func anEmptyFeedIsQuiet() {
        #expect(CoverNote.resolve(newest: nil, loaded: true, lastDrop: nil, shut: nil, now: noon) == .quiet)
    }

    @Test func shuttingTheLidJustAfterADropSaysLidDown() {
        let dropped = noon.addingTimeInterval(-40)
        let shut = noon.addingTimeInterval(-2)
        #expect(CoverNote.resolve(newest: felix, loaded: true, lastDrop: dropped, shut: shut, now: noon) == .lidDown)
    }

    @Test func lidDownStepsAsideAfterAMoment() {
        let dropped = noon.addingTimeInterval(-40)
        let shut = noon.addingTimeInterval(-CoverNote.lidDownStay)
        #expect(CoverNote.resolve(newest: felix, loaded: true, lastDrop: dropped, shut: shut, now: noon) == .drop(felix))
    }

    @Test func shuttingTheLidLongAfterADropIsNotCelebrated() {
        let dropped = noon.addingTimeInterval(-CoverNote.lidDownWindow - 30)
        let shut = noon.addingTimeInterval(-2)
        #expect(CoverNote.resolve(newest: felix, loaded: true, lastDrop: dropped, shut: shut, now: noon) == .drop(felix))
    }

    @Test func aDropMadeOnTheCoverAfterShuttingIsNotLidDown() {
        let shut = noon.addingTimeInterval(-3)
        let dropped = noon.addingTimeInterval(-1)
        #expect(CoverNote.resolve(newest: felix, loaded: true, lastDrop: dropped, shut: shut, now: noon) == .drop(felix))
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
}
