#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import PoopalzRules

/// How'd it go?: what one was like, for your log only. Every tap counts as you make it, and it stays up until you close it.
///
/// `entry` is the id of one in the log of whoever is signed in, or the whole of a made-up one. Without it, it's about one it makes up.
struct HowItWent: Page {
    private let id: UUID
    /// From the line under the wheel, or from your log.
    private let asking: Bool
    /// The log the made-up one is in. Nil for a real one.
    private var madeUp: GutLog?
    private var yours = YourLog()
    /// The pals who never got this poo, so there's nothing in their feed to show it on.
    private var missed: Set<String> = []
    private let pals: [PalWhoSees]
    /// What it had when the page opened that isn't asked any more, so it can still be taken off.
    private var old: (notices: [GutNotice], foods: [Food])?
    private var isDeleting = false
    /// How far a real one's delete has got, one job at a time. Its log entry goes last, so until then you can try again.
    private enum Going { case outbox, list, listed, unsent, picture, log }
    private var going: Going?
    /// What its drops are called on our server and in the outbox, and the outbox without them.
    private var keys: [String] = [], outbox: Outbox?
    private var isStuck = false
    private var isUnsaved = false
    /// Done was pressed while a change was on its way to the phone.
    private var isClosing = false
    /// What its pals don't have yet, which today's app keeps in a list of each until they do.
    private enum Owed: String { case details = "toShow", time = "toMove" }
    /// Changed since it was last put in those lists, and the list it's being put in.
    private var owed: Set<Owed> = [], queueing: Owed?
    private var when = WhenButtons("how")
    private var isMoving = false
    /// It has another time than the clock was last asked about, and whether you changed it.
    private var asksClock = true, isMoved = false
    private var focus: String?
    private var say: String?
    private var news: Value?
    private var go: Go?

    /// The poo it's about. Nil while there's none to show, or when it's gone from the log.
    var entry: GutLogEntry? { (madeUp ?? (yours.state == .open ? yours.log : nil))?.entries.first { $0.id == id } }

    /// A made-up one. Its log also says who you last showed one to.
    init(_ entry: GutLogEntry, in log: GutLog? = nil, asking: Bool, pals: [PalWhoSees], missed: Set<String> = []) {
        (id, self.asking, self.pals, self.missed) = (entry.id, asking, pals, missed)
        madeUp = log ?? GutLog(entries: [entry])
        noteOld()
    }

    private init(real id: UUID, asking: Bool) { (self.id, self.asking, pals) = (id, asking, []) }

    init(given: Value, now: Date) {
        let asking = given["asking"]?.flag ?? true
        if let id = given["entry"]?.text.flatMap(UUID.init) {
            self.init(real: id, asking: asking)
        } else {
            let entry = given["entry"].flatMap { try? JSONDecoder.poopalz.decode(GutLogEntry.self, from: JSONEncoder().encode($0)) }
            self.init(entry ?? GutLogEntry(type: .goodOl, at: now.addingTimeInterval(-360), dropID: "made-up"), asking: asking, pals: PalWhoSees.madeUp)
        }
    }

    private mutating func noteOld() {
        guard old == nil, let entry else { return }
        old = (GutNotice.allCases.filter { entry.notices.contains($0) && !GutNotice.asked.contains($0) }, entry.foods.filter { !Food.asked.contains($0) })
    }

    // MARK: What happens

