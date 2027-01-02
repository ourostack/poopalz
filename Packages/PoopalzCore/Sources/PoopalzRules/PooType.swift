/// The kinds of poo: 13 from the 2016 app (`Shits.swift`), then 🧱 and 🌊. Emoji are plain Unicode text,
/// drawn by the system font, never shipped as images (App Review Guidelines 4.5.6 and 5.2.5).
public enum PooType: String, CaseIterable, Codable, Sendable, Identifiable {
    case warning, gassy, baby, brick, perfect, watery, coffee, pizza, beer, stanky, giant, splash, spicy, explosive, goodOl

    public var id: String { rawValue }

    /// One from a newer app is a 💩 here, so it can't stop the rest of a feed or a loo from being read.
    public init(from decoder: any Decoder) throws {
        self = try PooType(rawValue: decoder.singleValueContainer().decode(String.self)) ?? .goodOl
    }

    /// The kinds you can pick. A 🚨 is one that's still brewing. 🍕 came off, and stays above for the ones already sent.
    public static let onTheWheel = allCases.filter { ![.warning, .pizza].contains($0) }

    public var emoji: String {
        switch self {
        case .warning: "🚨"
        case .gassy: "💨"
        case .baby: "👶"
        case .brick: "🧱"
        case .perfect: "👌"
        case .watery: "💦"
        case .coffee: "☕️"
        case .pizza: "🍕"
        case .beer: "🍺"
        case .stanky: "😷"
        case .giant: "🐘"
        case .splash: "🌊"
        case .spicy: "🔥"
        case .explosive: "💥"
        case .goodOl: "💩"
        }
    }

    public var hashtag: String {
        switch self {
        case .goodOl: "#good'ol"
        default: "#\(rawValue)"
        }
    }

    /// The colour it has on the wheel, from Ari's 2019 file. Three he hadn't drawn yet are mixed from them.
    public var hex: UInt32 {
        switch self {
        case .gassy: 0x889F2A
        case .baby: 0x3C7AC1
        case .brick: 0x96303C
        case .perfect: 0x4EAC63
        case .watery: 0x4E95B7
        case .coffee: 0x51554D
        case .beer: 0x9C9B00
        case .stanky: 0x629D1C
        case .giant: 0x6B8166
        case .splash: 0x2F629C
        case .spicy: 0xAA1427
        case .explosive: 0xF89836
        case .goodOl, .pizza, .warning: 0x61AFAE
        }
    }

    /// A friendly name for VoiceOver and captions, such as "Good ol'".
    public var name: String {
        switch self {
        case .warning: "Warning"
        case .gassy: "Gassy"
        case .baby: "Baby"
        case .brick: "Brick"
        case .perfect: "Perfect"
        case .watery: "Watery"
        case .coffee: "Coffee"
        case .pizza: "Pizza"
        case .beer: "Beer"
        case .stanky: "Stanky"
        case .giant: "Giant"
        case .splash: "Splash"
        case .spicy: "Spicy"
        case .explosive: "Explosive"
        case .goodOl: "Good ol'"
        }
    }

    /// Inside a sentence, such as "an explosive one".
    public var one: String {
        switch self {
        case .brick: "a brick"
        case .splash: "a splashy one"
        case .explosive: "an explosive one"
        default: "a \(name.lowercased()) one"
        }
    }
}
