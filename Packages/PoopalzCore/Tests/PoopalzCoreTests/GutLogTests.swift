import CryptoKit
import Foundation
import Testing
@testable import PoopalzCore

@Suite struct TheLog {
    @Test func entriesStaySortedOldestFirst() {
        var log = GutLog()
        log.add(GutLogEntry(type: .goodOl, at: Clock.daysAgo(1)))
        log.add(GutLogEntry(type: .baby, at: Clock.daysAgo(3)))
        log.add(GutLogEntry(type: .watery, at: Clock.daysAgo(2)))
        #expect(log.entries.map(\.type) == [.baby, .watery, .goodOl])
        #expect(log.count == 3)
    }

    @Test func updateChangesOneEntry() {
        var log = GutLog()
        let entry = GutLogEntry(type: .goodOl, at: Clock.now)
        log.add(entry)
        log.edit(entry.id) { $0.bristol = .four; $0.notices = [.pain] }
        #expect(log.entries[0].bristol == .four)
        #expect(log.entries[0].notices == [.pain])
    }

    @Test func noDropsNoStreak() {
        #expect(GutLog().streak(asOf: Clock.now, calendar: Clock.calendar) == 0)
    }

    @Test func aStreakCountsDaysInARow() {
        let log = log([(0, .goodOl, nil, []), (0.1, .goodOl, nil, []), (1, .baby, nil, []), (2, .coffee, nil, []), (4, .beer, nil, [])])
        #expect(log.streak(asOf: Clock.now, calendar: Clock.calendar) == 3)
    }

    @Test func aStreakSurvivesUntilTodaysDrop() {
        let log = log([(1, .goodOl, nil, []), (2, .goodOl, nil, [])])
        #expect(log.streak(asOf: Clock.now, calendar: Clock.calendar) == 2)
    }

    @Test func twoDaysOffBreaksIt() {
        let log = log([(2, .goodOl, nil, []), (3, .goodOl, nil, [])])
        #expect(log.streak(asOf: Clock.now, calendar: Clock.calendar) == 0)
    }

    @Test func formMixCountsBands() {
        let mix = FormMix([GutLogEntry(type: .baby, at: .now), GutLogEntry(type: .goodOl, at: .now),
                           GutLogEntry(type: .goodOl, at: .now), GutLogEntry(type: .stanky, at: .now)])
        #expect(mix == FormMix(hard: 1, middle: 2, loose: 0))
        #expect(mix.leading == .middle)
        #expect(mix.share(.hard) == 1.0 / 3.0)
        #expect(FormMix(hard: 1, middle: 1).leading == nil)
    }

    /// A saved log replaces the file, so the mark that keeps it out of iCloud Backup has to hold on the folder.
    @Test func theLogsFolderStaysOutOfBackupsAfterASave() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let file = GutLogFile(url: GutLogFile.outOfBackup(folder).appendingPathComponent("log.json"))
        try file.save(log([(0, .goodOl, nil, [])]))
        try file.save(log([(0, .giant, nil, [])]))
        #expect(try URL(fileURLWithPath: folder.path).resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    }

    @Test func theFileRoundTrips() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("log.json")
        let file = GutLogFile(url: url)
        #expect(try file.load() == GutLog())
        let original = log([(1, .giant, .two, [.blood, .pain]), (0, .goodOl, nil, [])])
        try file.save(original)
        #expect(try file.load() == original)
        try file.delete()
        #expect(try file.load() == GutLog())
    }
}

