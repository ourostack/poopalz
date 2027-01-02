import PoopalzCore
import PoopalzPages
import SwiftUI

/// The poo in the middle of the wheel. `PooStage` decides everything. He's drawn only as often as he asks for, so the phone rests when he does.
@MainActor @Observable final class OnStage {
    /// One for the whole app, so he carries on where he was when somebody comes back to the page.
    static let shared = OnStage()

    private(set) var state = PooStage.State()
    /// What the page should keep for him.
    private(set) var keeps: String?
    private var isOn = false
    @ObservationIgnored private var stage = PooStage()
    @ObservationIgnored private var turningTo: PooType?
    @ObservationIgnored private var landing: Task<Void, Never>?

    /// Seconds between two drawings of him, or nothing while he needs none.
    var pace: Double? { isOn ? state.next.map { max($0, 1.0 / 60) } : nil }

    private func hear(_ happened: PooStage.Happened) {
        guard isOn else { return }
        stage.hear(happened, now: Date().timeIntervalSince1970)
        share()
    }

    private func share() {
        if state != stage.state { state = stage.state }
        if keeps != stage.keeps { keeps = stage.keeps }
    }

    func frame(at date: Date, points: Double) -> Show.Frame? {
        let frame = stage.frame(now: date.timeIntervalSince1970, points: points)
        // Not while it's being drawn.
        if state != stage.state || keeps != stage.keeps { Task { share() } }
        return frame
    }

    func show(_ name: String, kind: String, isAlone: Bool, isStill: Bool, around: String?) {
        isOn = true
        hear(.show(PooStage.Owner(name: name, kind: kind, isAlone: isAlone, isStill: isStill, zone: Double(TimeZone.current.secondsFromGMT()), around: around)))
    }

    func leave() {
        // Gone mid-turn. The next one starts on the kind this was on.
        land()
        hear(.gone)
        isOn = false
    }

    /// The ring turned `by` this many degrees, at this many a second.
    func turn(_ kind: String, by: Double, speed: Double) {
        guard let kind = PooType(rawValue: kind) else { return }
        landing?.cancel()
        turningTo = kind
        hear(.turn(kind, by: by, speed: speed))
    }

    /// It's coming to rest on this one.
    func settle(_ kind: String) {
        turn(kind, by: 0, speed: 2)
        landing = Task {
            // Once it has stopped wobbling.
            try? await Task.sleep(for: .seconds(0.4))
            if !Task.isCancelled { land() }
        }
    }

    private func land() {
        guard let kind = turningTo else { return }
        turningTo = nil
        landing?.cancel()
        hear(.land(kind))
    }

    func touch() { hear(.touch) }
    func finger(_ at: CGPoint) { hear(.finger(x: at.x, y: at.y)) }
    func poke(_ at: CGPoint) { hear(.poke(x: at.x, y: at.y)) }
    func grab(_ at: CGPoint) { hear(.grab(x: at.x, y: at.y)) }
    func pull(_ by: CGSize) { hear(.pull(x: by.width, y: by.height)) }
    func letGo() { hear(.letGo) }
}

/// The window in the middle of the wheel, with him in it, as Poopalz/Features/Wheel/ShowWindow.swift has it. Poke somebody, or pull them about.
struct PooWindow: View {
    let stage: OnStage
    /// Points for each of the wheel's own.
    let unit: CGFloat

    /// In very large text the page scrolls, and a swipe that starts on him has to scroll it. So he's poked, not pulled.
    @Environment(\.dynamicTypeSize.isAccessibilitySize) private var scrolls
    @State private var isPulling = false
    @State private var isDown = false
    /// iOS ends this one even when it takes the touch away, and then says nothing else.
    @GestureState private var isTouching = false

    /// Points for each hundredth of the window's radius, which is 113 on the wheel.
    private var scale: CGFloat { 113 * unit / 100 }

