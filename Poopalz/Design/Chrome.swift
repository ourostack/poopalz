import OuroHX
import SwiftUI

// Ari's 2019 chrome: the brown top bar, the quarter-circle "add" button and his line glyphs
// (brand/original/svg: add-button, chevron, magnifier, close).

extension View {
    /// His brown top bar with the title in cream Avenir Heavy. Use inside a `NavigationStack`.
    func poopalzTopBar(_ title: String) -> some View {
        navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(title)
                        .font(.poopalz(.title3, weight: .heavy))
                        .foregroundStyle(Color(hex: 0xFCF5EB))
                        .accessibilityAddTraits(.isHeader)
                }
            }
            .toolbarBackground(Palette.brown, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
    }
}

/// A quarter circle whose square corner sits in a screen corner, as his "add friends" button (`add-button.svg`).
struct QuarterCircle: Shape {
    enum Corner { case bottomLeading, bottomTrailing }
    var corner: Corner = .bottomLeading

    func path(in rect: CGRect) -> Path {
        let radius = min(rect.width, rect.height)
        var path = Path()
        switch corner {
        case .bottomLeading:
            let centre = CGPoint(x: rect.minX, y: rect.maxY)
            path.move(to: centre)
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - radius))
            path.addArc(center: centre, radius: radius, startAngle: .degrees(-90), endAngle: .degrees(0), clockwise: false)
        case .bottomTrailing:
            let centre = CGPoint(x: rect.maxX, y: rect.maxY)
            path.move(to: centre)
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - radius))
            path.addArc(center: centre, radius: radius, startAngle: .degrees(-90), endAngle: .degrees(-180), clockwise: true)
        }
        path.closeSubpath()
        return path
    }
}

/// His square-ended "+" (the `Rectangle 133` layer): 59 long and 10.4 thick on his 172 grid.
struct PlusGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        let side = min(rect.width, rect.height)
        let bar = side * 10.367 / 59.257
        let x = rect.midX - side / 2
        let y = rect.midY - side / 2
        var path = Path()
        path.addRect(CGRect(x: x, y: rect.midY - bar / 2, width: side, height: bar))
        path.addRect(CGRect(x: rect.midX - bar / 2, y: y, width: bar, height: side))
        return path
    }
}

/// His quarter-circle button, flush in a bottom corner, with his "+" placed where he put it.
struct QuarterButton: View {
    let label: String
    var corner: QuarterCircle.Corner = .bottomLeading
    var size: CGFloat = 92
    let action: () -> Void

    @State private var pressed = 0

    var body: some View {
        Button {
            pressed += 1
            action()
        } label: {
            ZStack(alignment: corner == .bottomLeading ? .bottomLeading : .bottomTrailing) {
                QuarterCircle(corner: corner)
                    .fill(Palette.brown)
                    .shadow(color: .black.opacity(0.18), radius: 10, x: corner == .bottomLeading ? 3 : -3, y: -2)
                // His "+" sits 35% in from the straight edge and 35% up from the bottom.
                PlusGlyph()
                    .fill(Color.white)
                    .frame(width: size * 59.257 / 172, height: size * 59.257 / 172)
                    .offset(x: (corner == .bottomLeading ? 1 : -1) * size * (60.37 / 172 - 59.257 / 344),
                            y: -size * (1 - 111.63 / 172 - 59.257 / 344))
            }
            .frame(width: size, height: size)
            .contentShape(QuarterCircle(corner: corner))
        }
        .buttonStyle(.ouroPress)
        .accessibilityLabel(label)
        .sensoryFeedback(.impact(weight: .medium), trigger: pressed)
    }
}

/// His chevron, magnifier and close: one 2.4 stroke on a 28 grid with round caps.
struct LineGlyph: Shape {
    enum Kind { case chevronLeft, chevronRight, magnifier, close }
    var kind: Kind

    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 28
        let o = CGPoint(x: rect.midX - 14 * s, y: rect.midY - 14 * s)
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: o.x + x * s, y: o.y + y * s) }
        var path = Path()
        switch kind {
        case .chevronLeft:
            path.move(to: p(18.4, 5.5)); path.addLine(to: p(9.6, 14)); path.addLine(to: p(18.4, 22.5))
        case .chevronRight:
            path.move(to: p(9.6, 5.5)); path.addLine(to: p(18.4, 14)); path.addLine(to: p(9.6, 22.5))
        case .magnifier:
            path.addEllipse(in: CGRect(origin: p(4.8, 4.8), size: CGSize(width: 14.4 * s, height: 14.4 * s)))
            path.move(to: p(17.3, 17.3)); path.addLine(to: p(23, 23))
        case .close:
            path.move(to: p(7, 7)); path.addLine(to: p(21, 21))
            path.move(to: p(21, 7)); path.addLine(to: p(7, 21))
        }
        return path
    }
}

struct Glyph: View {
    let kind: LineGlyph.Kind
    var size: CGFloat = 22
    var color: Color = Palette.accent

    var body: some View {
        LineGlyph(kind: kind)
            .stroke(color, style: StrokeStyle(lineWidth: 2.4 * size / 28, lineCap: .round, lineJoin: .round))
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// White text on his row colours gets a soft shade so it stays readable on the lighter green and teal.
extension View {
    func onRowColour() -> some View {
        foregroundStyle(.white).shadow(color: .black.opacity(0.22), radius: 1.5, y: 1)
    }
}
