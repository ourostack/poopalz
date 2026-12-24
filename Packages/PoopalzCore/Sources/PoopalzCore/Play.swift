import Foundation

/// One thing on a drop's live screen, as whoever touched it last left it. Everything after that touch is worked out the
/// same way on every phone (``PlayField``), so only touches travel. Places run 0 to 1 across the screen, whatever its size.
public struct PlayThing: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var kind: PooType
    /// Counts up each time somebody touches it. The highest wins, so every phone agrees on the last touch.
    public var n: Int
    /// The seat of whoever touched it last. The sender's is 0.
    public var by: Int
    public var x: Double
    public var y: Double
    /// Screens per second.
    public var vx: Double
    public var vy: Double
    /// In somebody's fingers, so it doesn't fall.
    public var held: Bool
    /// Seconds since that touch.
    public var age: Double

    public init(id: String, kind: PooType, n: Int = 1, by: Int = 0, x: Double, y: Double, vx: Double = 0, vy: Double = 0, held: Bool = false, age: Double = 0) {
        (self.id, self.kind, self.n, self.by, self.held, self.age) = (id, kind, n, by, held, age)
        (self.x, self.y) = (min(1, max(0, x)), min(1, max(0, y)))
        (self.vx, self.vy) = (min(Self.fastest, max(-Self.fastest, vx)), min(Self.fastest, max(-Self.fastest, vy)))
    }

    static let fastest = 6.0

    static func newID() -> String { String(format: "%08x", UInt32.random(in: .min ... .max)) }
}

/// Somebody on the live screen. They have a name only if they're your pal.
public struct PlayPerson: Codable, Sendable, Equatable, Identifiable {
    public var seat: Int
    public var name: String?
    public var id: Int { seat }

    public init(seat: Int, name: String? = nil) { (self.seat, self.name) = (seat, name) }
}

/// What a phone on the live screen tells the others.
public enum PlaySaid: Sendable, Equatable {
    /// A thing was touched. `chucked` when it's a new one, which is all the server counts.
    case put(PlayThing, chucked: Bool)
    /// Everything that's there, for somebody who has just come in.
    case all([PlayThing], to: Int)
    case bye
}

/// What a phone on the live screen hears.
public enum PlayHeard: Sendable, Equatable {
    /// You're in: your seat, what the drop was, and who else is here.
    case hi(you: Int, kind: PooType, people: [PlayPerson])
    case came(PlayPerson)
    case left(seat: Int)
    case put(PlayThing)
    case all([PlayThing])
    /// Somebody here has just dropped one as well.
    case too(PlayPerson, PooType)
    /// The sender has gone.
    case over
}

extension PlaySaid: Encodable {
    private enum Key: String, CodingKey { case t, thing, things, to, chucked }

    public func encode(to encoder: any Encoder) throws {
        var body = encoder.container(keyedBy: Key.self)
        switch self {
        case .put(let thing, let chucked):
            try body.encode("put", forKey: .t)
            try body.encode(thing, forKey: .thing)
            if chucked { try body.encode(true, forKey: .chucked) }
        case .all(let things, let to):
            try body.encode("all", forKey: .t)
            try body.encode(things, forKey: .things)
            try body.encode(to, forKey: .to)
        case .bye:
            try body.encode("bye", forKey: .t)
        }
    }
}

extension PlayHeard: Decodable {
    private enum Key: String, CodingKey { case t, you, kind, people, seat, name, thing, things }

    public init(from decoder: any Decoder) throws {
        let body = try decoder.container(keyedBy: Key.self)
        func person() throws -> PlayPerson { PlayPerson(seat: try body.decode(Int.self, forKey: .seat), name: try body.decodeIfPresent(String.self, forKey: .name)) }
        switch try body.decode(String.self, forKey: .t) {
        case "hi": self = .hi(you: try body.decode(Int.self, forKey: .you), kind: try body.decode(PooType.self, forKey: .kind), people: try body.decode([PlayPerson].self, forKey: .people))
        case "came": self = .came(try person())
        case "left": self = .left(seat: try body.decode(Int.self, forKey: .seat))
        case "put": self = .put(try body.decode(PlayThing.self, forKey: .thing))
        case "all": self = .all(try body.decode([PlayThing].self, forKey: .things))
        case "too": self = .too(try person(), try body.decode(PooType.self, forKey: .kind))
        case "over": self = .over
        case let other: throw DecodingError.dataCorruptedError(forKey: .t, in: body, debugDescription: "Unknown message \(other)")
        }
    }
}

