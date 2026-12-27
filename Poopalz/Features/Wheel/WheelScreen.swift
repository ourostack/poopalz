import OuroHX
import PoopalzCore
import SwiftUI

/// Home: the Poo Wheel, a selector. Turn it or tap a kind to pick yours, tap the centre to send it to your pals,
/// mess about, flush, and (if you like) say how it went. Nothing here is ever picked at random.
struct WheelScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.ouroToast) private var toast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The kind the wheel is turned to. Shared, so it survives the Duo opening and shutting.
    @Environment(WheelPick.self) private var pick
    /// `.closed` on the iPhone Duo's cover screen, where the newest drop sits under the wheel.
    @Environment(\.ouroFoldPosture) private var posture
    @OuroKeptState private var picking: Int? = nil
    /// It's a 🚨 you're telling them about, not what the wheel is turned to.
    @OuroKeptState private var isWarning = false
    /// The height of the page under the top bar. An ordinary iPhone's until measured.
    @State private var pageHeight: CGFloat = 800
    @State private var pageWidth: CGFloat = 0
    /// What "Something's brewing 🚨" and its arrow need beside the wheel, in the text size you use. Any less splits a word.
    @ScaledMetric(relativeTo: .subheadline) private var besideWidth: CGFloat = 130
    @State private var headingHeight: CGFloat = 0
    @State private var brewingHeight: CGFloat = 0
    // Kept too: folding mid-send must not offer Send again, or lose the celebration that follows.
    @OuroKeptState private var sending = false
    @OuroKeptState private var celebration: Celebration? = nil
    /// What you've just sent, until the send page is out of the way.
    @OuroKeptState private var arriving: Celebration? = nil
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
            screen.poopalzTopBar(model.log.count > 0 ? "Well hello again…" : "Hi, \(model.displayName ?? "pal")!")
        }
    }

    /// What the send sheet is about.
    private var telling: PooType { isWarning ? .warning : pick.type }

    private func tell(isWarning: Bool) {
        // On the Feed tab an open Duo shows this wheel too; shut, only the Drop tab does.
        model.tab = .wheel
        (self.isWarning, picking) = (isWarning, model.visit)
        model.telemetry.count(.sendSheet)
    }

    /// A page shorter than this is half of an open Duo held tall: the wheel shrinks to fit it without scrolling and
    /// the heading steps aside (the top bar still greets you). Every iPhone's screen is taller.
    static let shortPage: CGFloat = 460

    /// The space above and below the wheel: less on a short page, where every point goes to the wheel.
    static func margin(pageHeight: CGFloat) -> CGFloat {
        pageHeight < shortPage ? 8 : 16
    }

    /// The space between the heading, the wheel and whatever sits under it.
    static let spacing: CGFloat = 18

    /// The widest the wheel's slot is on a page this tall: as tall as the page less its margins and, where the
    /// heading shows, the heading. So the whole wheel shows without scrolling, with a margin under it: one page of an
    /// open Duo held wide is too short for the heading and the full wheel.
    /// The wheel is drawn 8 pt narrower than its slot. On a short page it stays wide enough to turn (200 pt), even if
    /// it must scroll. Under a heading it only shrinks while it stays roomy: a heading in very large text would leave
    /// a wheel too small for its own Send button, so there the wheel keeps its full size and the page scrolls.
    static func wheelWidth(pageHeight: CGFloat, headingHeight: CGFloat = 0, brewingHeight: CGFloat = 0) -> CGFloat {
        let room = pageHeight - 2 * margin(pageHeight: pageHeight) - (brewingHeight > 0 ? brewingHeight + spacing : 0)
        if pageHeight < shortPage { return min(420, max(208, room)) }
        let underHeading = room - headingHeight - spacing
        return underHeading >= roomyWheel ? min(420, underHeading) : 420
    }

    /// A short page is wider than its wheel, so "Something's brewing" goes in the room beside it and the wheel keeps the
    /// height. Where it wouldn't fit there it goes under the wheel, as it does on every taller page.
    static func brewsBeside(page: CGSize, needs: CGFloat) -> Bool {
        guard page.height < shortPage else { return false }
        return (page.width - 2 * sides - wheelWidth(pageHeight: page.height)) / 2 - spacing >= needs
    }

    /// The space at each side of the page.
    static let sides: CGFloat = 20

    /// The narrowest slot the wheel is shrunk to so it fits under the heading. One page of an open Duo held wide
    /// gives it about 387 pt.
    static let roomyWheel: CGFloat = 320

    private var brewingButton: some View {
        Button { tell(isWarning: true) } label: { arrowed("Something's brewing 🚨") }
            .buttonStyle(.ouro(.plain, size: .sm))
            .accessibilityIdentifier("wheel.brewing")
    }

    private var screen: some View {
        let isBeside = Self.brewsBeside(page: CGSize(width: pageWidth, height: pageHeight), needs: besideWidth)
        return ZStack {
            Palette.cream.ignoresSafeArea()
            // Measures the page between the top bar and whatever sits below it (the tab bar, or the page buttons). The
            // stack itself cannot be measured: the cream above reaches under those bars and the stack grows with it.
            Color.clear
                .onGeometryChange(for: CGSize.self, of: { $0.size }) { (pageWidth, pageHeight) = ($0.width, $0.height) }
                .accessibilityHidden(true)
            ScrollView {
                VStack(spacing: Self.spacing) {
                    if pageHeight >= Self.shortPage {
                        header
                            .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { headingHeight = $0 }
                    }
                    HStack(spacing: isBeside ? Self.spacing : 0) {
                        // As wide as the other side, so the wheel stays in the middle.
                        if isBeside { Color.clear.frame(maxWidth: .infinity, maxHeight: 0) }
                        PooWheel(selection: Bindable(pick).type) { tell(isWarning: false) }
                            .padding(.horizontal, 4)
                            .frame(maxWidth: Self.wheelWidth(pageHeight: pageHeight, headingHeight: headingHeight, brewingHeight: isBeside ? 0 : brewingHeight))
                            .layoutPriority(1)
                        if isBeside { brewingButton.multilineTextAlignment(.center).frame(maxWidth: .infinity) }
                    }
                    if !isBeside { brewingButton.onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { brewingHeight = $0 } }
                    // Under the wheel, so it never moves the button.
                    PushAskCard().frame(maxWidth: 420)
                    // Not about the one you're still sat on. It's there already when that loo slides off.
                    if !sending, arriving == nil, celebration == nil, let last = model.unasked {
                        Button {
                            asked = DetailsTarget(id: last.id, visit: model.visit, asking: true)
                            detailsFor = asked
                        } label: {
                            arrowed("How was the \(last.at.formatted(date: .omitted, time: .shortened)) one?")
                        }
                        .buttonStyle(.ouro(.plain, size: .sm))
                        .accessibilityIdentifier("wheel.howWasIt")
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
                .padding(.vertical, Self.margin(pageHeight: pageHeight))
            }
            .scrollBounceBehavior(.basedOnSize)
            if let celebration {
                CelebrationView(celebration: celebration, texter: texter, isCovered: arriving == celebration, isBusy: sending) {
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
            guard model.visiting != nil, let celebration = celebration ?? arriving else { return }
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
        .onChange(of: model.quickPick, initial: true) { _, kind in
            guard let kind else { return }
            if let celebration { finish(celebration) }
            model.leaveVisit()
            detailsFor = nil
            if kind != .warning { pick.type = kind }
            (isWarning, picking) = (kind == .warning, model.visit)
            model.quickPick = nil
        }
        .pickedPals(texter)
        // Fold sheets: open flat as a book, each rests on the page that opened it instead of across the fold.
        .ouroFoldSheet(isPresented: model.sheet($picking), surface: Palette.cream, closeLabel: nil, onDismiss: { arrive($arriving, in: $celebration) }) {
            PalPickerSheet(type: telling, pals: model.pals, sending: sending) { audience, says in
                send(to: audience, says)
            }
            // Tall enough to see who's getting it before you send.
            .presentationDetents(model.pals.isEmpty ? [.medium, .large] : [.large])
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
            Text("Turn the wheel or tap a kind, then tap Next.")
                .font(.poopalz(.subheadline, weight: .medium))
                .foregroundStyle(Palette.muted)
        }
        .padding(.top, 4)
    }

    /// Without the arrow it reads as news rather than a button.
    private func arrowed(_ words: String) -> some View {
        HStack(spacing: 6) {
            Text(words)
            Image(systemName: "chevron.right").imageScale(.small).accessibilityHidden(true)
        }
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
        arriving = nil
        withAnimation(.smooth) { self.celebration = nil }
    }

    /// A loo comes up over the wheel and goes down off it in one piece, so you never see one through the other. All the way,
    /// with what's behind the bars.
    private var slide: AnyTransition { reduceMotion ? .identity : .offset(y: pageHeight + 300) }

    /// The send page is gone. The loo was there behind it, or comes up now.
    private func arrive(_ arriving: Binding<Celebration?>, in shown: Binding<Celebration?>) {
        guard let new = arriving.wrappedValue else { return }
        // The loo first: with neither, "How was the … one?" is back for a moment, and shoves what's under it.
        if shown.wrappedValue != new { withAnimation(.smooth) { shown.wrappedValue = new } }
        arriving.wrappedValue = nil
    }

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
            room.left(await model.newReactions())
        }
    }

    private func send(to audience: Audience, _ says: Says) {
        guard !sending else { return }
        // Held here, as a fold before the answer comes builds this view again.
        let (sending, picking, celebration, arriving) = ($sending, $picking, $celebration, $arriving)
        sending.wrappedValue = true
        let type = telling
        Task {
            let result = await model.drop(type, to: audience, says: says)
            sending.wrappedValue = false
            // A push tapped meanwhile may have put you in a pal's. This is the one you're in now.
            model.leaveVisit()
            let new = model.celebration(of: type, result, to: audience, dropID: result.dropID)
            let isUp = model.sheet(picking).wrappedValue
            arriving.wrappedValue = new
            // Behind the page, when that's over all of the wheel: it goes, and you're in. With no pals it's only half as
            // tall, so the loo comes up as it goes down.
            if isUp { withAnimation(new.isAlone ? .smooth : nil) { celebration.wrappedValue = new } }
            picking.wrappedValue = nil
            // A fold can take the page away without a word, and half a page can be out of sight a second before it says so.
            if isUp { try? await Task.sleep(for: .seconds(new.isAlone ? 0.6 : 1.5)) }
            arrive(arriving, in: celebration)
        }
    }
}
