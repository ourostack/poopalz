import OuroHX
import PoopalzCore
import SwiftUI

/// "Dropped!": a few 💩 tumble in and you mess about with them, with any pal who comes in or is going too. You're in until
/// you flush.
struct CelebrationView: View {
    let celebration: WheelScreen.Celebration
    let onDone: () -> Void
    @Environment(AppModel.self) private var model

    private var room: PlayRoom { celebration.room }

    var body: some View {
        PlayScreen(room: room, title: title, message: message, titleID: "celebration.title") { _ in
            OuroButton("Flush 🚽", size: .lg, shape: .pill, fullWidth: true, action: onDone)
                .accessibilityIdentifier("celebration.done")
        }
        .task {
            guard !room.hasRained else { return }
            AccessibilityNotification.Announcement("\(celebration.sent ? "Dropped" : "Logged"). \(celebration.message)").post()
            await room.rain()
            room.left(await model.newReactions())
        }
    }

    private var title: String {
        if room.isOver { return "Flushed! 🚽" }
        return PlayWords.now(room.people, you: room.seat) ?? "\(celebration.sent ? "Dropped" : "Logged")! \(celebration.type.emoji)"
    }

    private var message: String { room.others.isEmpty && !room.isOver ? celebration.message : "" }
}
