import CoreGraphics
import OuroHX
import Testing
@testable import Poopalz

/// Every way an iPhone Duo is held, and an ordinary iPhone, against the sizes the Duo's screens report.
struct StageTests {
    /// The Duo's inner screen open wide, and the fold iOS reports down its middle (inactive while it lies flat).
    let wide = CGSize(width: 951, height: 669)
    let upright = OuroFoldRegion(frame: CGRect(x: 475.5, y: 0, width: 0, height: 669), isActive: false)
    /// The inner screen turned a quarter, and the fold across its middle.
    let tall = CGSize(width: 669, height: 951)
    let across = OuroFoldRegion(frame: CGRect(x: 0, y: 475.5, width: 669, height: 0), isActive: false)
    let iPhone = CGSize(width: 402, height: 874)

    @Test func anOrdinaryIPhoneIsAPhone() {
        #expect(Stage.resolve(size: iPhone, hinge: .none, regions: []) == .phone)
    }

    @Test func foldedShutIsTheCover() {
        #expect(Stage.resolve(size: CGSize(width: 466, height: 678), hinge: .closed, regions: []) == .cover)
    }

    @Test func openWideIsABookWithAPageEachSideOfTheFold() throws {
        guard case .book(let split) = Stage.resolve(size: wide, hinge: .fullyOpen, regions: [upright]) else {
            Issue.record("open wide should be a book")
            return
        }
        #expect(split.first.maxX <= 475.5 - 24)
        #expect(split.second.minX >= 475.5 + 24)
        #expect(split.first.width + split.fold.width + split.second.width == 951)
    }

    @Test func aBookHeldHalfOpenIsStillABook() {
        guard case .book = Stage.resolve(size: wide, hinge: .partiallyOpen(angleDegrees: 110), regions: [upright]) else {
            Issue.record("a half-open book should stay a book")
            return
        }
    }

    @Test func openTallAndFlatSplitsAtTheFoldSoNothingSitsOnIt() {
        guard case .tall(let split, let standing) = Stage.resolve(size: tall, hinge: .fullyOpen, regions: [across]) else {
            Issue.record("open tall should split at the fold")
            return
        }
        #expect(!standing)
        #expect(split.first.maxY <= 475.5 - 24)
        #expect(split.second.minY >= 475.5 + 24)
    }

    @Test func bentAndStoodOnATableIsStanding() {
        guard case .tall(_, let standing) = Stage.resolve(size: tall, hinge: .partiallyOpen(angleDegrees: 100), regions: [across]) else {
            Issue.record("a bent tall Duo should split at the fold")
            return
        }
        #expect(standing)
    }

    /// The keyboard leaves less than the screen's width of a tall Duo's height, which is no reason to lay it out as another phone (#366).
    @Test func aKeyboardChangesNoPose() {
        let visible = CGSize(width: 669, height: 600)
        #expect(Stage.whole(tall, visible: visible, below: 351) == tall)
        guard case .tall = Stage.resolve(size: Stage.whole(tall, visible: visible, below: 351), hinge: .fullyOpen, regions: [across]) else {
            Issue.record("a tall Duo should stay tall under a keyboard")
            return
        }
    }

    @Test func aTurnedDuoIsLaidOutForItsNewSizeBeforeItIsMeasuredAgain() {
        #expect(Stage.whole(tall, visible: wide, below: 0) == wide)
        #expect(Stage.whole(nil, visible: wide, below: 0) == wide)
        #expect(Stage.whole(wide, visible: CGSize(width: 669, height: 600), below: 351) == tall, "turned with the keyboard up")
    }

    @Test func aTallScreenWithNoFoldStaysAPhone() {
        // An ordinary iPhone must never be split, whatever the hinge says.
        #expect(Stage.resolve(size: iPhone, hinge: .fullyOpen, regions: []) == .phone)
        // Nor a fold reported for somewhere outside this container.
        let elsewhere = OuroFoldRegion(frame: CGRect(x: 0, y: 2000, width: 402, height: 0), isActive: false)
        #expect(Stage.resolve(size: iPhone, hinge: .fullyOpen, regions: [elsewhere]) == .phone)
    }

    @Test func aDebugLaunchCanAskForAPose() {
        #expect(Stage.resolve(size: iPhone, hinge: .none, regions: [], forced: .closed) == .cover)
        guard case .tall(let split, let standing) = Stage.resolve(size: iPhone, hinge: .none, regions: [], forced: .tall) else {
            Issue.record("a forced tall pose should split an iPhone's screen")
            return
        }
        #expect(!standing)
        #expect(split.fold.midY == 437)
        guard case .tall(_, true) = Stage.resolve(size: iPhone, hinge: .none, regions: [], forced: .tabletop) else {
            Issue.record("a forced tabletop should be standing")
            return
        }
        guard case .book = Stage.resolve(size: wide, hinge: .none, regions: [], forced: .book) else {
            Issue.record("a forced book should open on a wide screen")
            return
        }
        // Too narrow for two pages: it stays a phone rather than squeezing them.
        #expect(Stage.resolve(size: iPhone, hinge: .none, regions: [], forced: .book) == .phone)
    }
}
