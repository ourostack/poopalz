#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import PoopalzRules

/// Drop: which kind it is, who gets it, and what they get. You see all three before you send it.
struct Wheel: Page {
    /// What goes in the line: "Sam brought the brass section."
    var name: String
    var pals: [PersonRef]
    /// Those are all of them. Until then the page names nobody it goes to unless you picked them, and never says you have none.
    private var knowsAll = true
    /// Who is signed in, in place of the made-up ones.
    private var mine = YouAndPals()
    private var news = PalNews()
    private var clock = DeviceClock()
    var isFoldedShut = false
    /// The top of the made-up Toilet.
    private var madeUpNewest: FeedItem?
    /// A made-up pal who has just been, for a link to show.
    private var madeUpNews: PooStage.Around.News?
    /// The page has come up, and what it does then waits for who you are.
    private var isComingUp = false
    private var who: YouAndPals.Who = .nobody
    private let madeUp: (name: String, pals: [PersonRef])

    private(set) var type = PooType.goodOl
    /// The pals you've picked. Nobody in here means all of them.
    private(set) var chosen: Set<String> = []
    /// How many times you've asked for another line.
    private var rolls = 0
    /// Which line you last sent for each kind, so the next one starts at another.
    private var last: [PooType: Int] = [:]
    private var isChoosing = false
    /// Your own words, in place of one of our lines.
    private var words = Typed()
    private var isWriting = false
    /// The last three you wrote, newest first.
    private var ownWords: [Said] = []
    private var saidSoFar = 0
    private struct Said { var id: String, words: String }
    /// What the host keeps for the next time the app opens, by the names and in the form the iPhone app has always had.
    /// The poo's come first, because he waits for them.
    private enum Kept: String, CaseIterable { case show = "poopalz.show", special = "poopalz.showSpecial", told = "poopalz.showTold", ownWords = "poopalz.ownWords", lastLines = "poopalz.lastLines" }
    /// Nothing is saved before it has been read, or what was there would be lost.
    private var haveRead: Set<Kept> = []
    private var unsaved: Set<Kept> = []
    /// What the poo remembers, and the last special line he said.
    private var memory: Show.Memory?
    private var special: String?
    /// When the newest news he has told was, in milliseconds since 1970.
    private var toldAt = 0.0
    /// The phone has yet to say what he remembers, or that it can't.
    private var isReading = true
    /// You've never dropped one. Only a link says so until this page reads the real log (ourostack/poopalz#814).
    private var isFirst = false
    private var isAsking = false
    private var pushAsking = PushAsking()
    private var idea: Idea?
    /// An idea of yours that's in the app now, or a new thing somebody asked for.
    private enum Idea { case yours(String), wanted(String), new(String) }
    private var focus: String?
    /// When your last one went, until you've been asked how it was. A 🚨 hasn't gone anywhere yet.
    private var unasked: Date?
    private var go: Go?
    /// When you came back from the loo. Taps meant for it mustn't send another as it goes.
    private var back: Date?
    /// Yours on their way to your pals.
    private var outgoing = Outgoing()
    /// What it keeps is being read or saved, and then it looks at pings.
    private var isKeeping = false, looksAtPings = false

    init(name: String, pals: [PersonRef]) { (self.name, self.pals, madeUp) = (name, pals, (name, pals)) }

    /// Made-up pals, until somebody signs in.
    init(given: Value, now: Date) {
        self.init(name: "Sam", pals: [PersonRef(id: "felix", name: "Felix"), PersonRef(id: "maya", name: "Maya")])
        madeUpNewest = Toilet.madeUp(now: now).items.first
    }

    // MARK: What happens

