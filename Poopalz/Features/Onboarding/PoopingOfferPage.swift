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
            ScrollView { page(pal: 0) }
                // Each step starts at its title, however far down the last one's button was.
                .id(step)
                .accessibilityIdentifier("pooping.scrolls")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .safeAreaInset(edge: .bottom, spacing: 0) { way }
        .background(Palette.cream.ignoresSafeArea())
        .animation(.smooth(duration: 0.3), value: model.poopingDropDown)
        .animation(.smooth(duration: 0.3), value: model.poopingRun)
        .animation(.smooth(duration: 0.3), value: step == .works)
        .saysPoopingRun()
        // Turned over as they leave, so it doesn't change under them and it's saved if iOS closes Poopalz meanwhile.
        .onChange(of: phase) { _, phase in
            guard adding, phase == .background else { return }
            adding = false
            model.wentToAddPooping()
        }
    }

    private enum Step { case pings, add, run, works }
    private var step: Step {
        guard model.poopingDropDown == .shows else { return .pings }
        return switch model.poopingOffer {
        case .worked: .works
        case .beenToShortcuts: .run
        case .new, .pings, .add, nil: .add
        }
    }

    private var title: String {
        switch step {
        case .pings, .add: "One last thing: “pooping?”"
        case .run: "Now let it run"
        case .works: "It runs! Is Automation on?"
        }
    }

    private func page(pal: CGFloat) -> some View {
        VStack(spacing: 12) {
            if pal > 0 { PalArt(pose: step == .run || step == .works ? .cheer : .point, height: pal, alive: true) }
            Text(title).stepTitle().accessibilityIdentifier("pooping.title")
            switch step {
            case .run:
                PoopingRunCard(heading: "See it work", isNext: true)
                PoopingAgainCard(add: add)
            case .works:
                Text("It only asks by itself while **Automation** is on.").offerWords().accessibilityIdentifier("pooping.result")
                PoopingAutomationCard()
            case .pings, .add:
                Text("Open an app you scroll on the loo and a small “pooping?” drops down. Tap it to log one. It never asks just after you’ve been.")
                    .offerWords()
                switch model.poopingDropDown {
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
            if step == .works {
                OuroButton("It’s on, let’s go", size: .lg, shape: .pill, fullWidth: true, haptic: .finished) { model.answerPoopingOffer() }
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