@Suite struct TheGutReport {
    /// `spot` was left out of the saved log without a word (#318). A new property fails here until it has a value below
    /// and comes back after saving.
    @Test func everythingInTheLogIsSaved() throws {
        var entry = GutLogEntry(type: .baby, at: Clock.now, bristol: .four, notices: [.bloating, .strained], dropID: "d-1", ate: [.spicy])
        (entry.editedAt, entry.movedAt) = (Clock.now, Clock.now)
        entry.badges = ["elbowThigh"]
        entry.ateNote = "vindaloo"
        entry.earlierDrops = ["d-0"]
        entry.spot = [51.51, -0.13]
        entry.shown = ["pal-1"]
        entry.shownAt = Clock.now
        var log = GutLog(entries: [GutLogEntry(type: .baby, at: Clock.daysAgo(9))])
        log.removeAll(now: Clock.daysAgo(8))
        let oops = GutLogEntry(type: .baby, at: Clock.daysAgo(8), dropID: "d-9")
        log.add(oops)
        log.remove(oops.id, now: Clock.daysAgo(8))
        log.forgetSpots(now: Clock.daysAgo(7))
        log.setBowl(["pal-1"], now: Clock.now)
        log.add(entry)

        let file = GutLogFile(url: FileManager.default.temporaryDirectory.appending(path: "\(UUID()).json"))
        defer { try? FileManager.default.removeItem(at: file.url) }
        try file.save(log)
        let key = SymmetricKey(size: .bits256)
        for back in [try file.load(), try LogSeal.open(LogSeal.lock(log, key: key, accountID: "a"), key: key, accountID: "a")] {
            expectAllSaved(log, back, blank: GutLog())
            expectAllSaved(entry, try #require(back.entries.first), blank: GutLogEntry(type: .pizza, at: Clock.daysAgo(1)))
        }
    }

    private func expectAllSaved<T>(_ filled: T, _ back: T, blank: T) {
        func same<Value: Equatable>(_ a: Value, _ b: Any) -> Bool { a == b as? Value }
        for ((mine, saved), empty) in zip(zip(Mirror(reflecting: filled).children, Mirror(reflecting: back).children), Mirror(reflecting: blank).children) {
            let name = "\(T.self).\(mine.label ?? "?")"
            guard let value = mine.value as? any Equatable, !same(value, empty.value) else {
                Issue.record("\(name) needs a value in this test")
                continue
            }
            if !same(value, saved.value) { Issue.record("\(name) isn't saved") }
        }
    }

    @Test func aNewLogHasNoBaseline() {
        let report = GutReport(log: log([(1, .goodOl, nil, []), (2, .perfect, nil, [])]), asOf: Clock.now)
        #expect(report.weekCount == 2)
        #expect(report.baselinePerWeek == nil)
        #expect(report.lines == ["2 drops this week. Keep logging and we'll learn your usual.", "Mostly in the comfy middle."])
    }

    @Test func aUsualWeek() {
        // One a day for over five weeks, all middle.
        let entries = (0..<36).map { (Double($0) + 0.5, PooType.goodOl, BristolType?.none, Set<GutNotice>()) }
        let report = GutReport(log: log(entries), asOf: Clock.now)
        #expect(report.weekCount == 7)
        #expect(report.baselinePerWeek == 7)
        #expect(report.lines.first == "7 drops this week, about your usual.")
    }

    @Test func aShiftInFormIsSaidPlainly() {
        var entries = (7..<35).map { (Double($0) + 0.5, PooType.goodOl, BristolType?.none, Set<GutNotice>()) }
        entries += (0..<5).map { (Double($0) + 0.5, PooType.watery, BristolType?.none, Set<GutNotice>()) }
        let report = GutReport(log: log(entries), asOf: Clock.now)
        #expect(report.lines.last == "Mostly on the loose side this week, where you're usually in the comfy middle.")
    }

    @Test func aQuietWeekIsFewer() {
        let entries = (7..<35).map { (Double($0) + 0.5, PooType.goodOl, BristolType?.none, Set<GutNotice>()) } + [(1, PooType.goodOl, nil, [])]
        let report = GutReport(log: log(entries), asOf: Clock.now)
        #expect(report.lines.first == "1 drop this week, fewer than your usual 7.")
    }

    @Test func neverAScore() {
        let report = GutReport(log: log([(1, .watery, .seven, [.blood])]), asOf: Clock.now)
        for line in report.lines {
            #expect(!line.contains("%"))
            #expect(!line.lowercased().contains("score"))
        }
    }
}

@Suite struct RedFlags {
    @Test func aCleanLogHasNone() {
        let entries = (0..<20).map { (Double($0), PooType.goodOl, BristolType?.none, Set<GutNotice>()) }
        #expect(RedFlag.check(log(entries), asOf: Clock.now, calendar: Clock.calendar).isEmpty)
    }