/// A phone's open line to a drop's live screen. `heard` ends when the line drops or closes.
public protocol PlayLine: Sendable {
    var heard: AsyncStream<PlayHeard> { get }
    /// Lost quietly if the line has dropped. After `bye` it closes.
    func say(_ said: PlaySaid)
    /// Hangs up without a goodbye, so the others wait a little for you.
    func close()
}

/// The things on the screen and how they fly, bounce and come to rest. It moves in fixed steps from each thing's last
/// touch, so two phones that know the same touches show the same picture, whatever their frame rate or size.
public struct PlayField: Sendable {
    /// Where a thing is now.
    public struct Spot: Sendable, Equatable, Identifiable {
        public var id: String
        public var kind: PooType
        public var x: Double
        public var y: Double
        /// In radians.
        public var turn: Double
        public var held: Bool
        /// How hard it has just landed, fading to 0, to squash it with.
        public var squash: Double
        /// Screens per second.
        public var speed: Double
        public var by: Int
        public var n: Int
        /// How big to draw it against the usual size.
        public var size: Double
    }

    private struct Body: Sendable {
        var thing: PlayThing
        /// When it was touched, on this phone's clock.
        var touched: Double
        var steps = 0
        var x: Double, y: Double, vx: Double, vy: Double
        var turn: Double
        var squash = 0.0
        var resting = false

        init(_ thing: PlayThing, now: Double) {
            self.thing = thing
            touched = now - thing.age
            (x, y, vx, vy) = (thing.x, thing.y, thing.vx, thing.vy)
            turn = PlayField.lean(thing.id)
        }
    }

    /// More than this and the oldest gets chucked again, which fills the screen without slowing anybody's phone.
    public static let most = 60
    static let step = 1.0 / 120
    private static let gravity = 3.2
    private var bodies: [Body] = []
    /// This phone's clock, in seconds.
    private var now = 0.0

    public init() {}

    public var isEmpty: Bool { bodies.isEmpty }
    public var count: Int { bodies.count }
    /// Whether anything still has somewhere to go. Something held only moves when its holder does.
    public var isMoving: Bool { bodies.contains { !$0.resting && !$0.thing.held } }

    /// In the order they're drawn: whatever was touched last is on top.
    public var spots: [Spot] {
        bodies.map { body in
            Spot(id: body.thing.id, kind: body.thing.kind, x: body.x, y: body.y, turn: body.turn, held: body.thing.held, squash: body.squash,
                 speed: (body.vx * body.vx + body.vy * body.vy).squareRoot(), by: body.thing.by, n: body.thing.n, size: 0.85 + 0.5 * Self.chance(body.thing.id, 1))
        }
    }

    public func thing(_ id: String) -> PlayThing? { bodies.first { $0.thing.id == id }?.thing }

    /// Everything there, with how long ago each was touched, for somebody who has just come in.
    public func all() -> [PlayThing] {
        bodies.map { body in
            var thing = body.thing
            thing.age = min(1000, max(0, now - body.touched))
            return thing
        }
    }

    /// Takes a touch, this phone's or another's. An older one than it has is ignored.
    public mutating func put(_ thing: PlayThing) {
        if let index = bodies.firstIndex(where: { $0.thing.id == thing.id }) {
            let last = bodies[index].thing
            guard (thing.n, thing.by) > (last.n, last.by) else { return }
            bodies.remove(at: index)
        }
        bodies.append(Body(thing, now: now))
    }

    /// Lets go of whatever somebody who has gone was holding.
    public mutating func letGo(seat: Int) { letGo { $0 == seat } }

    /// Lets go of whatever is held by anybody but these.
    public mutating func letGo(except seats: Set<Int>) { letGo { !seats.contains($0) } }

    private mutating func letGo(_ gone: (Int) -> Bool) {
        for index in bodies.indices where bodies[index].thing.held && gone(bodies[index].thing.by) {
            bodies[index].thing.held = false
            bodies[index].thing.age = 0
            bodies[index].touched = now
            bodies[index].steps = 0
        }
    }

