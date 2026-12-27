import OuroHX
import PoopalzCore
import SwiftUI

/// "Who do you want to tell about your 💩?" All pals by default, or pick a few.
struct PalPickerSheet: View {
    let type: PooType
    let pals: [Pal]
    let sending: Bool
    let onSend: (Audience, Says) -> Void

    @Environment(\.dynamicTypeSize) private var textSize
    @OuroKeptState private var everyone = true
    @OuroKeptState private var chosen: Set<String> = []
    /// Which of our lines they'll get. A new one each time you come here.
    @OuroKeptState private var line = Int.random(in: 0..<100)
    @OuroKeptState private var words = ""
    @OuroKeptState private var isWriting = false

    private var audience: Audience { everyone ? .all : .pals(pals.filter { chosen.contains($0.id) }.map(\.id)) }
    private var says: Says {
        let own = words.trimmingCharacters(in: .whitespacesAndNewlines)
        return Says(line: line % max(1, Says.count(for: type)), words: isWriting && !own.isEmpty ? own : nil)
    }
    private var canSend: Bool { everyone || !chosen.isEmpty }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(alignment: .center, spacing: 12) {
                        Text(type.emoji).font(.system(size: 44)).accessibilityHidden(true)
                        Text(type == .warning ? "Who do you want to warn?" : "Who do you want to tell about your 💩?")
                            .font(.poopalz(.title3, weight: .heavy))
                            .foregroundStyle(Palette.cocoa)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityAddTraits(.isHeader)
                        SheetCloseButton(id: "picker.close")
                    }
                    .padding(.top, 24)
                    .padding(.horizontal, 20)
                    if !pals.isEmpty {
                        TheLine(type: type, line: $line, words: $words, isWriting: $isWriting).padding(.horizontal, 20)
                    }
                    if pals.isEmpty {
                        PoopalzCard {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("No pals yet").font(.poopalz(.headline))
                                Text("It still goes in your private log and your feed. Once it's dropped, you can invite a pal.")
                                    .font(.poopalz(.subheadline, weight: .regular))
                                    .foregroundStyle(Palette.muted)
                            }
                        }
                        .padding(.horizontal, 20)
                    } else {
                        VStack(spacing: 0) {
                            PickRow(index: 0, title: "All pals", subtitle: "\(pals.count) \(pals.count == 1 ? "pal" : "pals")", on: everyone) {
                                everyone = true
                                chosen = []
                            }
                            .accessibilityIdentifier("picker.all")
                            ForEach(Array(pals.enumerated()), id: \.element.id) { index, pal in
                                PickRow(index: index + 1, title: pal.name, subtitle: pal.handle.map { "@\($0)" }, on: !everyone && chosen.contains(pal.id)) {
                                    everyone = false
                                    if chosen.contains(pal.id) { chosen.remove(pal.id) } else { chosen.insert(pal.id) }
                                }
                                .accessibilityIdentifier("picker.pal")
                            }
                        }
                    }
                    if textSize.isAccessibilitySize { privacy }
                }
            }
            // Beside Send, so a short page never cuts it in half. Very large text needs that room for the pals.
            if !textSize.isAccessibilitySize {
                privacy.frame(maxWidth: .infinity, alignment: .leading).padding(.top, 12)
            }
            OuroButton("Send it", systemImage: "paperplane.fill", size: .lg, shape: .pill, fullWidth: true, loading: sending, haptic: .finished) {
                onSend(audience, says)
            }
            .disabled(!canSend)
            .padding([.horizontal, .bottom], 20)
            .padding(.top, textSize.isAccessibilitySize ? 20 : 12)
            .accessibilityIdentifier("picker.send")
        }
    }

    private var privacy: some View {
        Label("This sends the poo, not your private details. Poopalz can't read those.", systemImage: "lock.fill")
            .font(.poopalz(.footnote, weight: .medium))
            .foregroundStyle(Palette.muted)
            .padding(.horizontal, 20)
            .accessibilityIdentifier("picker.privacy")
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

/// What your pals are about to get. Leave it, tap it to write your own, or roll another.
private struct TheLine: View {
    let type: PooType
    @Binding var line: Int
    @Binding var words: String
    @Binding var isWriting: Bool
    @FocusState private var isFocused: Bool
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if isWriting {
                OuroTextField("Your own words", text: $words, placeholder: "Your plumbing, in your words", clearable: true) { isFocused = false }
                    .focused($isFocused)
                    .onAppear { isFocused = true }
                    .onChange(of: words) { while words.unicodeScalars.count > Says.longest { words.removeLast() } }
                    .accessibilityIdentifier("line.own")
                ForEach(model.ownWords.filter { $0 != words }, id: \.self) { last in
                    OuroButton(last, variant: .soft, size: .sm, shape: .pill) {
                        words = last
                        isFocused = false
                    }
                    .accessibilityIdentifier("line.last")
                }
                OuroButton("Use one of yours", variant: .plain, size: .sm) { isWriting = false }
                    .accessibilityIdentifier("line.ours")
            } else {
                HStack(spacing: 8) {
                    Button {
                        isWriting = true
                    } label: {
                        HStack(spacing: 8) {
                            Text(Says.line(line, for: type, name: model.displayName ?? "You"))
                                .font(.poopalz(.body, weight: .semibold))
                                .foregroundStyle(Palette.cocoa)
                                .multilineTextAlignment(.leading)
                                .contentTransition(.opacity)
                            Spacer(minLength: 0)
                            Image(systemName: "pencil").foregroundStyle(Palette.muted)
                        }
                        .padding(14)
                        .background(Palette.card, in: .rect(cornerRadius: 18, style: .continuous))
                        .contentShape(.rect)
                    }
                    .buttonStyle(.ouroPress)
                    .accessibilityHint("Write your own")
                    .accessibilityIdentifier("line.text")
                    Button { withAnimation(.snappy) { line += 1 } } label: {
                        Text("🎲").font(.title2).frame(width: 44, height: 44).contentShape(.rect)
                    }
                    .buttonStyle(.ouroPress)
                    .accessibilityLabel("Another line")
                    .accessibilityIdentifier("line.another")
                }
                .sensoryFeedback(.selection, trigger: line)
            }
        }
    }
}
