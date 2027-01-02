#if canImport(Darwin)
import Darwin
#elseif canImport(Android)
import Android
#elseif canImport(Glibc)
import Glibc
#elseif canImport(WASILibc)
import WASILibc
#endif

/// What anybody on stage can do. Each is a pose for how long they've been at it, and none of them changes anything.
extension Show {
    enum Act: Sendable, Equatable {
        case home, walk, run, tumble, dizzy, sleep, poke, cheer, panic, write, tell, hi, shrug, shh, yawn, nudge, bump, dance, stare, hide
        case scratch, tap, stretch, peer, over, slap, pop, jump, climb, drip, peek, slide, fly

        /// How quickly they fall into it.
        var snap: Double {
            switch self {
            case .run: 22
            case .panic: 18
            case .walk: 16
            case .slap: 40
            case .jump, .climb, .drip, .peek, .slide, .fly, .pop: 60
            default: 11
            }
        }
    }

    /// The faces somebody pulls when poked.
    enum Pull: Sendable, Equatable {
        case oops, giggle, you, tut, shy, huff

        var pose: Pose {
            switch self {
            case .oops: .oh
            case .giggle: Pose(left: Arm(70, 95), right: Arm(70, 95), legL: 14, legR: -14, hop: 6, squash: 0.92, face: .laugh)
            case .you: Pose.point.with { ($0.tilt, $0.face) = (-6, .proud) }
            case .tut: Pose(right: Arm(118, 40), tilt: 6, face: .proud)
            case .shy: Pose(left: Arm(150, 70), right: Arm(150, 70), squash: 0.78, face: .surprised)
            case .huff: Pose.proud.with { $0.tilt = 8 }
            }
        }
    }

    /// What somebody's up to, and since when.
    struct Doing: Sendable, Equatable {
        var act = Act.home
        var at = -9.0
        /// Where from and to, and how long it takes.
        var x0 = 0.0, x = 0.0, lasts = 1.0
        var runs = false, sneaks = false
        /// With the arm away from company.
        var isFar = false
        var pull = Pull.oops
        var side = 1.0
        var face: Face?
        /// How far his legs have run or he has turned over, up to `woundAt`. Kept as it goes, as the wheel's speed changes under him.
        var wound = 0.0, woundAt = -9.0
        /// Which kind the wheel was on when it began.
        var being: PooType?
    }

    struct Stance: Sendable, Equatable {
        var pose: Pose
        var x, y, h: Double
        var spin = 0.0, opacity = 1.0
        var face: Face
        var look: Point?
        /// Which kind yours is. Halfway through something else, he's still the one he was when he began it, and writing he's none.
        var being: PooType?
        /// With Reduce Motion, how he stood until a moment ago, oldest first, for as long as any of that is still to be seen.
        var past: [Stance] = []

        /// Each way he's to be seen standing, the newest last.
        var layers: [Stance] { past + [{ var now = self; now.past = []; return now }()] }
        /// How much of him there is, all told.
        var seen: Double { layers.reduce(0) { $0 + $1.opacity } }
        /// Less of him, however he's standing.
        func faded(_ by: Double) -> Stance {
            var out = self
            out.opacity *= by
            out.past = past.map { $0.faded(by) }.filter { $0.opacity > 0.01 }
            return out
        }
    }

    private struct Move {
        var pose: Pose
        var x: Double?, y: Double?, h: Double?
        var spin = 0.0, opacity = 1.0
        var face: Face?
        var look: Point?
    }

    /// How each kind stands: his feet at (x, y), and how tall.
    struct Scene: Sendable {
        var pose: Pose
        var x = 0.0, y: Double, h: Double
        var bit: Bit
        var isHeavy = false
        /// He's holding something.
        var holds = false
    }

