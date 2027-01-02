/// How a poo went, as a pal in your inner bowl sees it: everything on its page but what you typed.
public struct ShownDetails: Codable, Equatable, Sendable {
    public var bristol: Int?
    /// By name, so one from a newer app doesn't hide the rest.
    public var notices: [String]?
    public var ate: [String]?

    /// Nil when there's nothing to show.
    public init?(_ entry: GutLogEntry) {
        bristol = entry.bristol?.rawValue
        notices = entry.notices.isEmpty ? nil : GutNotice.allCases.filter(entry.notices.contains).map(\.rawValue)
        ate = entry.foods.isEmpty ? nil : entry.foods.map(\.rawValue)
        if bristol == nil, notices == nil, ate == nil { return nil }
    }

    /// "Type 4: smooth and soft, like a snake · Bloated · 🌶️🍺"
    public var words: String {
        let shape = bristol.flatMap(BristolType.init).map { "Type \($0.rawValue): \($0.summary.lowercased())" }
        let food = (ate ?? []).compactMap(Food.init).map(\.emoji).joined()
        return ([shape] + (notices ?? []).map { GutNotice(rawValue: $0)?.label } + [food.isEmpty ? nil : food]).compactMap(\.self).joined(separator: " · ")
    }
}
