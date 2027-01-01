#if canImport(Darwin)
import Darwin
#elseif canImport(Android)
import Android
#elseif canImport(Glibc)
import Glibc
#elseif canImport(WASILibc)
import WASILibc
#endif

/// How one kind becomes the next. Whatever changes on stage sets off from what's on screen at that moment, so nothing cuts, even
/// when the wheel is stopped or turned back halfway.
extension Show {
    /// Something on its way to being something else.
    struct Moving<Value: Sendable & Equatable>: Sendable, Equatable {
        var from: Value, to: Value, at = -9.0
        init(_ value: Value) { (from, to) = (value, value) }
    }

    /// Where somebody was, and how they looked, when what they should be doing changed under them.
    struct Shift: Sendable, Equatable { var from: Stance, at: Double, turned = 0.0 }

    /// What comes with a kind: his clouds, his bricks, his cup. How much of it is there, from 0 to 1.
    struct Prop: Sendable, Equatable { var kind: PooType, there: Moving<Double> }

    /// Off gently, quickly on, and gently in. Done in about half a second.
    static func settle(_ u: Double) -> Double { u <= 0 ? 0 : u > 0.7 ? 1 : 1 - (1 + 13 * u) * exp(-13 * u) }

    func now(_ value: Moving<Double>, _ t: Double) -> Double { value.from + (value.to - value.from) * (isStill ? Self.ease((t - value.at) / 0.4) : Self.settle(t - value.at)) }
    /// Behind him, for each kind.
    func backdrop(_ t: Double) -> Color {
        let u = isStill ? Self.ease((t - tint.at) / 0.4) : Self.settle(t - tint.at), (a, b) = (tint.from.hex, tint.to.hex)
        func mix(_ by: UInt32) -> UInt32 { UInt32(Self.clamp((Double(a >> by & 255) * (1 - u) + Double(b >> by & 255) * u).rounded(), 0, 255)) << by }
        return u >= 1 || a == b ? tint.to : Color(mix(16) | mix(8) | mix(0))
    }
    /// How much of this one's things are out.
    func there(_ kind: PooType, _ t: Double) -> Double { props.first { $0.kind == kind }.map { now($0.there, t) } ?? 0 }

    /// How much of the name tag is out. It goes quicker than it comes, to be gone before he's as big as he's going to be.
    func tagged(_ t: Double) -> Double { named.to == 0 && !isStill ? named.from * (1 - Self.ease((t - named.at) / 0.12)) : now(named, t) }

    /// Whose things belong on stage.
    private var wanted: PooType? { settled > 0 && ![.out, .send, .asleep, .write].contains(phase) && me.doing.act != .sleep ? kind : nil }

    /// Anything done to the show goes through here. Whatever it changed under somebody, they get there from where they were.
    mutating func smoothly<T>(_ t: Double, _ go: (inout Show) -> T) -> T {
        let was = all.map { ($0.who, $0.seed, stance($0, t)) }
        let done = go(&self)
        guard t.isFinite else { return done }
        for (who, seed, old) in was {
            guard let a = one(who), a.seed == seed else { continue }
            let new = stance(a, t)
            if new.face != old.face, new.face != .sleepy { alter(who) { $0.shutUntil = max($0.shutUntil, t + 0.09) } }
            // Coming back on from the other side isn't a move to be shown.
            guard isOn(old), isOn(acting(a, t)) else { continue }
            let turned = isStill ? 0 : Self.short(old.spin - new.spin)
            guard Self.isApart(old, new) || abs(turned) > 1 || isStill && Self.isAnother(old, new) else { continue }
            alter(who) { $0.shift = Shift(from: old, at: t, turned: turned) }
        }
        let color = phase == .send ? Color(0x61AFAE) : Self.color(of: kind)
        if color != tint.to { tint = { var new = Moving(color); (new.from, new.at) = (backdrop(t), t); return new }() }
        let wanted = self.wanted
        if let wanted, !props.contains(where: { $0.kind == wanted }) { props.append(Prop(kind: wanted, there: Moving(0))) }
        for i in props.indices {
            let to = props[i].kind == wanted ? 1.0 : 0
            guard props[i].there.to != to else { continue }
            // On his way in, his things wait for him.
            let from = now(props[i].there, t)
            props[i].there = { var new = Moving(to); (new.from, new.at) = (from, max(t, to == 1 ? settled : t)); return new }()
        }
        props = props.filter { $0.there.to != 0 || now($0.there, t) > 0 }
        let isNamed = names ? 1.0 : 0
        // It waits for him to be out of its way.
        if named.to != isNamed { named = { var new = Moving(isNamed); (new.from, new.at) = (tagged(t), t + isNamed * 0.45); return new }() }
        return done
    }

