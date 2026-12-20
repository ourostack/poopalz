import OuroHX
import PoopalzCore
import SwiftUI

/// Your invite link, adding a pal by code, and the list.
struct PalsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.ouroToast) private var toast
    @State private var code = ""
    @State private var codeError: String?
    @State private var adding = false
    @State private var removing: Pal?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    inviteCard
                    addCard
                    list
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
            }
            .background(Palette.cream)
            .navigationTitle("Pals")
            .toolbarBackground(Palette.cream, for: .navigationBar)
            .refreshable { await model.refreshPals() }
            .task { await model.refreshPals() }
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
        VStack(spacing: 14) {
            PalArt(pose: .highFive, height: 110)
            Text("Pooping is better with pals")
                .font(.poopalz(.title3, weight: .heavy))
                .foregroundStyle(Palette.cocoa)
                .multilineTextAlignment(.center)
            if let account = model.account, let url = model.inviteURL {
                Text("Your code: \(account.inviteCode)")
                    .font(.subheadline.monospaced().weight(.semibold))
                    .foregroundStyle(Palette.muted)
                    .textSelection(.enabled)
                ShareLink(item: url, subject: Text("Be my Poopalz pal"), message: Text("Be my pal on Poopalz 💩 Because sharing is caring.")) {
                    Label("Share my invite link", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
                }
                .buttonStyle(.ouro(.solid, size: .lg, shape: .pill, fullWidth: true))
                .accessibilityIdentifier("pals.share")
            } else {
                Text("Your invite link appears once you're online.")
                    .font(.subheadline)
                    .foregroundStyle(Palette.muted)
                OuroButton("Try again", systemImage: "arrow.clockwise", variant: .soft, shape: .pill) {
                    Task { await model.ensureAccount() }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(20)
        .background(Palette.card, in: .rect(cornerRadius: 28, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(Palette.line))
    }

    private var addCard: some View {
        PoopalzCard {
            VStack(alignment: .leading, spacing: 12) {
                Text("Add a pal").font(.poopalz(.headline)).foregroundStyle(Palette.cocoa)
                OuroTextField("Pal's code or link", text: $code, placeholder: "k3x9qa2m", error: codeError, onSubmit: add)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("pals.code")
                OuroButton("Add pal", systemImage: "person.badge.plus", shape: .pill, fullWidth: true, loading: adding, action: add)
                    .disabled(code.trimmingCharacters(in: .whitespaces).isEmpty)
                    .accessibilityIdentifier("pals.add")
            }
        }
    }

    private func add() {
        adding = true
        codeError = nil
        Task {
            do {
                let pal = try await model.addPal(code: code)
                code = ""
                toast("\(pal.name) is your pal now 🙌", tone: .success)
            } catch {
                codeError = error.localizedDescription
            }
            adding = false
        }
    }

    @ViewBuilder private var list: some View {
        if model.pals.isEmpty {
            PalEmptyState(pose: .sleepy, title: "No pals yet", message: "Share your link and your pals show up here. It's quiet in here without them.")
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Text("Your pals (\(model.pals.count))")
                    .font(.poopalz(.headline))
                    .foregroundStyle(Palette.cocoa)
                    .accessibilityAddTraits(.isHeader)
                VStack(spacing: 0) {
                    ForEach(Array(model.pals.enumerated()), id: \.element.id) { index, pal in
                        if index > 0 { Divider().overlay(Palette.line).padding(.leading, 68) }
                        HStack(spacing: 12) {
                            OuroAvatar(name: pal.name, idForColor: pal.id, size: .md)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(pal.name).font(.body.weight(.semibold)).foregroundStyle(Palette.cocoa)
                                if let handle = pal.handle { Text("@\(handle)").font(.footnote).foregroundStyle(Palette.muted) }
                            }
                            Spacer()
                            OuroButton(name: "Remove \(pal.name)", tone: .secondary, variant: .plain, action: { removing = pal }) {
                                Image(systemName: "person.crop.circle.badge.minus")
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .accessibilityElement(children: .combine)
                        .accessibilityAction(named: "Remove") { removing = pal }
                    }
                }
                .background(Palette.card, in: .rect(cornerRadius: 24, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Palette.line))
            }
        }
    }
}
