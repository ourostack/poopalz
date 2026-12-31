/// One part of a page, in the form every Ouro UI kit draws.
public struct Node: Encodable, Sendable, Equatable {
    /// Kept for as long as it's the same thing on screen, and never used for another.
    public var id: String
    public var component: String
    public var props: [String: Prop]
    public var children: [Node]

    public init(_ component: String, _ id: String, _ props: [String: Prop] = [:], _ children: [Node] = []) {
        (self.component, self.id, self.props, self.children) = (component, id, props, children)
    }
}

public enum Prop: Encodable, Sendable, Equatable, ExpressibleByStringInterpolation, ExpressibleByIntegerLiteral, ExpressibleByBooleanLiteral {
    case text(String)
    case number(Int)
    case flag(Bool)

    public init(stringLiteral text: String) { self = .text(text) }
    public init(integerLiteral number: Int) { self = .number(number) }
    public init(booleanLiteral flag: Bool) { self = .flag(flag) }

    public func encode(to encoder: any Encoder) throws {
        var value = encoder.singleValueContainer()
        switch self {
        case .text(let text): try value.encode(text)
        case .number(let number): try value.encode(number)
        case .flag(let flag): try value.encode(flag)
        }
    }
}
