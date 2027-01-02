#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import PoopalzRules

/// "pooping?": asks as you open an app you scroll on the loo. Apple's Shortcuts tells Poopalz that one opened, so only an iPhone
/// has it. Settings opens this, and a new account's first run ends on it.
///
/// The app does what only a phone can, as a job called `App.Pooping`. Its `do` is one of:
/// - `look`: nothing else.
/// - `pings`: asks for pings, or opens the phone's settings for them if it has asked before.
/// - `try`: shows a "pooping?" now.
/// - `add`, `run` and `shortcuts`: opens Shortcuts to add the ready-made one, to run it, or as it is. After a run the phone comes
///   back with a link to this page, and its `ran` is `yes` or `no`.
/// - `ran`: says how the run went, showing the question if the run kept it quiet.
///
/// Each answers with `dropDown`, a `PingsDropDown`, and `readyMade`, whether this iOS takes a ready-made shortcut. `ran` adds
/// `showed`. A platform without the job says so, and then the page does too.
///
/// First run's version keeps how far they are under `offerKey`, with the words today's app uses, because iOS can close Poopalz while
/// they're in Shortcuts. `Frame` shows it again until it's answered, and then forgets it.
struct PoopingAsk: Page {
    private enum Run { case worked, quiet, failed }
    enum Offer: String { case new, pings, add, beenToShortcuts, worked }
    static let offerKey = "poopalz.poopingOffer"

    /// The last page of a new account's first run.
    private var isFirstRun: Bool
    private var dropDown: PingsDropDown?
    private var hasReadyMade = false
    private var isElsewhere = false
    private var run: Run?
    /// Sent to Shortcuts to add it, and not back yet.
    private var adding = false
    private var beenToShortcuts = false
    /// Shortcuts or the settings didn't open.
    private var stuck = false
    private var jobs = (asked: 0, answered: 0)
    /// How far the phone knows they are with first run's.
    private var saved: Offer?
    private var hasShown = false
    /// How the run went, for when the phone has said whether first run's was still open.
    private var ran: String?
    private var next: Go?

    /// `firstRun` is true at the end of a new account's first run, and `offer` is how far they had got when the phone closed the app.
    /// A link can say `firstRun` too.
    init(given: Value, now: Date) {
        isFirstRun = given["firstRun"]?.flag ?? false
        if let offer = given["offer"]?.text { takeUp(offer) }
    }

    /// Goes by what the page went by before, until the phone says how pings are now.
    private mutating func takeUp(_ offer: String) {
        (isFirstRun, saved) = (true, Offer(rawValue: offer))
        switch saved {
        case .new, nil: return
        case .pings: dropDown = .neverAsked
        case .add: dropDown = .shows
        case .beenToShortcuts: (dropDown, beenToShortcuts) = (.shows, true)
        case .worked: (dropDown, beenToShortcuts, run) = (.shows, true, .worked)
        }
        // It was offered, so there was one.
        hasReadyMade = true
    }

    // MARK: What happens

    mutating func hear(_ event: Event, now: Date) -> Job? {
        switch (event.name, event.id) {
        case ("shown", _):
            if adding { (adding, beenToShortcuts) = (false, true) }
            if event.value["firstRun"]?.text == "yes" { isFirstRun = true }
            defer { hasShown = true }
            // Coming back from Shortcuts opened the app, so it may have been closed in the middle of first run.
            if !hasShown, !isFirstRun, let went = event.value["ran"]?.text {
                ran = went
                return Job(id: "offer", work: .ask(kind: "setting-read", input: .fields(["key": .text(Self.offerKey)])))
            }
            return came(back: event.value["ran"]?.text)
        case ("press", "pooping-not-now"), ("press", "pooping-done"): next = onward
        case ("press", "pooping-pings"): return ask("pings")
        case ("press", "pooping-try"): return ask("try")
        case ("press", "pooping-add"), ("press", "pooping-again"):
            adding = true
            // Saved before they leave, because iOS can close Poopalz before it hears that they have.
            return save(then: "add") ?? ask("add")
        case ("press", "pooping-run"):
            run = nil
            return ask("run")
        case ("press", "pooping-open"): return ask("shortcuts")
        default: break
        }
        return nil
    }

    private mutating func came(back ran: String?) -> Job {
        if ran == "yes" { return ask("ran") }
        if ran == "no" { run = .failed }
        return ask("look")
    }

    /// First run goes on to the tabs, where its "pooping?" is forgotten.
    private var onward: Go { isFirstRun ? .to("drop") : .back() }

    /// Keeps how far they are with first run's, when the phone doesn't know yet.
    private mutating func save(then what: String = "") -> Job? {
        guard isFirstRun, let dropDown else { return nil }
        let now: Offer = dropDown != .shows ? .pings : run == .worked ? .worked : adding || beenToShortcuts ? .beenToShortcuts : .add
        guard now != saved else { return nil }
        saved = now
        return Job(id: "saved \(what)", work: .ask(kind: "setting-write", input: .fields(["key": .text(Self.offerKey), "value": .text(now.rawValue)])))
    }

