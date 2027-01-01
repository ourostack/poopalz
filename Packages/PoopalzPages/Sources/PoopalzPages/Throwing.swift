#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#elseif canImport(Android)
import Android
#elseif canImport(WASILibc)
import WASILibc
#endif
#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import PoopalzRules

/// What `App.Throwing` in pages/parts/parts.json does with a finger: tap to chuck one, hold to pour them, grab one to
/// fling it, in the 🚽 if you can. Each platform says what happened and draws the scene that comes back, as
/// Poopalz/Features/Play/PlayArea.swift does today. Seconds are from any one clock, and places are in points from the
/// part's top left corner.
public struct Throwing {
    public enum Happened: Sendable, Equatable {
        /// The part is on the screen, or what the page says of it or its size has changed.
        case show(Room, width: Double, height: Double, isStill: Bool)
        case down(x: Double, y: Double)
        case move(x: Double, y: Double)
        case up(x: Double, y: Double)
        /// The finger was taken away without letting go, or the part has gone.
        case lost
        /// Without a finger: one chucked somewhere, and one into the 🚽.
        case chuck, lob
        /// It's time to draw again.
        case frame
    }

    public struct Room: Sendable, Equatable {
        /// The same for as long as it's the same loo. Another one starts empty.
        var id: String
        /// Yours, which one in four of what you chuck is.
        var kind: PooType
        var seat: Int
        /// Everybody's in it, yours too.
        var seats: Set<Int>
        /// A few rain down because you dropped one. Without it a few fly up because you came in.
        var rains: Bool
        var hasLanded: Bool
        var isOver: Bool

        /// The part's own props, which are all words, because parts have no numbers.
        public init(id: String, kind: String, seat: String, seats: [String], start: String, hasLanded: Bool, isOver: Bool) {
            (self.id, self.kind, self.seat, self.seats) = (id, PooType(rawValue: kind) ?? .goodOl, Int(seat) ?? 0, Set(seats.compactMap { Int($0) }))
            (rains, self.hasLanded, self.isOver) = (start == "rain", hasLanded, isOver)
        }
    }

    public struct Scene: Sendable, Equatable, Encodable {
        /// One thing to draw: moved to its place, then squashed, then turned, then scaled.
        public struct Sprite: Sendable, Equatable {
            /// Which of `emoji`.
            public var emoji: Int
            /// Its middle.
            public var x: Double, y: Double
            public var wide = 1.0, tall = 1.0
            /// In radians.
            public var turn = 0.0
            public var scale = 1.0
            public var opacity = 1.0
            /// In your fingers, with a shadow under it.
            public var isLifted = false
        }

        /// How many are in, on a tag beside the 🚽.
        public struct Tag: Sendable, Equatable, Encodable {
            public var words: String
            /// Its left edge, and its middle up and down.
            public var x: Double, y: Double
            /// How many of the sprites are behind it.
            public var after: Int
        }

        public enum Buzz: String, Sendable, Encodable { case light, medium }

        /// An event of the part's, for the page.
        public struct News: Sendable, Equatable, Encodable {
            public var name: String
            public var count: Int
        }

        public var emoji: [String] = []
        /// How big to write each emoji before it's scaled.
        public var size = 0.0
        /// From the back to the front.
        public var sprites: [Sprite] = []
        public var tag: Tag?
        /// Ask again with `frame` at the next one.
        public var isMoving = false
        /// What a screen reader says is there.
        public var value = ""
        public var buzz: Buzz?
        public var news: [News] = []

        public init() {}

        private enum CodingKeys: String, CodingKey { case emoji, size, tag, isMoving, value, buzz, news }

        /// For a door: everything but the sprites, and then those as nine 32-bit floats each, in the order they're declared.
        public var packet: Packet {
            get throws {
                var bytes = Data(capacity: sprites.count * 36)
                for one in sprites {
                    for number in [Double(one.emoji), one.x, one.y, one.wide, one.tall, one.turn, one.scale, one.opacity, one.isLifted ? 1 : 0] {
                        withUnsafeBytes(of: Float(number).bitPattern.littleEndian) { bytes.append(contentsOf: $0) }
                    }
                }
                return Packet(json: try JSONEncoder().encode(self), bytes: [bytes])
            }
        }
    }

