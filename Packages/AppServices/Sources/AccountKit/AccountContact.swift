import Foundation

/// What someone typed into a field that takes a phone number or an email address. The server reads it by the same rules
/// (`contact.ts`) and has the last word; this is for the button's words and for catching a typo before asking.
public enum AccountContact: Equatable, Sendable {
    case email(String)
    /// With its country code: `+15552010123`.
    case phone(String)

    /// An email address when there's an @ in it, and a phone number otherwise. Without a country code it's a US or
    /// Canadian number. Nil when it can't be either.
    public init?(_ typed: String) {
        // Contacts can wrap a number in invisible direction marks, and write "+44 (0)20" for +44 20.
        let text = String(typed.unicodeScalars.filter { $0.properties.generalCategory != .format }).trimmingCharacters(in: .whitespacesAndNewlines)
        if text.contains("@") {
            guard text.utf8.count <= 254, text.wholeMatch(of: /[^@\s]+@[^@\s.]+(\.[^@\s.]+)+/) != nil else { return nil }
            self = .email(text)
            return
        }
        guard text.wholeMatch(of: /\+?[0-9\s().\-\u{2010}-\u{2015}]+/) != nil else { return nil }
        let abroad = text.hasPrefix("+") || text.hasPrefix("00")
        var digits = text
        if abroad, let trunk = digits.range(of: "(0)") { digits.removeSubrange(trunk) }
        if digits.hasPrefix("00") { digits.removeFirst(2) }
        digits.removeAll { !$0.isNumber }
        if abroad, !digits.hasPrefix("1") {
            guard digits.wholeMatch(of: /[2-9][0-9]{7,14}/) != nil else { return nil }
            self = .phone("+\(digits)")
            return
        }
        guard let number = digits.wholeMatch(of: /1?([2-9][0-9]{2}[2-9][0-9]{6})/)?.1 else { return nil }
        self = .phone("+1\(number)")
    }

    /// Where a number saved without its country code is a +1 one.
    private static let plusOne: Set<String> = ["US", "CA", "PR", "GU", "VI", "AS", "MP"]

    /// A number out of somebody's contacts, as `+15552010123`, when it's certain to be a +1 number: those are the only ones
    /// we can text a code to. Without a country code that takes a phone from there, since ten digits in India can be a
    /// stranger's American number. Nil otherwise.
    public static func surelyPlusOne(_ typed: String, region: String? = Locale.current.region?.identifier) -> String? {
        let digits = typed.filter { $0 == "+" || ($0.isASCII && $0.isNumber) }
        guard digits.hasPrefix("+1") || (!digits.hasPrefix("+") && !digits.hasPrefix("0") && region.map(plusOne.contains) == true),
              case .phone(let number) = AccountContact(typed), number.hasPrefix("+1") else { return nil }
        return number
    }

    /// What to send the server.
    public var address: String {
        switch self {
        case .email(let address), .phone(let address): address
        }
    }

    /// For showing back: a US or Canadian number as (555) 201-0123, anything else as it is.
    public var formatted: String {
        guard case .phone(let number) = self, let parts = number.wholeMatch(of: /\+1([0-9]{3})([0-9]{3})([0-9]{4})/) else { return address }
        return "(\(parts.1)) \(parts.2)-\(parts.3)"
    }
}

/// The six digits texted or emailed to someone signing in.
public enum AccountCode {
    public static let length = 6

    /// Only its digits, so "123 456" pasted from a message works.
    public static func clean(_ typed: String) -> String {
        String(typed.filter { $0.isASCII && $0.isNumber }.prefix(length))
    }
}