    static func scene(_ kind: PooType) -> Scene {
        let stand = Pose.stand
        return switch kind {
        case .gassy: Scene(pose: Pose(left: Arm(100, 20), right: Arm(100, 20), legL: 34, legR: -34, squash: 1.02, face: .surprised), y: 36, h: 108, bit: .cloud)
        case .baby: Scene(pose: .oh, y: 58, h: 50, bit: .star)
        case .brick: Scene(pose: .proud, y: 36, h: 100, bit: .brick)
        case .perfect: Scene(pose: .proud, y: 62, h: 122, bit: .star)
        case .watery: Scene(pose: Pose(left: Arm(105, 70, 10), right: Arm(105, 70, 10), squash: 0.9, face: .surprised), y: 62, h: 112, bit: .drop)
        case .coffee: Scene(pose: stand.with { ($0.face, $0.right) = (.surprised, Arm(82, 62)) }, x: -10, y: 62, h: 120, bit: .drop, holds: true)
        case .beer: Scene(pose: stand.with { ($0.face, $0.tilt, $0.right) = (.wink, 7, Arm(90, 60)) }, x: -12, y: 62, h: 118, bit: .foam, holds: true)
        case .stanky: Scene(pose: stand.with { ($0.face, $0.tilt, $0.right) = (.surprised, -7, Arm(58, 150, 10)) }, y: 62, h: 114, bit: .cloud)
        case .giant: Scene(pose: stand.with { $0.face = .grin }, y: 168, h: 310, bit: .star, isHeavy: true)
        case .splash: Scene(pose: .cheer, y: 84, h: 118, bit: .drop)
        case .spicy: Scene(pose: Pose.oh.with { ($0.hop, $0.legL, $0.legR) = (0, 26, -26) }, y: 40, h: 108, bit: .fire)
        case .explosive: Scene(pose: Pose.cheer.with { ($0.legL, $0.legR, $0.face) = (30, -30, .surprised) }, y: 56, h: 114, bit: .boom)
        case .goodOl, .pizza, .warning: Scene(pose: .wave, y: 62, h: 126, bit: .star)
        }
    }

    /// What company makes of each kind. A visitor stands on the left, so the near arm is the right one.
    private static func reaction(_ kind: PooType) -> Pose {
        switch kind {
        case .gassy: Pose(right: Arm(58, 150, 10), tilt: -9, face: .surprised)
        case .stanky: Pose(right: Arm(58, 150, 10), tilt: -14, face: .surprised)
        case .baby: Pose(right: Arm(74, -10), tilt: 9, face: .laugh)
        case .brick: Pose(right: Arm(92, 20), tilt: 4)
        case .perfect: Pose(left: Arm(118, 38), right: Arm(118, 38), face: .laugh)
        case .watery: Pose(left: Arm(150, 70), right: Arm(150, 70), squash: 0.9, face: .surprised)
        case .coffee: Pose(right: Arm(40, -10), tilt: -8, face: .surprised)
        case .beer: Pose(right: Arm(110, 40), face: .laugh)
        case .giant: Pose(right: Arm(140, 30), tilt: -6, face: .surprised)
        case .splash: Pose(left: Arm(150, 60), right: Arm(150, 60), squash: 0.86, face: .surprised)
        case .spicy: Pose(right: Arm(96, 50), tilt: -6, face: .surprised)
        case .explosive: Pose(left: Arm(150, 70), right: Arm(150, 70), squash: 0.76, face: .surprised)
        case .goodOl, .pizza, .warning: .stand
        }
    }

    /// What kind of poo a visitor is shows in how big he is and how he moves.
    struct Build: Sendable, Equatable {
        var size = 62.0, pace = 1.0
        var floats = false, shakes = false, sways = false, stomps = false

        init(size: Double = 62, pace: Double = 1, floats: Bool = false, shakes: Bool = false, sways: Bool = false, stomps: Bool = false) {
            (self.size, self.pace, self.floats, self.shakes, self.sways, self.stomps) = (size, pace, floats, shakes, sways, stomps)
        }

        init(_ kind: PooType) {
            self = switch kind {
            case .baby: Build(size: 42, pace: 1.5)
            case .giant: Build(size: 84, pace: 0.7, stomps: true)
            case .gassy: Build(pace: 0.8, floats: true)
            case .coffee: Build(size: 60, pace: 1.7, shakes: true)
            case .beer: Build(size: 64, pace: 0.75, sways: true)
            case .brick: Build(pace: 0.7, stomps: true)
            case .explosive: Build(pace: 1.4)
            case .perfect: Build(size: 66, pace: 0.9)
            default: Build()
            }
        }
    }