    mutating func hear(_ event: Event, now: Date) -> Job? {
        // It's said until you leave the page.
        if event.name == "returned" { idea = nil }
        switch (event.name, event.id) {
        case ("shown", _):
            // The widget's buttons name a kind.
            if let kind = PooType.onTheWheel.first(where: { $0.rawValue == event.value["kind"]?.text }) { type = kind }
            idea = Self.idea(event.value["idea"]?.text) ?? idea
            if event.value["first"]?.text == "yes" { isFirst = true }
            if event.value["visit"]?.text == "yes" { madeUpNews = .init(name: "Felix", kind: .stanky, at: Self.milliseconds(now) - 6 * 60_000, isMadeUp: true) }
            isComingUp = true
            outgoing.shown(noSignal: event.value["signal"] == "none")
            news.shown()
            return mine.shown()
        case ("again", _):
            outgoing.again()
            // Coming up, it's looking already. Under your loo it isn't, and who's signed in may have changed.
            guard !mine.isReading, who != .nobody else { return next(now) }
            news.shown()
            return mine.shown()
        case ("due", _):
            outgoing.due(now: now)
            return next(now)
        case ("errand", let id):
            outgoing.errand(id, event.value)
            return next(now)
        case ("news", _):
            let deleted = Deletes.keys(in: event.value)
            if !deleted.isEmpty {
                outgoing.forget(deleted)
                return next(now)
            }
            guard let drop = event.value["drop"]?.text, let kind = event.value["kind"]?.text.flatMap(PooType.init(rawValue:)) else { break }
            outgoing.land(drop, as: kind, says: outgoing.canLand(drop) ? Says(line: nextLine(for: kind)) : Says(), now: now)
            return next(now)
        case ("change", "drop-own"): if let text = event.text, let edit = event.edit { _ = words.take(fitting(text), edit) }
        case ("submit", "drop-own"), ("press", "drop-written"): isWriting = false
        case ("press", "drop-write"): (isWriting, focus) = (true, "drop-own")
        case ("folded", _): return lookAgain()
        case ("returned", "how"):
            unasked = nil
            return lookAgain()
        case ("returned", "loo"): back = now; pushAsking.dropped()
        case ("press", "drop-ping"): return pushAsking.answered(true)
        case ("press", "drop-no-ping"): return pushAsking.answered(false)
        case ("press", "drop-choose"): isChoosing.toggle()
        case ("press", "drop-pal-all"): chosen = []
        case ("press", "drop-another"): (rolls, isWriting) = (rolls + 1, false); words.clear()
        case ("pick", "drop-wheel"):
            if let kind = PooType(picked: event) { type = kind }
        case ("remember", "drop-wheel"):
            guard let text = event.value["what"]?.text, let keeps = try? JSONDecoder().decode(PooStage.Keeps.self, from: Data(text.utf8)) else { break }
            if keeps.memory != memory { memory = keeps.memory; unsaved.insert(.show) }
            if let line = keeps.special, line != special { special = line; unsaved.insert(.special) }
            if let at = keeps.told, at > toldAt { toldAt = at; unsaved.insert(.told) }
            if keeps.toldMadeUp == madeUpNews?.at { madeUpNews = nil }
            isKeeping = true
            return next(now)
        case ("send", "drop-wheel"), ("press", "drop-brewing"):
            guard back.map({ now.timeIntervalSince($0) > 0.8 }) ?? true else { break }
            send(event.name == "send" ? type : .warning, now: now)
            return next(now)
        case ("press", "drop-how"): go = .open("how")
        case ("press", "drop-newest"): go = .open(Frame.Tab.feed.page)
        case ("press", let id):
            if let said = ownWords.first(where: { $0.id == id }) { words.put(said.words); isWriting = false }
            if let pal = pals.first(where: { Self.id($0) == id }) { chosen = Set(told(of: chosen)).symmetricDifference([pal.id]) }
        default: break
        }
        return nil
    }

