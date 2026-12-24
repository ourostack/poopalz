import Foundation

/// The Bristol Stool Form Scale, types 1 (hard lumps) to 7 (watery) (Lewis & Heaton 1997).
/// The words are our own plain descriptions; the app draws each type as a simple original shape.
public enum BristolType: Int, CaseIterable, Codable, Sendable, Identifiable, Comparable {
    case one = 1, two, three, four, five, six, seven

    public var id: Int { rawValue }

    public static func < (lhs: BristolType, rhs: BristolType) -> Bool { lhs.rawValue < rhs.rawValue }

    /// A short plain description.
    public var summary: String {
        switch self {
        case .one: "Separate hard lumps"
        case .two: "Lumpy and sausage-shaped"
        case .three: "Sausage with cracks"
        case .four: "Smooth and soft, like a snake"
        case .five: "Soft blobs with clear edges"
        case .six: "Mushy, fluffy pieces"
        case .seven: "Watery, no solid pieces"
        }
    }

    /// The band Rome IV's subtyping groups the type into: 1–2 hard, 6–7 loose, the rest in between.
    public var form: StoolForm {
        switch self {
        case .one, .two: .hard
        case .three, .four, .five: .middle
        case .six, .seven: .loose
        }
    }
}

/// A coarse band of stool form, as Rome IV groups Bristol types (StatPearls, NBK534810).
public enum StoolForm: String, CaseIterable, Codable, Sendable {
    case hard, middle, loose

    /// Plain words for the band.
    public var words: String {
        switch self {
        case .hard: "on the hard side"
        case .middle: "in the comfy middle"
        case .loose: "on the loose side"
        }
    }
}

/// Things worth noticing that are private, never shared with pals. They leave the phone only inside the locked backup.
/// Constipation to cramps match Apple Health's symptoms, and go there only if the person turns that on.
/// `HealthSource` says why blood, black stool and pale stool are worth a doctor's look.
public enum GutNotice: String, CaseIterable, Codable, Sendable, Identifiable {
    case blood, black, pale, pain, constipation, diarrhea, bloating, cramps

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .constipation: "Constipated"
        case .diarrhea: "The runs"
        case .bloating: "Bloated"
        case .cramps: "Cramps"
        case .blood: "Blood"
        case .black: "Black stool"
        case .pale: "Pale stool"
        case .pain: "Pain"
        }
    }

    /// Blood, black (tarry) and pale (chalky) stool are worth getting checked even once.
    public var isRedFlag: Bool { [.blood, .black, .pale].contains(self) }
}
