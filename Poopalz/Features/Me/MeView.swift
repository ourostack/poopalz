import OuroHX
import PoopalzCore
import SwiftUI

/// Your stats, your private Gut Report, gentle nudges, export and the delete buttons.
struct MeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.ouroToast) private var toast
    @State private var confirmDeleteLog = false
    @State private var confirmDeleteAccount = false
    @State private var exporting = false
    @State private var renaming = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    profile
                    stats
                    if !model.redFlags.isEmpty { RedFlagCard(flags: model.redFlags) }
                    GutReportCard(report: model.report, hasLog: model.log.count > 0)
                    ClubCard()
                    exportCard
                    dangerZone
                    Link("Privacy at Poopalz", destination: Links.privacy)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Palette.accent)
                        .padding(.top, 4)
                    Text("Poopalz helps you notice and nudges you to check. It doesn't diagnose anything.")
                        .font(.caption)
                        .foregroundStyle(Palette.muted)
                        .multilineTextAlignment(.center)
                        .padding(.bottom, 24)
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
            }
            .background(Palette.cream)
            .navigationTitle("Me")
            .toolbarBackground(Palette.cream, for: .navigationBar)
        }
        .sheet(isPresented: $exporting) {
            ExportSheet(log: model.log, name: model.displayName ?? "Me")
                .presentationDetents([.medium])
                .presentationBackground(Palette.cream)
        }
        .sheet(isPresented: $renaming) {
            RenameSheet(name: model.displayName ?? "") { name in
                try await model.rename(name)
            }
            .presentationDetents([.height(280)])
            .presentationBackground(Palette.cream)
        }
        .ouroConfirmDialog("Delete your whole log?", isPresented: $confirmDeleteLog,
                           description: "Every drop and detail on this phone goes. Your pals and account stay.",
                           confirmLabel: "Delete log", tone: .destructive) {
            model.deleteLog()
            toast("Your log is gone. Fresh start!", tone: .secondary)
        }
        .ouroConfirmDialog("Delete your account?", isPresented: $confirmDeleteAccount,
                           description: "This removes your account, your pals and your drops from Poopalz, and wipes your log from this phone. It can't be undone.",
                           confirmLabel: "Delete account", tone: .destructive) {
            try await model.deleteAccount()
        }
    }

    private var profile: some View {
        HStack(spacing: 14) {
            OuroAvatar(name: model.displayName ?? "You", idForColor: model.account?.id, size: .xl)
            VStack(alignment: .leading, spacing: 2) {
                Text(model.displayName ?? "You")
                    .font(.poopalz(.title2, weight: .heavy))
                    .foregroundStyle(Palette.cocoa)
                if let handle = model.account?.handle {
                    Text("@\(handle)").font(.subheadline).foregroundStyle(Palette.muted)
                } else if model.offline {
                    Text("Offline").font(.subheadline).foregroundStyle(Palette.muted)
                }
            }
            Spacer()
            OuroButton(name: "Change your name", variant: .soft, shape: .pill, action: { renaming = true }) {
                Image(systemName: "pencil")
            }
        }
        .padding(.vertical, 6)
    }

    private var stats: some View {
        HStack(spacing: 12) {
            StatTile(value: "\(model.log.count)", label: "Poo Count", emoji: "💩")
                .accessibilityIdentifier("me.count")
            StatTile(value: "\(model.streak)", label: model.streak == 1 ? "day streak" : "day streak", emoji: "🔥")
        }
    }

    private var exportCard: some View {
        PoopalzCard {
            VStack(alignment: .leading, spacing: 10) {
                Label("For your doctor", systemImage: "doc.text.fill")
                    .font(.poopalz(.headline))
                    .foregroundStyle(Palette.cocoa)
                Text("Export your log as a PDF or a spreadsheet and share it only if you choose to.")
                    .font(.subheadline)
                    .foregroundStyle(Palette.muted)
                OuroButton("Export my log", systemImage: "square.and.arrow.up", variant: .soft, shape: .pill) { exporting = true }
                    .disabled(model.log.count == 0)
            }
        }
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
}

