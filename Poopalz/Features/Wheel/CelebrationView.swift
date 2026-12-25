import OuroHX
import PoopalzCore
import SwiftUI

/// "Dropped!": a few 💩 tumble in and you mess about with them, with any pal who taps in from the push. You can still add
/// private details. Leaving ends it for everybody.
struct CelebrationView: View {
    let celebration: WheelScreen.Celebration
    let onDetails: () -> Void
    let onDone: () -> Void

    private var room: PlayRoom { celebration.room }

    var body: some View {
        PlayScreen(room: room, title: title, message: message, titleID: "celebration.title") { sideBySide in
            VStack(spacing: sideBySide ? 4 : 10) {
                if sideBySide {
                    HStack(spacing: 10) {
                        doneButton
                        detailsButton(size: .md)
                    }
                } else {
                    detailsButton(size: .lg)
                    doneButton
                }
                Text("Details are private. We can't read them.")
                    .font(.poopalz(.footnote, weight: .medium))
                    .foregroundStyle(Palette.muted)
                    .multilineTextAlignment(.center)
            }
        }
        .task {
            guard room.count == 0 else { return }
            AccessibilityNotification.Announcement("\(celebration.sent ? "Dropped" : "Logged"). \(celebration.message)").post()
            await room.rain()
        }
    }

    private var title: String {
        if let synced = room.synced { return "Poop synced! \(celebration.type.emoji)\(synced.kind.emoji)" }
        return "\(celebration.sent ? "Dropped" : "Logged")! \(celebration.type.emoji)"
    }

    private var message: String { room.people.isEmpty ? celebration.message : PlayWords.here(room.people) }

    private func detailsButton(size: OuroButtonSize) -> some View {
        OuroButton("Add private details", systemImage: "lock.fill", size: size, shape: .pill, fullWidth: true, action: onDetails)
            .accessibilityIdentifier("celebration.details")
    }

    private var doneButton: some View {
        OuroButton("Done", variant: .plain, fullWidth: true, action: onDone)
            .accessibilityIdentifier("celebration.done")
    }
}
