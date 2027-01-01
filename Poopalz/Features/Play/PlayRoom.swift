import Foundation
import Observation
import PoopalzCore
import SwiftUI

/// The loo, as this phone has it: the things on the screen, who is here, and the line to the other phones. Yours works
/// just as well with nobody there, or no connection at all. It lives from the moment the screen shows until it's left,
/// and none of it is kept.
@MainActor @Observable final class PlayRoom: Identifiable {
    /// Your own drop, or the pal's you came in on. Nil for a drop nobody was told about, which has no line.
    private(set) var dropID: String?
    /// The local log entry this loo was opened for, even if its drop hasn't gone yet.
    private(set) var brewingEntry: UUID?
    /// You're pooping, so you're in until you flush. If not, you came to keep somebody company.
    private(set) var isPooping: Bool
    /// What you dropped, or what you throw.
    private(set) var kind: PooType
    /// Everybody here, you too. Empty until the line is up.
    private(set) var people: [PlayPerson] = []
    private(set) var seat = 0
    /// You've flushed, or everybody pooping has.
    private(set) var isOver = false
    /// It was you, on this phone.
    private(set) var hasFlushed = false
    /// When the last flush was, while it's still going down the pan, and what's in it.
    private(set) var flushing: Date?
    @ObservationIgnored private(set) var flushed: [PlayField.Spot] = []
    static let flushTime = 1.4
    /// What has just happened, for a few seconds: "Jordan is here!", "Jordan flushed! 🚽".
    private(set) var headline: String?
    /// The last one about your own poo, and the last about somebody coming in.
    private(set) var opening: String?
    private(set) var welcoming: String?
    /// Whose loo you came in to, when it isn't yours.
    var host: String?
    /// The pal you came to see, if they'd flushed by then.
    private(set) var late: String?
    /// You'd flushed, and came back to see who had come. It isn't another poo.
    private let returning: Bool
    var isBack: Bool { returning && !isPooping }
    /// The pal who'll find what you chuck in when they're back. Nil while they're here.
    var awaited: String? { isPooping || people.contains { $0.host == true && !$0.asleep } ? nil : late }
    /// Pals who came after you'd flushed, as you've been shown them, and the one being shown.
    private(set) var visits: [LateVisit] = []
    private(set) var visit: LateVisit?
    /// The ones still to show, and whether they've been asked for. Nobody is shown until `wantsWhoCame`.
    @ObservationIgnored private var toShow: [LateVisit] = []
    @ObservationIgnored private var wantsWhoCame = false
    @ObservationIgnored private var hasAsked = false
    @ObservationIgnored private var showingWhoCame: Task<Void, Never>?
    /// What those pals left. They're only on this phone until somebody touches them.
    @ObservationIgnored private var left: Set<String> = []
    /// How many times somebody has started pooping while you were here, and everybody's kinds the last time.
    private(set) var syncs = 0
    /// What rains down when there's something to celebrate, and how many times there has been.
    private(set) var confetti: [String] = []
    private(set) var parties = 0
    /// What you picked, which is half of what you throw from then on.
    private(set) var picked: Chosen?
    @ObservationIgnored let pictures: Pictures
    /// Who was the last to flush, on a visitor's phone.
    private(set) var lastOut: String?
    /// How many things each seat has thrown, so their face can hop.
    private(set) var hops: [Int: Int] = [:]
    /// How many times something has flown into the pal in the middle.
    private(set) var bonks = 0
    /// How many you've all got in the 🚽, and when the last one went in.
    private(set) var score = 0
    @ObservationIgnored private(set) var plopped = Date.distantPast
    @ObservationIgnored private var mine = 0
    /// How many you've tapped out, and whether one has gone in by itself to show what the 🚽 is for.
    @ObservationIgnored private var taps = 0
    @ObservationIgnored private var wasShown = false
    private static let showsHow = 5
    /// How many times each seat has had one in the face.
    private(set) var splats: [Int: Int] = [:]
    /// Where the faces on this phone are, across the play area from 0 to 1.
    @ObservationIgnored var faces: [Int: ClosedRange<Double>] = [:]
    private(set) var arrivals = 0
    /// Something is still flying, so the screen needs drawing again. False lets it rest.
    private(set) var isAwake = true
    private(set) var count = 0
    @ObservationIgnored private(set) var hasRained = false

