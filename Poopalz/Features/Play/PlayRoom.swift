import Foundation
import Observation
import PoopalzCore
import SwiftUI

/// The live screen of a drop, as this phone has it: the things on it, who is here, and the line to the other phones.
/// The sender's works just as well with nobody there, or no connection at all. It lives from the moment the screen
/// shows until it's left, and none of it is kept.
@MainActor @Observable final class PlayRoom: Identifiable {
    /// The drop whose screen this is. Nil for a drop nobody was told about, which has no line.
    let dropID: String?
    /// This is your own drop.
    let isHost: Bool
    private(set) var kind: PooType
    /// Everybody else who's here.
    private(set) var people: [PlayPerson] = []
    /// The sender has left. Never true on their own phone.
    private(set) var isOver = false
    /// When they left, while everything is still going down the pan. Nil again once it has gone.
    private(set) var flushing: Date?
    static let flushTime = 1.4
    /// Somebody here has just dropped one as well.
    private(set) var synced: Synced?
    /// How many times something has flown into the pal in the middle.
    private(set) var bonks = 0
    private(set) var arrivals = 0
    /// Something is still flying, so the screen needs drawing again. False lets it rest.
    private(set) var isAwake = true
    private(set) var count = 0
    /// The last thing touched, for a walk to compare two phones by.
    private(set) var lastTouched: String?

    struct Synced: Equatable {
        var person: PlayPerson
        var kind: PooType
    }

    /// Reduce Motion: things go straight to where they come to rest.
    @ObservationIgnored var still = false
    @ObservationIgnored private var field = PlayField()
    @ObservationIgnored private var seat = 0
    @ObservationIgnored private let api: any PoopalzService
    @ObservationIgnored private var line: (any PlayLine)?
    @ObservationIgnored private var connecting: Task<Void, Never>?
    @ObservationIgnored private var leaving: Task<Void, Never>?
    /// How many views show it. A fold can put up the new one before it takes down the old.
    @ObservationIgnored private var views = 0
    @ObservationIgnored private var hasLeft = false
    /// When the line went, or nil while it's open.
    @ObservationIgnored private var lost: Double?
    @ObservationIgnored private var lastSaid = 0.0
    @ObservationIgnored private var lastBonk = 0.0
    @ObservationIgnored private var lastAnnounced = 0.0

    init(api: any PoopalzService, dropID: String?, kind: PooType, isHost: Bool) {
        (self.api, self.dropID, self.kind, self.isHost) = (api, dropID, kind, isHost)
        field.advance(to: Self.now)
    }

    /// The sender's name, on a pal's phone.
    var hostName: String { people.first { $0.seat == 0 }?.name ?? lastHostName }
    @ObservationIgnored private var lastHostName = "Your pal"

    private static var now: Double { Date.now.timeIntervalSinceReferenceDate }

    // MARK: The line

    /// A pal tapping in: true once they're there, and false when the sender has gone.
    func knock() async -> Bool {
        guard let dropID else { return false }
        for wait in [0.5, 1.5, 0] {
            do {
                connect(with: try await api.play(dropID: dropID))
                return true
            } catch PoopalzServiceError.unreachable {
                try? await Task.sleep(for: .seconds(wait))
            } catch { return false }
        }
        return false
    }

    /// The screen shows, or shows again after a fold or another tab.
    func appeared() {
        views += 1
        hasLeft = false
        connect()
    }

    /// Back from another app.
    func resume() { if !hasLeft { connect() } }

    /// The screen went. Folding a Duo takes it away and brings it straight back, so this waits a moment before leaving.
    func disappeared(_ gone: @escaping () -> Void = {}) {
        views -= 1
        leaving?.cancel()
        leaving = Task {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled, views == 0 else { return }
            leave()
            gone()
        }
    }

    /// The app went to the background: the others wait a little for you.
    func hangUp() {
        connecting?.cancel()
        connecting = nil
        line?.close()
        if line != nil { lost = Self.now }
        line = nil
    }

    /// Gone for good. If it's your drop, that ends it for everybody.
    func leave() {
        if let line {
            line.say(.bye)
        } else if isHost, !hasLeft, let dropID, connecting != nil || lost != nil {
            // The line is down or not up yet. Without a goodbye the pals would sit there waiting for you.
            let api = api
            Task { try? await api.play(dropID: dropID).say(.bye) }
        }
        hasLeft = true
        line = nil
        connecting?.cancel()
        connecting = nil
    }

    private func connect(with open: (any PlayLine)? = nil) {
        guard let dropID, !isOver, connecting == nil else { return }
        line = open
        connecting = Task { [weak self] in await self?.stayConnected(dropID, open: open) }
    }

    /// Longer than the server waits for a sender, so a pal is never the first to give up.
    private static let givesUpAfter = 25.0
    /// By now the server has stopped waiting too, so "not there" means they've left.
    private static let trustsNotThereAfter = 20.0

    private func stayConnected(_ dropID: String, open: (any PlayLine)?) async {
        var (next, wait) = (open, 0.5)
        // Coming back after an hour, a phone still gets time to find its signal.
        var trying = Self.now
        while !Task.isCancelled {
            do {
                let line: any PlayLine = if let next { next } else { try await api.play(dropID: dropID) }
                next = nil
                guard !Task.isCancelled else { return line.close() }
                self.line = line
                (wait, lost) = (0.5, nil)
                for await message in line.heard {
                    guard !Task.isCancelled else { return }
                    hear(message)
                    if isOver { return }
                }
                trying = Self.now
                lost = trying
            } catch PoopalzServiceError.api(let status, _, _) where status == 404 || status == 401 {
                // Not theirs to see any more, or signed out.
                if !isHost, !Task.isCancelled { end() }
                return
            } catch PoopalzServiceError.api(409, _, _) where !isHost && Self.now - (lost ?? trying) > Self.trustsNotThereAfter {
                if !Task.isCancelled { end() }
                return
            } catch {}
            guard !Task.isCancelled else { return }
            line = nil
            if !isHost, Self.now - trying > Self.givesUpAfter { return end() }
            try? await Task.sleep(for: .seconds(wait))
            wait = min(4, wait * 2)
        }
    }

