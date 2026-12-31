import OuroHX
import PoopalzCore
import SwiftUI

/// Your pals in his 2019 rows, then your invite link, people you might know and "Let pals find me", and his "+" to add a pal by code. With no pals, inviting is the page.
struct PalsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.ouroToast) private var toast
    @OuroKeptState private var addSheet: Int? = nil
    @State private var parting: Parting?
    @State private var asking = false
    @OuroKeptState private var showingCode: Int? = nil
    @State private var replacingLink = false
    @State private var scroll = ScrollPosition()

    /// A way to part with a pal, waiting for a yes.
    private struct Parting: Equatable {
        enum Way { case remove, block, report }
        var pal: Pal
        var way: Way

        var title: String {
            switch way {
            case .remove: "Remove \(pal.name)?"
            case .block: "Block \(pal.name)?"
            case .report: "Report \(pal.name)?"
            }
        }

        var words: String {
            switch way {
            case .remove: "You'll stop seeing each other's drops. You can add them again with their code."
            case .block: "You'll stop being pals, your drops disappear from each other's feeds, and neither of you can add the other again. We won't tell them."
            case .report: "We'll look at their name, their handle and what they sent you within a day. You'll be blocked from each other too. We won't tell them it was you."
            }
        }

        var yes: String {
            switch way {
            case .remove: "Remove"
            case .block: "Block"
            case .report: "Report and block"
            }
        }
    }

    var body: some View {
        PoopalzStack {
            ScrollView {
                VStack(spacing: 0) {
                    if model.inviteIsDead {
                        DeadInviteNote()
                            .padding(.horizontal, 20)
                            .padding(.top, 16)
                    }
                    requests
                    list
                    inviteCard
                        .padding(.horizontal, 20)
                        .padding(.vertical, 16)
                    waiting
                    suggestions
                    if model.account != nil {
                        FindableToggle()
                            .padding(.horizontal, 20)
                            .padding(.vertical, 16)
                    }
                }
                .padding(.bottom, 24)
            }
            .scrollPosition($scroll)
            .onChange(of: model.deadInvites) { scroll.scrollTo(edge: .top) }
            .background(Palette.cream)
            .refreshable { await model.refreshPals() }
            .poopalzTopBar("My Pals")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    AddButton(label: "Add a pal") { addSheet = model.visit }
                        .accessibilityIdentifier("pals.addButton")
                }
                .sharedBackgroundVisibility(.hidden)
            }
            .task { if model.isInFront { await model.refreshPals() } }
        }
        .ouroFoldSheet(isPresented: model.sheet($addSheet), surface: Palette.cream, closeLabel: nil) { AddPalSheet() }
        .ouroFoldSheet(isPresented: model.sheet($showingCode), surface: Palette.cream) { if let account = model.account { InviteCodeSheet(account: account) } }
        // Turning the page, or opening an invite, is a no to whatever was being asked.
        .onChange(of: model.visit) { (asking, replacingLink) = (false, false) }
        .poopalzConfirm("Get a new link?", isPresented: $replacingLink, description: "Your old link and code stop working. Your pals stay your pals.", confirmLabel: "Get a new link") {
            try await model.newInviteLink()
            toast("New link, who dis", tone: .success)
        }
        .poopalzConfirm(parting?.title ?? "Remove pal?", isPresented: $asking, description: parting?.words, confirmLabel: parting?.yes ?? "Remove", tone: .destructive) {
            guard let parting else { return }
            if parting.way == .remove { try await model.removePal(parting.pal) } else { try await model.block(parting.pal, report: parting.way == .report) }
            toast(parting.way == .report ? "Thanks. We'll take a look." : "\(parting.pal.name) is gone", tone: .secondary)
        }
        .poopalzConfirm("Add a pal?", isPresented: Binding(get: { model.offersInvite }, set: { if !$0 { model.pendingInvite = nil } }),
                           description: model.inviter.map { "\($0.name) (@\($0.handle)) sent you their link. You'll each know when the other one goes." }
                               ?? "Someone sent you their link. You'll each know when the other one goes.",
                           confirmLabel: "Add pal") {
            if let invite = model.pendingInvite {
                do {
                    let pal = try await model.addPal(code: invite)
                    toast("\(pal.name) is your pal now 🙌", tone: .success)
                } catch let error as PoopalzServiceError where error.isUnknownInvite { model.inviteDied(invite) }
            }
        }
    }

    private func ask(_ way: Parting.Way, _ pal: Pal) {
        parting = Parting(pal: pal, way: way)
        asking = true
    }

    private func mute(_ pal: Pal, _ on: Bool) {
        Task {
            do {
                try await model.mute(pal, on)
                toast(on ? "Shh. No more pings from \(pal.name)." : "\(pal.name) can ping you again", tone: .success)
            } catch { toast(error.localizedDescription, tone: .destructive) }
        }
    }

    private var inviteCard: some View {
        VStack(spacing: 12) {
            if model.isAlone {
                PalArt(pose: .highFive, height: 96, alive: true)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("High five")
                    .accessibilityIdentifier("pals.highFive")
                Text("Pooping is better with pals")
                    .font(.poopalz(.title3, weight: .heavy))
                    .foregroundStyle(Palette.cocoa)
                    .multilineTextAlignment(.center)
            }
            if let account = model.account {
                InviteButtons(account: account, more: !model.isAlone)
                Menu {
                    Button("Show it as a QR code", systemImage: "qrcode") { showingCode = model.visit }
                    Button("Copy my link", systemImage: "doc.on.doc") {
                        UIPasteboard.general.url = InviteLink.url(for: account.inviteCode)
                        toast("Copied", tone: .success)
                    }
                    Button("Get a new link", systemImage: "arrow.triangle.2.circlepath") { replacingLink = true }
                } label: {
                    Label("Your code: \(account.inviteCode)", systemImage: "qrcode")
                        .font(.poopalz(.subheadline, weight: .semibold))
                        .foregroundStyle(Palette.muted)
                        .frame(minHeight: 44)
                        .contentShape(.rect)
                }
                .accessibilityIdentifier("pals.myCode")
            }
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private var list: some View {
        if !model.pals.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                header("Your pals (\(model.pals.count))").padding(.top, 16)
                ForEach(Array(model.pals.enumerated()), id: \.element.id) { index, pal in
                    PalRow(index: index, title: pal.name + (streak(pal) > 0 ? " 🔥 \(streak(pal))" : ""),
                           subtitle: [pal.handle.map { "@\($0)" }, (pal.best ?? 0) > max(1, streak(pal)) ? "Best 🔥 \(pal.best ?? 0)" : nil, pal.muted == true ? "Muted" : nil].compactMap(\.self).joined(separator: " · ")) {
                        RowMenu(name: pal.name, id: "pals.more") {
                            Button(pal.muted == true ? "Unmute" : "Mute", systemImage: pal.muted == true ? "bell" : "bell.slash") { mute(pal, pal.muted != true) }
                            Button("Remove", systemImage: "person.badge.minus") { ask(.remove, pal) }
                            Button("Block", systemImage: "hand.raised", role: .destructive) { ask(.block, pal) }
                            Button("Report", systemImage: "flag", role: .destructive) { ask(.report, pal) }
                        }
                    }
                }
            }
        }
    }

    private func streak(_ pal: Pal) -> Int { pal.streak ?? 0 }

    private func header(_ words: String) -> some View {
        Text(words)
            .font(.poopalz(.footnote, weight: .heavy))
            .textCase(.uppercase)
            .kerning(0.6)
            .foregroundStyle(Palette.muted)
            .padding(.horizontal, 20)
            .padding(.bottom, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }

    /// People who asked by your handle. A no is quiet: they aren't told.
    @ViewBuilder private var requests: some View {
        if !model.requests.isEmpty {
            header(model.requests.count == 1 ? "Someone wants in" : "\(model.requests.count) people want in").padding(.top, 16)
            ForEach(Array(model.requests.enumerated()), id: \.element.id) { index, person in
                PalRow(index: index, title: person.name, subtitle: person.handle.map { "@\($0)" }) {
                    OuroButton("Be pals", variant: .soft, shape: .pill, action: { answer(person, yes: true) })
                        .accessibilityLabel("Be pals with \(person.name)")
                        .accessibilityIdentifier("pals.accept")
                    RowMenu(name: person.name, id: "pals.requestMore") {
                        Button("Not now", systemImage: "xmark") { answer(person, yes: false) }
                        Button("Block", systemImage: "hand.raised", role: .destructive) { ask(.block, person) }
                        Button("Report", systemImage: "flag", role: .destructive) { ask(.report, person) }
                    }
                }
            }
        }
    }

    private func answer(_ person: Pal, yes: Bool) {
        Task {
            do {
                try await model.answer(person, yes: yes)
                if yes { toast("You and \(person.name) are a duo 🙌", tone: .success) }
            } catch { toast(error.localizedDescription, tone: .destructive) }
        }
    }

    @ViewBuilder private var waiting: some View {
        if !model.inviteList.isEmpty {
            header("Who you've invited").padding(.top, 24)
            InvitedList(startIndex: model.pals.count)
        }
    }

    /// Pals of your pals. Only people who let pals find them show up.
    @ViewBuilder private var suggestions: some View {
        if !model.suggestions.isEmpty {
            header("You might know").padding(.top, 24)
            ForEach(Array(model.suggestions.enumerated()), id: \.element.id) { index, person in
                PalRow(index: model.pals.count + model.inviteList.count + index, title: person.name, subtitle: "@\(person.handle) · pals with \(person.via)") {
                    AskButton(name: person.name, handle: person.handle)
                    RowMenu(name: person.name, id: "pals.suggestionMore") {
                        Button("Hide", systemImage: "eye.slash") {
                            Task { do { try await model.hide(person) } catch { toast(error.localizedDescription, tone: .destructive) } }
                        }
                    }
                }
            }
        }
    }
}

