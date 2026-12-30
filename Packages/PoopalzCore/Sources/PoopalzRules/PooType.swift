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
