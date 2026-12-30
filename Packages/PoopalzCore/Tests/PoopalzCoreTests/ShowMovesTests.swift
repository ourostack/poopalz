import Testing
@testable import PoopalzCore

/// Turned slowly, spun fast, stopped or turned back halfway, nothing on the little stage jumps from one frame to the next.
struct ShowMovesTests {
    /// What a drawing covers, near enough: where its corner points end up, and how much of it can be seen.
    private struct Seen { var points: [Show.Point], opacity: Double }

    private static func seen(_ frame: Show.Frame) -> [String: Seen] {
        var all: [String: Seen] = [:]
        for item in frame.items {
            switch item {
            // Faces are swapped behind a blink, and bits fly off.
            case .shape(let shape) where ![".eye", ".mouth", ".tongue", "bit", "shine", "dark"].contains(where: shape.id.contains):
                let points = shape.path.steps.compactMap { step -> Show.Point? in
                    switch step {
                    case .move(let p), .line(let p), .curve(_, _, let p): shape.transform(p)
                    case .close: nil
                    }
                }
                all[shape.id] = Seen(points: points, opacity: shape.opacity)
            case .text(let text) where !text.id.hasPrefix("noise") && !text.id.hasPrefix("bit"):
                all[text.id] = Seen(points: [text.transform(.init(0, 0)), text.transform(.init(text.size, 0))], opacity: text.opacity)
            default: break
            }
        }
        return all
    }

    private static func channels(_ color: Show.Color) -> [Double] { [16, 8, 0].map { Double(color.hex >> $0 & 255) } }

    private struct Watcher {
        var last: Show.Frame? = nil, name: String, isStill: Bool, worst = 0.0
        mutating func look(_ show: Show, _ t: Double) {
            let frame = show.frame(at: t)
            defer { last = frame }
            guard let last else { return }
            let old = ShowMovesTests.seen(last), new = ShowMovesTests.seen(frame)
            for id in Set(old.keys).union(new.keys) {
                let (a, b) = (old[id], new[id]), most = max(a?.opacity ?? 0, b?.opacity ?? 0), blink = abs((a?.opacity ?? 0) - (b?.opacity ?? 0))
                worst = max(worst, blink)
                #expect(blink < 0.2, "\(name): \(id) went from \(a?.opacity ?? 0) to \(b?.opacity ?? 0) at \(t)")
                guard most > 0.08, let a, let b, a.points.count == b.points.count else { continue }
                // A whole wave along looks the same.
                let wave = id.hasPrefix("front.splash") ? 56 * Show.stage.a : 0
                let far = zip(a.points, b.points).map { max(min(abs($0.x - $1.x), wave > 0 ? abs(abs($0.x - $1.x) - wave) : .infinity), abs($0.y - $1.y)) }.max() ?? 0
                worst = max(worst, far)
                #expect(far < 17, "\(name): \(id) jumped \(far) at \(t)")
            }
            let shade = zip(ShowMovesTests.channels(last.background), ShowMovesTests.channels(frame.background)).map { abs($0 - $1) }.max()!
            #expect(shade < 20, "\(name): the colour jumped \(shade) at \(t)")
        }
    }

    enum Way: CaseIterable, Sendable { case slow, quick, back, stops }

    @Test(arguments: ShowTests.kinds, Way.allCases) func nothingJumpsOnTheWayToTheNext(kind: PooType, way: Way) {
        let kinds = ShowTests.kinds, first = kinds.firstIndex(of: kind)!
        for (isStill, isAlone) in [(false, true), (false, false), (true, true), (true, false)] {
            var show = Show(seed: 4, isStill: isStill), watcher = Watcher(name: "\(kind) \(way)\(isStill ? " still" : "")\(isAlone ? "" : " with Felix")", isStill: isStill)
            show.enter(at: 0, saying: "Hi")
            show.turn(at: 0.1, to: kind, speed: 0, clockwise: true)
            show.land(at: 2)
            if !isAlone { show.visit(at: 2.1, [.init(name: "Felix", kind: .goodOl, when: "a while ago", brief: "6m ago")]) }
            var at = first, lands = -1.0
            func step(_ by: Int) -> PooType { at = (at + by + kinds.count) % kinds.count; return kinds[at] }
            for i in 960..<1680 {
                let t = Double(i) / 120, n = i - 960
                show.tick(at: t)
                switch way {
                // A click every second, landing on each.
                case .slow:
                    if n % 120 == 0, n < 600 { show.turn(at: t, to: step(1), speed: 40, clockwise: true, by: 30) }
                    if n % 120 == 40, n < 600 { lands = t }
                case .quick:
                    if n % 6 == 0, n < 200 { show.turn(at: t, to: step(1), speed: 600, clockwise: true, by: 30) }
                    if n == 206 { show.turn(at: t, to: kinds[at], speed: 100, clockwise: true) }
                    if n == 220 { lands = t }
                // One on, and straight back, before he's got there.
                case .back:
                    if n % 180 == 0, n < 540 { show.turn(at: t, to: step(1), speed: 60, clockwise: true, by: 30) }
                    if n % 180 == 16, n < 540 { show.turn(at: t, to: step(-1), speed: 60, clockwise: false, by: 30) }
                    if n % 180 == 30, n < 540 { lands = t }
                case .stops:
                    if n % 90 == 0, n < 540 { show.turn(at: t, to: step(1), speed: 90, clockwise: true, by: 30) }
                    if n % 90 == 8, n < 540 { lands = t }
                }
                if lands == t {
                    show.turn(at: t, to: kinds[at], speed: 0, clockwise: true)
                    show.land(at: t)
                }
                watcher.look(show, t)
            }
            #expect(watcher.worst > 0.01)
        }
    }

    /// With Reduce Motion he fades out and in once, however quickly the wheel stops after the turn.
    @Test(arguments: ShowTests.kinds, [0.05, 0.1, 0.2, 0.3, 0.6]) func theCalmWayFadesOnce(kind: PooType, after: Double) {
        for to in ShowTests.kinds where to != kind {
            var show = Show(seed: 4, isStill: true), goings = 0, last = 1.0, isGoing = false
            show.enter(at: 0, saying: "Hi")
            show.turn(at: 0.1, to: kind, speed: 0, clockwise: true)
            show.land(at: 2)
            show.tick(at: 9)
            show.turn(at: 9, to: to, speed: 60, clockwise: true, by: 30)
            for i in 0..<120 {
                let t = 9 + Double(i) / 60
                if i == Int(after * 60) {
                    show.turn(at: t, to: to, speed: 0, clockwise: true)
                    show.land(at: t)
                }
                show.tick(at: t)
                let now = show.stance(show.me, t).opacity
                if now < last - 0.001, !isGoing { (goings, isGoing) = (goings + 1, true) } else if now > last + 0.001 { isGoing = false }
                last = now
            }
            #expect(goings <= 1 && last > 0.99, "\(kind) to \(to)")
        }
    }
}