/// Asks someone to be your pal, and says so once it has.
struct AskButton: View {
    @Environment(AppModel.self) private var model
    @Environment(\.ouroToast) private var toast
    let name: String
    let handle: String
    /// Who they are in your contacts, when that's where you found them.
    var person: AppModel.Invitee?
    /// Kept by handle, as a list can show several of these.
    @OuroKeptState private var asked: Bool

    init(name: String, handle: String, person: AppModel.Invitee? = nil) {
        (self.name, self.handle, self.person) = (name, handle, person)
        _asked = OuroKeptState(wrappedValue: false, "asked.\(handle)")
    }

    var body: some View {
        OuroButton(asked ? "Asked" : "Add", variant: .soft, shape: .pill) {
            let asked = $asked
            Task {
                do {
                    let pal = try await model.ask(handle: handle, person: person)
                    asked.wrappedValue = true
                    toast(pal == nil ? "Asked! You'll be pals when \(name) says yes." : "You and \(name) are a duo 🙌", tone: .success)
                } catch { toast(error.localizedDescription, tone: .destructive) }
            }
        }
        .disabled(asked)
        .accessibilityLabel(asked ? "Asked \(name)" : "Add \(name)")
        .accessibilityIdentifier("pals.ask")
    }
}

/// "Let pals find me" for your account. My Pals and Settings show it.
struct FindableToggle: View {
    @Environment(AppModel.self) private var model
    @Environment(\.ouroToast) private var toast

