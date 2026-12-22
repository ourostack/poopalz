import OuroHX
import PoopalzCore
import SwiftUI

/// The reaction wheel from 2016: tap and the eight reactions fan out in a ring around the button.
struct ReactionWheelButton: View {
    let open: Bool
    let onToggle: () -> Void

    var body: some View {
        Button(action: onToggle) {
            ZStack {
                if open {
                    Glyph(kind: .close, size: 18, color: Palette.brown)
                        .transition(.scale.combined(with: .opacity))
                } else {
                    Image(systemName: "face.smiling")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.white)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .frame(width: 44, height: 44)
            .background(open ? Color(hex: 0xFCF5EB) : .white.opacity(0.2), in: .circle)
            .overlay(Circle().strokeBorder(.white.opacity(open ? 0 : 0.85), lineWidth: 1.5))
            .animation(.spring(response: 0.3, dampingFraction: 0.65), value: open)
        }
        .buttonStyle(.ouroPress)
        .accessibilityLabel(open ? "Close reactions" : "React")
        .accessibilityIdentifier("feed.react")
        .sensoryFeedback(.impact(weight: .light), trigger: open)
    }
}

/// The ring itself, fanned out over the middle of the card.
struct ReactionRing: View {
    let mine: String?
    /// Grows with the text size.
    var scale: CGFloat = 1
    let onReact: (ReactionEmoji) -> Void
    let onClose: () -> Void
    @State private var shown = false
    @AccessibilityFocusState private var spoken: ReactionEmoji?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let radius: CGFloat = 76

    var body: some View {
        ZStack {
            Circle()
                .fill(.regularMaterial)
                .overlay(Circle().fill(Palette.card.opacity(0.75)))
                .overlay(Circle().strokeBorder(Palette.line))
                .frame(width: (Self.radius * 2 + 60) * scale, height: (Self.radius * 2 + 60) * scale)
                .shadow(color: .black.opacity(0.18), radius: 20, y: 10)
                .scaleEffect(shown || reduceMotion ? 1 : 0.3)
            PalArt(pose: .highFive, height: 44 * scale)
            ForEach(Array(ReactionEmoji.allCases.enumerated()), id: \.element) { index, emoji in
                let angle = Double(index) / Double(ReactionEmoji.allCases.count) * 2 * .pi - .pi / 2
                let distance = shown || reduceMotion ? Self.radius * scale : 0
                Button { onReact(emoji) } label: {
                    Text(emoji.rawValue)
                        .font(.system(size: 30 * scale))
                        .frame(width: 50 * scale, height: 50 * scale)
                        .background(mine == emoji.rawValue ? Palette.caramel.opacity(0.4) : .clear, in: .circle)
                        .contentShape(.circle)
                }
                .buttonStyle(.ouroPress)
                .accessibilityLabel(emoji.name)
                .accessibilityAddTraits(mine == emoji.rawValue ? .isSelected : [])
                .accessibilityIdentifier("react.\(emoji.name)")
                .accessibilityFocused($spoken, equals: emoji)
                .offset(x: cos(angle) * distance, y: sin(angle) * distance)
                .opacity(shown || reduceMotion ? 1 : 0)
                .animation(reduceMotion ? nil : .spring(response: 0.42, dampingFraction: 0.62).delay(Double(index) * 0.025), value: shown)
            }
        }
        .onAppear { withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) { shown = true } }
        // The ring is drawn after every row, so VoiceOver goes straight to it instead of through the whole feed.
        .task { spoken = mine.flatMap(ReactionEmoji.init) ?? .raisedHands }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Reactions")
        .accessibilityAction(.escape, onClose)
    }
}