    private func hear(_ message: PlayHeard) {
        catchUp()
        switch message {
        case .hi(let you, let kind, let people):
            // Somebody may have left while the line was down, or this phone may have lost its seat.
            field.letGo(except: Set(people.map(\.seat) + [you]))
            (seat, self.kind) = (you, kind)
            self.people = people
            lastHostName = hostName
            // Back after a dropped connection: whoever is here gets what this phone has.
            for person in people { handOver(to: person.seat) }
            wake()
        case .came(let person):
            field.letGo(seat: person.seat)
            if let index = people.firstIndex(where: { $0.seat == person.seat }) {
                people[index] = person
            } else {
                people.append(person)
                arrivals += 1
                announce("\(Self.name(person)) is here")
            }
            if isHost || person.seat == 0 { handOver(to: person.seat) }
            wake()
        case .left(let seat):
            field.letGo(seat: seat)
            people.removeAll { $0.seat == seat }
            wake()
        case .put(let thing):
            field.put(thing)
            touched(thing)
            if thing.n == 1, Self.now - lastAnnounced > 4, let who = people.first(where: { $0.seat == thing.by }) { announce("\(Self.name(who)) chucked one") }
        case .all(let things):
            things.forEach { field.put($0) }
            if let last = things.last { touched(last) }
        case .too(let person, let kind):
            synced = Synced(person: person, kind: kind)
            announce("Poop synced!")
        case .over:
            // The server lost sight of this phone: its own drop isn't over until it leaves.
            if !isHost { end() }
        }
    }

    private func end() {
        isOver = true
        flushing = .now
        Task {
            try? await Task.sleep(for: .seconds(Self.flushTime))
            flushing = nil
        }
        line = nil
        announce("\(hostName) is done")
        wake()
    }

    private func handOver(to seat: Int) {
        let things = field.all()
        // In parts, because the server takes 16 KB at most.
        for start in stride(from: 0, to: things.count, by: 30) { line?.say(.all(Array(things[start..<min(start + 30, things.count)]), to: seat)) }
    }

    private func announce(_ words: String) {
        lastAnnounced = Self.now
        AccessibilityNotification.Announcement(words).post()
    }

    static func name(_ person: PlayPerson) -> String { person.name ?? "Somebody" }

    // MARK: The things

    /// The moment you drop: a few tumble in, so there's something to grab.
    func rain() async {
        for index in 0..<9 {
            catchUp()
            put(PlayField.falling(index.isMultiple(of: 2) ? kind : .goodOl))
            try? await Task.sleep(for: .milliseconds(90))
        }
    }

    /// The clock stands still while the screen rests, so a touch has to bring it up to now, or its flight is already over.
    private func catchUp() { field.advance(to: Self.now, still: still) }

    /// Every thing's place at this moment, for drawing.
    func spots(at time: Date) -> [PlayField.Spot] {
        field.advance(to: time.timeIntervalSinceReferenceDate, still: still)
        let spots = field.spots
        let now = time.timeIntervalSinceReferenceDate
        if now - lastBonk > 0.7, spots.contains(where: { !$0.held && $0.speed > 1.1 && abs($0.x - 0.5) < 0.14 && abs($0.y - 0.5) < 0.12 }) {
            lastBonk = now
            Task { bonks += 1 }
        }
        if isAwake, !field.isMoving { Task { if !field.isMoving { isAwake = false } } }
        return spots
    }

    /// Chucks one at a place on the screen, from 0 to 1 each way.
    func chuck(at x: Double, _ y: Double) {
        guard !isOver else { return }
        catchUp()
        put(field.chuck(Int.random(in: 0..<4) == 0 ? kind : .goodOl, to: x, y, by: seat), chucked: true)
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
        if Self.now - lastSaid > 0.06 { say(thing) }
        touched(thing)
        return true
    }

    /// Flings it, in screens per second.
    func fling(_ id: String, from x: Double, _ y: Double, vx: Double, vy: Double) {
        catchUp()
        guard holds(id), let thing = field.touched(id, by: seat, at: x, y, vx: vx, vy: vy, held: false) else { return }
        put(thing)
    }

    private func holds(_ id: String) -> Bool { field.thing(id).map { $0.held && $0.by == seat } == true && !isOver }

    private func put(_ thing: PlayThing, chucked: Bool = false) {
        field.put(thing)
        say(thing, chucked: chucked)
        touched(thing)
    }

    private func say(_ thing: PlayThing, chucked: Bool = false) {
        lastSaid = Self.now
        line?.say(.put(thing, chucked: chucked))
    }

    private func touched(_ thing: PlayThing) {
        count = field.count
        lastTouched = thing.id
        wake()
    }

    private func wake() { if !isAwake { isAwake = true } }

    #if DEBUG
    /// Every thing as "id by n x,y", for the two-phone walk to compare the phones and to know where to put a finger.
    var state: String {
        "\(isAwake ? "moving" : "resting") \(count)|" + field.spots.map { "\($0.id) \($0.by) \($0.n) \(Int(($0.x * 1000).rounded())),\(Int(($0.y * 1000).rounded()))" }.joined(separator: "|")
    }
    static let showsState = UserDefaults.standard.bool(forKey: "PoopalzPlayState")
    #endif
}
