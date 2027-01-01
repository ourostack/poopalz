/// Any JSON, for what a part's event or a job's answer says.
enum Value: Codable, Equatable, Sendable, ExpressibleByStringLiteral {
    case text(String)
    case number(Double)
    case flag(Bool)
    case list([Value])
    case fields([String: Value])
    case nothing

    init(stringLiteral text: String) { self = .text(text) }

    init(from decoder: any Decoder) throws {
        let value = try decoder.singleValueContainer()
        if value.decodeNil() { self = .nothing }
        else if let flag = try? value.decode(Bool.self) { self = .flag(flag) }
        else if let number = try? value.decode(Double.self) { self = .number(number) }
        else if let text = try? value.decode(String.self) { self = .text(text) }
        else if let list = try? value.decode([Value].self) { self = .list(list) }
        else { self = .fields(try value.decode([String: Value].self)) }
    }

    func encode(to encoder: any Encoder) throws {
        var value = encoder.singleValueContainer()
        switch self {
        case .text(let text): try value.encode(text)
        // A whole number is written without a point, because that is what a host reads as one.
        case .number(let number): if let whole = Int(exactly: number) { try value.encode(whole) } else { try value.encode(number) }
        case .flag(let flag): try value.encode(flag)
        case .list(let list): try value.encode(list)
        case .fields(let fields): try value.encode(fields)
        case .nothing: try value.encodeNil()
        }
    }

    var text: String? { if case .text(let text) = self { text } else { nil } }
    var number: Double? { if case .number(let number) = self { number } else { nil } }
    var flag: Bool? { if case .flag(let flag) = self { flag } else { nil } }
    var list: [Value]? { if case .list(let list) = self { list } else { nil } }
    /// One field, or nothing when this has none.
    subscript(field: String) -> Value? { if case .fields(let fields) = self { fields[field] } else { nil } }
}
