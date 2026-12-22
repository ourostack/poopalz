import Foundation

/// The emailed sign-in link, `https://<host>/signin#<token>`. The token sits after the `#`, which browsers never send,
/// so it stays out of server logs and referrers.
public enum AccountEmailLink {
    /// The token, or nil when `url` isn't a sign-in link for one of `hosts`.
    public static func token(in url: URL, hosts: Set<String>) -> String? {
        guard url.scheme == "https", let host = url.host()?.lowercased(), hosts.contains(host),
              url.path().trimmingCharacters(in: ["/"]) == "signin",
              let token = url.fragment(), token.wholeMatch(of: /[A-Za-z0-9_-]{32,128}/) != nil else { return nil }
        return token
    }

    /// Trimmed, or nil when it can't be an address. The server's delivery is the real check.
    public static func cleanAddress(_ typed: String) -> String? {
        let address = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard address.utf8.count <= 254, address.wholeMatch(of: /[^@\s]+@[^@\s.]+(\.[^@\s.]+)+/) != nil else { return nil }
        return address
    }
}