    /// It opens your loo, with the next one back at all your pals.
    private mutating func send(_ kind: PooType, now: Date) {
        let own = words.trimmed
        let says = !isToNobody && !own.isEmpty ? Says(words: own) : Says(line: kind == .warning ? warningLine : line)
        if !isToNobody, !own.isEmpty {
            ownWords = Array(([newly(own)] + ownWords.filter { $0.words != own }).prefix(3))
            unsaved.insert(.ownWords)
        } else if kind != .warning {
            // A 🚨 has lines of its own, so the one on the page hasn't gone.
            last[kind] = line
            unsaved.insert(.lastLines)
        }
        unasked = kind == .warning ? nil : now
        let audience = chosen.isEmpty ? Audience.all : .pals(told(of: chosen))
        // The server has the last word on how many there are, and nobody made up ever goes to it.
        let isMadeUp = who == .nobody && !chosen.isEmpty && mine.isReading
        var given: [String: Value] = ["kind": .text(kind.rawValue), "pals": .number(Double(chosen.isEmpty && !knowsAll ? Loo.everyone : told.count)), "name": .text(name)]
        given["drop"] = outgoing.send(kind, to: isMadeUp ? .pals([]) : audience, says: says, isReading: mine.isReading, now: now).map(Value.text)
        if kind == .warning, says.line != nil, given["drop"] != nil { _ = nextLine(for: kind) }
        isKeeping = true
        go = .open("loo", given: .fields(given))
        (chosen, rolls, isChoosing, isWriting, isFirst) = ([], 0, false, false, false)
        words.clear()
    }

    /// The one after the last you sent, which makes it the last. A 🚨 and what it became have no line on the page to pick.
    private mutating func nextLine(for kind: PooType) -> Int {
        let line = Self.line(after: last[kind], of: kind)
        last[kind] = line
        unsaved.insert(.lastLines)
        isKeeping = true
        return line
    }

    private var warningLine: Int { Self.line(after: last[.warning], of: .warning) }

    private static func line(after last: Int?, of kind: PooType, rolls: Int = 0) -> Int { ((last.map { $0 + 1 } ?? 0) + rolls) % max(1, Says.count(for: kind)) }

    private mutating func newly(_ words: String) -> Said {
        saidSoFar += 1
        return Said(id: "drop-said-\(saidSoFar)", words: words)
    }

    // MARK: What it keeps

    /// The next job, now that something has happened. Yours are saved first, then the quick things, and our server is last.
    private mutating func next(_ now: Date) -> Job? {
        if let job = outgoing.save() { return job }
        if isSignedOut {
            // What waits has to be in its file first, because this page is gone after that.
            if !outgoing.isSaving { go = Leaving.go(.ended) }
            return nil
        }
        if isKeeping {
            if let job = keep() { return job }
            isKeeping = isAsking
        }
        if looksAtPings {
            looksAtPings = false
            if let job = pushAsking.shown() { return job }
        }
        return outgoing.send(token: mine.token, isReading: mine.isReading, now: now) ?? fetch()
    }

    /// Our server doesn't know you any more, whichever of them it told.
    private var isSignedOut: Bool { mine.isSignedOut || news.isSignedOut || outgoing.refused.map { $0 == mine.token } ?? false }

    /// The next thing to read or save, one at a time.
    private mutating func keep() -> Job? {
        guard !isAsking else { return nil }
        if let kept = Kept.allCases.first(where: { !haveRead.contains($0) }) {
            isAsking = true
            return Job(id: kept.rawValue, work: .ask(kind: "setting-read", input: .fields(["key": .text(kept.rawValue)])))
        }
        guard let kept = Kept.allCases.first(where: unsaved.contains) else { return nil }
        unsaved.remove(kept)
        isAsking = true
        let value: Value = switch kept {
        // Bytes, as the iPhone app has it.
        case .show: .fields(["$bytes": .text(((try? JSONEncoder().encode(memory)) ?? Data()).base64EncodedString())])
        case .special: special.map { .text($0) } ?? .nothing
        // A date, as the iPhone app has it.
        case .told: .fields(["$date": .number(toldAt)])
        case .ownWords: .list(ownWords.map { .text($0.words) })
        case .lastLines: .fields(Dictionary(uniqueKeysWithValues: last.map { ($0.key.rawValue, .number(Double($0.value))) }))
        }
        return Job(id: kept.rawValue, work: .ask(kind: "setting-write", input: .fields(["key": .text(kept.rawValue), "value": value])))
    }

