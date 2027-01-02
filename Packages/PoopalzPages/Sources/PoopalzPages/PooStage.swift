#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import PoopalzRules

/// Runs the little show in the middle of `App.Wheel`: your poo, what he says and what he makes of being poked. Each platform
/// says what happened and draws the frames that come back, and `Show` decides the rest, as it does for
/// Poopalz/Features/Wheel/ShowStage.swift. Kept outside the page, so he carries on where he was when you come back to it.
public struct PooStage: Sendable {
    public enum Happened: Sendable, Equatable {
        /// He's on the screen, or something about who he belongs to, or what they're doing, has changed.
        case show(Owner)
        /// Nobody can see him any more.
        case gone
        /// The ring turns this far, in degrees clockwise, at this many a second.
        case turn(PooType, by: Double, speed: Double)
        /// It has stopped on this one.
        case land(PooType)
        /// Somebody did something to the wheel, so he's awake.
        case touch
        /// A finger's here. Places are in hundredths of the window's radius from its middle, down and to the right.
        case finger(x: Double, y: Double)
        case poke(x: Double, y: Double)
        /// Who's here is being pulled, and then how far from where that began.
        case grab(x: Double, y: Double)
        case pull(x: Double, y: Double)
        case letGo
    }

    public struct Owner: Sendable, Equatable {
        /// What he calls them.
        public var name: String
        public var kind: PooType
        /// They've no pals, so he has no news of any.
        public var isAlone: Bool
        /// Reduce Motion.
        public var isStill: Bool
        /// How many seconds their clock is ahead of UTC.
        public var zone: Double
        /// What they're doing on the page he's on.
        var around: Around

        /// `around` is the wheel's own, as the page wrote it.
        public init(name: String, kind: String, isAlone: Bool, isStill: Bool, zone: Double, around: String? = nil) {
            (self.name, self.kind, self.isAlone, self.isStill, self.zone) = (name, PooType(rawValue: kind) ?? .goodOl, isAlone, isStill, zone)
            self.around = around.flatMap { try? JSONDecoder().decode(Around.self, from: Data($0.utf8)) } ?? Around()
        }
    }

    /// What's going on under the wheel, which he has views on. The page says how it is, and he works out what changed. The
    /// platforms only pass it on, so he can hear of something new without a change to any of them.
    struct Around: Sendable, Equatable, Codable {
        /// How many times they've asked for another line.
        var rolls = 0
        /// How long their own words are, while they're writing them.
        var letters: Int?
        /// They have words of their own for this one.
        var hasWords = false
        /// The page is asking about pings.
        var isAsking = false
        /// It would be, but something else has the question's place.
        var isHeld = false
        /// They've never dropped one, so he says who he is.
        var isFirst = false
        /// What the page has kept for him from before, once it has been read. He waits to come in while it's being read.
        var memory: Show.Memory?
        /// The last special line he said, which he never says again.
        var special: String?
        var isReading = false
        /// Pals who have been since he last told them, newest first.
        var news: [News]?

        struct News: Sendable, Equatable, Codable {
            var name: String, kind: PooType
            /// In milliseconds since 1970, as the page keeps the newest he has told.
            var at: Double
            /// For a link to show. It never counts as real news he has told.
            var isMadeUp: Bool?
        }

        var isWriting: Bool { letters != nil }

        /// The same each time, or the wheel would seem to change.
        var written: String {
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            return (try? encoder.encode(self)).map { String(decoding: $0, as: UTF8.self) } ?? ""
        }
    }

    /// What the page should keep for the next time the app opens. It comes back in `Around`.
    struct Keeps: Equatable, Codable {
        var memory: Show.Memory
        /// The special line he has just said, if he has.
        var special: String?
        /// When the newest of the `Around.News` he has told was.
        var told: Double?
        /// The same, of the made-up.
        var toldMadeUp: Double?
    }

    /// What's true of him now, beside how he looks.
    public struct State: Sendable, Equatable, Encodable {
        /// What he's saying, in the bubble over the wheel, or nothing.
        public var says = ""
        /// How many things he has said, so the same words again are new.
        public var sayings = 0
        /// What a screen reader calls him.
        public var spoken = "Your poo."
        /// How many times something has landed or been slapped, to feel it.
        public var thumps = 0
        /// How many seconds until he needs drawing again. Nothing while he's fast asleep or nobody can see him, so the phone can rest.
        public var next: Double?

        public init() {}
    }

    /// Away for longer than this, he makes an entrance again. For longer than the second, he has something else on.
    private static let longAway = 600.0, quickLook = 30.0