    mutating func hear(_ event: Event, now: Date) -> Job? {
        switch (event.name, event.id) {
        case ("shown", _), ("press", "how-retry"):
            asksClock = true
            return madeUp == nil ? yours.shown() : askClock(now: now)
        case ("press", "how-done"): return done(now: now)
        case ("pick", "how-shapes"):
            guard let entry, let type = event.value["option"]?.text.flatMap({ Int($0) }).flatMap(BristolType.init) else { break }
            let bristol = entry.bristol == type ? nil : type
            return change(now: now) { $0.bristol = bristol }
        case ("press", "how-bowl-show"): show(innerBowl, now: now)
        case ("press", "how-bowl-back"):
            show([], now: now)
            focus = innerBowl.isEmpty ? "how-bowl-pick" : "how-bowl-show"
        case ("press", "how-bowl-pick"):
            let picked = seers.isEmpty ? innerBowl : entry?.shown ?? []
            go = .open("bowl", given: .fields(["pals": .list(pals.map(\.value)), "picked": .list(picked.sorted().map { .text($0) })]))
        case ("returned", "bowl"):
            guard let picked = event.value["shown"]?.list?.compactMap(\.text), !picked.isEmpty else { break }
            focus = "how-bowl-pick"
            madeUp?.setBowl(Set(picked), now: now)
            show(Set(picked), now: now)
        case ("press", "how-move"): (isMoving, focus) = (true, "how-day-back")
        case ("press", "how-delete"): (isDeleting, isStuck, focus, say) = (true, false, "how-delete-no", "Delete this poo? \(whatGoes)")
        case ("press", "how-delete-no"): if going == nil { (isDeleting, focus) = (false, "how-delete") }
        case ("press", "how-delete-yes"):
            guard isDeleting, going == nil, let entry else { break }
            guard madeUp == nil else {
                go = Self.deleted
                break
            }
            (isStuck, keys, outbox) = (false, entry.drops.sorted(), nil)
            return delete(.outbox, "file-read", ["path": .text(outboxFile)])
        case ("press", let id):
            guard let entry else { break }
            if !asking, let time = when.time(after: id, from: entry.at, now: now) { return move(to: time, now: now) }
            if let notice = notices.first(where: { Self.id($0) == id }) {
                let isOn = entry.notices.contains(notice)
                return change(now: now) { $0.notices = isOn ? $0.notices.subtracting([notice]) : $0.notices.union([notice]) }
            }
            if let food = foods.first(where: { Self.id($0) == id }) {
                let isOn = entry.foods.contains(food)
                return change(now: now) { $0.ate = isOn ? ($0.ate ?? []).subtracting([food.rawValue]) : ($0.ate ?? []).union([food.rawValue]) }
            }
        default: break
        }
        return nil
    }

    private mutating func change(now: Date, _ how: @escaping (inout GutLogEntry) -> Void) -> Job? {
        let id = id
        guard madeUp == nil else {
            madeUp?.edit(id, now: now, how)
            return nil
        }
        if entry?.shown?.isEmpty == false { owed.insert(.details) }
        return yours.change { $0.edit(id, now: now, how) }
    }

    /// Your pals see the new time, and nobody is pinged.
    private mutating func move(to time: Date, now: Date) -> Job? {
        let id = id
        (asksClock, isMoved) = (true, true)
        guard madeUp == nil else {
            madeUp?.move(id, to: time, now: now)
            return askClock(now: now)
        }
        owed.insert(.time)
        return yours.change { $0.move(id, to: time, now: now) }
    }

    /// The time is asked about last, as nothing waits for it.
    private mutating func askClock(now: Date) -> Job? {
        guard !asking, asksClock, let entry else { return nil }
        defer { (asksClock, isMoved) = (false, false) }
        return when.ask(about: entry.at, isNew: isMoved, now: now)
    }

    /// Whom an earlier try didn't reach says nothing about this one.
    private mutating func show(_ pals: Set<String>, now: Date) {
        missed = []
        let id = id
        madeUp?.show(id, to: pals, now: now)
    }

    /// A page that closes loses what the phone doesn't have yet, so it waits for that. Once it has said "Not saved" and isn't trying again, it closes.
    private mutating func done(now: Date) -> Job? {
        if madeUp != nil {
            let saved = entry.flatMap { try? JSONDecoder().decode(Value.self, from: JSONEncoder.poopalz.encode($0)) }
            go = .back(said: .fields(["entry": saved ?? .nothing]))
        } else if isUnsaved && !yours.isBusy && queueing == nil || yours.state != .open {
            go = .back()
        } else {
            isClosing = true
            return next(now: now)
        }
        return nil
    }