    /// What can't be read or saved now is tried again the next time you send one or come back to the page.
    mutating func answer(_ id: String, _ outcome: Outcome, now: Date) -> Job? {
        if YouAndPals.isMine(id) {
            if mine.isFetched(id) { outgoing.reached(outcome.hasReply) }
            let wasReading = mine.isReading, job = mine.answer(id, outcome)
            takeMine()
            if wasReading, !mine.isReading {
                outgoing.know(mine.who)
                if isComingUp { (isComingUp, isKeeping, looksAtPings) = (false, true, true) }
            }
            return job ?? next(now)
        }
        if Outgoing.isMine(id) {
            outgoing.answer(id, outcome, now: now)
            return next(now)
        }
        if PalNews.isMine(id) {
            news.answer(id, outcome)
            // The page says how long ago by the phone's clock, and the rest waits for that.
            return isFoldedShut && !isSignedOut && news.newest != nil ? clock.ask(about: [now]) : next(now)
        }
        if DeviceClock.isMine(id) {
            clock.answer(id, outcome)
            return next(now)
        }
        guard let kept = Kept(rawValue: id) else { return pushAsking.answer(id, outcome) ?? next(now) }
        (isAsking, looksAtPings) = (false, true)
        let isSaved = haveRead.contains(kept)
        defer { if haveRead.isSuperset(of: [.show, .special]) { isReading = false } }
        switch outcome {
        case .value(let value, _): if !isSaved { take(value, kept) }
        case .failed("missing") where !isSaved, .failed("damaged") where !isSaved: break
        default:
            isReading = false
            if isSaved { unsaved.insert(kept) }
            isKeeping = false
            return next(now)
        }
        haveRead.insert(kept)
        return next(now)
    }

    /// What our server is asked for, once the phone has nothing left to say.
    private mutating func fetch() -> Job? { mine.fetch() ?? news.fetch(token: mine.token) }

    /// Shut, the page shows the newest drop, so it asks who has been since. Coming up asks by itself.
    private mutating func lookAgain() -> Job? {
        guard isFoldedShut, !mine.isReading else { return nil }
        news.shown()
        return news.fetch(token: mine.token)
    }

    private mutating func takeMine() {
        // Somebody else's picks aren't yours.
        if mine.who != who, mine.who.id != who.id || mine.who == .unclear { (chosen, isChoosing) = ([], false) }
        if mine.who.id != who.id { news.forget() }
        who = mine.who
        (name, pals, knowsAll) = switch who {
        case .nobody: (madeUp.name, madeUp.pals, true)
        case .you(let you): (you.name, mine.pals, mine.knowsAll)
        case .unclear: ("Your pal", [], false)
        }
    }

    /// What was kept goes behind anything you've sent since.
    private mutating func take(_ value: Value, _ kept: Kept) {
        switch kept {
        case .show:
            guard let data = value["$bytes"]?.text.flatMap({ Data(base64Encoded: $0) }), let before = try? JSONDecoder().decode(Show.Memory.self, from: data) else { break }
            memory = memory?.after(before) ?? before
        case .special: special = special ?? value.text
        case .told: toldAt = max(toldAt, value["$date"]?.number ?? 0)
        case .ownWords:
            for words in (value.list ?? []).compactMap(\.text) where ownWords.count < 3 && !words.isEmpty && !ownWords.contains(where: { $0.words == words }) {
                ownWords.append(newly(words))
            }
        case .lastLines:
            for kind in PooType.allCases where last[kind] == nil {
                last[kind] = value[kind.rawValue]?.number.flatMap { Int(exactly: $0) }.flatMap { (0..<Says.count(for: kind)).contains($0) ? $0 : nil }
            }
        }
    }

    func nextWork(after now: Date) -> Date? { outgoing.nextWork(isReading: mine.isReading) }
    mutating func takeNews() -> Value? { outgoing.takeNews() }
    mutating func takeErrandsDone() -> [String] { outgoing.takeErrandsDone() }

