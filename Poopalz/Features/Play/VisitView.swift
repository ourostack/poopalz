import OuroHX
import PoopalzCore
import SwiftUI

/// The loo of a pal, from a tap on their push. Mess about, say "me too", or go.
struct VisitView: View {
    let room: PlayRoom
    /// What your pals were told, once you've said "me too".
    let told: String?
    let onMeToo: () -> Void
    let onDone: () -> Void

    var body: some View {
        PlayScreen(room: room, title: title, message: message, titleID: "visit.title") { sideBySide in
            let buttons = sideBySide ? AnyLayout(HStackLayout(spacing: 10)) : AnyLayout(VStackLayout(spacing: 10))
            buttons {
                if !room.isPooping, !room.isOver, told == nil {
                    OuroButton("Me too!", size: sideBySide ? .md : .lg, shape: .pill, fullWidth: true, action: onMeToo)
                        .accessibilityIdentifier("visit.meToo")
                }
                OuroButton(room.isPooping ? "Flush 🚽" : room.isOver ? "Done" : "Bye!", variant: .plain, fullWidth: true, action: onDone)
                    .accessibilityIdentifier("visit.done")
            }
        }
    }

    private var title: String {
        if room.isOver { return room.isPooping ? "Flushed! 🚽" : PlayWords.over(room.lastOut) }
        return PlayWords.now(room.people, you: room.seat) ?? "All yours! \(room.kind.emoji)"
    }

    private var message: String { room.isOver ? "" : told ?? "" }
}

/// "Me too": tap your kind, and every pal of yours is told. That's all there is to it.
struct MeTooSheet: View {
    let palCount: Int
    let onPick: (PooType) -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Text(palCount == 1 ? "Tell your pal" : "Tell all your pals")
                    .font(.poopalz(.title2, weight: .heavy))
                    .foregroundStyle(Palette.cocoa)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, 24)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 10)], spacing: 10) {
                    ForEach(PooType.allCases) { kind in
                        Button { onPick(kind) } label: {
                            VStack(spacing: 4) {
                                Text(kind.emoji).font(.system(size: 36)).accessibilityHidden(true)
                                Text(kind.name)
                                    .font(.poopalz(.footnote, weight: .bold))
                                    .foregroundStyle(Palette.cocoa)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.6)
                            }
                            .frame(maxWidth: .infinity, minHeight: 78)
                            .background(Palette.card, in: .rect(cornerRadius: 18, style: .continuous))
                            .contentShape(.rect)
                        }
                        .buttonStyle(.ouroPress)
                        .accessibilityIdentifier("meToo.\(kind.rawValue)")
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
    }
}
