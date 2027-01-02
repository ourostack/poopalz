#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import PoopalzRules

/// Which of your pals have been lately, for your poo to tell you about. `YouAndPals` says who you are, and this asks our server
/// once for each time the page comes up, after everything else.
struct PalNews {
    /// Newest first, one for each pal.
    private(set) var latest: [FeedItem] = []
    /// Each look has its own, so a late answer, maybe to somebody else, changes nothing.
    private var round = 0
    private var hasFetched = false

    static func isMine(_ id: String) -> Bool { id.hasPrefix("visits-") }
    private var id: String { "visits-\(round)" }

    mutating func shown() { (round, hasFetched) = (round + 1, false) }

    /// Somebody else is here now.
    mutating func forget() { latest = [] }

    mutating func fetch(token: String?) -> Job? {
        guard let token, !hasFetched else { return nil }
        hasFetched = true
        return Job(id: id, work: .request("GET", "/v1/feed?limit=30", token: token))
    }

    mutating func answer(_ id: String, _ outcome: Outcome) {
        struct Feed: Decodable { var items: [FeedItem] }
        guard id == self.id, let feed = outcome.read(Feed.self, by: .poopalz) else { return }
        var seen: Set<String> = []
        latest = feed.items.filter { !$0.mine && PooType.onTheWheel.contains($0.type) }.sorted { $0.at > $1.at }.filter { seen.insert($0.from.id).inserted }
    }
}
