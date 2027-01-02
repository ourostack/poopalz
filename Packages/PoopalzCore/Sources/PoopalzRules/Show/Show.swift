/// The little show in the middle of the wheel: your poo, whoever's visiting, and what they make of it all.
///
/// Tell it what happens (a touch, a turn, a send, a pal who's been) and it decides who does what, when, and what's said.
/// ``frame(at:)`` then says how any moment looks, and changes nothing, so it can be asked twice. Times are seconds since the
/// show began and chance comes from the seed, so the same things done to the same show always go the same way.
///
/// Everybody on stage is the same kind of actor: they all blink, breathe, look at things, wobble when poked and get bored in
/// their own time. Nobody is a prop.
public struct Show: Sendable {
    /// What he's come as. He changes whenever you aren't looking, and wears all of them before any comes round again.
    public enum Outfit: String, Sendable, CaseIterable, Codable { case roll, shades, tash, cape, plunger, wrap, snorkel, crown, bow, bare, party, chef, pirate, topHat, cowboy, headphones, duck, graduate, woolly, viking, halo }
    /// When in the day it is, for how he says hello.
    public enum Part: Sendable, Equatable { case morning, day, evening, night }
    enum Noise: Sendable { case hi, poked, laugh, heard, spun }
    enum Bit: Sendable { case star, cloud, drop, foam, brick, fire, boom, paper }
    struct Pair: Hashable, Sendable {
        var from, to: PooType
        init(_ from: PooType, _ to: PooType) { (self.from, self.to) = (from, to) }
    }

    /// A pal who has been: whose poo is visiting, and how long ago, in words. He says so, as it never means "right now".
    public struct Visitor: Sendable, Equatable {
        public var name: String, kind: PooType, when: String
        /// The same in fewer letters, for the window, and the moment itself, to work both out again as time goes by.
        public var brief: String, at: Double
        public init(name: String, kind: PooType, when: String, brief: String? = nil, at: Double = 0) {
            (self.name, self.kind, self.when, self.brief, self.at) = (name, kind, when, brief ?? when, at)
        }
    }

    /// What he remembers from one time to the next. Keep it on the phone.
    public struct Memory: Sendable, Equatable, Codable {
        /// Which lines have been said, so none comes back until the rest have been.
        var said: [String: [Int]] = [:]
        /// You know you can poke him, and spin him.
        var wasPoked = false, wasSpun = false
        /// How far he's got with the story of the toilet brush, and on which day he last told some.
        var brush = 0, brushDay = 0
        public init() {}

        /// With what he remembered before this, for when that couldn't be read until he had already said something.
        public func after(_ earlier: Memory) -> Memory {
            var all = self
            all.said.merge(earlier.said) { now, before in before.filter { !now.contains($0) } + now }
            (all.wasPoked, all.wasSpun) = (wasPoked || earlier.wasPoked, wasSpun || earlier.wasSpun)
            (all.brush, all.brushDay) = (max(brush, earlier.brush), max(brushDay, earlier.brushDay))
            return all
        }
    }

    enum Who: String, Sendable { case me, guest, friend }
    enum Phase: Sendable { case on, out, send, write, asleep }
    enum Gaze: Sendable, Equatable { case other, you, at(Point) }

    struct Jolt: Sendable { var at, by: Double }
    struct Looking: Sendable { var to: Gaze, at, until: Double, from: Point }
    struct Pulled: Sendable { var x, y: Double, isHeld: Bool, at: Double }
    struct Making: Sendable { var face: Face, at, until: Double }

    struct Actor: Sendable {
        var who: Who
        var build: Build
        var seed: Int
        /// A little behind the others when something happens.
        var slow: Double
        var doing = Doing()
        var from: Stance?
        var looking: Looking?
        var hits: [Jolt] = [], nods: [Jolt] = []
        var pulled: Pulled?
        var making: Making?
        var shutUntil = 0.0
        var shift: Shift?
        // A visitor's.
        var pokes = 0
        var name = ""
        var kind = PooType.goodOl
        var when = "", brief = "", went = 0.0
        var patience = 0.0, came = 0.0
    }

    struct Speech: Sendable { var text = "", at = -9.0, until = -9.0 }
    struct Sound: Sendable { var who: Who, at: Double, text: String }
    struct Burst: Sendable { var at: Double, bit: Bit, count: Int, x, y, speed: Double, seed: Int }

    enum Go: Sendable {
        case line(String, Double), landed(Double), home(Who), thud, greet, gossip(Visitor), overheard, fidget, reply(Reply), bored(Int), nap, nod, shh, tiptoe, missed(String)
        case bye, byeWave, off, gone, nextUp, laugh, isItSafe(Bool), snigger, joinIn, hid, unhide, flee, sign(Bool), shrug, inCharge, comeBack, back
        case slap(Who), smack(String?), dawdle, hint, special, question(String), noSignal(String), down(Bool), plop(Bool), seeYou, friendOff, friendGone, offNow
    }
    struct Reply: Sendable {
        var who: Who, act: Act
        var pull = Pull.oops, side = 1.0, isFar = false
        var noise: String?, hit = 0.0, see: Gaze?, seeFor = 1.2, till: Double?
    }
    /// Cues that go together can be called off together.
    enum Group: Sendable { case none, hello, hint, coming, visit, idle, chat, poke, dizzy, out, send, dawdle, climb, leaving }
    struct Cue: Sendable { var at: Double, group: Group, number: Int, go: Go }

    let seed: Int
    private var roll: Int32
    /// Reduce Motion: they live by changing face and pose, and nobody travels, bobs or flies.
    public var isStill: Bool
    public var outfit: Outfit
    public private(set) var memory: Memory { didSet { if memory != oldValue { remembered += 1 } } }
    /// Counts up each time he's said something new worth keeping.
    public private(set) var remembered = 0
    public mutating func recall(_ earlier: Memory) { memory = memory.after(earlier) }
    /// Counts up each time something lands or is slapped, for a phone to be felt.
    public private(set) var thumps = 0
    /// Which day it is, for the brush, in his story and in person.
    public var today = 0

    public private(set) var kind = PooType.goodOl
    var speed = 0.0, direction = 1.0
    private var band = 0
    /// When he became this kind, or 0 while the wheel's going too fast for that.
    var settled = 0.0
    /// What's behind him, and what's out on stage with him.
    var tint = Moving(Show.color(of: .goodOl)), props: [Prop] = []
    /// How much of the visitor's name is up.
    var named = Moving(0.0)
    private var landed: PooType?
    private var toured = 0.0, hasToured = false
    private(set) var cues: [Cue] = []
    private var sounds: [Sound] = []
    private var bursts: [Burst] = []
    private(set) var speech = Speech()
    private(set) var me: Actor
    private(set) var guest: Actor?
    /// The one you've just sent, in for the high five.
    private(set) var friend: Actor?
    private var line: [Visitor] = []
    private var lastTouch = 0.0
    private var bore = 0
    private var pokes: [Double] = []
    private var hasSign = false, signAt = -9.0
    private(set) var phase = Phase.on
    private var cast = 0
    private var asleepAt = 0.0
    private var held: Who?
    private var shouted = -9.0, dizzyUntil = 0.0
    private var hasShownOutfit = false, hasBrush = false
    /// When Colin, the toilet brush, is there to be seen, and whether this fling has had its chance of him.
    private var colin: (at: Double, until: Double)?, isFlung = false
    private var missed: String?
    /// What he's asked, while he waits for the answer.
    var question: String?
    public var isWaiting: Bool { question != nil }
    /// Something you ought to know. He gets it said before anybody visits, however long that takes.
    var hint: String?
    /// For the next time the wheel stops, in place of what he'd have said about it. He keeps it until it has been up long enough to read.
    public var special: String?
    /// When the hands meet, while nobody knows yet if it got there, and when the loo is due.
    private var smackAt: Double?, dueAt = 0.0

    public init(seed: Int, isStill: Bool = false, memory: Memory = Memory(), outfit: Outfit = .bare) {
        (self.seed, roll, self.isStill, self.memory, self.outfit) = (Int(Int32(truncatingIfNeeded: seed)), Int32(truncatingIfNeeded: seed), isStill, memory, outfit)
        me = Actor(who: .me, build: Build(size: 118), seed: 0, slow: 0)
        me = actor(.me, Build(size: 118))
    }

    /// Something else on, and never while anybody's looking. He wears them all before any comes round again.
    public mutating func change() { (outfit, hasShownOutfit) = (Outfit.allCases[pick("outfit", of: Outfit.allCases.count)], false) }

