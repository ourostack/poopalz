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
                case .shows:
                    howOften
                    if model.hasReadyMade {
                        PoopingAddCard(heading: "1. Add the shortcut", inFull: true) { openURL(Links.poopingShortcut) }
                        PoopingRunCard(heading: "2. Let it run")
                        PoopingAutomationCard()
                    } else { byHand }
                case .neverAsked, .off:
                    PoopingPingsCard(opensSettings: model.dropDown == .off)
                case .noBanners:
                    PoopingPingsCard(heading: "First, turn on Banners", why: "Your iPhone keeps Poopalz’s pings out of sight, so “pooping?” can’t drop down. In Settings, tick **Banners**.", button: "Open Settings", opensSettings: true)
                case .inSummary:
                    PoopingPingsCard(heading: "First, let it come straight away", why: "Your iPhone saves Poopalz’s pings for a summary, so “pooping?” would come too late. In Settings, pick **Immediate Delivery**.", button: "Open Settings", opensSettings: true)
                case nil: EmptyView()
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
            .padding(.bottom, 24)
        }
        .background(Palette.cream)
        .poopalzTopBar("pooping?", pushed: true)
        .saysPoopingRun()
    }

    private var example: some View {
        PoopalzCard {
            VStack(alignment: .leading, spacing: 10) {
                cardHeading("A nudge while you scroll")
                words("Open an app you scroll on the loo and a small “pooping?” drops down. Tap it and you’re on the wheel. After the first time, it asks in different ways.")
                words("It asks around when you usually go, and never just after you’ve been. If you don’t answer for a while, it asks less. Poopalz doesn’t know which app you opened.")
                if model.dropDown == .shows {
                    OuroButton("Try it now", systemImage: "hand.tap.fill", variant: .soft, shape: .pill) { Task { await model.tryPooping() } }
                        .accessibilityIdentifier("pooping.try")
                }
            }
        }
    }

    private var howOften: some View {
        @Bindable var model = model
        return PoopalzCard {
            VStack(alignment: .leading, spacing: 10) {
                cardHeading("How often it asks")
                VStack(alignment: .leading, spacing: 0) {
                    OuroSelect("How often it asks", selection: $model.howOftenPooping, hideLabel: true, options: PoopingAsks.HowOften.allCases.map { OuroSelectOption($0.words, value: $0) })
                        .accessibilityIdentifier("pooping.howOften")
                    TimelineView(.everyMinute) { context in
                        if let why = model.whyPoopingIsQuiet()?.words(at: context.date) { words("\(why)").padding(.top, 10).accessibilityIdentifier("pooping.quiet") }
                    }
                }
            }
        }
    }

    private var byHand: some View {
        PoopalzCard {
            VStack(alignment: .leading, spacing: 12) {
                cardHeading("Set it up in Shortcuts")
                words("It takes a minute in Apple’s Shortcuts app:")
                Step(1, "Tap **Automation**, then **+**.")
                Step(2, "Pick **App**, then tap **Choose**. Tick the apps you scroll, such as \(apps).")
                Step(3, "Keep **Is Opened** ticked, pick **Run Immediately** and tap **Next**.")
                Step(4, "Search for **Poopalz** and tap **Ask If I’m Pooping**.")
                OuroButton("Open Shortcuts", systemImage: "square.stack.3d.up.fill", shape: .pill, fullWidth: true) { openURL(Links.shortcuts) }
                    .accessibilityIdentifier("pooping.open")
            }
        }
    }
}

private func cardHeading(_ text: String) -> some View {
    Text(text).font(.poopalz(.headline)).foregroundStyle(Palette.cocoa).accessibilityAddTraits(.isHeader)
}

private func words(_ text: LocalizedStringKey) -> some View {
    Text(text).font(.poopalz(.subheadline, weight: .regular)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
}

/// The ones in the ready-made shortcut (`shortcut/make.py`).
private let apps = "Instagram, TikTok, YouTube, Reddit, X, Facebook, Snapchat and Threads"
private let fewApps = "Instagram, TikTok and six more"

/// What stops it dropping down, and the way to change that.
struct PoopingPingsCard: View {
    @Environment(AppModel.self) private var model
    var heading = "First, turn on pings"
    var why: LocalizedStringKey = "It’s a ping from your own phone, so pings have to be on."
    var button = "Turn on pings"
    var opensSettings = false

    var body: some View {
        PoopalzCard {
            VStack(alignment: .leading, spacing: 10) {
                cardHeading(heading)
                words(why)
                OuroButton(button, systemImage: "bell.fill", shape: .pill, fullWidth: true) { Task { await model.letPoopingDropDown() } }
                    .accessibilityHint(opensSettings ? "Opens the iPhone's Settings" : "")
                    .accessibilityIdentifier("pooping.pings")
            }
        }
    }
}

/// Adds the ready-made shortcut. Settings and first run both show it.
struct PoopingAddCard: View {
    let heading: String
    /// First run keeps it short, and says what to do if it fails once they're back.
    var inFull = false
    let add: () -> Void

    var body: some View {
        PoopalzCard {
            VStack(alignment: .leading, spacing: 12) {
                cardHeading(heading)
                words("Poopalz opens Apple’s Shortcuts app. There:")
                Step(1, "Tap **Set Up Shortcut**.")
                Step(2, "Turn on **Automation**. It’s off until you do, and nothing happens without it.")
                Step(3, "Tap **Add Shortcut**, then come back here.")
                OuroButton("Add it in Shortcuts", systemImage: "square.stack.3d.up.fill", shape: .pill, fullWidth: true, action: add)
                    .accessibilityIdentifier("pooping.add")
                if inFull {
                    words("If it says **Can’t connect to the Gallery**, tap the small arrow under that, or come back and add it again.")
                    words("It comes with \(apps). You can change them in Shortcuts.")
                } else { words("It works with \(fewApps). Poopalz can’t see which one you opened.") }
            }
        }
    }
}

/// For somebody who came back from Shortcuts without it. Apple's sheet can come up empty, and then nothing was added.
struct PoopingAgainCard: View {
    let add: () -> Void

    var body: some View {
        PoopalzCard {
            VStack(alignment: .leading, spacing: 12) {
                cardHeading("Didn’t get that far?")
                words("If Shortcuts said **Can’t connect to the Gallery**, add it again.")
                OuroButton("Add it again", systemImage: "square.stack.3d.up.fill", variant: .soft, shape: .pill, fullWidth: true, action: add)
                    .accessibilityIdentifier("pooping.again")
            }
        }
    }
}

/// Once it runs, only its automation can be off, and Poopalz can't see that. Adding it again doesn't turn it on: Shortcuts asks
/// whether to replace the one that's there.
struct PoopingAutomationCard: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        PoopalzCard {
            VStack(alignment: .leading, spacing: 12) {
                cardHeading("How to check")
                words("In Shortcuts, go back to **Library** and tap **Automation**. If the switch is off, turn it on.")
                OuroButton("Open Shortcuts", systemImage: "square.stack.3d.up.fill", variant: .soft, shape: .pill, fullWidth: true) { openURL(Links.shortcuts) }
                    .accessibilityIdentifier("pooping.automation")
            }
        }
    }
}

