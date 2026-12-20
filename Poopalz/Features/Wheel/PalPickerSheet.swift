import OuroHX
import PoopalzCore
import SwiftUI

/// "Who do you want to tell about your 💩?" All pals by default, or pick a few.
struct PalPickerSheet: View {
    let type: PooType
    let pals: [Pal]
    let sending: Bool
    let onSend: (Audience) -> Void

    @State private var everyone = true
    @State private var chosen: Set<String> = []

    private var audience: Audience { everyone ? .all : .pals(pals.filter { chosen.contains($0.id) }.map(\.id)) }
    private var canSend: Bool { everyone || !chosen.isEmpty }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(alignment: .center, spacing: 12) {
                        Text(type.emoji).font(.system(size: 44)).accessibilityHidden(true)
                        Text("Who do you want to tell about your 💩?")
                            .font(.poopalz(.title2, weight: .heavy))
                            .foregroundStyle(Palette.cocoa)
                            .accessibilityAddTraits(.isHeader)
                    }
                    .padding(.top, 24)
                    if pals.isEmpty {
                        PoopalzCard {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("No pals yet").font(.poopalz(.headline))
                                Text("It still goes in your private log and your feed. Invite pals from the Pals tab.")
                                    .font(.subheadline)
                                    .foregroundStyle(Palette.muted)
                            }
                        }
                    } else {
                        VStack(spacing: 0) {
                            row(title: "All pals", subtitle: "\(pals.count) \(pals.count == 1 ? "pal" : "pals")", symbol: "person.3.fill", on: everyone) {
                                everyone = true
                                chosen = []
                            }
                            .accessibilityIdentifier("picker.all")
                            ForEach(pals) { pal in
                                Divider().overlay(Palette.line)
                                row(title: pal.name, subtitle: pal.handle.map { "@\($0)" }, symbol: nil, on: !everyone && chosen.contains(pal.id)) {
                                    everyone = false
                                    if chosen.contains(pal.id) { chosen.remove(pal.id) } else { chosen.insert(pal.id) }
                                }
                            }
                        }
                        .background(Palette.card, in: .rect(cornerRadius: 24, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Palette.line))
                    }
                    Label("Only the kind of poo is shared. Your private details never leave this phone.", systemImage: "lock.fill")
                        .font(.footnote)
                        .foregroundStyle(Palette.muted)
                }
                .padding(.horizontal, 20)
            }
            OuroButton("Send it", systemImage: "paperplane.fill", size: .lg, shape: .pill, fullWidth: true, loading: sending, haptic: .finished) {
                onSend(audience)
            }
            .disabled(!canSend)
            .padding(20)
            .accessibilityIdentifier("picker.send")
        }
    }

    private func row(title: String, subtitle: String?, symbol: String?, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.title3)
                        .frame(width: 40, height: 40)
                        .background(Palette.caramel.opacity(0.25), in: .circle)
                        .foregroundStyle(Palette.accent)
                } else {
                    OuroAvatar(name: title, size: .md)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.body.weight(.semibold)).foregroundStyle(Palette.cocoa)
                    if let subtitle { Text(subtitle).font(.footnote).foregroundStyle(Palette.muted) }
                }
                Spacer()
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(on ? Palette.accent : Palette.line)
                    .contentTransition(.symbolEffect(.replace))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(minHeight: 56)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
        .sensoryFeedback(.selection, trigger: on)
    }
}