    // MARK: Deleting a real one

    private static let deleted = Go.back(said: .fields(["deleted": .flag(true)]))
    private var outboxFile: String { "outbox-\(yours.id ?? "").json" }
    private var toDelete: [String: Value] { ["key": .text(Deletes.list(of: yours.id ?? ""))] }

    private mutating func delete(_ step: Going, _ kind: String, _ input: [String: Value], bytes: [Data] = []) -> Job {
        going = step
        return Job(id: "how-going", work: .ask(kind: kind, input: .fields(input), bytes: bytes))
    }

    /// As `deletePoo` in `AppModel.swift`: what its pals have or may still get is noted first, for `Deletes` to tell the server.
    private mutating func delete(after step: Going, _ outcome: Outcome, now: Date) -> Job? {
        let hasWorked = if case .value = outcome { true } else { false }
        switch step {
        case .outbox:
            guard outcome.kept != nil || outcome.isNotThere else { return stuck(now: now) }
            if var box = outcome.kept.flatMap({ try? JSONDecoder.poopalz.decode(Outbox.self, from: $0) }) {
                // A try may have got there unheard, so the server hears of these too.
                let waiting = box.items.filter { $0.logEntry == id }.map(\.id)
                if !waiting.isEmpty {
                    for key in waiting { box.remove(key) }
                    (keys, outbox) = (keys + waiting, box)
                }
            }
            return keys.isEmpty ? deletePicture() : delete(.list, "setting-read", toDelete)
        case .list:
            guard hasWorked || outcome == .failed("missing") else { return stuck(now: now) }
            let before = if case .value(let value, _) = outcome { value.list ?? [] } else { [Value]() }
            return delete(.listed, "setting-write", toDelete.merging(["value": .list(before + keys.map { .text($0) }.filter { !before.contains($0) })]) { $1 })
        case .listed:
            guard hasWorked else { return stuck(now: now) }
            news = .fields([Deletes.news: .list(keys.map { .text($0) })])
            guard let bytes = outbox.flatMap({ try? JSONEncoder.poopalz.encode($0) }) else { return deletePicture() }
            return delete(.unsent, "file-write", ["path": .text(outboxFile), "bytes": .number(0)], bytes: [bytes])
        case .unsent: return deletePicture()
        case .picture:
            going = .log
            let id = id
            return yours.change { $0.remove(id, now: now) } ?? next(now: now)
        case .log: return nil
        }
    }

    private mutating func deletePicture() -> Job { delete(.picture, "file-delete", ["path": .text("pictures/\(id.uuidString).jpg")]) }

    private mutating func stuck(now: Date) -> Job? {
        (going, isStuck, isClosing, say) = (nil, true, false, "Not deleted. \(Self.notDeleted)")
        return next(now: now)
    }

    private static let notDeleted = "Your phone couldn’t do that just now. Try again."

    mutating func answer(_ id: String, _ outcome: Outcome, now: Date) -> Job? {
        switch id {
        case "how-going": return going.flatMap { delete(after: $0, outcome, now: now) }
        case "how-owed":
            guard let queueing else { return nil }
            var all: [Value]? = if case .value(let value, _) = outcome { value.list ?? [] } else { outcome == .failed("missing") ? [] : nil }
            if let name = name(for: queueing), all?.contains(.text(name)) == false {
                all?.append(.text(name))
                return list(queueing, "setting-write", as: "how-owed-more", ["value": .list(all ?? [])])
            }
            return queued(all != nil, now: now)
        case "how-owed-more": return queued({ if case .value = outcome { true } else { false } }(), now: now)
        default:
            guard YourLog.isMine(id) else {
                if let entry { when.answer(id, outcome, at: entry.at, now: now) }
                return nil
            }
            let more = yours.answer(id, outcome)
            // Said with the save and not after it, as the page may have closed by then. The phone does one job on a file at a time, so whoever reads the log next has it.
            if owed.contains(.time), case .ask("file-write", _, _)? = more?.work { news = .fields([NewTimes.news: .text(self.id.uuidString)]) }
            return more ?? next(now: now)
        }
    }

