import OuroHX
import PoopalzCore
import SwiftUI

/// The kinds of poo on a selector wheel: turn it with a finger or tap a kind, and the one you chose snaps under
/// the pointer. Never random. It carries momentum, clicks a detent (with a haptic) at each
/// segment, and settles with a little bounce so one kind sits under the pointer.
struct PooWheel: View {
    @Binding var selection: PooType
    /// What the middle says, and what tapping it does.
    var action = "Send"
    /// What tests call it: this, and this with ".drop" for the middle.
    var id = "wheel"
    /// False until somebody turns it or taps a kind, where the middle sends straight away: it waits, and says "Pick one".
    var isPicked: Binding<Bool> = .constant(true)
    /// Who's in the middle. With somebody in it the middle is theirs, and what sends is a button under them. Without, the
    /// middle is the button.
    var stage: ShowStage?
    /// One's on its way.
    var isSending = false
    /// Who it goes to, read out with the button that sends.
    var who = ""
    var onDrop: () -> Void

    static let types = PooType.onTheWheel
    static let segment = 360.0 / Double(types.count)

    @State private var rotation: Double = 0
    @State private var dragLast: Double?
    @State private var velocity: Double = 0
    @State private var lastSample = Date()
    @State private var dragDistance: CGFloat = 0
    /// iOS ends this one even when it takes the touch away, and then says nothing else.
    @GestureState private var isTouching = false
    @State private var coasting: Task<Void, Never>?
    @State private var landing: Task<Void, Never>?
    /// The finger on the middle slid, as if to turn it.
    @State private var slid = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The index under the pointer for a rotation.
    static func index(for rotation: Double) -> Int {
        let raw = Int((-rotation / segment).rounded())
        let count = types.count
        return ((raw % count) + count) % count
    }

    private var current: Int { Self.index(for: rotation) }

    /// The ring's outer edge, of the 200 there's room for, and its inner edge as a share of that.
    static let outer: CGFloat = 188
    static let innerRatio: CGFloat = 0.66
    /// The middle's radius, as a share of the room there is.
    static let centreRatio: CGFloat = 0.52
    /// The same by night: the wheel is a thing on the page, with colours of its own.
    static let cream = Color(hex: 0xFCF5EB)

    var body: some View {
        GeometryReader { geometry in
            // One square, centred in whatever space the wheel gets. Everything below is laid out in it, so the ring
            // turns about the exact middle of the square and the drag reads angles around that same point.
            let side = min(geometry.size.width, geometry.size.height)
            let radius = side / 2
            ZStack {
                // The shadow is on a disc that never turns, so it stays put while the ring turns.
                Circle()
                    .fill(Self.cream)
                    .frame(width: 384 * Self.unit(radius), height: 384 * Self.unit(radius))
                    .shadow(color: Palette.brown.opacity(0.22), radius: 12, y: 6)
                    .accessibilityHidden(true)
                ring(radius: radius)
                    .frame(width: side, height: side)
                    .rotationEffect(.degrees(rotation), anchor: .center)
                    .contentShape(.circle)
                    .gesture(drag(center: CGPoint(x: radius, y: radius)))
                    .accessibilityElement()
                    .accessibilityLabel("Poo wheel")
                    .accessibilityValue("\(selection.emoji) \(selection.name)")
                    .accessibilityHint("Pick your poo: swipe up or down, or turn the wheel or tap a kind")
                    .accessibilityAdjustableAction { direction in
                        stage?.touch()
                        switch direction {
                        case .increment: settle(to: rotation - Self.segment)
                        case .decrement: settle(to: rotation + Self.segment)
                        @unknown default: break
                        }
                    }
                    // The one it's on. By name, because a double tap would make all of it a button.
                    .accessibilityActions {
                        if !isPicked.wrappedValue { Button("Pick \(selection.name)") { settle(to: rotation) } }
                    }
                    .accessibilityIdentifier(id)
                centre(radius: radius)
            }
            .frame(width: side, height: side)
            .coordinateSpace(.named(Self.space))
            .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
        }
        .aspectRatio(1, contentMode: .fit)
        .sensoryFeedback(.selection, trigger: current)
        .onChange(of: current) { _, index in selection = Self.types[index] }
        // Picked from somewhere else, such as the widget.
        .onChange(of: selection) { if selection != Self.types[current] { turn(to: Self.types.firstIndex(of: selection) ?? current) } }
        .ouroHaptic(.started, trigger: isSending) { $1 }
        .onAppear {
            if let index = Self.types.firstIndex(of: selection) { rotation = -Double(index) * Self.segment }
        }
        .onChange(of: isTouching) {
            guard !isTouching else { return }
            // After `onEnded`, which leaves nothing to do.
            Task {
                guard !self.isTouching, dragLast != nil else { return }
                dragLast = nil
                settle(to: rotation)
            }
        }
        .onDisappear {
            // Gone mid-turn, such as when the Duo folds. The next one starts on the kind this was on.
            guard dragLast != nil || coasting != nil || landing != nil else { return }
            coasting?.cancel()
            landing?.cancel()
            (dragLast, coasting, landing) = (nil, nil, nil)
            stage?.land(on: selection)
        }
    }

