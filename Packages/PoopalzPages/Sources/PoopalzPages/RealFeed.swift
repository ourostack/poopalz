#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import PoopalzRules

/// The Toilet of whoever is signed in: their drops and their pals', and what they send from it. The page passes on what happens
/// and the answers, and returns `next` each time. What you send has a lane of its own beside the looking, each with one job at a
/// time, so a slow look never holds up a reaction.
struct RealFeed {
    /// Why it's showing what it had.
    enum Problem: Equatable { case offline, said(String) }

    /// What a person hears of something they did that didn't work, at the drop it was about.
    struct Trouble: Equatable { var drop: String, title: String, words: String }

    /// A drop of yours that answers a pal's, or came of a visit to them.
    private struct Own {
        /// What the page calls it, and the key that keeps our server from making two of it.
        let visit: String, key: String, too: String, at: Date
        /// Nothing once it was a false alarm.
        var kind: PooType?
        /// What our server calls it.
        var id: String?
        /// Our server has it as it is now.
        var isSettled = false
        /// It may have got there, whether or not we heard.
        var wasTried = false
        /// The last try didn't go.
        var isLate = false
        /// It was there before the newest look, so our server's list says whether it still is.
        var isListed = false
    }

    /// The one reaction you have on a drop. Until it's settled, `now` is what you want and `before` is what our server has.
    private struct Mine {
        enum State { case waiting, sending, settled }
        var now: Reaction?, before: Reaction?
        var state = State.waiting
    }

    private enum Looking: Equatable { case clock, pals, feed, older(before: String), bowl }
    private enum Sending: Equatable { case reaction(String, Chosen?), drop(String, PooType?), knock(String) }

    static let pageSize = 30
    /// A notification can be about a drop from weeks ago, so a look goes this many pages down to it.
    private static let furthest = 10

    private var mine = YouAndPals()
    /// Nothing until the phone has said.
    private(set) var who: YouAndPals.Who?
    private var found: [FeedItem] = []
    private var pals: [Pal]?
    private var clock = DeviceClock()
    private var bowls = BowlKeys()
    /// What pals showed you, by drop.
    private(set) var innerBowls: [String: String] = [:]
    private(set) var hasLoaded = false
    private var nextBefore: String?
    private(set) var problem: Problem?
    private(set) var trouble: Trouble?
    private(set) var isSignedOut = false
    /// The pal's drop you asked to come in on, and the one whose loo is open to you now.
    private(set) var knocking: String?
    private var opened: FeedItem?
    private var sought: String?, pagesDown = 0

    private var wantsLook = false, wantsOlder = false
    private var looking: (step: Looking, id: String, token: String?)?, sending: (step: Sending, id: String, token: String?)?
    /// Your drops that our server had when the newest look was asked for.
    private var listed: Set<String> = []
    private var jobs = 0
    private var reactions: [String: Mine] = [:]
    private var owns: [Own] = []
    private var retryAt: Date?

    // MARK: What it has

    /// Theirs and yours, with what you've done since our server said so.
    var items: [FeedItem] {
        var all = found
        for own in owns {
            let at = own.id.flatMap { id in all.firstIndex { $0.id == id } }
            switch (own.kind, at) {
            case (let kind?, let at?): all[at].type = kind
            case (_?, nil) where own.isListed: break
            case (let kind?, nil): all.append(FeedItem(id: own.visit, from: me, type: kind, at: own.at, mine: true))
            case (nil, let at?): all.remove(at: at)
            case (nil, nil): break
            }
        }
        for (drop, mine) in reactions { set(mine.now, on: drop, in: &all) }
        return all
    }

    /// Your one reaction on a drop, or none.
    private func set(_ reaction: Reaction?, on drop: String, in items: inout [FeedItem]) {
        guard let at = items.firstIndex(where: { $0.id == drop }) else { return }
        items[at].reactions.removeAll { $0.from.id == me.id }
        if let reaction { items[at].reactions.append(reaction) }
    }

    /// Those from before the oldest drop here wait for its page.
    var duos: [Toilet.Duo] {
        let oldest = isAll || found.isEmpty ? Date.distantPast : found.map(\.at).min() ?? .distantPast
        return (pals ?? []).compactMap { pal in
            pal.since.flatMap { $0 >= oldest ? Toilet.Duo(pal: PersonRef(id: pal.id, name: pal.name, handle: pal.handle), since: $0) : nil }
        }
    }

