import MapKit
import OuroA2UI
import OuroHX
import SwiftUI

/// `App.ReviewCards` in pages/parts/App.ReviewCards.json, as Poopalz/Features/Me/ReviewSheet.swift draws it.
struct ReviewCardsPart: View {
    let part: OuroScreenPartContent

    @State private var shown = 0
    @Environment(\.ouroColors) private var colors

    private func words(_ name: String) -> String { part.node.props[name]?.string ?? "" }
    private func list(_ name: String) -> [String] { part.node.props[name]?.array?.compactMap(\.string) ?? [] }

    private var cards: [CardFace] {
        let (marks, titles, words, fills, footer) = (list("marks"), list("titles"), list("words"), list("fills"), words("footer"))
        return titles.indices.map { CardFace(mark: marks[$0], title: titles[$0], words: words[$0], footer: footer, fill: Color(hex: fills[$0])) }
    }

    /// The title of the card of where you went.
    private var places: String? { part.node.props["places"]?.string }

    var body: some View {
        let cards = cards, count = cards.count + (places == nil ? 0 : 1)
        VStack(spacing: 16) {
            TabView(selection: $shown) {
                ForEach(cards.indices, id: \.self) { index in
                    cards[index].clipShape(.rect(cornerRadius: 32, style: .continuous)).tag(index)
                }
                if let places { map(places, isShown: shown == cards.count).tag(cards.count) }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .containerRelativeFrame(.vertical) { height, _ in min(450, max(280, height * 0.55)) }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(words("label"))
            HStack(spacing: 8) {
                ForEach(0..<count, id: \.self) { dot in
                    Circle().fill(colors.primary.opacity(dot == shown ? 1 : 0.25)).frame(width: 8, height: 8)
                }
            }
            .accessibilityHidden(true)
            if cards.indices.contains(shown), let image = picture(cards[shown]) {
                ShareLink(item: image, preview: SharePreview(words("picture"), image: image)) {
                    Label(words("share"), systemImage: "square.and.arrow.up")
                        .font(.headline)
                        .foregroundStyle(colors.primaryForeground)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(colors.primary, in: .capsule)
                }
            } else {
                Label(words("private"), systemImage: "lock.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(colors.mutedForeground)
                    .frame(minHeight: 52)
            }
        }
    }

    private struct Spot: Identifiable {
        var id: String, tag: String, name: String, place: CLLocationCoordinate2D
    }

    private var spots: [Spot] {
        let (tags, names) = (list("spotTags"), list("spotNames"))
        return list("spots").enumerated().compactMap { index, spot in
            let place = spot.split(separator: ",").compactMap { Double($0) }
            guard place.count == 2 else { return nil }
            return Spot(id: spot, tag: tags[index], name: names[index], place: CLLocationCoordinate2D(latitude: place[0], longitude: place[1]))
        }
    }

    private func map(_ title: String, isShown: Bool) -> some View {
        VStack(spacing: 10) {
            // Apple draws it, so it's asked only once you get here.
            Group {
                if isShown {
                    Map(interactionModes: .zoom) {
                        ForEach(spots) { spot in
                            Annotation(spot.tag, coordinate: spot.place) {
                                Text("💩").font(.system(size: 30)).accessibilityLabel(spot.name)
                            }
                        }
                    }
                } else {
                    colors.card
                }
            }
            .clipShape(.rect(cornerRadius: 32, style: .continuous))
            Text(title).font(.title3.weight(.heavy)).foregroundStyle(colors.foreground)
        }
    }

    private func picture(_ card: CardFace) -> Image? {
        let renderer = ImageRenderer(content: card.frame(width: 360, height: 450).dynamicTypeSize(.large))
        renderer.scale = 3
        return renderer.uiImage.map(Image.init(uiImage:))
    }
}

private struct CardFace: View {
    let mark: String, title: String, words: String, footer: String, fill: Color

    var body: some View {
        // Big words, or a short screen: scroll rather than cut anything off.
        ViewThatFits(in: .vertical) {
            all
            ScrollView { all }
        }
        .multilineTextAlignment(.center)
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.22), radius: 1.5, y: 1)
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(fill)
        .accessibilityElement(children: .combine)
    }

    private var all: some View {
        VStack(spacing: 14) {
            Spacer(minLength: 0)
            Text(mark).font(.system(size: 96)).accessibilityHidden(true)
            Text(title).font(.largeTitle.weight(.heavy))
            Text(words).font(.title3.weight(.semibold))
            Spacer(minLength: 0)
            Text(footer).font(.footnote.weight(.heavy))
        }
        .frame(maxWidth: .infinity)
    }
}
