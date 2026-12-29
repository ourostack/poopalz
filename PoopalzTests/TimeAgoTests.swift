import Foundation
import Testing
@testable import Poopalz

struct TimeAgoTests {
    private let then = Date(timeIntervalSinceReferenceDate: 800_000_000)

    @Test(arguments: [(-3, "just now"), (0, "just now"), (59, "just now"), (60, "1 minute ago"), (119, "1 minute ago"), (120, "2 minutes ago"), (3 * 3600, "3 hours ago"), (86400, "yesterday"), (2 * 86400, "2 days ago")])
    func keepsUp(seconds: Int, words: String) {
        #expect(timeAgo(then, now: then.addingTimeInterval(Double(seconds))) == words)
    }

    @Test func itIsShorterWhereThereIsLittleRoom() {
        #expect(timeAgo(then, now: then.addingTimeInterval(120), isBrief: true).count < "2 minutes ago".count)
        #expect(timeAgo(then, now: then.addingTimeInterval(5), isBrief: true) == "just now")
    }
}
