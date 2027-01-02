/// The handle rule the API enforces (`api/src/handles.ts`), so most mistakes are caught as you type.
/// The API still has the last word: only it knows what's taken or not allowed.
public enum Handle {
    public static let maxLength = 20

    /// What you typed as it will be stored: lowercase, with no spaces around it or @ in front.
    public static func clean(_ input: String) -> String {
        let trimmed = input.trimmed.lowercased()
        return trimmed.hasPrefix("@") ? String(trimmed.dropFirst()) : trimmed
    }

    /// What's wrong with a cleaned handle, in words for a person, or nil when its shape is fine.
    public static func problem(_ handle: String) -> String? {
        if !handle.allSatisfy({ isPlain($0) || $0 == "-" || $0 == "_" }) { return "Letters, numbers, - and _ only." }
        if handle.count < 3 { return "At least 3 characters." }
        if handle.count > maxLength { return "\(maxLength) characters at most." }
        let marks: Set<Character> = ["-", "_"]
        if let first = handle.first, let last = handle.last, marks.contains(first) || marks.contains(last) { return "Start and end with a letter or number." }
        return nil
    }

    /// A first guess from a name in our letters, with any marks taken off, or an empty string when it has nothing to use.
    /// PoopalzCore has `suggestion(from:)` too, which reads other alphabets: that takes more of Foundation than Android and the web have.
    public static func suggestion(fromLatin name: String) -> String {
        let slug = String(name.lowercased().compactMap { isPlain($0) ? $0 : plain[$0] }.prefix(maxLength))
        return problem(slug) == nil ? slug : ""
    }

    private static func isPlain(_ letter: Character) -> Bool { ("a"..."z").contains(letter) && letter.isASCII || ("0"..."9").contains(letter) && letter.isASCII }

    /// "é" to "e", and "ễ" too. Swift takes a letter and its marks for the same character as the one that has them built in.
    private static let plain: [Character: Character] = {
        let marks = "\u{300}\u{301}\u{302}\u{303}\u{304}\u{306}\u{307}\u{308}\u{309}\u{30A}\u{30B}\u{30C}\u{31B}\u{323}\u{324}\u{326}\u{327}\u{328}\u{32E}\u{331}".unicodeScalars.map(String.init)
        var plain: [Character: Character] = [:]
        for letter in "abcdefghijklmnopqrstuvwxyz" {
            for mark in marks {
                for second in [""] + marks { plain[Character("\(letter)\(mark)\(second)")] = letter }
            }
        }
        return plain
    }()
}

/// The API's answer about a handle.
public struct HandleCheck: Codable, Sendable, Equatable {
    public var available: Bool
    public var reason: String?
    /// A free handle near a taken one.
    public var suggestion: String?

    public init(available: Bool, reason: String? = nil, suggestion: String? = nil) {
        self.available = available
        self.reason = reason
        self.suggestion = suggestion
    }
}

/// Who an invite is from.
public struct Inviter: Codable, Sendable, Equatable {
    public var name: String
    public var handle: String

    public init(name: String, handle: String) {
        self.name = name
        self.handle = handle
    }
}

extension String {
    /// Without the spaces and line breaks around it.
    public var trimmed: String {
        // A zero-width space can come along with a paste.
        func isBlank(_ letter: Character?) -> Bool { letter?.isWhitespace == true || letter == "\u{200B}" }
        var text = self[...]
        while isBlank(text.first) { text.removeFirst() }
        while isBlank(text.last) { text.removeLast() }
        return String(text)
    }
}
