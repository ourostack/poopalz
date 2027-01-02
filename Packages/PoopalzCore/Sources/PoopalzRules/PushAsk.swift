/// Why notifications are worth a yes, asked at the moment there's something to hear about.
public enum PushAsk: Equatable, Sendable {
    /// You just sent an invite, to this person when we know who.
    case joins(String?)
    /// You asked someone who's already here.
    case saysYes(String)
    /// You just became pals.
    case drops(String)
    /// You're back on a new phone, or you've just dropped your first.
    case pals

    public var question: String {
        switch self {
        case .joins(let name): "Want to know when \(name ?? "your pal") joins?"
        case .saysYes(let name): "Want to know when \(name) says yes?"
        case .drops(let name): "Want to know when \(name) drops one?"
        case .pals: "Want to know when your pals poo?"
        }
    }
}