    /// A new thing on its way from the bottom of the screen to where you tapped. When the screen is full, it's the oldest again.
    public func chuck(_ kind: PooType, to x: Double, _ y: Double, by seat: Int) -> PlayThing {
        let from = min(0.95, max(0.05, x + Double.random(in: -0.2...0.2)))
        // Just enough speed to top out where the finger is, so it hangs there for a moment.
        let rise = max(0.15, 1 - y)
        let up = (2 * Self.gravity * rise).squareRoot()
        let sideways = (x - from) / (up / Self.gravity)
        let recycled = bodies.count >= Self.most ? bodies.first { !$0.thing.held }?.thing : nil
        return PlayThing(id: recycled?.id ?? PlayThing.newID(), kind: kind, n: (recycled?.n ?? 0) + 1, by: seat, x: from, y: 1, vx: sideways, vy: -up)
    }

    /// Something falling in from the top, for the moment you drop.
    public static func falling(_ kind: PooType, by seat: Int = 0) -> PlayThing {
        PlayThing(id: PlayThing.newID(), kind: kind, by: seat, x: .random(in: 0.08...0.92), y: 0, vx: .random(in: -0.5...0.5), vy: .random(in: 0...0.8))
    }

    /// The nearest thing to a point, if it's within `reach`, measured in points on a screen of this size.
    public func nearest(to x: Double, _ y: Double, in size: (width: Double, height: Double), reach: Double) -> String? {
        var best: (id: String, distance: Double)?
        // The one on top wins a tie, so the newest first.
        for body in bodies.reversed() {
            let across = (body.x - x) * size.width
            let down = (body.y - y) * size.height
            let distance = (across * across + down * down).squareRoot()
            if distance <= reach, distance < best?.distance ?? .infinity { best = (body.thing.id, distance) }
        }
        return best?.id
    }

    /// Picks it up, carries it or lets it go: the same thing, touched once more.
    public func touched(_ id: String, by seat: Int, at x: Double, _ y: Double, vx: Double = 0, vy: Double = 0, held: Bool) -> PlayThing? {
        guard let last = thing(id) else { return nil }
        return PlayThing(id: id, kind: last.kind, n: last.n + 1, by: seat, x: x, y: y, vx: vx, vy: vy, held: held)
    }

    /// Moves everything on to `time`, in seconds on this phone's clock. With `still`, for Reduce Motion, everything goes
    /// straight to where it will come to rest.
    public mutating func advance(to time: Double, still: Bool = false) {
        now = max(now, time)
        for index in bodies.indices where !bodies[index].resting && !bodies[index].thing.held {
            let due = still ? Int.max : Int((now - bodies[index].touched) / Self.step)
            while bodies[index].steps < due, !bodies[index].resting { Self.move(&bodies[index]) }
            if still { bodies[index].squash = 0 }
        }
    }

    private static func move(_ body: inout Body) {
        body.steps += 1
        body.squash = max(0, body.squash - 4 * step)
        // Rests by itself in the end, however it got there.
        if body.steps > 120 * 12 { return rest(&body) }
        body.vy += gravity * step
        body.x += body.vx * step
        body.y += body.vy * step
        body.turn += body.vx * 7 * step
        if body.x < 0.05 || body.x > 0.95 {
            body.x = min(0.95, max(0.05, body.x))
            body.squash = max(body.squash, min(1, body.vx.magnitude / 3))
            body.vx *= -0.72
        }
        if body.y < 0.04, body.vy < 0 {
            body.y = 0.04
            body.squash = max(body.squash, min(1, body.vy.magnitude / 3))
            body.vy *= -0.6
        }
        // Each lands at a height of its own, so they heap up instead of lining up.
        let floor = floor(body.thing.id)
        if body.y >= floor, body.vy > 0 {
            body.y = floor
            body.squash = max(body.squash, min(1, body.vy / 2.5))
            body.vx *= 0.8
            body.vy *= -0.55
            if body.vy.magnitude < 0.12, body.vx.magnitude < 0.02 { rest(&body) }
        }
    }

    private static func rest(_ body: inout Body) {
        (body.y, body.vx, body.vy, body.squash, body.resting) = (floor(body.thing.id), 0, 0, 0, true)
    }

    static func floor(_ id: String) -> Double { 0.97 - 0.16 * chance(id, 0) }
    private static func lean(_ id: String) -> Double { (chance(id, 2) - 0.5) * 0.9 }

    /// A number from 0 to 1 that's the same for one thing on every phone.
    private static func chance(_ id: String, _ which: Int) -> Double {
        let bits = UInt32(id, radix: 16) ?? 0
        return Double((bits >> UInt32(which * 10)) & 0x3FF) / 1023
    }
}
