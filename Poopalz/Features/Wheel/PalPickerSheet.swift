import OuroHX
import PoopalzCore
import SwiftUI

/// Under the wheel: who gets it and what it says, to read before you tap and change only if you like.
struct SendCard: View {
    /// Where the page scrolls to, clear of the keyboard.
    static let writing = "writing"
    let choose: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(WheelPick.self) private var pick
    @Environment(\.dynamicTypeSize) private var textSize
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // With one pal there's nobody else to pick, unless it isn't going to them.
            if model.pals.count > 1 || (pick.isNobody(model) && !model.isAlone) {
                Button(action: choose) {
                    // One above the other in very large text, which has no room for both.
                    let row = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
                    row {
                        who.frame(maxWidth: .infinity, alignment: .leading)
                        HStack(spacing: 6) {
                            Text("change")
                            Image(systemName: "chevron.right").imageScale(.small).accessibilityHidden(true)
                        }
                        .foregroundStyle(Palette.muted)
                    }
                    .frame(minHeight: 44)
                    .contentShape(.rect)
                }
                .buttonStyle(.ouroPress)
                .accessibilityIdentifier("send.who")
            } else {
                who.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
            if !model.isAlone {
                Divider().padding(.horizontal, -16)
                if pick.isWriting { writing.padding(.vertical, 12).id(Self.writing) } else { line.padding(.vertical, 4) }
            }
        }
        .font(.poopalz(.subheadline, weight: .semibold))
        .foregroundStyle(Palette.cocoa)
        .padding(.horizontal, 16)
        .background(Palette.card, in: .rect(cornerRadius: 18, style: .continuous))
    }

    private var who: some View { Text(pick.who(model)).multilineTextAlignment(.leading).contentTransition(.opacity) }

    private var line: some View {
        HStack(spacing: 0) {
            Button { pick.isWriting = true } label: {
                HStack(spacing: 8) {
                    // Two lines' room whatever it says, so nothing moves as the wheel turns.
                    ZStack(alignment: .leading) {
                        Text("\n").hidden()
                        Text(pick.words.isEmpty ? Says.line(pick.number(for: pick.type), for: pick.type, name: model.displayName ?? "You") : pick.words)
                            .lineLimit(pick.words.isEmpty && !textSize.isAccessibilitySize ? 2 : nil)
                            .minimumScaleFactor(0.8)
                            .multilineTextAlignment(.leading)
                            .contentTransition(.opacity)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "pencil").foregroundStyle(Palette.muted)
                }
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.ouroPress)
            .accessibilityHint("Write your own")
            .accessibilityIdentifier("line.text")
            // One of ours again, if you'd written your own.
            Button { withAnimation(.snappy) { (pick.words, pick.rolls) = ("", pick.rolls + 1) } } label: {
                Text("🎲").font(.title2).fixedSize().frame(minWidth: 44, minHeight: 44).contentShape(.rect)
            }
            .buttonStyle(.ouroPress)
            .accessibilityLabel("Another line")
            .accessibilityIdentifier("line.another")
            .padding(.trailing, -8)
        }
        .sensoryFeedback(.selection, trigger: pick.rolls)
    }

    private var writing: some View {
        @Bindable var pick = pick
        return VStack(alignment: .leading, spacing: 10) {
            OuroTextField("Your own words", text: $pick.words, placeholder: "Your plumbing, in your words", clearable: true) { pick.isWriting = false }
                .focused($isFocused)
                .onAppear { isFocused = true }
                .onChange(of: isFocused) { if !isFocused { pick.isWriting = false } }
                .onChange(of: pick.words) { while pick.words.unicodeScalars.count > Says.longest { pick.words.removeLast() } }
                .accessibilityIdentifier("line.own")
            ForEach(model.ownWords.filter { $0 != pick.words }, id: \.self) { last in
                OuroButton(last, variant: .soft, size: .sm, shape: .pill) { (pick.words, pick.isWriting) = (last, false) }
                    .accessibilityIdentifier("line.last")
            }
        }
    }
}

extension [Pal] {
    /// Such as "Felix and Maya", or "Felix, Maya, and 3 more".
    var names: String { (count > 3 ? prefix(2).map(\.name) + ["\(count - 2) more"] : map(\.name)).formatted(.list(type: .and)) }
}

/// "Who do you want to tell?" All pals, or a few. What you tap counts straight away.
struct PalPickerSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(WheelPick.self) private var pick

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    Text("Who do you want to tell?")
                        .font(.poopalz(.title3, weight: .heavy))
                        .foregroundStyle(Palette.cocoa)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityAddTraits(.isHeader)
                    SheetCloseButton(id: "picker.close")
                }
                .padding(.horizontal, 20)
                VStack(spacing: 0) {
                    PickRow(index: 0, title: "All pals", subtitle: model.pals.count == 1 ? "1 pal" : "\(model.pals.count) pals", on: pick.chosen.isEmpty) { pick.chosen = [] }
                        .accessibilityIdentifier("picker.all")
                    ForEach(Array(model.pals.enumerated()), id: \.element.id) { index, pal in
                        PickRow(index: index + 1, title: pal.name, subtitle: pal.handle.map { "@\($0)" }, on: pick.chosen.contains(pal.id)) {
                            pick.toggle(pal, of: model.pals)
                        }
                        .accessibilityIdentifier("picker.pal")
                    }
                }
                Label("This sends the poo, not your private details. Poopalz can't read those.", systemImage: "lock.fill")
                    .font(.poopalz(.footnote, weight: .medium))
                    .foregroundStyle(Palette.muted)
                    .padding(.horizontal, 20)
                    .accessibilityIdentifier("picker.privacy")
            }
            .padding(.vertical, 24)
        }
    }
}

/// Somebody you can pick, with a tick when you have.
struct PickRow: View {
    let index: Int
    let title: String
    let subtitle: String?
    let on: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            PalRow(index: index, title: title, subtitle: subtitle) {
                ZStack {
                    Circle().strokeBorder(.white.opacity(0.9), lineWidth: 2)
                    if on {
                        Circle().fill(.white).padding(5)
                        Image(systemName: "checkmark")
                            .font(.system(size: 13, weight: .heavy))
                            .foregroundStyle(Palette.row(index))
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                .frame(width: 30, height: 30)
                .padding(.trailing, 8)
                .animation(.spring(response: 0.3, dampingFraction: 0.6), value: on)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
        .sensoryFeedback(.selection, trigger: on)
    }
}
