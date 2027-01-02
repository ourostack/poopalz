#if canImport(Darwin)
import Darwin
#elseif canImport(Android)
import Android
#elseif canImport(Glibc)
import Glibc
#elseif canImport(WASILibc)
import WASILibc
#endif

/// What a frame of the little show is made of: paths, emoji and words, back to front. Plain numbers only, so an iPhone, an
/// Android phone and a web page can each draw them with a few lines of their own.
extension Show {
    public struct Point: Sendable, Equatable {
        public var x, y: Double
        public init(_ x: Double, _ y: Double) { (self.x, self.y) = (x, y) }
    }

    /// `x' = a·x + c·y + tx` and `y' = b·x + d·y + ty`, as SVG, Core Graphics and Android all have it.
    public struct Transform: Sendable, Equatable {
        public var a = 1.0, b = 0.0, c = 0.0, d = 1.0, tx = 0.0, ty = 0.0
        public init() {}
        init(_ a: Double, _ b: Double, _ c: Double, _ d: Double, _ tx: Double, _ ty: Double) { (self.a, self.b, self.c, self.d, self.tx, self.ty) = (a, b, c, d, tx, ty) }

        static func move(_ x: Double, _ y: Double) -> Transform { Transform(1, 0, 0, 1, x, y) }
        static func scale(_ x: Double, _ y: Double) -> Transform { Transform(x, 0, 0, y, 0, 0) }
        static func skewX(_ degrees: Double) -> Transform { Transform(1, 0, tan(degrees * .pi / 180), 1, 0, 0) }
        static func turn(_ degrees: Double, about x: Double = 0, _ y: Double = 0) -> Transform {
            let (c, s) = (cos(degrees * .pi / 180), sin(degrees * .pi / 180))
            return Transform(c, s, -s, c, x - c * x + s * y, y - s * x - c * y)
        }
        /// The second happens first, so it reads from the outside in.
        static func * (l: Transform, r: Transform) -> Transform {
            Transform(l.a * r.a + l.c * r.b, l.b * r.a + l.d * r.b, l.a * r.c + l.c * r.d, l.b * r.c + l.d * r.d,
                      l.a * r.tx + l.c * r.ty + l.tx, l.b * r.tx + l.d * r.ty + l.ty)
        }
        func callAsFunction(_ p: Point) -> Point { Point(a * p.x + c * p.y + tx, b * p.x + d * p.y + ty) }
    }

    public struct Path: Sendable, Equatable {
        public enum Step: Sendable, Equatable { case move(Point), line(Point), curve(Point, Point, Point), close }
        public var steps: [Step] = []

        init(steps: [Step]) { self.steps = steps }

        /// Path data in the one form `Art` is written in: M, L, C and Z, all absolute.
        init(_ data: String) {
            var command: Character = "Z", number = "", numbers: [Double] = []
            func end(_ steps: inout [Step]) {
                if let value = Double(number) { numbers.append(value) }
                number = ""
                let p = stride(from: 0, to: numbers.count - 1, by: 2).map { Point(numbers[$0], numbers[$0 + 1]) }
                switch command {
                case "M" where p.count == 1: steps.append(.move(p[0]))
                case "L" where p.count == 1: steps.append(.line(p[0]))
                case "C" where p.count == 3: steps.append(.curve(p[0], p[1], p[2]))
                default: break
                }
            }
            for character in data {
                switch character {
                case "M", "L", "C", "Z":
                    end(&steps)
                    (command, numbers) = (character, [])
                    if character == "Z" { steps.append(.close) }
                case " ":
                    if let value = Double(number) { numbers.append(value) }
                    number = ""
                default: number.append(character)
                }
            }
            end(&steps)
        }

        static func line(_ a: Point, _ b: Point) -> Path { Path(steps: [.move(a), .line(b)]) }

        /// Round part of an oval, in as many curves as it needs.
        static func arc(_ x: Double, _ y: Double, _ rx: Double, _ ry: Double, from: Double = 0, to: Double = 2 * .pi, closed: Bool = true) -> Path {
            let count = max(1, Int(((to - from) / (.pi / 2) - 1e-6).rounded(.up))), turn = (to - from) / Double(count), k = 4 / 3 * tan(turn / 4)
            func at(_ angle: Double, _ along: Double = 0) -> Point {
                Point(x + rx * (cos(angle) - along * sin(angle)), y + ry * (sin(angle) + along * cos(angle)))
            }
            var steps: [Step] = [.move(at(from))]
            for i in 0..<count {
                let start = from + Double(i) * turn
                steps.append(.curve(at(start, k), at(start + turn, -k), at(start + turn)))
            }
            return Path(steps: closed ? steps + [.close] : steps)
        }

