import OuroA2UI
import OuroApp
import OuroHX
import PoopalzPages
import SwiftUI

/// `App.Throwing` in pages/parts/App.Throwing.json. `Throwing` in Packages/PoopalzPages decides everything, and this passes on the
/// finger and draws.
struct ThrowingPart: View {
    let part: OuroScreenPartContent

    /// Here rather than in the view, so what's in the loo outlasts it. Another loo starts empty by itself.
    private static var throwing = Throwing()

    @State private var scene = Throwing.Scene()
    @State private var lights = 0
    @State private var mediums = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// How far one is drawn past the edge, so none is cut off flat.
    private static let spill: CGFloat = 60
    private static let cream = Color(red: 252 / 255, green: 245 / 255, blue: 235 / 255), brown = Color(red: 113 / 255, green: 66 / 255, blue: 29 / 255)

    private struct Shown: Equatable {
        var room: Throwing.Room, size: CGSize, isStill: Bool
    }

    private func words(_ name: String) -> String { part.node.props[name]?.string ?? "" }
    private func flag(_ name: String) -> Bool { part.node.props[name] == .bool(true) }
    private var room: Throwing.Room {
        Throwing.Room(id: words("room"), kind: words("kind"), seat: words("seat"), seats: part.node.props["seats"]?.array?.compactMap(\.string) ?? [], start: words("start"), hasLanded: flag("landed"), isOver: flag("over"))
    }

    var body: some View {
        GeometryReader { proxy in
            // Only while something flies: a still screen costs nothing and lets the phone rest.
            TimelineView(.animation(paused: !scene.isMoving)) { timeline in
                Canvas { context, _ in
                    context.translateBy(x: Self.spill, y: Self.spill)
                    draw(in: context)
                }
                .padding(-Self.spill)
                .onChange(of: timeline.date) { tell(.frame) }
            }
            // Drawn out there, but it takes no touches there.
            .allowsHitTesting(false)
            .frame(width: proxy.size.width, height: proxy.size.height)
            .contentShape(.rect)
            .gesture(Finger(tell: tell))
            .onChange(of: Shown(room: room, size: proxy.size, isStill: reduceMotion), initial: true) { _, shown in
                tell(.show(shown.room, width: shown.size.width, height: shown.size.height, isStill: shown.isStill))
            }
        }
        .containerRelativeFrame(.vertical) { height, _ in min(360, height * 0.42) }
        .sensoryFeedback(.impact(weight: .light), trigger: lights)
        .sensoryFeedback(.impact(weight: .medium), trigger: mediums)
        .onDisappear { tell(.lost) }
        .accessibilityHidden(true)
        // VoiceOver's own copy, there only while there's something to chuck. It can't be hidden instead: iOS 26 goes on
        // finding an element made this way whatever `accessibilityHidden` says.
        .overlay {
            if !flag("over") {
                Color.clear.allowsHitTesting(false)
                    .accessibilityElement()
                    .accessibilityLabel(words("label"))
                    .accessibilityValue(scene.value)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { tell(.chuck) }
                    .accessibilityAction(named: words("lob")) { tell(.lob) }
            }
        }
    }

    private func tell(_ happened: Throwing.Happened) {
        scene = Self.throwing.hear(happened, now: ProcessInfo.processInfo.systemUptime)
        switch scene.buzz {
        case .light: lights += 1
        case .medium: mediums += 1
        case nil: break
        }
        for news in scene.news { part.emit(news.name, ["count": .number(Double(news.count))]) }
    }

    private func draw(in context: GraphicsContext) {
        let emoji = scene.emoji.map { context.resolve(Text($0).font(.system(size: scene.size))) }
        for (index, sprite) in scene.sprites.enumerated() {
            if let tag = scene.tag, tag.after == index { draw(tag, in: context) }
            var one = context
            one.translateBy(x: sprite.x, y: sprite.y)
            one.scaleBy(x: sprite.wide, y: sprite.tall)
            one.rotate(by: .radians(sprite.turn))
            one.scaleBy(x: sprite.scale, y: sprite.scale)
            one.opacity = sprite.opacity
            if sprite.isLifted { one.addFilter(.shadow(color: .black.opacity(0.3), radius: 8, y: 6)) }
            one.draw(emoji[sprite.emoji], at: .zero)
        }
        if let tag = scene.tag, tag.after == scene.sprites.count { draw(tag, in: context) }
    }

    /// On cream of its own, or it's lost against the pile.
    private func draw(_ tag: Throwing.Scene.Tag, in context: GraphicsContext) {
        let words = context.resolve(Text(tag.words).font(.system(size: 22, weight: .heavy)).foregroundStyle(Self.brown))
        let fits = words.measure(in: CGSize(width: 200, height: 100))
        let capsule = CGRect(x: tag.x, y: tag.y - fits.height / 2, width: max(fits.height, fits.width + 16), height: fits.height)
        context.fill(Capsule().path(in: capsule), with: .color(Self.cream))
        context.draw(words, at: CGPoint(x: capsule.midX, y: capsule.midY))
    }
}

/// One finger, from the moment it lands. It has the touch before the page could scroll with it.
private struct Finger: UIGestureRecognizerRepresentable {
    let tell: (Throwing.Happened) -> Void

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let press = UILongPressGestureRecognizer()
        press.minimumPressDuration = 0
        press.allowableMovement = .infinity
        return press
    }

    func handleUIGestureRecognizerAction(_ press: UILongPressGestureRecognizer, context: Context) {
        let at = context.converter.localLocation
        switch press.state {
        case .began: tell(.down(x: at.x, y: at.y))
        case .changed: tell(.move(x: at.x, y: at.y))
        case .ended: tell(.up(x: at.x, y: at.y))
        case .cancelled, .failed: tell(.lost)
        default: break
        }
    }
}