    private mutating func queued(_ isKept: Bool, now: Date) -> Job? {
        if !isKept, let queueing { owed.insert(queueing) }
        queueing = nil
        return next(isLost: !isKept, now: now)
    }

    /// What's left once the phone has answered: the pals who can see it see the change too, and then it can close. `isLost` when
    /// the phone just couldn't keep that they're owed it.
    private mutating func next(isLost: Bool = false, now: Date) -> Job? {
        guard !yours.isBusy, queueing == nil, going == nil || going == .log else { return nil }
        noteOld()
        let wasUnsaved = isUnsaved
        isUnsaved = yours.isUnsaved || isLost
        // Deleted on another page, or somebody else's by now.
        if yours.state == .nobody || yours.state == .open && entry == nil && !isUnsaved {
            go = going == .log && yours.state == .open ? Self.deleted : .back()
            return nil
        }
        if isUnsaved {
            if !wasUnsaved || isClosing { say = "Not saved. \(Self.unsaved)" }
            isClosing = false
            return askClock(now: now)
        }
        if let kind = owed.first(where: { name(for: $0) != nil }) {
            owed.remove(kind)
            queueing = kind
            return list(kind, "setting-read", as: "how-owed")
        }
        if isClosing {
            go = .back()
            return nil
        }
        return askClock(now: now)
    }

    /// What it's called in that list. Nil when no pal was ever told. One still on its way has the old time, so it's owed that too.
    private func name(for kind: Owed) -> String? { kind == .details ? entry?.dropID : id.uuidString }

    private func list(_ kind: Owed, _ job: String, as id: String, _ more: [String: Value] = [:]) -> Job {
        Job(id: id, work: .ask(kind: job, input: .fields(more.merging(["key": .text("poopalz.\(kind.rawValue).\(yours.id ?? "")")]) { $1 })))
    }

    private static let unsaved = "Your phone couldn’t save your log. Free up some space, then tap “Try again” before you leave this page."

    mutating func takeFocus() -> String? {
        defer { focus = nil }
        return focus
    }

    mutating func takeSay() -> String? {
        defer { say = nil }
        return say ?? when.takeSay()
    }

    mutating func takeNews() -> Value? {
        defer { news = nil }
        return news
    }

    mutating func takeGo() -> Go? {
        defer { go = nil }
        return go
    }

    // MARK: The page

    private static let soon: TimeInterval = 7200

    /// The title from your log counts the minutes.
    func nextChange(after now: Date) -> Date? {
        guard let entry else { return nil }
        if !asking { return now.addingTimeInterval(60) }
        let old = entry.at.addingTimeInterval(Self.soon + 1)
        return old > now ? old : nil
    }

    func page(now: Date) -> Node {
        let title = asking ? "How'd it go?" : entry.map { "\($0.type.emoji) \(timeAgo($0.at, now: now, calendar: Self.calendar))" } ?? "How it went"
        return Node("Stack", "how", ["gap": "large"], [
            Node("Stack", "how-top", ["direction": "horizontal", "gap": "medium"], [
                Node("Heading", "how-title", ["text": .text(title), "level": 1]),
                button("how-done", "Done", ["size": "sm"]),
            ]),
        ] + (entry.map { about($0, now: now) } ?? (yours.state == .unread ? [
            Node("Alert", "how-unread", ["title": "Your log can’t be read right now.", "text": "Nothing in it has been changed. Go back and try again.", "tone": "warning"]),
        ] : isUnsaved ? unsavedNote : [])))
    }

