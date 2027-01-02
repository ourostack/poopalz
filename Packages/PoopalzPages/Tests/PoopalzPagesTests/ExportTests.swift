import Foundation
import PoopalzRules
import Testing
@testable import PoopalzPages

@Suite struct ExportTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func theSpreadsheetReadsTheClockAsItWasThen() throws {
        var page = Export(given: try given(entries(2)), now: now)
        let times = press(&page, "export-csv")
        #expect(asks(times)?["do"] == "times")
        #expect(asks(times)?["at"]?.list == [.number(1_780_000_000_000), .number(1_780_090_000_123), .number(1_800_000_000_000)])
        #expect(busy(page) == ["export-csv"])
        // The clocks changed between them.
        let csv = answer(&page, times, minutes: [-420, -480, 0])
        #expect(asks(csv)?["name"] == "Poopalz gut log.csv")
        #expect(asks(csv)?["text"] == .text("\(LogExport.header)\n2026-05-28,13:26,Good ol',4,middle,,\n2026-05-29,13:26,Good ol',4,middle,,\n"))
        #expect(page.answer(csv?.id ?? "", .value(.nothing, bytes: []), now: now) == nil)
        #expect(busy(page).isEmpty && !texts(page).contains("That didn’t work. Try again."))
    }

    @Test func theReportHasTheNewestFirst() throws {
        var page = Export(given: try given(entries(2), name: "Sam"), now: now)
        let pdf = answer(&page, press(&page, "export-pdf"), words: ["May 28, 2026 at 1:26\u{202F}PM", "May 29", "Jan 15"])
        let pages = asks(pdf)?["pages"]?.list ?? [], lines = pages.first?.list?.compactMap { $0["text"]?.text } ?? []
        #expect(pages.count == 1)
        #expect(lines == ["Poopalz gut log", "Sam · 2 drops · exported Jan 15", "Self-reported, for talking with a doctor. Not a diagnosis.",
                          "When", "Kind", "Bristol", "Form", "Noticed", "Ate",
                          "May 29", "Good ol'", "4", "Middle", "–", "–", "May 28, 2026 at 1:26 PM", "Good ol'", "4", "Middle", "–", "–"])
    }

    @Test func aFileThatDidntWorkCanBeTriedAgain() {
        for failsAtTimes in [true, false] {
            var page = Export(given: .nothing, now: now)
            var job = press(&page, "export-pdf")
            if !failsAtTimes { job = answer(&page, job, words: Array(repeating: "then", count: 8)) }
            _ = page.answer(job?.id ?? "", .failed("refused"), now: now)
            #expect(texts(page).contains("That didn’t work. Try again."))
            #expect(press(&page, "export-pdf") != nil)
            #expect(!texts(page).contains("That didn’t work. Try again."))
        }
    }

    @Test func closingTheShareSheetIsntAProblem() {
        var page = Export(given: .nothing, now: now)
        _ = page.answer(press(&page, "export-pdf")?.id ?? "", .failed("cancelled"), now: now)
        #expect(busy(page).isEmpty && !texts(page).contains("That didn’t work. Try again."))
    }

    @Test func timesThatDontFitTheLogMakeNoFile() {
        var page = Export(given: .nothing, now: now)
        #expect(answer(&page, press(&page, "export-csv"), minutes: [0]) == nil)
        #expect(texts(page).contains("That didn’t work. Try again."))
    }

    @Test func onlyOneIsMadeAtATime() {
        var page = Export(given: .nothing, now: now)
        #expect(press(&page, "export-pdf") != nil && press(&page, "export-csv") == nil)
    }

    @Test func aLogItCantReadIsNeverAMadeUpOne() {
        var page = Export(given: .fields(["log": .fields(["entries": "what?"])]), now: now)
        #expect(texts(page).contains("Your log can’t be read right now."))
        #expect(press(&page, "export-pdf") == nil)
    }

    @Test func oneDropIsOneDrop() throws {
        #expect(texts(Export(given: try given(entries(1)), now: now)).contains { $0.hasPrefix("1 drop, with") })
    }

    // MARK: The log of whoever is signed in

    @Test func aSignedInPersonExportsTheirOwn() throws {
        let theirs = entries(2)
        var page = Export(given: try given(entries(5), name: "Nobody"), now: now), phone = FakePhone("sam", theirs)
        show(&page, &phone)
        #expect(texts(page).contains { $0.hasPrefix("2 drops, with") })
        let pdf = answer(&page, press(&page, "export-pdf"), words: ["a", "b", "now"])
        let lines = asks(pdf)?["pages"]?.list?.first?.list?.compactMap { $0["text"]?.text } ?? []
        #expect(lines.contains("Made-up · 2 drops · exported now"))
        #expect(phone.log() == theirs)
    }

    @Test func aLogThatIsLockedOrNotReadYetIsNeverAMadeUpOne() {
        var page = Export(given: .nothing, now: now), phone = FakePhone("sam", entries(2))
        let first = page.hear(Event(id: "export", name: "shown"), now: now)
        #expect(!texts(page).contains { $0.contains("drops") || $0.contains("can’t be read") } && press(&page, "export-pdf") == nil)
        phone.refuses["gut-log.json"] = "locked"
        serve(first, &page, &phone)
        #expect(texts(page).contains("Your log can’t be read right now.") && press(&page, "export-pdf") == nil)
        // They come back to the app once the phone is unlocked.
        phone.refuses = [:]
        show(&page, &phone)
        #expect(texts(page).contains { $0.hasPrefix("2 drops, with") })
    }

    @Test func anEmptyLogHasNothingToShare() {
        var page = Export(given: .nothing, now: now), phone = FakePhone("sam")
        show(&page, &phone)
        #expect(texts(page).contains("Nothing logged yet") && !page.page(now: now).children.contains { $0.id == "export-pdf" })
        #expect(press(&page, "export-pdf") == nil)
    }

    @Test func aPooAddedMeanwhileDoesntSpoilTheFile() {
        var page = Export(given: .nothing, now: now), phone = FakePhone("sam", entries(2))
        show(&page, &phone)
        let times = press(&page, "export-csv")
        phone.files["gut-log.json"] = FakePhone.saved(entries(3))
        show(&page, &phone)
        #expect(asks(answer(&page, times, minutes: [0, 0, 0]))?["do"] == "csv")
        #expect(texts(page).contains { $0.hasPrefix("3 drops, with") })
    }

    @Test(arguments: ["robin", nil]) func aFileStopsWhenSomebodyElseIsHere(now who: String?) {
        var page = Export(given: .nothing, now: now), phone = FakePhone("sam", entries(2))
        show(&page, &phone)
        let times = press(&page, "export-csv")
        phone.settings["poopalz.account"] = nil
        if let who { phone.signIn(who) }
        show(&page, &phone)
        #expect(answer(&page, times, minutes: [0, 0, 0]) == nil)
        #expect(busy(page).isEmpty && !texts(page).contains("That didn’t work. Try again."))
    }

    // MARK: The report

    @Test func everyRowStaysWholeAndOnThePage() {
        var log = entries(200)
        for (index, id) in log.entries.map(\.id).enumerated() {
            log.edit(id, now: now) { $0.ateNote = Array(repeating: "toast", count: index % 9).joined(separator: " "); $0.notices = index % 3 == 0 ? [.strained, .bloating, .unfinished] : [] }
        }
        let report = Report(log: log, name: "Me", when: log.entries.indices.map { "no. \($0)" }, made: "now")
        #expect(report.pages.count > 3)
        #expect(report.pages.allSatisfy { $0.allSatisfy { $0.y < 792 - 35 && $0.x + $0.width <= 612 - 32 && Report.measured($0.text) <= $0.width || $0.size > 10 } })
        #expect(report.pages.allSatisfy { page in ["When", "Kind", "Bristol", "Form", "Noticed", "Ate"].allSatisfy { title in page.contains { $0.text == title && $0.isBold } } })
        #expect(report.pages.flatMap { $0 }.map(\.text).filter { $0.hasPrefix("no. ") } == (0..<200).reversed().map { "no. \($0)" })
        // A page starts with a row's first line, so its time is there.
        #expect(report.pages.allSatisfy { page in page.first { !$0.isBold && $0.y > 60 && $0.x == 40 }.map { $0.text.hasPrefix("no. ") || $0.text.hasPrefix("Me ") } ?? false })
    }

    @Test func noWordsAreLostHoweverLongARowIs() {
        var log = entries(1)
        let words = (0..<900).map { "w\($0)" }
        log.edit(log.entries[0].id, now: now) { $0.ateNote = words.joined(separator: " ") }
        let lines = Report(log: log, name: "Me", when: ["then"], made: "now").pages.flatMap { $0 }
        #expect(lines.filter { $0.x == 455 && !$0.isBold }.flatMap { $0.text.split(separator: " ").map(String.init) } == words)
    }

    @Test func aWordWiderThanItsColumnIsBroken() {
        let lines = Report.wrapped("a \(String(repeating: "m", count: 40)) b\nc", width: 100)
        #expect(lines.joined().filter { $0 == "m" }.count == 40 && lines.last == "c")
        #expect(lines.allSatisfy { Report.measured($0) <= 100 })
    }

    // MARK: What the tests do

    private func entries(_ count: Int) -> GutLog {
        GutLog(entries: (0..<count).map { GutLogEntry(type: .goodOl, at: Date(timeIntervalSince1970: 1_780_000_000 + Double($0) * 90_000.123), bristol: .four) })
    }

    private func given(_ log: GutLog, name: String = "Me") throws -> Value {
        .fields(["name": .text(name), "log": try JSONDecoder().decode(Value.self, from: JSONEncoder.poopalz.encode(log))])
    }

    private func show(_ page: inout Export, _ phone: inout FakePhone) { serve(page.hear(Event(id: "export", name: "shown"), now: now), &page, &phone) }

    private func serve(_ job: Job?, _ page: inout Export, _ phone: inout FakePhone) {
        var next = job
        while let job = next, let said = phone.answer(job) { next = page.answer(job.id, said, now: now) }
    }

    private func press(_ page: inout Export, _ id: String) -> Job? { page.hear(Event(id: id, name: "press"), now: now) }

    private func asks(_ job: Job?) -> Value? { if case .ask("App.Export", let input, _)? = job?.work { input } else { nil } }

    private func answer(_ page: inout Export, _ job: Job?, minutes: [Double]? = nil, words: [String]? = nil) -> Job? {
        let count = minutes?.count ?? words?.count ?? 0
        return page.answer(job?.id ?? "", .value(.fields(["minutes": .list((minutes ?? Array(repeating: 0, count: count)).map { .number($0) }), "words": .list((words ?? Array(repeating: "then", count: count)).map { .text($0) })]), bytes: []), now: now)
    }

    private func texts(_ page: Export) -> [String] { page.page(now: now).children.flatMap { $0.props.filter { ["text", "title"].contains($0.key) }.values }.compactMap { if case .text(let text) = $0 { text } else { nil } } }
    private func busy(_ page: Export) -> [String] { page.page(now: now).children.filter { $0.props["busy"] == .flag(true) }.map(\.id) }
}
