#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import PoopalzRules

/// Settings: your backup, who can find you, what we count, and the way out. Given `show`, it is one of the pages it opens:
/// `sources`, where our health facts come from, which Me opens too, or a `Question`. A question goes back saying its own name
/// in `yes`, or nothing when they'd rather not.
///
/// Whether this phone sends crash reports and counts is saved, by the name the iPhone app has always had. The other switches change
/// only what's here, for a made-up person, until pages keep a real log and account.
struct Settings: Page {
    /// What it asks before it does it.
    enum Question: String, CaseIterable { case stopBackup, forgetWhere, signOut, deleteLog, deleteAccount }

    private enum Shown { case settings, sources, asking(Question) }

    private var shown: Shown
    private var isBackedUp = true
    private var isFindable = true
    private var remembersWhere = true
    /// Nothing until the phone has said what they chose, so it never says "On" to somebody who turned it off.
    private var helpsFix: Bool?
    private var saves = 0
    private var hasDeletedLog = false
    /// Nothing until the phone has said, and where it has no answer.
    private var dropDown: PingsDropDown?
    private var asked = 0
    private var next: Go?
    private var say: String?

    init(given: Value, now: Date) {
        let show = given["show"]?.text ?? ""
        shown = show == "sources" ? .sources : Question(rawValue: show).map(Shown.asking) ?? .settings
    }

    // MARK: What happens

    mutating func hear(_ event: Event, now: Date) -> Job? {
        switch (event.name, event.id) {
        case ("shown", _):
            guard case .settings = shown else { return nil }
            // A link can open the sources too.
            if event.value["show"] == "sources" { next = .open("settings", given: .fields(["show": "sources"])) }
            return helpsFix == nil ? readHelpsFix() : ask("look")
        case ("returned", "settings"):
            if let yes = event.value["yes"]?.text.flatMap(Question.init(rawValue:)) { agreed(to: yes) }
        // They may have turned pings on there.
        case ("returned", "pooping"): return ask("look")
        case ("press", "settings-yes"):
            if case .asking(let question) = shown { next = .back(said: .fields(["yes": .text(question.rawValue)])) }
        case ("press", "settings-pings"): return ask("pings")
        case ("press", "settings-pooping"): next = .open("pooping")
        case ("press", "settings-backup"): if isBackedUp { open(.stopBackup) } else { isBackedUp = true }
        case ("press", "settings-findable"): isFindable.toggle()
        case ("press", "settings-where"): if remembersWhere { open(.forgetWhere) } else { remembersWhere = true }
        case ("press", "settings-telemetry"):
            guard let helped = helpsFix else { break }
            (helpsFix, saves) = (!helped, saves + 1)
            return Job(id: "save \(saves)", work: .ask(kind: "setting-write", input: .fields(["key": .text(Self.offKey), "value": .flag(helped)])))
        case ("press", "settings-sign-out"): open(.signOut)
        case ("press", "settings-delete-log"): open(.deleteLog)
        case ("press", "settings-delete-account"): open(.deleteAccount)
        default: break
        }
        return nil
    }

    private mutating func open(_ question: Question) {
        hasDeletedLog = false
        next = .open("settings", given: .fields(["show": .text(question.rawValue)]))
    }

    private mutating func agreed(to question: Question) {
        switch question {
        case .stopBackup: isBackedUp = false
        case .forgetWhere: remembersWhere = false
        case .deleteLog: (hasDeletedLog, say) = (true, Self.logIsGone)
        case .signOut: next = Leaving.go(.signOut)
        case .deleteAccount: next = Leaving.go(.deleteAccount)
        }
    }

    static let offKey = "poopalz.countingOff"
    /// What the iPhone app keeps to count with, and deletes when it's turned off.
    private static let counted = ["poopalz.comingBack", "poopalz.unsentCounts", "poopalz.countedOn", "poopalz.poopingLast"]

    private func readHelpsFix() -> Job { Job(id: "helps-fix", work: .ask(kind: "setting-read", input: .fields(["key": .text(Self.offKey)]))) }

    /// One after the other, because a page asks for one thing at a time.
    private mutating func forget(_ at: Int) -> Job {
        guard Self.counted.indices.contains(at) else { return ask("look") }
        return Job(id: "forget \(at)", work: .ask(kind: "setting-delete", input: .fields(["key": .text(Self.counted[at])])))
    }

    /// The job is described in `PoopingAsk.swift`.
    private mutating func ask(_ what: String) -> Job {
        asked += 1
        return Job(id: "\(asked) \(what)", work: .ask(kind: "App.Pooping", input: .fields(["do": .text(what)])))
    }