    private var unsavedNote: [Node] {
        [
            Node("Alert", "how-unsaved", ["title": "Not saved", "text": .text(Self.unsaved), "tone": "warning"]),
            button("how-retry", "Try again", ["variant": "outline", "size": "sm"]),
        ]
    }

    private func about(_ entry: GutLogEntry, now: Date) -> [Node] {
        (isUnsaved ? unsavedNote : []) + (asking ? [] : [time(entry, now: now)]) + badges(entry) + [shapes(entry), noticed(entry), ate(entry, now: now)] + bowl(entry) + [
            Node("Text", "how-private", ["text": "Your log is private. Poopalz can't read it.", "tone": "muted"]),
            delete,
        ]
    }

    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    private func time(_ entry: GutLogEntry, now: Date) -> Node {
        section("how-when", "When was it?", [
            Node("Text", "how-when-words", ["text": .text(when.clock.isKnown ? when.words(entry.at, now: now) : timeAgo(entry.at, now: now, calendar: Self.calendar))]),
        ] + (isMoving ? [] : [button("how-move", "Change the time", ["variant": "outline", "size": "sm"])]),
                (isMoving ? when.buttons(at: entry.at, now: now) : []) + (entry.dropID == nil ? [] : [
                    Node("Text", "how-when-pals", ["text": "Change it and your pals see the new time. Nobody gets a ping.", "tone": "muted"]),
                ]))
    }

    private func badges(_ entry: GutLogEntry) -> [Node] {
        guard asking, !entry.earned.isEmpty else { return [] }
        return [Node("Card", "how-badges", [:], [
            Node("Heading", "how-badges-title", ["text": .text(entry.earned.count == 1 ? "New badge!" : "\(entry.earned.count) new badges!"), "level": 3]),
            Node("Stack", "how-badges-row", ["direction": "horizontal", "gap": "small"], entry.earned.map { Node("Badge", "how-badge-\($0.rawValue)", ["text": .text("\($0.emoji) \($0.name)")]) }),
        ])]
    }

    private func shapes(_ entry: GutLogEntry) -> Node {
        let all = BristolType.allCases
        var props: [String: Prop] = [
            "label": "Which shape?", "options": .list(all.map { "\($0.rawValue)" }), "names": .list(all.map { "Type \($0.rawValue): \($0.summary)" }),
            "drawings": .list(all.map(\.drawing)),
        ]
        if let bristol = entry.bristol { props["chosen"] = .text("\(bristol.rawValue)") }
        let words = entry.bristol.map { "Type \($0.rawValue): \($0.summary.lowercased())" } ?? "1 is hard, 4 is smooth, 7 is watery. Tap the closest."
        return Node("Stack", "how-shape", ["gap": "small"], [Node("App.Shapes", "how-shapes", props), Node("Text", "how-shape-words", ["text": .text(words)])])
    }

    private var notices: [GutNotice] { GutNotice.asked + (old?.notices ?? []) }
    private var foods: [Food] { Food.asked + (old?.foods ?? []) }

    private func noticed(_ entry: GutLogEntry) -> Node {
        let chips = notices.map { toggle(Self.id($0), $0.label, entry.notices.contains($0)) }
        let flag = Node("Text", "how-checked", ["text": "Thanks for noting it. Usually it's nothing serious, but it's worth getting checked. Your Me tab has more.", "tone": "muted"])
        return section("how-noticed", "Notice anything?", chips, entry.notices.contains(where: \.isRedFlag) ? [flag] : [])
    }

    private func ate(_ entry: GutLogEntry, now: Date) -> Node {
        // Filled in this much later, you may have eaten since.
        section("how-ate", now.timeIntervalSince(entry.at) > Self.soon ? "What'd you have the day before?" : "What've you had since yesterday?",
                foods.map { toggle(Self.id($0), "\($0.emoji) \($0.label)", entry.foods.contains($0)) })
    }

