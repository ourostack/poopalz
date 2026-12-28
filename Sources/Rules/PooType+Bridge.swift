#if LEAN
import FoundationEssentials
#else
import Foundation
#endif

extension PooType {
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

    /// What this kind of poo quietly suggests about the gut, from health-research.md §1 "The bridge".
    /// A hint, never a measurement: the person's own Bristol pick, when they make one, always wins.
    public var hint: GutHint {
        switch self {
        case .baby, .brick: GutHint(bristol: 1...2)
        case .perfect, .goodOl: GutHint(bristol: 3...4)
        case .watery: GutHint(bristol: 6...7)
        case .explosive, .warning: GutHint(urgency: true)
        case .spicy: GutHint(burning: true)
        case .giant: GutHint(largeVolume: true)
        case .gassy: GutHint(bloating: true)
        case .coffee: GutHint(trigger: .coffee)
        case .pizza: GutHint(trigger: .food)
        case .beer: GutHint(trigger: .alcohol)
        case .stanky, .splash: GutHint()
        }
    }
}

/// The clinical meaning a wheel pick carries underneath the joke. Never shown as a diagnosis.
public struct GutHint: Equatable, Sendable {
    public enum Trigger: String, Codable, Sendable { case coffee, food, alcohol }

    /// The Bristol Stool Form Scale types this pick suggests, if any.
    public var bristol: ClosedRange<Int>?
    /// Needing to go *now* (Rome IV's urgency).
    public var urgency: Bool
    /// Pain or burning.
    public var burning: Bool
    /// A big one; straining is worth asking about.
    public var largeVolume: Bool
    /// Wind or bloating (HealthKit's `bloating`).
    public var bloating: Bool
    /// Food or drink worth checking for a link.
    public var trigger: Trigger?

    public init(bristol: ClosedRange<Int>? = nil, urgency: Bool = false, burning: Bool = false, largeVolume: Bool = false,
                bloating: Bool = false, trigger: Trigger? = nil) {
        self.bristol = bristol
        self.urgency = urgency
        self.burning = burning
        self.largeVolume = largeVolume
        self.bloating = bloating
        self.trigger = trigger
    }

    /// The form band the hint points at, when its Bristol range sits inside one band.
    public var form: StoolForm? {
        guard let bristol else { return nil }
        let low = BristolType(rawValue: bristol.lowerBound)?.form
        let high = BristolType(rawValue: bristol.upperBound)?.form
        return low == high ? low : nil
    }
}