    /// Where a visitor stands, and where yours does beside him.
    static let spot = -56.0, aside = 40.0
    /// How tall yours is beside him, which leaves room for whose the visitor is.
    static let beside = 88.0

    static func clamp(_ x: Double, _ low: Double, _ high: Double) -> Double { min(high, max(low, x)) }
    static func ease(_ u: Double) -> Double { let u = clamp(u, 0, 1); return u * u * (3 - 2 * u) }

    var isHeavy: Bool { Self.scene(kind).isHeavy }
    /// Yours moves over for company.
    private var mySpot: Double { guest == nil || isHeavy ? 0 : Self.aside }
    /// Where he stands beside company, and how tall. With a cup out to the side he takes up more of it.
    var besides: (x: Double, h: Double) { Self.scene(kind).holds ? (28, 76) : (Self.aside, min(Self.scene(kind).h, Self.beside)) }

    /// How tall he is for a high five.
    var tall: Double { guest == nil || isHeavy ? 108 : Self.beside }

    // MARK: Where they are

    /// Somebody at a moment, on their way out of what they did before.
    func stance(_ a: Actor, _ t: Double) -> Stance {
        if isStill { return calmly(a, t) }
        let now = acting(a, t)
        guard let shift = a.shift, t < shift.at + 0.7 else { return now }
        let e = Self.settle(t - shift.at)
        var out = between(shift.from, now, e)
        out.spin += shift.turned * (1 - e)
        return out
    }

    /// The short way round, from -180 to 180.
    static func short(_ degrees: Double) -> Double { degrees - (degrees / 360).rounded() * 360 }

    /// How far he's run or turned over by now, before anything of his own.
    func wound(_ d: Doing, _ t: Double) -> Double {
        let rate = switch d.act {
        case .tumble: min(900, speed) * direction
        case .run: 7 + speed / 45
        default: 0.0
        }
        return d.wound + max(0, t - d.woundAt) * rate
    }
    /// A visitor goes over the other way, and quicker.
    static func over(_ who: Who) -> Double { who == .me ? 1 : -1.4 }

    /// With Reduce Motion only the newest change is ever on its way, from whatever was on screen as it began. One fade over another
    /// would show him in the wrong place.
    private func calmly(_ a: Actor, _ t: Double) -> Stance {
        let shift = a.shift.flatMap { $0.at <= t ? $0 : nil }
        guard let old = a.from else { return shift.map { still($0.from, at(a, t), t - $0.at) } ?? at(a, t) }
        guard t >= a.doing.at else { return shift.map { still($0.from, old, t - $0.at) } ?? old }
        if let shift, shift.at >= a.doing.at { return still(shift.from, at(a, t), t - shift.at) }
        return still(begins(a, old), at(a, t), t - a.doing.at)
    }
    /// How he looked as he began what he's doing, `old` being what he was on his way to.
    private func begins(_ a: Actor, _ old: Stance) -> Stance {
        a.shift.flatMap { $0.at < a.doing.at ? still($0.from, old, a.doing.at - $0.at) : nil } ?? old
    }

    /// What he sets off from when he's given something else to do. With Reduce Motion a fade that's under way carries on until he
    /// begins, or he'd wait for it half gone.
    func leaving(_ a: Actor, _ t: Double) -> (from: Stance, shift: Shift?) {
        guard isStill else { return (stance(a, t), nil) }
        guard t >= a.doing.at else { return (a.from ?? stance(a, t), a.shift) }
        if let shift = a.shift, shift.at >= a.doing.at { return (at(a, t), shift) }
        return (at(a, t), a.from.map { Shift(from: begins(a, $0), at: a.doing.at) } ?? a.shift)
    }

