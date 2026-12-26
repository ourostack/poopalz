import OuroHX
import PoopalzCore
import SwiftUI

/// Silly things you've done, and what each was for. Nothing until there's one, and never a list of what's missing.
struct BadgesCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let got = model.log.badges
        if !got.isEmpty {
            PoopalzCard {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Badges").font(.poopalz(.headline)).foregroundStyle(Palette.cocoa).accessibilityAddTraits(.isHeader)
                    ForEach(Badge.allCases.filter(got.contains)) { badge in
                        HStack(spacing: 12) {
                            Text(badge.emoji).font(.title).accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(badge.name).font(.poopalz(.subheadline, weight: .heavy)).foregroundStyle(Palette.cocoa)
                                Text(badge.how).font(.poopalz(.footnote, weight: .regular)).foregroundStyle(Palette.muted)
                            }
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("badge.\(badge.rawValue)")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

/// On "How'd it go?", when this one earned something. One card however many, so the shapes stay in reach.
struct NewBadges: View {
    let badges: [Badge]

    var body: some View {
        PoopalzCard(tint: Palette.caramel.opacity(0.28)) {
            HStack(spacing: 12) {
                Text(badges.map(\.emoji).joined()).font(badges.count == 1 ? .largeTitle : .title).fixedSize().accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(badges.count == 1 ? "New badge!" : "\(badges.count) new badges!").font(.poopalz(.footnote, weight: .semibold))
                    Text(badges.map(\.name).joined(separator: ", ")).font(.poopalz(badges.count == 1 ? .title3 : .subheadline))
                }
                .foregroundStyle(Palette.cocoa)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("details.badges")
    }
}
