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

    /// The size to lay out for: `measured` without the keyboard. When the phone has been turned since, `visible` knows first,
    /// and what iOS keeps below it (`below`), a keyboard included, is added back.
    static func whole(_ measured: CGSize?, visible: CGSize, below: CGFloat) -> CGSize {
        guard let measured else { return visible }
        guard measured.width == visible.width else { return CGSize(width: visible.width, height: visible.height + below) }
        return CGSize(width: visible.width, height: max(measured.height, visible.height))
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
        return Stage(OuroFoldPosture.resolve(size: size, hinge: hinge, regions: regions, rules: rules), hinge: hinge)
    }

    /// Open flat and held tall, iOS marks the Duo's fold inactive; split there anyway, so no feed row or wheel sits on
    /// the crease.
    static let rules: OuroFoldPosture.Rules = {
        var rules = OuroFoldPosture.Rules.standard
        rules.flatFoldSplits = true
        return rules
    }()

    init(_ posture: OuroFoldPosture, hinge: OuroHinge) {
        switch posture {
        case .single: self = .phone
        case .closed: self = .cover
        case .book(let split): self = .book(split)
        case .tabletop(let split): self = .tall(split, standing: hinge.angleDegrees.map(Self.rules.tabletopAngles.contains) ?? false)
        }
    }
}