    /// You've been away for a while. Off behind his sign he's about to change anyway, or he has and you haven't seen it.
    public mutating func changeWhileAway(at t: Double) {
        // A cape or wings come into view well before he does, so only the very start of his walk back is out of sight.
        let now = stance(me, t), isUnseen = abs(now.x) > 230 || now.seen < 0.05
        if phase == .out, isUnseen || cues.contains(where: { if case .comeBack = $0.go { true } else { false } }) { return }
        change()
    }

    /// If he's to say anything about it, which is once a day.
    mutating func tells(on day: Int) -> Bool {
        defer { memory.said["outfit.day"] = [day] }
        return memory.said["outfit.day"] != [day]
    }

    /// If a fling shows him Colin: one in five does, never two in a day, and only while there's room and things may move.
    private mutating func meetsColin() -> Bool {
        guard !isStill, guest == nil, friend == nil, memory.said["colin.day"]?.contains(today) != true, chance() < 0.2 else { return false }
        memory.said["colin.day"] = [today]
        return true
    }

    // MARK: Chance

    private mutating func chance() -> Double {
        roll = roll &+ 0x6D2B_79F5
        func shift(_ x: Int32, _ by: UInt32) -> Int32 { Int32(bitPattern: UInt32(bitPattern: x) >> by) }
        var t = (roll ^ shift(roll, 15)) &* (1 | roll)
        t = (t &+ (t ^ shift(t, 7)) &* (61 | t)) ^ t
        return Double(UInt32(bitPattern: t ^ shift(t, 14))) / 4_294_967_296
    }

    /// The same number for the same question, every time it's asked.
    static func hash(_ n: Int, _ s: Int) -> Double {
        var x = Int32(truncatingIfNeeded: n) &* 374_761_393 &+ Int32(truncatingIfNeeded: s) &* 668_265_263
        x = (x ^ Int32(bitPattern: UInt32(bitPattern: x) >> 13)) &* 1_274_126_177
        return Double(UInt32(bitPattern: x) ^ (UInt32(bitPattern: x) >> 16)) / 4_294_967_296
    }

    /// Rounded down. A time that's no time at all is 0, where `Int` would crash.
    static func whole(_ x: Double) -> Int { x.isFinite ? Int(clamp(x.rounded(.down), -1e9, 1e9)) : 0 }

    /// Any that hasn't been picked since the rest were.
    private mutating func pick(_ key: String, of count: Int) -> Int {
        var said = memory.said[key] ?? [], left = (0..<count).filter { !said.contains($0) }
        if left.isEmpty {
            let last = said.last
            (said, left) = ([], (0..<count).filter { $0 != last || count < 2 })
        }
        let one = left[Int(chance() * Double(left.count))]
        memory.said[key] = said + [one]
        return one
    }

    public mutating func pick(_ key: String, _ list: [String]) -> String { list.isEmpty ? "" : list[pick(key, of: list.count)] }
    private mutating func pickNoise(_ noise: Noise) -> String { pick("noise.\(noise)", Lines.noises[noise] ?? ["Hm."]) }

    // MARK: Small doings

    private mutating func actor(_ who: Who, _ build: Build) -> Actor {
        cast += 1
        return Actor(who: who, build: build, seed: cast * 977 + seed, slow: 0.22 + 0.1 * Double(cast % 3))
    }

    var all: [Actor] { [me, guest, friend].compactMap { $0 } }
    func one(_ who: Who) -> Actor? {
        switch who {
        case .me: me
        case .guest: guest
        case .friend: friend
        }
    }
    mutating func alter(_ who: Who, _ go: (inout Actor) -> Void) {
        switch who {
        case .me: go(&me)
        case .guest: if guest != nil { go(&guest!) }
        case .friend: if friend != nil { go(&friend!) }
        }
    }
    /// Whoever's with him.
    private var partner: Who { guest != nil ? .guest : .friend }
    func other(than who: Who) -> Actor? { who == .me ? guest ?? friend : me }

    private mutating func start(_ who: Who, _ act: Act, _ t: Double, _ more: (inout Doing) -> Void = { _ in }) {
        guard let actor = one(who) else { return }
        let now = stance(actor, t), (from, shift) = leaving(actor, t)
        var doing = Doing(act: act, at: t, x0: now.x)
        more(&doing)
        (doing.being, doing.woundAt, doing.wound) = (kind, t, act == .tumble ? Self.short(now.spin) / Self.over(who) : 0)
        alter(who) {
            ($0.from, $0.doing, $0.shift) = (from, doing, shift)
            if [.home, .run, .tumble, .walk].contains(act) { $0.looking = nil }
        }
    }
    private mutating func hit(_ who: Who, _ t: Double, _ by: Double) { alter(who) { $0.hits = $0.hits.filter { t - $0.at < 2 } + [Jolt(at: t, by: by)] } }
    private mutating func nod(_ who: Who, _ t: Double, _ by: Double) { alter(who) { $0.nods = $0.nods.filter { t - $0.at < 2 } + [Jolt(at: t, by: by)] } }
    private mutating func see(_ who: Who, _ t: Double, _ to: Gaze, _ lasts: Double = 1.4) {
        guard let actor = one(who) else { return }
        let from = gaze(actor, t)
        alter(who) { $0.looking = Looking(to: to, at: t, until: t + lasts, from: from) }
    }
    private mutating func cue(_ at: Double, _ go: Go, _ group: Group = .none) { cues.append(Cue(at: at, group: group, number: cues.count, go: go)) }
    private mutating func drop(_ groups: Group...) { cues.removeAll { groups.contains($0.group) } }

    private mutating func say(_ t: Double, _ text: String, _ hold: Double = 0) {
        if t < speech.until, hold == 0 { return }
        speech = Speech(text: text, at: t, until: t + hold)
    }
    private mutating func hush() { speech.until = -9 }
    private mutating func noise(_ who: Who, _ t: Double, _ text: String) {
        guard one(who) != nil else { return }
        // One he hasn't finished isn't heard any more, and keeps his name out of the way until this one does.
        // `t` can be half a second from now.
        sounds = sounds.filter { t - $0.at < 2 } + [Sound(who: who, at: t, text: text)]
    }
    private mutating func burst(_ t: Double, _ bit: Bit, _ count: Int, _ x: Double = 0, _ y: Double = 0, _ speed: Double = 1) {
        let seed = Int(chance() * 1e6)
        bursts = bursts.filter { t - $0.at < 1.6 } + [Burst(at: t, bit: bit, count: isStill ? min(count, 4) : count, x: x, y: y, speed: speed, seed: seed)]
    }
    private static func fill(_ line: String, _ name: String) -> String { line.replacing("{n}", with: name) }

    // MARK: What happens to them

    /// Curtain up. He comes on a different way in different outfits. Asleep, it's the night and you've crept in on him.
    public mutating func enter(at t: Double, saying line: String, for hold: Double = 2.6, asleep: Bool = false) {
        doEnter(at: t, saying: line, for: hold, asleep: asleep)
        smoothly(t) { _ in }
    }
    private mutating func doEnter(at t: Double, saying line: String, for hold: Double, asleep: Bool) {
        (cues, guest, friend, self.line, phase, hasSign, settled, landed) = ([], nil, nil, [], .on, false, t + 0.9, kind)
        (lastTouch, bore, pokes, held, band, speed) = (t, 0, [], nil, 0, 0)
        (question, hint, smackAt) = (nil, nil, nil)
        (hasShownOutfit, hasToured, hasBrush) = (false, false, memory.brushDay != today)
        (colin, isFlung) = (nil, false)
        (me.pulled, me.doing, me.from, me.looking, me.shift) = (nil, Doing(), nil, nil, nil)
        (tint, props) = (Moving(Self.color(of: kind)), [])
        hush()
        if asleep {
            (me.doing.act, phase, asleepAt) = (.sleep, .asleep, t - 9)
            return say(t, line)
        }
        let (how, hits, home, talks): (Act, Double, Double, Double) = switch outfit {
        case .cape, .halo: (.fly, 0.85, 1.4, 0.7)
        case .snorkel, .plunger, .bow, .duck, .pirate: (.peek, 1.4, 1.9, 0.3)
        case .shades, .tash, .cowboy, .topHat: (.slide, 0.6, 1.3, 0.5)
        default: (.drip, 0.5, 1.5, 0.55)
        }
        me.doing = Doing(act: how, at: t)
        cue(t + hits, .landed(how == .drip ? -9 : -4))
        cue(t + home, .home(.me))
        cue(t + talks, .line(line, hold))
        rest(t)
    }