    func acting(_ a: Actor, _ t: Double) -> Stance {
        guard let old = a.from else { return at(a, t) }
        guard t >= a.doing.at else { return old }
        let now = at(a, t), e = 1 - exp(-a.doing.act.snap * (t - a.doing.at))
        if isStill { return still(old, now, t - a.doing.at) }
        if e > 0.999 { return now }
        func mix(_ a: Double, _ b: Double) -> Double { a + (b - a) * e }
        // He weighs something, so he grows and rises from a standstill.
        let k = a.doing.act.snap * (t - a.doing.at), heavy = 1 - (1 + k) * exp(-k)
        let left = Self.short(old.spin)
        return Stance(pose: old.pose.toward(now.pose, e), x: mix(old.x, now.x), y: old.y + (now.y - old.y) * heavy, h: old.h + (now.h - old.h) * heavy, spin: a.doing.act == .tumble ? now.spin : left * (1 - e),
                      opacity: mix(old.opacity, now.opacity), face: now.face, look: now.look, being: now.being)
    }

    private func at(_ a: Actor, _ t: Double) -> Stance {
        let isMe = a.who == .me, m = move(a, t - a.doing.at, t)
        let home = isMe ? mySpot : Self.spot
        let h = m.h ?? (isMe ? (guest == nil ? 118 : 112) : a.build.size)
        return Stance(pose: m.pose, x: m.x ?? home, y: m.y ?? 62, h: isMe && guest != nil && !isHeavy ? min(h, Self.beside) : h, spin: m.spin, opacity: m.opacity, face: m.face ?? m.pose.face, look: m.look, being: !isMe || a.doing.act == .write ? nil : a.doing.act == .home ? kind : a.doing.being)
    }

    private static func striding(_ phase: Double, _ reach: Double, _ pose: Pose) -> Pose {
        pose.with { ($0.legL, $0.legR, $0.hop) = (sin(phase) * reach, sin(phase) * reach, abs(cos(phase)) * reach * 0.16) }
    }

    /// One half of the high five: `side` is which way he leans, and `q` how far his arm is up.
    private func five(_ side: Double, _ q: Double, _ u: Double) -> Pose {
        let near = Arm(56 + 94 * q, -46 + 64 * q, -6 * q)
        var pose = Pose(tilt: side * 10 * q, face: u < 0.45 ? .grin : .laugh)
        if side < 0 { pose.left = near } else { pose.right = near }
        if u > 0.9 {
            (pose.left, pose.right) = (Arm(150, 22), Arm(150, 22))
            pose.hop = isStill ? 0 : abs(sin((u - 0.9) * 7)) * 9
        }
        return pose
    }

