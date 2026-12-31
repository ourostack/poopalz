import OuroHX
import PoopalzCore
import SwiftUI

/// Says once that a new company adds up our totals, before this phone's join in. Gone once it's answered, and never there for
/// somebody who turned our counts off or joined after it was on the privacy page.
struct PostHogNote: View {
    let telemetry: Telemetry

    var body: some View {
        if telemetry.isOn, !telemetry.told {
            PoopalzCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Somebody new is counting").font(.poopalz(.headline)).foregroundStyle(Palette.cocoa).accessibilityAddTraits(.isHeader)
                    Text("A company called PostHog will add up how Poopalz gets used, like how many times it was opened today. It never gets your name, or anything about your poos or the loo.")
                        .font(.poopalz(.subheadline, weight: .regular)).foregroundStyle(Palette.muted)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) { buttons }
                        VStack(alignment: .leading, spacing: 4) { buttons }
                    }
                    Text("“Don’t count me” stops crash reports too. You can change it in Settings, on Me.")
                        .font(.poopalz(.footnote, weight: .regular)).foregroundStyle(Palette.muted)
                    Link("What we keep, and why", destination: Links.privacy)
                        .font(.poopalz(.footnote, weight: .semibold)).foregroundStyle(Palette.accent).frame(minHeight: 44)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("feed.postHog")
        }
    }

    @ViewBuilder private var buttons: some View {
        OuroButton("Fine by me", shape: .pill) { withAnimation { telemetry.wasTold() } }
            .accessibilityIdentifier("feed.postHog.ok")
        OuroButton("Don’t count me", variant: .plain) { withAnimation { telemetry.isOn = false } }
            .accessibilityIdentifier("feed.postHog.off")
    }
}
