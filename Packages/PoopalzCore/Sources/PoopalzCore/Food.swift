import Foundation

extension GutLogEntry {
    public var foods: [Food] { Food.allCases.filter { ate?.contains($0.rawValue) == true } }

    /// For the doctor's copy, their own words included.
    public var ateWords: String { (foods.map(\.label) + [ateNote ?? ""]).filter { !$0.isEmpty }.joined(separator: "; ") }
}
