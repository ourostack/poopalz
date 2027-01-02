#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import PoopalzRules

/// Me: your profile, your counts, your private Gut Report and your badges. Everything else opens from here.
///
/// With nobody signed in it's about a made-up person. `me?show=empty` is one who hasn't dropped one yet.
struct Me: Page {
    private var madeUpName = "Sam", madeUpHandle = "turd_ferguson"
    private var madeUp: GutLog
    private var yours = YourLog()
    private var clock = DeviceClock()
    /// Nothing until the phone has said, and where it has no answer.
    private var dropDown: PingsDropDown?
    private var asked = 0
    private var next: Go?

    init(given: Value, now: Date) {
        madeUp = given["show"] == "empty" ? GutLog() : Self.madeUp(now: now)
    }

    private var isMadeUp: Bool { yours.state == .nobody }
    /// Nil while there's none to show. A made-up one, or days counted by another clock than theirs, would be worse than none.
    private var log: GutLog? { isMadeUp ? madeUp : clock.isKnown ? yours.log : nil }

    // MARK: What happens

    mutating func hear(_ event: Event, now: Date) -> Job? {
        switch (event.name, event.id) {
        case ("shown", _):
            if event.value["show"] == "empty" { madeUp = GutLog() }
            return yours.shown()
        case ("returned", _):
            if event.id == "editprofile", let name = event.value["name"]?.text, let handle = event.value["handle"]?.text { (madeUpName, madeUpHandle) = (name, handle) }
            // They may have changed their log there, turned pings on or signed out.
            return yours.shown()
        case ("press", "me-retry"): return yours.shown()
        case ("press", "me-pings"): return ask("pings")
        case ("press", "me-edit"): next = .open("editprofile", given: .fields(["name": .text(madeUpName), "handle": .text(madeUpHandle)]))
        case ("press", "me-settings"): next = .open("settings")
        case ("press", "me-review"): next = .open("review")
        case ("press", "me-log"): next = .open("log", given: madeUpToPass)
        case ("press", "me-ideas"): next = .open("ideas")
        case ("press", "me-sources"): next = .open("settings", given: .fields(["show": "sources"]))
        case ("press", "me-export"): if let log, log.count > 0 { next = .open("export", given: madeUpToPass) }
        default: break
        }
        return nil
    }

    /// The made-up person and log, so the next page shows the same. A real one it reads for itself.
    private var madeUpToPass: Value {
        guard isMadeUp, let saved = try? JSONDecoder().decode(Value.self, from: JSONEncoder.poopalz.encode(madeUp)) else { return .nothing }
        return .fields(["name": .text(madeUpName), "log": saved])
    }

    /// The job is described in `PoopingAsk.swift`.
    private mutating func ask(_ what: String) -> Job {
        asked += 1
        return Job(id: "\(asked) \(what)", work: .ask(kind: "App.Pooping", input: .fields(["do": .text(what)])))
    }

    mutating func answer(_ id: String, _ outcome: Outcome, now: Date) -> Job? {
        // First the log, then how the clock read at each time in it, then pings.
        if YourLog.isMine(id) {
            if let next = yours.answer(id, outcome) { return next }
            guard !yours.isBusy else { return nil }
            return clock.ask(about: (isMadeUp ? madeUp : yours.log ?? GutLog()).entries.map(\.at) + DeviceClock.weekAhead(of: now))
        }
        if DeviceClock.isMine(id) {
            clock.answer(id, outcome)
            return ask("look")
        }
        guard case .value(let said, _) = outcome else { return nil }
        // Only the newest knows what they've since told the phone.
        if id.hasPrefix("\(asked) ") { dropDown = said["dropDown"]?.text.flatMap(PingsDropDown.init(rawValue:)) }
        // They may have answered the phone's question after this was written.
        return id.hasSuffix(" pings") ? ask("look") : nil
    }

    mutating func takeGo() -> Go? {
        defer { next = nil }
        return next
    }

    /// Today becomes yesterday.
    func nextChange(after now: Date) -> Date? { clock.isKnown ? clock.midnight(after: now) : nil }

    // MARK: What it shows

    func page(now: Date) -> Node {
        Node("Stack", "me", ["gap": "medium"], [heading("title", "Me", level: 1), profile]
            + (log.map { counts($0, now: now) } ?? unread)
            + pings
            + [button("ideas", "Got an idea?", "soft")]
            + (log.map { worthChecking($0, now: now) + [report($0, now: now)] } ?? [])
            + [
                words("not-a-doctor", "Poopalz helps you notice and nudges you to check. It doesn't diagnose anything."),
                button("sources", "Where our health facts come from", "plain"),
            ]
            + (log.map { [doctor($0)] + badges($0) } ?? [])
            + [card("club", [
                heading("club-title", "The 45 Club", level: 2),
                text("club-why", "Colorectal cancer screening starts at 45, and an at-home stool test counts. Bring a pal."),
                source("club", .screening),
            ])])
    }

