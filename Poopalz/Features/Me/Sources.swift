import OuroHX
import PoopalzCore
import SwiftUI

/// "Source: ..." under a health sentence.
struct SourceLink: View {
    let source: HealthSource

    var body: some View {
        Link(destination: source.url) {
            Label(source.title, systemImage: "book.closed")
                .font(.poopalz(.caption, weight: .semibold))
                .multilineTextAlignment(.leading)
                // The whole row opens it, not only its words.
                .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
                .contentShape(.rect)
        }
        .foregroundStyle(Palette.accent)
        .accessibilityLabel("Source: \(source.title)")
    }
}

/// Every source in one place.
struct SourcesSheet: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Where our health facts come from").font(.poopalz(.title3)).foregroundStyle(Palette.cocoa).accessibilityAddTraits(.isHeader)
                Text("Poopalz helps you notice things. These people did the science.")
                    .font(.poopalz(.body, weight: .regular))
                    .foregroundStyle(Palette.muted)
                ForEach(HealthSource.allCases, id: \.self) { SourceLink(source: $0) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.top, 28)
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Palette.cream)
    }
}