    mutating func answer(_ id: String, _ outcome: Outcome, now: Date) -> Job? {
        if id == "helps-fix" {
            // What can't be read at all may be a no. What can't be read just now is asked again the next time this shows, and
            // somewhere that can't keep a choice doesn't offer one.
            if helpsFix == nil, ![.failed("locked"), .failed("timed-out"), .failed("unsupported")].contains(outcome) {
                helpsFix = [.failed("missing"), .value(.flag(false), bytes: [])].contains(outcome)
            }
            // They may have left before all of it was gone.
            return outcome == .value(.flag(true), bytes: []) ? forget(0) : ask("look")
        }
        if id.hasPrefix("save ") {
            guard id == "save \(saves)" else { return nil }
            if case .failed = outcome {
                helpsFix = nil
                return readHelpsFix()
            }
            return helpsFix == false ? forget(0) : nil
        }
        if id.hasPrefix("forget ") { return forget((Int(id.dropFirst(7)) ?? Self.counted.count) + 1) }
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

    mutating func takeSay() -> String? {
        defer { say = nil }
        return say
    }

    // MARK: What it shows

    func page(now: Date) -> Node {
        let parts = switch shown {
        case .settings: settings
        case .sources: sources
        case .asking(let question): asking(question)
        }
        return Node("Stack", "settings", ["gap": "medium"], parts)
    }

    private static let logIsGone = "Your log is gone. Fresh start!"

    private var settings: [Node] {
        let pingsAreOff = dropDown == .off || dropDown == .neverAsked
        return [button("back", "Back", "plain"), heading("title", "Settings", level: 1)]
            + (hasDeletedLog ? [Node("Alert", "settings-log-gone", ["title": .text(Self.logIsGone), "tone": "success"])] : [])
            + (pingsAreOff ? [card("pings-card", [
                heading("pings-title", "Pings are off", level: 3),
                words("pings-why", "Turn them on to hear when a pal drops one."),
                button("settings-pings", "Turn on pings", "soft"),
            ])] : [])
            + [
                card("pooping-card", [
                    heading("pooping-title", "Ask me “pooping?”", level: 3),
                    words("pooping-why", "When you open an app you scroll on the loo."),
                    button("settings-pooping", "Set up “pooping?”", "soft"),
                ]),
                card("yours", [heading("yours-title", "Your log, your business", level: 2)]
                    + setting("backup", "Back up my log", "So it's there on your next phone. Your phone locks it first. We can't open it.", isOn: isBackedUp, turns: "backup")
                    + setting("findable", "Let pals find me", "People who have your number or email, and your pals' pals, can find you here and see your name and handle. Never your gut log.", isOn: isFindable, turns: "finding me")
                    + setting("where", "Remember where", "Puts a 💩 on a map for your year in review. Roughly where, in your private log. Pals never get it.", isOn: remembersWhere, turns: "places")),
                button("settings-sign-out", "Sign out", "soft"),
                button("settings-delete-log", "Delete all log data", "outline", tone: "destructive"),
                button("settings-delete-account", "Delete account", "plain", tone: "destructive"),
            ]
            // By itself, so without the line that sets it off from the one above.
            + (helpsFix.map { [card("counting", Array(setting("telemetry", "Send crash reports and daily totals", "Like how many poos everyone logged. Never your name, or what yours were like.", isOn: $0, turns: "reports").dropFirst()))] } ?? [])
    }

    private var sources: [Node] {
        [
            button("back", "Back", "plain"),
            heading("sources-title", "Where our health facts come from", level: 1),
            words("sources-why", "Poopalz helps you notice things. These people did the science."),
            Node("List", "settings-sources", ["items": .list(HealthSource.allCases.map(\.title))]),
        ]
    }

    private func asking(_ question: Question) -> [Node] {
        let (title, why, yes): (String, String, String) = switch question {
        case .stopBackup: ("Stop backing up?", "We'll delete the backup. Your log stays on this phone, but a new phone won't get it.", "Stop")
        case .forgetWhere: ("Forget where you've been?", "It takes every place out of your log and stops keeping new ones.", "Forget")
        case .signOut: ("Sign out?", "Your pals and handle will be here when you sign back in. Your log will be too.", "Sign out")
        case .deleteLog: ("Delete your whole log?", "Every drop, detail and picture goes, on all your phones. Your pals and account stay.", "Delete log")
        case .deleteAccount: ("Delete your account?", "This removes your account, your pals and your drops from Poopalz, and wipes your log from this phone. To wipe it from your other phones too, open the latest Poopalz there while they're online. It can't be undone.", "Delete account")
        }
        return [
            heading("question", title, level: 1),
            words("question-why", why),
            button("settings-yes", .text(yes), "solid", tone: question == .signOut ? "primary" : "destructive"),
            button("back", "Cancel", "plain"),
        ]
    }

    // MARK: Its parts

    /// Core has no switch for an app's own screen yet (ourostack/ouro-ui-core#452), so a badge says how it is and a button
    /// turns it.
    private func setting(_ id: String, _ title: String, _ why: String, isOn: Bool, turns what: String) -> [Node] {
        [
            Node("Separator", "settings-\(id)-line"),
            heading("\(id)-title", title, level: 3),
            Node("Badge", "settings-\(id)-is", ["text": isOn ? "On" : "Off", "tone": isOn ? "success" : "neutral"]),
            words("\(id)-why", why),
            button("settings-\(id)", .text("Turn \(isOn ? "off" : "on") \(what)"), "soft"),
        ]
    }

    private func card(_ id: String, _ parts: [Node]) -> Node {
        Node("Card", "settings-\(id)", [:], [Node("Stack", "settings-\(id)-parts", ["gap": "medium"], parts)])
    }

    private func heading(_ id: String, _ text: String, level: Int) -> Node { Node("Heading", "settings-\(id)", ["text": .text(text), "level": .number(level)]) }
    private func words(_ id: String, _ text: String) -> Node { Node("Text", "settings-\(id)", ["text": .text(text), "tone": "muted"]) }
    private func button(_ id: String, _ label: Prop, _ variant: Prop, tone: Prop = "primary") -> Node {
        Node("Screen.Button", id, ["label": label, "variant": variant, "tone": tone])
    }
}