/// Runs the shortcut, so iOS asks its question now and not over Instagram.
struct PoopingRunCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    let heading: String
    var isNext = false

    var body: some View {
        PoopalzCard {
            VStack(alignment: .leading, spacing: 12) {
                cardHeading(heading)
                if model.poopingRun != .worked { words("Your iPhone asks once whether the shortcut may use Poopalz. Tap **Allow** and “pooping?” shows.") }
                // Above the button, where the tab bar can't cover it.
                if let run = model.poopingRun {
                    Text(run.words)
                        .font(.poopalz(.subheadline, weight: .semibold))
                        .foregroundStyle(Palette.cocoa)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("pooping.result")
                }
                OuroButton("Run it once", systemImage: "play.fill", variant: isNext ? .solid : .soft, shape: .pill, fullWidth: true) {
                    model.tryPoopingShortcut()
                    openURL(Links.runPoopingShortcut)
                }
                .accessibilityIdentifier("pooping.run")
            }
        }
    }
}

extension View {
    /// For a page with a `PoopingRunCard`: it says how the run went, so no toast has to.
    func saysPoopingRun() -> some View { modifier(SaysPoopingRun()) }
}

private struct SaysPoopingRun: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content
            .onAppear { model.poopingPageIsUp = true }
            .onDisappear { model.poopingPageIsUp = false }
            .task(id: model.poopingRun) {
                // Once VoiceOver has said it's back in Poopalz.
                guard let run = model.poopingRun, (try? await Task.sleep(for: .seconds(1))) != nil else { return }
                AccessibilityNotification.Announcement(run.words).post()
            }
    }
}

extension PoopingAsks.HowOften {
    var words: String {
        switch self {
        case .upToThree: "Up to 3 a day"
        case .onceADay: "Once a day"
        case .off: "Off"
        }
    }
}

extension PoopingAsks.Quiet {
    /// Nil when what they picked says it already.
    func words(at now: Date) -> String? {
        func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }
        func day(_ date: Date) -> String { Calendar.current.isDate(date, inSameDayAs: now) ? time(date) : "tomorrow" }
        return switch self {
        case .off: nil
        case .askedToday(_, _, let until, easedOff: true): "Quiet until \(day(until)). It’s down to once a day until you answer one."
        case .askedToday(1, let at, let until, _): "Quiet until \(day(until)), because it asked at \(time(at))."
        case .askedToday(let times, _, let until, _): "Quiet until \(day(until)), because it’s asked \(times) times."
        case .onceAWeek(let until): "Quiet until \(until.formatted(.dateTime.weekday(.wide).day().month(.wide))). It’s down to once a week until you answer one."
        case .went(let at, let until): "Quiet until \(time(until)), because you went at \(time(at))."
        case .warned(let at, let until): "Quiet until \(time(until)), because you logged a 🚨 at \(time(at))."
        case .justAsked(let at, let until): "Quiet until \(time(until)), because it asked at \(time(at))."
        case .early(let until): "Quiet until \(time(until)), as it doesn’t know your times yet."
        case .notTheirTime: "Quiet right now, because you usually go at other times."
        }
    }
}

extension AppModel.PoopingRun {
    var words: String {
        switch self {
        case .worked: "It runs! It only asks by itself while Automation is on."
        case .quiet: "The shortcut ran, but “pooping?” didn’t show. Run it once more."
        case .failed: "That didn’t run. If “pooping?” is in Shortcuts, just run it again. If it isn’t, add it again."
        }
    }
}

/// One thing to do in Shortcuts, with the words they'll see there in bold.
private struct Step: View {
    let number: Int
    let text: LocalizedStringKey

    init(_ number: Int, _ text: LocalizedStringKey) { (self.number, self.text) = (number, text) }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: "\(number).circle.fill").foregroundStyle(Palette.teal).accessibilityLabel("Step \(number)")
            Text(text).foregroundStyle(Palette.cocoa)
        }
        .font(.poopalz(.subheadline, weight: .regular))
    }
}