    var body: some View {
        FindableSwitch(isOn: Binding(get: { model.account?.findable == true }, set: { on in
            Task { do { try await model.setFindable(on) } catch { toast(error.localizedDescription, tone: .destructive) } }
        }), by: model.account?.findableBy ?? [])
    }
}

/// The switch, and who it lets find you. Joining shows it on, before there's an account.
struct FindableSwitch: View {
    @Binding var isOn: Bool
    /// What you signed up with. Pals can find you by `phone` and `email`.
    let by: [String]

    private var who: String {
        let ways = [by.contains("phone") ? "number" : nil, by.contains("email") ? "email" : nil].compactMap(\.self)
        return ways.isEmpty ? "Your pals' pals" : "People who have your \(ways.joined(separator: " or ")), and your pals' pals,"
    }

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Let pals find me").font(.poopalz(.subheadline, weight: .semibold)).foregroundStyle(Palette.cocoa)
                Text("\(who) can find you here and see your name and handle. Never your gut log.")
                    .font(.poopalz(.footnote, weight: .regular))
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .tint(Palette.teal)
        .accessibilityIdentifier("findable")
    }
}

/// The three dots at the end of a row.
struct RowMenu<Items: View>: View {
    let name: String
    let id: String
    @ViewBuilder var items: Items

