/// One part of a page, in the form every Ouro UI kit draws.
public struct Node: Encodable, Sendable, Equatable {
    /// Kept for as long as it's the same thing on screen, and never used for another.
    public var id: String
    public var component: String
    public var props: [String: Prop]
    public var children: [Node]

    public init(_ component: String, _ id: String, _ props: [String: Prop] = [:], _ children: [Node] = []) {
        (self.component, self.id, self.props, self.children) = (component, id, props, children)
        assert(saysWhatItShows, "\(id) shows words its @label leaves out, so no kit draws the page: put them first in the @label")
    }

    /// Voice control finds a button by the words on it, so its name for a screen reader has them too.
    private var saysWhatItShows: Bool {
        guard case .text(let heard)? = props["@label"], case .text(let shown)? = props["label"] else { return true }
        return heard.lowercased().contains(shown.lowercased())
    }
}

public enum Prop: Encodable, Sendable, Equatable, ExpressibleByStringInterpolation, ExpressibleByIntegerLiteral, ExpressibleByBooleanLiteral, ExpressibleByArrayLiteral {
    case text(String)
    case number(Int)
    case flag(Bool)
    /// Such as the ids of the children that go in one of a part's places.
    case list([String])

    public init(stringLiteral text: String) { self = .text(text) }
    public init(integerLiteral number: Int) { self = .number(number) }
    public init(booleanLiteral flag: Bool) { self = .flag(flag) }
    public init(arrayLiteral list: String...) { self = .list(list) }

    public func encode(to encoder: any Encoder) throws {
        var value = encoder.singleValueContainer()
        switch self {
        case .text(let text): try value.encode(text)
        case .number(let number): try value.encode(number)
        case .flag(let flag): try value.encode(flag)
        case .list(let list): try value.encode(list)
        }
    }
}