    var me: PersonRef { if case .you(let you) = who { PersonRef(id: you.id, name: you.name, handle: you.handle) } else { PersonRef(id: "me", name: "You") } }
    /// Nothing until our server has sent the list.
    var palCount: Int? { pals?.count }
    /// Nothing older is left to get.
    var isAll: Bool { hasLoaded && nextBefore == nil }
    var isGettingOlder: Bool { wantsOlder }
    var isLooking: Bool { wantsLook || looking != nil || mine.isReading }
    /// Yours that our server doesn't have as they are now, by either name, as a row goes by our server's only once the list has it.
    var waiting: Set<String> { Set(owns.filter { $0.isLate && $0.kind != nil }.flatMap { [$0.visit, $0.id].compactMap(\.self) }) }
    /// The device's own clock, as a UTC calendar reads it.
    func asUTC(_ date: Date) -> Date { clock.asUTC(date) }

    // MARK: What happens

    /// It's on the screen. `drop` is the one a notification was about.
    mutating func shown(seeking drop: String?) -> Job {
        (wantsLook, trouble, knocking, opened) = (true, nil, nil, nil)
        if let drop { (sought, pagesDown) = (drop, 0) }
        retryAt = nil
        return mine.shown()
    }

    /// The signal is back, or the app, or somebody asks for another look.
    mutating func again(now: Date) -> Job? {
        guard let who, who != .nobody, !isSignedOut, !mine.isReading else { return nil }
        (wantsLook, retryAt) = (true, nil)
        // The phone may have kept its secrets to itself until it was unlocked.
        return mine.token == nil ? mine.shown() : next(now: now)
    }

    mutating func older() { wantsOlder = true }

    /// When to try again what didn't go.
    func nextWork() -> Date? { mine.token != nil && owns.contains { !$0.isSettled } ? retryAt : nil }

    mutating func react(to drop: String, with emoji: Chosen, now: Date) {
        trouble = nil
        guard let item = items.first(where: { $0.id == drop && !$0.mine }) else { return }
        let sent = item.reactions.first { $0.from.id == me.id }
        var change = reactions[drop] ?? Mine(before: sent)
        if change.state == .settled { (change.before, change.state) = (sent, .waiting) }
        change.now = sent?.chosen == emoji ? nil : Reaction(from: me, emoji: emoji, at: now)
        reactions[drop] = change
    }

    /// What you dropped on a visit. A 🚨 that lands stays the same drop, and a false alarm goes.
    mutating func put(_ kind: PooType?, as visit: String, too: String, now: Date) {
        trouble = nil
        if let at = owns.firstIndex(where: { $0.visit == visit }) {
            guard owns[at].kind != kind else { return }
            (owns[at].kind, owns[at].isSettled) = (kind, false)
            if kind == nil, !owns[at].wasTried { owns.remove(at: at) }
        } else if let kind {
            owns.append(Own(visit: visit, key: UUID().uuidString, too: too, at: now, kind: kind))
        }
        retryAt = nil
    }

    /// Whether you've already answered this drop with one of yours.
    func hasJoined(_ drop: String) -> Bool { owns.contains { $0.too == drop } }

    /// Asks whether they're still in there.
    mutating func knock(on drop: String) { (knocking, trouble) = (drop, nil) }

    /// The pal's drop whose loo you can go in to now, read once.
    mutating func takeOpened() -> FeedItem? {
        defer { opened = nil }
        return opened
    }

    /// The drop that was looked for, read once when it's there.
    mutating func takeFound() -> String? {
        guard !wantsLook, looking == nil, let drop = sought, found.contains(where: { $0.id == drop }) else { return nil }
        sought = nil
        return drop
    }

    // MARK: Jobs

    /// The next thing to ask for. What you did comes before what there is to see.
    mutating func next(now: Date) -> Job? {
        guard let token = mine.token, !mine.isReading, !isSignedOut else { return nil }
        return send(token, now: now) ?? look(token, now: now)
    }

    private mutating func job(_ work: Job.Work) -> Job {
        jobs += 1
        return Job(id: "feed-\(jobs)", work: work)
    }

    private mutating func look(_ step: Looking, _ work: Job.Work) -> Job {
        let job = job(work)
        looking = (step, job.id, mine.token)
        return job
    }

    private mutating func look(_ token: String, now: Date) -> Job? {
        guard looking == nil else { return nil }
        if wantsLook {
            wantsLook = false
            let job = clock.ask(about: (1...31).map { now.addingTimeInterval(Double(-$0) * 86_400) } + DeviceClock.weekAhead(of: now))
            looking = (.clock, job.id, mine.token)
            return job
        }
        guard wantsOlder, let nextBefore else {
            wantsOlder = false
            return nil
        }
        return ask(before: nextBefore, token)
    }