    /// Say it soon, if nobody has touched anything by then.
    public mutating func add(at t: Double, line: String, for hold: Double = 1.5) { cue(t, .line(line, hold), .hello) }

    public mutating func say(at t: Double, _ line: String, for hold: Double = 0) {
        hush()
        say(t, line, hold)
    }

    /// Pals who have been, newest first. They come one at a time, once nobody's touched anything for a moment.
    public mutating func expect(_ list: [Visitor], at t: Double) {
        drop(.coming)
        // Whoever was still to come gets their turn, unless they've been again since.
        line = list + line.filter { old in !list.contains { $0.name == old.name } }
        if !line.isEmpty { cue(t, .nextUp, .coming) }
    }

    /// Whoever's still to come. A nap or a send in the meantime only puts them off.
    private mutating func callNext(_ t: Double) {
        drop(.coming)
        if !line.isEmpty { cue(t, .nextUp, .coming) }
    }

    /// Time goes by, so says again how long ago each of them went.
    public mutating func retell(_ words: (_ at: Double) -> (when: String, brief: String)) {
        for i in line.indices { (line[i].when, line[i].brief) = words(line[i].at) }
        if let went = guest?.went, went != 0 { (guest!.when, guest!.brief) = words(went) }
    }
    /// Somebody's here, or on their way.
    public var hasCompany: Bool { guest != nil || !line.isEmpty }

    mutating func visit(at t: Double, _ list: [Visitor]) {
        line = list
        next(t)
    }

    private mutating func next(_ t: Double) {
        guard phase == .on, !line.isEmpty else { return }
        let visitor = line.removeFirst(), build = Build(visitor.kind), was = stance(me, t), leaves = leaving(me, t)
        drop(.idle, .visit, .hello)
        var new = actor(.guest, build)
        (new.name, new.kind, new.when, new.brief, new.went, new.came) = (visitor.name, visitor.kind, visitor.when, visitor.brief, visitor.at, t)
        new.doing = Doing(act: .walk, at: t, x0: -190, x: Self.spot, lasts: 1.3 / build.pace)
        new.patience = t + 26 + chance() * 16
        guest = new
        let there = t + 1.3 / build.pace
        see(.me, t + 0.15, .other, there - t + 1)
        me.making = Making(face: .surprised, at: t, until: t + 0.8)
        hit(.me, t + 0.1, 3)
        start(.me, .walk, t + 0.25) { ($0.x0, $0.x, $0.lasts) = (was.x, Self.aside, 0.7) }
        // Company makes him smaller, so he sets off from how he was without it.
        (me.from, me.shift) = leaves
        if build.stomps { for i in 1..<4 { cue(t + Double(i) * 0.45 / build.pace, .thud, .visit) } }
        cue(there, .greet, .visit)
        cue(there + 0.9, .gossip(visitor), .visit)
        lastTouch = t
    }

    /// What they do when nothing's going on: fidget, get on with each other, get bored and in the end nod off.
    private mutating func rest(_ t: Double) {
        drop(.idle)
        guard phase == .on else { return }
        cue(t + (guest == nil ? 5 : 3.2) + chance() * 3, .fidget, .idle)
        if let guest { cue(max(t + 3.5, guest.patience), .bye, .idle) }
        cue(lastTouch + 13, .bored(1), .idle)
        cue(lastTouch + 27, .bored(2), .idle)
        cue(lastTouch + 45, .nap, .idle)
    }

    /// Something was touched. True if that only woke him.
    @discardableResult public mutating func touch(at t: Double) -> Bool { smoothly(t) { $0.doTouch(at: t) } }
    private mutating func doTouch(at t: Double) -> Bool {
        let wasAsleep = phase == .asleep
        lastTouch = t
        if let guest { self.guest?.patience = min(guest.came + 75, max(guest.patience, t + 12)) }
        if wasAsleep {
            phase = .on
            hush()
            say(t, pick("wake", Lines.wake), 1.4)
            start(.me, .poke, t) { $0.pull = .oops }
            hit(.me, t, 5)
            cue(t + 0.7, .home(.me))
            see(.me, t, .you, 2)
            if let missed { cue(t + 2, .missed(missed), .idle) }
            missed = nil
            if let question { cue(t + 2, .question(question)) }
            sayHint(t + 2.5)
            callNext(t + 4)
        }
        drop(.hello)
        rest(t)
        return wasAsleep
    }

    /// Where a finger is, for them to look at.
    public mutating func finger(at t: Double, _ x: Double, _ y: Double) {
        for a in all where a.doing.act != .sleep { see(a.who, t, .at(Point(x, y)), 1.2) }
    }

    /// The wheel's turning, this fast in degrees a second and on this kind. No speed is stopped.
    public mutating func turn(at t: Double, to kind: PooType, speed: Double, clockwise: Bool, by degrees: Double = 0) { smoothly(t) { $0.doTurn(at: t, to: kind, speed: speed, clockwise: clockwise, by: degrees) } }
    private mutating func doTurn(at t: Double, to kind: PooType, speed: Double, clockwise: Bool, by degrees: Double = 0) {
        toured += degrees
        for who in [Who.me, .guest] {
            guard let wound = one(who).map({ wound($0.doing, t) }) else { continue }
            alter(who) { ($0.doing.wound, $0.doing.woundAt) = (wound, max(t, $0.doing.woundAt)) }
        }
        let was = band, isNew = kind != self.kind
        if isNew {
            self.kind = kind
            nod(.me, t, clockwise ? 60 : -60)
            nod(.guest, t + 0.08, clockwise ? 70 : -70)
        }
        let now = speed > 820 ? 4 : speed > 330 ? 3 : speed > 150 ? 2 : speed > 1 ? 1 : 0
        (self.speed, band) = (speed, now)
        if speed > 1 { direction = clockwise ? 1 : -1 }
        if now > 0 { lastTouch = t }
        if now <= 2 { isFlung = false }
        // He's never there once it has stopped, even if a finger stopped it.
        if now <= 1, let there = colin { colin = (there.at, min(there.until, t)) }
        // Turned slowly, he's each kind as you reach it. Any quicker and he'd never get there. On his way in, that waits for him.
        if now >= 2 { settled = 0 } else if speed < 100, isNew || settled == 0 { settled = max(t, settled) } else if isNew { settled = 0 }
        // Without a move to carry him over, he drops what he's doing to be the next one. Being dizzy still comes first.
        if isNew, isStill, now < 2, phase == .on, me.doing.act != .home, me.doing.act != .tumble { start(.me, .home, t) }
        guard now != was, phase != .out, phase != .asleep else { return }
        if now >= 2, phase != .on { stop(t) }
        let pair = [Who.me, .guest].filter { one($0) != nil }
        if now >= 2 {
            drop(.visit, .idle)
            let act: Act = now == 4 || was == 4 && now == 3 ? .tumble : .run
            for who in pair where one(who)?.doing.act != act { start(who, act, t + (who == .me ? 0 : 0.13)) }
            if now == 4, !isFlung {
                isFlung = true
                if meetsColin() {
                    (colin, shouted) = ((t, t + 1), t)
                    hush()
                    say(t, Lines.seesBrush, 0.6)
                }
            }
            if now >= 3, was < 3, t - shouted > 2.6 {
                shouted = t
                hush()
                say(t, now == 4 ? pick("fly", Lines.fly) : pick("run", Lines.run), 0.6)
                if guest != nil { noise(.guest, t + 0.5, pickNoise(.spun)) }
            }
            if now == 4 { shouted = t }
        }
        if was == 4 && now < 4 || now <= 2 && me.doing.act == .tumble {
            if now <= 2 { dizzy(t) }
        } else if now < 2, was >= 2 {
            for who in pair { start(who, .home, t + (who == .me ? 0 : 0.2)) }
        }
    }

    private mutating func dizzy(_ t: Double) {
        dizzyUntil = t + 2.3
        hush()
        say(t, pick("dizzy", Lines.dizzy), 1.4)
        (memory.wasSpun, toured) = (true, 0)
        for who in [Who.me, .guest] where one(who) != nil {
            start(who, .dizzy, t)
            cue(t + (who == .me ? 2.3 : 3.1), .home(who), .dizzy)
        }
        if guest != nil { cue(t + 3.3, .laugh, .dizzy) }
    }

