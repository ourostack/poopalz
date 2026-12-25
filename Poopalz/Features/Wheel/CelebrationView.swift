import OuroHX
import PoopalzCore
import SwiftUI

/// "Dropped!": a few 💩 tumble in and you mess about with them, with any pal who comes in or is going too. You're in until
/// you flush.
struct CelebrationView: View {
    let celebration: WheelScreen.Celebration
    let texter: InviteTexter
    let onLand: () -> Void
    let onDone: () -> Void
    @Environment(AppModel.self) private var model

    private var room: PlayRoom { celebration.room }

    var body: some View {
        PlayScreen(room: room, title: title, message: message, titleID: "celebration.title") { sideBySide in
            let isBrewing = room.isBrewing && !room.isOver
            let buttons = sideBySide ? AnyLayout(HStackLayout(spacing: 10)) : AnyLayout(VStackLayout(spacing: 10))
            buttons {
                if isBrewing { LandingButton(size: sideBySide ? .md : .lg, action: onLand) }
                let isAlone = model.pals.isEmpty && !room.isOver && !isBrewing
                if isAlone, let account = model.account { InviteAPal(account: account, size: sideBySide ? .md : .lg, texter: texter) }
                OuroButton(isBrewing ? "False alarm" : "Flush 🚽", variant: isBrewing ? .plain : isAlone ? .soft : .solid, size: .lg, shape: .pill, fullWidth: true, action: onDone)
                    .accessibilityIdentifier("celebration.done")
            }
        }
        .task {
            guard !room.hasRained else { return }
            AccessibilityNotification.Announcement("\(celebration.sent ? "Dropped" : "Logged"). \(celebration.message)").post()
            await room.rain()
            room.left(await model.newReactions())
        }
    }

    private var title: String {
        if room.isOver { return room.isBrewing ? PlayWords.falseAlarm : "Flushed! 🚽" }
        return PlayWords.now(room.people, you: room.seat) ?? (room.isBrewing ? "Something's brewing… 🚨" : "\(room.landed != nil ? "It landed" : celebration.sent ? "Dropped" : "Logged")! \(room.kind.emoji)")
    }

    private var message: String { room.others.isEmpty && !room.isOver ? room.landed ?? celebration.message : "" }
}