    /// Reduce Motion: things go straight to where they come to rest.
    @ObservationIgnored var still = false
    @ObservationIgnored private var field = PlayField()
    @ObservationIgnored private let api: any PoopalzService
    /// Which loo this phone is in, once it has been in one.
    @ObservationIgnored private(set) var loo: String?
    @ObservationIgnored private var line: (any PlayLine)?
    @ObservationIgnored private var connecting: Task<Void, Never>?
    @ObservationIgnored private var leaving: Task<Void, Never>?
    @ObservationIgnored private var showing: Task<Void, Never>?
    /// Whose start has been cheered, so waking up isn't one.
    @ObservationIgnored private var cheered: Set<Int> = []
    /// People who have just come in, to be said in one go.
    @ObservationIgnored private var newcomers: [PlayPerson] = []
    /// The wheel screens showing it. A fold can put up the new one before it takes down the old.
    @ObservationIgnored private var screens: Set<UUID> = []
    @ObservationIgnored private var hasLeft = false
    /// The app is in the background, or this loo is being swapped for another.
    @ObservationIgnored private var isAway = false
    private var isInSight: Bool { !isAway && !screens.isEmpty && !isOver && !hasLeft }
    /// Something of ours is over it: a sheet, or the emoji ring or a question. A sheet on an open Duo isn't in front as
    /// far as UIKit knows, so each says so itself. `isBehind` finds the rest: the share sheet, or Notification Centre.
    @ObservationIgnored var isUnderSheet = false
    @ObservationIgnored var isUnderRing = false
    @ObservationIgnored var isBehind: @MainActor () -> Bool = { false }
    private var isCovered: Bool { isUnderSheet || isUnderRing || isBehind() }
    /// The new ID of something left with an ID that was taken, so it isn't there twice when you leave and come back.
    @ObservationIgnored private var renamed: [String: String] = [:]
    /// When the line went, or nil while it's open.
    @ObservationIgnored private var lost: Double?
    @ObservationIgnored private var lastSaid = 0.0
    @ObservationIgnored private var lastBonk = 0.0
    @ObservationIgnored private var lastAnnounced = 0.0

    @ObservationIgnored private let earn: (Badge) -> Void
    /// Adds one to a count.
    @ObservationIgnored private let tally: (ProductEvent) -> Void
    @ObservationIgnored private var tallied: Set<ProductEvent> = []
    /// Since when the line has been wanted and not there. Nil while it's up, or nobody is looking.
    @ObservationIgnored private var without: Double?

    init(api: any PoopalzService, dropID: String?, kind: PooType, isPooping: Bool, returning: Bool = false, pictures: Pictures? = nil, brewingEntry: UUID? = nil, earn: @escaping (Badge) -> Void = { _ in }, tally: @escaping (ProductEvent) -> Void = { _ in }) {
        (self.api, self.dropID, self.brewingEntry, self.kind, self.isPooping, self.returning, self.earn, self.tally) = (api, dropID, brewingEntry, kind, isPooping, returning, earn, tally)
        self.pictures = pictures ?? Pictures(api: api)
        field.advance(to: Self.now)
    }

    var others: [PlayPerson] { people.filter { $0.seat != seat } }
    private var seats: Set<Int> { Set(people.map(\.seat)) }

    private static var now: Double { Date.now.timeIntervalSinceReferenceDate }

    // MARK: The line

    enum Knock { case isIn, gone, noLine }

    /// Tapping in on a pal: whether you're there, or they've gone, or no line would open. `late` gets you in even if they've gone.
    func knock(late: Bool = true) async -> Knock {
        guard let dropID else { return .gone }
        for wait in [0.5, 1.5, 0] {
            do {
                connect(with: try await api.play(dropID: dropID, loo: .anyone, back: nil, returning: isBack, late: late))
                return .isIn
            } catch PoopalzServiceError.unreachable {
                try? await Task.sleep(for: .seconds(wait))
            } catch PoopalzServiceError.api(let status, _, _) where status == 404 || status == 409 {
                return .gone
            } catch { return .noLine }
        }
        return .noLine
    }

    /// The screen shows, or shows again after a fold or another tab. Fine to say twice.
    func appeared(on screen: UUID) {
        screens.insert(screen)
        (hasLeft, isAway) = (false, false)
        connect()
        showNextWhoCame()
    }

    /// Back from another app, or still here after all.
    func resume() {
        guard !hasLeft, !screens.isEmpty else { return }
        isAway = false
        connect()
        showNextWhoCame()
    }