    private mutating func ask(_ what: String) -> Job {
        jobs.asked += 1
        stuck = false
        return Job(id: "\(jobs.asked) \(what)", work: .ask(kind: "App.Pooping", input: .fields(["do": .text(what)])))
    }

    mutating func answer(_ id: String, _ outcome: Outcome, now: Date) -> Job? {
        if id == "offer" {
            if case .value(let offer, _) = outcome, let offer = offer.text { takeUp(offer) }
            defer { ran = nil }
            return came(back: ran)
        }
        // Not saved only means it may not come back by itself.
        if id.hasPrefix("saved ") { return id == "saved add" ? ask("add") : nil }
        let parts = id.split(separator: " "), what = parts.last ?? ""
        switch outcome {
        case .value(let said, _):
            if what == "ran" { run = said["showed"]?.flag == true ? .worked : .quiet }
            // An answer can come after one to a later question, which knows what they've since told the phone.
            guard let number = parts.first.flatMap({ Int($0) }), number > jobs.answered else { break }
            jobs.answered = number
            dropDown = said["dropDown"]?.text.flatMap(PingsDropDown.init(rawValue:))
            hasReadyMade = said["readyMade"]?.flag ?? false
        case .failed("unsupported"): isElsewhere = true
        case .failed:
            if what == "add" { adding = false }
            if what == "ran" { run = .quiet }
            stuck = ["add", "run", "shortcuts", "pings"].contains(what)
        case .bytes, .response: break
        }
        // First run has nothing to offer here, or not any more.
        let offers = dropDown?.offersPooping(isNew: true, hasReadyMade: hasReadyMade) ?? true
        if isFirstRun, isElsewhere || !offers {
            next = onward
            return nil
        }
        // They may have left with iOS's question up, and then this answer is older than what the page heard on coming back.
        if what == "pings", case .value = outcome { return ask("look") }
        return save()
    }

    mutating func takeGo() -> Go? {
        defer { next = nil }
        return next
    }

    // MARK: What it shows

    func page(now: Date) -> Node {
        let shown = isFirstRun ? firstRun : settings
        return Node("Stack", "pooping", ["gap": "medium"], shown + (stuck ? [Node("Alert", "pooping-stuck", ["title": "That didn’t open. Try again.", "tone": "warning"])] : []))
    }

    private var settings: [Node] {
        let top = [button("back", "Back", "plain"), heading("title", "pooping?", level: 1)]
        if isElsewhere {
            return top + [card("elsewhere", "Only on iPhone", [
                words("elsewhere-how", "There, Apple’s Shortcuts can tell Poopalz that you opened an app you scroll on the loo, without saying which. Then a small “pooping?” drops down."),
                words("elsewhere-why", "Here, Poopalz can’t do that without seeing which apps you use, so it doesn’t ask."),
            ])]
        }
        // Until the app has said how pings are, this may not be the place for it.
        guard let dropDown else { return top }
        let example = card("example", "A nudge while you scroll", [
            words("example-how", "Open an app you scroll on the loo and a small “pooping?” drops down. Tap it and you’re on the wheel. After the first time, it asks in different ways."),
            words("example-when", "It asks around when you usually go, and never just after you’ve been. If you don’t answer for a while, it asks less. Poopalz doesn’t know which app you opened."),
        ] + (dropDown == .shows ? [button("pooping-try", "Try it now", "soft")] : []))
        guard dropDown == .shows else { return top + [example, pings(dropDown)] }
        return top + [example] + (hasReadyMade ? [add("1. Add the shortcut", inFull: true), runIt("2. Let it run", "soft"), automation] : [byHand])
    }

    private var firstRun: [Node] {
        let works = run == .worked, ran = beenToShortcuts || run != nil
        let title: String, cards: [Node]
        switch dropDown {
        case .shows where works:
            title = "It runs! Is Automation on?"
            cards = [words("result", "It only asks by itself while Automation is on."), automation]
        case .shows where ran:
            title = "Now let it run"
            cards = [runIt("See it work", "solid"), again]
        default:
            title = "One last thing: “pooping?”"
            let what = words("what", "Open an app you scroll on the loo and a small “pooping?” drops down. Tap it to log one. It never asks just after you’ve been.")
            cards = [what] + (dropDown.map { [$0 == .shows ? add("Set it up", inFull: false) : pings($0)] } ?? [])
        }
        let way = dropDown == .shows && works
            ? [button("pooping-done", "It’s on, let’s go", "solid", size: "lg")]
            : [button("pooping-not-now", "Not now", "plain"), words("later", "It’s in Me, under Settings, for later.")]
        let pal = Node("App.Pal", "pooping-pal", ["pose": dropDown == .shows && ran ? "cheer" : "point", "size": "sm", "givesWay": true])
        return [pal, heading("title", title, level: 1)] + cards + way
    }

    // MARK: Its cards