    private static let space = "PooWheel"

    // MARK: Drawing

    /// Points for each of the ring's 200, which leaves room for the slice you're on to stand out.
    private static func unit(_ radius: CGFloat) -> CGFloat { radius / 200 }

    /// A slice for each kind in its own colour, on cream. The one you're on stands out, and every emoji stays upright.
    private func ring(radius: CGFloat) -> some View {
        let unit = Self.unit(radius), middle = Self.outer * (1 + Self.innerRatio) / 2 * unit
        return ZStack {
            ForEach(Array(Self.types.enumerated()), id: \.element) { index, type in
                let angle = Double(index) * Self.segment, isOn = index == current, out = middle + (isOn ? 11 * unit : 0)
                let slice = RingSlice(start: .degrees(angle - Self.segment / 2 - 90), end: .degrees(angle + Self.segment / 2 - 90), innerRatio: Self.innerRatio)
                ZStack {
                    slice.fill(Color(Show.color(of: type)))
                        .overlay(slice.stroke(Self.cream, style: StrokeStyle(lineWidth: 4 * unit, lineJoin: .round)))
                        .frame(width: Self.outer * 2 * unit, height: Self.outer * 2 * unit)
                        .scaleEffect(isOn ? 1.055 : 1)
                    Text(type.emoji)
                        .font(.system(size: 31 * unit))
                        .scaleEffect(isOn ? 1.3 : 1)
                        .rotationEffect(.degrees(-rotation))
                        .offset(x: sin(angle * .pi / 180) * out, y: -cos(angle * .pi / 180) * out)
                }
                .animation(reduceMotion ? nil : .snappy(duration: 0.18), value: isOn)
                .zIndex(isOn ? 1 : 0)
            }
        }
    }

    /// The middle: a disc with a point at the top that marks the kind you're on. It never turns.
    @ViewBuilder private func centre(radius: CGFloat) -> some View {
        if let stage {
            ShowWindow(stage: stage, unit: Self.unit(radius), id: "\(id).poo")
            sendButton(unit: Self.unit(radius))
        } else {
            drop(radius: radius)
        }
    }