        static let everywhere = Path("M-150 -150L150 -150L150 150L-150 150Z")
    }

    public struct Color: Sendable, Equatable {
        /// Red, green and blue, as in 0xFF8800.
        public var hex: UInt32
        public var opacity: Double
        public init(_ hex: UInt32, _ opacity: Double = 1) { (self.hex, self.opacity) = (hex, opacity) }
    }

    /// Gradients are measured in the shape's own numbers, before its transform.
    public enum Paint: Sendable, Equatable {
        public struct Stop: Sendable, Equatable { public var at: Double, color: Color }
        case flat(Color)
        case linear([Stop], from: Point, to: Point)
        case radial([Stop], center: Point, radius: Double)
    }

    /// Always with round ends and corners. As wide as it says before the transform.
    public struct Stroke: Sendable, Equatable { public var color: Color, width: Double }

    /// Put its transform on, then fill, then stroke.
    public struct Shape: Sendable, Equatable {
        /// The same one from frame to frame.
        public var id: String
        public var path: Path
        public var fill: Paint?
        public var stroke: Stroke?
        public var transform = Transform()
        public var opacity = 1.0
        /// Only what's inside this shows. In the same numbers as `path`.
        public var clip: Path?
    }

    /// An emoji or a word, centred on its own zero, for the phone's own fonts.
    public struct Text: Sendable, Equatable {
        public var id: String
        public var text: String
        public var size: Double
        public var color: Color
        /// Round the letters, behind them.
        public var outline: Stroke?
        public var transform = Transform()
        public var opacity = 1.0
    }

    public enum Item: Sendable, Equatable { case shape(Shape), text(Text) }

    /// Part of a drawing that stays the same, or goes on moving in a small way of its own.
    struct Piece: Sendable {
        enum Motion: Sendable { case bob, rise, rain, flick, turn, boom, wave }
        enum What: Sendable { case path(Path, fill: Color?, stroke: Stroke?), emoji(String, size: Double) }
        var what: What
        var place = Transform()
        var opacity = 1.0
        var moves: Motion?
        var early = 0.0

        static func path(_ data: String, fill: UInt32? = nil, stroke: UInt32? = nil, width: Double = 0, opacity: Double = 1, fillOpacity: Double = 1,
                         moves: Motion? = nil, early: Double = 0) -> Piece {
            Piece(what: .path(Path(data), fill: fill.map { Color($0, fillOpacity) }, stroke: stroke.map { Stroke(color: Color($0), width: width) }), opacity: opacity, moves: moves, early: early)
        }

        static func emoji(_ emoji: String, x: Double, y: Double, size: Double, turned: Double = 0, moves: Motion? = nil, early: Double = 0) -> Piece {
            Piece(what: .emoji(emoji, size: size), place: .move(x, y) * .turn(turned), moves: moves, early: early)
        }

        /// There and back, easing at both ends.
        private static func sway(_ t: Double, _ length: Double) -> Double { (1 - cos(t / length * .pi)) / 2 }

        func item(_ id: String, in outer: Transform, at t: Double, still: Bool, opacity outerOpacity: Double = 1) -> Item {
            var (at, seen) = (Transform(), opacity)
            if let moves, !still {
                let t = t + early
                func round(_ length: Double) -> Double { let u = t / length; return u - u.rounded(.down) }
                switch moves {
                case .bob: at = .move(0, -6 * Self.sway(t, 2.4))
                case .rise: (at, seen) = (.move(0, 8 - 20 * round(2)), opacity * min(1, 5 * round(2)) * (1 - round(2)) * 1.2)
                case .rain: (at, seen) = (.move(4 - 8 * round(0.9), -14 + 28 * round(0.9)), opacity * min(1, 5 * round(0.9), 4 * (1 - round(0.9))))
                case .flick: at = .move(0, 12) * .scale(1 + 0.08 * Self.sway(t, 0.35), 1 + 0.18 * Self.sway(t, 0.35)) * .move(0, -12)
                case .turn: at = .turn(360 * round(30))
                case .boom: at = .scale(1 + 0.08 * Self.sway(t, 0.5), 1 + 0.08 * Self.sway(t, 0.5))
                // A whole wave along, so it comes round to where it began.
                case .wave: at = .move(56 * round(5.2) - 28, 0)
                }
            }
            let transform = outer * place * at
            switch what {
            case .path(let path, let fill, let stroke):
                return .shape(Shape(id: id, path: path, fill: fill.map { .flat($0) }, stroke: stroke, transform: transform, opacity: seen * outerOpacity))
            case .emoji(let emoji, let size):
                return .text(Text(id: id, text: emoji, size: size, color: Color(0), transform: transform, opacity: seen * outerOpacity))
            }
        }
    }
}
