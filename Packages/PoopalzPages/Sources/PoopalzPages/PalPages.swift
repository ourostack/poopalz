#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import PoopalzRules

/// What you can do about one person, opened from My Pals. It goes back saying their `id` and what you chose in `did`.
struct PalMore: Page {
    enum Act: String, CaseIterable { case mute, unmute, remove, block, report }

    private let person: Pal
    /// Somebody who has only asked can be blocked or reported, and nothing else.
    private let isPal: Bool
    /// What it's asking about before doing it.
    private(set) var asking: Act?
    private var go: Go?

    init(given: Value, now: Date) {
        person = Pal(given) ?? MadeUpPals.felix
        isPal = given["isPal"]?.flag ?? true
    }

    private var acts: [Act] { isPal ? [person.muted == true ? .unmute : .mute, .remove, .block, .report] : [.block, .report] }

    mutating func hear(_ event: Event, now: Date) -> Job? {
        guard event.name == "press" else { return nil }
        if event.id == "pal-more-yes", let asking { choose(asking) }
        if event.id == "pal-more-no" { asking = nil }
        if asking == nil, let act = acts.first(where: { "pal-more-\($0)" == event.id }) {
            if act == .mute || act == .unmute { choose(act) } else { asking = act }
        }
        return nil
    }

    private mutating func choose(_ act: Act) { go = .back(said: .fields(["id": .text(person.id), "did": .text(act.rawValue)])) }

    mutating func takeGo() -> Go? {
        defer { go = nil }
        return go
    }

    func page(now: Date) -> Node {
        if let asking {
            let (title, words, yes) = question(asking)
            return PoopalzPages.question("pal-more", title, words, yes: yes, no: "pal-more-no")
        }
        return Node("Stack", "pal-more", ["gap": "medium"], [
            Node("Heading", "pal-more-title", ["text": .text(person.name), "level": 1]),
            person.handle.map { Node("Text", "pal-more-handle", ["text": .text("@\($0)"), "tone": "muted"]) },
        ].compactMap(\.self) + acts.map { act in
            Node("Screen.Button", "pal-more-\(act)", ["label": .text(act.rawValue.capitalized), "@label": .text("\(act.rawValue.capitalized) \(person.name)"),
                                                      "variant": act == .mute || act == .unmute ? "soft" : "outline", "size": "lg"])
        } + [Node("Screen.Button", "back", ["label": "Back", "variant": "plain", "size": "lg"])])
    }

    private func question(_ act: Act) -> (title: String, words: String, yes: String) {
        switch act {
        case .block: ("Block \(person.name)?", "You'll stop being pals, your drops disappear from each other's feeds, and neither of you can add the other again. We won't tell them.", "Block")
        case .report: ("Report \(person.name)?", "We'll look at their name, their handle and what they sent you within a day. You'll be blocked from each other too. We won't tell them it was you.", "Report and block")
        default: ("Remove \(person.name)?", "You'll stop seeing each other's drops. You can add them again with their code.", "Remove")
        }
    }
}

/// Typing in a pal's handle, code or link. It goes back saying who it found, and in `isCode` whether that makes you pals at once.
/// For somebody who is signed in our server adds or asks them first, so what's wrong shows in the field.
struct AddPal: Page {
    private var typed = Typed()
    private var error: String?
    private var focus: String?, say: String?
    private var go: Go?
    private let ownCode: String
    private var mine = YouAndPals()
    /// What our server is asked now, and the handle to try when it isn't a code.
    private var asking: (id: String, otherwise: String?)?
    private var isWaiting = false
    private var asks = 0

    init(given: Value, now: Date) { ownCode = given["code"]?.text ?? MadeUpPals.code }

    mutating func hear(_ event: Event, now: Date) -> Job? {
        switch (event.id, event.name) {
        case ("addpal", "shown"):
            focus = "addpal-who"
            return mine.shown()
        case ("addpal-who", "change"):
            if let text = event.text, let edit = event.edit, typed.take(text, edit) { error = nil }
        case ("addpal-who", "submit"), ("addpal-add", "press"): return add()
        default: break
        }
        return nil
    }

    private mutating func add() -> Job? {
        let words = typed.trimmed
        guard !words.isEmpty, asking == nil else { return nil }
        isWaiting = mine.isReading
        guard !isWaiting else { return nil }
        let handle = Handle.clean(words)
        if !words.hasPrefix("@") {
            guard let code = InviteLink.code(fromInput: words) else { return refuse("That doesn't look like a pal code.") }
            if code == ownCode { return refuse(Self.yourself) }
            // A bare word can be a code or a handle.
            let otherwise = words.contains("/") ? nil : handle
            if mine.who != .nobody { return ask("/v1/pals", ["inviteCode": code], otherwise: otherwise) }
            if let pal = MadeUpPals.byCode[code] { return found(pal, isCode: true) }
            if otherwise == nil { return refuse("No pal has that invite code.") }
        }
        if mine.who != .nobody { return ask(handle: handle) }
        if handle == MadeUpPals.handle { return refuse(Self.yourself) }
        guard let pal = MadeUpPals.everyone.first(where: { $0.handle == handle }) else { return refuse("Nobody has that handle.") }
        return found(pal, isCode: false)
    }

    private mutating func ask(handle: String) -> Job? { ask("/v1/requests", ["handle": handle], otherwise: nil) }

    private mutating func ask(_ path: String, _ body: [String: String], otherwise: String?) -> Job? {
        guard let token = mine.token else { return refuse(Outcome.failed("locked").trouble) }
        asks += 1
        let id = "addpal-\(asks)"
        (asking, error) = ((id, otherwise), nil)
        return Job(id: id, work: .request("POST", path, token: token, body: try? JSONEncoder().encode(body)))
    }

