import OuroHX
import PoopalzCore
import SwiftUI

/// Where the things fly. Tap to chuck one, hold to pour them, grab one to fling it.
struct PlayArea: View {
    let room: PlayRoom
    @State private var hand = Hand()
    @GestureState private var isTouching = false
    @State private var flings = 0
    @State private var chucks = 0
    @State private var ended: Date?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
            TimelineView(.animation(paused: !room.isAwake && !isFlushing)) { timeline in
                let spots = room.spots(at: timeline.date)
                Canvas { context, size in draw(spots, in: context, size, gone: gone(at: timeline.date)) }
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
        .onChange(of: room.isOver) { _, over in if over { flush() } }
        .accessibilityElement()
        .accessibilityLabel("Chuck one")
        .accessibilityValue(value)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { chuck(at: CGPoint(x: .random(in: 0.2...0.8), y: .random(in: 0.2...0.6))) }
        .accessibilityIdentifier("play.area")
        .accessibilityHidden(room.isOver)
    }

    private var value: String {
        #if DEBUG
        if PlayRoom.showsState { return room.state }
        #endif
        return "\(room.count) on the screen"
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
                chuck(at: hand.at)
                try? await Task.sleep(for: .milliseconds(110))
            }
        }
    }

    private func chuck(at place: CGPoint) {
        room.chuck(at: place.x, place.y)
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

    private static let flushTime = 1.4
    private var isFlushing: Bool { ended != nil && !flushed }
    @State private var flushed = false

    /// The sender has gone: everything goes down the pan.
    private func flush() {
        drop()
        ended = .now
        Task {
            try? await Task.sleep(for: .seconds(Self.flushTime))
            flushed = true
        }
    }

    private func gone(at time: Date) -> Double {
        if flushed { return 1 }
        return ended.map { min(1, max(0, time.timeIntervalSince($0) / Self.flushTime)) } ?? 0
    }

    private func draw(_ spots: [PlayField.Spot], in context: GraphicsContext, _ size: CGSize, gone: Double) {
        guard gone < 1 else { return }
        let base = min(58, max(38, size.width * 0.12))
        var emoji: [PooType: GraphicsContext.ResolvedText] = [:]
        for spot in spots {
            let text = emoji[spot.kind] ?? context.resolve(Text(spot.kind.emoji).font(.system(size: base * 1.35)))
            emoji[spot.kind] = text
            var (x, y, scale, turn) = (spot.x, spot.y, spot.size / 1.35 * (spot.held ? 1.25 : 1), spot.turn)
            if gone > 0, !reduceMotion {
                // Round and round, and down.
                let (dx, dy, pull, swirl) = (x - 0.5, y - 0.5, 1 - gone * gone, gone * gone * 9)
                x = 0.5 + (dx * cos(swirl) - dy * sin(swirl)) * pull
                y = 0.5 + (dx * sin(swirl) + dy * cos(swirl)) * pull
                (scale, turn) = (scale * pull, turn + swirl)
            }
            var one = context
            one.translateBy(x: x * size.width, y: y * size.height)
            if spot.squash > 0 { one.scaleBy(x: 1 + 0.3 * spot.squash, y: 1 - 0.3 * spot.squash) }
            one.rotate(by: .radians(turn))
            one.scaleBy(x: scale, y: scale)
            if gone > 0, reduceMotion { one.opacity = 1 - gone }
            if spot.held { one.addFilter(.shadow(color: .black.opacity(0.3), radius: 8, y: 6)) }
            one.draw(text, at: .zero)
        }
    }
}

/// The live screen of a drop, on the sender's phone and on a pal's: the words, a pal to throw things at, and the
/// buttons under it all. What's on it flies over the words, and lands on top of the buttons.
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            Palette.cream.opacity(0.97).ignoresSafeArea()
            // A whole phone screen has room for a big pal. Half of an open Duo held tall doesn't, and at the largest
            // text sizes that scrolls.
            ViewThatFits(in: .vertical) {
                page(palHeight: 170, pile: 96, sideBySide: false)
                page(palHeight: 84, pile: 44, sideBySide: true)
                ScrollView { page(palHeight: 84, pile: 90, sideBySide: true) }
            }
            .opacity(shown ? 1 : 0)
            if let synced = room.synced, !reduceMotion {
                EmojiConfetti(symbols: [room.kind.emoji, synced.kind.emoji, "🎉", "🙌"]).id(synced.person.seat).ignoresSafeArea()
            }
        }
        .sensoryFeedback(.success, trigger: shown)
        .sensoryFeedback(.success, trigger: room.arrivals)
        .sensoryFeedback(.success, trigger: room.synced)
        .sensoryFeedback(.impact(weight: .heavy), trigger: room.bonks)
        .onAppear {
            room.still = reduceMotion
            room.appeared()
            withAnimation(reduceMotion ? .easeIn(duration: 0.2) : .spring(response: 0.45, dampingFraction: 0.5)) { shown = true }
            strike(.cheer, after: 0.7)
        }
        .onChange(of: reduceMotion) { _, still in room.still = still }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { room.hangUp() } else if phase == .active { room.appeared() }
        }
        .onChange(of: room.bonks) { strike(.oh, then: resting) }
        .onChange(of: room.arrivals) { strike(.wave, then: resting) }
        .onChange(of: room.synced) { strike(.highFive) }
        .onChange(of: room.isOver) { strike(.wave) }
        .accessibilityAddTraits(.isModal)
    }

    private var resting: PalPose { room.synced == nil ? .cheer : .highFive }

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
            ZStack {
                VStack(spacing: sideBySide ? 4 : 10) {
                    Text(title)
                        .font(.poopalz(sideBySide ? .title2 : .largeTitle, weight: .heavy))
                        .foregroundStyle(Palette.accent)
                        .accessibilityIdentifier(titleID)
                    if !message.isEmpty {
                        Text(message)
                            .font(.poopalz(.body, weight: .medium))
                            .foregroundStyle(Palette.cocoa)
                            .accessibilityIdentifier("play.message")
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
                PlayArea(room: room)
            }
            controls(sideBySide)
                .padding(.horizontal, 24)
                .padding(.vertical, sideBySide ? 8 : 16)
                .frame(maxWidth: 520)
        }
    }
}