    /// Across the bottom of the window, so the rest of it is his to be poked in.
    private func sendButton(unit: CGFloat) -> some View {
        let height = min(50, max(44, 57 * unit))
        return Button(action: drop) {
            VStack(spacing: 0) {
                Text(isSending ? "Sending" : action).font(.poopalz(size: min(17, max(14, 21 * unit)), weight: .heavy, relativeTo: .headline))
                Text(selection.hashtag).font(.poopalz(size: min(13, max(11, 16 * unit)), weight: .bold, relativeTo: .caption))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(Palette.cream)
            .padding(.horizontal, 10)
            // Any bigger and it covers him.
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            // The same for every kind, and clear of the slices either side: a slip there would pick another.
            .frame(width: 168 * unit, height: height)
            .background(Palette.accent, in: .capsule)
            .opacity(isSending ? 0.7 : 1)
            .shadow(color: .black.opacity(0.25), radius: 3, y: 3)
            .contentShape(.capsule)
        }
        .buttonStyle(.ouroPress)
        .offset(y: 123 * unit - height / 2)
        .simultaneousGesture(DragGesture(minimumDistance: 0).onChanged { slid = hypot($0.translation.width, $0.translation.height) > 20 })
        .accessibilityLabel(isSending ? "Sending" : "\(action), with \(selection.hashtag)")
        .accessibilityHint(who)
        .accessibilityIdentifier("\(id).drop")
    }

    private func drop(radius: CGFloat) -> some View {
        let disc = radius * Self.centreRatio
        return Button(action: drop) {
            VStack(spacing: radius * 0.02) {
                if isPicked.wrappedValue {
                    Text(selection.emoji)
                        .font(.system(size: radius * 0.24))
                        .contentTransition(.numericText())
                }
                Text(isPicked.wrappedValue ? selection.hashtag : "Pick one")
                    .font(.poopalz(size: radius * 0.13, weight: .medium, relativeTo: .title3))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.18), radius: 1, y: 1)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .contentTransition(.opacity)
                if isPicked.wrappedValue {
                    Text(action)
                        .font(.poopalz(size: radius * 0.09, weight: .heavy, relativeTo: .headline))
                        .textCase(.uppercase)
                        .kerning(1)
                        .foregroundStyle(Palette.brown)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .padding(.horizontal, radius * 0.08)
                        .padding(.vertical, radius * 0.025)
                        .background(Self.cream, in: .capsule)
                }
            }
            .padding(.horizontal, disc * 0.18)
            // Any bigger and it spills out of the disc.
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .frame(width: disc * 2, height: disc * 2)
            .background {
                Teardrop(tip: 1.25)
                    .fill(Palette.teal)
                    .overlay(Teardrop(tip: 1.25).stroke(Self.cream, lineWidth: max(3, radius * 0.03)))
                    .shadow(color: .black.opacity(0.18), radius: 6, y: 3)
            }
            .contentShape(.circle)
            .animation(.snappy, value: selection)
        }
        .buttonStyle(.ouroPress)
        .simultaneousGesture(DragGesture(minimumDistance: 0).onChanged { slid = hypot($0.translation.width, $0.translation.height) > 20 })
        .disabled(!isPicked.wrappedValue)
        .accessibilityLabel(isPicked.wrappedValue ? "\(action), with \(selection.hashtag)" : "Pick one")
        .accessibilityIdentifier("\(id).drop")
    }

    /// The middle was tapped. There's no untelling them, so a finger that slid across it doesn't count, and a tap while
    /// it's still going round only stops it.
    private func drop() {
        guard coasting == nil else { return settle(to: rotation) }
        guard !slid else { return slid = false }
        onDrop()
    }

    // MARK: Turning

    /// Reads the finger in the wheel's own square, which doesn't turn, around its exact middle.
    private func drag(center: CGPoint) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.space))
            .updating($isTouching) { _, isTouching, _ in isTouching = true }
            .onChanged { value in
                coasting?.cancel()
                landing?.cancel()
                let angle = Self.angle(of: value.location, around: center)
                let now = Date()
                if let last = dragLast {
                    var delta = angle - last
                    if delta > 180 { delta -= 360 }
                    if delta < -180 { delta += 360 }
                    rotation += delta
                    let dt = max(now.timeIntervalSince(lastSample), 1.0 / 240)
                    velocity = velocity * 0.6 + (delta / dt) * 0.4
                    tell(velocity, by: delta)
                } else {
                    stage?.touch()
                    velocity = 0
                    dragDistance = 0
                }
                dragDistance = max(dragDistance, hypot(value.translation.width, value.translation.height))
                dragLast = angle
                lastSample = now
            }
            .onEnded { value in
                dragLast = nil
                if dragDistance < 8 {
                    tap(at: value.location, center: center)
                } else if reduceMotion || Date().timeIntervalSince(lastSample) > 0.08 {
                    settle(to: rotation)
                } else {
                    coast(from: velocity)
                }
            }
    }

    /// Whoever's in the middle runs along with it.
    private func tell(_ speed: Double, by degrees: Double) {
        stage?.turn(to: Self.types[current], speed: max(2, abs(speed)), clockwise: speed >= 0, by: degrees)
    }

    /// Tapping a segment turns the wheel to it.
    private func tap(at point: CGPoint, center: CGPoint) {
        // The middle is the button's, even if the tap got past it. The nearest kind to it is anybody's guess.
        guard hypot(point.x - center.x, point.y - center.y) > Self.outer * Self.innerRatio * Self.unit(center.x) else {
            if stage == nil, isPicked.wrappedValue { drop() }
            return
        }
        let angle = Self.angle(of: point, around: center)
        // The segment under the finger, in the wheel's own frame.
        let local = angle - rotation
        turn(to: Int((local / Self.segment).rounded()))
    }

    private func turn(to index: Int) {
        var target = -Double(index) * Self.segment
        // The short way round.
        while target - rotation > 180 { target -= 360 }
        while target - rotation < -180 { target += 360 }
        settle(to: target)
    }

    /// Angle of a point from 12 o'clock, clockwise, in degrees.
    static func angle(of point: CGPoint, around center: CGPoint) -> Double {
        atan2(point.x - center.x, center.y - point.y) * 180 / .pi
    }

    /// Momentum after a flick: friction slows it, then it settles into the nearest detent.
    private func coast(from start: Double) {
        var velocity = max(-2400, min(2400, start))
        landing?.cancel()
        coasting = Task { @MainActor in
            var last = Date()
            while abs(velocity) > 40, !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(8))
                let now = Date()
                let dt = now.timeIntervalSince(last)
                last = now
                rotation += velocity * dt
                tell(velocity, by: velocity * dt)
                velocity *= pow(0.18, dt)
            }
            if !Task.isCancelled { settle(to: rotation) }
        }
    }

    private func settle(to target: Double) {
        coasting?.cancel()
        coasting = nil
        let snapped = (target / Self.segment).rounded() * Self.segment
        withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.38, dampingFraction: 0.55)) {
            rotation = snapped
            isPicked.wrappedValue = true
        }
        guard let stage else { return }
        tell(2, by: 0)
        landing?.cancel()
        landing = Task {
            // Once it has stopped wobbling.
            try? await Task.sleep(for: .seconds(0.4))
            guard !Task.isCancelled else { return }
            landing = nil
            stage.land(on: Self.types[Self.index(for: snapped)])
        }
    }
}