    private var profile: Node {
        let you = isMadeUp ? YouAndPals.You(id: "", name: madeUpName, handle: madeUpHandle) : yours.you
        let name = you?.name ?? (yours.state == .unread ? "You" : nil)
        let pal = Node("App.Pal", "me-pal", ["pose": (log?.count ?? 0) > 0 ? "proud" : "stand", "size": "sm"])
        return card("profile", [pal] + (name.map { [heading("name", $0, level: 2)] } ?? []) + (you?.handle.map { [words("handle", "@\($0)")] } ?? []) + [
            // "Edit profile" (`me-edit`) goes beside it once the kits draw `Screen.TextField`. Until then its page wouldn't show.
            button("settings", "Settings", "soft"),
        ])
    }

    private var unread: [Node] {
        guard yours.state == .unread else { return [] }
        return [
            Node("Alert", "me-unread", ["title": "Your log can’t be read right now.", "text": "Nothing in it has been changed.", "tone": "warning"]),
            button("retry", "Try again", "outline"),
        ]
    }

    private func counts(_ log: GutLog, now: Date) -> [Node] {
        review(log, now: now) + [stats(log, now: now)]
            + (log.count > 0 ? [button("log", log.count == 1 ? "See your 1 drop" : "See all \(log.count) drops", "soft")] : [])
    }

    /// With nobody signed in, the page it opens always shows the same made-up review, so this names that one.
    private func review(_ log: GutLog, now: Date) -> [Node] {
        guard let name = isMadeUp ? (log.count > 0 ? "2026" : nil) : Review.due(log, asOf: now, by: clock)?.name else { return [] }
        return [card("review-card", [heading("review-title", "Your \(name)", level: 2), words("review-why", "In poo."), button("review", "See your \(name)", "soft")])]
    }

    private func stats(_ log: GutLog, now: Date) -> Node {
        func stat(_ id: String, _ value: String, _ label: String) -> Node { card(id, [heading("\(id)-value", value, level: 2), words("\(id)-label", label)]) }
        return Node("Stack", "me-stats", ["direction": "horizontal", "gap": "medium"], [
            stat("count", "💩 \(log.count)", "Poo Count"),
            stat("streak", "🔥 \(clock.asUTC(log).streak(asOf: clock.asUTC(now), calendar: DeviceClock.calendar))", "day streak"),
        ])
    }

    private var pings: [Node] {
        guard dropDown == .off || dropDown == .neverAsked else { return [] }
        return [card("pings-card", [
            heading("pings-title", "Pings are off", level: 2),
            words("pings-why", "Turn them on to hear when a pal drops one."),
            button("pings", "Turn on pings", "soft"),
        ])]
    }

    private func worthChecking(_ log: GutLog, now: Date) -> [Node] {
        let flags = RedFlag.check(clock.asUTC(log), asOf: clock.asUTC(now), calendar: DeviceClock.calendar)
        guard !flags.isEmpty else { return [] }
        return [card("flags", [heading("flags-title", "Worth getting checked", level: 2)]
            + flags.enumerated().flatMap { [text("flag-\($0)", $1.words), source("flag-\($0)", $1.source)] }
            + [words("flags-why", "Most of the time it's something harmless, but a doctor should be the one to say so.")])]
    }

    private func report(_ log: GutLog, now: Date) -> Node {
        let report = GutReport(log: log, asOf: now)
        guard log.count > 0 else {
            return card("report", [
                heading("report-title", "Gut Report", level: 2),
                words("report-empty", "Drop your first one and your report starts here. It's private, and Poopalz can't read it."),
            ])
        }
        var mixes = report.weekMix.total > 0 ? [("This week", report.weekMix)] : []
        if !mixes.isEmpty, report.baselineMix.total >= 3 { mixes.append(("Your usual", report.baselineMix)) }
        let bars = Node("App.FormMixes", "me-mixes", [
            "titles": .list(mixes.map(\.0)),
            "mixes": .list(mixes.map { "\($1.hard),\($1.middle),\($1.loose)" }),
            "words": .list(mixes.map { "\($0): \($1.hard) hard, \($1.middle) middle, \($1.loose) loose" }),
            "forms": .list(StoolForm.allCases.map(\.label)),
        ])
        return card("report", [heading("report-title", "Gut Report", level: 2)]
            + report.lines.enumerated().map { text("report-\($0)", $1) }
            + (mixes.isEmpty ? [] : [bars]))
    }

    private func doctor(_ log: GutLog) -> Node {
        card("doctor", [
            heading("doctor-title", "For your doctor", level: 2),
            words("doctor-why", "Export your log as a PDF or a spreadsheet and share it only if you choose to."),
            button("export", "Export my log", "soft", disabled: log.count == 0),
        ])
    }

    private func badges(_ log: GutLog) -> [Node] {
        let got = Badge.allCases.filter(log.badges.contains)
        guard !got.isEmpty else { return [] }
        return [card("badges", [heading("badges-title", "Badges", level: 2)] + got.flatMap {
            [heading("badge-\($0.rawValue)", "\($0.emoji) \($0.name)", level: 3), words("badge-\($0.rawValue)-how", $0.how)]
        })]
    }

    // MARK: Its parts