    /// `u` is how long they've been at it, and `m` is 0 when nothing should move about.
    private func move(_ a: Actor, _ u: Double, _ t: Double) -> Move {
        let d = a.doing, isMe = a.who == .me, m = isStill ? 0.0 : 1.0, stand = Pose.stand
        func mine(_ h: Double) -> Double? { isMe ? h : nil }
        let there = isMe ? Self.aside : Self.spot
        switch d.act {
        case .home: return isMe ? me(t) : visitor(a, t)
        case .walk:
            let side = d.x == d.x0 ? 1.0 : d.x > d.x0 ? 1 : -1, q = Self.clamp(u / d.lasts, 0, 1)
            if isStill {
                let arrives = abs(d.x0) > 100, leaves = abs(d.x) > 100
                return Move(pose: stand, x: leaves ? d.x0 : d.x, y: 62, opacity: arrives ? Self.ease(u * 3) : leaves ? 1 - Self.ease(u * 3) : 1, face: d.face ?? .happy)
            }
            let x = d.x0 + (d.x - d.x0) * (d.runs ? q : Self.ease(q))
            if a.build.floats { return Move(pose: Self.scene(.gassy).pose.with { $0.tilt = side * 8 }, x: x, y: 50 + sin(u * 5) * 6, face: .happy) }
            let phase = u * (d.sneaks ? 7 : d.runs ? 19 : 11) * a.build.pace, swing = sin(phase)
            var pose = d.runs ? stand.arms(Arm(55 + swing * 38, 70), Arm(55 - swing * 38, 70))
                : d.sneaks ? stand.arms(Arm(118, 40), Arm(118, 40)) : stand.arms(Arm(40 + swing * 18, -30), Arm(40 - swing * 18, -30))
            if q < 1 { pose = Self.striding(phase, d.runs ? 44 : d.sneaks ? 34 : 28, pose) }
            pose.tilt = (q < 1 ? side * (d.runs ? 12 : 5) : 0) + (a.build.sways ? sin(u * 4) * 9 : 0)
            return Move(pose: pose, x: x, y: 62, face: d.face ?? .happy)
        case .run:
            let face: Face = speed > 420 ? .surprised : .grin
            if isStill { return Move(pose: stand.arms(Arm(75, 95), Arm(75, 95)), face: face) }
            let f = Self.clamp(speed / 600, 0.35, 1), phase = wound(d, t) * (isMe ? 1 : 1.25) + (isMe ? 0 : 1.3), swing = sin(phase)
            let pose = Self.striding(phase, 44, stand.arms(Arm(55 + swing * 38, 70), Arm(55 - swing * 38, 70))).with { $0.tilt = direction * f * 13 }
            return Move(pose: pose, x: isMe ? (guest == nil ? 0 : Self.aside) : Self.spot - direction * f * 7 + sin(u * 3) * 4, y: 62, h: mine(112), face: face)
        case .tumble:
            let pose = Pose(left: Arm(120, 10), right: Arm(120, 10), legL: 38, legR: -38, squash: 1.02, face: .surprised)
            return Move(pose: pose, x: isMe ? (guest == nil ? 0 : Self.aside) : -44 + m * sin(u * 5) * 16, y: isMe ? 50 : 34 + m * cos(u * 4) * 16, h: mine(96),
                        spin: m * Self.over(a.who) * wound(d, t), face: .surprised)
        case .dizzy:
            let o = isMe ? 0 : 1.7
            let pose = Pose(left: Arm(40, -20), right: Arm(40, -20), legL: 12, legR: -12, tilt: m * sin(t * 5.9 + o) * 14, face: .surprised)
            return Move(pose: pose, x: (isMe ? (guest == nil ? 0 : Self.aside) : Self.spot + 10) + m * sin(t * 4.3 + o) * 9, y: 62, h: mine(118), look: Point(cos(t * 11 + o) * 7 * m, sin(t * 11 + o) * 8 * m))
        case .sleep: return Move(pose: .sleepy, x: isMe ? 0 : Self.spot, y: 62, h: mine(118))
        case .poke: return Move(pose: d.pull.pose, x: isMe ? nil : d.x0)
        case .cheer: return Move(pose: Pose.cheer.with { $0.hop = m * abs(sin(u * 6.7)) * 18 }, y: 62, h: mine(guest != nil || friend != nil ? 112 : 122), face: .laugh)
        case .panic:
            let swing = m * sin(u * 24)
            let pose = Pose(left: Arm(150 + swing * 22, 10), right: Arm(150 - swing * 22, 10), legL: swing * 30, legR: swing * 30, squash: 1.02, face: .surprised)
            return Move(pose: pose, x: (guest == nil ? 0 : isMe ? 20 : -46) + m * sin(u * 6.2 + (isMe ? 0 : .pi)) * (guest == nil ? 46 : 24), y: 62, h: mine(104))
        case .write:
            return Move(pose: Pose(right: isMe ? Arm(34, 60) : Arm(110, 60), tilt: isMe ? -3 : 8), x: isMe ? (guest == nil ? 0 : Self.aside) : -57, y: 62, h: mine(118),
                        face: u.truncatingRemainder(dividingBy: 5) > 3.6 ? .grin : .happy, look: Point(isMe ? -1 : 3, -7))
        case .tell: return Move(pose: Pose(left: Arm(138, 96, 20), tilt: -7, face: .grin), x: Self.aside, y: 62, h: 112)
        case .hi:
            let arm = Arm(133.6 + m * sin(u * 13) * 13, 44.8)
            return Move(pose: d.isFar || isMe ? Pose(left: arm) : Pose(right: arm), y: 62)
        case .shrug:
            let q = isStill ? 1 : Self.ease(u * 5)
            return Move(pose: Pose(left: Arm(74, 62 * q), right: Arm(74, 62 * q), squash: 1 - 0.05 * q, face: .proud), x: isMe && friend != nil ? 36 : nil, y: 62)
        case .shh: return Move(pose: Pose(right: Arm(66, 146, 8), tilt: 4, squash: 0.95), y: 62, look: Point(0, 0))
        case .yawn:
            let q = isStill ? 1 : sin(Self.clamp(u / 1.5, 0, 1) * .pi)
            return Move(pose: Pose(left: Arm(56 + 90 * q, -46 + 70 * q), right: Arm(56 + 100 * q, -46 + 60 * q), squash: 1 + 0.07 * q, face: q > 0.3 ? .yawn : .sleepy), y: 62)
        case .nudge:
            let side = isMe ? -1.0 : 1, q = m * sin(Self.clamp(u / 0.42, 0, 1) * .pi)
            return Move(pose: Pose(left: .hip, right: .hip, tilt: side * 13 * q, face: .grin), x: there + side * 13 * q, y: 62)
        case .bump:
            let side = isMe ? 1.0 : -1, q = m * sin(Self.clamp(u / 0.6, 0, 1) * .pi)
            return Move(pose: Pose.oh.with { ($0.hop, $0.tilt) = (0, side * 12 * q) }, x: there + side * 9 * q, y: 62)
        case .dance:
            let b = (u - (isMe ? 0 : 0.12)) * 7.2, swing = m * sin(b)
            return Move(pose: Pose(left: Arm(92 + swing * 34, 42), right: Arm(92 - swing * 34, 42), tilt: swing * 9, hop: abs(swing) * 9, face: .laugh), x: there + m * sin(b / 2) * 7, y: 62)
        case .stare: return Move(pose: Pose(left: .hip, right: .hip, tilt: isMe ? -8 : 8, face: .proud), x: isMe ? 20 : -46, y: 62)
        case .hide: return Move(pose: Pull.shy.pose, x: d.x, y: 62)
        case .scratch: return Move(pose: Pose(right: Arm(140 + m * sin(u * 22) * 9, 86, 10), tilt: 5), y: 62, look: Point(3, -5))
        case .tap: return Move(pose: Pose.proud.with { $0.legR = m * abs(sin(u * 9)) * 13 }, y: 62)
        case .stretch:
            let q = isStill ? 1 : sin(Self.clamp(u / 1.4, 0, 1) * .pi)
            return Move(pose: Pose(left: Arm(56 + 104 * q, -46 + 60 * q), right: Arm(56 + 104 * q, -46 + 60 * q), squash: 1 + 0.09 * q, face: .laugh), y: 62)
        case .peer: return Move(pose: Pose(left: d.side < 0 ? Arm(120, 70) : .loose, right: d.side > 0 ? Arm(120, 70) : .loose, tilt: d.side * 11), y: 62, look: Point(d.side * 6, -3))
        case .over: return Move(pose: Pose(right: Arm(30, -20), tilt: isMe ? -12 : 13, face: .surprised), y: 62, look: Point(4, 7))
        // The high five: a run-up, the slap, and a laugh.
        case .slap:
            let q = isStill ? 1 : Self.ease((u - 0.25) / 0.22) * (1 - Self.ease((u - 0.62) / 0.25)), pose = five(isMe ? -1 : 1, q, u)
            if isMe { return Move(pose: pose, x: 46 - 10 * q, y: 62, h: tall) }
            // Whatever size he is, he jumps until the hands meet.
            let mine = Self.handTip(five(-1, 1, 0.5), right: false), his = Self.handTip(five(1, 1, 0.5), right: true)
            let k = tall / Self.height, g = a.build.size / Self.height
            let x = 36 + (mine.x - Self.feet.x) * k - (his.x - Self.feet.x) * g, y = 62 + (mine.y - Self.feet.y) * k - (his.y - Self.feet.y) * g
            return Move(pose: pose, x: -54 + (x + 54) * q, y: 62 + (y - 62) * q)
        case .pop:
            if isStill { return Move(pose: .cheer, x: -54, y: 62, opacity: Self.ease(u * 4)) }
            let q = Self.clamp(u / 0.4, 0, 1)
            return Move(pose: Pose.cheer.with { ($0.legL, $0.legR) = (16 * (1 - q), -16 * (1 - q)) }, x: -54, y: 170 - 108 * (1 - (1 - q) * (1 - q)) - 34 * sin(q * .pi), face: .laugh)
        // Down he goes: a crouch, a hop, and out through the bottom.
        case .jump:
            let x = !isMe ? Self.spot : guest != nil || friend != nil ? 36.0 : 0
            if isStill { return Move(pose: .cheer, x: x, y: 62, h: mine(112), opacity: 1 - Self.ease(u * 4)) }
            let q = Self.clamp((u - 0.24) / 0.42, 0, 1), fall = (q - 0.55) / 0.45
            let y = q < 0.55 ? 62 - 74 * sin(min(1, q * 1.35) * .pi * 0.74) : 62 - 54 * (1 - q) / 0.45 + 230 * fall * fall
            return Move(pose: Pose.cheer.with { ($0.legR, $0.squash) = (-10, u < 0.24 ? 1 - 0.26 * Self.ease(u / 0.24) : 1.12) }, x: x, y: y, h: mine(110), face: .laugh)
        case .climb:
            if isStill { return Move(pose: .cheer, y: 62, h: 112, opacity: Self.ease(u * 4)) }
            let q = Self.ease((u - 0.35) / 0.4)
            return Move(pose: Pose(left: Arm(150 - 60 * q, 30), right: Arm(150 - 60 * q, 30), squash: 1 + 0.1 * sin(q * .pi), face: u < 0.5 ? .surprised : .laugh), x: guest == nil ? 0 : Self.aside, y: 150 - 52 * Self.ease(u / 0.25) - 36 * q, h: 112)
        // Four ways to arrive.
        case .drip, .peek, .slide, .fly:
            if isStill { return Move(pose: stand, y: 62, h: 118, opacity: Self.ease(u * 3)) }
            return arrival(d.act, u)
        }
    }

