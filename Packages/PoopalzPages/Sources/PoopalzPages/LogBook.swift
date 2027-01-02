#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import PoopalzRules

/// Your log: everything you've dropped, for you only, newest first under each day.
struct LogBook: Page {
    /// What it shows with nobody signed in. Nil when the one this was given can't be read.
    private var madeUp: GutLog?
    private var yours = YourLog()
    /// What to say once the phone has saved a change, and the poo it added.
    private var saving: (poo: UUID, words: String)?
    private var isUnsaved = false
    /// How many pals you have, who could see one you add.
    private let pals: Int
    private var clock = DeviceClock()
    /// The one that's open in How'd it go?
    private var opened: UUID?
    private var news: String?
    private var say: String?
    private var focus: String?
    private var go: Go?

    /// Nil while there's none to show. Somebody else's log, or a made-up one, would be worse than none.
    var log: GutLog? { isMadeUp ? madeUp : yours.log }

    private var isMadeUp: Bool { yours.state == .nobody }

    /// `log` is a made-up log as it would be saved, for when nobody is signed in. Without one it has its own.
    init(given: Value, now: Date) {
        madeUp = given["log"].map { try? JSONDecoder.poopalz.decode(GutLog.self, from: JSONEncoder().encode($0)) } ?? Self.nobodys(now: now)
        pals = given["pals"]?.number.flatMap { Int(exactly: $0) } ?? 2
    }

    // MARK: What happens

    mutating func hear(_ event: Event, now: Date) -> Job? {
        switch (event.name, event.id) {
        case ("shown", _), ("press", "log-retry"): return yours.shown()
        case ("returned", "earlier"): return add(event.value, now: now)
        case ("returned", "how"):
            guard let id = opened else { break }
            (opened, focus) = (nil, Self.id(id))
            guard isMadeUp else { return yours.shown() }
            if event.value["deleted"]?.flag == true {
                madeUp?.remove(id, now: now)
                (focus, say) = ("log-add", "Deleted from your log.")
            } else if let changed = event.value["entry"].flatMap({ try? JSONDecoder.poopalz.decode(GutLogEntry.self, from: JSONEncoder().encode($0)) }), changed.id == id {
                madeUp?.edit(id, now: now) { $0 = changed }
            }
        case ("press", "log-add"):
            news = nil
            go = .open("earlier", given: .fields(["pals": .number(isMadeUp ? Double(pals) : 0)]))
        case ("press", let id):
            // How'd it go? reads a real one from the phone, which doesn't have it yet.
            guard isMadeUp || !yours.isUnsaved, let entry = log?.entries.first(where: { Self.id($0.id) == id }) else { break }
            (news, opened) = (nil, entry.id)
            // A real one is only named, as the page reads and saves it itself.
            let saved = isMadeUp ? try? JSONDecoder().decode(Value.self, from: JSONEncoder.poopalz.encode(entry)) : .text(entry.id.uuidString)
            go = .open("how", given: .fields(["asking": .flag(false), "entry": saved ?? .nothing]))
        default: break
        }
        return nil
    }

    private mutating func add(_ said: Value, now: Date) -> Job? {
        focus = "log-add"
        guard let kind = said["kind"]?.text.flatMap(PooType.init), let ms = said["at"]?.number else { return nil }
        let at = min(Date(timeIntervalSince1970: ms / 1000), now)
        // Nothing is sent from here yet, so a made-up one your pals would see has a made-up drop.
        let entry = GutLogEntry(type: kind, at: at, dropID: isMadeUp && said["pals"]?.flag == true ? "made-up" : nil)
        if let minutes = said["minutes"]?.number { clock.note(minutes, at: entry.at) }
        saving = (entry.id, "Added to \(clock.title(of: at, asOf: now))")
        if isMadeUp {
            madeUp?.add(entry)
            tell()
            return nil
        }
        let job = yours.change { $0.add(entry) }
        if job == nil, !yours.isBusy { tell() }
        return job
    }