    @Test func bloodBlackAndPaleAreFlagged() {
        let flags = RedFlag.check(log([(2, .goodOl, .four, [.blood, .pain]), (3, .goodOl, nil, [.black]), (4, .goodOl, nil, [.pale])]),
                                  asOf: Clock.now, calendar: Clock.calendar)
        #expect(flags == [.noticed(.blood), .noticed(.black), .noticed(.pale)])
    }

    @Test func painAloneIsNotAFlag() {
        #expect(RedFlag.check(log([(1, .spicy, nil, [.pain])]), asOf: Clock.now, calendar: Clock.calendar).isEmpty)
    }

    @Test func oldNoticesAge() {
        #expect(RedFlag.check(log([(31, .goodOl, nil, [.blood])]), asOf: Clock.now, calendar: Clock.calendar).isEmpty)
    }

    @Test func aPersistentChangeFromYourBaseline() {
        var entries = (7..<30).map { (Double($0) + 0.5, PooType.goodOl, BristolType?.none, Set<GutNotice>()) }
        entries += [(0.5, .watery, nil, []), (1.5, .watery, nil, []), (2.5, .goodOl, .six, []), (3.5, .watery, nil, [])]
        let flags = RedFlag.check(log(entries), asOf: Clock.now, calendar: Clock.calendar)
        #expect(flags == [.persistentChange(.loose)])
        #expect(flags[0].words.contains("more than a few days"))
    }

    @Test func oneOddDayIsNotPersistent() {
        var entries = (7..<30).map { (Double($0) + 0.5, PooType.goodOl, BristolType?.none, Set<GutNotice>()) }
        entries += [(0.5, .watery, nil, []), (0.6, .watery, nil, []), (0.7, .watery, nil, [])]
        #expect(RedFlag.check(log(entries), asOf: Clock.now, calendar: Clock.calendar).isEmpty)
    }

    @Test func noBaselineNoChange() {
        let entries: [(Double, PooType, BristolType?, Set<GutNotice>)] = [(0.5, .baby, nil, []), (1.5, .baby, nil, []), (2.5, .baby, nil, [])]
        #expect(RedFlag.check(log(entries), asOf: Clock.now, calendar: Clock.calendar).isEmpty)
    }

    @Test func yourUsualIsNotAChange() {
        // Someone who is usually on the hard side isn't flagged for being on the hard side.
        let entries = (0..<30).map { (Double($0) + 0.5, PooType.baby, BristolType?.none, Set<GutNotice>()) }
        #expect(RedFlag.check(log(entries), asOf: Clock.now, calendar: Clock.calendar).isEmpty)
    }
}

@Suite struct DeletingOne {
    @Test func itStaysDeletedOnEveryPhoneAndTheRestStay() {
        let fast = Clock.now.addingTimeInterval(3600)
        var here = GutLog(entries: [GutLogEntry(type: .baby, at: Clock.daysAgo(1)), GutLogEntry(type: .goodOl, at: Clock.now)])
        let (kept, oops) = (here.entries[0].id, here.entries[1].id)
        // Edited by a phone whose clock runs fast.
        here.edit(oops, now: fast) { $0.bristol = .four }
        let there = here
        here.remove(oops, now: Clock.now)
        #expect(here.entries.map(\.id) == [kept])
        #expect(here.streak(asOf: Clock.now) == 1)
        #expect(GutLog.merging(phone: there, server: here).entries.map(\.id) == [kept])
        #expect(GutLog.merging(phone: here, server: there).entries.map(\.id) == [kept])
    }