struct StatTile: View {
    let value: String
    let label: String
    let emoji: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(emoji).font(.title2).accessibilityHidden(true)
            Text(value)
                .font(.poopalz(.largeTitle, weight: .heavy))
                .foregroundStyle(Palette.accent)
                .contentTransition(.numericText())
            Text(label).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Palette.card, in: .rect(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Palette.line))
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
                    Text("This week").font(.caption.weight(.bold)).foregroundStyle(Palette.muted)
                }
                .accessibilityAddTraits(.isHeader)
                if hasLog {
                    ForEach(report.lines, id: \.self) { line in
                        Text(line).font(.body).foregroundStyle(Palette.cocoa)
                    }
                    if report.weekMix.total > 0 {
                        FormMixBar(title: "This week", mix: report.weekMix)
                        if report.baselineMix.total >= 3 { FormMixBar(title: "Your usual", mix: report.baselineMix) }
                        HStack(spacing: 14) {
                            ForEach(StoolForm.allCases, id: \.self) { form in
                                Label(form.label, systemImage: "circle.fill")
                                    .font(.caption)
                                    .foregroundStyle(Palette.muted)
                                    .labelStyle(SwatchLabel(color: form.color))
                            }
                        }
                    }
                } else {
                    Text("Drop your first one and your report starts here. It's private: only you see it.")
                        .font(.body)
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
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(Palette.muted)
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
                    Text(flag.words).font(.body).foregroundStyle(Palette.cocoa)
                }
                Text("Most of the time it's something harmless, but a doctor should be the one to say so.")
                    .font(.subheadline)
                    .foregroundStyle(Palette.muted)
                Link(destination: Links.checkup) {
                    Label("When to see a doctor", systemImage: "arrow.up.right")
                        .font(.subheadline.weight(.bold))
                }
                .foregroundStyle(Palette.accent)
            }
        }
        .accessibilityIdentifier("me.redFlag")
    }
}

struct ClubCard: View {
    var body: some View {
        Link(destination: Links.club45) {
            HStack(alignment: .top, spacing: 14) {
                Text("45")
                    .font(.poopalz(.title, weight: .heavy))
                    .foregroundStyle(Palette.cream)
                    .frame(width: 60, height: 60)
                    .background(Palette.accent, in: .circle)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("The 45 Club").font(.poopalz(.headline, weight: .heavy)).foregroundStyle(Palette.cocoa)
                    Text("Colorectal cancer screening starts at 45, and an at-home stool test counts. Bring a pal.")
                        .font(.subheadline)
                        .foregroundStyle(Palette.muted)
                        .multilineTextAlignment(.leading)
                    Text("Join the club")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Palette.accent)
                }
                Spacer(minLength: 0)
                Image(systemName: "arrow.up.right").foregroundStyle(Palette.accent).accessibilityHidden(true)
            }
            .padding(18)
            .background(Palette.card, in: .rect(cornerRadius: 26, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(Palette.line))
        }
        .accessibilityLabel("The 45 Club: colorectal cancer screening starts at 45. Opens poopalz.org.")
    }
}

struct RenameSheet: View {
    @State var name: String
    let onSave: (String) async throws -> Void
    @State private var error: String?
    @State private var saving = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Your name").font(.poopalz(.title3)).foregroundStyle(Palette.cocoa).padding(.top, 24)
            OuroTextField("Display name", text: $name, error: error, required: true)
            OuroButton("Save", shape: .pill, fullWidth: true, loading: saving) {
                saving = true
                Task {
                    do {
                        try await onSave(name)
                        dismiss()
                    } catch {
                        self.error = error.localizedDescription
                    }
                    saving = false
                }
            }
        }
        .padding(.horizontal, 20)
    }
}