    public private(set) var state = State()
    private var show: Show?
    /// Since when he's been on the screen, and how long he had been by then. His time stops while nobody can see him.
    private var since: Double?
    private var ran = 0.0
    private var latest = 0.0
    private var left: Double?
    private var turned: Double?
    private var saidAt = -1.0
    private var zone = 0.0
    private var around = Around()
    /// `Keeps` as JSON, for the wheel's `remember`. The platforms only pass it on.
    public private(set) var keeps: String?
    /// What `show.remembered` was when that was written.
    private var kept = 0
    private var hasRecalled = false
    /// The special line he has still to say, and the last he said.
    private var special: String?, saidSpecial: String?
    private var toldKeeps: String?
    /// The newest news he has told, and the minute he last worked out how long ago it all was.
    private var told: Double?, toldMadeUp: Double?, minute = 0.0

    /// The question itself is on the page, with its buttons.
    static let question = "Quick question, just down there. No ads. Ever."

    public init() {}

    /// Never goes back. A screen's date for a frame can be just before a poke it already heard, and going back would take away what he answered.
    private mutating func time(_ now: Double) -> Double {
        guard let since else { return ran }
        let t = ran + now - since
        // Somebody set the clock back, so he goes on from here.
        if t < latest - 1 { (self.since, ran) = (now, latest) }
        latest = max(latest, t)
        return latest
    }

    /// `now` is in seconds since 1970.
    public mutating func hear(_ happened: Happened, now: Double) {
        switch happened {
        case .show(let owner): appear(owner, now)
        case .gone:
            guard since != nil else { return }
            act(now) { show, t in show.letGo(at: t) }
            keep()
            (ran, since, left, turned, state.next) = (time(now), nil, now, nil, nil)
        case .turn(let kind, let by, let speed):
            let day = clock(now).day
            act(now) {
                $0.today = day
                $0.turn(at: $1, to: kind, speed: max(2, abs(speed)), clockwise: speed >= 0, by: by)
            }
            turned = abs(speed) > 2 ? time(now) : nil
        case .land(let kind):
            turned = nil
            guard since != nil else { return }
            if let line = Show.special(on: Date(timeIntervalSince1970: now), in: calendar), line != (saidSpecial ?? around.special) { special = line } else { special = nil }
            act(now) { [special] in
                $0.special = special
                $0.turn(at: $1, to: kind, speed: 0, clockwise: true)
                $0.land(at: $1)
            }
        case .touch: act(now) { $0.touch(at: $1) }
        case .finger(let x, let y): act(now) { let at = Show.inside(x, y); $0.finger(at: $1, at.x, at.y) }
        case .poke(let x, let y): act(now) { let at = Show.inside(x, y); $0.poke(at: $1, at.x, at.y) }
        case .grab(let x, let y): act(now) { let at = Show.inside(x, y); $0.grab(at: $1, at.x, at.y) }
        case .pull(let x, let y): act(now) { $0.pull(at: $1, x, y) }
        case .letGo: act(now) { $0.letGo(at: $1) }
        }
    }

    /// How he looks now. `points` is how many each hundredth of the window's radius gets.
    public mutating func frame(now: Double, points: Double) -> Show.Frame? {
        guard show != nil else { return nil }
        let t = time(now)
        if since != nil {
            // A finger resting on the ring has stopped it, and no event says so.
            if let turned, t - turned > 0.12 {
                self.turned = nil
                show!.turn(at: t, to: show!.kind, speed: 2, clockwise: true)
            }
            show!.tick(at: t)
            if show!.hasCompany, minute != (now / 60).rounded(.down) {
                minute = (now / 60).rounded(.down)
                show!.retell { [calendar] in Self.ago($0, now, calendar) }
            }
            heard(t)
        }
        let hour = clock(now).hour
        return show!.frame(at: t, isNight: hour >= 22 || hour < 6, points: points)
    }

