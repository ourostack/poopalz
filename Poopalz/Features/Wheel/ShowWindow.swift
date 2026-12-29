import PoopalzCore
import SwiftUI

/// The window in the middle of the wheel, with the little show in it. Poke somebody, or pull them about.
struct ShowWindow: View {
    let stage: ShowStage
    /// Points for each of the wheel's own.
    let unit: CGFloat
    let id: String

    /// In very large text the page scrolls, and a swipe that starts on him has to scroll it. So he's poked, not pulled.
    @Environment(\.dynamicTypeSize.isAccessibilitySize) private var scrolls
    /// The window's radius on the wheel.
    private static let radius: CGFloat = 113
    @State private var isPulling = false
    @State private var isDown = false
    /// iOS ends this one even when it takes the touch away, and then says nothing else.
    @GestureState private var isTouching = false

    /// Points for each of the show's own hundred.
    private var scale: CGFloat { Self.radius * unit / 100 }

    var body: some View {
        TimelineView(.animation(minimumInterval: stage.pace == .full ? 1.0 / 60 : 1.0 / 15, paused: stage.pace == .off)) { time in
            // Read here, so a change is drawn even while nothing moves.
            let drawn = stage.drawn
            Canvas { context, size in
                _ = drawn
                context.translateBy(x: size.width / 2, y: size.height / 2)
                context.scaleBy(x: scale, y: scale)
                context.stroke(Path(Show.window), with: .color(PooWheel.cream), style: StrokeStyle(lineWidth: 13, lineJoin: .round))
                context.draw(stage.frame(at: time.date, points: scale))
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
                .gesture(scrolls ? SpatialTapGesture().onEnded { stage.poke(at: inside($0.location)) } : nil)
                .accessibilityElement()
                .accessibilityLabel(stage.spoken)
                .accessibilityAddTraits(.isImage)
                .accessibilityAction(named: "Poke") { stage.poke(at: Show.inside(0, 20)) }
                .accessibilityIdentifier(id)
        }
        .sensoryFeedback(.impact(weight: .light), trigger: stage.thumps)
        // After `onEnded`, which leaves nothing to do.
        .onChange(of: isTouching) { if !isTouching { Task { if !isTouching { dropped() } } } }
        .onDisappear(perform: dropped)
    }

    /// The finger has gone, however that came about.
    private func dropped() {
        if isPulling { stage.letGo() }
        (isDown, isPulling) = (false, false)
    }

    private func inside(_ point: CGPoint) -> Show.Point { Show.inside(point.x / scale - 100, point.y / scale - 100) }

    private var touch: some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($isTouching) { _, isTouching, _ in isTouching = true }
            .onChanged { value in
                if !isDown {
                    isDown = true
                    stage.finger(at: inside(value.location))
                }
                guard isPulling || hypot(value.translation.width, value.translation.height) > 9 else { return }
                if !isPulling {
                    isPulling = true
                    stage.grab(at: inside(value.startLocation))
                }
                stage.pull(value.translation.width / scale, value.translation.height / scale)
            }
            .onEnded { value in
                if !isPulling { stage.poke(at: inside(value.location)) }
                dropped()
            }
    }
}

/// What he's saying, over the wheel and pointing down at him. The room for it never changes, so nothing moves as he talks.
struct SpeechBubble: View {
    let stage: ShowStage
    /// Beside the wheel there's nothing under it to point at.
    var points = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let isTalking = !stage.says.isEmpty
        ZStack(alignment: .bottom) {
            // Two lines' room.
            Text("\n").padding(.vertical, 9).hidden().accessibilityHidden(true)
            // An "I" never ends a line on its own.
            Text(stage.says.replacingOccurrences(of: " I ", with: " I\u{00A0}"))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.6)
                .foregroundStyle(Color(hex: 0x441400))
                .padding(.horizontal, 18)
                .padding(.vertical, 9)
                .background {
                    Bubble(points: points).fill(Palette.dynamic(light: 0xFFFFFF, dark: 0xFCF5EB)).shadow(color: .black.opacity(0.13), radius: 6, y: 2)
                }
                .opacity(isTalking ? 1 : 0)
                .id(stage.sayings)
                .transition(reduceMotion ? .identity : .asymmetric(insertion: .scale(scale: 0.86, anchor: .bottom).combined(with: .opacity), removal: .identity))
        }
        // One thing to VoiceOver, however often what's in it is changed, so it keeps its place there.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(stage.says)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityHidden(!isTalking)
        .accessibilityIdentifier("show.says")
        .font(.poopalz(size: 20, weight: .heavy, relativeTo: .title3))
        // Any bigger and it's most of the page.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .padding(.bottom, points ? 11 : 0)
        .animation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.6), value: stage.sayings)
    }

    private struct Bubble: Shape {
        let points: Bool

        func path(in rect: CGRect) -> Path {
            var path = Path(roundedRect: rect, cornerRadius: min(22, rect.height / 2), style: .continuous)
            guard points else { return path }
            var tail = Path()
            tail.move(to: CGPoint(x: rect.midX - 11, y: rect.maxY - 1))
            tail.addLine(to: CGPoint(x: rect.midX, y: rect.maxY + 11))
            tail.addLine(to: CGPoint(x: rect.midX + 11, y: rect.maxY - 1))
            tail.closeSubpath()
            path = path.union(tail)
            return path
        }
    }
}
