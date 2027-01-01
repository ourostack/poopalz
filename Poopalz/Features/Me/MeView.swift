import OuroHX
import PoopalzCore
import SwiftUI

/// Your stats, your private Gut Report, gentle nudges and export. The switches and the way out are behind Settings.
struct MeView: View {
    @Environment(AppModel.self) private var model
    @OuroKeptState private var exporting: Int? = nil
    @OuroKeptState private var editing: Int? = nil
    @OuroKeptState private var showingSources: Int? = nil
    @OuroKeptState private var reviewing: Int? = nil
    @OuroKeptState private var reviewingAtSync = false
    @OuroKeptState private var inSettings: Int? = nil
    @OuroKeptState private var inIdeas: Int? = nil
    @State private var asking: SettingsQuestion?
    /// True on the open Duo's Me spread, where the log is the facing page and needs no link.
    var besideTheLog = false

    init(besideTheLog: Bool = false) {
        self.besideTheLog = besideTheLog
    }

    var body: some View {
        PoopalzStack {
            ScrollView {
                VStack(spacing: 16) {
                    profile
                    if let review = model.review { ReviewCard(review: review) { reviewingAtSync = false; reviewing = model.visit } }
                    stats
                    if model.log.count > 0, !besideTheLog { logLink }
                    if model.isSignedIn, let id = model.account?.id, let trouble = model.backup.trouble(accountID: id) { backupTrouble(trouble) }
                    if model.saysWhereStopped { whereStopped }
                    PingsRow(id: "me.pings")
                    IdeasMeRow { inIdeas = model.visit }
                    if !model.redFlags.isEmpty { RedFlagCard(flags: model.redFlags) }
                    GutReportCard(report: model.report, hasLog: model.log.count > 0)
                    VStack(spacing: 0) {
                        Text("Poopalz helps you notice and nudges you to check. It doesn't diagnose anything.")
                            .font(.poopalz(.caption, weight: .regular))
                            .foregroundStyle(Palette.muted)
                            .multilineTextAlignment(.center)
                        OuroButton("Where our health facts come from", variant: .plain) { showingSources = model.visit }
                            .accessibilityIdentifier("me.sources")
                    }
                    exportCard
                    BadgesCard()
                    ClubCard().padding(.bottom, 24)
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
            }
            .background(Palette.cream)
            .poopalzTopBar("Me")
            .navigationDestination(isPresented: model.sheet($inSettings)) { PushedPage { SettingsView(asking: $asking) } }
            .navigationDestination(isPresented: model.sheet($inIdeas)) { PushedPage { if let ideas = model.ideas { IdeaBoardPage(ideas: ideas) } } }
        }
        .onChange(of: model.ideasAsked && model.ideas != nil, initial: true) { _, isReady in
            guard isReady, let ideas = model.ideas else { return }
            model.ideasAsked = false
            // Whatever is open on Me would be on top of it.
            (exporting, editing, showingSources, reviewing, inSettings) = (nil, nil, nil, nil, nil)
            inIdeas = model.visit
            // The board opens at a question that's waiting, and not wherever you left it. What's in opens where it is, if that's
            // known soon enough that you're still looking. After that it's on the board, with "Show me".
            let (visit, tapped) = (model.visit, ContinuousClock.now)
            Task {
                // Opening the app may have it loading already, and asking again meanwhile does nothing.
                if ideas.isLoading { while ideas.isLoading, (try? await Task.sleep(for: .milliseconds(50))) != nil {} } else { await ideas.refresh() }
                let isSoon = ideas.draft.isEmpty && tapped.duration(to: .now) < .seconds(3)
                guard model.visit == visit, inIdeas == visit, isSoon || ideas.yours.contains(where: { $0.state == .asked }) else { return }
                _ = await ideas.open()
            }
        }
        .settingsQuestions($asking)
        .onChange(of: model.visit) { asking = nil }
        .onChange(of: model.reviewRequest) { _, request in
            Task {
                await model.loadReviewFeed()
                guard model.reviewRequest == request, model.tab == .me, model.review?.inSync != nil else { return }
                reviewingAtSync = true
                reviewing = model.visit
            }
        }
        .task(id: "\(model.tab == .me && model.isInFront)-\(model.review?.name ?? "")-\(model.reviewFeedRevision)") {
            guard model.tab == .me, model.isInFront, model.review != nil else { return }
            await model.loadReviewFeed()
        }
        .ouroFoldSheet(isPresented: model.sheet($exporting), surface: Palette.cream) {
            ExportSheet(log: model.log, name: model.displayName ?? "Me")
                .presentationDetents([.medium])
                .presentationBackground(Palette.cream)
        }
        .ouroFoldSheet(isPresented: model.sheet($editing), surface: Palette.cream) {
            if let account = model.account { EditProfileSheet(account: account) }
        }
        .ouroFoldSheet(isPresented: model.sheet($reviewing), surface: Palette.cream, closeLabel: nil) {
            if let review = model.review {
                ReviewSheet(review: review, opensAtSync: reviewingAtSync)
                    .presentationDetents([.large])
                    .presentationBackground(Palette.cream)
            } else {
                // Another phone deleted the log while it was open.
                Color.clear.onAppear { reviewing = nil }
            }
        }
        .ouroFoldSheet(isPresented: model.sheet($showingSources), surface: Palette.cream) { SourcesSheet() }
    }

    /// His 2019 profile: your pal, your name and your handle.
    private var profile: some View {
        VStack(spacing: 4) {
            PalArt(pose: model.log.count > 0 ? .proud : .stand, height: 96, alive: true)
                .padding(.bottom, 4)
            Text(model.displayName ?? "You")
                .font(.poopalz(.title2, weight: .heavy))
                .foregroundStyle(Palette.cocoa)
            if let handle = model.account?.handle {
                Text("@\(handle)")
                    .font(.poopalz(.subheadline, weight: .heavy))
                    .foregroundStyle(Palette.muted)
                    .accessibilityIdentifier("me.handle")
            }
            FlowLayout(spacing: 8) {
                OuroButton("Edit profile", systemImage: "pencil", variant: .soft, size: .sm, shape: .pill) { editing = model.visit }
                    .accessibilityIdentifier("me.edit")
                OuroButton("Settings", systemImage: "gearshape.fill", variant: .soft, size: .sm, shape: .pill) { inSettings = model.visit }
                    .accessibilityIdentifier("me.settings")
            }
            .padding(.top, 6)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }

    private var stats: some View {
        HStack(spacing: 12) {
            StatTile(value: "\(model.log.count)", label: "Poo Count", emoji: "💩", tint: Palette.row(2))
                .accessibilityIdentifier("me.count")
            StatTile(value: "\(model.streak)", label: "day streak", emoji: "🔥", tint: Palette.row(0))
        }
    }

    /// To the whole log, a day to a heading. Private, like the counts above it.
    private var logLink: some View {
        NavigationLink {
            PushedPage { LogScreen(entries: model.log.entries, pushed: true) }
        } label: {
            MeRow(LogDay.linkTitle(count: model.log.count), systemImage: "lock.fill")
        }
        .buttonStyle(.ouroPress)
        .accessibilityHint("Your private log")
        .accessibilityIdentifier("me.log")
    }

    /// A backup that has stopped, or can't be opened here, is said on Me. The words and the way out are in Settings.
    private func backupTrouble(_ trouble: LogBackup.Trouble) -> some View {
        Button { inSettings = model.visit } label: {
            switch trouble {
            case .needsKey: MeRow("Your old log isn't here yet", systemImage: "key.fill")
            case .needsUpdate: MeRow("Your log needs a newer Poopalz", systemImage: "arrow.down.circle.fill")
            case .notSaving: MeRow("Your log isn't being backed up", systemImage: "exclamationmark.triangle.fill")
            }
        }
        .buttonStyle(.ouroPress)
        .accessibilityHint("Opens Settings")
        .accessibilityIdentifier("me.backupTrouble")
    }

    /// Said here once, because a map with no new poos on it would be the first you heard of it. Settings says why.
    private var whereStopped: some View {
        Button { inSettings = model.visit } label: { MeRow("New poos aren't going on your map", systemImage: "mappin.slash") }
            .buttonStyle(.ouroPress)
            .accessibilityHint("Opens Settings")
            .accessibilityIdentifier("me.whereStopped")
    }

    private var exportCard: some View {
        PoopalzCard {
            VStack(alignment: .leading, spacing: 10) {
                Label("For your doctor", systemImage: "doc.text.fill")
                    .font(.poopalz(.headline))
                    .foregroundStyle(Palette.cocoa)
                Text("Export your log as a PDF or a spreadsheet and share it only if you choose to.")
                    .font(.poopalz(.subheadline, weight: .regular))
                    .foregroundStyle(Palette.muted)
                OuroButton("Export my log", systemImage: "square.and.arrow.up", variant: .soft, shape: .pill) { exporting = model.visit }
                    .disabled(model.log.count == 0)
            }
        }
    }
}

enum Links {
    static let checkup = URL(string: "https://poopalz.org/checkup")!
    static let club45 = URL(string: "https://poopalz.org/45")!
    static let privacy = URL(string: "https://poopalz.org/privacy")!
    static let healthPrivacy = URL(string: "https://poopalz.org/health-privacy")!
    static let findingPals = URL(string: "https://poopalz.org/privacy#finding-pals")!
    static let support = URL(string: "https://poopalz.com/support")!
    static let shortcuts = URL(string: "shortcuts://")!
    /// The ready-made "pooping?" (`shortcut/README.md`).
    static let poopingShortcut = URL(string: "https://www.icloud.com/shortcuts/6a7f225299e84df89d7615f5d7a2e19f")!
    /// Runs "pooping?" and comes back to say how it went.
    static let runPoopingShortcut = URL(string: "shortcuts://x-callback-url/run-shortcut?name=pooping%3F&x-success=poopalz%3A%2F%2Fpooping%2Fworked&x-cancel=poopalz%3A%2F%2Fpooping%2Ffailed&x-error=poopalz%3A%2F%2Fpooping%2Ffailed")!
}

/// Says this phone doesn't hear about your pals, and turns that on. Gone once it does. Off is a fine answer, so nothing
/// opens by itself and nothing asks again.
struct PingsRow: View {
    @Environment(AppModel.self) private var model
    let id: String

    var body: some View {
        if let pings = model.pings, pings != .on {
            Button { Task { await model.turnOnPings() } } label: {
                if pings == .broken {
                    MeRow("Pings aren't getting through", detail: "Tap to try again.", systemImage: "bell.badge.slash.fill")
                } else {
                    MeRow("Pings are off", detail: "Tap to hear when a pal drops one.", systemImage: "bell.slash.fill")
                }
            }
            .buttonStyle(.ouroPress)
            .accessibilityHint(pings == .off ? "Opens the iPhone's Settings" : "")
            .accessibilityIdentifier(id)
        }
    }
}

/// A row on Me that goes somewhere.
struct MeRow: View {
    let title: String
    let detail: String?
    let systemImage: String

    init(_ title: String, detail: String? = nil, systemImage: String) {
        (self.title, self.detail, self.systemImage) = (title, detail, systemImage)
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: systemImage).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let detail { Text(detail).font(.poopalz(.footnote, weight: .regular)).foregroundStyle(Palette.muted) }
            }
            .multilineTextAlignment(.leading)
            .padding(.vertical, detail == nil ? 0 : 10)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.footnote.weight(.bold)).accessibilityHidden(true)
        }
        .font(.poopalz(.headline))
        .foregroundStyle(Palette.cocoa)
        .padding(.horizontal, 18)
        .frame(maxWidth: .infinity, minHeight: 52)
        .background(Palette.card, in: .rect(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Palette.line, lineWidth: 1))
        .contentShape(.rect(cornerRadius: 22, style: .continuous))
    }
}