    private func card(_ id: String, _ parts: [Node]) -> Node {
        Node("Card", "me-\(id)", [:], [Node("Stack", "me-\(id)-parts", ["gap": "small"], parts)])
    }

    private func heading(_ id: String, _ text: String, level: Int) -> Node { Node("Heading", "me-\(id)", ["text": .text(text), "level": .number(level)]) }
    private func text(_ id: String, _ text: String) -> Node { Node("Text", "me-\(id)", ["text": .text(text)]) }
    private func words(_ id: String, _ text: String) -> Node { Node("Text", "me-\(id)", ["text": .text(text), "tone": "muted"]) }
    /// Its title alone, until core has links (ourostack/ouro-ui-core#453).
    private func source(_ id: String, _ source: HealthSource) -> Node { words("\(id)-source", "Source: \(source.title)") }
    private func button(_ id: String, _ label: String, _ variant: Prop, disabled: Bool = false) -> Node {
        Node("Screen.Button", "me-\(id)", ["label": .text(label), "variant": variant, "disabled": .flag(disabled)])
    }

    /// Nobody's. This week is off their usual, so that what the page says then is there to see.
    private static func madeUp(now: Date) -> GutLog {
        func entry(_ day: Int, _ type: PooType, _ bristol: BristolType, _ notices: Set<GutNotice> = []) -> GutLogEntry {
            GutLogEntry(type: type, at: now.addingTimeInterval(-3600 - Double(day) * 86_400), bristol: bristol, notices: notices)
        }
        let week = [entry(0, .spicy, .six), entry(1, .spicy, .seven, [.blood]), entry(2, .coffee, .six, [.rushed]), entry(3, .spicy, .six), entry(4, .goodOl, .four)]
        var log = GutLog(entries: week + stride(from: 8, through: 28, by: 2).map { entry($0, .goodOl, .four) })
        _ = log.earn(.hatTrick, on: week[4].id)
        _ = log.earn(.calledIt, on: week[2].id)
        return log
    }
}

/// "Your profile": the name and handle your pals see. Given yours, it goes back saying the new ones in `name` and `handle`.
/// Whether a handle is free is for the server to say, once there's an account.
struct EditProfile: Page {
    private static let longestName = 24
    /// How long they've stopped typing before it says what's wrong, so it doesn't find fault with half a handle.
    private static let pause: TimeInterval = 0.7

    private let oldHandle: String
    private var name = Typed(), handle = Typed()
    private var handleTypedAt: Date?
    private var focus: String?
    private var next: Go?

    init(given: Value, now: Date) {
        oldHandle = given["handle"]?.text ?? "turd_ferguson"
        name.put(given["name"]?.text ?? "Sam")
        handle.put(oldHandle)
    }

    mutating func hear(_ event: Event, now: Date) -> Job? {
        switch (event.name, event.id) {
        case ("change", "editprofile-name"): if let text = event.text, let edit = event.edit { _ = name.take(text, edit) }
        case ("change", "editprofile-handle"): if let text = event.text, let edit = event.edit, handle.take(text, edit) { handleTypedAt = now }
        case ("submit", "editprofile-name"): focus = "editprofile-handle"
        case ("press", "editprofile-save"), ("submit", "editprofile-handle"):
            if isReady { next = .back(said: .fields(["name": .text(name.trimmed), "handle": .text(Handle.clean(handle.text))])) }
        default: break
        }
        return nil
    }

    mutating func takeGo() -> Go? {
        defer { next = nil }
        return next
    }

    mutating func takeFocus() -> String? {
        defer { focus = nil }
        return focus
    }

    private var isReady: Bool { !name.trimmed.isEmpty && name.trimmed.count <= Self.longestName && Handle.problem(Handle.clean(handle.text)) == nil }

    private func handleProblem(now: Date) -> String? {
        let clean = Handle.clean(handle.text)
        guard !clean.isEmpty, clean != oldHandle, nextChange(after: now) == nil else { return nil }
        return Handle.problem(clean)
    }

    func nextChange(after now: Date) -> Date? {
        guard let due = handleTypedAt?.addingTimeInterval(Self.pause), due > now else { return nil }
        return due
    }

    func page(now: Date) -> Node {
        Node("Stack", "editprofile", ["gap": "medium"], [
            Node("Heading", "editprofile-title", ["text": "Your profile", "level": 1]),
            field("editprofile-name", name, error: name.trimmed.count > Self.longestName ? "Keep it to \(Self.longestName) characters." : nil,
                  ["label": "Name", "placeholder": "What your pals call you"]),
            field("editprofile-handle", handle, error: handleProblem(now: now),
                  ["label": "Handle", "placeholder": "Like turd_ferguson", "description": "How pals know it's you. Change it any time."]),
            Node("Screen.Button", "editprofile-save", ["label": "Save", "disabled": .flag(!isReady)]),
            Node("Screen.Button", "back", ["label": "Cancel", "variant": "plain"]),
        ])
    }

    private func field(_ id: String, _ typed: Typed, error: String?, _ props: [String: Prop]) -> Node {
        var all = typed.props.merging(props) { $1 }
        if let error { all["error"] = .text(error) }
        return Node("Screen.TextField", id, all)
    }
}
