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
                if room.isBrewing, !room.isOver {
                    LandingButton(size: sideBySide ? .md : .lg, action: onMeToo)
                } else if !room.isPooping, !room.isOver, told == nil {
                    OuroButton("Me too!", size: sideBySide ? .md : .lg, shape: .pill, fullWidth: true, action: onMeToo)
                        .accessibilityIdentifier("visit.meToo")
                }
                OuroButton(room.isBrewing && !room.isOver ? "False alarm" : room.isPooping ? "Flush 🚽" : room.isOver ? "Done" : "Bye!", variant: .plain, fullWidth: true, action: onDone)
                    .accessibilityIdentifier("visit.done")
            }
        }
    }

    private var title: String {
        if room.isOver { return room.isBrewing ? PlayWords.falseAlarm : room.isPooping ? "Flushed! 🚽" : PlayWords.over(room.lastOut, room.people) }
        return PlayWords.now(room.people, you: room.seat) ?? "All yours! \(room.kind.emoji)"
    }

    private var message: String { room.isOver ? "" : room.landed ?? told ?? "" }
}

/// The 🚨 was right.
struct LandingButton: View {
    let size: OuroButtonSize
    let action: () -> Void

    var body: some View {
        OuroButton("It's happening!", size: size, shape: .pill, fullWidth: true, action: action)
            .accessibilityIdentifier("brewing.landed")
    }
}

/// "Me too", or "it's happening": the wheel again, and its middle sends it once you've picked.
struct MeTooSheet: View {
    let title: String
    var action = "Send it"
    let onPick: (PooType) -> Void
    @OuroKeptState private var kind = PooType.goodOl
    @OuroKeptState private var isPicked = false

    /// "Me too" tells every pal of yours.
    static func telling(_ pals: Int) -> String { pals == 1 ? "Tell your pal" : "Tell all your pals" }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Text(title)
                    .font(.poopalz(.title2, weight: .heavy))
                    .foregroundStyle(Palette.cocoa)
                    .accessibilityAddTraits(.isHeader)
                PooWheel(selection: $kind, action: action, id: "meToo", isPicked: $isPicked) { onPick(kind) }
                    .frame(maxWidth: 420)
            }
            .padding(24)
        }
        .scrollBounceBehavior(.basedOnSize)
    }
}
