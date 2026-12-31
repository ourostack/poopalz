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

/// A few cards to swipe through. You can share them all but the map and in-sync page, which are only for you.
struct ReviewSheet: View {
    let review: Review
    var opensAtSync = false
    @Environment(AppModel.self) private var model
    @OuroKeptState private var page = "count"

    struct Page: Equatable {
        var id: String
        var emoji: String
        var title: String
        var words: String
    }

    static func pages(_ review: Review) -> [Page] {
        let hour = Calendar.current.date(bySettingHour: review.hour, minute: 0, second: 0, of: .now)?.formatted(date: .omitted, time: .shortened) ?? ""
        var pages = [
            Page(id: "count", emoji: "💩", title: "\(review.count) poos", words: review.weight),
            Page(id: "favourite", emoji: review.favourite.emoji, title: review.favourite.name, words: "Your kind of poo. \(review.favouriteCount) of them."),
            Page(id: "hour", emoji: "⏰", title: hour, words: "The hour you're most likely to be on the loo."),
            Page(id: "run", emoji: "🔥", title: review.run == 1 ? "Free spirit" : "\(review.run) days running",
                 words: review.run == 1 ? "Never two days running. Unpredictable." : "Your longest run."),
        ]
        if let inSync = review.inSync {
            pages.append(Page(id: "in-sync", emoji: "🕒", title: inSync.name,
                             words: "You both went within ten minutes \(inSync.count == 1 ? "once" : "\(inSync.count) times")."))
        }
        return pages
    }

    var body: some View {
        let pages = Self.pages(review)
        let pageIDs = pages.map(\.id) + (review.spots.isEmpty ? [] : ["map"])
        VStack(spacing: 16) {
            HStack {
                Text("Your \(review.name)").font(.poopalz(.title2, weight: .heavy)).foregroundStyle(Palette.cocoa).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                SheetCloseButton(id: "review.close")
            }
            .padding(.horizontal, 20)
            TabView(selection: $page) {
                ForEach(pages.indices, id: \.self) { index in
                    ReviewPage(page: pages[index], index: index, name: review.name,
                               place: pages[index].id == "in-sync" ? .inSync : nil, isCurrent: pages[index].id == page)
                        .clipShape(.rect(cornerRadius: 32, style: .continuous))
                        .padding(.horizontal, 20)
                        .tag(pages[index].id)
                }
                if !review.spots.isEmpty { map.padding(.horizontal, 20).tag("map") }
            }
            // iOS draws its dots white, which don't show on cream.
            .tabViewStyle(.page(indexDisplayMode: .never))
            HStack(spacing: 8) {
                ForEach(pageIDs, id: \.self) { id in
                    Circle().fill(id == page ? Palette.accent : Palette.accent.opacity(0.25)).frame(width: 8, height: 8)
                }
            }
            .accessibilityHidden(true)
            if let index = pages.firstIndex(where: { $0.id == page }), let image = picture(pages[index], index: index) {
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
        .onChange(of: pageIDs) { _, ids in
            if !ids.contains(page) { page = ids.first ?? "count" }
        }
        .task {
            if opensAtSync, pages.contains(where: { $0.id == "in-sync" }) { page = "in-sync" }
            model.telemetry.count(.sawReview)
        }
    }

    private var map: some View {
        VStack(spacing: 10) {
            // Apple draws it, so it's asked only once you get here.
            Group {
                if page == "map" {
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
        guard page.id != "in-sync" else { return nil }
        let renderer = ImageRenderer(content: ReviewPage(page: page, index: index, name: review.name, place: nil, isCurrent: false).frame(width: 360, height: 450).dynamicTypeSize(.large))
        renderer.scale = 3
        return renderer.uiImage.map(Image.init(uiImage:))
    }
}

private struct ReviewPage: View {
    let page: ReviewSheet.Page
    let index: Int
    let name: String
    let place: IdeaPlace?
    let isCurrent: Bool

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
        .accessibilityIdentifier(page.id == "in-sync" ? "review.inSync" : "review.page.\(page.id)")
    }

    private var words: some View {
        VStack(spacing: 14) {
            Spacer(minLength: 0)
            Text(page.emoji).font(.system(size: 96)).accessibilityHidden(true)
            Text(page.title).font(.poopalz(.largeTitle, weight: .heavy))
            Text(page.words).font(.poopalz(.title3, weight: .semibold))
            if isCurrent, let place { IdeaCaption(place: place, isFramed: false) }
            Spacer(minLength: 0)
            Text("\(name) on Poopalz").font(.poopalz(.footnote, weight: .heavy))
        }
        .frame(maxWidth: .infinity)
    }
}
