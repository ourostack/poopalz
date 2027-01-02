import OuroA2UI
import OuroApp
import OuroHX
import SwiftUI

/// `App.Wheel` in pages/parts/App.Wheel.json, as Poopalz/Features/Wheel/PooWheel.swift turns and draws it.
struct WheelPart: View {
    /// The parts only Poopalz has, which the host checks each page against.
    static let rules: OuroScreenCatalog = {
        guard let file = Bundle.main.url(forResource: "parts", withExtension: "json"), let data = try? Data(contentsOf: file) else { fatalError("parts.json isn't in the app") }
        do { return try OuroScreenCatalog(parts: A2UIJSON.parse(data)) } catch { fatalError("parts.json: \(error)") }
    }()

    let part: OuroScreenPartContent

    @State private var rotation = 0.0
    @State private var held: Held?
    /// iOS ends this one even when it takes the touch away, and then says nothing else.
    @GestureState private var isTouching = false
    @State private var coasting: Task<Void, Never>?
    /// The finger on the middle, or the last one that was.
    @State private var press: Press?
    @State private var picked = ""
    /// What the app has been told and hasn't said back.
    @State private var told: [String] = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    @State private var isShown = false
    private let poo = OnStage.shared

    /// What today's wheel grows its words by, for the size of text somebody chose. Any bigger and they spill out of the disc.
    @ScaledMetric(relativeTo: .title3) private var textSize = 1.0
    private var grows: CGFloat { min(max(1, textSize), 1.5) }

    private struct Press {
        var start: CGPoint, stopped: Bool, moved: CGFloat = 0, ended: Date? = nil
    }

    private struct Held {
        var angle: Double, speed = 0.0, at: Date, moved = 0.0
    }

    /// The ring's edges and the middle's, of the 200 from the centre that the wheel has.
    private static let outer: CGFloat = 188, inner: CGFloat = 188 * 0.66, middle: CGFloat = 104
    private static let cream = Color(hex: "#FCF5EB"), teal = Color(hex: "#61AFAE"), brown = Color(hex: "#71421D")
    private static let space = "WheelPart"

    private func words(_ name: String) -> String { part.node.props[name]?.string ?? "" }
    private func list(_ name: String) -> [String] { part.node.props[name]?.array?.compactMap(\.string) ?? [] }
    private var options: [String] { list("options") }
    /// What the middle says until one is picked. While it's there, the middle does nothing.
    private var prompt: String? { part.node.props["prompt"]?.string }
    /// Whose poo is in the middle, if anybody's.
    private var owner: String? { part.node.props["poo"]?.string }
    /// What they're doing on the page, which he sees.
    private var around: String? { part.node.props["around"]?.string }
    private var segment: Double { 360 / Double(max(1, options.count)) }
    private var top: Int { top(at: rotation) }

    private func top(at rotation: Double) -> Int {
        let count = max(1, options.count)
        return ((Int((-rotation / segment).rounded()) % count) + count) % count
    }

    /// He only gets on with it while somebody can see him.
    private var isWatched: Bool { isShown && phase == .active }

    private func watch() {
        guard let owner else { return }
        if isWatched {
            poo.show(owner, kind: picked, isAlone: part.node.props["alone"] == .bool(true), isStill: reduceMotion, around: around)
        } else {
            poo.leave()
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if owner != nil { PooBubble(stage: poo) }
            wheel
        }
        .onChange(of: isWatched) { watch() }
        .onChange(of: reduceMotion) { watch() }
        .onChange(of: around) { watch() }
        // At first too, in case the page before this one went before it heard.
        .onChange(of: poo.keeps, initial: true) { if owner != nil, let keeps = poo.keeps { part.emit("remember", ["what": .string(keeps)]) } }
        .onDisappear {
            isShown = false
            if owner != nil { poo.leave() }
        }
    }