    /// It's stopped on one.
    public mutating func land(at t: Double) { smoothly(t) { $0.doLand(at: t) } }
    private mutating func doLand(at t: Double) {
        let was = landed
        landed = kind
        // He's been at it since the wheel got there, unless that's a while ago.
        if settled == 0 || !(0...2).contains(t - settled) { settled = t }
        rest(t)
        if special != nil, phase == .on, !isWaiting {
            return t < dizzyUntil ? cue(dizzyUntil + 0.15, .special, .dizzy) : saySpecial(t)
        }
        guard phase == .on, t >= dizzyUntil, was != kind else { return }
        hit(.me, t, isHeavy ? -2 : -2.2)
        if let guest {
            hit(.guest, t + guest.slow, isHeavy ? -7 : -3)
            if isHeavy { noise(.guest, t + 0.3, "Oof!") }
        }
        if abs(toured) >= 360, !hasToured {
            (hasToured, toured) = (true, 0)
            return say(t, pick("tour", Lines.tour), 1.5)
        }
        if let was, let next = Lines.next[Pair(was, kind)] {
            let key = "next.\(was.rawValue).\(kind.rawValue)", isNew = memory.said[key] == nil
            if isNew || chance() < 0.35 {
                memory.said[key] = [0]
                return say(t, next)
            }
        }
        if let guest, chance() < 0.45, let both = Lines.both[kind] { return say(t, Self.fill(pick("both.\(kind.rawValue)", both), guest.name)) }
        say(t, pick("land.\(kind.rawValue)", Lines.land[kind] ?? Lines.poke))
    }

    /// Whoever's under the finger.
    func who(at t: Double, _ x: Double, _ y: Double) -> Who? {
        for a in [guest, friend, me].compactMap({ $0 }) {
            let s = stance(a, t)
            guard s.seen >= 0.3 else { continue }
            // While one place gives way to another, he's in either.
            let isHit = ([s] + s.past.filter { $0.opacity >= 0.3 }).contains { s in
                abs(x - s.x) < s.h * 0.42 * (a.who == .me ? 1 : 1.25) && y > s.y - s.h * 1.08 && y < s.y + 8
            }
            if isHit { return a.who }
        }
        return nil
    }

    public mutating func poke(at t: Double, _ x: Double, _ y: Double) { smoothly(t) { $0.doPoke(at: t, x, y) } }
    private mutating func doPoke(at t: Double, _ x: Double, _ y: Double) {
        let hitOne = who(at: t, x, y) ?? (phase == .out ? nil : .me)
        if touch(at: t) { return }
        finger(at: t, x, y)
        if phase == .out {
            if hitOne == .guest { pokeGuest(t) }
            return
        }
        if phase == .send {
            for a in all { hit(a.who, t, -6) }
            return burst(t, .paper, 8)
        }
        if hitOne == .guest { return pokeGuest(t) }
        if hitOne == .friend { return hit(.friend, t, -6) }
        if t - (pokes.last ?? -9) > 2.6 { pokes = [] }
        pokes.append(t)
        thumps += 1
        memory.wasPoked = true
        let n = pokes.count, now = stance(me, t), scale = now.h / Self.height
        // Where on him it was, in his own measure.
        let (bx, by) = (Self.feet.x + (x - now.x) / scale, Self.feet.y + (y - now.y) / scale)
        if !isHeavy {
            let pull: Pull = n == 1 ? [.oops, .giggle, .you, .shy][Int(chance() * 4)] : [.oops, .giggle, .you, .shy, .giggle, .huff][min(5, n - 1)]
            start(.me, .poke, t) { $0.pull = pull }
            cue(t + 1.1, .home(.me), .poke)
        }
        hit(.me, t, isHeavy ? -2 : -8)
        nod(.me, t, bx > 92 ? -160 : 160)
        let bit = Self.scene(kind).bit
        burst(t, bit, bit == .boom ? 5 : 7, now.x, now.y - now.h * 0.5)
        hush()
        // Company notices.
        if guest != nil {
            see(.guest, t + 0.12, .other, 1.6)
            if n == 2 || n == 4 { cue(t + 0.25, .snigger, .poke) }
            if n == 5 { cue(t + 0.3, .joinIn, .poke) }
        }
        if n >= 10 {
            pokes = []
            return leave(t)
        }
        if n == 6 || n == 8 { return say(t, n == 6 ? "Right. That’s enough." : "I’m warning you.", 0.7) }
        func isIn(_ cx: Double) -> Bool { let (dx, dy) = ((bx - cx) / 22, (by - 99) / 28); return dx * dx + dy * dy < 1 }
        if isIn(61) || isIn(122) {
            me.shutUntil = t + 0.7
            return say(t, pick("eye", Lines.eye))
        }
        let own = Lines.outfits[outfit]?.poke ?? ""
        if by < 38 { return say(t, [.roll, .plunger, .crown, .party, .chef, .pirate, .topHat, .cowboy, .duck, .graduate, .woolly, .viking, .halo].contains(outfit) ? own : pick("hair", Lines.hair)) }
        if !hasShownOutfit {
            hasShownOutfit = true
            return say(t, own)
        }
        if isHeavy, chance() < 0.5 { return say(t, "Was that you? Tickled.") }
        say(t, pick("poke", Lines.poke))
    }

    private mutating func pokeGuest(_ t: Double) {
        guard var a = guest else { return }
        a.pokes += 1
        guest?.pokes = a.pokes
        thumps += 1
        let n = a.pokes, now = stance(a, t)
        drop(.visit, .poke)
        hit(.guest, t, -8)
        nod(.guest, t, n % 2 == 1 ? 150 : -150)
        burst(t, Self.scene(a.kind).bit, 5, now.x, now.y - now.h * 0.5, 0.6)
        noise(.guest, t + 0.06, pickNoise(.poked))
        hush()
        if phase == .out {
            start(.guest, .poke, t) { $0.pull = .shy }
            return cue(t + 0.8, .home(.guest), .poke)
        }
        if n == 3 {
            let behind = isHeavy ? -80.0 : 66
            start(.guest, .walk, t) { ($0.x, $0.lasts, $0.runs, $0.face) = (behind, 0.5, true, .surprised) }
            cue(t + 0.5, .hid, .poke)
            say(t, Lines.hide[0], 1.2)
            start(.me, .poke, t + 0.2) { $0.pull = .huff }
            cue(t + 3, .home(.me), .poke)
            return cue(t + 3.6, .unhide, .poke)
        }
        if n >= 6 {
            say(t, Self.fill(pick("scared", Lines.scared), a.name), 2)
            cue(t + 0.35, .flee, .poke)
            start(.me, .poke, t + 0.4) { $0.pull = .shy }
            see(.me, t + 0.4, .other, 1)
            return cue(t + 2, .home(.me), .poke)
        }
        start(.guest, .poke, t) { $0.pull = n == 1 ? .oops : n == 2 ? .giggle : .shy }
        cue(t + 1, .home(.guest), .poke)
        see(.guest, t, .you, 1.2)
        if !isHeavy {
            see(.me, t + 0.15, .other, 0.7)
            start(.me, .poke, t + 0.55) { $0.pull = n % 2 == 1 ? .tut : .giggle }
            cue(t + 2.1, .home(.me), .poke)
        }
        say(t, Self.fill(pick("guest", Lines.guest), a.name))
    }

    /// Somebody's being stretched: where the finger went down, then how far it has gone.
    public mutating func grab(at t: Double, _ x: Double, _ y: Double) { held = phase == .out || phase == .send ? nil : who(at: t, x, y) }

    public mutating func pull(at t: Double, _ dx: Double, _ dy: Double) {
        guard let held else { return }
        alter(held) { $0.pulled = Pulled(x: Self.clamp(dx, -70, 70), y: Self.clamp(dy, -80, 60), isHeld: true, at: t) }
        for a in all where a.who != held {
            see(a.who, t, .other, 0.8)
            alter(a.who) { $0.making = Making(face: .surprised, at: t, until: t + 0.5) }
        }
    }

    public mutating func letGo(at t: Double) { smoothly(t) { $0.doLetGo(at: t) } }
    private mutating func doLetGo(at t: Double) {
        guard let who = held else { return }
        held = nil
        guard one(who)?.pulled != nil else { return }
        alter(who) { ($0.pulled!.isHeld, $0.pulled!.at) = (false, t) }
        touch(at: t)
        hush()
        if who == .me {
            say(t, pick("pull", Lines.pull))
            if guest != nil { cue(t + 0.3, .snigger, .poke) }
        } else {
            noise(who, t, "Boing!")
            say(t, Self.fill(pick("guestPulled", Lines.guestPulled), one(who)?.name ?? ""))
        }
        guard let now = one(who).map({ stance($0, t) }) else { return }
        burst(t, .star, 5, now.x, now.y - now.h * 0.5)
    }

