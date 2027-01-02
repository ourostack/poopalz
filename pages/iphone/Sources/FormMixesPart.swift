import OuroA2UI
import OuroHX
import SwiftUI

/// `App.FormMixes` in pages/parts/App.FormMixes.json, as `FormMixBar` in Poopalz/Features/Me/MeView.swift draws it.
struct FormMixesPart: View {
    let part: OuroScreenPartContent

    @Environment(\.ouroColors) private var colors
    @Environment(\.colorScheme) private var scheme

    private static let light = ["#5A3418", "#C8874A", "#E8C9A0"], dark = ["#A86F45", "#E1B07F", "#7D5A40"]
    private var fills: [Color] { (scheme == .dark ? Self.dark : Self.light).map { Color(hex: $0) } }
    private func list(_ name: String) -> [String] { part.node.props[name]?.array?.compactMap(\.string) ?? [] }

    var body: some View {
        let words = list("words"), mixes = list("mixes"), fills = fills
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(list("titles").enumerated()), id: \.offset) { index, title in
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.caption.weight(.semibold)).foregroundStyle(colors.mutedForeground)
                    bar(mixes[index].split(separator: ",").compactMap { Double($0) }, fills)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(words[index])
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 14) { legend(fills) }
                VStack(alignment: .leading, spacing: 4) { legend(fills) }
            }
            .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func bar(_ counts: [Double], _ fills: [Color]) -> some View {
        GeometryReader { place in
            let shown = Array(zip(counts, fills)).filter { $0.0 > 0 }, all = shown.reduce(0) { $0 + $1.0 }
            HStack(spacing: 2) {
                ForEach(Array(shown.enumerated()), id: \.offset) { _, piece in
                    Rectangle().fill(piece.1).frame(width: max(6, place.size.width * piece.0 / all - 2))
                }
            }
            .frame(width: place.size.width, alignment: .leading)
            .clipShape(.capsule)
        }
        .frame(height: 12)
    }

    private func legend(_ fills: [Color]) -> some View {
        ForEach(Array(zip(list("forms"), fills).enumerated()), id: \.offset) { _, form in
            HStack(spacing: 4) {
                Circle().fill(form.1).frame(width: 8, height: 8)
                Text(form.0).font(.caption).foregroundStyle(colors.mutedForeground)
            }
        }
    }
}
