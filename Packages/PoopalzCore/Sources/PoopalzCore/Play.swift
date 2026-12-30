import Foundation

/// One thing on a loo's screen, as whoever touched it last left it. Everything after that touch is worked out the
/// same way on every phone (``PlayField``), so only touches travel. Places run 0 to 1 across the screen, whatever its size.
public struct PlayThing: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var kind: PooType
    /// What to draw instead of the kind, when somebody picked one.
    public var emoji: String?
    /// Or a picture. Whoever can't see it sees the kind.
    public var picture: String?
    /// Counts up each time somebody touches it. The highest wins, so every phone agrees on the last touch.
    public var n: Int
    /// The seat of whoever touched it last.
    public var by: Int
    public var x: Double
    public var y: Double
    /// Screens per second.
    public var vx: Double
    public var vy: Double
    /// In somebody's fingers, so it doesn't fall.
    public var held: Bool
    /// Let go of by a finger that had it, so it counts if it goes in the 🚽. Nil for one that's only been chucked.
    public var thrown: Bool?
    /// Seconds since that touch.
    public var age: Double
    /// How many flushes there had been. After the next one it's gone.
    public var f: Int

    public init(id: String, kind: PooType, emoji: Chosen? = nil, n: Int = 1, by: Int = 0, x: Double, y: Double, vx: Double = 0, vy: Double = 0, held: Bool = false, thrown: Bool? = nil, age: Double = 0, f: Int = 0) {
        (self.id, self.kind, self.n, self.by, self.held, self.thrown, self.age, self.f) = (id, kind, n, by, held, thrown, age, f)
        (self.emoji, picture) = (emoji?.picture == nil ? emoji?.emoji : nil, emoji?.picture)
        (self.x, self.y) = (min(1, max(0, x)), min(1, max(0, y)))
        (self.vx, self.vy) = (min(Self.fastest, max(-Self.fastest, vx)), min(Self.fastest, max(-Self.fastest, vy)))
    }

    public var chosen: Chosen? { picture.map(Chosen.init(picture:)) ?? emoji.map { Chosen($0) } }

    static let fastest = 6.0

    public static func newID() -> String {
        var chance = SystemRandomNumberGenerator()
        return newID(using: &chance)
    }

    static func newID(using chance: inout some RandomNumberGenerator) -> String { String(format: "%08x", UInt32.random(in: .min ... .max, using: &chance)) }
}

/// Chance that comes out the same every time from the same start (SplitMix64), for a picture that has to match the last one.
public struct SameChance: RandomNumberGenerator {
    private var state: UInt64

    public init(_ start: UInt64) { state = start }

    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// Somebody in the loo, as this phone may see them.
public struct PlayPerson: Codable, Sendable, Equatable, Identifiable {
    public var seat: Int
    /// 0 to 7, one of Ouro's avatar colours.
    public var hue: Int
    /// They're pooping. If not, they came in to keep somebody company.
    public var poo: Bool
    /// Their phone has gone, but their place is kept.
    public var asleep: Bool
    /// Only if they're your pal.
    public var name: String?
    /// What they dropped, if you were told.
    public var kind: PooType?
    /// The picture they drew of it.
    public var picture: String?
    /// The pal of yours they came through, for somebody you don't know.
    public var pal: String?
    /// The pal you came to see after they'd flushed: they're back.
    public var host: Bool?
    public var id: Int { seat }

    public init(seat: Int, hue: Int = 0, poo: Bool = false, asleep: Bool = false, name: String? = nil, kind: PooType? = nil, picture: String? = nil, pal: String? = nil, host: Bool? = nil) {
        (self.seat, self.hue, self.poo, self.asleep, self.name, self.kind, self.picture, self.pal, self.host) = (seat, hue, poo, asleep, name, kind, picture, pal, host)
    }
}

/// A pal who came in to your loo after you'd flushed, and what they chucked in for you to find.
public struct LateVisit: Codable, Sendable, Equatable {
    public struct Thing: Codable, Sendable, Equatable {
        public var id: String
        public var kind: PooType
        public var emoji: String?
        public var picture: String?
        public var chosen: Chosen? { picture.map(Chosen.init(picture:)) ?? emoji.map { Chosen($0) } }

        public init(id: String, kind: PooType, emoji: String? = nil, picture: String? = nil) {
            (self.id, self.kind, self.emoji, self.picture) = (id, kind, emoji, picture)
        }
    }

    /// The poo they came for, and its kind.
    public var dropID: String
    public var type: PooType
    public var from: PersonRef
    public var came: Date
    /// When they last chucked one in, as the API wrote it. It goes back unchanged to say what you've seen.
    public var left: String
    public var things: [Thing]
    /// They're in there with you now.
    public var here: Bool?

    private enum CodingKeys: String, CodingKey { case dropID = "dropId", type, from, came, left, things, here }