    /// Ten pokes, and he's off. Company has to run the place.
    private mutating func leave(_ t: Double) {
        drop(.idle, .visit, .poke, .chat)
        phase = .out
        say(t, "I’m off.", 1.2)
        start(.me, .walk, t) { ($0.x, $0.lasts, $0.runs, $0.face) = (240, 0.8, true, .proud) }
        if guest != nil {
            start(.guest, .home, t)
            see(.guest, t, .other, 1.5)
            cue(t + 1.5, .shrug, .out)
            cue(t + 2.6, .inCharge, .out)
        }
        let back = t + (guest == nil ? 3.3 : 4.6)
        cue(t + 0.9, .sign(true), .out)
        cue(back, .sign(false), .out)
        cue(back, .comeBack, .out)
        cue(back + 1.4, .back, .out)
    }

    /// Back at once, if something needs him.
    private mutating func fetch(_ t: Double) {
        if phase == .out {
            (hasSign, signAt, phase) = (false, t, .on)
            start(.me, .home, t)
        }
        drop(.out)
    }

    /// It's on its way to your pals. A high five for the one you've just made, or from whoever's here already, and then down
    /// he goes for the loo to catch. Logged with nobody told, he only cheers. With no signal nobody celebrates: it goes down
    /// with him, to wait.
    ///
    /// `isSure` is false when nobody knows yet whether it will get there. Then they have the high five and wait for
    /// ``sent(at:saying:waits:)``, as he'd look daft saying it was delivered.
    public mutating func send(at t: Double, saying line: String, toNobody: Bool = false, waits: Bool = false, isSure: Bool = true) { smoothly(t) { $0.doSend(at: t, saying: line, toNobody: toNobody, waits: waits, isSure: isSure) } }
    private mutating func doSend(at t: Double, saying line: String, toNobody: Bool = false, waits: Bool = false, isSure: Bool = true) {
        touch(at: t)
        fetch(t)
        drop(.idle, .visit, .poke, .send, .dawdle, .coming, .chat, .climb, .leaving)
        (smackAt, dueAt) = (nil, t + (toNobody ? 1.9 : waits ? 2.7 : 2.25))
        hush()
        phase = .send
        if toNobody {
            start(.me, .cheer, t)
            burst(t, .paper, 26)
            say(t, line, 1.5)
            return cue(t + 1.6, .down(false), .send)
        }
        if guest == nil {
            var new = actor(.friend, Build(kind))
            (new.kind, new.came, new.doing) = (kind, t, Doing(act: .pop, at: t, x0: -54))
            friend = new
            burst(t + 0.1, Self.scene(kind).bit, 6, -54, 60, 0.6)
        }
        let pal = partner
        if waits {
            see(.me, t + 0.3, .at(Point(40, -160)), 1.2)
            see(pal, t + 0.3, .at(Point(-10, -160)), 1.2)
            cue(t + 0.8, .noSignal(line), .send)
            return cue(t + 2.4, .down(pal == .friend), .send)
        }
        cue(t + 0.45, .slap(pal), .send)
        see(.me, t, .other, 2)
        see(pal, t, .other, 2)
        cue(t + 0.45, .slap(.me), .send)
        cue(t + 0.95, .smack(isSure ? line : nil), .send)
        if isSure { return cue(t + 1.95, .down(false), .send) }
        smackAt = t + 0.95
        cue(t + 2.6, .dawdle, .dawdle)
    }

    /// It got there, or it's waiting for a signal, so down he goes. How long until the loo should come up to catch him: he's
    /// in the air by then.
    public mutating func sent(at t: Double, saying line: String, waits: Bool = false) -> Double { smoothly(t) { $0.doSent(at: t, saying: line, waits: waits) } }
    private mutating func doSent(at t: Double, saying line: String, waits: Bool = false) -> Double {
        guard phase == .send else { return 0 }
        guard let smack = smackAt else { return max(0, dueAt - t) }
        let at = max(t, smack + 0.01)
        smackAt = nil
        drop(.dawdle)
        cue(at, waits ? .noSignal(line) : .line(line, 1.5), .send)
        cue(at + (waits ? 1.6 : 1), .down(waits && guest == nil), .send)
        dueAt = at + (waits ? 1.9 : 1.3)
        return dueAt - t
    }

    /// You're back from the loo, or want a new one.
    public mutating func again(at t: Double) { smoothly(t) { $0.doAgain(at: t) } }
    private mutating func doAgain(at t: Double) {
        guard phase == .send else { return }
        // The loo has been over him, whether or not he got as far as jumping in.
        change()
        if me.doing.act == .jump {
            return climb(t, pick("climb", Lines.climb))
        }
        stop(t)
        start(.me, .home, t)
        start(.guest, .home, t)
        rest(t)
    }

    private mutating func jump(_ t: Double, both: Bool) {
        guard phase != .out else { return }
        drop(.send, .dawdle, .idle)
        phase = .send
        start(.me, .jump, t)
        cue(t + 0.62, .plop(both), .send)
        guard one(partner) != nil else { return }
        if both { return start(partner, .jump, t + 0.3) }
        start(partner, .over, t + 0.35)
        see(partner, t + 0.3, .other, 1.4)
        cue(t + 1.4, .seeYou, .send)
    }

    private mutating func climb(_ t: Double, _ line: String) {
        drop(.send, .dawdle, .climb)
        phase = .on
        start(.me, .climb, t)
        me.from = nil
        hit(.me, t + 0.75, 5)
        burst(t + 0.3, .drop, 9, 0, 70)
        if guest != nil {
            see(.guest, t, .other, 1.5)
            start(.guest, .cheer, t + 0.5)
            cue(t + 1.6, .home(.guest))
        }
        if friend != nil {
            start(.friend, .walk, t) { ($0.x, $0.lasts, $0.runs) = (-190, 0.7, true) }
            cue(t + 0.7, .offNow, .leaving)
        }
        cue(t + 0.7, .line(line, 1.4))
        cue(t + 1.2, .home(.me))
        callNext(t + 4)
        rest(t + 1)
    }

    private mutating func stop(_ t: Double) {
        drop(.climb, .send, .dawdle, .poke, .dizzy)
        phase = .on
        callNext(t + 3)
        if friend != nil {
            start(.friend, .walk, t) { ($0.x, $0.lasts, $0.runs, $0.face) = (-190, 0.6, true, .surprised) }
            cue(t + 0.6, .offNow, .leaving)
        }
        if me.doing.act == .jump || me.doing.act == .climb { me.from = nil }
    }

    /// Something's brewing.
    public mutating func warn(at t: Double) { smoothly(t) { $0.doWarn(at: t) } }
    private mutating func doWarn(at t: Double) {
        // It can go while you're writing for something else.
        if phase == .write { phase = .on }
        touch(at: t)
        fetch(t)
        drop(.visit, .poke)
        hush()
        say(t, pick("warn", Lines.warn), 2.2)
        for a in all {
            hit(a.who, t, -5)
            start(a.who, .panic, t + (a.who == .me ? 0 : 0.35))
            if a.who != .me { cue(t + 3, .home(a.who), .poke) }
        }
        cue(t + 2.6, .isItSafe(true), .poke)
        if guest != nil { noise(.guest, t + 0.4, "AAAH!") }
    }

    /// You've started or finished writing your own words.
    public mutating func write(at t: Double, _ on: Bool) { smoothly(t) { $0.doWrite(at: t, on) } }
    private mutating func doWrite(at t: Double, _ on: Bool) {
        touch(at: t)
        fetch(t)
        drop(.visit, .poke, .chat)
        for a in all { start(a.who, on ? .write : .home, t + (a.who == .me ? 0 : 0.3)) }
        phase = on ? .write : .on
        if on {
            hush()
            say(t, pick("write", Lines.write))
        }
        rest(t)
    }

