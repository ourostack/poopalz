import Foundation

/// Pal invite links: https://poopalz.com/p/<inviteCode>.
public enum InviteLink {
    public static let host = "poopalz.com"

    /// `contact` is the phone number or email it's texted to, so poopalz.com can fill it in on a waitlist. It rides after
    /// the "#", which browsers never send: the site gets it only if that person presses the button.
    public static func url(for code: String, contact: String? = nil) -> URL {
        let link = "https://\(host)/p/\(code.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? code)"
        guard let contact else { return URL(string: link)! }
        return URL(string: "\(link)#\(Data(contact.utf8).base64URL)")!
    }

    /// What you send a pal, in your own voice: it goes out from your own Messages. The link's preview says who it's from
    /// too, and your handle is here for when a preview doesn't load.
    public static func words(handle: String) -> String {
        "Join me on Poopalz 💩 When one of us goes, the other one knows. I'm @\(handle)."
    }

    /// A second text to someone who hasn't joined. You send it; the app never does.
    public static let nudge = "Still saving your seat 🚽"
    /// The same, to someone who has Poopalz and hasn't said yes. The link asks them.
    public static let nudgeHere = "You're on Poopalz! Tap to be pals 🚽"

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

    /// A code typed or pasted by a person: a bare code, a link, or the whole message a link came in.
    public static func code(fromInput input: String) -> String? {
        let words = input.split(whereSeparator: \.isWhitespace)
        for word in words where word.contains("/") {
            let link = word.trimmingCharacters(in: CharacterSet(charactersIn: "<>()[]\"'“”‘’.,;:!?"))
            let hasScheme = ["http://", "https://", "poopalz:"].contains { link.lowercased().hasPrefix($0) }
            if let url = URL(string: hasScheme ? link : "https://\(link)"), let code = code(from: url) { return code }
        }
        return words.count == 1 ? clean(String(words[0])) : nil
    }

    /// Codes are 8 lowercase characters; the API takes any case, so we send them lowercased.
    static func clean(_ code: String) -> String? {
        let code = code.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard (3...64).contains(code.count), code.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }),
              code.unicodeScalars.allSatisfy(\.isASCII) else { return nil }
        return code
    }
}