    private mutating func ask(before: String?, _ token: String) -> Job {
        // A list asked for from now on has what's settled. Until it's here, and if it never comes, what's on the page has it too.
        for (drop, mine) in reactions where mine.state == .settled {
            set(mine.now, on: drop, in: &found)
            reactions[drop] = nil
        }
        if before == nil { listed = Set(owns.filter(\.isSettled).map(\.visit)) }
        return look(before.map(Looking.older) ?? .feed, .request("GET", "/v1/feed?limit=\(Self.pageSize)" + (before.map { "&before=\($0)" } ?? ""), token: token))
    }

    private mutating func send(_ step: Sending, _ work: Job.Work) -> Job {
        let job = job(work)
        sending = (step, job.id, mine.token)
        return job
    }

    private mutating func send(_ token: String, now: Date) -> Job? {
        guard sending == nil else { return nil }
        if let drop = knocking, let item = found.first(where: { $0.id == drop }) {
            // Just the few from its time, as it can be further down than a page.
            let after = JSONEncoder.poopalz.written(item.at.addingTimeInterval(0.001))
            return send(.knock(drop), .request("GET", "/v1/feed?limit=3&before=\(after)", token: token))
        }
        if let drop = reactions.filter({ $0.value.state == .waiting }).keys.min(), let change = reactions[drop] {
            reactions[drop]?.state = .sending
            guard let emoji = change.now?.chosen else { return send(.reaction(drop, nil), .request("DELETE", "/v1/drops/\(drop)/reactions", token: token)) }
            let body: [String: Value] = emoji.picture.map { ["picture": .text($0)] } ?? ["emoji": .text(emoji.emoji)]
            return send(.reaction(drop, emoji), .request("POST", "/v1/drops/\(drop)/reactions", token: token, body: try? JSONEncoder().encode(body)))
        }
        guard retryAt.map({ $0 <= now }) ?? true, let at = owns.firstIndex(where: { !$0.isSettled }) else { return nil }
        (owns[at].wasTried, retryAt) = (true, nil)
        let own = owns[at]
        guard let kind = own.kind else { return send(.drop(own.visit, nil), .request("DELETE", "/v1/drops/\(own.key)", token: token)) }
        var body: [String: Value] = ["type": .text(kind.rawValue), "to": "all", "clientId": .text(own.key), "at": .text(JSONEncoder.poopalz.written(own.at)), "too": .text(own.too)]
        // The date where they are, which our server can't know.
        if clock.isKnown { body["day"] = .text(String(JSONEncoder.poopalz.written(clock.asUTC(own.at)).prefix(10))) }
        return send(.drop(own.visit, kind), .request("POST", "/v1/drops", token: token, body: try? JSONEncoder().encode(body)))
    }

    mutating func answer(_ id: String, _ outcome: Outcome, now: Date) -> Job? {
        if YouAndPals.isMine(id) {
            let next = mine.answer(id, outcome)
            takeMine()
            return next ?? self.next(now: now)
        }
        // Somebody else may be here by now, and then it's about nothing of theirs.
        if let (step, asked, token) = looking, asked == id {
            looking = nil
            if outcome.isSignedOut {
                if token == mine.token { signOut() } else { wantsLook = true }
                if step == .bowl { bowls.stop() }
            } else if let more = looked(step, id, outcome) { return more }
        } else if let (step, asked, token) = sending, asked == id {
            sending = nil
            if !outcome.isSignedOut { sent(step, outcome, now: now) } else if token == mine.token { signOut() } else if case .reaction(let drop, _) = step { reactions[drop]?.state = .waiting }
        }
        return next(now: now)
    }

    /// Our server doesn't know the token this phone has. One it had before says nothing about you now, so that goes again.
    private mutating func signOut() { isSignedOut = true }

    private mutating func takeMine() {
        guard !mine.isReading else { return }
        if who?.id != mine.who.id {
            (found, pals, innerBowls, hasLoaded, nextBefore, problem) = ([], nil, [:], false, nil, nil)
            (reactions, owns, looking, sending, wantsOlder, knocking) = ([:], [], nil, nil, false, nil)
            trouble = nil
        }
        (who, isSignedOut) = (mine.who, mine.isSignedOut)
        if let id = who?.id { bowls.begin(for: id) }
        if who != .nobody, mine.token == nil, !isSignedOut { problem = .said("Your phone won’t say who’s signed in right now.") }
    }

    // MARK: Looking