    private func clock(_ now: Double) -> (hour: Int, day: Int) {
        let hours = Int(((now + zone) / 3600).rounded(.down))
        return (hours % 24, hours / 24)
    }

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: Int(zone)) ?? .gmt
        return calendar
    }

    private mutating func appear(_ owner: Owner, _ now: Double) {
        zone = owner.zone
        if show == nil {
            guard !owner.around.isReading else { return }
            show = Show(seed: Int(now), isStill: owner.isStill, memory: owner.around.memory ?? Show.Memory())
            hasRecalled = owner.around.memory != nil
        }
        if !hasRecalled, let memory = owner.around.memory {
            hasRecalled = true
            show!.recall(memory)
            // At once, or the next reply would still say what he knew without it.
            keep()
        }
        show!.isStill = owner.isStill
        let was = around
        around = owner.around
        guard since == nil else { return follow(was, now) }
        since = now
        let away = left.map { now - $0 } ?? .infinity
        act(now) { $0.turn(at: $1, to: owner.kind, speed: 0, clockwise: true) }
        if away > Self.longAway {
            let (hour, day) = clock(now)
            var opening = Show.Opening(name: owner.name, hour: hour, day: day)
            opening.isAlone = owner.isAlone
            opening.isFirst = around.isFirst
            if around.isAsking { opening.asks = Self.question }
            opening.visitors = takeNews(now)
            act(now) { $0.open(at: $1, opening) }
            return
        }
        if away >= Self.quickLook { act(now) { $0.changeWhileAway(at: $1) } }
        if around.isWriting != was.isWriting { act(now) { [around] in $0.write(at: $1, around.isWriting) } }
        if around.isAsking != show!.isWaiting { ask(around.isAsking, "Where were we?", now) }
        tellNews(now)
    }

    /// Something changed on the page while he was there to see it.
    private mutating func follow(_ was: Around, _ now: Double) {
        if around.isWriting != was.isWriting {
            act(now) { [around] show, t in
                show.write(at: t, around.isWriting)
                if !around.isWriting, around.hasWords { show.wrote(at: t) }
            }
        } else if let letters = around.letters, letters != was.letters {
            act(now) { $0.typed(at: $1, letters) }
        }
        if around.rolls > was.rolls { act(now) { $0.rolled(at: $1) } }
        if around.isAsking != was.isAsking { ask(around.isAsking, around.isHeld ? "Where were we?" : "Lovely. Where were we?", now) }
        tellNews(now)
    }

    private mutating func tellNews(_ now: Double) {
        let visitors = takeNews(now)
        if !visitors.isEmpty { act(now) { $0.expect(visitors, at: $1 + 1) } }
    }

    /// Who he should tell them about. He says each only once, and nothing that's a day old, so it waits while he has something
    /// else to say first.
    private mutating func takeNews(_ now: Double) -> [Show.Visitor] {
        guard !around.isAsking, !around.isFirst else { return [] }
        let new = (around.news ?? []).filter { $0.at > ($0.isMadeUp == true ? toldMadeUp : told) ?? 0 && now - $0.at / 1000 < 86_400 }
        guard let newest = new.max(by: { $0.at < $1.at }) else { return [] }
        if newest.isMadeUp == true { toldMadeUp = newest.at } else { told = newest.at }
        keep(always: true)
        return new.prefix(3).map {
            let (when, brief) = Self.ago($0.at / 1000, now, calendar)
            return Show.Visitor(name: $0.name, kind: $0.kind, when: when, brief: brief, at: $0.at / 1000)
        }
    }

    private static func ago(_ at: Double, _ now: Double, _ calendar: Calendar) -> (when: String, brief: String) {
        let (at, now) = (Date(timeIntervalSince1970: at), Date(timeIntervalSince1970: now))
        return (timeAgo(at, now: now, calendar: calendar), timeAgo(at, now: now, calendar: calendar, isBrief: true))
    }

    private mutating func ask(_ isAsking: Bool, _ answer: String, _ now: Double) {
        act(now) { if isAsking { $0.ask(at: $1, Self.question) } else { $0.answer(at: $1, answer) } }
    }

    private mutating func act(_ now: Double, _ change: (inout Show, Double) -> Void) {
        guard since != nil, show != nil else { return }
        let t = time(now)
        show!.tick(at: t)
        change(&show!, t)
        heard(t)
    }

    private mutating func heard(_ t: Double) {
        guard let show else { return }
        if let said = show.said(at: t) {
            // An "I" never ends a line on its own.
            if said.since != saidAt { (saidAt, state.says, state.sayings) = (said.since, said.text.replacing(" I ", with: " I\u{A0}"), state.sayings + 1) }
        } else {
            state.says = ""
        }
        (state.spoken, state.thumps) = (show.spoken, show.thumps)
        state.next = show.isFastAsleep(at: t) ? nil : show.isQuiet(at: t) ? 1.0 / 15 : 0
        // It was up for long enough to read.
        if let special, show.special == nil {
            (saidSpecial, self.special) = (special, nil)
            keep(always: true)
        }
        if show.isQuiet(at: t) { keep() }
    }

    private mutating func keep(always: Bool = false) {
        guard let show, always || kept != show.remembered else { return }
        kept = show.remembered
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        keeps = (try? encoder.encode(Keeps(memory: show.memory, special: saidSpecial, told: told, toldMadeUp: toldMadeUp))).map { String(decoding: $0, as: UTF8.self) }
    }
}

// MARK: Through a door

extension PooStage {
    /// What `sites/app/src/poo.ts` and `PooPart.kt` send. Only `frame` is answered with something to draw.
    private struct Message: Decodable {
        var type: String, now: Double
        var x, y, by, speed, points, zone: Double?
        var kind, name, around: String?
        var isAlone, isStill: Bool?

