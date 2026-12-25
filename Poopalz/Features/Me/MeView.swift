import OuroHX
import PoopalzCore
import SwiftUI

/// Your stats, your private Gut Report, gentle nudges, export and the delete buttons.
struct MeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.ouroToast) private var toast
    @State private var stoppingBackup = false
    @State private var restartingBackup = false
    @State private var confirmDeleteLog = false
    @State private var confirmDeleteAccount = false
    @OuroKeptState private var exporting: Int? = nil
    @OuroKeptState private var editing: Int? = nil
    @OuroKeptState private var showingSources: Int? = nil
    @OuroKeptState private var reviewing: Int? = nil
    @State private var forgettingWhere = false
    @State private var confirmSignOut = false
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
                    if let review = model.review { ReviewCard(review: review) { reviewing = model.visit } }
                    stats
                    if model.log.count > 0, !besideTheLog { logLink }
                    if !model.redFlags.isEmpty { RedFlagCard(flags: model.redFlags) }
                    GutReportCard(report: model.report, hasLog: model.log.count > 0)
                    BadgesCard()
                    ClubCard()
                    exportCard
                    accountCard
                    dangerZone
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 24) { links }
                        VStack(spacing: 14) { links }
                    }
                    .font(.poopalz(.footnote, weight: .semibold))
                    .foregroundStyle(Palette.accent)
                    .padding(.top, 4)
                    Text("Poopalz helps you notice and nudges you to check. It doesn't diagnose anything.")
                        .font(.poopalz(.caption, weight: .regular))
                        .foregroundStyle(Palette.muted)
                        .multilineTextAlignment(.center)
                    OuroButton("Where our health facts come from", variant: .plain) { showingSources = model.visit }
                        .accessibilityIdentifier("me.sources")
                        .padding(.bottom, 24)
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
            }
            .background(Palette.cream)
            .poopalzTopBar("Me")
        }
        .ouroFoldSheet(isPresented: model.sheet($exporting), surface: Palette.cream) {
            ExportSheet(log: model.log, name: model.displayName ?? "Me")
                .presentationDetents([.medium])
                .presentationBackground(Palette.cream)
        }
        .ouroFoldSheet(isPresented: model.sheet($editing), surface: Palette.cream) {
            if let account = model.account { EditProfileSheet(account: account) }
        }
        .ouroFoldSheet(isPresented: model.sheet($reviewing), surface: Palette.cream) {
            if let review = model.review {
                ReviewSheet(review: review)
                    .presentationDetents([.large])
                    // With one height iOS hides the handle, and nothing else here says how to close it.
                    .presentationDragIndicator(.visible)
                    .presentationBackground(Palette.cream)
            }
        }
        .poopalzConfirm("Forget where you've been?", isPresented: $forgettingWhere, description: "It takes every place out of your log and stops keeping new ones.",
                        confirmLabel: "Forget", tone: .destructive) { model.forgetWhere() }
        .ouroFoldSheet(isPresented: model.sheet($showingSources), surface: Palette.cream) { SourcesSheet() }
        .ouroConfirmDialog("Sign out?", isPresented: $confirmSignOut,
                           description: "Your pals and handle will be here when you sign back in. Your log will be too.",
                           confirmLabel: "Sign out") {
            await model.signOut()
        }
        .poopalzConfirm("Stop backing up?", isPresented: $stoppingBackup, description: "We'll delete the backup. Your log stays on this phone, but a new phone won't get it.",
                        confirmLabel: "Stop", tone: .destructive) { try await model.turnOffBackup() }
        .poopalzConfirm("Start over?", isPresented: $restartingBackup, description: "This deletes the backup you can't open and backs up this phone's log instead. If your old phone still works, copy its key first.",
                        confirmLabel: "Delete the old backup", tone: .destructive) {
            try await model.turnOnBackup(droppingBackup: true)
        }
        .ouroConfirmDialog("Delete your whole log?", isPresented: $confirmDeleteLog,
                           description: "Every drop, detail and picture goes, on all your phones. Your pals and account stay.",
                           confirmLabel: "Delete log", tone: .destructive) {
            model.deleteLog()
            if model.logUnsaved { toast(AppModel.unsavedWords, tone: .destructive) } else { toast("Your log is gone. Fresh start!", tone: .secondary) }
        }
        .poopalzConfirm("Delete your account?", isPresented: $confirmDeleteAccount,
                           description: "This removes your account, your pals and your drops from Poopalz, and wipes your log from this phone. To wipe it from your other phones too, open the latest Poopalz there while they're online. It can't be undone.",
                           confirmLabel: "Delete account", tone: .destructive) {
            try await model.deleteAccount()
        }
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
            OuroButton("Edit profile", systemImage: "pencil", variant: .soft, size: .sm, shape: .pill) { editing = model.visit }
                .padding(.top, 6)
                .accessibilityIdentifier("me.edit")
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
            LogScreen(entries: model.log.entries)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "lock.fill").accessibilityHidden(true)
                Text(LogDay.linkTitle(count: model.log.count))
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
        .buttonStyle(.ouroPress)
        .accessibilityHint("Your private log")
        .accessibilityIdentifier("me.log")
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

    /// Where your things live, and what Poopalz counts.
    private var accountCard: some View {
        @Bindable var telemetry = model.telemetry
        return PoopalzCard {
            VStack(alignment: .leading, spacing: 14) {
                Text("Your log, your business").font(.poopalz(.headline)).foregroundStyle(Palette.cocoa).accessibilityAddTraits(.isHeader)
                if model.isSignedIn { LogBackupSection(turningOff: $stoppingBackup, startingOver: $restartingBackup) }
                if model.account != nil { FindableToggle() }
                if model.account != nil {
                    Toggle(isOn: Binding(get: { model.remembersWhere }, set: { on in
                        guard on else { return forgettingWhere = true }
                        Task { if await !model.rememberWhere() { toast("Turn on Location for Poopalz in Settings first.", tone: .destructive) } }
                    })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Remember where").font(.poopalz(.subheadline, weight: .semibold)).foregroundStyle(Palette.cocoa)
                            Text("Puts a 💩 on a map for your year in review. Roughly where, in your private log. Pals never get it.")
                                .font(.poopalz(.footnote, weight: .regular))
                                .foregroundStyle(Palette.muted)
                        }
                    }
                    .tint(Palette.teal)
                    .accessibilityIdentifier("me.where")
                }
                Toggle(isOn: $telemetry.isOn) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Help fix Poopalz").font(.poopalz(.subheadline, weight: .semibold)).foregroundStyle(Palette.cocoa)
                        Text("Sends us crash reports, and counts like how many drops there were today. We don't store who, and nothing from your log is sent.")
                            .font(.poopalz(.footnote, weight: .regular))
                            .foregroundStyle(Palette.muted)
                    }
                }
                .tint(Palette.teal)
                .accessibilityIdentifier("me.telemetry")
                OuroButton("Sign out", systemImage: "rectangle.portrait.and.arrow.right", variant: .soft, shape: .pill) { confirmSignOut = true }
                    .accessibilityIdentifier("me.signOut")
            }
        }
    }

    @ViewBuilder private var links: some View {
        Link("Privacy at Poopalz", destination: Links.privacy)
        Link("Get help", destination: Links.support)
        Link("Tell us something", destination: Links.tellUs)
            .accessibilityIdentifier("me.tellUs")
    }

    private var dangerZone: some View {
        VStack(spacing: 8) {
            OuroButton("Delete all log data", systemImage: "trash", tone: .destructive, variant: .outline, shape: .pill, fullWidth: true) {
                confirmDeleteLog = true
            }
            OuroButton("Delete account", systemImage: "person.crop.circle.badge.xmark", tone: .destructive, variant: .plain, fullWidth: true) {
                confirmDeleteAccount = true
            }
            .accessibilityIdentifier("me.deleteAccount")
        }
        .padding(.top, 8)
    }
}

enum Links {
    static let checkup = URL(string: "https://poopalz.org/checkup")!
    static let club45 = URL(string: "https://poopalz.org/45")!
    static let privacy = URL(string: "https://poopalz.org/privacy")!
    static let support = URL(string: "https://poopalz.com/support")!
    /// An email, with the version on it.
    static let tellUs = URL(string: "mailto:support@poopalz.com?subject=\("Poopalz idea (\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"))".addingPercentEncoding(withAllowedCharacters: .alphanumerics)!)")!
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