    /// The screen went. Folding a Duo takes it away and brings it straight back, so this waits a moment. Then a visitor
    /// leaves, and is `gone`, and somebody pooping falls asleep.
    func disappeared(from screen: UUID, _ gone: @escaping () -> Void = {}) {
        screens.remove(screen)
        leaving?.cancel()
        leaving = Task {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled, screens.isEmpty else { return }
            guard !isPooping else { return hangUp() }
            leave()
            gone()
        }
    }

    /// The app went to the background: your place is kept for a while.
    func hangUp() {
        isAway = true
        loseLine()
    }

    private func loseLine() {
        connecting?.cancel()
        connecting = nil
        gaveUp()
        line?.close()
        if line != nil { lost = Self.now }
        line = nil
    }

    /// You're done: everything goes down the pan, here and on everybody's phone.
    func flush() {
        guard !isOver else { return }
        hasFlushed = true
        leave()
        end()
    }

    /// Gone for good. If you were pooping, that's a flush for whoever is left.
    func leave() {
        if isPooping, !hasLeft, let dropID, line != nil || connecting != nil || lost != nil {
            // The line may be down, and take half a minute to notice. Without a goodbye the others would think you're asleep.
            let (api, opening) = (api, line == nil ? connecting : nil)
            Self.goodbyes[dropID] = Task {
                await opening?.value
                for wait in [2.0, 10, 30, 60] where !Task.isCancelled {
                    do { return try await api.stopPlaying(dropID: dropID) } catch PoopalzServiceError.unreachable { try? await Task.sleep(for: .seconds(wait)) } catch { return }
                }
            }
        }
        // Hangs up by itself once that's gone.
        line?.say(.bye)
        line = nil
        quit()
    }

    /// What's still being said about each drop you've left, for when it lands after all.
    static var goodbyes: [String: Task<Void, Never>] = [:]

    /// Off this screen without a word, because another one has your place now.
    func quit() {
        gaveUp()
        hasLeft = true
        line?.close()
        line = nil
        connecting?.cancel()
        connecting = nil
    }

    /// It ended, and not from here: another phone of yours did it, or everybody else has gone. There's nothing left to do but go.
    var endedElsewhere: Bool { isOver && !hasFlushed }

    /// You've had a feeling 🚨, and nothing yet.
    var isBrewing: Bool { isPooping && kind == .warning }
    /// What to say once it has landed, or once one that was waiting to be sent isn't any more.
    private(set) var landed: String?

    /// The one that was waiting to be sent has gone, or never will.
    func stoppedWaiting(saying words: String) {
        guard !hasLeft else { return }
        landed = words
        announce(words)
    }

    /// It has. `dropID` is nil while it waits to be sent.
    func land(_ kind: PooType, dropID: String?, saying words: String) {
        guard isBrewing, !hasLeft else { return }
        (self.kind, landed) = (kind, words)
        // Your face too, without waiting to hear it back.
        if let me = people.firstIndex(where: { $0.seat == seat }) { people[me].kind = kind }
        open(with: "It landed! \(kind.emoji)")
        announce(words)
        Task { await toss(Array(repeating: Chosen(kind.emoji), count: 5)) }
        if self.dropID == nil, let dropID {
            self.dropID = dropID
            connect()
        }
    }

    /// "Me too!" from here: this is your drop now, and you're in until you flush.
    func went(_ kind: PooType, dropID: String) {
        guard !hasLeft else { return }
        (self.kind, self.dropID, isPooping) = (kind, dropID, true)
        guard isOver else { return }
        // They all flushed while it was on its way, so it has a loo of its own.
        isOver = false
        people = []
        connecting?.cancel()
        connecting = nil
        connect()
    }

    private func connect(with open: (any PlayLine)? = nil) {
        guard let dropID, !isOver, connecting == nil else { return }
        without = Self.now
        line = open
        connecting = Task { [weak self] in await self?.stayConnected(dropID, open: open) }
    }

    /// Longer than the server keeps a visitor's place, so this phone is never the first to give up.
    private static let givesUpAfter = 25.0
    /// By now the server has noticed whoever has gone, so "not there" is true.
    private static let trustsNotThereAfter = 20.0

