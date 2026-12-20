import SwiftUI

/// A burst of emoji raining down: text drawn by the system font, never images.
struct EmojiConfetti: View {
    let symbols: [String]
    var count = 42
    @State private var start = Date()
    @State private var pieces: [Piece] = []

    struct Piece {
        var symbol: String
        var x: Double
        var delay: Double
        var speed: Double
        var drift: Double
        var spin: Double
        var size: Double
    }

    var body: some View {
        TimelineView(.animation) { timeline in
            Canvas { context, size in
                let t = timeline.date.timeIntervalSince(start)
                for piece in pieces {
                    let local = t - piece.delay
                    guard local > 0 else { continue }
                    let y = -40 + piece.speed * local + 260 * local * local
                    guard y < size.height + 60 else { continue }
                    let x = piece.x * size.width + sin(local * 3 + piece.drift) * 24
                    var copy = context
                    copy.translateBy(x: x, y: y)
                    copy.rotate(by: .degrees(piece.spin * local))
                    copy.opacity = min(1, max(0, 2.6 - local))
                    copy.draw(Text(piece.symbol).font(.system(size: piece.size)), at: .zero)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear {
            start = Date()
            pieces = (0..<count).map { _ in
                Piece(symbol: symbols.randomElement() ?? "💩", x: .random(in: 0.04...0.96), delay: .random(in: 0...0.6),
                      speed: .random(in: 60...220), drift: .random(in: 0...6), spin: .random(in: -220...220), size: .random(in: 22...40))
            }
        }
    }
}