    /// Says how the last change went, now that the phone has it or couldn't save it.
    private mutating func tell() {
        let wasUnsaved = isUnsaved
        isUnsaved = yours.isUnsaved
        if isUnsaved {
            if !wasUnsaved || saving != nil { say = "Not saved. \(Self.unsaved)" }
            return
        }
        guard let done = saving else { return }
        saving = nil
        // It isn't there when somebody else has signed in meanwhile.
        guard log?.entries.contains(where: { $0.id == done.poo }) == true else { return }
        (news, say) = (done.words, done.words)
    }

    private static let unsaved = "Your phone couldn’t save your log. Free up some space, then tap “Try again” before you leave this page."

    mutating func answer(_ id: String, _ outcome: Outcome, now: Date) -> Job? {
        guard YourLog.isMine(id) else {
            clock.answer(id, outcome)
            return nil
        }
        if let next = yours.answer(id, outcome) { return next }
        guard !yours.isBusy else { return nil }
        tell()
        return log.map { clock.ask(about: $0.entries.map(\.at) + DeviceClock.weekAhead(of: now)) }
    }

    mutating func takeSay() -> String? {
        defer { say = nil }
        return say
    }

    mutating func takeFocus() -> String? {
        defer { focus = nil }
        return focus
    }

    mutating func takeGo() -> Go? {
        defer { go = nil }
        return go
    }

    /// Today becomes yesterday.
    func nextChange(after now: Date) -> Date? { clock.isKnown ? clock.midnight(after: now) : nil }

    // MARK: What it shows

    func page(now: Date) -> Node {
        Node("Stack", "log", ["gap": "medium"], [
            Node("Screen.Button", "back", ["label": "Back", "variant": "plain"]),
            Node("Heading", "log-title", ["text": "Your log", "level": 1]),
        ] + (log.map { list($0, now: now) } ?? (yours.state == .reading ? [] : [Node("Alert", "log-unread", ["title": "Your log can’t be read right now.", "text": "Nothing in it has been changed. Go back and try again.", "tone": "warning"])])))
    }

    private func list(_ log: GutLog, now: Date) -> [Node] {
        let isPrivate = "Your log is private. Poopalz can't read it."
        let top = [
            Node("Text", "log-private", ["text": .text(log.entries.isEmpty || isUnsaved ? isPrivate : "\(isPrivate) Tap “How it went” to say more about one."), "tone": "muted"]),
            Node("Screen.Button", "log-add", ["label": "Add one from earlier", "variant": "soft"]),
        ] + (isUnsaved ? [
            Node("Alert", "log-unsaved", ["title": "Not saved", "text": .text(Self.unsaved), "tone": "warning"]),
            Node("Screen.Button", "log-retry", ["label": "Try again", "variant": "outline", "size": "sm"]),
        ] : []) + (news.map { [Node("Alert", "log-news", ["title": .text($0), "tone": "success"])] } ?? [])
        guard !log.entries.isEmpty else {
            return top + [Node("Stack", "log-empty", ["gap": "small"], [
                Node("Heading", "log-empty-title", ["text": "Nothing logged yet", "level": 2]),
                Node("Text", "log-empty-words", ["text": "Drop your first one and your log starts here.", "tone": "muted"]),
            ])]
        }
        guard clock.isKnown else { return top }
        return top + days(log).map { day, entries in
            let rows = entries.enumerated().flatMap { place, entry in
                (place > 0 ? [Node("Separator", "\(Self.id(entry.id))-line")] : []) + [row(entry)]
            }
            return Node("Card", "log-day-\(day)", [:], [Node("Heading", "log-day-\(day)-title", ["text": .text(clock.title(of: entries[0].at, asOf: now)), "level": 2])] + rows)
        }
    }

    /// Newest first, each with its own newest first.
    private func days(_ log: GutLog) -> [(day: Int, entries: [GutLogEntry])] {
        Dictionary(grouping: log.entries.reversed()) { clock.day(of: $0.at) }.sorted { $0.key > $1.key }.map { ($0.key, $0.value) }
    }