    private enum Coming { case falls(PooType), flies(Chosen?), pours }

    private static let flushTime = 1.4, gulpTime = 0.35
    /// This many in, and it flushes itself.
    private static let fillsIt = 25
    /// A tap never scores, and nothing says so. If none has gone in by this many, one does, to show what the 🚽 is for.
    private static let showsHow = 5

    private var room: Room?
    private var (width, height) = (1.0, 1.0)
    private var isStill = false
    private var now = 0.0
    private var field = PlayField()
    /// What happens by itself, and when, the soonest first.
    private var coming: [(at: Double, what: Coming)] = []
    private var flushed: (spots: [PlayField.Spot], at: Double)?
    private var plopped = -Double.infinity
    private var score = 0, taps = 0, wasShown = false
    private var buzz: Scene.Buzz?
    private var news: [Scene.News] = []

    private var isDown = false
    private var held: String?
    private var finger = (x: 0.0, y: 0.0)
    /// Where the finger has just been, for how fast it's going.
    private var path: [(at: Double, x: Double, y: Double)] = []

    public init() {}

    /// `now` is in seconds.
    public mutating func hear(_ happened: Happened, now: Double) -> Scene {
        self.now = max(self.now, now)
        if case .show(let room, let width, let height, let isStill) = happened { show(room, width, height, isStill) }
        catchUp()
        if let room, !room.isOver {
            switch happened {
            case .show, .frame: break
            case .down(let x, let y): down(x, y)
            case .move(let x, let y): move(x, y)
            case .up(let x, let y): up(x, y)
            case .lost: drop()
            case .chuck: chuck(.random(in: 0.2...0.8), .random(in: 0.2...0.6))
            case .lob: lob()
            }
        }
        // What was due by now happens, however long ago that was.
        while let next = coming.first, next.at <= self.now {
            coming.removeFirst()
            happen(next.what)
        }
        catchUp()
        defer { (buzz, news) = (nil, []) }
        return scene
    }

    // MARK: The loo

    private mutating func show(_ next: Room, _ width: Double, _ height: Double, _ isStill: Bool) {
        (self.width, self.height, self.isStill) = (max(1, width), max(1, height), isStill)
        let last = room
        room = next
        if last?.id != next.id {
            let now = now
            self = Throwing()
            (room, self.now, self.width, self.height, self.isStill) = (next, now, max(1, width), max(1, height), isStill)
            guard !next.isOver else { return }
            if next.rains { coming = (0..<9).map { (now + 0.09 * Double($0), .falls($0.isMultiple(of: 2) ? next.kind : .goodOl)) } } else { fly(nil) }
        } else if next.isOver, last?.isOver == false {
            drop()
            coming = []
            flush()
        } else if next.hasLanded, last?.hasLanded == false {
            fly(Chosen(next.kind.emoji))
        }
    }

    /// Five fly up, one after the other.
    private mutating func fly(_ emoji: Chosen?) {
        for index in 0..<5 { wait(0.14 * Double(index), .flies(emoji)) }
    }

    private mutating func wait(_ seconds: Double, _ what: Coming) {
        let at = now + seconds
        coming.insert((at, what), at: coming.firstIndex { $0.at > at } ?? coming.count)
    }

    private mutating func happen(_ what: Coming) {
        guard let room, !room.isOver else { return }
        switch what {
        case .falls(let kind): field.put(field.falling(kind, by: room.seat))
        case .flies(let emoji): toss(.random(in: 0.15...0.85), .random(in: 0.1...0.45), emoji)
        case .pours:
            toss(finger.x, finger.y)
            buzz = buzz ?? .light
            // The more people, the slower.
            wait(max(0.11, 0.025 * Double(room.seats.count)), .pours)
        }
    }

    /// Everything that's there goes down the pan.
    private mutating func flush() {
        let spots = field.spots
        if !spots.isEmpty { flushed = (spots, now) }
        field.flush(field.flushes)
    }