    public init(dropID: String, type: PooType, from: PersonRef, came: Date, left: String, things: [Thing] = [], here: Bool? = nil) {
        (self.dropID, self.type, self.from, self.came, self.left, self.things, self.here) = (dropID, type, from, came, left, things, here)
    }
}

/// Who you can share a loo with. Older versions of the app ask for only pals.
public enum Company: String, Codable, Sendable { case pals, anyone }

/// What a phone in the loo tells the others.
public enum PlaySaid: Sendable, Equatable {
    /// A thing was touched. `chucked` when it's a new one, which is all the server counts.
    case put(PlayThing, chucked: Bool)
    /// Things that are there, for one seat, or for everybody.
    case all([PlayThing], to: Int?)
    /// How many you've got in the 🚽 so far. The loo adds everybody's up, so saying it twice changes nothing.
    case scored(Int)
    /// You got somebody in the face.
    case splat(Int)
    case bye
}

/// What a phone in the loo hears.
public enum PlayHeard: Sendable, Equatable {
    /// You're in: your seat, which loo, how many flushes it has had, everybody here, you too, your own drop if you're
    /// pooping, how many you've all got in the 🚽, how many of those were yours, and the pal you came to see if they'd flushed.
    case hi(you: Int, loo: String, f: Int, people: [PlayPerson], drop: String? = nil, score: Int = 0, mine: Int = 0, late: String? = nil)
    /// Everybody here, whenever that changes, and your own drop if you're pooping.
    case who([PlayPerson], drop: String? = nil)
    case put(PlayThing)
    case all([PlayThing])
    /// Somebody has just come in, and this phone is the one to show them what's there.
    case hand(to: Int)
    /// Somebody pooping is done, or got the one in that filled the 🚽, and everything goes down the pan.
    case flush(by: Int, f: Int, full: Int? = nil)
    /// How many you've all got in the 🚽.
    case score(Int)
    case splat(by: Int, to: Int)
    /// A pal who isn't here reacted to your poo.
    case react(name: String, emoji: Chosen, at: Date)
    /// Nobody pooping is left, or this phone has to go.
    case over
    /// Your place is on another phone of yours now, or in another loo.
    case moved
    /// You flushed, on another phone of yours.
    case done
}

extension PlaySaid: Encodable {
    private enum Key: String, CodingKey { case t, thing, things, to, chucked, mine }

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
            try body.encodeIfPresent(to, forKey: .to)
        case .scored(let mine):
            try body.encode("in", forKey: .t)
            try body.encode(mine, forKey: .mine)
        case .splat(let to):
            try body.encode("splat", forKey: .t)
            try body.encode(to, forKey: .to)
        case .bye:
            try body.encode("bye", forKey: .t)
        }
    }
}

extension PlayHeard: Decodable {
    private enum Key: String, CodingKey { case t, you, loo, f, drop, people, thing, things, to, by, name, emoji, picture, at, full, score, mine, late }

    public init(from decoder: any Decoder) throws {
        let body = try decoder.container(keyedBy: Key.self)
        switch try body.decode(String.self, forKey: .t) {
        case "hi":
            let (you, f) = (try body.decode(Int.self, forKey: .you), try body.decode(Int.self, forKey: .f))
            let people = try body.decode([PlayPerson].self, forKey: .people)
            self = .hi(you: you, loo: try body.decode(String.self, forKey: .loo), f: f, people: people, drop: try body.decodeIfPresent(String.self, forKey: .drop),
                       score: try body.decodeIfPresent(Int.self, forKey: .score) ?? 0, mine: try body.decodeIfPresent(Int.self, forKey: .mine) ?? 0, late: try body.decodeIfPresent(String.self, forKey: .late))
        case "who": self = .who(try body.decode([PlayPerson].self, forKey: .people), drop: try body.decodeIfPresent(String.self, forKey: .drop))
        case "put": self = .put(try body.decode(PlayThing.self, forKey: .thing))
        case "all": self = .all(try body.decode([PlayThing].self, forKey: .things))
        case "hand": self = .hand(to: try body.decode(Int.self, forKey: .to))
        case "flush": self = .flush(by: try body.decode(Int.self, forKey: .by), f: try body.decode(Int.self, forKey: .f), full: try body.decodeIfPresent(Int.self, forKey: .full))
        case "in": self = .score(try body.decode(Int.self, forKey: .score))
        case "splat": self = .splat(by: try body.decode(Int.self, forKey: .by), to: try body.decode(Int.self, forKey: .to))
        case "react": self = .react(name: try body.decode(String.self, forKey: .name), emoji: try body.decodeIfPresent(String.self, forKey: .picture).map(Chosen.init(picture:)) ?? Chosen(try body.decode(String.self, forKey: .emoji)), at: try body.decode(Date.self, forKey: .at))
        case "over": self = .over
        case "moved": self = .moved
        case "done": self = .done
        case let other: throw DecodingError.dataCorruptedError(forKey: .t, in: body, debugDescription: "Unknown message \(other)")
        }
    }
}