    /// With Reduce Motion he can be on stage and on his way in, and not to be seen yet.
    private func isOn(_ s: Stance) -> Bool { (isStill || s.opacity > 0.02) && abs(s.x) < 150 && s.y - s.h < 105 }
    /// One kind and then the next, however alike they stand.
    private static func isAnother(_ a: Stance, _ b: Stance) -> Bool { a.being != nil && b.being != nil && a.being != b.being }
    private static func isApart(_ a: Stance, _ b: Stance) -> Bool {
        func far(_ x: Double, _ y: Double, _ by: Double) -> Bool { abs(x - y) > by }
        func far(_ x: Arm, _ y: Arm) -> Bool { far(x.raise, y.raise, 2) || far(x.bend, y.bend, 2) || far(x.wrist, y.wrist, 2) || far(x.hand, y.hand, 0.1) }
        return far(a.x, b.x, 0.5) || far(a.y, b.y, 0.5) || far(a.h, b.h, 0.5) || far(a.opacity, b.opacity, 0.03) || far(a.pose.left, b.pose.left) || far(a.pose.right, b.pose.right)
            || far(a.pose.legL, b.pose.legL, 2) || far(a.pose.legR, b.pose.legR, 2) || far(a.pose.tilt, b.pose.tilt, 1) || far(a.pose.hop, b.pose.hop, 1) || far(a.pose.squash, b.pose.squash, 0.01)
    }

    /// Part of the way from one stance to another.
    func between(_ old: Stance, _ now: Stance, _ e: Double) -> Stance {
        func mix(_ a: Double, _ b: Double) -> Double { a + (b - a) * e }
        return Stance(pose: old.pose.toward(now.pose, e), x: mix(old.x, now.x), y: mix(old.y, now.y), h: mix(old.h, now.h), spin: now.spin, opacity: mix(old.opacity, now.opacity), face: now.face, look: now.look, being: now.being)
    }

    /// With Reduce Motion nobody slides, grows or shrinks. When he's another kind he's gone for a moment, and there again as that one.
    /// If he's only changing how he stands, he gets there gently on the spot. Standing somewhere else, he's in both places as one gives way
    /// to the other, and never gone.
    func still(_ old: Stance, _ now: Stance, _ u: Double) -> Stance {
        guard u < 0.4 else { return now }
        if Self.isAnother(old, now) {
            // The less of him there is, the sooner he's gone.
            let gone = 0.16 * old.seen
            return u < gone ? old.faded(1 - Self.ease(u / gone)) : now.faded(Self.ease((u - gone) / 0.24))
        }
        var out = now
        if abs(old.x - now.x) < 6, abs(old.y - now.y) < 6, abs(old.h - now.h) < 9 {
            let to = old.pose.toward(now.pose, Self.ease(u / 0.4))
            (out.pose.left, out.pose.right, out.pose.legL, out.pose.legR, out.pose.tilt, out.pose.squash) = (to.left, to.right, to.legL, to.legR, to.tilt, to.squash)
            // Caught on his way in, he carries on.
            let e = Self.ease(u / 0.24)
            out.opacity = old.opacity * (1 - e) + now.opacity * e
            out.past = old.faded(1 - e).past + now.faded(e).past
        } else {
            let e = Self.ease(u / 0.4)
            out = now.faded(e)
            out.past = old.faded(1 - e).layers + out.past
        }
        return out
    }

    /// Each kind's things have a way of their own to come and go: `q` is how much of them is there, and `i` which piece it is of how
    /// many. In the measure he stands in.
    static func arrives(_ kind: PooType, _ q: Double, _ i: Int, of count: Int) -> (at: Transform, seen: Double) {
        func grown(_ x: Double, _ y: Double, _ by: Double) -> Transform { .move(x, y) * .scale(by, by) * .move(-x, -y) }
        switch kind {
        // Clouds puff up, and shadows spread.
        case .gassy: return (grown(0, 84, 0.4 + 0.6 * q), clamp(q * 2, 0, 1))
        case .baby: return (grown(0, 58, 0.2 + 0.8 * q), q)
        // The wall goes up from the bottom, a row at a time.
        case .brick:
            let row = Double(i * 5 / max(1, count)), own = clamp(q * 3 - (4 - row) * 0.5, 0, 1)
            return (.move(0, -34 * (1 - own)), own)
        case .perfect: return (.scale(0.3 + 0.7 * q, 0.3 + 0.7 * q), q)
        case .watery: return i == count - 1 ? (grown(0, 62, 0.2 + 0.8 * q), q) : (.move(0, -20 * (1 - q)), q)
        case .stanky: return (.move(0, 14 * (1 - q)), q)
        case .splash: return (.move(0, 92 * (1 - q)), clamp(q * 3, 0, 1))
        case .spicy: return (.move(0, 78) * .scale(0.6 + 0.4 * q, q) * .move(0, -78), clamp(q * 3, 0, 1))
        case .explosive: return (.scale(0.1 + 0.9 * q, 0.1 + 0.9 * q), clamp(q * 2, 0, 1))
        case .coffee, .beer: return (.scale(0.2 + 0.8 * q, 0.2 + 0.8 * q), clamp(q * 2, 0, 1))
        case .giant, .goodOl, .pizza, .warning: return (Transform(), q)
        }
    }
}
