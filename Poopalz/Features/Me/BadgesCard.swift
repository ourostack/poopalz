import OuroHX
import PoopalzCore
import SwiftUI

/// Silly things you've done, and the ones you haven't. Tap one to see what it's for.
struct BadgesCard: View {
    @Environment(AppModel.self) private var model
    @State private var tapped: Badge?
    @ScaledMetric(relativeTo: .caption) private var tile = 72.0

    var body: some View {
        let got = model.log.badges
        PoopalzCard {
            VStack(alignment: .leading, spacing: 12) {
                Text("Badges").font(.poopalz(.headline)).foregroundStyle(Palette.cocoa).accessibilityAddTraits(.isHeader)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: tile), spacing: 6, alignment: .top)], spacing: 12) {
                    ForEach(Badge.allCases) { badge in
                        let has = got.contains(badge)
                        Button {
                            withAnimation(.snappy) { tapped = tapped == badge ? nil : badge }
                            if tapped != nil { model.telemetry.count(.badgeTapped) }
                        } label: {
                            VStack(spacing: 4) {
                                Text(badge.emoji)
                                    .font(.largeTitle)
                                    .grayscale(has ? 0 : 1)
                                    .opacity(has ? 1 : 0.35)
                                Text(badge.name)
                                    .font(.poopalz(.caption, weight: has ? .heavy : .regular))
                                    .foregroundStyle(has ? Palette.cocoa : Palette.muted)
                                    .multilineTextAlignment(.center)
                            }
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.ouroPress)
                        .accessibilityLabel("\(badge.name), \(has ? "got it" : "not yet")")
                        .accessibilityHint(badge.how)
                        .accessibilityIdentifier("badge.\(badge.rawValue)")
                    }
                }
                if let tapped {
                    Text("\(tapped.emoji) \(tapped.how)")
                        .font(.poopalz(.subheadline, weight: .semibold))
                        .foregroundStyle(Palette.cocoa)
                        .frame(maxWidth: .infinity)
                        .multilineTextAlignment(.center)
                        .accessibilityIdentifier("badge.how")
                }
            }
        }
    }
}

/// On "How'd it go?", when this one earned something.
struct NewBadge: View {
    let badge: Badge

    var body: some View {
        PoopalzCard(tint: Palette.caramel.opacity(0.28)) {
            HStack(spacing: 12) {
                Text(badge.emoji).font(.largeTitle).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("New badge!").font(.poopalz(.footnote, weight: .semibold))
                    Text(badge.name).font(.poopalz(.title3))
                }
                .foregroundStyle(Palette.cocoa)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("details.badge.\(badge.rawValue)")
    }
}
