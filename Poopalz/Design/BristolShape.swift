import PoopalzCore
import SwiftUI

/// Each Bristol type as a simple original drawing: lumps, sausages, a snake, blobs, fluff and a puddle. Not photos.
struct BristolShape: View {
    let type: BristolType
    var color: Color = Palette.accent

    var body: some View {
        Canvas { context, size in
            let w = size.width, h = size.height
            let shading = GraphicsContext.Shading.color(color)
            switch type {
            case .one:
                // Separate hard lumps.
                for (x, y, r) in [(0.18, 0.55, 0.11), (0.42, 0.42, 0.12), (0.66, 0.58, 0.1), (0.86, 0.44, 0.09)] {
                    context.fill(Path(ellipseIn: CGRect(x: w * x - h * r, y: h * y - h * r, width: h * r * 2, height: h * r * 2)), with: shading)
                }
            case .two:
                // A lumpy sausage: overlapping lumps in a row.
                for i in 0..<6 {
                    let x = 0.14 + Double(i) * 0.145
                    let r = i.isMultiple(of: 2) ? 0.2 : 0.17
                    context.fill(Path(ellipseIn: CGRect(x: w * x - h * r, y: h * 0.5 - h * r, width: h * r * 2, height: h * r * 2)), with: shading)
                }
            case .three:
                // A sausage with cracks.
                let body = Path(roundedRect: CGRect(x: w * 0.06, y: h * 0.32, width: w * 0.88, height: h * 0.36), cornerRadius: h * 0.18)
                context.fill(body, with: shading)
                var cracks = Path()
                for x in [0.28, 0.46, 0.64, 0.8] {
                    cracks.move(to: CGPoint(x: w * x, y: h * 0.33))
                    cracks.addLine(to: CGPoint(x: w * (x + 0.025), y: h * 0.45))
                }
                context.stroke(cracks, with: .color(Palette.cream), style: StrokeStyle(lineWidth: max(1.5, h * 0.035), lineCap: .round))
            case .four:
                // Smooth and soft, like a snake.
                var snake = Path()
                snake.move(to: CGPoint(x: w * 0.08, y: h * 0.6))
                snake.addCurve(to: CGPoint(x: w * 0.92, y: h * 0.42), control1: CGPoint(x: w * 0.35, y: h * 0.1), control2: CGPoint(x: w * 0.6, y: h * 0.95))
                context.stroke(snake, with: shading, style: StrokeStyle(lineWidth: h * 0.3, lineCap: .round))
            case .five:
                // Soft blobs with clear edges.
                for (x, y, rw, rh) in [(0.2, 0.52, 0.16, 0.13), (0.48, 0.45, 0.18, 0.14), (0.77, 0.55, 0.15, 0.12)] {
                    context.fill(Path(ellipseIn: CGRect(x: w * x - w * rw / 2 * 1.2, y: h * y - h * rh * 1.2, width: w * rw * 1.2, height: h * rh * 2.4)), with: shading)
                }
            case .six:
                // Mushy, fluffy pieces with ragged edges.
                for (cx, cy, r) in [(0.28, 0.5, 0.26), (0.6, 0.46, 0.3), (0.84, 0.58, 0.18)] {
                    context.fill(Self.fluff(center: CGPoint(x: w * cx, y: h * cy), radius: h * r), with: shading)
                }
            case .seven:
                // Watery: a puddle with ripples.
                var puddle = Path()
                puddle.move(to: CGPoint(x: w * 0.06, y: h * 0.62))
                for i in 0..<6 {
                    let x0 = 0.06 + Double(i) * 0.148
                    puddle.addQuadCurve(to: CGPoint(x: w * (x0 + 0.148), y: h * 0.62),
                                        control: CGPoint(x: w * (x0 + 0.074), y: h * (i.isMultiple(of: 2) ? 0.42 : 0.52)))
                }
                puddle.addQuadCurve(to: CGPoint(x: w * 0.06, y: h * 0.62), control: CGPoint(x: w * 0.5, y: h * 0.86))
                context.fill(puddle, with: .color(color.opacity(0.75)))
                for x in [0.3, 0.62] {
                    context.fill(Path(ellipseIn: CGRect(x: w * x, y: h * 0.24, width: h * 0.1, height: h * 0.14)), with: .color(color.opacity(0.55)))
                }
            }
        }
        .accessibilityHidden(true)
    }

    static func fluff(center: CGPoint, radius: CGFloat) -> Path {
        var path = Path()
        let points = 14
        for i in 0...points {
            let angle = Double(i) / Double(points) * 2 * .pi
            let r = radius * (i.isMultiple(of: 2) ? 1 : 0.72)
            let point = CGPoint(x: center.x + cos(angle) * r, y: center.y + sin(angle) * r * 0.8)
            if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        path.closeSubpath()
        return path
    }
}