    private var wheel: some View {
        GeometryReader { room in
            let side = min(room.size.width, room.size.height), unit = side / 400
            ZStack {
                // The shadow is on a disc that never turns, so it stays put while the ring turns.
                Circle().fill(Self.cream)
                    .frame(width: 384 * unit, height: 384 * unit)
                    .shadow(color: Self.brown.opacity(0.22), radius: 12, y: 6)
                    .accessibilityHidden(true)
                ring(unit)
                    .frame(width: side, height: side)
                    .rotationEffect(.degrees(rotation))
                    .contentShape(.circle)
                    .gesture(drag(centre: side / 2, unit: unit))
                    .accessibilityElement()
                    .accessibilityLabel(words("label"))
                    .accessibilityValue(list("names")[top])
                    .accessibilityHint("Swipe up or down, or turn the wheel or tap a kind")
                    .accessibilityAdjustableAction { direction in
                        switch direction {
                        case .increment: poo.touch(); settle(to: rotation - segment, means: true)
                        case .decrement: poo.touch(); settle(to: rotation + segment, means: true)
                        @unknown default: break
                        }
                    }
                    // The one it's on. By name, because a double tap would make all of it a button.
                    .accessibilityActions {
                        if prompt != nil { Button("Pick \(list("names")[top])") { settle(to: rotation, means: true) } }
                    }
                if owner != nil { PooWindow(stage: poo, unit: unit) }
                button(unit)
                    .offset(y: owner == nil ? 0 : 123 * unit - Self.pillHeight(unit) / 2)
            }
            .frame(width: side, height: side)
            .coordinateSpace(.named(Self.space))
            .position(x: room.size.width / 2, y: room.size.height / 2)
        }
        .containerRelativeFrame(.vertical) { height, _ in min(400, height * 0.5) }
        .sensoryFeedback(.selection, trigger: top)
        .onAppear {
            picked = words("chosen")
            rotation = -Double(options.firstIndex(of: picked) ?? 0) * segment
            isShown = true
        }
        .onChange(of: words("chosen")) { _, chosen in
            // An answer to an earlier turn doesn't turn it back.
            if let answered = told.firstIndex(of: chosen) { return told.removeFirst(answered + 1) }
            // The finger on it wins, and the app hears where it ends up.
            if held != nil { return picked = chosen }
            if chosen != picked, let index = options.firstIndex(of: chosen) { turn(to: index, tells: false) }
        }
        .onChange(of: isTouching) {
            guard !isTouching else { return }
            // After `onEnded`, which leaves nothing to do.
            Task {
                guard !self.isTouching, held != nil else { return }
                held = nil
                settle(to: rotation)
            }
        }
        .onDisappear { coasting?.cancel() }
    }

    // MARK: Drawing