    private func stayConnected(_ dropID: String, open: (any PlayLine)?) async {
        var (next, wait) = (open, 0.5)
        // Coming back after an hour, a phone still gets time to find its signal.
        var trying = Self.now
        while !Task.isCancelled {
            do {
                let line: any PlayLine = if let next { next } else { try await api.play(dropID: self.dropID ?? dropID, loo: .anyone, back: loo, returning: isBack, late: true) }
                next = nil
                guard !Task.isCancelled else { return line.close() }
                self.line = line
                (wait, lost, without) = (0.5, nil, nil)
                for await message in line.heard {
                    guard !Task.isCancelled else { return }
                    hear(message)
                    if isOver { return }
                }
                trying = Self.now
                (lost, without) = (trying, trying)
            } catch PoopalzServiceError.api(let status, _, _) where status == 404 || status == 401 {
                // Not theirs to see any more, or signed out.
                without = nil
                if !isPooping, !Task.isCancelled { end() }
                return
            } catch PoopalzServiceError.api(409, _, _) where Self.now - (lost ?? trying) > Self.trustsNotThereAfter {
                without = nil
                guard !Task.isCancelled else { return }
                if isPooping { loseLine() } else { end() }
                return
            } catch {}
            guard !Task.isCancelled else { return }
            line = nil
            if !isPooping, Self.now - trying > Self.givesUpAfter { return end() }
            try? await Task.sleep(for: .seconds(wait))
            wait = min(4, wait * 2)
        }
    }

    private func hear(_ message: PlayHeard) {
        catchUp()
        switch message {
        case .hi(let you, let loo, let f, let people, let drop, let score, let mine, let late):
            let isNew = self.loo == nil
            seat = you
            // The way back in, whoever's push you tapped.
            if let drop { dropID = drop }
            if isNew {
                field.sit(at: you, among: people.count, flushes: f)
            } else if loo != self.loo || f != field.flushes {
                // It was flushed while the line was down, or this is another loo.
                field.flush(f)
                count = 0
                if loo != self.loo { (self.people, cheered) = ([], []) }
            }
            // What went in before the line was up still counts, and so does what went in while it was down.
            self.mine = isNew ? mine + self.mine : loo == self.loo ? max(mine, self.mine) : mine
            self.score = score
            if self.mine > mine { line?.say(.scored(self.mine)) }
            (self.loo, self.late) = (loo, late)
            meet(people, isNew: isNew)
            if !others.isEmpty { tell(shared(by: seat), to: nil) }
            if isNew, returning { showWhoCame() } else if isNew, !isPooping { Task { await comeIn() } }
        case .who(let people, let drop):
            if let drop { dropID = drop }
            meet(people)
        case .hand(let seat):
            tell(shared(), to: seat)
        case .put(let thing):
            field.put(thing)
            touched(thing)
            if !thing.held { hops[thing.by, default: 0] += 1 }
            if thing.n == 1, Self.now - lastAnnounced > 4, let who = people.first(where: { $0.seat == thing.by }) { announce("\(PlayWords.name(who)) chucked one") }
        case .all(let things):
            things.forEach { field.put($0) }
            if let last = things.last { touched(last) }
        case .score(let all):
            score = all
        case .splat(let by, let to):
            splat(by: by, to: to)
        case .flush(let by, let f, let full):
            swirl()
            field.flush(f)
            count = 0
            if let full { return filled(full) }
            lastOut = people.first { $0.seat == by }?.name
            let words = "\(people.first { $0.seat == by }.map(PlayWords.name) ?? "Somebody") flushed!"
            show("\(words) 🚽")
            announce(words)
        case .react(let name, let emoji, _):
            // From the feed or their notification, so they may not be in here.
            show(emoji.picture == nil ? "\(name) reacted \(emoji.emoji)" : "\(name) reacted with a picture 👀")
            announce("\(name) reacted with \(emoji.picture == nil ? emoji.emoji : "a picture")")
            Task { await toss([emoji, emoji, emoji, emoji, emoji]) }
        case .over:
            // Somebody pooping is still in: a new line finds them a loo.
            if !isPooping { end() }
        case .done:
            end()
        case .moved:
            // Coming back to this phone asks for the place again.
            guard isPooping else { return end() }
            loseLine()
            people = []
        }
    }

