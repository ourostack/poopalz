import Foundation

/// Pal invite links: https://poopalz.com/p/<inviteCode>.
public enum InviteLink {
    public static let host = "poopalz.com"

    public static func url(for code: String) -> URL {
        URL(string: "https://\(host)/p/\(code.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? code)")!
    }

    /// What you send a pal, in your own voice: it goes out from your own Messages. The link's preview says who it's from
    /// too, and your handle is here for when a preview doesn't load.
    public static func words(handle: String) -> String {
        "You're my number one for number two 💩 Be my pal on Poopalz. I'm @\(handle)."
    }

    /// The invite code in a link the app was opened with (https://poopalz.com/p/CODE, www., or poopalz://p/CODE).
    public static func code(from url: URL) -> String? {
        let parts = url.pathComponents.filter { $0 != "/" }
        if url.scheme == "poopalz" {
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

    /// A code typed or pasted by a person: a bare code or a whole link.
    public static func code(fromInput input: String) -> String? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.contains("/"), let url = URL(string: trimmed.hasPrefix("http") || trimmed.hasPrefix("poopalz:") ? trimmed : "https://\(trimmed)") {
            return code(from: url)
        }
        return clean(trimmed)
    }

    /// Codes are 8 lowercase characters; the API takes any case, so we send them lowercased.
    static func clean(_ code: String) -> String? {
        let code = code.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard (3...64).contains(code.count), code.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }),
              code.unicodeScalars.allSatisfy(\.isASCII) else { return nil }
        return code
    }
}
