import OuroHX
import PoopalzCore
import SwiftUI

/// The last page of first run, on iOS 27: "pooping?", set up while you're here or left for later. Once they've been to
/// Shortcuts it's about running it, whether or not that worked out.
struct PoopingOfferPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var phase
    @State private var adding = false

    var body: some View {
        // The pal only where there's room for him. It scrolls only when even that isn't enough, as in larger text.
        ViewThatFits(in: .vertical) {
            page(pal: 110)
            page(pal: 0)
            ScrollView { page(pal: 0) }.accessibilityIdentifier("pooping.scrolls")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .safeAreaInset(edge: .bottom, spacing: 0) { way }
        .background(Palette.cream.ignoresSafeArea())
        .animation(.smooth(duration: 0.3), value: model.dropDown)
        .animation(.smooth(duration: 0.3), value: model.poopingRun)
        .saysPoopingRun()
        // Turned over as they leave, so it doesn't change under them and it's saved if iOS closes Poopalz meanwhile.
        .onChange(of: phase) { _, phase in
            guard adding, phase == .background else { return }
            adding = false
            model.wentToAddPooping()
        }
    }

    private var isBack: Bool { model.poopingOffer == .beenToShortcuts && model.dropDown == .shows }

    private func page(pal: CGFloat) -> some View {
        VStack(spacing: 12) {
            if pal > 0 { PalArt(pose: isBack ? .cheer : .point, height: pal, alive: true) }
            Text(isBack ? "Now let it run" : "One last thing: “pooping?”").stepTitle().accessibilityIdentifier("pooping.title")
            if isBack {
                PoopingRunCard(heading: "See it work", isNext: model.poopingRun != .worked)
                PoopingAgainCard(add: add)
            } else {
                Text("Open an app you scroll on the loo and a small “pooping?” drops down. Tap it and you’re on the wheel.")
                    .offerWords()
                // Until it knows their times: `PoopingAsk.enough`.
                Text("It asks once a day at most, from 6 in the morning. Log a few and it learns when you usually go.")
                    .offerWords()
                switch model.dropDown {
                case .shows: PoopingAddCard(heading: "Set it up", add: add)
                case .neverAsked: PoopingPingsCard()
                default: EmptyView()
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .frame(maxWidth: 560)
    }

    /// Always in view, so nobody has to set it up to get in.
    private var way: some View {
        VStack(spacing: 0) {
            if model.poopingRun == .worked {
                OuroButton("To the wheel", size: .lg, shape: .pill, fullWidth: true, haptic: .finished) { model.answerPoopingOffer() }
                    .accessibilityIdentifier("pooping.done")
                    .padding(.vertical, 8)
            } else {
                OuroButton("Not now", variant: .plain, fullWidth: true) { model.answerPoopingOffer() }
                    .accessibilityIdentifier("pooping.notNow")
                Text("It’s in Me, under Settings, for later.")
                    .font(.poopalz(.footnote, weight: .regular))
                    .foregroundStyle(Palette.muted)
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 4)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
        .background(Palette.cream.ignoresSafeArea())
    }

    private func add() {
        adding = true
        openURL(Links.poopingShortcut)
    }
}

private extension Text {
    func offerWords() -> some View {
        font(.poopalz(.subheadline, weight: .regular))
            .foregroundStyle(Palette.muted)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
    }
}