    /// Who's here now.
    private func meet(_ now: [PlayPerson], isNew: Bool = false) {
        let before = people
        people = now
        field.letGo(except: seats)
        wake()
        if let me = now.first(where: { $0.seat == seat }), let mine = me.kind {
            // Somebody pooping who tapped a pal's push: it's the loo they're in. Or it has landed, on another phone of yours.
            let hasLanded = isBrewing && mine != .warning
            if !isPooping || hasLanded { kind = mine }
            isPooping = true
            if hasLanded { open(with: "It landed! \(mine.emoji)") }
        }
        let known = Set(before.map(\.seat))
        let came = others.filter { !$0.asleep && !known.contains($0.seat) }
        if !isNew, !came.isEmpty { arrivals += 1 }
        if !others.isEmpty { once(.hadCompany) }
        // Whoever was already there is on the screen to see. To somebody who can't see it, they're as new.
        welcome(came)
        // Whoever was here before you isn't arriving.
        var words = isNew || came.isEmpty ? [] : ["\(PlayWords.few(newcomers)) \(PlayWords.areHere(newcomers))"]
        welcoming = words.first ?? welcoming
        defer { if !words.isEmpty { show(words.joined(separator: " ")) } }
        let pooping = now.filter { $0.poo && !$0.asleep }
        let started = pooping.filter { !cheered.contains($0.seat) }
        cheered.formUnion(pooping.map(\.seat))
        if pooping.count > 1, !started.isEmpty, !isNew || isPooping {
            throwParty(pooping.map { ($0.kind ?? .goodOl).emoji } + ["🎉", "🙌"])
            syncs += 1
            // Not while it's only brewing.
            if pooping.contains(where: { $0.seat == seat }) {
                earn(.elbowThigh)
                if pooping.count > 2 { earn(.hatTrick) }
            }
            // Of two, the line under their name says it.
            if pooping.count > 2 || words.isEmpty { words.append(PlayWords.synced(pooping)) }
            // Whoever came in with one is about to be said by `welcome`.
            if !started.contains(where: { one in came.contains { $0.seat == one.seat } }) { announce(PlayWords.synced(pooping)) }
        }
    }

    /// Says who has come in, all of them in one go.
    private func welcome(_ came: [PlayPerson]) {
        guard !came.isEmpty else { return }
        newcomers += came
        guard newcomers.count == came.count else { return }
        Task {
            try? await Task.sleep(for: .seconds(1))
            let here = newcomers.map { one in people.first { $0.seat == one.seat } ?? one }
            newcomers = []
            guard !isOver else { return }
            let pooping = people.filter(\.poo).count
            announce(PlayWords.here(here) + (pooping > 1 && here.contains(where: \.poo) ? " \(pooping) of you are pooping!" : ""))
        }
    }

    /// What it says first about your own poo.
    func open(with words: String) {
        opening = words
        show(words, for: 5)
    }

    private func show(_ words: String, for seconds: Double = 4) {
        headline = words
        showing?.cancel()
        showing = Task {
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled { headline = nil }
        }
    }

    /// Each at most once a visit.
    private func once(_ event: ProductEvent) { if tallied.insert(event).inserted { tally(event) } }

    /// Leaving, when the line has been down for a while.
    private func gaveUp() {
        if let without, Self.now - without > 10 { once(loo == nil ? .neverConnected : .neverGotBack) }
        without = nil
    }

    private func end() {
        gaveUp()
        isOver = true
        headline = nil
        swirl()
        field.flush(field.flushes)
        count = 0
        line = nil
        if !isPooping { announce(overWords) }
    }

    /// What it says once it's over and you weren't pooping.
    var overWords: String { PlayWords.over(lastOut ?? late ?? (returning ? "Everybody" : nil), people) }

    /// Everything that's there goes down the pan.
    private func swirl() {
        let spots = field.spots
        guard !spots.isEmpty else { return }
        flushed = spots
        let start = Date.now
        flushing = start
        Task {
            try? await Task.sleep(for: .seconds(Self.flushTime))
            if flushing == start { (flushing, flushed) = (nil, []) }
        }
    }

    /// What there is for other phones.
    private func shared(by seat: Int? = nil) -> [PlayThing] { field.all(by: seat).filter { !left.contains($0.id) || $0.n > 1 } }

    /// To one seat, or to everybody.
    private func tell(_ things: [PlayThing], to seat: Int?) {
        // In parts, because the server takes 16 KB at most.
        for start in stride(from: 0, to: things.count, by: 30) { line?.say(.all(Array(things[start..<min(start + 30, things.count)]), to: seat)) }
    }

    private func announce(_ words: String) {
        lastAnnounced = Self.now
        AccessibilityNotification.Announcement(words).post()
    }