    private mutating func looked(_ step: Looking, _ id: String, _ outcome: Outcome) -> Job? {
        struct Page: Decodable { var items: [FeedItem], nextBefore: String? }
        struct List: Decodable { var pals: [Pal] }
        if step == .bowl {
            let more = bowls.answer(outcome, token: mine.token)
            showBowls()
            return more.map { look(.bowl, $0.work) }
        }
        guard let token = mine.token else {
            // It's being read again, and this look goes from the top once it has been.
            wantsLook = true
            if case .older = step { wantsOlder = false }
            return nil
        }
        switch step {
        case .clock:
            clock.answer(id, outcome)
            return look(.pals, .request("GET", "/v1/pals", token: token))
        case .pals:
            if case .failed = outcome { return fail(outcome) }
            if let list = outcome.read(List.self, by: .poopalz) { pals = list.pals }
            return ask(before: nil, token)
        case .feed:
            guard let page = outcome.read(Page.self, by: .poopalz) else { return fail(outcome) }
            (found, nextBefore, hasLoaded, problem, pagesDown) = (page.items, page.nextBefore, true, nil, 1)
            for at in owns.indices where listed.contains(owns[at].visit) { owns[at].isListed = true }
            return dig(token) ?? open(token)
        case .older(let before):
            defer { wantsOlder = false }
            guard let page = outcome.read(Page.self, by: .poopalz) else {
                // The newest are worth having even if an older page doesn't come.
                sought = nil
                return fail(outcome)
            }
            guard before == nextBefore else { return nil }
            found += page.items.filter { item in !found.contains { $0.id == item.id } }
            (nextBefore, problem, pagesDown) = (page.nextBefore, nil, pagesDown + 1)
            return dig(token) ?? open(token)
        case .bowl: return nil
        }
    }

    /// The page before, when the drop that somebody came for isn't here yet.
    private mutating func dig(_ token: String) -> Job? {
        guard let sought, !found.contains(where: { $0.id == sought }) else { return nil }
        guard let nextBefore, pagesDown <= Self.furthest else {
            // Or the page would jump there some later time.
            self.sought = nil
            return nil
        }
        return ask(before: nextBefore, token)
    }

    private mutating func open(_ token: String) -> Job? {
        showBowls()
        return bowls.next(token: token).map { look(.bowl, $0.work) }
    }

    private mutating func showBowls() {
        innerBowls = found.reduce(into: [:]) { $0[$1.id] = bowls.words(of: $1) }
    }

    private mutating func fail(_ outcome: Outcome) -> Job? {
        if case .failed = outcome { problem = .offline } else { problem = .said(outcome.trouble) }
        return nil
    }

    // MARK: Sending

    private mutating func sent(_ step: Sending, _ outcome: Outcome, now: Date) {
        switch step {
        case .reaction(let drop, let emoji):
            guard var change = reactions[drop] else { return }
            if outcome.isDone {
                // You may have changed your mind meanwhile.
                change.state = change.now?.chosen == emoji ? .settled : .waiting
                change.before = emoji.map { Reaction(from: me, emoji: $0, at: change.now?.at ?? now) }
            } else {
                if change.now?.chosen != change.before?.chosen { trouble = Trouble(drop: drop, title: "Couldn’t send that reaction", words: words(outcome)) }
                (change.now, change.state) = (change.before, .settled)
            }
            reactions[drop] = change
        case .knock(let drop):
            guard knocking == drop else { return }
            struct Few: Decodable { var items: [FeedItem] }
            knocking = nil
            guard let at = found.firstIndex(where: { $0.id == drop }) else { return }
            guard let few = outcome.read(Few.self, by: .poopalz) else {
                trouble = Trouble(drop: drop, title: "Couldn’t get in!", words: words(outcome))
                return
            }
            if let item = few.items.first(where: { $0.id == drop }), item.here == true {
                (found[at], opened) = (item, item)
            } else {
                found[at].here = false
                trouble = Trouble(drop: drop, title: "Couldn’t get in!", words: "\(found[at].from.name) may be done.")
            }
        case .drop(let visit, let kind):
            guard let at = owns.firstIndex(where: { $0.visit == visit }) else { return }
            struct Sent: Decodable {
                struct Drop: Decodable { var id: String }
                var drop: Drop
            }
            if outcome.isDone {
                if let answer = outcome.read(Sent.self) { owns[at].id = answer.drop.id }
                // It may have turned into something else meanwhile.
                (owns[at].isSettled, owns[at].isLate) = (owns[at].kind == kind, false)
                retryAt = nil
            } else if outcome.mayPass {
                owns[at].isLate = true
                retryAt = now.addingTimeInterval(60)
            } else {
                let gone = owns.remove(at: at)
                trouble = Trouble(drop: gone.too, title: kind == nil ? "Couldn’t take that one back" : "Couldn’t send that one", words: words(outcome))
            }
        }
    }

    private func words(_ outcome: Outcome) -> String {
        if case .failed = outcome { "You’re offline. Try again in a bit." } else { outcome.trouble }
    }
}

private extension JSONEncoder {
    /// A date as our server writes it.
    func written(_ date: Date) -> String { (try? encode([date])).flatMap { try? JSONDecoder().decode([String].self, from: $0) }?.first ?? "" }
}
