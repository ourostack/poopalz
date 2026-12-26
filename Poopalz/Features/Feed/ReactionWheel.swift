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

/// The ring itself, fanned out over the middle of the card: the eight, + for any emoji on the keyboard, and ✏️ to draw one.
struct ReactionRing: View {
    let mine: Chosen?
    /// Grows with the text size.
    var scale: CGFloat = 1
    let onReact: (Pick) -> Void
    let onClose: () -> Void
    @State private var shown = false
    @State private var typing = false
    @OuroKeptState private var drawing: Int? = nil
    @Environment(AppModel.self) private var model
    @AccessibilityFocusState private var spoken: ReactionEmoji?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let radius: CGFloat = 82

    var body: some View {
        ZStack {
            Circle()
                .fill(.regularMaterial)
                .overlay(Circle().fill(Palette.card.opacity(0.75)))
                .overlay(Circle().strokeBorder(Palette.line))
                .frame(width: (Self.radius * 2 + 60) * scale, height: (Self.radius * 2 + 60) * scale)
                .shadow(color: .black.opacity(0.18), radius: 20, y: 10)
                // A tap that just misses a reaction would otherwise reach what's behind the ring, which closes it.
                .contentShape(.circle)
                .onTapGesture {}
                .accessibilityHidden(true)
                .scaleEffect(shown || reduceMotion ? 1 : 0.3)
            PalArt(pose: .highFive, height: 44 * scale)
            ForEach(Array(ReactionEmoji.allCases.enumerated()), id: \.element) { index, emoji in
                spot(index, Text(emoji.rawValue), isMine: mine == Chosen(emoji.rawValue)) { onReact(.chosen(Chosen(emoji.rawValue))) }
                    .accessibilityLabel(emoji.name)
                    .accessibilityIdentifier("react.\(emoji.name)")
                    .accessibilityFocused($spoken, equals: emoji)
            }
            let other = mine.flatMap { ReactionEmoji(rawValue: $0.emoji) == nil ? $0 : nil }
            spot(ReactionEmoji.allCases.count, Group {
                if let other { ChosenView(chosen: other, side: 36 * scale) } else { Image(systemName: "plus").foregroundStyle(Palette.brown) }
            }, isMine: other != nil || typing) {
                // Yours comes off with a tap, like the eight.
                if let other { onReact(.chosen(other)) } else { typing.toggle() }
            }
                .accessibilityLabel(other.map { $0.picture == nil ? $0.emoji : "Your picture" } ?? "Any emoji")
                .accessibilityIdentifier("react.any")
                .background { if typing { EmojiKeyboard(onPick: onReact).frame(width: 1, height: 1).opacity(0.02) } }
            spot(ReactionEmoji.allCases.count + 1, Text("✏️"), isMine: false) { drawing = model.visit }
                .accessibilityLabel("Draw your own")
                .accessibilityIdentifier("react.draw")
        }
        .onAppear { withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) { shown = true } }
        // Moves VoiceOver from the button to the ring it opened.
        .task { spoken = mine.flatMap { ReactionEmoji(rawValue: $0.emoji) } ?? .raisedHands }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Reactions")
        .accessibilityAction(.escape, onClose)
        .ouroFoldSheet(isPresented: model.sheet($drawing), surface: Palette.cream, closeLabel: nil) {
            DrawingSheet(drawing: Bindable(model.pictures).unsent) { png in
                drawing = nil
                onReact(.drawing(png))
            }
            .presentationDetents([.large])
            .presentationBackground(Palette.cream)
            .presentationCornerRadius(32)
        }
    }

    /// One of the ten places round the ring.
    private func spot(_ index: Int, _ face: some View, isMine: Bool, action: @escaping () -> Void) -> some View {
        let angle = Double(index) / Double(ReactionEmoji.allCases.count + 2) * 2 * .pi - .pi / 2
        let distance = shown || reduceMotion ? Self.radius * scale : 0
        return Button(action: action) {
            face
                .font(.system(size: 30 * scale))
                .frame(width: 50 * scale, height: 50 * scale)
                .background(isMine ? Palette.caramel.opacity(0.4) : .clear, in: .circle)
                // The whole box, which is what iOS says can be tapped. A circle would let its corners through to what's behind.
                .contentShape(.rect)
        }
        .buttonStyle(.ouroPress)
        .accessibilityAddTraits(isMine ? .isSelected : [])
        .offset(x: cos(angle) * distance, y: sin(angle) * distance)
        .opacity(shown || reduceMotion ? 1 : 0)
        .animation(reduceMotion ? nil : .spring(response: 0.42, dampingFraction: 0.62).delay(Double(index) * 0.025), value: shown)
    }
}

/// The phone's own emoji keyboard, with nothing to type in: the first thing tapped is the one, be it an emoji, a genmoji or
/// a sticker. iOS has no emoji picker for apps.
private struct EmojiKeyboard: UIViewRepresentable {
    let onPick: (Pick) -> Void

    func makeUIView(context: Context) -> UITextView {
        let field = Field()
        field.delegate = context.coordinator
        field.accessibilityLabel = "Any emoji"
        field.accessibilityIdentifier = "react.keyboard"
        field.tintColor = .clear
        field.autocorrectionType = .no
        field.supportsAdaptiveImageGlyph = true
        field.allowsEditingTextAttributes = true
        return field
    }

    func updateUIView(_ field: UITextView, context: Context) { context.coordinator.onPick = onPick }
    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }

    final class Coordinator: NSObject, UITextViewDelegate {
        var onPick: (Pick) -> Void
        init(onPick: @escaping (Pick) -> Void) { self.onPick = onPick }

        func textView(_ field: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
            // A picture stands on this one character, and is there to be read once it's in.
            if text.contains("\u{FFFC}") { return true }
            if text.isOneEmoji { pick(.chosen(Chosen(text)), from: field) }
            return false
        }

        func textViewDidChange(_ field: UITextView) {
            guard field.textStorage.length > 0 else { return }
            let image = field.textStorage.firstPicture
            field.text = ""
            if let png = image.flatMap(Pictures.small) { pick(.picture(png), from: field) }
        }

        private func pick(_ pick: Pick, from field: UITextView) {
            field.resignFirstResponder()
            onPick(pick)
        }
    }

    private final class Field: UITextView {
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

extension NSAttributedString {
    /// The first genmoji or sticker in it.
    var firstPicture: UIImage? {
        var found: UIImage?
        enumerateAttributes(in: NSRange(location: 0, length: length)) { attributes, _, stop in
            if let glyph = attributes[.adaptiveImageGlyph] as? NSAdaptiveImageGlyph {
                found = UIImage(data: glyph.imageContent)
            } else if let attachment = attributes[.attachment] as? NSTextAttachment {
                found = attachment.image ?? (attachment.contents ?? attachment.fileWrapper?.regularFileContents).flatMap(UIImage.init)
            }
            if found != nil { stop.pointee = true }
        }
        return found
    }
}