/// One slice of the ring, centred in its rect.
struct RingSlice: Shape {
    var start: Angle
    var end: Angle
    var innerRatio: CGFloat

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let outer = min(rect.width, rect.height) / 2
        var path = Path()
        path.addArc(center: center, radius: outer, startAngle: start, endAngle: end, clockwise: false)
        path.addArc(center: center, radius: outer * innerRatio, startAngle: end, endAngle: start, clockwise: true)
        path.closeSubpath()
        return path
    }
}

/// His teal centre: a circle drawn out to a point at 12 o'clock. `tip` is how far the point reaches, in radii.
struct Teardrop: Shape {
    var tip: CGFloat = 1.25

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let r = min(rect.width, rect.height) / 2
        let reach = max(tip, 1.02) * r
        // The point's sides leave 36 degrees either side of the top, along the circle's own edge so there's no corner,
        // and curve in to the tip.
        let spread = 36.0 * .pi / 180
        let run = tan(spread) * r / 2
        let off = CGSize(width: cos(spread) * run, height: sin(spread) * run)
        let tuck = CGSize(width: 0.112 * r, height: 0.16 * r)
        let left = CGPoint(x: center.x - sin(spread) * r, y: center.y - cos(spread) * r)
        let right = CGPoint(x: center.x + sin(spread) * r, y: center.y - cos(spread) * r)
        let point = CGPoint(x: center.x, y: center.y - reach)
        var path = Path()
        path.move(to: right)
        path.addArc(center: center, radius: r, startAngle: .radians(-.pi / 2 + spread), endAngle: .radians(-.pi / 2 - spread + 2 * .pi), clockwise: false)
        path.addCurve(to: point, control1: CGPoint(x: left.x + off.width, y: left.y - off.height), control2: CGPoint(x: point.x - tuck.width, y: point.y + tuck.height))
        path.addCurve(to: right, control1: CGPoint(x: point.x + tuck.width, y: point.y + tuck.height), control2: CGPoint(x: right.x - off.width, y: right.y - off.height))
        path.closeSubpath()
        return path
    }
}