    // MARK: The things

    /// The moment you drop: a few tumble in, so there's something to grab. Once it has said how sending went, so does
    /// whatever pals left after your last one.
    func rain() async {
        hasRained = true
        // `-PoopalzLine` makes a picture of this come out the same each time, so they land in the same places too.
        let isPosing = UserDefaults.standard.object(forKey: "PoopalzLine") != nil
        for index in 0..<9 {
            catchUp()
            let kind = index.isMultiple(of: 2) ? kind : .goodOl
            var same = SameChance(UInt64(index))
            put(isPosing ? field.falling(kind, by: seat, using: &same) : field.falling(kind, by: seat))
            try? await Task.sleep(for: .milliseconds(90))
        }
        showWhoCame(after: 5)
    }

    /// Five fly up. A visitor's first moment, which tells everybody they're here and them what this screen is for.
    /// Nobody chucked them, so they don't wait for a pal who has flushed.
    private func comeIn() async { await toss([nil, nil, nil, nil, nil], chucked: late == nil) }

    /// Pals who came after you'd flushed, one at a time, with what they left. Once a loo.
    func showWhoCame(after seconds: Double = 1) {
        wantsWhoCame = true
        showNextWhoCame(after: seconds)
    }

    /// Only while you can see it, because what has been shown is deleted. It carries on when you're back.
    private func showNextWhoCame(after seconds: Double = 1) {
        guard wantsWhoCame, showingWhoCame == nil, isInSight, !hasAsked || !toShow.isEmpty else { return }
        showingWhoCame = Task {
            defer { showingWhoCame = nil }
            // Whoever is here gets to show what's on their screen first, so nothing is there twice.
            try? await Task.sleep(for: .seconds(seconds))
            var wait = 2.0
            while !hasAsked {
                guard isInSight else { return }
                if let waiting = try? await api.waiting() {
                    (toShow, hasAsked) = (waiting, true)
                } else {
                    try? await Task.sleep(for: .seconds(wait))
                    wait = min(30, wait * 2)
                }
            }
            while let one = toShow.first, isInSight {
                if isCovered { try? await Task.sleep(for: .milliseconds(300)) } else if await show(one) { toShow.removeFirst() }
            }
        }
    }

    /// False if you went, or something came over it, before it could be read, so it waits.
    private func show(_ one: LateVisit) async -> Bool {
        catchUp()
        if !isOnTheScreen(one) {
            visit = one
            visits.append(one)
            show("\(one.from.name) came by!", for: Self.showsVisitFor)
            announce(PlayWords.came(one))
            var many: [String: Int] = [:]
            for thing in one.things {
                // A phone with its share of the screen chucks its oldest again, so two that were left can have one ID.
                let before = many[thing.id, default: 0]
                many[thing.id] = before + 1
                let id = before == 0 ? thing.id : newID(for: "\(one.dropID)/\(one.from.id)/\(thing.id)/\(before)")
                guard field.thing(id) == nil else { continue }
                catchUp()
                left.insert(id)
                let falling = field.falling(thing.kind, emoji: thing.chosen, id: id, by: -1)
                field.put(falling)
                touched(falling)
                try? await Task.sleep(for: .milliseconds(90))
            }
            try? await Task.sleep(for: .seconds(2))
            guard isInSight, !isCovered else {
                visit = nil
                visits.removeLast()
                return false
            }
        }
        saw(one)
        guard visit == one else { return true }
        try? await Task.sleep(for: .seconds(Self.showsVisitFor - 2))
        visit = nil
        return true
    }

    private func newID(for left: String) -> String {
        let id = renamed[left] ?? PlayThing.newID()
        renamed[left] = id
        return id
    }

    /// Whoever it was is here now, with everything they chucked, so there's nothing to add.
    private func isOnTheScreen(_ one: LateVisit) -> Bool {
        guard one.here == true, others.contains(where: { $0.name == one.from.name }) else { return false }
        return Set(one.things.map(\.id)).count == one.things.count && one.things.allSatisfy { field.thing($0.id) != nil && !left.contains($0.id) }
    }

    /// Lets the API forget it, or it would be shown again next time. A busy one can say no for up to an hour.
    private func saw(_ one: LateVisit) {
        Task { [api] in
            for wait in [2.0, 10, 30, 600, 1500, 1500, 0] {
                do { return try await api.seen([one]) } catch PoopalzServiceError.unreachable {
                } catch PoopalzServiceError.api(let status, _, _) where status == 408 || status == 429 || status >= 500 {
                } catch { return }
                try? await Task.sleep(for: .seconds(wait))
            }
        }
    }

