import OuroHX
import PoopalzCore
import SwiftUI

/// The loo of a pal, from a tap on their push. Mess about, say "me too", or go.
struct VisitView: View {
    let room: PlayRoom
    /// What your pals were told, once you've said "me too".
    let told: String?
    /// What you picked is on its way.
    let isBusy: Bool
    let onMeToo: () -> Void
    let onDone: () -> Void

    var body: some View {
        PlayScreen(room: room, title: title, message: message, titleID: "visit.title", buttons: [main, other])
    }

    var main: LooButton {
        if room.isBrewing, !room.endedElsewhere { return .landing(isBusy: isBusy, isOff: room.isOver, action: onMeToo) }
        if room.isBack { return LooButton(words: room.isOver ? "Done" : "Bye!", id: "visit.done", action: onDone) }
        if !room.isPooping, room.isOver, !isBusy { return LooButton(words: "Done", id: "visit.done", action: onDone) }
        // Under "Riley has flushed!", "Me too!" would sound as if you've flushed as well.
        if !room.isPooping, told == nil || isBusy { return LooButton(words: room.late == nil ? "Me too!" : "I'm pooing now!", id: "visit.meToo", isBusy: isBusy, action: onMeToo) }
        return .flush(room, id: "visit.done", action: onDone)
    }

    var other: LooButton? {
        if room.isBrewing, !room.endedElsewhere { return .falseAlarm(isOff: room.isOver, action: onDone) }
        return main.id == "visit.meToo" ? LooButton(words: "Bye!", id: "visit.done", variant: .plain, isOff: isBusy, action: onDone) : nil
    }

    private var title: String {
        if room.isOver { return room.isBrewing ? PlayWords.falseAlarm : room.isPooping ? "Flushed! 🚽" : room.overWords }
        if isAlone, let pal = room.awaited { return "\(pal) has flushed! 🚽" }
        return isWaiting ? "Just you for now" : PlayWords.company(room.people, you: room.seat)
    }

    private var message: String {
        if room.isOver { return "" }
        if room.visit != nil, let words = PlayWords.whoCame(room) { return words }
        if let words = [room.landed, told].compactMap(\.self).first(where: { !$0.isEmpty }) { return words }
        if let pal = room.awaited { return "\(isAlone ? "You missed them, but chuck" : "\(pal) has flushed. Chuck") something in and it'll be here for them to find." }
        return PlayWords.whoCame(room) ?? (isWaiting && !room.isBack ? "" : PlayWords.under(room))
    }

    private var isAlone: Bool { !room.others.contains { !$0.asleep } }

    /// Not your loo, and nobody else is in it.
    private var isWaiting: Bool { !room.isPooping && room.others.isEmpty }
}

extension LooButton {
    /// The 🚨 was right.
    static func landing(isBusy: Bool, isOff: Bool, action: @escaping () -> Void) -> Self {
        LooButton(words: "It's happening!", id: "brewing.landed", isBusy: isBusy, isOff: isOff, action: action)
    }

    static func falseAlarm(isOff: Bool, action: @escaping () -> Void) -> Self {
        LooButton(words: "False alarm", id: "brewing.falseAlarm", variant: .plain, isOff: isOff, action: action)
    }

    /// Off once you have. If it was another phone of yours, there's nothing to do here but go.
    @MainActor static func flush(_ room: PlayRoom, id: String, variant: OuroButtonVariant = .solid, action: @escaping () -> Void) -> Self {
        LooButton(words: room.endedElsewhere ? "Done" : "Flush 🚽", id: id, variant: variant, isOff: room.hasFlushed, action: action)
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
