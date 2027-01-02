import Foundation
import Locks
import PoopalzRules
import Testing
@testable import PoopalzPages

/// The Toilet of somebody signed in, against a phone and a server that say what each test has them say.
@Suite struct RealFeedTests {
    static let now = Date(timeIntervalSince1970: 1_800_000_000)
    static let maya = PersonRef(id: "MAYA", name: "Maya"), sam = PersonRef(id: "SAM", name: "Sam")

    static func drop(_ id: String, _ minutesAgo: Double, by person: PersonRef = maya, here: Bool? = nil, reactions: [Reaction] = [], details: [String: String]? = nil) -> FeedItem {
        var item = FeedItem(id: id, from: person, type: .stanky, at: now.addingTimeInterval(-minutesAgo * 60), mine: person.id == sam.id, reactions: reactions, here: here)
        item.details = details
        return item
    }

    static func page(_ items: [FeedItem], next: String? = nil) throws -> String {
        struct Page: Encodable { var items: [FeedItem], nextBefore: String? }
        return String(decoding: try JSONEncoder.poopalz.encode(Page(items: items, nextBefore: next)), as: UTF8.self)
    }

    /// Maya, and a duo with her since an hour ago.
    static let pals = #"{"pals":[{"id":"MAYA","name":"Maya","since":"2027-01-15T07:00:00.000Z"}]}"#

    static let shown = ShownDetails(GutLogEntry(type: .stanky, at: now, bristol: .four))!

    private func opened(_ path: String = "toilet") throws -> FakeHost { try FakeHost(path, phone: FakeHost.sam, keys: FakeHost.samsToken) }

    /// Up to the feed's first page, which the test answers.
    private func asked(_ path: String = "toilet") throws -> FakeHost {
        var app = try opened(path)
        try app.toFeed()
        return app
    }

    /// With these drops, and nothing going on.
    private func showing(_ items: [FeedItem], next: String? = nil) throws -> FakeHost {
        var app = try asked()
        try app.answer(200, Self.page(items, next: next))
        try app.fail("offline")
        #expect(app.job == nil)
        return app
    }

    // MARK: Looking

    @Test func aSlowFirstLookNeverSaysItsQuiet() throws {
        var app = try opened()
        #expect(app.words.contains("Getting the newest drops…"))
        try app.toFeed()
        #expect(app.requests == ["GET /v1/pals", "GET /v1/feed?limit=30"])
        #expect(app.words.contains("Getting the newest drops…") && !app.words.contains("Felix") && !app.words.contains("Who's going first?"))
        try app.answer(200, Self.page([Self.drop("a", 6)]))
        #expect(app.words.contains("Maya") && !app.words.contains("Getting the newest drops…"))
        #expect(app.prop("a", "description") as? String == "dropped a stanky one · 6 minutes ago")
        #expect(app.prop("duo-MAYA", "title") as? String == "You and Maya")
    }

    @Test func nobodySignedInSeesTheMadeUpOnes() throws {
        let app = try FakeHost("toilet")
        #expect(app.words.contains("Felix") && app.requests.isEmpty)
    }