    private func ring(_ unit: CGFloat) -> some View {
        let marks = list("marks"), fills = list("fills"), top = top
        return ZStack {
            ForEach(Array(options.enumerated()), id: \.element) { index, _ in
                let angle = Double(index) * segment, isOn = index == top, out = ((Self.outer + Self.inner) / 2 + (isOn ? 11 : 0)) * unit
                let slice = Slice(middle: angle, width: segment, inner: Self.inner / Self.outer)
                ZStack {
                    slice.fill(Color(hex: fills[index]))
                        .overlay(slice.stroke(Self.cream, style: StrokeStyle(lineWidth: 4 * unit, lineJoin: .round)))
                        .frame(width: Self.outer * 2 * unit, height: Self.outer * 2 * unit)
                        .scaleEffect(isOn ? 1.055 : 1)
                    Text(marks[index])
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

    private func button(_ unit: CGFloat) -> some View {
        let tag = list("tags")[top]
        return Button(action: send) {
            if owner == nil { disc(unit, tag) } else { pill(unit, tag) }
        }
        .buttonStyle(.ouroPress)
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    if press?.start != value.startLocation || press?.ended != nil {
                        press = Press(start: value.startLocation, stopped: coasting != nil)
                        if coasting != nil { settle(to: rotation) }
                    }
                    press?.moved = max(press?.moved ?? 0, hypot(value.translation.width, value.translation.height))
                }
                .onEnded { _ in press?.ended = Date() }
        )
        .disabled(prompt != nil)
        // A new button once there's a pick: one that was disabled can miss its first tap.
        .id(prompt == nil)
        .accessibilityLabel(prompt ?? "\(words("action")), with \(tag)")
    }

    private func disc(_ unit: CGFloat, _ tag: String) -> some View {
        VStack(spacing: 4 * unit) {
            if prompt == nil { Text(list("marks")[top]).font(.system(size: 48 * unit)) }
            Text(prompt ?? tag)
                .font(.system(size: 26 * grows * unit, weight: .semibold))
                .foregroundStyle(Self.brown)
            if prompt == nil {
                Text(words("action"))
                    .font(.system(size: 18 * grows * unit, weight: .heavy))
                    .textCase(.uppercase)
                    .kerning(1)
                    .foregroundStyle(Self.brown)
                    .padding(.horizontal, 16 * unit)
                    .padding(.vertical, 5 * unit)
                    .background(Self.cream, in: .capsule)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .padding(.horizontal, 19 * unit)
        .frame(width: Self.middle * 2 * unit, height: Self.middle * 2 * unit)
        .background {
            Teardrop().fill(Self.teal)
                .overlay(Teardrop().stroke(Self.cream, lineWidth: 6 * unit))
                .shadow(color: .black.opacity(0.18), radius: 6, y: 3)
        }
        .contentShape(.circle)
    }

    private static func pillHeight(_ unit: CGFloat) -> CGFloat { min(50, max(44, 57 * unit)) }

    /// Across the bottom of his window, so the rest of it is his to be poked in.
    private func pill(_ unit: CGFloat, _ tag: String) -> some View {
        VStack(spacing: 0) {
            Text(words("action")).font(.system(size: min(17, max(14, 21 * unit)), weight: .heavy))
            Text(tag).font(.system(size: min(13, max(11, 16 * unit)), weight: .bold))
        }
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .foregroundStyle(Palette.dynamic(light: 0xFCF5EB, dark: 0x1E140E))
        .padding(.horizontal, 12 * unit)
        .frame(width: 168 * unit, height: Self.pillHeight(unit))
        .background(Palette.accent, in: .capsule)
        .shadow(color: .black.opacity(0.25), radius: 3, y: 3)
        .contentShape(.capsule)
    }

    /// There's no untelling them, so a finger that slid across it doesn't count, and a press that began while it was going round only stopped it.
    private func send() {
        guard held == nil else { return }
        guard coasting == nil else { return settle(to: rotation) }
        // VoiceOver presses without a finger, so an older one says nothing of this press.
        if let press, press.stopped || press.moved > 20, press.ended.map({ Date().timeIntervalSince($0) < 0.3 }) ?? true { return }
        part.emit("send")
    }

    // MARK: Turning, by Ouro's rule: standard/hx/turn.md in ouro-ui-core

    private func drag(centre: CGFloat, unit: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.space))
            .updating($isTouching) { _, isTouching, _ in isTouching = true }
            .onChanged { value in
                halt()
                let angle = Self.angle(of: value.location, around: centre)
                guard var held else {
                    poo.touch()
                    return held = Held(angle: angle, at: value.time)
                }
                let moved = Self.short(angle - held.angle), time = max(value.time.timeIntervalSince(held.at), 1.0 / 240), kept = pow(0.6, time * 60)
                rotation += moved
                held = Held(angle: angle, speed: held.speed * kept + moved / time * (1 - kept), at: value.time, moved: max(held.moved, hypot(value.translation.width, value.translation.height)))
                self.held = held
                poo.turn(options[top(at: rotation)], by: moved, speed: held.speed)
            }
            .onEnded { value in
                guard let held else { return }
                self.held = nil
                if held.moved < 8 {
                    // The middle is the button's, even if the tap got past it. The nearest kind to it is anybody's guess.
                    guard hypot(value.location.x - centre, value.location.y - centre) > Self.inner * unit else { return settle(to: rotation) }
                    turn(to: Int(((Self.angle(of: value.location, around: centre) - rotation) / segment).rounded()))
                } else if reduceMotion || value.time.timeIntervalSince(held.at) > 0.08 || abs(held.speed) <= 40 {
                    settle(to: rotation, means: true)
                } else {
                    coast(from: max(-2400, min(2400, held.speed)))
                }
            }
    }

    private func turn(to index: Int, tells: Bool = true) {
        settle(to: rotation + Self.short(-Double(index) * segment - rotation), tells: tells, means: tells)
    }

    /// 18% of its speed is left after each second, until it's slow enough to settle.
    private func coast(from speed: Double) {
        let from = rotation, began = Date(), lasts = log(40 / abs(speed)) / log(0.18)
        coasting = Task {
            while !Task.isCancelled {
                let time = min(lasts, Date().timeIntervalSince(began))
                let to = from + speed * (pow(0.18, time) - 1) / log(0.18)
                poo.turn(options[top(at: to)], by: to - rotation, speed: speed * pow(0.18, time))
                rotation = to
                if time == lasts { return settle(to: rotation, means: true) }
                try? await Task.sleep(for: .milliseconds(8))
            }
        }
    }

    private func halt() {
        coasting?.cancel()
        coasting = nil
    }

    /// `means` it: the person chose this one, so with a prompt it's a pick even where the wheel already was.
    private func settle(to target: Double, tells: Bool = true, means: Bool = false) {
        halt()
        withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.38, dampingFraction: 0.55)) {
            rotation = (target / segment).rounded() * segment
        }
        let option = options[top]
        poo.settle(option)
        if tells, option != picked { told.append(option) }
        if tells, option != picked || means && prompt != nil { part.emit("pick", ["option": .string(option)]) }
        picked = option
    }

