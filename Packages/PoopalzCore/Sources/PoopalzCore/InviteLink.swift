import Foundation

/// Reading the code in one is in PoopalzRules.
extension InviteLink {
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

    /// Whether this is a pal's invite link, even one so mangled that `code(from:)` finds no code in it.
    public static func isInvite(_ url: URL) -> Bool {
        let parts = url.pathComponents.filter { $0 != "/" }
        switch url.scheme?.lowercased() {
        case "poopalz": return url.host == "p" || (url.host ?? "").isEmpty && parts.first == "p"
        case "https", "http": return [host, "www.\(host)"].contains(url.host?.lowercased()) && parts.first == "p"
        default: return false
        }
    }
}
