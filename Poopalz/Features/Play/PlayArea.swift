import OuroHX
import PoopalzCore
import SwiftUI

/// Where the things fly. Tap to chuck one, hold to pour them, grab one to fling it.
struct PlayArea: View {
    var quiet = false
    let room: PlayRoom
    @State private var hand = Hand()
    @GestureState private var isTouching = false
    @State private var flings = 0
    @State private var chucks = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.playHues) private var hues

    /// What your finger is doing.
    private struct Hand {
        var down = false
        var held: String?
        var at = CGPoint.zero
        var pouring: Task<Void, Never>?
    }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            // Only while something flies: a still screen costs nothing and lets the phone rest.
            TimelineView(.animation(paused: !room.isAwake && room.flushing == nil)) { timeline in
                let spots = room.spots(at: timeline.date)
                // One that has just been fetched is drawn even when nothing moves.
                let _ = room.pictures.images.count
                Canvas { context, size in
                    if let start = room.flushing { draw(room.flushed, in: context, size, gone: min(1, max(0, timeline.date.timeIntervalSince(start) / PlayRoom.flushTime))) }
                    // What lies about is behind the 🚽, and what's flying is in front.
                    draw(spots.filter { !$0.held && $0.speed == 0 }, in: context, size)
                    drawLoo(in: context, size, at: timeline.date)
                    draw(spots.filter { $0.held || $0.speed > 0 }, in: context, size)
                }
            }
            .contentShape(.rect)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($isTouching) { _, touching, _ in touching = true }
                    .onChanged { touch($0, in: size) }
                    .onEnded { lift($0, in: size) }
            )
            // iOS can take a touch away without ending it, such as for its own edge swipe.
            .onChange(of: isTouching) { _, touching in if !touching { drop() } }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: chucks)
        .sensoryFeedback(.impact(weight: .medium), trigger: flings)
        .onChange(of: room.isOver) { drop() }
        // A fold, or Done with another finger: nobody else will say your finger is up.
        .onDisappear { drop() }
        .modifier(RingTry(said: { AnyView($0.accessibilityElement()
            .accessibilityLabel("Chuck one")
            .accessibilityValue(value)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { chuck(at: CGPoint(x: .random(in: 0.2...0.8), y: .random(in: 0.2...0.6))) }
            .accessibilityAction(named: "Get one in the loo") { room.lob() }
            .accessibilityIdentifier("play.area")) }, over: room.isOver, quiet: quiet))
    }

    private var value: String {
        #if DEBUG
        if PlayRoom.showsState { return room.state }
        #endif
        return "\(room.count) on the screen" + (room.score > 0 ? ", \(room.score) in the loo" : "")
    }

    // MARK: Touch

    private func place(_ point: CGPoint, in size: CGSize) -> CGPoint {
        CGPoint(x: min(1, max(0, point.x / max(1, size.width))), y: min(1, max(0, point.y / max(1, size.height))))
    }

    private func touch(_ touch: DragGesture.Value, in size: CGSize) {
        hand.at = place(touch.location, in: size)
        if let held = hand.held {
            if !room.carry(held, to: hand.at.x, hand.at.y) { hand.held = nil }
        } else if !hand.down {
            hand.down = true
            hand.held = room.grab(at: hand.at.x, hand.at.y, in: size)
            if hand.held != nil { flings += 1 } else { pour() }
        }
    }

    private func pour() {
        chuck(at: hand.at)
        hand.pouring = Task {
            try? await Task.sleep(for: .milliseconds(280))
            while !Task.isCancelled, !room.isOver {
                chuck(at: hand.at, pouring: true)
                try? await Task.sleep(for: .seconds(room.pourEvery))
            }
        }
    }

    private func chuck(at place: CGPoint, pouring: Bool = false) {
        room.chuck(at: place.x, place.y, pouring: pouring)
        chucks += 1
    }

    private func lift(_ touch: DragGesture.Value, in size: CGSize) {
        if let held = hand.held {
            let at = place(touch.location, in: size)
            room.fling(held, from: at.x, at.y, vx: touch.velocity.width / max(1, size.width), vy: touch.velocity.height / max(1, size.height))
            flings += 1
            hand.held = nil
        }
        drop()
    }

    private func drop() {
        hand.pouring?.cancel()
        if let held = hand.held { room.fling(held, from: hand.at.x, hand.at.y, vx: 0, vy: 0) }
        hand = Hand()
    }

    // MARK: Drawing

    /// Fling one in. It gulps, and says how many you've all got in.
    private func drawLoo(in context: GraphicsContext, _ size: CGSize, at time: Date) {
        guard !room.isOver else { return }
        let loo = PlayField.loo
        let height = min((loo.bottom - loo.rim) * size.height * 1.15, size.width * 0.24)
        let gulp = reduceMotion ? 0 : max(0, 1 - time.timeIntervalSince(room.plopped) / PlayRoom.gulpTime)
        var one = context
        one.translateBy(x: loo.x * size.width, y: loo.bottom * size.height)
        // As wide as what falls in, which on a wide, short screen is wider than a 🚽.
        let wide = min(1.6, max(1, loo.half * size.width / (height * 0.46)))
        var bowl = one
        bowl.scaleBy(x: wide * (1 + 0.2 * gulp), y: 1 - 0.2 * gulp)
        bowl.draw(Text("🚽").font(.system(size: height * 0.85)), at: .zero, anchor: .bottom)
        guard room.score > 0 else { return }
        // On cream of its own, or it's lost against the pile.
        let score = one.resolve(Text("\(room.score)").font(.poopalz(.title2, weight: .heavy)).foregroundStyle(Palette.accent))
        let fits = score.measure(in: size)
        let tag = CGRect(x: height * 0.5 * wide, y: -height * 0.5 - fits.height / 2, width: max(fits.height, fits.width + 16), height: fits.height)
        one.fill(Capsule().path(in: tag), with: .color(Palette.cream))
        one.draw(score, at: CGPoint(x: tag.midX, y: tag.midY))
    }

    /// `gone` is how far they are down the pan, from 0 to 1.
    private func draw(_ spots: [PlayField.Spot], in context: GraphicsContext, _ size: CGSize, gone: Double = 0) {
        guard gone < 1 else { return }
        let trails: [Int: Color] = room.others.isEmpty || reduceMotion ? [:] : Dictionary(uniqueKeysWithValues: room.people.map { person in (person.seat, self.hues[person.hue % self.hues.count]) })
        let base = min(58, max(38, size.width * 0.12))
        var emoji: [String: GraphicsContext.ResolvedText] = [:]
        for spot in spots {
            let picture = room.pictures[spot.picture]
            let text = emoji[spot.emoji] ?? context.resolve(Text(spot.emoji).font(.system(size: base * 1.35)))
            emoji[spot.emoji] = text
            var (x, y, scale, turn) = (spot.x, spot.y, spot.size / 1.35 * (spot.held ? 1.25 : 1), spot.turn)
            if gone > 0, !reduceMotion {
                // Round and round, and down.
                let (dx, dy, pull, swirl) = (x - 0.5, y - 0.5, 1 - gone * gone, gone * gone * 9)
                x = 0.5 + (dx * cos(swirl) - dy * sin(swirl)) * pull
                y = 0.5 + (dx * sin(swirl) + dy * cos(swirl)) * pull
                (scale, turn) = (scale * pull, turn + swirl)
            }
            if gone == 0, let hue = trails[spot.by] { streak(behind: spot, hue, in: context, size, width: base * 0.5) }
            var one = context
            one.translateBy(x: x * size.width, y: y * size.height)
            if spot.squash > 0 { one.scaleBy(x: 1 + 0.3 * spot.squash, y: 1 - 0.3 * spot.squash) }
            one.rotate(by: .radians(turn))
            one.scaleBy(x: scale, y: scale)
            if gone > 0, reduceMotion { one.opacity = 1 - gone }
            if spot.held { one.addFilter(.shadow(color: .black.opacity(0.3), radius: 8, y: 6)) }
            if let picture {
                let side = base * 1.35
                one.draw(Image(uiImage: picture), in: CGRect(x: -side / 2, y: -side / 2, width: side, height: side))
            } else {
                one.draw(text, at: .zero)
            }
        }
    }

    /// Whose throw it was, for the first moment of it.
    private func streak(behind spot: PlayField.Spot, _ hue: Color, in context: GraphicsContext, _ size: CGSize, width: CGFloat) {
        let left = 1 - spot.age / 0.7
        guard left > 0, spot.speed > 0.3, !spot.held else { return }
        let head = CGPoint(x: spot.x * size.width, y: spot.y * size.height)
        let tail = CGPoint(x: head.x - spot.vx * 0.09 * size.width, y: head.y - spot.vy * 0.09 * size.height)
        let path = Path { $0.move(to: tail); $0.addLine(to: head) }
        context.stroke(path, with: .linearGradient(Gradient(colors: [hue.opacity(0), hue.opacity(0.8 * left)]), startPoint: tail, endPoint: head),
                       style: StrokeStyle(lineWidth: width, lineCap: .round))
    }
}

