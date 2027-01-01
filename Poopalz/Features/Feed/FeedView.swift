import OuroHX
import PoopalzCore
import SwiftUI

/// "The Toilet": drops from your pals and you, newest first, in his 2019 rows, with the reaction wheel.
struct FeedView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(AppModel.self) private var model
    @Environment(\.ouroToast) private var toast
    @State private var reacting: String?
    @ScaledMetric(relativeTo: .title) private var textScale: CGFloat = 1
    /// As big as the ring can grow and still fit the narrowest phone.
    private var ringScale: CGFloat { min(max(textScale, 1), 1.4) }
    /// The drop you just reacted to: the pals high-five on it for a moment.
    @State private var highFive: String?
    /// The drop you're saying "me too" to, and the page visit it was tapped on.
    @OuroKeptState private var joining: String? = nil
    @OuroKeptState private var pickingToo: Int? = nil
    @OuroKeptState private var sendingToo = false
    /// Whose words you're about to report.
    @State private var reported: (pal: Pal, drop: String, picture: String?)?
    @State private var isReporting = false
    @State private var deleting = DeletePooQuestion()

    var body: some View {
        PoopalzStack {
            ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    if model.offline {
                        OuroBanner("You're offline", description: "Showing what we had. Pull to try again.", tone: .secondary, icon: .system("wifi.slash")) { EmptyView() }
                            .padding(.horizontal, 20)
                            .padding(.vertical, 8)
                    }
                    if model.feedLoaded { PostHogNote(telemetry: model.telemetry).padding(.horizontal, 20).padding(.vertical, 8) }
                    if model.feedEntries.isEmpty {
                        if model.feedLoaded {
                            PalEmptyState(pose: .sleepy, title: "All quiet in here",
                                          message: "When you or your pals drop one, it lands here. Go pick your poo!") {
                                OuroButton("Pick your poo", systemImage: "circle.circle", shape: .pill) { model.tab = .wheel }
                            }
                            .padding(.top, 40)
                            .padding(.horizontal, 20)
                        } else {
                            OuroSkeleton(.row, count: 4).padding(.top, 12).padding(.horizontal, 20)
                        }
                    } else {
                        if let latest = model.newlyReacted.first {
                            NewlyReacted(poos: model.newlyReacted) { model.focusedDrop = latest.id }
                        }
                        ForEach(Array(model.feedEntries.enumerated()), id: \.element.id) { index, entry in
                            switch entry {
                            case .joined(let pal, let at):
                                TimeAgo(at) { ago in
                                    PalRow(index: index, title: "You and \(pal.name)", subtitle: "A duo since \(ago)") { HighFivePop(width: 64) }
                                }
                                .accessibilityIdentifier("feed.joined")
                            case .drop(let item):
                                FeedCard(item: item, index: index, me: model.account?.id, open: reacting == item.id, focused: model.focusedDrop == item.id,
                                         highFive: highFive == item.id, onMeToo: canJoin(item) ? { (joining, pickingToo) = (item.id, model.visit) } : nil,
                                         shown: model.bowl.details(of: item)?.words,
                                         onBargeIn: item.here == true && !item.mine && model.visiting == nil ? { bargeIn(on: item) } : nil,
                                         onDelete: item.mine ? { deleting.ask(aboutDrop: item.id, in: model) } : nil) {
                                    withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) { reacting = reacting == item.id ? nil : item.id }
                                }
                                .slideToDelete(item.mine ? { deleting.ask(aboutDrop: item.id, in: model) } : nil)
                                .contextMenu {
                                    if item.mine, SlideToDelete.isInMenu {
                                        Button("Delete", systemImage: "trash", role: .destructive) { deleting.ask(aboutDrop: item.id, in: model) }
                                    }
                                    if item.words != nil || item.picture != nil, let pal = model.pals.first(where: { $0.id == item.from.id }) {
                                        Button("Report", systemImage: "flag", role: .destructive) { (reported, isReporting) = ((pal, item.id, item.picture), true) }
                                    }
                                    ForEach(item.reactions.filter { $0.picture != nil }, id: \.from.id) { reaction in
                                        if let pal = model.pals.first(where: { $0.id == reaction.from.id }) {
                                            Button("Report \(pal.name)'s picture", systemImage: "flag", role: .destructive) { (reported, isReporting) = ((pal, item.id, reaction.picture), true) }
                                        }
                                    }
                                }
                                .id(item.id)
                                .zIndex(reacting == item.id ? 1 : 0)
                                .onAppear { if item.id == model.feed.last?.id { Task { await model.loadMoreFeed() } } }
                            }
                        }
                        if model.feed.isEmpty, model.feedLoaded {
                            PalEmptyState(pose: .point, title: "Who's going first?", message: "Drop one and they'll know. No pressure. Well, a little pressure.") {
                                OuroButton("Pick your poo", systemImage: "circle.circle", shape: .pill) { model.tab = .wheel }
                            }
                            .padding(.top, 24)
                        }
                    }
                }
                .padding(.bottom, 24)
                // The open reaction ring is drawn here, above every row, so the next row never covers it.
                .overlayPreferenceValue(ReactingCard.self) { anchor in
                    GeometryReader { proxy in
                        if let anchor, let item = model.feed.first(where: { $0.id == reacting }) {
                            let rect = proxy[anchor]
                            ReactionRing(mine: item.reactions.first { $0.from.id == model.account?.id }?.chosen, scale: ringScale) { pick in
                                react(to: item, with: pick)
                            } onClose: {
                                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { reacting = nil }
                            }
                            // Near the end of the feed, accessibility can otherwise put the rows in front of it.
                            .accessibilitySortPriority(1)
                            .position(x: rect.midX, y: max(rect.midY, (ReactionRing.radius + 34) * ringScale))
                            .transition(.opacity)
                        }
                    }
                }
            }
            .rowsSlide()
            .background(Palette.cream)
            .poopalzTopBar("The Toilet")
            .onAppear { model.lookedAtFeed() }
            .onChange(of: scenePhase) { _, phase in if phase == .background, model.tab == .feed { model.lookedAtFeed() } }
            .refreshable {
                await model.refreshPals()
                await model.refreshFeed()
            }
            .task {
                guard model.isInFront else { return }
                await model.refreshPals()
                await model.refreshFeed()
            }
            .onChange(of: model.feed.map(\.id)) { focus(proxy) }
            .onChange(of: model.focusedDrop) { focus(proxy) }
            }
        }
        .deletePooDialog($deleting)
        .poopalzConfirm("Report \(reported?.pal.name ?? "them")?", isPresented: $isReporting,
                        description: "We'll look at what they sent within a day. You'll be blocked from each other too. We won't tell them it was you.",
                        confirmLabel: "Report and block", tone: .destructive) {
            guard let reported else { return }
            try await model.block(reported.pal, report: true, drop: reported.drop, picture: reported.picture)
            toast("Thanks. We'll take a look.", tone: .secondary)
        }
        .ouroFoldSheet(isPresented: model.sheet($pickingToo), surface: Palette.cream) {
            MeTooSheet(title: MeTooSheet.telling(model.pals.count)) { sendToo($0) }
                .presentationDetents([.fraction(0.7), .large])
                .presentationBackground(Palette.cream)
                .presentationCornerRadius(32)
        }
    }
}

