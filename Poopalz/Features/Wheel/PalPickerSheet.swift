import OuroHX
import PoopalzCore
import SwiftUI

/// "Who do you want to tell about your 💩?" All pals by default, or pick a few.
struct PalPickerSheet: View {
    let type: PooType
    let pals: [Pal]
    let sending: Bool
    let onSend: (Audience) -> Void

    @OuroKeptState private var everyone = true
    @OuroKeptState private var chosen: Set<String> = []

    private var audience: Audience { everyone ? .all : .pals(pals.filter { chosen.contains($0.id) }.map(\.id)) }
    private var canSend: Bool { everyone || !chosen.isEmpty }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(alignment: .center, spacing: 12) {
                        Text(type.emoji).font(.system(size: 44)).accessibilityHidden(true)
                        Text("Who do you want to tell about your 💩?")
                            .font(.poopalz(.title3, weight: .heavy))
                            .foregroundStyle(Palette.cocoa)
                            .accessibilityAddTraits(.isHeader)
                    }
                    .padding(.top, 24)
                    .padding(.horizontal, 20)
                    if pals.isEmpty {
                        PoopalzCard {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("No pals yet").font(.poopalz(.headline))
                                Text("It still goes in your private log and your feed. Invite pals from the Pals tab.")
                                    .font(.poopalz(.subheadline, weight: .regular))
                                    .foregroundStyle(Palette.muted)
                            }
                        }
                        .padding(.horizontal, 20)
                    } else {
                        VStack(spacing: 0) {
                            row(index: 0, title: "All pals", subtitle: "\(pals.count) \(pals.count == 1 ? "pal" : "pals")", on: everyone) {
                                everyone = true
                                chosen = []
                            }
                            .accessibilityIdentifier("picker.all")
                            ForEach(Array(pals.enumerated()), id: \.element.id) { index, pal in
                                row(index: index + 1, title: pal.name, subtitle: pal.handle.map { "@\($0)" }, on: !everyone && chosen.contains(pal.id)) {
                                    everyone = false
                                    if chosen.contains(pal.id) { chosen.remove(pal.id) } else { chosen.insert(pal.id) }
                                }
                                .accessibilityIdentifier("picker.pal")
                            }
                        }
                    }
                    Label("Only the kind of poo is shared. Pals never see your private details, and Poopalz can't read them.", systemImage: "lock.fill")
                        .font(.poopalz(.footnote, weight: .medium))
                        .foregroundStyle(Palette.muted)
                        .padding(.horizontal, 20)
                }
            }
            OuroButton("Send it", systemImage: "paperplane.fill", size: .lg, shape: .pill, fullWidth: true, loading: sending, haptic: .finished) {
                onSend(audience)
            }
            .disabled(!canSend)
            .padding(20)
            .accessibilityIdentifier("picker.send")
        }
    }

    private func row(index: Int, title: String, subtitle: String?, on: Bool, action: @escaping () -> Void) -> some View {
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