    var body: some View {
        // Read here, so what he does is drawn even while nothing moves.
        let state = stage.state
        TimelineView(.animation(minimumInterval: stage.pace, paused: stage.pace == nil)) { time in
            Canvas { context, size in
                _ = state
                guard let frame = stage.frame(at: time.date, points: scale) else { return }
                context.translateBy(x: size.width / 2, y: size.height / 2)
                context.scaleBy(x: scale, y: scale)
                context.stroke(Path(Show.window), with: .color(Color(hex: 0xFCF5EB)), style: StrokeStyle(lineWidth: 13, lineJoin: .round))
                context.draw(frame)
            }
        }
        .frame(width: 300 * scale, height: 300 * scale)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .overlay {
            Circle()
                .fill(.clear)
                .frame(width: 200 * scale, height: 200 * scale)
                .contentShape(.circle)
                .gesture(scrolls ? nil : touch)
                .gesture(scrolls ? SpatialTapGesture().onEnded { stage.poke(inside($0.location)) } : nil)
                .accessibilityElement()
                .accessibilityLabel(state.spoken)
                .accessibilityAddTraits(.isImage)
                .accessibilityAction(named: "Poke") { stage.poke(CGPoint(x: 0, y: 20)) }
                .accessibilityIdentifier("poo")
        }
        .sensoryFeedback(.impact(weight: .light), trigger: state.thumps)
        // After `onEnded`, which leaves nothing to do.
        .onChange(of: isTouching) { if !isTouching { Task { if !isTouching { dropped() } } } }
        .onDisappear(perform: dropped)
    }

    /// The finger has gone, however that came about.
    private func dropped() {
        if isPulling { stage.letGo() }
        (isDown, isPulling) = (false, false)
    }

    private func inside(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x / scale - 100, y: point.y / scale - 100) }

    private var touch: some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($isTouching) { _, isTouching, _ in isTouching = true }
            .onChanged { value in
                if !isDown {
                    isDown = true
                    stage.finger(inside(value.location))
                }
                guard isPulling || hypot(value.translation.width, value.translation.height) > 9 else { return }
                if !isPulling {
                    isPulling = true
                    stage.grab(inside(value.startLocation))
                }
                stage.pull(CGSize(width: value.translation.width / scale, height: value.translation.height / scale))
            }
            .onEnded { value in
                if !isPulling { stage.poke(inside(value.location)) }
                dropped()
            }
    }
}

/// What he's saying, over the wheel and pointing down at him. The room for it never changes, so nothing moves as he talks.
struct PooBubble: View {
    let stage: OnStage
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let says = stage.state.says, sayings = stage.state.sayings
        ZStack(alignment: .bottom) {
            // Two lines' room.
            Text("\n").padding(.vertical, 9).hidden()
            Text(says)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.6)
                .foregroundStyle(Color(hex: 0x441400))
                .padding(.horizontal, 18)
                .padding(.vertical, 9)
                .background { Outline().fill(Palette.dynamic(light: 0xFFFFFF, dark: 0xFCF5EB)).shadow(color: .black.opacity(0.13), radius: 6, y: 2) }
                .opacity(says.isEmpty ? 0 : 1)
                .id(sayings)
                .transition(reduceMotion ? .identity : .asymmetric(insertion: .scale(scale: 0.86, anchor: .bottom).combined(with: .opacity), removal: .identity))
        }
        // One thing to VoiceOver, however often what's in it is changed, so it keeps its place there.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(says)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityHidden(says.isEmpty)
        .font(.poopalz(size: 20, weight: .heavy, relativeTo: .title3))
        // Any bigger and it's most of the page.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.bottom, 11)
        .frame(maxWidth: .infinity)
        .animation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.6), value: sayings)
    }

    private struct Outline: Shape {
        func path(in rect: CGRect) -> Path {
            var tail = Path()
            tail.move(to: CGPoint(x: rect.midX - 11, y: rect.maxY - 1))
            tail.addLine(to: CGPoint(x: rect.midX, y: rect.maxY + 11))
            tail.addLine(to: CGPoint(x: rect.midX + 11, y: rect.maxY - 1))
            tail.closeSubpath()
            return Path(roundedRect: rect, cornerRadius: min(22, rect.height / 2), style: .continuous).union(tail)
        }
    }
}