extension FeedView {
    /// "Me too!" sits on a pal's drop while it's news, and on one you came to from its notification.
    private func canJoin(_ item: FeedItem) -> Bool {
        !sendingToo && !item.mine && !model.joinedIn.contains(item.id) && (item.id == model.tappedDrop || item.at.timeIntervalSinceNow > -3600)
    }

    /// Into the loo they're still in, as their push would take you.
    private func bargeIn(on item: FeedItem) {
        model.bargeIn(on: item.id) {
            Task {
                await model.refreshFeed()
                guard model.account != nil else { return }
                toast(model.offline ? "You're offline. Try again in a bit." : "Couldn't get in! \(item.from.name) may be done.", tone: .warning)
            }
        }
    }

    /// They've left their screen, so this is a drop of your own, with a screen of its own.
    private func sendToo(_ kind: PooType) {
        guard !sendingToo, let joining else { return }
        let sending = $sendingToo
        sending.wrappedValue = true
        pickingToo = nil
        // On an open Duo you may be in a loo beside this.
        model.leaveVisit()
        let visit = model.visit
        Task {
            let done = await model.meToo(kind, on: joining, live: false)
            sending.wrappedValue = false
            // On a slow line you may be somewhere else by now, even signed out. It's sent either way.
            guard model.visit == visit, model.visiting == nil, model.account != nil else { return }
            model.landed = done
            model.tab = .wheel
        }
    }