/// A phone's open line to a loo. `heard` ends when the line drops or closes.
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
        public var emoji: String
        public var picture: String?
        public var x: Double
        public var y: Double
        /// In radians.
        public var turn: Double
        public var held: Bool
        /// How hard it has just landed, fading to 0, to squash it with.
        public var squash: Double
        /// Screens per second.
        public var vx: Double
        public var vy: Double
        public var speed: Double { (vx * vx + vy * vy).squareRoot() }
        /// Seconds since somebody touched it.
        public var age: Double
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

    /// The most there can be before somebody's gets chucked again. It fills the screen without slowing anybody's phone.
    public static let most = 120
    /// How many of them are yours. Everybody only ever takes back their own, so two phones never grab the same one.
    static func share(of people: Int) -> Int { min(60, max(4, most / max(1, people))) }
    static let step = 1.0 / 120
    private static let gravity = 3.2
    private var bodies: [Body] = []
    /// The last touch of each that has gone in since the last flush, so it doesn't come back when somebody hasn't heard.
    private var landed: [String: Body] = [:]
    /// This phone's clock, in seconds.
    private var now = 0.0
    /// How many flushes there have been. Things from before the last one never come back.
    public private(set) var flushes = 0
    /// Where the 🚽 is: its middle, half its opening, its rim and its bottom.
    public static let loo = (x: 0.5, half: 0.11, rim: 0.8, bottom: 0.97)
    /// What has gone in, or hit the top of the screen, since `news` was last taken.
    private var fresh = News()

    /// What was thrown and got somewhere, each once.
    public struct News: Sendable, Equatable {
        public var scored: [Spot] = []
        public var splats: [Spot] = []
    }

    public var hasNews: Bool { fresh != News() }

    public mutating func news() -> News {
        defer { fresh = News() }
        return fresh
    }

    public init() {}

    public var count: Int { bodies.count }
    /// Whether anything still has somewhere to go. Something held only moves when its holder does.
    public var isMoving: Bool { bodies.contains { !$0.resting && !$0.thing.held } }

    /// In the order they're drawn: whatever was touched last is on top.
    public var spots: [Spot] {
        bodies.map(spot)
    }

    private func spot(_ body: Body) -> Spot {
        Spot(id: body.thing.id, emoji: body.thing.emoji ?? body.thing.kind.emoji, picture: body.thing.picture, x: body.x, y: body.y, turn: body.turn, held: body.thing.held, squash: body.squash,
             vx: body.vx, vy: body.vy, age: now - body.touched, by: body.thing.by, n: body.thing.n, size: 0.85 + 0.5 * Self.chance(body.thing.id, 1))
    }

    public func thing(_ id: String) -> PlayThing? { bodies.first { $0.thing.id == id }?.thing }

    /// Everything there, with how long ago each was touched, for another phone. With a seat, only what they touched last.
    public func all(by seat: Int? = nil) -> [PlayThing] {
        // What you got in while your line was down is still in the others' air.
        (bodies.filter { seat == nil || $0.thing.by == seat } + (seat == nil ? [] : landed.values.filter { $0.thing.by == seat })).map { body in
            var thing = body.thing
            thing.age = min(1000, max(0, now - body.touched))
            return thing
        }
    }

    /// Everything goes down the pan.
    public mutating func flush(_ flushes: Int) { (bodies, landed, self.flushes) = ([], [:], flushes) }

    /// This phone has just been given a seat: what it threw while it waited is from there, and no more than its share.
    public mutating func sit(at seat: Int, among people: Int, flushes: Int) {
        self.flushes = flushes
        landed = [:]
        bodies = bodies.suffix(Self.share(of: people))
        for index in bodies.indices { (bodies[index].thing.by, bodies[index].thing.f) = (seat, flushes) }
    }

    /// Takes a touch, this phone's or another's. One older than it has, or from before a flush, is ignored.
    public mutating func put(_ thing: PlayThing) {
        guard thing.f == flushes else { return }
        if let last = landed[thing.id]?.thing {
            guard (thing.n, thing.by) > (last.n, last.by) else { return }
            landed[thing.id] = nil
        }
        if let index = bodies.firstIndex(where: { $0.thing.id == thing.id }) {
            let last = bodies[index].thing
            guard (thing.n, thing.by) > (last.n, last.by) else { return }
            bodies.remove(at: index)
        }
        bodies.append(Body(thing, now: now))
    }

    /// Lets go of whatever is held by anybody but these.
    public mutating func letGo(except seats: Set<Int>) {
        for index in bodies.indices where bodies[index].thing.held && !seats.contains(bodies[index].thing.by) {
            bodies[index].thing.held = false
            bodies[index].thing.age = 0
            bodies[index].touched = now
            bodies[index].steps = 0
        }
    }

    /// A new thing on its way from the bottom of the screen to where you tapped. Once you've had your share of the
    /// screen, it's your oldest again.
    public func chuck(_ kind: PooType, emoji: Chosen? = nil, to x: Double, _ y: Double, by seat: Int, among seats: Set<Int> = []) -> PlayThing {
        let from = min(0.95, max(0.05, x + Double.random(in: -0.2...0.2)))
        // Just enough speed to top out where the finger is, so it hangs there for a moment.
        let rise = max(0.15, 1 - y)
        let up = (2 * Self.gravity * rise).squareRoot()
        let sideways = (x - from) / (up / Self.gravity)
        let again = toChuckAgain(by: seat, among: seats.union([seat]))
        return PlayThing(id: again?.id ?? PlayThing.newID(), kind: kind, emoji: emoji, n: (again?.n ?? 0) + 1, by: seat, x: from, y: 1, vx: sideways, vy: -up, f: flushes)
    }

    /// Nil while there's room for another.
    private func toChuckAgain(by seat: Int, among seats: Set<Int>) -> PlayThing? {
        let free = bodies.map(\.thing).filter { !$0.held }
        let mine = free.filter { $0.by == seat }
        if mine.count >= Self.share(of: seats.count) { return mine.first }
        guard bodies.count >= Self.most else { return nil }
        // Somebody has just come in to a full screen. Any of what people who have gone left behind, or else of whoever
        // has the most, picked at random so two phones rarely pick the same.
        if let left = free.filter({ !seats.contains($0.by) }).randomElement() { return left }
        return Dictionary(grouping: free, by: \.by).max { $0.value.count < $1.value.count }?.value.randomElement()
    }

    /// One that goes straight up where you aim it, and back down, for somebody who can't see to fling one.
    public func lob(_ kind: PooType, emoji: Chosen? = nil, at x: Double, by seat: Int, among seats: Set<Int> = []) -> PlayThing {
        var thing = chuck(kind, emoji: emoji, to: x, 0, by: seat, among: seats)
        (thing.x, thing.vx, thing.thrown) = (x, 0, true)
        return thing
    }

    /// Something falling in from the top, for the moment you drop, or for what a pal left you.
    public func falling(_ kind: PooType, emoji: Chosen? = nil, id: String? = nil, by seat: Int) -> PlayThing {
        var chance = SystemRandomNumberGenerator()
        return falling(kind, emoji: emoji, id: id, by: seat, using: &chance)
    }

    public func falling(_ kind: PooType, emoji: Chosen? = nil, id: String? = nil, by seat: Int, using chance: inout some RandomNumberGenerator) -> PlayThing {
        PlayThing(id: id ?? PlayThing.newID(using: &chance), kind: kind, emoji: emoji, by: seat, x: .random(in: 0.08...0.92, using: &chance), y: 0,
                  vx: .random(in: -0.5...0.5, using: &chance), vy: .random(in: 0...0.8, using: &chance), f: flushes)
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
        return PlayThing(id: id, kind: last.kind, emoji: last.chosen, n: last.n + 1, by: seat, x: x, y: y, vx: vx, vy: vy, held: held, thrown: held ? nil : true, f: flushes)
    }

    /// Moves everything on to `time`, in seconds on this phone's clock. With `still`, for Reduce Motion, everything goes
    /// straight to where it will come to rest.
    public mutating func advance(to time: Double, still: Bool = false) {
        now = max(now, time)
        for index in bodies.indices where !bodies[index].resting && !bodies[index].thing.held {
            let due = still ? Int.max : Int((now - bodies[index].touched) / Self.step)
            while bodies[index].steps < due, !bodies[index].resting, !Self.isIn(bodies[index]) {
                let up = bodies[index].vy < 0
                Self.move(&bodies[index])
                // One from before this phone looked has had its moment.
                if up, bodies[index].y == Self.top, bodies[index].thing.thrown == true, now - bodies[index].touched - Double(bodies[index].steps) * Self.step < 1 { fresh.splats.append(spot(bodies[index])) }
            }
            if still { bodies[index].squash = 0 }
        }
        for body in bodies where Self.isIn(body) {
            fresh.scored.append(spot(body))
            landed[body.thing.id] = body
        }
        bodies.removeAll(where: Self.isIn)
    }

    /// On its way down inside the 🚽, thrown there by somebody.
    private static func isIn(_ body: Body) -> Bool {
        body.thing.thrown == true && !body.thing.held && !body.resting && body.vy >= 0 && body.y >= loo.rim && abs(body.x - loo.x) < loo.half
    }

    private static let top = 0.04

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
        if body.y < top, body.vy < 0 {
            body.y = top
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
