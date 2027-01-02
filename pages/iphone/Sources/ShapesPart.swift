import OuroA2UI
import OuroApp
import OuroHX
import SwiftUI

/// `App.Shapes` in pages/parts/App.Shapes.json: the shapes under How'd it go?
struct ShapesPart: View {
    let part: OuroScreenPartContent

    @Environment(\.ouroColors) private var colors
    @ScaledMetric(relativeTo: .subheadline) private var textSize = 1.0

    private func list(_ name: String) -> [String] { part.node.props[name]?.array?.compactMap(\.string) ?? [] }

    var body: some View {
        let names = list("names"), drawings = list("drawings"), chosen = part.node.props["chosen"]?.string
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 42 * max(1, textSize)), spacing: 6)], spacing: 6) {
            ForEach(Array(list("options").enumerated()), id: \.element) { index, option in
                Button { part.emit("pick", ["option": .string(option)]) } label: {
                    VStack(spacing: 4) {
                        Outline(drawing: drawings[index]).fill(colors.primary).aspectRatio(Outline.box.width / Outline.box.height, contentMode: .fit).frame(maxWidth: 64).padding(.horizontal, 2)
                        Text(option).font(.subheadline.weight(.semibold)).foregroundStyle(colors.foreground)
                    }
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity)
                    .background(colors.primary.opacity(option == chosen ? 0.2 : 0), in: .rect(cornerRadius: 12))
                    .background(colors.card, in: .rect(cornerRadius: 12))
                    .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(option == chosen ? colors.primary : colors.border, lineWidth: 2) }
                    .contentShape(.rect)
                }
                .buttonStyle(.ouroPress)
                .accessibilityLabel(names[index])
                .accessibilityAddTraits(option == chosen ? .isSelected : [])
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(part.node.props["label"]?.string ?? "")
    }
}

/// An SVG path of M, L, C and Z, filling its box.
private struct Outline: Shape {
    static let box = CGSize(width: 42, height: 32)
    let drawing: String

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let scanner = Scanner(string: drawing)
        func point() -> CGPoint {
            let x = scanner.scanDouble() ?? 0, y = scanner.scanDouble() ?? 0
            return CGPoint(x: rect.minX + x / Self.box.width * rect.width, y: rect.minY + y / Self.box.height * rect.height)
        }
        while let step = scanner.scanCharacter() {
            switch step {
            case "M": path.move(to: point())
            case "L": path.addLine(to: point())
            case "C":
                let first = point(), second = point()
                path.addCurve(to: point(), control1: first, control2: second)
            case "Z": path.closeSubpath()
            default: return path
            }
        }
        return path
    }
}
