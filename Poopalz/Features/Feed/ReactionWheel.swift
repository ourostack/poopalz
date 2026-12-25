import OuroHX
import PoopalzCore
import SwiftUI

/// The reaction wheel from 2016: tap and the eight reactions fan out in a ring around the button.
struct ReactionWheelButton: View {
    let open: Bool
    /// What it's drawn in: white on a feed row.
    var color = Color.white
    var id = "feed.react"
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
                        .foregroundStyle(color)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .frame(width: 44, height: 44)
            .background(open ? Color(hex: 0xFCF5EB) : color.opacity(0.2), in: .circle)
            .overlay(Circle().strokeBorder(color.opacity(open ? 0 : 0.85), lineWidth: 1.5))
            .animation(.spring(response: 0.3, dampingFraction: 0.65), value: open)
        }
        .buttonStyle(.ouroPress)
        .accessibilityLabel(open ? "Close reactions" : "React")
        .accessibilityIdentifier(id)
        .sensoryFeedback(.impact(weight: .light), trigger: open)
    }
}

/// The ring itself, fanned out over the middle of the card: the eight, and + for any emoji on the keyboard.
struct ReactionRing: View {
    let mine: String?
    /// Grows with the text size.
    var scale: CGFloat = 1
    let onReact: (String) -> Void
    let onClose: () -> Void
    @State private var shown = false
    @State private var typing = false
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
                spot(index, Text(emoji.rawValue), isMine: mine == emoji.rawValue) { onReact(emoji.rawValue) }
                    .accessibilityLabel(emoji.name)
                    .accessibilityIdentifier("react.\(emoji.name)")
                    .accessibilityFocused($spoken, equals: emoji)
            }
            let other = mine.flatMap { ReactionEmoji(rawValue: $0) == nil ? $0 : nil }
            spot(ReactionEmoji.allCases.count, other.map { Text($0) } ?? Text(Image(systemName: "plus")).foregroundStyle(Palette.brown), isMine: other != nil || typing) {
                // Yours comes off with a tap, like the eight.
                if let other { onReact(other) } else { typing.toggle() }
            }
                .accessibilityLabel(other.map { $0 } ?? "Any emoji")
                .accessibilityIdentifier("react.any")
                .background { if typing { EmojiKeyboard(onPick: onReact).frame(width: 1, height: 1).opacity(0.02) } }
        }
        .onAppear { withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) { shown = true } }
        // Moves VoiceOver from the button to the ring it opened.
        .task { spoken = mine.flatMap(ReactionEmoji.init) ?? .raisedHands }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Reactions")
        .accessibilityAction(.escape, onClose)
    }
    /// One of the nine places round the ring.
    private func spot(_ index: Int, _ face: Text, isMine: Bool, action: @escaping () -> Void) -> some View {
        let angle = Double(index) / Double(ReactionEmoji.allCases.count + 1) * 2 * .pi - .pi / 2
        let distance = shown || reduceMotion ? Self.radius * scale : 0
        return Button(action: action) {
            face
                .font(.system(size: 30 * scale))
                .frame(width: 50 * scale, height: 50 * scale)
                .background(isMine ? Palette.caramel.opacity(0.4) : .clear, in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.ouroPress)
        .accessibilityAddTraits(isMine ? .isSelected : [])
        .offset(x: cos(angle) * distance, y: sin(angle) * distance)
        .opacity(shown || reduceMotion ? 1 : 0)
        .animation(reduceMotion ? nil : .spring(response: 0.42, dampingFraction: 0.62).delay(Double(index) * 0.025), value: shown)
    }
}

/// The phone's own emoji keyboard, with nothing to type in: the first emoji tapped is the one. iOS has no emoji picker for apps.
private struct EmojiKeyboard: UIViewRepresentable {
    let onPick: (String) -> Void

    func makeUIView(context: Context) -> UITextField {
        let field = Field()
        field.delegate = context.coordinator
        field.accessibilityLabel = "Any emoji"
        field.accessibilityIdentifier = "react.keyboard"
        field.tintColor = .clear
        field.autocorrectionType = .no
        return field
    }

    func updateUIView(_ field: UITextField, context: Context) { context.coordinator.onPick = onPick }
    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var onPick: (String) -> Void
        init(onPick: @escaping (String) -> Void) { self.onPick = onPick }

        func textField(_ field: UITextField, shouldChangeCharactersIn range: NSRange, replacementString text: String) -> Bool {
            if text.isOneEmoji {
                field.resignFirstResponder()
                onPick(text)
            }
            return false
        }
    }

    private final class Field: UITextField {
        /// Without a name of its own, iOS keeps whichever keyboard was up last.
        override var textInputContextIdentifier: String? { "emoji" }
        override var textInputMode: UITextInputMode? {
            UITextInputMode.activeInputModes.first { $0.primaryLanguage == "emoji" } ?? super.textInputMode
        }
        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil { becomeFirstResponder() }
        }
    }
}