    /// They read along, and sometimes it's funny.
    public mutating func typed(at t: Double, _ count: Int) {
        lastTouch = t
        for a in all { see(a.who, t, .at(Point(Double(count % 14) * 10 - 70, -150)), 1.6) }
        guard count > 0, count % 9 == 0 else { return }
        let who: Who = count % 18 != 0 && guest != nil ? .guest : .me
        alter(who) { $0.making = Making(face: .laugh, at: t, until: t + 1) }
        hit(who, t, -5)
        if who == .guest { noise(who, t, pickNoise(.laugh)) }
    }

    public mutating func wrote(at t: Double) { smoothly(t) { $0.doWrote(at: t) } }
    private mutating func doWrote(at t: Double) {
        hush()
        say(t, pick("wrote", Lines.wrote))
        for a in all {
            start(a.who, .poke, t + (a.who == .me ? 0 : 0.25)) { $0.pull = .giggle }
            cue(t + (a.who == .me ? 1 : 1.4), .home(a.who), .poke)
        }
    }

    // MARK: What comes next, in its own time

    /// When something will next happen by itself. Call ``tick(at:)`` then, or any time.
    public var nextChange: Double { cues.map(\.at).min() ?? .infinity }

    public mutating func tick(at t: Double) {
        for _ in 0..<60 {
            guard let next = cues.indices.filter({ cues[$0].at <= t }).min(by: { (cues[$0].at, cues[$0].number) < (cues[$1].at, cues[$1].number) }) else {
                if cues.isEmpty, phase == .on, band == 0 { rest(t) }
                finishSpecial(t)
                return
            }
            let cue = cues.remove(at: next)
            finishSpecial(cue.at)
            smoothly(cue.at) { $0.go(cue.go, cue.at) }
        }
    }

    private mutating func go(_ what: Go, _ t: Double) {
        let isFree = phase == .on && band == 0
        switch what {
        // He has asked something, and it isn't to be talked over.
        case .line(let text, let hold): if !isWaiting { say(t, text, hold) }
        case .question(let text): if isWaiting { say(at: t, text, for: 60) }
        case .hint: sayHint(t, isDue: true)
        case .special: if isFree, !isWaiting, t >= dizzyUntil { saySpecial(t) }
        case .landed(let by):
            hit(.me, t, by)
            burst(t, by < -6 ? .star : .cloud, by < -6 ? 6 : 3, 0, 56)
        case .home(let who):
            // While you write they read along, so that's what they go back to.
            if phase == .write { return start(who, .write, t) }
            if phase != .out && phase != .asleep && band < 2 || who != .me { start(who, .home, t) }
        case .thud:
            hit(.me, t, 4)
            hit(.guest, t, -3)
        case .greet:
            guard guest != nil else { return }
            start(.guest, .hi, t)
            start(.me, .hi, t + 0.2)
            see(.guest, t, .other, 1)
            see(.me, t, .other, 1)
            noise(.guest, t + 0.1, pickNoise(.hi))
        case .gossip(let visitor):
            guard guest != nil else { return }
            start(.me, .tell, t)
            start(.guest, .home, t)
            see(.me, t, .you, 4)
            see(.guest, t, .you, 1.7)
            hush()
            say(t, Self.fill(pick("gossip.\(visitor.kind.rawValue)", Lines.gossip[visitor.kind] ?? ["{n} went."]), visitor.name), 3.6)
            cue(t + 1.7, .overheard, .visit)
            cue(t + 3.8, .home(.me), .visit)
            rest(t + 3)
        // He's just worked out he's being talked about.
        case .overheard:
            guard let guest else { return }
            see(.guest, t, .other, 1.6)
            start(.guest, .poke, t) {
                $0.pull = switch guest.kind {
                case .perfect, .giant, .brick: .huff
                case .gassy, .stanky, .watery, .splash, .baby: .shy
                default: .giggle
                }
            }
            noise(.guest, t, pickNoise(.heard))
            see(.me, t + 0.5, .other, 0.7)
            cue(t + 1.3, .home(.guest), .visit)
        case .fidget:
            if isFree, me.doing.act == .home { fidget(t) }
            if phase == .on { cue(t + (guest == nil ? 5 : 5.5) + chance() * 4, .fidget, .idle) }
        case .reply(let reply):
            guard isFree, one(reply.who) != nil else { return }
            start(reply.who, reply.act, t) { ($0.pull, $0.side, $0.isFar) = (reply.pull, reply.side, reply.isFar) }
            if let text = reply.noise { noise(reply.who, t, text) }
            if reply.hit != 0 { hit(reply.who, t, reply.hit) }
            if let to = reply.see { see(reply.who, t, to, reply.seeFor) }
            if let till = reply.till { cue(t + till, .home(reply.who), .chat) }
        case .bored(let n):
            guard isFree, !isWaiting, bore < n else { return }
            bore = n
            bored(t)
            hit(.me, t, 3)
        case .nap:
            guard isFree, me.doing.act == .home else { return cue(t + 3, .nap, .idle) }
            (phase, asleepAt) = (.asleep, t)
            drop(.idle, .chat, .visit)
            start(.me, .yawn, t)
            cue(t + 1.3, .nod)
            guard guest != nil else { return }
            see(.guest, t + 0.6, .other, 1.6)
            cue(t + 2.4, .shh)
        case .nod:
            guard phase == .asleep else { return }
            start(.me, .sleep, t)
            hush()
            say(t, "Zzz…")
        case .shh:
            guard phase == .asleep, guest != nil else { return }
            start(.guest, .shh, t)
            see(.guest, t, .you, 1.4)
            noise(.guest, t + 0.1, "Shh.")
            cue(t + 1.7, .tiptoe)
        case .tiptoe:
            guard let guest else { return }
            missed = guest.name
            start(.guest, .walk, t) { ($0.x, $0.lasts, $0.sneaks) = (-190, 2.6, true) }
            cue(t + 2.6, .gone, .leaving)
        case .missed(let name): if isFree { say(t, Self.fill(pick("missed", Lines.missed), name), 2) }
        case .bye:
            guard let guest else { return }
            guard isFree, t >= guest.patience - 0.01 else {
                if phase == .on { cue(max(t + 2, guest.patience), .bye, .idle) }
                return
            }
            drop(.idle, .chat)
            start(.guest, .yawn, t)
            see(.me, t + 0.3, .other, 1.4)
            cue(t + 1.5, .byeWave, .visit)
        case .byeWave:
            guard let guest else { return }
            start(.guest, .hi, t)
            see(.guest, t, .other, 1)
            start(.me, .hi, t + 0.3)
            see(.me, t, .other, 2)
            say(t + 0.2, Self.fill(pick("bye", Lines.bye), guest.name), 2.2)
            cue(t + 1.1, .off, .visit)
        case .off:
            guard let guest else { return }
            let lasts = 1.4 / guest.build.pace
            start(.guest, .walk, t) { ($0.x, $0.lasts) = (-190, lasts) }
            cue(t + 0.5, .home(.me), .visit)
            cue(t + lasts, .gone, .leaving)
        case .gone:
            let leaves = leaving(me, t)
            if let guest, guest.doing.act == .walk, guest.doing.x < -100 { self.guest = nil }
            guard phase == .on else { return }
            start(.me, .home, t)
            (me.from, me.shift) = leaves
            callNext(t + 1.6)
            rest(t)
        case .nextUp:
            // Asleep, he isn't to be disturbed: waking asks again.
            if phase == .asleep { return }
            if isFree, !isWaiting, hint == nil, guest == nil, t - lastTouch > 2 { next(t) } else { callNext(t + 2) }
        case .laugh:
            guard guest != nil, isFree else { return }
            start(.guest, .poke, t) { $0.pull = .giggle }
            start(.me, .poke, t + 0.2) { $0.pull = .giggle }
            see(.guest, t, .other, 1)
            see(.me, t, .other, 1)
            cue(t + 1.1, .home(.guest))
            cue(t + 1.3, .home(.me))
            noise(.guest, t, "Hee!")
        // One way, then the other.
        case .isItSafe(let isFirst):
            start(.me, .peer, t) { $0.side = isFirst ? -1 : 1 }
            cue(t + 1.1, isFirst ? .isItSafe(false) : .home(.me), .poke)
        case .snigger:
            guard guest != nil, isFree else { return }
            start(.guest, .poke, t) { $0.pull = .giggle }
            noise(.guest, t, pickNoise(.laugh))
            see(.guest, t, .other, 1)
            see(.me, t + 0.2, .other, 0.6)
            cue(t + 1, .home(.guest), .poke)
        // Everybody's poking him, so why not.
        case .joinIn:
            guard guest != nil, isFree, !isHeavy else { return }
            start(.guest, .nudge, t)
            hit(.me, t + 0.2, -5)
            nod(.me, t + 0.2, 130)
            see(.me, t + 0.3, .other, 1)
            noise(.guest, t, "Boop!")
            cue(t + 0.7, .home(.guest), .poke)
        case .hid:
            let behind = isHeavy ? -80.0 : 66
            start(.guest, .hide, t) { $0.x = behind }
            see(.guest, t, .you, 3)
        case .unhide:
            start(.guest, .walk, t) { ($0.x, $0.lasts) = (Self.spot, 0.9) }
            cue(t + 0.9, .home(.guest), .poke)
        case .flee:
            guest?.pokes = 0
            start(.guest, .walk, t) { ($0.x, $0.lasts, $0.runs, $0.face) = (-190, 0.6, true, .surprised) }
            cue(t + 0.6, .gone, .leaving)
        case .sign(let on):
            (hasSign, signAt) = (on, t)
            guard on else { return }
            hush()
            say(t, "…")
        case .shrug:
            start(.guest, .shrug, t)
            see(.guest, t, .you, 1.2)
            noise(.guest, t + 0.1, "Hm.")
        // With him gone, somebody has to run the place.
        case .inCharge:
            start(.guest, .cheer, t)
            see(.guest, t, .you, 2)
            noise(.guest, t + 0.1, "Ta-da!")
        case .comeBack:
            change()
            me.doing = Doing(act: .walk, at: t, x0: 240, x: guest == nil ? 0 : Self.aside, lasts: 1, face: .proud)
            me.from = nil
            guard guest != nil else { return }
            start(.guest, .poke, t) { $0.pull = .shy }
            see(.guest, t, .other, 1)
            see(.me, t + 0.4, .other, 1.2)
        case .back:
            phase = .on
            hush()
            say(t, pick("back", Lines.back), 1.2)
            hit(.me, t, 4)
            for a in all { start(a.who, .home, t) }
            rest(t)
        case .slap(let who): start(who, .slap, t)
        case .smack(let line):
            thumps += 1
            for a in all { hit(a.who, t, -5) }
            // Where their hands meet, which is lower when he's smaller.
            burst(t, .paper, 30, 0, 62 - 102 * tall / 108, 1.2)
            if let line { say(t, line, 1.5) }
            noise(partner, t, "SMACK!")
        // It's taking its time.
        case .dawdle:
            guard phase == .send, smackAt != nil else { return }
            say(at: t, pick("sending", Lines.sending))
            for a in all {
                start(a.who, .peer, t + (a.who == .me ? 0 : 0.3)) { $0.side = a.who == .me ? 1 : -1 }
                cue(t + (a.who == .me ? 1.6 : 1.9), .home(a.who), .dawdle)
            }
            cue(t + 5, .dawdle, .dawdle)
        case .noSignal(let line):
            for a in all {
                start(a.who, .shrug, t + (a.who == .me ? 0 : 0.15))
                see(a.who, t, .other, 0.9)
            }
            say(t, line, 1.5)
        case .down(let both): jump(t, both: both)
        case .plop(let both):
            burst(t, .drop, 12, 0, 84, 0.9)
            if both { return }
            hit(partner, t, -4)
            noise(partner, t + 0.1, "Plop.")
        case .seeYou:
            let pal = partner
            guard one(pal) != nil else { return }
            start(pal, .hi, t) { $0.isFar = true }
            see(pal, t, .you, 1)
            noise(pal, t, pal == .guest ? "Bye!" : "I’m off!")
            cue(t + 0.9, .friendOff, .send)
        case .friendOff:
            start(partner, .walk, t) { ($0.x, $0.lasts, $0.runs, $0.face) = (-190, 0.9, true, .laugh) }
            cue(t + 0.9, .friendGone, .send)
        case .offNow: friend = nil
        case .friendGone: (guest, friend) = (nil, nil)
        }
    }