    /// Brings everything up to now, and counts what has gone in.
    private mutating func catchUp() {
        field.advance(to: now, still: isStill)
        if let flushed, now - flushed.at >= Self.flushTime { self.flushed = nil }
        let scored = field.news().scored
        guard !scored.isEmpty, let room, !room.isOver else { return }
        plopped = now
        let before = score
        score += scored.count
        if score / Self.fillsIt > before / Self.fillsIt {
            flush()
            news.append(Scene.News(name: "full", count: score / Self.fillsIt * Self.fillsIt))
        } else {
            news.append(Scene.News(name: "scored", count: score))
        }
    }

    // MARK: A finger

    private mutating func down(_ x: Double, _ y: Double) {
        // Another finger doesn't take over.
        guard !isDown, let room else { return }
        point(x, y)
        isDown = true
        if let id = field.nearest(to: finger.x, finger.y, in: (width, height), reach: 40), let thing = field.touched(id, by: room.seat, at: finger.x, finger.y, held: true) {
            field.put(thing)
            (held, buzz) = (id, .medium)
        } else {
            chuck(finger.x, finger.y)
            wait(0.28, .pours)
        }
    }

    private mutating func move(_ x: Double, _ y: Double) {
        guard isDown else { return }
        point(x, y)
        guard let held, let room else { return }
        guard let thing = field.touched(held, by: room.seat, at: finger.x, finger.y, held: true) else { return self.held = nil }
        field.put(thing)
    }

    private mutating func up(_ x: Double, _ y: Double) {
        guard isDown else { return }
        let speed = speed
        point(x, y)
        letGo(speed)
    }

    private mutating func drop() { if isDown { letGo((0, 0)) } }

    private mutating func letGo(_ speed: (x: Double, y: Double)) {
        if let held, let room, let thing = field.touched(held, by: room.seat, at: finger.x, finger.y, vx: speed.x, vy: speed.y, held: false) {
            field.put(thing)
            buzz = .medium
        }
        (isDown, held, path) = (false, nil, [])
        coming.removeAll { if case .pours = $0.what { true } else { false } }
    }

    private mutating func point(_ x: Double, _ y: Double) {
        finger = (min(1, max(0, x / width)), min(1, max(0, y / height)))
        path.removeAll { now - $0.at > 0.1 }
        path.append((now, x / width, y / height))
    }

    /// In widths and heights a second, over the last tenth of one. A finger that stopped before it let go flings nothing.
    private var speed: (x: Double, y: Double) {
        guard let last = path.last, now - last.at <= 0.08, let first = path.first(where: { now - $0.at <= 0.1 }), last.at > first.at else { return (0, 0) }
        return ((last.x - first.x) / (last.at - first.at), (last.y - first.y) / (last.at - first.at))
    }

    private mutating func chuck(_ x: Double, _ y: Double) {
        buzz = .light
        taps += 1
        if taps == Self.showsHow, score == 0, !wasShown {
            wasShown = true
            lob()
        } else {
            toss(x, y)
        }
    }

    private mutating func lob() {
        guard let room else { return }
        buzz = .light
        field.put(field.lob(room.kind, at: PlayField.loo.x, by: room.seat, among: room.seats))
    }

    private mutating func toss(_ x: Double, _ y: Double, _ emoji: Chosen? = nil) {
        guard let room else { return }
        field.put(field.chuck(Int.random(in: 0..<4) == 0 ? room.kind : .goodOl, emoji: emoji, to: x, y, by: room.seat, among: room.seats))
    }

    // MARK: Drawing

    private var scene: Scene {
        var scene = Scene()
        guard let room else { return scene }
        let spots = field.spots
        scene.size = min(58, max(38, width * 0.12)) * 1.35
        if let flushed { draw(flushed.spots, in: &scene, gone: min(1, max(0, (now - flushed.at) / Self.flushTime))) }
        // What lies about is behind the 🚽, and what's flying is in front.
        draw(spots.filter { !$0.held && $0.speed == 0 }, in: &scene)
        drawLoo(in: &scene)
        draw(spots.filter { $0.held || $0.speed > 0 }, in: &scene)
        scene.isMoving = field.isMoving || flushed != nil || now - plopped < Self.gulpTime || (!room.isOver && !coming.isEmpty)
        scene.value = "\(field.count) on the screen" + (score > 0 ? ", \(score) in the loo" : "")
        (scene.buzz, scene.news) = (buzz, news)
        return scene
    }