/// A count on one of his row colours.
struct StatTile: View {
    let value: String
    let label: String
    let emoji: String
    var tint = Palette.row(2)

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(emoji).font(.title2).accessibilityHidden(true)
            Text(value)
                .font(.poopalz(.largeTitle, weight: .heavy))
                .contentTransition(.numericText())
                .onRowColour()
            Text(label)
                .font(.poopalz(.subheadline, weight: .heavy))
                .textCase(.uppercase)
                .kerning(0.5)
                .onRowColour()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(tint, in: .rect(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label): \(value)")
    }
}

struct GutReportCard: View {
    let report: GutReport
    let hasLog: Bool

    var body: some View {
        PoopalzCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Gut Report").font(.poopalz(.title3, weight: .heavy)).foregroundStyle(Palette.cocoa)
                    Spacer()
                    Text("This week").font(.poopalz(.caption, weight: .bold)).foregroundStyle(Palette.muted)
                }
                .accessibilityAddTraits(.isHeader)
                if hasLog {
                    ForEach(report.lines, id: \.self) { line in
                        Text(line).font(.poopalz(.body, weight: .regular)).foregroundStyle(Palette.cocoa)
                    }
                    if report.weekMix.total > 0 {
                        FormMixBar(title: "This week", mix: report.weekMix)
                        if report.baselineMix.total >= 3 { FormMixBar(title: "Your usual", mix: report.baselineMix) }
                        HStack(spacing: 14) {
                            ForEach(StoolForm.allCases, id: \.self) { form in
                                Label(form.label, systemImage: "circle.fill")
                                    .font(.poopalz(.caption, weight: .regular))
                                    .foregroundStyle(Palette.muted)
                                    .labelStyle(SwatchLabel(color: form.color))
                            }
                        }
                    }
                } else {
                    Text("Drop your first one and your report starts here. It's private, and Poopalz can't read it.")
                        .font(.poopalz(.body, weight: .regular))
                        .foregroundStyle(Palette.muted)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct FormMixBar: View {
    let title: String
    let mix: FormMix

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.poopalz(.caption, weight: .semibold)).foregroundStyle(Palette.muted)
            GeometryReader { geometry in
                HStack(spacing: 2) {
                    ForEach(StoolForm.allCases.filter { mix[$0] > 0 }, id: \.self) { form in
                        Rectangle()
                            .fill(form.color)
                            .frame(width: max(6, geometry.size.width * mix.share(form) - 2))
                    }
                }
                .clipShape(.capsule)
            }
            .frame(height: 12)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title): \(mix.hard) hard, \(mix.middle) middle, \(mix.loose) loose")
    }
}