    private mutating func saySpecial(_ t: Double) {
        guard let line = special else { return }
        let hold = 3.0
        drop(.hello)
        // Company waits till he's done.
        for i in cues.indices {
            switch (cues[i].group, cues[i].go) {
            case (.visit, _), (.leaving, _), (.coming, _), (.chat, .line): cues[i].at += hold
            default: break
            }
        }
        rest(t)
        say(at: t, line, for: hold)
        start(.me, .cheer, t)
        cue(t + 1.6, .home(.me), .poke)
    }

    private mutating func finishSpecial(_ t: Double) {
        if speech.text == special, speech.until > speech.at, t >= speech.at + 2 { special = nil }
    }

    private mutating func sayHint(_ t: Double, isDue: Bool = false) {
        guard let hint else { return }
        drop(.hint)
        // Asleep, he says it when he wakes.
        if isDue, phase == .asleep { return }
        guard isDue, phase == .on, band == 0, !isWaiting, guest == nil, t >= speech.until, t - speech.at > 1.5 else { return cue(isDue ? t + 1.5 : t, .hint, .hint) }
        self.hint = nil
        say(at: t, hint, for: 3.5)
    }
    mutating func ask(from t: Double, _ question: String) {
        self.question = question
        cue(t, .question(question))
    }
    mutating func say(from t: Double, hint: String) {
        self.hint = hint
        sayHint(t)
    }

    /// Little things nobody asked for.
    private mutating func fidget(_ t: Double) {
        func later(_ show: inout Show, _ at: Double, _ who: Who, _ act: Act, _ more: (inout Reply) -> Void = { _ in }) {
            var reply = Reply(who: who, act: act)
            more(&reply)
            show.cue(t + at, .reply(reply), .chat)
        }
        if isHeavy {
            guard guest != nil else { return }
            later(&self, 0, .guest, .peer) { ($0.till, $0.see) = (1.6, .other) }
            return see(.me, t + 0.4, .other, 1.4)
        }
        guard let guest, guest.doing.act == .home else {
            let k = pick("fidget", of: 6)
            if k == 5 { return hit(.me, t, 9) }
            start(.me, [.scratch, .peer, .tap, .stretch, .peer][k], t) { $0.side = k == 4 ? 1 : -1 }
            return cue(t + 1.5, .home(.me), .chat)
        }
        switch pick("both", of: 6) {
        // An elbow, and one back.
        case 0:
            start(.guest, .nudge, t)
            see(.guest, t, .other, 1)
            later(&self, 0.18, .me, .bump) { ($0.hit, $0.see) = (-4, .other) }
            later(&self, 0.7, .guest, .home)
            later(&self, 1.1, .me, .nudge) { $0.see = .other }
            later(&self, 1.28, .guest, .bump) { ($0.hit, $0.noise) = (-7, "Oof!") }
            later(&self, 1.7, .me, .poke) { ($0.pull, $0.till) = (.giggle, 0.9) }
            later(&self, 2, .guest, .poke) { ($0.pull, $0.till, $0.noise) = (.giggle, 1, "Hee!") }
        // He copies everything yours does.
        case 1:
            start(.me, .hi, t) { $0.isFar = true }
            see(.me, t, .you, 1)
            later(&self, 0.35, .guest, .hi) { $0.isFar = true }
            see(.guest, t, .other, 1.2)
            later(&self, 1.4, .me, .tap) { ($0.see, $0.seeFor) = (.other, 1) }
            later(&self, 1.8, .guest, .tap) { ($0.see, $0.seeFor) = (.other, 0.8) }
            later(&self, 2.8, .me, .poke) { ($0.pull, $0.till, $0.see) = (.huff, 1.2, .other) }
            later(&self, 3.2, .guest, .poke) { ($0.pull, $0.till) = (.huff, 1) }
        // Who'll laugh first?
        case 2:
            start(.me, .stare, t)
            start(.guest, .stare, t + 0.2)
            see(.me, t, .other, 3.4)
            see(.guest, t, .other, 3.4)
            let (loser, winner): (Who, Who) = chance() < 0.5 ? (.guest, .me) : (.me, .guest)
            later(&self, 3, loser, .poke) { ($0.pull, $0.till, $0.noise) = (.giggle, 1.1, loser == .guest ? "Hee!" : nil) }
            later(&self, 3.2, winner, .cheer) { ($0.till, $0.noise) = (1, winner == .guest ? "Ha!" : nil) }
        case 3:
            start(.guest, .dance, t)
            see(.me, t, .other, 1)
            later(&self, 0.9, .me, .dance) { ($0.see, $0.seeFor) = (.you, 2) }
            later(&self, 3.6, .guest, .home)
            later(&self, 3.8, .me, .home)
        // He whispers something, and yours tells you.
        case 4:
            start(.guest, .shh, t)
            see(.guest, t, .other, 1.6)
            see(.me, t, .other, 1.2)
            noise(.guest, t + 0.2, "Psst.")
            later(&self, 1.3, .me, .poke) { ($0.pull, $0.till, $0.see, $0.seeFor) = (.oops, 2.4, .you, 2) }
            later(&self, 1.6, .guest, .poke) { ($0.pull, $0.till, $0.see) = (.shy, 1.3, .you) }
            cue(t + 1.4, .line(pick("heSays", Lines.heSays), 1.6), .chat)
        // What's that up there?
        default:
            see(.me, t, .at(Point(40, -160)), 2)
            see(.guest, t + 0.4, .at(Point(-10, -160)), 2)
            later(&self, 2.1, .me, .shrug) { ($0.till, $0.see) = (0.9, .other) }
            later(&self, 2.5, .guest, .shrug) { ($0.till, $0.see) = (0.9, .other) }
        }
    }

