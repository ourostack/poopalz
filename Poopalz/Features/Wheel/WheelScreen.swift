import OuroHX
import PoopalzCore
import SwiftUI

/// Home: the Poo Wheel, a selector. Turn it or tap a kind to pick yours, and tap the middle. That's it sent, to whoever
/// the card under it says. Then mess about, flush, and (if you like) say how it went. Nothing here is ever picked at random.
struct WheelScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.ouroToast) private var toast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// What's about to be sent. Shared, so it survives the Duo opening and shutting.
    @Environment(WheelPick.self) private var pick
    /// `.closed` on the iPhone Duo's cover screen, where the newest drop sits under the wheel.
    @Environment(\.ouroFoldPosture) private var posture
    @Environment(\.dynamicTypeSize) private var textSize
    @OuroKeptState private var choosing: Int? = nil
    /// The page under the top bar. An ordinary iPhone's until measured.
    @State private var page = CGSize(width: 402, height: 800)
    @State private var headingHeight: CGFloat = 0
    /// Who gets it, what it says, "Something's brewing 🚨" and, when it's asked, the question about notifications.
    @State private var underHeight: CGFloat = 0
    /// How much of that is the line under "Something's brewing 🚨".
    @State private var lineHeight: CGFloat = 0
    /// The newest drop, on the Duo's cover screen. Room is kept for it, so the wheel doesn't change size as it loads.
    @ScaledMetric(relativeTo: .headline) private var stripHeight: CGFloat = 84
    // Kept too: folding mid-send must not offer Send again, or lose the celebration that follows.
    @OuroKeptState private var sending = false
    /// It's a 🚨 that's going, not what the wheel is turned to.
    @OuroKeptState private var isWarning = false
    @OuroKeptState private var celebration: Celebration? = nil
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

    var body: some View {
        PoopalzStack {
            screen.poopalzTopBar(whose ?? (model.log.count > 0 ? "Well hello again…" : "Hi, \(model.displayName ?? "pal")!"))
        }
    }

    /// The loo that's up is another place, and this says which.
    private var whose: String? {
        guard celebration == nil else { return "Your loo" }
        return model.visiting.map { room in room.host.map { "\($0)'s loo" } ?? (room.isPooping ? "Your loo" : "The loo") }
    }

    /// How the page is laid out.
    struct Fit: Equatable {
        var wheel: CGFloat
        var hasHeading = false
        /// Who gets it and the rest go beside the wheel, not under it.
        var isBeside = false
    }

    /// You see who gets it and what it says before you tap, without scrolling. When the page is short the heading steps
    /// aside first (the top bar still greets you), then the wheel shrinks. Half of an open Duo held tall is wider than
    /// its wheel, so there the rest goes beside it, in any text size: under the wheel nobody would see it. In very large
    /// text the wheel would be too small for its own words, so it keeps its full size and the page scrolls. It never does
    /// that for want of room for the line under the button: a full wheel would push the button off the page too.
    static func fit(page: CGSize, heading: CGFloat, under: CGFloat, line: CGFloat) -> Fit {
        let (width, room) = (min(420, page.width - 2 * sides), page.height - 2 * margin(pageHeight: page.height))
        if page.height < shortPage {
            let wheel = min(width, max(208, room))
            return Fit(wheel: wheel, isBeside: page.width - 2 * sides - wheel - spacing >= besideWidth)
        }
        let left = room - under - spacing
        if left - heading - spacing >= min(roomyWheel, width) { return Fit(wheel: min(width, left - heading - spacing), hasHeading: true) }
        return Fit(wheel: left + line >= smallestWheel ? min(width, max(smallestWheel, left)) : width)
    }

    /// Half of an open Duo held tall. Every iPhone's screen is taller.
    static let shortPage: CGFloat = 460
    /// The least room the rest needs beside the wheel.
    static let besideWidth: CGFloat = 260
    /// The narrowest the wheel gets to keep the heading, and to keep the page from scrolling.
    static let roomyWheel: CGFloat = 320
    static let smallestWheel: CGFloat = 250

    /// The space above and below the wheel: less on a short page, where every point goes to the wheel.
    static func margin(pageHeight: CGFloat) -> CGFloat { pageHeight < shortPage ? 8 : 16 }
    static let spacing: CGFloat = 18
    /// Between "Something's brewing 🚨" and the line under it.
    private static let lineSpacing: CGFloat = 6
    /// The space at each side of the page.
    static let sides: CGFloat = 20

    /// With nobody to send it to, it's only logged.
    private var action: String { pick.isNobody(model) ? "Log it" : "Send" }

    private var brewingButton: some View {
        VStack(spacing: Self.lineSpacing) {
            // On one line wherever its full width fits. The words can still miss that by a hair, so they may shrink by it;
            // without that they lose the 🚨 to an ellipsis, which no test sees.
            ViewThatFits(in: .horizontal) {
                brewingWords.lineLimit(1).minimumScaleFactor(0.9).fixedSize(horizontal: true, vertical: false)
                brewingWords
            }
            Text(pick.brewing(model))
                .font(.poopalz(.footnote, weight: .regular))
                .foregroundStyle(Palette.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .contentTransition(.opacity)
                .accessibilityHidden(true)
                .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { height in
                    // `underHeight` waits while you write. Made smaller before it, this would let the wheel jump to full width.
                    lineHeight = max(pick.isWriting ? lineHeight : 0, height + Self.lineSpacing)
                }
        }
    }

    private var brewingWords: some View {
        // The 🚨 never sits on a line of its own.
        OuroButton("Something's brewing\u{00A0}🚨", variant: .soft, size: .sm, shape: .pill, loading: sending && isWarning) { send(.warning) }
            // Read with the button, even with hints turned off.
            .accessibilityValue(sending && isWarning ? "Sending" : pick.brewing(model))
            .accessibilityIdentifier("wheel.brewing")
    }

    private var screen: some View {
        // In very large text each line's height is its own, and the wheel mustn't change size as you turn it.
        let under = textSize.isAccessibilitySize && !model.isAlone ? .infinity : underHeight + (posture == .closed ? stripHeight + Self.spacing : 0)
        let fit = Self.fit(page: page, heading: headingHeight, under: under, line: lineHeight)
        // In very large text it can be taller than the wheel, so "Something's brewing" comes first. The text size decides,
        // as the height changes with what it says, and the button mustn't jump as you turn the wheel.
        let isLarge = fit.isBeside && textSize.isAccessibilitySize
        // Taller than the wheel, it starts level with it.
        let isTall = isLarge || fit.isBeside && underHeight > fit.wheel
        let around = fit.isBeside ? AnyLayout(HStackLayout(alignment: isTall ? .top : .center, spacing: Self.spacing)) : AnyLayout(VStackLayout(spacing: Self.spacing))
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
                    VStack(spacing: Self.spacing) {
                        if fit.hasHeading { header }
                        around {
                            PooWheel(selection: Bindable(pick).type, action: action, isSending: sending && !isWarning, isAway: celebration.map { $0.type != .warning } ?? false) { send(pick.type) }
                                .padding(.horizontal, 4)
                                .frame(maxWidth: fit.wheel)
                                .layoutPriority(1)
                                // What it drops falls in front.
                                .zIndex(1)
                                .accessibilityHint(pick.who(model))
                            VStack(spacing: Self.spacing) {
                                if isLarge { brewingButton }
                                SendCard { choosing = model.visit }
                                if !isLarge { brewingButton }
                                // Counted too, so its buttons aren't under the tab bar.
                                PushAskCard()
                            }
                            .frame(maxWidth: 420)
                            .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { height in
                                if !pick.isWriting { withAnimation(underHeight == 0 ? nil : .smooth) { underHeight = height } }
                            }
                        }
                        // Not about the one you're still sat on. It's there already when that loo slides off.
                        if !sending, celebration == nil, let last = model.unasked {
                            Button {
                                asked = DetailsTarget(id: last.id, visit: model.visit, asking: true)
                                detailsFor = asked
                            } label: {
                                HStack(spacing: 6) {
                                    Text("How was the \(last.at.formatted(date: .omitted, time: .shortened)) one?")
                                    Image(systemName: "chevron.right").imageScale(.small).accessibilityHidden(true)
                                }
                            }
                            .buttonStyle(.ouro(.plain, size: .sm))
                            .accessibilityIdentifier("wheel.howWasIt")
                            // Clear of the tab bar on an ordinary iPhone.
                            .padding(.top, -10)
                            .transition(.identity)
                        }
                        if case .closed = posture { CoverStrip().frame(maxWidth: 420) }
                        if !model.outbox.isEmpty {
                            Label(model.outbox.count == 1 ? "1 drop waiting to tell your pals" : "\(model.outbox.count) drops waiting to tell your pals",
                                  systemImage: "tray.and.arrow.up")
                                .font(.poopalz(.footnote, weight: .semibold))
                                .foregroundStyle(Palette.muted)
                                .accessibilityIdentifier("wheel.outbox")
                        } else if model.offline {
                            Label("Offline: drops still go in your private log.", systemImage: "wifi.slash")
                                .font(.poopalz(.footnote, weight: .regular))
                                .foregroundStyle(Palette.muted)
                        }
                    }
                    .padding(.horizontal, Self.sides)
                    .padding(.vertical, Self.margin(pageHeight: page.height))
                    // Out of sight, so its height is known before it's needed.
                    .background(alignment: .top) { header.hidden().onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { headingHeight = $0 } }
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
            celebration?.room.appeared(on: id)
            model.visiting?.appeared(on: id)
        }
        .onDisappear {
            celebration?.room.disappeared(from: id)
            if let room = model.visiting { room.disappeared(from: id) { model.wandered(from: room) } }
        }
        .task { await model.refreshPals() }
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
        .onChange(of: model.quickPick, initial: true) { _, kind in
            guard let kind else { return }
            if let celebration { finish(celebration) }
            model.leaveVisit()
            (detailsFor, choosing) = (nil, nil)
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

    private var header: some View {
        VStack(spacing: 6) {
            Text("Pick your poo")
                .font(.poopalz(.title2, weight: .heavy))
                .foregroundStyle(Palette.cocoa)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            Text("Turn the wheel or tap a kind, then tap \(action).")
                .font(.poopalz(.subheadline, weight: .medium))
                .foregroundStyle(Palette.muted)
        }
        .padding(.top, 4)
    }

    /// Down it goes, and then you're out.
    private func flush(_ celebration: Celebration) {
        // Already, on another phone of yours.
        guard !celebration.room.isOver else { return finish(celebration) }
        celebration.room.flush()
        // Held here, as a fold meanwhile builds this view again, and the button is off by then.
        let shown = $celebration
        Task {
            try? await Task.sleep(for: .seconds(PlayRoom.flushTime))
            if shown.wrappedValue == celebration { withAnimation(.smooth) { shown.wrappedValue = nil } }
            await model.askForPushAfterDrop()
        }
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
        let (sending, celebration) = ($sending, $celebration)
        let (audience, says) = (pick.audience(of: model.pals), pick.says(for: type))
        (sending.wrappedValue, isWarning, pick.isWriting, pick.isSending) = (true, type == .warning, false, true)
        Task {
            let result = await model.drop(type, to: audience, says: says)
            // A push tapped meanwhile may have put you in a pal's. This is the one you're in now.
            model.leaveVisit()
            // It falls out of the wheel, and the loo comes up to catch it.
            withAnimation(.smooth.delay(reduceMotion ? 0 : 0.12)) { celebration.wrappedValue = model.celebration(of: type, result, to: audience, dropID: result.dropID) }
            // Not before, or "How was the … one?" is there for a moment and everything under it jumps.
            sending.wrappedValue = false
            // Once the loo is over it, so you never see the one you sent change.
            try? await Task.sleep(for: .seconds(1))
            pick.startAgain(after: model.lastLines)
        }
    }
}
