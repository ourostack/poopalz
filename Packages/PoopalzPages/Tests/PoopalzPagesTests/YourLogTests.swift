import Foundation
import PoopalzRules
import Testing
@testable import PoopalzPages

/// A made-up phone that keeps settings and files, and answers the jobs for them.
struct FakePhone {
    var settings: [String: Value] = [:]
    var files: [String: Data] = [:]
    var keys: [String: Data] = [:]
    /// What each setting or file answers instead, such as `locked`. `write gut-log.json` is only for saves.
    var refuses: [String: String] = [:]
    private(set) var asked: [String] = []

    /// Somebody who is signed in, whose own log is the main file.
    init(_ id: String? = nil, _ log: GutLog? = nil) {
        guard let id else { return }
        signIn(id)
        settings["poopalz.logOwner"] = .text(id)
        settings["poopalz.lastHere"] = .text(id)
        if let log { files["gut-log.json"] = Self.saved(log) }
    }

    mutating func signIn(_ id: String) {
        settings["poopalz.account"] = .fields(["$bytes": .text(Data(#"{"id":"\#(id)","name":"Made-up","handle":"\#(id)","inviteCode":"madeup12","signIns":["apple"]}"#.utf8).base64EncodedString())])
    }

    static func saved(_ log: GutLog) -> Data { try! JSONEncoder.poopalz.encode(log) }
    func log(_ file: String = "gut-log.json") -> GutLog? { files[file].flatMap { try? JSONDecoder.poopalz.decode(GutLog.self, from: $0) } }

    /// Nil for a job that isn't for a setting or a file.
    mutating func answer(_ job: Job) -> Outcome? {
        guard case .ask(let kind, let input, let bytes) = job.work, let name = (input["key"] ?? input["path"])?.text else { return nil }
        asked.append("\(kind) \(name)")
        if let why = refuses[name] ?? (kind == "file-write" ? refuses["write \(name)"] : nil) { return .failed(why) }
        switch kind {
        case "setting-read": return settings[name].map { .value($0, bytes: []) } ?? .failed("missing")
        case "setting-write": settings[name] = input["value"]
        case "setting-delete": if settings.removeValue(forKey: name) == nil { return .failed("missing") }
        case "key-read": return keys[name].map { .value(.number(0), bytes: [$0]) } ?? .failed("missing")
        case "file-read": return files[name].map { .value(.number(0), bytes: [$0]) } ?? .failed("missing")
        case "file-write": files[name] = bytes[0]
        case "file-delete": if files.removeValue(forKey: name) == nil { return .failed("missing") }
        default: return nil
        }
        return .value(.nothing, bytes: [])
    }

    mutating func serve(_ job: Job?, _ log: inout YourLog) {
        var next = job
        while let job = next { next = log.answer(job.id, answer(job)!) }
    }
}

@Suite struct YourLogTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func itsTheirsWhereverTheIPhoneAppKeepsIt() {
        let sams = entry(-60), robins = entry(-120)
        var phone = FakePhone("robin", GutLog(entries: [robins])), log = YourLog()
        phone.files["gut-log-sam.json"] = FakePhone.saved(GutLog(entries: [sams]))
        let before = phone.files
        phone.serve(log.shown(), &log)
        #expect(log.state == .open && log.log?.entries == [robins])
        phone.files = before
        phone.signIn("sam")
        phone.serve(log.shown(), &log)
        #expect(log.log?.entries == [sams])
        #expect(phone.files == before && phone.settings["poopalz.logOwner"] == "robin" && phone.settings["poopalz.lastHere"] == "sam")
    }

    @Test func aChangeIsSavedWithWhatAnotherPageSavedMeanwhile() {
        let old = entry(-120), others = entry(-60), new = entry(0)
        var phone = FakePhone("sam", GutLog(entries: [old])), log = YourLog()
        phone.serve(log.shown(), &log)
        #expect(!phone.asked.contains { $0.hasPrefix("file-write") || $0.hasPrefix("setting-write") }, "looking changes nothing")
        phone.files["gut-log.json"] = FakePhone.saved(GutLog(entries: [old, others]))
        let job = log.change { $0.add(new) }
        #expect(log.isUnsaved)
        phone.serve(job, &log)
        #expect(!log.isUnsaved && phone.log()?.entries == [old, others, new] && log.log == phone.log())
        // A restart.
        var again = YourLog()
        phone.serve(again.shown(), &again)
        #expect(again.log == phone.log())
    }

    @Test func theFirstPooOfSomebodyNewIsSaved() {
        var phone = FakePhone(), log = YourLog()
        phone.signIn("sam")
        phone.serve(log.shown(), &log)
        #expect(log.state == .open && log.log == GutLog() && phone.settings["poopalz.logOwner"] == "sam" && phone.settings["poopalz.lastHere"] == "sam")
        phone.serve(log.change { $0.add(entry(0)) }, &log)
        #expect(phone.log()?.entries.count == 1)
    }

    /// What nobody in particular logged is in the main file when nobody owned that yet, or else in the loose one.
    @Test(arguments: [nil, "robin"]) func whatNobodyLoggedGoesToWhoeverSignsIn(owner: String?) {
        let nobodys = entry(-60)
        var phone = FakePhone(), log = YourLog()
        phone.signIn("sam")
        phone.settings["poopalz.lastHere"] = ""
        phone.settings["poopalz.logOwner"] = owner.map(Value.text)
        phone.files[owner == nil ? "gut-log.json" : "loose-gut-log.json"] = FakePhone.saved(GutLog(entries: [nobodys]))
        phone.serve(log.shown(), &log)
        let own = owner == nil ? "gut-log.json" : "gut-log-sam.json"
        #expect(log.log?.entries == [nobodys] && phone.log(own)?.entries == [nobodys] && phone.files.count == 1)
        #expect(phone.settings["poopalz.looseOwner"] == nil)
        if owner != nil {
            let order = ["setting-write poopalz.looseOwner", "file-write gut-log-sam.json", "file-delete loose-gut-log.json", "setting-delete poopalz.looseOwner"]
            #expect(phone.asked.filter(order.contains) == order, "said before it moves, and deleted only once it's saved")
        }
    }

    @Test func anotherPersonsLooseLogIsLeftAlone() {
        var phone = FakePhone("sam", GutLog()), log = YourLog()
        phone.settings["poopalz.looseOwner"] = "robin"
        phone.files["loose-gut-log.json"] = FakePhone.saved(GutLog(entries: [entry(0)]))
        phone.serve(log.shown(), &log)
        #expect(log.log == GutLog() && phone.files["loose-gut-log.json"] != nil && phone.settings["poopalz.looseOwner"] == "robin")
    }

    @Test func aSecondFileOfTheirsGoesOnlyOnceItsSaved() {
        let one = entry(-60), two = entry(-120)
        var phone = FakePhone("sam", GutLog(entries: [one])), log = YourLog()
        phone.files["gut-log-sam.json"] = FakePhone.saved(GutLog(entries: [two]))
        phone.refuses = ["write gut-log.json": "refused"]
        phone.serve(log.shown(), &log)
        #expect(log.isUnsaved && log.log?.entries == [two, one] && phone.files.count == 2)
        phone.refuses = [:]
        phone.serve(log.shown(), &log)
        #expect(!log.isUnsaved && phone.log()?.entries == [two, one] && phone.files.count == 1)
    }

    @Test(arguments: ["gut-log.json", "poopalz.logOwner", "poopalz.lastHere", "poopalz.looseOwner", "poopalz.account"])
    func whatCantBeReadIsNeverWrittenOver(name: String) {
        var phone = FakePhone("sam", GutLog(entries: [entry(-60)])), log = YourLog()
        phone.refuses = [name: "locked"]
        let before = phone.files
        phone.serve(log.shown(), &log)
        #expect(log.state == .unread && log.log == nil && log.change { $0.add(entry(0)) } == nil)
        #expect(phone.files == before && !phone.asked.contains { $0.contains("write") })
        phone.refuses = [:]
        phone.serve(log.shown(), &log)
        #expect(log.state == .open && log.log?.entries.count == 1)
    }

    /// One that answers with no bytes, too: it isn't a file that's missing.
    @Test func anAnswerWithoutItsBytesIsntAMissingFile() {
        var phone = FakePhone("sam"), log = YourLog(), next: Job? = log.shown()
        while let job = next {
            if case .ask("file-read", _, _) = job.work { next = log.answer(job.id, .value(.number(0), bytes: [])) } else { next = log.answer(job.id, phone.answer(job)!) }
        }
        #expect(log.state == .unread)
    }

    @Test func aPooThatCouldntBeSavedIsTriedAgain() {
        var phone = FakePhone("sam", GutLog(entries: [entry(-60)])), log = YourLog()
        phone.serve(log.shown(), &log)
        phone.refuses = ["gut-log.json": "locked"]
        phone.serve(log.change { $0.add(entry(0)) }, &log)
        #expect(log.isUnsaved && !log.isBusy && log.log?.entries.count == 2 && phone.log()?.entries.count == 1)
        phone.serve(log.shown(), &log)
        #expect(log.isUnsaved && log.log?.entries.count == 2)
        phone.refuses = [:]
        phone.serve(log.shown(), &log)
        #expect(!log.isUnsaved && phone.log()?.entries.count == 2)
    }

    @Test func aDamagedLogIsKeptBesideTheNewOne() {
        let damaged = Data(#"{"entries":[{"at"#.utf8)
        var phone = FakePhone("sam"), log = YourLog()
        phone.files["gut-log.json"] = damaged
        phone.serve(log.shown(), &log)
        #expect(log.log == GutLog() && phone.files == ["gut-log.json": damaged], "looking moves nothing")
        phone.refuses = ["write gut-log.json": "refused"]
        phone.serve(log.change { $0.add(entry(0)) }, &log)
        #expect(log.isUnsaved && phone.files["gut-log.json"] == damaged)
        phone.refuses = [:]
        phone.serve(log.shown(), &log)
        #expect(!log.isUnsaved && phone.log()?.entries.count == 1)
        let aside = phone.files.filter { $0.key != "gut-log.json" }
        #expect(Array(aside.values) == [damaged] && aside.keys.allSatisfy { $0.hasPrefix("gut-log.json.damaged-") && UUID(uuidString: String($0.dropFirst(21))) != nil })
    }

    @Test func aChangeMadeWhileItLooksOrSavesIsSavedToo() {
        var phone = FakePhone("sam", GutLog(entries: [entry(-60)])), log = YourLog()
        phone.serve(log.shown(), &log)
        let looking = log.shown()
        #expect(log.change { $0.add(entry(1)) } == nil && log.isBusy)
        phone.serve(looking, &log)
        #expect(phone.log()?.entries.count == 2)
        let reading = log.change { $0.add(entry(2)) }!
        let writing = log.answer(reading.id, phone.answer(reading)!)
        #expect(log.change { $0.add(entry(3)) } == nil)
        phone.serve(writing, &log)
        #expect(!log.isUnsaved && phone.log()?.entries.count == 4)
    }

    @Test func aLateAnswerAboutSomebodyElseChangesNothing() {
        var phone = FakePhone("robin", GutLog(entries: [entry(-60)])), log = YourLog()
        var job = log.shown()
        while job.work != .ask(kind: "file-read", input: .fields(["path": "gut-log.json"])) { job = log.answer(job.id, phone.answer(job)!)! }
        let robins = phone.answer(job)!
        phone.signIn("sam")
        phone.serve(log.shown(), &log)
        #expect(log.answer(job.id, robins) == nil && log.log == GutLog() && log.state == .open)
    }

    @Test func aPooOfSomebodyWhoHasLeftNeverGoesToTheNext() {
        var phone = FakePhone("robin", GutLog()), log = YourLog()
        phone.serve(log.shown(), &log)
        phone.refuses = ["write gut-log.json": "refused"]
        phone.serve(log.change { $0.add(entry(0)) }, &log)
        phone.signIn("sam")
        phone.serve(log.shown(), &log)
        #expect(log.log == GutLog() && phone.files["gut-log-sam.json"] == nil)
        phone.settings["poopalz.account"] = nil
        phone.serve(log.shown(), &log)
        #expect(log.state == .nobody && log.log == nil)
    }

    /// What this leaves on the phone is `pages/saved/pages/saved-by-a-page`, to the letter. Today's iPhone app opens that in
    /// `SavedSetsTests` and has to find all of it, so save it again there when this changes.
    @Test func todaysAppOpensWhatThisSaves() throws {
        let sets = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../../pages/saved")
        var phone = FakePhone(), log = YourLog()
        for name in ["gut-log.json", "gut-log-sam-made-up.json"] { phone.files[name] = try Data(contentsOf: sets.appendingPathComponent("86/two-accounts/files/\(name)")) }
        func id(_ last: Int) -> UUID { UUID(uuidString: "00000000-0000-4000-8000-00000000000\(last)")! }
        // Robin had signed out, and nobody in particular logged two before Sam signed in.
        phone.files["loose-gut-log.json"] = FakePhone.saved(GutLog(entries: [1, 2].map { GutLogEntry(id: id($0), type: .coffee, at: Date(timeIntervalSince1970: 1_798_718_400 + Double($0) * 60)) }))
        phone.signIn("sam-made-up")
        phone.settings["poopalz.logOwner"] = "robin-made-up"
        phone.settings["poopalz.lastHere"] = ""
        phone.serve(log.shown(), &log)
        let new = GutLogEntry(id: id(3), type: .spicy, at: Date(timeIntervalSince1970: 1_798_718_700), bristol: .six, notices: [.cramps], ate: [.beans])
        phone.serve(log.change { $0.add(new) }, &log)
        phone.serve(log.change { $0.remove(id(2), now: Date(timeIntervalSince1970: 1_798_718_760)) }, &log)

        let set = sets.appendingPathComponent("pages/saved-by-a-page"), files = set.appendingPathComponent("files")
        if let out = ProcessInfo.processInfo.environment["SAVE_SET"] { for (name, data) in phone.files { try data.write(to: URL(fileURLWithPath: out).appendingPathComponent(name)) } }
        #expect(try Set(FileManager.default.contentsOfDirectory(atPath: files.path)) == Set(phone.files.keys))
        for (name, data) in phone.files { #expect(try String(decoding: data, as: UTF8.self) == String(contentsOf: files.appendingPathComponent(name), encoding: .utf8), "\(name)") }
        let settings = try #require(try PropertyListSerialization.propertyList(from: Data(contentsOf: set.appendingPathComponent("settings.plist")), format: nil) as? [String: Any])
        for name in ["poopalz.logOwner", "poopalz.lastHere", "poopalz.looseOwner"] { #expect(settings[name] as? String == phone.settings[name]?.text) }
    }

    private func entry(_ seconds: Double) -> GutLogEntry { GutLogEntry(type: .goodOl, at: now.addingTimeInterval(seconds)) }
}