    private static let showsVisitFor = 5.0

    private func toss(_ emoji: [Chosen?], chucked: Bool = false) async {
        for one in emoji {
            guard !isOver, !hasLeft else { return }
            toss(at: .random(in: 0.15...0.85), .random(in: 0.1...0.45), emoji: one, chucked: chucked)
            try? await Task.sleep(for: .milliseconds(140))
        }
    }

    /// An emoji for everybody to throw about. If you came in on a pal's drop, it's your reaction to it too.
    func pick(_ pick: Pick) {
        guard !isOver else { return }
        once(.reacted)
        if case .chosen(let emoji) = pick { return throwAbout(emoji) }
        Task {
            guard let chosen = try? await pictures.chosen(pick, about: dropID) else { return show("That one didn't go. Try again?") }
            throwAbout(chosen)
        }
    }

    private func throwAbout(_ emoji: Chosen) {
        guard !isOver, !hasLeft else { return }
        picked = emoji
        Task { await toss([emoji, emoji, emoji, emoji, emoji], chucked: true) }
        // Your own isn't yours to react to. And a pal who has flushed gets one ping about you, which says you came, even if
        // they're back by now.
        guard !isPooping, !isBack, late == nil, let dropID else { return }
        Task { [api] in try? await api.react(dropID: dropID, emoji: emoji, thrown: true) }
    }

    /// Your streak with these pals has just gone up. Some numbers deserve a party.
    func fired(_ pals: [Pal]) {
        guard !pals.isEmpty, !isOver else { return }
        once(.streakUp)
        let words = PlayWords.fired(pals)
        show(words)
        announce(words)
        if pals.contains(where: { PlayWords.parties[$0.streak ?? 0] != nil }) { throwParty(["🔥", "💩", "🧻"]) }
    }

    private func throwParty(_ with: [String]) {
        confetti = with
        parties += 1
    }

    /// The more people, the slower a finger held down pours, and the fewer points of a drag travel.
    var pourEvery: Double { max(0.11, 0.025 * Double(people.count)) }
    private var tellEvery: Double { max(0.06, 0.015 * Double(people.count)) }

    /// The clock stands still while the screen rests, so a touch has to bring it up to now, or its flight is already over.
    private func catchUp() {
        field.advance(to: Self.now, still: still)
        lookUp()
    }

    /// Every thing's place at this moment, for drawing.
    func spots(at time: Date) -> [PlayField.Spot] {
        field.advance(to: time.timeIntervalSinceReferenceDate, still: still)
        let spots = field.spots
        // Drawing mustn't change what's drawn.
        if field.hasNews { Task { lookUp() } }
        let now = time.timeIntervalSinceReferenceDate
        if now - lastBonk > 0.7, spots.contains(where: { !$0.held && $0.speed > 1.1 && abs($0.x - 0.5) < 0.14 && abs($0.y - 0.5) < 0.12 }) {
            lastBonk = now
            Task { bonks += 1 }
        }
        if isAwake, !field.isMoving { Task { if !field.isMoving, Date.now.timeIntervalSince(plopped) > Self.gulpTime { isAwake = false } } }
        return spots
    }

    /// Chucks one at a place on the screen, from 0 to 1 each way. `pouring` is a finger held down.
    func chuck(at x: Double, _ y: Double, pouring: Bool = false) {
        guard !isOver else { return }
        once(pouring ? .poured : .chucked)
        // A tap never scores, and nothing says so. If none has gone in by now, this one does, to show what the 🚽 is for.
        if !pouring { taps += 1 }
        if taps == Self.showsHow, mine == 0, !wasShown {
            wasShown = true
            return lob()
        }
        toss(at: x, y)
    }

    /// One into the 🚽 or a face, for VoiceOver.
    func lob(at face: Int? = nil) {
        guard !isOver else { return }
        catchUp()
        let x = face.flatMap { faces[$0] }.map { ($0.lowerBound + $0.upperBound) / 2 } ?? PlayField.loo.x
        once(.chucked)
        put(field.lob(kind, emoji: picked, at: min(0.95, max(0.05, x)), by: seat, among: seats), chucked: true)
    }

