#if canImport(FoundationEssentials)
import FoundationEssentials
#else
import Foundation
#endif
import PoopalzRules

/// Export: your private log as a report or a spreadsheet, for your doctor. Made on the device, and it goes only where you send it.
///
/// The app does what only a device can, as a job called `App.Export`. Its `do` is one of:
/// - `times`: says how the clock read at each of `at`, in milliseconds since 1970. It answers with `minutes`, how far ahead of UTC
///   the clock was, and `words`, the device's own medium date and short time. Shared code has no time zones on every platform.
/// - `csv`: makes a file called `name` that says `text`, and offers to share it.
/// - `pdf`: makes one called `name` from `pages`, each `width` by `height` points and a list of lines to draw (`Report.Line`).
/// - `forget`: deletes the last file made, when the person whose log it holds leaves (`Leaving`).
///
/// `csv` and `pdf` answer once the file is offered. It holds the whole log, so the app deletes it as soon as it can.
///
/// It's a page with a Back until the kits draw `Screen.Sheet`.
struct Export: Page {
    private enum File: String { case pdf, csv }

    /// Whose log it shows, and that log, with nobody signed in. The log is nil when the one this was given can't be read.
    private let madeUpName: String
    private let madeUp: GutLog?
    private var yours = YourLog()
    /// The file it's making, and the log as it was when they asked for it, which the clock's answers are about.
    private var making: (file: File, log: GutLog, name: String, isMadeUp: Bool)?
    private var failed = false
    private var asked = 0

    private var isMadeUp: Bool { yours.state == .nobody }
    /// Nil while there's none to show. Somebody else's log, or a made-up one, would be worse than none.
    private var log: GutLog? { isMadeUp ? madeUp : yours.log }

    /// `name` is whose log it is, and `log` is a made-up log as it would be saved, for when nobody is signed in. Without one it has
    /// its own.
    init(given: Value, now: Date) {
        madeUpName = given["name"]?.text ?? "Me"
        madeUp = given["log"].map { try? JSONDecoder.poopalz.decode(GutLog.self, from: JSONEncoder().encode($0)) } ?? Self.nobodys
    }

    static func drops(_ count: Int) -> String { count == 1 ? "1 drop" : "\(count) drops" }

    // MARK: What happens

    mutating func hear(_ event: Event, now: Date) -> Job? {
        if event.name == "shown" { return yours.shown() }
        guard event.name == "press", making == nil, let log, log.count > 0 else { return nil }
        let file: File
        switch event.id {
        case "export-pdf": file = .pdf
        case "export-csv": file = .csv
        default: return nil
        }
        making = (file, log, isMadeUp ? madeUpName : yours.name ?? "Me", isMadeUp)
        failed = false
        return ask("times", ["at": .list((log.entries.map(\.at) + [now]).map { .number(($0.timeIntervalSince1970 * 1000).rounded()) })])
    }

    private mutating func ask(_ what: String, _ input: [String: Value]) -> Job {
        asked += 1
        return Job(id: "\(asked) \(what)", work: .ask(kind: "App.Export", input: .fields(input.merging(["do": .text(what)]) { $1 })))
    }

    mutating func answer(_ id: String, _ outcome: Outcome, now: Date) -> Job? {
        if YourLog.isMine(id) {
            let next = yours.answer(id, outcome)
            // Somebody else signed in, or they signed out, while it was being made. It isn't theirs to share.
            if let making, log == nil || making.isMadeUp != isMadeUp { self.making = nil }
            return next
        }
        guard let (file, log, name, _) = making, id.hasPrefix("\(asked) ") else { return nil }
        switch outcome {
        case .value(let said, _):
            guard id.hasSuffix(" times") else { break }
            let words = (said["words"]?.list ?? []).compactMap(\.text), minutes = (said["minutes"]?.list ?? []).compactMap(\.number)
            guard words.count == log.count + 1, minutes.count == words.count else {
                failed = true
                break
            }
            return ask(file.rawValue, file == .csv ? csv(log, minutes) : pdf(log, name, words))
        // They closed the share sheet, or the app.
        case .failed("cancelled"): break
        case .failed: failed = true
        case .bytes, .response: break
        }
        making = nil
        return nil
    }

