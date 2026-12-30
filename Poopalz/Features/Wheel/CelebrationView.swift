import OuroHX
import PoopalzCore
import SwiftUI

/// "Dropped!": a few 💩 tumble in and you mess about with them, with any pal who comes in or is going too. You're in until
/// you flush.
struct CelebrationView: View {
    let celebration: WheelScreen.Celebration
    let texter: InviteTexter
    /// What it turned out to be is on its way.
    let isBusy: Bool
    let onLand: () -> Void
    let onDone: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.ouroToast) private var toast

    private var room: PlayRoom { celebration.room }

    var body: some View {
        PlayScreen(room: room, title: title, message: message, titleID: "celebration.title", buttons: buttons)
            .task {
                guard !room.hasRained else { return }
                room.open(with: own)
                AccessibilityNotification.Announcement("\(celebration.sent ? "Dropped" : "Logged"). \(celebration.message)").post()
                await room.rain()
                // Once it has said how sending this one went.
                room.showWhoCame(after: 5)
            }
    }

    var buttons: [LooButton?] {
        // With nobody to tell, the thing to do is get somebody.
        let invite = celebration.isAlone ? LooButton(words: "Invite a pal", id: "celebration.invite", variant: celebration.type == .warning ? .soft : .solid, isOff: room.isOver) {
            if let account = model.account { texter.start(model, handle: account.handle) { toast($0, tone: .destructive) } }
        } : nil
        if room.isBrewing, !room.endedElsewhere { return [.landing(isBusy: isBusy, isOff: room.isOver, action: onLand), .falseAlarm(isOff: room.isOver, action: onDone)] }
        let flush = LooButton.flush(room, id: "celebration.done", variant: celebration.isAlone && celebration.type != .warning ? .soft : .solid, action: onDone)
        // One that was brewing had two, and Flush is where "It's happening!" was.
        if celebration.type == .warning { return [flush, invite] }
        return celebration.isAlone ? [invite, flush] : [flush]
    }

    private var title: String {
        if room.isOver { return room.isBrewing ? PlayWords.falseAlarm : "Flushed! 🚽" }
        if !room.others.isEmpty { return PlayWords.company(room.people, you: room.seat) }
        return isOpen ? PlayWords.company([], you: 0) : own
    }

    private var own: String {
        room.isBrewing ? "Something's brewing… 🚨" : "\(celebration.type == .warning ? "It landed" : celebration.sent ? "Dropped" : "Logged")! \(room.kind.emoji)"
    }

    /// It's still saying how sending yours went.
    private var isOpening: Bool { !room.hasRained || (room.headline != nil && room.headline == room.opening) }

    /// Pals have been told, so they can come in.
    private var isOpen: Bool { celebration.sent && room.dropID != nil && !room.isBrewing && !isOpening }

    private var message: String {
        if room.isOver { return "" }
        if room.visit != nil || isOpen, let words = PlayWords.whoCame(room) { return words }
        return isOpen || !(room.others.isEmpty || isOpening) ? PlayWords.under(room) : room.landed ?? celebration.message
    }
}