    private func toss(at x: Double, _ y: Double, emoji: Chosen? = nil, chucked: Bool = true) {
        catchUp()
        let emoji = emoji ?? (Bool.random() ? picked : nil)
        put(field.chuck(Int.random(in: 0..<4) == 0 ? kind : .goodOl, emoji: emoji, to: x, y, by: seat, among: seats), chucked: chucked)
    }

    /// Picks up the thing under a finger, if there is one.
    func grab(at x: Double, _ y: Double, in size: CGSize) -> String? {
        guard !isOver else { return nil }
        catchUp()
        guard let id = field.nearest(to: x, y, in: (size.width, size.height), reach: 40), let thing = field.touched(id, by: seat, at: x, y, held: true) else { return nil }
        put(thing)
        return id
    }

    /// Carries it. False once somebody else has snatched it, or it has gone.
    func carry(_ id: String, to x: Double, _ y: Double) -> Bool {
        catchUp()
        guard holds(id), let thing = field.touched(id, by: seat, at: x, y, held: true) else { return false }
        field.put(thing)
        // The others need the way it's going, not every point.
        if Self.now - lastSaid > tellEvery { say(thing) }
        touched(thing)
        return true
    }

    /// Flings it, in screens per second.
    func fling(_ id: String, from x: Double, _ y: Double, vx: Double, vy: Double) {
        catchUp()
        guard holds(id), let thing = field.touched(id, by: seat, at: x, y, vx: vx, vy: vy, held: false) else { return }
        if hypot(vx, vy) > 0.5 { once(.flung) }
        put(thing)
    }

    private func holds(_ id: String) -> Bool { field.thing(id).map { $0.held && $0.by == seat } == true && !isOver }

    private func put(_ thing: PlayThing, chucked: Bool = false) {
        field.put(thing)
        say(thing, chucked: chucked)
        touched(thing)
        if !thing.held { hops[thing.by, default: 0] += 1 }
    }

    private func say(_ thing: PlayThing, chucked: Bool = false) {
        lastSaid = Self.now
        line?.say(.put(thing, chucked: chucked))
    }

    private func touched(_ thing: PlayThing) {
        count = field.count
        wake()
    }

    /// What has got somewhere since the last look. Only the phone that threw it says so, so everybody agrees.
    private func lookUp() {
        let news = field.news()
        if !news.scored.isEmpty {
            (plopped, count) = (.now, field.count)
            wake()
        }
        let new = news.scored.count { $0.by == seat }
        if new > 0, !isOver {
            mine += new
            // Not the one that only showed how.
            if mine > (wasShown ? 1 : 0) { once(.gotOneIn) }
            let before = score
            score += new
            announce("\(score) in the loo")
            if let line { line.say(.scored(mine)) } else if score / Self.fillsIt > before / Self.fillsIt {
                // Nobody else to agree with.
                swirl()
                field.flush(field.flushes)
                count = 0
                filled(score / Self.fillsIt * Self.fillsIt)
            }
        }
        for hit in news.splats where hit.by == seat {
            guard let face = faces.first(where: { $0.value.contains(hit.x) })?.key, face != seat, seats.contains(face) else { continue }
            once(.splatted)
            line?.say(.splat(face))
        }
    }

    private static let fillsIt = 25
    /// How long the 🚽 takes to swallow one.
    static let gulpTime = 0.35

    /// It flushes itself.
    private func filled(_ all: Int) {
        if isPooping { earn(.overflow) }
        let words = "\(all) in the loo!"
        show("\(words) 🚽")
        announce(words)
        throwParty(["🚽", "💩", "🧻"])
    }

    private func splat(by: Int, to: Int) {
        splats[to, default: 0] += 1
        guard to == seat, let who = people.first(where: { $0.seat == by }) else { return }
        show("\(PlayWords.name(who)) got you! 💩")
        announce("\(PlayWords.name(who)) got you!")
    }

    private func wake() { if !isAwake { isAwake = true } }

    #if DEBUG
    /// Every thing as "id by n x,y", for the two-phone walk to compare the phones and to know where to put a finger.
    var state: String {
        "\(isAwake ? "moving" : "resting") \(count) \(score)|" + field.spots.map { "\($0.id) \($0.by) \($0.n) \(Int(($0.x * 1000).rounded())),\(Int(($0.y * 1000).rounded()))" }.joined(separator: "|")
    }
    static let showsState = UserDefaults.standard.bool(forKey: "PoopalzPlayState")
    #endif
}