    /// Sends a reaction; the pals high-five on the drop while it goes.
    private func react(to item: FeedItem, with pick: Pick) {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { reacting = nil }
        highFive = item.id
        Task {
            try? await Task.sleep(for: .seconds(HighFivePop.seconds))
            withAnimation(.easeOut(duration: 0.25)) { if highFive == item.id { highFive = nil } }
        }
        Task {
            do {
                _ = try await model.pictures.chosen(pick, about: item.id) { try await model.react(to: item, with: $0) }
                let up = await model.streaksUp()
                guard !up.isEmpty else { return }
                model.telemetry.count(.streakUp)
                toast(PlayWords.fired(up), tone: .success)
            } catch {
                toast("Couldn't send that reaction", description: error.localizedDescription, tone: .warning)
            }
        }
    }

    /// Scrolls to the drop a notification pointed at, glows it, then lets it go.
    private func focus(_ proxy: ScrollViewProxy) {
        guard let id = model.focusedDrop, model.feed.contains(where: { $0.id == id }) else { return }
        withAnimation(.smooth) { proxy.scrollTo(id, anchor: .center) }
        Task {
            try? await Task.sleep(for: .seconds(2.5))
            withAnimation(.smooth) { if model.focusedDrop == id { model.focusedDrop = nil } }
        }
    }
}

/// Who has reacted to your poos since you last looked. A tap takes you to the one it's about, which may be a long way down.
struct NewlyReacted: View {
    let poos: [FeedItem]
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 8) {
                Text(Self.words(poos)).frame(maxWidth: .infinity, alignment: .leading).multilineTextAlignment(.leading)
                Image(systemName: "chevron.down").imageScale(.small).accessibilityHidden(true)
            }
            .font(.poopalz(.subheadline, weight: .bold))
            .foregroundStyle(Palette.cocoa)
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Shows you which one")
        .accessibilityIdentifier("feed.newlyReacted")
    }

    /// "Nina reacted to your 9:41 AM poo with 😂": which poo, and only what Nina would say she did.
    static func words(_ poos: [FeedItem], now: Date = .now, calendar: Calendar = .current) -> String {
        let reactions = poos.flatMap(\.reactions).sorted { $0.at > $1.at }
        let each = reactions.reduce(into: [String]()) { if !$0.contains($1.from.name) { $0.append($1.from.name) } }
        let who = each.count > 2 ? "\(each[0]) and \(each.count - 1) others" : each.joined(separator: " and ")
        let which = poos.count == 1 ? "your " + poo(at: poos[0].at, now: now, calendar: calendar) : "your earlier poos"
        let what = reactions.count > 1 ? "" : " with " + (reactions.first?.picture == nil ? reactions.first?.emoji ?? "" : "a picture")
        return "\(who) reacted to \(which)\(what)"
    }

    /// "9:41 AM poo", "poo yesterday", "poo on Friday" or "poo on Dec 12".
    private static func poo(at: Date, now: Date, calendar: Calendar) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: at), to: calendar.startOfDay(for: now)).day ?? 0
        switch days {
        case ...0: return "\(at.formatted(date: .omitted, time: .shortened)) poo"
        case 1: return "poo yesterday"
        case 2...6: return "poo on \(at.formatted(.dateTime.weekday(.wide)))"
        default: return "poo on \(at.formatted(.dateTime.month(.abbreviated).day()))"
        }
    }
}

