import CoreGraphics
import OuroHX

/// How Poopalz lays out for the way the phone is held. An ordinary iPhone is always `.phone`; the others are the
/// iPhone Duo's poses. Pure, so `StageTests` checks every pose without a simulator.
enum Stage: Equatable {
    /// No fold to lay out around: the four tabs.
    case phone
    /// The Duo folded shut, on its cover screen: the four tabs.
    case cover
    /// Open wide, with the fold upright down the middle: two facing pages.
    case book(OuroFoldSplit)
    /// Open tall, with the fold across the middle: the feed above it and the wheel below. `standing` when the phone is
    /// bent and stood on a table, so the lower half lies flat.
    case tall(OuroFoldSplit, standing: Bool)

    /// A pose a Debug launch asks for with `-PoopalzPosture`, so a UI test can check a layout on any simulator.
    enum Forced: String {
        case book, tall, tabletop, closed
    }

    /// The posture Ouro UI's components should follow inside this stage: a sheet rests below a fold that runs across.
    var posture: OuroFoldPosture {
        switch self {
        case .phone: .single
        case .cover: .closed
        case .book(let split): .book(split)
        case .tall(let split, _): .tabletop(split)
        }
    }

    /// The stage for a container of `size`, given the hinge and the fold regions iOS reports in that container.
    static func resolve(size: CGSize, hinge: OuroHinge, regions: [OuroFoldRegion], forced: Forced? = nil) -> Stage {
        var hinge = hinge
        var regions = regions
        if let forced {
            let across = OuroFoldRegion(frame: CGRect(x: 0, y: size.height / 2, width: size.width, height: 0), isActive: false)
            switch forced {
            case .closed:
                return .cover
            case .book:
                hinge = .fullyOpen
                regions = [OuroFoldRegion(frame: CGRect(x: size.width / 2, y: 0, width: 0, height: size.height), isActive: false)]
            case .tall:
                hinge = .fullyOpen
                regions = [across]
            case .tabletop:
                hinge = .partiallyOpen(angleDegrees: 100)
                regions = [across]
            }
        }
        var posture = OuroFoldPosture.resolve(size: size, hinge: hinge, regions: regions)
        // Open flat and held tall, iOS marks the Duo's fold inactive and Ouro UI 1.13 then gives one page, which would
        // put a feed row or the wheel on the crease. Ouro UI's next release has a rule for this (`flatFoldSplits`,
        // https://github.com/ourostack/ouro-ui-apple/pull/371); until Poopalz is on it, ask again as if the phone were
        // bent, which splits at the fold iOS reported.
        if posture == .single, size.height > size.width, Self.hasFoldAcross(regions, in: size) {
            posture = OuroFoldPosture.resolve(size: size, hinge: .partiallyOpen(angleDegrees: 90), regions: regions)
        }
        switch posture {
        case .single:
            return .phone
        case .closed:
            return .cover
        case .book(let split):
            return .book(split)
        case .tabletop(let split):
            let standing = hinge.angleDegrees.map(OuroFoldPosture.Rules.standard.tabletopAngles.contains) ?? false
            return .tall(split, standing: standing)
        }
    }

    /// Whether a fold runs across this container: a region wider than tall, inside it, at least half its width.
    private static func hasFoldAcross(_ regions: [OuroFoldRegion], in size: CGSize) -> Bool {
        let bounds = CGRect(origin: .zero, size: size)
        return regions.contains { !$0.isVertical && $0.frame.width >= size.width / 2 && bounds.intersects($0.frame.insetBy(dx: -0.5, dy: -0.5)) }
    }
}
