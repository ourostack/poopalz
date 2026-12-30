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
                switch model.dropDown {
                case .shows: if #available(iOS 27, *) { readyMade } else { byHand }
                case .neverAsked, .off:
                    first("First, turn on pings", "“pooping?” is a ping from your own phone, so it can’t show while they’re off.", "Turn on pings", opensSettings: model.dropDown == .off)
                case .noBanners:
                    first("First, turn on Banners", "Your iPhone keeps Poopalz’s pings out of sight, so “pooping?” can’t drop down. In Settings, tick **Banners**.", "Open Settings", opensSettings: true)
                case .inSummary:
                    first("First, let it come straight away", "Your iPhone saves Poopalz’s pings for a summary, so “pooping?” would come too late. In Settings, pick **Immediate Delivery**.", "Open Settings", opensSettings: true)
                case nil: EmptyView()
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
            .padding(.bottom, 24)
        }
        .background(Palette.cream)
        .poopalzTopBar("pooping?", pushed: true)
        .onAppear { model.poopingPageIsUp = true }
        .onDisappear { model.poopingPageIsUp = false }
        .task(id: model.poopingRun) {
            // Once VoiceOver has said it's back in Poopalz.
            guard let run = model.poopingRun, (try? await Task.sleep(for: .seconds(1))) != nil else { return }
            AccessibilityNotification.Announcement(run.words).post()
        }
    }

    private var example: some View {
        PoopalzCard {
            VStack(alignment: .leading, spacing: 10) {
                heading("A nudge while you scroll")
                words("Open an app you scroll on the loo and a small “pooping?” drops down. Tap it and you’re on the wheel.")
                words("It asks once a day at most, around when you usually go, and never just after you’ve been. Poopalz doesn’t know which app you opened.")
                if model.dropDown == .shows {
                    OuroButton("Try it now", systemImage: "hand.tap.fill", variant: .soft, shape: .pill) { Task { await model.tryPooping() } }
                        .accessibilityIdentifier("pooping.try")
                }
            }
        }
    }

    /// What stops it dropping down, and the way to change that.
    private func first(_ title: String, _ why: LocalizedStringKey, _ button: String, opensSettings: Bool) -> some View {
        PoopalzCard {
            VStack(alignment: .leading, spacing: 10) {
                heading(title)
                words(why)
                OuroButton(button, systemImage: "bell.fill", shape: .pill, fullWidth: true) { Task { await model.letPoopingDropDown() } }
                    .accessibilityHint(opensSettings ? "Opens the iPhone's Settings" : "")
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
                    // Above the button, where the tab bar can't cover it.
                    if let run = model.poopingRun {
                        Text(run.words).font(.poopalz(.subheadline, weight: .semibold)).foregroundStyle(Palette.cocoa).accessibilityIdentifier("pooping.result")
                    }
                    OuroButton("Run it once", systemImage: "play.fill", variant: .soft, shape: .pill, fullWidth: true) {
                        model.tryPoopingShortcut()
                        openURL(Links.runPoopingShortcut)
                    }
                    .accessibilityIdentifier("pooping.run")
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
                Step("Pick **App**, then tap **Choose**. Tick the apps you scroll, such as \(Self.apps).")
                Step("Keep **Is Opened** ticked, pick **Run Immediately** and tap **Next**.")
                Step("Tap **Create New Shortcut**, search for **Ask If I’m Pooping** and tap it. Then tap the tick.")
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
}

extension AppModel.PoopingRun {
    var words: String {
        switch self {
        case .worked: "It runs. If you turned on Automation, you’re all set."
        case .quiet: "The shortcut ran, but “pooping?” didn’t show. Run it once more."
        case .failed: "That didn’t run. Check that “pooping?” is in Shortcuts, then try again."
        }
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