    /// It gulps when one goes in.
    private func drawLoo(in scene: inout Scene) {
        let loo = PlayField.loo, tall = min((loo.bottom - loo.rim) * height * 1.15, width * 0.24)
        let gulp = isStill ? 0 : max(0, 1 - (now - plopped) / Self.gulpTime)
        // As wide as what falls in, which on a wide, short screen is wider than a 🚽.
        let wide = min(1.6, max(1, loo.half * width / (tall * 0.46))), squash = 1 - 0.2 * gulp
        // An emoji's line is a fifth taller than its size, and this one stands on the bottom of its line.
        let line = tall * 0.85 * 1.2
        scene.sprites.append(Scene.Sprite(emoji: Self.place(of: "🚽", in: &scene), x: loo.x * width, y: loo.bottom * height - line / 2 * squash, wide: wide * (1 + 0.2 * gulp), tall: squash, scale: tall * 0.85 / scene.size))
        if score > 0 { scene.tag = Scene.Tag(words: "\(score)", x: loo.x * width + tall * 0.5 * wide, y: loo.bottom * height - tall * 0.5, after: scene.sprites.count) }
    }

    /// `gone` is how far they are down the pan, from 0 to 1.
    private func draw(_ spots: [PlayField.Spot], in scene: inout Scene, gone: Double = 0) {
        for spot in spots {
            var one = Scene.Sprite(emoji: Self.place(of: spot.emoji, in: &scene), x: spot.x, y: spot.y, wide: 1 + 0.3 * spot.squash, tall: 1 - 0.3 * spot.squash, turn: spot.turn,
                                   scale: spot.size / 1.35 * (spot.held ? 1.25 : 1), isLifted: spot.held && gone == 0)
            if gone > 0, isStill { one.opacity = 1 - gone }
            if gone > 0, !isStill {
                // Round and round, and down the 🚽.
                let loo = PlayField.loo, (dx, dy, pull, swirl) = (spot.x - loo.x, spot.y - loo.rim, 1 - gone * gone, gone * gone * 9)
                (one.x, one.y) = (loo.x + (dx * cos(swirl) - dy * sin(swirl)) * pull, loo.rim + (dx * sin(swirl) + dy * cos(swirl)) * pull)
                (one.scale, one.turn) = (one.scale * pull, one.turn + swirl)
            }
            (one.x, one.y) = (one.x * width, one.y * height)
            scene.sprites.append(one)
        }
    }

    private static func place(of emoji: String, in scene: inout Scene) -> Int {
        if let place = scene.emoji.firstIndex(of: emoji) { return place }
        scene.emoji.append(emoji)
        return scene.emoji.count - 1
    }
}

/// What happened, as a door carries it: its `type`, `now`, and what that one needs.
extension Throwing.Happened {
    private struct Written: Decodable {
        struct Room: Decodable { var id: String, kind: String, seat: String, seats: [String], start: String, landed: Bool?, over: Bool? }
        var type: String, now: Double
        var room: Room?
        var width: Double?, height: Double?, still: Bool?, x: Double?, y: Double?
    }

    public static func read(_ json: Data) throws -> (Self, now: Double)? {
        let said = try JSONDecoder().decode(Written.self, from: json)
        let (x, y) = (said.x ?? 0, said.y ?? 0)
        switch said.type {
        case "show":
            guard let room = said.room else { return nil }
            return (.show(Throwing.Room(id: room.id, kind: room.kind, seat: room.seat, seats: room.seats, start: room.start, hasLanded: room.landed ?? false, isOver: room.over ?? false),
                          width: said.width ?? 1, height: said.height ?? 1, isStill: said.still ?? false), said.now)
        case "down": return (.down(x: x, y: y), said.now)
        case "move": return (.move(x: x, y: y), said.now)
        case "up": return (.up(x: x, y: y), said.now)
        case "lost": return (.lost, said.now)
        case "chuck": return (.chuck, said.now)
        case "lob": return (.lob, said.now)
        case "frame": return (.frame, said.now)
        default: return nil
        }
    }
}