    private func arrival(_ act: Act, _ u: Double) -> Move {
        switch act {
        case .peek:
            let up = u >= 1.15, y = up ? 110 - 48 * Self.ease((u - 1.15) / 0.25) : 172 - 62 * Self.ease(u / 0.4)
            let pose = Pose(left: Arm(120, 70), right: Arm(120, 70), hop: up ? sin(Self.clamp((u - 1.15) / 0.4, 0, 1) * .pi) * 16 : 0)
            return Move(pose: pose, x: 0, y: y, h: 118, face: up ? .laugh : .surprised, look: up ? nil : Point(u < 0.75 ? -6 : 6, -2))
        case .slide:
            let left = 1 - Self.clamp(u / 0.6, 0, 1), away = left * left
            let pose = Pose(left: Arm(110, 20), right: Arm(110, 20), legL: 26, legR: -8, tilt: -20 * away + (u > 0.6 ? 6 * exp(-6 * (u - 0.6)) : 0))
            return Move(pose: pose, x: 190 * away, y: 62, h: 118, face: .grin)
        case .fly:
            let q = Self.ease(u / 0.85)
            return Move(pose: Pose(left: Arm(150, 10), right: Arm(96, -4), legL: 20, legR: -30, tilt: 28 * (1 - q)), x: -190 * (1 - q), y: 62 - 46 * sin(q * .pi), h: 118, face: .grin)
        default:
            let q = Self.clamp(u / 0.5, 0, 1)
            return Move(pose: Pose.cheer.with { $0.squash = q < 1 ? 1.3 - 0.2 * q : 1 }, x: 0, y: q < 1 ? -70 + 132 * q * q : 62, h: q < 1 ? 70 + 48 * q : 118, face: u < 0.9 ? .surprised : .laugh)
        }
    }

