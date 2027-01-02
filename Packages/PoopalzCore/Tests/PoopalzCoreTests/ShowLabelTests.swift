#if canImport(CoreText)
import CoreText
import Foundation
import Testing
@testable import PoopalzRules

/// Whose the visitor is and since when, measured in the font it's drawn in.
struct ShowLabelTests {
    struct Box { var left, right, top, bottom: Double }

    static func box(_ text: Show.Text) -> Box {
        let font = CTFontCreateWithName("AvenirNext-Heavy" as CFString, text.size, nil)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text.text, attributes: [.init(kCTFontAttributeName as String): font]))
        let half = (CTLineGetTypographicBounds(line, nil, nil, nil) * text.transform.a + (text.outline?.width ?? 0)) / 2, tall = text.size * text.transform.d
        return Box(left: text.transform.tx - half, right: text.transform.tx + half, top: text.transform.ty - 0.42 * tall, bottom: text.transform.ty + 0.5 * tall)
    }

    /// Points all along what he's drawn with, and how thick the line is there.
    static func outline(_ frame: Show.Frame) -> [(at: Show.Point, half: Double)] {
        var all: [(Show.Point, Double)] = []
        for case .shape(let shape) in frame.items where (shape.id.hasPrefix("me.") || shape.id.hasPrefix("me~")) && shape.opacity > 0 {
            let at = shape.transform, half = (shape.stroke?.width ?? 0) / 2 * hypot(at.a, at.b)
            var last = Show.Point(0, 0)
            for step in shape.path.steps {
                var (a, b, end) = (last, last, last)
                switch step {
                case .move(let p): last = p; continue
                case .line(let p): (b, end) = (p, p)
                case .curve(let c, let d, let p): (a, b, end) = (c, d, p)
                case .close: continue
                }
                for i in 0...10 {
                    let u = Double(i) / 10, v = 1 - u, (j, k, l, m) = (v * v * v, 3 * v * v * u, 3 * v * u * u, u * u * u)
                    all.append((at(.init(j * last.x + k * a.x + l * b.x + m * end.x, j * last.y + k * a.y + l * b.y + m * end.y)), half))
                }
                last = end
            }
        }
        return all
    }

    /// Every kind he can be, waving, dancing, poked and pulled, with visitors of every size, on a shut Duo's wheel and an open one's.
    @Test(arguments: ShowTests.kinds) func theLabelIsNeverOverHim(kind: PooType) {
        for (name, brief) in [("Felix", "6m ago"), ("Bartholomew", "59m ago"), ("Jo🎉🎉", "yesterday")] {
            for guest in [PooType.goodOl, .giant, .baby, .gassy] {
                var show = Show(seed: 3), seen = 0, waiting = 0
                show.enter(at: 0, saying: "Hi")
                show.turn(at: 1, to: kind, speed: 0, clockwise: true)
                show.land(at: 1)
                show.visit(at: 2, [.init(name: name, kind: guest, when: "a while ago", brief: brief)])
                for i in 10..<150 {
                    let t = Double(i) / 5
                    show.tick(at: t)
                    if i == 60 { show.poke(at: t, 40, 0) }
                    if i == 85 { show.grab(at: t, 40, 20); show.pull(at: t, -60, 0) }
                    if i == 90 { show.letGo(at: t) }
                    if i == 120 { show.send(at: t, saying: "Off you go") }
                    for points in [0.67, 1.02] {
                        let frame = show.frame(at: t, points: points), him = Self.outline(frame)
                        var lines = 0
                        for case .text(let text) in frame.items where text.id.hasPrefix("tag") && text.opacity > 0.02 {
                            let box = Self.box(text)
                            let isClear = him.allSatisfy { $0.at.y + $0.half < box.top || $0.at.y - $0.half > box.bottom || $0.at.x - $0.half > box.right }
                            #expect(isClear, "\(text.text) by \(guest) at \(t) on a wheel of \(points), over his \(show.me.doing.act)")
                            let high = max(abs(box.top), abs(box.bottom)), edge = -(100 * 100 - high * high).squareRoot()
                            #expect(box.left > edge - 1, "\(text.text) is cut by the window at \(edge), from \(box.left)")
                            if text.opacity > 0.9 { lines += 1 }
                        }
                        if i > 20, i < 60, show.me.doing.act == .home { waiting += 1; seen += lines == 2 ? 1 : 0 }
                    }
                }
                // Hiding them would be cheating. Only when he's enormous is there no room, and the widest time is often in the way of his arm.
                #expect(kind == .giant || Double(seen) > (brief == "yesterday" ? 0.45 : 0.7) * Double(waiting), "\(name)’s \(guest): only up for \(seen) of \(waiting)")
            }
        }
    }

    /// Poked enough, a visitor hides behind yours, and his name goes with him.
    @Test func theLabelIsNotLeftOverNobody() {
        var show = Show(seed: 3)
        show.enter(at: 0, saying: "Hi")
        show.turn(at: 1, to: .goodOl, speed: 0, clockwise: true)
        show.land(at: 1)
        show.visit(at: 2, [.init(name: "Felix", kind: .goodOl, when: "a while ago", brief: "6m ago")])
        var hides = false
        for i in 20..<130 {
            let t = Double(i) / 10
            show.tick(at: t)
            if [70, 75, 80].contains(i), let guest = show.guest { show.poke(at: t, show.stance(guest, t).x, 30) }
            guard let guest = show.guest, guest.doing.act == .hide else { continue }
            hides = true
            #expect(!show.frame(at: t).items.contains { if case .text(let text) = $0 { text.id.hasPrefix("tag") && text.opacity > 0 } else { false } })
        }
        #expect(hides)
    }

    /// Company makes yours smaller and moves him over. He gets there, and back, without a jump. When he's enormous he stays where he is.
    @Test(arguments: ShowTests.kinds.filter { $0 != .giant }) func heMakesRoomWithoutAJump(kind: PooType) {
        var show = Show(seed: 3), last: (x: Double, h: Double)?, came = 0.0, left = 0.0
        show.enter(at: 0, saying: "Hi")
        show.turn(at: 1, to: kind, speed: 0, clockwise: true)
        show.land(at: 1)
        show.expect([.init(name: "Felix", kind: .goodOl, when: "a while ago", brief: "6m ago")], at: 5)
        for i in 60..<6000 where left == 0 || Double(i) / 60 < left + 1 {
            let t = Double(i) / 60
            show.tick(at: t)
            if came == 0, show.guest != nil { came = t }
            if came > 0, left == 0, show.guest == nil { left = t }
            let now = show.stance(show.me, t)
            if let last, came > 0, t < came + 1 || left > 0 {
                #expect(abs(now.h - last.h) < 13 && abs(now.x - last.x) < 13, "from \(last) to (\(now.x), \(now.h)) at \(t), with him there from \(came) to \(left)")
            }
            last = (now.x, now.h)
        }
        #expect(came > 0 && left > came)
    }
}
#endif