    private func csv(_ log: GutLog, _ minutes: [Double]) -> [String: Value] {
        let ahead = Dictionary(zip(log.entries.map(\.id), minutes), uniquingKeysWith: { first, _ in first })
        return ["name": "Poopalz gut log.csv", "text": .text(LogExport.csv(log) { Int((ahead[$0.id] ?? 0) * 60) })]
    }

    private func pdf(_ log: GutLog, _ name: String, _ words: [String]) -> [String: Value] {
        // Some systems put a narrow space before AM and PM, which not every font has.
        let words = words.map { $0.replacing("\u{202F}", with: " ") }
        let report = Report(log: log, name: name, when: words, made: words.last ?? "")
        return ["name": "Poopalz gut log.pdf", "width": .number(Report.size.width), "height": .number(Report.size.height), "pages": .list(report.pages.map { .list($0.map(\.value)) })]
    }

    // MARK: What it shows

    func page(now: Date) -> Node {
        Node("Stack", "export", ["gap": "medium"], [
            button("back", "Back", "plain"),
            Node("Heading", "export-title", ["text": "For your doctor", "level": 1]),
        ] + (log.map(offer) ?? (yours.state == .reading ? [] : [Node("Alert", "export-unread", ["title": "Your log can’t be read right now.", "text": "Go back and try again.", "tone": "warning"])])))
    }

    private func offer(_ log: GutLog) -> [Node] {
        guard log.count > 0 else {
            return [
                Node("Heading", "export-empty-title", ["text": "Nothing logged yet", "level": 2]),
                Node("Text", "export-empty-words", ["text": "Drop your first one and your log starts here.", "tone": "muted"]),
            ]
        }
        return [
            Node("Text", "export-what", ["text": "\(Self.drops(log.count)), with any Bristol types and things you noticed. Made on this device; you choose where it goes.", "tone": "muted"]),
            button("export-pdf", "Share PDF", "solid", file: .pdf),
            button("export-csv", "Share spreadsheet (CSV)", "soft", file: .csv),
        ] + (failed ? [Node("Alert", "export-failed", ["title": "That didn’t work. Try again.", "tone": "warning"])] : [])
    }

    private func button(_ id: String, _ label: Prop, _ variant: Prop, file: File? = nil) -> Node {
        Node("Screen.Button", id, ["label": label, "variant": variant, "busy": .flag(file != nil && file == making?.file), "disabled": .flag(file != nil && making != nil && file != making?.file)])
    }

    /// Nobody's.
    private static let nobodys: GutLog = {
        func entry(_ day: Int, _ type: PooType, _ bristol: BristolType? = nil, _ notices: Set<GutNotice> = [], _ ate: Set<Food>? = nil) -> GutLogEntry {
            GutLogEntry(type: type, at: Date(timeIntervalSince1970: 1_798_000_000 - Double(day) * 90_000), bristol: bristol, notices: notices, ate: ate)
        }
        return GutLog(entries: [
            entry(0, .goodOl, .four), entry(1, .spicy, .six, [.rushed, .cramps], [.spicy, .beans]), entry(2, .baby, .two, [.strained]),
            entry(3, .perfect, .four, [], []), entry(4, .coffee, .five, [.rushed], [.coffee]), entry(5, .giant), entry(6, .brick, .one, [.strained, .unfinished, .bloating]),
        ])
    }()
}

private extension Report.Line {
    var value: Value {
        .fields(["text": .text(text), "x": .number(x), "y": .number(y), "size": .number(size), "bold": .flag(isBold), "color": .text(color), "width": .number(width)])
    }
}
