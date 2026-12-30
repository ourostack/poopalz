import OuroHX
import PoopalzCore
import SwiftUI

/// The way in from Settings.
struct PoopingAskRow: View {
    var body: some View {
        NavigationLink { PushedPage { PoopingAskPage() } } label: {
            MeRow("Ask me “pooping?”", detail: "When you open an app you scroll on the loo.", systemImage: "questionmark.bubble.fill")
        }
        .buttonStyle(.ouroPress)
        .accessibilityIdentifier("settings.pooping")
    }
}

/// Sets up "pooping?". It takes a shortcut, because only Apple's Shortcuts can tell when another app opens. From iOS 27 a
/// ready-made one brings its automation along; before that the automation has to be made by hand.
struct PoopingAskPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                example
                if model.canAskPooping {
                    if #available(iOS 27, *) { readyMade } else { byHand }
                } else {
                    pingsFirst
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
            .padding(.bottom, 24)
        }
        .background(Palette.cream)
        .poopalzTopBar("pooping?", pushed: true)
    }

    private var example: some View {
        PoopalzCard {
            VStack(alignment: .leading, spacing: 10) {
                heading("A nudge while you scroll")
                words("Open an app you scroll on the loo and a small “pooping?” drops down. Tap it and you’re on the wheel.")
                words("It asks once a day at most, around when you usually go, and never just after you’ve been. Poopalz doesn’t know which app you opened.")
                if model.canAskPooping {
                    OuroButton("Try it now", systemImage: "hand.tap.fill", variant: .soft, shape: .pill) { Task { await model.tryPooping() } }
                        .accessibilityIdentifier("pooping.try")
                }
            }
        }
    }

    /// Without pings the question has no way to show.
    private var pingsFirst: some View {
        PoopalzCard {
            VStack(alignment: .leading, spacing: 10) {
                heading("First, turn on pings")
                words("“pooping?” is a ping from your own phone, so it can’t show while they’re off.")
                OuroButton("Turn on pings", systemImage: "bell.fill", shape: .pill, fullWidth: true) { Task { await model.turnOnPings() } }
                    .accessibilityHint(model.pings == .off ? "Opens the iPhone's Settings" : "")
                    .accessibilityIdentifier("pooping.pings")
            }
        }
    }

    private var readyMade: some View {
        Group {
            PoopalzCard {
                VStack(alignment: .leading, spacing: 12) {
                    heading("1. Add the shortcut")
                    words("Poopalz opens Apple’s Shortcuts app. There:")
                    Step("Tap **Set Up Shortcut**.")
                    Step("Turn on **Automation**. It starts off, and nothing happens without it.")
                    Step("Tap **Add Shortcut**.")
                    OuroButton("Add it in Shortcuts", systemImage: "square.stack.3d.up.fill", shape: .pill, fullWidth: true) { openURL(Links.poopingShortcut) }
                        .accessibilityIdentifier("pooping.add")
                    words("It comes with \(Self.apps). You can change them in Shortcuts.")
                }
            }
            PoopalzCard {
                VStack(alignment: .leading, spacing: 12) {
                    heading("2. Let it run")
                    words("Your iPhone asks once whether the shortcut may use Poopalz. Tap **Allow** and “pooping?” shows.")
                    OuroButton("Run it once", systemImage: "play.fill", variant: .soft, shape: .pill, fullWidth: true) {
                        model.tryPoopingShortcut()
                        openURL(Links.runPoopingShortcut)
                    }
                    .accessibilityIdentifier("pooping.run")
                    switch model.poopingRun {
                    case .worked: result("It runs. If you turned on Automation, you’re all set.")
                    case .failed: result("That didn’t run. Check that “pooping?” is in Shortcuts, then try again.")
                    case nil: EmptyView()
                    }
                }
            }
        }
    }

    private var byHand: some View {
        PoopalzCard {
            VStack(alignment: .leading, spacing: 12) {
                heading("Set it up in Shortcuts")
                words("It takes a minute in Apple’s Shortcuts app:")
                Step("Tap **Automation**, then **+**.")
                Step("Pick **App**. Choose the apps you scroll, such as \(Self.apps).")
                Step("Keep **Is Opened** ticked, pick **Run Immediately** and tap **Next**.")
                Step("Search for **Ask If I’m Pooping** and tap it.")
                OuroButton("Open Shortcuts", systemImage: "square.stack.3d.up.fill", shape: .pill, fullWidth: true) { openURL(Links.shortcuts) }
                    .accessibilityIdentifier("pooping.open")
            }
        }
    }

    /// The ones in the ready-made shortcut (`shortcut/make.py`).
    private static let apps = "Instagram, TikTok, YouTube, Reddit, X, Facebook, Snapchat and Threads"

    private func heading(_ text: String) -> some View {
        Text(text).font(.poopalz(.headline)).foregroundStyle(Palette.cocoa).accessibilityAddTraits(.isHeader)
    }

    private func words(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.poopalz(.subheadline, weight: .regular)).foregroundStyle(Palette.muted)
    }

    private func result(_ text: String) -> some View {
        Text(text).font(.poopalz(.subheadline, weight: .semibold)).foregroundStyle(Palette.cocoa).accessibilityIdentifier("pooping.result")
    }
}

/// One thing to do in Shortcuts, with the words they'll see there in bold.
private struct Step: View {
    let text: LocalizedStringKey

    init(_ text: LocalizedStringKey) { self.text = text }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: "arrow.right.circle.fill").foregroundStyle(Palette.teal).accessibilityHidden(true)
            Text(text).foregroundStyle(Palette.cocoa)
        }
        .font(.poopalz(.subheadline, weight: .regular))
    }
}
