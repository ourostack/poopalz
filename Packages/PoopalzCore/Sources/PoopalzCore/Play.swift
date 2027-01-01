import Foundation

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
