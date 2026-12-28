#if LEAN
import FoundationEssentials
#else
import Foundation
#endif

/// "What've you had since yesterday?", as food often takes a day or more to come through (Gut 2021, PMC8349893). They're
/// what the NHS's IBS page and NIDDK's on diarrhea name. Kept in the log by name, so one from a newer app can't stop an older one reading it.
public enum Food: String, CaseIterable, Sendable, Identifiable {
    case spicy, greasy, dairy, beans, veg, bread, sweet, coffee, fizzy, booze
    /// Not asked any more, but old entries have it.
    case meat

    public static let asked = allCases.filter { $0 != .meat }

    public var id: String { rawValue }

    public var emoji: String {
        switch self {
        case .spicy: "🌶️"
        case .greasy: "🍔"
        case .dairy: "🧀"
        case .meat: "🥩"
        case .beans: "🫘"
        case .veg: "🥦"
        case .bread: "🍞"
        case .sweet: "🍩"
        case .coffee: "☕️"
        case .fizzy: "🥤"
        case .booze: "🍺"
        }
    }

    public var label: String {
        switch self {
        case .spicy: "Spicy"
        case .greasy: "Greasy"
        case .dairy: "Dairy"
        case .meat: "Meat"
        case .beans: "Beans"
        case .veg: "Veg"
        case .bread: "Bread"
        case .sweet: "Sweet"
        case .coffee: "Coffee"
        case .fizzy: "Fizzy"
        case .booze: "Booze"
        }
    }
}

extension GutLogEntry {
    public var foods: [Food] { Food.allCases.filter { ate?.contains($0.rawValue) == true } }

    /// For the doctor's copy, their own words included.
    public var ateWords: String { (foods.map(\.label) + [ateNote ?? ""]).filter { !$0.isEmpty }.joined(separator: "; ") }
}