    var body: some View {
        Menu { items } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .accessibilityLabel("More for \(name)")
        .accessibilityIdentifier(id)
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
                        .lineLimit(2)
                }
            }
            .onRowColour()
            Spacer(minLength: 8)
            accessory
        }
        .padding(.leading, 20)
        .padding(.trailing, 12)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, minHeight: 72, alignment: .leading)
        .background(Palette.row(index))
    }
}

extension PalRow where Accessory == EmptyView {
    init(index: Int, title: String, subtitle: String? = nil) {
        self.init(index: index, title: title, subtitle: subtitle) { EmptyView() }
    }
}

/// Add a pal by their handle, code or link.
struct AddPalSheet: View {
    @Environment(\.ouroFoldSheetClose) private var close

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Add a pal").font(.poopalz(.title2, weight: .heavy)).foregroundStyle(Palette.cocoa)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                SheetCloseButton(id: "pals.addClose")
            }
            Text("Type their handle, or the code or link they sent you.")
                .font(.poopalz(.subheadline, weight: .regular))
                .foregroundStyle(Palette.muted)
            AddPalForm { close() }
        }
        .padding(.horizontal, 20)
        .padding(.top, 24)
        .frame(maxHeight: .infinity, alignment: .top)
        .presentationDetents([.height(330)])
        .presentationBackground(Palette.cream)
        .presentationCornerRadius(32)
    }
}

/// The box for a handle, code or link, and its button.
struct AddPalForm: View {
    @Environment(AppModel.self) private var model
    @Environment(\.ouroToast) private var toast
    var added: () -> Void
    @OuroKeptState private var code = ""
    @OuroKeptState private var codeError: String? = nil
    @OuroKeptState private var adding = false

    var body: some View {
        VStack(spacing: 14) {
            OuroTextField("Handle, code or link", text: $code, placeholder: "@theirhandle", error: codeError, onSubmit: add)
                .onChange(of: code) { codeError = nil }
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityIdentifier("pals.code")
            OuroButton("Add pal", systemImage: "person.badge.plus", size: .lg, shape: .pill, fullWidth: true, loading: adding, action: add)
                .disabled(code.trimmingCharacters(in: .whitespaces).isEmpty)
                .accessibilityIdentifier("pals.add")
        }
    }

    private func add() {
        // Held here, as a fold before the answer comes builds this view again.
        let (adding, codeError) = ($adding, $codeError)
        adding.wrappedValue = true
        codeError.wrappedValue = nil
        Task {
            do {
                let pal = try await model.addPal(byAny: code)
                added()
                toast(pal.map { "\($0.name) is your pal now 🙌" } ?? "Asked! You'll be pals when they say yes.", tone: .success)
            } catch {
                codeError.wrappedValue = error.localizedDescription
            }
            adding.wrappedValue = false
        }
    }
}