    /// The same angle, as the short way round.
    private static func short(_ angle: Double) -> Double { angle - 360 * (angle / 360).rounded() }

    /// From 12 o'clock, clockwise, in degrees.
    private static func angle(of point: CGPoint, around centre: CGFloat) -> Double { atan2(point.x - centre, centre - point.y) * 180 / .pi }
}

private struct Slice: Shape {
    /// Degrees from the top, clockwise.
    var middle: Double, width: Double
    var inner: CGFloat

    func path(in rect: CGRect) -> Path {
        let centre = CGPoint(x: rect.midX, y: rect.midY), outer = rect.width / 2
        let start = Angle.degrees(middle - width / 2 - 90), end = Angle.degrees(middle + width / 2 - 90)
        var path = Path()
        path.addArc(center: centre, radius: outer, startAngle: start, endAngle: end, clockwise: false)
        path.addArc(center: centre, radius: outer * inner, startAngle: end, endAngle: start, clockwise: true)
        path.closeSubpath()
        return path
    }
}

/// A circle drawn out to a point at the top, which marks the kind it's on. The same numbers as sites/app/src/wheel.tsx.
private struct Teardrop: Shape {
    func path(in rect: CGRect) -> Path {
        let centre = CGPoint(x: rect.midX, y: rect.midY), r = rect.width / 2, unit = r / 104
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: centre.x + x * unit, y: centre.y + y * unit) }
        var path = Path()
        path.addArc(center: centre, radius: r, startAngle: .degrees(-54), endAngle: .degrees(234), clockwise: false)
        path.addCurve(to: at(0, -130), control1: at(-30.6, -106.3), control2: at(-11.6, -113.4))
        path.addCurve(to: at(61.1, -84.1), control1: at(11.6, -113.4), control2: at(30.6, -106.3))
        path.closeSubpath()
        return path
    }
}

extension Color {
    /// Such as "#4eac63".
    init(hex: String) {
        let color = UInt32(hex.dropFirst(), radix: 16) ?? 0
        self.init(.sRGB, red: Double(color >> 16 & 255) / 255, green: Double(color >> 8 & 255) / 255, blue: Double(color & 255) / 255)
    }
}