    mutating func answer(_ id: String, _ outcome: Outcome, now: Date) -> Job? {
        if YouAndPals.isMine(id) {
            let next = mine.answer(id, outcome)
            if mine.isSignedOut { go = Leaving.go(.ended) }
            return next ?? (isWaiting && !mine.isReading ? add() : nil)
        }
        guard let asked = asking, asked.id == id else { return nil }
        asking = nil
        if outcome.isSignedOut {
            go = Leaving.go(.ended)
            return nil
        }
        struct Answer: Decodable {
            struct Asked: Decodable { var name, handle: String }
            var pal: Pal?, asked: Asked?
        }
        let answer = outcome.read(Answer.self, by: .poopalz)
        if let pal = answer?.pal { return found(pal, isCode: true) }
        if let person = answer?.asked { return found(Pal(id: "@\(person.handle)", name: person.name, handle: person.handle), isCode: false) }
        if let handle = asked.otherwise, outcome.refusal?.code == "invite_not_found" { return ask(handle: handle) }
        return refuse(outcome.trouble)
    }

    private static let yourself = "You can't be your own pal (we checked)."

    private mutating func refuse(_ words: String) -> Job? {
        (error, say, focus) = (words, words, "addpal-who")
        return nil
    }

    private mutating func found(_ pal: Pal, isCode: Bool) -> Job? {
        go = .back(said: pal.value(["isCode": .flag(isCode)]))
        return nil
    }

    mutating func takeGo() -> Go? {
        defer { go = nil }
        return go
    }

    mutating func takeFocus() -> String? {
        defer { focus = nil }
        return focus
    }

    mutating func takeSay() -> String? {
        defer { say = nil }
        return say
    }

    func page(now: Date) -> Node {
        Node("Stack", "addpal", ["gap": "medium"], [
            Node("Heading", "addpal-title", ["text": "Add a pal", "level": 1]),
            Node("Text", "addpal-words", ["text": "Type their handle, or the code or link they sent you."]),
            Node("Screen.TextField", "addpal-who", typed.props.merging(["label": "Handle, code or link", "placeholder": "@theirhandle"]) { $1 }
                .merging(error.map { ["error": .text($0)] } ?? [:]) { $1 }),
            Node("Screen.Button", "addpal-add", ["label": "Add pal", "size": "lg", "disabled": .flag(typed.trimmed.isEmpty), "busy": .flag(asking != nil || isWaiting)]),
            Node("Screen.Button", "back", ["label": "Never mind", "variant": "plain", "size": "lg"]),
        ])
    }
}

/// Asks before your link stops working. It goes back saying `isNew` once you want another.
struct NewLink: Page {
    private var go: Go?

    init(given: Value, now: Date) {}

    mutating func hear(_ event: Event, now: Date) -> Job? {
        if (event.id, event.name) == ("newlink-yes", "press") { go = .back(said: .fields(["isNew": .flag(true)])) }
        return nil
    }

    mutating func takeGo() -> Go? {
        defer { go = nil }
        return go
    }

    func page(now: Date) -> Node {
        question("newlink", "Get a new link?", "Your old link and code stop working. Your pals stay your pals.", yes: "Get a new link", no: "back")
    }
}

/// A question on a page of its own, until every kit draws a dialog. `no` is the id of the button that says no.
private func question(_ id: String, _ title: String, _ words: String, yes: String, no: String) -> Node {
    Node("Stack", id, ["gap": "medium"], [
        Node("Heading", "\(id)-question", ["text": .text(title), "level": 1]),
        Node("Text", "\(id)-words", ["text": .text(words)]),
        Node("Screen.Button", "\(id)-yes", ["label": .text(yes), "size": "lg"]),
        Node("Screen.Button", no, ["label": "Never mind", "variant": "plain", "size": "lg"]),
    ])
}

extension Pal {
    /// For handing one from page to page.
    func value(_ more: [String: Value] = [:]) -> Value {
        .fields(["id": .text(id), "name": .text(name), "handle": handle.map(Value.text) ?? .nothing, "muted": .flag(muted ?? false)].merging(more) { $1 })
    }

    init?(_ value: Value) {
        guard let id = value["id"]?.text, let name = value["name"]?.text else { return nil }
        self.init(id: id, name: name, handle: value["handle"]?.text)
        muted = value["muted"]?.flag
    }
}

/// Everybody on these pages while nobody is signed in.
enum MadeUpPals {
    static let code = "pal42", handle = "poopcorn"
    static let noa = Pal(id: "noa", name: "Noa", handle: "noaconstrictor"), kim = Pal(id: "kim", name: "Kim", handle: "kimpossible")
    static let felix = Pal(id: "felix", name: "Felix", handle: "felixcited", streak: 4, best: 4)
    static let maya = {
        var maya = Pal(id: "maya", name: "Maya", handle: "mayapapaya", best: 9)
        maya.muted = true
        return maya
    }()
    static let lee = Suggestion(id: "lee", name: "Lee", handle: "leewhiz", via: "Felix")
    /// Not on My Pals until you add them.
    static let zoe = Pal(id: "zoe", name: "Zoe", handle: "zoeology"), gus = Pal(id: "gus", name: "Gus", handle: "gustotal")
    static let everyone = [noa, kim, felix, maya, zoe, gus, Pal(id: lee.id, name: lee.name, handle: lee.handle)]
    static let byCode = ["zoe4you": zoe]
}
