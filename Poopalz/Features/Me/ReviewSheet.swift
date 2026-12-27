import MapKit
import OuroHX
import PoopalzCore
import SwiftUI

/// On Me while there's one to open.
struct ReviewCard: View {
    let review: Review
    let onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 14) {
                PalArt(pose: .cheer, height: 72, alive: true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Your \(review.name)").font(.poopalz(.title3, weight: .heavy))
                    Text("In poo. Tap to see it.").font(.poopalz(.subheadline, weight: .semibold))
                }
                .onRowColour()
                Spacer(minLength: 0)
                Glyph(kind: .chevronRight, size: 20, color: .white)
            }
            .padding(18)
            .background(Palette.row(1), in: .rect(cornerRadius: 26, style: .continuous))
            .contentShape(.rect(cornerRadius: 26, style: .continuous))
        }
        .buttonStyle(.ouroPress)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("me.review")
    }
}

/// A few cards to swipe through. You can share any of them but the map, which is only for you.
struct ReviewSheet: View {
    let review: Review
    @Environment(AppModel.self) private var model
    @OuroKeptState private var page = 0

    struct Page: Equatable {
        var emoji: String
        var title: String
        var words: String
    }

    static func pages(_ review: Review) -> [Page] {
        let hour = Calendar.current.date(bySettingHour: review.hour, minute: 0, second: 0, of: .now)?.formatted(date: .omitted, time: .shortened) ?? ""
        return [
            Page(emoji: "💩", title: "\(review.count) poos", words: review.weight),
            Page(emoji: review.favourite.emoji, title: review.favourite.name, words: "Your kind of poo. \(review.favouriteCount) of them."),
            Page(emoji: "⏰", title: hour, words: "The hour you're most likely to be on the loo."),
            Page(emoji: "🔥", title: review.run == 1 ? "Free spirit" : "\(review.run) days running",
                 words: review.run == 1 ? "Never two days running. Unpredictable." : "Your longest run."),
        ]
    }

    var body: some View {
        let pages = Self.pages(review)
        VStack(spacing: 16) {
            HStack {
                Text("Your \(review.name)").font(.poopalz(.title2, weight: .heavy)).foregroundStyle(Palette.cocoa).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                SheetCloseButton(id: "review.close")
            }
            .padding(.horizontal, 20)
            TabView(selection: $page) {
                ForEach(pages.indices, id: \.self) { index in
                    ReviewPage(page: pages[index], index: index, name: review.name)
                        .clipShape(.rect(cornerRadius: 32, style: .continuous))
                        .padding(.horizontal, 20)
                        .tag(index)
                }
                if !review.spots.isEmpty { map.padding(.horizontal, 20).tag(pages.count) }
            }
            // iOS draws its dots white, which don't show on cream.
            .tabViewStyle(.page(indexDisplayMode: .never))
            HStack(spacing: 8) {
                ForEach(0..<pages.count + (review.spots.isEmpty ? 0 : 1), id: \.self) { dot in
                    Circle().fill(dot == page ? Palette.accent : Palette.accent.opacity(0.25)).frame(width: 8, height: 8)
                }
            }
            .accessibilityHidden(true)
            if pages.indices.contains(page), let image = picture(pages[page], index: page) {
                ShareLink(item: image, preview: SharePreview("My \(review.name) on Poopalz", image: image)) {
                    Label("Share this one", systemImage: "square.and.arrow.up")
                        .font(.poopalz(.headline))
                        .foregroundStyle(Palette.cream)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(Palette.accent, in: .capsule)
                }
                .accessibilityIdentifier("review.share")
                .padding(.horizontal, 20)
            } else {
                Label("This one stays private.", systemImage: "lock.fill")
                    .font(.poopalz(.subheadline, weight: .semibold))
                    .foregroundStyle(Palette.muted)
                    .frame(minHeight: 52)
            }
        }
        .padding(.vertical, 24)
        .padding(.horizontal, 4)
        .task { model.telemetry.count(.sawReview) }
    }

    private var map: some View {
        VStack(spacing: 10) {
            // Apple draws it, so it's asked only once you get here.
            Group {
                if page == Self.pages(review).count {
                    Map(interactionModes: .zoom) {
                        ForEach(review.spots) { spot in
                            Annotation(spot.count == 1 ? "" : "\(spot.count) poos", coordinate: CLLocationCoordinate2D(latitude: spot.latitude, longitude: spot.longitude)) {
                                Text("💩").font(.system(size: 30)).accessibilityLabel("\(spot.count) here").accessibilityIdentifier("review.spot.\(spot.id)")
                            }
                        }
                    }
                } else {
                    Palette.card
                }
            }
            .clipShape(.rect(cornerRadius: 32, style: .continuous))
            Text(review.spots.count == 1 ? "All in one place" : "\(review.spots.count) places").font(.poopalz(.title3, weight: .heavy)).foregroundStyle(Palette.cocoa)
        }
        .accessibilityIdentifier("review.map")
    }

    private func picture(_ page: Page, index: Int) -> Image? {
        let renderer = ImageRenderer(content: ReviewPage(page: page, index: index, name: review.name).frame(width: 360, height: 450).dynamicTypeSize(.large))
        renderer.scale = 3
        return renderer.uiImage.map(Image.init(uiImage:))
    }
}

private struct ReviewPage: View {
    let page: ReviewSheet.Page
    let index: Int
    let name: String

    var body: some View {
        // Big words, or a short screen: scroll rather than cut anything off.
        ViewThatFits(in: .vertical) {
            words
            ScrollView { words }
        }
        .multilineTextAlignment(.center)
        .onRowColour()
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.row(index))
        .accessibilityElement(children: .combine)
    }

    private var words: some View {
        VStack(spacing: 14) {
            Spacer(minLength: 0)
            Text(page.emoji).font(.system(size: 96)).accessibilityHidden(true)
            Text(page.title).font(.poopalz(.largeTitle, weight: .heavy))
            Text(page.words).font(.poopalz(.title3, weight: .semibold))
            Spacer(minLength: 0)
            Text("\(name) on Poopalz").font(.poopalz(.footnote, weight: .heavy))
        }
        .frame(maxWidth: .infinity)
    }
}