/// The loo, on everybody's phone: who's here, the words, a pal to throw things at, and the buttons under it all. What's on it flies over the words, and lands on top of the buttons.
struct PlayScreen<Controls: View>: View {
    let room: PlayRoom
    let title: String
    let message: String
    let titleID: String
    /// The buttons, stacked or side by side.
    @ViewBuilder let controls: (_ sideBySide: Bool) -> Controls

    @State private var shown = false
    @State private var pose = PalPose.send
    @State private var posing: Task<Void, Never>?
    /// Who you're about to block or report, and in which loo: a seat in the next one is somebody else. Asked here, so it
    /// stays up when the faces change.
    @State private var asked: (person: PlayPerson, loo: String, report: Bool)?
    @State private var isAsking = false
    @State private var isPicking = false
    @Environment(AppModel.self) private var model
    @ScaledMetric(relativeTo: .title) private var textScale: CGFloat = 1
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            Palette.cream.ignoresSafeArea()
            // A whole phone screen has room for a big pal. Half of an open Duo held tall doesn't, and at the largest
            // text sizes that scrolls.
            ViewThatFits(in: .vertical) {
                page(palHeight: 170, pile: 96, sideBySide: false)
                page(palHeight: 84, pile: 44, sideBySide: true)
                page(palHeight: 56, pile: 20, sideBySide: true)
                page(palHeight: 32, pile: 8, sideBySide: true)
                ScrollView { page(palHeight: 84, pile: 90, sideBySide: true) }
            }
            .opacity(shown ? 1 : 0)
            // The keyboard for "any emoji" comes up over the buttons, and nothing jumps.
            .ignoresSafeArea(.keyboard)
            if room.parties > 0, !reduceMotion {
                EmojiConfetti(symbols: room.confetti).id(room.parties).ignoresSafeArea()
            }
            if isPicking, !room.isOver {
                Color.clear.contentShape(.rect).onTapGesture { pick(nil) }.accessibilityHidden(true)
                ReactionRing(mine: nil, scale: min(max(textScale, 1), 1.4)) { pick($0) } onClose: { pick(nil) }
                    .transition(.opacity)
            }
        }
        .modifier(PlayHues())
        .sensoryFeedback(.success, trigger: shown)
        .sensoryFeedback(.success, trigger: room.arrivals)
        .sensoryFeedback(.success, trigger: room.syncs)
        .sensoryFeedback(.impact(weight: .heavy), trigger: room.bonks)
        .onAppear {
            room.still = reduceMotion
            withAnimation(reduceMotion ? .easeIn(duration: 0.2) : .spring(response: 0.45, dampingFraction: 0.5)) { shown = true }
            strike(.cheer, after: 0.7)
        }
        .onChange(of: reduceMotion) { _, still in room.still = still }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { room.hangUp() } else if phase == .active { room.resume() }
        }
        .onChange(of: room.bonks) { strike(.oh, then: resting) }
        .onChange(of: room.arrivals) { strike(.wave, then: resting) }
        // When whoever has just come in has been said, and whatever pals left has landed.
        .task(id: room.arrivals + room.syncs) {
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled, !room.isOver { room.fired(await model.streaksUp()) }
        }
        .onChange(of: room.syncs) { strike(.highFive) }
        .onChange(of: room.isOver) { strike(.wave) }
        // A container first, or the trait makes an empty element of its own over everything, and VoiceOver finds nothing.
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .modifier(Parting(asked: asked, isAsking: $isAsking))
    }

    /// Said for as long as somebody whose name you can't see is there. That can be a pal who didn't tell you about their
    /// poo, so it never says they're new, a stranger, or can't see you.
    private var strangers: String? {
        guard !room.isOver, room.others.contains(where: { $0.name == nil }) else { return nil }
        return "Some names are hidden. Only your pals see your name."
    }

    private var resting: PalPose { room.people.filter { $0.poo && !$0.asleep }.count < 2 ? .cheer : .highFive }

    private func pick(_ picked: Pick?) {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { isPicking = false }
        if let picked { room.pick(picked) }
    }

    /// Strikes a pose, and goes back to another one a moment later.
    private func strike(_ next: PalPose, after wait: Double = 0, then back: PalPose? = nil) {
        posing?.cancel()
        posing = Task {
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            guard !Task.isCancelled else { return }
            withAnimation(.spring(response: 0.3, dampingFraction: 0.5)) { pose = next }
            guard let back else { return }
            try? await Task.sleep(for: .seconds(1.2))
            guard !Task.isCancelled else { return }
            withAnimation(.spring(response: 0.4, dampingFraction: 0.6)) { pose = back }
        }
    }

    private func page(palHeight: CGFloat, pile: CGFloat, sideBySide: Bool) -> some View {
        VStack(spacing: 0) {
            // Above where things fly, so a tap on a face is never a throw.
            if room.people.count > 1, !room.isOver {
                WhosHere(room: room, compact: sideBySide) { (asked, isAsking) = ((person: $0, loo: room.loo ?? "", report: $1), true) }
                    .padding(.horizontal, WhosHere.margin)
                    .padding(.top, sideBySide ? 6 : 12)
            }
            ZStack {
                VStack(spacing: sideBySide ? 4 : 10) {
                    Text(room.headline ?? title)
                        .font(.poopalz(sideBySide ? .title2 : .largeTitle, weight: .heavy))
                        .foregroundStyle(Palette.accent)
                        .accessibilityIdentifier(titleID)
                    if !message.isEmpty {
                        Text(message)
                            .font(.poopalz(.body, weight: .medium))
                            .foregroundStyle(Palette.cocoa)
                            .accessibilityIdentifier("play.message")
                    }
                    if let strangers {
                        Text(strangers)
                            .font(.poopalz(.footnote, weight: .medium))
                            .foregroundStyle(Palette.muted)
                            .accessibilityIdentifier("play.strangers")
                    }
                    Spacer(minLength: 0)
                    PalArt(pose: pose, height: pose == .highFive ? palHeight * 0.8 : palHeight, alive: shown && room.isAwake)
                        .id(pose)
                        .transition(.scale(scale: 0.85).combined(with: .opacity))
                        .frame(height: palHeight)
                        .scaleEffect(shown || reduceMotion ? 1 : 0.35)
                    Spacer(minLength: pile)
                }
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
                .padding(.top, sideBySide ? 10 : 24)
                .frame(maxWidth: .infinity)
                PlayArea(quiet: isPicking, room: room)
                    .modifier(RingOuter(quiet: isPicking, over: room.isOver))
            }
            HStack(alignment: .top, spacing: 12) {
                controls(sideBySide).frame(maxWidth: .infinity)
                if !room.isOver {
                    ReactionWheelButton(open: isPicking, color: Palette.brown, id: "play.react") {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) { isPicking.toggle() }
                    }
                }
            }
                .padding(.horizontal, 24)
                .padding(.vertical, sideBySide ? 8 : 16)
                .frame(maxWidth: 520)
        }
    }
}

/// THROWAWAY: which way of hiding the loo does VoiceOver believe?
@MainActor let ringTry = UserDefaults.standard.integer(forKey: "PoopalzRing")
struct RingTry: ViewModifier {
    let said: (AnyView) -> AnyView
    let over: Bool
    let quiet: Bool
    func body(content: Content) -> some View {
        switch ringTry {
        case 1: said(AnyView(content))
        case 2: said(AnyView(content)).accessibilityHidden(quiet || over)
        case 3: content.accessibilityHidden(true).overlay { if !quiet, !over { said(AnyView(Color.clear)).allowsHitTesting(false) } }
        default: said(AnyView(content)).accessibilityHidden(over)
        }
    }
}
struct RingOuter: ViewModifier {
    let quiet: Bool
    let over: Bool
    func body(content: Content) -> some View {
        if ringTry == 1 { content.accessibilityHidden(quiet || over) } else { content }
    }
}
