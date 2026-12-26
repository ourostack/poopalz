import Foundation

/// The 13 kinds of poo, from the 2016 app (`Shits.swift`). Emoji are plain Unicode text,
/// drawn by the system font, never shipped as images (App Review Guidelines 4.5.6 and 5.2.5).
public enum PooType: String, CaseIterable, Codable, Sendable, Identifiable {
    case warning, gassy, baby, perfect, watery, coffee, pizza, beer, stanky, giant, spicy, explosive, goodOl

    public var id: String { rawValue }

    /// The kinds you can have had. A 🚨 is one that's still brewing, so it isn't on the wheel.
    public static let onTheWheel = allCases.filter { $0 != .warning }

    public var emoji: String {
        switch self {
        case .warning: "🚨"
        case .gassy: "💨"
        case .baby: "👶"
        case .perfect: "👌"
        case .watery: "💦"
        case .coffee: "☕️"
        case .pizza: "🍕"
        case .beer: "🍺"
        case .stanky: "😷"
        case .giant: "🐘"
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
}