struct FeedCard: View {
    let item: FeedItem
    var index = 0
    let me: String?
    let open: Bool
    var focused = false
    /// You just reacted: the pals high-five in the reaction button's place for a moment.
    var highFive = false
    /// Shown as a "Me too!" button when set.
    var onMeToo: (() -> Void)?
    /// How it went, when they've shown you.
    var shown: String?
    /// Shown as a "Barge in" button when set.
    var onBargeIn: (() -> Void)?
    /// For VoiceOver on one of yours. Everyone else slides the row.
    var onDelete: (() -> Void)?
    let onToggle: () -> Void

    /// The trailing slot the reaction button sits in. A little wider than the button, so the high-five pals have room
    /// there without reaching into the name or the line under it.
    static let trailingSlot: CGFloat = 56

    @Environment(\.dynamicTypeSize) private var textSize

    private var headline: String {
        item.mine ? "You dropped \(item.type.one)" : "\(item.from.name) dropped \(item.type.one)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 14) {
                ChosenView(chosen: item.chosen, side: 42)
                    .font(.system(size: 32))
                    .frame(width: 52, height: 52)
                    .background(.white.opacity(0.2), in: .circle)
                    // The rim of the bowl.
                    .overlay(Circle().strokeBorder(.white, lineWidth: shown == nil ? 0 : 3))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 6) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.mine ? "You" : item.from.name)
                            .font(.poopalz(.title3, weight: .heavy))
                            .textCase(.uppercase)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .accessibilityActions { if let onDelete { Button("Delete", action: onDelete) } }
                            .accessibilityIdentifier("feed.name")
                        if !textSize.isAccessibilitySize { subline }
                    }
                    .onRowColour()
                    if !textSize.isAccessibilitySize { details }
                }
                // Reactions are for pals' poos.
                if !item.mine {
                    Spacer(minLength: 0)
                    ReactionWheelButton(open: open, onToggle: onToggle)
                        .opacity(highFive ? 0 : 1)
                        .animation(.easeOut(duration: 0.2), value: highFive)
                        .frame(width: Self.trailingSlot, alignment: .trailing)
                        // The pals take the button's place: as wide as the slot plus most of the row's trailing padding, and
                        // no wider, so they stay inside the row and clear of the text at any width or text size.
                        .overlay(alignment: .trailing) {
                            if highFive {
                                HighFivePop(width: Self.trailingSlot + 14)
                                    .offset(x: 14)
                                    .transition(.opacity)
                            }
                        }
                }
            }
            // At the largest text sizes the words get the whole row. Beside the emoji and the button, names split mid-word.
            if textSize.isAccessibilitySize {
                subline.onRowColour()
                details
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.row(index))
        .overlay(Rectangle().strokeBorder(.white, lineWidth: focused ? 3 : 0))
        .anchorPreference(key: ReactingCard.self, value: .bounds) { open ? $0 : nil }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(headline), \(item.type.emoji)")
    }

    private var subline: some View {
        TimeAgo(item.at) { Text("dropped \(item.type.one) · \($0)") }
            .font(.poopalz(.footnote, weight: .medium))
            .opacity(0.92)
            .accessibilityIdentifier("feed.subline")
    }

    /// Everything under the name and when.
    @ViewBuilder private var details: some View {
        if let words = item.words {
            Text(verbatim: "“\(words)”")
                .font(.poopalz(.body, weight: .bold))
                .fixedSize(horizontal: false, vertical: true)
                .onRowColour()
                .accessibilityIdentifier("feed.words")
        } else if let line = item.ourLine {
            Text(verbatim: line)
                .font(.poopalz(.body, weight: .bold))
                .fixedSize(horizontal: false, vertical: true)
                .onRowColour()
                .accessibilityIdentifier("feed.line")
        }
        if let shown {
            VStack(alignment: .leading, spacing: 1) {
                Text("🥣 \(item.from.name)'s inner bowl: only pals they picked").font(.poopalz(.footnote, weight: .heavy)).fixedSize(horizontal: false, vertical: true)
                Text(shown).font(.poopalz(.footnote, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
            }
            .onRowColour()
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("feed.shown")
        }
        if onMeToo != nil || onBargeIn != nil {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { buttons }
                VStack(alignment: .leading, spacing: 8) { buttons }
            }
        }
        let tally = item.tally(me: me)
        if !tally.isEmpty {
            FlowLayout(spacing: 6) {
                ForEach(tally, id: \.emoji) { entry in
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        ChosenView(chosen: entry.emoji)
                        Text(verbatim: entry.names.joined(separator: ", ")).font(.poopalz(.footnote, weight: .bold)).foregroundStyle(entry.mine ? Palette.brown : .white)
                    }
                    .padding(.horizontal, 10)
                    // At least 28 pt tall, and taller with the text or a second line of names.
                    .padding(.vertical, 4)
                    .frame(minHeight: 28)
                    .fixedSize(horizontal: false, vertical: true)
                    .background(entry.mine ? Color(hex: 0xFCF5EB) : .white.opacity(0.2), in: .rect(cornerRadius: 14, style: .continuous))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(entry.emoji.picture == nil ? entry.emoji.emoji : "A picture") from \(entry.names.formatted(.list(type: .and)))")
                    .accessibilityIdentifier("feed.reaction")
                }
            }
        }
    }

    @ViewBuilder private var buttons: some View {
        if let onMeToo { pill("Me too!", action: onMeToo).accessibilityIdentifier("feed.meToo") }
        if let onBargeIn {
            pill("Barge in", action: onBargeIn)
                .accessibilityLabel("Barge in on \(item.from.name)")
                .accessibilityIdentifier("feed.bargeIn")
        }
    }

    private func pill(_ words: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(words)
                .font(.poopalz(.subheadline, weight: .heavy))
                .foregroundStyle(Palette.brown)
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .background(Color(hex: 0xFCF5EB), in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.ouroPress)
    }
}

