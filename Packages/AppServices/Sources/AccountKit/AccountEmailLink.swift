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
}