    /// Him, being whatever the wheel's turned to.
    private func me(_ t: Double) -> Move {
        let c = Self.scene(kind)
        guard settled > 0 || isStill else { return Move(pose: .stand, x: guest == nil ? 0 : Self.aside, y: 62, h: guest == nil ? 118 : 112) }
        var pose = c.pose, x = c.x, y = c.y, face: Face?
        let w = settled > 0 ? t - settled : 0
        if !isStill {
            switch kind {
            case .gassy: y += sin(t * 1.67) * 7
            case .spicy: pose.hop = abs(sin(t * 5.9)) * 20
            case .coffee: x += sin(t * 45) * 1.6
            case .beer: pose.tilt = 7 + sin(t * 1.67) * 6
            case .goodOl: pose.left.raise += sin(t * 5.3) * 9
            default: break
            }
        }
        // He's waiting, so he does what people do: arms down, a wave now and then, a sip.
        let p = w.truncatingRemainder(dividingBy: 11), down = w < 4 ? 0 : Self.ease((w - 4) / 0.4) * Self.ease((p - 2.4) / 0.4) * (1 - Self.ease((p - 10.6) / 0.4))
        if down > 0, [.goodOl, .splash, .explosive, .gassy, .perfect, .brick].contains(kind) {
            var rested = pose.arms(.loose, .loose)
            if kind == .perfect || kind == .brick { rested.tilt = 0 } else { (rested.legL, rested.legR) = (0, 0) }
            pose = pose.toward(rested, down)
        }
        if c.holds, w > 2 {
            let q = isStill ? 0 : Self.ease(sin(Self.clamp(w.truncatingRemainder(dividingBy: 6.5) - 3, 0, 1.5) / 1.5 * .pi) * 1.4)
            pose.right = Arm(pose.right.raise - 26 * q, pose.right.bend + 62 * q)
            pose.tilt -= 5 * q
            if q > 0.5 { face = .sleepy }
        }
        // After the joke has landed, he doesn't hold the face for ever.
        if w > 4, face == nil, [.baby, .watery, .coffee, .stanky, .spicy, .explosive, .gassy].contains(kind), w.truncatingRemainder(dividingBy: 9) < 6 { face = .happy }
        guard guest != nil, !c.isHeavy else { return Move(pose: pose, x: x, y: y, h: c.h, face: face) }
        return Move(pose: pose, x: besides.x, y: y, h: besides.h, face: face)
    }