/// A pal reacted: the two pals pop in and high-five over the drop. A fade only, with Reduce Motion.
struct HighFivePop: View {
    /// How wide the pals are drawn.
    var width: CGFloat = 70
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// How long the pals stay. `-PoopalzHighFiveSeconds` holds them longer, so a UI test can measure them at rest.
    static var seconds: Double {
        let held = UserDefaults.standard.double(forKey: "PoopalzHighFiveSeconds")
        return held > 0 ? held : 1.6
    }

    var body: some View {
        PalArt(pose: .highFive, height: (width / PalPose.highFiveAspect).rounded())
            .frame(width: width)
            .scaleEffect(shown || reduceMotion ? 1 : 0.3)
            .rotationEffect(.degrees(shown || reduceMotion ? 0 : -12))
            .opacity(shown ? 1 : 0)
            .shadow(color: .black.opacity(0.2), radius: 6, y: 3)
            .allowsHitTesting(false)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("High five")
            .accessibilityIdentifier("feed.highFive")
            .sensoryFeedback(.impact(weight: .medium), trigger: shown)
            .onAppear {
                withAnimation(reduceMotion ? .easeIn(duration: 0.2) : .spring(response: 0.4, dampingFraction: 0.5)) { shown = true }
            }
    }
}

/// Where the card with the open reaction ring is, so the feed can draw the ring above every row.
struct ReactingCard: PreferenceKey {
    static var defaultValue: Anchor<CGRect>? { nil }
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = value ?? nextValue()
    }
}
