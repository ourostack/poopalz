#if canImport(Darwin)
import Darwin
#elseif canImport(Android)
import Android
#elseif canImport(Glibc)
import Glibc
#elseif canImport(WASILibc)
import WASILibc
#endif

/// Ari and Oren's pal as a puppet: their shapes, cut at the joints. The same rig as brand/rig/rig.js, in the measure of their
/// pal.svg, where he stands 226 tall with his feet at (91.7, 224).
extension Show {
    /// `raise` is degrees out from hanging straight down, `bend` the elbow (more curls up), and `hand` which way it faces.
    struct Arm: Sendable, Equatable {
        var raise, bend: Double
        var wrist = 0.0, hand = 1.0
        init(_ raise: Double, _ bend: Double, _ wrist: Double = 0, _ hand: Double = 1) { (self.raise, self.bend, self.wrist, self.hand) = (raise, bend, wrist, hand) }

        static let loose = Arm(56, -46)
        static let up = Arm(133.6, 44.8)
        static let hip = Arm(62, -118, 0, -1)

        func toward(_ other: Arm, _ u: Double) -> Arm {
            Arm(raise + (other.raise - raise) * u, bend + (other.bend - bend) * u, wrist + (other.wrist - wrist) * u, hand + (other.hand - hand) * u)
        }
    }

    enum Face: Sendable, Equatable { case happy, grin, wink, laugh, sleepy, surprised, yawn, proud }
    enum Mouth: Sendable, Equatable { case smile, grin, laugh, small, oh }
    enum Eye: Sendable, Equatable { case open, arc, shut, wide, lid }

    /// How he's standing. Under 1 he squats, and `hop` lifts him.
    struct Pose: Sendable, Equatable {
        var left = Arm.loose, right = Arm.loose
        var legL = 0.0, legR = 0.0, tilt = 0.0, hop = 0.0, squash = 1.0
        var face = Face.happy

        func with(_ change: (inout Pose) -> Void) -> Pose {
            var pose = self
            change(&pose)
            return pose
        }

        func arms(_ left: Arm, _ right: Arm) -> Pose { with { ($0.left, $0.right) = (left, right) } }

        func toward(_ other: Pose, _ u: Double) -> Pose {
            func mix(_ a: Double, _ b: Double) -> Double { a + (b - a) * u }
            return Pose(left: left.toward(other.left, u), right: right.toward(other.right, u), legL: mix(legL, other.legL), legR: mix(legR, other.legR),
                        tilt: mix(tilt, other.tilt), hop: mix(hop, other.hop), squash: mix(squash, other.squash), face: other.face)
        }

        static let stand = Pose()
        static let wave = Pose(left: .up)
        static let cheer = Pose(left: Arm(150, 22), right: Arm(150, 22), legL: 10, legR: -8, squash: 1.02, face: .laugh)
        static let sleepy = Pose(left: Arm(28, -22), right: Arm(28, -22), tilt: -5, squash: 0.97, face: .sleepy)
        static let point = Pose(right: Arm(96, -4), tilt: 2)
        static let proud = Pose(left: .hip, right: .hip, legL: 4, legR: -4, tilt: -2, face: .proud)
        static let oh = Pose(left: Arm(105, 70, 10), right: Arm(105, 70, 10), legL: 6, legR: -6, hop: 4, face: .surprised)
    }

    /// Where he is, and how he's pulled about.
    static let feet = Point(91.7, 224)
    static let height = 226.0
    private static let shoulder = Point(38.4, 99), elbow = Point(38.4, 146.9), wrist = Point(38.4, 190.7)
    private static let hips = [Point(75.3, 153.3), Point(104.5, 148)]
    /// The right arm is the left one in a mirror.
    private static let mirror = Transform(-1, 0, 0, 1, 183.4, 0)

    private static func body(_ p: Pose) -> Transform {
        .move(0, -p.hop) * .turn(p.tilt, about: feet.x, feet.y) * .move(feet.x, feet.y) * .scale(1 / p.squash.squareRoot(), p.squash) * .move(-feet.x, -feet.y)
    }