extension StoolForm {
    var label: String {
        switch self {
        case .hard: "Hard"
        case .middle: "Middle"
        case .loose: "Loose"
        }
    }

    var color: Color {
        switch self {
        case .hard: Palette.dynamic(light: 0x5A3418, dark: 0xA86F45)
        case .middle: Palette.dynamic(light: 0xC8874A, dark: 0xE1B07F)
        case .loose: Palette.dynamic(light: 0xE8C9A0, dark: 0x7D5A40)
        }
    }
}

struct SwatchLabel: LabelStyle {
    let color: Color
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 8, height: 8)
            configuration.title
        }
    }
}

struct RedFlagCard: View {
    let flags: [RedFlag]

    var body: some View {
        PoopalzCard(tint: Palette.dynamic(light: 0xFFE9DC, dark: 0x3A2218)) {
            VStack(alignment: .leading, spacing: 10) {
                Label("Worth getting checked", systemImage: "stethoscope")
                    .font(.poopalz(.headline, weight: .heavy))
                    .foregroundStyle(Palette.cocoa)
                    .accessibilityAddTraits(.isHeader)
                ForEach(flags, id: \.self) { flag in
                    Text(flag.words).font(.poopalz(.body, weight: .regular)).foregroundStyle(Palette.cocoa)
                    SourceLink(source: flag.source)
                }
                Text("Most of the time it's something harmless, but a doctor should be the one to say so.")
                    .font(.poopalz(.subheadline, weight: .regular))
                    .foregroundStyle(Palette.muted)
                Link(destination: Links.checkup) {
                    Label("When to see a doctor", systemImage: "arrow.up.right")
                        .font(.poopalz(.subheadline, weight: .bold))
                }
                .foregroundStyle(Palette.accent)
            }
        }
        .accessibilityIdentifier("me.redFlag")
    }
}