    private mutating func bored(_ t: Double) {
        if !memory.wasPoked {
            memory.wasPoked = true
            return say(t, Lines.hint[0])
        }
        if !memory.wasSpun {
            memory.wasSpun = true
            return say(t, Lines.hint[1])
        }
        if let guest { return say(t, Self.fill(pick("company", Lines.company), guest.name)) }
        if hasBrush {
            say(t, Lines.brush[memory.brush % Lines.brush.count], 2.5)
            (hasBrush, memory.brush, memory.brushDay) = (false, (memory.brush + 1) % Lines.brush.count, today)
            return
        }
        say(t, pick("idle", Lines.idle))
    }

    // MARK: Reading it. Nothing below changes anything.

    /// Where somebody's looking, as how far their pupils are from the middle.
    private func gaze(_ a: Actor, _ t: Double) -> Point {
        let now = stance(a, t), eyes = now.y - now.h * 0.55
        func toward(_ to: Gaze) -> Point {
            switch to {
            case .you: return Point(0, 0)
            case .other:
                guard let other = other(than: a.who) else { return Point(0, 0) }
                let his = stance(other, t)
                return Point(Self.clamp((his.x - now.x) / 9, -6, 6), Self.clamp((his.y - his.h * 0.55 - eyes) / 12, -5, 6))
            case .at(let p): return Point(Self.clamp((p.x - now.x) / 24, -6, 6), Self.clamp((p.y - eyes) / 20, -7, 7))
            }
        }
        func glide(_ from: Point, _ to: Point, _ e: Double) -> Point { Point(from.x + (to.x - from.x) * e, from.y + (to.y - from.y) * e) }
        if let look = a.looking, t >= look.at, t < look.until { return glide(look.from, toward(look.to), 1 - Self.fade(16 * (t - look.at))) }
        if let look = now.look { return look }
        // Left to themselves, their eyes wander: mostly to you, sometimes to each other, sometimes up at the wheel.
        let length = 2.1 + Self.hash(a.seed, 3) * 0.9, n = Self.whole(t / length)
        func glance(_ n: Int) -> Point {
            let r = Self.hash(n, a.seed)
            if r < 0.5 { return Point(0, 0) }
            if r < 0.8, other(than: a.who) != nil { return toward(.other) }
            return [Point(6, -4), Point(-6, -4), Point(-5, 1), Point(5, 1)][Int(Self.hash(n, a.seed + 7) * 4)]
        }
        return glide(glance(n - 1), glance(n), 1 - Self.fade(18 * (t - Double(n) * length)))
    }

    private func blinks(_ a: Actor, _ t: Double) -> Bool {
        if a.shutUntil > t { return true }
        if a.doing.act == .stare { return false }
        let length = 3.1 + Self.hash(a.seed, 5), n = Self.whole(t / length), u = t - Double(n) * length
        let at = 0.4 + Self.hash(n, a.seed + 11) * (length - 1)
        return u > at && u < at + 0.12 || Self.hash(n, a.seed + 13) < 0.18 && u > at + 0.24 && u < at + 0.35
    }

    /// Somebody at a moment, with every wobble in.
    struct Figure: Sendable, Equatable {
        var who: Who
        /// Nothing for how he stands now, and a name of its own for each way he stood before.
        var layer = ""
        var x, y, h, sx, sy, spin, nod, skew, opacity: Double
        var pose: Pose
        var face: Face
        var look: Point
        var blinks: Bool
    }

    /// Every way he's to be seen standing, the newest last.
    func figures(_ a: Actor, _ t: Double) -> [Figure] {
        let layers = stance(a, t).layers
        return layers.enumerated().map { i, one in
            var f = figure(a, t, as: one)
            if i < layers.count - 1 { f.layer = "~\(layers.count - 1 - i)" }
            return f
        }
    }

    func figure(_ a: Actor, _ t: Double, as one: Stance? = nil) -> Figure {
        let now = one ?? stance(a, t)
        var squash = 1.0, nod = 0.0
        for hit in a.hits where t > hit.at && t - hit.at < 2 { squash += hit.by / 20.5 * Self.wobble(t - hit.at, 20.5) }
        for one in a.nods where t > one.at && t - one.at < 2 { nod += one.by / 16 * Self.wobble(t - one.at, 16) }
        if isStill { (squash, nod) = (1 + (squash - 1) * 0.3, 0) }
        squash = Self.clamp(squash, 0.55, 1.5)
        var (px, py) = (0.0, 0.0)
        if let pulled = a.pulled {
            let u = t - pulled.at, q = pulled.isHeld ? 1 : u < 2 ? Self.springs(u) : 0
            (px, py) = (pulled.x * q, pulled.y * q)
        }
        let breath = 1 + (isStill ? 0 : Self.breath(t, Self.hash(a.seed, 9), a.seed) * (a.doing.act == .sleep ? 0.024 : 0.012))
        let scale = now.h / Self.height, tall = 1 - py / 150 * (py < 0 ? 1 : 0.7)
        var face = now.face
        if let making = a.making, t >= making.at, t < making.until, ![.sleep, .run, .tumble].contains(a.doing.act) { face = making.face }
        let look = gaze(a, t)
        return Figure(who: a.who, x: now.x, y: now.y, h: now.h, sx: scale / max(0.4, squash * tall * breath).squareRoot(), sy: scale * squash * tall * breath, spin: now.spin, nod: nod,
                      skew: -px * 0.42, opacity: now.opacity, pose: now.pose, face: face,
                      look: Point((look.x + 0.5).rounded(.down), (look.y + 0.5).rounded(.down)), blinks: blinks(a, t))
    }

    /// Whose name goes over the visitor, the little noises, and what's in the air, for ``frame(at:)``.
    var heardNow: [Sound] { sounds }
    var flying: [Burst] { bursts }
    var signs: (on: Bool, at: Double) { (hasSign, signAt) }
    /// How much of Colin is in view, from 0 to 1.
    func colin(_ t: Double) -> Double {
        guard let colin, !isStill, guest == nil else { return 0 }
        return min(Self.ease((t - colin.at) / 0.12), 1 - Self.ease((t - colin.until) / 0.15))
    }
    func sleepiness(_ t: Double) -> Double { phase == .asleep ? Self.ease((t - asleepAt - 1) / 1.2) : 0 }

    /// Nothing's going on but breathing and blinking, so it can be drawn less often.
    public func isQuiet(at t: Double) -> Bool {
        band == 0 && phase != .send && phase != .out && held == nil && t - lastTouch > 2 && t >= speech.at
            && t - tint.at > 0.7 && !props.contains { t - $0.there.at < 0.7 }
            && !sounds.contains { t - $0.at < 1 } && !bursts.contains { t - $0.at < 1.4 }
            && all.allSatisfy { a in
                [.home, .sleep].contains(a.doing.act) && t - a.doing.at > 1 && a.shift.map { t - $0.at > 0.7 } ?? true && !(a.hits + a.nods).contains { t - $0.at < 2 } && a.pulled.map { t - $0.at > 2 } ?? true
            }
    }

    /// He's on his way to the loo, or in it, until ``again(at:)``.
    public var isInTheLoo: Bool { phase == .send }

    /// He's been asleep long enough for the phone to rest too. Nothing changes until he's touched.
    public func isFastAsleep(at t: Double) -> Bool { phase == .asleep && guest == nil && cues.isEmpty && t - asleepAt > 12 }
}
