#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif

/// Pal invite links: https://poopalz.com/p/<inviteCode>.
public enum InviteLink {
    public static let host = "poopalz.com"

    /// The invite code in a link the app was opened with (https://poopalz.com/p/CODE, www., or poopalz://p/CODE).
    public static func code(from url: URL) -> String? {
        let parts = url.pathComponents.filter { $0 != "/" }
        if url.scheme?.lowercased() == "poopalz" {
            // poopalz://p/CODE puts "p" in the host.
            if url.host == "p", let code = parts.first { return clean(code) }
            if parts.count >= 2, parts[0] == "p" { return clean(parts[1]) }
            return nil
        }
        guard ["https", "http"].contains(url.scheme?.lowercased() ?? ""),
              let host = url.host?.lowercased(), host == Self.host || host == "www.\(Self.host)",
              parts.count >= 2, parts[0] == "p" else { return nil }
        return clean(parts[1])
    }

    /// Whether this is a pal's invite link, even one so mangled that `code(from:)` finds no code in it.
    public static func isInvite(_ url: URL) -> Bool {
        let parts = url.pathComponents.filter { $0 != "/" }
        switch url.scheme?.lowercased() {
        case "poopalz": return url.host == "p" || (url.host ?? "").isEmpty && parts.first == "p"
        case "https", "http": return [host, "www.\(host)"].contains(url.host?.lowercased()) && parts.first == "p"
        default: return false
        }
    }

    /// A code typed or pasted by a person: a bare code or a whole link.
    public static func code(fromInput input: String) -> String? {
        let trimmed = tidied(input)
        if trimmed.contains("/"), let url = URL(string: trimmed.hasPrefix("http") || trimmed.hasPrefix("poopalz:") ? trimmed : "https://\(trimmed)") {
            return code(from: url)
        }
        return clean(trimmed)
    }

    /// Codes are 8 lowercase characters; the API takes any case, so we send them lowercased.
    static func clean(_ code: String) -> String? {
        let code = tidied(code).lowercased()
        guard (3...64).contains(code.count), code.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }),
              code.unicodeScalars.allSatisfy(\.isASCII) else { return nil }
        return code
    }

    /// Without the spaces, new lines and invisible zero-width spaces that copying picks up.
    private static func tidied(_ text: String) -> String {
        func isSpace(_ character: Character) -> Bool { character.isWhitespace || character == "\u{200B}" }
        return String(text.drop(while: isSpace).reversed().drop(while: isSpace).reversed())
    }
}