    private static func upper(_ arm: Arm) -> Transform { .turn(arm.raise, about: shoulder.x, shoulder.y) }
    private static func fore(_ arm: Arm) -> Transform { upper(arm) * .turn(arm.bend, about: elbow.x, elbow.y) }
    private static func hand(_ arm: Arm) -> Transform {
        fore(arm) * .move(wrist.x, wrist.y) * .turn(arm.wrist) * .scale(arm.hand, 1) * .turn(181.57) * .move(-3.5, -23)
    }

    /// Where the tip of a hand is, in his own measure.
    static func handTip(_ pose: Pose, right: Bool) -> Point {
        (body(pose) * (right ? mirror : Transform()) * hand(right ? pose.right : pose.left))(Point(7, 0))
    }

    // MARK: Drawing him

    private static let ink = Color(0x1F140C)
    private static let bodyPath = Path(Art.body), mouthPath = Path(Art.mouth), handPath = Path(Art.hand), legPaths = Art.legs.map(Path.init), zPaths = Art.zzz.map(Path.init)
    private static let upperPath = Path.line(shoulder, elbow), forePath = Path.line(elbow, wrist), disc = Path.arc(0, 0, 1, 1)
    private static let brown = Paint.linear([.init(at: 0, color: Color(0x9B6C47)), .init(at: 0.72, color: Color(0x693F19)), .init(at: 1, color: Color(0x7C522E))],
                                            from: Point(70.4, 0), to: Point(173, 234))
    private static let white = Paint.radial([.init(at: 0.72, color: Color(0xFFFFFF)), .init(at: 1, color: Color(0xDDD3C7))], center: Point(0, -0.2), radius: 1.24)
    private static let teeth = Paint.linear([.init(at: 0, color: Color(0xDDD3C7)), .init(at: 0.38, color: Color(0xFFFFFF))], from: Point(91.7, 132), to: Point(91.7, 154.2))

    static func draw(_ f: Figure, wearing outfit: Outfit, asleep: Bool, at t: Double, still: Bool, in stage: Transform) -> [Item] {
        let him = stage * .move(f.x, f.y) * .turn(f.spin, about: 0, -f.h / 2) * .turn(f.nod) * .skewX(f.skew) * .scale(f.sx, f.sy) * .move(-feet.x, -feet.y) * body(f.pose)
        var items: [Item] = []
        func add(_ part: String, _ path: Path, fill: Paint? = nil, stroke: Stroke? = nil, _ at: Transform = Transform(), opacity: Double = 1, clip: Path? = nil) {
            items.append(.shape(Shape(id: f.who.rawValue + f.layer + part, path: path, fill: fill, stroke: stroke, transform: him * at, opacity: f.opacity * opacity, clip: clip)))
        }
        func wear(_ part: String, _ pieces: [Piece]) {
            for (i, piece) in pieces.enumerated() { items.append(piece.item("\(f.who.rawValue)\(f.layer)\(part)\(i)", in: him, at: t, still: still, opacity: f.opacity)) }
        }
        wear(".back", Art.back[outfit] ?? [])
        for (i, path) in legPaths.enumerated() { add(".leg\(i)", path, fill: .flat(ink), .turn(i == 0 ? f.pose.legL : -f.pose.legR, about: hips[i].x, hips[i].y)) }
        for (side, arm, flip) in [("L", f.pose.left, Transform()), ("R", f.pose.right, mirror)] {
            add(".upper\(side)", upperPath, stroke: Stroke(color: ink, width: 6), flip * upper(arm))
            add(".fore\(side)", forePath, stroke: Stroke(color: ink, width: 6.6), flip * fore(arm))
            add(".hand\(side)", handPath, fill: .flat(ink), flip * hand(arm))
        }
        add(".body", bodyPath, fill: brown)
        add(".rim", bodyPath, stroke: Stroke(color: Color(0xFCF5EB, 0.3), width: 7.258), clip: bodyPath)
        for i in 0...1 { eye(f, i, add) }
        mouth(f, add)
        wear(".worn", Art.worn[outfit] ?? [])
        if asleep { for (i, z) in zPaths.enumerated() { add(".z\(i)", z, stroke: Stroke(color: Color(0xFFFFFF), width: i == 0 ? 6 : 4.5), .move(0, still ? 0 : -3 + 3 * cos(t * 1.3))) } }
        return items
    }