    mutating func takeFocus() -> String? {
        defer { focus = nil }
        return focus
    }

    mutating func takeGo() -> Go? {
        defer { go = nil }
        return go
    }

    // MARK: The page

    /// Which of our lines the page shows: the one after the last you sent. The iPhone app starts anywhere, but this page has
    /// to look the same in every picture.
    private var line: Int { Self.line(after: last[type], of: type, rolls: rolls) }

    /// The pals of these you still have.
    private func told(of ids: Set<String>) -> [String] { pals.map(\.id).filter(ids.contains) }

    /// If the ones you picked have gone, that's nobody, never everybody.
    private var told: [PersonRef] { chosen.isEmpty ? pals : pals.filter { chosen.contains($0.id) } }

    private var isToNobody: Bool { told.isEmpty && (knowsAll || !chosen.isEmpty) }

    private var goesTo: String {
        if chosen.isEmpty && !knowsAll { return "To all your pals" }
        if pals.isEmpty { return "No pals yet. It still goes in your log." }
        if isToNobody { return "To nobody. It still goes in your log." }
        return "To \(chosen.isEmpty && pals.count > 1 ? "all \(pals.count) pals" : names(told))"
    }

    /// "How was the one 6 minutes ago?" stops being asked after half a day.
    private func asks(now: Date) -> Date? { unasked.flatMap { now < $0.addingTimeInterval(Self.halfADay) ? $0 : nil } }
    private static let halfADay: TimeInterval = 12 * 3600

    func nextChange(after now: Date) -> Date? {
        func nextMinute(since date: Date) -> Date { date.addingTimeInterval((minutesGone(since: date, now: now) + 1) * 60) }
        return [asks(now: now).map { min(nextMinute(since: $0), $0.addingTimeInterval(Self.halfADay)) }, newestDrop(now: now).map { nextMinute(since: $0.at) }].compactMap { $0 }.min()
    }

    /// For a glance at a shut iPhone Duo. An idea and the question about pings come before it, and so does how yours was, unless
    /// a pal has been since. A made-up one waits until it's known that nobody is signed in.
    private func newestDrop(now: Date) -> FeedItem? {
        guard isFoldedShut, idea == nil, pushAsking.question == nil, let newest = who == .nobody ? (mine.isReading ? nil : madeUpNewest) : news.newest else { return nil }
        if let asked = asks(now: now), newest.mine || newest.at <= asked { return nil }
        return newest
    }

    func page(now: Date) -> Node {
        let newest = newestDrop(now: now)
        return Node("Stack", "drop", ["gap": "medium"], [
            Node("Heading", "drop-title", ["text": "Poopalz", "level": 1]),
            wheelOfKinds("drop-wheel", on: type, action: isToNobody ? "Log it" : "Send", poo: name, isAlone: knowsAll && pals.isEmpty, around: around),
        ] + (newest.map { [newestLine($0, now: now)] } ?? []) + [
            row("drop-to", [Node("Text", "drop-who", ["text": .text(goesTo), "tone": "muted"])] + (canChoose && !isChoosing ? [choose("Pick who gets it")] : [])),
        ] + choosing + says + [
            button("drop-brewing", kept("One brewing? \(warns) 🚨"), ["variant": "soft"]),
        ] + outgoing.words.enumerated().map { Node("Text", "drop-waiting-\($0.offset)", ["text": .text($0.element), "tone": "muted"]) } + (newest == nil ? last(now: now) : []))
    }

    /// One thing at a time under the wheel: an idea that's in, the question about pings, or how yours was.
    private func last(now: Date) -> [Node] {
        if let idea {
            let words = switch idea {
            case .yours(let words): "Your idea: \(words)"
            case .wanted(let words): "You wanted this too: \(words)"
            case .new(let name): "New: \(name)"
            }
            return [Node("Text", "drop-idea", ["text": .text(words)])]
        }
        if let question = pushAsking.question {
            return [Node("Stack", "drop-pings", ["gap": "small"], [
                Node("Text", "drop-pings-question", ["text": .text(question)]),
                Node("Stack", "drop-pings-answers", ["direction": "horizontal", "gap": "small"], [
                    button("drop-ping", "Yes, ping me", [:]),
                    button("drop-no-ping", "Not now", ["variant": "plain"]),
                ]),
            ])]
        }
        return asks(now: now).map { [button("drop-how", "How was the one \(timeAgo($0, now: now, calendar: Self.calendar))?", ["variant": "plain"])] } ?? []
    }