        var happened: Happened? {
            let (x, y, kind) = (x ?? 0, y ?? 0, kind ?? "")
            return switch type {
            case "show": .show(Owner(name: name ?? "", kind: kind, isAlone: isAlone ?? false, isStill: isStill ?? false, zone: zone ?? 0, around: around))
            case "gone": .gone
            case "turn": .turn(PooType(rawValue: kind) ?? .goodOl, by: by ?? 0, speed: speed ?? 0)
            case "land": .land(PooType(rawValue: kind) ?? .goodOl)
            case "touch": .touch
            case "finger": .finger(x: x, y: y)
            case "poke": .poke(x: x, y: y)
            case "grab": .grab(x: x, y: y)
            case "pull": .pull(x: x, y: y)
            case "letGo": .letGo
            default: nil
            }
        }
    }

    private struct Reply: Encodable { var state: State, words: [String], keeps: String? }

    /// Takes a message as JSON. The reply's JSON is his `state` and the frame's `words`, and its bytes are the frame's numbers.
    /// `keeps` is in it when it's new, and each time he's shown, in case the page before this one missed it.
    public mutating func reply(to message: Data) throws -> Packet {
        let message = try JSONDecoder().decode(Message.self, from: message)
        var pen = Pen()
        if message.type == "frame" {
            if let frame = frame(now: message.now, points: message.points ?? 1) { pen.write(frame) }
        } else if let happened = message.happened {
            hear(happened, now: message.now)
        }
        let isNew = message.type == "show" || keeps != toldKeeps
        toldKeeps = keeps
        return Packet(json: try JSONEncoder().encode(Reply(state: state, words: pen.words, keeps: isNew ? keeps : nil)), bytes: [pen.bytes])
    }

    /// Writes a frame as 32-bit floats, the smallest byte first:
    ///
    /// - The window's path and its background colour, then each item, back to front, until the numbers end.
    /// - Colour: red, green and blue as one number, then opacity.
    /// - Path: how many steps, then each: 0 and a point moves, 1 and a point draws a line, 2 and three points a curve, 3 closes it.
    /// - Item: 0 for a shape or 1 for words, its opacity, then its transform's a, b, c, d, tx and ty.
    /// - Shape: 1 and a path to clip to or 0, its path, its fill, then 1, a colour and a width for a stroke or 0.
    /// - Fill: 0 for none, 1 and a colour, 2 for a gradient from one point to another, or 3 for one from a centre out to a radius.
    ///   Both then have how many stops, and where each is and its colour.
    /// - Words: which of `words`, their size and colour, then 1, a colour and a width for an outline or 0.
    private struct Pen {
        var bytes = Data(), words: [String] = []

        mutating func write(_ numbers: Double...) { for number in numbers { withUnsafeBytes(of: Float(number).bitPattern.littleEndian) { bytes.append(contentsOf: $0) } } }
        mutating func write(_ point: Show.Point) { write(point.x, point.y) }
        mutating func write(_ color: Show.Color) { write(Double(color.hex), color.opacity) }

        mutating func write(_ path: Show.Path) {
            write(Double(path.steps.count))
            for step in path.steps {
                switch step {
                case .move(let to): write(0); write(to)
                case .line(let to): write(1); write(to)
                case .curve(let a, let b, let to): write(2); write(a); write(b); write(to)
                case .close: write(3)
                }
            }
        }

        mutating func write(_ stroke: Show.Stroke?) {
            guard let stroke else { return write(0) }
            write(1); write(stroke.color); write(stroke.width)
        }

        mutating func write(_ stops: [Show.Paint.Stop]) {
            write(Double(stops.count))
            for stop in stops { write(stop.at); write(stop.color) }
        }

        mutating func write(_ fill: Show.Paint?) {
            switch fill {
            case nil: write(0)
            case .flat(let color): write(1); write(color)
            case .linear(let stops, let from, let to): write(2); write(from); write(to); write(stops)
            case .radial(let stops, let center, let radius): write(3); write(center); write(radius); write(stops)
            }
        }

        mutating func write(_ kind: Double, _ opacity: Double, _ t: Show.Transform) { write(kind, opacity, t.a, t.b, t.c, t.d, t.tx, t.ty) }

        mutating func write(_ frame: Show.Frame) {
            write(Show.window)
            write(frame.background)
            for item in frame.items {
                switch item {
                case .shape(let shape) where shape.opacity > 0:
                    write(0, shape.opacity, shape.transform)
                    if let clip = shape.clip { write(1); write(clip) } else { write(0) }
                    write(shape.path); write(shape.fill); write(shape.stroke)
                case .text(let text) where text.opacity > 0:
                    write(1, text.opacity, text.transform)
                    write(Double(words.count), text.size); write(text.color); write(text.outline)
                    words.append(text.text)
                default: break
                }
            }
        }
    }
}