    @Test func theDropsItWasAreKnownToWhicheverPhoneHearsLast() {
        var here = GutLog(entries: [GutLogEntry(type: .warning, at: Clock.now.addingTimeInterval(-60))])
        let id = here.entries[0].id
        var there = here
        // It went out from there, twice, while it was being deleted here.
        // The answer about the second came after.
        here.remove(id, now: Clock.now)
        there.setDropID("d-1", on: id)
        there.setDropID("d-2", on: id)
        // A late answer about the first doesn't swap them back.
        there.setDropID("d-1", on: id)
        #expect(there.entries[0].dropID == "d-2")
        for merged in [GutLog.merging(phone: there, server: here), GutLog.merging(phone: here, server: there)] {
            #expect(merged.entries.isEmpty)
            #expect(merged.deletedDrops == [id.uuidString: ["d-1", "d-2"]])
        }
        // Emptying the log leaves feeds alone.
        var emptied = there
        emptied.removeAll(now: Clock.now)
        #expect(GutLog.merging(phone: there, server: emptied).deletedDrops == nil)
    }
}

@Suite struct ChangingWhenOneWas {
    @Test func itMovesInTheLogAndOnEveryPhone() {
        var here = GutLog(entries: [GutLogEntry(type: .baby, at: Clock.daysAgo(3)), GutLogEntry(type: .giant, at: Clock.daysAgo(1)), GutLogEntry(type: .goodOl, at: Clock.now)])
        let there = here, ids = here.entries.map(\.id)
        here.move(ids[2], to: Clock.daysAgo(2), now: Clock.now)
        #expect(here.entries.map(\.id) == [ids[0], ids[2], ids[1]])
        #expect(here.entries[1].editedAt == Clock.now)
        for merged in [GutLog.merging(phone: there, server: here), GutLog.merging(phone: here, server: there)] { #expect(merged == here) }
        var pieces = LogMerger(phone: there, server: here)
        while !pieces.step(1) {}
        #expect(pieces.log == here && !pieces.fellBack)
        // The same time again isn't an edit.
        let before = here
        here.move(ids[2], to: Clock.daysAgo(2), now: Clock.now.addingTimeInterval(9))
        #expect(here == before)
    }

    @Test func anEditOnAPhoneThatHasntHeardDoesntUndoIt() {
        let first = GutLog(entries: [GutLogEntry(type: .baby, at: Clock.now), GutLogEntry(type: .giant, at: Clock.daysAgo(1))])
        let id = first.entries[1].id
        var (here, there) = (first, first)
        here.move(id, to: Clock.daysAgo(2), now: Clock.now)
        // Later, and by a phone that still has the old time.
        there.edit(id, now: Clock.now.addingTimeInterval(60)) { $0.ateNote = "porridge" }
        for merged in [GutLog.merging(phone: there, server: here), GutLog.merging(phone: here, server: there)] {
            #expect(merged.entries.first?.id == id)
            #expect(merged.entries.first?.at == Clock.daysAgo(2) && merged.entries.first?.ateNote == "porridge")
        }
        // The later of two changes wins, whichever was edited last.
        there.move(id, to: Clock.daysAgo(3), now: Clock.now.addingTimeInterval(90))
        here.edit(id, now: Clock.now.addingTimeInterval(120)) { $0.bristol = .four }
        #expect(GutLog.merging(phone: here, server: there).entries.first?.at == Clock.daysAgo(3))
    }

    @Test func theDayStreakFollowsTheNewTime() {
        var log = GutLog(entries: [0, 0.1, 2].map { GutLogEntry(type: .baby, at: Clock.daysAgo($0)) })
        #expect(log.streak(asOf: Clock.now, calendar: Clock.calendar) == 1)
        log.move(log.entries[1].id, to: Clock.daysAgo(1), now: Clock.now)
        #expect(log.streak(asOf: Clock.now, calendar: Clock.calendar) == 3)
        // One added at a day it was missing does the same.
        log.add(GutLogEntry(type: .giant, at: Clock.daysAgo(3)))
        #expect(log.streak(asOf: Clock.now, calendar: Clock.calendar) == 4)
        #expect(log.entries.map(\.at) == log.entries.map(\.at).sorted())
    }

    @Test func aForgottenPlaceStaysForgotten() {
        var log = GutLog(entries: [GutLogEntry(type: .baby, at: Clock.daysAgo(2)), GutLogEntry(type: .giant, at: Clock.now)])
        log.forgetSpots(now: Clock.daysAgo(1))
        log.setSpot([51.51, -0.13], on: log.entries[1].id)
        log.move(log.entries[1].id, to: Clock.daysAgo(3), now: Clock.now)
        #expect(!log.hasSpots)
    }
}

@Suite struct Export {
    @Test func csvHasAHeaderAndARowPerDrop() {
        let csv = LogExport.csv(log([(1, .goodOl, .four, [.blood, .pain]), (0, .baby, nil, [])]), timeZone: TimeZone(identifier: "UTC")!)
        let rows = csv.split(separator: "\n").map(String.init)
        #expect(rows == [
            LogExport.header,
            "2026-12-19,18:00,Good ol',4,middle,\"Blood; Pain\",",
            "2026-12-20,18:00,Baby,,hard,,",
        ])
    }