    private typealias Add = (_ part: String, _ path: Path, _ fill: Paint?, _ stroke: Stroke?, _ at: Transform, _ opacity: Double, _ clip: Path?) -> Void

    /// His eyes are ovals 39.8 by 51.2, and his pupils sit a little inward.
    private static func eye(_ f: Figure, _ i: Int, _ add: Add) {
        let (rx, ry) = (19.8914, 25.611), x = (i == 0 ? 41.5786 : 102.3456), y = 72.8551, (cx, cy) = (x + 19.9097, y + 26.076), id = ".eye\(i)"
        let kinds: (Eye, Eye) = switch f.face {
        case .happy, .grin: (.open, .open)
        case .wink: (.open, .arc)
        case .laugh: (.arc, .arc)
        case .sleepy, .yawn: (.shut, .shut)
        case .surprised: (.wide, .wide)
        case .proud: (.lid, .lid)
        }
        var kind = i == 0 ? kinds.0 : kinds.1
        if f.blinks, kind != .arc { kind = .shut }
        func pupil(_ px: Double, _ py: Double, _ prx: Double, _ pry: Double) {
            let fill = Paint.linear([.init(at: 0, color: Color(0)), .init(at: 1, color: Color(0x2E2E2E))], from: Point(px, py - pry * 0.44), to: Point(px, py + pry * 0.88))
            add(id + "p", .arc(px, py, prx, pry), fill, Stroke(color: Color(0), width: 1.45), Transform(), 1, nil)
        }
        func lash(_ dip: Double, _ from: Double) {
            let (a, b, q) = (Point(x + 4.9097, y + from), Point(x + 34.9097, y + from), Point(x + 19.9097, y + dip))
            let curve = Path.Step.curve(Point(a.x + (q.x - a.x) * 2 / 3, a.y + (q.y - a.y) * 2 / 3), Point(b.x + (q.x - b.x) * 2 / 3, b.y + (q.y - b.y) * 2 / 3), b)
            add(id, Path(steps: [.move(a), curve]), nil, Stroke(color: ink, width: 4.6), Transform(), 1, nil)
        }
        switch kind {
        case .shut: lash(42.076, 29.076)
        case .arc: lash(15.076, 32.076)
        case .wide:
            add(id, disc, white, nil, .move(cx, cy) * .scale(rx * 1.07, ry * 1.07), 1, nil)
            pupil(cx + f.look.x * 1.07, cy + f.look.y * 1.07, 7.9, 12)
        case .open, .lid:
            add(id, disc, white, nil, .move(cx, cy) * .scale(rx, ry), 1, nil)
            pupil(x + 17.3676 + f.look.x, y + 26.25 + f.look.y, 9.9481, 15.368)
            guard kind == .lid else { return }
            let edge = asin(3 / (ry + 0.6)), dx = rx * cos(edge)
            add(id + "lid", .arc(cx, cy, rx + 0.6, ry + 0.6, from: .pi + edge, to: 2 * .pi - edge), brown, nil, Transform(), 1, nil)
            add(id + "edge", .line(Point(cx - dx, cy - 3), Point(cx + dx, cy - 3)), nil, Stroke(color: ink, width: 3.6), Transform(), 1, nil)
        }
    }

    private static func mouth(_ f: Figure, _ add: Add) {
        let own: Mouth = switch f.face {
        case .happy, .proud: .smile
        case .grin, .wink: .grin
        case .laugh: .laugh
        case .sleepy: .small
        case .surprised, .yawn: .oh
        }
        let (x, y): (Double, Double) = switch own {
        case .smile: (1, 1)
        case .grin: (1.05, 1.32)
        case .laugh: (1.08, 1.6)
        case .small: (0.7, 0.55)
        case .oh: (0, 0)
        }
        guard x > 0 else {
            add(".mouth", .arc(91.9, 145, 9.5, 11.5), .flat(ink), nil, Transform(), 1, nil)
            return add(".tongue", .arc(91.9, 149.5, 5.6, 4.6), .flat(Color(0x5A2F14)), nil, Transform(), 1, nil)
        }
        add(".mouth", mouthPath, teeth, nil, .move(91.7, 133) * .scale(x, y) * .move(-91.7, -133), 1, nil)
    }
}
