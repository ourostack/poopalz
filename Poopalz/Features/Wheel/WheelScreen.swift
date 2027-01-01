import OuroHX
import PoopalzCore
import SwiftUI

/// Home: the Poo Wheel, a selector, with your poo stood in the middle of it. Turn it or tap a kind to pick yours, and tap
/// Send. That's it sent, to whoever the words under it say. Then mess about, flush, and (if you like) say how it went.
/// The kind is never picked at random. What he gets up to meanwhile is `Show`'s.
struct WheelScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.ouroToast) private var toast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// What's about to be sent. Shared, so it survives the Duo opening and shutting.
    @Environment(WheelPick.self) private var pick
    /// The little show in the middle. Shared too.
    @Environment(ShowStage.self) private var show
    @Environment(LidMemory.self) private var memory
    @Environment(\.scenePhase) private var scenePhase
    /// `.closed` on the iPhone Duo's cover screen, where the newest drop sits under the wheel.
    @Environment(\.ouroFoldPosture) private var posture
    @Environment(\.dynamicTypeSize) private var textSize
    @OuroKeptState private var choosing: Int? = nil
    /// The page under the top bar. An ordinary iPhone's until measured.
    @State private var page = CGSize(width: 402, height: 800)
    /// The room for what he says.
    @State private var voiceHeight: CGFloat = 90
    /// Who gets it, what it says and everything else under the wheel.
    @State private var underHeight: CGFloat = 0
    /// This page is in front.
    @State private var isInFront = false
    /// You came to the wheel with an idea to see there. One that arrives while you're on it waits for your next visit, or the
    /// wheel would change size under your finger.
    @State private var showsIdea = false
    // Kept too: folding mid-send must not offer Send again, or lose the celebration that follows.
    @OuroKeptState private var sending = false
    /// It's a 🚨 that's going, not what the wheel is turned to.
    @OuroKeptState private var isWarning = false
    @OuroKeptState private var celebration: Celebration? = nil
    /// What was under Send as you tapped it. It stays until the loo has covered it, so nothing you can see moves.
    @OuroKeptState private var held: Foot? = nil
    /// When you were last back from a loo.
    @State private var back = Date.distantPast
    @OuroKeptState private var detailsFor: DetailsTarget? = nil
    /// The same, until it's closed.
    @OuroKeptState private var asked: DetailsTarget? = nil
    /// The page visit "Me too!" was tapped on, and what your pals were told after it.
    @OuroKeptState private var pickingToo: Int? = nil
    /// It's asking what the 🚨 turned out to be.
    @OuroKeptState private var isLanding = false
    @OuroKeptState private var told: String? = nil
    /// This wheel, to the loos on it.
    @State private var id = UUID()

    /// Invites from "Dropped!".
    @OuroKeptState private var texter = InviteTexter()

    struct Celebration: Identifiable, Equatable {
        let id = UUID()
        let type: PooType
        let message: String
        let sent: Bool
        /// You had no pals to tell.
        let isAlone: Bool
        let room: PlayRoom

        static func == (a: Self, b: Self) -> Bool { a.id == b.id }
    }

    /// The lines under Send.
    struct Foot {
        let id = UUID()
        /// One thing at a time, so a shut Duo has room for it.
        enum Line { case idea, pushAsk, newest(FeedItem?), howWasIt(GutLogEntry), nothing }
        var line: Line
        /// Drops waiting to tell your pals.
        var waiting: Int
        var offline: Bool
    }

    private var foot: Foot {
        let line: Foot.Line = if isShowingIdea {
            .idea
        } else if isAsking {
            .pushAsk
        } else if case .closed = posture, model.unasked == nil || model.feed.first?.mine != true {
            .newest(model.feed.first)
        // Not about the one you're still sat on. It's there already when that loo slides off.
        } else if !sending, celebration == nil, let last = model.unasked {
            .howWasIt(last)
        } else {
            .nothing
        }
        return Foot(line: line, waiting: model.waitingToTell, offline: model.offline)
    }

    var body: some View {
        PoopalzStack {
            screen.poopalzTopBar(whose ?? "Poopalz")
        }
    }

    /// The loo that's up is another place, and this says which.
    private var whose: String? {
        guard celebration == nil else { return "Your loo" }
        return model.visiting.map { room in room.host.map { "\($0)'s loo" } ?? (room.isPooping || room.isBack ? "Your loo" : "The loo") }
    }

    /// How the page is laid out.
    struct Fit: Equatable {
        var wheel: CGFloat
        /// What he says, who gets it and the rest go beside the wheel, not over and under it.
        var isBeside = false
    }

    /// You see who gets it and what it says before you tap, without scrolling: the wheel gets whatever room they leave. Half
    /// of an open Duo held tall is wider than its wheel, so there the rest goes beside it, in any text size: under the wheel
    /// nobody would see it. In very large text the wheel would be too small to turn, so it keeps its full size and the page
    /// scrolls.
    static func fit(page: CGSize, voice: CGFloat, under: CGFloat) -> Fit {
        let (width, room) = (min(420, page.width - 2 * sides), page.height - 2 * margin(pageHeight: page.height))
        if page.height < shortPage {
            let wheel = min(width, max(208, room))
            return Fit(wheel: wheel, isBeside: page.width - 2 * sides - wheel - besideSpacing >= besideWidth)
        }
        let left = room - voice - under - 2 * spacing
        return Fit(wheel: under == .infinity ? width : min(width, max(smallestWheel, left)))
    }

    /// Half of an open Duo held tall. Every iPhone's screen is taller.
    static let shortPage: CGFloat = 460
    /// The least room the rest needs beside the wheel.
    static let besideWidth: CGFloat = 260
    /// The narrowest the wheel gets to keep the page from scrolling.
    static let smallestWheel: CGFloat = 208

    /// A page of a Duo open wide is shorter, and has room only for the words.
    static let roomForAFrame: CGFloat = 520

    /// The space above and below it all: less on a page that isn't tall, where every point goes to the wheel.
    static func margin(pageHeight: CGFloat) -> CGFloat { pageHeight < 640 ? 6 : 12 }
    static let spacing: CGFloat = 4
    static let besideSpacing: CGFloat = 18
    /// The space at each side of the page.
    static let sides: CGFloat = 20

    /// With nobody to send it to, it's only logged.
    private var action: String { pick.isNobody(model) ? "Log it" : "Send" }

    /// Another line, and the 🚨. On one row wherever that fits.
    private var row: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                dice
                brewing(fits: true)
            }
            VStack(spacing: 8) {
                brewing(fits: false)
                dice
            }
        }
        .sensoryFeedback(.selection, trigger: pick.rolls)
    }

    /// One of ours again, if you'd written your own.
    @ViewBuilder private var dice: some View {
        if !model.isAlone {
            Button {
                withAnimation(.snappy) { (pick.words, pick.rolls) = ("", pick.rolls + 1) }
                show.rolled()
            } label: {
                Text("🎲").font(.title3).fixedSize().frame(minWidth: 52, minHeight: 44).background(Palette.accent.opacity(0.09), in: .capsule).contentShape(.capsule)
            }
            .buttonStyle(.ouroPress)
            .accessibilityLabel("Another line")
            .accessibilityIdentifier("line.another")
        }
    }

    private func brewing(fits: Bool) -> some View {
        // The 🚨 never sits on a line of its own.
        OuroButton("One brewing? \(pick.warns(model))\u{00A0}🚨", variant: .soft, size: .sm, shape: .pill, loading: sending && isWarning) { send(.warning) }
            .lineLimit(fits ? 1 : nil)
            // Or a rounded-off point turns the 🚨 into "…".
            .minimumScaleFactor(fits ? 0.9 : 1)
            .fixedSize(horizontal: fits, vertical: false)
            // Any bigger and the words take four lines and spill out of the button.
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            // Read with the button, even with hints turned off.
            .accessibilityValue(sending && isWarning ? "Sending" : pick.brewing(model))
            .accessibilityIdentifier("wheel.brewing")
    }

    /// Everything about the one you're about to send, and what's left to say about the last.
    private func under(isLarge: Bool) -> some View {
        VStack(spacing: Self.spacing) {
            if isLarge { row }
            SendCard { choosing = model.visit }
            if !isLarge { row }
            let foot = held ?? foot
            switch foot.line {
            case .idea:
                IdeaCaption(place: .wheel, isFramed: page.height >= Self.roomForAFrame)
            case .pushAsk:
                PushAskCard(isSmall: true)
            case let .newest(item):
                CoverStrip(item: item)
                    .transition(.identity)
            case let .howWasIt(last):
                Button {
                    // It's still there for a moment as another goes.
                    guard held == nil else { return }
                    asked = DetailsTarget(id: last.id, visit: model.visit, asking: true)
                    detailsFor = asked
                } label: {
                    HStack(spacing: 6) {
                        Text("How was the \(last.at.formatted(date: .omitted, time: .shortened)) one?")
                        Image(systemName: "chevron.right").imageScale(.small).accessibilityHidden(true)
                    }
                    .frame(minHeight: 44)
                }
                .buttonStyle(.ouro(.plain, size: .sm))
                .accessibilityIdentifier("wheel.howWasIt")
                .transition(.identity)
            case .nothing:
                EmptyView()
            }
            if foot.waiting > 0 {
                Label(foot.waiting == 1 ? "1 drop waiting to tell your pals" : "\(foot.waiting) drops waiting to tell your pals",
                      systemImage: "tray.and.arrow.up")
                    .font(.poopalz(.footnote, weight: .semibold))
                    .foregroundStyle(Palette.muted)
                    .accessibilityIdentifier("wheel.outbox")
            } else if foot.offline {
                Label("Offline: drops still go in your private log.", systemImage: "wifi.slash")
                    .font(.poopalz(.footnote, weight: .regular))
                    .foregroundStyle(Palette.muted)
            }
        }
        .frame(maxWidth: 420)
    }

    private var stack: some View {
        // In very large text each line's height is its own, and the wheel mustn't change size as you turn it.
        let fit = Self.fit(page: page, voice: voiceHeight, under: textSize.isAccessibilitySize && !model.isAlone ? .infinity : underHeight)
        // With no room over the wheel for what he says, it goes beside or under it.
        let isShort = page.height < Self.shortPage
        // In very large text it can be taller than the wheel, so "One brewing?" comes first. The text size decides, as the
        // height changes with what it says, and the button mustn't jump as you turn the wheel.
        let isLarge = fit.isBeside && textSize.isAccessibilitySize
        // Taller than the wheel, it starts level with it.
        let isTall = isLarge || fit.isBeside && underHeight + voiceHeight > fit.wheel
        let around = fit.isBeside ? AnyLayout(HStackLayout(alignment: isTall ? .top : .center, spacing: Self.besideSpacing)) : AnyLayout(VStackLayout(spacing: Self.spacing))
        return ZStack {
            Palette.cream.ignoresSafeArea()
            // Measures the page between the top bar and whatever sits below it (the tab bar, or the page buttons). The
            // stack itself cannot be measured: the cream above reaches under those bars and the stack grows with it.
            Color.clear
                .onGeometryChange(for: CGSize.self, of: { $0.size }) { page = $0 }
                // The wheel keeps its size while you write.
                .ignoresSafeArea(.keyboard)
                .accessibilityHidden(true)
            ScrollViewReader { proxy in
                ScrollView {
                    around {
                        if !isShort { voice(points: true) }
                        PooWheel(selection: Bindable(pick).type, action: action, stage: show, isSending: sending && !isWarning, who: pick.who(model)) { send(pick.type) }
                            .frame(maxWidth: fit.wheel)
                            .layoutPriority(1)
                        VStack(spacing: Self.spacing) {
                            if isShort, !isLarge { voice(points: false) }
                            under(isLarge: isLarge)
                                .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { height in
                                    if !pick.isWriting { withAnimation(underHeight == 0 ? nil : .smooth) { underHeight = height } }
                                }
                            if isLarge { voice(points: false) }
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, Self.sides)
                    .padding(.vertical, Self.margin(pageHeight: page.height))
                }
                .scrollBounceBehavior(.basedOnSize)
                // All of the field you're writing in, not only its top.
                .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidShowNotification)) { _ in
                    if pick.isWriting { withAnimation(.smooth) { proxy.scrollTo(SendCard.writing, anchor: .bottom) } }
                }
            }
            if let celebration {
                CelebrationView(celebration: celebration, texter: texter, isBusy: sending) {
                    (pickingToo, isLanding) = (model.visit, brewing != nil)
                } onDone: {
                    flush(celebration)
                }
                .id(celebration.id)
                .onAppear { celebration.room.appeared(on: id) }
                .onDisappear { celebration.room.disappeared(from: id) }
                .onChange(of: isUnderSheet, initial: true) { _, under in celebration.room.isUnderSheet = under }
                // Or what's drawn afresh each frame is there before the rest has slid in.
                .geometryGroup()
                .transition(slide)
                .zIndex(1)
            }
            if let room = model.visiting {
                VisitView(room: room, told: told, isBusy: sending) {
                    (pickingToo, isLanding) = (model.visit, brewing != nil)
                } onDone: {
                    let flushes = room.isPooping && !room.isOver
                    if flushes { room.flush() }
                    Task {
                        if flushes { try? await Task.sleep(for: .seconds(PlayRoom.flushTime)) }
                        guard model.visiting === room else { return }
                        // Went too, even with no signal? Then you're back at the wheel, where it asks how that was.
                        guard room.isPooping || told != nil else { return model.finishVisit() }
                        model.leaveVisit()
                        await model.askForPushAfterDrop()
                    }
                }
                .id(room.id)
                .onAppear { room.appeared(on: id) }
                .onDisappear { room.disappeared(from: id) { model.wandered(from: room) } }
                .onChange(of: isUnderSheet, initial: true) { _, under in room.isUnderSheet = under }
                // Or what's drawn afresh each frame is there before the rest has slid in.
                .geometryGroup()
                .transition(slide)
                .zIndex(2)
            }
        }
        .animation(.smooth, value: model.visiting?.id)
        // A loo put up while another tab is still in front is told it appeared and went in one go, and never that it's
        // back. This screen is told.
        .onAppear {
            isInFront = true
            meetIdea()
            watch()
            celebration?.room.appeared(on: id)
            model.visiting?.appeared(on: id)
        }
        .onDisappear {
            isInFront = false
            meetIdea()
            // As it goes, what it has just been told may not have reached it.
            show.seen(on: id, false, isBehind: isCovered, kind: pick.type, isStill: reduceMotion) { opening }
            celebration?.room.disappeared(from: id)
            if let room = model.visiting { room.disappeared(from: id) { model.wandered(from: room) } }
        }
        .task { if model.isInFront { await model.refreshPals() } }
        // One loo at a time.
        .onChange(of: model.visiting?.id) {
            told = nil
            guard model.visiting != nil, let celebration else { return }
            // That screen has your place now. If it's the same loo you haven't flushed, and if not the API has done it for you.
            celebration.room.quit()
            finish(celebration)
        }
        .onChange(of: model.landed, initial: true) { _, landed in
            guard let landed else { return }
            // On an open Duo your last one can still be up beside the feed.
            if let celebration { finish(celebration) }
            withAnimation(.spring(response: 0.45, dampingFraction: 0.7)) { celebration = landed }
            model.landed = nil
        }
        // Taps meant for the loo mustn't land on Send as it goes.
        .onChange(of: celebration == nil && model.visiting == nil) { back = .now }
        .onChange(of: model.clearsWheel, initial: true) { _, clears in
            guard clears else { return }
            if let celebration {
                letGo($held, of: held?.id)
                finish(celebration)
            }
            model.leaveVisit()
            (detailsFor, choosing, pickingToo) = (nil, nil, nil)
            model.clearsWheel = false
        }
        .onChange(of: model.quickPick, initial: true) { _, kind in
            guard let kind else { return }
            if PooType.onTheWheel.contains(kind) { pick.type = kind }
            model.quickPick = nil
        }
        .pickedPals(texter)
        // Fold sheets: open flat as a book, each rests on the page that opened it instead of across the fold.
        .ouroFoldSheet(isPresented: model.sheet($choosing), surface: Palette.cream, closeLabel: nil) {
            PalPickerSheet()
                .presentationDetents([.medium, .large])
                .presentationBackground(Palette.cream)
                .presentationCornerRadius(32)
        }
        // It landed, maybe from another phone, or Siri. The strip under the wheel says what it was.
        .onChange(of: brewing == nil) { _, landed in
            guard landed else { return }
            if isLanding { pickingToo = nil }
            Task { await model.refreshFeed() }
        }
        .ouroFoldSheet(isPresented: model.sheet($pickingToo), surface: Palette.cream) {
            MeTooSheet(title: isLanding ? "What is it?" : MeTooSheet.telling(model.pals.count), action: isLanding ? "That's it" : "Send it") { kind in
                if !isLanding { sendToo(kind) } else if let brewing { land(kind, in: brewing) }
            }
                .presentationDetents([.fraction(0.7), .large])
                .presentationBackground(Palette.cream)
                .presentationCornerRadius(32)
        }
        .detailsSheet($detailsFor, visit: model.visit) {
            // Taken away by a push or another tab isn't a skip.
            if let asked, asked.visit == model.visit { model.asked(asked.id) }
            asked = nil
        }
    }

    private func voice(points: Bool) -> some View {
        SpeechBubble(stage: show, points: points)
            .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { voiceHeight = $0 }
    }

    // MARK: The show

    /// The question itself is on the page, with its buttons.
    private static let question = "Quick question, just down there. No ads. Ever."

    /// A loo is over the wheel.
    private var isCovered: Bool { celebration != nil || model.visiting != nil }
    /// One of this page's own sheets is up, over the wheel or a loo.
    private var isUnderSheet: Bool {
        pickingToo == model.visit || choosing == model.visit || detailsFor?.visit == model.visit || (!texter.picked.isEmpty && texter.visit == model.visit)
    }
    /// It's there once you are, and goes as you do.
    private func meetIdea() { showsIdea = isInFront && !isCovered && model.hasIdea(at: .wheel) }
    private var isShowingIdea: Bool { showsIdea && model.hasIdea(at: .wheel) }
    /// The question about pings is on the page. It waits while an idea has its place.
    private var isAsking: Bool { model.pushAsk != nil && !isShowingIdea }
    private var isWatched: Bool { isInFront && scenePhase == .active && !isCovered }

    /// He only gets on with it while you can see him.
    private func watch() {
        let isBack = show.seen(on: id, isWatched, isBehind: isCovered, kind: pick.type, isStill: reduceMotion) { opening }
        if isBack { show.expect(show.news(in: model.feed)) }
        if isWatched { lidDown() }
    }

    /// The page, telling him what happens on it.
    private var screen: some View {
        stack
            .onChange(of: scenePhase) { watch() }
            .onChange(of: reduceMotion) { watch() }
            .onChange(of: isCovered) { _, isCovered in
                meetIdea()
                guard isCovered else { return watch() }
                // Not before the loo has slid all the way over him.
                Task {
                    try? await Task.sleep(for: .seconds(1))
                    watch()
                }
            }
            .onChange(of: model.feed.first?.id) { if isWatched { show.expect(show.news(in: model.feed)) } }
            .onChange(of: memory.lid.shutAt) { lidDown() }
            .onChange(of: isAsking) { _, asks in
                if asks { show.ask(Self.question) } else { show.answer(model.pushAsk == nil ? "Lovely. Where were we?" : "Where were we?") }
            }
            .onChange(of: pick.isWriting) { _, isWriting in
                // Sent as it was, and he's off.
                guard !sending else { return }
                show.write(isWriting)
                if !isWriting, !pick.words.isEmpty { show.wrote() }
            }
            .onChange(of: pick.words) { if pick.isWriting { show.typed(pick.words.count) } }
    }

    private var opening: Show.Opening {
        let now = Date.now, calendar = Calendar.current
        var opening = Show.Opening(name: ShowStage.short(model.displayName ?? "pal"), hour: show.isPosing ? 12 : calendar.component(.hour, from: now),
                                   day: show.isPosing ? 0 : calendar.dateComponents([.day], from: calendar.startOfDay(for: .distantPast), to: now).day ?? 0)
        (opening.isFirst, opening.isAlone, opening.isOffline) = (model.log.count == 0, model.isAlone, model.offline)
        if isAsking { opening.asks = Self.question }
        if posture == .closed, !memory.lid.opened { opening.adds = "Lift the lid. The feed’s in there." }
        // Only when he'll get to them, as he tells you about each once.
        if opening.asks == nil, !opening.isFirst, !opening.isOffline { opening.visitors = show.news(in: model.feed) }
        return opening
    }

    private func lidDown() {
        guard posture == .closed, let shut = memory.lid.shutAt, memory.lid.isDown(lastDrop: model.log.entries.last?.at, now: .now) else { return }
        show.shut(at: shut)
    }

    /// Down it goes, and then you're out.
    private func flush(_ celebration: Celebration) {
        // Already, on another phone of yours.
        guard !celebration.room.isOver else {
            letGo($held, of: held?.id)
            return finish(celebration)
        }
        celebration.room.flush()
        // Held here, as a fold meanwhile builds this view again, and the button is off by then.
        let (shown, held, hold) = ($celebration, $held, held?.id)
        Task {
            try? await Task.sleep(for: .seconds(PlayRoom.flushTime))
            // While the loo's still over it.
            letGo(held, of: hold)
            if shown.wrappedValue == celebration { withAnimation(.smooth) { shown.wrappedValue = nil } }
            await model.askForPushAfterDrop()
        }
    }

    /// The lines under Send are today's again, unless another send has held them since.
    private func letGo(_ held: Binding<Foot?>, of hold: UUID?) {
        guard let foot = held.wrappedValue, foot.id == hold else { return }
        // You've left that idea. Its words only stayed until the loo was over them.
        if case .idea = foot.line { model.ideas?.left(IdeaPlace.wheel.rawValue) }
        held.wrappedValue = nil
    }

    private func finish(_ celebration: Celebration) {
        celebration.room.leave()
        withAnimation(.smooth) { self.celebration = nil }
    }

    /// A loo comes up over the wheel and goes down off it in one piece, so you never see one through the other. All the way,
    /// with what's behind the bars.
    private var slide: AnyTransition { reduceMotion ? .identity : .offset(y: page.height + 300) }

    /// The loo on the screen, if you're waiting in it.
    private var brewing: PlayRoom? { (model.visiting ?? celebration?.room).flatMap { $0.isBrewing ? $0 : nil } }

    private func land(_ kind: PooType, in room: PlayRoom) {
        guard !sending else { return }
        let sending = $sending
        sending.wrappedValue = true
        pickingToo = nil
        Task {
            await model.land(kind, in: room)
            sending.wrappedValue = false
        }
    }

    /// "Me too", from a pal's loo: you stay there, and they see it land.
    private func sendToo(_ kind: PooType) {
        guard !sending, let room = model.visiting, let dropID = room.dropID else { return }
        let (sending, told) = ($sending, $told)
        sending.wrappedValue = true
        // Out of the way first, so you see it land.
        pickingToo = nil
        withAnimation(.smooth) { self.told = "" }
        Task {
            let done = await model.meToo(kind, on: dropID, live: true)
            sending.wrappedValue = false
            guard model.visiting === room else { return }
            withAnimation(.smooth) { told.wrappedValue = done.message }
        }
    }

    /// One tap, and it's on its way.
    private func send(_ type: PooType) {
        guard !sending, celebration == nil, model.visiting == nil, Date.now.timeIntervalSince(back) > 0.8 else { return }
        // Held here, as a fold before the answer comes builds this view again.
        let (sending, celebration, held) = ($sending, $celebration, $held)
        let foot = foot
        let hold = foot.id
        held.wrappedValue = foot
        let (audience, says) = (pick.audience(of: model.pals), pick.says(for: type))
        (sending.wrappedValue, isWarning, pick.isWriting, pick.isSending) = (true, type == .warning, false, true)
        // The high five. It's on its way to them already.
        if type == .warning { show.warn() } else { show.send(toNobody: pick.isNobody(model), waits: model.offline) }
        let panicked = ContinuousClock.now + .seconds(1.2)
        Task {
            let result = await model.drop(type, to: audience, says: says)
            if type == .warning {
                try? await Task.sleep(until: panicked)
            } else {
                // Only now can he say how it went, and the loo comes up in time to catch him.
                let ending: Show.Ending = switch result.outcome {
                case .sent: .arrived
                case .queued: .waits
                case .loggedOnly: .onlyLogged
                }
                try? await Task.sleep(for: .seconds(show.sent(ending)))
            }
            // A push tapped meanwhile may have put you in a pal's. This is the one you're in now.
            model.leaveVisit()
            withAnimation(.smooth, completionCriteria: .removed) {
                celebration.wrappedValue = model.celebration(of: type, result, to: audience, dropID: result.dropID)
            } completion: {
                // SwiftUI can say it's done as the loo sets off, and it takes up to a second to get here.
                Task {
                    try? await Task.sleep(for: .seconds(1))
                    letGo(held, of: hold)
                }
            }
            sending.wrappedValue = false
            // Once the loo is over it, so you never see the one you sent change.
            try? await Task.sleep(for: .seconds(1))
            pick.startAgain(after: model.lastLines)
        }
    }
}