    @Test func whatYouAteGoesAlongAndIsNeverASum() {
        var entry = GutLogEntry(type: .baby, at: Clock.now, ate: [.beans, .spicy])
        entry.ateNote = "=2+2"
        #expect(LogExport.csv(GutLog(entries: [entry])).contains("\"Spicy; Beans; =2+2\""))
        entry.ate = []
        #expect(LogExport.csv(GutLog(entries: [entry])).contains(",'=2+2\n"))
    }

    /// An entry as apps before "Had to strain" read it.
    private struct OldEntry: Codable {
        enum Notice: String, Codable { case blood, black, pale, pain, constipation, diarrhea, bloating, cramps }
        var id: UUID, type: PooType, at: Date, notices: Set<Notice>, editedAt: Date?
    }

    @Test func anOlderAppReadsTheNewQuestionsAndLosesNothing() throws {
        var mine = GutLog(entries: [GutLogEntry(type: .baby, at: Clock.now)])
        let id = mine.entries[0].id
        #expect(try !String(decoding: JSONEncoder.poopalz.encode(mine), as: UTF8.self).contains("noticed"), "nothing said yet")
        mine.edit(id) { $0.notices = [.strained, .rushed, .blood] }
        let bytes = try JSONEncoder.poopalz.encode(mine.entries[0])
        var old = try JSONDecoder.poopalz.decode(OldEntry.self, from: bytes)
        #expect(old.notices == [.blood])
        // They change it on the older phone, which drops what it doesn't know. Merging puts that back.
        old.notices = [.pale]
        old.editedAt = Date.distantFuture
        let theirs = GutLog(entries: [try JSONDecoder.poopalz.decode(GutLogEntry.self, from: JSONEncoder.poopalz.encode(old))])
        #expect(GutLog.merging(phone: mine, server: theirs).entries[0].notices == [.strained, .rushed, .pale])
        // Taken back stays taken back.
        let before = mine
        mine.edit(id) { $0.notices = [] }
        #expect(GutLog.merging(phone: mine, server: before).entries[0].notices == [])
    }

    @Test func aNoticeFromANewerAppIsKept() throws {
        var entry = GutLogEntry(type: .baby, at: Clock.now, notices: [.strained])
        let newer = try String(decoding: JSONEncoder.poopalz.encode(entry), as: UTF8.self).replacingOccurrences(of: "\"strained\"", with: "\"strained\",\"sparkles\"")
        entry = try JSONDecoder.poopalz.decode(GutLogEntry.self, from: Data(newer.utf8))
        #expect(entry.notices == [.strained])
        entry.notices = [.bloating]
        #expect(try String(decoding: JSONEncoder.poopalz.encode(entry), as: UTF8.self).contains("sparkles"))
    }

    @Test func whatIsNotAskedAnyMoreStillShows() {
        let entry = GutLogEntry(type: .baby, at: Clock.now, notices: [.pain, .diarrhea], ate: [.meat, .fizzy])
        #expect(LogExport.csv(GutLog(entries: [entry])).contains("Pain; The runs\",\"Fizzy; Meat"))
        #expect(GutNotice.asked.count == 8 && Food.asked.count == 10)
    }

    @Test func quotesAreEscaped() {
        #expect(LogExport.escape("a\"b") == "\"a\"\"b\"")
        #expect(LogExport.escape("plain") == "plain")
    }
}
