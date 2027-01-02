#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import PoopalzRules

/// Which of your pals have been lately, for your poo to tell you about. `YouAndPals` says who you are, and this asks our server
/// once for each time the page comes up, after everything else, and again when a page calls `shown` for another look.
struct PalNews {
    /// Newest first, one for each pal.
    private(set) var latest: [FeedItem] = []
    /// The top of The Toilet, whoever's and whatever kind it is.
    private(set) var newest: FeedItem?
    /// Each look has its own, so a late answer, maybe to somebody else, changes nothing.
    private var round = 0
    private var hasFetched = false
    /// Our server doesn't know you any more, so the page goes to `Leaving`.
    private(set) var isSignedOut = false

    static func isMine(_ id: String) -> Bool { id.hasPrefix("visits-") }
    private var id: String { "visits-\(round)" }

    mutating func shown() { (round, hasFetched, isSignedOut) = (round + 1, false, false) }

    /// Somebody else is here now.
    mutating func forget() { (latest, newest) = ([], nil) }

    mutating func fetch(token: String?) -> Job? {
        guard let token, !hasFetched else { return nil }
        hasFetched = true
        return Job(id: id, work: .request("GET", "/v1/feed?limit=30", token: token))
    }

    mutating func answer(_ id: String, _ outcome: Outcome) {
        struct Feed: Decodable { var items: [FeedItem] }
        guard id == self.id else { return }
        isSignedOut = outcome.isSignedOut
        guard let feed = outcome.read(Feed.self, by: .poopalz) else { return }
        newest = feed.items.max { $0.at < $1.at }
        var seen: Set<String> = []
        latest = feed.items.filter { !$0.mine && PooType.onTheWheel.contains($0.type) }.sorted { $0.at > $1.at }.filter { seen.insert($0.from.id).inserted }
    }
}