    private func pings(_ dropDown: PingsDropDown) -> Node {
        let (title, why, label): (String, String, String) = switch dropDown {
        case .noBanners: ("First, turn on Banners", "Your iPhone keeps Poopalz’s pings out of sight, so “pooping?” can’t drop down. In Settings, tick “Banners”.", "Open Settings")
        case .inSummary: ("First, let it come straight away", "Your iPhone saves Poopalz’s pings for a summary, so “pooping?” would come too late. In Settings, pick “Immediate Delivery”.", "Open Settings")
        case .shows, .neverAsked, .off: ("First, turn on pings", "It’s a ping from your own phone, so pings have to be on.", "Turn on pings")
        }
        return card("pings", title, [words("pings-why", why), button("pooping-pings", .text(label), "solid")])
    }

    /// The ones in the ready-made shortcut (`shortcut/make.py`).
    private static let apps = "Instagram, TikTok, YouTube, Reddit, X, Facebook, Snapchat and Threads"

    private func add(_ title: String, inFull: Bool) -> Node {
        card("add", title, [
            words("add-where", "Poopalz opens Apple’s Shortcuts app. There:"),
            steps("add-steps", "Tap “Set Up Shortcut”.", "Turn on “Automation”. It’s off until you do, and nothing happens without it.", "Tap “Add Shortcut”, then come back here."),
            button("pooping-add", "Add it in Shortcuts", "solid"),
        ] + (inFull ? [
            words("add-gallery", "If it says “Can’t connect to the Gallery”, tap the small arrow under that, or come back and add it again."),
            words("add-apps", "It comes with \(Self.apps). You can change them in Shortcuts."),
        ] : [words("add-apps", "It works with Instagram, TikTok and six more. Poopalz can’t see which one you opened.")]))
    }

    /// For somebody who came back from Shortcuts without it. Apple's sheet can come up empty, and then nothing was added.
    private var again: Node {
        card("again", "Didn’t get that far?", [
            words("again-why", "If Shortcuts said “Can’t connect to the Gallery”, add it again."),
            button("pooping-again", "Add it again", "soft"),
        ])
    }

    /// Runs the shortcut, so iOS asks its question now and not over Instagram.
    private func runIt(_ title: String, _ variant: Prop) -> Node {
        let result: Node? = switch run {
        case .worked: said("It runs!", "It only asks by itself while Automation is on.", "success")
        case .quiet: said("The shortcut ran, but “pooping?” didn’t show.", "Run it once more.", "warning")
        case .failed: said("That didn’t run.", "If “pooping?” is in Shortcuts, just run it again. If it isn’t, add it again.", "warning")
        case nil: nil
        }
        let why = words("run-why", "Your iPhone asks once whether the shortcut may use Poopalz. Tap “Allow” and “pooping?” shows.")
        return card("run", title, (run == .worked ? [] : [why]) + (result.map { [$0] } ?? []) + [button("pooping-run", "Run it once", variant)])
    }

    private func said(_ title: Prop, _ text: Prop, _ tone: Prop) -> Node { Node("Alert", "pooping-result", ["title": title, "text": text, "tone": tone]) }

    /// Once it runs, only its automation can be off, and Poopalz can't see that. Adding it again doesn't turn it on: Shortcuts asks
    /// whether to replace the one that's there.
    private var automation: Node {
        card("automation", "How to check", [
            words("automation-how", "In Shortcuts, go back to “Library” and tap “Automation”. If the switch is off, turn it on."),
            button("pooping-open", "Open Shortcuts", "soft"),
        ])
    }

    /// Before iOS 27, which has no ready-made one.
    private var byHand: Node {
        card("by-hand", "Set it up in Shortcuts", [
            words("by-hand-where", "It takes a minute in Apple’s Shortcuts app:"),
            steps("by-hand-steps", "Tap “Automation”, then “+”.", "Pick “App”, then tap “Choose”. Tick the apps you scroll, such as \(Self.apps).",
                  "Keep “Is Opened” ticked, pick “Run Immediately” and tap “Next”.", "Search for “Poopalz” and tap “Ask If I’m Pooping”."),
            button("pooping-open", "Open Shortcuts", "solid"),
        ])
    }

    private func card(_ id: String, _ title: String, _ parts: [Node]) -> Node {
        Node("Card", "pooping-\(id)-card", [:], [Node("Stack", "pooping-\(id)-parts", ["gap": "medium"], [heading("\(id)-title", title, level: 3)] + parts)])
    }

    private func heading(_ id: String, _ text: String, level: Int) -> Node { Node("Heading", "pooping-\(id)", ["text": .text(text), "level": .number(level)]) }
    private func words(_ id: String, _ text: String) -> Node { Node("Text", "pooping-\(id)", ["text": .text(text), "tone": "muted"]) }
    private func steps(_ id: String, _ items: String...) -> Node { Node("List", "pooping-\(id)", ["items": .list(items), "ordered": true]) }
    private func button(_ id: String, _ label: Prop, _ variant: Prop, size: Prop = "md") -> Node {
        Node("Screen.Button", id, ["label": label, "variant": variant, "size": size])
    }
}
