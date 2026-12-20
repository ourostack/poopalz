import OuroHX
import PoopalzCore
import SwiftUI

/// The 13 kinds of poo on a wheel you spin with a finger. It carries momentum, clicks a detent (with a haptic) at each
/// segment, and settles with a little bounce so one kind sits under the pointer.
struct PooWheel: View {
    @Binding var selection: PooType
    var onDrop: () -> Void

    static let types = PooType.allCases
    static let segment = 360.0 / Double(PooType.allCases.count)

    @State private var rotation: Double = 0
    @State private var dragLast: Double?
    @State private var velocity: Double = 0
    @State private var lastSample = Date()
    @State private var dragDistance: CGFloat = 0
    @State private var spin: Task<Void, Never>?
    @State private var centrePressed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The index under the pointer for a rotation.
    static func index(for rotation: Double) -> Int {
        let raw = Int((-rotation / segment).rounded())
        let count = types.count
        return ((raw % count) + count) % count
    }

    private var current: Int { Self.index(for: rotation) }

    var body: some View {
        GeometryReader { geometry in
            let side = min(geometry.size.width, geometry.size.height)
            let radius = side / 2
            ZStack {
                wheel(radius: radius)
                    .rotationEffect(.degrees(rotation))
                    .gesture(drag(center: CGPoint(x: geometry.size.width / 2, y: geometry.size.height / 2), radius: radius))
                    .accessibilityElement()
                    .accessibilityLabel("Poo wheel")
                    .accessibilityValue("\(selection.emoji) \(selection.name)")
                    .accessibilityHint("Swipe up or down to pick a kind")
                    .accessibilityAdjustableAction { direction in
                        switch direction {
                        case .increment: settle(to: rotation - Self.segment)
                        case .decrement: settle(to: rotation + Self.segment)
                        @unknown default: break
                        }
                    }
                    .accessibilityIdentifier("wheel")
                pointer(radius: radius)
                centre(radius: radius)
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .aspectRatio(1, contentMode: .fit)
        .sensoryFeedback(.selection, trigger: current)
        .onChange(of: current) { _, index in selection = Self.types[index] }
        .onAppear {
            if let index = Self.types.firstIndex(of: selection) { rotation = -Double(index) * Self.segment }
        }
    }

    // MARK: Drawing

    private func wheel(radius: CGFloat) -> some View {
        ZStack {
            ForEach(Array(Self.types.enumerated()), id: \.element) { index, type in
                let angle = Double(index) * Self.segment
                Wedge(start: .degrees(angle - Self.segment / 2 - 90), end: .degrees(angle + Self.segment / 2 - 90))
                    .fill(index % 2 == 0 ? Palette.dynamic(light: 0xF3DDBB, dark: 0x4A3324) : Palette.dynamic(light: 0xEACB9E, dark: 0x5A3E2B))
                Wedge(start: .degrees(angle - Self.segment / 2 - 90), end: .degrees(angle + Self.segment / 2 - 90))
                    .stroke(Palette.cream.opacity(0.9), lineWidth: 2)
                Text(type.emoji)
                    .font(.system(size: radius * 0.19))
                    .offset(y: -radius * 0.74)
                    .rotationEffect(.degrees(angle))
            }
            Circle().strokeBorder(Palette.accent.opacity(0.9), lineWidth: 5)
        }
        .frame(width: radius * 2, height: radius * 2)
        .shadow(color: Palette.accent.opacity(0.22), radius: 18, y: 10)
    }

    private func pointer(radius: CGFloat) -> some View {
        Triangle()
            .fill(Palette.accent)
            .frame(width: 26, height: 22)
            .shadow(color: .black.opacity(0.18), radius: 3, y: 2)
            .offset(y: -radius - 2)
            .accessibilityHidden(true)
    }

    private func centre(radius: CGFloat) -> some View {
        Button(action: onDrop) {
            VStack(spacing: 2) {
                Text(selection.emoji)
                    .font(.system(size: radius * 0.26))
                    .contentTransition(.numericText())
                Text("Drop it")
                    .font(.poopalz(.headline, weight: .heavy))
                    .foregroundStyle(Palette.cream)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
            }
            .frame(width: radius * 0.92, height: radius * 0.92)
            .background(
                Circle()
                    .fill(Palette.accent)
                    .shadow(color: .black.opacity(0.25), radius: 10, y: 6)
            )
            .overlay(Circle().strokeBorder(Palette.cream, lineWidth: 4))
        }
        .buttonStyle(.ouroPress)
        .accessibilityLabel("Drop a \(selection.name) poo")
        .accessibilityIdentifier("wheel.drop")
    }

    // MARK: Spinning

    private func drag(center: CGPoint, radius: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                spin?.cancel()
                let angle = Self.angle(of: value.location, around: center)
                let now = Date()
                if let last = dragLast {
                    var delta = angle - last
                    if delta > 180 { delta -= 360 }
                    if delta < -180 { delta += 360 }
                    rotation += delta
                    let dt = max(now.timeIntervalSince(lastSample), 1.0 / 240)
                    velocity = velocity * 0.6 + (delta / dt) * 0.4
                } else {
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

    /// Tapping a segment turns the wheel to it.
    private func tap(at point: CGPoint, center: CGPoint) {
        let angle = Self.angle(of: point, around: center)
        // The segment under the finger, in the wheel's own frame.
        let local = angle - rotation
        let index = Int((local / Self.segment).rounded())
        var target = -Double(index) * Self.segment
        // Turn the short way round.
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
        spin = Task { @MainActor in
            var last = Date()
            while abs(velocity) > 40, !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(8))
                let now = Date()
                let dt = now.timeIntervalSince(last)
                last = now
                rotation += velocity * dt
                velocity *= pow(0.18, dt)
            }
            if !Task.isCancelled { settle(to: rotation) }
        }
    }

    private func settle(to target: Double) {
        let snapped = (target / Self.segment).rounded() * Self.segment
        withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.38, dampingFraction: 0.55)) {
            rotation = snapped
        }
    }
}

/// One slice of the wheel.
struct Wedge: Shape {
    var start: Angle
    var end: Angle

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        var path = Path()
        path.move(to: center)
        path.addArc(center: center, radius: min(rect.width, rect.height) / 2, startAngle: start, endAngle: end, clockwise: false)
        path.closeSubpath()
        return path
    }
}

struct Triangle: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}
