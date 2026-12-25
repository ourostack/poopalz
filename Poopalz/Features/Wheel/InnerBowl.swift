import OuroHX
import PoopalzCore
import SwiftUI

/// Shows a pal or a few how this one went, or takes it back.
struct InnerBowlRow: View {
    let entry: GutLogEntry
    @Binding var isPicking: Bool
    @Environment(AppModel.self) private var model

    private var seers: [Pal] { model.pals.filter { entry.shown?.contains($0.id) == true } }
    private func names(_ pals: [Pal]) -> String {
        let few = pals.count > 3 ? pals.prefix(2).map(\.name) + ["\(pals.count - 2) more"] : pals.map(\.name)
        return few.formatted(.list(type: .and))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Inner bowl")
                .font(.poopalz(.title3))
                .foregroundStyle(Palette.cocoa)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 8) {
                if !seers.isEmpty {
                    OuroButton("🥣 Shown to \(names(seers))", shape: .pill) { model.show(entry.id, to: []) }
                        .accessibilityHint("Takes it back")
                        .accessibilityIdentifier("bowl.shown")
                } else if model.innerBowl.isEmpty {
                    OuroButton("🥣 Show a pal…", variant: .soft, shape: .pill) { isPicking = true }
                        .accessibilityIdentifier("bowl.pick")
                } else {
                    OuroButton("🥣 Show \(names(model.innerBowl))", variant: .soft, shape: .pill) { model.show(entry.id, to: Set(model.innerBowl.map(\.id))) }
                        .accessibilityIdentifier("bowl.show")
                }
                if !model.innerBowl.isEmpty || !seers.isEmpty {
                    OuroButton("Change", variant: .plain, size: .sm) { isPicking = true }
                        .accessibilityIdentifier("bowl.change")
                }
            }
            Text(words)
                .font(.poopalz(.footnote, weight: .regular))
                .foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var words: String {
        if seers.isEmpty { return "They see all of this page but what you type and your picture. Nobody gets a ping." }
        if let drop = entry.dropID, let seen = model.seenBy[drop], entry.hasDetails {
            // The others were picked, but the drop never went to them.
            let missed = seers.filter { !seen.contains($0.id) && model.bowl.pals[$0.id] != nil }
            if !missed.isEmpty { return "\(names(missed)) can't see this one. You didn't tell them about the poo." }
        }
        return "It's on this poo in their feed. Tap to take it back."
    }
}

/// Who gets to see how it went. They're remembered for the next one.
struct InnerBowlPicker: View {
    let entry: GutLogEntry
    @Binding var isUp: Bool
    @Environment(AppModel.self) private var model
    @State private var picked: Set<String> = []

    /// A pal on an older app has no key to lock it for.
    private func canSee(_ pal: Pal) -> Bool { model.bowl.pals[pal.id] != nil }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(spacing: 0) {
                    ForEach(Array(model.pals.enumerated()), id: \.element.id) { index, pal in
                        PickRow(index: index, title: pal.name, subtitle: canSee(pal) || !model.bowl.isReady(for: model.account?.id ?? "") ? pal.handle.map { "@\($0)" } : "Needs a newer Poopalz first", on: picked.contains(pal.id)) {
                            picked.formSymmetricDifference([pal.id])
                        }
                        .disabled(!canSee(pal))
                        .accessibilityIdentifier("bowl.pal")
                    }
                }
                Text("They won't know who else is in it.")
                    .font(.poopalz(.footnote, weight: .medium))
                    .foregroundStyle(Palette.muted)
                    .padding(.horizontal, 20)
            }
            .padding(.vertical, 12)
        }
        .background(Palette.cream)
        .navigationTitle("Who's in your inner bowl?")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            OuroButton("Show them", size: .lg, shape: .pill, fullWidth: true) {
                model.show(entry.id, to: picked)
                isUp = false
            }
            .disabled(picked.isEmpty)
            .padding(20)
            .accessibilityIdentifier("bowl.done")
        }
        .task {
            await model.syncBowl()
            let now = entry.shown?.isEmpty == false ? entry.shown ?? [] : Set(model.innerBowl.map(\.id))
            picked.formUnion(now.intersection(model.pals.filter(canSee).map(\.id)))
        }
    }
}