    private func row(_ entry: GutLogEntry) -> Node {
        let id = Self.id(entry.id)
        let when: [String?] = [clock.time(of: entry.at), entry.dropID.map { _ in "Sent to pals" }, entry.shown?.isEmpty == false ? "🥣 Shown to your inner bowl" : nil]
        let details = details(of: entry)
        return Node("Stack", "\(id)-row", ["gap": "small"], [
            Node("Heading", "\(id)-kind", ["text": "\(entry.type.emoji) \(entry.type.name)", "level": 3]),
            Node("Text", "\(id)-when", ["text": .text(when.compactMap(\.self).joined(separator: " · ")), "tone": "muted"]),
        ] + (details.isEmpty ? [] : [Node("Text", "\(id)-details", ["text": .text(details)])]) + (isUnsaved ? [] : [
            Node("Screen.Button", id, ["label": "How it went", "variant": "outline", "size": "sm"]),
        ]))
    }

    private func details(of entry: GutLogEntry) -> String {
        let parts: [String?] = [entry.bristol.map { "Bristol \($0.rawValue): \($0.summary.lowercased())" }]
            + entry.notices.sorted { $0.rawValue < $1.rawValue }.map(\.label)
            + [entry.foods.map(\.emoji).joined(), entry.ateNote]
        return parts.compactMap(\.self).filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private static func id(_ id: UUID) -> String { "log-\(id.uuidString)" }

    /// Nobody's.
    private static func nobodys(now: Date) -> GutLog {
        func entry(_ hours: Double, _ type: PooType, _ bristol: BristolType? = nil, _ notices: Set<GutNotice> = [], sent: Bool = true, ate: Set<Food>? = nil) -> GutLogEntry {
            GutLogEntry(type: type, at: now.addingTimeInterval(hours * -3600), bristol: bristol, notices: notices, dropID: sent ? "made-up" : nil, ate: ate)
        }
        let spicy = entry(24, .spicy, .six, [.rushed, .cramps], ate: [.spicy, .beans])
        var log = GutLog(entries: [entry(0.1, .goodOl, .four), spicy, entry(72, .baby, .two, [.strained], sent: false), entry(96, .perfect, .four), entry(120, .coffee, ate: [.coffee])])
        log.show(spicy.id, to: ["felix"], now: now)
        return log
    }
}

/// Add one from earlier: when it was, then the wheel, whose middle adds it once you've picked. It goes back saying the `kind`, when
/// it was `at`, the `minutes` the clock was ahead of UTC then, and whether your `pals` see it, or nothing when you change your mind.
struct EarlierPoo: Page {
    /// The buttons that change the time, and by how many minutes, until core has a part that picks one.
    private static let steps: [(id: String, label: Prop, minutes: Double)] = [
        ("earlier-day-back", "Day before", -1440), ("earlier-day-on", "Day after", 1440),
        ("earlier-hour-back", "1 hour earlier", -60), ("earlier-hour-on", "1 hour later", 60),
        ("earlier-five-back", "5 min earlier", -5), ("earlier-five-on", "5 min later", 5),
    ]

    private let hasPals: Bool
    private(set) var at: Date
    private var kind = PooType.goodOl
    /// One stray tap on the middle would add one, so it waits for a pick, even of the one it's on.
    private var isPicked = false
    private var showPals = true
    private var clock = DeviceClock()
    /// The last change's question to the clock. What to say waits for it, so it's what the page shows.
    private var changed: String?
    private var say: String?
    private var go: Go?

    init(given: Value, now: Date) {
        hasPals = (given["pals"]?.number ?? 2) > 0
        // An hour ago, to the last five minutes: a plain place to start from.
        at = Date(timeIntervalSince1970: ((now.timeIntervalSince1970 - 3600) / 300).rounded(.down) * 300)
    }

