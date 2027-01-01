import OuroA2UI
import OuroHX
import SwiftUI

/// `App.Faces` in pages/parts/App.Faces.json, as Poopalz/Features/Play/WhosHere.swift draws it.
struct FacesPart: View {
    let part: OuroScreenPartContent

    @State private var width: CGFloat = 0
    @ScaledMetric(relativeTo: .caption) private var nameHeight: CGFloat = 16
    @Environment(\.ouroColors) private var colors

    private func list(_ name: String) -> [String] { part.node.props[name]?.array?.compactMap(\.string) ?? [] }

    private var people: [Person] {
        let (names, initials, hues, marks, asleep) = (list("names"), list("initials"), list("hues"), list("marks"), Set(list("asleep")))
        return list("seats").enumerated().map { index, seat in
            Person(id: seat, name: names[index], initials: initials[index], hue: Int(hues[index]) ?? 1, mark: marks[index], isAsleep: asleep.contains(seat))
        }
    }

    var body: some View {
        let people = people, isNamed = people.count <= 5
        let side: CGFloat = people.count > 8 ? 34 : isNamed ? 46 : 38, gap: CGFloat = 6
        // A few share the whole row, so there's room for their names.
        let cell = isNamed ? max(side, min(110, (width + gap) / CGFloat(max(1, people.count)) - gap)) : side
        let fits = max(2, Int((width + gap) / (cell + gap)))
        let shown = isNamed || people.count <= fits ? people : Array(people.prefix(fits - 1))
        // As tall for thirty as for one. What it holds can't widen it, because its width says what it holds.
        Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: 50 + nameHeight)
            .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width = $0 }
            .overlay(alignment: .top) {
                HStack(alignment: .top, spacing: gap) {
                    ForEach(shown) { person in
                        VStack(spacing: 2) {
                            circle(person, side: side, isNamed: isNamed)
                            if isNamed {
                                Text(person.name).font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.6).frame(width: cell)
                            }
                        }
                    }
                    if shown.count < people.count {
                        Text("+\(people.count - shown.count)").font(.footnote.weight(.heavy)).lineLimit(1).minimumScaleFactor(0.6).frame(width: side, height: side)
                    }
                }
                .foregroundStyle(colors.foreground)
                .fixedSize()
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(part.node.props["label"]?.string ?? "")
    }

    private func circle(_ person: Person, side: CGFloat, isNamed: Bool) -> some View {
        let hues = [colors.avatar1, colors.avatar2, colors.avatar3, colors.avatar4, colors.avatar5, colors.avatar6, colors.avatar7, colors.avatar8]
        let hue = hues[(person.hue - 1) % hues.count]
        return Group {
            // Your name is under it when there's room.
            if person.name == "You", !isNamed {
                Text(person.name)
            } else if person.initials.isEmpty {
                Image(systemName: "person.fill")
            } else {
                Text(person.initials)
            }
        }
        .font(.system(size: side * 0.36, weight: .heavy, design: .rounded))
        .frame(width: side, height: side)
        .background(hue.opacity(0.2), in: .circle)
        .background(colors.card, in: .circle)
        .opacity(person.isAsleep ? 0.5 : 1)
        .overlay { Circle().strokeBorder(hue, lineWidth: 3) }
        .overlay(alignment: .bottomTrailing) {
            Text(person.mark).font(.system(size: side * 0.36)).fixedSize().opacity(person.isAsleep ? 0.5 : 1).offset(x: side * 0.16, y: side * 0.06)
        }
        .overlay(alignment: .topTrailing) {
            if person.isAsleep { Text("💤").font(.system(size: side * 0.34)).fixedSize().offset(x: side * 0.12, y: -side * 0.1) }
        }
    }

    private struct Person: Identifiable {
        let id: String, name: String, initials: String, hue: Int, mark: String, isAsleep: Bool
    }
}