    /// Right under the wheel, because a shut Duo has no room for the end of the page.
    private func newestLine(_ item: FeedItem, now: Date) -> Node {
        var calendar = DeviceClock.calendar
        calendar.timeZone = TimeZone(secondsFromGMT: Int(clock.minutes(at: now) * 60)) ?? .gmt
        return button("drop-newest", "\(item.mine ? "You" : item.from.name) dropped \(item.type.one) · \(timeAgo(item.at, now: now, calendar: calendar))", ["variant": "plain", "size": "sm"])
    }

    /// Made-up ones, for a link to show, until pages read the real ideas.
    private static func idea(_ name: String?) -> Idea? {
        switch name {
        case "yours": .yours("a poo with a little hat")
        case "wanted": .wanted("a poo with a little hat")
        case "new": .new("his little hat")
        default: nil
        }
    }

    /// Under a day, no calendar's days come into it.
    private static let calendar = Calendar(identifier: .gregorian)

    /// With one pal there's nobody else to pick, unless the ones you picked have gone.
    private var canChoose: Bool { pals.count > 1 || !pals.isEmpty && (told.isEmpty || !knowsAll) }

    private func choose(_ label: String) -> Node { button("drop-choose", label, ["variant": "outline", "size": "sm"]) }

    private var choosing: [Node] {
        guard canChoose, isChoosing else { return [] }
        func pal(_ id: String, _ name: String, _ isOn: Bool) -> Node { button(id, isOn ? "✓ \(name)" : name, ["variant": isOn ? "solid" : "outline"]) }
        return [Node("Card", "drop-pals", [:], [
            Node("Heading", "drop-pals-title", ["text": "Who do you want to tell?", "level": 3]),
            pal("drop-pal-all", "All pals", chosen.isEmpty),
        ] + pals.map { pal(Self.id($0), $0.name, chosen.contains($0.id)) } + [
            Node("Text", "drop-privacy", ["text": "This sends the poo, not your private details. Poopalz can't read those.", "tone": "muted"]),
            choose("Done"),
        ])]
    }

    private var around: PooStage.Around {
        let hasQuestion = pushAsking.question != nil
        return PooStage.Around(rolls: rolls, letters: isWriting ? words.text.count : nil, hasWords: !words.trimmed.isEmpty,
                               isAsking: hasQuestion && idea == nil, isHeld: hasQuestion && idea != nil, isFirst: isFirst,
                               memory: haveRead.contains(.show) ? memory : nil, special: special, isReading: isReading, news: hasNews)
    }

    /// Nobody, until it's known who is here and what he has told, or he'd tell somebody else's or tell it again.
    private var hasNews: [PooStage.Around.News]? {
        guard !mine.isReading else { return nil }
        if who == .nobody { return madeUpNews.map { [$0] } }
        guard haveRead.contains(.told) else { return nil }
        let new = news.latest.map { PooStage.Around.News(name: short($0.from.name), kind: $0.type, at: Self.milliseconds($0.at)) }.filter { $0.at > toldAt }
        return new.isEmpty ? nil : Array(new.prefix(3))
    }

    private static func milliseconds(_ date: Date) -> Double { (date.timeIntervalSince1970 * 1000).rounded() }