    mutating func hear(_ event: Event, now: Date) -> Job? {
        switch (event.name, event.id) {
        case ("shown", _): return ask(now: now)
        case ("pick", "earlier-wheel"): if let kind = PooType(picked: event) { (self.kind, isPicked) = (kind, true) }
        case ("send", "earlier-wheel"):
            guard isPicked else { break }
            go = .back(said: .fields([
                "kind": .text(kind.rawValue), "at": .number((at.timeIntervalSince1970 * 1000).rounded()), "minutes": .number(clock.minutes(at: at)), "pals": .flag(hasPals && showPals),
            ]))
        case ("press", "earlier-pals"): showPals.toggle()
        case ("press", let id):
            guard let step = Self.steps.first(where: { $0.id == id }) else { break }
            at = min(after(step.minutes), now)
            let job = ask(now: now)
            changed = job.id
            return job
        default: break
        }
        return nil
    }

    private func after(_ minutes: Double) -> Date { abs(minutes) == 1440 ? clock.days(minutes / 1440, from: at) : at.addingTimeInterval(minutes * 60) }

    /// It asks about where each button would go too, as a day is longer or shorter when the clocks change. Three days each way, for
    /// taps that come faster than the answers.
    private mutating func ask(now: Date) -> Job {
        clock.ask(about: (-3...3).flatMap { day in [-60, -5, 0, 5, 60].map { at.addingTimeInterval(Double(day * 1440 + $0) * 60) } } + DeviceClock.weekAhead(of: now))
    }

    mutating func answer(_ id: String, _ outcome: Outcome, now: Date) -> Job? {
        clock.answer(id, outcome)
        if id == changed { (changed, say) = (nil, when(now: now)) }
        return nil
    }

    mutating func takeSay() -> String? {
        defer { say = nil }
        return say
    }

    mutating func takeGo() -> Go? {
        defer { go = nil }
        return go
    }

    func nextChange(after now: Date) -> Date? { clock.isKnown ? clock.midnight(after: now) : nil }

    private func when(now: Date) -> String { "\(clock.title(of: at, asOf: now)), \(clock.time(of: at))" }

    func page(now: Date) -> Node {
        let isNow = now.timeIntervalSince(at) < 60
        let steps = stride(from: 0, to: Self.steps.count, by: 2).map { first in
            Node("Stack", "\(Self.steps[first].id)-row", ["direction": "horizontal", "gap": "small"], Self.steps[first...first + 1].map {
                Node("Screen.Button", $0.id, ["label": $0.label, "variant": "outline", "size": "sm", "disabled": .flag($0.minutes > 0 && isNow)])
            })
        }
        return Node("Stack", "earlier", ["gap": "medium"], [
            Node("Heading", "earlier-title", ["text": "Add one from earlier", "level": 1]),
            Node("Stack", "earlier-when", ["gap": "small"], [
                Node("Heading", "earlier-when-title", ["text": "When was it?", "level": 3]),
                Node("Text", "earlier-when-words", ["text": .text(clock.isKnown ? when(now: now) : "About an hour ago")]),
            ] + steps),
            wheelOfKinds("earlier-wheel", on: kind, action: "Add it", prompt: isPicked ? nil : "Pick one"),
        ] + (hasPals ? [pals] : []) + [Node("Screen.Button", "back", ["label": "Never mind", "variant": "plain"])])
    }

    private var pals: Node {
        Node("Stack", "earlier-pals-choice", ["gap": "small"], [
            Node("Screen.Button", "earlier-pals", ["label": showPals ? "Show my pals: yes" : "Show my pals: no", "variant": showPals ? "solid" : "outline", "size": "sm"]),
            Node("Text", "earlier-pals-words", ["text": showPals ? "It goes in The Toilet. Nobody gets a ping." : "It stays in your private log.", "tone": "muted"]),
        ])
    }
}

extension EarlierPoo { static var link: String { "earlier" } }