    private func section(_ id: String, _ title: Prop, _ chips: [Node], _ more: [Node] = []) -> Node {
        Node("Stack", id, ["gap": "small"], [
            Node("Heading", "\(id)-title", ["text": title, "level": 3]), Node("Stack", "\(id)-chips", ["direction": "horizontal", "gap": "small"], chips),
        ] + more)
    }

    private func toggle(_ id: String, _ label: String, _ isOn: Bool) -> Node {
        button(id, isOn ? "✓ \(label)" : label, ["variant": isOn ? "solid" : "outline", "size": "sm"])
    }

    // MARK: Who sees it

    private func people(_ ids: Set<String>) -> [PersonRef] { pals.map(\.person).filter { ids.contains($0.id) } }
    private var seers: [PersonRef] { people(entry?.shown ?? []) }
    /// Who you last showed one to, for the next one.
    private var innerBowl: Set<String> { madeUp?.bowl?.pals ?? [] }

    /// Not for a real one yet, because nothing here can lock what a pal gets and send it.
    private func bowl(_ entry: GutLogEntry) -> [Node] {
        guard madeUp != nil, entry.dropID != nil, !pals.isEmpty else { return [] }
        let usual = people(innerBowl)
        let buttons: [Node] = if !seers.isEmpty {
            [button("how-bowl-pick", "🥣 Shown to \(names(seers))", [:]), button("how-bowl-back", "Take it back", ["variant": "plain", "size": "sm"])]
        } else if usual.isEmpty {
            [button("how-bowl-pick", "🥣 Pick who…", ["variant": "soft"])]
        } else {
            [button("how-bowl-show", "🥣 Show \(names(usual))", ["variant": "soft"]), button("how-bowl-pick", "Change", ["variant": "plain", "size": "sm"])]
        }
        return [Node("Stack", "how-bowl", ["gap": "small"], [
            Node("Heading", "how-bowl-title", ["text": "Show a pal how it went", "level": 3]),
            Node("Stack", "how-bowl-buttons", ["direction": "horizontal", "gap": "small"], buttons),
            Node("Text", "how-bowl-words", ["text": .text(whatTheySee(entry)), "tone": "muted"]),
        ])]
    }

    private func whatTheySee(_ entry: GutLogEntry) -> String {
        let missed = people(missed)
        if !missed.isEmpty { return "This poo never went to \(names(missed)), so there's nothing in their feed to show it on." }
        if seers.isEmpty { return "Just this poo. They get one ping and see what you tapped here, never your picture or what you typed. Come back here to take it back." }
        if entry.bristol == nil, entry.notices.isEmpty, entry.foods.isEmpty { return "There's nothing to see until you fill something in." }
        return "\(names(seers)) can see what you tapped, and any changes, in the feed. Never your picture or what you typed."
    }

    // MARK: Deleting it

    private var whatGoes: String {
        let isSent = entry?.dropID != nil
        return [
            isSent ? "It goes from your log and your pals' feeds, reactions and all." : "It goes from your log, on all your phones.",
            entry?.earned.isEmpty != false ? nil : "The badge it earned goes too.",
            isSent ? "A notification they already got stays on their phone." : nil,
        ].compactMap(\.self).joined(separator: " ")
    }

    /// The question is on the page until every kit draws
    /// `Screen.ConfirmDialog`.
    private var delete: Node {
        guard isDeleting else { return button("how-delete", "Delete this poo", ["tone": "destructive", "variant": "plain", "size": "sm"]) }
        return Node("Card", "how-deleting", [:], [
            Node("Heading", "how-deleting-title", ["text": "Delete this poo?", "level": 3]),
            Node("Text", "how-deleting-words", ["text": .text(whatGoes)]),
        ] + (isStuck ? [Node("Alert", "how-not-deleted", ["title": "Not deleted", "text": .text(Self.notDeleted), "tone": "warning"])] : []) + [            button("how-delete-yes", "Delete poo", ["tone": "destructive"]),
            button("how-delete-no", "Keep it", ["variant": "outline"]),
        ])
    }