    /// Company, making of it what they will.
    private func visitor(_ a: Actor, _ t: Double) -> Move {
        let u = t - settled - a.slow, hasSeen = settled > 0 && u > 0, r = Self.reaction(kind), p = u.truncatingRemainder(dividingBy: 11)
        // He takes it in, settles down, and every so often it gets him again.
        let wild = !hasSeen ? 0 : Self.ease((u < 3.2 ? u : p) / 0.3) * (1 - Self.ease(((u < 3.2 ? u - 2.8 : p - 2)) / 0.4))
        var pose = r, x = Self.spot, y = 62.0, h: Double?
        if wild > 0, !isStill {
            switch kind {
            case .perfect:
                let clap = Arm(118 + sin(u * 15) * 12, 38)
                (pose.left, pose.right, pose.hop) = (clap, clap, abs(sin(u * 7.5)) * 5)
            case .brick: pose.right = Arm(92 + max(0, sin(u * 11)) * 16, 20)
            case .spicy: pose.right = Arm(96 + sin(u * 24) * 22, 50)
            default: break
            }
        }
        pose = Pose(tilt: hasSeen ? r.tilt * 0.4 * Self.ease(u / 0.3) : 0).toward(pose, wild)
        if wild < 0.5 { pose.face = .happy }
        if !isStill {
            if a.build.sways || hasSeen && kind == .beer { pose.tilt += sin(t * 2.1 + 1) * 7 }
            if a.build.shakes { x += sin(t * 41) * 1.2 }
        }
        if a.build.floats { y = 54 + (isStill ? 0 : sin(t * 1.9) * 5) }
        if settled > 0 {
            if kind == .giant { (x, h) = (-74, a.build.size * 0.86) }
            if kind == .explosive { x -= 14 * wild }
            if kind == .splash { y = 66 }
        }
        return Move(pose: pose, x: x, y: y, h: h)
    }
}