struct ClubCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            card
            SourceLink(source: .screening).padding(.leading, 18)
        }
    }

    private var card: some View {
        Link(destination: Links.club45) {
            HStack(alignment: .top, spacing: 14) {
                Text("45")
                    .font(.poopalz(.title, weight: .heavy))
                    .foregroundStyle(.white)
                    .frame(width: 60, height: 60)
                    .background(Palette.teal, in: .circle)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("The 45 Club").font(.poopalz(.headline, weight: .heavy)).foregroundStyle(Palette.cocoa)
                    Text("Colorectal cancer screening starts at 45, and an at-home stool test counts. Bring a pal.")
                        .font(.poopalz(.subheadline, weight: .regular))
                        .foregroundStyle(Palette.muted)
                        .multilineTextAlignment(.leading)
                    Text("Join the club")
                        .font(.poopalz(.subheadline, weight: .bold))
                        .foregroundStyle(Palette.accent)
                }
                Spacer(minLength: 0)
                Glyph(kind: .chevronRight, size: 20, color: Palette.accent)
            }
            .padding(18)
            .background(Palette.card, in: .rect(cornerRadius: 26, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(Palette.line))
        }
        .accessibilityLabel("The 45 Club: colorectal cancer screening starts at 45. Opens poopalz.org.")
    }
}

struct EditProfileSheet: View {
    let account: Account
    @Environment(AppModel.self) private var model
    @Environment(\.ouroFoldSheetClose) private var close

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Your profile").font(.poopalz(.title3)).foregroundStyle(Palette.cocoa).accessibilityAddTraits(.isHeader)
                ProfileForm(name: account.name, handle: account.handle, saveLabel: "Save") { name, handle in
                    try await model.updateProfile(name: name, handle: handle)
                    close()
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 28)
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Palette.cream)
    }
}