    private static func id(_ notice: GutNotice) -> String { "how-notice-\(notice.rawValue)" }
    private static func id(_ food: Food) -> String { "how-food-\(food.rawValue)" }
}

/// A pal, and whether their Poopalz can open what you show them. One on an older app has no key to lock it for.
struct PalWhoSees: Equatable {
    var person: PersonRef
    var opens = true

    static let madeUp = [
        PalWhoSees(person: PersonRef(id: "felix", name: "Felix", handle: "felix")), PalWhoSees(person: PersonRef(id: "maya", name: "Maya", handle: "maya")),
        PalWhoSees(person: PersonRef(id: "priya", name: "Priya", handle: "priya"), opens: false),
    ]
}

extension PalWhoSees {
    /// How one page hands them to another.
    var value: Value {
        .fields(["id": .text(person.id), "name": .text(person.name), "handle": person.handle.map { .text($0) } ?? .nothing, "opens": .flag(opens)])
    }

    init?(_ value: Value) {
        guard let id = value["id"]?.text, let name = value["name"]?.text else { return nil }
        self.init(person: PersonRef(id: id, name: name, handle: value["handle"]?.text), opens: value["opens"]?.flag ?? false)
    }
}

extension InnerBowlPicker { static var link: String { "bowl" } }

/// Who can see this one?: it goes back saying who is `shown` how it went, or nothing when you change your mind.
struct InnerBowlPicker: Page {
    private let pals: [PalWhoSees]
    private var picked: Set<String>
    private var go: Go?

    init(given: Value, now: Date) {
        let pals = given["pals"]?.list?.compactMap(PalWhoSees.init) ?? PalWhoSees.madeUp
        self.pals = pals
        picked = Set((given["picked"]?.list ?? []).compactMap(\.text)).intersection(pals.filter(\.opens).map(\.person.id))
    }

    mutating func hear(_ event: Event, now: Date) -> Job? {
        guard event.name == "press" else { return nil }
        if let pal = pals.first(where: { $0.opens && Self.id($0) == event.id }) { picked.formSymmetricDifference([pal.person.id]) }
        if event.id == "bowl-show", !picked.isEmpty {
            go = .back(said: .fields(["shown": .list(pals.map(\.person.id).filter(picked.contains).map { .text($0) })]))
        }
        return nil
    }

    mutating func takeGo() -> Go? {
        defer { go = nil }
        return go
    }

    func page(now: Date) -> Node {
        Node("Stack", "bowl", ["gap": "medium"], [
            Node("Heading", "bowl-title", ["text": "Who can see this one?", "level": 1]),
        ] + pals.map(row) + [
            Node("Text", "bowl-words", ["text": "Just this poo: everything you tapped for it, and any changes. The ping won't say what's in it, and nobody sees who else you picked.", "tone": "muted"]),
            button("bowl-show", "Show them", ["size": "lg", "disabled": .flag(picked.isEmpty)]),
            button("back", "Never mind", ["variant": "plain"]),
        ])
    }

    /// Words, not a faded button, for a pal who can't open it: the reason has to be readable.
    private func row(_ pal: PalWhoSees) -> Node {
        let name = pal.person.name + (pal.person.handle.map { " (@\($0))" } ?? ""), isOn = picked.contains(pal.person.id)
        guard pal.opens else { return Node("Text", Self.id(pal), ["text": .text("\(name): Their Poopalz can't open this yet"), "tone": "muted"]) }
        return button(Self.id(pal), isOn ? "✓ \(name)" : name, ["variant": isOn ? "solid" : "outline"])
    }

    private static func id(_ pal: PalWhoSees) -> String { "bowl-pal-\(pal.person.id)" }
}

private func button(_ id: String, _ label: String, _ props: [String: Prop]) -> Node {
    Node("Screen.Button", id, props.merging(["label": .text(label)]) { $1 })
}
