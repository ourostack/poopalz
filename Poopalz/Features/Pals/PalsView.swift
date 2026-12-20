import OuroHX
import PoopalzCore
import SwiftUI

/// Your pals in his 2019 rows, your invite link, and his quarter-circle "+" to add a pal by code.
struct PalsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.ouroToast) private var toast
    @State private var code = ""
    @State private var codeError: String?
    @State private var adding = false
    @State private var addSheet = false
    @State private var removing: Pal?

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottomLeading) {
                ScrollView {
                    VStack(spacing: 0) {
                        inviteCard
                            .padding(.horizontal, 20)
                            .padding(.vertical, 16)
                        list
                    }
                    .padding(.bottom, 110)
                }
                .background(Palette.cream)
                .refreshable { await model.refreshPals() }
                QuarterButton(label: "Add a pal") { addSheet = true }
                    .accessibilityIdentifier("pals.addButton")
            }
            .poopalzTopBar("My Pals")
            .task { await model.refreshPals() }
        }
        .sheet(isPresented: $addSheet) {
            addSheetBody
                .presentationDetents([.height(330)])
                .presentationBackground(Palette.cream)
                .presentationCornerRadius(32)
        }
        .ouroConfirmDialog("Remove \(removing?.name ?? "this pal")?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                           description: "You'll stop seeing each other's drops. You can add them again with their code.",
                           confirmLabel: "Remove", tone: .destructive) {
            if let pal = removing {
                try await model.removePal(pal)
                toast("\(pal.name) removed", tone: .secondary)
            }
        }
        .ouroConfirmDialog("Add a pal?", isPresented: Binding(get: { model.pendingInvite != nil }, set: { if !$0 { model.pendingInvite = nil } }),
                           description: "Someone shared their Poopalz link with you (code \(model.pendingInvite ?? "")). Add them as a pal?",
                           confirmLabel: "Add pal") {
            if let invite = model.pendingInvite {
                model.pendingInvite = nil
                let pal = try await model.addPal(code: invite)
                toast("\(pal.name) is your pal now 🙌", tone: .success)
            }
        }
    }

    private var inviteCard: some View {
        VStack(spacing: 12) {
            PalArt(pose: .highFive, height: 96, alive: true)
            Text("Pooping is better with pals")
                .font(.poopalz(.title3, weight: .heavy))
                .foregroundStyle(Palette.cocoa)
                .multilineTextAlignment(.center)
            if let account = model.account, let url = model.inviteURL {
                Text("Your code: \(account.inviteCode)")
                    .font(.poopalz(.subheadline, weight: .semibold))
                    .foregroundStyle(Palette.muted)
                    .textSelection(.enabled)
                ShareLink(item: url, subject: Text("Be my Poopalz pal"), message: Text("Be my pal on Poopalz 💩 Because sharing is caring.")) {
                    Label("Share my invite link", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
                }
                .buttonStyle(.ouro(.solid, size: .lg, shape: .pill, fullWidth: true))
                .accessibilityIdentifier("pals.share")
            } else {
                Text("Your invite link appears once you're online.")
                    .font(.poopalz(.subheadline, weight: .regular))
                    .foregroundStyle(Palette.muted)
                OuroButton("Try again", systemImage: "arrow.clockwise", variant: .soft, shape: .pill) {
                    Task { await model.ensureAccount() }
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var addSheetBody: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Add a pal").font(.poopalz(.title2, weight: .heavy)).foregroundStyle(Palette.cocoa)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button { addSheet = false } label: {
                    Glyph(kind: .close, size: 22, color: Palette.accent)
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.ouroPress)
                .accessibilityLabel("Close")
                .accessibilityIdentifier("pals.addClose")
            }
            Text("Type the code from their invite, or paste their link.")
                .font(.poopalz(.subheadline, weight: .regular))
                .foregroundStyle(Palette.muted)
            OuroTextField("Pal's code or link", text: $code, placeholder: "k3x9qa2m", error: codeError, onSubmit: add)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityIdentifier("pals.code")
            OuroButton("Add pal", systemImage: "person.badge.plus", size: .lg, shape: .pill, fullWidth: true, loading: adding, action: add)
                .disabled(code.trimmingCharacters(in: .whitespaces).isEmpty)
                .accessibilityIdentifier("pals.add")
        }
        .padding(.horizontal, 20)
        .padding(.top, 24)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private func add() {
        adding = true
        codeError = nil
        Task {
            do {
                let pal = try await model.addPal(code: code)
                code = ""
                addSheet = false
                toast("\(pal.name) is your pal now 🙌", tone: .success)
            } catch {
                codeError = error.localizedDescription
            }
            adding = false
        }
    }

    @ViewBuilder private var list: some View {
        if model.pals.isEmpty {
            PalEmptyState(pose: .sleepy, title: "No pals yet", message: "Add pals and start pooping! Share your link above, or tap the + down there 👇")
        } else {
            VStack(alignment: .leading, spacing: 0) {
                Text("Your pals (\(model.pals.count))")
                    .font(.poopalz(.footnote, weight: .heavy))
                    .textCase(.uppercase)
                    .kerning(0.6)
                    .foregroundStyle(Palette.muted)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 8)
                    .accessibilityAddTraits(.isHeader)
                ForEach(Array(model.pals.enumerated()), id: \.element.id) { index, pal in
                    PalRow(index: index, title: pal.name, subtitle: pal.handle.map { "@\($0)" }) {
                        Button { removing = pal } label: {
                            Glyph(kind: .close, size: 16, color: .white)
                                .frame(width: 34, height: 34)
                                .overlay(Circle().strokeBorder(.white.opacity(0.9), lineWidth: 1.5))
                                .frame(width: 44, height: 44)
                                .contentShape(.rect)
                        }
                        .buttonStyle(.ouroPress)
                        .accessibilityLabel("Remove \(pal.name)")
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityAction(named: "Remove") { removing = pal }
                }
            }
        }
    }
}

/// One of his 2019 rows: full width, in his row colours (cycling), the name in bold white caps, the sub-line smaller.
struct PalRow<Accessory: View>: View {
    let index: Int
    let title: String
    var subtitle: String?
    @ViewBuilder var accessory: Accessory

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.poopalz(.title3, weight: .heavy))
                    .textCase(.uppercase)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if let subtitle {
                    Text(subtitle)
                        .font(.poopalz(.footnote, weight: .medium))
                        .opacity(0.92)
                        .lineLimit(1)
                }
            }
            .onRowColour()
            Spacer(minLength: 8)
            accessory
        }
        .padding(.leading, 20)
        .padding(.trailing, 12)
        .frame(maxWidth: .infinity, minHeight: 72, alignment: .leading)
        .background(Palette.row(index))
    }
}

extension PalRow where Accessory == EmptyView {
    init(index: Int, title: String, subtitle: String? = nil) {
        self.init(index: index, title: title, subtitle: subtitle) { EmptyView() }
    }
}