    private var says: [Node] {
        guard !isToNobody else { return [] }
        let another = button("drop-another", "🎲 Another line", ["variant": "soft", "size": "sm"])
        if isWriting {
            let field = words.props.merging(["label": "Your own words", "placeholder": "Your plumbing, in your words", "clearable": true]) { $1 }
            return [Node("Screen.TextField", "drop-own", field)]
                + ownWords.filter { $0.words != words.trimmed }.map { button($0.id, $0.words, ["variant": "soft", "size": "sm"]) }
                + [row("drop-words", [button("drop-written", "Done writing", ["variant": "outline", "size": "sm"]), another])]
        }
        let own = words.trimmed
        return [
            Node("Text", "drop-line", ["text": "“\(kept(own.isEmpty ? Says.line(line, for: type, name: name) : own))”"]),
            row("drop-words", [another, button("drop-write", own.isEmpty ? "Write your own" : "Change your words", ["variant": "plain", "size": "sm"])]),
        ]
    }

    private var warns: String {
        if isToNobody { return "Log it" }
        return told.count == 1 && (knowsAll || !chosen.isEmpty) ? "Warn \(short(told[0].name))" : "Warn them"
    }

    /// Side by side, or under each other where they don't fit.
    private func row(_ id: String, _ nodes: [Node]) -> Node { Node("Stack", id, ["direction": "horizontal", "gap": "small"], nodes) }

    private func button(_ id: String, _ label: String, _ props: [String: Prop]) -> Node {
        Node("Screen.Button", id, props.merging(["label": .text(label)]) { $1 })
    }

    private static func id(_ pal: PersonRef) -> String { "drop-pal-\(pal.id)" }
}

/// The wheel itself, turned to one kind. With a `prompt` its middle says that and sends nothing, until the page hears a pick.
/// With a `poo`, the poo of whoever that names lives in there, over the button, and sees what they do `around` him.
func wheelOfKinds(_ id: String, on kind: PooType, action: String, prompt: String? = nil, poo: String? = nil, isAlone: Bool = false, around: PooStage.Around = .init()) -> Node {
    let kinds = PooType.onTheWheel
    var props: [String: Prop] = [
        "label": "Poo wheel", "options": .list(kinds.map(\.rawValue)), "names": .list(kinds.map(\.name)), "marks": .list(kinds.map(\.emoji)),
        "tags": .list(kinds.map(\.hashtag)), "fills": .list(kinds.map { hex($0.hex) }), "chosen": .text(kind.rawValue), "action": .text(action),
    ]
    if let prompt { props["prompt"] = .text(prompt) }
    if let poo { (props["poo"], props["alone"], props["around"]) = (.text(short(poo)), .flag(isAlone), .text(around.written)) }
    return Node("App.Wheel", id, props)
}

extension PooType {
    /// The kind a wheel's `pick` names.
    init?(picked event: Event) {
        guard let kind = Self.onTheWheel.first(where: { $0.rawValue == event.value["option"]?.text }) else { return nil }
        self = kind
    }
}

/// Such as "Felix and Maya", or "Felix, Maya, and 3 more".
func names(_ people: [PersonRef]) -> String {
    let all = people.count > 3 ? people.prefix(2).map(\.name) + ["\(people.count - 2) more"] : people.map(\.name)
    return all.count < 3 ? all.joined(separator: " and ") : "\(all.dropLast().joined(separator: ", ")), and \(all[all.count - 1])"
}

/// Such as "#0a14ff". A page on the web has no `String(format:)`.
func hex(_ color: UInt32) -> String {
    let digits = String(color, radix: 16)
    return "#" + String(repeating: "0", count: 6 - digits.count) + digits
}

/// As much of it as the API takes, and never half an emoji.
private func fitting(_ words: String) -> String {
    var words = words
    while words.unicodeScalars.count > Says.longest { words.removeLast() }
    return words
}

/// A name over 12 characters is its first word, as there's only a button's width for it.
private func short(_ name: String) -> String { name.count > 12 ? String((name.split(separator: " ").first ?? "").prefix(12)) : name }

/// With its last emoji on the same line as the word before it.
private func kept(_ words: String) -> String {
    guard let space = words.lastIndex(of: " "), words[space...].count == 2 else { return words }
    return "\(words[..<space])\u{00A0}\(words[words.index(after: space)...])"
}
