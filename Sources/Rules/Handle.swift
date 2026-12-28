#if LEAN
import FoundationEssentials
#else
import Foundation
#endif

/// The handle rule the API enforces (`api/src/handles.ts`), so most mistakes are caught as you type.
/// The API still has the last word: only it knows what's taken or not allowed.
public enum Handle {
    public static let maxLength = 20

    /// What you typed as it will be stored: lowercase, with no spaces around it or @ in front.
    public static func clean(_ input: String) -> String {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return trimmed.hasPrefix("@") ? String(trimmed.dropFirst()) : trimmed
    }

    /// What's wrong with a cleaned handle, in words for a person, or nil when its shape is fine.
    public static func problem(_ handle: String) -> String? {
        if !handle.unicodeScalars.allSatisfy({ allowed.contains($0) }) { return "Letters, numbers, - and _ only." }
        if handle.count < 3 { return "At least 3 characters." }
        if handle.count > maxLength { return "\(maxLength) characters at most." }
        let marks: Set<Character> = ["-", "_"]
        if let first = handle.first, let last = handle.last, marks.contains(first) || marks.contains(last) { return "Start and end with a letter or number." }
        return nil
    }

    /// A first guess from a name, or an empty string when the name has nothing to use.
    public static func suggestion(from name: String) -> String {
        let latin = name.applyingTransform(.toLatin, reverse: false) ?? name
        let plain = (latin.applyingTransform(.stripDiacritics, reverse: false) ?? latin).lowercased()
        var slug = ""
        for scalar in plain.unicodeScalars where letters.contains(scalar) && slug.count < maxLength { slug.unicodeScalars.append(scalar) }
        return problem(slug) == nil ? slug : ""
    }

    private static let letters = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789")
    private static let allowed = letters.union(CharacterSet(charactersIn: "-_"))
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
