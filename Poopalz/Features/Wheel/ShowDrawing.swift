import PoopalzCore
import SwiftUI

/// Draws a frame of the little show. `PoopalzCore` says what's in it, so nothing here decides anything.
extension GraphicsContext {
    /// With the middle of the window where this context's zero is, and one point to each of its hundred.
    func draw(_ frame: Show.Frame) {
        var window = self
        window.clip(to: Path(Show.window))
        window.fill(Path(Show.window), with: .color(Color(frame.background)))
        for item in frame.items {
            switch item {
            case .shape(let shape): window.draw(shape)
            case .text(let text): window.draw(text)
            }
        }
    }

    private func draw(_ shape: Show.Shape) {
        guard shape.opacity > 0 else { return }
        var here = self
        here.concatenate(CGAffineTransform(shape.transform))
        here.opacity *= shape.opacity
        if let clip = shape.clip { here.clip(to: Path(clip)) }
        let path = Path(shape.path)
        if let fill = shape.fill { here.fill(path, with: Self.shading(fill)) }
        if let stroke = shape.stroke {
            here.stroke(path, with: .color(Color(stroke.color)), style: StrokeStyle(lineWidth: stroke.width, lineCap: .round, lineJoin: .round))
        }
    }

    private func draw(_ text: Show.Text) {
        guard text.opacity > 0 else { return }
        var here = self
        here.concatenate(CGAffineTransform(text.transform))
        here.opacity *= text.opacity
        // Part of the picture, so it grows with the wheel. In very large text it would cover his face.
        let words = SwiftUI.Text(text.text).font(.custom(AvenirNext.face(.heavy), fixedSize: text.size))
        if let outline = text.outline {
            // Round the letters, as SwiftUI can't stroke them.
            let edge = here.resolve(words.foregroundStyle(Color(Show.Color(outline.color.hex))))
            here.drawLayer { layer in
                layer.opacity *= outline.color.opacity
                for i in 0..<8 {
                    let angle = Double(i) * .pi / 4
                    layer.draw(edge, at: CGPoint(x: cos(angle) * outline.width / 2, y: sin(angle) * outline.width / 2))
                }
            }
        }
        here.draw(words.foregroundStyle(Color(text.color)), at: .zero)
    }

    private static func shading(_ paint: Show.Paint) -> Shading {
        func gradient(_ stops: [Show.Paint.Stop]) -> Gradient { Gradient(stops: stops.map { .init(color: Color($0.color), location: $0.at) }) }
        return switch paint {
        case .flat(let color): .color(Color(color))
        case .linear(let stops, let from, let to): .linearGradient(gradient(stops), startPoint: CGPoint(from), endPoint: CGPoint(to))
        case .radial(let stops, let center, let radius): .radialGradient(gradient(stops), center: CGPoint(center), startRadius: 0, endRadius: radius)
        }
    }
}

extension Color {
    init(_ color: Show.Color) { self = Color(hex: color.hex).opacity(color.opacity) }
}

extension CGPoint {
    init(_ point: Show.Point) { self.init(x: point.x, y: point.y) }
}

extension CGAffineTransform {
    init(_ t: Show.Transform) { self.init(a: t.a, b: t.b, c: t.c, d: t.d, tx: t.tx, ty: t.ty) }
}

extension Path {
    init(_ path: Show.Path) {
        self.init()
        for step in path.steps {
            switch step {
            case .move(let p): move(to: CGPoint(p))
            case .line(let p): addLine(to: CGPoint(p))
            case .curve(let a, let b, let p): addCurve(to: CGPoint(p), control1: CGPoint(a), control2: CGPoint(b))
            case .close: closeSubpath()
            }
        }
    }
}