    @Test func anEmptyOneSaysSoOnceItIsKnown() throws {
        var app = try opened()
        try app.fail("unsupported")
        try app.answer(200, #"{"pals":[]}"#)
        #expect(!app.words.contains("All quiet in here"))
        try app.answer(200, Self.page([]))
        #expect(app.words.contains("All quiet in here"))
    }

    @Test func offlineKeepsWhatItHadAndLooksAgainWithTheSignal() throws {
        var app = try showing([Self.drop("a", 6)])
        try app.tell(["type": "life", "state": "foreground"])
        try app.fail("unsupported")
        try app.fail("offline")
        #expect(app.prop("toilet-problem", "title") as? String == "You’re offline" && app.prop("toilet-problem", "text") as? String == "Showing what we had.")
        #expect(app.prop("a", "title") as? String == "Maya" && app.job == nil)
        try app.tell(["type": "device", "change": "network", "value": "online"])
        try app.toFeed()
        try app.answer(200, Self.page([Self.drop("b", 1)]))
        #expect(app.prop("toilet-problem", "title") == nil && app.prop("b", "title") != nil && app.prop("a", "title") == nil)
    }

    @Test func aFailedFirstLookCanBeTriedAgain() throws {
        var app = try asked()
        try app.answer(503)
        #expect(app.prop("toilet-problem", "title") as? String == "Couldn’t get the newest drops")
        #expect(!app.words.contains("All quiet in here") && !app.words.contains("Getting the newest drops…"))
        try app.press("toilet-retry")
        #expect(app.prop("toilet-retry", "busy") as? Bool == true)
        try app.toFeed()
        try app.answer(200, Self.page([Self.drop("a", 6)]))
        #expect(app.prop("toilet-problem", "title") == nil && app.prop("a", "title") != nil)
    }

    @Test func somebodyOurServerDoesntKnowIsSignedOut() throws {
        var app = try asked()
        try app.answer(401)
        #expect(app.nodes.contains { ($0["id"] as? String)?.hasPrefix("leaving") == true } && app.prop("toilet", "gap") == nil)
    }

    /// The token was read again meanwhile, so that answer is about one that may be gone.
    @Test func aLateAnswerAboutAnOldTokenSignsNobodyOut() throws {
        var app = try showing([Self.drop("a", 6)])
        try app.press("a-react")
        let late = app.job
        app.keys["api-token"] = Data("newer".utf8)
        try app.tell(["type": "life", "state": "foreground"])
        try app.answer(401, to: late)
        #expect(app.prop("a", "title") != nil && app.requests.last == "POST /v1/drops/a/reactions")
        #expect(app.requests.filter { $0 == "POST /v1/drops/a/reactions" }.count == 2)
    }

    @Test func nothingOfTheLastPersonShowsToTheNext() throws {
        var app = try asked()
        let late = app.job
        app.phone["poopalz.account"] = .fields(["$bytes": .text(Data(#"{"id":"PAT","name":"Pat","signIns":["email"]}"#.utf8).base64EncodedString())])
        try app.tell(["type": "life", "state": "foreground"])
        try app.answer(200, Self.page([Self.drop("a", 6)]), to: late)
        #expect(app.prop("a", "title") == nil && app.words.contains("Getting the newest drops…"))
    }

    @Test func olderOnesComeWhenAskedForAndNoneTwice() throws {
        var app = try showing([Self.drop("a", 6), Self.drop("b", 30)], next: "then_b")
        // The duo is from before the last one here, so drops in between may still be to come.
        #expect(app.prop("duo-MAYA", "title") == nil)
        try app.press("toilet-older")
        #expect(app.requests.last == "GET /v1/feed?limit=30&before=then_b" && app.prop("toilet-older", "busy") as? Bool == true)
        try app.answer(200, Self.page([Self.drop("b", 30), Self.drop("c", 90)]))
        #expect(app.nodes.filter { $0["id"] as? String == "b" }.count == 1)
        #expect(app.prop("c", "title") != nil && app.prop("duo-MAYA", "title") != nil && app.prop("toilet-older", "label") == nil)
    }

    @Test func aNotificationsDropIsFoundFurtherDownAndStaysNews() throws {
        var app = try asked("toilet?drop=old")
        try app.answer(200, Self.page([Self.drop("a", 90)], next: "then_a"))
        #expect(app.requests.last == "GET /v1/feed?limit=30&before=then_a")
        try app.answer(200, Self.page([Self.drop("old", 600)], next: "then_old"))
        try app.fail("offline")
        #expect(app.prop("old-metoo", "label") != nil && app.prop("a-metoo", "label") == nil)
    }

    // MARK: Reactions

    @Test func aReactionShowsAtOnceAndIsTakenBack() throws {
        var app = try showing([Self.drop("a", 6)])
        try app.press("a-react")
        #expect(app.prop("a-react", "label") as? String == "Take back 🙌" && app.requests.last == "POST /v1/drops/a/reactions")
        #expect(try app.sent() == ["emoji": "🙌"])
        // Before the first got there.
        let first = app.job
        try app.press("a-react")
        #expect(app.prop("a-react", "label") as? String == "React 🙌" && app.job == nil)
        try app.answer(201, to: first)
        #expect(app.requests.last == "DELETE /v1/drops/a/reactions")
        try app.answer(200)
        #expect(app.prop("a-react", "label") as? String == "React 🙌" && app.job == nil)
    }

    @Test func aReactionThatFailsGoesBackToWhatItWasAndSaysSo() throws {
        let fire = Reaction(from: Self.sam, emoji: "🔥", at: Self.now)
        var app = try showing([Self.drop("a", 6, reactions: [fire])])
        try app.press("a-react")
        #expect(app.words.contains("🙌 You") && !app.words.contains("🔥 You"))
        try app.fail("offline")
        #expect(app.words.contains("🔥 You") && !app.words.contains("🙌 You"))
        #expect(app.prop("a-trouble", "title") as? String == "Couldn’t send that reaction")
        #expect((app.last["say"] as? String)?.hasPrefix("Couldn’t send that reaction") == true)
        try app.press("a-react")
        #expect(app.prop("a-trouble", "title") == nil)
    }

    /// The list was made before the reaction got there.
    @Test func aListOnItsWayDoesntUndoAReaction() throws {
        var app = try showing([Self.drop("a", 6)])
        try app.tell(["type": "life", "state": "foreground"])
        try app.toFeed()
        let list = app.job
        try app.press("a-react")
        try app.answer(201)
        try app.answer(200, Self.page([Self.drop("a", 6)]), to: list)
        #expect(app.prop("a-react", "label") as? String == "Take back 🙌")
    }

    /// An older page says nothing of the drops above it, and a look that fails says nothing at all.
    @Test func aSentReactionStaysThroughOlderOnesAndAFailedLook() throws {
        var app = try showing([Self.drop("a", 6)], next: "then_a")
        try app.press("a-react")
        try app.answer(201)
        try app.press("toilet-older")
        #expect(app.prop("a-react", "label") as? String == "Take back 🙌")
        try app.answer(200, Self.page([Self.drop("c", 90)]))
        // The inner bowl.
        try app.fail("offline")
        try app.tell(["type": "life", "state": "foreground"])
        try app.toFeed()
        #expect(app.prop("a-react", "label") as? String == "Take back 🙌")
        try app.fail("offline")
        try app.press("a-react")
        #expect(app.prop("a-react", "label") as? String == "React 🙌" && app.requests.last == "DELETE /v1/drops/a/reactions")
    }

    // MARK: Your own

    private func said(_ kind: PooType?, _ feed: inout RealFeed) { feed.put(kind, as: "a-too-1", too: "a", now: Self.now) }

    /// Signed in, with `a` on the list and nothing going on.
    private func feed() throws -> RealFeed {
        var feed = RealFeed(), job: Job? = feed.shown(seeking: nil)
        let account = try #require(FakeHost.sam[SavedAccount.account])
        for outcome in [.value(account, bytes: []), .failed("missing"), .value(.number(0), bytes: [Data("made-up".utf8)]), .failed("unsupported"), .got(Self.pals), .got(try Self.page([Self.drop("a", 6, here: true)])), .failed("offline")] as [Outcome] {
            job = feed.answer(try #require(job).id, outcome, now: Self.now)
        }
        #expect(job == nil && feed.items.map(\.id) == ["a"])
        return feed
    }

    @Test func meTooGoesToOurServerAsOneDropThoughTriedTwice() throws {
        var feed = try feed()
        said(.spicy, &feed)
        let first = try feed.asks(), sent = try first.sent()
        #expect(first.asks == "POST /v1/drops")
        #expect(sent["type"] == "spicy" && sent["too"] == "a" && sent["to"] == "all" && sent["day"] == "2027-01-15" && sent["at"] == "2027-01-15T08:00:00.000Z")
        #expect(feed.items.map(\.id) == ["a", "a-too-1"] && feed.hasJoined("a") && feed.waiting.isEmpty)
        _ = feed.answer(first.id, .failed("timed-out"), now: Self.now)
        #expect(feed.waiting == ["a-too-1"])
        let later = try #require(feed.nextWork())
        let second = try feed.asks(at: later)
        #expect(try second.sent() == sent)
        _ = feed.answer(second.id, .got(#"{"drop":{"id":"mine"}}"#, 201), now: later)
        #expect(feed.waiting.isEmpty && feed.nextWork() == nil)
        // It's in the list once, when the list has it.
        try feed.looksAgain([Self.drop("mine", 0, by: Self.sam), Self.drop("a", 6)])
        #expect(feed.items.map(\.id) == ["mine", "a"] && feed.hasJoined("a"))
        // Deleted on another phone.
        try feed.looksAgain([Self.drop("a", 6)])
        #expect(feed.items.map(\.id) == ["a"])
    }

    @Test func aWarningThatLandsIsTheSameDropAndAFalseAlarmGoes() throws {
        var feed = try feed()
        said(.warning, &feed)
        let warning = try feed.asks(), key = try #require(try warning.sent()["clientId"]?.text)
        // It landed before the first got there.
        said(.spicy, &feed)
        let next = feed.answer(warning.id, .got(#"{"drop":{"id":"mine"}}"#, 201), now: Self.now), landed = try #require(next)
        #expect(try landed.sent()["clientId"]?.text == key && landed.sent()["type"] == "spicy")
        _ = feed.answer(landed.id, .got(#"{"drop":{"id":"mine"}}"#), now: Self.now)
        said(nil, &feed)
        #expect(feed.items.map(\.id) == ["a"])
        #expect(try feed.asks().asks == "DELETE /v1/drops/\(key)")
    }

    @Test func aLandingThatDoesntGetThereWaitsAndIsTriedOnce() throws {
        var feed = try feed()
        said(.warning, &feed)
        _ = feed.answer(try feed.asks().id, .got(#"{"drop":{"id":"mine"}}"#, 201), now: Self.now)
        said(.spicy, &feed)
        _ = feed.answer(try feed.asks().id, .failed("offline"), now: Self.now)
        #expect(feed.items.contains { $0.id == "a-too-1" } && feed.waiting.contains("a-too-1"))
        // While it's on its way again there's nothing to wake up for.
        _ = try feed.asks(at: try #require(feed.nextWork()))
        #expect(feed.nextWork() == nil)
    }

    @Test func whatWasntSentIsntSentAsSomebodyElse() throws {
        var feed = try feed()
        said(.spicy, &feed)
        _ = feed.answer(try feed.asks().id, .failed("offline"), now: Self.now)
        feed.react(to: "a", with: Chosen("🙌"), now: Self.now)
        let pat = Value.fields(["$bytes": .text(Data(#"{"id":"PAT","name":"Pat","signIns":["email"]}"#.utf8).base64EncodedString())])
        var job: Job? = feed.shown(seeking: nil)
        for outcome in [.value(pat, bytes: []), .failed("missing"), .value(.number(0), bytes: [Data("pats".utf8)])] as [Outcome] {
            job = feed.answer(try #require(job).id, outcome, now: Self.now)
        }
        #expect(feed.who?.id == "PAT" && feed.items.isEmpty && feed.waiting.isEmpty && feed.nextWork() == nil)
        try feed.looksAgain([Self.drop("a", 6)], job)
        #expect(feed.items.map(\.id) == ["a"] && feed.items[0].reactions.isEmpty && !feed.hasJoined("a"))
    }

    @Test func oneOurServerWontTakeGoesAndSaysSo() throws {
        var feed = try feed()
        said(.spicy, &feed)
        _ = feed.answer(try feed.asks().id, .got("{}", 403), now: Self.now)
        #expect(feed.items.map(\.id) == ["a"] && !feed.hasJoined("a") && feed.trouble?.drop == "a" && feed.nextWork() == nil)
    }

    // MARK: Barge in

    @Test func bargingInAsksWhetherTheyreStillThere() throws {
        var app = try showing([Self.drop("a", 6, here: true)])
        try app.press("a-barge")
        #expect(app.requests.last == "GET /v1/feed?limit=3&before=2027-01-15T07:54:00.001Z" && app.prop("a-barge", "busy") as? Bool == true)
        try app.answer(200, Self.page([Self.drop("a", 6)]))
        #expect(app.prop("a-trouble", "text") as? String == "Maya may be done." && app.prop("a-barge", "label") == nil)

        app = try showing([Self.drop("a", 6, here: true)])
        try app.press("a-barge")
        try app.answer(200, Self.page([Self.drop("a", 6, here: true)]))
        #expect(app.words.contains("Maya's loo"))
    }

    // MARK: The inner bowl

    /// A phone that has no key makes one, and says so to our server only once it's kept. What a pal shows it then opens.
    @Test func thisPhonesKeyOpensWhatAPalShowsYou() throws {
        var app = try asked()
        try app.answer(200, Self.page([Self.drop("a", 6)]))
        try app.answer(200, #"{"mine":[],"pals":{}}"#)
        let (name, key) = try #require(app.keys.first { $0.key.hasPrefix("log-key/SAM.bowl.") })
        #expect(app.requests.last == "PUT /v1/bowl/key" && app.phone["poopalz.bowl.SAM"]?.list?.count == 1)
        let half = try #require(try app.sent()["key"]?.text)
        try app.answer(200)

        let bowl = try BowlLock.lock(JSONEncoder.poopalz.encode(Self.shown), for: BowlLock.publicKey(of: key), from: "MAYA", to: "SAM", drop: "a")
        // The next time the app opens, with the key it has.
        var later = try FakeHost("toilet", phone: app.phone, keys: app.keys)
        try later.toFeed()
        try later.answer(200, Self.page([Self.drop("a", 6, details: [String(name.split(separator: ".").last ?? ""): bowl])]))
        try later.answer(200, #"{"mine":["\#(half)"],"pals":{}}"#)
        #expect(later.job == nil && later.prop("a-bowl-words", "text") as? String == Self.shown.words)
    }

    @Test func aKeyThePhoneCantKeepIsNeverSent() throws {
        var app = try asked()
        app.isFull = true
        try app.answer(200, Self.page([Self.drop("a", 6)]))
        try app.answer(200, #"{"mine":[],"pals":{}}"#)
        #expect(app.job == nil && !app.requests.contains("PUT /v1/bowl/key"))
    }

    @Test func aKeyThePhoneWontGiveUpIsNeverReplaced() throws {
        var app = try asked()
        app.phone["poopalz.bowl.SAM"] = .list(["k"])
        app.locked = ["log-key/SAM.bowl.k"]
        try app.answer(200, Self.page([Self.drop("a", 6)]))
        try app.answer(200, #"{"mine":[],"pals":{}}"#)
        #expect(app.job == nil && app.keys.keys.sorted() == ["api-token"] && !app.requests.contains("PUT /v1/bowl/key"))
    }
}

private extension FakeHost {
    /// The phone's clock and your pals, up to the feed's first page.
    mutating func toFeed() throws {
        try fail("unsupported")
        try answer(200, RealFeedTests.pals)
    }
}

private extension RealFeed {
    /// What it asks for next, which has to be something.
    mutating func asks(at now: Date = RealFeedTests.now) throws -> Job {
        let job = next(now: now)
        return try #require(job)
    }

    /// Looks again, and the server sends these.
    mutating func looksAgain(_ items: [FeedItem], _ begun: Job? = nil) throws {
        let now = RealFeedTests.now
        var job = begun ?? again(now: now)
        for outcome in [.failed("unsupported"), .got(RealFeedTests.pals), .got(try RealFeedTests.page(items)), .failed("offline")] as [Outcome] {
            job = answer(try #require(job).id, outcome, now: now)
        }
    }
}

private extension Outcome {
    static func got(_ body: String, _ status: Int = 200) -> Outcome { .response(status: status, body: Data(body.utf8)) }
}

private extension Job {
    private var input: Value? { if case .ask("request", let input, _) = work { input } else { nil } }
    /// Such as "GET /v1/feed".
    var asks: String? { input.flatMap { input in input["url"]?.text.map { "\(input["method"]?.text ?? "") \($0.replacingOccurrences(of: Job.api, with: ""))" } } }
    func sent() throws -> [String: Value] {
        guard case .ask(_, _, let bytes) = work else { return [:] }
        return try JSONDecoder().decode([String: Value].self, from: try #require(bytes.first))
    }
}
